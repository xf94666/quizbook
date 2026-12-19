// 桌面版应用内更新：版本比较、Release 资源选择、下载校验与更新流程（不访问真实 GitHub）。
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import crypto from 'node:crypto';
import { compareVersions, pickWindowsAsset, createDesktopUpdater } from '../server/lib/desktop-update.js';

const checks = [];
function check(name, ok, extra = '') {
  checks.push([name, !!ok, extra]);
  console.log((ok ? 'PASS ' : 'FAIL ') + name + (extra ? ' :: ' + extra : ''));
}

check('版本号按数字比较', compareVersions('v0.5.5', '0.5.4') > 0 && compareVersions('0.5.4', 'v0.5.4') === 0 && compareVersions('1.0.0', '0.9.9') > 0);
check('优先选择 Windows zip', pickWindowsAsset([{ name: 'quizbook.apk' }, { name: 'QuizBook-Windows.zip' }]).name === 'QuizBook-Windows.zip');
check('忽略非 Windows 压缩包', pickWindowsAsset([{ name: 'source.zip' }]) === null);

const tempRoot = fs.mkdtempSync(path.join(os.tmpdir(), 'qb-desktop-update-'));
const scriptPath = path.join(tempRoot, 'apply-update.ps1');
fs.writeFileSync(scriptPath, '# fake updater');

const payload = Buffer.alloc(1024 * 1024 + 123, 7);
const sha = crypto.createHash('sha256').update(payload).digest('hex');
const release = {
  tag_name: 'v0.5.5',
  body: '修复更新问题',
  assets: [
    { name: 'quizbook-0.5.5.apk', browser_download_url: 'https://example.invalid/app.apk', size: 100 },
    { name: 'QuizBook-Windows.zip', browser_download_url: 'https://github.com/xf94666/quizbook/releases/download/v0.5.5/QuizBook-Windows.zip', size: payload.length, digest: 'sha256:' + sha },
  ],
};
const fetchImpl = async (url) => {
  if (String(url).includes('/releases/latest')) {
    return new Response(JSON.stringify(release), { status: 200, headers: { 'Content-Type': 'application/json' } });
  }
  if (String(url).includes('QuizBook-Windows.zip')) {
    return new Response(payload, { status: 200, headers: { 'Content-Length': String(payload.length) } });
  }
  return new Response('not found', { status: 404 });
};

let installedZip = '';
const updater = createDesktopUpdater({
  root: tempRoot,
  version: '0.5.4',
  isWindows: true,
  scriptPath,
  updatesDir: path.join(tempRoot, 'updates'),
  profileDir: path.join(tempRoot, 'profile'),
  fetchImpl,
  launchUpdater: (zipPath) => { installedZip = zipPath; },
});

const info = await updater.check();
check('检查到新版本并选中 Windows 包', info.ok && info.hasUpdate && info.tag === 'v0.5.5' && info.assetName === 'QuizBook-Windows.zip', JSON.stringify(info));

const started = await updater.start('v0.5.5');
check('开始下载', started.ok && started.status === 'downloading', JSON.stringify(started));
for (let i = 0; i < 100 && !installedZip; i++) await new Promise((r) => setTimeout(r, 20));
check('下载完成后触发更新脚本', !!installedZip && fs.existsSync(installedZip), installedZip);
if (installedZip) {
  const got = fs.readFileSync(installedZip);
  check('下载内容完整且校验通过', got.length === payload.length && got.equals(payload));
  check('更新状态为安装中', updater.status().status === 'installing' && updater.status().progress === 100, JSON.stringify(updater.status()));
}

const badRoot = fs.mkdtempSync(path.join(os.tmpdir(), 'qb-desktop-bad-'));
const badScript = path.join(badRoot, 'apply-update.ps1');
fs.writeFileSync(badScript, '# fake');
const badUpdater = createDesktopUpdater({
  root: badRoot,
  version: '0.5.4',
  isWindows: true,
  scriptPath: badScript,
  updatesDir: path.join(badRoot, 'updates'),
  fetchImpl,
  launchUpdater: () => { throw new Error('不应该触发安装'); },
});
await badUpdater.check();
// 篡改 release 的 digest，让下载校验失败
const originalDigest = release.assets[1].digest;
release.assets[1].digest = 'sha256:' + '0'.repeat(64);
const badStart = createDesktopUpdater({
  root: badRoot,
  version: '0.5.4',
  isWindows: true,
  scriptPath: badScript,
  updatesDir: path.join(badRoot, 'updates'),
  fetchImpl,
  launchUpdater: () => { throw new Error('不应该触发安装'); },
});
await badStart.check();
await badStart.start('v0.5.5');
for (let i = 0; i < 100 && badStart.status().status !== 'error'; i++) await new Promise((r) => setTimeout(r, 20));
check('校验失败时进入错误状态', badStart.status().status === 'error' && /校验失败/.test(badStart.status().error), JSON.stringify(badStart.status()));
release.assets[1].digest = originalDigest;

const noAsset = createDesktopUpdater({
  root: badRoot,
  version: '0.5.5',
  isWindows: true,
  scriptPath: badScript,
  fetchImpl: async () => new Response(JSON.stringify({ tag_name: 'v0.5.5', assets: [{ name: 'a.apk', browser_download_url: 'https://x/a.apk' }] }), { status: 200 }),
});
const same = await noAsset.check();
check('最新版本无 Windows 包时不报错', same.ok && same.hasUpdate === false, JSON.stringify(same));

fs.rmSync(tempRoot, { recursive: true, force: true });
fs.rmSync(badRoot, { recursive: true, force: true });

const failed = checks.filter((x) => !x[1]);
console.log(`\n${checks.length - failed.length}/${checks.length} passed`);
process.exit(failed.length ? 1 : 0);