// auth-center OAuth 授权码 + PKCE 切片回归：
// - 收紧 token 校验（无 sid/app、跨应用、会话撤销均 401）
// - authorize-info / status / consent / token / authorizations / revoke 全流程
// - PKCE 校验、授权码一次性、重放/错误 verifier/错误 redirect/错误 client/过期码拒绝
// - 授权交换不影响已有 auth 会话；set-password 设密后旧密码失效
// 跑法：node tests/auth-oauth-test.mjs
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import crypto from 'node:crypto';
import { fileURLToPath } from 'node:url';
import { createAuthServer } from '../auth-center/server.mjs';
import { openAuthDb } from '../auth-center/lib/db.js';
import { signToken, TOKEN_TTL } from '../auth-center/lib/auth.js';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const DATA = fs.mkdtempSync(path.join(os.tmpdir(), 'auth-oauth-'));
process.env.QUIZBOOK_INVITE = 'TEST123';

const checks = [];
function check(name, ok, extra = '') {
  checks.push([name, !!ok, extra]);
  console.log((ok ? 'PASS ' : 'FAIL ') + name + (extra ? ' :: ' + extra : ''));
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

function decodePayload(token) {
  return JSON.parse(Buffer.from(token.split('.')[0], 'base64url').toString('utf8'));
}

function pkceVerifier() { return crypto.randomBytes(32).toString('base64url'); }
function pkceChallenge(v) { return crypto.createHash('sha256').update(v).digest('base64url'); }

const REDIRECT = 'quizbook://auth/callback';
let server;

try {
  server = await createAuthServer({ dataDir: DATA, host: '127.0.0.1', port: 0 });
  const BASE = server.url;

  // ---- 注册 / 登录 ----
  const reg = await api(BASE, '/api/v1/auth/register', {
    method: 'POST', body: { name: 'alice', password: 'alice12345', invite: 'TEST123' },
  });
  const aliceQb = reg.json && reg.json.token;
  check('注册 alice（quizbook）成功', reg.status === 200 && !!aliceQb, reg.status + ' ' + reg.text);

  const loginAuth = await api(BASE, '/api/v1/auth/login', {
    method: 'POST', body: { name: 'alice', password: 'alice12345', app: 'auth' },
  });
  const aliceAuth = loginAuth.json && loginAuth.json.token;
  check('alice 登录 auth 应用成功', loginAuth.status === 200 && !!aliceAuth, loginAuth.status + ' ' + loginAuth.text);

  // ---- 收紧 token 校验 ----
  const noSid = signToken(DATA, { uid: 'u1', name: 'alice', app: 'quizbook', exp: Date.now() + TOKEN_TTL });
  const noApp = signToken(DATA, { uid: 'u1', name: 'alice', sid: 'whatever', exp: Date.now() + TOKEN_TTL });
  const meNoSid = await api(BASE, '/api/v1/auth/me', { token: noSid });
  const meNoApp = await api(BASE, '/api/v1/auth/me', { token: noApp });
  check('无 sid token 访问 /me 401', meNoSid.status === 401, meNoSid.status + ' ' + meNoSid.text);
  check('无 app token 访问 /me 401', meNoApp.status === 401, meNoApp.status + ' ' + meNoApp.text);
  const vNoSid = await api(BASE, '/api/v1/verify', { method: 'POST', body: { token: noSid, app: 'quizbook' } });
  const vNoApp = await api(BASE, '/api/v1/verify', { method: 'POST', body: { token: noApp, app: 'quizbook' } });
  check('无 sid token verify 401', vNoSid.status === 401, vNoSid.status + ' ' + vNoSid.text);
  check('无 app token verify 401', vNoApp.status === 401, vNoApp.status + ' ' + vNoApp.text);

  // ---- 应用严格隔离 ----
  const vQb = await api(BASE, '/api/v1/verify', { method: 'POST', body: { token: aliceQb, app: 'quizbook' } });
  const vAuthByQb = await api(BASE, '/api/v1/verify', { method: 'POST', body: { token: aliceQb, app: 'auth' } });
  check('quizbook token 验 quizbook 通过', vQb.status === 200 && vQb.json.ok === true, vQb.status + ' ' + vQb.text);
  check('quizbook token 验 auth 401', vAuthByQb.status === 401, vAuthByQb.status + ' ' + vAuthByQb.text);
  const vAuth = await api(BASE, '/api/v1/verify', { method: 'POST', body: { token: aliceAuth, app: 'auth' } });
  const vQbByAuth = await api(BASE, '/api/v1/verify', { method: 'POST', body: { token: aliceAuth, app: 'quizbook' } });
  check('auth token 验 auth 通过', vAuth.status === 200, vAuth.status + ' ' + vAuth.text);
  check('auth token 验 quizbook 401', vQbByAuth.status === 401, vQbByAuth.status + ' ' + vQbByAuth.text);

  // ---- 会话撤销后 token 失效 ----
  const logout = await api(BASE, '/api/v1/auth/logout', { method: 'POST', token: aliceQb });
  check('登出撤销会话', logout.status === 200, logout.status + ' ' + logout.text);
  const vAfterLogout = await api(BASE, '/api/v1/verify', { method: 'POST', body: { token: aliceQb, app: 'quizbook' } });
  check('撤销会话后原 token 401', vAfterLogout.status === 401, vAfterLogout.status + ' ' + vAfterLogout.text);

  // ---- authorize-info ----
  const infoOk = await api(BASE, '/api/v1/oauth/authorize-info?client_id=quizbook&redirect_uri=' + encodeURIComponent(REDIRECT));
  check('authorize-info 正常', infoOk.status === 200 && infoOk.json.client.id === 'quizbook' &&
    infoOk.json.scope === 'profile' && infoOk.json.redirectUri === REDIRECT, JSON.stringify(infoOk.json));
  const infoUnknown = await api(BASE, '/api/v1/oauth/authorize-info?client_id=nope&redirect_uri=' + encodeURIComponent(REDIRECT));
  check('未知 client 拒绝', infoUnknown.status === 404 || infoUnknown.status === 400, infoUnknown.status + ' ' + infoUnknown.text);
  const infoBadRedirect = await api(BASE, '/api/v1/oauth/authorize-info?client_id=quizbook&redirect_uri=https://evil.example/cb');
  check('非法 redirect_uri 拒绝', infoBadRedirect.status === 400, infoBadRedirect.status + ' ' + infoBadRedirect.text);

  // ---- consent 鉴权与参数校验 ----
  const anonConsent = await api(BASE, '/api/v1/oauth/consent', { method: 'POST', body: {} });
  check('未登录 consent 401', anonConsent.status === 401, anonConsent.status + ' ' + anonConsent.text);

  const badConsent = await api(BASE, '/api/v1/oauth/consent', {
    method: 'POST', token: aliceAuth,
    body: { client_id: 'quizbook', redirect_uri: REDIRECT, state: 'x', code_challenge: 'short', code_challenge_method: 'S256' },
  });
  check('consent 参数非法 400', badConsent.status === 400, badConsent.status + ' ' + badConsent.text);

  // 先删掉 alice 的 quizbook 成员记录，验证 consent 自动补 member
  const db = openAuthDb(DATA);
  db.prepare("DELETE FROM app_members WHERE account_id = 'u1' AND app_id = 'quizbook'").run();

  // ---- 首次 consent 成功 ----
  const verifier1 = pkceVerifier();
  const state1 = 'state-one';
  const consent1 = await api(BASE, '/api/v1/oauth/consent', {
    method: 'POST', token: aliceAuth,
    body: {
      client_id: 'quizbook', redirect_uri: REDIRECT, state: state1,
      code_challenge: pkceChallenge(verifier1), code_challenge_method: 'S256',
      scope: 'profile', deviceName: 'test-device',
    },
  });
  check('consent 成功', consent1.status === 200 && consent1.json.redirect_url, consent1.status + ' ' + consent1.text);
  const redirectUrl = consent1.json.redirect_url || '';
  const qs = new URL(redirectUrl, 'http://x').searchParams;
  const code1 = qs.get('code');
  check('redirect_url 含 code+state', !!code1 && qs.get('state') === state1, redirectUrl);
  const memberRow = db.prepare("SELECT role_code, status FROM app_members WHERE account_id='u1' AND app_id='quizbook'").get();
  check('consent 自动补 quizbook member', !!memberRow && memberRow.role_code === 'member' && memberRow.status === 'active', JSON.stringify(memberRow));

  // ---- status：首次已授权 ----
  const st1 = await api(BASE, '/api/v1/oauth/status?client_id=quizbook', { token: aliceAuth });
  check('consent 后 status.authorized=true', st1.status === 200 && st1.json.authorized === true && st1.json.user.id === 'u1', JSON.stringify(st1.json));

  // ---- token 交换 ----
  const exchanged = await api(BASE, '/api/v1/oauth/token', {
    method: 'POST',
    body: { grant_type: 'authorization_code', code: code1, client_id: 'quizbook', redirect_uri: REDIRECT, code_verifier: verifier1 },
  });
  check('token 交换成功', exchanged.status === 200 && exchanged.json.ok === true && !!exchanged.json.token, exchanged.status + ' ' + exchanged.text);
  const qbToken = exchanged.json.token;
  check('交换 token 的 app=quizbook', exchanged.json.app === 'quizbook' && exchanged.json.user.id === 'u1', JSON.stringify(exchanged.json && exchanged.json.user));
  const vQbNew = await api(BASE, '/api/v1/verify', { method: 'POST', body: { token: qbToken, app: 'quizbook' } });
  check('新 token 可验 quizbook', vQbNew.status === 200, vQbNew.status + ' ' + vQbNew.text);
  const vAuthNew = await api(BASE, '/api/v1/verify', { method: 'POST', body: { token: qbToken, app: 'auth' } });
  check('新 token 验 auth 401', vAuthNew.status === 401, vAuthNew.status + ' ' + vAuthNew.text);
  const adminByQb = await api(BASE, '/api/v1/admin/state', { token: qbToken });
  check('quizbook token 访问 auth 管理被拒', adminByQb.status === 401 || adminByQb.status === 403, adminByQb.status + ' ' + adminByQb.text);

  // 重放同一 code
  const replay = await api(BASE, '/api/v1/oauth/token', {
    method: 'POST',
    body: { grant_type: 'authorization_code', code: code1, client_id: 'quizbook', redirect_uri: REDIRECT, code_verifier: verifier1 },
  });
  check('同一 code 重放失败', replay.status === 400, replay.status + ' ' + replay.text);

  // 错误 verifier / 错误 redirect_uri / 错误 client_id / 过期 code
  const verifier2 = pkceVerifier();
  const consent2 = await api(BASE, '/api/v1/oauth/consent', {
    method: 'POST', token: aliceAuth,
    body: {
      client_id: 'quizbook', redirect_uri: REDIRECT, state: 'state-two',
      code_challenge: pkceChallenge(verifier2), code_challenge_method: 'S256',
    },
  });
  const code2 = new URL(consent2.json.redirect_url, 'http://x').searchParams.get('code');
  const badVerifier = await api(BASE, '/api/v1/oauth/token', {
    method: 'POST',
    body: { grant_type: 'authorization_code', code: code2, client_id: 'quizbook', redirect_uri: REDIRECT, code_verifier: 'wrong-verifier-00000000000000000000000000000000000000' },
  });
  check('错误 verifier 失败', badVerifier.status === 400, badVerifier.status + ' ' + badVerifier.text);

  const badRedirect = await api(BASE, '/api/v1/oauth/token', {
    method: 'POST',
    body: { grant_type: 'authorization_code', code: code2, client_id: 'quizbook', redirect_uri: 'quizbook://evil/cb', code_verifier: verifier2 },
  });
  check('错误 redirect_uri 失败', badRedirect.status === 400, badRedirect.status + ' ' + badRedirect.text);

  const badClient = await api(BASE, '/api/v1/oauth/token', {
    method: 'POST',
    body: { grant_type: 'authorization_code', code: code2, client_id: 'auth', redirect_uri: REDIRECT, code_verifier: verifier2 },
  });
  check('错误 client_id 失败', badClient.status === 400, badClient.status + ' ' + badClient.text);

  // 过期 code：直接往库里插一条过去时间的授权码
  const expiredCode = crypto.randomBytes(24).toString('base64url');
  db.prepare(`INSERT INTO oauth_codes(code, account_id, app_id, redirect_uri, code_challenge, code_challenge_method,
      scope, device_name, ip, user_agent, created_at, expires_at, used_at)
      VALUES(?,?,?,?,?,?,?,?,?,?,?,?,NULL)`)
    .run(expiredCode, 'u1', 'quizbook', REDIRECT, pkceChallenge(verifier2), 'S256', 'profile', 't', '127.0.0.1', 'test',
      new Date(Date.now() - 60 * 1000).toISOString(), new Date(Date.now() - 1000).toISOString());
  const expired = await api(BASE, '/api/v1/oauth/token', {
    method: 'POST',
    body: { grant_type: 'authorization_code', code: expiredCode, client_id: 'quizbook', redirect_uri: REDIRECT, code_verifier: verifier2 },
  });
  check('过期 code 失败', expired.status === 400, expired.status + ' ' + expired.text);

  // ---- 撤销授权后重新 consent 可重新激活 ----
  const revoke = await api(BASE, '/api/v1/oauth/authorizations/quizbook/revoke', { method: 'POST', token: aliceAuth });
  check('撤销授权成功', revoke.status === 200, revoke.status + ' ' + revoke.text);
  const st2 = await api(BASE, '/api/v1/oauth/status?client_id=quizbook', { token: aliceAuth });
  check('撤销后 status.authorized=false', st2.status === 200 && st2.json.authorized === false, JSON.stringify(st2.json));

  // 撤销授权后：OAuth 换出的 token 立即失效；账号中心会话与密码登录会话不受影响。
  const vQbRevoked = await api(BASE, '/api/v1/verify', { method: 'POST', body: { token: qbToken, app: 'quizbook' } });
  const meQbRevoked = await api(BASE, '/api/v1/auth/me', { token: qbToken });
  check('撤销授权后 OAuth token verify 401', vQbRevoked.status === 401, vQbRevoked.status + ' ' + vQbRevoked.text);
  check('撤销授权后 OAuth token me 401', meQbRevoked.status === 401, meQbRevoked.status + ' ' + meQbRevoked.text);
  const meAuthStill = await api(BASE, '/api/v1/auth/me', { token: aliceAuth });
  check('撤销授权后账号中心 token 仍有效', meAuthStill.status === 200 && meAuthStill.json.user.id === 'u1', meAuthStill.status + ' ' + meAuthStill.text);
  const loginPw = await api(BASE, '/api/v1/auth/login', { method: 'POST', body: { name: 'alice', password: 'alice12345', deviceName: 'pw-device' } });
  const pwToken = loginPw.json && loginPw.json.token;
  check('同账号密码登录 QuizBook 成功', loginPw.status === 200 && !!pwToken, loginPw.status + ' ' + loginPw.text);
  const vPw = await api(BASE, '/api/v1/verify', { method: 'POST', body: { token: pwToken, app: 'quizbook' } });
  check('密码登录产生的 QuizBook token 仍有效', vPw.status === 200, vPw.status + ' ' + vPw.text);

  const verifier3 = pkceVerifier();
  const consent3 = await api(BASE, '/api/v1/oauth/consent', {
    method: 'POST', token: aliceAuth,
    body: {
      client_id: 'quizbook', redirect_uri: REDIRECT, state: 'state-three',
      code_challenge: pkceChallenge(verifier3), code_challenge_method: 'S256',
    },
  });
  check('再次 consent 成功', consent3.status === 200, consent3.status + ' ' + consent3.text);
  const st3 = await api(BASE, '/api/v1/oauth/status?client_id=quizbook', { token: aliceAuth });
  check('重新 consent 后授权恢复', st3.status === 200 && st3.json.authorized === true, JSON.stringify(st3.json));

  const authzList = await api(BASE, '/api/v1/oauth/authorizations', { token: aliceAuth });
  check('授权列表含 quizbook', authzList.status === 200 &&
    authzList.json.authorizations.some((a) => a.app === 'quizbook' && a.appName), JSON.stringify(authzList.json));

  // ---- 交换不影响已有 auth 会话 ----
  const meAuth = await api(BASE, '/api/v1/auth/me', { token: aliceAuth });
  check('旧 auth token 仍有效', meAuth.status === 200 && meAuth.json.user.id === 'u1', meAuth.status + ' ' + meAuth.text);
  const sessions = await api(BASE, '/api/v1/sessions', { token: aliceAuth });
  const authSess = sessions.json.sessions.find((s) => s.app === 'auth');
  const qbSess = sessions.json.sessions.find((s) => s.app === 'quizbook');
  check('会话列表仍含 auth 会话', !!authSess, JSON.stringify(sessions.json.sessions));
  check('交换产生新 quizbook 会话', !!qbSess, JSON.stringify(sessions.json.sessions));
  const authPayload = decodePayload(aliceAuth);
  const qbPayload = decodePayload(qbToken);
  check('新 token 会话与旧 auth 会话不同', authPayload.sid !== qbPayload.sid, authPayload.sid + ' / ' + qbPayload.sid);

  // ---- set-password ----
  const regBob = await api(BASE, '/api/v1/auth/register', {
    method: 'POST', body: { name: 'bob', password: 'bob123456', invite: 'TEST123' },
  });
  const bobToken = regBob.json.token;
  const setPw = await api(BASE, '/api/v1/auth/set-password', { method: 'POST', token: bobToken, body: { newPassword: 'bobNew9876' } });
  check('set-password 成功', setPw.status === 200 && setPw.json.user.mustChangePassword === false, setPw.status + ' ' + setPw.text);
  const loginOld = await api(BASE, '/api/v1/auth/login', { method: 'POST', body: { name: 'bob', password: 'bob123456' } });
  check('旧密码不可登录', loginOld.status === 401, loginOld.status + ' ' + loginOld.text);
  const loginNew = await api(BASE, '/api/v1/auth/login', { method: 'POST', body: { name: 'bob', password: 'bobNew9876' } });
  check('新密码可登录', loginNew.status === 200 && !!loginNew.json.token, loginNew.status + ' ' + loginNew.text);
} catch (e) {
  check('测试过程未抛异常', false, e && e.stack || String(e));
} finally {
  try { if (server) await server.close(); } catch (e) {}
  try { fs.rmSync(DATA, { recursive: true, force: true }); } catch (e) {}
}

const bad = checks.filter((x) => !x[1]);
console.log('\n' + (checks.length - bad.length) + '/' + checks.length + ' passed');
process.exit(bad.length ? 1 : 0);
