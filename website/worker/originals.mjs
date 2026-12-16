import { error, json, MIB } from "./http.mjs";
import { isBookId } from "./sync.mjs";

const maxFileBytes = 25 * MIB;
const maxAccountBytes = 250 * MIB;
const uploadTimeout = 15 * 60 * 1000;
const uploadBodyTimeout = 2 * 60 * 1000;
const visibleBook = `SELECT r.* FROM sync_records r JOIN accounts a ON a.id = r.account_id AND a.state = 'active'
  WHERE r.account_id = ? AND r.kind = 'book' AND r.id = ? AND r.deleted = 0`;
const sameBook = `${visibleBook} AND COALESCE(json_extract(r.payload, '$.restoredAtRev'), 0) = ?`;

function asBook(row) {
  return { ...JSON.parse(row.payload), id: row.id, bookId: row.id, rev: row.rev };
}

function bookEvent(db, accountId, id, where, params) {
  return db.prepare(`INSERT INTO sync_events (account_id, seq, kind, id, entity)
    SELECT ?, (SELECT COALESCE(MAX(seq), 0) + 1 FROM sync_events WHERE account_id = ?), 'book', id,
      json_set(payload, '$.id', id, '$.bookId', book_id, '$.rev', rev)
    FROM sync_records WHERE account_id = ? AND kind = 'book' AND id = ? AND deleted = 0 AND ${where}`)
    .bind(accountId, accountId, accountId, id, ...params);
}

async function removeObject(env, row) {
  await env.ORIGINALS.delete(row.object_key);
  await env.DB.prepare("DELETE FROM sync_originals WHERE object_key = ? AND state = 'deleting'").bind(row.object_key).run();
}

async function upload(request, env, who, book) {
  const { DB, ORIGINALS } = env;
  const { accountId, deviceId } = who;
  const value = asBook(book);
  const bookBinding = [accountId, book.id, value.restoredAtRev ?? 0];
  if (value.hasOriginal) return json({ book: value });
  const lengthHeader = request.headers.get("Content-Length");
  const size = Number(lengthHeader);
  if (!lengthHeader || !/^\d+$/.test(lengthHeader) || size < 1 || !request.body) throw error(411, "length_required");
  if (!Number.isSafeInteger(size) || size > maxFileBytes) throw error(413, "file_too_large");

  const previous = await DB.prepare(`SELECT object_key FROM sync_originals
    WHERE account_id = ? AND book_id = ? AND state = 'deleting' AND started_at = 0`).bind(accountId, book.id).first();
  if (previous) await removeObject(env, previous).catch(() => {});

  const objectKey = `${accountId}/${crypto.randomUUID()}`;
  const reservation = await DB.prepare(`INSERT INTO sync_originals (account_id, book_id, object_key, size, state, started_at)
    SELECT ?, ?, ?, ?, 'uploading', ? WHERE EXISTS (${sameBook})
      AND EXISTS (SELECT 1 FROM devices WHERE account_id = ? AND id = ? AND revoked_at IS NULL)
      AND (SELECT COALESCE(SUM(size), 0) FROM sync_originals WHERE account_id = ?) + ? <= ?
    ON CONFLICT DO NOTHING`)
    .bind(accountId, book.id, objectKey, size, Date.now(), ...bookBinding, accountId, deviceId, accountId, size, maxAccountBytes).run();
  if (!reservation.meta.changes) {
    const current = await DB.prepare(sameBook).bind(...bookBinding).first();
    if (!current) throw error(409, "book_replaced");
    const existing = await DB.prepare("SELECT state FROM sync_originals WHERE account_id = ? AND book_id = ?")
      .bind(accountId, book.id).first();
    if (existing?.state === "ready") return json({ book: asBook(await DB.prepare(sameBook).bind(...bookBinding).first() ?? current) });
    throw error(409, existing ? "upload_in_progress" : "quota_exceeded");
  }

  try {
    const stream = new FixedLengthStream(size);
    const stopped = new AbortController();
    const uploaded = await Promise.allSettled([
      request.body.pipeTo(stream.writable, { signal: AbortSignal.any([stopped.signal, AbortSignal.timeout(uploadBodyTimeout)]) }),
      ORIGINALS.put(objectKey, stream.readable, { sha256: value.sha256 }).catch((cause) => {
        stopped.abort(cause);
        throw cause;
      }),
    ]);
    if (uploaded.some((result) => result.status === "rejected")) {
      if (/checksum|sha256|digest/i.test(String(uploaded[1].reason?.message)) ||
          (uploaded[0].status === "rejected" && !stopped.signal.aborted)) {
        throw error(422, "file_mismatch");
      }
      throw error(503, "upload_unavailable");
    }

    const ready = `EXISTS (SELECT 1 FROM sync_originals WHERE object_key = ? AND state = 'ready')`;
    const [changed, , , latest] = await DB.batch([
      DB.prepare(`UPDATE sync_originals SET state = 'ready' WHERE object_key = ? AND state = 'uploading'
        AND EXISTS (${sameBook})
        AND EXISTS (SELECT 1 FROM devices WHERE account_id = ? AND id = ? AND revoked_at IS NULL)`)
        .bind(objectKey, ...bookBinding, accountId, deviceId),
      DB.prepare(`UPDATE sync_records SET rev = rev + 1, payload = json_set(payload, '$.hasOriginal', json('true'))
        WHERE account_id = ? AND kind = 'book' AND id = ? AND deleted = 0 AND ${ready}`).bind(accountId, book.id, objectKey),
      bookEvent(DB, accountId, book.id, ready, [objectKey]),
      DB.prepare(visibleBook).bind(accountId, book.id),
    ]);
    if (!changed.meta.changes || !latest.results.length) throw error(409, "upload_cancelled");
    return json({ book: asBook(latest.results[0]) });
  } catch (cause) {
    await DB.prepare("UPDATE sync_originals SET state = 'deleting', started_at = 0 WHERE object_key = ? AND state != 'ready'")
      .bind(objectKey).run();
    const reservation = await DB.prepare("SELECT object_key, state FROM sync_originals WHERE object_key = ?")
      .bind(objectKey).first();
    if (reservation?.state === "deleting") await removeObject(env, reservation).catch(() => {});
    if (!reservation) await ORIGINALS.delete(objectKey).catch(() => {});
    throw cause;
  }
}

async function download(env, who, book) {
  const record = await env.DB.prepare("SELECT * FROM sync_originals WHERE account_id = ? AND book_id = ? AND state = 'ready'")
    .bind(who.accountId, book.id).first();
  if (!record) throw error(404, "not_found");
  const original = await env.ORIGINALS.get(record.object_key);
  if (!original) throw error(404, "not_found");

  const { title, format, sha256 } = asBook(book);
  const safeTitle = title.replace(/[/\\\u0000-\u001f\u007f]/g, "_").toWellFormed();
  const fileName = encodeURIComponent(`${safeTitle}.${format}`).replace(/['()*]/g, (character) =>
    `%${character.charCodeAt(0).toString(16).toUpperCase()}`);
  return new Response(original.body, { headers: {
    "Content-Type": "application/octet-stream",
    "Content-Disposition": `attachment; filename="book.${format}"; filename*=UTF-8''${fileName}`,
    "Content-Length": String(original.size),
    "Cache-Control": "private, no-store",
    "X-Content-Type-Options": "nosniff",
    "X-Content-SHA256": sha256,
  } });
}

async function deleteOriginal(env, who, book) {
  const { DB } = env;
  const { accountId, deviceId } = who;
  const bookBinding = [accountId, book.id, asBook(book).restoredAtRev ?? 0];
  const record = await DB.prepare("SELECT * FROM sync_originals WHERE account_id = ? AND book_id = ?")
    .bind(accountId, book.id).first();
  if (!record) return json({ book: asBook(book) });
  if (record.state === "uploading") throw error(409, "upload_in_progress");
  if (record.state === "ready") {
    const queued = `EXISTS (SELECT 1 FROM sync_originals WHERE object_key = ? AND state = 'deleting')`;
    await DB.batch([
      DB.prepare(`UPDATE sync_originals SET state = 'deleting', started_at = 0 WHERE object_key = ? AND state = 'ready'
        AND EXISTS (${sameBook} AND r.rev = ?)
        AND EXISTS (SELECT 1 FROM devices d JOIN accounts a ON a.id = d.account_id
          WHERE d.id = ? AND a.id = ? AND a.state = 'active' AND d.revoked_at IS NULL)`)
        .bind(record.object_key, ...bookBinding, book.rev, deviceId, accountId),
      DB.prepare(`UPDATE sync_records SET rev = rev + 1, payload = json_set(payload, '$.hasOriginal', json('false'))
        WHERE account_id = ? AND kind = 'book' AND id = ? AND deleted = 0
          AND json_extract(payload, '$.hasOriginal') = 1 AND ${queued}`).bind(accountId, book.id, record.object_key),
      bookEvent(DB, accountId, book.id, `${queued} AND changes() > 0`, [record.object_key]),
    ]);
  }
  const queued = await DB.prepare("SELECT * FROM sync_originals WHERE object_key = ? AND state = 'deleting'")
    .bind(record.object_key).first();
  if (queued && queued.started_at === 0) await removeObject(env, queued).catch(() => {});
  const latest = await DB.prepare(sameBook).bind(...bookBinding).first();
  if (!latest || asBook(latest).hasOriginal) throw error(409, "book_replaced");
  return json({ book: asBook(latest) });
}

export async function handleOriginal(request, env, who, path) {
  const match = /^\/api\/v1\/books\/([^/]+)\/original(?:\/revisions\/([1-9]\d*))?$/.exec(path);
  if (!match) return null;
  let bookId;
  try { bookId = decodeURIComponent(match[1]); } catch { throw error(400, "invalid_request"); }
  if (!isBookId(bookId)) throw error(404, "not_found");
  const book = await env.DB.prepare(visibleBook).bind(who.accountId, bookId).first();
  if (!book) throw error(404, "not_found");
  if (match[2]) {
    if (request.method !== "DELETE") throw error(405, "method_not_allowed");
    if (String(book.rev) !== match[2] || !asBook(book).hasOriginal) throw error(409, "book_replaced");
  }
  if (request.method === "PUT") return upload(request, env, who, book);
  if (request.method === "GET") return download(env, who, book);
  if (request.method === "DELETE") return deleteOriginal(env, who, book);
  throw error(405, "method_not_allowed");
}

export async function cleanOriginals(env, accountId) {
  const cutoff = Date.now() - uploadTimeout;
  const { results } = await env.DB.prepare(`UPDATE sync_originals SET state = 'deleting'
    WHERE object_key IN (SELECT object_key FROM sync_originals WHERE state IN ('uploading', 'deleting')
      AND started_at <= ? AND (? IS NULL OR account_id = ?) ORDER BY started_at LIMIT 20)
    RETURNING object_key`).bind(cutoff, accountId ?? null, accountId ?? null).all();
  for (const row of results) await removeObject(env, row).catch(() => {});
  await env.DB.prepare(`DELETE FROM accounts WHERE state = 'deleting' AND (? IS NULL OR id = ?)
    AND NOT EXISTS (SELECT 1 FROM sync_originals WHERE sync_originals.account_id = accounts.id)`)
    .bind(accountId ?? null, accountId ?? null).run();
}
