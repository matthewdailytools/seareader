import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { createRequire } from "node:module";
import { resolve } from "node:path";
import test from "node:test";
import { authenticate, handleAuth } from "../worker/auth.mjs";

const { Miniflare, convertV4MiniflareOptions } = createRequire(resolve("package.json"))("miniflare");
const migration = await readFile(new URL("../migrations/0001_auth.sql", import.meta.url), "utf8");
const origin = "https://seareader.test";
const firstEmail = "reader-one@example.test";
const secondEmail = "reader-two@example.test";

async function fixture(t) {
  const worker = new Miniflare(convertV4MiniflareOptions({
    modules: true,
    script: "export default { fetch() { return new Response(null, { status: 204 }); } };",
    d1Databases: { DB: "seareader-auth-test" },
  }));
  t.after(() => worker.dispose());
  const DB = await worker.getD1Database("DB");
  await DB.batch(migration.split(";").map((statement) => statement.trim())
    .filter(Boolean).map((statement) => DB.prepare(statement)));
  const mail = [];
  const env = {
    DB,
    AUTH_SECRET: "local-auth-test-secret-for-synthetic-accounts",
    AUTH_FROM: "noreply@example.test",
    ALLOWED_EMAILS: `${firstEmail.toUpperCase()}, ${secondEmail}`,
    EMAIL: { async send(message) { mail.push(message); } },
  };

  function call(path, { method = "GET", body, cookie, requestOrigin = origin } = {}) {
    const headers = new Headers();
    if (cookie) headers.set("Cookie", cookie);
    if (requestOrigin) headers.set("Origin", requestOrigin);
    if (body !== undefined) headers.set("Content-Type", "application/json");
    return handleAuth(new Request(`${origin}/api/v1${path}`, { method, headers, body: JSON.stringify(body) }), env);
  }

  function post(path, body, cookie) {
    return call(path, { method: "POST", body, cookie });
  }

  async function signIn(email, deviceName) {
    const challenge = await post("/auth/start", { email, locale: "en" });
    assert.equal(challenge.status, 202);
    const response = await post("/auth/verify", { email, code: latestCode(mail), deviceName });
    assert.equal(response.status, 200);
    return { identity: await response.json(), cookie: response.headers.get("Set-Cookie").split(";")[0] };
  }

  return { DB, mail, env, call, post, signIn };
}

function latestCode(mail) {
  const code = /\b\d{6}\b/.exec(mail.at(-1)?.text)?.[0];
  assert.ok(code, "a six-digit code was delivered");
  return code;
}

test("registration availability describes whether a verified invitation can be configured", async (t) => {
  const { env } = await fixture(t);
  const request = new Request(`${origin}/api/v1/auth/availability`);
  assert.deepEqual(await (await handleAuth(request, env)).json(), { registrationOpen: true });
  assert.deepEqual(await (await handleAuth(request, { ...env, ALLOWED_EMAILS: "" })).json(), { registrationOpen: false });
  assert.deepEqual(await (await handleAuth(request, { ...env, EMAIL: undefined })).json(), { registrationOpen: false });
});

test("an invitation produces one localized email and one device under concurrent requests", async (t) => {
  const { DB, mail, env, call, post } = await fixture(t);
  const response = await post("/auth/start", { email: "uninvited@example.test" });
  assert.equal(response.status, 202);
  assert.deepEqual(await response.json(), { ok: true });
  assert.equal(mail.length, 0);

  const body = { email: ` ${firstEmail.toUpperCase()} `, locale: "ja" };
  const starts = await Promise.all([post("/auth/start", body), post("/auth/start", body)]);
  for (const start of starts) {
    assert.equal(start.status, 202);
    assert.deepEqual(await start.json(), { ok: true });
  }
  assert.equal(mail.length, 1);
  assert.equal(mail[0].to, firstEmail);
  assert.match(mail[0].subject, /確認コード/);
  const code = latestCode(mail);
  const stored = await DB.prepare("SELECT code_hash FROM auth_challenges").first();
  assert.match(stored.code_hash, /^[a-f0-9]{64}$/);
  assert.notEqual(stored.code_hash, code);

  const verification = { email: firstEmail, code, deviceName: "Chrome" };
  const results = await Promise.all([post("/auth/verify", verification), post("/auth/verify", verification)]);
  assert.deepEqual(results.map(({ status }) => status).sort(), [200, 401]);
  const success = results.find(({ status }) => status === 200);
  const session = success.headers.get("Set-Cookie");
  assert.match(session, /^__Host-seareader=[a-f0-9]{64}; Path=\/; Secure; HttpOnly; SameSite=Lax; Max-Age=\d+$/);
  assert.equal(success.headers.get("Cache-Control"), "no-store");
  const cookie = session.split(";")[0];
  const token = cookie.split("=")[1];
  const device = await DB.prepare("SELECT session_hash FROM devices").first();
  assert.match(device.session_hash, /^[a-f0-9]{64}$/);
  assert.notEqual(device.session_hash, token);

  const identity = await success.json();
  const me = await call("/me", { cookie });
  assert.deepEqual(await me.json(), identity);
  assert.deepEqual(await authenticate(new Request(origin, { headers: { Cookie: cookie } }), env), identity);
});

test("codes expire and six attempts cannot use the same challenge", async (t) => {
  const { DB, mail, post } = await fixture(t);
  const verify = (code) => post("/auth/verify", { email: firstEmail, code, deviceName: "Phone" });
  assert.equal((await post("/auth/start", { email: firstEmail })).status, 202);
  const code = latestCode(mail);
  const wrongCode = String((Number(code) + 1) % 1_000_000).padStart(6, "0");
  const failures = await Promise.all(Array.from({ length: 5 }, () => verify(wrongCode)));
  assert.ok(failures.every(({ status }) => status === 401));
  assert.equal((await verify(code)).status, 401);
  assert.equal(await DB.prepare("SELECT attempts FROM auth_challenges").first("attempts"), 5);

  await DB.prepare("UPDATE auth_challenges SET created_at = 0").run();
  assert.equal((await post("/auth/start", { email: firstEmail })).status, 202);
  assert.equal(mail.length, 2);
  await DB.prepare("UPDATE auth_challenges SET expires_at = 0").run();
  assert.equal((await verify(latestCode(mail))).status, 401);
  assert.equal(await DB.prepare("SELECT COUNT(*) AS count FROM accounts").first("count"), 0);
});

test("reauth is device-scoped and devices only revoke sessions belonging to their account", async (t) => {
  const { DB, mail, call, post, signIn } = await fixture(t);
  const first = await signIn(firstEmail, "Laptop");
  await DB.prepare("UPDATE auth_challenges SET created_at = 0 WHERE email = ?").bind(firstEmail).run();
  const second = await signIn(firstEmail, "Tablet");
  const third = await signIn(secondEmail, "Phone");
  assert.equal(first.identity.accountId, second.identity.accountId);
  assert.notEqual(first.identity.accountId, third.identity.accountId);

  const { devices } = await (await call("/devices", { cookie: first.cookie })).json();
  assert.deepEqual(devices.map(({ name, isCurrent }) => [name, isCurrent]).sort(), [["Laptop", true], ["Tablet", false]]);
  const revoke = (actor, target) => call(`/devices/${target.identity.deviceId}`, { method: "DELETE", cookie: actor.cookie });
  assert.equal((await revoke(first, third)).status, 404);
  assert.equal((await call("/me", { cookie: third.cookie })).status, 200);

  assert.equal((await post("/auth/reauth/start", { locale: "zh-Hans" }, first.cookie)).status, 202);
  assert.match(mail.at(-1).subject, /验证码/);
  const code = latestCode(mail);
  assert.equal((await post("/auth/reauth/verify", { code }, second.cookie)).status, 401);
  const verified = await post("/auth/reauth/verify", { code }, first.cookie);
  assert.equal(verified.status, 200);
  const { reauthAt } = await verified.json();
  assert.ok(reauthAt > 0);
  assert.equal((await (await call("/me", { cookie: first.cookie })).json()).reauthAt, reauthAt);
  assert.equal((await post("/auth/reauth/verify", { code }, first.cookie)).status, 401);

  assert.equal((await revoke(first, second)).status, 200);
  assert.equal((await call("/me", { cookie: second.cookie })).status, 401);
  const logout = await post("/auth/logout", undefined, first.cookie);
  assert.equal(logout.status, 200);
  assert.match(logout.headers.get("Set-Cookie"), /^__Host-seareader=; .*Max-Age=0$/);
  assert.equal((await call("/me", { cookie: first.cookie })).status, 401);
});

test("authentication rejects cross-origin writes and oversized request bodies", async (t) => {
  const { mail, call, post } = await fixture(t);
  const body = { email: firstEmail };
  for (const requestOrigin of [null, "https://another.test"]) {
    const response = await call("/auth/start", { method: "POST", body, requestOrigin });
    assert.equal(response.status, 403);
    assert.deepEqual(await response.json(), { error: "forbidden_origin" });
  }
  const response = await post("/auth/start", { ...body, excess: "x".repeat(4096) });
  assert.equal(response.status, 400);
  assert.deepEqual(await response.json(), { error: "invalid_request" });
  assert.equal(mail.length, 0);
});
