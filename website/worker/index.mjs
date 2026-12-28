import { authenticate, checkOrigin, handleAuth } from "./auth.mjs";
import { error, HttpError, json } from "./http.mjs";
import { cleanOriginals, handleOriginal } from "./originals.mjs";
import { handleSync, snapshot } from "./sync.mjs";

const recentVerificationMs = 5 * 60 * 1000;
const expiredCookie = "__Host-seareader=; Path=/; Secure; HttpOnly; SameSite=Lax; Max-Age=0";

async function deleteAccount(env, who, ctx) {
  const { DB } = env;
  const { accountId, deviceId, email } = who;
  const earliest = Date.now() - recentVerificationMs;
  if (!who.reauthAt || who.reauthAt < earliest) throw error(403, "reauth_required");
  const deleting = `EXISTS (SELECT 1 FROM accounts WHERE id = ? AND state = 'deleting')`;
  const [result] = await DB.batch([
    DB.prepare(`UPDATE accounts SET state = 'deleting' WHERE id = ? AND state = 'active' AND EXISTS (
      SELECT 1 FROM devices WHERE id = ? AND account_id = ? AND revoked_at IS NULL AND reauth_at >= ?
    )`).bind(accountId, deviceId, accountId, earliest),
    DB.prepare(`UPDATE sync_originals SET state = 'deleting', started_at = CASE WHEN state = 'ready' THEN 0 ELSE started_at END
      WHERE account_id = ? AND ${deleting}`).bind(accountId, accountId),
    DB.prepare(`DELETE FROM sync_events WHERE account_id = ? AND ${deleting}`).bind(accountId, accountId),
    DB.prepare(`DELETE FROM sync_receipts WHERE account_id = ? AND ${deleting}`).bind(accountId, accountId),
    DB.prepare(`DELETE FROM sync_records WHERE account_id = ? AND ${deleting}`).bind(accountId, accountId),
    DB.prepare(`DELETE FROM sync_conflict_history WHERE account_id = ? AND ${deleting}`).bind(accountId, accountId),
    DB.prepare(`DELETE FROM devices WHERE account_id = ? AND ${deleting}`).bind(accountId, accountId),
    DB.prepare(`DELETE FROM auth_challenges WHERE email = ? AND ${deleting}`).bind(email, accountId),
  ]);
  if (!result.meta.changes) throw error(403, "reauth_required");
  ctx.waitUntil(cleanOriginals(env, accountId).catch(() => console.error("SeaReader account cleanup will retry")));
  return json({ ok: true }, 200, { "Set-Cookie": expiredCookie });
}

async function api(request, env, ctx, path) {
  if (!checkOrigin(request)) throw error(403, "forbidden_origin");
  const authResponse = await handleAuth(request, env);
  if (authResponse) return authResponse;

  if (!path.startsWith("/api/v1/")) throw error(404, "not_found");
  const who = await authenticate(request, env);
  if (!who) throw error(401, "unauthenticated");

  if (path === "/api/v1/account") {
    if (request.method !== "DELETE") throw error(405, "method_not_allowed");
    return deleteAccount(env, who, ctx);
  }
  if (path === "/api/v1/account/export") {
    if (request.method !== "GET") throw error(405, "method_not_allowed");
    const history = await env.DB.prepare(`SELECT book_id, op_id, payload FROM sync_conflict_history
      WHERE account_id = ? ORDER BY book_id, op_id`).bind(who.accountId).all();
    return json({ schema: "seareader.cloud.export", version: 1, ...await snapshot(env.DB, who.accountId),
      conflictHistory: history.results.map(row => ({ bookId: row.book_id, id: row.op_id, ...JSON.parse(row.payload) })) },
      200, { "Content-Disposition": "attachment; filename=seareader-cloud.json" });
  }
  return await handleSync(request, env, who, path) ?? await handleOriginal(request, env, who, path) ??
    json({ error: "not_found" }, 404);
}

export default {
  async fetch(request, env, ctx) {
    const path = new URL(request.url).pathname;
    if (!path.startsWith("/api/") && path !== "/api" && !path.startsWith("/auth/")) return env.ASSETS.fetch(request);

    try {
      return await api(request, env, ctx, path);
    } catch (cause) {
      if (cause instanceof HttpError) return json({ error: cause.message }, cause.status);
      console.error("SeaReader API request failed", request.method, cause?.name ?? "Error");
      return json({ error: "service_unavailable" }, 503);
    }
  },

  async scheduled(_event, env) {
    await cleanOriginals(env);
    const cutoff = Date.now() - 24 * 60 * 60 * 1000;
    await env.DB.batch([
      env.DB.prepare("DELETE FROM auth_challenges WHERE expires_at < ?").bind(cutoff),
      env.DB.prepare("DELETE FROM devices WHERE expires_at < ? OR revoked_at < ?").bind(cutoff, cutoff),
      env.DB.prepare("DELETE FROM native_workos_flows WHERE expires_at <= ?").bind(Date.now()),
    ]);
  },
};
