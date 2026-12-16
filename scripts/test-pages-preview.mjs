// Offline Pages asset-routing test. Pass the path of the existing installed
// Miniflare module. This fixture creates no bindings and does not deploy.
import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { pathToFileURL } from "node:url";

const [root, miniflarePath, mode] = process.argv.slice(2);
assert(root && miniflarePath, "Usage: test-pages-preview.mjs CANDIDATE /absolute/miniflare/index.js [--support-only]");
assert(mode === undefined || mode === "--support-only", "Unknown preview test mode.");
const { Miniflare } = await import(pathToFileURL(miniflarePath));
const origin = "https://datewise-fixture.pages.dev";
const runtime = new Miniflare({ workers: [{ config: {
  name: "datewise-fixture",
  compatibilityDate: "2026-12-08",
  manifest: { mainModule: "worker.js", modules: {
    "worker.js": { type: "esm", contents: "export default {fetch(){return new Response(null,{status:404})}}" },
  } },
  assets: { directory: root, hasUserWorker: false, htmlHandling: "auto-trailing-slash" },
} }] });
const files = {
  "/": "index.html", "/app.html": "app.html", "/privacy-policy": "privacy.html", "/terms-of-service": "terms.html",
  "/privacy-es.html": "privacy-es.html", "/terms-es.html": "terms-es.html", "/support.html": "support.html",
  "/support-es.html": "support-es.html", "/es/support.html": "es/support.html", "/flutter_bootstrap.js": "flutter_bootstrap.js", "/main.dart.js": "main.dart.js",
  "/assets/AssetManifest.bin.json": "assets/AssetManifest.bin.json",
};
if (mode !== "--support-only") {
  for (const coach of ["ava", "ethan", "sofia", "diego"]) {
    for (const kind of ["hero", "avatar"]) {
      const file = `assets/assets/coaches/${coach}-${kind}.jpg`;
      files[`/${file}`] = file;
    }
  }
}
if (mode === "--support-only") {
  for (const route of ["/app.html", "/flutter_bootstrap.js", "/main.dart.js", "/assets/AssetManifest.bin.json"]) {
    delete files[route];
  }
}
try {
  for (const [route, file] of Object.entries(files)) {
    let url = new URL(route, origin);
    let response;
    for (let attempt = 0; attempt < 5; attempt++) {
      response = await runtime.dispatchFetch(url.href, { redirect: "manual" });
      if (![301, 302, 303, 307, 308].includes(response.status)) break;
      url = new URL(response.headers.get("location"), url);
      assert.equal(url.origin, origin, route);
      await response.body?.cancel();
    }
    assert.equal(response.status, 200, route);
    assert.equal(response.headers.get("x-robots-tag"), "noindex, nofollow", route);
    for (const header of ["content-security-policy", "x-content-type-options", "permissions-policy", "referrer-policy"]) {
      assert(response.headers.has(header), `${route}: ${header}`);
    }
    assert.deepEqual(Buffer.from(await response.arrayBuffer()), await readFile(root + "/" + file), route);
    console.log("PASS", route);
  }
} finally {
  await runtime.dispose();
}
