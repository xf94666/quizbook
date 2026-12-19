// 账号中心页面静态守卫：纯 Node，不启动 Chrome / ADB / 远端部署。
// 校验：两套视图与关键 id 齐全、管理元素默认隐藏、普通用户区块不含管理入口文字、
// 登录页不含版本/时长/时间信息、注册携带 issueToken:false；并起本地服务冒烟出页面与 health CORS。
// 跑法：node tests/auth-center-ui-guard-test.mjs
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { createAuthServer } from '../auth-center/server.mjs';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const HTML = path.join(ROOT, 'auth-center', 'web', 'index.html');
const checks = [];

function check(name, ok, extra = '') {
  checks.push([name, !!ok, extra]);
  console.log((ok ? 'PASS ' : 'FAIL ') + name + (extra ? ' :: ' + extra : ''));
}

const html = fs.readFileSync(HTML, 'utf8');

// 静态写在 markup 里的 id
const staticIds = [
  // 登录/注册 / OAuth / 服务器配置
  'auth-view', 'oauth-view', 'server-view', 'server-status', 'btn-server-refresh', 'btn-server-switch',
  'server-list', 'srv-name', 'srv-url', 'btn-srv-add', 'btn-srv-back',
  // 普通用户
  'user-view', 'acc-name', 'acc-id', 'acc-role', 'acc-global-role', 'acc-status',
  'pw-old', 'pw-new', 'btn-change-pw', 'auth-apps', 'my-sessions', 'my-activity', 'btn-logout',
  // 管理员
  'admin-view', 'admin-server', 'admin-me-name', 'admin-server-name', 'admin-server-url',
  'admin-server-status', 'admin-server-apps', 'btn-admin-switch-server',
  'admin-accounts', 'admin-sessions', 'admin-apps', 'app-select', 'btn-reload-members',
  'new-app-id', 'new-app-name', 'btn-create-app', 'app-members', 'member-account-id',
  'member-role', 'btn-add-member', 'invite-panel',
];
staticIds.forEach((id) => check('关键 id 存在: #' + id, html.includes('id="' + id + '"')));

// invite-code 由脚本动态生成
check('动态 id 存在: #invite-code', html.includes("codeInput.id = 'invite-code'"));

// 两套视图默认隐藏
const userViewTag = /<section[^>]*id="user-view"[^>]*>/.exec(html);
const adminViewTag = /<section[^>]*id="admin-view"[^>]*>/.exec(html);
check('user-view 默认 hidden', !!userViewTag && /\bhidden\b/.test(userViewTag[0]));
check('admin-view 默认 hidden', !!adminViewTag && /\bhidden\b/.test(adminViewTag[0]));

// 登录页不得展示服务器版本 / 运行时长 / 服务器时间
['服务器版本', '版本号', '运行时长', '服务器时间', '当前时间', 'uptime'].forEach((kw) => {
  check('登录页不含敏感信息: ' + kw, !html.includes(kw));
});

// 注册请求携带 issueToken:false（账号中心页面注册不留空设备会话）
check('注册请求携带 issueToken:false', /issueToken:\s*false/.test(html));

// 普通用户区块不得出现管理入口文字；管理入口只属于 admin-view
const uStart = html.indexOf('id="user-view"');
const aStart = html.indexOf('id="admin-view"');
const userBlock = uStart >= 0 && aStart > uStart ? html.slice(uStart, aStart) : '';
check('user-view 区块可定位', !!userBlock);
['管理员区', '全部账号', '全部会话', '邀请码', '新建应用', '添加成员'].forEach((kw) => {
  check('user-view 不含管理入口文字: ' + kw, !userBlock.includes(kw));
});

// 本地服务冒烟：页面可出、health 带 CORS
let server;
try {
  const dataDir = fs.mkdtempSync(path.join(os.tmpdir(), 'ac-ui-guard-'));
  server = await createAuthServer({ dataDir, host: '127.0.0.1', port: 0 });
  const page = await fetch(server.url + '/');
  const pageText = await page.text();
  check('本地服务返回账号中心页面', page.status === 200 &&
    pageText.includes('id="user-view"') && pageText.includes('id="admin-view"'), 'status=' + page.status);
  const health = await fetch(server.url + '/api/v1/health');
  check('health 200 且带 Access-Control-Allow-Origin: *',
    health.status === 200 && health.headers.get('access-control-allow-origin') === '*', 'status=' + health.status);
} catch (e) {
  check('本地服务冒烟未抛异常', false, e && e.stack || String(e));
} finally {
  try { if (server) await server.close(); } catch (e) {}
}

const bad = checks.filter((x) => !x[1]);
console.log('\n' + (checks.length - bad.length) + '/' + checks.length + ' passed');
process.exit(bad.length ? 1 : 0);
