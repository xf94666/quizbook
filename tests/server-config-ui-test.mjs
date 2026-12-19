// 服务器配置整页 + 登录页状态条 + 账号设置精简 + 账号详情入口回归。
// 跑法：node tests/server-config-ui-test.mjs
//
// 说明：纯浏览器同源环境下，跨 origin 的第二台服务器会被 CORS 拦住，
// 无法在本测试里真正登录到第二台；这里主要覆盖：配置页结构、添加/检测/选中/删除、
// 登录页只显示在线+延迟、账号设置只剩两行、改密/退出在账号详情。
// 跨服务器登录态/本地数据隔离的真实写入由 desktop-remote-test.mjs 通过
// `qb.v1@<encoded>`、`qb.auth@<encoded>`、`qb.sync.v1@<encoded>` 作用域键验证。
import { spawn } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const PORT = 8755;
const SECOND_PORT = 8756;
const APP = 'http://127.0.0.1:' + PORT + '/';
const SECOND = 'http://127.0.0.1:' + SECOND_PORT;
const CHROME = 'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe';
const outDir = path.dirname(fileURLToPath(import.meta.url));
const DATA = fs.mkdtempSync(path.join(os.tmpdir(), 'qb-server-cfg-'));
const SECOND_DATA = fs.mkdtempSync(path.join(os.tmpdir(), 'qb-server-cfg2-'));
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const checks = [];
function check(name, ok, extra = '') {
  checks.push([name, !!ok, extra]);
  console.log((ok ? 'PASS ' : 'FAIL ') + name + (extra ? ' :: ' + extra : ''));
}

function startServer(dataDir, port, tag) {
  const proc = spawn(process.execPath, [path.join(ROOT, 'server', 'server.js')], {
    env: { ...process.env, QUIZBOOK_DATA: dataDir, QUIZBOOK_PORT: String(port), QUIZBOOK_HOST: '127.0.0.1', QUIZBOOK_INVITE: 'TEST123', QUIZBOOK_NO_TLS: '1' },
    stdio: ['ignore', 'pipe', 'pipe'],
  });
  proc.stdout.on('data', () => {});
  proc.stderr.on('data', () => {});
  return proc;
}

const server = startServer(DATA, PORT, 'primary');
const second = startServer(SECOND_DATA, SECOND_PORT, 'second');

async function waitServer(port) {
  for (let i = 0; i < 80; i++) {
    try { if ((await fetch('http://127.0.0.1:' + port + '/api/v1/auth/status')).ok) return; } catch (e) {}
    await sleep(150);
  }
  throw new Error('server not ready on ' + port);
}

let chrome = null;
let profile = '';
let ws = null;
try {
  await waitServer(PORT);
  await waitServer(SECOND_PORT);

  profile = path.join(outDir, 'chrome-server-cfg-' + Date.now());
  chrome = spawn(CHROME, [
    '--headless=new', '--disable-gpu', '--no-first-run', '--no-default-browser-check',
    '--remote-debugging-port=9255', '--remote-allow-origins=*',
    '--user-data-dir=' + profile, '--window-size=1280,900', APP,
  ], { stdio: 'ignore' });
  let page = null;
  for (let i = 0; i < 80; i++) {
    try {
      const list = await (await fetch('http://127.0.0.1:9255/json/list')).json();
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
  const waitFor = async (expr, timeout = 10000) => {
    const start = Date.now();
    while (Date.now() - start < timeout) {
      try { if (await evalJs(expr)) return true; } catch (e) {}
      await sleep(200);
    }
    return false;
  };
  const click = async (sel) => evalJs(`(() => { const el = document.querySelector(${JSON.stringify(sel)}); if (!el) throw new Error('missing ${sel}'); el.click(); return true; })()`);
  const body = () => evalJs('document.body.innerText');
  await send('Page.enable');
  await send('Runtime.enable');
  await send('Emulation.setDeviceMetricsOverride', { width: 1280, height: 900, deviceScaleFactor: 1, mobile: false });
  await waitFor('!!document.querySelector("#view .top")');

  // 进入登录页：我的 → 账号设置 → 切换账号 → 添加或注册新账号
  await click('#tabs [data-tab="me"]');
  await sleep(300);
  await click('[data-act="open-account-settings"]');
  await sleep(300);
  await click('[data-act="open-account-switch"]');
  await waitFor('!!document.querySelector(".switch-top")');
  await click('[data-act="account-switch-add"]');
  await waitFor('!!document.getElementById("authName")');

  // 登录页：无服务器地址输入框，状态条只显示在线 + 延迟 / 离线
  const authInfo = await evalJs(`(() => ({
    noAddressInput: !document.getElementById('authServer'),
    statusBar: !!document.getElementById('authServerStatus'),
    refresh: !!document.querySelector('[data-act="auth-server-refresh"]'),
    switch: !!document.querySelector('[data-act="auth-server-switch"]'),
    text: document.body.innerText
  }))()`);
  check('登录页无服务器地址输入框', authInfo.noAddressInput);
  check('登录页带状态条/刷新/切换服务器入口', authInfo.statusBar && authInfo.refresh && authInfo.switch);
  check('登录页不展示版本/服务器时间/已运行时长', !/服务器版本|服务器时间|已运行/.test(authInfo.text));
  await sleep(700);
  const statusText = await evalJs(`(document.querySelector('#authServerStatus .auth-server-status-text') || {}).innerText || ''`);
  check('登录页状态条显示在线 + 延迟 或 离线', /在线 · \d+ ms|离线/.test(statusText), statusText);

  // 刷新按钮重新探测
  await click('[data-act="auth-server-refresh"]');
  await sleep(700);
  const statusAfterRefresh = await evalJs(`(document.querySelector('#authServerStatus .auth-server-status-text') || {}).innerText || ''`);
  check('刷新后状态条仍是在线 + 延迟 或 离线', /在线 · \d+ ms|离线/.test(statusAfterRefresh), statusAfterRefresh);

  // 进入服务器配置页
  await click('[data-act="auth-server-switch"]');
  check('进入服务器配置整页', await waitFor(`!!document.querySelector('#serverConfigPage[data-page="server-config"]')`));
  const cfgRoot = await evalJs(`!!document.querySelector('#serverConfigPage[data-page="server-config"]')`);
  check('配置页根容器带 data-page 与 id', cfgRoot);

  // 添加第二台服务器
  await evalJs(`(() => {
    document.getElementById('serverNameInput').value = '第二台';
    document.getElementById('serverUrlInput').value = ${JSON.stringify(SECOND)};
    document.querySelector('[data-act="server-add"]').click();
    return true;
  })()`);
  await waitFor(`document.querySelectorAll('.server-item[data-server-id]').length === 2`);
  const items = await evalJs(`Array.from(document.querySelectorAll('.server-item[data-server-id]')).map((x) => ({ id: x.getAttribute('data-server-id'), name: (x.querySelector('.server-name')||{}).innerText, url: (x.querySelector('.server-url')||{}).innerText, status: (x.querySelector('.server-status')||{}).innerText, cur: x.classList.contains('current') }))`);
  check('列表保存两台服务器', Array.isArray(items) && items.length === 2, JSON.stringify(items));
  const secondItem = items.find((x) => x.url.includes('127.0.0.1:' + SECOND_PORT));
  check('第二台条目名称/地址正确', !!secondItem && secondItem.name === '第二台', JSON.stringify(secondItem));

  // 手动检测第二台（同源环境下跨端口可能被 CORS 拦，状态 settled 即可）
  await evalJs(`(() => { const it = document.querySelector('.server-item[data-server-id="${secondItem.id}"]'); it.querySelector('[data-act="server-check"]').click(); return true; })()`);
  await sleep(900);
  const secondStatus = await evalJs(`(() => { const it = document.querySelector('.server-item[data-server-id="${secondItem.id}"]'); return (it.querySelector('.server-status')||{}).innerText || ''; })()`);
  check('第二台检测后状态为在线/离线/证书错误之一', /在线 · \d+ ms|离线|证书错误/.test(secondStatus), secondStatus);

  // 当前选中标记在主服务器上
  const currentItems = await evalJs(`Array.from(document.querySelectorAll('.server-item.current')).map((x) => (x.querySelector('.server-url')||{}).innerText)`);
  check('主服务器标记为当前', Array.isArray(currentItems) && currentItems.length === 1 && currentItems[0].includes('127.0.0.1:' + PORT), JSON.stringify(currentItems));

  // 选中第二台：写入 currentId，重载后从第二台作用域恢复
  await evalJs(`(() => { document.querySelector('.server-item[data-server-id="${secondItem.id}"] [data-act="server-select"]').click(); return true; })()`);
  await waitFor(`(() => { try { const s = JSON.parse(localStorage.getItem('qb.servers.v1') || 'null'); return s && s.currentId === ${JSON.stringify(secondItem.id)}; } catch (e) { return false; } })()`, 12000);
  const serversSaved = await evalJs(`(() => { const s = JSON.parse(localStorage.getItem('qb.servers.v1') || 'null'); return { currentId: s.currentId, count: (s.list || []).length }; })()`);
  check('选中第二台后 currentId 已更新', serversSaved.currentId === secondItem.id && serversSaved.count === 2, JSON.stringify(serversSaved));

  // 回到配置页删除第二台（不允许删空）；切换后页面会重载：未登录服务器停在登录页（auth-server-switch），否则进我的页（open-server-config）
  await waitFor(`!!document.querySelector('#authServerStatus') || !!document.querySelector('#tabs')`, 12000);
  await sleep(400);
  const landed = await evalJs(`(() => {
    if (document.getElementById('authServerStatus')) return 'auth';
    if (document.querySelector('#tabs')) return 'tabs';
    return '';
  })()`);
  check('切换并重载后回到可操作界面', landed === 'auth' || landed === 'tabs', landed + ' :: ' + (await body()).slice(0, 100));
  if (landed === 'auth') {
    await evalJs(`(() => { const b = document.querySelector('[data-act="auth-server-switch"]'); if (b) b.click(); return !!b; })()`);
  } else {
    await evalJs(`(() => { const t = document.querySelector('#tabs [data-tab="me"]'); if (t) t.click(); return !!t; })()`);
    await sleep(400);
    await evalJs(`(() => { const b = document.querySelector('[data-act="open-server-config"]'); if (b) b.click(); return !!b; })()`);
  }
  await waitFor(`!!document.querySelector('#serverConfigPage[data-page="server-config"]')`);
  await evalJs(`window.confirm = () => true; (() => { const it = document.querySelector('.server-item[data-server-id="${secondItem.id}"]'); it.querySelector('[data-act="server-delete"]').click(); return true; })()`);
  await waitFor(`document.querySelectorAll('.server-item[data-server-id]').length === 1`);
  const afterDelete = await evalJs(`(() => { const s = JSON.parse(localStorage.getItem('qb.servers.v1') || 'null'); return { count: (s.list || []).length, currentId: s.currentId }; })()`);
  check('删除第二台后只剩一台', afterDelete.count === 1, JSON.stringify(afterDelete));

  // 注册一个账号，校验账号设置只剩两行、改密/退出在详情页
  await click('#tabs [data-tab="me"]');
  await sleep(300);
  await click('[data-act="open-account-settings"]');
  await sleep(300);
  const settingsText = await body();
  check('账号设置只有用户名和切换账号两行',
    settingsText.includes('用户名') && settingsText.includes('切换账号') &&
    !settingsText.includes('修改密码') && !settingsText.includes('退出登录') && !settingsText.includes('登录或注册'),
    settingsText.slice(0, 240));

  await click('[data-act="open-account-switch"]');
  await waitFor('!!document.querySelector(".switch-top")');
  await click('[data-act="account-switch-add"]');
  await waitFor('!!document.getElementById("authName")');
  await evalJs(`(() => {
    document.querySelector('[data-act="auth-mode"][data-mode="register"]').click();
    const n = document.getElementById('authName'); n.value = 'cfgacc';
    const p = document.getElementById('authPassword'); p.value = 'Pass12345';
    const p2 = document.getElementById('authPassword2'); p2.value = 'Pass12345';
    const inv = document.getElementById('authInvite'); inv.value = 'TEST123';
    document.querySelector('[data-act="auth-submit"]').click();
    return true;
  })()`);
  check('注册后进入主界面', await waitFor(`!document.body.classList.contains('auth-mode') && !!document.querySelector('[data-tab="files"]')`));

  await click('#tabs [data-tab="me"]');
  await sleep(300);
  await click('[data-act="open-account-settings"]');
  await sleep(300);
  await click('[data-act="open-account-switch"]');
  await waitFor('!!document.querySelector(".account-row.current")');
  await evalJs(`(() => { const row = document.querySelector('.account-row.current[data-act="account-detail"]'); if (!row) throw new Error('detail row missing'); row.click(); return true; })()`);
  check('进入当前账号详情页', await waitFor(`/账号详情/.test(document.body.innerText) && !!document.querySelector('[data-act="account-detail-back"]')`));
  const detailText = await body();
  check('详情页有修改密码入口', detailText.includes('修改密码') && await evalJs(`!!document.querySelector('[data-act="open-change-password"]')`));
  check('详情页有退出登录入口', detailText.includes('退出登录') && await evalJs(`!!document.querySelector('[data-act="logout"]')`));

  // 存储键规则：主服务器沿用旧键 qb.auth；作用域键带 @<encoded> 前缀
  const authKeys = await evalJs(`Object.keys(localStorage).filter((k) => k.indexOf('qb.auth') === 0)`);
  check('主服务器登录态落在旧键 qb.auth', authKeys.includes('qb.auth') && !authKeys.some((k) => k.indexOf('qb.auth@') === 0), JSON.stringify(authKeys));

  check('页面无 JS 异常', errors.length === 0, errors.join(' | '));
} catch (e) {
  check('测试执行异常', false, String(e && e.stack || e));
} finally {
  try { if (ws) ws.close(); } catch (e) {}
  try { if (chrome) chrome.kill(); } catch (e) {}
  try { server.kill(); } catch (e) {}
  try { second.kill(); } catch (e) {}
  await sleep(400);
  for (let i = 0; i < 5; i++) {
    try { fs.rmSync(profile, { recursive: true, force: true }); break; } catch (e) { await sleep(250); }
  }
  try { fs.rmSync(DATA, { recursive: true, force: true }); } catch (e) {}
  try { fs.rmSync(SECOND_DATA, { recursive: true, force: true }); } catch (e) {}
}

const passed = checks.filter((c) => c[1]).length;
console.log('\n' + passed + '/' + checks.length + ' passed');
process.exit(passed === checks.length ? 0 : 1);
