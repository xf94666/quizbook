// Windows 桌面版远程服务器 + 固定自签证书 + 登录页界面测试
// 跑法：node tests/desktop-remote-test.mjs
import { spawn, spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import https from 'node:https';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const LOCAL_PORT = 8751;
const REMOTE_PORT = 8752;
const NOCERT_LOCAL_PORT = 8753;
const CDP_PORT = 9330;
const LOCAL = 'http://127.0.0.1:' + LOCAL_PORT + '/';
const REMOTE = 'https://127.0.0.1:' + REMOTE_PORT;
const CHROME = 'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe';
const outDir = path.dirname(fileURLToPath(import.meta.url));
const TMP = fs.mkdtempSync(path.join(os.tmpdir(), 'qb-desktop-remote-'));
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const checks = [];
function check(name, ok, extra = '') {
  checks.push([name, !!ok, extra]);
  console.log((ok ? 'PASS ' : 'FAIL ') + name + (extra ? ' :: ' + extra : ''));
}

// 在临时目录生成一份测试自签证书，不碰仓库里的真实证书
const certRoot = path.join(TMP, 'certroot');
fs.mkdirSync(path.join(certRoot, 'tools'), { recursive: true });
fs.mkdirSync(path.join(certRoot, 'android'), { recursive: true });
fs.copyFileSync(path.join(ROOT, 'tools', 'make-cert.ps1'), path.join(certRoot, 'tools', 'make-cert.ps1'));
const made = spawnSync('pwsh', ['-NoProfile', '-File', path.join(certRoot, 'tools', 'make-cert.ps1'), '-Ip', '127.0.0.1'], { encoding: 'utf8' });
if (made.status !== 0) {
  console.error(made.stdout, made.stderr);
  process.exit(1);
}
const certPem = path.join(certRoot, 'server', 'certs', 'server-cert.pem');
const keyPem = path.join(certRoot, 'server', 'certs', 'server-key.pem');
const cer = path.join(certRoot, 'android', 'server-cert.cer');

const procs = [];
let chromeProc = null;
let profile = '';
let serverLogs = '';

function startServer(env, tag) {
  const proc = spawn(process.execPath, [path.join(ROOT, 'server', 'server.js')], {
    env: { ...process.env, ...env },
    stdio: ['ignore', 'pipe', 'pipe'],
  });
  proc.stdout.on('data', (d) => { serverLogs += '[' + tag + '] ' + d.toString(); });
  proc.stderr.on('data', (d) => { serverLogs += '[' + tag + '] ' + d.toString(); });
  procs.push(proc);
  return proc;
}

const remoteData = path.join(TMP, 'remote-data');
const localData = path.join(TMP, 'local-data');
const noCertData = path.join(TMP, 'nocert-data');
startServer({
  QUIZBOOK_DATA: remoteData,
  QUIZBOOK_PORT: String(REMOTE_PORT),
  QUIZBOOK_HOST: '127.0.0.1',
  QUIZBOOK_INVITE: 'TEST123',
  QUIZBOOK_TLS_CERT: certPem,
  QUIZBOOK_TLS_KEY: keyPem,
  QUIZBOOK_NO_TLS: '',
  QUIZBOOK_DESKTOP: '',
  QUIZBOOK_DESKTOP_CERT: '',
}, 'remote');
startServer({
  QUIZBOOK_DATA: localData,
  QUIZBOOK_PORT: String(LOCAL_PORT),
  QUIZBOOK_HOST: '127.0.0.1',
  QUIZBOOK_INVITE: 'AUTO',
  QUIZBOOK_NO_TLS: '1',
  QUIZBOOK_DESKTOP: '1',
  QUIZBOOK_DESKTOP_CERT: cer,
}, 'local');
startServer({
  QUIZBOOK_DATA: noCertData,
  QUIZBOOK_PORT: String(NOCERT_LOCAL_PORT),
  QUIZBOOK_HOST: '127.0.0.1',
  QUIZBOOK_INVITE: 'AUTO',
  QUIZBOOK_NO_TLS: '1',
  QUIZBOOK_DESKTOP: '1',
  QUIZBOOK_DESKTOP_CERT: path.join(TMP, 'missing-cert.cer'),
}, 'nocert');

async function req(port, pathname, opt = {}) {
  const headers = {};
  if (opt.token) headers.Authorization = 'Bearer ' + opt.token;
  if (opt.body !== undefined) headers['Content-Type'] = 'application/json';
  const r = await fetch('http://127.0.0.1:' + port + pathname, {
    method: opt.method || (opt.body !== undefined ? 'POST' : 'GET'),
    headers,
    body: opt.body !== undefined ? JSON.stringify(opt.body) : undefined,
  });
  const text = await r.text();
  let json = null;
  try { json = JSON.parse(text); } catch (e) {}
  return { status: r.status, text, json };
}

function httpsReq(port, pathname, opt = {}) {
  return new Promise((resolve, reject) => {
    const req = https.request({
      host: '127.0.0.1',
      port,
      path: pathname,
      method: opt.method || 'GET',
      headers: opt.token ? { Authorization: 'Bearer ' + opt.token } : {},
      rejectUnauthorized: false,
      timeout: 4000,
    }, (res) => {
      const chunks = [];
      res.on('data', (c) => chunks.push(c));
      res.on('end', () => resolve({ status: res.statusCode, text: Buffer.concat(chunks).toString('utf8') }));
    });
    req.on('error', reject);
    req.on('timeout', () => req.destroy(new Error('timeout')));
    req.end();
  });
}

async function waitServer(port, httpsMode) {
  for (let i = 0; i < 100; i++) {
    try {
      if (httpsMode) {
        await httpsReq(port, '/api/v1/auth/status');
        return;
      }
      if ((await fetch('http://127.0.0.1:' + port + '/api/v1/auth/status')).ok) return;
    } catch (e) {}
    await sleep(150);
  }
  throw new Error('server not ready on ' + port + '\n' + serverLogs);
}

async function openChrome(url) {
  profile = path.join(outDir, 'chrome-desktop-remote-' + Date.now());
  chromeProc = spawn(CHROME, [
    '--headless=new', '--disable-gpu', '--no-first-run', '--no-default-browser-check',
    '--remote-debugging-port=' + CDP_PORT, '--remote-allow-origins=*',
    '--user-data-dir=' + profile, '--window-size=1180,820', url,
  ], { stdio: 'ignore' });
  let page = null;
  for (let i = 0; i < 80; i++) {
    try {
      const list = await (await fetch('http://127.0.0.1:' + CDP_PORT + '/json/list')).json();
      page = list.find((x) => x.type === 'page' && x.webSocketDebuggerUrl);
      if (page) break;
    } catch (e) {}
    await sleep(200);
  }
  if (!page) throw new Error('Chrome CDP page not found');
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
  await send('Emulation.setDeviceMetricsOverride', { width: 1180, height: 820, deviceScaleFactor: 1, mobile: false });
  for (let i = 0; i < 60; i++) {
    if (await evalJs('!!document.querySelector("#view .top")').catch(() => false)) break;
    await sleep(200);
  }
  await sleep(300);
  return {
    evalJs, errors,
    click: (sel) => evalJs(`(() => { const el = document.querySelector(${JSON.stringify(sel)}); if (!el) return false; el.click(); return true; })()`),
    waitFor: async (expr, timeout = 10000) => {
      const start = Date.now();
      while (Date.now() - start < timeout) {
        try { if (await evalJs(expr)) return true; } catch (e) {}
        await sleep(200);
      }
      return false;
    },
    shot: async (name) => {
      const r = await send('Page.captureScreenshot', { format: 'png' });
      fs.writeFileSync(path.join(outDir, name), Buffer.from(r.data, 'base64'));
    },
  };
}

let page = null;
try {
  await waitServer(LOCAL_PORT, false);
  await waitServer(REMOTE_PORT, true);
  await waitServer(NOCERT_LOCAL_PORT, false);

  const cfgJs = await req(LOCAL_PORT, '/desktop-config.js');
  check('桌面模式注入配置脚本', cfgJs.status === 200 && cfgJs.text.includes('"desktop":true') && cfgJs.text.includes('"hasCert":true'), cfgJs.text);
  const cfg = await req(LOCAL_PORT, '/api/v1/desktop/config');
  check('桌面配置接口返回初始状态', cfg.status === 200 && cfg.json && cfg.json.ok && cfg.json.desktop && cfg.json.server === '' && cfg.json.hasCert, cfg.text);

  const badProto = await req(LOCAL_PORT, '/api/v1/desktop/server', { body: { server: 'ftp://example.com' } });
  check('拒绝非 http/https 服务器地址', badProto.status === 400 && badProto.json && !badProto.json.ok, badProto.text);
  const self = await req(LOCAL_PORT, '/api/v1/desktop/server', { body: { server: 'http://127.0.0.1:' + LOCAL_PORT } });
  check('拒绝填本机服务地址', self.status === 400 && self.json && self.json.error.includes('本机'), self.text);

  const saved = await req(LOCAL_PORT, '/api/v1/desktop/server', { body: { server: REMOTE + '/' } });
  check('保存远端服务器地址并规范化', saved.status === 200 && saved.json && saved.json.server === REMOTE, saved.text);
  check('地址保存到本地数据目录', fs.existsSync(path.join(localData, 'desktop-server.json')) &&
    JSON.parse(fs.readFileSync(path.join(localData, 'desktop-server.json'), 'utf8')).server === REMOTE, '');
  const cfgAfter = await req(LOCAL_PORT, '/desktop-config.js');
  check('配置脚本动态带上远端地址', cfgAfter.text.includes(REMOTE.replace(/\//g, '\\/')) || cfgAfter.text.includes(REMOTE), cfgAfter.text);

  const reg = await req(LOCAL_PORT, '/api/v1/auth/register', {
    body: { name: 'proxied', password: 'proxied123', invite: 'TEST123' },
  });
  check('通过本机转发注册远端账号（固定自签证书）', reg.status === 200 && reg.json && reg.json.ok && reg.json.token && reg.json.user && reg.json.user.name === 'proxied', reg.text.slice(0, 240));
  let direct = null;
  if (reg.json && reg.json.token) {
    const r = await httpsReq(REMOTE_PORT, '/api/v1/auth/me', { token: reg.json.token });
    direct = { status: r.status, json: JSON.parse(r.text || '{}') };
  }
  check('账号确实落在远端服务器上', direct && direct.status === 200 && direct.json.user && direct.json.user.name === 'proxied', JSON.stringify(direct));
  const me = await req(LOCAL_PORT, '/api/v1/auth/me', { token: reg.json && reg.json.token });
  check('转发查询 /auth/me 正常', me.status === 200 && me.json && me.json.user && me.json.user.name === 'proxied', me.text.slice(0, 200));

  // 没有内置证书时不能信任远端自签证书
  await req(NOCERT_LOCAL_PORT, '/api/v1/desktop/server', { body: { server: REMOTE } });
  const noCert = await req(NOCERT_LOCAL_PORT, '/api/v1/auth/status');
  check('未内置证书时拒绝自签证书连接', noCert.status === 502 && noCert.json && /证书/.test(noCert.json.error || ''), noCert.text);

  // 回到本机服务，再测桌面界面
  const reset = await req(LOCAL_PORT, '/api/v1/desktop/server', { body: { server: '' } });
  check('留空可恢复本机服务', reset.status === 200 && reset.json && reset.json.server === '', reset.text);

  page = await openChrome(LOCAL);
  await page.click('[data-tab="me"]');
  await sleep(500);
  await page.click('[data-act="open-account-settings"]');
  await sleep(300);
  await page.click('[data-act="open-auth"]');
  check('桌面版登录页不再有服务器地址输入框', await page.waitFor(`!!document.getElementById('authName') && !document.getElementById('authServer')`));
  const authInfo = await page.evalJs(`(() => ({
    topBack: !!document.querySelector('[data-act="auth-back"]'),
    noBrand: !document.querySelector('.auth-brand'),
    serverLine: (document.querySelector('.auth-server-line') || {}).innerText || '',
    text: document.body.innerText
  }))()`);
  check('桌面版登录页只留返回、当前服务器和账号密码表单', authInfo.topBack && authInfo.noBrand &&
    !authInfo.text.includes('服务器只记最新指纹') && !authInfo.text.includes('先不登录') &&
    authInfo.text.includes('登录或注册'), authInfo.text.slice(0, 200));
  check('桌面版本机模式登录页显示当前服务器为本机服务', authInfo.serverLine.includes('本机服务'), authInfo.serverLine);
  await page.shot('desktop-remote-login.png');

  await page.click('[data-act="auth-back"]');
  await sleep(300);
  check('桌面版登录页左上角返回账号设置', await page.evalJs(`!document.querySelector('.auth-wrap') && !!document.querySelector('[data-act="account-settings-back"]')`));
  await page.click('[data-act="account-settings-back"]');
  await sleep(300);

  // 在「我的 → 服务器状态」中添加并连接远端服务器
  await page.click('[data-act="open-server-status"]');
  check('桌面版服务器状态弹窗可添加服务器', await page.waitFor(`!document.getElementById('modal').classList.contains('hidden') && !!document.getElementById('serverNewUrl')`), await page.evalJs('document.getElementById("modal").innerText.slice(0,300)'));
  await page.evalJs(`(() => { document.getElementById('serverNewUrl').value = '127.0.0.1:${REMOTE_PORT}'; return true; })()`);
  await page.click('#modal [data-act="server-add-connect"]');
  const connected = await page.waitFor(`(() => {
    try {
      const d = window.__QB_DESKTOP || {};
      const stored = JSON.parse(localStorage.getItem('qb.servers.v1') || '[]');
      const modal = document.getElementById('modal');
      const text = modal ? modal.innerText : '';
      return d.server === ${JSON.stringify(REMOTE)} && stored.some((x) => x.url === ${JSON.stringify(REMOTE)}) && text.includes(${JSON.stringify(REMOTE)}) && text.includes('当前');
    } catch (e) { return false; }
  })()`, 9000);
  const serverState = await page.evalJs(`(() => ({
    cfg: window.__QB_DESKTOP ? window.__QB_DESKTOP.server : '',
    modal: document.getElementById('modal') ? document.getElementById('modal').innerText : '',
    stored: JSON.parse(localStorage.getItem('qb.servers.v1') || '[]')
  }))()`);
  check('桌面版通过服务器状态保存并连接远端服务器', connected && serverState.cfg === REMOTE &&
    serverState.stored.some((x) => x.url === REMOTE) && serverState.modal.includes(REMOTE) && serverState.modal.includes('当前'),
    JSON.stringify({ cfg: serverState.cfg, urls: serverState.stored.map((x) => x.url) }));
  await page.click('#modal [data-act="close-modal"]');
  await sleep(300);

  await page.click('[data-act="open-account-settings"]');
  await sleep(300);
  await page.click('[data-act="open-auth"]');
  check('连接远端后登录页仍只填账号密码', await page.waitFor(`!!document.getElementById('authName') && !document.getElementById('authServer') && (document.querySelector('.auth-server-line') || {}).innerText.includes('127.0.0.1:${REMOTE_PORT}')`), await page.evalJs('document.body.innerText.slice(0,200)'));

  await page.evalJs(`(() => {
    document.querySelector('[data-act="auth-mode"][data-mode="register"]').click();
    const n = document.getElementById('authName'); n.value = 'deskone';
    const p = document.getElementById('authPassword'); p.value = 'desk12345';
    const p2 = document.getElementById('authPassword2'); p2.value = 'desk12345';
    const inv = document.getElementById('authInvite'); inv.value = 'TEST123';
    document.querySelector('[data-act="auth-submit"]').click();
    return true;
  })()`);
  const entered = await page.waitFor(`!document.body.classList.contains('auth-mode') && document.getElementById('sideUserName').innerText === 'deskone'`, 15000);
  check('桌面版连接远端服务器后注册并进入应用', entered, await page.evalJs('document.body.innerText.slice(0,200)'));
  const state = await page.evalJs(`(() => ({
    cfg: window.__QB_DESKTOP ? window.__QB_DESKTOP.server : '',
    servers: JSON.parse(localStorage.getItem('qb.servers.v1') || '[]'),
    accounts: JSON.parse(localStorage.getItem('qb.accounts.v1') || '[]'),
    token: (() => { try { return JSON.parse(localStorage.getItem('qb.auth') || 'null').token || ''; } catch (e) { return ''; } })()
  }))()`);
  check('桌面版保存远端地址到配置', state.cfg === REMOTE, state.cfg);
  check('桌面版服务器列表保留远端地址', state.servers.some((x) => x.url === REMOTE), JSON.stringify(state.servers.map((x) => x.url)));
  check('桌面版保存的账号记录带远端地址', state.accounts.some((a) => a.name === 'deskone' && a.server === REMOTE), JSON.stringify(state.accounts.map((a) => ({ name: a.name, server: a.server }))));
  // 写一条记录，检查账号数据确实写到按远端服务器隔离的键里
  await page.click('[data-tab="records"]');
  await sleep(300);
  await page.click('[data-act="new-record"]');
  await sleep(400);
  await page.evalJs(`(() => {
    document.getElementById('recordTitle').value = '桌面远端记录';
    const t = document.getElementById('recordText');
    t.value = '这条记录属于远端服务器账号。';
    t.dispatchEvent(new Event('input', { bubbles: true }));
    document.querySelector('[data-act="save-record"]').click();
    return true;
  })()`);
  const hasScoped = await page.waitFor(`Object.keys(localStorage).some((k) => k.startsWith('qb.v1@'))`, 6000);
  const scopedKeys = await page.evalJs(`Object.keys(localStorage).filter((k) => k.startsWith('qb.v1@'))`);
  check('远端账号数据按服务器隔离存储', hasScoped && scopedKeys.some((k) => k.includes(encodeURIComponent(REMOTE))), JSON.stringify(scopedKeys));
  const scopedRecord = await page.evalJs(`(() => {
    const k = Object.keys(localStorage).find((x) => x.startsWith('qb.v1@'));
    if (!k) return false;
    const d = JSON.parse(localStorage.getItem(k) || '{}');
    return (d.records || []).some((r) => r.title === '桌面远端记录');
  })()`);
  check('隔离存储里的记录能正常保存', scopedRecord === true, '');
  const remoteMe = await httpsReq(REMOTE_PORT, '/api/v1/auth/me', { token: state.token });
  const remoteMeJson = JSON.parse(remoteMe.text || '{}');
  check('桌面界面注册的账号在远端服务器可查到', remoteMe.status === 200 && remoteMeJson.user && remoteMeJson.user.name === 'deskone', remoteMe.text.slice(0, 200));
  check('页面无 JS 运行时异常', page.errors.length === 0, page.errors.join(' | '));
} catch (e) {
  check('测试过程未抛异常', false, e && e.stack || String(e));
} finally {
  if (chromeProc) { try { chromeProc.kill(); } catch (e) {} }
  procs.forEach((p) => { try { p.kill(); } catch (e) {} });
  await sleep(300);
  try { fs.rmSync(TMP, { recursive: true, force: true }); } catch (e) {}
  if (profile) { try { fs.rmSync(profile, { recursive: true, force: true }); } catch (e) {} }
  const bad = checks.filter((x) => !x[1]);
  console.log('\n' + (checks.length - bad.length) + '/' + checks.length + ' passed');
  process.exit(bad.length ? 1 : 0);
}