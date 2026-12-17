// 启动时 /auth/me 非 401 失败不应把已登录账号静默切回本机模式；401 才清登录态。
// 跑法：node tests/auth-restore-test.mjs
import { spawn } from 'node:child_process';
import fs from 'node:fs';
import http from 'node:http';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const PORT = 8757;
const CDP_PORT = 9257;
const APP_URL = 'http://127.0.0.1:' + PORT + '/';
const CHROME = 'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe';
const MIME = {
  '.html': 'text/html; charset=utf-8', '.js': 'application/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8', '.json': 'application/json; charset=utf-8',
  '.png': 'image/png', '.svg': 'image/svg+xml',
};
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const checks = [];
function check(name, ok, extra = '') {
  checks.push([name, !!ok, extra]);
  console.log((ok ? 'PASS ' : 'FAIL ') + name + (extra ? ' :: ' + extra : ''));
}

let meMode = '500';
const server = http.createServer((req, res) => {
  const u = new URL(req.url, 'http://x');
  if (u.pathname === '/api/v1/auth/me') {
    res.setHeader('Content-Type', 'application/json; charset=utf-8');
    if (meMode === '401') {
      res.writeHead(401);
      res.end(JSON.stringify({ ok: false, error: '登录已过期' }));
    } else if (meMode === 'ok') {
      res.writeHead(200);
      res.end(JSON.stringify({ ok: true, user: { id: 'u1', name: '云端账号', role: 'member', mustChangePassword: false } }));
    } else {
      res.writeHead(503);
      res.end(JSON.stringify({ ok: false, error: '服务暂时不可用' }));
    }
    return;
  }
  if (u.pathname.startsWith('/api/')) {
    res.writeHead(503, { 'Content-Type': 'application/json; charset=utf-8' });
    res.end(JSON.stringify({ ok: false, error: 'offline' }));
    return;
  }
  let p = decodeURIComponent(u.pathname);
  if (p === '/') p = '/index.html';
  const f = path.join(ROOT, 'web', p);
  if (!fs.existsSync(f) || !fs.statSync(f).isFile()) {
    res.writeHead(404, { 'Content-Type': 'text/plain' });
    res.end('not found');
    return;
  }
  res.writeHead(200, { 'Content-Type': MIME[path.extname(f)] || 'application/octet-stream' });
  fs.createReadStream(f).pipe(res);
});
await new Promise((resolve) => server.listen(PORT, '127.0.0.1', resolve));

let chrome = null;
let ws = null;
let profile = '';
try {
  profile = fs.mkdtempSync(path.join(os.tmpdir(), 'qb-auth-restore-'));
  chrome = spawn(CHROME, [
    '--headless=new', '--disable-gpu', '--no-first-run', '--no-default-browser-check',
    '--remote-debugging-port=' + CDP_PORT, '--remote-allow-origins=*',
    '--user-data-dir=' + profile, '--window-size=1280,900', APP_URL,
  ], { stdio: 'ignore' });
  let page = null;
  // Windows GitHub Runner 首次启动 Chrome 可能较慢，最多等 60 秒。
  for (let i = 0; i < 300; i++) {
    try {
      const list = await (await fetch('http://127.0.0.1:' + CDP_PORT + '/json/list')).json();
      page = list.find((x) => x.type === 'page' && x.webSocketDebuggerUrl);
      if (page) break;
    } catch (e) {}
    await sleep(200);
  }
  if (!page) throw new Error('Chrome CDP page not found');
  ws = new WebSocket(page.webSocketDebuggerUrl);
  await new Promise((resolve, reject) => { ws.onopen = resolve; ws.onerror = reject; });
  let seq = 0;
  const pending = new Map();
  const errors = [];
  ws.onmessage = (ev) => {
    const msg = JSON.parse(ev.data);
    if (msg.method === 'Runtime.exceptionThrown') {
      const d = msg.params.exceptionDetails;
      errors.push((d.exception && (d.exception.description || d.exception.value)) || d.text || 'exception');
      return;
    }
    if (!msg.id) return;
    const p = pending.get(msg.id);
    if (!p) return;
    pending.delete(msg.id);
    if (msg.error) p.reject(new Error(msg.error.message)); else p.resolve(msg.result);
  };
  const send = (method, params = {}) => new Promise((resolve, reject) => {
    const id = ++seq;
    pending.set(id, { resolve, reject });
    ws.send(JSON.stringify({ id, method, params }));
  });
  const evalJs = async (expression) => {
    const r = await send('Runtime.evaluate', { expression, awaitPromise: true, returnByValue: true, userGesture: true });
    if (r.exceptionDetails) {
      const d = r.exceptionDetails;
      throw new Error((d.exception && (d.exception.description || d.exception.value)) || d.text || 'evaluate failed');
    }
    return r.result && r.result.value;
  };
  const waitFor = async (expr, timeout = 8000) => {
    const start = Date.now();
    while (Date.now() - start < timeout) {
      try { if (await evalJs(expr)) return true; } catch (e) {}
      await sleep(200);
    }
    return false;
  };
  await send('Page.enable');
  await send('Runtime.enable');
  await send('Emulation.setDeviceMetricsOverride', { width: 1280, height: 900, deviceScaleFactor: 1, mobile: false });
  await waitFor('!!document.querySelector("#view")');
  await sleep(300);

  const saved = { token: 'saved-token', user: { id: 'u1', name: '离线账号', role: 'member', mustChangePassword: false } };
  await evalJs(`localStorage.setItem('qb.auth', ${JSON.stringify(JSON.stringify(saved))}); localStorage.setItem('qb.accounts.v1', ${JSON.stringify(JSON.stringify([saved]))})`);

  // 非 401：保留账号身份，不能静默进入本机模式
  meMode = '503';
  await send('Page.reload');
  const kept = await waitFor(`document.getElementById('sideUserName') && document.getElementById('sideUserName').textContent === '离线账号'`);
  const authAfter503 = await evalJs(`localStorage.getItem('qb.auth') || ''`);
  check('启动连不上服务器时保留已登录账号', kept && authAfter503.includes('saved-token'), authAfter503.slice(0, 120));
  check('非 401 失败不会切到本机模式', !(await evalJs(`document.getElementById('sideUserName').textContent === '本机'`)));

  // 401：才清掉本地登录态并回到本机模式
  meMode = '401';
  await send('Page.reload');
  const cleared = await waitFor(`localStorage.getItem('qb.auth') === null && document.getElementById('sideUserName') && document.getElementById('sideUserName').textContent === '本机'`);
  check('服务端返回 401 才清除登录并回本机模式', cleared, await evalJs(`(localStorage.getItem('qb.auth') || 'null') + '|' + (document.getElementById('sideUserName') || {}).textContent`));
  check('无 JS 运行时异常', errors.length === 0, errors.join(' | '));
} finally {
  try { if (ws) ws.close(); } catch (e) {}
  try { if (chrome) chrome.kill(); } catch (e) {}
  try { server.close(); } catch (e) {}
  if (profile) {
    const resolved = path.resolve(profile);
    const tmpRoot = path.resolve(os.tmpdir()) + path.sep;
    if (resolved.startsWith(tmpRoot)) {
      try { fs.rmSync(resolved, { recursive: true, force: true }); } catch (e) {}
    }
  }
}

const failed = checks.filter((c) => !c[1]);
console.log('RESULT ' + (failed.length ? 'FAIL ' : 'PASS ') + (checks.length - failed.length) + '/' + checks.length);
process.exit(failed.length ? 1 : 0);