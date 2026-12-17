#!/usr/bin/env node
// QuizBook 反馈 CLI（联网读取服务器上的用户反馈）
//
// 用法：
//   node tools/feedback.mjs login <账号> [密码] --server <服务器地址>   （首次登录必填，或用 QUIZBOOK_SERVER）
//   node tools/feedback.mjs list
//   node tools/feedback.mjs show <反馈ID>
//   node tools/feedback.mjs status <反馈ID> new|processing|done [--root-cause ... --fix ... --verification ... --version ...]
//   node tools/feedback.mjs resolve <反馈ID> --root-cause <原因> --fix <修改内容> [--verification <验证>] [--version <版本>]
//   node tools/feedback.mjs history [关键词] / search <关键词>
//   node tools/feedback.mjs pull [--out 目录]     导出 JSON / 日志 / summary.md 到本地，方便照着改代码
//   node tools/feedback.mjs logout
//   node tools/feedback.mjs whoami
//
// 登录 token 独立保存在 %APPDATA%\QuizBook\cli.json（Windows）或 ~/.config/quizbook/cli.json，
// 不与浏览器/Windows 版共享，也不读取服务器数据库文件。

import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import http from 'node:http';
import https from 'node:https';
import readline from 'node:readline';

const DEFAULT_SERVER = '';

function configPath() {
  const base = process.env.QUIZBOOK_CLI_HOME || process.env.APPDATA ||
    (process.platform === 'darwin' ? path.join(os.homedir(), 'Library', 'Application Support') : path.join(os.homedir(), '.config'));
  return path.join(base, 'QuizBook', 'cli.json');
}

function readConfig() {
  try { return JSON.parse(fs.readFileSync(configPath(), 'utf8')) || {}; } catch (e) { return {}; }
}

function writeConfig(cfg) {
  const p = configPath();
  fs.mkdirSync(path.dirname(p), { recursive: true });
  fs.writeFileSync(p, JSON.stringify(cfg, null, 2), { mode: 0o600 });
  try { fs.chmodSync(p, 0o600); } catch (e) {}
}

const VALUE_FLAGS = ['server', 'out', 'root-cause', 'fix', 'verification', 'version'];

function parseArgs(argv) {
  const flags = {};
  const rest = [];
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a === '--json') { flags.json = true; continue; }
    if (a === '-h' || a === '--help') { flags.help = true; continue; }
    const eq = a.indexOf('=');
    if (a.startsWith('--') && eq > 2) {
      const name = a.slice(2, eq);
      if (VALUE_FLAGS.indexOf(name) >= 0) { flags[name] = a.slice(eq + 1); continue; }
    }
    if (a.startsWith('--') && VALUE_FLAGS.indexOf(a.slice(2)) >= 0) {
      const name = a.slice(2);
      if (argv[i + 1] !== undefined) flags[name] = argv[++i];
      continue;
    }
    rest.push(a);
  }
  return { flags, rest };
}

function request(server, method, apiPath, token, body) {
  return new Promise((resolve, reject) => {
    let url;
    try { url = new URL(server.replace(/\/+$/, '') + '/api/v1' + apiPath); } catch (e) { reject(new Error('服务器地址无效：' + server)); return; }
    const isHttps = url.protocol === 'https:';
    const payload = body == null ? null : Buffer.from(JSON.stringify(body));
    const headers = { Accept: 'application/json' };
    if (token) headers.Authorization = 'Bearer ' + token;
    if (payload) { headers['Content-Type'] = 'application/json'; headers['Content-Length'] = payload.length; }
    const opts = {
      method,
      headers,
      timeout: 20000,
    };
    // 测试服务器常用自签证书，允许忽略证书错误（只影响本 CLI 自己）
    if (isHttps) opts.rejectUnauthorized = false;
    const lib = isHttps ? https : http;
    const req = lib.request(url, opts, (res) => {
      const chunks = [];
      res.on('data', (d) => chunks.push(d));
      res.on('end', () => {
        const text = Buffer.concat(chunks).toString('utf8');
        let json = null;
        try { json = JSON.parse(text); } catch (e) {}
        resolve({ status: res.statusCode || 0, json, text });
      });
    });
    req.on('timeout', () => { req.destroy(new Error('连接超时：' + url.origin)); });
    req.on('error', (e) => reject(new Error('连接服务器失败（' + url.origin + '）：' + (e.code || e.message))));
    if (payload) req.write(payload);
    req.end();
  });
}

function fail(msg, code = 1) {
  console.error(msg);
  process.exit(code);
}

async function promptLine(question) {
  const rl = readline.createInterface({ input: process.stdin, output: process.stdout });
  return new Promise((resolve) => {
    let answered = false;
    const onClose = () => { if (!answered) resolve(''); };
    rl.on('close', onClose);
    rl.question(question, (ans) => { answered = true; rl.close(); resolve(ans); });
  });
}

function pad(n) { return String(n).padStart(2, '0'); }
function fmtTime(s) {
  const d = new Date(s);
  if (isNaN(d.getTime())) return String(s || '');
  return d.getFullYear() + '-' + pad(d.getMonth() + 1) + '-' + pad(d.getDate()) + ' ' + pad(d.getHours()) + ':' + pad(d.getMinutes());
}
function categoryLabel(c) { return c === 'feature' ? '功能异常' : (c === 'other' ? '其他' : '界面显示'); }
function statusLabel(s) { return s === 'done' ? '已完成' : (s === 'processing' || s === 'read' ? '处理中' : '待受理'); }

// 把命令行参数组装成状态更新请求体；未传的字段不带上，由服务端回退已有值。
function statusBody(flags, status) {
  const body = { status };
  if (flags['root-cause'] !== undefined) body.rootCause = flags['root-cause'];
  if (flags.fix !== undefined) body.fixSummary = flags.fix;
  if (flags.verification !== undefined) body.verification = flags.verification;
  if (flags.version !== undefined) body.fixedVersion = flags.version;
  return body;
}

function snippet(s, max = 100) {
  const t = String(s || '').replace(/\s+/g, ' ').trim();
  return t.length > max ? t.slice(0, max) + '…' : t;
}

// 处理总结（原因 / 修改内容 / 验证 / 修复版本 / 完成时间 / 完成人）。
function summaryLines(f, prefix = '') {
  const lines = [];
  if (!f.rootCause && !f.fixSummary && !f.verification && !f.fixedVersion && !f.resolvedAt) return lines;
  lines.push(prefix + '处理总结：');
  lines.push(prefix + '原因：' + (f.rootCause || '-'));
  lines.push(prefix + '修改内容：' + (f.fixSummary || '-'));
  lines.push(prefix + '验证：' + (f.verification || '-'));
  lines.push(prefix + '修复版本：' + (f.fixedVersion || '-'));
  lines.push(prefix + '完成时间：' + fmtTime(f.resolvedAt) + '  完成人：' + (f.resolvedBy || '-'));
  return lines;
}

function renderList(r, historyOnly) {
  const items = r.items || [];
  const head = historyOnly
    ? '历史记录共 ' + (r.total || 0) + ' 条已完成反馈'
    : '共 ' + (r.total || 0) + ' 条反馈，待受理 ' + (r.unread || 0) + ' 条，处理中 ' + (r.processing || 0) + ' 条，已完成 ' + (r.done || 0) + ' 条';
  console.log(head);
  if (!items.length) return;
  for (const f of items) {
    const msg = snippet(f.message);
    console.log('[' + statusLabel(f.status) + '] ' + f.id + '  ' + fmtTime(f.createdAt) + '  ' + (f.userName || f.userId) +
      '  ' + categoryLabel(f.category) + (f.page ? '  @' + f.page : '') + '  v' + (f.appVersion || '?'));
    console.log('    ' + msg);
    if (f.rootCause || f.fixSummary) {
      console.log('    原因：' + snippet(f.rootCause));
      console.log('    修改内容：' + snippet(f.fixSummary));
      if (f.verification) console.log('    验证：' + snippet(f.verification));
      if (f.fixedVersion) console.log('    修复版本：' + f.fixedVersion);
      if (f.resolvedAt) console.log('    完成时间：' + fmtTime(f.resolvedAt) + '  完成人：' + (f.resolvedBy || '-'));
    }
  }
}

function requireLogin(cfg) {
  if (!cfg.token) fail('还没有登录。先运行：quizbook-feedback login <管理员账号>');
  return cfg.token;
}

async function apiCall(cfg, method, apiPath, body, flags) {
  const server = (flags && flags.server) || cfg.server || DEFAULT_SERVER;
  const token = requireLogin(cfg);
  let res;
  try { res = await request(server, method, apiPath, token, body); }
  catch (e) { fail(e.message); }
  if (res.status === 401) fail('登录已失效或未登录，请重新运行：quizbook-feedback login <管理员账号>');
  if (res.status === 403) fail((res.json && res.json.error) || '没有权限：这个账号不是管理员');
  if (res.status >= 400 || !res.json || res.json.ok === false) {
    fail((res.json && res.json.error) || ('请求失败：HTTP ' + res.status));
  }
  return res.json;
}

function printHelp() {
  console.log([
    'QuizBook 反馈 CLI',
    '',
    '  login <账号> [密码] [--server 地址]   登录管理员账号并保存 token（首次用 --server 指定服务器地址）',
    '  whoami                               查看当前登录账号和服务器',
    '  list                                 列出服务器上的用户反馈（含各状态计数）',
    '  show <反馈ID>                        查看一条反馈的完整描述、环境、日志和处理总结',
    '  status <反馈ID> new|processing|done  更新反馈状态（done 可附 --root-cause/--fix/--verification/--version）',
    '  resolve <反馈ID> --root-cause <原因> --fix <修改内容>',
    '             [--verification <验证>] [--version <版本>]  记录原因与修改内容并标记完成',
    '  history [关键词] [--json]            搜索已完成工单的修复记录',
    '  search <关键词> [--json]             搜索全部工单（描述、原因、修改内容、验证、版本、修改项等）',
    '  pull [--out 目录]                     把全部反馈导出到本地目录（默认 ./feedback-inbox，含 summary.md 和每条日志）',
    '  logout                               清除本机保存的登录状态',
    '',
    '选项：--root-cause=... / --fix=... 等等价写法也支持；--json 输出结构化 JSON。',
    '配置（token/服务器）单独保存在：' + configPath(),
    '本 CLI 必须联网访问服务器，不读取服务器上的数据库文件。',
  ].join('\n'));
}

async function main() {
  const { flags, rest } = parseArgs(process.argv.slice(2));
  const cmd = rest[0] || '';
  if (flags.help || !cmd || cmd === 'help') { printHelp(); return; }

  if (cmd === 'login') {
    const server = (flags.server || process.env.QUIZBOOK_SERVER || readConfig().server || DEFAULT_SERVER || '').replace(/\/+$/, '');
    if (!server) fail('首次登录请用 --server 指定服务器地址，例如：quizbook-feedback login admin --server https://你的地址/quizbook');
    let name = rest[1];
    let password = rest[2];
    if (!name) name = (await promptLine('管理员账号：')).trim();
    if (!name) fail('缺少账号');
    if (!password) password = process.env.QUIZBOOK_PASSWORD || await promptLine('密码：');
    if (!password) fail('缺少密码');
    let res;
    try { res = await request(server, 'POST', '/auth/login', null, { name, password }); }
    catch (e) { fail(e.message); }
    if (res.status >= 400 || !res.json || !res.json.ok) fail((res.json && res.json.error) || ('登录失败：HTTP ' + res.status));
    const user = res.json.user || {};
    if (user.role !== 'admin') fail('这个账号不是管理员，不能读取反馈。');
    if (res.json.mustChangePassword) fail('这个账号要求先改初始密码，请先在网页/Windows 版登录后改密码，再回来登录。');
    const cfg = readConfig();
    cfg.server = server;
    cfg.token = res.json.token;
    cfg.user = { id: user.id, name: user.name, role: user.role };
    cfg.savedAt = new Date().toISOString();
    writeConfig(cfg);
    console.log('已登录：' + user.name + '（管理员） @ ' + server);
    console.log('登录状态已保存到：' + configPath());
    return;
  }

  if (cmd === 'logout') {
    const cfg = readConfig();
    const p = configPath();
    if (fs.existsSync(p)) { fs.rmSync(p); console.log('已清除登录状态：' + p); }
    else console.log('本来就没有登录状态。');
    return;
  }

  if (cmd === 'whoami') {
    const cfg = readConfig();
    if (!cfg.token) { console.log('未登录。'); return; }
    console.log((cfg.user && cfg.user.name || '?') + '（' + (cfg.user && cfg.user.role || '?') + '） @ ' + (cfg.server || DEFAULT_SERVER));
    console.log('配置：' + configPath());
    return;
  }

  const cfg = readConfig();

  if (cmd === 'list') {
    const r = await apiCall(cfg, 'GET', '/admin/feedback', null, flags);
    if (flags.json) { console.log(JSON.stringify(r, null, 2)); return; }
    renderList(r, false);
    return;
  }

  if (cmd === 'history' || cmd === 'search') {
    const q = rest[1] || '';
    const base = cmd === 'history' ? '/admin/feedback/history' : '/admin/feedback';
    const path = q ? base + '?q=' + encodeURIComponent(q) : base;
    const r = await apiCall(cfg, 'GET', path, null, flags);
    if (flags.json) { console.log(JSON.stringify(r, null, 2)); return; }
    renderList(r, cmd === 'history');
    return;
  }

  if (cmd === 'show') {
    const id = rest[1];
    if (!id) fail('用法：quizbook-feedback show <反馈ID>');
    const r = await apiCall(cfg, 'GET', '/admin/feedback/' + encodeURIComponent(id), null, flags);
    const f = r.feedback || {};
    if (flags.json) { console.log(JSON.stringify(f, null, 2)); return; }
    console.log('反馈 ' + f.id);
    console.log('状态：' + statusLabel(f.status) + '  时间：' + fmtTime(f.createdAt) + '  用户：' + (f.userName || f.userId));
    console.log('类型：' + categoryLabel(f.category) + '  页面：' + (f.page || '-') + '  版本：' + (f.appVersion || '-'));
    console.log('平台：' + (f.platform || '-'));
    console.log('');
    console.log('描述：');
    console.log(f.message || '');
    console.log('');
    console.log('环境信息：');
    try { console.log(JSON.stringify(f.diagnostics || {}, null, 2)); } catch (e) { console.log(String(f.diagnostics)); }
    console.log('');
    console.log('最近运行日志：');
    console.log(f.logs || '（无）');
    console.log('');
    console.log('修改项：');
    if (Array.isArray(f.updates) && f.updates.length) {
      for (const u of f.updates) console.log('- ' + fmtTime(u.createdAt) + ' ' + (u.authorName || '管理员') + '：' + String(u.text || '').replace(/\n/g, '\n  '));
    } else {
      console.log('（无）');
    }
    const summary = summaryLines(f);
    if (summary.length) {
      console.log('');
      console.log(summary.join('\n'));
    }
    return;
  }

  if (cmd === 'status') {
    const id = rest[1];
    const status = rest[2];
    if (!id || ['new', 'processing', 'done', 'read'].indexOf(status) < 0) fail('用法：quizbook-feedback status <反馈ID> new|processing|done');
    const body = statusBody(flags, status);
    const r = await apiCall(cfg, 'POST', '/admin/feedback/' + encodeURIComponent(id) + '/status', body, flags);
    if (flags.json) { console.log(JSON.stringify(r.feedback || {}, null, 2)); return; }
    console.log('已更新 ' + id + ' → ' + statusLabel((r.feedback && r.feedback.status) || status));
    return;
  }

  if (cmd === 'resolve') {
    const id = rest[1];
    if (!id) fail('用法：quizbook-feedback resolve <反馈ID> --root-cause <原因> --fix <修改内容> [--verification <验证>] [--version <版本>]');
    const body = statusBody(flags, 'done');
    const r = await apiCall(cfg, 'POST', '/admin/feedback/' + encodeURIComponent(id) + '/status', body, flags);
    if (flags.json) { console.log(JSON.stringify(r.feedback || {}, null, 2)); return; }
    console.log('已完成 ' + id + ' → ' + statusLabel((r.feedback && r.feedback.status) || 'done'));
    return;
  }

  if (cmd === 'pull') {
    const outDir = path.resolve(flags.out || path.join(process.cwd(), 'feedback-inbox'));
    const list = await apiCall(cfg, 'GET', '/admin/feedback', null, flags);
    const items = list.items || [];
    fs.mkdirSync(outDir, { recursive: true });
    const lines = [];
    lines.push('# QuizBook 用户反馈导出', '');
    lines.push('导出时间：' + fmtTime(new Date().toISOString()) + '  共 ' + items.length + ' 条，待受理 ' + (list.unread || 0) + ' 条', '');
    for (const it of items) {
      const r = await apiCall(cfg, 'GET', '/admin/feedback/' + encodeURIComponent(it.id), null, flags);
      const f = r.feedback || {};
      fs.writeFileSync(path.join(outDir, f.id + '.json'), JSON.stringify(f, null, 2), 'utf8');
      fs.writeFileSync(path.join(outDir, f.id + '.log'), String(f.logs || ''), 'utf8');
      lines.push('## [' + statusLabel(f.status) + '] ' + f.id + ' · ' + categoryLabel(f.category) + ' · ' + fmtTime(f.createdAt));
      lines.push('');
      lines.push('- 用户：' + (f.userName || f.userId) + '  页面：' + (f.page || '-') + '  版本：' + (f.appVersion || '-'));
      lines.push('- 平台：' + (f.platform || '-'));
      lines.push('- 文件：' + f.id + '.json / ' + f.id + '.log');
      lines.push('');
      lines.push('**描述：** ' + String(f.message || '').replace(/\n/g, '\n> '));
      lines.push('');
      const ups = Array.isArray(f.updates) ? f.updates : [];
      if (ups.length) {
        lines.push('**修改项：**');
        for (const u of ups) lines.push('- ' + fmtTime(u.createdAt) + ' ' + (u.authorName || '管理员') + '：' + String(u.text || '').replace(/\n/g, ' '));
        lines.push('');
      }
      if (f.rootCause || f.fixSummary) {
        lines.push('**处理总结：**');
        lines.push('- 原因：' + String(f.rootCause || '-').replace(/\n/g, ' '));
        lines.push('- 修改内容：' + String(f.fixSummary || '-').replace(/\n/g, ' '));
        if (f.verification) lines.push('- 验证：' + String(f.verification).replace(/\n/g, ' '));
        if (f.fixedVersion) lines.push('- 修复版本：' + f.fixedVersion);
        lines.push('- 完成时间：' + fmtTime(f.resolvedAt) + '  完成人：' + (f.resolvedBy || '-'));
        lines.push('');
      }
    }
    fs.writeFileSync(path.join(outDir, 'summary.md'), lines.join('\n'), 'utf8');
    console.log('已导出 ' + items.length + ' 条反馈到：' + outDir);
    console.log('总览：' + path.join(outDir, 'summary.md'));
    return;
  }

  fail('未知命令：' + cmd + '\n运行 quizbook-feedback --help 查看用法');
}

main().catch((e) => fail(String(e && e.message || e)));