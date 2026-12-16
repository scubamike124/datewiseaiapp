// Run inside the existing LaunchReady runtime with its Pages credential.
// This entry point can create or upload to the isolated DateWise project only.
import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { lstat, readFile, readdir, realpath } from "node:fs/promises";
import { spawnSync } from "node:child_process";
import path from "node:path";

const project = "datewise-site";
const [requested, wrangler, ...flags] = process.argv.slice(2);
const supportOnly = flags.includes("--support-only");
const verifyOnly = flags.includes("--verify-only");
const branch = supportOnly ? "datewise-support-preview" : "datewise-security-preview";
const account = process.env.CLOUDFLARE_ACCOUNT_ID?.trim();
const token = process.env.CLOUDFLARE_API_TOKEN?.trim();
const checks = ["/", "/privacy-policy", "/terms-of-service", "/privacy-es.html", "/terms-es.html",
  "/support.html", "/support-es.html", "/es/support.html"];
if (!supportOnly) checks.push("/app.html", "/flutter_bootstrap.js", "/main.dart.js");
const expected = ["content-security-policy", "x-content-type-options", "permissions-policy", "referrer-policy"];

async function main() {
  const allowedFlags = new Set(["--create-isolated-project", "--support-only", "--verify-only"]);
  assert(requested && wrangler && path.isAbsolute(wrangler) &&
    flags.every((flag) => allowedFlags.has(flag)) && new Set(flags).size === flags.length &&
    !(flags.includes("--create-isolated-project") && (supportOnly || verifyOnly)),
    "Usage: deploy-pages-preview.mjs CANDIDATE /absolute/wrangler [--support-only] [--verify-only|--create-isolated-project]");
  const root = await realpath(requested);
  if (supportOnly) {
    const entries = await readdir(root);
    assert(!entries.some((name) => /^(?:app\.html|flutter\.js|main\.dart\.js|flutter_)/.test(name)),
      "A support-only preview must not contain a web app bundle.");
  }
  const hash = createHash("sha256");
  const allowed = /^(?:_headers|_redirects|index\.html|app\.html|favicon\.png|manifest\.json|version\.json|flutter_(?:bootstrap|service_worker)\.js|flutter\.js|main\.dart\.js|(?:privacy|terms|support)(?:-es)?\.html|privacy-policy\.html|terms-of-service\.html|es\/support\.html|canvaskit\/(?:(?:chromium|webparagraph)\/)?(?:canvaskit|skwasm|skwasm_heavy|wimp)\.(?:js|wasm)|(?:assets|icons|fonts|img)\/[\w./-]+)$/;
  async function inventory(dir, prefix = "") {
    for (const name of (await readdir(dir)).sort()) {
      assert(/^[\w.-]+$/.test(name) && !name.startsWith("."), "Unexpected Pages asset name.");
      const location = path.join(dir, name);
      const relative = prefix + name;
      const info = await lstat(location);
      if (info.isDirectory()) {
        assert((["es", "canvaskit", "canvaskit/chromium", "canvaskit/webparagraph"].includes(relative) || /^(?:assets|icons|fonts|img)(?:\/|$)/.test(relative)), "Unexpected Pages asset directory.");
        await inventory(location, relative + "/");
      } else {
        assert(info.isFile() && allowed.test(relative) && info.size <= 25 * 1024 * 1024, "Unexpected Pages file.");
        const content = await readFile(location);
        hash.update(`${relative}\0${content.length}\0`).update(content);
      }
    }
  }
  await inventory(root);
  const revision = hash.digest("hex").slice(0, 40);
  const headers = await readFile(path.join(root, "_headers"), "utf8");
  assert(/X-Robots-Tag:\s*noindex, nofollow/i.test(headers), "The candidate must carry the preview indexing policy.");

  if (verifyOnly) {
    console.log(JSON.stringify({ project, branch, revision, mode: "local-inventory" }));
    return;
  }
  assert(/^[a-f0-9]{32}$/i.test(account ?? "") && token, "LaunchReady Pages runtime credentials are not available.");
  const base = `https://api.cloudflare.com/client/v4/accounts/${account}/pages/projects`;
  const api = (url, init = {}) => fetch(url, {
    ...init, redirect: "error", signal: AbortSignal.timeout(20_000),
    headers: { Authorization: `Bearer ${token}`, ...(init.body ? { "content-type": "application/json" } : {}) },
  });
  let response = await api(`${base}/${project}`);
  if (response.status === 404 && flags.includes("--create-isolated-project")) {
    response = await api(base, { method: "POST", body: JSON.stringify({ name: project, production_branch: "main" }) });
  }
  assert(response.ok, `Isolated Pages project lookup or creation returned HTTP ${response.status}.`);
  const configuration = await response.json();
  const target = configuration.result;
  assert(configuration.success === true && target?.name === project &&
    target.subdomain === `${project}.pages.dev` && target.production_branch === "main" && !target.source &&
    (target.domains ?? []).every((domain) => domain === target.subdomain),
  "Pages project is outside the isolated preview scope. No upload performed.");

  async function findPreview() {
    const deployments = await api(`${base}/${project}/deployments?env=preview`);
    assert(deployments.ok, `Preview deployment lookup returned HTTP ${deployments.status}.`);
    const records = await deployments.json();
    assert(records.success === true && Array.isArray(records.result), "Provider returned an invalid preview deployment list.");
    return records.result.find((entry) => entry.environment === "preview" &&
      entry.deployment_trigger?.metadata?.branch === branch &&
      entry.deployment_trigger?.metadata?.commit_hash === revision &&
      entry.latest_stage?.status === "success");
  }

  let deployed = await findPreview();
  if (!deployed) {
    const upload = spawnSync(wrangler, ["pages", "deploy", root, "--project-name", project,
      "--branch", branch, "--commit-hash", revision, "--commit-dirty=true"], {
      cwd: root,
      env: { PATH: process.env.PATH, CLOUDFLARE_ACCOUNT_ID: account, CLOUDFLARE_API_TOKEN: token,
        WRANGLER_SEND_METRICS: "false", CI: "true", ...(process.env.XDG_CONFIG_HOME ? { XDG_CONFIG_HOME: process.env.XDG_CONFIG_HOME } : {}) },
      timeout: 180_000, maxBuffer: 4 * 1024 * 1024, encoding: "utf-8",
    });
    assert(upload.status === 0, "Pages preview upload did not confirm success. Wrangler output suppressed.");
    for (let attempt = 0; attempt < 5; attempt++) {
      deployed = await findPreview();
      if (deployed) break;
      if (attempt < 4) await new Promise((resolve) => setTimeout(resolve, 2000));
    }
  }
  assert(deployed?.url, "The provider did not confirm a successful preview deployment.");
  const url = new URL(deployed.url);
  assert(url.protocol === "https:" && url.hostname.endsWith(`.${project}.pages.dev`) &&
    !url.username && !url.password, "Provider returned an unexpected preview URL.");

  for (const route of checks) {
    const response = await fetch(new URL(route, url), { signal: AbortSignal.timeout(15_000) });
    assert(response.status === 200 && new URL(response.url).origin === url.origin, `Preview route failed: ${route}.`);
    for (const header of expected) assert(response.headers.get(header), `Preview header missing at ${route}: ${header}.`);
    assert(response.headers.get("x-robots-tag")?.includes("noindex"), `Preview indexing policy missing at ${route}.`);
    if (route === "/support.html" || route === "/es/support.html") {
      const actual = Buffer.from(await response.arrayBuffer());
      assert(actual.equals(await readFile(path.join(root, route.slice(1)))),
        `Preview support route served unexpected content: ${route}.`);
    } else {
      await response.body?.cancel();
    }
  }
  console.log(JSON.stringify({ previewUrl: url.origin, deploymentId: deployed.id, revision, checkedRoutes: checks.length }));
}

main().catch((error) => {
  console.error(error.name === "AssertionError" ? error.message : "Pages preview failed; provider details suppressed.");
  process.exitCode = 1;
});
