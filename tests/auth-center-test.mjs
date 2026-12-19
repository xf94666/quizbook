// 独立账号中心回归：独立 auth-center 启动/注册/登录、QuizBook 旧接口兼容、
// 两个应用隔离、会话列表 + 撤销后原 token 失效、旧 quizbook.db 迁移、双设备互踢。
// 跑法：node tests/auth-center-test.mjs
import { spawn, spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const QB_PORT = 8766;
const QB2_PORT = 8767;
const AUTH_PORT = 18792;
const BASE = 'http://127.0.0.1:' + QB_PORT;
const AUTH_BASE = 'http://127.0.0.1:' + AUTH_PORT;
const SA = fs.mkdtempSync(path.join(os.tmpdir(), 'qb-auth-sa-'));
const QB1 = fs.mkdtempSync(path.join(os.tmpdir(), 'qb-auth-qb1-'));
const QB2 = fs.mkdtempSync(path.join(os.tmpdir(), 'qb-auth-qb2-'));
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const checks = [];
function check(name, ok, extra = '') {
  checks.push([name, !!ok, extra]);
  console.log((ok ? 'PASS ' : 'FAIL ') + name + (extra ? ' :: ' + extra : ''));
}

function cli(args, dataDir) {
  return spawnSync(process.execPath,
    [path.join(ROOT, 'tools', 'admin.mjs')].concat(args, ['--data', dataDir]),
    { encoding: 'utf8' });
}

async function api(base, p, opt = {}) {
  const headers = {};
  if (opt.token) headers.Authorization = 'Bearer ' + opt.token;
  if (opt.body != null) headers['Content-Type'] = 'application/json';
  const r = await fetch(base + p, {
    method: opt.method || 'GET',
    headers,
    body: opt.body == null ? undefined : JSON.stringify(opt.body),
  });
  const text = await r.text();
  let j = null;
  try { j = JSON.parse(text); } catch (e) {}
  return { status: r.status, json: j, text };
}

async function waitFor(url, timeout = 12000) {
  const t0 = Date.now();
  while (Date.now() - t0 < timeout) {
    try { if ((await fetch(url)).ok) return; } catch (e) {}
    await sleep(150);
  }
  throw new Error('not ready: ' + url);
}

const children = [];
let saLog = '', qb1Log = '', qb2Log = '';

try {
  // ---- 独立 auth-center（18792，独立数据目录 SA）----
  const sa = spawn(process.execPath, [path.join(ROOT, 'auth-center', 'server.mjs')], {
    env: { ...process.env, AUTH_PORT: String(AUTH_PORT), AUTH_DATA: SA, QUIZBOOK_INVITE: 'TEST123', QUIZBOOK_NO_TLS: '1' },
    stdio: ['ignore', 'pipe', 'pipe'],
  });
  children.push(sa);
  sa.stdout.on('data', (d) => { saLog += d.toString(); });
  sa.stderr.on('data', (d) => { saLog += d.toString(); });
  await waitFor(AUTH_BASE + '/api/v1/health');

  const health = await api(AUTH_BASE, '/api/v1/health');
  check('独立 auth-center 健康检查', health.status === 200 && health.json && health.json.ok === true && health.json.service === 'auth-center', JSON.stringify(health.json));

  // ---- QB1：QuizBook 接入外部 auth-center（QUIZBOOK_AUTH_URL 指向 SA）----
  const qb1 = spawn(process.execPath, [path.join(ROOT, 'server', 'server.js')], {
    env: {
      ...process.env,
      QUIZBOOK_DATA: QB1,
      QUIZBOOK_PORT: String(QB_PORT),
      QUIZBOOK_HOST: '127.0.0.1',
      QUIZBOOK_AUTH_URL: AUTH_BASE,
      QUIZBOOK_INVITE: 'TEST123',
      QUIZBOOK_NO_TLS: '1',
    },
    stdio: ['ignore', 'pipe', 'pipe'],
  });
  children.push(qb1);
  qb1.stdout.on('data', (d) => { qb1Log += d.toString(); });
  qb1.stderr.on('data', (d) => { qb1Log += d.toString(); });
  await waitFor(BASE + '/api/v1/auth/status');

  // 1) 独立 auth-center 注册/登录
  const regA = await api(AUTH_BASE, '/api/v1/auth/register', { method: 'POST', body: { name: 'alice', password: 'Alice12345', invite: 'TEST123' } });
  check('独立账号中心注册 alice', regA.status === 200 && regA.json && regA.json.token, regA.status + ' ' + regA.text.slice(0, 120));
  const aliceToken = regA.json && regA.json.token;
  const loginA = await api(AUTH_BASE, '/api/v1/auth/login', { method: 'POST', body: { name: 'alice', password: 'Alice12345', deviceName: '设备A' } });
  check('独立账号中心登录 alice', loginA.status === 200 && loginA.json && loginA.json.user && loginA.json.user.role === 'member', JSON.stringify(loginA.json && loginA.json.user));

  // 2) QuizBook 旧接口兼容
  const st = await api(BASE, '/api/v1/auth/status');
  check('/auth/status 无需登录且返回邀请配置', st.status === 200 && st.json && st.json.inviteRequired === true, JSON.stringify(st.json));

  const regBoss = await api(BASE, '/api/v1/auth/register', { method: 'POST', body: { name: 'boss', password: 'Boss12345', invite: 'TEST123' } });
  check('QuizBook 注册 boss', regBoss.status === 200 && regBoss.json && regBoss.json.user && regBoss.json.user.role === 'member', JSON.stringify(regBoss.json && regBoss.json.user));
  const bossToken = regBoss.json && regBoss.json.token;

  const loginBoss = await api(BASE, '/api/v1/auth/login', { method: 'POST', body: { name: 'boss', password: 'Boss12345' } });
  check('QuizBook 登录 boss', loginBoss.status === 200 && !!loginBoss.json.token, loginBoss.status + ' ' + loginBoss.text.slice(0, 120));

  let me = await api(BASE, '/api/v1/auth/me', { token: bossToken });
  check('/auth/me 返回当前用户', me.status === 200 && me.json && me.json.user && me.json.user.name === 'boss', JSON.stringify(me.json && me.json.user));

  // CLI 把 boss 提升为管理员（共享 SA 账号库）
  const promote = cli(['role', 'boss', 'admin'], SA);
  check('CLI 提升 boss 为管理员', promote.status === 0, (promote.stdout || promote.stderr).slice(0, 160));

  let state = await api(BASE, '/api/v1/admin/state', { token: bossToken });
  check('管理员读 /admin/state', state.status === 200 && state.json && Array.isArray(state.json.users), state.status + ' ' + state.text.slice(0, 160));
  const stateUsers = (state.json && state.json.users) || [];
  check('state 列表带角色/本人标记/本地统计字段', stateUsers.some((u) => u.id === 'u2' && u.role === 'admin' && u.isSelf) &&
    stateUsers.every((u) => 'banks' in u && 'seq' in u && 'lastSyncAt' in u), JSON.stringify(stateUsers));
  check('state 统计管理员数量', state.json && state.json.admins === 1, JSON.stringify(state.json && state.json.admins));
  check('state 带回邀请码', state.json && state.json.invite && state.json.invite.code === 'TEST123', JSON.stringify(state.json && state.json.invite));

  const regCarol = await api(BASE, '/api/v1/auth/register', { method: 'POST', body: { name: 'carol', password: 'Carol12345', invite: 'TEST123' } });
  check('注册 carol（普通成员）', regCarol.status === 200 && regCarol.json.user.role === 'member', JSON.stringify(regCarol.json && regCarol.json.user));
  const carolToken = regCarol.json && regCarol.json.token;

  let denied = await api(BASE, '/api/v1/admin/state', { token: carolToken });
  check('普通成员读管理数据被拒 403', denied.status === 403, denied.status + ' ' + denied.text.slice(0, 120));

  const roleR = await api(BASE, '/api/v1/admin/role', { token: bossToken, method: 'POST', body: { userId: regCarol.json.user.id, role: 'admin' } });
  check('/admin/role 把 carol 设为管理员', roleR.status === 200 && roleR.json && roleR.json.changed === true, roleR.status + ' ' + roleR.text.slice(0, 120));

  const inviteOff = await api(BASE, '/api/v1/admin/invite', { token: bossToken, method: 'POST', body: { required: false } });
  check('/admin/invite 关闭邀请码', inviteOff.status === 200 && inviteOff.json.invite.required === false, inviteOff.status + ' ' + inviteOff.text.slice(0, 120));
  const inviteOn = await api(BASE, '/api/v1/admin/invite', { token: bossToken, method: 'POST', body: { required: true, code: 'NEWCODE7' } });
  check('/admin/invite 改码并重新打开', inviteOn.status === 200 && inviteOn.json.invite.code === 'NEWCODE7' && inviteOn.json.invite.required === true, inviteOn.status + ' ' + inviteOn.text.slice(0, 120));

  // 3) 两个应用隔离：global admin 在 auth 应用是 admin；普通成员在 auth 应用是 user；quizbook 角色互不串
  const rootCli = cli(['create-admin', 'root', 'Root12345'], SA);
  check('CLI 创建全局管理员 root', rootCli.status === 0, (rootCli.stdout || rootCli.stderr).slice(0, 160));
  const rootAuthLogin = await api(AUTH_BASE, '/api/v1/auth/login', { method: 'POST', body: { name: 'root', password: 'Root12345', app: 'auth' } });
  check('全局管理员在 auth 应用角色为 admin', rootAuthLogin.status === 200 && rootAuthLogin.json.user.role === 'admin' && rootAuthLogin.json.user.globalRole === 'admin', JSON.stringify(rootAuthLogin.json && rootAuthLogin.json.user));
  const carolAuthLogin = await api(AUTH_BASE, '/api/v1/auth/login', { method: 'POST', body: { name: 'carol', password: 'Carol12345', app: 'auth' } });
  check('普通成员在 auth 应用角色为 user', carolAuthLogin.status === 200 && carolAuthLogin.json.user.role === 'user', JSON.stringify(carolAuthLogin.json && carolAuthLogin.json.user));
  const bossQb = await api(BASE, '/api/v1/auth/me', { token: bossToken });
  check('boss 在 quizbook 应用角色为 admin', bossQb.json && bossQb.json.user.role === 'admin', JSON.stringify(bossQb.json && bossQb.json.user));

  // 4) 会话列表 + 撤销后原 token 对 QuizBook /auth/me 401；另一设备仍有效
  await api(AUTH_BASE, '/api/v1/auth/register', { method: 'POST', body: { name: 'dave', password: 'Dave12345', invite: 'NEWCODE7' } });
  const devA = await api(AUTH_BASE, '/api/v1/auth/login', { method: 'POST', body: { name: 'dave', password: 'Dave12345', deviceName: 'A' } });
  const devB = await api(AUTH_BASE, '/api/v1/auth/login', { method: 'POST', body: { name: 'dave', password: 'Dave12345', deviceName: 'B' } });
  const tokenA = devA.json.token;
  const tokenB = devB.json.token;
  const sessions = await api(AUTH_BASE, '/api/v1/sessions', { token: tokenA });
  const mine = (sessions.json && sessions.json.sessions || []).filter((s) => s.deviceName === 'A' || s.deviceName === 'B');
  check('会话列表列出两台设备', sessions.status === 200 && mine.length === 2, JSON.stringify(sessions.json && sessions.json.sessions));
  const sessA = mine.find((s) => s.deviceName === 'A');
  const revokeA = await api(AUTH_BASE, `/api/v1/sessions/${sessA.id}/revoke`, { method: 'POST', token: tokenA });
  check('撤销 A 设备会话', revokeA.status === 200, revokeA.status + ' ' + revokeA.text.slice(0, 120));
  const afterRevokeA = await api(BASE, '/api/v1/auth/me', { token: tokenA });
  check('被撤销的 token 访问 QuizBook /auth/me 返回 401', afterRevokeA.status === 401, afterRevokeA.status + ' ' + afterRevokeA.text.slice(0, 120));
  const afterRevokeB = await api(BASE, '/api/v1/auth/me', { token: tokenB });
  check('另一设备 token 仍然有效', afterRevokeB.status === 200 && afterRevokeB.json.user.name === 'dave', afterRevokeB.status + ' ' + afterRevokeB.text.slice(0, 120));

  // 5) 迁移旧 quizbook.db：先造一个含 u1 admin / u2 member / invites / groups 的旧库
  const { openDb } = await import(pathToFileURL(path.join(ROOT, 'server', 'lib', 'db.js')).href);
  const oldDb = openDb(QB2);
  oldDb.prepare("INSERT INTO groups(id, name) VALUES('g1','我的圈子') ON CONFLICT(id) DO NOTHING").run();
  oldDb.prepare(`INSERT INTO users(id, group_id, name, name_lower, pass_salt, pass_hash, role, must_change_password, created_at)
    VALUES(?,?,?,?,?,?,?,?,?)`)
    .run('u1', 'g1', 'admin1', 'admin1', 'x', 'x', 'admin', 0, '2026-01-01T00:00:00.000Z');
  oldDb.prepare(`INSERT INTO users(id, group_id, name, name_lower, pass_salt, pass_hash, role, must_change_password, created_at)
    VALUES(?,?,?,?,?,?,?,?,?)`)
    .run('u2', 'g1', 'member1', 'member1', 'x', 'x', 'member', 0, '2026-01-01T00:00:00.000Z');
  oldDb.prepare("INSERT INTO invites(id, code, required, updated_at) VALUES('default','OLDCODE',1,?) ON CONFLICT(id) DO NOTHING")
    .run('2026-01-01T00:00:00.000Z');
  oldDb.close();

  const qb2 = spawn(process.execPath, [path.join(ROOT, 'server', 'server.js')], {
    env: { ...process.env, QUIZBOOK_DATA: QB2, QUIZBOOK_PORT: String(QB2_PORT), QUIZBOOK_HOST: '127.0.0.1', QUIZBOOK_NO_TLS: '1' },
    stdio: ['ignore', 'pipe', 'pipe'],
  });
  children.push(qb2);
  qb2.stdout.on('data', (d) => { qb2Log += d.toString(); });
  qb2.stderr.on('data', (d) => { qb2Log += d.toString(); });
  await waitFor('http://127.0.0.1:' + QB2_PORT + '/api/v1/auth/status');

  const { openAuthDb } = await import(pathToFileURL(path.join(ROOT, 'auth-center', 'lib', 'db.js')).href);
  const authDb = openAuthDb(QB2);
  const u1 = authDb.prepare('SELECT id, name, role, global_role FROM users WHERE id = ?').get('u1');
  const u2 = authDb.prepare('SELECT id, name, role, global_role FROM users WHERE id = ?').get('u2');
  check('迁移保留原账号 ID', !!u1 && !!u2, JSON.stringify({ u1, u2 }));
  check('迁移保留管理员角色', u1 && u1.role === 'admin' && u1.global_role === 'admin', JSON.stringify(u1));
  check('迁移保留普通成员角色', u2 && u2.role === 'member' && u2.global_role === 'user', JSON.stringify(u2));
  const inviteRow = authDb.prepare('SELECT code, required FROM invites WHERE id = ?').get('default');
  check('迁移邀请码', inviteRow && inviteRow.code === 'OLDCODE', JSON.stringify(inviteRow));
} catch (e) {
  check('测试过程未抛异常', false, e && e.stack || String(e));
} finally {
  for (const c of children) { try { c.kill(); } catch (e) {} }
  await sleep(300);
  for (const dir of [SA, QB1, QB2]) {
    try { fs.rmSync(dir, { recursive: true, force: true }); } catch (e) {}
  }
  const bad = checks.filter((x) => !x[1]);
  console.log('\n' + (checks.length - bad.length) + '/' + checks.length + ' passed');
  process.exit(bad.length ? 1 : 0);
}
