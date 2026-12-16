// Offline regression for the staging gate. Does not build Flutter or deploy.
import assert from "node:assert/strict";
import { mkdtempSync, mkdirSync, writeFileSync, existsSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { spawnSync } from "node:child_process";
import { fileURLToPath } from "node:url";
import { readFileSync } from "node:fs";

const root = fileURLToPath(new URL("..", import.meta.url));
const fixture = mkdtempSync(path.join(tmpdir(), "datewise-stage-test-"));
try {
  const build = path.join(fixture, "build");
  mkdirSync(build);
  writeFileSync(path.join(build, "index.html"), '<base href="/">');
  writeFileSync(path.join(build, "flutter_bootstrap.js"), "// synthetic fixture");
  writeFileSync(path.join(build, "main.dart.js"), "// synthetic fixture");
  const version = /^version:\s*([^+\s]+)(?:\+[^\s]+)?\s*$/m.exec(readFileSync(path.join(root,"pubspec.yaml"),"utf8"))[1];
  const stage = (name) => {
    const out = path.join(fixture,name);
    const result = spawnSync("bash", [path.join(root,"scripts/stage-pages-preview.sh"),build,out], {cwd:root,encoding:"utf8"});
    return {out,result};
  };
  writeFileSync(path.join(build,"version.json"),JSON.stringify({version:"1.0.0"}));
  let x = stage("stale");
  assert.notEqual(x.result.status,0);
  assert.match(x.result.stderr,/Stale DateWise web build/);
  assert(!existsSync(x.out));
  writeFileSync(path.join(build,"version.json"),JSON.stringify({version}));
  x=stage("missing-portraits");
  assert.notEqual(x.result.status,0);
  assert.match(x.result.stderr,/Missing coach portrait/);
  assert(!existsSync(x.out));
  const portraits=path.join(build,"assets","assets","coaches");
  mkdirSync(portraits,{recursive:true});
  for (const coach of ["ava","ethan","sofia","diego"]) {
    for (const kind of ["hero","avatar"]) writeFileSync(path.join(portraits,`${coach}-${kind}.jpg`),"synthetic fixture only");
  }
  x=stage("accepted-fixture");
  assert.equal(x.result.status,0,x.result.stderr);
  assert(existsSync(path.join(x.out,"app.html")));
  assert.match(readFileSync(path.join(x.out, "index.html"), "utf8"), /href="\/app">Open app preview/);
  assert.match(readFileSync(path.join(x.out,"_headers"),"utf8"),/X-Robots-Tag: noindex, nofollow/);
  const english = readFileSync(path.join(x.out, "support.html"), "utf8");
  const spanish = readFileSync(path.join(x.out, "es/support.html"), "utf8");
  assert.match(english, /<html lang="en">/);
  assert.match(spanish, /<html lang="es">/);
  assert.equal(spanish, readFileSync(path.join(x.out, "support-es.html"), "utf8"));
  assert.doesNotMatch(english + spanish, /href="https:\/\/datewise-legal\.lovable\.app/);
  const supportOut = path.join(fixture, "support-only");
  const support = spawnSync("bash",
    [path.join(root, "scripts/stage-pages-preview.sh"), "--support-only", supportOut],
    { cwd: root, encoding: "utf8" });
  assert.equal(support.status, 0, support.stderr);
  assert.equal(readFileSync(path.join(supportOut, "index.html"), "utf8"), english);
  assert.equal(readFileSync(path.join(supportOut, "es/support.html"), "utf8"), spanish);
  assert(!existsSync(path.join(supportOut, "app.html")));
  assert.doesNotMatch(readFileSync(path.join(supportOut, "index.html"), "utf8"), /Open app preview/);
  console.log("PASS: stale version rejected, incomplete bundle rejected, synthetic complete fixture staged.");
} finally {
  rmSync(fixture,{recursive:true,force:true});
}
