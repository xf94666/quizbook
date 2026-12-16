// 问题反馈接口回归：登录用户提交、日志脱敏、管理员查看/改状态、成员无权限。
// 跑法：node tests/feedback-test.mjs
import { spawn, spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const PORT = 8755;
const BASE = 'http://127.0.0.1:' + PORT;
const DATA = fs.mkdtempSync(path.join(os.tmpdir(), 'qb-feedback-'));
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const checks = [];
function check(name, ok, extra = '') {
  checks.push([name, !!ok, extra]);
  console.log((ok ? 'PASS ' : 'FAIL ') + name + (extra ? ' :: ' + extra : ''));
}

const server = spawn(process.execPath, [path.join(ROOT, 'server', 'server.js')], {
  env: { ...process.env, QUIZBOOK_DATA: DATA, QUIZBOOK_PORT: String(PORT), QUIZBOOK_HOST: '127.0.0.1', QUIZBOOK_INVITE: 'TEST123', QUIZBOOK_NO_TLS: '1' },
  stdio: ['ignore', 'pipe', 'pipe'],
});
let log = '';
server.stdout.on('data', (d) => { log += d.toString(); });
server.stderr.on('data', (d) => { log += d.toString(); });

async function waitServer() {
  for (let i = 0; i < 80; i++) {
    try { if ((await fetch(BASE + '/api/v1/auth/status')).ok) return; } catch (e) {}
    await sleep(150);
  }
  throw new Error('server not ready: ' + log);
}

async function api(p, opt = {}) {
  const headers = {};
  if (opt.token) headers.Authorization = 'Bearer ' + opt.token;
  if (opt.body != null) headers['Content-Type'] = 'application/json';
  const r = await fetch(BASE + p, {
    method: opt.method || 'GET',
    headers,
    body: opt.body == null ? undefined : JSON.stringify(opt.body),
  });
  const text = await r.text();
  let j = null;
  try { j = JSON.parse(text); } catch (e) {}
  return { status: r.status, json: j, text };
}

let boss = '';
let member = '';
try {
  await waitServer();
  const r1 = await api('/api/v1/auth/register', { method: 'POST', body: { name: 'boss', password: 'boss12345', invite: 'TEST123' } });
  boss = r1.json && r1.json.token || '';
  const r2 = await api('/api/v1/auth/register', { method: 'POST', body: { name: 'member1', password: 'member12345', invite: 'TEST123' } });
  member = r2.json && r2.json.token || '';
  spawnSync(process.execPath, [path.join(ROOT, 'tools', 'admin.mjs'), '--data', DATA, 'role', 'boss', 'admin'], { encoding: 'utf8' });

  const anon = await api('/api/v1/feedback', { method: 'POST', body: { message: 'x' } });
  check('未登录不能提交反馈', anon.status === 401, String(anon.status));

  const empty = await api('/api/v1/feedback', { method: 'POST', token: member, body: { message: '   ' } });
  check('空描述被拒绝', empty.status === 400, String(empty.status));

  const secret = 'SECRETTOKEN12345';
  const sent = await api('/api/v1/feedback', {
    method: 'POST',
    token: member,
    body: {
      message: '手机上按钮被挡住了',
      category: 'ui',
      page: 'me',
      appVersion: '0.5.3',
      platform: 'Android',
      diagnostics: { viewport: { w: 390, h: 844 }, theme: 'light' },
      logs: '10:00:01 [E] TypeError: x\nAuthorization: Bearer ' + secret + '\n/api/x?token=' + secret,
    },
  });
  check('普通成员可以提交反馈', sent.status === 200 && sent.json && /^fb_/.test(sent.json.id || ''), JSON.stringify(sent.json));
  const id = sent.json && sent.json.id || '';
  const bundle = path.join(DATA, 'feedback', id + '.json');
  check('反馈日志包保存到数据目录', fs.existsSync(bundle));
  const bundleText = fs.existsSync(bundle) ? fs.readFileSync(bundle, 'utf8') : '';
  check('日志包不包含明文 token', !bundleText.includes(secret) && bundleText.includes('[已隐藏]'));

  const memberList = await api('/api/v1/admin/feedback', { token: member });
  check('普通成员不能看反馈列表', memberList.status === 403, String(memberList.status));
  const memberDetail = await api('/api/v1/admin/feedback/' + id, { token: member });
  check('普通成员不能看反馈详情', memberDetail.status === 403, String(memberDetail.status));

  const list = await api('/api/v1/admin/feedback', { token: boss });
  check('管理员能看到反馈列表和未读数',
    list.status === 200 && list.json.total === 1 && list.json.unread === 1 && list.json.items[0].userName === 'member1' && list.json.items[0].status === 'new',
    JSON.stringify(list.json));

  const detail = await api('/api/v1/admin/feedback/' + id, { token: boss });
  check('管理员能看到完整反馈和日志',
    detail.status === 200 && detail.json.feedback.message === '手机上按钮被挡住了' &&
    detail.json.feedback.logs.includes('TypeError') && !detail.json.feedback.logs.includes(secret) &&
    detail.json.feedback.diagnostics.viewport.w === 390,
    JSON.stringify(detail.json));

  const bad = await api('/api/v1/admin/feedback/' + id + '/status', { method: 'POST', token: boss, body: { status: 'weird' } });
  check('非法状态被拒绝', bad.status === 400, String(bad.status));
  const read = await api('/api/v1/admin/feedback/' + id + '/status', { method: 'POST', token: boss, body: { status: 'read' } });
  check('标记已读成功', read.status === 200 && read.json.feedback.status === 'read', JSON.stringify(read.json));
  const list2 = await api('/api/v1/admin/feedback', { token: boss });
  check('已读后未读数归零', list2.json.unread === 0, JSON.stringify(list2.json));
  const done = await api('/api/v1/admin/feedback/' + id + '/status', { method: 'POST', token: boss, body: { status: 'done' } });
  check('标记已处理成功', done.status === 200 && done.json.feedback.status === 'done', JSON.stringify(done.json));

  const longLogs = 'A'.repeat(200000) + '\nLAST_MARKER_TOKEN\n{"password":"PW_SECRET123","token":"TOK_SECRET123"}';
  const longSent = await api('/api/v1/feedback', {
    method: 'POST', token: member,
    body: { message: '日志很长', category: 'other', logs: longLogs },
  });
  const longDetail = longSent.json && longSent.json.id
    ? await api('/api/v1/admin/feedback/' + longSent.json.id, { token: boss }) : { json: {} };
  const longText = (longDetail.json.feedback && longDetail.json.feedback.logs) || '';
  check('反馈日志上限提升到 512 KB 且保留尾部',
    longText.length > 200000 && longText.includes('LAST_MARKER_TOKEN'),
    'len=' + longText.length);
  check('日志脱敏覆盖 JSON 密码与 token',
    !longText.includes('PW_SECRET123') && !longText.includes('TOK_SECRET123') && longText.includes('[已隐藏]'),
    longText.slice(-160));

  const missing = await api('/api/v1/admin/feedback/fb_nope', { token: boss });
  check('不存在的反馈返回 404', missing.status === 404, String(missing.status));
  const anonAdmin = await api('/api/v1/admin/feedback');
  check('未登录不能看管理员反馈接口', anonAdmin.status === 401, String(anonAdmin.status));
} catch (e) {
  check('测试运行没有异常', false, String(e && e.stack || e));
  console.error(log);
} finally {
  try { server.kill(); } catch (e) {}
  await sleep(150);
}

const failed = checks.filter((c) => !c[1]);
console.log('RESULT ' + (failed.length ? 'FAIL' : 'PASS') + ' ' + (checks.length - failed.length) + '/' + checks.length);
process.exit(failed.length ? 1 : 0);