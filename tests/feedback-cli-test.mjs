// 反馈 CLI 回归：联网登录、权限校验、list/show/status/resolve/history/search/pull、独立配置保存。
// 跑法：node tests/feedback-cli-test.mjs
import { spawn, spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const PORT = 8756;
const BASE = 'http://127.0.0.1:' + PORT;
const DATA = fs.mkdtempSync(path.join(os.tmpdir(), 'qb-fbcli-data-'));
const CLI_HOME = fs.mkdtempSync(path.join(os.tmpdir(), 'qb-fbcli-home-'));
const OUT = fs.mkdtempSync(path.join(os.tmpdir(), 'qb-fbcli-out-'));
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
  const h = {};
  if (opt.token) h.Authorization = 'Bearer ' + opt.token;
  if (opt.body) h['Content-Type'] = 'application/json';
  const r = await fetch(BASE + p, { method: opt.method || 'GET', headers: h, body: opt.body ? JSON.stringify(opt.body) : undefined });
  return { status: r.status, json: await r.json().catch(() => null) };
}
function cli(args) {
  return spawnSync(process.execPath, [path.join(ROOT, 'tools', 'feedback.mjs')].concat(args), {
    encoding: 'utf8',
    env: { ...process.env, QUIZBOOK_CLI_HOME: CLI_HOME },
  });
}
try {
  await waitServer();
  const boss = (await api('/api/v1/auth/register', { method: 'POST', body: { name: 'boss', password: 'boss12345', invite: 'TEST123' } })).json.token;
  const member = (await api('/api/v1/auth/register', { method: 'POST', body: { name: 'mem', password: 'mem12345', invite: 'TEST123' } })).json.token;
  spawnSync(process.execPath, [path.join(ROOT, 'tools', 'admin.mjs'), '--data', DATA, 'role', 'boss', 'admin'], { encoding: 'utf8' });
  await api('/api/v1/feedback', { method: 'POST', token: member, body: { message: '按钮发出去了', category: 'ui', page: 'me', logs: 'line1\nline2' } });
  await api('/api/v1/feedback', { method: 'POST', token: member, body: { message: '斑马关键词动画卡顿', category: 'feature', page: 'home' } });

  const noLogin = cli(['list']);
  check('未登录时 list 提示先登录', noLogin.status !== 0 && noLogin.stderr.includes('login'), noLogin.stderr.trim());

  const memberLogin = cli(['login', 'mem', 'mem12345', '--server', BASE]);
  check('普通成员不能登录反馈 CLI', memberLogin.status !== 0 && memberLogin.stderr.includes('不是管理员'), memberLogin.stderr.trim());
  check('普通成员失败时不保存登录状态', !fs.existsSync(path.join(CLI_HOME, 'QuizBook', 'cli.json')));

  const bossLogin = cli(['login', 'boss', 'boss12345', '--server', BASE]);
  check('管理员登录成功并保存独立配置', bossLogin.status === 0 && fs.existsSync(path.join(CLI_HOME, 'QuizBook', 'cli.json')), bossLogin.stderr.trim() || bossLogin.stdout.trim());

  const list = cli(['list']);
  check('CLI 能联网列出反馈', list.status === 0 && list.stdout.includes('按钮发出去了') && list.stdout.includes('待受理 2'), list.stderr.trim() || list.stdout.trim());
  const idLine = (list.stdout.match(/fb_[a-z0-9_]+/) || [''])[0];
  check('列表里带反馈 ID', /^fb_/.test(idLine), idLine);

  const show = cli(['show', idLine]);
  check('CLI 能查看完整日志', show.status === 0 && show.stdout.includes('line1\nline2'), show.stderr.trim());

  // done 不带字段：服务端校验，CLI 原样输出错误并以非 0 退出。
  const stFail = cli(['status', idLine, 'done']);
  check('CLI 标记完成缺字段时失败并提示原因分析', stFail.status !== 0 && stFail.stderr.includes('原因分析'), stFail.stderr.trim());

  // resolve 带字段完成（支持 --flag=value 与中文/空格值）。
  const resolve = cli(['resolve', idLine, '--root-cause=按钮被底部导航遮挡', '--fix', '下移按钮并加大点击区域', '--verification', '安卓复测通过', '--version=0.5.4']);
  check('CLI resolve 记录总结并标记完成', resolve.status === 0 && resolve.stdout.includes('已完成') && resolve.stdout.includes('已完成'), resolve.stderr.trim() || resolve.stdout.trim());

  const showDone = cli(['show', idLine]);
  check('show 展示处理总结各字段',
    showDone.status === 0 && showDone.stdout.includes('处理总结') && showDone.stdout.includes('原因：按钮被底部导航遮挡') &&
    showDone.stdout.includes('修改内容：下移按钮并加大点击区域') && showDone.stdout.includes('验证：安卓复测通过') &&
    showDone.stdout.includes('修复版本：0.5.4') && showDone.stdout.includes('完成时间：') && showDone.stdout.includes('完成人：boss'),
    showDone.stderr.trim() || showDone.stdout.trim());

  // 历史搜索只看已完成；全部搜索命中未完成工单。
  const historyAll = cli(['history']);
  check('history 列出已完成工单', historyAll.status === 0 && historyAll.stdout.includes(idLine) && historyAll.stdout.includes('历史记录'), historyAll.stderr.trim() || historyAll.stdout.trim());
  const historyZebra = cli(['history', '斑马']);
  check('history 关键词不命中未完成工单', historyZebra.status === 0 && !historyZebra.stdout.includes('斑马关键词动画卡顿'), historyZebra.stderr.trim() || historyZebra.stdout.trim());
  const searchZebra = cli(['search', '斑马']);
  check('search 关键词命中全部工单', searchZebra.status === 0 && searchZebra.stdout.includes('斑马关键词动画卡顿'), searchZebra.stderr.trim() || searchZebra.stdout.trim());

  // resolve 缺字段失败。
  const secondId = (searchZebra.stdout.match(/fb_[a-z0-9_]+/) || [''])[0];
  const resolveFail = cli(['resolve', secondId, '--root-cause', '只填了原因']);
  check('CLI resolve 缺修改内容时失败', resolveFail.status !== 0 && resolveFail.stderr.includes('修改内容'), resolveFail.stderr.trim());

  const pull = cli(['pull', '--out', OUT]);
  const f1Json = path.join(OUT, idLine + '.json');
  check('CLI 能导出反馈包到本地', pull.status === 0 && fs.existsSync(path.join(OUT, 'summary.md')) && fs.existsSync(f1Json) && fs.existsSync(path.join(OUT, idLine + '.log')), pull.stderr.trim() || pull.stdout.trim());
  const summaryMd = fs.readFileSync(path.join(OUT, 'summary.md'), 'utf8');
  check('pull 的 summary.md 含处理总结', summaryMd.includes('**处理总结：**') && summaryMd.includes('原因：按钮被底部导航遮挡') && summaryMd.includes('修复版本：0.5.4'), summaryMd.slice(-400));
  const pulledJson = JSON.parse(fs.readFileSync(f1Json, 'utf8'));
  check('pull 导出的 JSON 含修复记录字段',
    pulledJson.rootCause === '按钮被底部导航遮挡' && pulledJson.fixSummary === '下移按钮并加大点击区域' &&
    pulledJson.verification === '安卓复测通过' && pulledJson.fixedVersion === '0.5.4' && !!pulledJson.resolvedAt && pulledJson.resolvedBy === 'boss',
    JSON.stringify(pulledJson));

  const logout = cli(['logout']);
  check('CLI 能退出登录清掉配置', logout.status === 0 && !fs.existsSync(path.join(CLI_HOME, 'QuizBook', 'cli.json')));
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
