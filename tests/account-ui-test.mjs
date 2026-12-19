// 初始密码管理员首次登录强制改密 + 「我的」里自己改账号/改密码的界面回归。
// 跑法：node tests/account-ui-test.mjs
import { spawn, spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const PORT = 8750;
const APP = 'http://127.0.0.1:' + PORT + '/';
const CHROME = 'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe';
const outDir = path.dirname(fileURLToPath(import.meta.url));
const DATA = fs.mkdtempSync(path.join(os.tmpdir(), 'qb-pass-ui-'));
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const checks = [];
function check(name, ok, extra = '') {
  checks.push([name, !!ok, extra]);
  console.log((ok ? 'PASS ' : 'FAIL ') + name + (extra ? ' :: ' + extra : ''));
}

function cli(args) {
  return spawnSync(process.execPath, [path.join(ROOT, 'tools', 'admin.mjs')].concat(args, ['--data', DATA]), { encoding: 'utf8' });
}

const server = spawn(process.execPath, [path.join(ROOT, 'server', 'server.js')], {
  env: { ...process.env, QUIZBOOK_DATA: DATA, QUIZBOOK_PORT: String(PORT), QUIZBOOK_HOST: '127.0.0.1', QUIZBOOK_INVITE: 'TEST123', QUIZBOOK_NO_TLS: '1' },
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

let chrome = null;
let profile = '';
let ws = null;
try {
  await waitServer();
  const made = cli(['create-admin', 'admin', '12345678']);
  check('CLI 创建 admin', made.status === 0, (made.stdout || made.stderr).slice(0, 120));

  const reg = await (await fetch(APP.replace(/\/$/, '') + '/api/v1/auth/login', {
    method: 'POST', headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ name: 'admin', password: '12345678' }),
  })).json();
  check('初始密码能登录且要求改密', reg.ok && reg.user.mustChangePassword === true && !!reg.token, JSON.stringify(reg.user));

  profile = path.join(outDir, 'chrome-pass-' + Date.now());
  chrome = spawn(CHROME, [
    '--headless=new', '--disable-gpu', '--no-first-run', '--no-default-browser-check',
    '--remote-debugging-port=9253', '--remote-allow-origins=*',
    '--user-data-dir=' + profile, '--window-size=1280,900', APP,
  ], { stdio: 'ignore' });
  let page = null;
  for (let i = 0; i < 80; i++) {
    try {
      const list = await (await fetch('http://127.0.0.1:9253/json/list')).json();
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
  await waitFor('!!document.querySelector("#view .top")');

  // 模拟已保存登录态后重开：boot 会停在强制改密页
  await evalJs(`localStorage.setItem('qb.auth', ${JSON.stringify(JSON.stringify({ token: reg.token, user: reg.user }))})`);
  await send('Page.reload');
  check('重开后显示强制改密页', await waitFor(`!!document.querySelector('[data-act="force-pw-submit"]') && /修改初始密码/.test(document.body.innerText)`));
  check('强制改密页隐藏底部标签', await evalJs(`document.getElementById('tabs').classList.contains('hidden')`));
  await send('Page.captureScreenshot', { format: 'png' }).then((r) => fs.writeFileSync(path.join(outDir, 'force-password.png'), Buffer.from(r.data, 'base64')));

  // 弱密码被前端拦住
  await evalJs(`document.getElementById('forcePwOld').value='12345678'; document.getElementById('forcePwNew').value='123'; document.getElementById('forcePwNew2').value='123'; document.querySelector('[data-act="force-pw-submit"]').click()`);
  await sleep(300);
  check('弱新密码被拦下', await evalJs(`/8–64/.test(document.getElementById('toast').innerText)`));

  await evalJs(`document.getElementById('forcePwOld').value='12345678'; document.getElementById('forcePwNew').value='Admin12345'; document.getElementById('forcePwNew2').value='Admin12345'; document.querySelector('[data-act="force-pw-submit"]').click()`);
  check('改密后进入主界面', await waitFor(`document.body.classList.contains('auth-mode') === false && document.getElementById('tabs').classList.contains('hidden') === false && !!document.querySelector('#view .top')`));
  await sleep(600);
  const me = await (await fetch(APP.replace(/\/$/, '') + '/api/v1/auth/me', { headers: { Authorization: 'Bearer ' + reg.token } })).json();
  check('服务器端已清掉强制改密标记', me.ok && me.user.mustChangePassword === false, JSON.stringify(me.user));

  // 「我的」头像进入账号设置；账号设置只保留用户名 + 切换账号，改密/退出在账号详情里
  await evalJs(`document.querySelector('#tabs [data-tab="me"]').click()`);
  await sleep(400);
  check('「我的」点头像可进账号设置', await evalJs(`!!document.querySelector('.me-card[data-act="open-account-settings"]')`));
  await evalJs(`document.querySelector('[data-act="open-account-settings"]').click()`);
  await sleep(300);
  let text = await evalJs('document.getElementById("view").innerText');
  check('账号设置页只有用户名和切换账号，无改密/退出/登录注册入口',
    text.includes('账号设置') && text.includes('用户名') && text.includes('切换账号') &&
    !text.includes('修改密码') && !text.includes('退出登录') && !text.includes('登录或注册'),
    text.slice(0, 320));

  // 切换账号 → 当前账号详情 → 修改密码
  await evalJs(`document.querySelector('[data-act="open-account-switch"]').click()`);
  await waitFor('!!document.querySelector(".switch-top")');
  await evalJs(`(() => { const row = document.querySelector('.account-row.current[data-act="account-detail"]'); if (!row) throw new Error('account detail row missing'); row.click(); return true; })()`);
  check('进入当前账号详情页', await waitFor(`!!document.querySelector('[data-act="account-detail-back"]') && /账号详情/.test(document.body.innerText)`));
  await evalJs(`document.querySelector('[data-act="open-change-password"]').click()`);
  check('打开修改密码弹窗', await waitFor(`!!document.querySelector('#changePwOld')`));
  await evalJs(`document.getElementById('changePwOld').value='Admin12345'; document.getElementById('changePwNew').value='Admin67890'; document.getElementById('changePwNew2').value='Admin67890'; document.querySelector('[data-act="change-pw-submit"]').click()`);
  check('修改密码成功提示', await waitFor(`/密码已修改/.test(document.getElementById('toast').innerText)`));
  const relogin = await (await fetch(APP.replace(/\/$/, '') + '/api/v1/auth/login', {
    method: 'POST', headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ name: 'admin', password: 'Admin67890' }),
  })).json();
  check('新密码能登录', relogin.ok === true, JSON.stringify(relogin).slice(0, 100));

  // 返回：详情 → 切换账号 → 账号设置，再改账号名
  await evalJs(`document.querySelector('[data-act="account-detail-back"]').click()`);
  await waitFor('!!document.querySelector(".switch-top")');
  await evalJs(`document.querySelector('[data-act="account-switch-back"]').click()`);
  await waitFor(`/账号设置/.test(document.getElementById('view').innerText)`);
  await evalJs(`document.querySelector('[data-act="open-change-name"]').click()`);
  check('打开修改账号弹窗', await waitFor(`!!document.querySelector('#changeNameInput')`));
  await evalJs(`document.getElementById('changeNameInput').value='adminboss'; document.getElementById('changeNamePassword').value='Admin67890'; document.querySelector('[data-act="change-name-submit"]').click()`);
  check('修改账号成功提示', await waitFor(`/账号已改为/.test(document.getElementById('toast').innerText)`));
  await sleep(500);
  check('侧栏和账号设置页都显示新账号', await evalJs(`document.getElementById('sideUserName').textContent === 'adminboss' && document.getElementById('view').innerText.includes('adminboss')`));
  await send('Page.captureScreenshot', { format: 'png' }).then((r) => fs.writeFileSync(path.join(outDir, 'account-settings.png'), Buffer.from(r.data, 'base64')));

  await evalJs(`document.querySelector('[data-act="account-settings-back"]').click()`);
  await sleep(250);
  await evalJs(`document.querySelector('[data-act="open-lan"]').click()`);
  await sleep(500);
  const lanText = await evalJs(`document.getElementById('modalBody').innerText`);
  check('局域网页直接显示当前账号名，不再有单独名称设置', lanText.includes('adminboss') && !lanText.includes('对外名称') && !lanText.includes('局域网名称'), lanText.slice(0, 160));
  await evalJs(`document.querySelector('[data-act="lan-back-home"]').click()`);

  check('页面无 JS 异常', errors.length === 0, errors.join(' | '));
} catch (e) {
  check('测试过程未抛异常', false, e && e.stack || String(e));
} finally {
  try { ws && ws.close(); } catch (e) {}
  try { server.kill(); } catch (e) {}
  try { chrome && chrome.kill(); } catch (e) {}
  await sleep(800);
  try { profile && fs.rmSync(profile, { recursive: true, force: true }); } catch (e) {}
  try { fs.rmSync(DATA, { recursive: true, force: true }); } catch (e) {}
  const bad = checks.filter((x) => !x[1]);
  console.log('\n' + (checks.length - bad.length) + '/' + checks.length + ' passed');
  process.exit(bad.length ? 1 : 0);
}