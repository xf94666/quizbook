// 登录 + 同账号多设备的界面端到端：两个真实浏览器、同一个账号、两台设备。
// 跑法：node tests/sync-ui-test.mjs
import { spawn } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const PORT = 8736;
const APP = 'http://127.0.0.1:' + PORT + '/';
function findChrome() {
  const candidates = [];
  for (const key of ['CHROME_PATH', 'CHROME']) {
    const v = process.env[key];
    if (v && v.trim()) candidates.push(v.trim());
  }
  const localAppData = process.env.LOCALAPPDATA;
  candidates.push(
    'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe',
    'C:\\Program Files (x86)\\Google\\Chrome\\Application\\chrome.exe',
    localAppData ? path.join(localAppData, 'Google', 'Chrome', 'Application', 'chrome.exe') : '',
  );
  for (const c of candidates) {
    if (c && fs.existsSync(c)) return c;
  }
  for (const dir of (process.env.PATH || '').split(path.delimiter).filter(Boolean)) {
    const p = path.join(dir, 'chrome.exe');
    if (fs.existsSync(p)) return p;
  }
  throw new Error('找不到 Chrome：请设置 CHROME_PATH 环境变量指向 chrome.exe，或在常见安装路径/PATH 中安装 Chrome。');
}

const CHROME = findChrome();
const outDir = path.dirname(fileURLToPath(import.meta.url));
const DATA = fs.mkdtempSync(path.join(os.tmpdir(), 'qb-sync-ui-'));
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const checks = [];
function check(name, ok, extra = '') {
  checks.push([name, !!ok, extra]);
  console.log((ok ? 'PASS ' : 'FAIL ') + name + (extra ? ' :: ' + extra : ''));
}

const server = spawn(process.execPath, [path.join(ROOT, 'server', 'server.js')], {
  env: { ...process.env, QUIZBOOK_DATA: DATA, QUIZBOOK_PORT: String(PORT), QUIZBOOK_INVITE: 'TEST123', QUIZBOOK_NO_TLS: '1' },
  stdio: ['ignore', 'pipe', 'pipe'],
});
let serverLog = '';
server.stdout.on('data', (d) => { serverLog += d.toString(); });
server.stderr.on('data', (d) => { serverLog += d.toString(); });

async function waitServer() {
  for (let i = 0; i < 80; i++) {
    try { if ((await fetch(APP + 'api/v1/auth/status')).ok) return; } catch (e) {}
    await sleep(150);
  }
  throw new Error('server not ready: ' + serverLog);
}

const chromes = [];
const profiles = [];
async function openPage(tag, cdpPort, width, height) {
  const profile = path.join(outDir, 'chrome-sync-' + tag + '-' + Date.now());
  profiles.push(profile);
  profiles.push(profile);
  const proc = spawn(CHROME, [
    '--headless=new', '--disable-gpu', '--no-first-run', '--no-default-browser-check',
    '--remote-debugging-port=' + cdpPort, '--remote-allow-origins=*',
    '--user-data-dir=' + profile, '--window-size=' + width + ',' + height, APP,
  ], { stdio: 'ignore' });
  chromes.push(proc);
  let page = null;
  for (let i = 0; i < 80; i++) {
    try {
      const list = await (await fetch('http://127.0.0.1:' + cdpPort + '/json/list')).json();
      page = list.find((x) => x.type === 'page' && x.webSocketDebuggerUrl);
      if (page) break;
    } catch (e) {}
    await sleep(200);
  }
  if (!page) throw new Error('Chrome CDP page not found: ' + tag);
  const ws = new WebSocket(page.webSocketDebuggerUrl);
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
    if (msg.error) p.reject(new Error(msg.error.message));
    else p.resolve(msg.result);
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
  await send('Page.enable');
  await send('Runtime.enable');
  await send('Emulation.setDeviceMetricsOverride', { width, height, deviceScaleFactor: 1, mobile: width < 600 });
  for (let i = 0; i < 50; i++) {
    const ready = await evalJs('!!(document.querySelector(".auth-wrap") || document.querySelector("#view .top"))').catch(() => false);
    if (ready) break;
    await sleep(200);
  }
  await sleep(400);
  return {
    tag, evalJs, errors,
    setSize: (w, h) => send('Emulation.setDeviceMetricsOverride', { width: w, height: h, deviceScaleFactor: 1, mobile: w < 600 }),
    reload: () => send('Page.reload'),
    body: () => evalJs('document.body.innerText'),
    click: (sel) => evalJs(`(() => { const el = document.querySelector(${JSON.stringify(sel)}); if (!el) return false; el.click(); return true; })()`),
    shot: async (name) => {
      const r = await send('Page.captureScreenshot', { format: 'png' });
      fs.writeFileSync(path.join(outDir, name), Buffer.from(r.data, 'base64'));
    },
    token: () => evalJs(`(() => { try { return JSON.parse(localStorage.getItem('qb.auth') || 'null').token || ''; } catch (e) { return ''; } })()`),
  };
}

async function waitFor(p, expr, timeout = 8000) {
  const start = Date.now();
  while (Date.now() - start < timeout) {
    try { if (await p.evalJs(expr)) return true; } catch (e) {}
    await sleep(200);
  }
  return false;
}

async function api(pathname, opt = {}) {
  const headers = {};
  if (opt.token) headers.Authorization = 'Bearer ' + opt.token;
  const r = await fetch(APP.replace(/\/$/, '') + pathname, { headers });
  return { status: r.status, json: await r.json().catch(() => null) };
}

let A = null;
let B = null;
try {
  await waitServer();

  // 设备 A：第一次打开默认本机模式，账号是「我的」里的可选入口
  A = await openPage('a', 9241, 1280, 900);
  check('首次打开不强制注册', (await A.evalJs('!!document.querySelector(".auth-wrap")')) === false);
  await A.click('[data-tab="me"]');
  await sleep(600);
  let text = await A.body();
  check('「我的」头像进入账号设置', text.includes('本机账号') && await A.evalJs(`!!document.querySelector('.me-card[data-act="open-account-settings"]')`), text.slice(0, 300));
  check('「我的」主页面保留局域网同步', await A.evalJs(`(() => { const g = document.querySelectorAll('#view .settings-group')[0]; return !!g && g.innerText.includes('局域网同步') && !document.getElementById('view').innerText.includes('局域网名称'); })()`), '');
  await A.click('[data-act="open-account-settings"]');
  await sleep(300);
  text = await A.body();
  check('账号设置页只有用户名和切换账号', text.includes('账号设置') && text.includes('用户名') && text.includes('切换账号') && !text.includes('登录或注册'), text.slice(0, 300));
  await A.click('[data-act="open-account-switch"]');
  await sleep(300);
  await A.click('[data-act="account-switch-add"]');
  await sleep(700);
  text = await A.body();
  check('点入口后是登录页', text.includes('登录') && text.includes('密码') && await A.evalJs(`!!document.querySelector('[data-act="auth-back"]')`), text.slice(0, 160));
  check('登录页只留返回和表单', !text.includes('服务器只记最新指纹') && !text.includes('先不登录') && (await A.evalJs(`!document.querySelector('.auth-brand')`)), text.slice(0, 260));
  await A.shot('sync-login.png');

  // 模拟升级前留在本机模式的一条旧记录
  await A.evalJs(`localStorage.setItem('qb.local.v1', JSON.stringify({
    records: [{ id: 'legacy_1', title: '旧记录', content: '这是登录前保存的本机记录。', category: '', createdAt: '2026-12-14T10:00:00.000Z', updatedAt: '2026-12-14T10:00:00.000Z' }],
    filesCache: [], trashCache: [], categories: []
  }))`);

  await A.evalJs(`(() => {
    document.querySelector('[data-act="auth-mode"][data-mode="register"]').click();
    const n = document.getElementById('authName'); n.value = 'jia'; n.dispatchEvent(new Event('input', { bubbles: true }));
    const p = document.getElementById('authPassword'); p.value = 'jia12345'; p.dispatchEvent(new Event('input', { bubbles: true }));
    const p2 = document.getElementById('authPassword2'); p2.value = 'jia12345'; p2.dispatchEvent(new Event('input', { bubbles: true }));
    const inv = document.getElementById('authInvite'); inv.value = 'TEST123'; inv.dispatchEvent(new Event('input', { bubbles: true }));
    document.querySelector('[data-act="auth-submit"]').click();
    return true;
  })()`);
  check('创建账号后进入资料页', await waitFor(A, `!document.body.classList.contains('auth-mode') && !!document.querySelector('[data-tab="files"]')`));
  await sleep(1800);

  await A.click('[data-tab="me"]');
  await sleep(700);
  text = await A.body();
  check('“我的”显示账号与同步状态', text.includes('jia') && text.includes('同步状态') && text.includes('本机名称'), text.slice(0, 400));
  check('第一台设备显示已同步', text.includes('已同步'), text.slice(0, 400));
  await A.shot('sync-me-a.png');

  // 登录后把未登录时的数据并进账号
  check('提示可以把本机旧数据并入账号', text.includes('并入本机数据'), text.slice(0, 500));
  await A.click('[data-act="sync-import-local"]');
  await sleep(400);
  await A.click('[data-act="sync-import-confirm"]');
  await sleep(1400);
  const imported = await A.evalJs(`(() => { const d = JSON.parse(localStorage.getItem('qb.v1') || '{}'); return (d.records || []).some((r) => r.id === 'legacy_1'); })()`);
  check('本机旧记录已复制到账号', imported === true, String(imported));
  text = await A.body();
  check('并入后入口不再重复出现', !text.includes('并入本机数据'), text.slice(0, 300));

  // 设备 A 写一条记录，保存后自动记录指针
  await A.click('[data-tab="records"]');
  await sleep(400);
  await A.click('[data-act="new-record"]');
  await sleep(500);
  await A.evalJs(`(() => {
    document.getElementById('recordTitle').value = '第一台设备的记录';
    document.getElementById('recordText').value = '这条记录只在甲的第一台设备上。';
    document.getElementById('recordText').dispatchEvent(new Event('input', { bubbles: true }));
    return true;
  })()`);
  await A.click('[data-act="save-record"]');
  await sleep(3800);

  const tokenA = await A.token();
  let state = await api('/api/v1/sync/state', { token: tokenA });
  check('保存后服务器指针继续前进', state.json && state.json.seq >= 2, JSON.stringify(state.json));
  check('最新设备是 Chrome · Windows', state.json && state.json.latest && state.json.latest.deviceName === 'Chrome · Windows', JSON.stringify(state.json && state.json.latest));

  // 刷新后登录态还在，不需要重新输 PIN
  await A.reload();
  await sleep(2200);
  await A.click('[data-tab="me"]');
  await sleep(500);
  text = await A.body();
  check('刷新后仍保持登录', !text.includes('创建第一个账号') && text.includes('同步状态') && text.includes('jia'), text.slice(0, 300));

  // 设备 B：默认本机模式，从「我的」头像进账号设置登录同一账号；先验证能退回本机
  B = await openPage('b', 9242, 1280, 900);
  await B.click('[data-tab="me"]');
  await sleep(500);
  await B.click('[data-act="open-account-settings"]');
  await sleep(300);
  await B.click('[data-act="open-account-switch"]');
  await sleep(300);
  await B.click('[data-act="account-switch-add"]');
  await sleep(700);
  text = await B.body();
  check('第二台设备从入口打开登录页', text.includes('登录') && text.includes('密码'), text.slice(0, 160));
  await B.click('[data-act="auth-back"]');
  await sleep(700);
  text = await B.body();
  check('登录页可以退回切换账号页', text.includes('切换账号') && (await B.evalJs('!!document.querySelector(".auth-wrap")')) === false, text.slice(0, 200));
  await B.click('[data-act="open-account-switch"]');
  await sleep(300);
  await B.click('[data-act="account-switch-add"]');
  await sleep(700);
  await B.evalJs(`(() => {
    const n = document.getElementById('authName'); n.value = 'jia'; n.dispatchEvent(new Event('input', { bubbles: true }));
    const p = document.getElementById('authPassword'); p.value = 'jia12345'; p.dispatchEvent(new Event('input', { bubbles: true }));
    document.querySelector('[data-act="auth-submit"]').click();
    return true;
  })()`);
  check('同一账号可在第二台设备登录', await waitFor(B, `!document.body.classList.contains('auth-mode')`));
  await sleep(1800);
  await B.click('[data-tab="me"]');
  await sleep(700);
  text = await B.body();
  check('第二台设备提示两端不同/第一次登录', text.includes('两端不同') || text.includes('这台设备第一次登录') || text.includes('服务器最新'), text.slice(0, 500));

  // 给 B 改名，方便 A 看到“是哪台设备”
  await B.click('[data-act="sync-rename-device"]');
  await sleep(400);
  await B.evalJs(`(() => { const i = document.getElementById('deviceNameInput'); i.value = '测试平板'; return true; })()`);
  await B.click('[data-act="sync-rename-save"]');
  await sleep(1000);
  text = await B.body();
  check('设备名改成测试平板', text.includes('测试平板'), text.slice(0, 300));

  // B 打开同步面板，选择“以本机为准”
  await B.click('[data-act="open-sync"]');
  await sleep(500);
  text = await B.body();
  check('同步面板显示设备列表', text.includes('同步状态') && text.includes('测试平板'), text.slice(0, 600));
  await B.click('[data-act="sync-mark-latest"]');
  await sleep(400);
  await B.click('[data-act="sync-mark-confirm"]');
  await sleep(1600);
  const tokenB = await B.token();
  state = await api('/api/v1/sync/state', { token: tokenB });
  check('以本机为准后最新设备变成测试平板', state.json && state.json.latest && state.json.latest.deviceName === '测试平板', JSON.stringify(state.json && state.json.latest));

  // A 检查，应看到服务器较新，并提示是测试平板
  await A.click('[data-tab="me"]');
  await sleep(500);
  await A.click('[data-act="open-sync"]');
  await sleep(400);
  await A.click('[data-act="sync-check"]');
  await sleep(1400);
  text = await A.body();
  check('A 看到服务器较新且显示测试平板', text.includes('服务器较新') && text.includes('测试平板'), text.slice(0, 700));
  await A.shot('sync-a-behind.png');
  await B.click('[data-act="open-sync"]');
  await sleep(500);
  await B.shot('sync-b-devices.png');

  // 手机宽度再看一眼“我的”和同步面板
  await A.click('[data-act="close-modal"]');
  await A.setSize(390, 844);
  await sleep(700);
  await A.click('[data-tab="me"]');
  await sleep(400);
  await A.shot('sync-mobile-me.png');
  await A.click('[data-act="open-sync"]');
  await sleep(500);
  await A.shot('sync-mobile-panel.png');
  const overflow = await A.evalJs('document.documentElement.scrollWidth - window.innerWidth');
  check('390px 同步面板无横向溢出', overflow <= 1, String(overflow));

  check('两台设备页面都没有 JS 异常', A.errors.length === 0 && B.errors.length === 0, (A.errors.concat(B.errors)).join(' | '));
} catch (e) {
  check('测试过程未抛异常', false, e && e.stack || String(e));
} finally {
  try { server.kill(); } catch (e) {}
  chromes.forEach((c) => { try { c.kill(); } catch (e) {} });
  profiles.forEach((p) => { try { fs.rmSync(p, { recursive: true, force: true }); } catch (e) {} });
  profiles.forEach((p) => { try { fs.rmSync(p, { recursive: true, force: true }); } catch (e) {} });
  const bad = checks.filter((x) => !x[1]);
  console.log('\n' + (checks.length - bad.length) + '/' + checks.length + ' passed');
  process.exit(bad.length ? 1 : 0);
}
