// 影子账号 + 统一登录接入回归：
// 1) 纯函数：旧本地用户同名冲突 → 影子名加后缀；复用同一映射，不重复加后缀；影子用户无本地密码。
// 2) 完整链路：独立 auth-center（HTTP）→ QuizBook /auth/exchange 换 token；影子行无密码；
//    同一 code 重放被拒；set-local-password 后可用「账号 + 本地密码」普通登录。
// 3) 回归：普通密码账号注册/登录正常；无效（无 sid）token 访问 /auth/me 401。
// 跑法：node tests/shadow-auth-test.mjs
import { spawn } from 'node:child_process';
import crypto from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const checks = [];
function check(name, ok, extra = '') {
  checks.push([name, !!ok, extra]);
  console.log((ok ? 'PASS ' : 'FAIL ') + name + (extra ? ' :: ' + String(extra).slice(0, 160) : ''));
}

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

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

function b64url(buf) {
  return buf.toString('base64').replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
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
const tmpDirs = [];
let authServer = null;

try {
  // ── 1) 纯函数：冲突后缀 + 复用 ──────────────────────────
  const { openDb } = await import(pathToFileURL(path.join(ROOT, 'server', 'lib', 'db.js')).href);
  const { ensureShadowAccount } = await import(pathToFileURL(path.join(ROOT, 'server', 'lib', 'shadow.js')).href);

  const pureDir = fs.mkdtempSync(path.join(os.tmpdir(), 'qb-shadow-pure-'));
  tmpDirs.push(pureDir);
  const pureDb = openDb(pureDir);
  pureDb.prepare("INSERT INTO groups(id, name) VALUES('g1','我的圈子') ON CONFLICT(id) DO NOTHING").run();
  pureDb.prepare(`INSERT INTO users(id, group_id, name, name_lower, pass_salt, pass_hash, role, must_change_password, created_at)
    VALUES(?,?,?,?,?,?,?,?,?)`)
    .run('u1', 'g1', 'alice', 'alice', 'x', 'x', 'member', 0, new Date().toISOString());

  const r1 = ensureShadowAccount(pureDir, { id: 'u9', name: 'alice' });
  check('同名冲突时影子名加后缀 alice_2', r1.localName === 'alice_2', JSON.stringify(r1));
  check('local_uid 为 s + 账号 id', /^su9[a-z0-9]{0,4}$/.test(r1.localUid), r1.localUid);

  const localRow = pureDb.prepare('SELECT pass_salt, pass_hash, pin_salt, pin_hash, name_lower FROM users WHERE id = ?')
    .get(r1.localUid);
  check('影子本地用户无本地密码', !!(localRow && localRow.pass_hash === null && localRow.pass_salt === null &&
    localRow.pin_hash === null && localRow.pin_salt === null));
  check('影子用户名小写唯一', !!localRow && !!localRow.name_lower);

  const mapRow = pureDb.prepare('SELECT local_uid, local_name, local_password_set FROM shadow_accounts WHERE auth_uid = ?')
    .get('u9');
  check('影子映射已建立', !!mapRow && mapRow.local_uid === r1.localUid && mapRow.local_name === 'alice_2' &&
    mapRow.local_password_set === 0);

  const r2 = ensureShadowAccount(pureDir, { id: 'u9', name: 'alice' });
  check('再次调用复用同一映射、不重复加后缀',
    r2.localUid === r1.localUid && r2.localName === 'alice_2' && r2.isNew === false, JSON.stringify(r2));

  // ── 2) 完整链路：独立 auth-center + QuizBook ─────────────
  const SA = fs.mkdtempSync(path.join(os.tmpdir(), 'qb-shadow-sa-'));
  const QB = fs.mkdtempSync(path.join(os.tmpdir(), 'qb-shadow-qb-'));
  tmpDirs.push(SA, QB);
  const { createAuthServer } = await import(pathToFileURL(path.join(ROOT, 'auth-center', 'server.mjs')).href);
  const { getInviteConfig } = await import(pathToFileURL(path.join(ROOT, 'auth-center', 'lib', 'auth.js')).href);
  authServer = await createAuthServer({ dataDir: SA, host: '127.0.0.1', port: 0 });
  const AUTH_BASE = authServer.url;
  const inviteCode = getInviteConfig(SA).code;

  const QB_PORT = 18800 + Math.floor(Math.random() * 1000);
  const BASE = 'http://127.0.0.1:' + QB_PORT;
  const qb = spawn(process.execPath, [path.join(ROOT, 'server', 'server.js')], {
    env: {
      ...process.env,
      QUIZBOOK_DATA: QB,
      QUIZBOOK_PORT: String(QB_PORT),
      QUIZBOOK_HOST: '127.0.0.1',
      QUIZBOOK_AUTH_URL: AUTH_BASE,
      QUIZBOOK_INVITE: 'TEST123',
      QUIZBOOK_NO_TLS: '1',
    },
    stdio: ['ignore', 'pipe', 'pipe'],
  });
  children.push(qb);
  let qbLog = '';
  qb.stdout.on('data', (d) => { qbLog += d.toString(); });
  qb.stderr.on('data', (d) => { qbLog += d.toString(); });
  await waitFor(BASE + '/api/v1/auth/status');

  // 注册统一账号
  const reg = await api(AUTH_BASE, '/api/v1/auth/register', {
    method: 'POST',
    body: { name: 'userx', password: 'Userx12345', invite: inviteCode },
  });
  check('注册统一账号 userx', reg.status === 200 && reg.json && reg.json.token, reg.text.slice(0, 120));
  const authUser = reg.json && reg.json.user;

  // 直接落一条 oauth_codes（等价于 authorize + 同意授权后签发的授权码）。
  // code_verifier / code_challenge 走 PKCE S256。
  const { openAuthDb } = await import(pathToFileURL(path.join(ROOT, 'auth-center', 'lib', 'db.js')).href);
  const authDb = openAuthDb(SA);
  const verifier = b64url(crypto.randomBytes(32));
  const challenge = b64url(crypto.createHash('sha256').update(verifier).digest());
  const code = crypto.randomBytes(16).toString('hex');
  const now = new Date().toISOString();
  authDb.prepare(`INSERT INTO oauth_codes
    (code, account_id, app_id, redirect_uri, code_challenge, code_challenge_method, scope,
     device_name, ip, user_agent, created_at, expires_at, used_at)
    VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?)`)
    .run(code, authUser.id, 'quizbook', 'quizbook://auth/callback', challenge, 'S256', 'profile',
      '测试设备', '127.0.0.1', 'test-agent', now, new Date(Date.now() + 10 * 60000).toISOString(), null);

  // exchange：授权码换 quizbook 会话 token + 影子账号
  const ex = await api(BASE, '/api/v1/auth/exchange', {
    method: 'POST',
    body: { code, code_verifier: verifier, redirect_uri: 'quizbook://auth/callback' },
  });
  check('exchange 200 返回 token 与影子用户',
    ex.status === 200 && ex.json && ex.json.ok && ex.json.token && ex.json.user && ex.json.user.isShadow === true,
    ex.text.slice(0, 160));
  const shadowToken = ex.json && ex.json.token;
  const shadowUser = ex.json && ex.json.user;
  check('影子用户带本地名/影子ID',
    !!shadowUser && !!shadowUser.shadowId && !!shadowUser.shadowName && shadowUser.name === shadowUser.shadowName,
    JSON.stringify(shadowUser));

  const me = await api(BASE, '/api/v1/auth/me', { token: shadowToken });
  check('exchange 后 token 可访问 /auth/me', me.status === 200 && me.json && me.json.user, me.text.slice(0, 120));

  // quizbook.db 影子映射 + 影子本地用户无密码
  const qbDb = openDb(QB);
  const shadowRow = qbDb.prepare('SELECT * FROM shadow_accounts WHERE auth_uid = ?').get(authUser.id);
  check('quizbook.db 影子映射存在', !!shadowRow);
  const shadowLocal = shadowRow && qbDb.prepare('SELECT pass_hash, pass_salt, pin_hash, pin_salt FROM users WHERE id = ?')
    .get(shadowRow.local_uid);
  check('影子本地用户无密码', !!shadowLocal && shadowLocal.pass_hash === null && shadowLocal.pass_salt === null &&
    shadowLocal.pin_hash === null && shadowLocal.pin_salt === null);

  // 同一 code 重放必须被拒
  const replay = await api(BASE, '/api/v1/auth/exchange', {
    method: 'POST',
    body: { code, code_verifier: verifier, redirect_uri: 'quizbook://auth/callback' },
  });
  check('重放同一授权码被拒绝', replay.status !== 200 || !(replay.json && replay.json.ok), replay.text.slice(0, 120));

  // 设置本地密码
  const setPw = await api(BASE, '/api/v1/auth/set-local-password', {
    method: 'POST',
    token: shadowToken,
    body: { newPassword: 'Newpass123' },
  });
  check('影子账号设置本地密码成功',
    setPw.status === 200 && setPw.json && setPw.json.ok && setPw.json.user && setPw.json.user.localPasswordSet === true,
    setPw.text.slice(0, 160));

  // 新密码普通登录
  const loginOk = await api(BASE, '/api/v1/auth/login', {
    method: 'POST',
    body: { name: 'userx', password: 'Newpass123' },
  });
  check('设置本地密码后用账号 + 密码登录成功', loginOk.status === 200 && loginOk.json && loginOk.json.token,
    loginOk.text.slice(0, 120));

  const loginBad = await api(BASE, '/api/v1/auth/login', {
    method: 'POST',
    body: { name: 'userx', password: 'Wrongpass1' },
  });
  check('错误密码登录被拒 401', loginBad.status === 401, loginBad.text.slice(0, 120));

  // ── 3) 回归：普通密码账号 ────────────────────────────────
  const reg2 = await api(BASE, '/api/v1/auth/register', {
    method: 'POST',
    body: { name: 'plain', password: 'Plain12345', invite: inviteCode },
  });
  check('普通账号注册成功', reg2.status === 200 && reg2.json && reg2.json.token, reg2.text.slice(0, 120));
  const login2 = await api(BASE, '/api/v1/auth/login', {
    method: 'POST',
    body: { name: 'plain', password: 'Plain12345' },
  });
  check('普通账号密码登录成功', login2.status === 200 && login2.json && login2.json.token, login2.text.slice(0, 120));

  const garbage = await api(BASE, '/api/v1/auth/me', { token: 'not-a-valid-sid-token-xyz' });
  check('无效 token 访问 /auth/me 返回 401', garbage.status === 401, garbage.text.slice(0, 120));
} catch (e) {
  check('测试过程未抛异常', false, (e && e.stack) || String(e));
} finally {
  for (const c of children) { try { c.kill(); } catch (e) {} }
  if (authServer) { try { await authServer.close(); } catch (e) {} }
  await sleep(300);
  for (const dir of tmpDirs) {
    try { fs.rmSync(dir, { recursive: true, force: true }); } catch (e) {}
  }
  const bad = checks.filter((x) => !x[1]);
  console.log('\n' + (checks.length - bad.length) + '/' + checks.length + ' passed');
  process.exit(bad.length ? 1 : 0);
}
