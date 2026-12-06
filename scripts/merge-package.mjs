#!/usr/bin/env node
// 保留式 package.json 合并：只确保 bundles 里挂上 dsh-purge-community，不动 dependencies
//
// 为什么需要：repo 的 config/package.json 里 dependencies 是空的。如果直接 cp 覆盖，
// 会把 `dsh plugin add` 刚写进去的依赖清掉，之后任何一次 pnpm 操作都会把包 prune 掉。
//
// 用法: node scripts/merge-package.mjs --target ~/.dsh/profiles/web/package.json
import fs from "node:fs";
import path from "node:path";
import os from "node:os";

const argv = process.argv.slice(2);
const has = (f) => argv.includes(`--${f}`);
const val = (f, d) => {
  const i = argv.indexOf(`--${f}`);
  return i >= 0 && argv[i + 1] && !argv[i + 1].startsWith("--") ? argv[i + 1] : d;
};

function die(m) {
  console.error(`错误: ${m}`);
  process.exit(1);
}
const expandHome = (p) => (p.startsWith("~") ? path.join(os.homedir(), p.slice(1)) : p);

if (!val("target")) die("缺少 --target（profile 的 package.json）");
const target = path.resolve(expandHome(val("target")));

// 必须进 bundles 的包：dsh-purge-community（purge 主体）与 dsh-exec（0.4+ 自带 bundle 层）。
// 踩过的坑：dsh plugin add 只在**首次**安装时登记 bundles；0.1.x 的 dsh-exec 没有 bundle 字段，
// 之后升级到 0.4.x 只更新 dependencies，bundles 一直是缺的 → 插件根本不加载，
// 表现为「装了插件但模型照旧」。所以这里每次都补。
const REQUIRED_BUNDLES = ["dsh-purge-community", "dsh-exec"];
const PLUGIN_DEPS = ["dsh-exec", "dsh-purge-community"];

let pkg = {};
if (fs.existsSync(target)) {
  try {
    pkg = JSON.parse(fs.readFileSync(target, "utf8"));
  } catch (e) {
    die(`package.json 解析失败: ${e.message}`);
  }
}

pkg.name ??= "dsh-profile-web";
pkg.private ??= true;
pkg.dsh ??= {};
pkg.dsh.profile ??= {};

// bundles 由 dsh 自己初始化（dsh plugin add 首次会写入 @deepseek-ai/dsh-base 等）。
// 这里绝不能凭空创建空数组，否则 base layer 挂不上，配置树里所有 entry 都会消失。
if (!Array.isArray(pkg.dsh.profile.bundles)) {
  console.log(`WARN  ${target} 里没有 dsh.profile.bundles，跳过（应由 dsh plugin add 初始化）`);
  process.exit(0);
}

const before = [...pkg.dsh.profile.bundles];
const profileDir = path.dirname(target);
const addedBundles = [];
const skippedMissing = [];
for (const name of REQUIRED_BUNDLES) {
  if (pkg.dsh.profile.bundles.includes(name)) continue;
  // 关键：只登记确实装在本 profile 里的包。
  // 否则「只装 dsh-exec」的场景会把 dsh-purge-community 也写进 bundles，
  // 宿主启动时解析不到该 bundle 就会报警并跳过（--exec-only 实测踩到）。
  const installed = fs.existsSync(path.join(profileDir, "node_modules", name, "package.json"));
  if (!installed) {
    skippedMissing.push(name);
    continue;
  }
  pkg.dsh.profile.bundles.push(name);
  addedBundles.push(name);
}

// dependencies 只补缺失的键，绝不删除已有项
pkg.dependencies ??= {};
const depKeys = Object.keys(pkg.dependencies);
// 只对「确实装在本 profile 里」的包检查依赖键；
// 否则 --exec-only（没装 purge）会误报「缺少依赖键 dsh-purge-community」。
const profileDirForDeps = path.dirname(target);
const missingDeps = PLUGIN_DEPS.filter(
  (d) =>
    !depKeys.includes(d) &&
    fs.existsSync(path.join(profileDirForDeps, "node_modules", d, "package.json")),
);

if (has("dry-run")) {
  console.log(JSON.stringify(pkg, null, 2));
  process.exit(0);
}

if (fs.existsSync(target)) {
  fs.copyFileSync(target, `${target}.bak-${Date.now()}`);
}
fs.writeFileSync(target, JSON.stringify(pkg, null, 2) + "\n", "utf8");

console.log(`已合并 -> ${target}`);
console.log(`  bundles: ${before.length} → ${pkg.dsh.profile.bundles.length}${addedBundles.length ? "（新增 " + addedBundles.join(", ") + "）" : "（已齐）"}`);
console.log(`  dependencies 保留 ${depKeys.length} 项`);
if (skippedMissing.length) {
  console.log(`  未安装、故未登记: ${skippedMissing.join(", ")}`);
}
if (missingDeps.length) {
  console.log(`  WARN 缺少依赖键: ${missingDeps.join(", ")}（通常由 dsh plugin add 写入；若缺失请重跑安装）`);
}
