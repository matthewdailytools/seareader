import assert from "node:assert/strict";
import { createHash, randomBytes, randomUUID } from "node:crypto";
import { once } from "node:events";
import { readFile, readdir, writeFile } from "node:fs/promises";
import { createServer } from "node:https";
import { createRequire } from "node:module";
import { join } from "node:path";
import { Readable } from "node:stream";
import { pipeline } from "node:stream/promises";

const [site, keyFile, certFile, readyFile] = process.argv.slice(2);
assert.ok(readyFile, "Expected a scratch website, TLS key, certificate and ready file");
const { Miniflare, convertV4MiniflareOptions } = createRequire(join(site, "package.json"))("miniflare");
const config = JSON.parse(await readFile(join(site, "wrangler.jsonc"), "utf8"));
const entry = join(site, config.main);
const modulesRoot = join(site, "worker");
const sources = (await readdir(modulesRoot)).filter(name => name.endsWith(".mjs")).map(name => join(modulesRoot, name));
const grants = new Map();
const clientId = "client_SeaReaderWindowsFixture";
const apiKey = `sk_test_${randomBytes(24).toString("hex")}`;
const user = { id: "user_SeaReaderWindowsFixture", email: "win-reader@example.test", email_verified: true };
const server = createServer({ key: await readFile(keyFile), cert: await readFile(certFile) });
server.listen(0, "127.0.0.1");
await once(server, "listening");
const origin = `https://127.0.0.1:${server.address().port}`;
const callback = `${origin}/auth/callback`;

const runtime = new Miniflare(convertV4MiniflareOptions({
  compatibilityDate: config.compatibility_date,
  compatibilityFlags: config.compatibility_flags,
  modulesRoot,
  modules: [entry, ...sources.filter(path => path !== entry)].map(path => ({ type: "ESModule", path })),
  d1Databases: { DB: "windows-cloud-test" },
  r2Buckets: { ORIGINALS: "windows-cloud-test" },
  bindings: {
    ALLOWED_EMAILS: user.email,
    AUTH_SECRET: randomBytes(32).toString("hex"),
    WORKOS_API_KEY: apiKey,
    WORKOS_CLIENT_ID: clientId,
    WORKOS_REDIRECT_URI: callback,
  },
  async outboundService(request) {
    if (request.url !== "https://api.workos.com/user_management/authenticate" || request.method !== "POST") {
      return new Response(null, { status: 403 });
    }
    const { client_id, client_secret, grant_type, code, code_verifier } = await request.json();
    const challenge = typeof code_verifier === "string" && createHash("sha256").update(code_verifier).digest("base64url");
    if (client_id !== clientId || client_secret !== apiKey || grant_type !== "authorization_code" ||
        !challenge || grants.get(code) !== challenge) {
      return Response.json({ error: "invalid_grant" }, { status: 400 });
    }
    grants.delete(code);
    return Response.json({ user });
  },
}));

function authorize(url) {
  const params = url.searchParams;
  const state = params.get("state");
  const challenge = params.get("code_challenge");
  if (params.get("client_id") !== clientId || params.get("redirect_uri") !== callback ||
      params.get("response_type") !== "code" || params.get("code_challenge_method") !== "S256" ||
      !state || !challenge || !/^[A-Za-z0-9_-]{43}$/.test(state) || !/^[A-Za-z0-9_-]{43}$/.test(challenge)) {
    return new Response(null, { status: 400 });
  }
  const code = randomUUID();
  grants.set(code, challenge);
  return Response.redirect(`${callback}?${new URLSearchParams({ code, state })}`, 302);
}

async function respond(request) {
  if (!request.url?.startsWith("/") || request.url.startsWith("//") || request.headers.host !== new URL(origin).host) {
    return new Response(null, { status: 400 });
  }
  const url = new URL(request.url, origin);
  if (request.method === "GET" && url.pathname === "/__fixture/authorize") return authorize(url);
  if (!url.pathname.startsWith("/api/v1/") && !url.pathname.startsWith("/auth/")) {
    return new Response(null, { status: 404 });
  }
  // Android pins its API origin. Only the isolated relay maps that header
  // to the loopback server, matching the URL mapped by the test connection.
  if (process.argv[6] === "--mobile-relay" && request.headers["x-relay-client"] === "android" &&
      ["POST", "PUT", "DELETE"].includes(request.method) &&
      request.headers.origin === "https://seareader-staging.onlinefreetools.org") {
    request.headers.origin = origin;
  }
  const params = { method: request.method, headers: request.headers, redirect: "manual" };
  if (request.method !== "GET" && request.method !== "HEAD") {
    params.body = Readable.toWeb(request);
    params.duplex = "half";
  }
  return runtime.dispatchFetch(url, params);
}

try {
  const database = await runtime.getD1Database("DB");
  const migrations = join(site, "migrations");
  for (const file of (await readdir(migrations)).filter(name => name.endsWith(".sql")).sort()) {
    const sql = await readFile(join(migrations, file), "utf8");
    await database.batch(sql.split(";").map(statement => statement.trim()).filter(Boolean).map(statement => database.prepare(statement)));
  }
  server.on("request", async (request, reply) => {
    try {
      const response = await respond(request);
      const headers = Object.fromEntries(response.headers);
      delete headers["transfer-encoding"];
      delete headers["set-cookie"];
      const cookies = response.headers.getSetCookie();
      if (cookies.length) headers["set-cookie"] = cookies;
      reply.writeHead(response.status, headers);
      if (response.body) await pipeline(Readable.fromWeb(response.body), reply);
      else reply.end();
    } catch (error) {
      console.error(`Windows cloud fixture request failed (${error.name}).`);
      if (reply.headersSent) reply.destroy();
      else reply.writeHead(500).end();
    }
  });
  await writeFile(readyFile, origin, { flag: "wx" });
  process.stdin.resume();
  await once(process.stdin, "end");
} finally {
  server.close();
  server.closeAllConnections();
  await runtime.dispose();
}
