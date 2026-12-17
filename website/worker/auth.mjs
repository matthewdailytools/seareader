import { HttpError } from "./http.mjs";
import { nativeWorkosResult, openNativeWorkos, redeemNativeWorkos, startNativeWorkos } from "./native-auth.mjs";
import { completeWorkos, nativeWorkosRedirect, startWorkos, workosRedirect, workosSettings } from "./workos.mjs";

const cookieName = "__Host-seareader";
const codeLifetimeMs = 10 * 60 * 1000;
const resendAfterMs = 60 * 1000;
const sessionLifetimeSeconds = 30 * 24 * 60 * 60;
const lastSeenWindowMs = 5 * 60 * 1000;
const maxAttempts = 5;
const maxBodyBytes = 4096;
const encoder = new TextEncoder();

const routes = new Map([
  ["/api/v1/auth/start", "POST"],
  ["/api/v1/auth/availability", "GET"],
  ["/api/v1/auth/verify", "POST"],
  ["/api/v1/auth/workos/start", "POST"],
  ["/api/v1/auth/native/start", "POST"],
  ["/api/v1/auth/native/redeem", "POST"],
  ["/auth/callback", "GET"],
  ["/auth/native", "GET"],
  ["/auth/native/result", "GET"],
  ["/api/v1/auth/logout", "POST"],
  ["/api/v1/auth/reauth/start", "POST"],
  ["/api/v1/auth/reauth/verify", "POST"],
  ["/api/v1/me", "GET"],
  ["/api/v1/devices", "GET"],
]);

const messages = {
  en: {
    subject: "Your SeaReader verification code",
    instruction: "Enter this verification code in SeaReader:",
    reminder: "The code expires in 10 minutes. If you did not request this code, ignore this email.",
  },
  "zh-Hans": {
    subject: "SeaReader 验证码",
    instruction: "请在 SeaReader 中输入以下验证码：",
    reminder: "验证码在 10 分钟内有效。如果你没有申请验证码，可以忽略这封邮件。",
  },
  ja: {
    subject: "SeaReader の確認コード",
    instruction: "SeaReader に次の確認コードを入力してください：",
    reminder: "コードの有効期限は 10 分間です。心当たりがない場合は、このメールを無視してください。",
  },
};

function json(body, status = 200, headers = {}) {
  return Response.json(body, { status, headers: { "Cache-Control": "no-store", ...headers } });
}

function error(code, status, headers) {
  return json({ error: code }, status, headers);
}

export function checkOrigin(request) {
  return ["GET", "HEAD", "OPTIONS"].includes(request.method) ||
    request.headers.get("Origin") === new URL(request.url).origin;
}

async function readJson(request) {
  if (!request.body || !/^application\/json(?:\s*;|$)/i.test(request.headers.get("Content-Type") ?? "")) return null;
  if (Number(request.headers.get("Content-Length")) > maxBodyBytes) return null;

  const reader = request.body.getReader();
  const bytes = new Uint8Array(maxBodyBytes);
  let length = 0;
  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      if (length + value.byteLength > bytes.byteLength) {
        await reader.cancel();
        return null;
      }
      bytes.set(value, length);
      length += value.byteLength;
    }
    const value = JSON.parse(new TextDecoder("utf-8", { fatal: true }).decode(bytes.subarray(0, length)));
    return value && typeof value === "object" && !Array.isArray(value) ? value : null;
  } catch {
    return null;
  } finally {
    reader.releaseLock();
  }
}

function normalizeEmail(input) {
  if (typeof input !== "string") return null;
  const email = input.trim().toLowerCase();
  return email.length <= 254 && /^[^\s@<>\x00-\x1f\x7f]+@[^\s@<>\x00-\x1f\x7f]+\.[^\s@<>\x00-\x1f\x7f]+$/.test(email) ? email : null;
}

function isAllowed(email, env) {
  return typeof env.ALLOWED_EMAILS === "string" &&
    env.ALLOWED_EMAILS.split(",").some((address) => normalizeEmail(address) === email);
}

function hasAllowlist(env) {
  return typeof env.ALLOWED_EMAILS === "string" && env.ALLOWED_EMAILS.split(",").some(normalizeEmail);
}

function normalizeDeviceName(input) {
  const name = typeof input === "string" ? input.trim() : "";
  return name && name.length <= 100 && !/[\x00-\x1f\x7f]/.test(name) ? name : null;
}

function hasSecret(env) {
  return typeof env.AUTH_SECRET === "string" && env.AUTH_SECRET.length >= 32;
}

function toHex(bytes) {
  return Array.from(bytes, (byte) => byte.toString(16).padStart(2, "0")).join("");
}

async function sessionHash(token) {
  return toHex(new Uint8Array(await crypto.subtle.digest("SHA-256", encoder.encode(token))));
}

async function codeHash(env, email, scope, code) {
  const key = await crypto.subtle.importKey("raw", encoder.encode(env.AUTH_SECRET),
    { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  const signature = await crypto.subtle.sign("HMAC", key, encoder.encode(JSON.stringify([email, scope, code])));
  return toHex(new Uint8Array(signature));
}

function generateCode() {
  const random = new Uint32Array(1);
  do {
    crypto.getRandomValues(random);
  } while (random[0] >= 4_294_000_000);
  return String(random[0] % 1_000_000).padStart(6, "0");
}

function sessionCookie(token, maxAge = sessionLifetimeSeconds) {
  return `${cookieName}=${token}; Path=/; Secure; HttpOnly; SameSite=Lax; Max-Age=${maxAge}`;
}

async function newDeviceSession(now) {
  const id = crypto.randomUUID();
  const token = toHex(crypto.getRandomValues(new Uint8Array(32)));
  return { id, hash: await sessionHash(token), expires: now + sessionLifetimeSeconds * 1000, cookie: sessionCookie(token) };
}

export async function authenticate(request, env) {
  const token = /(?:^|;\s*)__Host-seareader=([a-f0-9]{64})(?:;|$)/.exec(request.headers.get("Cookie") ?? "")?.[1];
  if (!token || !env.DB) return null;

  const now = Date.now();
  const device = await env.DB.prepare(`
    SELECT a.id AS accountId, d.id AS deviceId, a.email, d.reauth_at AS reauthAt, d.last_seen_at AS lastSeenAt
    FROM devices d JOIN accounts a ON a.id = d.account_id
    WHERE d.session_hash = ? AND d.revoked_at IS NULL AND d.expires_at > ? AND a.state = 'active'
  `).bind(await sessionHash(token), now).first();
  if (!device || (!isAllowed(device.email, env) && !workosSettings(request, env)?.localWithoutAllowlist)) return null;

  const { accountId, deviceId, email, reauthAt, lastSeenAt } = device;
  const expectedDevice = request.headers.get("X-SeaReader-Device");
  if (expectedDevice !== null && expectedDevice !== deviceId) throw new HttpError(409, "session_changed");

  if (lastSeenAt <= now - lastSeenWindowMs) {
    await env.DB.prepare(`
      UPDATE devices SET last_seen_at = ? WHERE id = ? AND revoked_at IS NULL AND last_seen_at <= ?
    `).bind(now, deviceId, now - lastSeenWindowMs).run();
  }
  return { accountId, deviceId, email, reauthAt };
}

async function startCode(env, email, scope, locale) {
  const from = normalizeEmail(env.AUTH_FROM);
  if (!hasSecret(env) || !from || typeof env.EMAIL?.send !== "function") return error("service_unavailable", 503);
  if (!isAllowed(email, env)) return json({ ok: true }, 202);

  const now = Date.now();
  const code = generateCode();
  const hash = await codeHash(env, email, scope, code);
  const result = await env.DB.prepare(`
    INSERT INTO auth_challenges (email, scope, code_hash, created_at, expires_at)
    VALUES (?, ?, ?, ?, ?)
    ON CONFLICT(email, scope) DO UPDATE SET
      code_hash = excluded.code_hash, created_at = excluded.created_at, expires_at = excluded.expires_at,
      attempts = 0, consumed_by = NULL
    WHERE auth_challenges.created_at <= ?
  `).bind(email, scope, hash, now, now + codeLifetimeMs, now - resendAfterMs).run();

  if (result.meta.changes === 1) {
    const message = typeof locale === "string" && Object.hasOwn(messages, locale) ? messages[locale] : messages.en;
    try {
      await env.EMAIL.send({
        from: { name: "SeaReader", email: from },
        to: email,
        subject: message.subject,
        text: `${message.instruction}\n\n${code}\n\n${message.reminder}`,
        html: `<p>${message.instruction}</p><p><strong>${code}</strong></p><p>${message.reminder}</p>`,
      });
    } catch {
      console.warn("SeaReader auth email delivery failed");
    }
  }
  return json({ ok: true }, 202);
}

async function consumeCode(env, { email, scope, code, now, attemptId }) {
  const hash = await codeHash(env, email, scope, code);
  return env.DB.prepare(`
    UPDATE auth_challenges
    SET attempts = attempts + 1, consumed_by = CASE WHEN code_hash = ? THEN ? ELSE NULL END
    WHERE email = ? AND scope = ? AND expires_at > ? AND attempts < ? AND consumed_by IS NULL
  `).bind(hash, attemptId, email, scope, now, maxAttempts);
}

async function signIn(env, body) {
  const email = normalizeEmail(body?.email);
  const code = body?.code;
  const name = normalizeDeviceName(body?.deviceName);
  if (!email || typeof code !== "string" || !/^\d{6}$/.test(code) || !name) {
    return error("invalid_request", 400);
  }
  if (!hasSecret(env)) return error("service_unavailable", 503);
  if (!isAllowed(email, env)) return error("invalid_code", 401);

  const now = Date.now();
  const attemptId = crypto.randomUUID();
  const device = await newDeviceSession(now);
  const scope = "signin";
  // Consume the code and attach the new device in the same database transaction.
  const [, , devices] = await env.DB.batch([
    await consumeCode(env, { email, scope, code, now, attemptId }),
    env.DB.prepare(`
      INSERT INTO accounts (id, email, created_at)
      SELECT ?, email, ? FROM auth_challenges WHERE email = ? AND scope = ? AND consumed_by = ?
      ON CONFLICT(email) DO NOTHING
    `).bind(crypto.randomUUID(), now, email, scope, attemptId),
    env.DB.prepare(`
      INSERT INTO devices (id, account_id, name, session_hash, created_at, last_seen_at, expires_at)
      SELECT ?, a.id, ?, ?, ?, ?, ?
      FROM accounts a JOIN auth_challenges c ON c.email = a.email
      WHERE a.email = ? AND a.state = 'active' AND c.scope = ? AND c.consumed_by = ?
      RETURNING account_id AS accountId
    `).bind(device.id, name, device.hash, now, now, device.expires, email, scope, attemptId),
  ]);
  const accountId = devices.results[0]?.accountId;
  if (!accountId) return error("invalid_code", 401);
  return json({ accountId, deviceId: device.id, email, reauthAt: null }, 200, { "Set-Cookie": device.cookie });
}

async function signInWithWorkos(request, env, settings) {
  const { locale, user, deviceName, flowId, state, cancelled } = await completeWorkos(request, settings);
  const email = normalizeEmail(user?.email);
  const userId = user?.id;
  const name = normalizeDeviceName(deviceName);
  const verified = settings && email && name && user?.email_verified === true && typeof userId === "string" &&
    /^user_[A-Za-z0-9]{1,123}$/.test(userId) && (isAllowed(email, env) || settings.localWithoutAllowlist);
  const now = Date.now();
  const pendingFlow = "id = ? AND browser_state = ? AND expires_at > ? AND account_id IS NULL AND rejected = 0";
  if (!verified) {
    if (flowId) {
      // A repeated exchange can return invalid_grant while the original callback is still completing.
      if ((cancelled || user) && env.DB) {
        await env.DB.prepare(`UPDATE native_workos_flows SET rejected = 1 WHERE ${pendingFlow}`).bind(flowId, state, now).run();
      } else if (settings && env.DB && await env.DB.prepare(`SELECT 1 FROM native_workos_flows WHERE ${pendingFlow}`)
        .bind(flowId, state, now).first()) {
        return nativeWorkosRedirect(locale, "retry");
      }
      return nativeWorkosRedirect(locale, "failed");
    }
    return workosRedirect(locale);
  }

  const pending = flowId ? `AND EXISTS (SELECT 1 FROM native_workos_flows WHERE ${pendingFlow})` : "";
  const flowBindings = flowId ? [flowId, state, now] : [];
  const linkVerifiedAccount = [
    env.DB.prepare(`
      INSERT INTO accounts (id, email, created_at, workos_user_id) SELECT ?, ?, ?, ? WHERE 1 = 1 ${pending}
      ON CONFLICT DO NOTHING
    `).bind(crypto.randomUUID(), email, now, userId, ...flowBindings),
    env.DB.prepare(`
      UPDATE accounts SET workos_user_id = ?
      WHERE email = ? AND state = 'active' AND workos_user_id IS NULL
        AND NOT EXISTS (SELECT 1 FROM accounts WHERE workos_user_id = ?) ${pending}
    `).bind(userId, email, userId, ...flowBindings),
  ];
  if (flowId) {
    const [, , result] = await env.DB.batch([
      ...linkVerifiedAccount,
      env.DB.prepare(`UPDATE native_workos_flows SET account_id = COALESCE((SELECT id FROM accounts
        WHERE email = ? AND workos_user_id = ? AND state = 'active'), account_id),
        rejected = NOT EXISTS (SELECT 1 FROM accounts WHERE email = ? AND workos_user_id = ? AND state = 'active')
        WHERE ${pendingFlow} RETURNING account_id AS accountId`).bind(email, userId, email, userId, ...flowBindings),
    ]);
    return nativeWorkosRedirect(locale, result.results[0]?.accountId ? "success" : "failed");
  }

  const device = await newDeviceSession(now);
  // Link the verified email to its existing account and issue the browser device in one transaction.
  const [, , result] = await env.DB.batch([
    ...linkVerifiedAccount,
    env.DB.prepare(`
      INSERT INTO devices (id, account_id, name, session_hash, created_at, last_seen_at, expires_at)
      SELECT ?, id, ?, ?, ?, ?, ? FROM accounts
      WHERE email = ? AND workos_user_id = ? AND state = 'active'
    `).bind(device.id, name, device.hash, now, now, device.expires, email, userId),
  ]);
  return workosRedirect(locale, result.meta.changes === 1 ? device.cookie : undefined);
}

async function reauthenticate(env, identity, body) {
  const code = body?.code;
  if (typeof code !== "string" || !/^\d{6}$/.test(code)) return error("invalid_request", 400);
  if (!hasSecret(env)) return error("service_unavailable", 503);

  const { email, accountId, deviceId } = identity;
  const now = Date.now();
  const scope = `reauth:${deviceId}`;
  const attemptId = crypto.randomUUID();
  const [, result] = await env.DB.batch([
    await consumeCode(env, { email, scope, code, now, attemptId }),
    env.DB.prepare(`
      UPDATE devices SET reauth_at = ?
      WHERE id = ? AND account_id = ? AND revoked_at IS NULL AND expires_at > ?
        AND EXISTS (SELECT 1 FROM accounts WHERE id = ? AND state = 'active')
        AND EXISTS (SELECT 1 FROM auth_challenges WHERE email = ? AND scope = ? AND consumed_by = ?)
    `).bind(now, deviceId, accountId, now, accountId, email, scope, attemptId),
  ]);
  if (result.meta.changes !== 1) return error("invalid_code", 401);
  return json({ ok: true, reauthAt: now });
}

async function revokeDevice(env, { accountId, deviceId }, target, logout = false) {
  const result = await env.DB.prepare(`
    UPDATE devices SET revoked_at = ?, session_hash = NULL, reauth_at = NULL
    WHERE account_id = ? AND id = ? AND revoked_at IS NULL
  `).bind(Date.now(), accountId, target).run();
  if (!logout && result.meta.changes !== 1) return error("not_found", 404);
  return json({ ok: true }, 200, target === deviceId ? { "Set-Cookie": sessionCookie("", 0) } : {});
}

export async function handleAuth(request, env) {
  const url = new URL(request.url);
  const path = url.pathname;
  const target = /^\/api\/v1\/devices\/([^/]+)$/.exec(path)?.[1];
  const method = target ? "DELETE" : routes.get(path);
  if (!method) return null;
  if (request.method !== method) return error("method_not_allowed", 405, { Allow: method });
  if (!checkOrigin(request)) return error("forbidden_origin", 403);
  const workos = workosSettings(request, env);
  const allowlist = hasAllowlist(env);
  const workosAvailable = Boolean(env.DB && workos && (allowlist || workos.localWithoutAllowlist));
  if (path === "/auth/native/result") {
    return nativeWorkosResult(url.searchParams.get("locale"), url.searchParams.get("status"));
  }
  if (path === "/api/v1/auth/availability" || path === "/api/v1/auth/workos/start" || path === "/auth/callback" ||
      path === "/auth/native" || path.startsWith("/api/v1/auth/native/")) {
    if (path === "/api/v1/auth/availability") {
      if (workosAvailable) return json({ registrationOpen: true, workosAvailable: true, emailCodeAvailable: false });
      const emailCodeAvailable = Boolean(env.DB && hasSecret(env) && normalizeEmail(env.AUTH_FROM) &&
        typeof env.EMAIL?.send === "function" && allowlist);
      return json({ registrationOpen: emailCodeAvailable });
    }
    if (path === "/auth/callback") return signInWithWorkos(request, env, workosAvailable ? workos : null);
    if (!workosAvailable) return error("service_unavailable", 503);
    if (path === "/auth/native") return openNativeWorkos(request, env.DB, workos);
    if (path === "/api/v1/auth/native/start") return startNativeWorkos(request, env.DB, normalizeDeviceName);
    if (path === "/api/v1/auth/native/redeem") {
      return redeemNativeWorkos(request, env.DB, newDeviceSession,
        (email) => Boolean(email) && (isAllowed(email, env) || workos.localWithoutAllowlist));
    }
    const body = await readJson(request);
    const deviceName = normalizeDeviceName(body?.deviceName);
    if (!deviceName) return error("invalid_request", 400);
    return startWorkos(workos, { locale: body.locale, deviceName });
  }
  if (!env.DB) return error("service_unavailable", 503);

  if (workosAvailable && (path === "/api/v1/auth/start" || path === "/api/v1/auth/verify")) {
    return error("workos_required", 403);
  }
  if (path === "/api/v1/auth/start") {
    const body = await readJson(request);
    const email = normalizeEmail(body?.email);
    if (!email) return error("invalid_request", 400);
    return startCode(env, email, "signin", body.locale);
  }
  if (path === "/api/v1/auth/verify") return signIn(env, await readJson(request));

  const identity = await authenticate(request, env);
  if (path === "/api/v1/auth/logout") {
    if (!identity) return json({ ok: true }, 200, { "Set-Cookie": sessionCookie("", 0) });
    return revokeDevice(env, identity, identity.deviceId, true);
  }
  if (!identity) return error("unauthenticated", 401);
  if (path === "/api/v1/me") return json(identity);
  if (path === "/api/v1/devices") {
    const { results } = await env.DB.prepare(`
      SELECT id, name, created_at AS createdAt, last_seen_at AS lastSeenAt FROM devices
      WHERE account_id = ? AND revoked_at IS NULL AND expires_at > ? ORDER BY last_seen_at DESC, id
    `).bind(identity.accountId, Date.now()).all();
    return json({ devices: results.map((device) => ({ ...device, isCurrent: device.id === identity.deviceId })) });
  }
  if (target) return revokeDevice(env, identity, target);
  if (path === "/api/v1/auth/reauth/start") {
    const body = await readJson(request);
    if (!body) return error("invalid_request", 400);
    return startCode(env, identity.email, `reauth:${identity.deviceId}`, body.locale);
  }
  return reauthenticate(env, identity, await readJson(request));
}
