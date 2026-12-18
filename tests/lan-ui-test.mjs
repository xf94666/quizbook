// 局域网同步 UI 端到端：两个真实对端服务 + 两个浏览器页面
// A（这台电脑）主动配对 → B（平板测试）确认 → A 拉取记录+资料（含双方确认、预览）
// 跑法：node tests\lan-ui-test.mjs
import { spawn } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import os from 'node:os';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');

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
const PA = 8860;
const PB = 8861;
const CA = 9231;
const CB = 9232;
const outDir = path.dirname(fileURLToPath(import.meta.url));
const dataA = fs.mkdtempSync(path.join(os.tmpdir(), 'qb-ui-a-'));
const dataB = fs.mkdtempSync(path.join(os.tmpdir(), 'qb-ui-b-'));
const userA = path.join(outDir, 'chrome-lan-a-' + Date.now());
const userB = path.join(outDir, 'chrome-lan-b-' + Date.now());
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

const checks = [];
function check(name, ok, extra = '') {
  checks.push([name, !!ok, extra]);
  console.log((ok ? 'PASS ' : 'FAIL ') + name + (extra ? ' :: ' + extra : ''));
}

const hosts = [PA, PB].map((port, i) => spawn(process.execPath, [path.join(ROOT, 'tools', 'lan-host.mjs'), String(port)], {
  env: { ...process.env, QB_DATA: i === 0 ? dataA : dataB },
  stdio: ['ignore', 'pipe', 'pipe'],
}));

async function waitHost(port) {
  for (let i = 0; i < 80; i++) {
    try {
      const r = await fetch('http://127.0.0.1:' + port + '/qb/info');
      if (r.ok) return await r.json();
    } catch (e) {}
    await sleep(150);
  }
  throw new Error('服务没起来 ' + port);
}
const infoA = await waitHost(PA);
const infoB = await waitHost(PB);
// 配对码只在各自的本机页面接口里（/qb/info 对外不暴露）
async function hostInfo(port) {
  return await (await fetch('http://127.0.0.1:' + port + '/host/info')).json();
}
const selfA = await hostInfo(PA);

// B 上先放 2 条记录 + 1 份资料 + 改名，模拟“平板”上已有的数据
async function postB(pathname, body) {
  const res = await fetch('http://127.0.0.1:' + PB + pathname, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(body),
  });
  return await res.json();
}
await postB('/host/store', {
  records: [
    { id: 'p-r1', title: '高数期末', category: 'Study', content: '极限的定义与洛必达法则', updatedAt: '2026-12-11T10:00:00Z' },
    { id: 'p-r2', title: '线代复习', category: 'Study', content: '矩阵的秩、线性相关与基础解系', updatedAt: '2026-12-12T09:30:00Z' },
  ],
  categories: [{ name: 'Study' }],
});
await postB('/host/file', {
  id: 'p-f1', name: '线代笔记.txt', ext: '.txt', mime: 'text/plain', category: 'Study',
  data: Buffer.from('线性代数笔记：矩阵的秩与线性相关').toString('base64'),
});
await postB('/host/code', { name: '平板测试' });
const infoB2 = await (await fetch('http://127.0.0.1:' + PB + '/qb/info')).json();
const selfB = await hostInfo(PB);
check('B 端准备好数据（2 记录 1 资料）', infoB2.records === 2 && infoB2.files === 1, infoB2.records + ' / ' + infoB2.files);
check('B 端改名成功', infoB2.name === '平板测试', infoB2.name);

const chromeA = spawn(CHROME, [
  '--headless=new', '--disable-gpu', '--no-first-run', '--no-default-browser-check',
  '--remote-debugging-port=' + CA, '--remote-allow-origins=*',
  '--user-data-dir=' + userA, '--window-size=390,844', 'http://127.0.0.1:' + PA + '/',
], { stdio: 'ignore' });
const chromeB = spawn(CHROME, [
  '--headless=new', '--disable-gpu', '--no-first-run', '--no-default-browser-check',
  '--remote-debugging-port=' + CB, '--remote-allow-origins=*',
  '--user-data-dir=' + userB, '--window-size=390,844', 'http://127.0.0.1:' + PB + '/',
], { stdio: 'ignore' });

async function pageOf(cdpPort) {
  for (let i = 0; i < 80; i++) {
    try {
      const list = await (await fetch('http://127.0.0.1:' + cdpPort + '/json/list')).json();
      const page = list.find((x) => x.type === 'page' && x.webSocketDebuggerUrl);
      if (page) return page;
    } catch (e) {}
    await sleep(250);
  }
  throw new Error('没找到页面 ' + cdpPort);
}

async function client(cdpPort, tag) {
  const page = await pageOf(cdpPort);
  const ws = new WebSocket(page.webSocketDebuggerUrl);
  await new Promise((res, rej) => { ws.onopen = res; ws.onerror = rej; });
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
      throw new Error((d.exception && (d.exception.description || d.exception.value)) || d.text || 'eval failed');
    }
    return r.result && r.result.value;
  };
  await send('Runtime.enable');
  await send('Page.enable');
  await send('Emulation.setDeviceMetricsOverride', { width: 390, height: 844, deviceScaleFactor: 1, mobile: true });
  return {
    tag, errors, eval: evalJs,
    send,
    click: (sel) => evalJs(`(() => { const el = document.querySelector(${JSON.stringify(sel)}); if (!el) return false; el.click(); return true; })()`),
    modal: () => evalJs(`(() => { const m = document.getElementById('modal'); return m && !m.classList.contains('hidden') ? document.getElementById('modalBody').innerText : ''; })()`),
    body: () => evalJs('document.body.innerText'),
    shot: async (name) => {
      const r = await send('Page.captureScreenshot', { format: 'png' });
      fs.writeFileSync(path.join(outDir, name), Buffer.from(r.data, 'base64'));
    },
  };
}

const A = await client(CA, 'A');
const B = await client(CB, 'B');
await sleep(1600);

// 打开两边的同步页
await A.click('[data-tab="me"]');
await sleep(300);
await A.click('[data-act="open-lan"]');
await sleep(800);
await B.click('[data-tab="me"]');
await sleep(300);
await B.click('[data-act="open-lan"]');
await sleep(1200);

// A 在账号设置里给本机账号起个名，局域网里对方应该看到这个名字
await A.click('[data-tab="me"]');
await sleep(300);
await A.click('[data-act="open-account-settings"]');
await sleep(250);
await A.click('[data-act="account-rename"]');
await sleep(300);
await A.eval(`(() => { document.getElementById('accountNameInput').value = '小王的题库'; return true; })()`);
await A.click('[data-act="account-rename-save"]');
await sleep(500);
await A.click('[data-act="account-settings-back"]');
await sleep(250);

// 打开两边的同步页
await A.click('[data-act="open-lan"]');
await sleep(900);
await B.click('[data-tab="me"]');
await sleep(300);
await B.click('[data-act="open-lan"]');
await sleep(1200);

const aHome = await A.modal();
check('A 打开同步页', aHome.includes('局域网同步') && aHome.includes('本机') && aHome.includes('附近设备'), aHome.slice(0, 80));
check('A 主页只有本机和附近设备两块', !aHome.includes('添加设备') && !aHome.includes('待确认的配对') && !aHome.includes('已配对设备'), aHome.replace(/\n/g, ' | ').slice(0, 200));
check('A 显示服务已开启（服务由电脑端程序提供）', aHome.includes('正在被发现'), aHome.replace(/\n/g, ' | ').slice(0, 120));
check('A 显示本机地址', /:8860/.test(aHome) && /192\.168\./.test(aHome), aHome.replace(/\n/g, ' | ').slice(0, 160));
check('A 有配对码（6 位）', new RegExp(selfA.code).test(aHome));
check('同步页里能看到自己的账户名', aHome.includes('小王的题库'), aHome.replace(/\n/g, ' | ').slice(0, 120));
const bHome = await B.modal();
check('B 打开同步页并显示自己的配对码', bHome.includes('局域网同步') && bHome.includes(selfB.code));

// 点「手动输入地址」→ 进入这台设备的面板
await A.click('[data-act="lan-manual-addr"]');
await sleep(300);
await A.eval(`(() => { const el = document.getElementById('lanAddr'); if (!el) return false; el.value = '127.0.0.1:${PB}'; return true; })()`);
await A.click('[data-act="lan-manual-go"]');
let aPick = '';
for (let i = 0; i < 25; i++) {
  aPick = await A.modal();
  if (aPick.includes('连接到「平板测试」')) break;
  await sleep(300);
}
check('点设备后进入发送方式面板', aPick.includes('从它接收') && aPick.includes('发送给它'), aPick.replace(/\n/g, ' | ').slice(0, 180));

// 连接方式二选一：输了码就用码；不想给码就请对方点确认
await A.click('[data-act="lan-pick-way"][data-way="confirm"]');
await sleep(300);
const aMode = await A.eval(`(() => ({
  noCodeInput: !document.getElementById('lanCodeInput'),
  btn: [...document.querySelectorAll('[data-act="lan-pick-go"]')].map((b) => b.textContent.trim()).join('|'),
  tip: [...document.querySelectorAll('.lan-seg-note')].map((n) => n.textContent.trim()).join('|'),
}))()`);
check('切到“不用码”后不显示配对码输入框', aMode.noCodeInput === true, aMode);
check('按钮改成“等对方确认”', aMode.btn.indexOf('等对方确认') >= 0, aMode);
await A.click('[data-act="lan-pick-way"][data-way="code"]');
await sleep(300);
const aBack = await A.eval(`(() => ({ hasCode: !!document.getElementById('lanCodeInput'), btn: [...document.querySelectorAll('[data-act="lan-pick-go"]')].map((b) => b.textContent.trim()).join('|') }))()`);
check('切回“用配对码”后配对码输入框回来', aBack.hasCode === true && aBack.btn.indexOf('下一步') >= 0, aBack);

// A 填 B 的配对码，点下一步：先配对（等对方接受），配好自动进内容页
await A.eval(`(() => { document.getElementById('lanCodeInput').value = '${selfB.code}'; return true; })()`);
await A.click('[data-act="lan-pick-go"]');
await sleep(1500);
const aWait = await A.modal();
check('A 进入等待对方确认', aWait.includes('等对方') || aWait.includes('配对'), aWait.replace(/\n/g, ' | ').slice(0, 100));

let bSeen = '';
for (let i = 0; i < 25; i++) {
  bSeen = await B.modal();
  if (bSeen.includes('想和本机配对')) break;
  await sleep(400);
}
check('B 自动弹到确认页并收到配对请求', bSeen.includes('想和本机配对'), bSeen.replace(/\n/g, ' | ').slice(0, 120));
check('B 看到请求来自 A', bSeen.includes('这台电脑'), bSeen.replace(/\n/g, ' | ').slice(0, 120));
check('B 看到对方的账户名', bSeen.includes('小王的题库'), bSeen.replace(/\n/g, ' | ').slice(0, 160));
await B.shot('lan-b-pair.png');

await B.click('[data-act="lan-pair-yes"]');
await sleep(1200);
await B.click('[data-act="lan-back-home"]');
await sleep(600);
const bAfter = await B.modal();
check('B 接受后附近设备里出现 A', bAfter.includes('附近设备') && bAfter.includes('这台电脑'), bAfter.replace(/\n/g, ' | ').slice(0, 160));
check('B 的设备行标着已配对', bAfter.includes('已配对'), bAfter.replace(/\n/g, ' | ').slice(0, 160));

// A 配对成功后自动进内容页（已拉对方清单）
let aSync = '';
for (let i = 0; i < 40; i++) {
  aSync = await A.modal();
  if (aSync.includes('预览：2 条记录')) break;
  await sleep(400);
}
check('A 配对成功后直接进内容页', aSync.includes('平板测试'), aSync.replace(/\n/g, ' | ').slice(0, 140));
check('同步面板打开，有方向切换', aSync.includes('从对方拉取') && aSync.includes('推给对方'));
check('预览显示 2 条记录', aSync.includes('2 条记录'), aSync.replace(/\n/g, ' | ').slice(0, 160));
check('资料列表里有对方的文件', aSync.includes('线代笔记.txt'));
check('预览里有前几条内容', aSync.includes('高数期末') || aSync.includes('极限的定义'));
await A.shot('lan-a-sync.png');

// 勾上那份资料再同步：既传记录也传指定文件
await A.click('[data-act="lan-toggle-file"]');
await sleep(300);
const aChecked = await A.modal();
check('勾选文件后预览变成 1 份资料', aChecked.includes('1 份资料'));
await A.shot('lan-a-preview.png');

await A.click('[data-act="lan-start-sync"]');
let aWaiting = '';
for (let i = 0; i < 20; i++) {
  aWaiting = await A.modal();
  if (aWaiting.includes('等它确认')) break;
  await sleep(400);
}
check('A 进入“等对方确认”', aWaiting.includes('等它确认'));

let bPlan = '';
for (let i = 0; i < 30; i++) {
  bPlan = await B.modal();
  if (bPlan.includes('想读写本机数据')) break;
  await sleep(400);
}
check('B 收到同步请求', bPlan.includes('想读写本机数据'), bPlan.replace(/\n/g, ' | ').slice(0, 120));
check('B 看到条数和内容预览', bPlan.includes('2 条记录') && bPlan.includes('1 份资料'), bPlan.replace(/\n/g, ' | ').slice(0, 160));
check('B 的预览里有具体内容', bPlan.includes('高数期末') || bPlan.includes('极限的定义'));
await B.shot('lan-b-plan.png');

await B.click('[data-act="lan-plan-yes"]');

let aDone = '';
for (let i = 0; i < 40; i++) {
  aDone = await A.modal();
  if (aDone.includes('已从')) break;
  await sleep(500);
}
check('A 拿到结果', aDone.includes('已从 平板测试 拉取'), aDone.replace(/\n/g, ' | ').slice(0, 140));
check('结果里有记录数和资料数', aDone.includes('2 条记录') && aDone.includes('1 份资料'));
await A.shot('lan-a-done.png');

// 回到页面里确认数据真的落库了
await A.click('[data-act="lan-back-home"]');
await sleep(300);
await A.eval(`(() => { document.getElementById('modal').classList.add('hidden'); return true; })()`);
await A.click('[data-tab="records"]');
await sleep(600);
const aRecords = await A.body();
check('A 的记录页出现拉来的 2 条', aRecords.includes('高数期末') && aRecords.includes('线代复习'));
await A.click('[data-tab="files"]');
await sleep(800);
const aFiles = await A.body();
check('A 的资料页出现拉来的文件', aFiles.includes('线代笔记.txt'));
await A.shot('lan-a-records.png');

check('A 页面没有 JS 异常', A.errors.length === 0, A.errors.join(' | '));
check('B 页面没有 JS 异常', B.errors.length === 0, B.errors.join(' | '));

const fail = checks.filter((c) => !c[1]);
console.log('\n结果：PASS ' + (checks.length - fail.length) + ' / FAIL ' + fail.length);
for (const c of fail) console.log('  FAIL ' + c[0] + (c[2] ? ' :: ' + c[2] : ''));

for (const h of hosts) h.kill();
chromeA.kill();
chromeB.kill();
fs.rmSync(dataA, { recursive: true, force: true });
fs.rmSync(dataB, { recursive: true, force: true });
process.exit(fail.length ? 1 : 0);
