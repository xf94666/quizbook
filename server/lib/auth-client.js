// QuizBook 作为接入应用：连接独立账号中心（auth-center）。
// - 设了 QUIZBOOK_AUTH_URL 就只连这个外部地址；
// - 否则在进程内用 auth-center 导出的 createAuthServer 起一个随机端口的本地服务，共用同一个 DATA 目录。
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const AUTH_CENTER_ROOT = path.join(__dirname, '..', '..', 'auth-center');

let center = null;

// 启动或连接账号中心。返回 { url, inProcess, close }。
export async function startAuthCenterOrConnect({ dataDir } = {}) {
  if (center) return center;
  const external = String(process.env.QUIZBOOK_AUTH_URL || '').trim();
  if (external) {
    center = {
      url: external.replace(/\/+$/, ''),
      inProcess: false,
      close: async () => {},
    };
    return center;
  }
  const { createAuthServer } = await import(pathToFileURL(path.join(AUTH_CENTER_ROOT, 'server.mjs')).href);
  const service = await createAuthServer({ dataDir, host: '127.0.0.1', port: 0 });
  center = {
    url: service.url,
    port: service.port,
    inProcess: true,
    close: async () => { try { await service.close(); } catch (e) {} },
  };
  return center;
}

// 解析要透传给账号中心的客户端 IP：回环连接上才信任 X-Forwarded-For 第一个值；
// 非回环直连就用 socket 地址，避免局域网直连伪造头。
function resolveIp(req) {
  const remote = String(req.socket.remoteAddress || 'unknown');
  const loopback = remote === '127.0.0.1' || remote === '::1' || remote === '::ffff:127.0.0.1';
  if (loopback) {
    const xff = String(req.headers['x-forwarded-for'] || '').split(',')[0].trim();
    if (xff) return xff;
  }
  return remote;
}

// 通用代理请求：向 auth-center 发请求，转发 Authorization 与 X-Forwarded-For。
// 返回 { status, json, text }；网络错误按 502 语义返回。
export async function authFetch(pathname, { method = 'GET', body, token, headers = {}, ip } = {}, req) {
  if (!center) throw new Error('auth-center 尚未启动');
  const url = center.url + pathname;
  const h = Object.assign({}, headers);
  if (token) h.Authorization = String(token).startsWith('Bearer ') ? token : 'Bearer ' + token;
  const clientIp = ip || (req ? resolveIp(req) : 'unknown');
  if (clientIp) h['X-Forwarded-For'] = clientIp;

  let payload;
  if (body !== undefined && body !== null) {
    payload = typeof body === 'string' ? body : JSON.stringify(body);
    h['Content-Type'] = h['Content-Type'] || 'application/json';
  }
  let res;
  try {
    res = await fetch(url, { method, headers: h, body: payload });
  } catch (e) {
    return { status: 502, json: { ok: false, error: '账号中心不可用' }, text: 'auth-center unreachable' };
  }
  const text = await res.text();
  let json = null;
  try { json = JSON.parse(text); } catch (e) {}
  return { status: res.status, json, text };
}

// 校验 token：POST /api/v1/verify { token, app:'quizbook' }。
// 有效返回原 QuizBook user 形状（id/name/groupId/groupName/role/mustChangePassword/globalRole）；失败返回 null。
export async function authenticate(token, ip, req) {
  if (!token) return null;
  const r = await authFetch('/api/v1/verify', { method: 'POST', body: { token, app: 'quizbook' }, ip }, req);
  if (r.status !== 200 || !r.json || !r.json.ok) return null;
  const u = r.json.user || {};
  return {
    id: u.id,
    name: u.name,
    groupId: u.groupId || 'g1',
    groupName: u.groupName || '我的圈子',
    role: u.role === 'admin' ? 'admin' : 'member',
    mustChangePassword: !!u.mustChangePassword,
    globalRole: u.globalRole || 'user',
  };
}
