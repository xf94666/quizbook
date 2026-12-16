// 管理员接口的回归：权限、角色调整的边界、邀请码开关，以及 CLI 后门。
// 跑法：node tests/admin-test.mjs
import { spawn, spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const PORT = 8744;
const BASE = 'http://127.0.0.1:' + PORT;
const DATA = fs.mkdtempSync(path.join(os.tmpdir(), 'qb-admin-'));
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
  let j = null;
  const text = await r.text();
  try { j = JSON.parse(text); } catch (e) {}
  return { status: r.status, json: j, text: text };
}

function cli(args) {
  return spawnSync(process.execPath, [path.join(ROOT, 'tools', 'admin.mjs')].concat(args, ['--data', DATA]), { encoding: 'utf8' });
}

async function register(name, extra = {}) {
  return api('/api/v1/auth/register', { method: 'POST', body: Object.assign({ name: name, password: name + '12345' }, extra) });
}

let boss = '';
let amy = '';
try {
  await waitServer();

  const st = await api('/api/v1/auth/status');
  check('新库还没有账号', st.json && st.json.needsSetup === true, JSON.stringify(st.json));
  check('默认注册要邀请码', st.json && st.json.inviteRequired === true, JSON.stringify(st.json));

  const anon = await api('/api/v1/admin/state');
  check('未登录看不到管理数据', anon.status === 401, String(anon.status));

  const r1 = await register('boss', { invite: 'TEST123' });
  boss = r1.json && r1.json.token || '';
  check('第一个账号注册成功', r1.status === 200 && !!boss, String(r1.status));
  check('第一个账号注册也是 member（不做特殊处理）', r1.json && r1.json.user && r1.json.user.role === 'member', JSON.stringify(r1.json && r1.json.user));
  const r1Me = await api('/api/v1/auth/me', { token: boss });
  check('/auth/me 返回 member', r1Me.json && r1Me.json.user && r1Me.json.user.role === 'member', JSON.stringify(r1Me.json && r1Me.json.user));
  let r = await api('/api/v1/admin/state', { token: boss });
  check('没提升前第一个账号也进不了管理接口', r.status === 403, String(r.status));
  const promote = cli(['role', 'boss', 'admin']);
  check('用 CLI 把第一个账号提升为管理员', promote.status === 0, (promote.stdout || promote.stderr).slice(0, 160));
  r = await api('/api/v1/admin/state', { token: boss });
  check('提升后管理接口立刻可用', r.status === 200, String(r.status));

  const r2 = await register('amy', { invite: 'TEST123' });
  amy = r2.json && r2.json.token || '';
  check('之后注册的是普通成员', r2.status === 200 && r2.json.user.role === 'member', JSON.stringify(r2.json && r2.json.user));

  r = await api('/api/v1/admin/state', { token: amy });
  check('普通成员读管理数据被拒', r.status === 403, r.status + ' ' + r.text.slice(0, 120));
  r = await api('/api/v1/admin/role', { token: amy, method: 'POST', body: { userId: 'u2', role: 'admin' } });
  check('普通成员不能给自己提权', r.status === 403, r.status + ' ' + r.text.slice(0, 120));
  r = await api('/api/v1/admin/invite', { token: amy, method: 'POST', body: { required: false } });
  check('普通成员不能关邀请码', r.status === 403, r.status + ' ' + r.text.slice(0, 120));

  r = await api('/api/v1/admin/state', { token: boss });
  const users = (r.json && r.json.users) || [];
  check('管理员能读到账号列表', r.status === 200 && users.length === 2, String(r.status) + ' ' + JSON.stringify(r.json));
  check('列表带角色与是否本人', users.some((u) => u.id === 'u1' && u.role === 'admin' && u.isSelf) &&
    users.some((u) => u.id === 'u2' && u.role === 'member' && !u.isSelf), JSON.stringify(users));
  check('列表不含密码哈希', !/pass_hash|pass_salt|pin_/.test(JSON.stringify(r.json)), JSON.stringify(r.json).slice(0, 200));
  check('首页统计管理员数量', r.json && r.json.admins === 1, JSON.stringify(r.json && r.json.admins));
  check('邀请码和 CLI 看到的一致', r.json && r.json.invite && r.json.invite.code === 'TEST123' && r.json.invite.required === true, JSON.stringify(r.json && r.json.invite));

  r = await api('/api/v1/admin/role', { token: boss, method: 'POST', body: { userId: 'u2', role: 'admin' } });
  check('可以把别人设为管理员', r.status === 200 && r.json.changed === true, r.status + ' ' + r.text.slice(0, 120));
  const amyMe = await api('/api/v1/auth/me', { token: amy });
  check('提权立即生效（不用重新登录）', amyMe.json && amyMe.json.user.role === 'admin', JSON.stringify(amyMe.json && amyMe.json.user));
  r = await api('/api/v1/admin/state', { token: amy });
  check('新管理员马上能进管理接口', r.status === 200, String(r.status));

  r = await api('/api/v1/admin/role', { token: boss, method: 'POST', body: { userId: 'u1', role: 'member' } });
  check('不能降级自己', r.status === 400 && /自己/.test(r.json.error || ''), r.status + ' ' + r.text.slice(0, 120));

  r = await api('/api/v1/admin/role', { token: boss, method: 'POST', body: { userId: 'u2', role: 'member' } });
  check('可以取消别人的管理员', r.status === 200 && r.json.changed === true, r.status + ' ' + r.text.slice(0, 120));
  r = await api('/api/v1/admin/state', { token: amy });
  check('被降级后立刻失去管理权限', r.status === 403, String(r.status));

  r = await api('/api/v1/admin/role', { token: boss, method: 'POST', body: { userId: 'u404', role: 'admin' } });
  check('改不存在的账号返回 404', r.status === 404, r.status + ' ' + r.text.slice(0, 120));
  r = await api('/api/v1/admin/role', { token: boss, method: 'POST', body: { userId: 'u2', role: 'root' } });
  check('非法角色被拒', r.status === 400, r.status + ' ' + r.text.slice(0, 120));
  r = await api('/api/v1/admin/role', { token: boss, method: 'POST', body: { userId: 'u2', role: 'member' } });
  check('重复设置同一角色不报错', r.status === 200 && r.json.changed === false, r.status + ' ' + r.text.slice(0, 120));

  // 邀请码：关掉后随便注册，打开后必须填新的码
  r = await api('/api/v1/admin/invite', { token: boss, method: 'POST', body: { required: false } });
  check('可以关掉邀请码', r.status === 200 && r.json.invite.required === false, r.status + ' ' + r.text.slice(0, 120));
  const st2 = await api('/api/v1/auth/status');
  check('/auth/status 跟着变', st2.json && st2.json.inviteRequired === false, JSON.stringify(st2.json));
  const r3 = await register('carl');
  check('关掉邀请码后不用码也能注册', r3.status === 200 && r3.json.user.role === 'member', r3.status + ' ' + r3.text.slice(0, 120));

  r = await api('/api/v1/admin/invite', { token: boss, method: 'POST', body: { code: 'new-code' } });
  check('邀请码只收字母数字', r.status === 400, r.status + ' ' + r.text.slice(0, 120));
  r = await api('/api/v1/admin/invite', { token: boss, method: 'POST', body: { code: 'ab' } });
  check('邀请码太短被拒', r.status === 400, r.status + ' ' + r.text.slice(0, 120));
  r = await api('/api/v1/admin/invite', { token: boss, method: 'POST', body: { code: 'newcode7' } });
  check('邀请码自动转大写', r.status === 200 && r.json.invite.code === 'NEWCODE7', r.status + ' ' + r.text.slice(0, 120));

  r = await api('/api/v1/admin/invite', { token: boss, method: 'POST', body: {} });
  check('空改动返回 400', r.status === 400, r.status + ' ' + r.text.slice(0, 120));

  r = await api('/api/v1/admin/invite', { token: boss, method: 'POST', body: { required: true } });
  check('可以重新打开邀请码', r.status === 200 && r.json.invite.required === true && r.json.invite.code === 'NEWCODE7', r.status + ' ' + r.text.slice(0, 120));
  const noInvite = await register('dina');
  check('又需要邀请码了', noInvite.status === 403, noInvite.status + ' ' + noInvite.text.slice(0, 120));
  const wrongInvite = await register('dina', { invite: 'NOPE99' });
  check('错的邀请码被拒', wrongInvite.status === 403, wrongInvite.status + ' ' + wrongInvite.text.slice(0, 120));
  const okInvite = await register('dina', { invite: 'newcode7' });
  check('新邀请码（小写输入）能注册', okInvite.status === 200, okInvite.status + ' ' + okInvite.text.slice(0, 120));

  r = await api('/api/v1/admin/invite', { token: boss, method: 'POST', body: { regenerate: true } });
  const regen = r.json && r.json.invite && r.json.invite.code || '';
  check('换一个能生成新码且保持开关', r.status === 200 && regen !== 'NEWCODE7' && /^[A-Z0-9]{6}$/.test(regen) && r.json.invite.required === true, regen + ' ' + (r.json && r.json.invite && r.json.invite.required));
  const staleInvite = await register('erin', { invite: 'NEWCODE7' });
  check('换码后旧码立刻失效', staleInvite.status === 403, staleInvite.status + ' ' + staleInvite.text.slice(0, 120));

  // CLI 后门：管理面板进不去时用
  const status = cli(['status']);
  check('CLI status 能看到账号和角色', status.status === 0 && /boss/.test(status.stdout) && /\[admin\]/.test(status.stdout), (status.stdout || status.stderr).slice(0, 200));
  const roleOut = cli(['role', 'amy', 'admin']);
  check('CLI 能设管理员', roleOut.status === 0 && /amy/.test(roleOut.stdout), (roleOut.stdout || roleOut.stderr).slice(0, 200));
  r = await api('/api/v1/admin/state', { token: amy });
  check('CLI 改完网页端立刻生效', r.status === 200 && r.json.admins === 2, String(r.status) + ' ' + JSON.stringify(r.json && r.json.admins));
  const badCode = cli(['invite-code', '不合法']);
  check('CLI 也套用同一套邀请码规则', badCode.status === 1 && /字母或数字/.test(badCode.stderr), (badCode.stderr || '').slice(0, 160));
} catch (e) {
  check('测试过程未抛异常', false, e && e.stack || String(e));
} finally {
  try { server.kill(); } catch (e) {}
  try { fs.rmSync(DATA, { recursive: true, force: true }); } catch (e) {}
  const bad = checks.filter((x) => !x[1]);
  console.log('\n' + (checks.length - bad.length) + '/' + checks.length + ' passed');
  process.exit(bad.length ? 1 : 0);
}