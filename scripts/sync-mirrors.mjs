#!/usr/bin/env node
// 把主仓库（dsh-config-jp 根目录）的包同步到两个镜像仓库。
//
// 为什么保留镜像而不是归档：
//   - dsh-exec 曾作为市场 git 源存在，留一份可回退的完整包；
//   - dsh-inject 保留 plugin/ 布局的开发副本；
//   - 两个仓库保持可读可更新，不需要 unarchive 才能回滚。
//
// 用法（在仓库根目录）：
//   node scripts/sync-mirrors.mjs            # 同步并推送
//   node scripts/sync-mirrors.mjs --dry-run  # 只看会改什么
//
// 需要：git、可推送凭据；网络受限时自动尝试 http.proxy=http://127.0.0.1:7890。

import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { execFileSync } from "node:child_process";

const ROOT = process.cwd();
const DRY = process.argv.includes("--dry-run");
const PROXY = "http://127.0.0.1:7890";
// Actions 里用 MIRROR_TOKEN（PAT）注入；本地不设也能跑（走 git 凭据）。
const TOKEN = process.env.MIRROR_TOKEN || '';

const authUrl = (url) =>
  TOKEN ? url.replace('https://', `https://x-access-token:${TOKEN}@`) : url;

const PKG_FILES = ["index.js", "package.json", "cordis.patch.yml"];
const PKG_DIRS = ["lib", "bin", "payload", "test"];

const TARGETS = [
  {
    name: "dsh-exec",
    url: "https://github.com/zhw1311255/dsh-exec.git",
    prefix: "",
    note: [
      "# dsh-exec（镜像）",
      "",
      "本仓库是 [`dsh-config-jp`](https://github.com/zhw1311255/dsh-config-jp) 的**镜像**：",
      "包在那边位于仓库根目录（与官方 purge 同构）。本镜像随主仓库同步更新，可直接用于回滚。",
      "",
      "- 主仓库与安装方式：https://github.com/zhw1311255/dsh-config-jp",
      "- 回滚点 tag：`separated-2026-12-09`（合并前的分开版布局）",
      "- 同步脚本：主仓库 `scripts/sync-mirrors.mjs`",
    ].join("\n") + "\n",
  },
  {
    name: "dsh-inject",
    url: "https://github.com/zhw1311255/dsh-inject.git",
    prefix: "plugin",
    note: [
      "# dsh-inject（镜像 · plugin/ 布局）",
      "",
      "本仓库是 [`dsh-config-jp`](https://github.com/zhw1311255/dsh-config-jp) 的**镜像**，",
      "保留合并前的 `plugin/` 布局，便于回滚与历史对照。包正文同步自主仓库根目录。",
      "",
      "- 主仓库与安装方式：https://github.com/zhw1311255/dsh-config-jp",
      "- 回滚点 tag：`separated-2026-12-09`",
      "- 同步脚本：主仓库 `scripts/sync-mirrors.mjs`",
    ].join("\n") + "\n",
  },
];

const git = (args, cwd) => execFileSync("git", args, { cwd, encoding: "utf8", stdio: "pipe" });

function copyInto(dstRoot, prefix) {
  const dst = prefix ? path.join(dstRoot, prefix) : dstRoot;
  fs.mkdirSync(dst, { recursive: true });
  for (const f of PKG_FILES) {
    fs.copyFileSync(path.join(ROOT, f), path.join(dst, f));
  }
  for (const d of PKG_DIRS) {
    const from = path.join(ROOT, d);
    if (!fs.existsSync(from)) continue;
    const to = path.join(dst, d);
    fs.rmSync(to, { recursive: true, force: true });
    fs.cpSync(from, to, { recursive: true });
  }
  return dst;
}

let failed = 0;
for (const t of TARGETS) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), `mirror-${t.name}-`));
  console.log(`\n[${t.name}]`);
  try {
    git(["clone", "--depth", "1", authUrl(t.url), "."], dir);
    copyInto(dir, t.prefix);
    fs.writeFileSync(path.join(dir, "README.md"), t.note, "utf8");

    const status = git(["status", "--short"], dir).trim();
    if (!status) {
      console.log("  无改动，跳过");
      continue;
    }
    console.log("  改动 " + status.split("\n").length + " 个文件");
    if (DRY) {
      console.log(status.split("\n").slice(0, 8).map((l) => "    " + l).join("\n"));
      continue;
    }
    git(["add", "-A"], dir);
    git(["-c", "user.email=dev@local", "-c", "user.name=dev", "commit", "-m", `sync: 同步自主仓库（${new Date().toISOString().slice(0, 10)}）`], dir);
    const push = (extra) =>
      execFileSync("git", [...extra, "push", "origin", "HEAD:main"], { cwd: dir, stdio: "pipe" });
    try {
      push([]);
    } catch {
      push(["-c", `http.proxy=${PROXY}`, "-c", `https.proxy=${PROXY}`]);
    }
    console.log("  已推送 " + git(["rev-parse", "--short", "HEAD"], dir).trim());
  } catch (e) {
    failed += 1;
    console.log("  失败: " + String(e.stderr || e.message).slice(0, 200));
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
}

console.log(failed ? `\n完成，${failed} 个失败` : "\n全部同步完成");
process.exit(failed ? 1 : 0);
