// Windows 桌面版应用内更新：读取 GitHub Releases，下载 Windows zip，调用 PowerShell 脚本覆盖安装目录并重启。
// 只有 QUIZBOOK_DESKTOP=1 时才启用；接口仅允许本机回环访问。
import fs from 'node:fs';
import path from 'node:path';
import os from 'node:os';
import crypto from 'node:crypto';
import { spawn } from 'node:child_process';

const OWNER = 'xf94666';
const REPO = 'quizbook';
const API_URL = 'https://api.github.com/repos/' + OWNER + '/' + REPO + '/releases/latest';
const DOWNLOAD_PREFIX = 'https://github.com/' + OWNER + '/' + REPO + '/releases/download/';

export function normalizeVersion(v) {
  return String(v || '').trim().replace(/^v/i, '');
}

export function compareVersions(a, b) {
  const pa = normalizeVersion(a).split(/[.\-+_]/).slice(0, 3).map((s) => parseInt(s, 10) || 0);
  const pb = normalizeVersion(b).split(/[.\-+_]/).slice(0, 3).map((s) => parseInt(s, 10) || 0);
  for (let i = 0; i < 3; i++) {
    if ((pa[i] || 0) > (pb[i] || 0)) return 1;
    if ((pa[i] || 0) < (pb[i] || 0)) return -1;
  }
  return 0;
}

export function pickWindowsAsset(assets) {
  const list = Array.isArray(assets) ? assets : [];
  const exact = list.find((a) => /^quizbook-windows\.zip$/i.test(String(a && a.name || '')));
  if (exact) return exact;
  return list.find((a) => /\.zip$/i.test(String(a && a.name || '')) && /windows/i.test(String(a && a.name || ''))) || null;
}

function errorText(e) {
  if (!e) return '未知错误';
  if (e.name === 'TimeoutError' || e.name === 'AbortError') return '连接超时';
  return String(e.message || e);
}

export function createDesktopUpdater(options = {}) {
  const root = path.resolve(options.root || process.cwd());
  const isWindows = options.isWindows !== undefined ? !!options.isWindows : process.platform === 'win32';
  const fetchImpl = options.fetchImpl || globalThis.fetch;
  const spawnImpl = options.spawnImpl || spawn;
  const apiUrl = options.apiUrl || process.env.QUIZBOOK_UPDATE_API || API_URL;
  const downloadPrefix = options.downloadPrefix || DOWNLOAD_PREFIX;
  const timeoutMs = options.timeoutMs || 10000;
  const downloadTimeoutMs = options.downloadTimeoutMs || 10 * 60 * 1000;

  let version = normalizeVersion(options.version || process.env.QUIZBOOK_VERSION || '');
  if (!version) {
    try { version = normalizeVersion(fs.readFileSync(path.join(root, 'version.txt'), 'utf8')); } catch (e) {}
  }
  if (!version) version = '0.0.0';

  const profileDir = options.profileDir || process.env.QUIZBOOK_PROFILE_DIR
    || path.join(process.env.LOCALAPPDATA || os.homedir(), 'QuizBook', 'browser-profile');
  const updatesDir = options.updatesDir
    || path.join(process.env.LOCALAPPDATA || os.homedir(), 'QuizBook', 'updates');
  let scriptPath = options.scriptPath || '';
  if (!scriptPath) {
    const candidates = [
      path.join(root, 'tools', 'apply-update.ps1'),
      path.join(root, 'windows', 'apply-update.ps1'),
    ];
    scriptPath = candidates.find((p) => fs.existsSync(p)) || candidates[0];
  }
  const exePath = options.exePath || path.join(root, 'QuizBook.exe');

  let lastCheck = null;
  let lastCheckAt = 0;
  let state = { status: 'idle', progress: 0, tag: '', error: '', assetName: '' };

  function snapshot() {
    return { ok: true, current: version, hasUpdate: !!(lastCheck && lastCheck.hasUpdate), ...state };
  }

  async function fetchRelease() {
    const res = await fetchImpl(apiUrl, {
      headers: { Accept: 'application/vnd.github+json', 'User-Agent': 'QuizBook-Desktop-Updater' },
      signal: AbortSignal.timeout(timeoutMs),
    });
    if (res.status === 404) throw new Error('还没有发布版本');
    if (!res.ok) throw new Error('GitHub API HTTP ' + res.status);
    const rel = await res.json();
    const tag = String(rel && rel.tag_name || '');
    const asset = pickWindowsAsset(rel && rel.assets);
    const notes = String(rel && rel.body || '').slice(0, 1000);
    if (!asset) {
      if (tag && compareVersions(tag, version) <= 0) {
        const info = { ok: true, tag, current: version, url: '', assetName: '', size: 0, digest: '', notes, hasUpdate: false };
        lastCheck = info;
        lastCheckAt = Date.now();
        return info;
      }
      throw new Error('这个版本没有 Windows 安装包');
    }
    const info = {
      ok: true,
      tag,
      current: version,
      url: String(asset.browser_download_url || ''),
      assetName: String(asset.name || ''),
      size: Number(asset.size) || 0,
      digest: String(asset.digest || ''),
      notes,
      hasUpdate: !!tag && !!asset.browser_download_url && compareVersions(tag, version) > 0,
    };
    lastCheck = info;
    lastCheckAt = Date.now();
    return info;
  }

  async function check() {
    try {
      return await fetchRelease();
    } catch (e) {
      return { ok: false, error: errorText(e) };
    }
  }

  function spawnUpdater(zipPath) {
    if (!isWindows) throw new Error('当前不是 Windows 环境');
    if (!fs.existsSync(scriptPath)) throw new Error('缺少更新脚本 apply-update.ps1');
    const args = [
      '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', scriptPath,
      '-ZipPath', zipPath,
      '-InstallDir', root,
      '-ProfileDir', profileDir,
      '-ExePath', exePath,
    ];
    const child = spawnImpl('powershell.exe', args, {
      detached: true,
      stdio: 'ignore',
      windowsHide: true,
    });
    if (child && typeof child.unref === 'function') child.unref();
  }

  function launch(zipPath) {
    if (typeof options.launchUpdater === 'function') return options.launchUpdater(zipPath);
    spawnUpdater(zipPath);
  }

  async function runDownload(rel) {
    fs.mkdirSync(updatesDir, { recursive: true });
    const safeAsset = path.basename(rel.assetName || ('QuizBook-Windows-' + normalizeVersion(rel.tag).replace(/[^0-9A-Za-z._-]/g, '_') + '.zip'))
      .replace(/[^0-9A-Za-z._-]/g, '_');
    const zipPath = path.join(updatesDir, safeAsset);
    const tmpPath = zipPath + '.part';

    const res = await fetchImpl(rel.url, {
      headers: { 'User-Agent': 'QuizBook-Desktop-Updater' },
      redirect: 'follow',
      signal: AbortSignal.timeout(downloadTimeoutMs),
    });
    if (!res.ok) throw new Error('下载失败 HTTP ' + res.status);
    if (!res.body || typeof res.body.getReader !== 'function') throw new Error('下载响应为空');

    const total = Number(res.headers && res.headers.get && res.headers.get('content-length')) || Number(rel.size) || 0;
    const hash = crypto.createHash('sha256');
    let got = 0;
    let lastPct = -1;
    const file = fs.createWriteStream(tmpPath);
    const reader = res.body.getReader();
    try {
      while (true) {
        const chunk = await reader.read();
        if (chunk.done) break;
        const buf = Buffer.from(chunk.value);
        got += buf.length;
        hash.update(buf);
        if (!file.write(buf)) await new Promise((resolve) => file.once('drain', resolve));
        if (total > 0) {
          const pct = Math.min(99, Math.floor((got * 100) / total));
          if (pct !== lastPct) {
            lastPct = pct;
            state = { ...state, progress: pct };
          }
        }
      }
      await new Promise((resolve, reject) => {
        file.end((err) => (err ? reject(err) : resolve()));
      });
    } catch (e) {
      try { file.destroy(); } catch (ignored) {}
      try { fs.unlinkSync(tmpPath); } catch (ignored) {}
      throw e;
    }

    if (got < 1024 * 1024) {
      try { fs.unlinkSync(tmpPath); } catch (e) {}
      throw new Error('下载文件不完整');
    }
    if (rel.size && got !== Number(rel.size)) {
      try { fs.unlinkSync(tmpPath); } catch (e) {}
      throw new Error('下载文件大小不对');
    }
    const want = String(rel.digest || '').toLowerCase();
    if (want.startsWith('sha256:')) {
      const actual = hash.digest('hex');
      if (actual !== want.slice(7)) {
        try { fs.unlinkSync(tmpPath); } catch (e) {}
        throw new Error('更新包校验失败');
      }
    }
    try { fs.unlinkSync(zipPath); } catch (e) {}
    fs.renameSync(tmpPath, zipPath);
    state = { ...state, progress: 100, status: 'installing' };
    launch(zipPath);
  }

  async function start(tag) {
    if (state.status === 'downloading' || state.status === 'installing') return snapshot();
    if (!isWindows) return { ok: false, error: '当前不是 Windows 环境' };
    if (!fs.existsSync(scriptPath)) return { ok: false, error: '缺少更新脚本 apply-update.ps1' };
    let rel = lastCheck;
    if (!rel || (tag && rel.tag !== tag) || Date.now() - lastCheckAt > 5 * 60 * 1000) {
      try { rel = await fetchRelease(); } catch (e) { return { ok: false, error: errorText(e) }; }
    }
    if (tag && rel.tag !== tag) return { ok: false, error: '版本信息已变化，请重新检查更新' };
    if (!rel.hasUpdate) return { ok: false, error: '已经是最新版本' };
    if (!rel.url || !rel.url.startsWith(downloadPrefix)) return { ok: false, error: '更新地址无效' };

    state = { status: 'downloading', progress: 0, tag: rel.tag, error: '', assetName: rel.assetName };
    runDownload(rel).catch((e) => {
      state = { ...state, status: 'error', error: errorText(e) };
    });
    return snapshot();
  }

  function status() {
    return snapshot();
  }

  function config() {
    return {
      desktop: true,
      version,
      canUpdate: isWindows && fs.existsSync(scriptPath),
    };
  }

  return { check, start, status, config, version };
}