#!/usr/bin/env node
// 换模型 / 换 API 的配置工具（跨平台，只需要 Node）
//
// 用法:
//   node scripts/configure.mjs --list
//   node scripts/configure.mjs --provider openai --base-url https://api.openai.com/v1 \
//        --key-env OPENAI_API_KEY --model gpt-4o-mini
//   node scripts/configure.mjs --provider ollama --base-url http://127.0.0.1:11434/v1 \
//        --key-env OLLAMA_KEY --models "llama3.1,qwen2.5" --model llama3.1
//
// 选项:
//   --provider    provider 名（字母数字下划线横线），默认 openai
//   --base-url    兼容 OpenAI 的 /v1 地址
//   --key-env     存放 key 的环境变量名（写在 ~/.dsh/.env 里）
//   --model       默认模型 id
//   --models      逗号分隔的可用模型列表，默认就是 --model 一个
//   --api         默认 openai-completions
//   --ctx         上下文窗口，默认 128000
//   --max         最大输出，默认 8192
//   --file        目标 patch 文件，默认 ./config/cordis.patch.yml
//   --dry-run     只打印，不写盘
import fs from "node:fs";
import path from "node:path";

const BEGIN_RE = /^# >>> providers:begin.*$/m;
const END_RE = /^# <<< providers:end <<<$/m;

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

function readTarget() {
  const file = path.resolve(val("file", "config/cordis.patch.yml"));
  if (!fs.existsSync(file)) die(`找不到 ${file}`);
  // 统一行尾：CRLF 会让标记行尾部多出 \r，多行正则的 $ 匹配不上
  const text = fs.readFileSync(file, "utf8").replace(/\r\n/g, "\n").replace(/^\uFEFF/, "");
  // 全新安装时配置里没有 providers 段（模型留给 DSH Models 页配），
  // 那种情况下不能报错，改为插入
  const hasBlock = BEGIN_RE.test(text) && END_RE.test(text);
  return { file, text, hasBlock };
}

function currentBlock(text) {
  const b = text.search(BEGIN_RE);
  const e = text.search(END_RE);
  return text.slice(b, e).trimEnd();
}

// ---- --list ----
if (has("list")) {
  const { file, text, hasBlock } = readTarget();
  console.log(`文件      ${file}`);
  if (!hasBlock) {
    console.log("provider  未配置");
    console.log("说明      当前用 DSH 自带的默认模型；要换用自己的 API 就跑下面的命令（不带 --list）");
    process.exit(0);
  }
  const block = currentBlock(text);
  const provider = block.match(/^\s+provider:\s*(\S+)/m)?.[1] ?? "?";
  const model = block.match(/^\s+model:\s*(\S+)/m)?.[1] ?? "?";
  const baseUrl = block.match(/baseURL:\s*(\S+)/)?.[1] ?? "?";
  const keyEnv = block.match(/apiKeyEnv:\s*(\S+)/)?.[1] ?? "?";
  // 模型行缩进 10 空格以上；两个 entry 是行首 `- id:`，不能算进模型
  const models = [...block.matchAll(/^\s{10,}- id:\s*"?([^"\n]+)"?$/gm)].map((m) => m[1]);
  console.log(`provider  ${provider}`);
  console.log(`默认模型  ${model}`);
  console.log(`baseURL   ${baseUrl}`);
  console.log(`key 环境变量 ${keyEnv}`);
  console.log(`模型数    ${models.length}`);
  if (models.length) console.log(`前几个    ${models.slice(0, 8).join(", ")}${models.length > 8 ? " …" : ""}`);
  process.exit(0);
}

// ---- 生成新块 ----
const provider = val("provider", "openai");
const baseUrl = val("base-url");
const keyEnv = val("key-env");
const model = val("model");
const api = val("api", "openai-completions");
const ctx = Number(val("ctx", "128000"));
const max = Number(val("max", "8192"));
const modelList = (val("models", "") || model || "")
  .split(",")
  .map((s) => s.trim())
  .filter(Boolean);

if (!baseUrl) die("缺少 --base-url（例如 https://api.openai.com/v1）");
if (!keyEnv) die("缺少 --key-env（存放 key 的环境变量名，例如 OPENAI_API_KEY）");
if (!model && !modelList.length) die("缺少 --model 或 --models");

if (!/^[A-Za-z0-9_-]+$/.test(provider)) die(`--provider 只能是字母数字下划线横线: ${provider}`);
if (!/^https?:\/\/\S+$/.test(baseUrl)) die(`--base-url 需要 http(s) 地址: ${baseUrl}`);
if (!/^[A-Z][A-Z0-9_]*$/.test(keyEnv)) die(`--key-env 需要大写下划线标识符: ${keyEnv}`);
if (!Number.isFinite(ctx) || ctx <= 0) die(`--ctx 非法: ${ctx}`);
if (!Number.isFinite(max) || max <= 0) die(`--max 非法: ${max}`);

const defModel = model || modelList[0];
if (!modelList.includes(defModel)) modelList.unshift(defModel);

const lines = [
  "# >>> providers:begin — 这一段由 scripts/configure.mjs 替换，别手改标记 >>>",
  "- id: agent-default-model",
  "  name: '@deepseek-ai/dsh-agent-default-model'",
  "  config:",
  `    provider: ${provider}`,
  `    model: ${defModel}`,
  "- id: llm-pi-ai",
  "  name: '@deepseek-ai/dsh-llm-pi-ai'",
  "  config:",
  "    providers:",
  `      ${provider}:`,
  `        displayName: ${provider}`,
  `        apiKeyEnv: ${keyEnv}`,
  `        api: ${api}`,
  `        baseURL: ${baseUrl}`,
  `        defaultContextWindow: ${ctx}`,
  `        defaultMaxTokens: ${max}`,
  "        defaultInput: [ text ]",
  "        models:",
];
for (const m of modelList) {
  lines.push(`          - id: ${m}`, `            name: ${m}`, `            contextWindow: ${ctx}`, `            maxTokens: ${max}`, "            input: [ text ]");
}
lines.push("# <<< providers:end <<<");

const block = lines.join("\n");

if (has("dry-run")) {
  console.log(block);
  process.exit(0);
}

const { file, text, hasBlock } = readTarget();
let updated;
if (hasBlock) {
  updated = text.replace(/# >>> providers:begin[\s\S]*?# <<< providers:end <<</, block);
} else {
  // 没有 providers 段：插到文件最前面（YAML 顶层数组顺序不影响语义）
  const body = text.trim() === "[]" ? "" : text.replace(/^\s*\[\s*\]\s*$/, "");
  updated = block + "\n\n" + body.replace(/^\n+/, "");
}
fs.writeFileSync(file, updated.endsWith("\n") ? updated : updated + "\n", "utf8");
console.log(`已写入 ${file}`);
console.log(`  provider=${provider}  model=${defModel}  模型数=${modelList.length}`);
console.log(`  baseURL=${baseUrl}  keyEnv=${keyEnv}`);
console.log("\n记得把密钥写进 ~/.dsh/.env：");
console.log(`  ${keyEnv}=你的key`);
