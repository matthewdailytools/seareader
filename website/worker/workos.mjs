import { json } from "./http.mjs";

const apiOrigin = "https://api.workos.com";
const cookieName = "__Host-seareader-workos";
const nativeCookieName = "__Host-seareader-native-workos";
const lifetimeSeconds = 10 * 60;
const encoder = new TextEncoder();
const accountPaths = new Map([
  ["zh-Hans", "/account/"],
  ["en", "/en/account/"],
  ["ja", "/ja/account/"],
]);

export function workosSettings(request, env) {
  const redirect = URL.parse(env.WORKOS_REDIRECT_URI ?? "");
  if (!redirect || redirect.protocol !== "https:" || redirect.origin !== new URL(request.url).origin ||
      redirect.pathname !== "/auth/callback" || redirect.search || redirect.hash || redirect.username || redirect.password ||
      !/^client_[A-Za-z0-9]+$/.test(env.WORKOS_CLIENT_ID ?? "") ||
      !/^sk_[A-Za-z0-9_-]+$/.test(env.WORKOS_API_KEY ?? "")) return null;

  const loopback = ["localhost", "127.0.0.1", "[::1]"].includes(redirect.hostname);
  return {
    clientId: env.WORKOS_CLIENT_ID,
    apiKey: env.WORKOS_API_KEY,
    redirectUri: redirect.href,
    localWithoutAllowlist: loopback && env.WORKOS_API_KEY.startsWith("sk_test_") && env.ALLOWED_EMAILS === undefined,
  };
}

export function base64url(bytes) {
  return btoa(String.fromCharCode(...bytes)).replaceAll("+", "-").replaceAll("/", "_").replace(/=+$/, "");
}

function flowCookie(value, maxAge = lifetimeSeconds, name = cookieName) {
  return `${name}=${value}; Path=/; Secure; HttpOnly; SameSite=Lax; Max-Age=${maxAge}`;
}

export const workosChallenge = async (verifier) =>
  base64url(new Uint8Array(await crypto.subtle.digest("SHA-256", encoder.encode(verifier))));

export async function workosAuthorization(settings, { locale, deviceName, flowId }) {
  const state = base64url(crypto.getRandomValues(new Uint8Array(32)));
  const verifier = base64url(crypto.getRandomValues(new Uint8Array(32)));
  const challenge = await workosChallenge(verifier);
  const url = new URL("/user_management/authorize", apiOrigin);
  url.search = new URLSearchParams({
    client_id: settings.clientId,
    redirect_uri: settings.redirectUri,
    response_type: "code",
    provider: "authkit",
    prompt: "login",
    state,
    code_challenge: challenge,
    code_challenge_method: "S256",
  });
  const expires = Date.now() + lifetimeSeconds * 1000;
  const language = accountPaths.has(locale) ? locale : "zh-Hans";
  const name = base64url(encoder.encode(deviceName));
  const value = `${state}.${verifier}.${expires}.${language}.${name}`;
  return { url: url.href, state, cookie: flowId ?
    flowCookie(`${value}.${flowId}`, lifetimeSeconds, nativeCookieName) : flowCookie(value) };
}

export async function startWorkos(settings, input) {
  const { url, cookie } = await workosAuthorization(settings, input);
  return json({ url }, 200, { "Set-Cookie": cookie });
}

export async function completeWorkos(request, settings) {
  const params = new URL(request.url).searchParams;
  const cookies = request.headers.get("Cookie") ?? "";
  const browserFlow = /(?:^|;\s*)__Host-seareader-workos=([\w-]{43})\.([\w-]{43})\.(\d{13})\.(zh-Hans|en|ja)\.([\w-]{1,536})(?:;|$)/.exec(cookies);
  const nativeFlow = /(?:^|;\s*)__Host-seareader-native-workos=([\w-]{43})\.([\w-]{43})\.(\d{13})\.(zh-Hans|en|ja)\.([\w-]{1,536})\.([\w-]{43})(?:;|$)/.exec(cookies);
  const flow = nativeFlow?.[1] === params.get("state") ? nativeFlow : browserFlow;
  const [, state, verifier, expires, locale, name, flowId] = flow ?? [];
  const identity = { locale, flowId, state, cancelled: Boolean(flowId && params.has("error")) };
  const code = params.get("code");
  if (!settings || !flow || Number(expires) <= Date.now() || params.has("error") ||
      params.get("state") !== state || !code || code.length > 2048) return identity;

  // Only the loopback test preview needs diagnostics. Never print the callback,
  // exception text, headers, or response body: all can contain credentials.
  function failed(reason) {
    if (settings.localWithoutAllowlist) console.warn(`WorkOS exchange failed: ${reason}`);
    return identity;
  }
  let phase = "network";
  try {
    const response = await fetch(`${apiOrigin}/user_management/authenticate`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        client_id: settings.clientId,
        client_secret: settings.apiKey,
        grant_type: "authorization_code",
        code,
        code_verifier: verifier,
      }),
      // The non-2xx check rejects redirects without forwarding the code or client secret.
      redirect: "manual",
      signal: AbortSignal.timeout(10_000),
    });
    if (!response.ok) return failed(`http_${response.status}`);
    phase = "response";
    const { user } = await response.json();
    if (!user) return failed(phase);
    phase = "device_label";
    const deviceName = new TextDecoder("utf-8", { fatal: true }).decode(
      Uint8Array.from(atob(name.replaceAll("-", "+").replaceAll("_", "/")), (character) => character.charCodeAt(0)));
    return { ...identity, user, deviceName };
  } catch (error) {
    return failed(error?.name === "TimeoutError" ? "timeout" : phase);
  }
}

export function nativeWorkosRedirect(locale, status) {
  const result = new URLSearchParams({ locale, status });
  return new Response(null, { status: 303, headers: {
    Location: `/auth/native/result?${result}`,
    "Cache-Control": "private, no-store",
    "Referrer-Policy": "no-referrer",
    "Set-Cookie": flowCookie("", 0, nativeCookieName),
  } });
}

export function workosRedirect(locale, session) {
  const path = accountPaths.get(locale) ?? accountPaths.get("zh-Hans");
  const headers = new Headers({
    Location: `${path}?workos=${session ? "success" : "failed"}`,
    "Cache-Control": "private, no-store",
    "Referrer-Policy": "no-referrer",
    "Set-Cookie": flowCookie("", 0),
  });
  if (session) headers.append("Set-Cookie", session);
  return new Response(null, { status: 303, headers });
}
