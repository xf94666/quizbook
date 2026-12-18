// 运维小工具：管理角色和邀请码。直接改账号中心数据库，不经过 HTTP。
// 网页上的「我的 → 管理」做同样的事；这里是管理员都进不去时的后门。
// 用法：
//   node tools/admin.mjs status
//   node tools/admin.mjs role <账号> admin|member
//   node tools/admin.mjs create-admin <账号> <初始密码>   （首次登录必须改密）
//   node tools/admin.mjs invite-required on|off
//   node tools/admin.mjs invite-code <新码>
// 可选：--data <数据目录>，默认 data/ 或 QUIZBOOK_DATA
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { openAuthDb, authDbPath } from '../auth-center/lib/db.js';
import { createAdminAccount, getInviteConfig, setInviteConfig, setRoleByName } from '../auth-center/lib/auth.js';

const ROOT = path.join(path.dirname(fileURLToPath(import.meta.url)), '..');
let dataDir = process.env.QUIZBOOK_DATA ? path.resolve(process.env.QUIZBOOK_DATA) : path.join(ROOT, 'data');
const rest = [];
const argv = process.argv.slice(2);
for (let i = 0; i < argv.length; i++) {
  if (argv[i] === '--data' && argv[i + 1]) dataDir = path.resolve(argv[++i]);
  else rest.push(argv[i]);
}

function fail(msg) {
  console.error(msg);
  process.exit(1);
}

function findUser(db, name) {
  const lower = String(name || '').trim().toLowerCase();
  return db.prepare('SELECT id, name, role, must_change_password, created_at FROM users WHERE name_lower = ?').get(lower);
}

function status() {
  const db = openAuthDb(dataDir);
  const users = db.prepare('SELECT id, name, role, must_change_password, created_at FROM users ORDER BY id').all();
  const invite = getInviteConfig(dataDir);
  console.log('数据库: ' + authDbPath(dataDir));
  console.log('账号: ' + users.length + ' 个');
  users.forEach((u) => {
    console.log('  ' + u.id + '  ' + u.name + '  [' + (u.role || 'member') + ']' +
      (u.must_change_password ? ' [需改密]' : '') + '  ' + (u.created_at || ''));
  });
  console.log('邀请码: ' + invite.code + '（' + (invite.required ? '注册要填' : '注册不用填') + '）');
}

function setRole(name, role) {
  if (role !== 'admin' && role !== 'member') fail('角色只能是 admin 或 member');
  const db = openAuthDb(dataDir);
  const row = findUser(db, name);
  if (!row) fail('没有这个账号: ' + name);
  try {
    setRoleByName(dataDir, name, role);
  } catch (e) {
    fail(String(e.message || e));
  }
  console.log('已把 ' + name + '（' + row.id + '）设为 ' + role);
  const admins = Number(db.prepare("SELECT COUNT(*) AS n FROM users WHERE role = 'admin'").get().n) || 0;
  if (!admins) console.error('注意：现在一个管理员都没有了，网页管理面板进不去，改回来用这个命令。');
}

function setRequired(v) {
  if (!/^(on|off)$/i.test(String(v || ''))) fail('只能填 on 或 off');
  try {
    const cfg = setInviteConfig(dataDir, { required: String(v).toLowerCase() === 'on' });
    console.log('邀请码 ' + cfg.code + '：注册' + (cfg.required ? '需要填' : '不用填'));
  } catch (e) { fail(String(e.message || e)); }
}

function setCode(code) {
  if (!code) fail('要给一个新的邀请码');
  try {
    const cfg = setInviteConfig(dataDir, { code });
    console.log('邀请码已改为 ' + cfg.code + '（注册' + (cfg.required ? '需要填' : '不用填') + '）');
  } catch (e) { fail(String(e.message || e)); }
}

function addAdmin(name, password) {
  if (!name || !password) fail('用法: create-admin <账号> <初始密码>');
  try {
    const u = createAdminAccount(dataDir, name, password);
    console.log('已创建管理员 ' + u.name + '（' + u.id + '），初始密码 ' + password + '；第一次登录必须改密。');
  } catch (e) { fail(String(e.message || e)); }
}

const [cmd, ...tail] = rest;
if (!cmd || cmd === 'status') status();
else if (cmd === 'role') setRole(tail[0], tail[1]);
else if (cmd === 'create-admin') addAdmin(tail[0], tail[1]);
else if (cmd === 'invite-required') setRequired(tail[0]);
else if (cmd === 'invite-code') setCode(tail[0]);
else fail('不认识的命令: ' + cmd + '\n可用：status | role <账号> admin|member | create-admin <账号> <初始密码> | invite-required on|off | invite-code <新码>');
