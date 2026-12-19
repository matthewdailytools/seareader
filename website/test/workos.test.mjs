import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { readdir, readFile } from "node:fs/promises";
import { createRequire } from "node:module";
import { join, resolve } from "node:path";
import test from "node:test";
import { fileURLToPath } from "node:url";
import worker from "../worker/index.mjs";
import { completeWorkos, workosAuthorization, workosSettings } from "../worker/workos.mjs";

const { Miniflare, convertV4MiniflareOptions } = createRequire(resolve("package.json"))("miniflare");
const migrations = await Promise.all(["0001_auth.sql", "0002_sync.sql", "0003_workos.sql", "0004_native_workos.sql"].map((name) =>
  readFile(new URL(`../migrations/${name}`, import.meta.url), "utf8")));

const config = JSON.parse(await readFile(new URL("../wrangler.jsonc", import.meta.url), "utf8"));
const origin = "https://seareader.test";
const email = "invited@example.test";
const oauthUser = { id: "user_01SeaReader", email, email_verified: true };
const flowCookieName = "__Host-seareader-workos";
const sessionCookieName = "__Host-seareader";

function cookie(response, name) {
  return response.headers.getSetCookie().find((value) => value.startsWith(`${name}=`));
}

async function fixture(t, siteOrigin = origin) {
  const source = fileURLToPath(new URL("../worker/", import.meta.url));
  const modules = (await readdir(source)).filter((file) => file.endsWith(".mjs") && file !== "index.mjs");
  const miniflare = new Miniflare(convertV4MiniflareOptions({
    modulesRoot: source,
    modules: ["index.mjs", ...modules].map((file) => ({ type: "ESModule", path: join(source, file) })),
    compatibilityDate: config.compatibility_date,
    compatibilityFlags: config.compatibility_flags,
    bindings: { ALLOWED_EMAILS: email },
    r2Buckets: { ORIGINALS: "seareader-workos-originals" },
    d1Databases: { DB: "seareader-workos-test" },
  }));
  t.after(() => miniflare.dispose());
  const DB = await miniflare.getD1Database("DB");
  for (const migration of migrations) {
    await DB.batch(migration.split(";").map((statement) => statement.trim())
      .filter(Boolean).map((statement) => DB.prepare(statement)));
  }

  const env = {
    DB,
    ALLOWED_EMAILS: email,
    AUTH_SECRET: "synthetic-test-auth-signing-secret-for-seareader",
    WORKOS_API_KEY: "sk_test_syntheticSeaReaderWorkOSKey",
    WORKOS_CLIENT_ID: "client_01SeaReader",
    WORKOS_REDIRECT_URI: `${siteOrigin}/auth/callback`,
  };
  const grants = new Map();
  const exchanges = [];
  const realFetch = globalThis.fetch;
  t.mock.method(globalThis, "fetch", async (input, init) => {
    const request = new Request(input, init);
    const url = new URL(request.url);
    if (["localhost", "127.0.0.1", "[::1]"].includes(url.hostname)) return realFetch(input, init);
    assert.equal(url.href, "https://api.workos.com/user_management/authenticate");
    assert.equal(request.method, "POST");
    const body = await request.json();
    exchanges.push(body.code);
    const grant = grants.get(body.code);
    if (body.grant_type !== "authorization_code" || !grant || typeof body.code_verifier !== "string" ||
        createHash("sha256").update(body.code_verifier).digest("base64url") !== grant.challenge) {
      return Response.json({ error: "invalid_grant" }, { status: 400 });
    }
    grants.delete(body.code);
    return Response.json({ user: grant.user, access_token: "test-provider-access-token" });
  });

  function call(path, { body, browserCookie, requestOrigin = siteOrigin, config = env,
                        method = body === undefined ? "GET" : "POST" } = {}) {
    const headers = new Headers();
    if (browserCookie) headers.set("Cookie", browserCookie);
    if (requestOrigin) headers.set("Origin", requestOrigin);
    if (body !== undefined) headers.set("Content-Type", "application/json");
    const request = new Request(`${siteOrigin}${path}`, {
      method, headers, body: JSON.stringify(body),
    });
    return worker.fetch(request, config);
  }

  async function authorize({ user = oauthUser, locale = "en", deviceName = "Test browser" } = {}) {
    const start = await call("/api/v1/auth/workos/start", { body: { locale, deviceName } });
    assert.equal(start.status, 200);
    const authorizationUrl = new URL((await start.json()).url);
    const code = `synthetic-code-${crypto.randomUUID()}`;
    grants.set(code, { challenge: authorizationUrl.searchParams.get("code_challenge"), user });
    const flowCookie = cookie(start, flowCookieName);
    assert.ok(flowCookie);
    const state = authorizationUrl.searchParams.get("state");
    function callback({ callbackState = state, browserCookie = flowCookie.split(";")[0] } = {}) {
      const query = new URLSearchParams({ code, state: callbackState });
      return call(`/auth/callback?${query}`, { browserCookie, requestOrigin: null });
    }
    return { authorizationUrl, code, flowCookie, callback };
  }

  async function native({ user = oauthUser, locale = "en", deviceName = "Native test" } = {}) {
    const codeVerifier = Buffer.from(crypto.getRandomValues(new Uint8Array(32))).toString("base64url");
    const codeChallenge = createHash("sha256").update(codeVerifier).digest("base64url");
    const response = await call("/api/v1/auth/native/start", { body: { locale, deviceName, codeChallenge } });
    assert.equal(response.status, 200);
    assert.equal(cookie(response, sessionCookieName), undefined);
    const { flowId, browserUrl, expiresIn } = await response.json();
    assert.match(flowId, /^[A-Za-z0-9_-]{43}$/);
    assert.equal(browserUrl, `${siteOrigin}/auth/native?flow=${flowId}`);
    assert.equal(expiresIn, 600);

    async function authorizeBrowser() {
      const browser = await call(`/auth/native?flow=${flowId}`, { requestOrigin: null });
      assert.equal(browser.status, 302);
      assert.equal(browser.headers.get("Referrer-Policy"), "no-referrer");
      const authorization = new URL(browser.headers.get("Location"));
      assert.equal(authorization.origin, "https://api.workos.com");
      assert.equal(authorization.searchParams.get("redirect_uri"), `${siteOrigin}/auth/callback`);
      assert.notEqual(authorization.searchParams.get("code_challenge"), codeChallenge);
      const browserCookie = cookie(browser, "__Host-seareader-native-workos").split(";")[0];
      const state = authorization.searchParams.get("state");
      const code = `synthetic-native-${crypto.randomUUID()}`;
      grants.set(code, { challenge: authorization.searchParams.get("code_challenge"), user });
      return {
        callback: (query = { code, state }, options = {}) =>
          call(`/auth/callback?${new URLSearchParams(query)}`, { browserCookie, requestOrigin: null, ...options }),
        state,
        browserCookie,
      };
    }

    const redeem = (overrides = {}) => call("/api/v1/auth/native/redeem", { body: { flowId, codeVerifier, ...overrides } });
    return { flowId, authorizeBrowser, redeem };
  }

  async function identity(response) {
    const sessionCookie = cookie(response, sessionCookieName);
    assert.match(sessionCookie, /^__Host-seareader=[a-f0-9]{64};/);
    const me = await call("/api/v1/me", { browserCookie: sessionCookie.split(";")[0] });
    assert.equal(me.status, 200);
    return me.json();
  }

  async function signIn(deviceName) {
    const flow = await native({ deviceName });
    const browser = await flow.authorizeBrowser();
    assert.equal((await browser.callback()).status, 303);
    const response = await flow.redeem();
    assert.equal(response.status, 200);
    const { accountId, deviceId } = await identity(response);
    const browserCookie = cookie(response, sessionCookieName).split(";")[0];
    const api = (path, body) => call(`/api/v1/${path}`, { browserCookie, body });
    const read = async (path, body) => {
      const result = await api(path, body);
      assert.equal(result.status, 200, `${deviceName} ${path}`);
      return result.json();
    };
    async function write(type, id, baseRev, value) {
      const operations = [{ opId: crypto.randomUUID(), type, id, baseRev, value }];
      const { results: [receipt] } = await read("sync/push", { operations });
      assert.equal(receipt.status, "applied");
      return receipt.entity;
    }
    // The upload path needs the Workers FixedLengthStream and the same D1 sessions as AuthKit.
    function original(bookId, method = "GET", body, revision) {
      const headers = { Cookie: browserCookie, Origin: siteOrigin };
      if (body) headers["Content-Length"] = String(body.length);
      const suffix = revision === undefined ? "" : `/revisions/${revision}`;
      return miniflare.dispatchFetch(`${siteOrigin}/api/v1/books/${encodeURIComponent(bookId)}/original${suffix}`,
        { method, headers, body });
    }
    const revoke = (id) => call(`/api/v1/devices/${id}`, { method: "DELETE", browserCookie });
    return { accountId, deviceId, read, write, api, original, revoke };
  }

  return { DB, env, exchanges, authorize, call, identity, native, signIn };
}

test("local exchange diagnostics stay anonymous and keep the pending device recoverable", async (t) => {
  const { native, env } = await fixture(t, "https://localhost:8787");
  delete env.ALLOWED_EMAILS;
  const warnings = [];
  t.mock.method(console, "warn", (...args) => warnings.push(args));
  const app = await native();
  const secret = "private-provider-detail";
  for (const [reason, reply] of [
    ["http_400", () => Response.json({ error: secret }, { status: 400 })],
    ["http_503", () => new Response(secret, { status: 503 })],
    ["network", () => { throw new TypeError(secret); }],
    ["timeout", () => { throw new DOMException(secret, "TimeoutError"); }],
    ["response", () => new Response(secret)],
    ["response", () => Response.json({ access_token: secret })],
  ]) {
    const attempt = await app.authorizeBrowser();
    globalThis.fetch.mock.mockImplementationOnce(reply);
    const result = await attempt.callback();
    assert.equal(result.headers.get("Location"), "/auth/native/result?locale=en&status=retry");
    assert.equal((await app.redeem()).status, 202);
    assert.deepEqual(warnings.splice(0), [[`WorkOS exchange failed: ${reason}`]]);
  }
  const next = await app.authorizeBrowser();
  assert.match((await next.callback()).headers.get("Location"), /status=success$/);
  assert.equal((await app.redeem()).status, 200);
  assert.deepEqual(warnings, []);
});

test("reopening native sign-in restores a damaged device label without duplicate devices", async (t) => {
  const { native, env, DB } = await fixture(t, "https://localhost:8787");
  delete env.ALLOWED_EMAILS;
  const warnings = [];
  t.mock.method(console, "warn", (...args) => warnings.push(args));
  const app = await native({ deviceName: "Hi 世界" });
  // Invalid UTF-8 and invalid base64 length both match the cookie alphabet.
  for (const damaged of ["gAAA", "A"]) {
    const attempt = await app.authorizeBrowser();
    const fields = attempt.browserCookie.split(".");
    assert.equal(fields.at(-2), "SGkg5LiW55WM");
    fields[fields.length - 2] = damaged;
    const result = await attempt.callback(undefined, { browserCookie: fields.join(".") });
    assert.equal(result.headers.get("Location"), "/auth/native/result?locale=en&status=retry");
    assert.deepEqual(warnings.splice(0), [["WorkOS exchange failed: device_label"]]);
    assert.equal((await app.redeem()).status, 202);
    assert.equal(await DB.prepare("SELECT COUNT(*) AS n FROM devices").first("n"), 0);
  }
  const next = await app.authorizeBrowser();
  assert.match((await next.callback()).headers.get("Location"), /status=success$/);
  assert.equal((await app.redeem()).status, 200);
  assert.deepEqual((await DB.prepare("SELECT name FROM devices").all()).results, [{ name: "Hi 世界" }]);
  assert.deepEqual(warnings, []);
});

for (const [label, site, allowlist, testKey] of [
  ["remote origin", origin, false, true],
  ["configured allowlist", "https://localhost:8787", true, true],
  ["non-test key", "https://localhost:8787", false, false],
]) {
  test(`exchange diagnostics stay silent with a ${label}`, async (t) => {
    // Exercise the exchange directly. Without an allowlist, the outer router
    // would stop remote and non-test configurations before any provider call.
    const callback = new URL("/auth/callback", site);
    const settings = workosSettings(new Request(callback), {
      WORKOS_REDIRECT_URI: callback.href,
      WORKOS_CLIENT_ID: "client_synthetic",
      WORKOS_API_KEY: testKey ? "sk_test_synthetic" : "sk_synthetic",
      ALLOWED_EMAILS: allowlist ? email : undefined,
    });
    assert.equal(settings.localWithoutAllowlist, false);
    const flow = await workosAuthorization(settings, { locale: "en", deviceName: "QA" });
    callback.search = new URLSearchParams({ state: flow.state, code: "test-code" });
    const warnings = [];
    t.mock.method(console, "warn", (...args) => warnings.push(args));
    const provider = t.mock.method(globalThis, "fetch", async () => new Response(null, { status: 503 }));
    const result = await completeWorkos(new Request(callback, {
      headers: { Cookie: flow.cookie.split(";")[0] },
    }), settings);
    assert.equal(provider.mock.callCount(), 1);
    assert.equal(result.user, undefined);
    assert.deepEqual(warnings, []);
  });
}

test("native WorkOS return pages match the app language for regional locale tags", async (t) => {
  const { call, native } = await fixture(t);
  for (const [locale, language, cancelled] of [
    ["en-US", "en", false],
    ["ja-JP", "ja", true],
    ["en_GB", "en", true],
    ["ja", "ja", false],
    ["zh-Hans-CN", "zh-Hans", false],
    ["ko-KR", "zh-Hans", true],
    ["en/invalid", "zh-Hans", true],
  ]) {
    const app = await native({ locale });
    const browser = await app.authorizeBrowser();
    const result = await browser.callback(cancelled ? { state: browser.state, error: "access_denied" } : undefined);
    const path = result.headers.get("Location");
    assert.equal(path, `/auth/native/result?locale=${language}&status=${cancelled ? "failed" : "success"}`, locale);
    const page = await call(path, { requestOrigin: null });
    assert.equal(page.status, 200);
    assert.ok((await page.text()).includes(`<html lang="${language}">`), locale);
    assert.equal((await app.redeem()).status, cancelled ? 410 : 200);
  }
});

test("only a current pending browser attempt suggests reopening the native sign-in page", async (t) => {
  const { call, native, DB } = await fixture(t);
  const interrupt = (browser) => browser.callback({ state: browser.state, code: "synthetic-unavailable" });
  const terminal = async (browser) => {
    const result = await interrupt(browser);
    assert.match(result.headers.get("Location"), /status=failed$/);
    assert.equal(cookie(result, sessionCookieName), undefined);
  };
  for (const [locale, action] of [
    ["zh-Hans", "重新打开登录网页"], ["en", "Reopen sign-in page"], ["ja", "サインインページを開き直す"],
  ]) {
    const app = await native({ locale });
    const first = await app.authorizeBrowser();
    const result = await interrupt(first);
    const path = result.headers.get("Location");
    assert.equal(result.status, 303);
    assert.equal(path, `/auth/native/result?locale=${locale}&status=retry`);
    assert.equal(cookie(result, sessionCookieName), undefined);
    assert.equal((await app.redeem()).status, 202);
    const page = await call(path);
    assert.equal(page.headers.get("Cache-Control"), "private, no-store");
    assert.equal(page.headers.get("Referrer-Policy"), "no-referrer");
    assert.equal(page.headers.get("Set-Cookie"), null);
    const html = await page.text();
    assert.ok(html.includes(action));
    assert.doesNotMatch(html, /<(script|form|a)\b/i);
    assert.ok(!html.includes(app.flowId) && !html.includes(first.state));
    const next = await app.authorizeBrowser();
    await terminal(first);
    const staleCancel = await first.callback({ state: first.state, error: "access_denied" });
    assert.match(staleCancel.headers.get("Location"), /status=failed$/);
    assert.equal((await app.redeem()).status, 202);
    assert.match((await next.callback()).headers.get("Location"), /status=success$/);
    await terminal(next);
    assert.equal((await app.redeem()).status, 200);
    // The passive tab carries no identity. Refreshing it cannot query or redeem the app's session.
    const refreshed = await call(path);
    assert.equal(refreshed.headers.get("Set-Cookie"), null);
    assert.equal(await refreshed.text(), html);
    await terminal(next);
    assert.equal((await app.redeem()).status, 410);
  }
  const expired = await native();
  const old = await expired.authorizeBrowser();
  await DB.prepare("UPDATE native_workos_flows SET expires_at = ? WHERE id = ?").bind(Date.now(), expired.flowId).run();
  await terminal(old);
  const cancelled = await native();
  const denied = await cancelled.authorizeBrowser();
  await denied.callback({ state: denied.state, error: "access_denied" });
  await terminal(denied);
  const disallowed = await native({ user: { ...oauthUser, email_verified: false } });
  const unverified = await disallowed.authorizeBrowser();
  assert.match((await unverified.callback()).headers.get("Location"), /status=failed$/);
  await terminal(unverified);
  assert.equal((await disallowed.redeem()).status, 410);
  const invalid = await call("/auth/native/result?locale=en&status=retry%3Cscript%3E");
  assert.doesNotMatch(await invalid.text(), /Reopen sign-in page|<script>|sign-in complete/);
  assert.equal((await DB.prepare("SELECT COUNT(*) AS n FROM devices").first()).n, 3);
});

test("cancelling a native WorkOS login leaves other devices free to finish in any order", async (t) => {
  const { native, identity } = await fixture(t);
  const flows = await Promise.all(["iOS", "Android", "macOS", "Windows"].map(async (deviceName) => {
    const app = await native({ deviceName });
    return { app, browser: await app.authorizeBrowser() };
  }));
  assert.equal(new Set(flows.map(({ browser }) => browser.state)).size, 4);
  const { app, browser } = flows.splice(1, 1)[0];
  const cancelled = await browser.callback({ error: "access_denied", state: browser.state });
  assert.equal(cancelled.status, 303);
  assert.equal(cookie(cancelled, sessionCookieName), undefined);
  assert.equal((await app.redeem()).status, 410);

  const sessions = [];
  while (flows.length) {
    for (const pending of flows) assert.equal((await pending.app.redeem()).status, 202);
    const next = flows.pop();
    assert.equal((await next.browser.callback()).status, 303);
    const result = await next.app.redeem();
    assert.equal(result.status, 200);
    sessions.push(await identity(result));
  }
  assert.equal(new Set(sessions.map(({ accountId }) => accountId)).size, 1);
  assert.equal(new Set(sessions.map(({ deviceId }) => deviceId)).size, 3);
  assert.equal((await app.redeem()).status, 410);
});

test("a cancelled phone can retry during simultaneous first sign-ins without leaving an extra device", async (t) => {
  const { native, identity, call } = await fixture(t);
  const names = ["Windows", "macOS", "iOS", "Android"];
  const flows = await Promise.all(names.map(async (deviceName) => {
    const app = await native({ deviceName });
    return { app, browser: await app.authorizeBrowser() };
  }));
  const cancelled = flows.pop();
  const result = await cancelled.browser.callback({ error: "access_denied", state: cancelled.browser.state });
  assert.equal(result.status, 303);
  assert.equal((await cancelled.app.redeem()).status, 410);
  const retry = await native({ deviceName: "Android" });
  const browser = await retry.authorizeBrowser();
  assert.notEqual(retry.flowId, cancelled.app.flowId);
  assert.notEqual(browser.state, cancelled.browser.state);
  flows.push({ app: retry, browser });

  const callbacks = await Promise.all(flows.map(({ browser }) => browser.callback()));
  for (const response of callbacks) {
    assert.equal(response.status, 303);
    assert.match(response.headers.get("Location"), /status=success$/);
    assert.equal(cookie(response, sessionCookieName), undefined);
  }
  const sessions = await Promise.all(flows.map(async ({ app }) => {
    const response = await app.redeem();
    assert.equal(response.status, 200);
    return { ...await identity(response), browserCookie: cookie(response, sessionCookieName).split(";")[0] };
  }));
  assert.equal(new Set(sessions.map((session) => session.accountId)).size, 1);
  assert.equal(new Set(sessions.map((session) => session.deviceId)).size, names.length);
  assert.equal((await cancelled.app.redeem()).status, 410);
  for (const { deviceId, browserCookie } of sessions) {
    const response = await call("/api/v1/devices", { browserCookie });
    assert.equal(response.status, 200);
    const { devices } = await response.json();
    assert.deepEqual(devices.map((device) => device.name).sort(), [...names].sort());
    assert.deepEqual(devices.filter((device) => device.isCurrent).map((device) => device.id), [deviceId]);
  }
});

test("native WorkOS authorization links the same account and issues exactly one app device", async (t) => {
  const { authorize, call, identity, native } = await fixture(t);
  const browser = await authorize();
  const browserIdentity = await identity(await browser.callback());
  const app = await native({ deviceName: "iOS 测试设备" });
  const pending = await app.redeem();
  assert.equal(pending.status, 202);
  assert.deepEqual(await pending.json(), { status: "pending" });
  assert.equal((await app.redeem({ codeVerifier: "x".repeat(43) })).status, 410);

  const browserAttempt = await app.authorizeBrowser();
  const forged = await browserAttempt.callback({ state: "forged", error: "access_denied" });
  assert.match(forged.headers.get("Location"), /workos=failed$/);
  assert.equal((await app.redeem()).status, 202);
  const result = await browserAttempt.callback();
  assert.equal(result.status, 303);
  assert.equal(result.headers.get("Location"), "/auth/native/result?locale=en&status=success");
  assert.equal(cookie(result, sessionCookieName), undefined);
  assert.match(await (await call(result.headers.get("Location"))).text(), /Return to SeaReader/);

  const attempts = await Promise.all([app.redeem(), app.redeem()]);
  assert.deepEqual(attempts.map((attempt) => attempt.status).sort(), [200, 410]);
  const session = attempts.find((attempt) => attempt.status === 200);
  const nativeIdentity = await identity(session);
  assert.equal(nativeIdentity.accountId, browserIdentity.accountId);
  assert.notEqual(nativeIdentity.deviceId, browserIdentity.deviceId);
  assert.deepEqual(await session.json(), {
    account: { id: nativeIdentity.accountId, email },
    device: { id: nativeIdentity.deviceId, name: "iOS 测试设备" }, reauthAt: null,
  });
  const browserCookie = cookie(session, sessionCookieName).split(";")[0];
  assert.equal((await call("/api/v1/sync/snapshot", { browserCookie })).status, 200);
  assert.equal((await app.redeem()).status, 410);
});

test("four native WorkOS logins share a library across local sign-out and remote revocation from the website", async (t) => {
  const { signIn, identity, call, authorize } = await fixture(t);
  const names = ["Windows", "macOS", "iOS", "Android"];
  const devices = [];
  for (const name of names) devices.push(await signIn(name));
  const [windows, mac, ios, android] = devices;
  assert.equal(new Set(devices.map((d) => d.accountId)).size, 1);
  assert.equal(new Set(devices.map((d) => d.deviceId)).size, 4);
  const registry = (await ios.read("devices")).devices;
  assert.deepEqual(registry.map((d) => d.name).sort(), [...names].sort());
  assert.deepEqual(registry.filter((d) => d.isCurrent).map((d) => d.id), [ios.deviceId]);

  const sha256 = createHash("sha256").update("海港 · Harbor · 항구 · 港灣 · みなと · ميناء").digest("hex");
  const bookId = `txt:${sha256}`;
  const anchor = (offset) => ({ type: "txt", encoding: "utf-8", offset });
  const book = await windows.write("book.upsert", bookId, 0, { format: "txt", sha256, title: "海港" });
  const first = await android.read("sync/snapshot");
  assert.deepEqual(first.books, [book]);
  const position = await android.write("progress.set", bookId, 0, { bookId, anchor: anchor(5) });
  const mark = await ios.write("bookmark.upsert", "port", 0, { bookId, anchor: anchor(14), label: "항구" });
  const delta = await mac.read(`sync/pull?cursor=${first.cursor}`);
  assert.deepEqual(delta.changes.map((change) => change.entity), [position, mark]);
  const next = await mac.write("progress.set", bookId, position.rev, { bookId, anchor: anchor(21) });
  const expected = await windows.read("sync/snapshot");
  assert.deepEqual(expected, { books: [book], progress: [next], bookmarks: [mark], conflicts: [], cursor: delta.cursor + 1 });
  for (const device of devices.slice(1)) assert.deepEqual(await device.read("sync/snapshot"), expected);

  await android.read("auth/logout", {});
  assert.equal((await android.api("sync/snapshot")).status, 401);
  for (const device of [windows, mac, ios]) assert.deepEqual(await device.read("sync/snapshot"), expected);
  const rejoined = await signIn("Android");
  assert.equal(rejoined.accountId, android.accountId);
  assert.notEqual(rejoined.deviceId, android.deviceId);
  assert.deepEqual(await rejoined.read("sync/snapshot"), expected);
  assert.equal((await android.api("sync/snapshot")).status, 401);

  const browser = await authorize({ deviceName: "Website" });
  const session = await browser.callback();
  const web = await identity(session);
  assert.equal(web.accountId, ios.accountId);
  const browserCookie = cookie(session, sessionCookieName).split(";")[0];
  const listDevices = async () => (await (await call("/api/v1/devices", { browserCookie })).json()).devices;
  const registered = await listDevices();
  assert.deepEqual(registered.map((d) => d.name).sort(), [...names, "Website"].sort());
  assert.deepEqual(registered.filter((d) => d.isCurrent).map((d) => d.id), [web.deviceId]);
  const target = registered.find((d) => d.name === "iOS");
  assert.equal(target.id, ios.deviceId);
  assert.equal((await call(`/api/v1/devices/${target.id}`, { method: "DELETE", browserCookie })).status, 200);
  assert.equal((await ios.api("sync/snapshot")).status, 401);
  const operations = [{ opId: crypto.randomUUID(), type: "progress.set", id: bookId, baseRev: next.rev,
    value: { bookId, anchor: anchor(35) } }];
  assert.equal((await ios.api("sync/push", { operations })).status, 401);
  const replacement = await signIn("iOS");
  assert.notEqual(replacement.deviceId, ios.deviceId);
  assert.equal(replacement.accountId, web.accountId);
  assert.equal((await ios.api("sync/snapshot")).status, 401);
  const current = [windows, mac, rejoined, replacement];
  assert.deepEqual((await listDevices()).map((d) => d.id).sort(), [web.deviceId, ...current.map((d) => d.deviceId)].sort());
  for (const device of current) assert.deepEqual(await device.read("sync/snapshot"), expected);
});

test("revoking an EPUB reader blocks original access while other WorkOS devices keep both mobile anchors", async (t) => {
  const { signIn } = await fixture(t);
  const windows = await signIn("Windows");
  const mac = await signIn("macOS");
  const ios = await signIn("iOS");
  const android = await signIn("Android");
  assert.equal(new Set([windows, mac, ios, android].map((device) => device.deviceId)).size, 4);
  const fixtures = new URL("../../native/tests/FormatFeed/epub-exchange/", import.meta.url);
  const bytes = await readFile(new URL("en.epub", fixtures));
  const sha256 = createHash("sha256").update(bytes).digest("hex");
  const bookId = `epub:${sha256}`;
  async function anchorFrom(platform, collection) {
    const exported = JSON.parse(await readFile(new URL(`from-${platform}.json`, fixtures), "utf8"));
    const [record] = exported[collection];
    assert.equal(record.bookId, sha256);
    assert.match(record.position, /^native-epub:/);
    const { chapter, offset, context } = JSON.parse(record.position.slice("native-epub:".length));
    return { type: "epub", chapter, offset, context };
  }
  await windows.write("book.upsert", bookId, 0, { format: "epub", sha256, title: "Harbor Reading Log" });
  const upload = await windows.original(bookId, "PUT", bytes);
  assert.equal(upload.status, 200, await upload.clone().text());
  const { book } = await upload.json();
  assert.equal(book.hasOriginal, true);
  async function verifyDownload(device) {
    const response = await device.original(bookId);
    assert.equal(response.status, 200);
    assert.equal(response.headers.get("X-Content-SHA256"), sha256);
    assert.deepEqual(Buffer.from(await response.arrayBuffer()), bytes);
  }
  await verifyDownload(ios);
  const progress = await ios.write("progress.set", bookId, 0,
    { bookId, anchor: await anchorFrom("ios", "nativeEpubPositions") });
  const mark = await android.write("bookmark.upsert", "harbor", 0,
    { bookId, anchor: await anchorFrom("android", "bookmarks"), label: "港灣 · 항구 · ميناء" });
  const expected = { type: "epub", chapter: 1, offset: 0, context: "English closing marker." };
  assert.deepEqual(progress.anchor, expected);
  assert.deepEqual(mark.anchor, expected);
  assert.equal(mark.label, "港灣 · 항구 · ميناء");
  const before = await mac.read("sync/snapshot");
  assert.deepEqual(before.books, [book]);
  assert.deepEqual(before.progress, [progress]);
  assert.deepEqual(before.bookmarks, [mark]);
  const remove = (device, rev) => device.original(bookId, "DELETE", undefined, rev);
  assert.equal((await remove(android, "bad")).status, 404);
  assert.equal((await android.original(bookId, "PUT", bytes, book.rev)).status, 405);
  const removed = { ...book, rev: book.rev + 1, hasOriginal: false };
  assert.deepEqual(await (await remove(ios, book.rev)).json(), { book: removed });
  for (const device of [windows, mac, android, ios]) {
    assert.equal((await device.original(bookId)).status, 404);
    const snapshot = await device.read("sync/snapshot");
    assert.deepEqual(snapshot.books, [removed]);
    assert.deepEqual(snapshot.progress, [progress]);
    assert.deepEqual(snapshot.bookmarks, [mark]);
  }
  assert.equal((await android.original(bookId, "PUT", bytes)).status, 200);
  assert.equal((await remove(ios, book.rev)).status, 409);
  const restored = await mac.read("sync/snapshot");
  assert.deepEqual(restored.books, [{ ...book, rev: removed.rev + 1 }]);
  assert.deepEqual(restored.progress, [progress]);
  assert.deepEqual(restored.bookmarks, [mark]);
  assert.equal((await mac.revoke(ios.deviceId)).status, 200);
  assert.equal((await remove(ios, removed.rev + 1)).status, 401);
  for (const method of ["GET", "PUT", "DELETE"]) {
    assert.equal((await ios.original(bookId, method, method === "PUT" ? bytes : undefined)).status, 401);
  }
  const rejoined = await signIn("iOS");
  assert.notEqual(rejoined.deviceId, ios.deviceId);
  assert.equal((await ios.original(bookId)).status, 401);
  for (const device of [windows, mac, android, rejoined]) {
    await verifyDownload(device);
    assert.deepEqual(await device.read("sync/snapshot"), restored);
  }
});

test("native WorkOS authorization rejects cross-origin starts, expired flows, superseded browsers and cancellation", async (t) => {
  const { DB, call, native } = await fixture(t);
  const start = "/api/v1/auth/native/start";
  const body = { deviceName: "Android", codeChallenge: "x".repeat(43) };
  assert.equal((await call(start, { body, requestOrigin: "https://other.test" })).status, 403);
  assert.equal((await call(start, { body: { ...body, codeChallenge: "invalid" } })).status, 400);
  const expired = await native();
  await DB.prepare("UPDATE native_workos_flows SET expires_at = ? WHERE id = ?").bind(Date.now(), expired.flowId).run();
  assert.equal((await call(`/auth/native?flow=${expired.flowId}`)).status, 410);
  assert.equal((await expired.redeem()).status, 410);

  const cancelled = await native();
  const previous = await cancelled.authorizeBrowser();
  const browserAttempt = await cancelled.authorizeBrowser();
  const superseded = await previous.callback();
  assert.match(superseded.headers.get("Location"), /status=failed$/);
  assert.equal((await cancelled.redeem()).status, 202);
  const result = await browserAttempt.callback({ state: browserAttempt.state, error: "access_denied" });
  assert.match(result.headers.get("Location"), /status=failed$/);
  assert.equal((await cancelled.redeem()).status, 410);
  assert.equal((await DB.prepare("SELECT COUNT(*) AS count FROM devices").first()).count, 0);
});

test("WorkOS availability respects the configured origin and preserves the email-code response", async (t) => {
  const { env, call } = await fixture(t);
  const availability = "/api/v1/auth/availability";
  const start = "/api/v1/auth/workos/start";
  const emailConfig = { ...env, AUTH_FROM: "signin@example.test", EMAIL: { async send() {} } };
  assert.deepEqual(await (await call(availability)).json(), {
    registrationOpen: true, workosAvailable: true, emailCodeAvailable: false,
  });
  assert.deepEqual(await (await call(availability, { config: emailConfig })).json(), {
    registrationOpen: true, workosAvailable: true, emailCodeAvailable: false,
  });
  for (const path of ["/api/v1/auth/start", "/api/v1/auth/verify"]) {
    const response = await call(path, { config: emailConfig, body: {} });
    assert.equal(response.status, 403);
    assert.deepEqual(await response.json(), { error: "workos_required" });
  }
  const mismatch = { ...emailConfig, WORKOS_REDIRECT_URI: "https://another.test/auth/callback" };
  assert.deepEqual(await (await call(availability, { config: mismatch })).json(), { registrationOpen: true });
  assert.deepEqual(await (await call(availability, { config: { ...env, ALLOWED_EMAILS: undefined } })).json(),
    { registrationOpen: false });
  const body = { locale: "en", deviceName: "Browser" };
  assert.equal((await call(start, { body, requestOrigin: "https://another.test" })).status, 403);
});

test("WorkOS requires browser state and exchanges the code with its PKCE verifier", async (t) => {
  const { authorize, exchanges, identity } = await fixture(t);
  const { authorizationUrl, code, flowCookie, callback } = await authorize({ locale: "ja" });
  assert.equal(authorizationUrl.origin + authorizationUrl.pathname, "https://api.workos.com/user_management/authorize");
  assert.equal(authorizationUrl.searchParams.get("provider"), "authkit");
  assert.equal(authorizationUrl.searchParams.get("response_type"), "code");
  assert.equal(authorizationUrl.searchParams.get("redirect_uri"), `${origin}/auth/callback`);
  assert.equal(authorizationUrl.searchParams.get("code_challenge_method"), "S256");
  assert.match(authorizationUrl.searchParams.get("code_challenge"), /^[\w-]{43}$/);
  assert.ok(authorizationUrl.searchParams.get("state"));
  assert.match(flowCookie, /; Path=\/; Secure; HttpOnly; SameSite=Lax(?:;|$)/);

  for (const parameters of [{ browserCookie: "" }, { callbackState: "wrong-state" }]) {
    const failure = await callback(parameters);
    assert.equal(failure.status, 303);
    assert.match(failure.headers.get("Location"), /\?workos=failed$/);
    assert.equal(cookie(failure, sessionCookieName), undefined);
  }
  assert.deepEqual(exchanges, []);

  const success = await callback();
  assert.equal(success.status, 303);
  assert.equal(success.headers.get("Location"), "/ja/account/?workos=success");
  assert.match(cookie(success, flowCookieName), /Max-Age=0/);
  assert.deepEqual(exchanges, [code]);
  assert.equal((await identity(success)).email, email);
  const replay = await callback();
  assert.match(replay.headers.get("Location"), /\?workos=failed$/);
  assert.equal(cookie(replay, sessionCookieName), undefined);
});

test("the Workers runtime exchanges WorkOS codes without forwarding a provider redirect", async (t) => {
  const workerDirectory = fileURLToPath(new URL("../worker/", import.meta.url));
  let providerCalls = 0;
  const runtime = new Miniflare(convertV4MiniflareOptions({
    modulesRoot: workerDirectory,
    compatibilityDate: config.compatibility_date,
    compatibilityFlags: config.compatibility_flags,
    modules: [
      { type: "ESModule", path: join(workerDirectory, "workos-test-entry.mjs"), contents: `
        import { completeWorkos, workosAuthorization } from "./workos.mjs";
        export default {
          async fetch() {
            const settings = {
              clientId: "client_01SeaReader",
              apiKey: "sk_test_syntheticSeaReaderWorkOSKey",
              redirectUri: "https://seareader.test/auth/callback",
            };
            const flow = await workosAuthorization(settings, { locale: "en", deviceName: "Test device" });
            const callback = new URL(settings.redirectUri);
            callback.search = new URLSearchParams({ code: "test-code", state: flow.state });
            const cookie = flow.cookie.split(";")[0];
            const identity = await completeWorkos(new Request(callback, { headers: { Cookie: cookie } }), settings);
            return Response.json(identity.user ?? null);
          },
        };
      ` },
      ...["workos.mjs", "http.mjs"].map((file) => ({ type: "ESModule", path: join(workerDirectory, file) })),
    ],
    async outboundService(request) {
      providerCalls += 1;
      assert.equal(request.url, "https://api.workos.com/user_management/authenticate");
      assert.equal(request.method, "POST");
      assert.equal((await request.json()).code, "test-code");
      return providerCalls === 1 ? Response.json({ user: oauthUser }) : Response.redirect("https://redirect.invalid/", 307);
    },
  }));
  t.after(() => runtime.dispose());
  assert.deepEqual(await (await runtime.dispatchFetch(origin)).json(), oauthUser);
  assert.equal(await (await runtime.dispatchFetch(origin)).json(), null);
  assert.equal(providerCalls, 2);
});

test("WorkOS allows verified invitees to keep their SeaReader account and rejects identity conflicts", async (t) => {
  const { DB, authorize, identity } = await fixture(t);
  const existingAccount = "existing-seareader-account";
  await DB.prepare("INSERT INTO accounts (id, email, created_at) VALUES (?, ?, ?)")
    .bind(existingAccount, email, Date.now()).run();

  for (const user of [
    { ...oauthUser, email_verified: false },
    { ...oauthUser, email: "uninvited@example.test" },
  ]) {
    const { callback } = await authorize({ user });
    const failure = await callback();
    assert.equal(failure.headers.get("Location"), "/en/account/?workos=failed");
    assert.equal(cookie(failure, sessionCookieName), undefined);
  }

  const first = await authorize({ user: { ...oauthUser, email: email.toUpperCase() } });
  const firstIdentity = await identity(await first.callback());
  assert.equal(firstIdentity.accountId, existingAccount);
  assert.equal(firstIdentity.email, email);
  const second = await authorize({ deviceName: "Another browser" });
  const secondIdentity = await identity(await second.callback());
  assert.equal(secondIdentity.accountId, existingAccount);
  assert.notEqual(firstIdentity.deviceId, secondIdentity.deviceId);

  const conflict = await authorize({ user: { ...oauthUser, id: "user_02SeaReader" } });
  const failure = await conflict.callback();
  assert.equal(failure.headers.get("Location"), "/en/account/?workos=failed");
  assert.equal(cookie(failure, sessionCookieName), undefined);
  assert.equal(await DB.prepare("SELECT COUNT(*) AS count FROM devices").first("count"), 2);
});

test("loopback preview can use a WorkOS test key without an invitation list", async (t) => {
  const { env, authorize, call, identity } = await fixture(t, "https://localhost:8787");
  delete env.ALLOWED_EMAILS;
  const availability = "/api/v1/auth/availability";
  assert.deepEqual(await (await call(availability, { config: { ...env, WORKOS_API_KEY: "sk_live_syntheticKey" } })).json(),
    { registrationOpen: false });
  const { callback } = await authorize({ locale: "zh-Hans" });
  const success = await callback();
  assert.equal(success.headers.get("Location"), "/account/?workos=success");
  assert.equal((await identity(success)).email, email);
});
