#!/usr/bin/env node
// 本机手机预览：启动本机服务，用 Chrome/Edge 打开一个手机尺寸、可触控的窗口。
// 用法：
//   node tools/preview-mobile.mjs
//   node tools/preview-mobile.mjs --check
// 关闭预览窗口（或按 Ctrl+C）后本机服务自动停止。
import { spawn } from 'node:child_process';
import fs from 'node:fs';
import net from 'node:net';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

const HELP = `QuizBook 本机手机预览

用法：
  node tools/preview-mobile.mjs [选项]
  node tools/preview-mobile.mjs --check

选项：
  --port <端口>       本机服务起始端口（默认 8731；被占用时自动换下一个）
  --data <目录>       预览服务数据目录（默认 .local/preview-data，保留账号与资料）
  --fresh             使用临时数据目录和临时浏览器配置，退出后清理（干净的首次使用状态）
  --width <像素>      手机视口宽度（默认 390）
  --height <像素>     手机视口高度（默认 844）
  --scale <倍数>      设备像素比（默认 3）
  --browser <路径>    指定 Chrome/Edge 可执行文件（默认自动查找，也可设 QUIZBOOK_BROWSER）
  --no-open           只启动本机服务并打印地址，不打开浏览器
  --check             无窗口自检：启动服务、打开无头浏览器并检查手机视口/触控/页面可交互
  -h, --help          显示本帮助

说明：
  预览默认使用独立数据目录 .local/preview-data，不会读写正式 data/。
  首次注册可用日志里打印的邀请码（默认 PREVIEW，可用环境变量 QUIZBOOK_INVITE 覆盖）。
  这层预览覆盖网页界面与弹窗交互；Android 原生桥接、安装包签名等仍需模拟器或真机验证。`;

const VALUE_KEYS = {
  '--port': 'port',
  '--data': 'data',
  '--width': 'width',
  '--height': 'height',
  '--scale': 'scale',
  '--browser': 'browser',
  '--cdp-port': 'cdpPort',
};

export function parseArgs(argv) {
  const opts = {
    port: 8731,
    data: null,
    fresh: false,
    width: 390,
    height: 844,
    scale: 3,
    browser: null,
    noOpen: false,
    check: false,
    help: false,
    cdpPort: 0,
  };
  for (let i = 0; i < argv.length; i++) {
    const arg = String(argv[i]);
    if (arg === '-h' || arg === '--help') { opts.help = true; continue; }
    if (arg === '--fresh') { opts.fresh = true; continue; }
    if (arg === '--no-open') { opts.noOpen = true; continue; }
    if (arg === '--check') { opts.check = true; continue; }
    let key = arg;
    let value;
    const eq = arg.indexOf('=');
    if (eq > 0) {
      key = arg.slice(0, eq);
      value = arg.slice(eq + 1);
    }
    const field = VALUE_KEYS[key];
    if (!field) throw new Error('未知参数：' + arg + '（用 --help 查看用法）');
    if (value === undefined) {
      value = argv[++i];
      if (value === undefined) throw new Error('参数缺少值：' + key);
    }
    if (field === 'port' || field === 'width' || field === 'height' || field === 'scale' || field === 'cdpPort') {
      const n = Number(value);
      if (!Number.isFinite(n) || n <= 0) throw new Error('参数必须是正数：' + key + ' ' + value);
      opts[field] = field === 'port' || field === 'cdpPort' ? Math.round(n) : n;
    } else if (field === 'data' || field === 'browser') {
      opts[field] = value;
    }
  }
  if (opts.width < 200 || opts.width > 1200) throw new Error('--width 范围 200–1200');
  if (opts.height < 300 || opts.height > 2000) throw new Error('--height 范围 300–2000');
  if (opts.scale < 1 || opts.scale > 5) throw new Error('--scale 范围 1–5');
  return opts;
}

function fileExists(p) {
  try { return fs.statSync(p).isFile(); } catch (e) { return false; }
}

function findOnPath(names) {
  const dirs = String(process.env.PATH || '').split(path.delimiter).filter(Boolean);
  for (const name of names) {
    if (path.isAbsolute(name) && fileExists(name)) return name;
    for (const dir of dirs) {
      const candidate = path.join(dir, name);
      if (fileExists(candidate)) return candidate;
      if (process.platform === 'win32') {
        const exe = path.join(dir, name + '.exe');
        if (fileExists(exe)) return exe;
      }
    }
  }
  return null;
}

export function findBrowser(explicit) {
  const requested = explicit || process.env.QUIZBOOK_BROWSER || process.env.CHROME_PATH || '';
  if (requested) {
    if (!fileExists(requested)) throw new Error('找不到指定的浏览器：' + requested);
    return requested;
  }
  const candidates = [];
  if (process.platform === 'win32') {
    const local = process.env.LOCALAPPDATA || '';
    candidates.push(
      'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe',
      'C:\\Program Files (x86)\\Google\\Chrome\\Application\\chrome.exe',
      'C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe',
      'C:\\Program Files\\Microsoft\\Edge\\Application\\msedge.exe'
    );
    if (local) {
      candidates.push(
        path.join(local, 'Google', 'Chrome', 'Application', 'chrome.exe'),
        path.join(local, 'Microsoft', 'Edge', 'Application', 'msedge.exe')
      );
    }
  } else if (process.platform === 'darwin') {
    candidates.push(
      '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
      '/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge',
      '/Applications/Chromium.app/Contents/MacOS/Chromium'
    );
  } else {
    const found = findOnPath(['google-chrome', 'google-chrome-stable', 'chromium', 'chromium-browser', 'microsoft-edge']);
    if (found) return found;
  }
  candidates.push(
    'google-chrome',
    'google-chrome-stable',
    'chromium',
    'chromium-browser',
    'microsoft-edge'
  );
  for (const c of candidates) if (fileExists(c)) return c;
  const viaPath = findOnPath(['google-chrome', 'google-chrome-stable', 'chromium', 'chromium-browser', 'microsoft-edge']);
  if (viaPath) return viaPath;
  throw new Error('找不到 Chrome 或 Edge；可用 --browser <路径> 或环境变量 QUIZBOOK_BROWSER 指定');
}

function canListen(port) {
  return new Promise((resolve) => {
    const probe = net.createServer();
    probe.once('error', () => resolve(false));
    probe.once('listening', () => probe.close(() => resolve(true)));
    probe.listen(port, '127.0.0.1');
  });
}

export async function findFreePort(start, tries = 30) {
  for (let p = start; p < start + tries; p++) {
    if (await canListen(p)) return p;
  }
  throw new Error('从端口 ' + start + ' 开始找不到空闲端口');
}

async function startLocalServer({ port, dataDir }) {
  fs.mkdirSync(dataDir, { recursive: true });
  const child = spawn(process.execPath, [path.join(ROOT, 'server', 'server.js')], {
    cwd: ROOT,
    env: {
      ...process.env,
      QUIZBOOK_DATA: dataDir,
      QUIZBOOK_PORT: String(port),
      QUIZBOOK_HOST: '127.0.0.1',
      QUIZBOOK_NO_TLS: '1',
      QUIZBOOK_INVITE: process.env.QUIZBOOK_INVITE || 'PREVIEW',
    },
    stdio: ['ignore', 'pipe', 'pipe'],
    windowsHide: true,
  });
  let log = '';
  let exited = false;
  child.stdout.on('data', (d) => { log += d.toString(); });
  child.stderr.on('data', (d) => { log += d.toString(); });
  child.on('exit', () => { exited = true; });
  const baseUrl = 'http://127.0.0.1:' + port + '/';
  for (let i = 0; i < 100; i++) {
    if (exited) throw new Error('本机服务启动失败：\n' + log);
    try {
      const res = await fetch(baseUrl + 'api/v1/health');
      if (res.ok) return { child, baseUrl, getLog: () => log };
    } catch (e) {}
    await sleep(150);
  }
  throw new Error('本机服务启动超时：\n' + log);
}

function killTree(child) {
  if (!child || child.exitCode !== null || child.killed) return;
  try {
    if (process.platform === 'win32' && child.pid) {
      spawn('taskkill', ['/pid', String(child.pid), '/T', '/F'], { stdio: 'ignore', windowsHide: true });
    } else {
      child.kill('SIGTERM');
    }
  } catch (e) {}
}

async function waitForPageTarget(cdpPort, timeoutMs = 15000) {
  const end = Date.now() + timeoutMs;
  while (Date.now() < end) {
    try {
      const list = await (await fetch('http://127.0.0.1:' + cdpPort + '/json/list')).json();
      const page = list.find((x) => x.type === 'page' && x.webSocketDebuggerUrl);
      if (page) return page;
    } catch (e) {}
    await sleep(150);
  }
  throw new Error('浏览器调试端口未就绪（CDP ' + cdpPort + '）');
}

async function connectCdp(wsUrl) {
  if (typeof WebSocket === 'undefined') throw new Error('当前 Node 版本不带 WebSocket（需要 Node 22+）');
  const ws = new WebSocket(wsUrl);
  await new Promise((resolve, reject) => {
    const timer = setTimeout(() => reject(new Error('连接浏览器调试接口超时')), 8000);
    ws.onopen = () => { clearTimeout(timer); resolve(); };
    ws.onerror = () => { clearTimeout(timer); reject(new Error('连接浏览器调试接口失败')); };
  });
  let seq = 0;
  const pending = new Map();
  const pageErrors = [];
  ws.onmessage = (ev) => {
    let msg;
    try { msg = JSON.parse(ev.data); } catch (e) { return; }
    if (msg.method === 'Runtime.exceptionThrown') {
      const d = msg.params && msg.params.exceptionDetails;
      pageErrors.push((d && d.exception && (d.exception.description || d.exception.value)) || (d && d.text) || 'exception');
      return;
    }
    if (!msg.id) return;
    const p = pending.get(msg.id);
    if (!p) return;
    pending.delete(msg.id);
    if (msg.error) p.reject(new Error(msg.error.message)); else p.resolve(msg.result);
  };
  ws.onclose = () => {
    for (const p of pending.values()) p.reject(new Error('浏览器调试连接已关闭'));
    pending.clear();
  };
  const send = (method, params = {}) => new Promise((resolve, reject) => {
    const id = ++seq;
    pending.set(id, { resolve, reject });
    try { ws.send(JSON.stringify({ id, method, params })); } catch (e) { pending.delete(id); reject(e); }
  });
  const evalJs = async (expression) => {
    const r = await send('Runtime.evaluate', { expression, awaitPromise: true, returnByValue: true, userGesture: true });
    if (r.exceptionDetails) {
      const d = r.exceptionDetails;
      throw new Error((d.exception && (d.exception.description || d.exception.value)) || d.text || '页面脚本执行失败');
    }
    return r.result ? r.result.value : undefined;
  };
  const waitFor = async (expression, timeoutMs = 10000) => {
    const end = Date.now() + timeoutMs;
    while (Date.now() < end) {
      try { if (await evalJs(expression)) return true; } catch (e) {}
      await sleep(150);
    }
    return false;
  };
  return { ws, send, evalJs, waitFor, pageErrors, close: () => { try { ws.close(); } catch (e) {} } };
}

async function applyMobileEmulation(cdp, opts) {
  await cdp.send('Page.enable');
  await cdp.send('Runtime.enable');
  await cdp.send('Emulation.setDeviceMetricsOverride', {
    width: Math.round(opts.width),
    height: Math.round(opts.height),
    deviceScaleFactor: opts.scale,
    mobile: true,
    screenWidth: Math.round(opts.width),
    screenHeight: Math.round(opts.height),
    screenOrientation: { type: 'portraitPrimary', angle: 0 },
  });
  await cdp.send('Emulation.setTouchEmulationEnabled', { enabled: true, maxTouchPoints: 5 });
  await cdp.send('Emulation.setEmitTouchEventsForMouse', { enabled: true, configuration: 'mobile' });
  await cdp.send('Page.reload', { ignoreCache: true });
}

function logInviteCode(server) {
  const m = /群组邀请码:\s*([^（\s]+)/.exec(server.getLog());
  if (m) return m[1];
  if (/群组邀请码:\s*已关闭/.test(server.getLog())) return '已关闭';
  return '';
}

function cleanupTempDirs(dirs) {
  for (const dir of dirs) {
    try { fs.rmSync(dir, { recursive: true, force: true, maxRetries: 5, retryDelay: 100 }); } catch (e) {}
  }
}

async function runCheck(opts) {
  const checks = [];
  let failed = 0;
  const check = (name, ok, extra = '') => {
    checks.push({ name, ok: !!ok });
    console.log((ok ? 'PASS ' : 'FAIL ') + name + (extra ? ' :: ' + extra : ''));
  };
  const browserPath = findBrowser(opts.browser);
  const port = await findFreePort(opts.port);
  const cdpPort = await findFreePort(opts.cdpPort || 9341);
  const tempRoot = fs.mkdtempSync(path.join(os.tmpdir(), 'qb-preview-check-'));
  const dataDir = path.join(tempRoot, 'data');
  const profileDir = path.join(tempRoot, 'profile');
  let server = null;
  let browser = null;
  let cdp = null;
  try {
    server = await startLocalServer({ port, dataDir });
    const health = await (await fetch(server.baseUrl + 'api/v1/health')).json();
    check('本机服务 /api/v1/health 可访问', health && health.ok === true, JSON.stringify(health));
    browser = spawn(browserPath, [
      '--headless=new', '--disable-gpu', '--no-first-run', '--no-default-browser-check',
      '--remote-debugging-port=' + cdpPort, '--remote-allow-origins=*',
      '--user-data-dir=' + profileDir,
      '--window-size=' + Math.round(opts.width) + ',' + Math.round(opts.height),
      server.baseUrl,
    ], { stdio: 'ignore', windowsHide: true });
    browser.on('error', () => {});
    const page = await waitForPageTarget(cdpPort);
    cdp = await connectCdp(page.webSocketDebuggerUrl);
    await applyMobileEmulation(cdp, opts);
    const ready = await cdp.waitFor('document.readyState === "complete" && !!document.querySelector("#view") && document.querySelector("#view").innerText.trim().length > 0');
    check('页面加载并渲染', ready);
    const metrics = await cdp.evalJs('({ w: window.innerWidth, h: window.innerHeight, touch: navigator.maxTouchPoints, dpr: window.devicePixelRatio })');
    check('手机视口生效', metrics && Math.round(metrics.w) === Math.round(opts.width) && Math.round(metrics.h) === Math.round(opts.height), JSON.stringify(metrics));
    check('触控模拟生效', metrics && metrics.touch >= 1, 'maxTouchPoints=' + (metrics && metrics.touch));
    const rect = await cdp.evalJs(`(() => {
      const btn = document.querySelector('#tabs [data-tab="me"]') || document.querySelector('#sideNav [data-tab="me"]');
      if (!btn) return null;
      const r = btn.getBoundingClientRect();
      return { x: r.left + r.width / 2, y: r.top + r.height / 2 };
    })()`);
    if (rect) {
      await cdp.send('Input.dispatchTouchEvent', {
        type: 'touchStart',
        touchPoints: [{ x: rect.x, y: rect.y, radiusX: 2, radiusY: 2, force: 1 }],
      });
      await sleep(60);
      await cdp.send('Input.dispatchTouchEvent', { type: 'touchEnd', touchPoints: [] });
    }
    await sleep(350);
    const switched = await cdp.evalJs(`(() => {
      const btn = document.querySelector('#tabs [data-tab="me"]');
      return !!(btn && btn.classList.contains('on'));
    })()`);
    const meText = switched ? await cdp.evalJs('document.querySelector("#view") ? document.querySelector("#view").innerText : ""') : '';
    check('触控点击切换界面', !!switched && String(meText).length > 0);
    check('页面无未捕获异常', cdp.pageErrors.length === 0, cdp.pageErrors.join(' | '));
    failed = checks.filter((c) => !c.ok).length;
    console.log(failed ? ('FAILED ' + failed + '/' + checks.length) : ('OK ' + checks.length + '/' + checks.length));
  } finally {
    if (cdp) cdp.close();
    killTree(browser);
    killTree(server && server.child);
    await sleep(150);
    cleanupTempDirs([tempRoot]);
  }
  return failed === 0;
}

export async function main(argv = process.argv.slice(2)) {
  const opts = parseArgs(argv);
  if (opts.help) { console.log(HELP); return; }
  if (opts.check) {
    const ok = await runCheck(opts);
    await sleep(50);
    process.exit(ok ? 0 : 1);
  }
  const browserPath = opts.noOpen ? null : findBrowser(opts.browser);
  const port = await findFreePort(opts.port);
  const tempRoot = opts.fresh ? fs.mkdtempSync(path.join(os.tmpdir(), 'qb-preview-')) : null;
  const dataDir = opts.data
    ? path.resolve(opts.data)
    : (tempRoot ? path.join(tempRoot, 'data') : path.join(ROOT, '.local', 'preview-data'));
  const profileDir = tempRoot
    ? path.join(tempRoot, 'profile')
    : path.join(ROOT, '.local', 'preview-browser-profile');
  let server = null;
  let browser = null;
  let cdp = null;
  let cleaned = false;
  const cleanup = async () => {
    if (cleaned) return;
    cleaned = true;
    try { if (cdp) cdp.close(); } catch (e) {}
    killTree(browser);
    killTree(server && server.child);
    await sleep(120);
    if (tempRoot) cleanupTempDirs([tempRoot]);
  };
  const onSignal = () => { cleanup().finally(() => process.exit(130)); };
  process.once('SIGINT', onSignal);
  process.once('SIGTERM', onSignal);
  try {
    server = await startLocalServer({ port, dataDir });
    console.log('本机服务：' + server.baseUrl);
    console.log('预览数据：' + dataDir);
    const invite = logInviteCode(server);
    if (invite && invite !== '已关闭') console.log('首次注册邀请码：' + invite);
    if (opts.noOpen) {
      console.log('服务已启动，按 Ctrl+C 停止。');
      await new Promise(() => {});
    }
    fs.mkdirSync(profileDir, { recursive: true });
    const cdpPort = await findFreePort(opts.cdpPort || 9331);
    browser = spawn(browserPath, [
      '--user-data-dir=' + profileDir,
      '--remote-debugging-port=' + cdpPort,
      '--remote-allow-origins=*',
      '--no-first-run', '--no-default-browser-check',
      '--disable-translate', '--disable-features=Translate,msEdgeTranslate',
      '--window-size=' + Math.round(opts.width + 72) + ',' + Math.round(opts.height + 112),
      '--app=' + server.baseUrl,
    ], { stdio: 'ignore' });
    browser.on('error', (e) => { console.error('浏览器启动失败：' + e.message); });
    const page = await waitForPageTarget(cdpPort);
    cdp = await connectCdp(page.webSocketDebuggerUrl);
    await applyMobileEmulation(cdp, opts);
    const ready = await cdp.waitFor('document.readyState === "complete" && !!document.querySelector("#view")');
    if (!ready) throw new Error('页面没有正常加载');
    console.log('手机预览已打开：' + Math.round(opts.width) + '×' + Math.round(opts.height) + ' @' + opts.scale + 'x（触控已启用）');
    console.log('关闭预览窗口或按 Ctrl+C 即可停止服务。');
    const exitCode = await new Promise((resolve) => {
      browser.once('exit', (code) => resolve(code === null ? 0 : code));
      browser.once('error', () => resolve(1));
    });
    await cleanup();
    await sleep(50);
    process.exit(exitCode || 0);
  } catch (e) {
    await cleanup();
    console.error('预览启动失败：' + (e && e.message ? e.message : e));
    if (server && !/启动失败/.test(String(e && e.message))) console.error(server.getLog());
    await sleep(50);
    process.exit(1);
  }
}

const invokedDirectly = process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url);
if (invokedDirectly) {
  main().catch((e) => { console.error(e && e.stack ? e.stack : e); process.exitCode = 1; });
}