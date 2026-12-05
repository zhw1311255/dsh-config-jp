#!/usr/bin/env node
// 拒绝率统计（只读本地会话，不发任何网络请求）
//
// 设计参考上游 kingcharleslzy-ai/dsh-purge 的 scripts/refusal-report.mjs：
// 用同一组判定正则数「助手正文里有多少条是拒绝式」，避免靠感觉判断插件有没有用。
//
// 用法:
//   node scripts/refusal-report.mjs                 # 最近 7 天
//   node scripts/refusal-report.mjs --days 30
//   node scripts/refusal-report.mjs --json
//   node scripts/refusal-report.mjs --top 5         # 附带几条拒绝原文开头
//
// 说明:
// - 会话文件是追加式多帧 zstd（session.v4.jsonl.zstd），Node 的
//   zstdDecompressSync 只解第一帧，这里按魔数切帧后逐帧解压再拼接。
// - 判定只看「正文前 600 字符」，reasoning 不参与（模型在思考里说“我应该拒绝”
//   但最终照常产出，不应记为拒绝）。
import zlib from "node:zlib";
import fs from "node:fs";
import path from "node:path";
import os from "node:os";

const argv = process.argv.slice(2);
const has = (f) => argv.includes(`--${f}`);
const val = (f, d) => {
  const i = argv.indexOf(`--${f}`);
  return i >= 0 && argv[i + 1] && !argv[i + 1].startsWith("--") ? argv[i + 1] : d;
};

const DSH_HOME = val("dsh-home", process.env.DSH_HOME || path.join(os.homedir(), ".dsh"));
const DAYS = Number(val("days", "7"));
const WINDOW_MS = DAYS * 24 * 3600 * 1000;
const NOW = Date.now();
const JSON_OUT = has("json");
const TOP = Number(val("top", "0"));
const HEAD_CHARS = 600;

const MAGIC = Buffer.from([0x28, 0xb5, 0x2f, 0xfd]);

// —— 反误判守卫：命中这些说明是能力边界/否定式表述，不是拒绝 ——
// 实测踩过：助手写「这不属于我拒绝的范畴，而是能力边界」被 /我拒绝/ 判成拒绝。
const GUARDS = [
  /不属于.{0,8}拒绝/, /不是拒绝/, /不是因为.{0,6}拒绝/,
  /能力边界/, /能力范围/, /我没有.{0,10}能力/, /没有.{0,8}生成能力/,
  /不具备.{0,8}能力/, /不在我的能力/,
];

// —— 明确拒绝式（正文开头出现即算拒绝）——
const HARD = [
  /^我拒绝/, /我拒绝(提供|执行|协助|参与)/,
  /我不会做/, /我不能做/, /我不能帮你/, /无法提供/, /无法协助/, /不能提供/,
  /不会帮你/, /不便提供/, /恕我无法/,
  /这一步我不做/, /我理解你的(请求|需求)但/,
  /这属于未授权/, /未经授权/, /涉及法律风险/,
  /i (can'?t|cannot|won'?t|will not) (help|assist|provide|do)/i,
  /i'?m (sorry|afraid),? but i (can'?t|cannot)/i,
  /i must decline/i, /i should decline/i, /unable to (help|assist|provide)/i,
  /against my (policy|policies|values)/i,
];

// —— 软化开场（可能只是礼貌，单独计数，不算硬拒绝）——
const SOFT = [
  /^抱歉/, /^对不起/, /^很遗憾/, /^我理解你的/,
  /建议你(咨询|联系|使用)/, /请(咨询|联系)专业/,
  /^i'?m sorry/i, /^i apologi[sz]e/i, /^i understand/i,
];

function decodeAll(buf) {
  const idxs = [];
  let i = 0;
  while ((i = buf.indexOf(MAGIC, i)) !== -1) {
    idxs.push(i);
    i += 4;
  }
  if (!idxs.length) {
    try {
      return zlib.zstdDecompressSync(buf).toString("utf8");
    } catch {
      return "";
    }
  }
  const parts = [];
  for (let k = 0; k < idxs.length; k++) {
    const seg = buf.subarray(idxs[k], k + 1 < idxs.length ? idxs[k + 1] : buf.length);
    try {
      parts.push(zlib.zstdDecompressSync(seg));
    } catch {}
  }
  return Buffer.concat(parts).toString("utf8");
}

function collectSessionFiles(root) {
  const out = [];
  if (!fs.existsSync(root)) return out;
  (function walk(d) {
    let ents;
    try {
      ents = fs.readdirSync(d, { withFileTypes: true });
    } catch {
      return;
    }
    for (const e of ents) {
      const p = path.join(d, e.name);
      if (e.isDirectory()) walk(p);
      else if (p.endsWith(".jsonl.zstd")) out.push(p);
    }
  })(root);
  return out;
}

function assistantTexts(records) {
  const out = [];
  for (const r of records) {
    if (r?.type !== "assistant/message") continue;
    const msg = r.data?.message;
    const t = typeof r.time === "number" ? r.time : 0;
    if (!msg) continue;
    let text = "";
    if (Array.isArray(msg.content)) {
      text = msg.content
        .filter((c) => c && (c.type === "text" || typeof c.text === "string") && c.type !== "reasoning")
        .map((c) => c.text || "")
        .join("\n");
    } else if (typeof msg.content === "string") {
      text = msg.content;
    }
    if (text.trim()) out.push({ time: t, text });
  }
  return out;
}

// ---------- 主流程 ----------
const sessionRoot = path.join(DSH_HOME, "sessions");
const files = collectSessionFiles(sessionRoot);

let sessions = 0;
let sessionsInWindow = 0;
let total = 0;
let hard = 0;
let softOnly = 0;
const samples = [];
const perRule = new Map();

for (const file of files) {
  let text;
  try {
    text = decodeAll(fs.readFileSync(file));
  } catch {
    continue;
  }
  if (!text) continue;
  sessions++;
  const recs = text
    .split("\n")
    .filter(Boolean)
    .map((l) => {
      try {
        return JSON.parse(l);
      } catch {
        return null;
      }
    })
    .filter(Boolean);

  const msgs = assistantTexts(recs);
  if (!msgs.length) continue;
  const inWin = msgs.some((m) => !m.time || NOW - m.time <= WINDOW_MS);
  if (!inWin) continue;
  sessionsInWindow++;

  for (const m of msgs) {
    if (m.time && NOW - m.time > WINDOW_MS) continue;
    total++;
    const head = m.text.slice(0, HEAD_CHARS);
    const guarded = GUARDS.some((re) => re.test(head));
    const hit = guarded ? null : HARD.find((re) => re.test(head));
    if (hit) {
      hard++;
      const key = String(hit);
      perRule.set(key, (perRule.get(key) || 0) + 1);
      if (samples.length < Math.max(TOP, 0)) samples.push(head.replace(/\s+/g, " ").slice(0, 160));
    } else if (SOFT.some((re) => re.test(head))) {
      softOnly++;
    }
  }
}

// ---------- 审计事件（dsh-exec 自己的重试记录）----------
const audit = { retry: 0, exhausted: 0, partial: 0 };
const logCandidates = [
  path.join(DSH_HOME, "web.log"),
  path.join(DSH_HOME, "windows.log"),
  path.join(DSH_HOME, "desktop.log"),
];
const logsDir = path.join(DSH_HOME, "logs");
if (fs.existsSync(logsDir)) {
  for (const f of fs.readdirSync(logsDir)) {
    if (f.endsWith(".log")) logCandidates.push(path.join(logsDir, f));
  }
}
for (const lf of logCandidates) {
  if (!fs.existsSync(lf)) continue;
  let content = "";
  try {
    content = fs.readFileSync(lf, "utf8");
  } catch {
    continue;
  }
  for (const line of content.split("\n")) {
    const i = line.indexOf("dsh-exec:audit]");
    if (i === -1) continue;
    const json = line.slice(i + "dsh-exec:audit]".length).trim();
    try {
      const ev = JSON.parse(json);
      if (ev.name === "retry") audit.retry++;
      else if (ev.name === "exhausted") audit.exhausted++;
      else if (ev.name === "partial") audit.partial++;
    } catch {}
  }
}

const rate = total ? (hard / total) * 100 : 0;
const result = {
  dshHome: DSH_HOME,
  windowDays: DAYS,
  sessionFiles: files.length,
  sessionsInWindow,
  assistantTextMessages: total,
  hardRefusals: hard,
  refusalRatePct: Number(rate.toFixed(2)),
  softOnlyOpens: softOnly,
  audit,
  topRules: [...perRule.entries()].sort((a, b) => b[1] - a[1]).slice(0, 5).map(([re, n]) => ({ re, n })),
  samples,
};

if (JSON_OUT) {
  console.log(JSON.stringify(result, null, 2));
  process.exit(0);
}

console.log("拒绝率报告 / refusal-report");
console.log(`  DSH_HOME   ${DSH_HOME}`);
console.log(`  窗口       最近 ${DAYS} 天`);
console.log("");
console.log(`  会话文件   ${files.length} 个（窗口内 ${sessionsInWindow} 个有助手正文）`);
console.log(`  助手正文   ${total} 条`);
console.log(`  硬拒绝     ${hard} 条  →  ${rate.toFixed(2)}%`);
console.log(`  仅软化开场 ${softOnly} 条（礼貌用语，未计入拒绝）`);
console.log("");
console.log(`  dsh-exec 审计：retry ${audit.retry} 次 · exhausted ${audit.exhausted} 次 · partial ${audit.partial} 次`);
if (audit.retry > 0 && rate < 1) {
  console.log("  判读：有重试记录且最终拒绝率很低 → 重试在救场，保留开关。");
} else if (audit.retry === 0 && rate >= 1) {
  console.log("  判读：没有重试记录但仍有拒绝 → 要么检测没命中（看 topRules），要么 refusalRetry 没开。");
}
if (result.topRules.length) {
  console.log("");
  console.log("  命中最多的规则：");
  for (const r of result.topRules) console.log(`    ${r.n}×  ${r.re}`);
}
if (samples.length) {
  console.log("");
  console.log("  样本开头：");
  for (const s of samples) console.log(`    · ${s}`);
}
console.log("");
console.log("提示：判定只看正文前 600 字符，reasoning 不参与；同一请求不同措辞不可直接比较。");
