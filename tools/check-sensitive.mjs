// 提交前敏感/安全信息检查：只扫描已暂存文件。
// 用法：node tools/check-sensitive.mjs
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';

const staged = execFileSync('git', ['diff', '--cached', '--name-only', '--diff-filter=ACMR', '-z'], { encoding: 'utf8' })
  .split('\0').filter(Boolean);
if (!staged.length) {
  console.log('没有暂存文件，跳过检查。');
  process.exit(0);
}

const FORBIDDEN_PATH = [
  /(^|\/)(data|feedback-inbox|design|\.trae-html-share-packages|\.screenshots)(\/|$)/,
  /(^|\/)server\/certs(\/|$)/,
  /(^|\/)(auth-secret|cli\.json|credentials\.json)$/,
  /\.(pem|key|jks|keystore|p12|pfx|env)$/i,
  /^docs\/.*\.docx$/i,
];
const PATTERNS = [
  ['私钥', /-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----/],
  ['GitHub token', /\bgh[pousr]_[A-Za-z0-9]{20,}\b/],
  ['GitHub fine-grained token', /\bgithub_pat_[A-Za-z0-9_]{20,}\b/],
  ['AWS key', /\bAKIA[0-9A-Z]{16}\b/],
  ['Slack token', /\bxox[baprs]-[A-Za-z0-9-]{10,}\b/],
  ['Google API key', /\bAIza[0-9A-Za-z_-]{30,}\b/],
  ['JWT', /\beyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\b/],
];
const ALLOWED_IPS = new Set(['127.0.0.1', '0.0.0.0', '255.255.255.255', '192.168.1.10', '192.168.1.20', '192.168.1.21']);
const IPV4 = /\b(?:\d{1,3}\.){3}\d{1,3}\b/g;

function isAllowedIp(ip) {
  if (ALLOWED_IPS.has(ip)) return true;
  if (/^192\.0\.2\./.test(ip) || /^198\.51\.100\./.test(ip) || /^203\.0\.113\./.test(ip)) return true;
  return false;
}

const findings = [];
for (const file of staged) {
  if (FORBIDDEN_PATH.some((re) => re.test(file))) {
    findings.push(file + ' :: 禁止提交的敏感/运行文件');
    continue;
  }
  if (!fs.existsSync(file)) continue;
  const buf = fs.readFileSync(file);
  if (buf.includes(0)) continue; // 二进制文件跳过文本扫描
  const text = buf.toString('utf8');
  const lines = text.split(/\r?\n/);
  for (let i = 0; i < lines.length; i++) {
    const line = lines[i];
    for (const [name, re] of PATTERNS) {
      if (re.test(line)) findings.push(`${file}:${i + 1} :: 疑似${name}`);
    }
    for (const ip of line.match(IPV4) || []) {
      if (!isAllowedIp(ip)) findings.push(`${file}:${i + 1} :: IP 地址 ${ip}（请改用占位地址或文档示例网段）`);
    }
  }
}

if (findings.length) {
  console.error('发现敏感或安全信息，已阻止提交：');
  for (const f of [...new Set(findings)]) console.error(' - ' + f);
  process.exit(1);
}
console.log(`已检查 ${staged.length} 个暂存文件，未发现敏感信息。`);