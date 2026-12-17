import { error, json, readJson } from "./http.mjs";
import { base64url, workosAuthorization, workosChallenge } from "./workos.mjs";

const flowLifetimeSeconds = 10 * 60;
const flowToken = /^[A-Za-z0-9_-]{43}$/;
const browserPage = {
  en: {
    success: ["SeaReader sign-in complete", "Return to SeaReader to finish signing in."],
    retry: ["Check SeaReader to continue", "If the app is still waiting, choose <strong>Reopen sign-in page</strong> or <strong>Reopen Browser.</strong> If you’re already signed in, close this tab."],
    failed: ["SeaReader sign-in could not finish", "Return to SeaReader. If you’re signed out, start sign-in again."],
  },
  "zh-Hans": {
    success: ["SeaReader 登录已授权", "请返回 SeaReader 完成登录。"],
    retry: ["请返回 SeaReader 查看登录状态", "如果应用仍在等待，请点<strong>“重新打开登录网页”</strong>或<strong>“重新打开浏览器”。</strong>已登录可直接关闭此页。"],
    failed: ["SeaReader 登录未完成", "请返回 SeaReader。如果尚未登录，请重新发起登录。"],
  },
  ja: {
    success: ["SeaReader のサインインが承認されました", "SeaReader に戻り、サインインを完了してください。"],
    retry: ["SeaReader でサインイン状況を確認してください", "アプリが待機中なら<strong>「サインインページを開き直す」</strong>または<strong>「ブラウザを開き直す」</strong>を選んでください。サインイン済みならこのページを閉じてください。"],
    failed: ["SeaReader のサインインが完了しませんでした", "SeaReader に戻り、サインインしていない場合は、もう一度お試しください。"],
  },
};

function language(locale) {
  if (typeof locale !== "string") return "zh-Hans";
  // Older native clients send system identifiers such as en-US or ja_JP.
  try {
    const code = new Intl.Locale(locale.replaceAll("_", "-")).language;
    return Object.hasOwn(browserPage, code) ? code : "zh-Hans";
  } catch {
    return "zh-Hans";
  }
}

export async function startNativeWorkos(request, db, normalizeDeviceName) {
  const body = await readJson(request, 4096);
  const deviceName = normalizeDeviceName(body?.deviceName);
  const challenge = body?.codeChallenge;
  if (!deviceName || typeof challenge !== "string" || !flowToken.test(challenge)) throw error(400, "invalid_request");
  const flowId = base64url(crypto.getRandomValues(new Uint8Array(32)));
  const url = new URL("/auth/native", request.url);
  url.searchParams.set("flow", flowId);
  await db.prepare(`INSERT INTO native_workos_flows (id, challenge, locale, device_name, expires_at)
    VALUES (?, ?, ?, ?, ?)`)
    .bind(flowId, challenge, language(body.locale), deviceName, Date.now() + flowLifetimeSeconds * 1000).run();
  return json({ flowId, browserUrl: url.href, expiresIn: flowLifetimeSeconds });
}

export async function openNativeWorkos(request, db, settings) {
  const flowId = new URL(request.url).searchParams.get("flow");
  if (!flowToken.test(flowId ?? "")) throw error(400, "invalid_request");
  const flow = await db.prepare(`SELECT locale, device_name AS deviceName FROM native_workos_flows
    WHERE id = ? AND expires_at > ? AND account_id IS NULL AND rejected = 0`).bind(flowId, Date.now()).first();
  if (!flow) return nativeWorkosResult("zh-Hans", "failed", 410);

  const { url, state, cookie } = await workosAuthorization(settings, { ...flow, flowId });
  // A new browser attempt supersedes the previous attempt for this device flow.
  const result = await db.prepare(`UPDATE native_workos_flows SET browser_state = ?
    WHERE id = ? AND expires_at > ? AND account_id IS NULL AND rejected = 0`).bind(state, flowId, Date.now()).run();
  if (result.meta.changes !== 1) return nativeWorkosResult(flow.locale, "failed", 410);
  return new Response(null, { status: 302, headers: {
    Location: url,
    "Cache-Control": "private, no-store",
    "Referrer-Policy": "no-referrer",
    "Set-Cookie": cookie,
  } });
}

export function nativeWorkosResult(locale, outcome, status = 200) {
  const lang = language(locale);
  const [title, message] = browserPage[lang][outcome === "success" || outcome === "retry" ? outcome : "failed"];
  const html = `<!doctype html><html lang="${lang}"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1"><title>${title}</title>
<meta name="robots" content="noindex"><link rel="stylesheet" href="/assets/site.css"></head>
<body class="native-result"><main>
<img src="/assets/logo.png" width="64" height="64" alt="">
<h1>${title}</h1><p>${message}</p></main></body></html>`;
  return new Response(html, { status, headers: {
    "Content-Type": "text/html; charset=utf-8",
    "Cache-Control": "private, no-store",
    "Content-Security-Policy": "default-src 'none'; style-src 'self'; img-src 'self'; form-action 'none'; base-uri 'none'; frame-ancestors 'none'",
    "Referrer-Policy": "no-referrer",
    "X-Content-Type-Options": "nosniff",
  } });
}

export async function redeemNativeWorkos(request, db, newDeviceSession, allowed) {
  const body = await readJson(request, 4096);
  const { flowId, codeVerifier } = body ?? {};
  if (typeof flowId !== "string" || !flowToken.test(flowId) || typeof codeVerifier !== "string" || !flowToken.test(codeVerifier)) {
    throw error(400, "invalid_request");
  }
  const now = Date.now();
  const challenge = await workosChallenge(codeVerifier);
  const flow = await db.prepare(`SELECT f.account_id AS accountId, f.rejected, a.email, f.device_name AS deviceName
    FROM native_workos_flows f LEFT JOIN accounts a ON a.id = f.account_id AND a.state = 'active'
    WHERE f.id = ? AND f.challenge = ? AND f.expires_at > ?`).bind(flowId, challenge, now).first();
  if (!flow || flow.rejected || (flow.accountId && !allowed(flow.email))) throw error(410, "native_flow_expired");
  if (!flow.accountId) return json({ status: "pending" }, 202);

  const device = await newDeviceSession(now);
  // Creating the device and consuming the flow are atomic, including competing redemptions.
  const [created] = await db.batch([
    db.prepare(`INSERT INTO devices (id, account_id, name, session_hash, created_at, last_seen_at, expires_at)
      SELECT ?, f.account_id, f.device_name, ?, ?, ?, ? FROM native_workos_flows f
      JOIN accounts a ON a.id = f.account_id AND a.state = 'active'
      WHERE f.id = ? AND f.challenge = ? AND f.expires_at > ? AND f.rejected = 0 AND a.email = ?`)
      .bind(device.id, device.hash, now, now, device.expires, flowId, challenge, now, flow.email),
    db.prepare(`DELETE FROM native_workos_flows WHERE id = ? AND EXISTS (SELECT 1 FROM devices WHERE id = ?)`)
      .bind(flowId, device.id),
  ]);
  if (created.meta.changes !== 1) throw error(410, "native_flow_expired");
  return json({ account: { id: flow.accountId, email: flow.email },
    device: { id: device.id, name: flow.deviceName }, reauthAt: null }, 200, { "Set-Cookie": device.cookie });
}
