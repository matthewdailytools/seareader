import assert from "node:assert/strict";
import { createHash, randomBytes } from "node:crypto";
import { readdir, readFile } from "node:fs/promises";
import { createRequire } from "node:module";
import { join, resolve } from "node:path";
import test from "node:test";
import { fileURLToPath } from "node:url";
import { handleOriginal } from "../worker/originals.mjs";
import { previewReadingData } from "../src/account-client.mjs";

const { Miniflare, convertV4MiniflareOptions } = createRequire(resolve("package.json"))("miniflare");
const origin = "https://seareader.test";
const source = fileURLToPath(new URL("../worker/", import.meta.url));
const fixtureBook = Buffer.from("The light on the headland turned toward the harbor.\n");
const sha256 = (bytes) => createHash("sha256").update(bytes).digest("hex");
const digest = sha256(fixtureBook);
const bookId = `txt:${digest}`;
const originalPath = `/api/v1/books/${encodeURIComponent(bookId)}/original`;
const anchor = (offset) => ({ type: "txt", encoding: "utf-8", offset });
const operation = (type, id, opId, baseRev, value) => ({ type, id, opId, baseRev, value });
const book = (opId, title = "Harbor Notes") => operation("book.upsert", bookId, opId, 0,
  { format: "txt", sha256: digest, title });
const progress = (opId, baseRev, offset) => operation("progress.set", bookId, opId, baseRev,
  { bookId, anchor: anchor(offset) });
const bookmark = (opId, baseRev = 0) => operation("bookmark.upsert", "chapter-mark", opId, baseRev,
  { bookId, anchor: anchor(8), label: "The light" });

const testWorker = `
import { authenticate } from "./auth.mjs";
import { HttpError, json } from "./http.mjs";
import { handleOriginal } from "./originals.mjs";
import { handleSync } from "./sync.mjs";

export default {
  async fetch(request, env) {
    const identity = await authenticate(request, env);
    if (!identity) return json({ error: "unauthenticated" }, 401);
    try {
      const url = new URL(request.url);
      const path = url.pathname;
      const storageEnv = url.searchParams.has("expired-reservation") ? { ...env, ORIGINALS: {
        async put(key, stream, options) {
          const object = await env.ORIGINALS.put(key, stream, options);
          await env.DB.prepare("DELETE FROM sync_originals WHERE object_key = ?").bind(key).run();
          return object;
        },
        delete(key) { return env.ORIGINALS.delete(key); },
      } } : env;
      return await handleSync(request, env, identity, path) ??
        await handleOriginal(request, storageEnv, identity, path) ?? json({ error: "not_found" }, 404);
    } catch (error) {
      if (!(error instanceof HttpError)) throw error;
      return json({ error: error.message }, error.status);
    }
  },
};`;

async function fixture(t) {
  const worker = new Miniflare(convertV4MiniflareOptions({
    modulesRoot: source,
    modules: [
      { type: "ESModule", path: join(source, "sync-test-entry.mjs"), contents: testWorker },
      ...(await readdir(source)).filter((file) => file.endsWith(".mjs"))
        .map((file) => ({ type: "ESModule", path: join(source, file) })),
    ],
    compatibilityDate: "2026-12-10",
    d1Databases: { DB: "seareader-sync-test" },
    r2Buckets: { ORIGINALS: "seareader-originals-test" },
  }));
  t.after(() => worker.dispose());
  const DB = await worker.getD1Database("DB");
  const ORIGINALS = await worker.getR2Bucket("ORIGINALS");
  const files = (await readdir(new URL("../migrations/", import.meta.url))).filter((file) => file.endsWith(".sql")).sort();
  const migrations = await Promise.all(files.map((file) =>
    readFile(new URL(`../migrations/${file}`, import.meta.url), "utf8")));
  await DB.batch(migrations.join("\n").split(";").map((statement) => statement.trim())
    .filter(Boolean).map((statement) => DB.prepare(statement)));

  const now = Date.now();
  await DB.batch([
    DB.prepare("INSERT INTO accounts (id, email, created_at) VALUES (?, ?, ?)").bind("reader", "reader@example.test", now),
    DB.prepare("INSERT INTO accounts (id, email, created_at) VALUES (?, ?, ?)").bind("other", "other@example.test", now),
  ]);

  async function device(accountId, deviceId, name) {
    const token = randomBytes(32).toString("hex");
    await DB.prepare(`INSERT INTO devices (id, account_id, name, session_hash, created_at, last_seen_at, expires_at)
      VALUES (?, ?, ?, ?, ?, ?, ?)`).bind(deviceId, accountId, name, sha256(token), now, now, now + 60_000).run();

    const call = (path, options = {}) => worker.dispatchFetch(`${origin}${path}`, {
      ...options,
      headers: { Cookie: `__Host-seareader=${token}`, Origin: origin, ...options.headers },
    });
    const read = async (path, options) => {
      const response = await call(path, options);
      assert.equal(response.status, 200, `${path}: ${await response.clone().text()}`);
      assert.match(response.headers.get("Cache-Control"), /no-store/);
      return response.json();
    };
    return {
      accountId, deviceId, name, call,
      snapshot: () => read("/api/v1/sync/snapshot"),
      pull: (cursor) => read(`/api/v1/sync/pull?cursor=${cursor}`),
      push: async (...operations) => (await read("/api/v1/sync/push", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ operations }),
      })).results,
    };
  }

  const [laptop, tablet, other] = await Promise.all([
    device("reader", "laptop", "Laptop"), device("reader", "tablet", "Tablet"), device("other", "other-phone", "Phone"),
  ]);
  return { DB, ORIGINALS, device, laptop, tablet, other };
}

test("devices share a snapshot and ordered deltas without sharing data across accounts", async (t) => {
  const { laptop, tablet, other } = await fixture(t);
  const empty = { books: [], progress: [], bookmarks: [], conflicts: [], cursor: 0 };
  assert.deepEqual(await tablet.snapshot(), empty);
  const operations = [book("add-book"), progress("save-position", 0, 4), bookmark("save-bookmark")];
  const receipts = await laptop.push(...operations);
  assert.deepEqual(receipts.map(({ status, rev }) => [status, rev]), [["applied", 1], ["applied", 1], ["applied", 1]]);

  const fromStart = await tablet.pull(0);
  assert.deepEqual(fromStart.changes, ["book", "progress", "bookmark"].map((kind, i) =>
    ({ kind, id: receipts[i].entity.id, entity: receipts[i].entity })));
  assert.equal(fromStart.cursor, 3);
  assert.equal(fromStart.hasMore, false);
  assert.deepEqual(await tablet.snapshot(), {
    books: [receipts[0].entity], progress: [receipts[1].entity], bookmarks: [receipts[2].entity], conflicts: [], cursor: 3,
  });

  const replay = await tablet.push(...operations);
  assert.deepEqual(replay, receipts);
  const [changedReplay] = await tablet.push(book("add-book", "A different title"));
  assert.deepEqual(changedReplay, { opId: "add-book", status: "rejected", code: "operation_id_reused" });
  assert.deepEqual(await tablet.pull(fromStart.cursor), { changes: [], hasMore: false, cursor: 3 });

  assert.deepEqual(await other.snapshot(), empty);
  assert.deepEqual(await other.pull(0), { changes: [], hasMore: false, cursor: 0 });
  const [separateBook] = await other.push(book("add-book", "Same file, other library"));
  assert.equal(separateBook.status, "applied");
  assert.equal((await other.snapshot()).books[0].title, "Same file, other library");
  assert.equal((await laptop.snapshot()).books[0].title, "Harbor Notes");
});

test("offline updates for same-title editions stay isolated across file digests and accounts", async (t) => {
  const { laptop, tablet, other } = await fixture(t);
  const secondDigest = sha256("A different edition of Harbor Notes.\n");
  const secondId = `txt:${secondDigest}`;
  const secondBook = operation("book.upsert", secondId, "add-edition", 0,
    { format: "txt", sha256: secondDigest, title: "Harbor Notes" });
  await laptop.push(book("first-edition"), secondBook);
  await other.push(secondBook);

  // Queue independently edited positions while both sessions are offline.
  const firstEdit = progress("queued-first", 0, 8);
  const secondEdit = operation("progress.set", secondId, "queued-second", 0,
    { bookId: secondId, anchor: anchor(16) });
  const firstMark = operation("bookmark.upsert", "first-mark", "queued-mark", 0,
    { bookId, anchor: anchor(8), label: "First edition" });
  const secondMark = operation("bookmark.upsert", "second-mark", "queued-other-mark", 0,
    { bookId: secondId, anchor: anchor(16), label: "Second edition" });

  const before = await other.snapshot();
  const rejected = await other.push(firstEdit, firstMark);
  assert.deepEqual(rejected.map(({ status, code }) => [status, code]),
    [["rejected", "book_missing"], ["rejected", "book_missing"]]);
  assert.deepEqual(await other.snapshot(), before);

  const otherReceipts = await other.push(secondEdit, secondMark);
  const firstReceipts = await laptop.push(firstEdit, firstMark);
  assert.ok([...otherReceipts, ...firstReceipts].every(({ status }) => status === "applied"));
  assert.deepEqual(await laptop.push(firstEdit, firstMark), firstReceipts);
  assert.deepEqual(await other.push(secondEdit, secondMark), otherReceipts);

  const original = await tablet.snapshot();
  const replacement = await other.snapshot();
  assert.deepEqual(original.books.map(({ id }) => id).sort(), [bookId, secondId].sort());
  assert.deepEqual(original.progress, [firstReceipts[0].entity]);
  assert.deepEqual(original.bookmarks, [firstReceipts[1].entity]);
  assert.deepEqual(replacement.books.map(({ id }) => id), [secondId]);
  assert.deepEqual(replacement.progress, [otherReceipts[0].entity]);
  assert.deepEqual(replacement.bookmarks, [otherReceipts[1].entity]);
});

test("vertical EPUB bookmarks with 239 shared UTF-16 units stay distinct through import, sync and deletion", async (t) => {
  const { laptop, tablet } = await fixture(t);
  // Match cloud-vertical.epub from native/tests/FormatFeed/mobile_fixtures.py.
  const hash = "7b3919da88b720cb4cc8f86ee7eaf61379b7bec10251cdbba27c1c2a19f586c7";
  const prefix = "海港潮汐月".repeat(19) + "🐋" + "港灣한글日本語العربيةHarbor".repeat(8).slice(0, 142);
  assert.equal(prefix.length, 239);
  const quotes = [prefix + "甲", prefix + "乙"];
  const preview = previewReadingData({
    schema: "seareader.windows.reading-data", version: 1,
    books: [{ id: hash, format: "epub", title: "Cloud Vertical" }],
    nativeEpubPositions: [], readingPositions: [], annotations: [],
    bookmarks: quotes.map((context) => ({
      bookId: hash, position: "native-epub:" + JSON.stringify({ chapter: 0, offset: 1, context }),
    })),
  });
  assert.equal(preview.skipped, 0);
  assert.equal(preview.records, 2);
  const [entry] = preview.books;
  const marks = [...entry.bookmarks].map(([key, value], index) =>
    operation("bookmark.upsert", sha256(JSON.stringify([entry.id, key])).slice(0, 32), "vertical-" + index, 0, value));
  assert.equal(marks[1].id, "a5c1210ebf29fc3062ca7e3cf64d2c71");
  const receipts = await laptop.push(operation("book.upsert", entry.id, "add-vertical", 0, entry.book), ...marks);
  assert.deepEqual(receipts.map(({ status }) => status), ["applied", "applied", "applied"]);
  const received = await tablet.snapshot();
  assert.equal(received.bookmarks.length, 2);
  for (const [index, mark] of marks.entries()) {
    assert.equal(received.bookmarks.find(({ id }) => id === mark.id).anchor.context, quotes[index]);
  }
  await tablet.push(operation("bookmark.delete", marks[0].id, "remove-first", 1));
  assert.deepEqual((await laptop.pull(received.cursor)).changes, [{ kind: "bookmark", id: marks[0].id, entity: null }]);
  assert.deepEqual((await laptop.snapshot()).bookmarks, [receipts[2].entity]);
});

test("mobile re-adds converge on one new bookmark while old records remain deleted", async (t) => {
  const { laptop, tablet } = await fixture(t);
  // Same UTF-8 text and offset as the Android and Apple native sync tests.
  const hash = sha256("T000000\nT000001\nT000002\nT000003\nT000004");
  const id = `txt:${hash}`;
  let key = sha256(JSON.stringify([id, JSON.stringify(["txt", 8, "utf-8"])])).slice(0, 32);
  const mark = (opId, label) => operation("bookmark.upsert", key, opId, 0, { bookId: id, anchor: anchor(8), label });
  const started = await laptop.push(operation("book.upsert", id, "initial-book", 0,
    { format: "txt", sha256: hash, title: "Same positions" }), mark("initial-bookmark", ""));
  assert.deepEqual(started.map(row => row.status), ["applied", "applied"]);

  const expected = ["e82ead7897545a5359ead92c6df1694e", "023c12e64a839d89dbddbe8398ce47f3"];
  for (const [round, next] of expected.entries()) {
    const [removed] = await tablet.push(operation("bookmark.delete", key, "remove-" + round, 1));
    assert.equal(removed.status, "applied");
    const empty = await laptop.snapshot();
    assert.deepEqual(empty.bookmarks, []);
    const stale = mark("delayed-" + round, "Delayed edit");
    key = sha256("bookmark.next:" + key).slice(0, 32);
    assert.equal(key, next);
    const [[a], [b]] = await Promise.all([
      laptop.push(mark("first-" + round, "港")),
      tablet.push(mark("second-" + round, round === 0 ? "港" : "항구")),
    ]);
    assert.deepEqual([a.status, b.status].sort(), ["applied", round === 0 ? "unchanged" : "conflict"]);
    assert.deepEqual(a.entity, b.entity);
    assert.equal(a.entity.id, key);
    const [late] = await laptop.push(stale);
    assert.equal(late.code, "record_deleted");
    assert.equal(late.status, "rejected");
    assert.deepEqual((await tablet.pull(empty.cursor)).changes, [{ kind: "bookmark", id: key, entity: a.entity }]);
    assert.deepEqual((await laptop.snapshot()).bookmarks, [a.entity]);
  }
});

test("a larger library syncs through bounded uploads and more than one delta page", async (t) => {
  const { laptop, tablet } = await fixture(t);
  const batchCount = 6;
  const batchSize = 20;
  await laptop.push(book("add-book"));
  for (let batch = 0; batch < batchCount; batch++) {
    const operations = Array.from({ length: batchSize }, (_, index) => {
      const offset = batch * batchSize + index;
      return operation("bookmark.upsert", `bookmark-${offset}`, `add-bookmark-${offset}`, 0,
        { bookId, anchor: anchor(offset), label: `Bookmark ${offset}` });
    });
    assert.ok((await laptop.push(...operations)).every(({ status }) => status === "applied"));
  }

  const first = await tablet.pull(0);
  assert.equal(first.changes.length, 100);
  assert.equal(first.hasMore, true);
  const second = await tablet.pull(first.cursor);
  assert.equal(second.hasMore, false);
  const changes = [...first.changes, ...second.changes];
  assert.equal(changes.length, batchCount * batchSize + 1);
  assert.equal(new Set(changes.map(({ id }) => id)).size, changes.length);
  const snapshot = await tablet.snapshot();
  assert.equal(snapshot.bookmarks.length, batchCount * batchSize);
  assert.equal(snapshot.cursor, second.cursor);
  assert.deepEqual(await tablet.pull(snapshot.cursor), { changes: [], cursor: snapshot.cursor, hasMore: false });
});

test("reading origin is server-owned, preserved by no-ops, and compatible with historical progress", async (t) => {
  const { DB, laptop, tablet, other } = await fixture(t);
  const first = progress("save-first", 0, 4);
  first.value.lastReadingDevice = "forged client device";
  first.value.lastReadingAt = 1;
  const [, saved] = await laptop.push(book("add-book"), first);
  assert.equal(saved.entity.lastReadingDevice, "Laptop");
  assert.ok(saved.entity.lastReadingAt > 1);
  const snapshot = await tablet.snapshot();
  assert.deepEqual(snapshot.progress, [saved.entity]);
  const [same] = await tablet.push(progress("same-position", 1, 4));
  assert.equal(same.status, "unchanged");
  assert.deepEqual(same.entity, saved.entity);
  assert.deepEqual(await tablet.pull(snapshot.cursor), { changes: [], cursor: snapshot.cursor, hasMore: false });
  assert.deepEqual((await other.snapshot()).progress, []);

  // A historical row has no recoverable origin. A no-op must not invent one.
  await DB.prepare("UPDATE sync_records SET payload = ? WHERE account_id = ? AND kind = 'progress' AND id = ?")
    .bind(JSON.stringify({ anchor: anchor(4) }), laptop.accountId, bookId).run();
  const [legacy] = await tablet.push(progress("legacy-noop", 1, 4));
  assert.equal(legacy.status, "unchanged");
  assert.equal(legacy.entity.lastReadingDevice, undefined);
  assert.equal(legacy.entity.lastReadingAt, undefined);
  const stale = progress("stale-position", 0, 7);
  stale.value.deviceName = "forged conflict device";
  stale.value.createdAt = 1;
  const [conflicted] = await laptop.push(stale);
  assert.equal(conflicted.status, "conflict");
  const candidate = (await tablet.snapshot()).conflicts[0];
  assert.equal(candidate.deviceName, "Laptop");
  assert.ok(candidate.createdAt > 1);
  const [kept] = await tablet.push(operation("progress.resolve", bookId, "keep-legacy", 1,
    { candidateId: null, candidateCount: 1 }));
  assert.equal(kept.entity.lastReadingDevice, undefined);
  assert.equal(kept.entity.lastReadingAt, undefined);
  const [next] = await tablet.push(progress("new-position", 2, 8));
  assert.equal(next.entity.lastReadingDevice, "Tablet");
  assert.ok(next.entity.lastReadingAt >= saved.entity.lastReadingAt);
  assert.equal(next.entity.rev, 3);
});

test("one concurrent progress write wins and the other can be chosen by a different device", async (t) => {
  const { laptop, tablet } = await fixture(t);
  const seeded = await laptop.push(book("add-book"), progress("first-position", 0, 1));
  assert.ok(seeded.every(({ status }) => status === "applied"));

  const contenders = [progress("laptop-position", 1, 10), progress("tablet-position", 1, 20)];
  const responses = await Promise.all([laptop.push(contenders[0]), tablet.push(contenders[1])]);
  const [first, second] = responses.flat();
  assert.deepEqual([first.status, second.status].sort(), ["applied", "conflict"]);
  const current = [first, second].find(({ status }) => status === "applied");
  const conflict = [first, second].find(({ status }) => status === "conflict");
  const rejectedEdit = contenders.find(({ opId }) => opId === conflict.opId);
  assert.equal(conflict.code, "progress_conflict");
  assert.equal(conflict.rev, 2);
  assert.deepEqual(conflict.entity, current.entity);

  const snapshot = await tablet.snapshot();
  assert.deepEqual(snapshot.progress, [current.entity]);
  assert.equal(snapshot.conflicts.length, 1);
  const [candidate] = snapshot.conflicts;
  assert.equal(candidate.id, rejectedEdit.opId);
  assert.deepEqual(candidate.anchor, rejectedEdit.value.anchor);
  const resolver = candidate.deviceName === "Laptop" ? tablet : laptop;
  const [resolved] = await resolver.push(operation("progress.resolve", bookId, "resolve-position", 2, { candidateId: candidate.id }));
  assert.equal(resolved.status, "applied");
  assert.deepEqual(resolved.entity.anchor, candidate.anchor);
  assert.equal(resolved.entity.lastReadingDevice, candidate.deviceName);
  assert.equal(resolved.entity.lastReadingAt, candidate.createdAt);
  assert.equal(resolved.rev, 3);

  const changed = await tablet.pull(snapshot.cursor);
  assert.deepEqual(changed.changes, [
    { kind: "progress", id: bookId, entity: resolved.entity },
    { kind: "conflict", id: candidate.id, entity: null },
  ]);
  assert.deepEqual((await laptop.snapshot()).conflicts, []);
});

test("archive keeps accepted progress and durable account-scoped conflict history for recovery", async (t) => {
  const { DB, laptop, tablet, other } = await fixture(t);
  await laptop.push(book("history-book"));
  await laptop.push(progress("history-first", 0, 2));
  const [accepted] = await tablet.push(progress("history-accepted", 1, 10));
  await laptop.push(progress("history-late", 1, 30));
  const before = await tablet.snapshot();
  const historyPath = `/api/v1/sync/conflict-history?bookId=${encodeURIComponent(bookId)}`;
  const archive = operation("progress.archive", bookId, "history-archive", 2,
    { candidateId: null, candidateCount: 1 });
  const invalid = await laptop.push({ ...archive, opId: "history-incomplete", value: { candidateId: null } });
  assert.equal(invalid[0].code, "invalid_operation");
  await laptop.push(progress("history-later", 1, 40));
  const [changed] = await tablet.push(archive);
  assert.equal(changed.code, "candidates_changed");
  assert.equal((await (await tablet.call(historyPath)).json()).entries.length, 0);
  const actual = { ...archive, opId: "history-archive-all", value: { candidateId: null, candidateCount: 2 } };
  await DB.prepare(`CREATE TRIGGER reject_history BEFORE INSERT ON sync_conflict_history
    BEGIN SELECT RAISE(ABORT, 'history_write_unavailable'); END`).run();
  const failed = await tablet.call("/api/v1/sync/push", {
    method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ operations: [actual] }),
  });
  assert.notEqual(failed.status, 200);
  const unchanged = await laptop.snapshot();
  assert.deepEqual(unchanged.progress, [accepted.entity]);
  assert.equal(unchanged.conflicts.length, 2);
  await DB.prepare("DROP TRIGGER reject_history").run();
  const [archived] = await tablet.push(actual);
  assert.equal(archived.status, "applied");
  assert.deepEqual(archived.entity.anchor, accepted.entity.anchor);
  assert.equal(archived.entity.lastReadingDevice, accepted.entity.lastReadingDevice);
  assert.equal(archived.entity.lastReadingAt, accepted.entity.lastReadingAt);
  assert.deepEqual(await tablet.push(actual), [archived]);
  assert.deepEqual((await laptop.snapshot()).conflicts, []);
  const history = await (await laptop.call(historyPath)).json();
  assert.equal(history.entries.length, 1);
  assert.equal(history.entries[0].selectedCandidateId, null);
  assert.deepEqual(history.entries[0].accepted, accepted.entity);
  assert.deepEqual(history.entries[0].candidates.map(candidate => candidate.anchor.offset).sort(), [30, 40]);
  assert.deepEqual((await (await other.call(historyPath)).json()).entries, []);
  const restore = history.entries[0].candidates.find(candidate => candidate.anchor.offset === 30);
  const [restored] = await laptop.push(progress("history-restore", archived.rev, restore.anchor.offset));
  assert.equal(restored.status, "applied");
  assert.deepEqual(restored.entity.anchor, before.conflicts[0].anchor);
  assert.deepEqual((await (await tablet.call(historyPath)).json()).entries, history.entries);
  const [deleted] = await tablet.push(operation("book.delete", bookId, "history-delete", 1));
  assert.equal(deleted.status, "applied");
  assert.deepEqual((await (await laptop.call(historyPath)).json()).entries, []);
});

test("bookmark deletion and stale rename are archived without reviving the removed ID", async (t) => {
  const { laptop, tablet, other } = await fixture(t);
  await laptop.push(book("bookmark-history-book"), bookmark("bookmark-history-first"));
  const [removed] = await tablet.push(operation("bookmark.delete", "chapter-mark", "bookmark-history-delete", 1));
  assert.equal(removed.status, "applied");
  const late = bookmark("bookmark-history-late", 1);
  late.value.label = "Offline renamed bookmark";
  const [receipt] = await laptop.push(late);
  assert.equal(receipt.code, "record_deleted");
  assert.deepEqual(await laptop.push(late), [receipt]);
  const path = `/api/v1/sync/conflict-history?bookId=${encodeURIComponent(bookId)}`;
  const history = await (await tablet.call(path)).json();
  const [entry] = history.entries;
  assert.equal(history.entries.length, 1);
  assert.equal(entry.kind, "bookmark");
  assert.deepEqual(entry.accepted, { id: "chapter-mark", bookId, rev: removed.rev, deleted: true });
  assert.equal(entry.incoming.label, late.value.label);
  assert.equal(entry.incoming.deviceName, "Laptop");
  assert.deepEqual(entry.incoming.anchor, late.value.anchor);
  assert.deepEqual((await laptop.snapshot()).bookmarks, []);
  assert.deepEqual((await (await other.call(path)).json()).entries, []);
  const [restored] = await tablet.push(operation("bookmark.upsert", "restored-mark", "bookmark-history-restore", 0,
    { bookId, anchor: entry.incoming.anchor, label: entry.incoming.label }));
  assert.equal(restored.status, "applied");
  const renamed = operation("bookmark.upsert", "restored-mark", "bookmark-history-rename", 1,
    { bookId, anchor: entry.incoming.anchor, label: "Newer name" });
  await tablet.push(renamed);
  const [staleDelete] = await laptop.push(operation("bookmark.delete", "restored-mark", "bookmark-history-stale-delete", 1));
  assert.equal(staleDelete.code, "stale_revision");
  const second = (await (await tablet.call(path)).json()).entries.find(row => row.id === "bookmark-history-stale-delete");
  assert.equal(second.incoming.action, "delete");
  assert.equal(second.accepted.label, "Newer name");
  assert.equal((await laptop.snapshot()).bookmarks[0].label, "Newer name");
});

test("four devices retain concurrent positions and converge after competing mobile choices and delayed retries", async (t) => {
  const { device, other } = await fixture(t);
  const clients = await Promise.all(["Windows", "macOS", "iOS", "Android"].map(name => device("reader", name, name)));
  const [desktop, mac, phone, android] = clients;
  await desktop.push(book("seed-book"), progress("seed-position", 0, 1));
  const inputs = clients.map(({ name }, i) => progress("position-" + name, 1, 10 * (i + 1)));
  const send = () => Promise.all(clients.map((client, i) => client.push(inputs[i])));
  const receipts = await send();
  const statuses = receipts.flat().map(row => row.status);
  assert.deepEqual(statuses.slice().sort(), ["applied", "conflict", "conflict", "conflict"]);
  const before = await mac.snapshot();
  assert.equal(before.progress.length, 1);
  assert.equal(before.progress[0].rev, 2);
  assert.deepEqual(before.progress[0].anchor, inputs[statuses.indexOf("applied")].value.anchor);
  const expected = inputs.flatMap((op, i) => statuses[i] === "conflict" ?
    [[op.opId, clients[i].name, op.value.anchor.offset]] : []);
  assert.deepEqual(before.conflicts.map(c => [c.id, c.deviceName, c.anchor.offset]).sort(), expected.sort());

  const choices = [phone, android].map(({ name }, i) => operation("progress.resolve", bookId,
    "choose-" + name, 2, { candidateId: before.conflicts[i].id, candidateCount: 3 }));
  const resolve = () => Promise.all([phone.push(choices[0]), android.push(choices[1])]);
  const decisions = await resolve();
  const results = decisions.flat();
  assert.deepEqual(results.map(row => row.status).sort(), ["applied", "conflict"]);
  assert.equal(results.find(row => row.status === "conflict").code, "stale_revision");
  const selected = before.conflicts[results.findIndex(row => row.status === "applied")];
  const final = await desktop.snapshot();
  assert.deepEqual(final.conflicts, []);
  assert.deepEqual(final.progress, [{ ...before.progress[0], rev: 3, anchor: selected.anchor,
    lastReadingDevice: selected.deviceName, lastReadingAt: selected.createdAt }]);

  // Lost responses can cause retries even after another client has resolved the conflict.
  assert.deepEqual(await send(), receipts);
  assert.deepEqual(await resolve(), decisions);
  for (const client of clients) {
    assert.deepEqual(await client.snapshot(), final);
    const delta = await client.pull(before.cursor);
    assert.equal(delta.cursor, final.cursor);
    assert.equal(delta.hasMore, false);
    assert.deepEqual(delta.changes.filter(c => c.kind === "progress"), [
      { kind: "progress", id: bookId, entity: final.progress[0] },
    ]);
    assert.deepEqual(delta.changes.filter(c => c.kind === "conflict" && c.entity === null)
      .map(c => c.id).sort(), before.conflicts.map(c => c.id).sort());
    assert.equal(delta.changes.length, 4);
  }
  assert.deepEqual(await other.pull(0), { changes: [], cursor: 0, hasMore: false });
});

test("resolving a position never clears an unseen candidate at the same progress revision", async (t) => {
  const { laptop, tablet } = await fixture(t);
  await laptop.push(book("shelf"), progress("current", 0, 10));
  await tablet.push(progress("first", 0, 20));
  const choice = (opId, candidateId, candidateCount) =>
    operation("progress.resolve", bookId, opId, 1, { candidateId, candidateCount });
  const stale = choice("select-first", "first", 1);
  const keep = choice("keep", null, 1);
  await tablet.push(progress("second", 0, 30));
  const before = await laptop.snapshot();
  assert.equal(before.conflicts.length, 2);
  assert.equal(before.progress[0].rev, 1);
  for (const op of [stale, keep, stale]) {
    const [receipt] = await laptop.push(op);
    assert.equal(receipt.status, "conflict");
    assert.equal(receipt.code, "candidates_changed");
  }
  for (const count of [0, 1.5, "2", null]) {
    const [receipt] = await laptop.push(choice("invalid-count", null, count));
    assert.equal(receipt.code, "invalid_operation");
  }
  assert.deepEqual(await laptop.snapshot(), before);
  const [chosen] = await laptop.push(choice("confirm", "second", 2));
  assert.equal(chosen.status, "applied");
  assert.deepEqual(chosen.entity.anchor, anchor(30));
  assert.deepEqual((await laptop.snapshot()).conflicts, []);
});

test("a concurrent position survives whether it arrives before or after a reviewed choice", async (t) => {
  const { laptop, tablet } = await fixture(t);
  await laptop.push(book("shelf"), progress("current", 0, 10));
  await tablet.push(progress("shown", 0, 20));
  const choice = operation("progress.resolve", bookId, "keep-reviewed", 1, { candidateId: null, candidateCount: 1 });
  const [[chosen], [incoming]] = await Promise.all([
    laptop.push(choice), tablet.push(progress("incoming", 0, 30)),
  ]);
  assert.equal(incoming.code, "progress_conflict");
  const snapshot = await laptop.snapshot();
  assert.deepEqual(snapshot.progress[0].anchor, anchor(10));
  if (chosen.status === "applied") {
    assert.deepEqual(snapshot.conflicts.map(row => row.id), ["incoming"]);
    assert.equal(snapshot.progress[0].rev, 2);
  } else {
    assert.equal(chosen.code, "candidates_changed");
    assert.deepEqual(snapshot.conflicts.map(row => row.id).sort(), ["incoming", "shown"]);
    assert.equal(snapshot.progress[0].rev, 1);
  }
});

test("deleted bookmarks and books remain deleted when an old device retries", async (t) => {
  const { laptop, tablet } = await fixture(t);
  await laptop.push(book("add-book"), progress("save-position", 0, 4), bookmark("save-bookmark"));
  const { cursor } = await tablet.snapshot();
  const [deletedMark] = await laptop.push(operation("bookmark.delete", "chapter-mark", "delete-bookmark", 1));
  assert.equal(deletedMark.status, "applied");
  assert.deepEqual((await tablet.pull(cursor)).changes, [{ kind: "bookmark", id: "chapter-mark", entity: null }]);
  const [staleMark] = await tablet.push(bookmark("offline-bookmark-edit", 1));
  assert.equal(staleMark.status, "rejected");
  assert.equal(staleMark.code, "record_deleted");
  assert.deepEqual((await tablet.snapshot()).bookmarks, []);

  const beforeDelete = (await tablet.snapshot()).cursor;
  const [deleted] = await laptop.push(operation("book.delete", bookId, "delete-book", 1));
  assert.equal(deleted.status, "applied");
  assert.deepEqual((await tablet.pull(beforeDelete)).changes, [{ kind: "book", id: bookId, entity: null }]);
  const staleEdits = await tablet.push(book("offline-book-edit"), progress("offline-position", 1, 30), bookmark("offline-bookmark"));
  assert.deepEqual(staleEdits.map(({ status, code }) => [status, code]), [
    ["rejected", "record_deleted"], ["rejected", "book_missing"], ["rejected", "book_missing"],
  ]);
  assert.deepEqual(await laptop.snapshot(), { books: [], progress: [], bookmarks: [], conflicts: [], cursor: beforeDelete + 1 });
});

test("explicitly re-adding a book starts fresh and rejects edits prepared before its deletion", async (t) => {
  const { DB, ORIGINALS, laptop, tablet } = await fixture(t);
  const initial = book("add-book");
  await laptop.push(initial, progress("save-position", 0, 4), bookmark("save-bookmark"));
  const { request_hash: requestHash } = await DB.prepare("SELECT request_hash FROM sync_receipts WHERE op_id = ?")
    .bind(initial.opId).first();
  const normalizedEarlier = { id: bookId, kind: "book", action: "upsert", bookId, baseRev: 0,
    opId: initial.opId, payload: { ...initial.value, author: "" } };
  assert.equal(requestHash, sha256(JSON.stringify(normalizedEarlier)), "pending operations keep their original request hashes");

  const upload = () => laptop.call(originalPath, { method: "PUT",
    headers: { "Content-Length": String(fixtureBook.length) }, body: fixtureBook });
  const firstUpload = await upload();
  assert.equal(firstUpload.status, 200);
  const { book: uploaded } = await firstUpload.json();
  const [removed] = await laptop.push(operation("book.delete", bookId, "delete-book", uploaded.rev));
  assert.equal(removed.status, "applied");
  const [ordinaryAdd] = await tablet.push(book("add-again"));
  assert.equal(ordinaryAdd.code, "record_deleted");
  assert.equal(ordinaryAdd.rev, removed.rev);

  const restore = (opId, baseRev) => operation("book.restore", bookId, opId, baseRev, initial.value);
  const [outdated] = await tablet.push(restore("outdated-restore", removed.rev - 1));
  assert.equal(outdated.code, "stale_revision");
  const [restored] = await tablet.push(restore("restore-book", removed.rev));
  assert.equal(restored.status, "applied");
  assert.equal(restored.entity.restoredAtRev, restored.rev);
  assert.equal(restored.entity.hasOriginal, false);
  const restarted = await laptop.snapshot();
  assert.deepEqual([restarted.progress, restarted.bookmarks, restarted.conflicts], [[], [], []]);

  const oldEdits = await laptop.push(progress("old-first-position", 0, 40), bookmark("old-first-bookmark"));
  assert.ok(oldEdits.every(({ status, code }) => status === "rejected" && code === "book_replaced"));
  const currentEdits = await tablet.push(...[progress("new-position", 0, 12), bookmark("new-bookmark")]
    .map(edit => ({ ...edit, restoredAtRev: restored.rev })));
  assert.ok(currentEdits.every(({ status }) => status === "applied"));
  assert.equal((await laptop.snapshot()).progress[0].anchor.offset, 12);

  const nextUpload = await upload();
  assert.equal(nextUpload.status, 200, await nextUpload.clone().text());
  assert.equal((await nextUpload.json()).book.restoredAtRev, restored.rev);
  assert.equal((await ORIGINALS.list()).objects.length, 1, "the earlier queued file is reclaimed before re-upload");
});

test("mobile upload distinguishes quota from a concurrent transfer and retries at the exact limit", async (t) => {
  const { DB, ORIGINALS, laptop, tablet } = await fixture(t);
  await laptop.push(book("add-book"), progress("save-position", 0, 4), bookmark("save-bookmark"));
  const before = await laptop.snapshot();
  // Reserve space as in-flight uploads without writing 250 MiB of test files.
  const reserve = (id, key, size) => DB.prepare(`INSERT INTO sync_originals
    (account_id, book_id, object_key, size, state, started_at) VALUES ('reader', ?, ?, ?, 'uploading', ?)`)
    .bind(id, key, size, Date.now());
  await DB.batch(Array.from({ length: 10 }, (_, i) =>
    reserve("txt:" + sha256(String(i)), "pending-" + i, 25 * 1024 * 1024)));
  const upload = () => tablet.call(originalPath, {
    method: "PUT", headers: { "Content-Length": String(fixtureBook.length) }, body: fixtureBook,
  });
  async function rejected(error) {
    const response = await upload();
    assert.equal(response.status, 409);
    assert.deepEqual(await response.json(), { error });
    assert.deepEqual(await laptop.snapshot(), before);
    assert.deepEqual((await ORIGINALS.list()).objects, []);
  }
  await rejected("quota_exceeded");
  await DB.prepare("UPDATE sync_originals SET size = size - ? WHERE object_key = 'pending-0'")
    .bind(fixtureBook.length).run();
  await reserve(bookId, "same-book", fixtureBook.length).run();
  await rejected("upload_in_progress");
  await DB.prepare("DELETE FROM sync_originals WHERE object_key = 'same-book'").run();
  const response = await upload();
  assert.equal(response.status, 200);
  const { book: uploaded } = await response.json();
  assert.equal(uploaded.hasOriginal, true);
  assert.deepEqual(await laptop.snapshot(), { ...before, books: [uploaded], cursor: before.cursor + 1 });
  assert.deepEqual(Buffer.from(await (await laptop.call(originalPath)).arrayBuffer()), fixtureBook);
  assert.equal((await ORIGINALS.list()).objects.length, 1);
});

test("originals are private, checked against the book hash and deleted for both devices", async (t) => {
  const { DB, ORIGINALS, laptop, tablet, other } = await fixture(t);
  const [initial] = await laptop.push(book("add-book"));
  assert.equal(initial.entity.hasOriginal, false);
  assert.equal((await tablet.call(originalPath)).status, 404);

  const upload = (bytes) => laptop.call(originalPath, {
    method: "PUT", headers: { "Content-Length": String(bytes.length) }, body: bytes,
  });
  const corrupted = Buffer.from(fixtureBook);
  corrupted[0] ^= 1;
  const bad = await upload(corrupted);
  assert.equal(bad.status, 422);
  assert.deepEqual(await bad.json(), { error: "file_mismatch" });
  assert.equal((await tablet.snapshot()).books[0].hasOriginal, false);
  assert.deepEqual((await ORIGINALS.list()).objects, []);

  const oversized = new Request(`${origin}${originalPath}`, {
    method: "PUT", headers: { "Content-Length": String(25 * 1024 * 1024 + 1) }, body: "test",
  });
  await assert.rejects(handleOriginal(oversized, { DB, ORIGINALS }, laptop, originalPath),
    { status: 413, message: "file_too_large" });

  const cursor = (await tablet.snapshot()).cursor;
  const response = await upload(fixtureBook);
  assert.equal(response.status, 200, await response.clone().text());
  const { book: uploaded } = await response.json();
  assert.equal(uploaded.hasOriginal, true);
  assert.deepEqual((await tablet.pull(cursor)).changes, [{ kind: "book", id: bookId, entity: uploaded }]);

  await other.push(book("add-own-copy"));
  assert.equal((await other.call(originalPath)).status, 404);
  const download = await tablet.call(originalPath);
  assert.equal(download.status, 200);
  assert.match(download.headers.get("Cache-Control"), /private, no-store/);
  assert.match(download.headers.get("Content-Disposition"), /^attachment/);
  assert.equal(download.headers.get("X-Content-SHA256"), digest);
  assert.deepEqual(Buffer.from(await download.arrayBuffer()), fixtureBook);

  const removedResponse = await tablet.call(originalPath, { method: "DELETE" });
  assert.equal(removedResponse.status, 200);
  const { book: removed } = await removedResponse.json();
  assert.equal(removed.hasOriginal, false);
  assert.deepEqual((await laptop.snapshot()).books, [removed]);
  assert.equal((await laptop.call(originalPath)).status, 404);
  assert.deepEqual((await ORIGINALS.list()).objects, []);
});

test("upload finalization discards the object when its reservation is gone", async (t) => {
  const { ORIGINALS, laptop, tablet } = await fixture(t);
  await laptop.push(book("add-book"));
  const response = await laptop.call(`${originalPath}?expired-reservation`, {
    method: "PUT", headers: { "Content-Length": String(fixtureBook.length) }, body: fixtureBook,
  });
  assert.equal(response.status, 409);
  assert.deepEqual(await response.json(), { error: "upload_cancelled" });
  assert.equal((await tablet.snapshot()).books[0].hasOriginal, false);
  assert.deepEqual((await ORIGINALS.list()).objects, []);
});
