// 问题反馈界面端到端：成员提交、查看自己的记录，管理员受理、记录修改项并完成。
// 跑法：node tests/feedback-ui-test.mjs
import { spawn, spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const PORT = 8757;
const APP = 'http://127.0.0.1:' + PORT + '/';
const CHROME = 'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe';
const outDir = path.dirname(fileURLToPath(import.meta.url));
const DATA = fs.mkdtempSync(path.join(os.tmpdir(), 'qb-fb-ui-'));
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
async function api(p, opt = {}) {
  const headers = {};
  if (opt.token) headers.Authorization = 'Bearer ' + opt.token;
  if (opt.body != null) headers['Content-Type'] = 'application/json';
  const r = await fetch(APP.replace(/\/$/, '') + p, { method: opt.method || 'GET', headers, body: opt.body == null ? undefined : JSON.stringify(opt.body) });
  const text = await r.text();
  let j = null;
  try { j = JSON.parse(text); } catch (e) {}
  return { status: r.status, json: j, text };
}
const chromes = [];
const profiles = [];
async function openPage(tag, cdpPort, width, height) {
  const profile = path.join(outDir, 'chrome-fb-' + tag + '-' + Date.now());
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
  await send('Page.enable');
  await send('Runtime.enable');
  for (let i = 0; i < 50; i++) {
    if (await evalJs('!!document.querySelector("#view .top")').catch(() => false)) break;
    await sleep(200);
  }
  await sleep(300);
  return {
    tag, evalJs, errors,
    body: () => evalJs('document.body.innerText'),
    click: (sel) => evalJs(`(() => { const el = document.querySelector(${JSON.stringify(sel)}); if (!el) return false; el.click(); return true; })()`),
    shot: async (name) => { const r = await send('Page.captureScreenshot', { format: 'png' }); fs.writeFileSync(path.join(outDir, name), Buffer.from(r.data, 'base64')); },
    login: async (token, user) => {
      await evalJs(`localStorage.setItem('qb.auth', ${JSON.stringify(JSON.stringify({ token, user }))})`);
      await send('Page.reload');
      await sleep(1800);
    },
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
let A = null;
let B = null;
try {
  await waitServer();
  const bossReg = await api('/api/v1/auth/register', { method: 'POST', body: { name: 'boss', password: 'boss12345', invite: 'TEST123' } });
  const memReg = await api('/api/v1/auth/register', { method: 'POST', body: { name: 'mem', password: 'mem12345', invite: 'TEST123' } });
  const boss = bossReg.json || {};
  const mem = memReg.json || {};
  spawnSync(process.execPath, [path.join(ROOT, 'tools', 'admin.mjs'), '--data', DATA, 'role', 'boss', 'admin'], { encoding: 'utf8' });
  if (boss.user) boss.user.role = 'admin';

  A = await openPage('admin', 9253, 1280, 900);
  B = await openPage('member', 9254, 390, 844);
  await A.login(boss.token, boss.user);
  await B.login(mem.token, mem.user);

  await B.click('[data-tab="me"]');
  await sleep(500);
  check('成员「我的」有问题反馈入口', !!await B.evalJs(`!!document.querySelector('[data-act="open-feedback"]')`));
  await B.click('[data-act="open-feedback"]');
  check('点开问题反馈整页并显示新建按钮', await waitFor(B, `!!document.querySelector('[data-act="tickets-new"]') && document.getElementById('view').innerText.includes('问题反馈')`));
  await B.click('[data-act="tickets-new"]');
  check('点开新建反馈弹窗', await waitFor(B, `!!document.querySelector('#fbMessage') && !document.getElementById('modal').classList.contains('hidden')`));
  await B.evalJs(`(() => { document.querySelector('#fbMessage').value = '手机上按钮被挡住了'; document.querySelector('#fbCategory').value = 'ui'; return true; })()`);
  await B.click('[data-act="feedback-submit"]');
  check('提交后提示已提交', await waitFor(B, `/已提交/.test(document.getElementById('toast').innerText)`), await B.body());
  check('自己的提交记录显示待受理', await waitFor(B, `document.getElementById('view').innerText.includes('手机上按钮被挡住了') && document.getElementById('view').innerText.includes('待受理')`), await B.body());
  const list = await api('/api/v1/admin/feedback', { token: boss.token });
  check('服务器收到反馈且带日志', list.status === 200 && list.json.total === 1 && list.json.unread === 1, JSON.stringify(list.json));
  const detail = await api('/api/v1/admin/feedback/' + list.json.items[0].id, { token: boss.token });
  check('自动附带页面切换日志', /页面：/.test(detail.json.feedback.logs || ''), (detail.json.feedback.logs || '').slice(0, 300));

  await B.click('[data-act="tickets-open"]');
  check('成员能查看自己的提交详情', await waitFor(B, `document.getElementById('modal').innerText.includes('手机上按钮被挡住了') && document.getElementById('modal').innerText.includes('待受理')`));
  await B.click('#modal [data-act="close-modal"]');
  await B.click('[data-act="tickets-back"]');
  check('左上角返回到我的页', await waitFor(B, `!!document.querySelector('[data-act="open-feedback"]')`));

  await A.click('[data-tab="me"]');
  await sleep(400);
  await A.click('[data-act="open-admin"]');
  await waitFor(A, `!!document.querySelector('#view .invite-code')`);
  check('管理员整页能看到用户反馈块', await waitFor(A, `document.getElementById('view').innerText.includes('用户反馈') && document.getElementById('view').innerText.includes('手机上按钮被挡住了')`), await A.body());
  check('管理页显示待受理条数', (await A.body()).includes('1 条 · 待受理 1'), await A.body());
  check('打开反馈详情时不是替换掉管理页', await A.evalJs(`document.getElementById('modal').classList.contains('hidden')`));
  await A.click('[data-act="admin-feedback-open"]');
  check('详情弹窗显示完整描述和日志', await waitFor(A, `document.getElementById('modal').innerText.includes('手机上按钮被挡住了') && document.getElementById('modal').innerText.includes('最近运行日志') && document.getElementById('modal').innerText.includes('待受理')`), '');
  await A.click('#modal [data-act="admin-feedback-status"][data-status="processing"]');
  check('管理员开始处理后显示处理中', await waitFor(A, `!document.getElementById('modal').classList.contains('hidden') && document.getElementById('modal').innerText.includes('处理中')`), await A.body());
  await A.evalJs(`(() => { document.querySelector('#fbUpdateText').value = '调整了按钮位置并重新打包'; return true; })()`);
  await A.click('#modal [data-act="admin-feedback-update"]');
  check('添加修改项后弹窗里能看到', await waitFor(A, `document.getElementById('modal').innerText.includes('调整了按钮位置并重新打包') && document.getElementById('modal').innerText.includes('处理中')`), await A.body());

  // 展开完成表单：先只填原因分析，必填校验不应让工单变成完成
  await A.click('#modal [data-act="admin-feedback-resolve-toggle"]');
  check('点击后展开处理总结表单', await waitFor(A, `!document.querySelector('#fbResolveForm').classList.contains('hidden') && !!document.querySelector('#fbRootCause') && !!document.querySelector('#fbFixSummary')`), await A.body());
  await A.evalJs(`(() => { document.querySelector('#fbRootCause').value = '按钮布局与屏幕宽度不匹配，导致按钮被遮挡'; document.querySelector('#fbFixSummary').value = ''; return true; })()`);
  await A.click('#modal [data-act="admin-feedback-resolve"]');
  check('必填项缺失时不会标记完成并提示', await waitFor(A, `/不能为空/.test(document.getElementById('toast').innerText) && document.getElementById('modal').innerText.includes('处理中')`), await A.body());

  // 填全字段提交完成
  await A.evalJs(`(() => {
    document.querySelector('#fbRootCause').value = '按钮布局与屏幕宽度不匹配，导致按钮被遮挡';
    document.querySelector('#fbFixSummary').value = '调整按钮位置并重新打包，适配窄屏';
    document.querySelector('#fbVerification').value = '390px 宽度下复测通过';
    document.querySelector('#fbFixedVersion').value = '0.5.7';
    return true;
  })()`);
  await A.click('#modal [data-act="admin-feedback-resolve"]');
  check('提交后弹窗显示已完成', await waitFor(A, `!document.getElementById('modal').classList.contains('hidden') && document.getElementById('modal').innerText.includes('已完成')`), await A.body());
  check('详情展示处理总结内容', await waitFor(A, `document.getElementById('modal').innerText.includes('按钮布局与屏幕宽度不匹配') && document.getElementById('modal').innerText.includes('调整按钮位置并重新打包') && document.getElementById('modal').innerText.includes('0.5.7')`), await A.body());
  await A.click('#modal [data-act="close-modal"]');
  check('管理页已更新为已完成', await waitFor(A, `document.getElementById('view').innerText.includes('已完成')`), await A.body());
  check('管理页仍是整页而不是弹窗', await A.evalJs(`!!document.querySelector('#view .invite-code')`));

  const after = await api('/api/v1/admin/feedback', { token: boss.token });
  check('服务器状态已变成 done 且保存总结与修改项',
    after.json.items[0].status === 'done' && after.json.unread === 0 && after.json.items[0].updateCount === 1 && after.json.processing === 0 &&
    after.json.items[0].rootCause === '按钮布局与屏幕宽度不匹配，导致按钮被遮挡' && after.json.items[0].fixSummary === '调整按钮位置并重新打包，适配窄屏' &&
    after.json.items[0].fixedVersion === '0.5.7',
    JSON.stringify(after.json));

  // 成员端看到处理结果
  await B.click('[data-act="open-feedback"]');
  await waitFor(B, `document.getElementById('view').innerText.includes('已完成')`);
  await B.click('[data-act="tickets-open"]');
  check('成员能看到处理结果、修改内容和修复版本',
    await waitFor(B, `document.getElementById('modal').innerText.includes('已完成') && document.getElementById('modal').innerText.includes('按钮布局与屏幕宽度不匹配') && document.getElementById('modal').innerText.includes('调整按钮位置并重新打包') && document.getElementById('modal').innerText.includes('0.5.7')`),
    await B.body());
  await B.shot('feedback-member-detail.png');

  // 管理端搜索：关键词 + 状态过滤，重置恢复
  check('管理页显示反馈搜索栏', !!await A.evalJs(`!!document.querySelector('#adminFbSearch') && !!document.querySelector('#adminFbStatus')`));
  await A.evalJs(`(() => { document.querySelector('#adminFbSearch').value = '适配窄屏'; return true; })()`);
  await A.click('[data-act="admin-feedback-search"]');
  check('关键词搜索过滤到目标工单', await waitFor(A, `document.getElementById('view').innerText.includes('适配窄屏') && document.getElementById('view').innerText.includes('已完成')`), await A.body());
  await A.evalJs(`(() => { document.querySelector('#adminFbSearch').value = '不存在的关键词xyz'; return true; })()`);
  await A.click('[data-act="admin-feedback-search"]');
  check('无匹配时提示没有符合条件的反馈', await waitFor(A, `document.getElementById('view').innerText.includes('没有符合条件的反馈')`), await A.body());
  await A.evalJs(`(() => { document.querySelector('#adminFbSearch').value = ''; const s = document.querySelector('#adminFbStatus'); s.value = 'done'; return true; })()`);
  await A.click('[data-act="admin-feedback-search"]');
  check('按已完成状态过滤到目标工单', await waitFor(A, `document.getElementById('view').innerText.includes('手机上按钮被挡住了')`), await A.body());
  await A.click('[data-act="admin-feedback-search-reset"]');
  check('重置后恢复全部工单', await waitFor(A, `document.getElementById('view').innerText.includes('手机上按钮被挡住了') && !document.getElementById('view').innerText.includes('没有符合条件的反馈')`), await A.body());

  check('两个页面都没有 JS 异常', A.errors.length === 0 && B.errors.length === 0, A.errors.concat(B.errors).join(' | '));
} catch (e) {
  check('测试过程未抛异常', false, e && e.stack || String(e));
} finally {
  try { server.kill(); } catch (e) {}
  chromes.forEach((c) => { try { c.kill(); } catch (e) {} });
  await sleep(800);
  profiles.forEach((p) => { try { fs.rmSync(p, { recursive: true, force: true }); } catch (e) {} });
  try { fs.rmSync(DATA, { recursive: true, force: true }); } catch (e) {}
  const bad = checks.filter((x) => !x[1]);
  console.log('\n' + (checks.length - bad.length) + '/' + checks.length + ' passed');
  process.exit(bad.length ? 1 : 0);
}