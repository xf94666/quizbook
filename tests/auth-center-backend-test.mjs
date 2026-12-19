// 账号中心独立后端回归：注册/登录/me/改密/改名/登出、管理 state/role/invite、会话与互踢、
// 应用隔离、global admin 账号/应用/成员、web_login_enabled=0、限流、旧库迁移。
// 跑法：node tests/auth-center-backend-test.mjs
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { DatabaseSync } from 'node:sqlite';
import { createAuthServer } from '../auth-center/server.mjs';
import { openAuthDb, authDbPath } from '../auth-center/lib/db.js';
import { setRoleByName, createAdminAccount, listSessions } from '../auth-center/lib/auth.js';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const DATA = fs.mkdtempSync(path.join(os.tmpdir(), 'auth-center-be-'));
const PORT = 8765;
const BASE = 'http://127.0.0.1:' + PORT;
const checks = [];

function check(name, ok, extra = '') {
  checks.push([name, !!ok, extra]);
  console.log((ok ? 'PASS ' : 'FAIL ') + name + (extra ? ' :: ' + extra : ''));
}

async function api(p, opt = {}) {
  const headers = {};
  if (opt.token) headers.Authorization = 'Bearer ' + opt.token;
  if (opt.app) headers['X-Auth-App'] = opt.app;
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

let server;
try {
  process.env.QUIZBOOK_INVITE = 'TEST123';
  server = await createAuthServer({ dataDir: DATA, host: '127.0.0.1', port: PORT });

  // ---- 状态与注册/登录 ----
  const st = await api('/api/v1/auth/status');
  check('新库无账号', st.json && st.json.needsSetup === true, JSON.stringify(st.json));
  check('默认要邀请码', st.json && st.json.inviteRequired === true, JSON.stringify(st.json));

  const r1 = await api('/api/v1/auth/register', { method: 'POST', body: { name: 'alice', password: 'alice12345', invite: 'TEST123' } });
  const alice = r1.json && r1.json.token;
  check('注册 alice 成功', r1.status === 200 && !!alice, r1.status + ' ' + r1.text);
  check('注册默认 member', r1.json && r1.json.user && r1.json.user.role === 'member' && r1.json.user.globalRole === 'user', JSON.stringify(r1.json && r1.json.user));

  const r2 = await api('/api/v1/auth/register', { method: 'POST', body: { name: 'bob', password: 'bob123456', invite: 'TEST123' } });
  const bob = r2.json && r2.json.token;
  check('注册 bob 成功', r2.status === 200 && !!bob, r2.status + ' ' + r2.text);

  const dup = await api('/api/v1/auth/register', { method: 'POST', body: { name: 'Alice', password: 'alice12345', invite: 'TEST123' } });
  check('重名 409', dup.status === 409 && /已经存在/.test(dup.json.error), dup.status + ' ' + dup.text);
  const badInvite = await api('/api/v1/auth/register', { method: 'POST', body: { name: 'carl', password: 'carl12345', invite: 'NOPE99' } });
  check('错邀请码 403', badInvite.status === 403 && /邀请码不正确/.test(badInvite.json.error), badInvite.status + ' ' + badInvite.text);

  const meA = await api('/api/v1/auth/me', { token: alice });
  check('/me 返回用户形状', meA.status === 200 && meA.json.user.id === 'u1' && meA.json.user.name === 'alice' &&
    'groupId' in meA.json.user && 'groupName' in meA.json.user && 'globalRole' in meA.json.user, JSON.stringify(meA.json && meA.json.user));

  // 双设备登录
  const loginA2 = await api('/api/v1/auth/login', { method: 'POST', body: { name: 'alice', password: 'alice12345', deviceName: 'phone' } });
  const alice2 = loginA2.json && loginA2.json.token;
  check('alice 第二设备登录成功', loginA2.status === 200 && !!alice2, loginA2.status + ' ' + loginA2.text);

  const sess = await api('/api/v1/sessions', { token: alice });
  check('会话列表含两个设备', sess.status === 200 && sess.json.sessions.length === 2, JSON.stringify(sess.json && sess.json.sessions));
  check('当前会话标记', sess.json.sessions.some((s) => s.current && s.app === 'quizbook'), JSON.stringify(sess.json && sess.json.sessions));

  // ---- 应用隔离 ----
  const vAuth = await api('/api/v1/verify', { method: 'POST', body: { token: alice, app: 'auth' } });
  check('quizbook token 不能验 auth 应用', vAuth.status === 401, vAuth.status + ' ' + vAuth.text);
  const vQb = await api('/api/v1/verify', { method: 'POST', body: { token: alice, app: 'quizbook' } });
  check('quizbook token 验 quizbook 应用通过', vQb.status === 200 && vQb.json.ok === true, JSON.stringify(vQb.json));

  const loginAuth = await api('/api/v1/auth/login', { method: 'POST', body: { name: 'alice', password: 'alice12345', app: 'auth' } });
  const aliceAuth = loginAuth.json && loginAuth.json.token;
  check('auth 应用登录成功', loginAuth.status === 200 && !!aliceAuth, loginAuth.status + ' ' + loginAuth.text);
  check('auth 登录 role 返回 globalRole', loginAuth.json.user.role === 'user', JSON.stringify(loginAuth.json && loginAuth.json.user));
  const vAuthOk = await api('/api/v1/verify', { method: 'POST', body: { token: aliceAuth, app: 'auth' } });
  const vQb2 = await api('/api/v1/verify', { method: 'POST', body: { token: aliceAuth, app: 'quizbook' } });
  check('auth token 只能验 auth', vAuthOk.status === 200 && vQb2.status === 401, vAuthOk.status + ' ' + vQb2.status);
  const authMe = await api('/api/v1/auth/me', { token: aliceAuth });
  check('auth 应用 token 可访问 /auth/me', authMe.status === 200 && authMe.json && authMe.json.user && authMe.json.user.id === 'u1', authMe.status + ' ' + authMe.text.slice(0, 120));
  const authSess = await api('/api/v1/sessions', { token: aliceAuth });
  check('auth 应用 token 可访问 /sessions', authSess.status === 200 && authSess.json && Array.isArray(authSess.json.sessions) && authSess.json.sessions.length >= 1, authSess.status + ' ' + authSess.text.slice(0, 120));

  // ---- 改密 / 改名 ----
  const cp = await api('/api/v1/auth/change-password', { token: bob, method: 'POST', body: { oldPassword: 'bob123456', newPassword: 'bob678901' } });
  check('改密成功', cp.status === 200 && cp.json.user.mustChangePassword === false, cp.status + ' ' + cp.text);
  const cpSame = await api('/api/v1/auth/change-password', { token: bob, method: 'POST', body: { oldPassword: 'bob678901', newPassword: 'bob678901' } });
  check('新密码不能和当前一样', cpSame.status === 400 && /新密码不能和当前密码一样/.test(cpSame.json.error), cpSame.status + ' ' + cpSame.text);
  const cpBad = await api('/api/v1/auth/change-password', { token: bob, method: 'POST', body: { oldPassword: 'wrong-pass', newPassword: 'bob999999' } });
  check('当前密码不正确', cpBad.status === 400 && /当前密码不正确/.test(cpBad.json.error), cpBad.status + ' ' + cpBad.text);

  const cn = await api('/api/v1/auth/change-name', { token: bob, method: 'POST', body: { name: 'robert', password: 'bob678901' } });
  check('改名成功', cn.status === 200 && cn.json.user.name === 'robert', cn.status + ' ' + cn.text);
  const cnSame = await api('/api/v1/auth/change-name', { token: bob, method: 'POST', body: { name: 'robert', password: 'bob678901' } });
  check('新账号和当前账号一样', cnSame.status === 400 && /新账号和当前账号一样/.test(cnSame.json.error), cnSame.status + ' ' + cnSame.text);

  // ---- 管理接口 ----
  const stateAnon = await api('/api/v1/admin/state');
  check('未登录进管理接口 401', stateAnon.status === 401, String(stateAnon.status));
  const stateMember = await api('/api/v1/admin/state', { token: alice });
  check('普通成员进管理接口 403', stateMember.status === 403, stateMember.status + ' ' + stateMember.text);

  setRoleByName(DATA, 'alice', 'admin');
  const state = await api('/api/v1/admin/state', { token: alice });
  check('提升后 state 200', state.status === 200, state.status + ' ' + state.text);
  check('state 含 me/users/admins/invite', state.json && state.json.me.role === 'admin' && Array.isArray(state.json.users) &&
    typeof state.json.admins === 'number' && state.json.invite && state.json.invite.code === 'TEST123', JSON.stringify(state.json));
  check('列表不含密码哈希', !/pass_hash|pass_salt|pin_/.test(JSON.stringify(state.json)), JSON.stringify(state.json).slice(0, 200));
  check('列表带角色与本人标记', state.json.users.some((u) => u.id === 'u1' && u.role === 'admin' && u.isSelf) &&
    state.json.users.some((u) => u.id === 'u2' && u.role === 'member' && !u.isSelf), JSON.stringify(state.json.users));
  const authAdminAcc = await api('/api/v1/admin/accounts', { token: aliceAuth });
  check('auth 应用 token 的全局管理员可访问 admin/accounts', authAdminAcc.status === 200 && Array.isArray(authAdminAcc.json && authAdminAcc.json.accounts), authAdminAcc.status + ' ' + authAdminAcc.text.slice(0, 120));

  const promote = await api('/api/v1/admin/role', { token: alice, method: 'POST', body: { userId: 'u2', role: 'admin' } });
  check('可以把别人设为管理员', promote.status === 200 && promote.json.changed === true, promote.status + ' ' + promote.text);
  const demoteSelf = await api('/api/v1/admin/role', { token: alice, method: 'POST', body: { userId: 'u1', role: 'member' } });
  check('不能改自己角色 400', demoteSelf.status === 400 && /不能改自己的角色/.test(demoteSelf.json.error), demoteSelf.status + ' ' + demoteSelf.text);
  const role404 = await api('/api/v1/admin/role', { token: alice, method: 'POST', body: { userId: 'u404', role: 'admin' } });
  check('不存在账号 404', role404.status === 404 && /没有这个账号/.test(role404.json.error), role404.status + ' ' + role404.text);
  const roleBad = await api('/api/v1/admin/role', { token: alice, method: 'POST', body: { userId: 'u2', role: 'root' } });
  check('非法角色 400', roleBad.status === 400 && /只能是 admin 或 member/.test(roleBad.json.error), roleBad.status + ' ' + roleBad.text);

  const inviteGet = await api('/api/v1/admin/invite', { token: alice });
  check('GET invite 可看邀请码', inviteGet.status === 200 && inviteGet.json.invite.code === 'TEST123', JSON.stringify(inviteGet.json));
  const inviteEmpty = await api('/api/v1/admin/invite', { token: alice, method: 'POST', body: {} });
  check('空改动 400', inviteEmpty.status === 400 && /没有要改的内容/.test(inviteEmpty.json.error), inviteEmpty.status + ' ' + inviteEmpty.text);
  const inviteRegen = await api('/api/v1/admin/invite', { token: alice, method: 'POST', body: { regenerate: true } });
  const regenCode = inviteRegen.json && inviteRegen.json.invite && inviteRegen.json.invite.code;
  check('regenerate 生成 6 位大写 hex', inviteRegen.status === 200 && /^[A-Z0-9]{6}$/.test(regenCode || ''), regenCode || '');
  const inviteCodeBad = await api('/api/v1/admin/invite', { token: alice, method: 'POST', body: { code: 'ab' } });
  check('短邀请码 400', inviteCodeBad.status === 400, inviteCodeBad.status + ' ' + inviteCodeBad.text);

  // ---- 会话 revoke 后 token 失效；双设备互踢 ----
  const sessionsA = await api('/api/v1/sessions', { token: alice });
  const other = sessionsA.json.sessions.find((s) => s.deviceName === 'phone' && s.app === 'quizbook') ||
    sessionsA.json.sessions.find((s) => !s.current);
  const revoke = await api('/api/v1/sessions/' + other.id + '/revoke', { token: alice, method: 'POST' });
  check('撤销第二设备会话', revoke.status === 200, revoke.status + ' ' + revoke.text);
  const v2 = await api('/api/v1/verify', { method: 'POST', body: { token: alice2, app: 'quizbook' } });
  check('被撤销会话 token 失效', v2.status === 401, v2.status + ' ' + v2.text);

  // ---- global admin：账号 / 应用 / 成员 ----
  const accounts = await api('/api/v1/admin/accounts', { token: alice });
  check('accounts 列全部账号含 globalRole', accounts.status === 200 && accounts.json.accounts.length === 2, JSON.stringify(accounts.json));
  check('账号含各 app 角色', accounts.json.accounts.every((a) => Array.isArray(a.apps) && a.apps.length > 0), JSON.stringify(accounts.json));
  const apps = await api('/api/v1/admin/apps', { token: alice });
  check('apps 含 quizbook/auth', apps.status === 200 && apps.json.apps.some((a) => a.id === 'quizbook') && apps.json.apps.some((a) => a.id === 'auth'), JSON.stringify(apps.json));
  const members = await api('/api/v1/admin/apps/quizbook/members', { token: alice });
  check('quizbook 成员列表', members.status === 200 && members.json.members.length === 2, JSON.stringify(members.json));
  const addMember = await api('/api/v1/admin/apps/auth/members', { token: alice, method: 'POST', body: { accountId: 'u2', role: 'admin' } });
  check('给应用添加成员', addMember.status === 200 && addMember.json.role === 'admin', addMember.status + ' ' + addMember.text);

  // ---- 账号中心页面式注册：issueToken:false 不产生设备会话 ----
  const inviteNow = (await api('/api/v1/admin/invite', { token: alice })).json.invite.code;
  const regNoToken = await api('/api/v1/auth/register', {
    method: 'POST',
    body: { name: 'nopeperson', password: 'nope1234567', invite: inviteNow, issueToken: false },
  });
  check('issueToken:false 注册成功且不返回 token', regNoToken.status === 200 && !regNoToken.json.token &&
    regNoToken.json.user && regNoToken.json.user.name === 'nopeperson', regNoToken.status + ' ' + regNoToken.text);
  const noPersonId = regNoToken.json.user.id;
  const db0 = openAuthDb(DATA);
  const noPersonSess = db0.prepare('SELECT COUNT(*) AS n FROM sessions WHERE account_id = ?').get(noPersonId);
  check('issueToken:false 注册后会话数为 0', Number(noPersonSess.n) === 0, JSON.stringify(noPersonSess));

  // 带 deviceName 的 QuizBook 注册：会话设备名非空。
  const regDev = await api('/api/v1/auth/register', {
    method: 'POST',
    body: { name: 'deviceperson', password: 'device123456', invite: inviteNow, deviceName: 'QuizBook 手机' },
  });
  check('带设备名注册成功', regDev.status === 200 && !!regDev.json.token, regDev.status + ' ' + regDev.text);
  const devRow = db0.prepare('SELECT device_name, grant_source FROM sessions WHERE account_id = ?').get(regDev.json.user.id);
  check('带设备名注册会话设备名非空且来源 password', !!devRow && devRow.device_name && devRow.device_name.trim() !== '' &&
    devRow.device_name !== '未知设备' && devRow.grant_source === 'password', JSON.stringify(devRow));

  // 历史空 device_name 会话：输出时兜底“未知设备”。
  const nowIso = new Date().toISOString();
  const laterIso = new Date(Date.now() + 30 * 24 * 60 * 60 * 1000).toISOString();
  db0.prepare(`INSERT INTO sessions(id, account_id, app_id, device_name, grant_source, created_at, last_seen_at, expires_at)
      VALUES(?,?,?,?,?,?,?,?)`)
    .run('legacy-empty-dev', 'u1', 'quizbook', '', 'password', nowIso, nowIso, laterIso);
  const legacyView = listSessions(db0, 'u1').find((s) => s.id === 'legacy-empty-dev');
  check('历史空设备名会话兜底为未知设备', !!legacyView && legacyView.deviceName === '未知设备', JSON.stringify(legacyView));

  // ---- 健康检查 CORS ----
  const hRes = await fetch(BASE + '/api/v1/health');
  const corsOrigin = hRes.headers.get('access-control-allow-origin');
  check('health 200 且带 Access-Control-Allow-Origin: *', hRes.status === 200 && corsOrigin === '*', 'cors=' + corsOrigin);
  const optRes = await fetch(BASE + '/api/v1/health', { method: 'OPTIONS' });
  check('health OPTIONS 预检通过', optRes.status === 204 || optRes.status === 200, 'status=' + optRes.status);

  // ---- web_login_enabled=0：拒绝 auth 前端登录，允许机器/API 登录 ----
  const db = openAuthDb(DATA);
  db.prepare('UPDATE users SET web_login_enabled = 0 WHERE id = ?').run('u2');
  const loginAuthBob = await api('/api/v1/auth/login', { method: 'POST', body: { name: 'robert', password: 'bob678901', app: 'auth' } });
  check('web_login_enabled=0 拒绝 auth 登录', loginAuthBob.status === 403, loginAuthBob.status + ' ' + loginAuthBob.text);
  const loginQbBob = await api('/api/v1/auth/login', { method: 'POST', body: { name: 'robert', password: 'bob678901' } });
  check('同账号 quizbook 登录允许', loginQbBob.status === 200, loginQbBob.status + ' ' + loginQbBob.text);

  // ---- must_change_password 守卫 ----
  createAdminAccount(DATA, 'tempadmin', '12345678');
  const taLogin = await api('/api/v1/auth/login', { method: 'POST', body: { name: 'tempadmin', password: '12345678' } });
  const taToken = taLogin.json && taLogin.json.token;
  check('初始密码账号登录成功', taLogin.status === 200, taLogin.status + ' ' + taLogin.text);
  const taMe = await api('/api/v1/auth/me', { token: taToken });
  check('初始密码账号可访问 me', taMe.status === 200, taMe.status + ' ' + taMe.text);
  const taSess = await api('/api/v1/sessions', { token: taToken });
  check('初始密码账号其他接口 403', taSess.status === 403 && taSess.json.code === 'must_change_password', taSess.status + ' ' + taSess.text);

  // ---- 限流：账号 10 次后 429 ----
  for (let i = 0; i < 10; i++) {
    await api('/api/v1/auth/login', { method: 'POST', body: { name: 'ratelimit', password: 'wrong-pass-1' } });
  }
  const blocked = await api('/api/v1/auth/login', { method: 'POST', body: { name: 'ratelimit', password: 'wrong-pass-1' } });
  check('账号超限 429', blocked.status === 429 && /10 分钟后再试/.test(blocked.json.error), blocked.status + ' ' + blocked.text);

  // ---- 登出 ----
  const logout = await api('/api/v1/auth/logout', { token: alice, method: 'POST' });
  check('登出成功', logout.status === 200, logout.status + ' ' + logout.text);
  const vAfterLogout = await api('/api/v1/verify', { method: 'POST', body: { token: alice, app: 'quizbook' } });
  check('登出后 token 失效', vAfterLogout.status === 401, vAfterLogout.status + ' ' + vAfterLogout.text);
} catch (e) {
  check('测试过程未抛异常', false, e && e.stack || String(e));
} finally {
  try { if (server) await server.close(); } catch (e) {}
}

// ---- 迁移：旧 quizbook.db 保留 id / 角色 ----
async function runMigrationTest() {
  const mdir = fs.mkdtempSync(path.join(os.tmpdir(), 'auth-center-mig-'));
  try {
    const legacy = new DatabaseSync(path.join(mdir, 'quizbook.db'));
    legacy.exec(`
      CREATE TABLE groups(id TEXT PRIMARY KEY, name TEXT);
      CREATE TABLE users(id TEXT PRIMARY KEY, group_id TEXT, name TEXT, name_lower TEXT,
        pass_salt TEXT, pass_hash TEXT, pin_salt TEXT, pin_hash TEXT, role TEXT,
        must_change_password INTEGER, created_at TEXT);
      CREATE TABLE invites(id TEXT PRIMARY KEY, code TEXT, required INTEGER, expires_at TEXT, updated_at TEXT);
    `);
    legacy.prepare('INSERT INTO groups VALUES(?,?)').run('g1', '我的圈子');
    legacy.prepare(`INSERT INTO users(id, group_id, name, name_lower, pass_salt, pass_hash, pin_salt, pin_hash, role, must_change_password, created_at)
      VALUES(?,?,?,?,?,?,?,?,?,?,?)`)
      .run('u1', 'g1', 'oldadmin', 'oldadmin', 's1', 'h1', null, null, 'admin', 0, '2024-01-01T00:00:00Z');
    legacy.prepare(`INSERT INTO users(id, group_id, name, name_lower, pass_salt, pass_hash, pin_salt, pin_hash, role, must_change_password, created_at)
      VALUES(?,?,?,?,?,?,?,?,?,?,?)`)
      .run('u2', 'g1', 'oldmember', 'oldmember', 's2', 'h2', null, null, 'member', 0, '2024-01-02T00:00:00Z');
    legacy.prepare('INSERT INTO invites VALUES(?,?,?,?,?)').run('default', 'OLDCODE', 1, null, '2024-01-01T00:00:00Z');
    legacy.close();

    const mdb = openAuthDb(mdir);
    const u1 = mdb.prepare('SELECT * FROM users WHERE id = ?').get('u1');
    const u2 = mdb.prepare('SELECT * FROM users WHERE id = ?').get('u2');
    check('迁移保留原 id', !!u1 && !!u2, u1 && u1.id + ',' + u2.id);
    check('迁移 admin 全局角色与应用角色', u1.global_role === 'admin' && u1.role === 'admin' &&
      mdb.prepare("SELECT role_code FROM app_members WHERE account_id='u1' AND app_id='quizbook'").get().role_code === 'admin', JSON.stringify(u1));
    check('迁移 member 应用角色', u2.role === 'member' &&
      mdb.prepare("SELECT role_code FROM app_members WHERE account_id='u2' AND app_id='quizbook'").get().role_code === 'member', JSON.stringify(u2));
    const invite = mdb.prepare('SELECT code FROM invites WHERE id = ?').get('default');
    check('迁移邀请码保留', invite && invite.code === 'OLDCODE', JSON.stringify(invite));

    // 再开一次不重复迁移
    const mdb2 = openAuthDb(mdir);
    check('迁移只做一次', mdb2.prepare('SELECT COUNT(*) AS n FROM users').get().n === 2, '');
  } finally {
    try { fs.rmSync(mdir, { recursive: true, force: true }); } catch (e) {}
  }
}

await runMigrationTest();

try { fs.rmSync(DATA, { recursive: true, force: true }); } catch (e) {}

const bad = checks.filter((x) => !x[1]);
console.log('\n' + (checks.length - bad.length) + '/' + checks.length + ' passed');
process.exit(bad.length ? 1 : 0);
