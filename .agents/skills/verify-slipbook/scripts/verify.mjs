// verify-slipbook helper: launch an isolated SlipBook instance, drive real UI flows, and capture proof.
// Usage: node .agents/skills/verify-slipbook/scripts/verify.mjs <start|doctor|drive|text|shot|click|eval|cleanup> [options]
import { spawn, spawnSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(__dirname, '..', '..', '..', '..');
const BASE_DIR = path.join(ROOT, '.local', 'verify-artifacts', 'slipbook');
const LATEST = path.join(BASE_DIR, 'latest.json');
const DEFAULT_PORT = 18740;
const DEFAULT_CDP_PORT = 19440;
const INVITE = 'VERIFY123';
const DEFAULT_CHROME = process.platform === 'win32'
  ? 'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe'
  : '/usr/bin/google-chrome';
const DEFAULT_VIEWPORT = { width: 390, height: 844, dpr: 2, mobile: true };
const DESKTOP_VIEWPORT = { width: 1280, height: 900, dpr: 1, mobile: false };

const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

function parseArgs(argv) {
  const out = { _: [] };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a.startsWith('--')) {
      const eq = a.indexOf('=');
      if (eq > 0) {
        out[a.slice(2, eq)] = a.slice(eq + 1);
      } else {
        const key = a.slice(2);
        const next = argv[i + 1];
        if (next && !next.startsWith('--')) { out[key] = next; i++; } else out[key] = true;
      }
    } else {
      out._.push(a);
    }
  }
  return out;
}

const args = parseArgs(process.argv.slice(2));
const command = args._[0] || 'help';

function fail(message) {
  console.error('FAIL ' + message);
  process.exitCode = 1;
}

function safeRunId(value) {
  if (!/^[A-Za-z0-9_-]+$/.test(String(value || ''))) throw new Error('run id must match [A-Za-z0-9_-]+');
  return String(value);
}

function pathsFor(runId) {
  safeRunId(runId);
  const runDir = path.join(BASE_DIR, runId);
  return {
    runId,
    runDir,
    statePath: path.join(runDir, 'state.json'),
    artifacts: path.join(runDir, 'artifacts'),
    scratch: path.join(runDir, 'scratch'),
    dataDir: path.join(runDir, 'scratch', 'data'),
    chromeProfile: path.join(runDir, 'scratch', 'chrome-profile'),
  };
}

function readJson(file) {
  return JSON.parse(fs.readFileSync(file, 'utf8'));
}

function parseViewport(value) {
  if (!value || value === 'phone' || value === 'mobile') return { ...DEFAULT_VIEWPORT };
  if (value === 'desktop') return { ...DESKTOP_VIEWPORT };
  const m = /^(\d+)x(\d+)(?:@([\d.]+))?$/i.exec(String(value));
  if (!m) throw new Error('invalid --viewport; use phone, desktop, or WIDTHxHEIGHT[@DPR]');
  const width = Number(m[1]);
  const height = Number(m[2]);
  if (!width || !height || width > 2000 || height > 4000) throw new Error('viewport out of range: ' + value);
  return { width, height, dpr: Number(m[3] || 2), mobile: width <= 640 };
}

function locateAdb(explicit) {
  const candidates = [];
  if (explicit) candidates.push(String(explicit));
  if (process.env.SLIPBOOK_ADB) candidates.push(process.env.SLIPBOOK_ADB);
  const sdk = process.env.ANDROID_HOME || process.env.ANDROID_SDK_ROOT;
  if (sdk) candidates.push(path.join(sdk, 'platform-tools', process.platform === 'win32' ? 'adb.exe' : 'adb'));
  candidates.push(process.platform === 'win32' ? 'adb.exe' : 'adb');
  for (const candidate of candidates) {
    if (candidate.includes(path.sep) && !fs.existsSync(candidate)) continue;
    return candidate;
  }
  return process.platform === 'win32' ? 'adb.exe' : 'adb';
}

function runAdb(adb, adbArgs, timeout = 8000) {
  return spawnSync(adb, adbArgs, { encoding: 'utf8', windowsHide: true, timeout });
}

function parseScreenSize(text) {
  const physical = /Physical size:\s*(\d+)x(\d+)/i.exec(text || '');
  const override = /Override size:\s*(\d+)x(\d+)/i.exec(text || '');
  return {
    physical: physical ? { width: Number(physical[1]), height: Number(physical[2]) } : null,
    override: override ? { width: Number(override[1]), height: Number(override[2]) } : null,
  };
}

function parseDensity(text) {
  const physical = /Physical density:\s*(\d+)/i.exec(text || '');
  const override = /Override density:\s*(\d+)/i.exec(text || '');
  return {
    physical: physical ? Number(physical[1]) : null,
    override: override ? Number(override[1]) : null,
  };
}

function inspectAndroidDevice(options = {}) {
  const adb = locateAdb(options.adb);
  const listed = runAdb(adb, ['devices', '-l']);
  if (listed.error || listed.status !== 0) {
    return { ok: false, error: 'adb failed: ' + (listed.error ? listed.error.message : String(listed.stderr || '').trim()) };
  }
  const attached = String(listed.stdout || '').split(/\r?\n/).slice(1).map((line) => line.trim()).filter(Boolean).map((line) => {
    const cols = line.split(/\s+/);
    const serial = cols[0];
    const state = cols[1] || 'unknown';
    const meta = {};
    for (const part of cols.slice(2)) {
      const i = part.indexOf(':');
      if (i > 0) meta[part.slice(0, i)] = part.slice(i + 1);
    }
    return { serial, state, model: (meta.model || '').replace(/_/g, ' ') || meta.device || 'Android device' };
  });
  const ready = attached.filter((d) => d.state === 'device');
  const wanted = options.serial || process.env.ANDROID_SERIAL || '';
  let selected = null;
  if (wanted) selected = ready.find((d) => d.serial === wanted) || null;
  else if (ready.length === 1) selected = ready[0];
  else if (ready.length === 0) {
    const unauthorized = attached.find((d) => d.state === 'unauthorized');
    return { ok: false, error: unauthorized ? 'Android device is unauthorized; unlock it and allow USB debugging' : 'no authorized Android device connected', attachedCount: attached.length };
  } else {
    return { ok: false, error: 'multiple Android devices connected; pass --serial <serial>', attachedCount: attached.length };
  }
  if (!selected) return { ok: false, error: 'requested Android device is not connected/authorized', attachedCount: attached.length };

  const shell = (cmd) => String(runAdb(adb, ['-s', selected.serial, 'shell', cmd]).stdout || '').trim();
  const size = parseScreenSize(shell('wm size'));
  const density = parseDensity(shell('wm density'));
  const currentSize = size.override || size.physical;
  const currentDensity = density.override || density.physical;
  if (!size.physical || !density.physical) {
    return { ok: false, error: 'could not read wm size/density from Android device' };
  }
  const physicalWidthDp = Math.round(size.physical.width / (density.physical / 160));
  const physicalHeightDp = Math.round(size.physical.height / (density.physical / 160));
  const physicalKind = Math.min(physicalWidthDp, physicalHeightDp) < 600 ? 'phone' : 'tablet';
  const effectiveWidthDp = currentSize && currentDensity ? Math.round(currentSize.width / (currentDensity / 160)) : physicalWidthDp;
  const effectiveHeightDp = currentSize && currentDensity ? Math.round(currentSize.height / (currentDensity / 160)) : physicalHeightDp;
  const packageDump = shell('dumpsys package com.slipbook.app');
  const versionName = /versionName=([^\s]+)/.exec(packageDump)?.[1] || null;
  const versionCode = /versionCode=(\d+)/.exec(packageDump)?.[1] || null;
  return {
    ok: true,
    model: shell('getprop ro.product.model') || selected.model,
    product: shell('getprop ro.product.device') || null,
    androidVersion: shell('getprop ro.build.version.release') || null,
    kind: physicalKind,
    isPhone: physicalKind === 'phone',
    screen: {
      physicalPixels: size.physical,
      physicalDensity: density.physical,
      physicalDp: { width: physicalWidthDp, height: physicalHeightDp },
      overridePixels: size.override,
      overrideDensity: density.override,
      effectiveDp: { width: effectiveWidthDp, height: effectiveHeightDp },
    },
    app: { installed: !!versionName, versionName, versionCode },
    summary: `${physicalKind} ${shell('getprop ro.product.model') || selected.model} (${size.physical.width}x${size.physical.height} @ ${density.physical}dpi, ${physicalWidthDp}x${physicalHeightDp}dp)`,
  };
}

function safeAndroidState(info) {
  if (!info || !info.ok) return null;
  return {
    kind: info.kind,
    isPhone: info.isPhone,
    model: info.model,
    screen: info.screen,
    app: info.app,
    summary: info.summary,
  };
}

function readState(runIdArg) {
  const runId = runIdArg ? safeRunId(runIdArg) : (fs.existsSync(LATEST) ? readJson(LATEST).runId : '');
  if (!runId) throw new Error('no verification run found; run start first or pass --run <id>');
  const p = pathsFor(runId);
  if (!fs.existsSync(p.statePath)) throw new Error('state not found for run ' + runId + '; run start first');
  const state = readJson(p.statePath);
  return { ...state, ...p };
}

function writeJson(file, value) {
  fs.mkdirSync(path.dirname(file), { recursive: true });
  fs.writeFileSync(file, JSON.stringify(value, null, 2));
}

async function assertPortFree(port) {
  const net = await import('node:net');
  await new Promise((resolve, reject) => {
    const s = net.createServer();
    s.once('error', (err) => reject(new Error('port ' + port + ' is not free: ' + err.code)));
    s.listen(port, '127.0.0.1', () => s.close(() => resolve()));
  });
}

function portOwnerPid(port) {
  const r = spawnSync('netstat', ['-ano', '-p', 'tcp'], { encoding: 'utf8', windowsHide: true });
  if (r.status !== 0 && !r.stdout) return null;
  for (const line of String(r.stdout || '').split(/\r?\n/)) {
    const cols = line.trim().split(/\s+/);
    if (cols.length < 5) continue;
    const local = cols[1] || '';
    const state = cols[3] || '';
    if (local.endsWith(':' + port) && /LISTEN/i.test(state)) {
      const pid = Number(cols[cols.length - 1]);
      if (Number.isFinite(pid)) return pid;
    }
  }
  return null;
}

function processExists(pid) {
  try { process.kill(pid, 0); return true; } catch (e) { return false; }
}

function processCommandLine(pid) {
  if (process.platform !== 'win32') return '';
  const r = spawnSync('powershell.exe', ['-NoProfile', '-Command', `(Get-CimInstance Win32_Process -Filter "ProcessId=${pid}").CommandLine`], { encoding: 'utf8', windowsHide: true });
  return String(r.stdout || '');
}

function stopOwnedPid(pid, kind, state) {
  if (!pid || !processExists(pid)) return { stopped: false, reason: 'not running' };
  const marker = kind === 'server' ? 'server.js' : `--user-data-dir=${state.chromeProfile}`;
  if (process.platform === 'win32') {
    const cmd = processCommandLine(pid);
    if (cmd && !cmd.toLowerCase().includes(marker.toLowerCase())) {
      return { stopped: false, reason: 'pid does not look like our ' + kind + ' process' };
    }
    const r = spawnSync('taskkill', ['/PID', String(pid), '/T', '/F'], { encoding: 'utf8', windowsHide: true });
    if (r.status === 0) return { stopped: true };
    if (!processExists(pid)) return { stopped: true, reason: 'already exited' };
    return { stopped: false, reason: 'taskkill exit ' + r.status };
  }
  try { process.kill(pid, 'SIGTERM'); return { stopped: true }; } catch (e) { return { stopped: false, reason: e.message }; }
}

async function waitServerReady(appUrl, timeoutMs = 12000) {
  const start = Date.now();
  let last = '';
  while (Date.now() - start < timeoutMs) {
    try {
      const r = await fetch(appUrl + 'api/v1/auth/status');
      const html = await fetch(appUrl);
      const text = await html.text();
      if (r.ok && text.includes('SlipBook')) return true;
      last = 'status=' + r.status + ' hasTitle=' + text.includes('SlipBook');
    } catch (e) { last = e.message; }
    await sleep(150);
  }
  throw new Error('server not ready: ' + last);
}

async function findPageTarget(state, timeoutMs = 12000) {
  const start = Date.now();
  while (Date.now() - start < timeoutMs) {
    try {
      const list = await (await fetch(`http://127.0.0.1:${state.cdpPort}/json/list`)).json();
      const page = list.find((x) => x.type === 'page' && x.webSocketDebuggerUrl && String(x.url || '').startsWith(state.appUrl))
        || list.find((x) => x.type === 'page' && x.webSocketDebuggerUrl);
      if (page) return page;
    } catch (e) {}
    await sleep(200);
  }
  throw new Error('Chrome CDP page not found on port ' + state.cdpPort);
}

async function applyViewport(send, state) {
  const vp = state.viewport || DEFAULT_VIEWPORT;
  await send('Emulation.setDeviceMetricsOverride', {
    width: vp.width,
    height: vp.height,
    screenWidth: vp.width,
    screenHeight: vp.height,
    deviceScaleFactor: vp.dpr || 1,
    mobile: vp.mobile !== false,
  });
  await send('Emulation.setTouchEmulationEnabled', { enabled: vp.mobile !== false, maxTouchPoints: vp.mobile !== false ? 5 : 1 });
}

async function withPage(state, fn, options = {}) {
  const page = await findPageTarget(state);
  const ws = new WebSocket(page.webSocketDebuggerUrl);
  await new Promise((resolve, reject) => { ws.onopen = resolve; ws.onerror = reject; });
  let seq = 0;
  const pending = new Map();
  const errors = [];
  let healthCalls = 0;
  ws.onmessage = (ev) => {
    const msg = JSON.parse(ev.data);
    if (msg.method === 'Runtime.exceptionThrown') {
      const d = msg.params.exceptionDetails || {};
      errors.push((d.exception && (d.exception.description || d.exception.value)) || d.text || 'exception');
      return;
    }
    if (msg.method === 'Network.requestWillBeSent') {
      const url = (msg.params.request && msg.params.request.url) || '';
      if (url.includes('/api/v1/health')) healthCalls++;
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
      await sleep(150);
    }
    return false;
  };
  const click = (selector) => evalJs(`(() => { const el = document.querySelector(${JSON.stringify(selector)}); if (!el) return false; el.click(); return true; })()`);
  const setValue = (selector, value) => evalJs(`(() => {
    const el = document.querySelector(${JSON.stringify(selector)});
    if (!el) return false;
    const proto = el instanceof HTMLTextAreaElement ? HTMLTextAreaElement.prototype : HTMLInputElement.prototype;
    const setter = Object.getOwnPropertyDescriptor(proto, 'value').set;
    setter.call(el, ${JSON.stringify(value)});
    el.dispatchEvent(new Event('input', { bubbles: true }));
    el.dispatchEvent(new Event('change', { bubbles: true }));
    return true;
  })()`);
  const shot = async (name) => {
    fs.mkdirSync(state.artifacts, { recursive: true });
    const r = await send('Page.captureScreenshot', { format: 'png' });
    const file = path.join(state.artifacts, name.endsWith('.png') ? name : name + '.png');
    fs.writeFileSync(file, Buffer.from(r.data, 'base64'));
    return file;
  };
  const body = () => evalJs('document.body.innerText');
  const reload = async () => {
    await send('Page.reload', { ignoreCache: true });
    await waitFor(`document.readyState === 'complete' && !!document.querySelector('#view .top')`, 10000);
    await sleep(250);
  };
  await send('Page.enable');
  await send('Runtime.enable');
  await send('Network.enable');
  await applyViewport(send, state);
  if (!options.skipReady) {
    const ready = await waitFor(`!!document.querySelector('#view .top')`, 12000);
    if (!ready) throw new Error('page did not reach SlipBook view');
    await sleep(200);
  }
  try {
    return await fn({ send, evalJs, waitFor, click, setValue, shot, body, reload, errors, healthCalls: () => healthCalls });
  } finally {
    try { ws.close(); } catch (e) {}
  }
}

function printCheck(results, name, ok, detail = '') {
  results.push({ name, ok: !!ok, detail: detail ? String(detail) : '' });
  console.log((ok ? 'PASS ' : 'FAIL ') + name + (detail ? ' :: ' + detail : ''));
}

function tail(file, max = 1400) {
  try { return fs.readFileSync(file, 'utf8').slice(-max); } catch (e) { return ''; }
}

async function start() {
  const runId = safeRunId(args.run || ('run-' + new Date().toISOString().replace(/[-:T]/g, '').slice(0, 14)));
  const p = pathsFor(runId);
  if (fs.existsSync(p.statePath)) throw new Error('run already exists: ' + runId + '; choose a new --run');
  const port = Number(args.port || DEFAULT_PORT);
  const cdpPort = Number(args.cdp || args['cdp-port'] || DEFAULT_CDP_PORT);
  const chrome = path.resolve(String(args.chrome || process.env.SLIPBOOK_VERIFY_CHROME || DEFAULT_CHROME));
  const viewport = parseViewport(args.viewport);
  if (!Number.isInteger(port) || port < 1 || port > 65535) throw new Error('invalid --port');
  if (!Number.isInteger(cdpPort) || cdpPort < 1 || cdpPort > 65535 || cdpPort === port) throw new Error('invalid --cdp-port');
  if (portOwnerPid(port) !== null) throw new Error('server port already in use: ' + port);
  if (portOwnerPid(cdpPort) !== null) throw new Error('CDP port already in use: ' + cdpPort);
  if (!fs.existsSync(chrome)) throw new Error('Chrome not found: ' + chrome + '; pass --chrome <path>');
  await assertPortFree(port);
  await assertPortFree(cdpPort);

  const appUrl = `http://127.0.0.1:${port}/`;
  fs.mkdirSync(p.dataDir, { recursive: true });
  fs.mkdirSync(p.chromeProfile, { recursive: true });
  fs.mkdirSync(p.artifacts, { recursive: true });

  const serverLog = path.join(p.runDir, 'server.log');
  const serverOut = fs.openSync(serverLog, 'a');
  const server = spawn(process.execPath, [path.join(ROOT, 'server', 'server.js')], {
    cwd: ROOT,
    env: {
      ...process.env,
      SLIPBOOK_DATA: p.dataDir,
      SLIPBOOK_PORT: String(port),
      SLIPBOOK_HOST: '127.0.0.1',
      SLIPBOOK_INVITE: INVITE,
      SLIPBOOK_NO_TLS: '1',
    },
    detached: true,
    stdio: ['ignore', serverOut, serverOut],
    windowsHide: true,
  });
  server.unref();
  fs.closeSync(serverOut);

  let chromeProc = null;
  const chromeLog = path.join(p.runDir, 'chrome.log');
  try {
    await waitServerReady(appUrl);
    const chromeOut = fs.openSync(chromeLog, 'a');
    chromeProc = spawn(chrome, [
      '--headless=new', '--disable-gpu', '--no-first-run', '--no-default-browser-check',
      '--remote-debugging-port=' + cdpPort, '--remote-allow-origins=*',
      '--user-data-dir=' + p.chromeProfile, '--window-size=' + viewport.width + ',' + viewport.height, appUrl,
    ], { detached: true, stdio: ['ignore', chromeOut, chromeOut], windowsHide: true });
    chromeProc.unref();
    fs.closeSync(chromeOut);

    const state = {
      runId, root: ROOT, appUrl, port, cdpPort,
      dataDir: p.dataDir, chromeProfile: p.chromeProfile,
      runDir: p.runDir, artifacts: p.artifacts, scratch: p.scratch,
      chromePath: chrome, invite: INVITE, viewport,
      serverPid: server.pid, chromePid: chromeProc.pid,
      startedAt: new Date().toISOString(),
    };
    const androidInfo = inspectAndroidDevice({ adb: args.adb, serial: args.serial });
    const android = safeAndroidState(androidInfo);
    if (android) state.android = android;
    await findPageTarget(state);
    await withPage(state, async (page) => {
      const ok = await page.waitFor(`!!document.querySelector('#view .top')`, 12000);
      if (!ok) throw new Error('SlipBook page did not become usable');
    });
    writeJson(p.statePath, state);
    writeJson(LATEST, { runId });
    console.log('LAUNCHED ' + runId);
    console.log('app: ' + appUrl);
    console.log('run dir: ' + p.runDir);
    console.log('artifacts: ' + p.artifacts);
    console.log('server pid: ' + server.pid + ' | chrome pid: ' + chromeProc.pid);
    console.log('viewport: ' + viewport.width + 'x' + viewport.height + '@' + viewport.dpr + (viewport.mobile ? ' (mobile)' : ' (desktop)'));
    console.log('android: ' + (android ? android.summary + ' | app ' + (android.app.installed ? android.app.versionName : 'not installed') : 'none/unauthorized'));
    if (android && android.kind === 'tablet') console.log('note: connected Android device is a tablet; it does not prove phone layout. Use the 390x844 web viewport or a phone device/AVD for phone checks.');
  } catch (e) {
    if (server.pid) stopOwnedPid(server.pid, 'server', { chromeProfile: p.chromeProfile });
    if (chromeProc && chromeProc.pid) stopOwnedPid(chromeProc.pid, 'chrome', { chromeProfile: p.chromeProfile });
    throw new Error(e.message + '\nserver log:\n' + tail(serverLog) + '\nchrome log:\n' + tail(chromeLog));
  }
}

async function doctor() {
  const state = readState(args.run);
  const results = [];
  const serverAlive = processExists(state.serverPid);
  const chromeAlive = processExists(state.chromePid);
  printCheck(results, 'server process alive', serverAlive, 'pid=' + state.serverPid);
  printCheck(results, 'chrome process alive', chromeAlive, 'pid=' + state.chromePid);
  const serverOwner = portOwnerPid(state.port);
  const cdpOwner = portOwnerPid(state.cdpPort);
  printCheck(results, 'server port owned by this run', serverOwner === state.serverPid, `port=${state.port} owner=${serverOwner}`);
  printCheck(results, 'CDP port owned by this run', cdpOwner === state.chromePid, `port=${state.cdpPort} owner=${cdpOwner}`);

  let apiOk = false;
  let htmlOk = false;
  try {
    const r = await fetch(state.appUrl + 'api/v1/auth/status');
    apiOk = r.ok;
    const html = await (await fetch(state.appUrl)).text();
    htmlOk = html.includes('SlipBook') && html.includes('js/app.js');
  } catch (e) {}
  printCheck(results, 'server status endpoint ready', apiOk);
  printCheck(results, 'app HTML served', htmlOk);

  let pageInfo = null;
  try {
    await withPage(state, async (page) => {
      const info = await page.evalJs(`({
        url: location.href,
        title: document.title,
        hasView: !!document.querySelector('#view .top'),
        innerWidth: window.innerWidth,
        innerHeight: window.innerHeight,
        dpr: window.devicePixelRatio,
        mobileBreakpoint: window.matchMedia('(max-width: 640px)').matches,
        text: (document.body.innerText || '').slice(0, 120)
      })`);
      pageInfo = info;
      const vp = state.viewport || DEFAULT_VIEWPORT;
      printCheck(results, 'page reached SlipBook UI', info.hasView && info.title.includes('SlipBook'), info.title);
      printCheck(results, 'page URL matches run', String(info.url || '').startsWith(state.appUrl), info.url);
      printCheck(results, 'viewport matches target', info.innerWidth === vp.width && info.innerHeight === vp.height,
        `actual=${info.innerWidth}x${info.innerHeight}@${info.dpr} target=${vp.width}x${vp.height}@${vp.dpr}`);
      printCheck(results, vp.mobile ? 'mobile layout breakpoint active' : 'desktop layout breakpoint active',
        vp.mobile ? info.mobileBreakpoint === true : info.mobileBreakpoint === false, `max-width:640=${info.mobileBreakpoint}`);
      printCheck(results, 'no uncaught page errors', page.errors.length === 0, page.errors.join(' | '));
    });
  } catch (e) {
    printCheck(results, 'CDP page usable', false, e.message);
  }
  const ok = results.every((r) => r.ok);
  writeJson(path.join(state.artifacts, 'doctor.json'), {
    runId: state.runId,
    checkedAt: new Date().toISOString(),
    ok,
    viewportTarget: state.viewport || DEFAULT_VIEWPORT,
    android: state.android || null,
    results,
    pageInfo,
  });
  if (!ok) process.exitCode = 1;
}

async function driveFeature(feature) {
  const state = readState(args.run);
  const result = { runId: state.runId, feature, startedAt: new Date().toISOString(), ok: false, checks: [], screenshots: [], errors: [] };
  const check = (name, ok, detail = '') => printCheck(result.checks, name, ok, detail);
  let finalPageText = '';
  try {
    await withPage(state, async (page) => {
      if (feature === 'server') {
        await page.click('[data-tab="me"]');
        await page.waitFor(`!!document.querySelector('.me-card[data-act="open-account-settings"]') && document.getElementById('view').innerText.includes('服务器状态')`);
        result.screenshots.push(await page.shot('server-before.png'));
        check('server status entry visible under 我的', await page.evalJs(`!!document.querySelector('[data-act="open-server-status"]')`));
        check('open server status modal', await page.click('[data-act="open-server-status"]') && await page.waitFor(`!document.getElementById('modal').classList.contains('hidden') && document.getElementById('modalBody').innerText.includes('服务器状态') && document.getElementById('modalBody').innerText.includes('在线')`, 10000));
        const firstModal = await page.evalJs(`document.getElementById('modalBody').innerText`);
        // Detect which interface generation this shell renders. Two generations coexist:
        // - main: native/desktop auth page has a legacy #authServer address field; the status
        //   modal has no server-management block.
        // - multi-server: the auth page has no address field; add/switch/connect/remove live
        //   in this modal (#serverNewUrl, [data-act="server-add-connect"], server-switch/remove).
        // Plain web builds hide both entry sets; absence here is expected, not a bug.
        const snapshot = await page.evalJs(`(() => {
          const modal = document.getElementById('modalBody');
          const q = (sel) => !!modal && !!modal.querySelector(sel);
          return {
            nativeShell: !!(window.Native && typeof window.Native.api === 'function'),
            desktopShell: !!(window.__QB_DESKTOP && window.__QB_DESKTOP.desktop),
            serverManage: q('.server-manage'),
            serverNewUrl: q('#serverNewUrl'),
            addConnectButton: q('[data-act="server-add-connect"]'),
            serverSwitch: !!document.querySelector('[data-act="server-switch"]'),
            serverRemove: !!document.querySelector('[data-act="server-remove"]'),
            currentServerLine: !!modal && /当前服务器/.test(modal.innerText)
          };
        })()`);
        const manageEntry = snapshot.serverManage || snapshot.serverNewUrl || snapshot.addConnectButton || snapshot.serverSwitch;
        const editableShell = snapshot.nativeShell || snapshot.desktopShell;
        const interfaceKind = manageEntry ? 'multi-server' : (editableShell ? 'main-native' : 'web-hidden');
        check('server status shows version and actions', /服务器版本/.test(firstModal) && /v\d/.test(firstModal) && /重新检查/.test(firstModal), firstModal);
        if (interfaceKind === 'multi-server') {
          check('multi-server server management entry renders in modal', snapshot.serverNewUrl && snapshot.addConnectButton, JSON.stringify(snapshot));
        } else {
          check('server-management block hidden by this shell (expected for interface)', !manageEntry, JSON.stringify(snapshot));
        }
        result.screenshots.push(await page.shot('server-modal.png'));
        const beforeCalls = page.healthCalls();
        const refreshClicked = await page.click('[data-act="server-status-refresh"]');
        let refreshed = '';
        let refreshOk = false;
        for (let i = 0; i < 60; i++) {
          const stillOpen = await page.evalJs(`!document.getElementById('modal').classList.contains('hidden')`);
          const text = await page.evalJs(`document.getElementById('modalBody').innerText`);
          if (page.healthCalls() > beforeCalls && stillOpen && /在线/.test(text) && /重新检查/.test(text)) {
            refreshed = text;
            refreshOk = true;
            break;
          }
          await sleep(150);
        }
        check('refresh requests health again and stays online', refreshClicked && refreshOk, refreshed || ('healthCalls=' + page.healthCalls() + ' before=' + beforeCalls));
        result.screenshots.push(await page.shot('server-refreshed.png'));
        check('close server status modal', await page.click('#modal [data-act="close-modal"]') && await page.waitFor(`document.getElementById('modal').classList.contains('hidden')`, 5000));
        result.detail = { interface: interfaceKind, snapshot, modalText: refreshed || firstModal };
      } else if (feature === 'files') {
        await page.click('[data-tab="files"]');
        await page.waitFor(`!!document.querySelector('[data-act="new-paper"]') && document.getElementById('view').innerText.includes('资料')`);
        result.screenshots.push(await page.shot('files-before.png'));
        check('open new paper editor', await page.click('[data-act="new-paper"]') && await page.waitFor(`!!document.querySelector('#paperName')`));
        check('switch to text mode', await page.click('[data-act="paper-kind"][data-kind="text"]') && await page.waitFor(`!!document.querySelector('#paperText') && !document.getElementById('paperTextBox').classList.contains('hidden')`));
        const name = '验证资料 ' + state.runId;
        const text = '验证文本内容：' + state.runId;
        check('fill title and text', await page.setValue('#paperName', name) && await page.setValue('#paperText', text));
        check('save paper', await page.click('[data-act="save-paper"]') && await page.waitFor(`document.getElementById('view').innerText.includes(${JSON.stringify(name)})`, 15000), 'waiting for saved card');
        result.screenshots.push(await page.shot('files-after.png'));
        await page.reload();
        check('saved paper persists after reload', await page.waitFor(`document.getElementById('view').innerText.includes(${JSON.stringify(name)})`, 8000));
        const storage = await page.evalJs(`(() => {
          const raw = localStorage.getItem('qb.local.v1');
          try {
            const db = JSON.parse(raw || '{}');
            return { hasLocal: !!raw, files: (db.filesCache || db.files || []).map((f) => f.name), records: (db.records || []).length };
          } catch (e) { return { hasLocal: !!raw, parseError: e.message }; }
        })()`);
        check('local storage holds the saved paper', Array.isArray(storage.files) && storage.files.includes(name), JSON.stringify(storage));
        result.detail = { name, text, storage };
      } else if (feature === 'records') {
        await page.click('[data-tab="records"]');
        await page.waitFor(`!!document.querySelector('[data-act="new-record"]') && document.getElementById('view').innerText.includes('记录')`);
        result.screenshots.push(await page.shot('records-before.png'));
        check('open new record editor', await page.click('[data-act="new-record"]') && await page.waitFor(`!!document.querySelector('#recordText')`));
        const title = '验证记录 ' + state.runId;
        const content = '记录内容：' + state.runId + '，用于确认保存后仍然存在。';
        check('fill record', await page.setValue('#recordTitle', title) && await page.setValue('#recordText', content));
        check('save record', await page.click('[data-act="save-record"]') && await page.waitFor(`document.getElementById('view').innerText.includes(${JSON.stringify(content)})`, 10000));
        result.screenshots.push(await page.shot('records-after.png'));
        await page.reload();
        await page.click('[data-tab="records"]');
        check('saved record persists after reload', await page.waitFor(`!!document.querySelector('[data-act="new-record"]') && document.getElementById('view').innerText.includes(${JSON.stringify(content)})`, 8000));
        const storage = await page.evalJs(`(() => {
          const raw = localStorage.getItem('qb.local.v1');
          try {
            const db = JSON.parse(raw || '{}');
            return { hasLocal: !!raw, records: (db.records || []).map((r) => r.title), files: (db.filesCache || db.files || []).length };
          } catch (e) { return { hasLocal: !!raw, parseError: e.message }; }
        })()`);
        check('local storage holds the saved record', Array.isArray(storage.records) && storage.records.includes(title), JSON.stringify(storage));
        result.detail = { title, content, storage };
      } else if (feature === 'account') {
        await page.click('[data-tab="me"]');
        await page.waitFor(`!!document.querySelector('.me-card[data-act="open-account-settings"]')`);
        check('open account settings', await page.click('.me-card[data-act="open-account-settings"]') && await page.waitFor(`document.getElementById('view').innerText.includes('账号设置')`));
        result.screenshots.push(await page.shot('account-settings.png'));
        check('open login or register page', await page.click('[data-act="open-auth"]') && await page.waitFor(`!!document.querySelector('#authName')`));
        check('switch to register mode', await page.click('[data-act="auth-mode"][data-mode="register"]') && await page.waitFor(`!!document.querySelector('#authPassword2') && !!document.querySelector('#authInvite')`));
        const name = 'verify' + Date.now().toString(36).slice(-6);
        const password = 'Verify12345';
        const filled = await page.setValue('#authName', name)
          && await page.setValue('#authPassword', password)
          && await page.setValue('#authPassword2', password)
          && await page.setValue('#authInvite', state.invite);
        check('fill register form', filled);
        check('submit registration', await page.click('[data-act="auth-submit"]') && await page.waitFor(`(() => { try { const a = JSON.parse(localStorage.getItem('qb.auth') || 'null'); return !!(a && a.user && a.user.name === ${JSON.stringify(name)}); } catch (e) { return false; } })()`, 12000));
        await page.waitFor(`!!document.querySelector('#sideUserName')`, 5000);
        const auth = await page.evalJs(`(() => { try { const a = JSON.parse(localStorage.getItem('qb.auth') || 'null'); return { loggedIn: !!a, name: a && a.user && a.user.name }; } catch (e) { return { error: e.message }; } })()`);
        check('account session is stored', auth.loggedIn && auth.name === name, JSON.stringify(auth));
        result.screenshots.push(await page.shot('account-after.png'));
        result.detail = { name, auth };
      } else {
        throw new Error('unknown feature: ' + feature + ' (available: server, files, records, account)');
      }
      result.errors = page.errors.slice();
      check('no uncaught page errors', result.errors.length === 0, result.errors.join(' | '));
      const vp = state.viewport || DEFAULT_VIEWPORT;
      const actualVp = await page.evalJs(`({ width: window.innerWidth, height: window.innerHeight })`);
      check('viewport stayed at target', actualVp.width === vp.width && actualVp.height === vp.height, `${actualVp.width}x${actualVp.height} target=${vp.width}x${vp.height}`);
      finalPageText = String(await page.body().catch(() => ''));
    });
    result.ok = result.checks.length > 0 && result.checks.every((c) => c.ok);
    result.finishedAt = new Date().toISOString();
    writeJson(path.join(state.artifacts, feature + '.json'), result);
    fs.writeFileSync(path.join(state.artifacts, feature + '.txt'), finalPageText);
  } catch (e) {
    result.errors.push(e.message);
    check('drive completed without exception', false, e.message);
    result.finishedAt = new Date().toISOString();
    writeJson(path.join(state.artifacts, feature + '.json'), result);
  }
  if (!result.ok) process.exitCode = 1;
}

async function cleanup() {
  const state = readState(args.run);
  const stopped = {
    server: stopOwnedPid(state.serverPid, 'server', state),
    chrome: stopOwnedPid(state.chromePid, 'chrome', state),
  };
  await sleep(300);
  let scratchRemoved = false;
  if (fs.existsSync(state.scratch)) {
    const resolved = path.resolve(state.scratch);
    const allowed = path.resolve(path.join(BASE_DIR, state.runId, 'scratch'));
    if (resolved !== allowed) throw new Error('refusing to remove unexpected scratch path: ' + resolved);
    fs.rmSync(resolved, { recursive: true, force: true });
    scratchRemoved = !fs.existsSync(resolved);
  }
  const evidence = {
    runId: state.runId,
    cleanedAt: new Date().toISOString(),
    stopped,
    scratchRemoved,
    artifacts: state.artifacts,
    artifactsExist: fs.existsSync(state.artifacts),
  };
  writeJson(state.statePath, { ...state, cleaned: true, cleanedAt: evidence.cleanedAt, cleanup: evidence });
  writeJson(path.join(state.artifacts, 'cleanup.json'), evidence);
  console.log('CLEANUP ' + JSON.stringify(evidence));
  if (!evidence.artifactsExist) process.exitCode = 1;
}

async function deviceInfo() {
  const info = inspectAndroidDevice({ adb: args.adb, serial: args.serial });
  const evidence = { checkedAt: new Date().toISOString(), ...info };
  writeJson(path.join(BASE_DIR, 'device.json'), evidence);
  if (args.run) {
    try { writeJson(path.join(pathsFor(args.run).artifacts, 'device.json'), evidence); } catch (e) {}
  }
  if (!info.ok) {
    console.log('ANDROID ' + info.error);
    process.exitCode = 1;
    return;
  }
  console.log('ANDROID ' + info.summary);
  console.log('classification: ' + info.kind + ' | isPhone=' + info.isPhone + ' | phone layout proven=' + info.isPhone);
  console.log('app: ' + (info.app.installed ? info.app.versionName + ' (' + info.app.versionCode + ')' : 'not installed'));
  if (info.screen.overridePixels || info.screen.overrideDensity) {
    console.log('override active: size=' + JSON.stringify(info.screen.overridePixels) + ' density=' + info.screen.overrideDensity + ' | restore with wm size reset / wm density reset');
  }
  if (!info.isPhone) {
    console.log('note: connected device is a ' + info.kind + ', not a phone; do not claim phone-layout proof from it. Use the 390x844 web viewport or a phone device/AVD for phone layout checks.');
  }
}

async function genericPageAction() {
  const state = readState(args.run);
  if (command === 'text') {
    await withPage(state, async (page) => console.log(await page.body()));
  } else if (command === 'shot') {
    const name = args._[1] || 'shot-' + Date.now() + '.png';
    await withPage(state, async (page) => console.log(await page.shot(name)));
  } else if (command === 'click') {
    const selector = args._[1];
    if (!selector) throw new Error('usage: click <selector>');
    await withPage(state, async (page) => console.log(await page.click(selector)));
  } else if (command === 'eval') {
    const expression = args._[1];
    if (!expression) throw new Error('usage: eval <js-expression>');
    await withPage(state, async (page) => console.log(JSON.stringify(await page.evalJs(expression), null, 2)));
  }
}

async function main() {
  if (command === 'start') return start();
  if (command === 'doctor') return doctor();
  if (command === 'drive') {
    const feature = args._[1];
    if (!feature) throw new Error('usage: drive <server|files|records|account>');
    return driveFeature(feature);
  }
  if (command === 'cleanup') return cleanup();
  if (command === 'device') return deviceInfo();
  if (['text', 'shot', 'click', 'eval'].includes(command)) return genericPageAction();
  console.log('Usage: node .agents/skills/verify-slipbook/scripts/verify.mjs <start|doctor|drive|device|text|shot|click|eval|cleanup> [options]');
  console.log('  start [--run <id>] [--port 18740] [--cdp-port 19440] [--viewport phone|desktop|WIDTHxHEIGHT] [--chrome <path>]');
  console.log('  doctor [--run <id>]');
  console.log('  drive server|files|records|account [--run <id>]');
  console.log('  device [--serial <serial>] [--adb <path>] [--run <id>]');
  console.log('  text|shot|click|eval ... [--run <id>]');
  console.log('  cleanup [--run <id>]');
}

main().catch((e) => { fail(e.message); });