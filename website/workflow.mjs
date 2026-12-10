import { spawn } from "node:child_process";
import { copyFile, mkdir } from "node:fs/promises";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { buildSite } from "./src/build.mjs";
import { runSmoke } from "./test/smoke.mjs";

const source = dirname(fileURLToPath(import.meta.url));
const scratch = process.env.SEAREADER_SCRATCH;
const mode = process.argv[2] ?? "check";

if (!scratch || !["preview", "check"].includes(mode)) {
  console.error("Usage: scripts/with-scratch.sh node website/workflow.mjs [preview|check]");
  process.exit(2);
}

const work = join(scratch, "website");
const wrangler = join(work, "node_modules", "wrangler", "bin", "wrangler.js");
const env = {
  ...process.env,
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

try {
  await mkdir(work);
  await Promise.all(["package.json", "package-lock.json", "wrangler.jsonc"].map((file) =>
    copyFile(join(source, file), join(work, file))));
  await buildSite(join(work, "dist"));
  await run("npm", ["ci", "--include=dev", "--no-audit", "--no-fund"], { shell: process.platform === "win32" });

  const previewArgs = [wrangler, "dev", "--local", "--ip", "127.0.0.1", "--port", "0",
    "--persist-to", join(scratch, "wrangler-state"), "--show-interactive-dev-session", "false"];
  if (mode === "preview") {
    await run(process.execPath, previewArgs);
  } else {
    await run(process.execPath, ["--test", join(source, "test", "site.test.mjs")]);
    await checkPreview(previewArgs);
    await run(process.execPath, [wrangler, "deploy", "--dry-run", "--outdir", join(scratch, "dry-run")]);
  }
} catch (error) {
  console.error(error);
  process.exitCode = 1;
}
