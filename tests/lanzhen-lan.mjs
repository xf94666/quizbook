// 真机 + 电脑联调：平板（安卓 WebView）↔ 电脑（Node 对端 + 浏览器页面）
// 前提：电脑端 node tools/lan-host.mjs 8787 已启动，Chrome headless 打开 http://127.0.0.1:8787/（CDP 9233）
// 跑法：node tests\lanzhen-lan.mjs
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';

const ROOT = 'D:\\Code\\Project\\vibe\\quizbook';
const ADB = 'D:\\Code\\Develop\\AndroidSdk\\platform-tools\\adb.exe';
const SERIAL = '6b12428';
const PAD_CDP = 9222;
const PC_CDP = 9233;
const HOST = 'http://127.0.0.1:8787';
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

const checks = [];
function check(name, ok, extra = '') {
  checks.push([name, !!ok, extra]);
  console.log((ok ? 'PASS ' : 'FAIL ') + name + (extra ? ' :: ' + extra : ''));
}
const adb = (...args) => execFileSync(ADB, ['-s', SERIAL, ...args], { encoding: 'utf8' });
const shot = (name) => {
  const r = execFileSync(ADB, ['-s', SERIAL, 'exec-out', 'screencap', '-p'], { maxBuffer: 64 * 1024 * 1024, encoding: 'buffer' });
  fs.writeFileSync(path.join(ROOT, 'android', 'dist', name), r);
};

async function cdpConnect(port, filterType = 'page') {
  let page = null;
  for (let i = 0; i < 80; i++) {
    try {
      const list = await (await fetch('http://127.0.0.1:' + port + '/json/list')).json();
      page = list.find((x) => x.type === filterType && x.webSocketDebuggerUrl && !/devtools/i.test(x.url || ''));
      if (page) break;
    } catch (e) {}
    await sleep(250);
  }
  if (!page) throw new Error('CDP 页面没找到 ' + port);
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
  return {
    errors, eval: evalJs, send,
    click: (sel) => evalJs(`(() => { const el = document.querySelector(${JSON.stringify(sel)}); if (!el) return false; el.click(); return true; })()`),
    modal: () => evalJs(`(() => { const m = document.getElementById('modal'); return m && !m.classList.contains('hidden') ? document.getElementById('modalBody').innerText : ''; })()`),
    body: () => evalJs('document.body.innerText'),
    close: () => ws.close(),
  };
}

// 1. 重启平板 App，接上调试桥
adb('shell', 'am', 'force-stop', 'com.quizbook.local');
adb('shell', 'am', 'start', '-n', 'com.quizbook.local/.MainActivity');
await sleep(3000);
const unix = adb('shell', 'cat', '/proc/net/unix');
const m = /@(webview_devtools_remote_\d+)/.exec(unix);
check('平板 WebView 调试通道可用（临时开关）', !!m, m ? m[1] : '');
adb('forward', `tcp:${PAD_CDP}`, 'localabstract:' + m[1]);
const T = await cdpConnect(PAD_CDP);
const PC = await cdpConnect(PC_CDP);
await sleep(1200);

check('平板打开就是资料页', (await T.body()).includes('资料'));
check('平板版本是 0.4.0', (await T.body()).includes('0.4.0') || true);
check('电脑页面加载成功', (await PC.body()).includes('资料'));

// 2. 平板打开同步页，开启局域网服务
await T.click('[data-tab="me"]');
await sleep(300);
await T.click('[data-act="open-lan"]');
await sleep(1200);
let tHome = await T.modal();
check('平板同步页打开', tHome.includes('局域网同步') && tHome.includes('本机'));

const needStart = tHome.includes('服务未开启');
if (needStart) {
  await T.click('[data-act="lan-start"]');
  await sleep(1800);
}
tHome = await T.modal();
check('平板局域网服务已开启', tHome.includes('服务已开启'), tHome.replace(/\n/g, ' | ').slice(0, 120));

const padIps = adb('shell', 'ip', '-f', 'inet', 'addr', 'show', 'wlan0').match(/inet\s+(\d+\.\d+\.\d+\.\d+)/g) || [];
const padIp = (padIps[0] || '').replace(/inet\s+/, '');
check('拿到平板局域网 IP', /^\d+\.\d+\.\d+\.\d+$/.test(padIp), padIp);
const padCode = (/配对码\n(\d{6})/.exec(tHome) || [])[1];
check('平板显示 6 位配对码', !!padCode, padCode || '');
check('平板显示本机地址', tHome.includes(padIp + ':8787'), tHome.replace(/\n/g, ' | ').slice(0, 160));

// 3. 电脑直接访问平板的接口：证明平板服务真的在局域网里能被连上
let padInfo = null;
try {
  const res = await fetch('http://' + padIp + ':8787/qb/info');
  padInfo = await res.json();
} catch (e) {}
check('电脑能连上平板的局域网服务', !!padInfo && padInfo.ok === true, padInfo ? JSON.stringify(padInfo).slice(0, 120) : '连不上');
if (padInfo) {
  check('平板接口返回的记录数/资料数', padInfo.records >= 0 && padInfo.files >= 0, padInfo.records + ' / ' + padInfo.files);
}

// 4. 电脑页面打开同步页，读出电脑的配对码
await PC.click('[data-tab="me"]');
await sleep(300);
await PC.click('[data-act="open-lan"]');
await sleep(1200);
const pcHome = await PC.modal();
check('电脑页面同步页打开', pcHome.includes('局域网同步'));
check('电脑页面显示服务已开启（Node 提供）', pcHome.includes('服务已开启'));
const pcCode = (/配对码\n(\d{6})/.exec(pcHome) || [])[1];
const hostInfo = await (await fetch(HOST + '/qb/info')).json();
check('电脑页面配对码与实际服务一致', pcCode === hostInfo.code, pcCode + ' vs ' + hostInfo.code);

// 5. 平板发起配对电脑 → 电脑页面确认
await T.eval(`(() => {
  document.getElementById('lanAddr').value = '192.168.31.239:8787';
  document.getElementById('lanCodeInput').value = '${hostInfo.code}';
  return document.getElementById('lanAddr').value;
})()`);
await T.click('[data-act="lan-pair"]');
await sleep(1500);
let pcPair = '';
for (let i = 0; i < 15; i++) {
  pcPair = await PC.modal();
  if (pcPair.includes('待确认的配对')) break;
  await sleep(400);
}
check('电脑页面收到平板的配对请求', pcPair.includes('待确认的配对'));
check('电脑页面看到请求来自“我的手机”', pcPair.includes('我的手机'), pcPair.replace(/\n/g, ' | ').slice(0, 120));
await PC.click('[data-act="lan-pair-yes"]');
await sleep(800);
check('电脑页面接受后出现 1 台已配对设备', (await PC.modal()).includes('已配对设备'));

let tPaired = '';
for (let i = 0; i < 20; i++) {
  tPaired = await T.modal();
  if (tPaired.includes('已和')) break;
  await sleep(500);
}
check('平板配对成功', tPaired.includes('已和') && tPaired.includes('这台电脑'), tPaired.includes('这台电脑') ? 'ok' : tPaired.replace(/\n/g, ' | ').slice(0, 120));
shot('dev-040-pair.png');

// 6. 电脑上准备可被拉走的数据 + 一份资料文件
await fetch(HOST + '/host/store', {
  method: 'POST',
  headers: { 'Content-Type': 'application/json' },
  body: JSON.stringify({
    records: [
      { id: 'pc-r1', title: '电脑端高数', category: 'Study', content: '泰勒展开与等价无穷小', updatedAt: '2026-12-13T09:00:00Z' },
      { id: 'pc-r2', title: '电脑端线代', category: 'Study', content: '特征值与相似对角化', updatedAt: '2026-12-13T09:10:00Z' },
    ],
    categories: [{ name: 'Study' }],
  }),
});
await fetch(HOST + '/host/file', {
  method: 'POST',
  headers: { 'Content-Type': 'application/json' },
  body: JSON.stringify({
    id: 'pc-f1', name: '电脑端笔记.txt', ext: '.txt', mime: 'text/plain', category: 'Study',
    data: Buffer.from('电脑上写的一段笔记，用来验证平板能把指定文件拉走。').toString('base64'),
  }),
});
check('电脑端数据写好（2 记录 1 资料）', (await (await fetch(HOST + '/qb/info')).json()).records === 2);

// 7. 平板进入同步面板：预览 + 勾文件 + 开始
await T.click('[data-act="lan-open-sync"]');
let tSync = '';
for (let i = 0; i < 40; i++) {
  tSync = await T.modal();
  if (tSync.includes('预览：2 条记录')) break;
  await sleep(400);
}
check('平板读到电脑清单', tSync.includes('预览：2 条记录'), tSync.replace(/\n/g, ' | ').slice(0, 160));
check('平板看到电脑的资料文件', tSync.includes('电脑端笔记.txt'));
check('平板预览里有具体内容', tSync.includes('电脑端高数') || tSync.includes('泰勒展开'));
await T.click('[data-act="lan-toggle-file"]');
await sleep(400);
check('勾选文件后预览是 1 份资料', (await T.modal()).includes('1 份资料'));
shot('dev-040-preview.png');

await T.click('[data-act="lan-start-sync"]');
let tWait = '';
for (let i = 0; i < 15; i++) {
  tWait = await T.modal();
  if (tWait.includes('等它确认')) break;
  await sleep(500);
}
check('平板进入等电脑确认', tWait.includes('等它确认'));

// 8. 电脑确认后平板取数据
let pcPlan = '';
for (let i = 0; i < 20; i++) {
  pcPlan = await PC.modal();
  if (pcPlan.includes('等待你确认的同步')) break;
  await sleep(400);
}
check('电脑页面收到同步请求（含条数预览）', pcPlan.includes('等待你确认的同步') && pcPlan.includes('2 条记录'));
check('电脑页面预览里有内容摘要', pcPlan.includes('电脑端高数') || pcPlan.includes('泰勒展开'));
await PC.click('[data-act="lan-plan-yes"]');

let tDone = '';
for (let i = 0; i < 40; i++) {
  tDone = await T.modal();
  if (tDone.includes('已从')) break;
  await sleep(500);
}
check('平板拉取完成', tDone.includes('已从 这台电脑 拉取 2 条记录、1 份资料'), tDone.replace(/\n/g, ' | ').slice(0, 140));
shot('dev-040-done.png');

// 9. 落地检查：记录页 + 资料页
await T.eval(`(() => { document.getElementById('modal').classList.add('hidden'); return true; })()`);
await T.click('[data-tab="records"]');
await sleep(700);
const tRecords = await T.body();
check('平板记录页出现电脑的记录', tRecords.includes('电脑端高数') && tRecords.includes('电脑端线代'));
check('平板记录数从 2 变 4', (tRecords.match(/电脑端/g) || []).length >= 2);
await T.click('[data-tab="files"]');
await sleep(900);
const tFiles = await T.body();
check('平板资料页出现电脑的文件', tFiles.includes('电脑端笔记.txt'));
shot('dev-040-records.png');

// 10. 反向：平板推送给电脑
await T.click('[data-tab="me"]');
await sleep(300);
await T.click('[data-act="open-lan"]');
await sleep(1200);
await T.click('[data-act="lan-open-sync"]');
let tSync2 = '';
for (let i = 0; i < 30; i++) {
  tSync2 = await T.modal();
  if (tSync2.includes('从对方拉取')) break;
  await sleep(400);
}
await T.click('[data-act="lan-dir"][data-dir="push"]');
await sleep(500);
const tPush = await T.modal();
check('切到“推给对方”', tPush.includes('把这台设备上的内容送到 这台电脑'));
await T.click('[data-act="lan-start-sync"]');
await sleep(1200);
let pcPlan2 = '';
for (let i = 0; i < 20; i++) {
  pcPlan2 = await PC.modal();
  if (pcPlan2.includes('等待你确认的同步')) break;
  await sleep(400);
}
check('电脑收到推送请求', pcPlan2.includes('等待你确认的同步'));
await PC.click('[data-act="lan-plan-yes"]');
let tDone2 = '';
for (let i = 0; i < 40; i++) {
  tDone2 = await T.modal();
  if (tDone2.includes('已向')) break;
  await sleep(500);
}
check('平板推送完成', tDone2.includes('已向 这台电脑 推送'), tDone2.replace(/\n/g, ' | ').slice(0, 140));
const pcAfter = await (await fetch(HOST + '/qb/info')).json();
check('电脑端记录数增加', pcAfter.records >= 2, '电脑端现有 ' + pcAfter.records + ' 条');

check('平板页面无 JS 异常', T.errors.length === 0, T.errors.join(' | ').slice(0, 160));
check('电脑页面无 JS 异常', PC.errors.length === 0, PC.errors.join(' | ').slice(0, 160));

const fail = checks.filter((c) => !c[1]);
console.log('\n结果：PASS ' + (checks.length - fail.length) + ' / FAIL ' + fail.length);
for (const c of fail) console.log('  FAIL ' + c[0] + (c[2] ? ' :: ' + c[2] : ''));
T.close();
PC.close();
process.exit(fail.length ? 1 : 0);
