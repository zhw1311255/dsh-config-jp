#!/usr/bin/env node
// 保留式配置合并：只把插件相关条目装进去，不覆盖用户已有的 provider / 模型设置
//
// 用法:
//   node scripts/merge-config.mjs --template config/cordis.patch.yml --target ~/.dsh/profiles/web/cordis.patch.yml
//   node scripts/merge-config.mjs ... --with-providers      # 连示例 provider 一起写（自建环境用）
//   node scripts/merge-config.mjs ... --dry-run
//
// 规则:
//   1. 目标文件里已有的 entry（按 id）一律保留用户的值，不覆盖
//   2. 模板里目标没有的 entry 追加进去
//   3. dsh-exec 的 insert 块始终以模板为准（重复安装要幂等）
//   4. providers 段默认不写入：用户用 DSH 自己的 Models 页配模型，无需额外操作
//   5. 目标为空数组 [] 时输出干净的 YAML 条目列表
import fs from "node:fs";
import path from "node:path";
import os from "node:os";

const argv = process.argv.slice(2);
const has = (f) => argv.includes(`--${f}`);
const val = (f, d) => {
  const i = argv.indexOf(`--${f}`);
  return i >= 0 && argv[i + 1] && !argv[i + 1].startsWith("--") ? argv[i + 1] : d;
};

const BEGIN_RE = /^# >>> providers:begin.*$/;
const END_RE = /^# <<< providers:end <<<$/;
// parse() 只收集标记之间的内容，输出时必须把标记补回来，
// 否则 configure.mjs 找不到标记就会认为「未配置 provider」（踩过）
const BEGIN_LINE = "# >>> providers:begin — 这一段由 scripts/configure.mjs 替换，别手改标记 >>>";
const END_LINE = "# <<< providers:end <<<";

function die(m) {
  console.error(`错误: ${m}`);
  process.exit(1);
}

function expandHome(p) {
  return p.startsWith("~") ? path.join(os.homedir(), p.slice(1)) : p;
}

// 按行首 `- ` 切分成 entry 块；返回 {entries:[{id, text}], providers: 文本块|null, rest: 其它行}
function parse(rawText) {
  // 统一行尾：CRLF 会让标记行尾部多出 \r，正则的 $ 就匹配不上（踩过）
  // 去 BOM：带 BOM 的文件首行 `- id:` 会匹配失败，导致第一条被静默丢弃（踩过）
  const text = rawText.replace(/^\uFEFF/, "").replace(/\r\n/g, "\n");
  const lines = text.split("\n");
  const entries = [];
  let providers = null;
  let cur = null;
  let inProviders = false;
  let providersBuf = [];

  const flush = () => {
    if (cur && cur.length) {
      const body = cur.join("\n").replace(/\s+$/, "");
      if (body.trim()) entries.push(body);
    }
    cur = null;
  };

  for (const line of lines) {
    if (BEGIN_RE.test(line)) {
      flush();
      inProviders = true;
      providersBuf = [];
      continue;
    }
    if (END_RE.test(line)) {
      inProviders = false;
      providers = providersBuf.join("\n").replace(/\s+$/, "");
      continue;
    }
    if (inProviders) {
      providersBuf.push(line);
      continue;
    }
    if (/^- /.test(line)) {
      flush();
      cur = [line];
    } else if (cur) {
      cur.push(line);
    }
    // 首个 entry 之前的注释、空行丢弃
  }
  flush();
  return { entries, providers };
}

function entryId(block) {
  if (/^- insert:/.test(block)) return "__insert__";
  const m = block.match(/^- id:\s*(.+)$/m);
  if (!m) return null;
  return m[1].trim().replace(/^['"]|['"]$/g, "");
}

const templatePath = path.resolve(val("template", "config/cordis.patch.yml"));
const targetPath = path.resolve(expandHome(val("target", "")));
if (!val("target")) die("缺少 --target（目标 profile 的 cordis.patch.yml）");
if (!fs.existsSync(templatePath)) die(`找不到模板 ${templatePath}`);

const template = parse(fs.readFileSync(templatePath, "utf8"));
const tplById = new Map();
let tplInsert = null;
for (const b of template.entries) {
  const id = entryId(b);
  if (id === "__insert__") { tplInsert = b; continue; }
  if (id) tplById.set(id, b);
}

let targetText = "";
let targetEntries = [];
let targetProviders = null;
if (fs.existsSync(targetPath)) {
  targetText = fs.readFileSync(targetPath, "utf8");
  const trimmed = targetText.trim();
  if (trimmed !== "[]" && trimmed !== "") {
    const parsed = parse(targetText);
    targetEntries = parsed.entries;
    // 关键：用户（或 configure.mjs）已经写好的 providers 段必须原样保留，
    // 否则重装一次就把用户的模型配置清空（踩过）
    targetProviders = parsed.providers;
  }
}

const targetById = new Map();
for (const b of targetEntries) {
  const id = entryId(b);
  if (id && id !== "__insert__") targetById.set(id, b);
}

// 1) 用户已有条目原样保留
const out = [];
let skippedInsert = false;
for (const b of targetEntries) {
  const id = entryId(b);
    // 只丢掉「插 dsh-exec」的旧 insert（bundle 层已接管，保留会插两个实例）；
    // 其它插件的 insert 块必须原样保留，否则会误删用户配置（复查发现的 bug）。
    if (id === "__insert__" && /id:\s*['"]?dsh-exec['"]?\s*$/m.test(b)) continue;
  out.push(b);
}

// 2) 追加模板里用户没有的条目
const added = [];
for (const [id, block] of tplById) {
  if (!targetById.has(id)) { added.push(block); }
}
out.push(...added);

// 3) insert 块（dsh-exec）
// bundle 模式（dsh-exec 自带 dsh.bundle.patch）下不能再写 insert，否则会插入第二个实例
if (tplInsert && !has("no-insert")) out.push(tplInsert);
else if (tplInsert) skippedInsert = true;

// 4) providers 段：显式要为模板示例；否则沿用目标里已有的（用户自己配的）
let providers = null;
if (has("with-providers")) {
  if (!template.providers) die("模板里没有 providers 段标记");
  providers = template.providers;
} else if (targetProviders) {
  providers = targetProviders;
}
if (providers) out.unshift(`${BEGIN_LINE}\n${providers}\n${END_LINE}`);

if (has("dry-run")) {
  console.log(out.join("\n\n"));
  process.exit(0);
}

fs.mkdirSync(path.dirname(targetPath), { recursive: true });
if (fs.existsSync(targetPath)) {
  fs.copyFileSync(targetPath, `${targetPath}.bak-${Date.now()}`);
}
fs.writeFileSync(targetPath, out.join("\n\n") + "\n", "utf8");

const kept = [...targetById.keys()];
console.log(`已合并 -> ${targetPath}`);
console.log(`  保留用户条目 ${kept.length} 个${kept.length ? ": " + kept.slice(0, 6).join(", ") + (kept.length > 6 ? " …" : "") : ""}`);
console.log(`  新增插件条目 ${added.length} 个${added.length ? ": " + added.map((b) => entryId(b)).join(", ") : ""}`);
console.log(`  dsh-exec insert: ${skippedInsert ? "已跳过（dsh-exec 自带 bundle 层）" : tplInsert ? "已写入（以模板为准）" : "模板缺失"}`);
console.log(`  providers 段: ${has("with-providers") ? "按示例写入" : providers ? "保留你已有的（未改动）" : "无（用 DSH Models 页配你自己的模型）"}`);
