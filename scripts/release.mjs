#!/usr/bin/env node
// 一条命令发版：改版本 → 跑测试 → 打包 → 更新常量与 index → 提交 → 推送 → 建 Release。
//
// 用法（仓库根目录）：
//   node scripts/release.mjs --version 0.7.3          # 发 v0.7.3
//   node scripts/release.mjs --bump patch             # 自动 +0.0.1
//   node scripts/release.mjs --version 0.7.3 --dry-run
//   node scripts/release.mjs --version 0.7.3 --publish # 同时 push + 建 Release
//
// 为什么 index.json 的 commit 要在提交后才回填：
//   市场按 commit 取包，所以它必须指向「包含新版本 package.json 的那次提交」。
//   本脚本先提交，拿到 SHA 后回填 index.json 再 amend，保证两者在同一个提交里。

import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { execFileSync } from "node:child_process";

const ROOT = process.cwd();
const args = process.argv.slice(2);
const has = (f) => args.includes("--" + f);
const val = (f, d = "") => {
  const i = args.indexOf("--" + f);
  return i >= 0 && args[i + 1] ? args[i + 1] : d;
};

const DRY = has("dry-run");
const PUBLISH = has("publish");
const PROXY = "http://127.0.0.1:7890";
const OWNER_REPO = "zhw1311255/dsh-config-jp";

const sh = (cmd, argv, opts = {}) =>
  execFileSync(cmd, argv, { cwd: ROOT, encoding: "utf8", stdio: opts.stdio || "pipe", ...opts });

const read = (f) => fs.readFileSync(path.join(ROOT, f), "utf8");
const write = (f, s) => fs.writeFileSync(path.join(ROOT, f), s, "utf8");

// ---- 1. 版本 ----
const pkgPath = path.join(ROOT, "package.json");
const pkg = JSON.parse(fs.readFileSync(pkgPath, "utf8"));
const cur = pkg.version;

let next = val("version");
if (!next) {
  const bump = val("bump", "patch");
  const [a, b, c] = cur.split(".").map(Number);
  next = bump === "major" ? `${a + 1}.0.0` : bump === "minor" ? `${a}.${b + 1}.0` : `${a}.${b}.${c + 1}`;
}
if (!/^\d+\.\d+\.\d+$/.test(next)) {
  console.error("版本号格式应为 x.y.z，收到: " + next);
  process.exit(1);
}
// Release tag 与插件版本解耦：本仓库用 v1.9.x 序列，插件版本用 0.x.y。
// 优先 --tag；否则取最新 Release 的 tag 并把 patch +1。
const nextTagFrom = (tag) => {
  const m = /^v(\d+)\.(\d+)\.(\d+)$/.exec(tag || '');
  if (!m) return 'v1.9.0';
  return `v${m[1]}.${m[2]}.${Number(m[3]) + 1}`;
};
let REL_TAG = val('tag');
if (!REL_TAG) {
  try {
    const out = sh('gh', ['release', 'list', '--repo', OWNER_REPO, '--limit', '1', '--json', 'tagName', '--jq', '.[0].tagName']);
    REL_TAG = nextTagFrom(out.trim());
  } catch {
    REL_TAG = 'v1.9.0';
  }
}
const NAME = `dsh-exec-${next}.tgz`;

console.log(`发版: ${cur} → ${next}   tag=${REL_TAG}   asset=${NAME}${DRY ? "   [dry-run]" : ""}`);

// ---- 2. 测试 ----
console.log("\n[1/6] 测试");
const testFiles = fs
  .readdirSync(path.join(ROOT, "test"))
  .filter((f) => f.endsWith(".mjs"))
  .map((f) => path.join("test", f));
try {
  sh(process.execPath, ["--test", ...testFiles], { stdio: "inherit" });
} catch {
  console.error("测试未通过，中止发版");
  process.exit(1);
}
console.log("  测试通过");

// ---- 3. 改版本 + 打包 ----
console.log("\n[2/6] 改版本并打包");
pkg.version = next;
pkg.dsh = pkg.dsh || {};
pkg.dsh.install = {
  preferred: "tarball",
  tarball: `https://github.com/${OWNER_REPO}/releases/download/${REL_TAG}/${NAME}`,
  git: `https://github.com/${OWNER_REPO}.git`,
};
if (!DRY) fs.writeFileSync(pkgPath, JSON.stringify(pkg, null, 2) + "\n", "utf8");

// 清理根目录旧产物
for (const f of fs.readdirSync(ROOT)) if (f.endsWith(".tgz")) fs.rmSync(path.join(ROOT, f), { force: true });
const packOut = sh("npm.cmd", ["pack", "--silent"], { shell: true });
const tgzName = packOut.trim().split("\n").pop().trim();
const tgzPath = path.join(ROOT, tgzName);
const sha = sh("node", ["-e", `const c=require('crypto'),f=require('fs');console.log(c.createHash('sha256').update(f.readFileSync(${JSON.stringify(tgzPath)})).digest('hex'))`]).trim();
console.log(`  ${tgzName}  SHA256=${sha}`);

if (!DRY) {
  fs.copyFileSync(tgzPath, path.join(ROOT, "dist", NAME));
  fs.rmSync(tgzPath, { force: true });
  // 旧版本包保留在 dist 会积累；只保留最近两个
  const olds = fs
    .readdirSync(path.join(ROOT, "dist"))
    .filter((f) => f.startsWith("dsh-exec-") && f.endsWith(".tgz"))
    .sort();
  for (const f of olds.slice(0, Math.max(0, olds.length - 2))) {
    fs.rmSync(path.join(ROOT, "dist", f), { force: true });
    console.log("  清理旧包: " + f);
  }
}

// ---- 4. 常量 ----
console.log("\n[3/6] 更新安装器常量");
const consts = {
  "install.sh": [
    [/^TAG="\$\{TAG:-[^}]+\}"/m, `TAG="\${TAG:-${REL_TAG}}"`],
    [/^EXEC_NAME="[^"]+"/m, `EXEC_NAME="${NAME}"`],
    [/^EXEC_SHA="[^"]+"/m, `EXEC_SHA="${sha}"`],
  ],
  "install.ps1": [
    [/\$Tag\s*= '[^']+'/, `$Tag = '${REL_TAG}'`],
    [/\$ExecName\s*= '[^']+'/, `$ExecName = '${NAME}'`],
    [/\$ExecSha\s*= '[^']+'/, `$ExecSha = '${sha}'`],
  ],
  "install-client.ps1": [
    [/\$execName = '[^']+'/, `$execName = '${NAME}'`],
    [/\$execShaExpected = '[^']+'/, `$execShaExpected = '${sha}'`],
    [/\$tag = '[^']+'/, `$tag = '${REL_TAG}'`],
  ],
  "install-cn.ps1": [
    [/dist\/dsh-exec-[0-9.]+\.tgz/g, `dist/${NAME}`],
    [/releases\/download\/[^/]+\/dsh-exec-[0-9.]+\.tgz/g, `releases/download/${REL_TAG}/${NAME}`],
  ],
};
for (const [file, rules] of Object.entries(consts)) {
  if (!fs.existsSync(path.join(ROOT, file))) continue;
  let s = read(file);
  let n = 0;
  for (const [re, rep] of rules) {
    const before = s;
    s = s.replace(re, rep);
    if (s !== before) n++;
  }
  if (!DRY && n) write(file, s);
  console.log(`  ${file}: ${n} 处`);
}

// ---- 5. SHA256SUMS + index ----
console.log("\n[4/6] SHA256SUMS 与 index.json");
if (!DRY) {
  write(
    "SHA256SUMS.txt",
    `${sha}  ${NAME}\na72948e4bec4a8428cc64112bbb82e25c7a6007be06f172d55153284ae9f017d  dsh-purge-community-1.7.26.tgz\n`,
  );
  const idx = JSON.parse(read("index.json"));
  const v = idx.plugins[0].versions[0];
  v.version = next;
  v.publishTimestamp = Math.floor(Date.now() / 1000);
  v.source = { type: "git", url: `https://github.com/${OWNER_REPO}`, commit: "PENDING" };
  write("index.json", JSON.stringify(idx, null, 2) + "\n");
}

if (DRY) {
  console.log("\n[dry-run] 到此为止；实际执行会继续提交、回填 commit、推送。");
  process.exit(0);
}

// ---- 6. 提交 → 回填 commit → amend ----
console.log("\n[5/6] 提交并回填 index 的 commit");
sh("git", ["add", "-A"]);
sh("git", ["commit", "-m", `release: dsh-exec ${next}（${REL_TAG}）`]);
const head = sh("git", ["rev-parse", "HEAD"]).trim();
console.log("  发布提交=" + head.slice(0, 7));
// index 的 commit 必须指向「main 上、且包含新 package.json」的提交。
// 所以单独提交一次（不要 amend——amend 会改变 SHA，让 index 指向悬空提交）。
{
  const idx = JSON.parse(read("index.json"));
  idx.plugins[0].versions[0].source.commit = head;
  write("index.json", JSON.stringify(idx, null, 2) + "\n");
  sh("git", ["add", "index.json"]);
  sh("git", ["commit", "-m", `chore(index): 回填 source.commit = ${head.slice(0, 7)}`]);
  console.log("  index 回填提交=" + sh("git", ["rev-parse", "--short", "HEAD"]).trim());
}

if (PUBLISH) {
  console.log("\n[6/6] 推送并创建 Release");
  try {
    sh("git", ["push", "origin", "main"]);
  } catch {
    sh("git", ["-c", `http.proxy=${PROXY}`, "-c", `https.proxy=${PROXY}`, "push", "origin", "main"]);
  }
  const notes = path.join(os.tmpdir(), `rel-${next}.md`);
  fs.writeFileSync(
    notes,
    [
      `dsh-exec ${next}`,
      "",
      `- 资产：${NAME}（SHA256 ${sha.slice(0, 8)}…）`,
      "- 安装：见 https://github.com/" + OWNER_REPO + "#安装",
      "",
    ].join("\n"),
    "utf8",
  );
  try {
    sh("gh", ["release", "create", REL_TAG, "--repo", OWNER_REPO, "--target", "main", "--title", `${REL_TAG} · dsh-exec ${next}`, "--notes-file", notes]);
  } catch (e) {
    console.log("  Release 可能已存在，改上传资产");
  }
  sh("gh", ["release", "upload", REL_TAG, path.join(ROOT, "dist", NAME), "SHA256SUMS.txt", "--repo", OWNER_REPO, "--clobber"]);
  console.log("  已发布 " + REL_TAG);
} else {
  console.log("\n[6/6] 未加 --publish，跳过推送。手动：");
  console.log("  git push origin main");
  console.log(`  gh release create ${REL_TAG} dist/${NAME} SHA256SUMS.txt --repo ${OWNER_REPO}`);
}

console.log("\n完成。验证清单：");
console.log("  sleep 60 && curl -s -o /dev/null -w '%{http_code}\\n' https://zhw1311255.github.io/dsh-config-jp/index.json");
console.log("  bash scripts/verify.sh   # 装上之后");
