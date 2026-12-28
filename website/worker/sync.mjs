import { error, json, readJson } from "./http.mjs";

const bookIdPattern = /^(txt|epub|pdf):[a-f0-9]{64}$/;
const idPattern = /^[A-Za-z0-9][A-Za-z0-9_-]{0,95}$/;
const kinds = { book: "books", progress: "progress", bookmark: "bookmarks", conflict: "conflicts" };
const supported = new Set([
  "book.upsert", "book.delete", "book.restore", "progress.set", "progress.resolve", "progress.archive", "bookmark.upsert", "bookmark.delete",
]);
const activeSession = `EXISTS (
  SELECT 1 FROM accounts a JOIN devices d ON d.account_id = a.id
  WHERE a.id = ? AND a.state = 'active' AND d.id = ? AND d.revoked_at IS NULL
)`;

export const isBookId = (value) => typeof value === "string" && bookIdPattern.test(value);
const isId = (value) => typeof value === "string" && idPattern.test(value);
const isObject = (value) => value !== null && typeof value === "object" && !Array.isArray(value);
const integer = (value, min = 0) => Number.isSafeInteger(value) && value >= min;
const isResolution = (action) => action === "resolve" || action === "archive";
const shortText = (value, max = 240) => typeof value === "string" && value.length <= max;

function anchorFor(format, anchor) {
  if (!isObject(anchor) || anchor.type !== format) return null;
  if (format === "txt" && integer(anchor.offset) && typeof anchor.encoding === "string" &&
      /^[A-Za-z0-9_.-]{1,48}$/.test(anchor.encoding)) {
    return { type: format, offset: anchor.offset, encoding: anchor.encoding.toLowerCase() };
  }
  if (format === "epub" && integer(anchor.chapter) && integer(anchor.offset) &&
      (anchor.context === undefined || shortText(anchor.context))) {
    return { type: format, chapter: anchor.chapter, offset: anchor.offset,
      ...(anchor.context ? { context: anchor.context } : {}) };
  }
  if (format === "pdf" && integer(anchor.page, 1)) return { type: format, page: anchor.page };
  return null;
}

function normalize(op) {
  if (!isObject(op) || !isId(op.opId) || !supported.has(op.type) || !integer(op.baseRev)) return null;
  const [kind, action] = op.type.split(".");
  const value = op.value;
  const id = op.id;
  if (kind === "bookmark" ? !isId(id) : !isBookId(id)) return null;
  if (op.restoredAtRev !== undefined && (kind === "book" || !integer(op.restoredAtRev, 1))) return null;
  const restoration = op.restoredAtRev === undefined ? {} : { restoredAtRev: op.restoredAtRev };
  if (action === "delete") return { id, kind, action, baseRev: op.baseRev, opId: op.opId, ...restoration };
  if (!isObject(value)) return null;

  const bookId = kind === "bookmark" ? value.bookId : id;
  if (!isBookId(bookId)) return null;
  const [format, sha256] = bookId.split(":");
  let payload;
  if (kind === "book") {
    if (value.format !== format || value.sha256 !== sha256 || !shortText(value.title) || !value.title.trim() ||
        (value.author !== undefined && !shortText(value.author))) return null;
    payload = { format, sha256, title: value.title.trim(), author: value.author?.trim() ?? "" };
  } else if (isResolution(action)) {
    if (action === "archive" && (value.candidateId !== null || !integer(value.candidateCount, 1))) return null;
    if (value.candidateId !== null && !isId(value.candidateId)) return null;
    payload = { candidateId: value.candidateId };
    if (value.candidateCount !== undefined) {
      if (!integer(value.candidateCount, 1)) return null;
      payload.candidateCount = value.candidateCount;
    }
  } else {
    if (kind === "progress" && value.bookId !== id) return null;
    const anchor = anchorFor(format, value.anchor);
    if (!anchor) return null;
    payload = { anchor };
    if (kind === "bookmark") {
      if (!shortText(value.label)) return null;
      payload.label = value.label.trim();
    } else if (value.percent !== undefined) {
      if (!Number.isFinite(value.percent) || value.percent < 0 || value.percent > 100) return null;
      payload.percent = value.percent;
    }
  }
  return { id, kind, action, bookId, baseRev: op.baseRev, opId: op.opId, payload, ...restoration };
}

function entity(row) {
  if (!row || row.deleted) return null;
  return { ...JSON.parse(row.payload), id: row.id, bookId: row.book_id, rev: row.rev };
}

export function nextEvent(db, accountId, kind, id, content, where, params = []) {
  return db.prepare(`INSERT INTO sync_events (account_id, seq, kind, id, entity)
    SELECT ?, (SELECT COALESCE(MAX(seq), 0) + 1 FROM sync_events WHERE account_id = ?), ?, ?, ?
    WHERE ${where}`).bind(accountId, accountId, kind, id, content === null ? null : JSON.stringify(content), ...params);
}

export async function snapshot(db, accountId) {
  const [records, cursor] = await db.batch([
    db.prepare(`SELECT r.* FROM sync_records r
      JOIN sync_records b ON b.account_id = r.account_id AND b.kind = 'book' AND b.id = r.book_id AND b.deleted = 0
      WHERE r.account_id = ? AND r.deleted = 0 ORDER BY r.kind, r.id`).bind(accountId),
    db.prepare("SELECT COALESCE(MAX(seq), 0) AS cursor FROM sync_events WHERE account_id = ?").bind(accountId),
  ]);
  const output = { books: [], progress: [], bookmarks: [], conflicts: [], cursor: cursor.results[0].cursor };
  for (const record of records.results) output[kinds[record.kind]].push(entity(record));
  return output;
}

async function pull(env, accountId, request) {
  const cursor = new URL(request.url).searchParams.get("cursor") ?? "0";
  if (!/^\d+$/.test(cursor) || !integer(Number(cursor))) throw error(400, "invalid_cursor");
  const { results } = await env.DB.prepare(`SELECT seq, kind, id, entity FROM sync_events
    WHERE account_id = ? AND seq > ? ORDER BY seq LIMIT 101`).bind(accountId, Number(cursor)).all();
  const hasMore = results.length > 100;
  const rows = results.slice(0, 100);
  return { changes: rows.map((row) => ({
    kind: row.kind, id: row.id, entity: row.entity === null ? null : JSON.parse(row.entity),
  })), cursor: rows.at(-1)?.seq ?? Number(cursor), hasMore };
}

async function operationContext(db, who, op) {
  const [row, saved, device, ...related] = await db.batch([
    db.prepare("SELECT * FROM sync_records WHERE account_id = ? AND kind = ? AND id = ?").bind(who.accountId, op.kind, op.id),
    db.prepare("SELECT * FROM sync_receipts WHERE account_id = ? AND op_id = ?").bind(who.accountId, op.opId),
    db.prepare("SELECT name FROM devices WHERE account_id = ? AND id = ?").bind(who.accountId, who.deviceId),
    ...(op.kind === "book" ? [] : [db.prepare(`SELECT b.* FROM sync_records b WHERE b.account_id = ? AND b.kind = 'book' AND b.id =
      COALESCE(?, (SELECT book_id FROM sync_records WHERE account_id = ? AND kind = 'bookmark' AND id = ?))`)
      .bind(who.accountId, op.bookId ?? null, who.accountId, op.id)]),
    ...(isResolution(op.action) ? [db.prepare(`SELECT * FROM sync_records
      WHERE account_id = ? AND kind = 'conflict' AND book_id = ? AND deleted = 0`).bind(who.accountId, op.bookId)] : []),
  ]);
  return { row: row.results[0], saved: saved.results[0], deviceName: device.results[0]?.name,
    book: related[0]?.results[0], conflicts: related[1]?.results ?? [] };
}

function progressContent(payload) {
  return { anchor: anchorFor(payload.anchor.type, payload.anchor) ?? payload.anchor,
    ...(payload.percent === undefined ? {} : { percent: payload.percent }) };
}

function progressOrigin(device, timestamp) {
  return {
    ...(typeof device === "string" && device.trim() ? { lastReadingDevice: device } : {}),
    ...(integer(timestamp, 1) ? { lastReadingAt: timestamp } : {}),
  };
}

function planOperation(op, { row, book, deviceName, conflicts }) {
  const result = { opId: op.opId, status: "applied" };
  const current = entity(row);
  const rev = row?.rev ?? 0;
  const bookId = op.bookId ?? row?.book_id ?? op.id;
  const done = (status, code) => ({ ...result, status, ...(code ? { code } : {}), rev, entity: current });
  if (op.kind !== "book" && (!book || book.deleted)) return { result: done("rejected", "book_missing") };
  if (book && JSON.parse(book.payload).restoredAtRev !== op.restoredAtRev) {
    return { result: done("rejected", "book_replaced") };
  }
  if (op.action === "restore" && !row?.deleted) return { result: done("rejected", row ? "record_exists" : "book_missing") };
  if (row && row.book_id !== bookId) return { result: done("rejected", "book_mismatch") };
  const bookmarkHistory = () => ({ kind: "bookmark", accepted: current ?? { id: row.id, bookId, rev, deleted: true },
    incoming: { id: op.id, bookId, baseRev: op.baseRev, action: op.action, ...(op.payload ?? {}),
      deviceName: deviceName ?? "" }, archivedAt: Date.now() });
  if (row?.deleted && op.action !== "restore") {
    const history = op.kind === "bookmark" && op.action === "upsert" && op.baseRev < rev ? bookmarkHistory() : undefined;
    return { result: done(op.action === "delete" ? "unchanged" : "rejected", "record_deleted"), history };
  }
  if (op.action === "delete" && !row) return { result: done("unchanged") };

  let payload = op.payload;
  if (op.kind === "book" && payload) {
    const restoredAtRev = op.action === "restore" ? rev + 1 : current?.restoredAtRev;
    payload = { ...payload, hasOriginal: current?.hasOriginal ?? false, ...(restoredAtRev ? { restoredAtRev } : {}) };
  }
  // Device and time are server-owned metadata. The same anchor and percent
  // are still a no-op even when another client retries or reads the record.
  const comparable = op.kind === "progress" && op.action === "set" && current
    ? JSON.stringify(progressContent(current)) : row?.payload;
  if (!isResolution(op.action) && row && JSON.stringify(payload) === comparable) return { result: done("unchanged") };

  if (rev !== op.baseRev) {
    if (op.kind !== "progress" || op.action !== "set" || !current || op.baseRev > rev) {
      const history = op.kind === "bookmark" && current && op.baseRev < rev ? bookmarkHistory() : undefined;
      return { result: done("conflict", "stale_revision"), history };
    }
    const candidate = { ...payload, deviceName: deviceName ?? "", createdAt: Date.now() };
    return {
      result: done("conflict", "progress_conflict"),
      writes: [{ kind: "conflict", id: op.opId, bookId, rev: 1, payload: candidate }],
    };
  }

  let writes = [];
  let history;
  if (isResolution(op.action)) {
    const selected = conflicts.find((candidate) => candidate.id === payload.candidateId);
    if (!current || !conflicts.length || (payload.candidateId !== null && !selected)) {
      return { result: done("conflict", "candidate_missing") };
    }
    // Candidates are append-only until a resolution advances progress.rev or the book is replaced.
    if (payload.candidateCount !== undefined && conflicts.length !== payload.candidateCount) {
      return { result: done("conflict", "candidates_changed") };
    }
    const source = selected ? JSON.parse(selected.payload) : JSON.parse(row.payload);
    payload = { ...progressContent(source), ...progressOrigin(
      selected ? source.deviceName : source.lastReadingDevice,
      selected ? source.createdAt : source.lastReadingAt) };
    history = { kind: "progress", accepted: current, candidates: conflicts.map(entity), selectedCandidateId: op.payload.candidateId,
      archivedAt: Date.now() };
    writes = conflicts.map((candidate) => ({ kind: "conflict", id: candidate.id, bookId,
      rev: candidate.rev + 1, payload: {}, deleted: true }));
  }

  if (op.kind === "progress" && op.action === "set") {
    payload = { ...payload, ...progressOrigin(deviceName, Date.now()) };
  }
  const deleted = op.action === "delete";
  writes.unshift({ kind: op.kind, id: op.id, bookId, rev: rev + 1, payload: deleted ? {} : payload, deleted });
  return { result: { ...result, rev: rev + 1,
    entity: deleted ? null : { ...payload, id: op.id, bookId, rev: rev + 1 } }, writes, history };
}

function commitOperation(db, who, op, requestHash, context, plan) {
  const { accountId, deviceId } = who;
  const nonce = crypto.randomUUID();
  const guard = `EXISTS (SELECT 1 FROM sync_receipts WHERE account_id = ? AND op_id = ? AND nonce = ?)`;
  const gate = [accountId, op.opId, nonce];
  const conditions = [activeSession,
    `COALESCE((SELECT rev FROM sync_records WHERE account_id = ? AND kind = ? AND id = ?), 0) = ?`];
  const values = [accountId, deviceId, accountId, op.kind, op.id, context.row?.rev ?? 0];
  if (context.book) {
    conditions.push(`EXISTS (SELECT 1 FROM sync_records WHERE account_id = ? AND kind = 'book' AND id = ? AND rev = ?)`);
    values.push(accountId, context.book.id, context.book.rev);
  }
  if (isResolution(op.action) && plan.history) {
    // A stale progress.set can add a candidate without advancing progress.rev between the read and this batch.
    conditions.push(`(SELECT COUNT(*) FROM sync_records WHERE account_id = ? AND kind = 'conflict'
      AND book_id = ? AND deleted = 0) = ?`);
    values.push(accountId, op.bookId, context.conflicts.length);
  }
  const statements = [db.prepare(`INSERT INTO sync_receipts (account_id, op_id, request_hash, nonce, result)
    SELECT ?, ?, ?, ?, ? WHERE ${conditions.join(" AND ")} ON CONFLICT DO NOTHING`)
    .bind(accountId, op.opId, requestHash, nonce, JSON.stringify(plan.result), ...values)];

  if (plan.history) {
    statements.push(db.prepare(`INSERT INTO sync_conflict_history (account_id, book_id, op_id, archived_at, payload)
      SELECT ?, ?, ?, ?, ? WHERE ${guard}`)
      .bind(accountId, op.bookId ?? context.row.book_id, op.opId, plan.history.archivedAt, JSON.stringify(plan.history), ...gate));
  }
  for (const write of plan.writes ?? []) {
    const { kind, id, bookId, rev, payload, deleted } = write;
    statements.push(db.prepare(`INSERT INTO sync_records (account_id, kind, id, book_id, rev, deleted, payload)
      SELECT ?, ?, ?, ?, ?, ?, ? WHERE ${guard} ON CONFLICT(account_id, kind, id) DO UPDATE SET
      rev = excluded.rev, deleted = excluded.deleted, payload = excluded.payload`)
      .bind(accountId, kind, id, bookId, rev, deleted ? 1 : 0, JSON.stringify(payload), ...gate));
    statements.push(nextEvent(db, accountId, kind, id, deleted ? null : { ...payload, id, bookId, rev }, guard, gate));
  }
  if (op.kind === "book" && op.action === "delete" && plan.result.status === "applied") {
    statements.push(db.prepare(`DELETE FROM sync_conflict_history WHERE account_id = ? AND book_id = ? AND ${guard}`)
      .bind(accountId, op.id, ...gate));
    statements.push(db.prepare(`UPDATE sync_records SET deleted = 1, rev = rev + 1, payload = '{}'
      WHERE account_id = ? AND book_id = ? AND kind <> 'book' AND deleted = 0 AND ${guard}`).bind(accountId, op.id, ...gate));
    statements.push(db.prepare(`UPDATE sync_originals SET state = 'deleting', started_at = CASE WHEN state = 'ready' THEN 0 ELSE started_at END
      WHERE account_id = ? AND book_id = ? AND ${guard}`)
      .bind(accountId, op.id, ...gate));
  }
  if (op.kind === "book" && op.action === "restore" && plan.result.status === "applied") {
    statements.push(db.prepare(`DELETE FROM sync_records
      WHERE account_id = ? AND book_id = ? AND kind <> 'book' AND ${guard}`).bind(accountId, op.id, ...gate));
  }
  return db.batch(statements).then(([receipt]) => receipt.meta.changes === 1);
}

async function push(request, env, who) {
  const body = await readJson(request);
  if (!Array.isArray(body?.operations) || body.operations.length < 1 || body.operations.length > 20) {
    throw error(400, "invalid_request");
  }

  const results = [];
  let batches = 0;
  for (const raw of body.operations) {
    const op = normalize(raw);
    if (!op) {
      results.push({ opId: isId(raw?.opId) ? raw.opId : null, status: "rejected", code: "invalid_operation" });
      continue;
    }
    const hash = new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(JSON.stringify(op))));
    const requestHash = Array.from(hash, (byte) => byte.toString(16).padStart(2, "0")).join("");
    let result;
    for (let attempt = 0; attempt < 4 && !result && batches < 44; attempt++) {
      batches++;
      const context = await operationContext(env.DB, who, op);
      if (context.saved) {
        result = context.saved.request_hash === requestHash ? JSON.parse(context.saved.result) :
          { opId: op.opId, status: "rejected", code: "operation_id_reused" };
        continue;
      }
      const plan = planOperation(op, context);
      batches++;
      if (await commitOperation(env.DB, who, op, requestHash, context, plan)) result = plan.result;
    }
    results.push(result ?? { opId: op.opId, status: "rejected", code: "retry_later" });
  }
  return { results };
}

async function conflictHistory(db, accountId, request) {
  const query = new URL(request.url).searchParams;
  const bookId = query.get("bookId");
  const after = query.get("after") ?? "";
  if (!isBookId(bookId) || (after && !isId(after))) throw error(400, "invalid_history_query");
  const { results } = await db.prepare(`SELECT h.op_id, h.payload FROM sync_conflict_history h
    JOIN sync_records b ON b.account_id = h.account_id AND b.kind = 'book' AND b.id = h.book_id AND b.deleted = 0
    WHERE h.account_id = ? AND h.book_id = ? AND h.op_id > ? ORDER BY h.op_id LIMIT 101`)
    .bind(accountId, bookId, after).all();
  const rows = results.slice(0, 100);
  return { entries: rows.map(row => ({ id: row.op_id, ...JSON.parse(row.payload) })),
    cursor: rows.at(-1)?.op_id ?? after, hasMore: results.length > 100 };
}

export async function handleSync(request, env, who, path) {
  if (path === "/api/v1/sync/conflict-history" && request.method === "GET") {
    return json(await conflictHistory(env.DB, who.accountId, request));
  }
  if (path === "/api/v1/sync/snapshot" && request.method === "GET") return json(await snapshot(env.DB, who.accountId));
  if (path === "/api/v1/sync/pull" && request.method === "GET") return json(await pull(env, who.accountId, request));
  if (path === "/api/v1/sync/push" && request.method === "POST") return json(await push(request, env, who));
  if (["/api/v1/sync/snapshot", "/api/v1/sync/pull", "/api/v1/sync/push", "/api/v1/sync/conflict-history"].includes(path)) {
    throw error(405, "method_not_allowed");
  }
  return null;
}
