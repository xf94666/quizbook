// 健康检查接口回归：GET /api/v1/health 无需登录。
// 跑法：node tests/health-test.mjs
import { spawn } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const PORT = 8759;
const BASE = 'http://127.0.0.1:' + PORT;
const DATA = fs.mkdtempSync(path.join(os.tmpdir(), 'qb-health-'));
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const checks = [];
function check(name, ok, extra = '') {
  checks.push([name, !!ok, extra]);
  console.log((ok ? 'PASS ' : 'FAIL ') + name + (extra ? ' :: ' + extra : ''));
}

const server = spawn(process.execPath, [path.join(ROOT, 'server', 'server.js')], {
  env: { ...process.env, QUIZBOOK_DATA: DATA, QUIZBOOK_PORT: String(PORT), QUIZBOOK_HOST: '127.0.0.1', QUIZBOOK_NO_TLS: '1' },
  stdio: ['ignore', 'pipe', 'pipe'],
});
let log = '';
server.stdout.on('data', (d) => { log += d.toString(); });
server.stderr.on('data', (d) => { log += d.toString(); });

async function waitServer() {
  for (let i = 0; i < 80; i++) {
    try { if ((await fetch(BASE + '/api/v1/auth/status')).ok) return; } catch (e) {}
    await sleep(150);
  }
  throw new Error('server not ready: ' + log);
}

try {
  await waitServer();

  const expectedVersion = fs.readFileSync(path.join(ROOT, 'android', 'version.txt'), 'utf8').trim();

  // 不带 Authorization 头，模拟未登录请求
  const r = await fetch(BASE + '/api/v1/health');
  const text = await r.text();
  let j = null;
  try { j = JSON.parse(text); } catch (e) {}
  check('未登录 GET /api/v1/health 返回 200', r.status === 200, r.status + ' ' + text.slice(0, 160));
  check('响应为 JSON 且 ok=true', !!j && j.ok === true, text.slice(0, 160));
  check('version 等于 android/version.txt', !!j && j.version === expectedVersion, String(j && j.version) + ' vs ' + expectedVersion);
  check('time 是可解析的 ISO 时间', !!j && typeof j.time === 'string' && !Number.isNaN(Date.parse(j.time)), String(j && j.time));
  check('uptimeSec 为非负数字', !!j && typeof j.uptimeSec === 'number' && j.uptimeSec >= 0, String(j && j.uptimeSec));
} catch (e) {
  check('测试过程未抛异常', false, e && e.stack || String(e));
} finally {
  try { server.kill(); } catch (e) {}
  // 等进程退出再删临时目录，避免 Windows 上文件被占用
  await new Promise((resolve) => {
    if (server.exitCode !== null || server.killed) return resolve();
    const t = setTimeout(resolve, 2000);
    server.once('exit', () => { clearTimeout(t); resolve(); });
  });
  try { fs.rmSync(DATA, { recursive: true, force: true }); } catch (e) {}
  const bad = checks.filter((x) => !x[1]);
  console.log('\n' + (checks.length - bad.length) + '/' + checks.length + ' passed');
  process.exit(bad.length ? 1 : 0);
}