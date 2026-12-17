// 问题反馈接口回归：登录用户提交、日志脱敏、管理员查看/改状态、完成校验、修复记录、历史搜索、成员无权限。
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
let member2 = '';
try {
  await waitServer();
  const r1 = await api('/api/v1/auth/register', { method: 'POST', body: { name: 'boss', password: 'boss12345', invite: 'TEST123' } });
  boss = r1.json && r1.json.token || '';
  const r2 = await api('/api/v1/auth/register', { method: 'POST', body: { name: 'member1', password: 'member12345', invite: 'TEST123' } });
  member = r2.json && r2.json.token || '';
  const r3 = await api('/api/v1/auth/register', { method: 'POST', body: { name: 'member2', password: 'member12345', invite: 'TEST123' } });
  member2 = r3.json && r3.json.token || '';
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

  const mine = await api('/api/v1/feedback', { token: member });
  check('成员能看到自己的提交记录',
    mine.status === 200 && mine.json.total === 1 && mine.json.items[0].id === id && mine.json.items[0].status === 'new',
    JSON.stringify(mine.json));
  const otherMine = await api('/api/v1/feedback/' + id, { token: member2 });
  check('其他成员看不到这条反馈', otherMine.status === 404, String(otherMine.status));

  const list = await api('/api/v1/admin/feedback', { token: boss });
  check('管理员能看到反馈列表、待受理数和处理中数',
    list.status === 200 && list.json.total === 1 && list.json.unread === 1 && list.json.processing === 0 &&
    list.json.items[0].userName === 'member1' && list.json.items[0].status === 'new',
    JSON.stringify(list.json));

  const detail = await api('/api/v1/admin/feedback/' + id, { token: boss });
  check('管理员能看到完整反馈、日志和空修改项',
    detail.status === 200 && detail.json.feedback.message === '手机上按钮被挡住了' &&
    detail.json.feedback.logs.includes('TypeError') && !detail.json.feedback.logs.includes(secret) &&
    detail.json.feedback.diagnostics.viewport.w === 390 && Array.isArray(detail.json.feedback.updates) && detail.json.feedback.updates.length === 0,
    JSON.stringify(detail.json));

  const bad = await api('/api/v1/admin/feedback/' + id + '/status', { method: 'POST', token: boss, body: { status: 'weird' } });
  check('非法状态被拒绝', bad.status === 400, String(bad.status));
  const processing = await api('/api/v1/admin/feedback/' + id + '/status', { method: 'POST', token: boss, body: { status: 'processing' } });
  check('管理员开始处理成功', processing.status === 200 && processing.json.feedback.status === 'processing', JSON.stringify(processing.json));
  const list2 = await api('/api/v1/admin/feedback', { token: boss });
  check('开始处理后待受理数归零、处理中数加一', list2.json.unread === 0 && list2.json.processing === 1, JSON.stringify(list2.json));

  const memberUpdate = await api('/api/v1/admin/feedback/' + id + '/updates', { method: 'POST', token: member, body: { text: '越权改一下' } });
  check('普通成员不能添加修改项', memberUpdate.status === 403, String(memberUpdate.status));
  const emptyUpdate = await api('/api/v1/admin/feedback/' + id + '/updates', { method: 'POST', token: boss, body: { text: '   ' } });
  check('空修改项被拒绝', emptyUpdate.status === 400, String(emptyUpdate.status));
  const added = await api('/api/v1/admin/feedback/' + id + '/updates', { method: 'POST', token: boss, body: { text: '调整了按钮位置并重新打包' } });
  check('管理员能记录修改项',
    added.status === 200 && added.json.update.text === '调整了按钮位置并重新打包' && added.json.feedback.updates.length === 1,
    JSON.stringify(added.json));
  const mineDetail = await api('/api/v1/feedback/' + id, { token: member });
  check('成员能看到自己的状态和修改项',
    mineDetail.status === 200 && mineDetail.json.feedback.status === 'processing' &&
    mineDetail.json.feedback.updates[0].text === '调整了按钮位置并重新打包',
    JSON.stringify(mineDetail.json));

  // 完成校验：缺原因分析 / 缺修改内容都要 400。
  const doneNoFields = await api('/api/v1/admin/feedback/' + id + '/status', { method: 'POST', token: boss, body: { status: 'done' } });
  check('完成时缺原因分析被拒绝', doneNoFields.status === 400 && /原因分析/.test(doneNoFields.json.error || ''), JSON.stringify(doneNoFields.json));
  const doneOnlyCause = await api('/api/v1/admin/feedback/' + id + '/status', { method: 'POST', token: boss, body: { status: 'done', rootCause: '按钮被底部导航栏遮挡' } });
  check('完成时缺修改内容被拒绝', doneOnlyCause.status === 400 && /修改内容/.test(doneOnlyCause.json.error || ''), JSON.stringify(doneOnlyCause.json));
  const tooLong = await api('/api/v1/admin/feedback/' + id + '/status', {
    method: 'POST', token: boss,
    body: { status: 'done', rootCause: 'A'.repeat(2001), fixSummary: '调整按钮位置' },
  });
  check('原因分析超长被拒绝', tooLong.status === 400 && /原因分析/.test(tooLong.json.error || ''), JSON.stringify(tooLong.json));

  // 带结构化修复记录完成。
  const done = await api('/api/v1/admin/feedback/' + id + '/status', {
    method: 'POST',
    token: boss,
    body: {
      status: 'done',
      rootCause: '按钮被底部导航栏遮挡',
      fixSummary: '下移按钮并加大点击区域',
      verification: '安卓复测点击正常',
      fixedVersion: '0.5.4',
    },
  });
  const fb = done.json && done.json.feedback || {};
  check('带字段标记完成成功', done.status === 200 && fb.status === 'done' && fb.updates.length === 1, JSON.stringify(done.json));
  check('完成记录写入原因/修改内容/验证/版本/时间/完成人',
    fb.rootCause === '按钮被底部导航栏遮挡' && fb.fixSummary === '下移按钮并加大点击区域' &&
    fb.verification === '安卓复测点击正常' && fb.fixedVersion === '0.5.4' &&
    !!fb.resolvedAt && fb.resolvedBy === 'boss',
    JSON.stringify(fb));
  const bundleAfter = fs.readFileSync(bundle, 'utf8');
  check('日志包同步写入修改项和修复记录',
    bundleAfter.includes('调整了按钮位置并重新打包') && bundleAfter.includes('"status": "done"') &&
    bundleAfter.includes('按钮被底部导航栏遮挡') && bundleAfter.includes('下移按钮并加大点击区域') &&
    bundleAfter.includes('0.5.4'));
  const memberDone = await api('/api/v1/feedback/' + id, { token: member });
  check('成员端能看到完成记录字段',
    memberDone.status === 200 && memberDone.json.feedback.rootCause === '按钮被底部导航栏遮挡' &&
    memberDone.json.feedback.fixSummary === '下移按钮并加大点击区域' && memberDone.json.feedback.fixedVersion === '0.5.4',
    JSON.stringify(memberDone.json));

  // 编辑已完成工单的总结：未传字段回退已有值，已传字段更新。
  const edited = await api('/api/v1/admin/feedback/' + id + '/status', {
    method: 'POST',
    token: boss,
    body: { status: 'done', rootCause: '按钮被底部导航栏遮挡（修订）', fixSummary: '下移按钮并加大点击区域（修订）' },
  });
  const fb2 = edited.json && edited.json.feedback || {};
  check('可再次编辑已完成工单的总结',
    edited.status === 200 && fb2.rootCause === '按钮被底部导航栏遮挡（修订）' && fb2.fixSummary === '下移按钮并加大点击区域（修订）' &&
    fb2.verification === '安卓复测点击正常' && fb2.fixedVersion === '0.5.4' && !!fb2.resolvedAt,
    JSON.stringify(fb2));

  // 第二条、第三条工单用于搜索与状态/分类筛选。
  const second = await api('/api/v1/feedback', {
    method: 'POST', token: member,
    body: { message: '斑马在页面上行走的动画卡顿', category: 'feature', page: 'home' },
  });
  const id2 = second.json && second.json.id || '';
  const longLogs = 'A'.repeat(200000) + '\nLAST_MARKER_TOKEN\n{"password":"PW_SECRET123","token":"TOK_SECRET123"}';
  const longSent = await api('/api/v1/feedback', {
    method: 'POST', token: member,
    body: { message: '日志很长', category: 'other', logs: longLogs },
  });
  const id3 = longSent.json && longSent.json.id || '';

  // q 搜索：描述 / 原因 / 修改内容 / 修改项文本。
  const qZebra = await api('/api/v1/admin/feedback?q=' + encodeURIComponent('斑马'), { token: boss });
  check('q 搜索命中描述文本', qZebra.status === 200 && qZebra.json.total === 1 && qZebra.json.items[0].id === id2, JSON.stringify(qZebra.json));
  const qCause = await api('/api/v1/admin/feedback?q=' + encodeURIComponent('底部导航栏遮挡'), { token: boss });
  check('q 搜索命中原因分析', qCause.status === 200 && qCause.json.total === 1 && qCause.json.items[0].id === id, JSON.stringify(qCause.json));
  const qFix = await api('/api/v1/admin/feedback?q=' + encodeURIComponent('点击区域'), { token: boss });
  check('q 搜索命中修改内容', qFix.status === 200 && qFix.json.total === 1 && qFix.json.items[0].id === id, JSON.stringify(qFix.json));
  const qUpdate = await api('/api/v1/admin/feedback?q=' + encodeURIComponent('重新打包'), { token: boss });
  check('q 搜索命中修改项文本', qUpdate.status === 200 && qUpdate.json.total === 1 && qUpdate.json.items[0].id === id, JSON.stringify(qUpdate.json));
  const qEscape = await api('/api/v1/admin/feedback?q=' + encodeURIComponent('100%_off'), { token: boss });
  check('q 搜索转义通配符不报错', qEscape.status === 200 && qEscape.json.total === 0, JSON.stringify(qEscape.json));

  // status / category 筛选；计数永远按全表。
  const stDone = await api('/api/v1/admin/feedback?status=done', { token: boss });
  check('status=done 筛选已完成工单', stDone.status === 200 && stDone.json.total === 1 && stDone.json.done === 1 &&
    stDone.json.items.every((x) => x.status === 'done'), JSON.stringify(stDone.json));
  const stNew = await api('/api/v1/admin/feedback?status=new', { token: boss });
  check('status=new 筛选待受理工单', stNew.status === 200 && stNew.json.total === 2 && stNew.json.unread === 2, JSON.stringify(stNew.json));
  const catFeature = await api('/api/v1/admin/feedback?category=feature', { token: boss });
  check('category 精确筛选', catFeature.status === 200 && catFeature.json.total === 1 && catFeature.json.items[0].id === id2, JSON.stringify(catFeature.json));

  // 历史检索：默认只看已完成；成员无权访问。
  const history = await api('/api/v1/admin/feedback/history', { token: boss });
  check('历史接口只返回已完成工单', history.status === 200 && history.json.total === 1 && history.json.items[0].id === id &&
    history.json.items.every((x) => x.status === 'done'), JSON.stringify(history.json));
  const historyCause = await api('/api/v1/admin/feedback/history?q=' + encodeURIComponent('点击区域'), { token: boss });
  check('历史搜索命中修改内容', historyCause.status === 200 && historyCause.json.total === 1 && historyCause.json.items[0].id === id, JSON.stringify(historyCause.json));
  const historyUpdate = await api('/api/v1/admin/feedback/history?q=' + encodeURIComponent('重新打包'), { token: boss });
  check('历史搜索命中修改项文本', historyUpdate.status === 200 && historyUpdate.json.total === 1, JSON.stringify(historyUpdate.json));
  const historyZebra = await api('/api/v1/admin/feedback/history?q=' + encodeURIComponent('斑马'), { token: boss });
  check('历史搜索不包含未完成工单', historyZebra.status === 200 && historyZebra.json.total === 0, JSON.stringify(historyZebra.json));
  const memberHistory = await api('/api/v1/admin/feedback/history', { token: member });
  check('普通成员不能访问历史接口', memberHistory.status === 403, String(memberHistory.status));

  // 长日志上限与脱敏（第三条工单）。
  const longDetail = id3 ? await api('/api/v1/admin/feedback/' + id3, { token: boss }) : { json: {} };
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
