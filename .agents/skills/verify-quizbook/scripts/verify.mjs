// verify-quizbook helper: launch an isolated QuizBook instance, drive real UI flows, and capture proof.
// Usage: node .agents/skills/verify-quizbook/scripts/verify.mjs <start|doctor|drive|text|shot|click|eval|cleanup> [options]
import { spawn, spawnSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(__dirname, '..', '..', '..', '..');
const BASE_DIR = path.join(ROOT, '.local', 'verify-artifacts', 'quizbook');
const LATEST = path.join(BASE_DIR, 'latest.json');
const DEFAULT_PORT = 18740;
const DEFAULT_CDP_PORT = 19440;
const INVITE = 'VERIFY123';
const DEFAULT_CHROME = process.platform === 'win32'
  ? 'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe'
  : '/usr/bin/google-chrome';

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
      if (r.ok && text.includes('资料与记录')) return true;
      last = 'status=' + r.status + ' hasTitle=' + text.includes('资料与记录');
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
  if (!options.skipReady) {
    const ready = await waitFor(`!!document.querySelector('#view .top')`, 12000);
    if (!ready) throw new Error('page did not reach QuizBook view');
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
  const chrome = path.resolve(String(args.chrome || process.env.QUIZBOOK_VERIFY_CHROME || DEFAULT_CHROME));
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
      QUIZBOOK_DATA: p.dataDir,
      QUIZBOOK_PORT: String(port),
      QUIZBOOK_HOST: '127.0.0.1',
      QUIZBOOK_INVITE: INVITE,
      QUIZBOOK_NO_TLS: '1',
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
      '--user-data-dir=' + p.chromeProfile, '--window-size=1280,900', appUrl,
    ], { detached: true, stdio: ['ignore', chromeOut, chromeOut], windowsHide: true });
    chromeProc.unref();
    fs.closeSync(chromeOut);

    const state = {
      runId, root: ROOT, appUrl, port, cdpPort,
      dataDir: p.dataDir, chromeProfile: p.chromeProfile,
      runDir: p.runDir, artifacts: p.artifacts, scratch: p.scratch,
      chromePath: chrome, invite: INVITE,
      serverPid: server.pid, chromePid: chromeProc.pid,
      startedAt: new Date().toISOString(),
    };
    await findPageTarget(state);
    await withPage(state, async (page) => {
      const ok = await page.waitFor(`!!document.querySelector('#view .top')`, 12000);
      if (!ok) throw new Error('QuizBook page did not become usable');
    });
    writeJson(p.statePath, state);
    writeJson(LATEST, { runId });
    console.log('LAUNCHED ' + runId);
    console.log('app: ' + appUrl);
    console.log('run dir: ' + p.runDir);
    console.log('artifacts: ' + p.artifacts);
    console.log('server pid: ' + server.pid + ' | chrome pid: ' + chromeProc.pid);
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
    htmlOk = html.includes('资料与记录') && html.includes('js/app.js');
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
        text: (document.body.innerText || '').slice(0, 120)
      })`);
      pageInfo = info;
      printCheck(results, 'page reached QuizBook UI', info.hasView && info.title.includes('资料与记录'), info.title);
      printCheck(results, 'page URL matches run', String(info.url || '').startsWith(state.appUrl), info.url);
      printCheck(results, 'no uncaught page errors', page.errors.length === 0, page.errors.join(' | '));
    });
  } catch (e) {
    printCheck(results, 'CDP page usable', false, e.message);
  }
  const ok = results.every((r) => r.ok);
  writeJson(path.join(state.artifacts, 'doctor.json'), { runId: state.runId, checkedAt: new Date().toISOString(), ok, results, pageInfo });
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
        check('server status shows version and actions', /服务器版本/.test(firstModal) && /v\d/.test(firstModal) && /重新检查/.test(firstModal), firstModal);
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
        result.detail = { modalText: refreshed || firstModal };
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
  if (['text', 'shot', 'click', 'eval'].includes(command)) return genericPageAction();
  console.log('Usage: node .agents/skills/verify-quizbook/scripts/verify.mjs <start|doctor|drive|text|shot|click|eval|cleanup> [options]');
  console.log('  start [--run <id>] [--port 18740] [--cdp-port 19440] [--chrome <path>]');
  console.log('  doctor [--run <id>]');
  console.log('  drive server|files|records|account [--run <id>]');
  console.log('  text|shot|click|eval ... [--run <id>]');
  console.log('  cleanup [--run <id>]');
}

main().catch((e) => { fail(e.message); });