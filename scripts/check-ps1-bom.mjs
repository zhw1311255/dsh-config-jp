#!/usr/bin/env node
// 检查所有 .ps1 是否带 UTF-8 BOM。
//
// 为什么必须带：Windows PowerShell 5.1 对无 BOM 文件按 ANSI 解码，
// 含中文的脚本会直接语法错误（本项目实测踩过：edit 工具写回时把 BOM 去掉了）。
//
// 用法：node scripts/check-ps1-bom.mjs
import fs from "node:fs";
import path from "node:path";

const root = path.resolve(process.argv[2] || ".");
const bad = [];

function walk(dir) {
  for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
    if (e.name === ".git" || e.name === "node_modules") continue;
    const p = path.join(dir, e.name);
    if (e.isDirectory()) walk(p);
    else if (e.name.endsWith(".ps1")) {
      const b = fs.readFileSync(p);
      if (!(b[0] === 0xef && b[1] === 0xbb && b[2] === 0xbf)) bad.push(path.relative(root, p));
    }
  }
}

walk(root);
if (bad.length) {
  console.error("以下 .ps1 缺少 UTF-8 BOM（Windows PowerShell 5.1 会解析失败）：");
  for (const f of bad) console.error("  " + f);
  process.exit(1);
}
console.log("所有 .ps1 均带 BOM");
