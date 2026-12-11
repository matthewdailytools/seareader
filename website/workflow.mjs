import { execFile, spawn } from "node:child_process";
import { appendFile, copyFile, cp, mkdir, readdir, readFile, writeFile } from "node:fs/promises";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { parseEnv, promisify } from "node:util";
import { buildSite } from "./src/build.mjs";
import { runSmoke } from "./test/smoke.mjs";

const source = dirname(fileURLToPath(import.meta.url));
const scratch = process.env.SEAREADER_SCRATCH;
const mode = process.argv[2] ?? "check";
const flags = process.argv.slice(3);
const migrationsApplied = flags.includes("--migrations-applied");
const reuseSecrets = flags.includes("--reuse-secrets");

if (!scratch || !["preview", "check", "deploy-staging"].includes(mode) ||
    (mode !== "deploy-staging" && flags.length > 0) ||
    flags.some((flag) => flag !== "--migrations-applied" && flag !== "--reuse-secrets")) {
  console.error("Usage: scripts/with-scratch.sh node website/workflow.mjs [preview|check|deploy-staging [--migrations-applied] [--reuse-secrets]]");
  process.exit(2);
}

const work = join(scratch, "website");
const wrangler = join(work, "node_modules", "wrangler", "bin", "wrangler.js");
const state = join(scratch, "wrangler-state");
const env = {
  ...process.env,
  MINIFLARE_CACHE_DIR: join(scratch, "miniflare-cache"),
  npm_config_logs_dir: join(scratch, "npm-logs"),
  WRANGLER_LOG_PATH: join(scratch, "wrangler.log"),
  WRANGLER_SEND_METRICS: "false",
};

function completion(child) {
  return new Promise((resolve, reject) => {
    child.once("error", reject);
    child.once("close", (code, signal) => resolve({ code, signal }));
  });
}

async function run(command, args, options = {}) {
  const child = spawn(command, args, { cwd: work, env, stdio: "inherit", ...options });
  const { code, signal } = await completion(child);
  if (code !== 0) throw new Error(`${command} ${args[0]} exited with ${signal ?? code}`);
}

async function checkPreview(args) {
  const child = spawn(process.execPath, args, { cwd: work, env, stdio: ["ignore", "pipe", "inherit"] });
  const finished = completion(child);
  let output = "";
  let timeout;
  const ready = new Promise((resolve, reject) => {
    timeout = setTimeout(() => reject(new Error("Wrangler did not start within 30 seconds")), 30_000);
    child.stdout.on("data", (chunk) => {
      process.stdout.write(chunk);
      output = (output + chunk).slice(-4096);
      const address = output.match(/Ready on (http:\/\/127\.0\.0\.1:\d+)/);
      if (address) resolve(address[1]);
    });
  });

  try {
    const baseUrl = await Promise.race([ready, finished.then(({ code, signal }) => {
      throw new Error(`Wrangler preview exited before it was ready (${signal ?? code})`);
    })]);
    await runSmoke(baseUrl);
    console.log("Wrangler HTTP smoke checks passed.");
  } finally {
    clearTimeout(timeout);
    child.kill();
    await finished;
  }
}

async function stagePreviewVars() {
  const filename = ".dev.vars";
  let contents;
  try {
    contents = await readFile(join(source, filename), "utf8");
  } catch (error) {
    if (error.code === "ENOENT") return [];
    throw error;
  }

  const { WORKOS_API_KEY: key, WORKOS_CLIENT_ID: clientId, WORKOS_REDIRECT_URI: redirectUri } = parseEnv(contents);
  const args = [];
  if (key || clientId) {
    if (!key || !clientId) throw new Error("Configure both WorkOS credentials in website/.dev.vars.");
    const callback = URL.parse(redirectUri ?? "");
    if (!callback || !["localhost", "127.0.0.1"].includes(callback.hostname) || callback.protocol !== "https:" ||
        callback.pathname !== "/auth/callback" || callback.href !== `${callback.origin}/auth/callback`) {
      throw new Error("Configure a local HTTPS WorkOS callback at /auth/callback in website/.dev.vars.");
    }
    args.push("--port", callback.port || "443", "--local-protocol", "https");
    console.log(`WorkOS preview: ${callback.origin}/account/`);
  }
  await writeFile(join(work, filename), contents, { mode: 0o600 });
  return args;
}

try {
  await mkdir(work);
  const localAuthArgs = mode === "preview" ? await stagePreviewVars() : [];
  await Promise.all(["package.json", "package-lock.json", "wrangler.jsonc"].map((file) =>
    copyFile(join(source, file), join(work, file))));
  await Promise.all(["migrations", "worker"].map((directory) =>
    cp(join(source, directory), join(work, directory), { recursive: true })));
  await buildSite(join(work, "dist"));
  await run("npm", ["ci", "--include=dev", "--no-audit", "--no-fund"], { shell: process.platform === "win32" });

  const previewArgs = [wrangler, "dev", "--local", "--ip", "127.0.0.1",
    "--persist-to", state, "--show-interactive-dev-session", "false",
    ...(localAuthArgs.length ? localAuthArgs : ["--port", "0"])];
  if (mode === "deploy-staging") {
    const {
      CLOUDFLARE_ACCOUNT_ID: accountId, SEAREADER_STAGING_DB_ID: databaseId,
      SEAREADER_STAGING_AUTH_SECRET: secret, SEAREADER_STAGING_EMAILS: emails,
      SEAREADER_STAGING_WORKOS_API_KEY: workosKey, SEAREADER_STAGING_WORKOS_CLIENT_ID: workosClientId,
    } = process.env;
    if (!/^[a-f0-9]{32}$/i.test(accountId ?? "") || !/^[a-f0-9-]{36}$/i.test(databaseId ?? "")) {
      throw new Error("Configure the staging Cloudflare account and D1 ID.");
    }
    const configFile = join(work, "wrangler.jsonc");
    const config = JSON.parse(await readFile(configFile, "utf8"));
    config.account_id = accountId;
    config.env.staging.d1_databases[0].database_id = databaseId;
    await writeFile(configFile, JSON.stringify(config, null, 2));
    await appendFile(join(work, "dist", "_headers"), "  X-Robots-Tag: noindex\n");
    const deployArgs = [wrangler, "deploy", "--env", "staging", "--no-x-provision"];
    const secrets = {};
    const suppliesWorkos = workosKey !== undefined || workosClientId !== undefined;
    if (suppliesWorkos) {
      if (!workosKey?.trim() || !workosClientId?.trim()) {
        throw new Error("Configure both staging WorkOS credentials together.");
      }
      secrets.WORKOS_API_KEY = workosKey.trim();
      secrets.WORKOS_CLIENT_ID = workosClientId.trim();
    }
    if (reuseSecrets) {
      const { stdout } = await promisify(execFile)(process.execPath,
        [wrangler, "secret", "list", "--env", "staging", "--format", "json"], { cwd: work, env });
      const present = new Set(JSON.parse(stdout).map((binding) => binding.name));
      if (!present.has("AUTH_SECRET") || !present.has("ALLOWED_EMAILS")) {
        throw new Error("Existing staging authentication bindings are missing. Configure the secret and allowlist for the first deployment.");
      }
      if (!suppliesWorkos && present.has("WORKOS_API_KEY") !== present.has("WORKOS_CLIENT_ID")) {
        throw new Error("Existing staging WorkOS bindings are incomplete. Configure both credentials together.");
      }
    } else {
      if (!secret || secret.length < 32 || typeof emails !== "string" ||
          (emails.trim() && !emails.split(",").every((email) => /^[^\s@,]+@[^\s@,]+\.[^\s@,]+$/.test(email.trim())))) {
        throw new Error("Configure the staging authentication secret and email allowlist.");
      }
      secrets.AUTH_SECRET = secret;
      secrets.ALLOWED_EMAILS = emails.trim() || " ";
    }
    if (Object.keys(secrets).length) {
      const secretsFile = join(scratch, "staging-secrets.json");
      await writeFile(secretsFile, JSON.stringify(secrets), { mode: 0o600 });
      deployArgs.push("--secrets-file", secretsFile);
    }
    if (!migrationsApplied) {
      await run(process.execPath, [wrangler, "d1", "migrations", "apply", "DB", "--env", "staging", "--remote"]);
    }
    await run(process.execPath, deployArgs);
  } else {
    await run(process.execPath, [wrangler, "d1", "migrations", "apply", "DB", "--local", "--persist-to", state]);
    if (mode === "preview") {
      await run(process.execPath, previewArgs);
    } else {
      const tests = (await readdir(join(source, "test"))).filter((file) => file.endsWith(".test.mjs"));
      await run(process.execPath, ["--test", ...tests.map((file) => join(source, "test", file))]);
      await checkPreview(previewArgs);
      await run(process.execPath, [wrangler, "deploy", "--env", "staging", "--dry-run", "--outdir", join(scratch, "dry-run")]);
    }
  }
} catch (error) {
  console.error(error);
  process.exitCode = 1;
}
