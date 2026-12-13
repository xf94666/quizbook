// 局域网同步 UI 端到端：两个真实对端服务 + 两个浏览器页面
// A（这台电脑）主动配对 → B（平板测试）确认 → A 拉取记录+资料（含双方确认、预览）
// 跑法：node tests\lan-ui-test.mjs
import { spawn } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import os from 'node:os';
import { fileURLToPath } from 'node:url';

const ROOT = 'D:\\Code\\Project\\vibe\\test';
const CHROME = 'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe';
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

const aHome = await A.modal();
check('A 打开同步页', aHome.includes('局域网同步') && aHome.includes('本机'), aHome.slice(0, 60));
check('A 显示服务已开启（服务由电脑端程序提供）', aHome.includes('服务已开启'));
check('A 显示本机地址', /:8860/.test(aHome) && /192\.168\./.test(aHome), aHome.replace(/\n/g, ' | ').slice(0, 160));
check('A 有配对码（6 位）', new RegExp(selfA.code).test(aHome));
const bHome = await B.modal();
check('B 打开同步页并显示自己的配对码', bHome.includes('局域网同步') && bHome.includes(selfB.code));

// 配对方式二选一：输了码就用码；不想给码就请对方点确认
await A.click('[data-act="lan-pair-mode"][data-mode="confirm"]');
await sleep(300);
const aMode = await A.eval(`(() => ({
  noCodeInput: !document.getElementById('lanCodeInput'),
  btn: [...document.querySelectorAll('[data-act="lan-pair"]')].map((b) => b.textContent.trim()).join('|'),
  tip: [...document.querySelectorAll('.lan-seg-note')].map((n) => n.textContent.trim()).join('|'),
}))()`);
check('切到“请对方确认”后不显示配对码输入框', aMode.noCodeInput === true, aMode);
check('按钮改成“发起配对（等对方确认）”', aMode.btn.indexOf('等对方确认') >= 0, aMode);
await A.click('[data-act="lan-pair-mode"][data-mode="code"]');
await sleep(300);
const aBack = await A.eval(`(() => ({ hasCode: !!document.getElementById('lanCodeInput'), btn: [...document.querySelectorAll('[data-act="lan-pair"]')].map((b) => b.textContent.trim()).join('|') }))()`);
check('切回“用配对码”后配对码输入框回来', aBack.hasCode === true && aBack.btn.indexOf('请求配对') >= 0, aBack);

// A 先给账户起个名，局域网里对方应该看到这个名字
await A.click('[data-act="account-rename"]');
await sleep(300);
await A.eval(`(() => { document.getElementById('accountNameInput').value = '小王的题库'; return true; })()`);
await A.click('[data-act="account-rename-save"]');
await sleep(500);
const aAcc = await A.modal();
check('同步页里能看到自己的账户名', aAcc.includes('小王的题库'), aAcc.replace(/\n/g, ' | ').slice(0, 120));

// A 填 B 的地址和配对码，请求配对
await A.eval(`(() => { document.getElementById('lanAddr').value = '127.0.0.1:${PB}'; document.getElementById('lanCodeInput').value = '${selfB.code}'; return true; })()`);
await A.click('[data-act="lan-pair"]');
await sleep(1500);
const aWait = await A.modal();
check('A 进入等待对方确认', aWait.includes('等对方') || aWait.includes('配对'), aWait.replace(/\n/g, ' | ').slice(0, 100));

let bSeen = '';
for (let i = 0; i < 20; i++) {
  bSeen = await B.modal();
  if (bSeen.includes('待确认的配对')) break;
  await sleep(400);
}
check('B 收到配对请求并显示', bSeen.includes('待确认的配对'));
check('B 看到请求来自 A', bSeen.includes('这台电脑'), bSeen.replace(/\n/g, ' | ').slice(0, 120));
check('B 看到对方的账户名', bSeen.includes('小王的题库'), bSeen.replace(/\n/g, ' | ').slice(0, 160));

await B.click('[data-act="lan-pair-yes"]');
await sleep(1200);
check('B 接受后列表里有 1 台设备', (await B.modal()).includes('已配对设备') && (await B.modal()).includes('这台电脑'));

let aOk = '';
for (let i = 0; i < 25; i++) {
  aOk = await A.modal();
  if (aOk.includes('平板测试')) break;
  await sleep(400);
}
check('A 配对成功，出现“平板测试”', aOk.includes('平板测试'), aOk.replace(/\n/g, ' | ').slice(0, 140));
check('A 显示对方在线', aOk.includes('在线'));
await A.shot('lan-a-paired.png');

// A 进入同步面板，读对方清单
await A.click('[data-act="lan-open-sync"]');
let aSync = '';
for (let i = 0; i < 40; i++) {
  aSync = await A.modal();
  if (aSync.includes('预览：2 条记录')) break;
  await sleep(400);
}
check('同步面板打开，有方向切换', aSync.includes('从对方拉取') && aSync.includes('推给对方'));
check('预览显示 2 条记录', aSync.includes('2 条记录'), aSync.replace(/\n/g, ' | ').slice(0, 160));
check('资料列表里有对方的文件', aSync.includes('线代笔记.txt'));
check('预览里有前几条内容', aSync.includes('高数期末') || aSync.includes('极限的定义'));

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
for (let i = 0; i < 25; i++) {
  bPlan = await B.modal();
  if (bPlan.includes('等待你确认的同步')) break;
  await sleep(400);
}
check('B 收到同步请求', bPlan.includes('等待你确认的同步'));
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
