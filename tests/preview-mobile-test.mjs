// 本机手机预览工具自检：验证手机视口、触控、页面交互。
// 跑法：node tests/preview-mobile-test.mjs
import { spawn } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const TOOL = path.join(ROOT, 'tools', 'preview-mobile.mjs');
const candidates = [
  process.env.CHROME_PATH,
  process.env.QUIZBOOK_BROWSER,
  'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe',
  'C:\\Program Files (x86)\\Google\\Chrome\\Application\\chrome.exe',
  'C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe',
  'C:\\Program Files\\Microsoft\\Edge\\Application\\msedge.exe',
].filter(Boolean);
const browser = candidates.find((p) => { try { return fs.statSync(p).isFile(); } catch (e) { return false; } });
if (!browser) {
  console.log('SKIP 本机没有 Chrome/Edge');
  process.exit(0);
}

const args = [TOOL, '--check', '--port', '8793', '--browser', browser];
const child = spawn(process.execPath, args, { cwd: ROOT, stdio: ['ignore', 'pipe', 'pipe'] });
let out = '';
let err = '';
child.stdout.on('data', (d) => { out += d.toString(); });
child.stderr.on('data', (d) => { err += d.toString(); });
const timer = setTimeout(() => {
  console.error('FAIL 预览自检超时');
  out.split(/\r?\n/).filter(Boolean).forEach((l) => console.log('  ' + l));
  if (err) console.error(err);
  try { child.kill(); } catch (e) {}
  process.exit(1);
}, 40000);

child.on('exit', (code) => {
  clearTimeout(timer);
  out.split(/\r?\n/).filter(Boolean).forEach((l) => console.log('  ' + l));
  const ok = code === 0 && /OK \d+\/\d+/.test(out) && !/FAIL /.test(out);
  if (!ok) {
    if (err) console.error(err);
    console.error('FAIL 预览自检失败（exit=' + code + '）');
    process.exit(1);
  }
  console.log('PASS 本机手机预览自检');
  process.exit(0);
});