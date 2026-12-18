// 版本号一致性回归：android/version.txt 是唯一事实来源。
// 跑法：node tests/version-consistency-test.mjs
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const checks = [];
function check(name, ok, extra = '') {
  checks.push([name, !!ok, extra]);
  console.log((ok ? 'PASS ' : 'FAIL ') + name + (extra ? ' :: ' + extra : ''));
}
function read(rel) {
  return fs.readFileSync(path.join(ROOT, rel), 'utf8');
}

const version = read('android/version.txt').trim();
check('android/version.txt 是 MAJOR.MINOR.PATCH', /^\d+\.\d+\.\d+$/.test(version), version);

const readmeMatch = read('README.md').match(/当前版本\s*`([^`]+)`/);
check('README.md 当前版本与 version.txt 一致', !!readmeMatch && readmeMatch[1] === version, readmeMatch ? readmeMatch[1] : '未找到当前版本标记');

const serverJs = read('server/server.js');
const serverMatch = serverJs.match(/function appVersion\(\)[\s\S]*?return\s+'([^']+)';/);
check('server/server.js appVersion 兜底版本一致', !!serverMatch && serverMatch[1] === version, serverMatch ? serverMatch[1] : '未找到 appVersion 兜底版本');

const appJs = read('web/js/app.js');
const appFnMatch = appJs.match(/function appVersion\(\)[\s\S]*?\n  \}/);
const appVersions = appFnMatch ? Array.from(appFnMatch[0].matchAll(/'(\d+\.\d+\.\d+)'/g), (m) => m[1]) : [];
check('web/js/app.js appVersion 兜底版本一致', appVersions.length >= 2 && appVersions.every((v) => v === version), appVersions.join(', ') || '未找到 appVersion 兜底版本');

const bad = checks.filter((x) => !x[1]);
console.log('\n' + (checks.length - bad.length) + '/' + checks.length + ' passed');
process.exit(bad.length ? 1 : 0);