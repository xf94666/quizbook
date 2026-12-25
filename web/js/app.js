(function () {
  'use strict';

  const LS_BASE = 'qb.v1';
  const AUTH_KEY = 'qb.auth';
  const SERVERS_KEY = 'qb.servers.v1';
  const ACCOUNTS_KEY = 'qb.accounts.v1';
  const $ = (id) => document.getElementById(id);
  const view = $('view');
  const modal = $('modal');
  const modalBody = $('modalBody');

  let LS_KEY = 'qb.local.v1';
  let db = load(LS_KEY);
  let currentUser = null;
  let authToken = '';
  let authMode = 'login';   // 账号页当前是登录还是注册
  let authScreen = false;   // 正停在账号页/强制改密整页：别让“我的”页的定时刷新把它盖回去
  let authBackToSwitch = false; // 从「切换账号 → 添加新账号」进的登录页，取消时回切换页
  let accountSettingsOpen = false; // 账号设置整页：从「我的」头像进入
  let accountSwitchReturnSettings = false; // 从账号设置进切换页，返回时回账号设置
  let accountSwitchOpen = false; // 切换账号是整页，不是弹窗
  let accountManage = false;     // 切换账号页右上角「管理」是否展开移除按钮
  let accountDetailOpen = false; // 账号详情整页
  let accountDetailReturnTo = 'switch'; // 详情页返回：switch / settings
  let serverConfigOpen = false;  // 服务器配置整页
  let serverConfigReturnTo = 'me'; // 配置页返回：auth / me / settings / switch
  let syncInfo = null;      // 当前账号的同步指针快照
  let adminInfo = null;     // 管理面板最后一次读到的账号/邀请码（只对管理员有值）
  let adminFeedback = null; // 管理员页读到的反馈列表
  let adminFeedbackFilter = { q: '', status: '' }; // 管理端反馈列表的搜索/状态过滤条件
  let adminOpen = false;    // 管理是「我的」里的一个整页，不是弹窗
  let ticketsOpen = false;  // 问题反馈整页：查看自己的提交记录
  let myTickets = null;     // 当前账号自己的反馈工单列表
  let ticketsError = '';
  let syncTimer = 0;
  let syncBusy = false;
  let commonStarted = false;
  let deviceCache = null;
  let tab = 'files';
  let updateInfo = null;
  let updateQuiet = true;
  let fileQuery = '';
  let fileCategory = '';
  let fileTrashMode = false;
  let trashReturnTab = 'files';   // 从哪个页面进的垃圾站，返回时回到那里
  let recordsOpen = false;
  let recordFilter = '';
  let recordQuery = '';
  let updateAutoStarted = false;
  let replaceFileId = null;
  let uploadModeResolve = null;  // 图片上传前“压缩 / 原图”选择
  let viewer = null;        // 内置查看器状态
  let pendingUpdateAfterPermission = false;
  let pendingSharedCheck = false;
  let desktopUpdatePoll = 0;
  const THEME_KEY = 'qb.theme.v1';
  const AUTO_UPDATE_KEY = 'qb.autoUpdate.v1';
  const DESKTOP = window.__QB_DESKTOP || null;

  function desktopCanUpdate() { return !!(isDesktopApp() && DESKTOP.canUpdate); }
  function canCheckUpdate() {
    return !!(QB.hasNative() && window.Native && window.Native.checkUpdate) || desktopCanUpdate();
  }

  // ── 主题：默认浅色，可切深色 ──────────────────────────────
  function currentTheme() {
    try { return localStorage.getItem(THEME_KEY) === 'dark' ? 'dark' : 'light'; } catch (e) { return 'light'; }
  }

  function applyTheme(theme, persist) {
    const dark = theme === 'dark';
    document.body.classList.toggle('theme-dark', dark);
    document.documentElement.style.colorScheme = dark ? 'dark' : 'light';
    try {
      if (persist) localStorage.setItem(THEME_KEY, dark ? 'dark' : 'light');
    } catch (e) {}
    try {
      if (QB.hasNative() && window.Native.setTheme) Native.setTheme(dark ? 'dark' : 'light');
    } catch (e) {}
  }

  function autoUpdateEnabled() {
    try { return localStorage.getItem(AUTO_UPDATE_KEY) !== '0'; } catch (e) { return true; }
  }

  function setAutoUpdate(on) {
    try { localStorage.setItem(AUTO_UPDATE_KEY, on ? '1' : '0'); } catch (e) {}
  }

  applyTheme(currentTheme(), false);

  // ── 基础工具 ─────────────────────────────────────────────
  function esc(s) {
    return String(s == null ? '' : s)
      .replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;').replace(/'/g, '&#39;');
  }

  const ICON_PATHS = {
    plus: '<path d="M12 5v14M5 12h14"/>',
    user: '<circle cx="12" cy="8" r="3.5"/><path d="M5 20c0-4 3-6 7-6s7 2 7 6"/>',
    tag: '<path d="M20.5 12.5 12.5 20.5 3.5 11.5V3.5h8l9 9z"/><circle cx="7.5" cy="7.5" r="1.3"/>',
    pencil: '<path d="m4 20 4-1 10-10-3-3-10 10-1 4z"/><path d="m12 6 3 3"/>',
    trash: '<path d="M4 7h16M9 7V4h6v3M6 7l1 13h10l1-13"/>',
    eye: '<path d="M2 12s4-6 10-6 10 6 10 6-4 6-10 6S2 12 2 12z"/><circle cx="12" cy="12" r="2.6"/>',
    swap: '<path d="M4 8h13l-3-3M20 16H7l3 3"/>',
    close: '<path d="M6 6l12 12M18 6 6 18"/>',
    check: '<path d="M4 12l5 5 11-11"/>',
    refresh: '<path d="M20 11a8 8 0 1 0-2.3 5.7M20 4v7h-7"/>',
    download: '<path d="M12 4v11M8 11l4 4 4-4M5 20h14"/>',
    info: '<circle cx="12" cy="12" r="9"/><path d="M12 8v.5M12 11v5"/>',
    folder: '<path d="M3 7h6l2 2h10v10H3z"/>',
    list: '<path d="M5 4h14v16H5z"/><path d="M8 8h8M8 12h8M8 16h5"/>',
    database: '<path d="M4 6c0-2 16-2 16 0v12c0 2-16 2-16 0z"/><path d="M4 6c0 2 16 2 16 0M4 12c0 2 16 2 16 0"/>',
    archive: '<path d="M4 4h16v5H4zM5 9v11h14V9M9 13h6"/>',
    palette: '<path d="M4 20c3 0 4-2 5-5l8-8-3-3-8 8c-3 1-5 2-5 5 0 2 0 3 3 3z"/>',
    search: '<circle cx="11" cy="11" r="6.5"/><path d="m20 20-4-4"/>',
    upload: '<path d="M12 20V9M8 13l4-4 4 4M5 4h14"/>',
    settings: '<path d="M4 7h16M4 12h16M4 17h16"/><circle cx="8" cy="7" r="1.6"/><circle cx="15" cy="12" r="1.6"/><circle cx="9" cy="17" r="1.6"/>',
    external: '<path d="M14 4h6v6M20 4l-9 9M10 6H5v13h13v-5"/>',
    back: '<path d="M19 12H6M11 6l-6 6 6 6"/>',
    right: '<path d="m9 5 7 7-7 7"/>',
    more: '<circle cx="12" cy="5" r="1.7"/><circle cx="12" cy="12" r="1.7"/><circle cx="12" cy="19" r="1.7"/>',
    device: '<rect x="7" y="2.5" width="10" height="19" rx="2"/><path d="M11 18.5h2"/>',
    server: '<rect x="4" y="4" width="16" height="6.5" rx="2"/><rect x="4" y="13.5" width="16" height="6.5" rx="2"/><path d="M8 7.2h.01M8 16.8h.01"/>',
    shield: '<path d="M12 3 5 6v6c0 4 3 7 7 9 4-2 7-5 7-9V6l-7-3z"/><path d="m9 12 2 2 4-4"/>'
  };

  function icon(name, cls) {
    const path = ICON_PATHS[name] || '';
    return '<svg class="ico ' + (cls || '') + '" viewBox="0 0 24 24" aria-hidden="true">' + path + '</svg>';
  }
  function pad(n) { return String(n).padStart(2, '0'); }
  function ymd(d) { return d.getFullYear() + '-' + pad(d.getMonth() + 1) + '-' + pad(d.getDate()); }
  function today() { return ymd(new Date()); }
  function uid() { return Date.now().toString(36) + Math.random().toString(36).slice(2, 6); }
  function toast(msg) {
    const t = $('toast');
    t.textContent = msg;
    t.classList.remove('hidden');
    clearTimeout(t._h);
    t._h = setTimeout(() => t.classList.add('hidden'), 2200);
  }

  // ── 统一账号登录（PKCE / OAuth）───────────────────────────
  // WebView 是非安全上下文，crypto.subtle 可能不可用；SHA-256 走内置 sha256.js，
  // 随机数优先 getRandomValues，缺失时 Math.random 兜底。
  function oauthRandomBytes(n) {
    const out = new Uint8Array(n);
    try {
      if (typeof crypto !== 'undefined' && crypto.getRandomValues) crypto.getRandomValues(out);
      else for (let i = 0; i < n; i++) out[i] = Math.floor(Math.random() * 256);
    } catch (e) {
      for (let i = 0; i < n; i++) out[i] = Math.floor(Math.random() * 256);
    }
    return out;
  }

  function base64urlBytes(bytes) {
    const arr = bytes instanceof Uint8Array ? Array.from(bytes) : bytes;
    let b64 = btoa(String.fromCharCode.apply(null, arr));
    return b64.replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
  }

  function sha256HexToBytes(hex) {
    const out = new Uint8Array(hex.length / 2);
    for (let i = 0; i < out.length; i++) out[i] = parseInt(hex.substr(i * 2, 2), 16);
    return out;
  }

  // 账号中心地址：优先原生切片提供的 authBase；其次 __QB_AUTH_BASE__ 测试覆盖；
  // 否则按原生服务器地址（去端口）拼 /auth/，浏览器环境用 location.origin。
  function computeAuthBase() {
    if (typeof window.__QB_AUTH_BASE__ === 'string' && window.__QB_AUTH_BASE__) return window.__QB_AUTH_BASE__;
    try {
      if (QB.hasNative() && window.Native && Native.authBase) {
        const parsed = JSON.parse(Native.authBase() || '{}');
        if (parsed && parsed.url) return String(parsed.url);
      }
    } catch (e) {}
    if (QB.hasNative()) {
      const raw = currentServerUrl();
      if (raw) {
        try {
          const u = new URL(raw);
          return u.protocol + '//' + u.hostname + '/auth/';
        } catch (e) {}
      }
    }
    const rawCur = currentServerUrl();
    if (rawCur) {
      try {
        const u = new URL(rawCur);
        return u.protocol + '//' + u.hostname + '/auth/';
      } catch (e) {}
    }
    return location.origin + '/auth/';
  }

  const OAUTH_PENDING_KEY = 'qb.oauth.pending';

  function readOauthPending() {
    let p = null;
    try { p = JSON.parse(sessionStorage.getItem(OAUTH_PENDING_KEY) || 'null'); } catch (e) {}
    if (!p) { try { p = JSON.parse(localStorage.getItem(OAUTH_PENDING_KEY) || 'null'); } catch (e) {} }
    return p;
  }

  function clearOauthPending() {
    try { sessionStorage.removeItem(OAUTH_PENDING_KEY); } catch (e) {}
    try { localStorage.removeItem(OAUTH_PENDING_KEY); } catch (e) {}
  }

  function parseCallbackUrl(url) {
    let u;
    try { u = new URL(url); } catch (e) {
      const m = /[?#](.*)$/.exec(String(url || ''));
      const sp = new URLSearchParams(m ? m[1] : '');
      return { code: sp.get('code'), state: sp.get('state'), error: sp.get('error') };
    }
    const sp = new URLSearchParams(u.search);
    const hp = new URLSearchParams((u.hash || '').replace(/^#/, ''));
    return {
      code: sp.get('code') || hp.get('code'),
      state: sp.get('state') || hp.get('state'),
      error: sp.get('error') || hp.get('error'),
    };
  }

  let oauthInFlight = false;

  async function startUnifiedLogin() {
    let authBase = '';
    try { authBase = computeAuthBase(); } catch (e) { authBase = ''; }
    const redirectUri = 'quizbook://auth/callback';
    const verifier = base64urlBytes(oauthRandomBytes(32));
    const challenge = base64urlBytes(sha256HexToBytes(QB.sha256(verifier)));
    const state = base64urlBytes(oauthRandomBytes(16));
    const qs = new URLSearchParams({
      client_id: 'quizbook',
      redirect_uri: redirectUri,
      response_type: 'code',
      state: state,
      code_challenge: challenge,
      code_challenge_method: 'S256',
      scope: 'profile',
      server: authBase,
    }).toString();
    const pending = { state: state, verifier: verifier, redirectUri: redirectUri, authBase: authBase, ts: Date.now() };
    try { sessionStorage.setItem(OAUTH_PENDING_KEY, JSON.stringify(pending)); } catch (e) {}
    try { localStorage.setItem(OAUTH_PENDING_KEY, JSON.stringify(pending)); } catch (e) {}
    const webUrl = authBase + 'authorize?' + qs;
    const appLink = 'authcenter://authorize?' + qs;
    try {
      if (QB.hasNative() && window.Native && window.Native.startUnifiedAuth) {
        const res = JSON.parse(window.Native.startUnifiedAuth(appLink, webUrl) || '{}');
        if (res && res.ok) { toast('正在打开统一账号…'); return; }
        toast((res && res.message) || '打不开统一账号');
        return;
      }
      location.href = webUrl;
    } catch (e) {
      toast((e && e.message) || '统一登录发起失败');
    }
  }

  async function handleUnifiedCallback(url) {
    if (oauthInFlight) return;
    oauthInFlight = true;
    try {
      const q = parseCallbackUrl(url);
      const pending = readOauthPending();
      if (!pending) { toast('没有待完成的统一登录'); return; }
      if (q.error) { toast('已取消授权'); clearOauthPending(); return; }
      if (!q.code) { toast('授权回调缺少 code'); return; }
      if (q.state !== pending.state) { toast('登录状态校验失败，请重试'); clearOauthPending(); return; }
      const r = await QB.api('/auth/exchange', {
        method: 'POST',
        body: { code: q.code, code_verifier: pending.verifier, redirect_uri: pending.redirectUri },
      });
      clearOauthPending();
      await enterUser(r.token, r.user, false);
      toast('已通过统一账号登录');
      logLine('I', '统一账号登录成功');
    } catch (e) {
      toast((e && e.message) || '统一登录失败');
    } finally {
      oauthInFlight = false;
    }
  }

  // Android 原生 WebView 回调入口
  window.__qbUnifiedAuthCallback = function (url) { handleUnifiedCallback(url); };

  // 浏览器/Web 回调：启动时地址栏里带 code/state 就直接处理
  function checkWebCallback() {
    const sp = new URLSearchParams(location.search);
    const hp = new URLSearchParams((location.hash || '').replace(/^#/, ''));
    const code = sp.get('code') || hp.get('code');
    const state = sp.get('state') || hp.get('state');
    if (!code || !state) return;
    handleUnifiedCallback(location.href);
  }

  // ── 本地存储 ─────────────────────────────────────────────
  function load(key) {
    let d = null;
    try { d = JSON.parse(localStorage.getItem(key || LS_KEY) || 'null'); } catch (e) {}
    if (!d || typeof d !== 'object') d = {};
    if (!d.fileEdits || typeof d.fileEdits !== 'object') d.fileEdits = {};
    if (!d.fileMarks || typeof d.fileMarks !== 'object') d.fileMarks = {};
    if (!Array.isArray(d.filesCache)) d.filesCache = [];
    if (!Array.isArray(d.trashCache)) d.trashCache = [];
    if (!Array.isArray(d.records)) d.records = [];
    if (!Array.isArray(d.categories)) d.categories = [];
    // 旧版刷题遗留字段（banks/attempts/wrong/notes/wrongSets/settings/session）不再读写，存档里的旧值原样留着不删
    return d;
  }
  function save() {
    try {
      // _url 是本次会话的临时 blob 地址，存进 localStorage 会在重启后变成死链，
      // 导致「导入过的 Word/PDF 打开是空的」，所以序列化时去掉这些运行时字段
      localStorage.setItem(LS_KEY, JSON.stringify(db, function (k, v) {
        if (k === '_url' || k === '_missing' || k === '_pending') return undefined;
        return v;
      }));
    } catch (e) { toast('本地存储不足，请清理数据'); }
    lanHostMirrorSoon();
    scheduleSyncTouch();
  }

  // ── 账号、设备与同步指针 ─────────────────────────────────
  // 服务器只存“这台账号当前的数据指纹 + 时间 + 设备名”，不存记录和资料。
  const DEVICE_KEY = 'qb.device.v1';
  const SYNC_KEY_BASE = 'qb.sync.v1';

  function isLoggedIn() {
    return !!(currentUser && currentUser.id && currentUser.id !== 'local' && authToken);
  }

  function savedAuth() {
    try { return JSON.parse(localStorage.getItem(authStorageKey()) || 'null'); } catch (e) { return null; }
  }

  function savedAccounts() {
    try {
      const list = JSON.parse(localStorage.getItem(ACCOUNTS_KEY) || '[]');
      return Array.isArray(list) ? list.filter((x) => x && x.id && x.token) : [];
    } catch (e) { return []; }
  }

  function persistSavedAccounts(list) {
    try { localStorage.setItem(ACCOUNTS_KEY, JSON.stringify(list)); } catch (e) {}
  }

  function savedAccountKey(a) {
    return String(a && a.id || '') + '|' + String(a && a.server || '');
  }

  function forgetSavedAccount(id, server) {
    const hasServer = arguments.length > 1;
    persistSavedAccounts(savedAccounts().filter((x) => {
      if (x.id !== id) return true;
      if (!hasServer) return false;
      return String(x.server || '') !== String(server || '');
    }));
  }

  function rememberCurrentAccount() {
    if (!isLoggedIn()) return;
    const server = nativeServerNow();
    const entry = {
      id: currentUser.id,
      name: currentUser.name || '',
      user: currentUser,
      token: authToken,
      server: server,
      savedAt: new Date().toISOString(),
    };
    const list = savedAccounts();
    const idx = list.findIndex((x) => x.id === entry.id && String(x.server || '') === String(entry.server || ''));
    if (idx >= 0) list[idx] = entry; else list.push(entry);
    persistSavedAccounts(list);
  }

  function deviceDefaultName() {
    const ua = String(navigator.userAgent || '');
    if (/Android/i.test(ua)) {
      const m = /Android[^;]*;\s*([^;)]+?)(?:\s+Build|\))/i.exec(ua);
      const model = m && m[1] ? m[1].replace(/_/g, ' ').trim() : '';
      return model && model.length <= 24 ? model : '安卓设备';
    }
    if (/iPhone|iPad|iPod/i.test(ua)) return 'iPhone / iPad';
    if (/Windows/i.test(ua)) {
      if (/Edg\//i.test(ua)) return 'Edge · Windows';
      if (/Chrome/i.test(ua)) return 'Chrome · Windows';
      return 'Windows 电脑';
    }
    if (/Macintosh|Mac OS X/i.test(ua)) return 'Mac';
    if (/Linux/i.test(ua)) return 'Linux 电脑';
    return '浏览器';
  }

  function shortId(id) {
    return String(id || '').replace(/^dev_/, '').slice(-4).toUpperCase();
  }

  function getDevice() {
    if (deviceCache) return deviceCache;
    let d = null;
    try { d = JSON.parse(localStorage.getItem(DEVICE_KEY) || 'null'); } catch (e) {}
    if (!d || !/^[A-Za-z0-9_-]{4,40}$/.test(String(d.id || ''))) {
      d = { id: 'dev_' + uid(), name: deviceDefaultName(), createdAt: new Date().toISOString() };
      try { localStorage.setItem(DEVICE_KEY, JSON.stringify(d)); } catch (e) {}
    }
    if (!d.name) d.name = deviceDefaultName();
    deviceCache = d;
    return d;
  }

  function renameDevice(name) {
    const d = getDevice();
    d.name = String(name || '').replace(/[\r\n\t]/g, ' ').trim().slice(0, 24) || deviceDefaultName();
    try { localStorage.setItem(DEVICE_KEY, JSON.stringify(d)); } catch (e) {}
    return d;
  }

  function deviceLabel(id, name) {
    const own = getDevice();
    const n = name || (own.id === id ? own.name : '设备');
    return n + (id ? ' · ' + shortId(id) : '');
  }

  function syncKeyFor(uid) {
    const scope = serverScopeKey();
    const base = scope ? SYNC_KEY_BASE + '@' + scope : SYNC_KEY_BASE;
    return base + ':' + String(uid || (currentUser && currentUser.id) || 'local');
  }

  function loadSyncInfoFor(uid) {
    let d = null;
    try { d = JSON.parse(localStorage.getItem(syncKeyFor(uid)) || 'null'); } catch (e) {}
    if (!d || typeof d !== 'object') d = {};
    return {
      status: d.status || 'idle',
      seq: Number(d.seq) || 0,
      latest: d.latest || null,
      devices: Array.isArray(d.devices) ? d.devices : [],
      device: d.device || null,
      checkedAt: Number(d.checkedAt) || 0,
      hash: d.hash || '',
      error: d.error || '',
    };
  }

  function saveSyncInfo() {
    try { localStorage.setItem(syncKeyFor(), JSON.stringify(syncInfo || {})); } catch (e) {}
  }

  function stableValue(v) {
    if (Array.isArray(v)) return v.map(stableValue);
    if (v && typeof v === 'object') {
      const out = {};
      Object.keys(v).sort().forEach((k) => {
        if (v[k] !== undefined) out[k] = stableValue(v[k]);
      });
      return out;
    }
    return v;
  }

  function byId(a, b) {
    return String((a && a.id) || '').localeCompare(String((b && b.id) || ''));
  }

  function pick(o, keys) {
    const out = {};
    keys.forEach((k) => { if (o && o[k] !== undefined && o[k] !== null) out[k] = o[k]; });
    return out;
  }

  function syncFingerprint() {
    if (!(window.QB && QB.sha256)) return '';
    const files = (db.filesCache || []).map((f) => pick(f,
      ['id', 'name', 'category', 'ext', 'size', 'mtime', 'fileName', 'note', 'tags', 'createdAt'])).sort(byId);
    const trash = (db.trashCache || []).map((f) => pick(f,
      ['id', 'name', 'category', 'ext', 'size', 'mtime', 'fileName', 'note', 'tags', 'createdAt', 'trashedAt'])).sort(byId);
    const records = (db.records || []).map((r) => pick(r,
      ['id', 'title', 'paperId', 'paperName', 'category', 'content', 'createdAt', 'updatedAt'])).sort(byId);
    const payload = {
      v: 1,
      records: records,
      files: files,
      trash: trash,
      categories: (db.categories || []).map((c) => String(c)).sort(function (a, b) { return a.localeCompare(b, 'zh-CN'); }),
      fileEdits: stableValue(db.fileEdits || {}),
      fileMarks: stableValue(db.fileMarks || {}),
      // 旧版刷题遗留键：固定空值，保持已有设备的同步指纹不变
      notes: {},
      wrong: {},
    };
    return QB.sha256(JSON.stringify(stableValue(payload)));
  }

  function syncSummary() {
    return {
      records: (db.records || []).length,
      files: (db.filesCache || []).length,
      categories: (db.categories || []).length,
    };
  }

  function syncWhen(iso) {
    const d = new Date(iso);
    if (isNaN(d.getTime())) return '';
    const now = new Date();
    const y = d.getFullYear() === now.getFullYear() ? '' : d.getFullYear() + '/';
    return y + (d.getMonth() + 1) + '/' + d.getDate() + ' ' + pad(d.getHours()) + ':' + pad(d.getMinutes());
  }

  function syncBadge() {
    const s = (syncInfo && syncInfo.status) || 'idle';
    const map = {
      synced: ['已同步', 'ok'],
      ahead: ['本机较新', 'warn'],
      behind: ['服务器较新', 'warn'],
      diverged: ['两端不同', 'bad'],
      empty: ['还没记录', 'muted'],
      offline: ['连不上', 'bad'],
      idle: ['未检查', 'muted'],
    };
    const x = map[s] || map.idle;
    return { label: x[0], cls: x[1], status: s };
  }

  function syncDetailText() {
    if (!syncInfo) return '还没检查';
    const latest = syncInfo.latest;
    const who = latest ? deviceLabel(latest.deviceId, latest.deviceName) : '';
    const when = latest ? syncWhen(latest.at) : '';
    if (syncInfo.status === 'synced') {
      return latest ? ('最近更新：' + when + ' · ' + who) : '已同步';
    }
    if (syncInfo.status === 'behind') {
      return latest ? ('服务器较新：' + when + ' · ' + who) : '服务器较新';
    }
    if (syncInfo.status === 'ahead') return '本机有新变化，正在记录…';
    if (syncInfo.status === 'diverged') {
      if (syncInfo.device && syncInfo.device.firstSync) {
        return latest ? ('这台设备第一次登录；服务器最新是 ' + who + ' · ' + when) : '这台设备第一次登录';
      }
      return latest ? ('两端都有变化；服务器最新是 ' + who + ' · ' + when) : '两端都有变化';
    }
    if (syncInfo.status === 'empty') return '这个账号还没有记录过设备';
    if (syncInfo.status === 'offline') return syncInfo.error ? ('连不上：' + syncInfo.error) : '连不上服务器';
    return '打开时会自动检查';
  }

  function scheduleSyncTouch() {
    if (!isLoggedIn() || !(window.QB && QB.sha256)) return;
    clearTimeout(syncTimer);
    syncTimer = setTimeout(function () { checkSync(true); }, 2500);
  }

  async function checkSync(quiet) {
    if (!isLoggedIn() || syncBusy) return false;
    if (!(window.QB && QB.sha256)) {
      syncInfo = Object.assign({}, syncInfo, { status: 'offline', error: '浏览器不支持指纹计算' });
      saveSyncInfo();
      if (tab === 'me') renderMe();
      return false;
    }
    syncBusy = true;
    const device = getDevice();
    const hash = syncFingerprint();
    try {
      const r = await QB.api('/sync/check', {
        method: 'POST',
        body: {
          deviceId: device.id,
          deviceName: device.name,
          hash: hash,
          summary: syncSummary(),
        },
      });
      syncInfo = Object.assign({}, r, { checkedAt: Date.now(), hash: hash, error: '' });
      saveSyncInfo();
      if (r.status === 'empty' || r.status === 'ahead') {
        await commitSync({ baseSeq: r.seq, silent: true });
        if (!quiet) toast('已记录本机最新状态');
      } else if (r.status === 'behind') {
        if (!quiet) toast('另一台设备有新变化：' + deviceLabel(r.latest && r.latest.deviceId, r.latest && r.latest.deviceName));
      } else if (r.status === 'diverged') {
        if (!quiet) toast('两端都有变化，点开同步状态看是哪台设备');
      } else if (!quiet) {
        toast('已同步');
      }
      return true;
    } catch (e) {
      syncInfo = Object.assign({}, syncInfo, { status: 'offline', error: e.message || '连接失败' });
      saveSyncInfo();
      if (!quiet) toast('检查失败：' + (e.message || '连不上服务器'));
      return false;
    } finally {
      syncBusy = false;
      if (tab === 'me') renderMe();
    }
  }

  async function commitSync(opt) {
    opt = opt || {};
    if (!isLoggedIn()) return false;
    const device = getDevice();
    const hash = syncFingerprint();
    const baseSeq = opt.baseSeq != null ? Number(opt.baseSeq) : Number((syncInfo && syncInfo.seq) || 0);
    try {
      const r = await QB.api('/sync/commit', {
        method: 'POST',
        body: {
          deviceId: device.id,
          deviceName: device.name,
          hash: hash,
          baseSeq: baseSeq,
          force: !!opt.force,
          summary: syncSummary(),
        },
      });
      syncInfo = Object.assign({}, r, { checkedAt: Date.now(), hash: hash, error: '' });
      saveSyncInfo();
      if (!opt.silent) toast(opt.force ? '已把本机标记为最新' : '已记录本机最新状态');
      if (tab === 'me') renderMe();
      return true;
    } catch (e) {
      if (e.status === 409 && e.data && e.data.status === 'stale') {
        syncInfo = Object.assign({}, e.data, { checkedAt: Date.now(), hash: hash, error: '' });
        saveSyncInfo();
        if (!opt.silent) toast('服务器刚刚又变了，请先点“立即检查”');
      } else {
        syncInfo = Object.assign({}, syncInfo, { status: 'offline', error: e.message || '连接失败' });
        saveSyncInfo();
        if (!opt.silent) toast('记录失败：' + (e.message || '连不上服务器'));
      }
      if (tab === 'me') renderMe();
      return false;
    }
  }

  // ── 表单草稿：忘记点保存时，把写过的内容先落在本机 ────────
  const DRAFT_KEY = 'qb.drafts.v1';
  const DRAFT_TTL = 7 * 24 * 60 * 60 * 1000;   // 超过 7 天的草稿自动丢掉
  const DRAFT_MAX = 100 * 1024;                // 单个字段最多存 100KB 文字
  const draft = { key: '', baseline: {}, timer: 0, restored: false };

  function readDrafts() {
    let all = null;
    try { all = JSON.parse(localStorage.getItem(DRAFT_KEY) || 'null'); } catch (e) {}
    if (!all || typeof all !== 'object') return {};
    const now = Date.now();
    const live = {};
    Object.keys(all).forEach((k) => {
      const d = all[k];
      if (!d || typeof d !== 'object' || !d.fields) return;
      if (now - (Number(d.at) || 0) > DRAFT_TTL) return;
      live[k] = d;
    });
    return live;
  }
  function writeDrafts(all) {
    try { localStorage.setItem(DRAFT_KEY, JSON.stringify(all)); } catch (e) {}
  }
  function dropDraft(key) {
    if (!key) return;
    const all = readDrafts();
    if (!all[key]) return;
    delete all[key];
    writeDrafts(all);
  }
  // 当前表单的所有值：输入框、文本域、隐藏的分类/关联资料，再补上“文件/文本”这个切换状态
  function formState() {
    const out = {};
    if (!modalBody) return out;
    Array.prototype.forEach.call(modalBody.querySelectorAll('input, textarea'), (el) => {
      if (!el.id || el.type === 'file') return;
      if (el.type === 'checkbox' || el.type === 'radio') { out[el.id] = el.checked ? '1' : ''; return; }
      out[el.id] = String(el.value || '');
    });
    const kind = modalBody.querySelector('[data-act="paper-kind"].on');
    if (kind) out.__kind = kind.getAttribute('data-kind') || 'file';
    const pf = $('paperFile');
    if (pf && pf.files && pf.files[0]) out.__file = pf.files[0].name;
    return out;
  }
  function sameForm(a, b) {
    const ka = Object.keys(a), kb = Object.keys(b);
    if (ka.length !== kb.length) return false;
    return ka.every((k) => a[k] === b[k]);
  }
  function flushDraft() {
    if (draft.timer) { clearTimeout(draft.timer); draft.timer = 0; }
    if (!draft.key || !modalBody || !modalBody.firstChild) return;
    const cur = formState();
    if (sameForm(cur, draft.baseline)) { dropDraft(draft.key); return; }
    const all = readDrafts();
    const fields = {};
    let cut = false;
    Object.keys(cur).forEach((k) => {
      const v = cur[k];
      if (typeof v === 'string' && v.length > DRAFT_MAX) { fields[k] = v.slice(0, DRAFT_MAX); cut = true; }
      else fields[k] = v;
    });
    all[draft.key] = { fields: fields, at: Date.now(), cut: cut };
    writeDrafts(all);
  }
  function scheduleDraft() {
    if (!draft.key) return;
    if (draft.timer) clearTimeout(draft.timer);
    draft.timer = setTimeout(flushDraft, 900);
  }
  function clearDraft() {
    if (draft.timer) { clearTimeout(draft.timer); draft.timer = 0; }
    dropDraft(draft.key);
    draft.key = '';
    draft.baseline = {};
    draft.restored = false;
    const note = $('draftNote');
    if (note) note.remove();
  }
  function syncDraftLabels() {
    [['paperCategory', 'paperCatLabel'], ['editPaperCategory', 'editCatLabel'], ['recordCategory', 'recordCatLabel']]
      .forEach((p) => {
        const h = $(p[0]), l = $(p[1]);
        if (h && l) l.textContent = h.value || '待分类';
      });
    const ph = $('recordPaper'), pl = $('recordPaperLabel');
    if (ph && pl) {
      const f = ph.value ? db.filesCache.find((x) => x.id === ph.value) : null;
      const name = f ? f.name : (ph.getAttribute('data-name') || '');
      ph.setAttribute('data-name', name);
      pl.textContent = name || '未关联资料';
    }
  }
  function applyDraftKind(kind) {
    const k = kind === 'text' ? 'text' : 'file';
    const fileBtn = modalBody.querySelector('[data-act="paper-kind"][data-kind="file"]');
    const textBtn = modalBody.querySelector('[data-act="paper-kind"][data-kind="text"]');
    if (fileBtn) fileBtn.classList.toggle('on', k === 'file');
    if (textBtn) textBtn.classList.toggle('on', k === 'text');
    const fb = $('paperFileBox'), tb = $('paperTextBox');
    if (fb) fb.classList.toggle('hidden', k !== 'file');
    if (tb) tb.classList.toggle('hidden', k !== 'text');
  }
  function showDraftNote(saved) {
    const old = $('draftNote');
    if (old) old.remove();
    const box = document.createElement('div');
    box.id = 'draftNote';
    box.className = 'draft-note';
    const when = saved.at ? fmtRecordTime(new Date(saved.at).toISOString()) : '';
    const extra = (saved.fields.__file ? ' · 上次选的「' + saved.fields.__file + '」需要重新选一次' : '') +
      (saved.cut ? ' · 超长内容只保留了开头' : '');
    box.innerHTML = '<span>' + icon('refresh') + '已恢复上次没保存的内容' + (when ? '（' + esc(when) + '）' : '') + esc(extra) + '</span>' +
      '<button class="text-btn" data-act="drop-draft">清空</button>';
    const head = modalBody.querySelector('.editor-head') || modalBody.querySelector('.sheet-head');
    if (head) head.parentNode.insertBefore(box, head.nextSibling);
    else modalBody.insertBefore(box, modalBody.firstChild);
  }
  function restoreDraftBaseline() {
    const base = draft.baseline;
    Object.keys(base).forEach((k) => {
      if (k === '__kind' || k === '__file') return;
      const el = $(k);
      if (!el) return;
      if (el.type === 'checkbox' || el.type === 'radio') el.checked = base[k] === '1';
      else el.value = base[k];
    });
    syncDraftLabels();
    applyDraftKind(base.__kind);
    draft.restored = false;
    const note = $('draftNote');
    if (note) note.remove();
    flushDraft();
  }
  // 打开表单后调用：记下“库里的样子”，若上次有草稿且确实不一样，就回填并提示
  function initDraft(key) {
    draft.key = key || '';
    draft.baseline = key ? formState() : {};
    draft.restored = false;
    const note = $('draftNote');
    if (note) note.remove();
    if (!key) return;
    const saved = readDrafts()[key];
    if (!saved || !saved.fields) return;
    const diff = Object.keys(saved.fields).some((k) => saved.fields[k] !== draft.baseline[k]);
    if (!diff) { dropDraft(key); return; }
    Object.keys(saved.fields).forEach((k) => {
      if (k === '__kind' || k === '__file') return;
      const el = $(k);
      if (!el) return;
      if (el.type === 'checkbox' || el.type === 'radio') { el.checked = saved.fields[k] === '1'; return; }
      el.value = saved.fields[k];
    });
    syncDraftLabels();
    applyDraftKind(saved.fields.__kind || 'file');
    showDraftNote(saved);
    draft.restored = true;
  }
  function hasUnsavedForm() {
    if (!draft.key || !modalBody) return false;
    return !sameForm(formState(), draft.baseline);
  }
  // 用户主动关闭表单：有没存的内容就问一句“保存还是丢弃”
  function formSaveButton() {
    return modalBody ? modalBody.querySelector('[data-act="save-record"], [data-act="save-paper"], [data-act="save-paper-edit"]') : null;
  }
  function tryCloseModal() {
    if (!hasUnsavedForm()) {
      flushDraft();
      closeModal();
      return;
    }
    flushDraft();
    const saveBtn = formSaveButton();
    showPicker('<div class="picker-head"><b>还没保存</b></div>' +
      '<div class="picker-body"><div class="draft-confirm">现在退出会丢掉这次写的内容。</div></div>' +
      '<div class="picker-new"><button class="btn danger" data-act="draft-discard">丢弃修改</button>' +
      (saveBtn ? '<button class="btn primary" data-act="draft-save">保存修改</button>' : '') + '</div>');
  }

  // ── 运行日志：本机保留 30 天，单日 1 MB（超出留最新 512 KB）──────────
  // 只记"发生了什么"，不记资料内容，避免隐私泄漏；同一句话短时间内重复只留一条。
  let lastLogMsg = '';
  let lastLogAt = 0;
  const LOG_MEM_MAX = 1200;
  const LOG_FEEDBACK_DAYS = 7;
  const LOG_FEEDBACK_MAX = 500000;
  const clientLogs = [];   // 反馈用：最近运行日志（只在内存里兜底，最多 1200 条）
  function logsNative() {
    return !!(QB.hasNative() && window.Native && Native.logLine && Native.logRead && Native.logInfo);
  }
  function logLine(level, msg) {
    try {
      const text = String(msg == null ? '' : msg);
      const now = Date.now();
      if (text === lastLogMsg && now - lastLogAt < 600) return;
      lastLogMsg = text;
      lastLogAt = now;
      const safe = text.slice(0, 1000);
      clientLogs.push({ t: now, l: String(level || 'I'), m: safe });
      if (clientLogs.length > LOG_MEM_MAX) clientLogs.splice(0, clientLogs.length - LOG_MEM_MAX);
      if (logsNative()) Native.logLine(String(level || 'I'), text.slice(0, 1200));
    } catch (e) {}
  }
  function initLogCapture() {
    window.addEventListener('error', function (e) {
      logLine('E', 'JS ' + (e.message || '脚本错误') + ' @' + (e.lineno || 0));
    });
    window.addEventListener('unhandledrejection', function (e) {
      const r = e.reason;
      logLine('E', 'Promise ' + (r && (r.message || r) || ''));
    });
    window.addEventListener('offline', function () { logLine('W', '网络已断开'); });
    window.addEventListener('online', function () { logLine('I', '网络已恢复'); });
    const rawError = console.error;
    console.error = function () {
      try { logLine('E', Array.prototype.join.call(arguments, ' ')); } catch (x) {}
      rawError.apply(console, arguments);
    };
    const rawWarn = console.warn;
    console.warn = function () {
      try { logLine('W', Array.prototype.join.call(arguments, ' ')); } catch (x) {}
      rawWarn.apply(console, arguments);
    };
    // 所有接口失败统一留一条，排查时不用猜是哪个请求断了
    if (QB && typeof QB.api === 'function' && !QB.api.__qbLogged) {
      const rawApi = QB.api;
      const wrapped = async function (path, opt) {
        try {
          return await rawApi(path, opt);
        } catch (e) {
          try {
            const cleanPath = String(path || '').split('?')[0];
            const method = String((opt && opt.method) || 'GET').toUpperCase();
            const status = e && e.status ? ' HTTP ' + e.status : '';
            logLine('W', '接口失败 ' + method + ' ' + cleanPath + status + ' · ' + ((e && e.message) || '未知错误'));
          } catch (x) {}
          throw e;
        }
      };
      wrapped.__qbLogged = true;
      QB.api = wrapped;
    }
  }

  // ── 本机文件：安卓上就是 docs/ 里的真文件，网页版退回 IndexedDB ──────
  // 资料本体不再塞进浏览器数据库：导入时直接写盘，元数据只记 fileName / size / mtime。
  // 这样「用其他应用打开」不用再导出一次，也不存在两份副本谁改了的猜谜。
  const LOCAL_DB = 'quizbook-local';
  const LOCAL_STORE = 'files';
  let localDbPromise = null;
  // 本次会话里还活着的 blob 地址：blob URL 只能在创建它的页面里用
  const liveBlobUrls = new Set();
  const DOC_CHUNK = 1024 * 1024;
  const MAX_FILE_BYTES = 200 * 1024 * 1024;
  const MAX_FILE_LABEL = '200MB';
  // 读出来的内容留一份在内存，PDF 来回翻不用每次重读几十 MB
  const blobCache = new Map();

  function blobUrlFor(blob) {
    const u = URL.createObjectURL(blob);
    liveBlobUrls.add(u);
    return u;
  }

  function docsNative() {
    return !!(QB.hasNative() && window.Native && Native.saveDocBegin
      && Native.saveDocChunk && Native.saveDocFinish && Native.readDocChunk && Native.docStat);
  }

  // 一个资料一个文件：id_名字.docx，带扩展名，外部应用才认得出格式
  function docFileName(id, name, ext) {
    const e = String(ext || '').replace(/[^a-z0-9.]/gi, '');
    const base = String(name || 'file').replace(/[\\/:*?"<>|\r\n]/g, '_').slice(-60);
    const tail = e && e.charAt(0) !== '.' ? '.' + e : e;
    return (String(id || 'x') + '_' + base + tail).slice(-90);
  }

  function findMeta(id) {
    return (db.filesCache || []).find((x) => x.id === id)
      || (db.trashCache || []).find((x) => x.id === id) || null;
  }

  // 旧路径：网页版用；安卓上只在迁移前的老数据里才读得到
  function openLocalDb() {
    if (localDbPromise) return localDbPromise;
    localDbPromise = new Promise((resolve, reject) => {
      try {
        const req = indexedDB.open(LOCAL_DB, 1);
        req.onupgradeneeded = () => {
          const d = req.result;
          if (!d.objectStoreNames.contains(LOCAL_STORE)) d.createObjectStore(LOCAL_STORE, { keyPath: 'id' });
        };
        req.onsuccess = () => resolve(req.result);
        req.onerror = () => reject(req.error || new Error('本机文件库打开失败'));
      } catch (e) { reject(e); }
    });
    return localDbPromise;
  }

  function idbPut(rec) {
    return openLocalDb().then((d) => new Promise((resolve, reject) => {
      const tx = d.transaction(LOCAL_STORE, 'readwrite');
      tx.objectStore(LOCAL_STORE).put(rec);
      tx.oncomplete = () => resolve(true);
      tx.onerror = () => reject(tx.error || new Error('写入本机文件失败'));
    }));
  }

  function idbGet(id) {
    return openLocalDb().then((d) => new Promise((resolve, reject) => {
      const tx = d.transaction(LOCAL_STORE, 'readonly');
      const req = tx.objectStore(LOCAL_STORE).get(id);
      req.onsuccess = () => resolve(req.result || null);
      req.onerror = () => reject(req.error || new Error('读取本机文件失败'));
    }));
  }

  function idbDelete(id) {
    return openLocalDb().then((d) => new Promise((resolve, reject) => {
      const tx = d.transaction(LOCAL_STORE, 'readwrite');
      tx.objectStore(LOCAL_STORE).delete(id);
      tx.oncomplete = () => resolve(true);
      tx.onerror = () => reject(tx.error || new Error('删除本机文件失败'));
    }));
  }

  // 把内容分块写成真文件，返回它落在磁盘上的信息
  async function writeDocFile(id, name, ext, blob) {
    if (!docsNative()) throw new Error('网页版没有本地文件夹');
    const fileName = docFileName(id, name, ext);
    const r0 = JSON.parse(Native.saveDocBegin(fileName) || '{}');
    if (!r0.ok) throw new Error(r0.error || '准备文件失败');
    for (let off = 0; off < blob.size; off += DOC_CHUNK) {
      const b64 = await fileToBase64(blob.slice(off, off + DOC_CHUNK));
      const r = JSON.parse(Native.saveDocChunk(fileName, b64) || '{}');
      if (!r.ok) throw new Error(r.error || '写入失败');
    }
    const fin = JSON.parse(Native.saveDocFinish(fileName) || '{}');
    if (!fin.ok) throw new Error(fin.error || '保存失败');
    return {
      fileName: fin.file || fileName,
      size: Number(fin.size) || blob.size,
      mtime: Number(fin.mtime) || 0,
    };
  }
  async function readDocFile(f) {
    const name = f && f.fileName;
    if (!name || !docsNative()) return null;
    try {
      const st = JSON.parse(Native.docStat(name) || '{}');
      if (!st.ok || !Number(st.size)) return null;
      const key = name + ':' + Number(st.size) + ':' + Number(st.mtime);
      const hit = blobCache.get(f.id);
      if (hit && hit.key === key) return hit.blob;
      const parts = [];
      let off = 0;
      while (true) {
        const r = JSON.parse(Native.readDocChunk(name, off, DOC_CHUNK) || '{}');
        if (!r.ok) break;
        if (r.data) parts.push(b64ToBytes(r.data));
        off += Number(r.read) || 0;
        if (!(Number(r.read) > 0) || off >= Number(r.total || st.size)) break;
      }
      if (!parts.length) return null;
      const blob = new Blob(parts, { type: f.mime || 'application/octet-stream' });
      blobCache.set(f.id, { blob, key });
      if (blobCache.size > 6) blobCache.delete(blobCache.keys().next().value);
      return blob;
    } catch (e) { return null; }
  }

  async function localPut(rec) {
    if (docsNative()) return true;   // 安卓上不再把文件塞进网页数据库
    return idbPut(rec);
  }

  async function localGet(id) {
    const f = findMeta(id);
    if (f && f.fileName && docsNative()) {
      const blob = await readDocFile(f);
      if (blob) return { id: id, blob: blob };
    }
    return idbGet(id);   // 迁移前的老数据还在库里
  }

  async function localDelete(id) {
    const f = findMeta(id);
    if (f && f.fileName && docsNative()) {
      try { JSON.parse(Native.trashDoc(f.fileName) || '{}'); } catch (e) {}
    }
    return idbDelete(id);
  }

  async function hydrateLocalFiles() {
    const all = (db.filesCache || []).concat(db.trashCache || []);
    for (const f of all) {
      if (f.fileName && docsNative()) {
        try {
          const st = JSON.parse(Native.docStat(f.fileName) || '{}');
          f._missing = !(st.ok && Number(st.size) > 0);
        } catch (e) { f._missing = true; }
      } else {
        const rec = await idbGet(f.id);
        f._missing = !(rec && rec.blob);
      }
    }
  }

  async function fileBlob(f) {
    const rec = await localGet(f.id);
    return rec && rec.blob ? rec.blob : null;
  }

  async function fileUrl(f) {
    if (!f) return '';
    if (f._url && liveBlobUrls.has(f._url)) return f._url;
    const blob = await fileBlob(f);
    if (!blob) { f._missing = true; return ''; }
    f._url = blobUrlFor(blob);
    f._missing = false;
    return f._url;
  }

  function saveAuth() {
    try { localStorage.setItem(authStorageKey(), JSON.stringify({ token: authToken, user: currentUser })); } catch (e) {}
    rememberCurrentAccount();
  }
  function clearAuth() {
    authToken = '';
    currentUser = null;
    syncInfo = null;
    QB.setToken('');
    try { localStorage.removeItem(authStorageKey()); } catch (e) {}
  }
  function isDesktopApp() { return !!(QB.isDesktop && QB.isDesktop()); }

  // 当前生效的服务器地址：Android 走原生桥，桌面走本机服务保存的远程配置，浏览器用同源地址
  function currentServerUrl() {
    try {
      if (QB.hasNative() && window.Native.server) return String(Native.server() || '');
      if (isDesktopApp() && QB.desktopServer) return String(QB.desktopServer() || '');
      return QB.serverBase ? QB.serverBase() : location.origin;
    } catch (e) { return ''; }
  }
  function nativeServerNow() { return currentServerUrl(); }

  function serverHostName(url) {
    try { const u = new URL(url); return u.hostname + (u.port ? ':' + u.port : ''); } catch (e) { return String(url || ''); }
  }

  // ── 多服务器配置（设备级 localStorage，按服务器隔离登录态/本地数据/同步）──
  function readServers() {
    try {
      const d = JSON.parse(localStorage.getItem(SERVERS_KEY) || 'null');
      if (d && Array.isArray(d.list)) {
        const list = d.list.filter((x) => x && x.url);
        return { currentId: String(d.currentId || ''), legacyUrl: String(d.legacyUrl || ''), list: list };
      }
    } catch (e) {}
    const seed = currentServerUrl();
    if (seed) {
      // 首次初始化：把当前生效服务器固化成列表第一台（沿用旧存储键的“主服务器”）
      const seeded = { currentId: '', legacyUrl: seed, list: [{ id: uid(), name: serverHostName(seed), url: seed }] };
      seeded.currentId = seeded.list[0].id;
      writeServers(seeded);
      return seeded;
    }
    return { currentId: '', legacyUrl: '', list: [] };
  }
  function writeServers(servers) {
    try {
      localStorage.setItem(SERVERS_KEY, JSON.stringify({
        currentId: servers.currentId || '',
        legacyUrl: servers.legacyUrl || '',
        list: servers.list || [],
      }));
    } catch (e) {}
  }
  function currentServerEntry() {
    const s = readServers();
    if (s.currentId) { const f = s.list.find((x) => x.id === s.currentId); if (f) return f; }
    return s.list[0] || null;
  }
  // 存储键隔离：首次种子/主服务器沿用旧键；其余服务器按 url 加 scope 后缀。
  // 桌面端在“未配置服务器”状态下首次添加的远端服务器没有旧键，也按 scope 隔离（与旧版桌面远端数据兼容）。
  function serverScopeKey() {
    const s = readServers();
    const cur = currentServerUrl();
    if (!cur) return '';
    if (s.legacyUrl && s.legacyUrl === cur) return '';
    return encodeURIComponent(cur);
  }
  function storageKeyFor(id) {
    const scope = serverScopeKey();
    if (scope) return LS_BASE + '@' + scope + ':' + id;
    return id === 'u1' ? LS_BASE : LS_BASE + ':' + id;
  }
  function authStorageKey() {
    const scope = serverScopeKey();
    return scope ? AUTH_KEY + '@' + scope : AUTH_KEY;
  }
  function accountScopeServer() { return nativeServerNow(); }
  function initials(name) { return String(name || '?').trim().slice(0, 1).toUpperCase(); }

  function renderSideUser(user) {
    const wrap = $('sideUser');
    if (!wrap) return;
    if (!user) { wrap.classList.add('hidden'); return; }
    wrap.classList.remove('hidden');
    const av = $('sideUserAvatar');
    const nm = $('sideUserName');
    const role = $('sideUserRole');
    if (av) av.textContent = initials(user.name || '?');
    if (nm) nm.textContent = user.name || '';
    if (role) role.textContent = (user.groupName || '我的圈子') + (user.role === 'admin' ? ' · 管理员' : '');
  }

  // 填 IP:端口 也能用：没写协议默认补 https；只有「裸 host（无端口、无路径）」才补默认端口 8730，
  // 带端口或带子路径（如 https://host/quizbook）保持原样，不乱加端口。
  function normalizeServer(v) {
    let s = String(v || '').trim().replace(/\s+/g, '');
    if (!s) return '';
    if (/^[a-z][a-z0-9+.-]*:\/\//i.test(s) && !/^https?:\/\//i.test(s)) throw new Error('服务器地址只支持 http 或 https');
    if (!/^https?:\/\//i.test(s)) s = 'https://' + s;
    const bare = /^https?:\/\/[^/:]+$/i.test(s);
    if (bare && !/:\d+$/.test(s)) s += ':8730';
    return s.replace(/\/+$/, '');
  }

  // 服务器健康探测：返回 { status: online|offline|cert|unknown, ms }
  // 当前服务器优先走应用内网络桥（native/desktop），其余地址在浏览器里直连探测。
  const serverProbeCache = {};
  async function probeServer(url) {
    const target = String(url || '').replace(/\/+$/, '');
    if (!target) return { status: 'offline', ms: 0 };
    const isCurrent = target === currentServerUrl();
    if (QB.hasNative() || isDesktopApp()) {
      if (!isCurrent) return { status: 'offline', ms: 0, error: '仅当前服务器可探测' };
      const started = performance.now();
      try {
        await QB.api('/health');
        const ms = Math.max(1, Math.round(performance.now() - started));
        const out = { status: 'online', ms: ms };
        serverProbeCache[target] = out;
        return out;
      } catch (e) {
        const msg = String((e && e.message) || e);
        const cert = /证书|certificate|SSL|TLS|502/i.test(msg);
        const out = { status: cert ? 'cert' : 'offline', ms: 0, error: msg };
        serverProbeCache[target] = out;
        return out;
      }
    }
    const started = performance.now();
    try {
      const res = await fetch(target + '/api/v1/health', { method: 'GET', cache: 'no-store' });
      const ms = Math.max(1, Math.round(performance.now() - started));
      if (!res.ok) {
        let body = '';
        try { body = await res.text(); } catch (e) {}
        const cert = res.status === 502 || /证书|certificate|SSL|TLS/i.test(body);
        const out = { status: cert ? 'cert' : 'offline', ms: ms };
        serverProbeCache[target] = out;
        return out;
      }
      const out = { status: 'online', ms: ms };
      serverProbeCache[target] = out;
      return out;
    } catch (e) {
      const msg = String((e && e.message) || e);
      const cert = /证书|certificate|SSL|TLS/i.test(msg);
      const out = { status: cert ? 'cert' : 'offline', ms: 0, error: msg };
      serverProbeCache[target] = out;
      return out;
    }
  }
  function probeStatusText(p) {
    if (!p) return '未检测';
    if (p.status === 'online') return '在线 · ' + p.ms + ' ms';
    if (p.status === 'cert') return '证书错误';
    return '离线';
  }

  // 进入「我的」页时探测一次当前服务器，回来后只就地刷新状态行文字（不重绘整页，避免再次触发探测）
  let serverProbeBusy = false;
  async function probeCurrentServer() {
    const cur = currentServerUrl();
    if (!cur || serverProbeBusy) return;
    serverProbeBusy = true;
    try { await probeServer(cur); } finally { serverProbeBusy = false; }
    if (authScreen) return;
    const spot = document.querySelector('[data-act="open-server-config"] .setting-side > span');
    if (spot) {
      const st = serverStatusText();
      spot.textContent = st;
      spot.className = 'srv-state ' + statusTextClass(st);
    }
  }

  // 账号页：先填服务器地址，再登录或注册；打开页面本身不发任何请求
  let authDraft = { name: '', server: '' };

  function renderAuth() {
    const register = authMode === 'register';
    const cur = currentServerUrl();
    const cached = serverProbeCache[cur];
    const statusText = cached ? probeStatusText(cached) : '检测中…';
    const statusCls = cached ? probeStatusClass(cached) : 'srv-state-wait';
    if (view) view.innerHTML =
      '<div class="auth-wrap auth-single">' +
      '<div class="switch-top auth-top">' +
      '<button class="btn ghost small switch-back" data-act="auth-back" aria-label="返回">' + icon('back') + '</button>' +
      '<h1>登录或注册</h1><span class="switch-side"></span></div>' +
      '<div class="auth-card">' +
      '<div class="auth-server-status" id="authServerStatus">' +
        '<span class="auth-server-status-text srv-state ' + statusCls + '">' + esc(statusText) + '</span>' +
        '<button class="btn ghost small" data-act="auth-server-refresh" aria-label="刷新">' + icon('refresh') + '</button>' +
        '<button class="btn ghost small" data-act="auth-server-switch" aria-label="切换服务器">' + icon('server') + '</button>' +
      '</div>' +
      '<div class="auth-switch">' +
      '<button data-act="auth-mode" data-mode="login" class="' + (register ? '' : 'on') + '">登录</button>' +
      '<button data-act="auth-mode" data-mode="register" class="' + (register ? 'on' : '') + '">注册</button>' +
      '</div>' +
      '<label class="auth-label">账号<input id="authName" class="text auth-input" autocomplete="username" spellcheck="false" value="' + esc(authDraft.name || '') + '" placeholder="3–20 位，字母开头"></label>' +
      '<label class="auth-label">密码<input id="authPassword" class="text auth-input" type="password" autocomplete="' + (register ? 'new-password' : 'current-password') + '" placeholder="' + (register ? '至少 8 位，要含字母和数字' : '') + '"></label>' +
      (register
        ? '<label class="auth-label">确认密码<input id="authPassword2" class="text auth-input" type="password" autocomplete="new-password" placeholder="再输一次"></label>' +
          '<label class="auth-label">邀请码（服务器要求时才填）<input id="authInvite" class="text auth-input" autocapitalize="characters" placeholder="服务器没开邀请码就留空"></label>'
        : '') +
      '<button class="btn primary auth-submit" data-act="auth-submit">' + (register ? '注册并登录' : '登录') + '</button>' +
      '<button class="btn secondary auth-unified" data-act="unified-login" id="btnUnifiedLogin">通过统一账号登录</button>' +
      '</div></div>';
    authScreen = true;
    document.body.classList.add('auth-mode');
    renderSideUser(null);
    const tabs = $('tabs');
    if (tabs) tabs.classList.add('hidden');
    const viewerEl = $('viewer');
    if (viewerEl) viewerEl.classList.add('hidden');
    refreshAuthServerStatus();
  }

  // 登录页状态条：进入时自动探测一次当前服务器，刷新按钮重新探测
  async function refreshAuthServerStatus() {
    const cur = currentServerUrl();
    const el = $('authServerStatus');
    const text = el && el.querySelector('.auth-server-status-text');
    if (text) {
      text.textContent = '检测中…';
      text.className = 'auth-server-status-text srv-state srv-state-wait';
    }
    const p = await probeServer(cur);
    if (text) {
      text.textContent = probeStatusText(p);
      text.className = 'auth-server-status-text srv-state ' + probeStatusClass(p);
    }
  }

  // 切换登录/注册：保留已填的账号，密码不保留
  function switchAuthMode(mode) {
    const n = $('authName');
    authDraft = { name: n ? n.value : authDraft.name, server: authDraft.server };
    authMode = mode === 'register' ? 'register' : 'login';
    renderAuth();
  }

  async function submitAuth() {
    const mode = authMode === 'register' ? 'register' : 'login';
    const name = ($('authName') && $('authName').value || '').trim();
    const password = ($('authPassword') && $('authPassword').value || '');
    const invite = ($('authInvite') && $('authInvite').value || '').trim();
    if (!name) { toast('先填账号'); return; }
    if (mode === 'register') {
      if (!/^[A-Za-z][A-Za-z0-9_-]{2,19}$/.test(name)) { toast('账号 3–20 位，字母开头，只能用字母、数字、下划线、连字符'); return; }
      if (password.length < 8 || password.length > 64) { toast('密码需要 8–64 位'); return; }
      if (!/^[\x21-\x7E]+$/.test(password)) { toast('密码只能用字母、数字和英文符号，不能有空格或中文'); return; }
      if (!/[A-Za-z]/.test(password) || !/[0-9]/.test(password)) { toast('密码要同时包含字母和数字'); return; }
      const pw2 = ($('authPassword2') && $('authPassword2').value || '');
      if (password !== pw2) { toast('两次输入的密码不一致'); return; }
    } else if (!password) {
      toast('先填密码'); return;
    }
    const btn = document.querySelector('[data-act="auth-submit"]');
    if (btn) { btn.disabled = true; btn.textContent = '正在连接服务器…'; }
    try {
      const path = mode === 'register' ? '/auth/register' : '/auth/login';
      const payload = { name, password };
      if (mode === 'register' && invite) payload.invite = invite;
      const r = await QB.api(path, { method: 'POST', body: payload });
      if (r.user && r.user.mustChangePassword) {
        // 初始密码账号：先停在这里改密，改完才进应用
        authToken = r.token;
        currentUser = r.user;
        QB.setToken(r.token);
        saveAuth();
        renderForcePassword();
        toast('这个账号还在用初始密码，请先改掉');
        return;
      }
      await enterUser(r.token, r.user, true);
      logLine('I', mode === 'register' ? '注册成功并进入账号' : '登录成功');
      toast(mode === 'register' ? '已创建「' + r.user.name + '」，资料只属于这个账号' : '欢迎回来，' + r.user.name);
    } catch (e) {
      toast(e && e.status ? (e.message || '操作失败') : '连不上服务器：' + ((e && e.message) || '请检查地址和端口'));
      if (btn) {
        btn.disabled = false;
        btn.textContent = mode === 'register' ? '注册并登录' : '登录';
      }
    }
  }

  // 账号是可选功能：入口只打开配置页，填好地址点登录才连服务器
  function startAuth() {
    authBackToSwitch = false;
    renderAuth();
  }

  function openAddAccountFromSwitch() {
    authBackToSwitch = true;
    authMode = 'login';
    authDraft = { name: '', server: '' };
    accountSwitchOpen = false;
    accountManage = false;
    renderAuth();
  }

  function backToSwitchFromAuth() {
    authBackToSwitch = false;
    authScreen = false;
    document.body.classList.remove('auth-mode');
    const tabs = $('tabs');
    if (tabs) tabs.classList.remove('hidden');
    renderSideUser(currentUser);
    accountSwitchOpen = true;
    accountManage = false;
    renderAccountSwitch();
  }

  // 登录页左上角返回：回到进入登录页之前的页面
  async function authBack() {
    if (authBackToSwitch) { backToSwitchFromAuth(); return; }
    if (accountSettingsOpen) {
      authScreen = false;
      document.body.classList.remove('auth-mode');
      const tabs = $('tabs');
      if (tabs) tabs.classList.remove('hidden');
      renderSideUser(currentUser);
      renderAccountSettings();
      return;
    }
    if (isLoggedIn()) {
      authScreen = false;
      document.body.classList.remove('auth-mode');
      const tabs = $('tabs');
      if (tabs) tabs.classList.remove('hidden');
      renderSideUser(currentUser);
      renderMe();
      markTab('me');
      return;
    }
    await skipAuth();
  }

  // 账号是可选功能：退回本机模式，原页面还在哪就回哪
  async function skipAuth() {
    const back = tab;
    await enterLocal();
    if (back && back !== 'files') showTab(back);
  }

  async function enterUser(token, user, silent) {
    authScreen = false;
    authBackToSwitch = false;
    accountSettingsOpen = false;
    accountSwitchReturnSettings = false;
    accountSwitchOpen = false;
    accountManage = false;
    accountDetailOpen = false;
    serverConfigOpen = false;
    ticketsOpen = false;
    myTickets = null;
    ticketsError = '';
    authToken = token;
    currentUser = user;
    adminInfo = null;
    QB.setToken(token);
    LS_KEY = storageKeyFor(user.id);
    db = load(LS_KEY);
    syncInfo = loadSyncInfoFor(user.id);
    saveAuth();
    lanPushAccountMeta();
    const tabs = $('tabs');
    if (tabs) tabs.classList.remove('hidden');
    document.body.classList.remove('auth-mode');
    renderSideUser(user);
    await hydrateLocalFiles();
    showTab('files');
    initSync();
    startCommon();
    checkSync(true);
    if (!silent) toast('已进入 ' + user.name + ' 的账号');
  }

  // 登录/改密共用的新密码规则，和服务器一致
  function passwordProblem(pw) {
    if (!pw || pw.length < 8 || pw.length > 64) return '密码需要 8–64 位';
    if (!/^[\x21-\x7E]+$/.test(pw)) return '密码只能用字母、数字和英文符号，不能有空格或中文';
    if (!/[A-Za-z]/.test(pw) || !/[0-9]/.test(pw)) return '密码要同时包含字母和数字';
    return '';
  }

  // 初始密码账号的强制改密页：改完之前不显示底部标签，也不进主界面
  function renderForcePassword() {
    authScreen = true;
    document.body.classList.add('auth-mode');
    renderSideUser(null);
    const tabs = $('tabs');
    if (tabs) tabs.classList.add('hidden');
    const viewerEl = $('viewer');
    if (viewerEl) viewerEl.classList.add('hidden');
    view.innerHTML = '<div class="auth-wrap"><div class="auth-brand"><div class="auth-brand-top"><div class="auth-mark">Q</div>' +
      '<div class="auth-name">QuizBook</div></div>' +
      '<div class="auth-copy">先改密码，<br>再开始用。</div></div>' +
      '<div class="auth-card"><h1 class="auth-heading">修改初始密码</h1>' +
      '<div class="auth-lead">账号「' + esc(currentUser && currentUser.name || '') + '」还在用初始密码，改完才能继续。</div>' +
      '<label class="auth-label">当前密码<input id="forcePwOld" class="text auth-input" type="password" autocomplete="current-password" placeholder="初始密码"></label>' +
      '<label class="auth-label">新密码<input id="forcePwNew" class="text auth-input" type="password" autocomplete="new-password" placeholder="至少 8 位，要含字母和数字"></label>' +
      '<label class="auth-label">确认新密码<input id="forcePwNew2" class="text auth-input" type="password" autocomplete="new-password" placeholder="再输一次"></label>' +
      '<button class="btn primary auth-submit" data-act="force-pw-submit">保存并进入</button>' +
      '<button class="btn ghost auth-skip" data-act="logout">退出登录</button>' +
      '</div></div>';
  }

  async function submitForcePassword() {
    const oldPw = ($('forcePwOld') && $('forcePwOld').value) || '';
    const newPw = ($('forcePwNew') && $('forcePwNew').value) || '';
    const newPw2 = ($('forcePwNew2') && $('forcePwNew2').value) || '';
    if (!oldPw) { toast('先填当前密码（初始密码）'); return; }
    const bad = passwordProblem(newPw);
    if (bad) { toast(bad); return; }
    if (newPw !== newPw2) { toast('两次输入的新密码不一致'); return; }
    if (newPw === oldPw) { toast('新密码不能和当前密码一样'); return; }
    const btn = document.querySelector('[data-act="force-pw-submit"]');
    if (btn) { btn.disabled = true; btn.textContent = '正在保存…'; }
    toast('正在保存…');
    try {
      const r = await QB.api('/auth/change-password', { method: 'POST', body: { oldPassword: oldPw, newPassword: newPw } });
      const user = r.user || Object.assign({}, currentUser, { mustChangePassword: false });
      document.body.classList.remove('auth-mode');
      await enterUser(authToken, user, true);
      logLine('I', '密码已修改（初始密码）');
      toast('密码已修改，以后用新密码登录');
    } catch (e) {
      toast((e && e.message) || '修改失败');
      if (btn) { btn.disabled = false; btn.textContent = '保存并进入'; }
    }
  }

  async function enterLocal() {
    authScreen = false;
    authBackToSwitch = false;
    accountSettingsOpen = false;
    accountSwitchReturnSettings = false;
    accountSwitchOpen = false;
    accountManage = false;
    accountDetailOpen = false;
    serverConfigOpen = false;
    ticketsOpen = false;
    myTickets = null;
    ticketsError = '';
    currentUser = { id: 'local', name: '本机', groupName: '本机资料' };
    authToken = '';
    syncInfo = null;
    adminInfo = null;
    QB.setToken('');
    LS_KEY = 'qb.local.v1';
    db = load(LS_KEY);
    document.body.classList.remove('auth-mode');
    const tabs = $('tabs');
    if (tabs) tabs.classList.remove('hidden');
    lanPushAccountMeta();
    renderSideUser(currentUser);
    await hydrateLocalFiles();
    showTab('files');
    startCommon();
  }

  async function logout() {
    const old = currentUser && currentUser.name;
    if (currentUser && currentUser.id && currentUser.id !== 'local') forgetSavedAccount(currentUser.id, nativeServerNow());
    clearAuth();
    await enterLocal();
    logLine('I', '退出登录，回到本机模式');
    toast(old ? '已退出 ' + old + '，回到本机模式' : '已退出登录');
  }


  // ── 路由 ─────────────────────────────────────────────────
  function markTab(name) {
    Array.prototype.forEach.call(document.querySelectorAll('#tabs button, .side-nav button'), (b) => {
      b.classList.toggle('on', b.getAttribute('data-tab') === name);
    });
  }

  function showTab(name) {
    tab = name;
    dragDepth = 0;
    setDropOverlay(false);
    recordsOpen = false;
    adminOpen = false;
    accountSettingsOpen = false;
    accountSwitchReturnSettings = false;
    accountSwitchOpen = false;
    accountManage = false;
    accountDetailOpen = false;
    serverConfigOpen = false;
    ticketsOpen = false;
    myTickets = null;
    ticketsError = '';
    markTab(name);
    logLine('I', '页面：' + name);
    render();
  }

  function render() {
    if (authScreen) return;
    if (serverConfigOpen) renderServerConfig();
    else if (accountDetailOpen) renderAccountDetail();
    else if (accountSettingsOpen) renderAccountSettings();
    else if (accountSwitchOpen) renderAccountSwitch();
    else if (ticketsOpen) renderTickets();
    else if (adminOpen && isAdminUser()) renderAdminPanel();
    else if (tab === 'records') renderRecords();
    else if (tab === 'me') renderMe();
    else renderFiles();
  }

  // ── 我的 ─────────────────────────────────────────────────
  function serverLabel() {
    try {
      if (QB.hasNative() && window.Native.server) return window.Native.server();
      return location.origin + '（同源）';
    } catch (e) { return '未配置'; }
  }

  function appVersion() {
    try {
      if (QB.hasNative() && window.Native.version) return window.Native.version() || '0.7.2';
      if (DESKTOP && DESKTOP.version) return DESKTOP.version;
    } catch (e) {}
    return '0.7.2';
  }

  /** 设置页的一行：整行可点，右侧只放当前值 + 箭头，不再塞按钮 */
  function mimeForExt(ext) {
    const m = {
      '.pdf': 'application/pdf',
      '.doc': 'application/msword',
      '.docx': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      '.png': 'image/png', '.jpg': 'image/jpeg', '.jpeg': 'image/jpeg', '.webp': 'image/webp', '.gif': 'image/gif',
      '.txt': 'text/plain', '.md': 'text/markdown',
    };
    return m[ext] || 'application/octet-stream';
  }

  // 「我的」→ 存储位置：只读展示，路径不可改
  async function openDocsPath() {
    if (!docsNative()) { toast('网页版没有本地文件夹，资料存在浏览器数据库里'); return; }
    try {
      const p = JSON.parse(Native.docsDirPath() || '{}');
      const listed = JSON.parse(Native.listDocs() || '{}');
      const files = listed.files || [];
      const total = files.reduce((n, x) => n + (Number(x.size) || 0), 0);
      openModal('<h3>存储位置</h3>' +
        '<div class="sub">资料原件就是这里的真文件，不在浏览器数据库里</div>' +
        '<div class="path-box"><b>资料</b><div class="path-text">' + esc(p.path || '') + '</div></div>' +
        '<div class="path-box"><b>垃圾站</b><div class="path-text">' + esc(p.trash || '') + '</div></div>' +
        '<div class="sub">当前有 ' + files.length + ' 个文件，共 ' + esc(fmtSize(total)) + '</div>' +
        '<div class="hint">这是应用私有目录，Android 11 以后系统文件管理器看不到它；要用别的应用打开，在资料卡片上点「用其他应用打开」。</div>' +
        '<div class="actions"><button class="btn" data-act="close-modal">关闭</button></div>');
    } catch (e) { toast('读取路径失败：' + e.message); }
  }

  // 「我的」→ 扫描：文件还在、库里没有的，扫出来重新登记
  async function scanDocs() {
    if (!docsNative()) { toast('网页版没有本地文件夹'); return; }
    try {
      const listed = JSON.parse(Native.listDocs() || '{}');
      const files = listed.files || [];
      const known = new Set((db.filesCache || []).concat(db.trashCache || [])
        .map((f) => f.fileName).filter(Boolean));
      const unknown = files.filter((x) => !known.has(x.name));
      if (!unknown.length) { toast('没有多余文件，库里都登记过了'); logLine('I', '扫描本地文件：无多余文件（共 ' + files.length + ' 个）'); return; }
      logLine('I', '扫描本地文件：发现 ' + unknown.length + ' 个未登记（共 ' + files.length + ' 个）');
      openModal('<h3>发现 ' + unknown.length + ' 个没登记的文件</h3>' +
        '<div class="sub">这些文件在本地文件夹里，但资料库里没有它们</div>' +
        '<div class="orphan-list">' + unknown.slice(0, 12).map((x) =>
          '<div class="pick-row"><span>' + esc(x.name) + '</span><em>' + esc(fmtSize(Number(x.size) || 0)) + '</em></div>').join('') + '</div>' +
        (unknown.length > 12 ? '<div class="hint">还有 ' + (unknown.length - 12) + ' 个…</div>' : '') +
        '<div class="actions"><button class="btn" data-act="close-modal">先不管</button>' +
        '<button class="btn primary" data-act="import-orphans">全部登记为资料</button></div>');
    } catch (e) { toast('扫描失败：' + e.message); }
  }

  async function importOrphanDocs() {
    if (!docsNative()) return;
    try {
      const listed = JSON.parse(Native.listDocs() || '{}');
      const files = listed.files || [];
      const known = new Set((db.filesCache || []).concat(db.trashCache || [])
        .map((f) => f.fileName).filter(Boolean));
      let n = 0;
      files.forEach((x) => {
        if (known.has(x.name)) return;
        const m = /^([A-Za-z0-9]+)_(.*)$/.exec(x.name);
        const id = m ? m[1] : uid();
        const rest = m ? m[2] : x.name;
        const ext = localExt(rest);
        if (['.pdf', '.doc', '.docx', '.png', '.jpg', '.jpeg', '.webp', '.gif', '.txt', '.md'].indexOf(ext) < 0) return;
        if ((db.filesCache || []).some((y) => y.id === id)) return;
        const now = new Date().toISOString();
        db.filesCache.push({
          id: id, no: nextLocalNo(), code: nextLocalCode(), createdAt: now,
          ownerId: 'local', visibility: 'private',
          name: rest.slice(0, rest.length - ext.length) || rest,
          ext: ext, mime: mimeForExt(ext),
          size: Number(x.size) || 0, mtime: Number(x.mtime) || 0,
          category: '待分类', tags: [], note: '', version: 1, updatedAt: now,
          __local: true, fileName: x.name,
        });
        n++;
      });
      if (n) {
        save();
        logLine('I', '登记未登记文件 ' + n + ' 个');
        toast('已登记 ' + n + ' 份资料');
        closeModal();
        showTab('files');
      } else toast('没有可登记的文件');
    } catch (e) { toast('登记失败：' + e.message); }
  }

  function meRow(ic, title, sub, act, value, extra, valueCls) {
    return '<div class="setting-row"' + (act ? ' data-act="' + act + '"' : '') + '>' +
      '<div class="setting-main"><div class="setting-title">' + icon(ic) + title + '</div>' +
      (sub ? '<div class="setting-value">' + sub + '</div>' : '') + '</div>' +
      '<div class="setting-side">' + (value != null && value !== '' ? '<span' + (valueCls ? ' class="' + valueCls + '"' : '') + '>' + esc(String(value)) + '</span>' : '') +
      (extra || '') +
      (act ? '<i class="lan-arrow">' + icon('right') + '</i>' : '') + '</div></div>';
  }

  function meSection(title) {
    return '<div class="me-section-title">' + esc(title) + '</div>';
  }

  // 「我的」页那行右侧显示日志占用（没有日志就写「暂无」）
  function logSizeText() {
    if (!logsNative()) return '仅安卓';
    try {
      const o = JSON.parse(Native.logInfo() || '{}');
      const size = Number(o.size) || 0;
      if (!size) return '暂无';
      return (Number(o.files) || 0) + ' 个 · ' + fmtSize(size);
    } catch (e) { return '查看'; }
  }

  // 一次性导出：当前账号的 localStorage 数据 + docs/ 里的原件。
  // 新版 Flutter 导入时只需要这个 ZIP，不需要读取旧版私有目录。
  function exportAllData() {
    if (!(QB.hasNative() && window.Native.exportAllData)) {
      toast('当前环境不支持导出');
      return;
    }
    let data;
    try {
      data = JSON.parse(JSON.stringify(db, function (k, v) {
        if (k === '_url' || k === '_missing' || k === '_pending') return undefined;
        return v;
      }));
    } catch (e) {
      toast('整理数据失败：' + e.message);
      return;
    }
    const payload = {
      schema: 1,
      exportedAt: new Date().toISOString(),
      appVersion: appVersion(),
      account: currentUser ? {
        id: currentUser.id || '',
        name: currentUser.name || '',
        groupName: currentUser.groupName || ''
      } : { id: 'local', name: '本机' },
      data: data,
    };
    openModal('<h3>正在导出全部数据</h3>' +
      '<div class="sub">记录、分类、资料元数据和 docs/ 原件会打包成一个 ZIP。</div>' +
      '<div class="hint">资料多时需要一会儿，请保持应用在前台。完成后文件在「下载/QuizBook」。</div>');
    try {
      Native.exportAllData(JSON.stringify(payload));
    } catch (e) {
      closeModal();
      toast('导出失败：' + e.message);
    }
  }

  window.__qbExportDone = function (raw) {
    let res = raw;
    if (typeof res === 'string') {
      try { res = JSON.parse(res); } catch (e) { res = null; }
    }
    closeModal();
    if (!res || !res.ok) {
      openModal('<h3>导出失败</h3>' +
        '<div class="sub">' + esc((res && res.error) || '未知错误') + '</div>' +
        '<div class="hint">可以先检查手机剩余空间，或重试一次。</div>' +
        '<div class="actions"><button class="btn primary" data-act="close-modal">知道了</button></div>');
      return;
    }
    openModal('<h3>导出完成</h3>' +
      '<div class="sub">' + esc(res.path || '下载/QuizBook') + '</div>' +
      '<div class="browse-answer" style="margin-top:10px"><div class="body">' +
      '记录 ' + Number(res.recordCount || 0) + ' 条 · 资料 ' + Number(res.metaFileCount || 0) +
      ' 份 · 原件 ' + Number(res.fileCount || 0) + ' 个 · ' + fmtSize(Number(res.size) || 0) +
      '</div></div>' +
      '<div class="hint">把这个 ZIP 保存好；新版拾笺的「导入旧版数据」会读取它。</div>' +
      '<div class="actions"><button class="btn primary" data-act="close-modal">知道了</button></div>');
    logLine('I', '导出全部数据：' + (res.path || ''));
  };

  // 日志文件按时间正序保存；弹窗里最新一条放最上面，反馈日志包仍留正序
  function logNewestFirst(txt) {
    const lines = String(txt || '').trim().split(/\r?\n/).filter(Boolean);
    return lines.reverse().join('\n');
  }

  async function openLogs() {
    if (!logsNative()) { toast('网页版没有运行日志'); return; }
    try {
      const info = JSON.parse(Native.logInfo() || '{}');
const data = JSON.parse(Native.logRead(800) || '{}');
      const txt = logNewestFirst(data.text);
      openModal('<h3>运行日志</h3>' +
        '<div class="sub">最近 ' + (Number(data.days) || 30) + ' 天 · ' +
        ((Number(info.files) || 0) + ' 个文件 · ' + esc(fmtSize(Number(info.size) || 0))) + '</div>' +
        '<div class="path-box"><b>位置</b><div class="path-text">' + esc(String(data.path || info.path || '')) + '</div></div>' +
        '<div class="log-view">' + esc(txt || '还没有日志') + '</div>' +
        '<div class="hint">只记运行步骤和报错，不记资料正文。保留最近 30 天，单日文件超过 1 MB 时只留最新 512 KB，30 天前的自动删除。</div>' +
        '<div class="actions">' +
        '<button class="btn" data-act="close-modal">关闭</button>' +
        '<button class="btn" data-act="logs-refresh">刷新</button>' +
        '<button class="btn danger" data-act="logs-clear">清空</button></div>');
    } catch (e) {
      toast('读取日志失败：' + e.message);
    }
  }

  function clearLogs() {
    if (!logsNative()) return;
    if (!confirm('清空全部运行日志？清空后无法恢复。')) return;
    try {
      Native.logClear();
      logLine('I', '日志已清空');
      toast('日志已清空');
      if (tab === 'me') renderMe();
      openLogs();
    } catch (e) { toast('清空失败：' + e.message); }
  }

  function legacyDb() {
    try { return load('qb.local.v1'); } catch (e) { return {}; }
  }

  function legacyCounts() {
    const d = legacyDb();
    const recIds = new Set((db.records || []).map((x) => x && x.id));
    const fileIds = new Set((db.filesCache || []).concat(db.trashCache || []).map((x) => x && x.id));
    const records = (d.records || []).filter((r) => r && r.id && !recIds.has(r.id)).length;
    const files = (d.filesCache || []).concat(d.trashCache || [])
      .filter((f) => f && f.id && !fileIds.has(f.id)).length;
    const cats = (d.categories || []).filter((c) => c && (db.categories || []).indexOf(c) < 0).length;
    return { records: records, files: files, cats: cats, total: records + files + cats };
  }

  function probeStatusClass(p) {
    if (!p) return 'srv-state-wait';
    if (p.status === 'online') return 'srv-state-on';
    if (p.status === 'cert') return 'srv-state-bad';
    return 'srv-state-off';
  }
  function statusTextClass(text) {
    const t = String(text || '');
    if (t.indexOf('在线') === 0) return 'srv-state-on';
    if (t.indexOf('离线') === 0) return 'srv-state-off';
    if (t.indexOf('证书') >= 0) return 'srv-state-bad';
    return 'srv-state-wait';
  }
  function serverStatusRow() {
    const text = serverStatusText();
    return meRow('server', '服务器', '', 'open-server-config', text, '', 'srv-state ' + statusTextClass(text));
  }

  // 我的页/登录页状态条：只展示是否连接 + 延迟，不展示版本号、服务器时间或已运行时长
  function serverStatusText() {
    const p = serverProbeCache[currentServerUrl()];
    return probeStatusText(p);
  }

  function openSoonModal(desc) {
    openModal('<h3>功能暂未实现</h3>' +
      '<div class="sub">' + esc(desc) + '</div>' +
      '<div class="hint">这里先保留了入口，具体功能还没有开放。</div>' +
      '<div class="actions"><button class="btn primary" data-act="close-modal">知道了</button></div>');
  }

  function syncCardHtml() {
    if (!isLoggedIn()) {
      return '<div class="settings-group">' +
        serverStatusRow() +
        meRow('swap', '局域网同步', '同一 Wi-Fi 下配对后互传记录和资料，双方都要确认', 'open-lan', (lanDb.peers && lanDb.peers.length) ? (lanDb.peers.length + ' 台已配对') : '未配对') +
        '</div>';
    }
    const b = syncBadge();
    const d = getDevice();
    const legacy = legacyCounts();
    return '<div class="settings-group">' +
      '<div class="setting-row" data-act="open-sync">' +
        '<div class="setting-main"><div class="setting-title">' + icon('refresh') + '同步状态</div>' +
        '<div class="setting-value">' + esc((currentUser.name || '') + ' · ' + (currentUser.groupName || '我的圈子') + (isAdminUser() ? ' · 管理员' : '')) + '</div>' +
        '<div class="setting-value sync-value">' + esc(syncDetailText()) + '</div></div>' +
        '<div class="setting-side"><span class="sync-badge ' + b.cls + '">' + esc(b.label) + '</span>' +
        '<i class="lan-arrow">' + icon('right') + '</i></div></div>' +
      serverStatusRow() +
      meRow('swap', '局域网同步', '同一 Wi-Fi 下配对后互传记录和资料，双方都要确认', 'open-lan', (lanDb.peers && lanDb.peers.length) ? (lanDb.peers.length + ' 台已配对') : '未配对') +
      meRow('device', '本机名称', esc(d.name) + ' · 用来区分多台设备', 'sync-rename-device', '修改') +
      (legacy.total ? meRow('archive', '并入本机数据',
        '把未登录时的 ' + legacy.records + ' 条记录、' + legacy.files + ' 份资料、' + legacy.cats + ' 个分类复制到这个账号',
        'sync-import-local', legacy.total + ' 项') : '') +
      '</div>';
  }

  function openAccountSettings() {
    accountSettingsOpen = true;
    accountSwitchReturnSettings = false;
    tab = 'me';
    markTab('me');
    renderAccountSettings();
  }

  function closeAccountSettings() {
    accountSettingsOpen = false;
    accountSwitchReturnSettings = false;
    renderMe();
    markTab('me');
  }

  async function shadowSetPassword() {
    if (!isLoggedIn() || !currentUser || !currentUser.isShadow) return;
    const input = prompt('请输入本地密码（至少 8 位，含字母和数字）：');
    if (input == null) return;
    const bad = passwordProblem(input);
    if (bad) { toast(bad); return; }
    try {
      const r = await QB.api('/auth/set-local-password', { method: 'POST', body: { newPassword: input } });
      if (r.user) currentUser = r.user;
      currentUser.localPasswordSet = true;
      saveAuth();
      toast('本地密码已设置，以后可用密码登录');
      renderAccountDetail();
    } catch (e) {
      toast((e && e.message) || '设置失败');
    }
  }

  // 账号设置：只保留「用户名」和「切换账号」两行；改密/退出/影子账号设密码都收进账号详情页
  function renderAccountSettings() {
    const logged = isLoggedIn();
    const saved = savedAccounts();
    const name = logged ? (currentUser.name || '未命名账号') : (accountLabel() || '未命名账户');
    const switchValue = saved.length ? (saved.length + ' 个') : '添加';
    const rows = logged
      ? meRow('user', '用户名', '', 'open-change-name', name) +
        meRow('swap', '切换账号', '', 'open-account-switch', switchValue)
      : meRow('user', '用户名', '', 'account-rename', name) +
        meRow('swap', '切换账号', '', 'open-account-switch', switchValue);
    view.innerHTML = '<div class="switch-top">' +
      '<button class="btn ghost small switch-back" data-act="account-settings-back" aria-label="返回">' + icon('back') + '</button>' +
      '<h1>账号设置</h1><span class="switch-side"></span></div>' +
      '<div class="settings-group account-settings-group">' + rows + '</div>';
  }

  function openAccountSwitch() {
    accountSwitchReturnSettings = !!accountSettingsOpen;
    accountManage = false;
    accountSettingsOpen = false;
    accountSwitchOpen = true;
    renderAccountSwitch();
  }

  function closeAccountSwitch() {
    accountSwitchOpen = false;
    accountManage = false;
    const backToSettings = accountSwitchReturnSettings;
    accountSwitchReturnSettings = false;
    if (backToSettings) { accountSettingsOpen = true; renderAccountSettings(); return; }
    renderMe();
    markTab('me');
  }

  function renderAccountSwitch() {
    const list = savedAccounts();
    const curId = isLoggedIn() ? currentUser.id : '';
    const curServer = accountScopeServer();
    const rows = list.map((a) => {
      const u = a.user || {};
      const isCur = a.id === curId && String(a.server || '') === curServer;
      const key = savedAccountKey(a);
      const sub = [u.groupName || '我的圈子', u.role === 'admin' ? '管理员' : ''].filter(Boolean).join(' · ');
      const rowAct = isCur ? 'account-detail' : 'account-switch-pick';
      return '<div class="account-row' + (isCur ? ' current' : '') + '"' +
        ((isCur || accountManage) ? ' data-act="' + rowAct + '"' : ' data-act="account-switch-pick" data-key="' + esc(key) + '"') + '>' +
        '<span class="account-avatar">' + esc(initials(a.name || u.name)) + '</span>' +
        '<div class="account-main"><b>' + esc(a.name || u.name || '账号') + '</b>' +
        '<span>' + esc(sub) + '</span></div>' +
        (isCur ? '<span class="account-check">' + icon('check') + '</span>' : '') +
        (accountManage
          ? '<button class="btn small danger account-remove" data-act="account-switch-remove" data-key="' + esc(key) + '">移除</button>'
          : (isCur ? '' : '<i class="lan-arrow">' + icon('right') + '</i>')) +
        '</div>';
    }).join('');
    view.innerHTML = '<div class="switch-top">' +
      '<button class="btn ghost small switch-back" data-act="account-switch-back" aria-label="返回">' + icon('back') + '</button>' +
      '<h1>切换账号</h1>' +
      '<button class="btn ghost small" data-act="account-switch-manage">' + (accountManage ? '完成' : '管理') + '</button>' +
      '</div>' +
      '<div class="account-list">' + rows +
      '<div class="account-row add" data-act="account-switch-add">' +
      '<span class="account-avatar add">' + icon('plus') + '</span>' +
      '<div class="account-main"><b>添加或注册新账号</b>' +
      '<span>' + '登录或注册另一个账号' + '</span></div>' +
      '</div></div>' +
      '<div class="hint account-switch-hint">切换后直接进入该账号，不用再输密码；每个账号在这台设备上的资料分开保存。</div>';
  }

  // ── 账号详情整页：改密 / 影子账号设本地密码 / 退出登录都收在这里 ──
  function openAccountDetail() {
    accountDetailReturnTo = accountSwitchOpen ? 'switch' : 'settings';
    accountDetailOpen = true;
    renderAccountDetail();
  }
  function closeAccountDetail() {
    accountDetailOpen = false;
    if (accountDetailReturnTo === 'settings') { accountSettingsOpen = true; renderAccountSettings(); return; }
    accountSwitchOpen = true;
    renderAccountSwitch();
  }

  function renderAccountDetail() {
    const u = currentUser || {};
    const server = accountScopeServer();
    const shadow = !!(u.isShadow && !u.localPasswordSet);
    const name = u.name || '未命名账号';
    const rows =
      '<div class="setting-row"><div class="setting-main"><div class="setting-title">' + icon('user') + '账号</div>' +
        '<div class="setting-value">' + esc(name) + '</div></div><div class="setting-side"></div></div>' +
      '<div class="setting-row"><div class="setting-main"><div class="setting-title">' + icon('server') + '服务器</div>' +
        '<div class="setting-value">' + esc(server || '本机') + '</div></div><div class="setting-side"></div></div>' +
      meRow('settings', '修改密码', '', 'open-change-password', '') +
      (shadow ? '<div class="setting-row shadow-pw-row"><div class="setting-main"><div class="setting-title">本地密码未设置</div>' +
        '<div class="setting-value">这是通过统一账号自动绑定的影子账号，还没有本地密码；设置后可用账号 + 密码登录。</div></div>' +
        '<div class="setting-side"><button class="btn small primary" data-act="shadow-set-pw">设置本地密码</button></div></div>' : '');
    view.innerHTML = '<div class="switch-top">' +
      '<button class="btn ghost small switch-back" data-act="account-detail-back" aria-label="返回">' + icon('back') + '</button>' +
      '<h1>账号详情</h1><span class="switch-side"></span></div>' +
      '<div class="settings-group account-settings-group">' + rows + '</div>' +
      '<button class="account-logout-btn" data-act="logout">退出登录</button>';
  }

  // ── 服务器配置整页（全页，非弹窗）─────────────────────────
  function openServerConfig() {
    serverConfigReturnTo = authScreen ? 'auth' : (accountSettingsOpen ? 'settings' : (accountSwitchOpen ? 'switch' : 'me'));
    serverConfigOpen = true;
    renderServerConfig();
  }
  function closeServerConfig() {
    serverConfigOpen = false;
    const back = serverConfigReturnTo;
    if (back === 'auth') { renderAuth(); return; }
    if (back === 'settings') { accountSettingsOpen = true; renderAccountSettings(); return; }
    if (back === 'switch') { accountSwitchOpen = true; renderAccountSwitch(); return; }
    renderMe();
  }

  function renderServerConfig() {
    const servers = readServers().list;
    const current = currentServerEntry();
    const rows = servers.map((s) => {
      const cur = current && s.id === current.id;
      const st = s.status || '未检测';
      return '<div class="server-item' + (cur ? ' current' : '') + '" data-server-id="' + esc(s.id) + '">' +
        '<div class="server-main"><div class="server-name">' + esc(s.name || serverHostName(s.url)) + '</div>' +
        '<div class="server-url">' + esc(s.url) + '</div>' +
        '<div class="server-status srv-state ' + statusTextClass(st) + '">' + esc(st) + '</div></div>' +
        '<div class="server-actions">' +
        '<button class="btn small" data-act="server-check" data-server-id="' + esc(s.id) + '">检测</button>' +
        '<button class="btn small primary" data-act="server-select" data-server-id="' + esc(s.id) + '">' + (cur ? '当前' : '使用') + '</button>' +
        '<button class="btn small danger" data-act="server-delete" data-server-id="' + esc(s.id) + '">删除</button>' +
        '</div></div>';
    }).join('');
    view.innerHTML = '<div id="serverConfigPage" data-page="server-config">' +
      '<div class="switch-top">' +
      '<button class="btn ghost small switch-back" data-act="server-config-back" aria-label="返回">' + icon('back') + '</button>' +
      '<h1>服务器配置</h1><span class="switch-side"></span></div>' +
      '<div class="settings-group">' +
        '<label class="auth-label">名称<input id="serverNameInput" class="text auth-input" autocomplete="off" placeholder="例如 家里的服务器"></label>' +
        '<label class="auth-label">地址<input id="serverUrlInput" class="text auth-input" autocomplete="off" spellcheck="false" placeholder="https://host:8730 或 https://host/quizbook"></label>' +
        '<button class="btn primary" data-act="server-add">添加服务器</button>' +
      '</div>' +
      '<div class="settings-group server-list">' + rows + '</div>' +
      '</div>';
  }

  function saveServerEntry(entry) {
    const s = readServers();
    const idx = s.list.findIndex((x) => x.id === entry.id);
    if (idx >= 0) s.list[idx] = entry; else s.list.push(entry);
    writeServers(s);
  }

  async function serverAdd() {
    const name = ($('serverNameInput') && $('serverNameInput').value || '').trim();
    const rawUrl = ($('serverUrlInput') && $('serverUrlInput').value || '').trim();
    let url = '';
    try { url = normalizeServer(rawUrl); } catch (e) { toast((e && e.message) || '服务器地址格式不对'); return; }
    if (!url) { toast('先填服务器地址'); return; }
    const s = readServers();
    if (s.list.some((x) => x.url === url)) { toast('这台服务器已经在列表里'); return; }
    const entry = { id: uid(), name: name || serverHostName(url), url: url, status: '未检测' };
    s.list.push(entry);
    if (!s.currentId) s.currentId = entry.id;
    writeServers(s);
    renderServerConfig();
    toast('已添加服务器');
    serverCheck(entry.id);
  }

  async function serverCheck(id) {
    const s = readServers();
    const entry = s.list.find((x) => x.id === id);
    if (!entry) return;
    entry.status = '检测中…';
    writeServers(s);
    renderServerConfig();
    const p = await probeServer(entry.url);
    entry.status = probeStatusText(p);
    saveServerEntry(entry);
    renderServerConfig();
  }

  async function serverSelect(id) {
    const s = readServers();
    const entry = s.list.find((x) => x.id === id);
    if (!entry) return;
    const btn = document.querySelector('[data-act="server-select"][data-server-id="' + CSS.escape(id) + '"]');
    if (btn) { btn.disabled = true; btn.textContent = '切换中…'; }
    try {
      if (QB.hasNative() && window.Native.setServer) Native.setServer(entry.url);
      else if (isDesktopApp() && QB.desktopSetServer) await QB.desktopSetServer(entry.url);
      s.currentId = entry.id;
      writeServers(s);
      toast('已切换到 ' + (entry.name || serverHostName(entry.url)));
      location.reload();
    } catch (e) {
      toast((e && e.message) || '切换服务器失败');
      if (btn) { btn.disabled = false; btn.textContent = '使用'; }
    }
  }

  function serverDelete(id) {
    const s = readServers();
    const idx = s.list.findIndex((x) => x.id === id);
    if (idx < 0) return;
    if (s.list.length <= 1) { toast('至少保留一台服务器，不能删空'); return; }
    const entry = s.list[idx];
    const tip = '删除服务器「' + (entry.name || serverHostName(entry.url)) + '」？该服务器上的本机登录态会一并清除。';
    if (!confirm(tip)) return;
    s.list.splice(idx, 1);
    if (s.legacyUrl && s.legacyUrl === entry.url) s.legacyUrl = '';
    if (s.currentId === id) s.currentId = s.list[0].id;
    writeServers(s);
    renderServerConfig();
    toast('已删除服务器');
  }

  function findSavedAccount(key) {
    const list = savedAccounts();
    return list.find((x) => savedAccountKey(x) === key) || list.find((x) => x.id === key);
  }

  async function applyAccountServer(server) {
    if (QB.hasNative() && window.Native.setServer) {
      if (server && String(Native.server() || '') !== server) Native.setServer(server);
      return;
    }
    if (isDesktopApp() && QB.desktopSetServer) await QB.desktopSetServer(server || '');
  }

  async function switchSavedAccount(key) {
    const target = findSavedAccount(key);
    if (!target) { toast('这个账号已不在本机'); renderAccountSwitch(); return; }
    if (isLoggedIn() && currentUser && currentUser.id === target.id && String(target.server || '') === accountScopeServer()) {
      closeAccountSwitch(); return;
    }
    const prevToken = authToken || '';
    const prevServer = nativeServerNow();
    try {
      await applyAccountServer(target.server || '');
    } catch (e) {
      toast('切换失败：' + ((e && e.message) || '服务器地址保存失败'));
      renderAccountSwitch();
      return;
    }
    QB.setToken(target.token);
    try {
      const r = await QB.api('/auth/me');
      if (!r.user) throw new Error('服务器没有返回账号信息');
      if (r.user.mustChangePassword) {
        authToken = target.token;
        currentUser = r.user;
        accountSwitchOpen = false;
        accountManage = false;
        saveAuth();
        renderForcePassword();
        toast('这个账号还在用初始密码，请先改掉');
        return;
      }
      accountSwitchOpen = false;
      accountManage = false;
      await enterUser(target.token, r.user, true);
      logLine('I', '已切换账号');
      toast('已切换到 ' + r.user.name);
    } catch (e) {
      QB.setToken(prevToken);
      try { await applyAccountServer(prevServer); } catch (err) {}
      if (e && e.status === 401) {
        forgetSavedAccount(target.id, target.server);
        toast('「' + (target.name || '这个账号') + '」登录已过期，请重新登录');
        renderAccountSwitch();
      } else {
        toast('切换失败：' + ((e && e.message) || '请检查网络'));
        renderAccountSwitch();
      }
    }
  }

  function removeSavedAccount(key) {
    const target = findSavedAccount(key);
    if (!target) return;
    const cur = isLoggedIn() && currentUser && currentUser.id === target.id && String(target.server || '') === accountScopeServer();
    const tip = cur
      ? '移除当前账号「' + target.name + '」？移除后会回到本机模式，下次需要重新登录。'
      : '移除「' + target.name + '」？移除后要重新输入密码登录。';
    if (!confirm(tip)) return;
    forgetSavedAccount(target.id, target.server);
    if (cur) {
      clearAuth();
      enterLocal();
      toast('已移除 ' + target.name + '，回到本机模式');
      return;
    }
    renderAccountSwitch();
    toast('已移除 ' + target.name);
  }

  function importLegacyData() {
    const src = legacyDb();
    let records = 0, files = 0, cats = 0;
    (src.categories || []).forEach((c) => {
      if (c && db.categories.indexOf(c) < 0) { db.categories.push(c); cats++; }
    });
    (src.records || []).forEach((r) => {
      if (!r || !r.id) return;
      if (!(db.records || []).some((x) => x.id === r.id)) { db.records.push(Object.assign({}, r)); records++; }
    });
    [src.filesCache || [], src.trashCache || []].forEach((list) => {
      list.forEach((f) => {
        if (!f || !f.id) return;
        const inActive = (db.filesCache || []).some((x) => x.id === f.id);
        const inTrash = (db.trashCache || []).some((x) => x.id === f.id);
        if (inActive || inTrash) return;
        if (f.trashedAt) db.trashCache.push(Object.assign({}, f));
        else db.filesCache.push(Object.assign({}, f));
        files++;
      });
    });
    ['fileEdits', 'fileMarks'].forEach((key) => {
      const s = src[key] || {};
      if (!db[key]) db[key] = {};
      Object.keys(s).forEach((k) => { if (!db[key][k]) db[key][k] = s[k]; });
    });
    save();
    hydrateLocalFiles();
    return { records: records, files: files, cats: cats };
  }

  function syncLatestLine() {
    const latest = syncInfo && syncInfo.latest;
    if (!latest) return '还没有设备记录过';
    return deviceLabel(latest.deviceId, latest.deviceName) + ' · ' + syncWhen(latest.at);
  }

  function openSyncPanel() {
    if (!isLoggedIn()) { startAuth(); return; }
    const b = syncBadge();
    const latest = syncInfo && syncInfo.latest;
    const devices = (syncInfo && syncInfo.devices) || [];
    const own = getDevice().id;
    let html = '<h3>同步状态</h3>' +
      '<div class="sub">服务器只记录最新指纹、时间和设备名，不保存记录或资料内容。</div>' +
      '<div class="sync-hero"><div class="sync-hero-top"><span class="sync-badge ' + b.cls + '">' + esc(b.label) + '</span>' +
      '<span class="hint">' + esc(syncLatestLine()) + '</span></div>' +
      '<div class="sync-hero-text">' + esc(syncDetailText()) + '</div>' +
      (latest ? '<div class="hint">第 ' + Number(latest.seq || 0) + ' 版 · 指纹 ' + esc(String(latest.hash || '').slice(0, 12)) + '…</div>' : '') +
      '</div>';
    if (devices.length) {
      html += '<div class="dev-list">' + devices.map((d) => {
        const isMe = d.id === own;
        return '<div class="dev-row' + (isMe ? ' me' : '') + '">' +
          '<div class="dev-main"><b>' + esc(d.name) + '</b><span class="dev-id">' + esc(shortId(d.id)) + '</span>' +
          '<div class="dev-sub">上次活跃 ' + esc(syncWhen(d.lastSeen) || '未知') + (isMe ? ' · 这台设备' : '') + '</div></div>' +
          '<span class="dev-tag">' + (Number(d.baseSeq) ? 'v' + Number(d.baseSeq) : '未同步') + '</span></div>';
      }).join('') + '</div>';
    } else {
      html += '<div class="hint">还没有别的设备登录过这个账号。</div>';
    }
    html += '<div class="actions"><button class="btn" data-act="close-modal">关闭</button>' +
      '<button class="btn" data-act="sync-check">立即检查</button>' +
      (b.status !== 'synced' ? '<button class="btn danger" data-act="sync-mark-latest">以本机为准</button>' : '') +
      '</div><div class="hint">“以本机为准”只会修改服务器上的指针；记录和资料仍各自留在本机，不会自动传到另一台设备。</div>';
    openModal(html);
  }

  function confirmMarkLatest() {
    openModal('<h3>以本机为准</h3>' +
      '<div class="confirm-text">会把服务器上的同步指针改成这台设备当前的数据指纹。另一台设备下次打开会看到“服务器较新”，来源是这台设备。</div>' +
      '<div class="hint">只改指针，不搬运内容；另一台设备上的记录不会被覆盖或删除。</div>' +
      '<div class="actions"><button class="btn" data-act="close-modal">取消</button>' +
      '<button class="btn danger" data-act="sync-mark-confirm">仍然以本机为准</button></div>');
  }

  function openDeviceRename() {
    const d = getDevice();
    openModal('<h3>本机名称</h3>' +
      '<div class="sub">同账号的其他设备会看到这个名字，用来分清是哪台设备。</div>' +
      '<input id="deviceNameInput" class="text" maxlength="24" value="' + esc(d.name) + '" placeholder="例如 客厅平板">' +
      '<div class="hint">设备 ID：' + esc(d.id) + '</div>' +
      '<div class="actions"><button class="btn" data-act="close-modal">取消</button>' +
      '<button class="btn primary" data-act="sync-rename-save">保存</button></div>');
  }

  // ── 管理（只有管理员看得到） ─────────────────────────────
  // ── 自己的账号与密码（所有登录用户都能改） ─────────────────
  function openChangeName() {
    if (!isLoggedIn()) return;
    openModal('<h3>修改账号</h3><div class="sub">现在叫「' + esc(currentUser.name) + '」；改完用新账号登录</div>' +
      '<div class="field"><label>新账号</label><input id="changeNameInput" class="text" autocomplete="off" spellcheck="false" placeholder="3–20 位，字母开头" maxlength="20" value="' + esc(currentUser.name || '') + '"></div>' +
      '<div class="field"><label>当前密码</label><input id="changeNamePassword" class="text" type="password" autocomplete="current-password" placeholder="输入当前密码确认"></div>' +
      '<div class="actions"><button class="btn" data-act="close-modal">取消</button>' +
      '<button class="btn primary" data-act="change-name-submit">保存</button></div>');
    setTimeout(() => { const el = $('changeNameInput'); if (el) el.focus(); }, 50);
  }

  async function submitChangeName() {
    const name = ($('changeNameInput') && $('changeNameInput').value || '').trim();
    const password = ($('changeNamePassword') && $('changeNamePassword').value || '');
    if (!name) { toast('先填新账号'); return; }
    if (!/^[A-Za-z][A-Za-z0-9_-]{2,19}$/.test(name)) { toast('账号 3–20 位，字母开头，只能用字母、数字、下划线、连字符'); return; }
    if (!password) { toast('输入当前密码确认'); return; }
    const btn = document.querySelector('[data-act="change-name-submit"]');
    if (btn) btn.disabled = true;
    try {
      const r = await QB.api('/auth/change-name', { method: 'POST', body: { name: name, password: password } });
      if (r.user) currentUser = r.user;
      saveAuth();
      lanPushAccountMeta();
      renderSideUser(currentUser);
      closeModal();
      logLine('I', '账号名已修改');
      toast('账号已改为 ' + currentUser.name);
      render();
    } catch (e) {
      if (btn) btn.disabled = false;
      toast((e && e.message) || '修改失败');
    }
  }

  function openChangePassword() {
    if (!isLoggedIn()) return;
    openModal('<h3>修改密码</h3><div class="sub">当前账号：' + esc(currentUser.name) + '</div>' +
      '<div class="field"><label>当前密码</label><input id="changePwOld" class="text" type="password" autocomplete="current-password" placeholder="输入当前密码"></div>' +
      '<div class="field"><label>新密码</label><input id="changePwNew" class="text" type="password" autocomplete="new-password" placeholder="至少 8 位，要含字母和数字"></div>' +
      '<div class="field"><label>确认新密码</label><input id="changePwNew2" class="text" type="password" autocomplete="new-password" placeholder="再输一次"></div>' +
      '<div class="actions"><button class="btn" data-act="close-modal">取消</button>' +
      '<button class="btn primary" data-act="change-pw-submit">保存</button></div>');
    setTimeout(() => { const el = $('changePwOld'); if (el) el.focus(); }, 50);
  }

  async function submitChangePassword() {
    const oldPw = ($('changePwOld') && $('changePwOld').value) || '';
    const newPw = ($('changePwNew') && $('changePwNew').value) || '';
    const newPw2 = ($('changePwNew2') && $('changePwNew2').value) || '';
    if (!oldPw) { toast('先填当前密码'); return; }
    const bad = passwordProblem(newPw);
    if (bad) { toast(bad); return; }
    if (newPw !== newPw2) { toast('两次输入的新密码不一致'); return; }
    if (newPw === oldPw) { toast('新密码不能和当前密码一样'); return; }
    const btn = document.querySelector('[data-act="change-pw-submit"]');
    if (btn) btn.disabled = true;
    toast('正在修改…');
    try {
      const r = await QB.api('/auth/change-password', { method: 'POST', body: { oldPassword: oldPw, newPassword: newPw } });
      if (r.user) currentUser = r.user;
      saveAuth();
      closeModal();
      logLine('I', '登录密码已修改');
      toast('密码已修改，下次登录用新密码');
      if (tab === 'me') render();
    } catch (e) {
      if (btn) btn.disabled = false;
      toast((e && e.message) || '修改失败');
    }
  }

  function isAdminUser() {
    return !!(isLoggedIn() && currentUser && currentUser.role === 'admin');
  }

  function roleLabel(role) {
    return role === 'admin' ? '管理员' : '成员';
  }

  function adminEntryHtml() {
    if (!isAdminUser()) return '';
    const n = adminInfo && adminInfo.users ? adminInfo.users.length : 0;
    return meSection('管理') + '<div class="settings-group">' +
      meRow('settings', '管理', '账号角色、群组邀请码；只有管理员看得到', 'open-admin', n ? n + ' 个账号' : '进入') +
      '</div>';
  }

  function adminUsersHtml() {
    const list = (adminInfo && adminInfo.users) || [];
    if (!list.length) return '<div class="hint">还没有别的账号。</div>';
    return '<div class="admin-list">' + list.map((u) => {
      const admin = u.role === 'admin';
      const bits = [u.id, '资料 ' + (Number(u.banks) || 0) + ' 份'];
      if (u.seq) bits.push('同步 v' + Number(u.seq));
      if (u.mustChangePassword) bits.push('待改初始密码');
      if (u.createdAt) bits.push('加入 ' + String(u.createdAt).slice(0, 10));
      return '<div class="admin-row' + (u.isSelf ? ' me' : '') + '">' +
        '<div class="admin-top">' +
        '<div class="admin-main"><b>' + esc(u.name) + (u.isSelf ? '<span class="admin-self">我</span>' : '') + '</b></div>' +
        '<span class="role-badge' + (admin ? ' admin' : '') + '">' + roleLabel(u.role) + '</span>' +
        '<button class="btn small' + (admin ? '' : ' primary') + '" data-act="admin-set-role" data-id="' + esc(u.id) + '"' +
        ' data-role="' + (admin ? 'member' : 'admin') + '"' + (u.isSelf ? ' disabled title="不能改自己的角色"' : '') + '>' +
        (admin ? '取消管理员' : '设为管理员') + '</button></div>' +
        '<div class="admin-sub">' + esc(bits.join(' · ')) + '</div></div>';
    }).join('') + '</div>';
  }

  function renderAdminPanel() {
    let html = '<div class="switch-top admin-bar">' +
      '<button class="btn ghost small switch-back" data-act="admin-back" aria-label="返回我的">' + icon('back') + '</button>' +
      '<h1>管理</h1><span class="switch-side"></span></div>';
    if (!adminInfo) {
      html += '<div class="hint">正在读取账号…</div>';
      view.innerHTML = html;
      return;
    }
    const inv = adminInfo.invite || { code: '', required: true };
    const list = adminInfo.users || [];
    const admins = adminInfo.admins || 0;
    html += '<div class="sub admin-lead">账号角色、群组邀请码 · 这里的改动立即生效，不用重启服务。</div>' +
      '<div class="admin-block"><div class="admin-block-title">群组邀请码</div>' +
      '<div class="invite-code"><code>' + esc(inv.code || '—') + '</code>' +
      '<button class="btn small" data-act="admin-invite-new">换一个</button>' +
      '<button class="btn small" data-act="admin-invite-copy">复制</button></div>' +
      '<div class="setting-row"><div class="setting-main"><div class="setting-title">注册要填邀请码</div>' +
      '<div class="setting-value">' + (inv.required ? '关掉后拿到地址的人都能注册' : '现在不用邀请码也能注册') + '</div></div>' +
      '<div class="seg theme-seg">' +
      '<button data-act="admin-invite-required" data-on="1" class="' + (inv.required ? 'on' : '') + '">要填</button>' +
      '<button data-act="admin-invite-required" data-on="0" class="' + (inv.required ? '' : 'on') + '">不用填</button>' +
      '</div></div></div>' +
      '<div class="admin-block"><div class="admin-block-title">账号<span>' + list.length + ' 个 · 管理员 ' + admins + ' 个</span></div>' +
      adminUsersHtml() + '</div>' +
      '<div class="admin-block"><div class="admin-block-title">用户反馈<span>' +
      ((adminFeedback && adminFeedback.total) || 0) + ' 条 · 待受理 ' + ((adminFeedback && adminFeedback.unread) || 0) +
      ' · 处理中 ' + ((adminFeedback && adminFeedback.processing) || 0) +
      ' · 已完成 ' + ((adminFeedback && adminFeedback.done) || 0) + '</span></div>' +
      '<div class="fb-search">' +
      '<input id="adminFbSearch" class="text" type="search" placeholder="搜索历史工单：问题、原因、修改内容" value="' + esc(adminFeedbackFilter.q) + '">' +
      '<select id="adminFbStatus" class="text">' +
      '<option value="">全部状态</option>' +
      '<option value="new"' + (adminFeedbackFilter.status === 'new' ? ' selected' : '') + '>待受理</option>' +
      '<option value="processing"' + (adminFeedbackFilter.status === 'processing' ? ' selected' : '') + '>处理中</option>' +
      '<option value="done"' + (adminFeedbackFilter.status === 'done' ? ' selected' : '') + '>已完成</option>' +
      '</select>' +
      '<button class="btn small" data-act="admin-feedback-search">搜索</button>' +
      '<button class="btn small" data-act="admin-feedback-search-reset">重置</button>' +
      '</div>' +
      adminFeedbackHtml() + '</div>' +
      '<div class="hint admin-lead">设成管理员后，对方刷新页面就能看到「我的 → 管理」。自己不能改自己的角色，免得把最后一个管理员关在门外；真进不去时用 tools/admin.mjs。</div>' +
      '<div class="actions"><button class="btn" data-act="admin-refresh">刷新</button></div>';
    view.innerHTML = html;
  }

  async function openAdminPanel() {
    if (!isAdminUser()) { toast('只有管理员能打开管理面板'); return; }
    adminOpen = true;
    adminInfo = null;
    markTab('me');
    renderAdminPanel();
    await refreshAdminPanel();
  }

  async function refreshAdminPanel() {
    try {
      const st = await QB.api('/admin/state');
      let fb = { items: [], total: 0, unread: 0, processing: 0, done: 0 };
      const qs = [];
      if (adminFeedbackFilter.q) qs.push('q=' + encodeURIComponent(adminFeedbackFilter.q));
      if (adminFeedbackFilter.status) qs.push('status=' + encodeURIComponent(adminFeedbackFilter.status));
      const fbPath = '/admin/feedback' + (qs.length ? '?' + qs.join('&') : '');
      try { fb = await QB.api(fbPath); } catch (err) { if (err && err.status === 403) throw err; }
      adminInfo = st;
      adminFeedback = fb;
      if (adminOpen) renderAdminPanel();
      else if (tab === 'me') renderMe();
    } catch (e) {
      // 权限被收回了（比如别的管理员改了角色）：本地也降级，回到「我的」，入口跟着消失
      if (e && e.status === 403 && currentUser) {
        currentUser.role = 'member';
        adminInfo = null;
        adminOpen = false;
        saveAuth();
        toast('你已不是管理员了');
        closeModal();
        showTab('me');
        return;
      }
      toast('打不开管理面板：' + (e.message || '请检查登录状态'));
      adminOpen = false;
      closeModal();
      showTab('me');
    }
  }

  async function adminSetRole(btn) {
    const id = btn.getAttribute('data-id') || '';
    const role = btn.getAttribute('data-role') || '';
    const target = ((adminInfo && adminInfo.users) || []).find((u) => u.id === id);
    const name = (target && target.name) || id;
    btn.disabled = true;
    try {
      const r = await QB.api('/admin/role', { method: 'POST', body: { userId: id, role: role } });
      toast(r && r.changed ? name + ' 现在是' + roleLabel(role) : name + ' 已经是' + roleLabel(role));
      await refreshAdminPanel();
    } catch (e) {
      btn.disabled = false;
      toast(e.message || '改不了角色');
    }
  }

  async function adminSetInviteRequired(on) {
    try {
      const r = await QB.api('/admin/invite', { method: 'POST', body: { required: !!on } });
      toast(r && r.invite && r.invite.required ? '注册要填邀请码了' : '注册不再需要邀请码');
      await refreshAdminPanel();
    } catch (e) { toast(e.message || '改不了邀请码设置'); }
  }

  async function adminNewInviteCode() {
    try {
      const r = await QB.api('/admin/invite', { method: 'POST', body: { regenerate: true } });
      toast('新邀请码：' + ((r && r.invite && r.invite.code) || ''));
      await refreshAdminPanel();
    } catch (e) { toast(e.message || '换不了邀请码'); }
  }

  async function adminCopyInvite() {
    const code = (adminInfo && adminInfo.invite && adminInfo.invite.code) || '';
    if (!code) return;
    try {
      if (navigator.clipboard && navigator.clipboard.writeText) {
        await navigator.clipboard.writeText(code);
        toast('已复制邀请码');
        return;
      }
    } catch (e) {}
    toast('邀请码：' + code);
  }

  function feedbackCategoryLabel(c) {
    return c === 'feature' ? '功能异常' : (c === 'other' ? '其他' : '界面显示');
  }

  function feedbackStatusLabel(s) {
    return s === 'done' ? '已完成' : (s === 'processing' ? '处理中' : '待受理');
  }

  function feedbackStatusClass(s) {
    return s === 'done' ? 'done' : (s === 'processing' ? 'processing' : 'new');
  }

  function fbUpdatesHtml(updates, emptyText) {
    const list = Array.isArray(updates) ? updates : [];
    if (!list.length) return '<div class="hint">' + esc(emptyText || '还没有修改项') + '</div>';
    return '<div class="fb-updates">' + list.map((u) => {
      const who = u.authorName || '管理员';
      const at = u.createdAt ? new Date(u.createdAt).toLocaleString() : '';
      return '<div class="fb-update"><div class="fb-update-meta">' + esc([who, at].filter(Boolean).join(' · ')) + '</div>' +
        '<div class="fb-update-text">' + esc(u.text || '') + '</div></div>';
    }).join('') + '</div>';
  }

  function adminFeedbackHtml() {
    const items = (adminFeedback && adminFeedback.items) || [];
    const filtered = !!(adminFeedbackFilter.q || adminFeedbackFilter.status);
    if (!items.length) {
      return '<div class="hint" style="padding:12px">' +
        (filtered ? '没有符合条件的反馈' : '还没有用户反馈。') + '</div>';
    }
    return '<div class="admin-list">' + items.map((f) => {
      const msg = String(f.message || '').replace(/\s+/g, ' ');
      const preview = msg.length > 80 ? msg.slice(0, 80) + '…' : msg;
      const bits = [];
      if (f.page) bits.push('页面 ' + f.page);
      if (f.appVersion) bits.push('v' + f.appVersion);
      if (f.createdAt) bits.push(fmtRecordTime(f.createdAt));
      if (f.updateCount) bits.push('修改项 ' + f.updateCount);
      let summaryPreview = '';
      if (f.status === 'done') {
        const summary = String(f.fixSummary || f.rootCause || '').replace(/\s+/g, ' ');
        if (summary) {
          summaryPreview = summary.length > 40 ? summary.slice(0, 40) + '…' : summary;
          bits.push('总结：' + summaryPreview);
        }
      }
      return '<div class="admin-row' + (f.status === 'new' ? ' me' : '') + '">' +
        '<div class="admin-top"><div class="admin-main"><b>' + esc(f.userName || f.userId || '未知用户') +
        '<span class="fb-cat">' + esc(feedbackCategoryLabel(f.category)) + '</span></b>' +
        '<div class="admin-sub">' + esc(bits.join(' · ')) + '</div>' +
        '<div class="fb-preview">' + esc(preview) + '</div>' +
        (summaryPreview ? '<div class="fb-summary-mark">处理总结：' + esc(summaryPreview) + '</div>' : '') +
        '</div>' +
        '<span class="role-badge fb-status ' + feedbackStatusClass(f.status) + '">' + esc(feedbackStatusLabel(f.status)) + '</span>' +
        '<button class="btn small" data-act="admin-feedback-open" data-id="' + esc(f.id) + '">查看</button></div></div>';
    }).join('') + '</div>';
  }

  function resolutionCardHtml(f) {
    const rows = [];
    if (f.rootCause) rows.push(['原因分析', f.rootCause]);
    if (f.fixSummary) rows.push(['修改内容', f.fixSummary]);
    if (f.verification) rows.push(['验证情况', f.verification]);
    if (f.fixedVersion) rows.push(['修复版本', f.fixedVersion]);
    const meta = [];
    if (f.resolvedAt) meta.push('完成时间：' + new Date(f.resolvedAt).toLocaleString());
    if (f.resolvedBy) meta.push('完成人：' + f.resolvedBy);
    const body = rows.map(([label, text]) =>
      '<div class="fb-resolution-row"><div class="fb-resolution-label">' + esc(label) + '</div>' +
      '<div class="fb-resolution-text">' + esc(text) + '</div></div>').join('');
    return '<div class="fb-resolution"><div class="fb-resolution-title">处理总结</div>' + body +
      (meta.length ? '<div class="fb-resolution-meta">' + esc(meta.join(' · ')) + '</div>' : '') +
      '<div class="fb-status-actions"><button class="btn small" data-act="admin-feedback-resolve-toggle" data-id="' + esc(f.id) + '">编辑处理总结</button></div>' +
      '</div>';
  }

  function resolutionFormHtml(f) {
    return '<div class="fb-resolve-form hidden" id="fbResolveForm">' +
      '<div class="field"><label>原因分析 <span class="fb-required">*</span></label>' +
      '<textarea id="fbRootCause" class="text" rows="3" maxlength="1000" placeholder="问题出在哪、为什么会出现">' + esc(f.rootCause || '') + '</textarea></div>' +
      '<div class="field"><label>修改内容 <span class="fb-required">*</span></label>' +
      '<textarea id="fbFixSummary" class="text" rows="3" maxlength="1000" placeholder="具体改了什么、怎么修的">' + esc(f.fixSummary || '') + '</textarea></div>' +
      '<div class="field"><label>验证情况（选填）</label>' +
      '<textarea id="fbVerification" class="text" rows="2" maxlength="1000" placeholder="怎么验证的、结果如何">' + esc(f.verification || '') + '</textarea></div>' +
      '<div class="field"><label>修复版本（选填）</label>' +
      '<input id="fbFixedVersion" class="text" maxlength="20" placeholder="0.5.7" value="' + esc(f.fixedVersion || '') + '"></div>' +
      '<div class="fb-status-actions">' +
      '<button class="btn primary small" data-act="admin-feedback-resolve" data-id="' + esc(f.id) + '">保存并完成</button>' +
      '</div></div>';
  }

  async function openAdminFeedback(id) {
    if (!isAdminUser()) return;
    try {
      const r = await QB.api('/admin/feedback/' + encodeURIComponent(id));
      const f = r.feedback || {};
      const bits = [f.createdAt ? new Date(f.createdAt).toLocaleString() : '', f.userName || f.userId || '', feedbackCategoryLabel(f.category)];
      if (f.page) bits.push('页面：' + f.page);
      if (f.appVersion) bits.push('v' + f.appVersion);
      if (f.platform) bits.push(f.platform);
      let diag = '';
      try { diag = JSON.stringify(f.diagnostics || {}, null, 2); } catch (e) {}
      const done = f.status === 'done';
      let statusActions = '';
      if (f.status === 'new') {
        statusActions = '<button class="btn small" data-act="admin-feedback-status" data-id="' + esc(f.id) + '" data-status="processing">开始处理</button>';
      } else if (f.status === 'processing') {
        statusActions = '<button class="btn primary small" data-act="admin-feedback-resolve-toggle" data-id="' + esc(f.id) + '">填写处理总结并完成</button>';
      }
      openModal(
        '<div class="fb-detail-head"><h3>反馈详情</h3>' +
        '<span class="role-badge fb-status ' + feedbackStatusClass(f.status) + '">' + esc(feedbackStatusLabel(f.status)) + '</span></div>' +
        '<div class="sub">' + esc(bits.filter(Boolean).join(' · ')) + '</div>' +
        '<div class="fb-message">' + esc(f.message || '') + '</div>' +
        (statusActions ? '<div class="fb-status-actions">' + statusActions + '</div>' : '') +
        (done ? resolutionCardHtml(f) : '') +
        resolutionFormHtml(f) +
        '<div class="fb-label">修改项</div>' + fbUpdatesHtml(f.updates, '还没有修改项') +
        (!done ? '<div class="fb-label">记录修改项</div>' +
          '<textarea id="fbUpdateText" class="text" rows="3" maxlength="1000" placeholder="具体改了什么"></textarea>' : '') +
        (diag && diag !== '{}' ? '<div class="fb-label">环境信息</div><pre class="log-view fb-log">' + esc(diag) + '</pre>' : '') +
        '<div class="fb-label">最近运行日志</div><pre class="log-view fb-log">' + esc(f.logs || '没有附带日志') + '</pre>' +
        '<div class="actions">' +
        '<button class="btn" data-act="close-modal">关闭</button>' +
        (!done ? '<button class="btn primary" data-act="admin-feedback-update" data-id="' + esc(f.id) + '">保存修改项</button>' : '') +
        '</div>');
    } catch (e) {
      toast((e && e.message) || '打不开这条反馈');
    }
  }

  async function setAdminFeedbackStatus(id, status) {
    try {
      await QB.api('/admin/feedback/' + encodeURIComponent(id) + '/status', { method: 'POST', body: { status: status } });
      toast(status === 'done' ? '已完成' : (status === 'processing' ? '已开始处理' : '已恢复待受理'));
      await refreshAdminPanel();
      await openAdminFeedback(id);
    } catch (e) { toast((e && e.message) || '改不了状态'); }
  }

  async function addAdminFeedbackUpdate(id) {
    const el = $('fbUpdateText');
    const text = (el && el.value || '').trim();
    if (!text) { toast('先写一下修改项'); return; }
    const btn = document.querySelector('[data-act="admin-feedback-update"]');
    if (btn) { btn.disabled = true; btn.textContent = '正在保存…'; }
    try {
      await QB.api('/admin/feedback/' + encodeURIComponent(id) + '/updates', { method: 'POST', body: { text: text } });
      toast('已记录修改项');
      await refreshAdminPanel();
      await openAdminFeedback(id);
    } catch (e) {
      if (btn) { btn.disabled = false; btn.textContent = '保存修改项'; }
      toast((e && e.message) || '保存失败');
    }
  }

  function applyAdminFeedbackFilter() {
    const q = ($('adminFbSearch') && $('adminFbSearch').value || '').trim();
    const status = ($('adminFbStatus') && $('adminFbStatus').value) || '';
    adminFeedbackFilter = { q, status };
  }

  async function searchAdminFeedback() {
    applyAdminFeedbackFilter();
    await refreshAdminPanel();
  }

  async function resetAdminFeedbackFilter() {
    adminFeedbackFilter = { q: '', status: '' };
    await refreshAdminPanel();
  }

  function toggleResolveForm() {
    const form = $('fbResolveForm');
    if (form) form.classList.toggle('hidden');
  }

  async function resolveAdminFeedback(id) {
    const rootCause = ($('fbRootCause') && $('fbRootCause').value || '').trim();
    const fixSummary = ($('fbFixSummary') && $('fbFixSummary').value || '').trim();
    const verification = ($('fbVerification') && $('fbVerification').value || '').trim();
    const fixedVersion = ($('fbFixedVersion') && $('fbFixedVersion').value || '').trim();
    if (!rootCause || !fixSummary) { toast('原因分析和修改内容不能为空'); return; }
    const btn = document.querySelector('[data-act="admin-feedback-resolve"]');
    if (btn) { btn.disabled = true; btn.textContent = '正在保存…'; }
    try {
      await QB.api('/admin/feedback/' + encodeURIComponent(id) + '/status', {
        method: 'POST',
        body: { status: 'done', rootCause, fixSummary, verification, fixedVersion },
      });
      toast('已完成');
      await refreshAdminPanel();
      await openAdminFeedback(id);
    } catch (e) {
      if (btn) { btn.disabled = false; btn.textContent = '保存并完成'; }
      toast((e && e.message) || '保存失败');
    }
  }

  // ── 普通用户反馈：自动带上最近日志发送给管理员 ─────────────
  function feedbackDiagnostics() {
    let vp = null;
    try { vp = { w: window.innerWidth, h: window.innerHeight }; } catch (e) {}
    return {
      page: adminOpen ? 'admin' : (ticketsOpen ? 'feedback' : tab),
      viewport: vp,
      dpr: window.devicePixelRatio || 1,
      theme: currentTheme(),
      userAgent: navigator.userAgent || '',
      platform: navigator.platform || '',
      language: navigator.language || '',
      appVersion: appVersion(),
      path: location.pathname || '',
      online: navigator.onLine !== false,
    };
  }

  function feedbackLogStamp(ts) {
    const d = new Date(ts);
    return d.getFullYear() + '-' + pad(d.getMonth() + 1) + '-' + pad(d.getDate()) + ' ' +
      pad(d.getHours()) + ':' + pad(d.getMinutes()) + ':' + pad(d.getSeconds());
  }

  function feedbackLogsText() {
    const lines = clientLogs.map((x) => feedbackLogStamp(x.t) + ' [' + x.l + '] ' + x.m);
    let deviceText = '';
    if (logsNative()) {
      try {
        const raw = window.Native.logRecent
          ? Native.logRecent(LOG_FEEDBACK_DAYS, 5000)
          : Native.logRead(2000);
        const data = JSON.parse(raw || '{}');
        deviceText = String(data.text || '').trim();
      } catch (e) {
        logLine('W', '读取设备日志失败：' + ((e && e.message) || '未知错误'));
      }
    }
    const parts = [];
    if (logsNative()) {
      parts.push('生成时间：' + feedbackLogStamp(Date.now()) +
        '；设备最多保留 30 天，本包附带最近 ' + LOG_FEEDBACK_DAYS + ' 天日志');
      if (deviceText) parts.push('--- 设备日志（最近 ' + LOG_FEEDBACK_DAYS + ' 天）---\n' + deviceText);
      else if (lines.length) parts.push('--- 本次会话日志 ---\n' + lines.join('\n'));
    } else {
      parts.push('生成时间：' + feedbackLogStamp(Date.now()) + '；网页版仅附本次会话日志');
      if (lines.length) parts.push('--- 本次会话日志 ---\n' + lines.join('\n'));
    }
    return parts.join('\n').slice(-LOG_FEEDBACK_MAX);
  }

  function openFeedback() {
    if (!isLoggedIn()) { toast('登录后才能查看反馈'); return; }
    ticketsOpen = true;
    tab = 'me';
    myTickets = null;
    ticketsError = '';
    markTab('me');
    logLine('I', '打开问题反馈');
renderTickets();
    loadMyTickets();
  }

  async function loadMyTickets() {
    try {
      myTickets = await QB.api('/feedback') || { items: [], total: 0 };
      ticketsError = '';
    } catch (e) {
      myTickets = { items: [], total: 0 };
      ticketsError = (e && e.message) || '读取失败';
    }
    if (ticketsOpen) renderTickets();
  }

  function closeTicketsPage() {
    ticketsOpen = false;
    myTickets = null;
    ticketsError = '';
    markTab('me');
    renderMe();
  }

  function renderTickets() {
    let html = '<div class="switch-top">' +
      '<button class="btn ghost small switch-back" data-act="tickets-back" aria-label="返回">' + icon('back') + '</button>' +
      '<h1>问题反馈</h1>' +
      '<button class="btn ghost small" data-act="tickets-new">新建</button></div>';
    if (ticketsError) {
      html += '<div class="ticket-empty"><div class="hint">' + esc(ticketsError) + '</div>' +
        '<button class="btn small" data-act="tickets-refresh">重试</button></div>';
    } else if (!myTickets) {
      html += '<div class="hint ticket-loading">正在读取…</div>';
    } else if (!(myTickets.items || []).length) {
      html += '<div class="ticket-empty"><div class="hint">还没有提交过反馈</div>' +
        '<button class="btn primary" data-act="tickets-new">新建反馈</button></div>';
    } else {
      html += '<div class="ticket-list">' + myTickets.items.map((f) => {
        const msg = String(f.message || '').replace(/\s+/g, ' ');
        const preview = msg.length > 60 ? msg.slice(0, 60) + '…' : msg;
        const bits = [feedbackCategoryLabel(f.category)];
        if (f.createdAt) bits.push(fmtRecordTime(f.createdAt));
        if (f.updateCount) bits.push('修改项 ' + f.updateCount);
        return '<div class="ticket-row" data-act="tickets-open" data-id="' + esc(f.id) + '">' +
          '<div class="ticket-row-top"><b>' + esc(preview) + '</b>' +
          '<span class="role-badge fb-status ' + feedbackStatusClass(f.status) + '">' + esc(feedbackStatusLabel(f.status)) + '</span></div>' +
          '<div class="admin-sub">' + esc(bits.join(' · ')) + '</div></div>';
      }).join('') + '</div>';
    }
    view.innerHTML = html;
  }

  function memberResolutionHtml(f) {
    const rows = [];
    if (f.rootCause) rows.push(['原因分析', f.rootCause]);
    if (f.fixSummary) rows.push(['修改内容', f.fixSummary]);
    if (f.verification) rows.push(['验证情况', f.verification]);
    if (f.fixedVersion) rows.push(['修复版本', f.fixedVersion]);
    const meta = [];
    if (f.resolvedAt) meta.push('完成时间：' + new Date(f.resolvedAt).toLocaleString());
    const body = rows.map(([label, text]) =>
      '<div class="fb-resolution-row"><div class="fb-resolution-label">' + esc(label) + '</div>' +
      '<div class="fb-resolution-text">' + esc(text) + '</div></div>').join('');
    return '<div class="fb-resolution"><div class="fb-resolution-title">处理结果</div>' + body +
      (meta.length ? '<div class="fb-resolution-meta">' + esc(meta.join(' · ')) + '</div>' : '') +
      '</div>';
  }

  async function openMyFeedback(id) {
    try {
      const r = await QB.api('/feedback/' + encodeURIComponent(id));
      const f = r.feedback || {};
      const bits = [feedbackCategoryLabel(f.category), f.createdAt ? new Date(f.createdAt).toLocaleString() : ''];
      openModal('<div class="fb-detail-head"><h3>反馈详情</h3>' +
        '<span class="role-badge fb-status ' + feedbackStatusClass(f.status) + '">' + esc(feedbackStatusLabel(f.status)) + '</span></div>' +
        '<div class="sub">' + esc(bits.filter(Boolean).join(' · ')) + '</div>' +
        '<div class="fb-message">' + esc(f.message || '') + '</div>' +
        (f.status === 'done' ? memberResolutionHtml(f) : '') +
        '<div class="fb-label">修改项</div>' + fbUpdatesHtml(f.updates, '还没有修改项') +
        '<div class="actions"><button class="btn" data-act="close-modal">关闭</button></div>');
    } catch (e) { toast((e && e.message) || '打不开这条反馈'); }
  }

  function openFeedbackForm() {
    if (!isLoggedIn()) { toast('登录后才能发送反馈'); return; }
    openModal('<h3>新建反馈</h3>' +
      '<div class="sub">会自动附带当前页面和最近 7 天运行日志（最多 512 KB），不含资料正文和密码。</div>' +
      '<div class="field"><label>问题类型</label><select id="fbCategory" class="text">' +
      '<option value="ui">界面显示</option><option value="feature">功能异常</option><option value="other">其他</option></select></div>' +
      '<div class="field"><label>情况描述</label><textarea id="fbMessage" class="text" rows="5" maxlength="2000" placeholder="看到什么不对的地方？在哪个页面？怎么操作出现的？"></textarea></div>' +
      '<div class="actions"><button class="btn" data-act="close-modal">取消</button>' +
      '<button class="btn primary" data-act="feedback-submit">提交</button></div>');
    setTimeout(() => { const el = $('fbMessage'); if (el) el.focus(); }, 60);
  }

  async function submitFeedback() {
    const message = ($('fbMessage') && $('fbMessage').value || '').trim();
    const category = ($('fbCategory') && $('fbCategory').value) || 'ui';
    if (message.length < 2) { toast('先写一下遇到了什么问题'); return; }
    if (message.length > 2000) { toast('描述最多 2000 字'); return; }
    const btn = document.querySelector('[data-act="feedback-submit"]');
    if (btn) { btn.disabled = true; btn.textContent = '正在提交…'; }
    try {
      const r = await QB.api('/feedback', {
        method: 'POST',
        body: {
          message: message,
          category: category,
          page: adminOpen ? 'admin' : (ticketsOpen ? 'feedback' : tab),
          appVersion: appVersion(),
          platform: (navigator.platform || '') + ' / ' + (navigator.userAgent || '').slice(0, 100),
          diagnostics: feedbackDiagnostics(),
          logs: feedbackLogsText(),
        },
      });
      logLine('I', '反馈已提交 ' + ((r && r.id) || ''));
      closeModal();
      toast('已提交');
      if (ticketsOpen) await loadMyTickets();
    } catch (e) {
if (btn) { btn.disabled = false; btn.textContent = '提交'; }
      logLine('W', '反馈发送失败：' + ((e && e.message) || '未知错误'));
      toast((e && e.message) || '提交失败');
    }
  }

  function renderMe() {
    if (authScreen) return;
    const theme = currentTheme();
    const auto = autoUpdateEnabled();
    const version = appVersion();
    const showUpdate = !!(updateInfo && updateInfo.hasUpdate);
    const installOk = canInstallUpdates();
    const nativeApp = QB.hasNative();
    const catCount = categoryNames().length;
    const logged = isLoggedIn();
    const accName = logged ? currentUser.name : accountName();
    const accTitle = accName || '未命名账户';
    const accSub = logged
      ? (currentUser.groupName || '我的圈子') + (isAdminUser() ? ' · 管理员' : '')
      : '本机账号';
    let html = '<div class="top"><h1>我的</h1></div>' +
      '<div class="me-card" data-act="open-account-settings" role="button" tabindex="0">' +
      '<span class="me-avatar">' + esc((accName || '账').slice(0, 1)) + '</span>' +
      '<div class="me-id"><b>' + esc(accTitle) + '</b><span>' + esc(accSub) + '</span></div>' +
      '<i class="lan-arrow">' + icon('right') + '</i></div>' +
      adminEntryHtml() +
      meSection('同步与连接') +
      syncCardHtml() +
      meSection('外观与帮助') +
      '<div class="settings-group">' +
      '<div class="setting-row"><div class="setting-main"><div class="setting-title">' + icon('palette') + '外观</div>' +
      '<div class="setting-value">默认浅色，可切换深色</div></div>' +
      '<div class="seg theme-seg">' +
      '<button data-act="set-theme" data-theme="light" class="' + (theme === 'light' ? 'on' : '') + '">浅色</button>' +
      '<button data-act="set-theme" data-theme="dark" class="' + (theme === 'dark' ? 'on' : '') + '">深色</button>' +
      '</div></div>' +
(logged ? meRow('info', '问题反馈', '提交问题、查看处理进度，自动附带最近 7 天运行日志', 'open-feedback', '') : '') +
      meRow('info', '运行日志', logsNative() ? '最近 30 天的运行记录，单日最多 1 MB' : '网页版没有本地日志', logsNative() ? 'open-logs' : '', logSizeText()) +
      meRow('info', '关于', '版本信息与 GitHub 下载', 'open-about', '') +
      '</div>' +
      meSection('数据与存储') +
      '<div class="settings-group">' +
      meRow('tag', '分类管理', catCount ? catCount + ' 个分类，可改名、合并或删除' : '还没有分类，可先创建', 'manage-categories', catCount ? catCount + ' 个' : '新建') +
      meRow('folder', '资料', db.filesCache.length + ' 份资料，全部在本机', 'go-files', db.filesCache.length + ' 份') +
      meRow('list', '记录', (db.records || []).length + ' 条记录', 'go-records', (db.records || []).length + ' 条') +
      meRow('trash', '垃圾站',
        (db.trashCache || []).length ? '删掉的资料和记录，保留 30 天' : '空的，删掉的资料和记录会先放这里',
        'open-trash', (db.trashCache || []).length ? (db.trashCache.length + ' 个') : '空') +
      meRow('download', '导出全部数据',
        docsNative() ? '把记录、分类、资料元数据和原件打包成 ZIP，供拾笺新版导入' : '只有安卓 App 能导出资料原件',
        docsNative() ? 'export-all-data' : '', docsNative() ? 'ZIP' : '仅安卓') +
      meRow('database', '存储位置',
        docsNative() ? '资料原件存本机文件夹，不在浏览器数据库里' : '网页版存在浏览器数据库里',
        docsNative() ? 'open-docs-path' : '', docsNative() ? '查看' : '浏览器') +
      (docsNative() ? (isLoggedIn()
        ? meRow('folder', '扫描本地文件', '登录账号时不扫描共享文件夹，避免把别的账号的文件登记进来', '', '已关闭')
        : meRow('folder', '扫描本地文件', '文件还在、库里没了的那种，能扫出来重新登记', 'scan-docs', '扫描')) : '') +
      '</div>' +
      meSection('版本与更新') +
      '<div class="settings-group">' +
      '<div class="setting-row" data-act="' + (showUpdate ? 'download-update' : 'check-update') + '">' +
      '<div class="setting-main"><div class="setting-title">' + icon('download') + '版本与更新</div>' +
      '<div class="setting-value" id="updateStatus">' + esc(updateStatusText()) + '</div></div>' +
      '<div class="setting-side"><span>v' + esc(version) + '</span>' +
      '<span id="updateNow" class="up-cta' + (showUpdate ? '' : ' hidden') + '">立即更新</span>' +
      '<i class="lan-arrow">' + icon('right') + '</i></div></div>' +
      '<div class="setting-row" data-act="toggle-auto-update"><div class="setting-main">' +
      '<div class="setting-title">' + icon('refresh') + '自动检查更新</div>' +
      '<div class="setting-value">启动时检查 GitHub Releases</div></div>' +
      '<div class="setting-side"><i class="lan-sw' + (auto ? ' on' : '') + '"></i></div></div>' +
      (nativeApp ? meRow('settings', '安装更新权限', installOk ? '已允许，可直接下载安装' : '未允许，更新包无法安装', 'open-install-permission', installOk ? '已允许' : '去开启') : '') +
      '</div>';
    view.innerHTML = html;
    probeCurrentServer();
  }

  function fmtRecordTime(s) {
    const d = new Date(s);
    if (isNaN(d.getTime())) return '';
    return (d.getMonth() + 1) + '/' + d.getDate() + ' ' + pad(d.getHours()) + ':' + pad(d.getMinutes());
  }

  // 每条记录的简易编辑历史：只记时间、这次涨了多少字、写完共多少字
  function pushRecordHistory(rec, delta, first) {
    if (!Array.isArray(rec.history)) rec.history = [];
    rec.history.push({
      at: new Date().toISOString(),
      delta: Number(delta) || 0,
      size: String(rec.content || '').length,
      first: !!first,
    });
    if (rec.history.length > 60) rec.history = rec.history.slice(-60);
  }

  function recordTodayDelta(r) {
    const day = today();
    let n = 0;
    (r.history || []).forEach((h) => { if (String(h.at || '').slice(0, 10) === day) n += Number(h.delta) || 0; });
    return n;
  }

  function fmtDelta(n) {
    n = Number(n) || 0;
    if (!n) return '无变化';
    return (n > 0 ? '+' : '-') + Math.abs(n) + ' 字';
  }

  function openRecordHistory(id) {
    const r = (db.records || []).find((x) => x.id === id);
    if (!r) return;
    const list = (r.history || []).slice().reverse();
    let html = '<h3>编辑历史</h3><div class="sub">共 ' + list.length + ' 次 · 今天 ' + fmtDelta(recordTodayDelta(r)) +
      ' · 现在 ' + String(r.content || '').length + ' 字</div>';
    if (list.length) {
      html += '<div class="hist-list">' + list.map((h) => {
        const delta = Number(h.delta) || 0;
        const cls = h.first ? 'first' : (delta > 0 ? 'up' : (delta < 0 ? 'down' : ''));
        const label = h.first ? '首次写入' : fmtDelta(delta);
        return '<div class="hist-row"><span class="hist-time">' + esc(fmtRecordTime(h.at)) + '</span>' +
          '<span class="hist-delta ' + cls + '">' + esc(label) + '</span>' +
          '<span class="hist-size">共 ' + (Number(h.size) || 0) + ' 字</span></div>';
      }).join('') + '</div>';
    } else {
      html += '<div class="hint">这条记录还没有编辑历史。</div>';
    }
    html += '<div class="actions"><button class="btn" data-act="close-modal">' + icon('close') + '关闭</button></div>';
    openModal(html);
  }

  function recordCategories(includeEmpty) {
    const out = [];
    (db.records || []).forEach((r) => {
      const c = String(r.category || '').trim();
      if (c && out.indexOf(c) < 0) out.push(c);
    });
    if (includeEmpty && (db.records || []).some((r) => !String(r.category || '').trim()) && out.indexOf('未分类') < 0) out.push('未分类');
    return out;
  }

  function paperPickerItems(query) {
    const q = String(query || '').trim().toLowerCase();
    return db.filesCache.filter((f) => {
      if (!q) return true;
      return [f.name, f.category, f.code].join(' ').toLowerCase().includes(q);
    }).slice(0, 40);
  }


  function openRecordModal(id) {
    const rec = id ? (db.records || []).find((x) => x.id === id) : null;
    const selected = rec && rec.paperId ? db.filesCache.find((f) => f.id === rec.paperId) : null;
    const paperName = selected ? selected.name : (rec ? rec.paperName || '' : '');
    const cat = rec ? normalizeCategory(rec.category) : '';
    const title = rec ? String(rec.title || '') : '';
    const stamp = rec ? (rec.updatedAt || rec.createdAt) : new Date().toISOString();
    const edited = rec && Array.isArray(rec.history) ? rec.history.length : 0;
    const content = rec ? String(rec.content || '') : '';
    openModal('<div class="editor-head">' +
      '<button class="editor-back" data-act="close-modal" title="返回">' + icon('back') + '</button>' +
      '<span class="editor-head-title">' + (rec ? '记录' : '新建记录') + '</span>' +
      '<button class="editor-save" data-act="save-record" data-id="' + (rec ? esc(rec.id) : '') + '">保存</button></div>' +
      '<div class="editor-bar">' +
      '<div class="editor-meta">' + esc(fmtRecordTime(stamp)) + (edited ? ' · 编辑 ' + edited + ' 次' : '') + '</div>' +
      '<div class="editor-chips">' +
      pickChip('分类', 'recordCatLabel', cat || '待分类', 'pick-cat', 'record') +
      '<input type="hidden" id="recordCategory" value="' + esc(cat) + '">' +
      pickChip('资料', 'recordPaperLabel', paperName || '未关联资料', 'pick-paper', 'record') +
      '<input type="hidden" id="recordPaper" value="' + esc(rec && rec.paperId ? rec.paperId : '') + '" data-name="' + esc(paperName) + '">' +
      '</div></div>' +
      mdBar('recordText') +
      '<input id="recordTitle" class="editor-title" maxlength="60" placeholder="标题（可不填）" value="' + esc(title) + '">' +
      '<textarea id="recordText" class="editor-text" placeholder="今天做了什么，哪里卡住了，下次注意什么…">' + esc(content) + '</textarea>' +
      '<div class="editor-count" id="recordCount">共 ' + content.length + ' 字</div>', { full: true });
    initDraft(rec ? 'record-edit:' + rec.id : 'record-new');
  }

  // 列表卡片只给一眼看得完的信息：正文压成一段，最多 60 字，后面用省略号
  function recordSnippet(s) {
    const t = String(s || '').replace(/\s+/g, ' ').trim();
    if (!t) return '';
    return t.length > 60 ? t.slice(0, 60) + '…' : t;
  }

  function renderRecords() {
    const all = (db.records || []).slice().sort((a, b) =>
      String(b.updatedAt || b.createdAt || '').localeCompare(String(a.updatedAt || a.createdAt || '')));
    const cats = recordCategories(true);
    if (recordFilter && cats.indexOf(recordFilter) < 0) recordFilter = '';
    const q = recordQuery.trim().toLowerCase();
    let list = all;
    if (recordFilter) list = list.filter((r) => (String(r.category || '').trim() || '未分类') === recordFilter);
    if (q) {
      list = list.filter((r) => [r.title, r.content, r.paperName, r.category].join(' ').toLowerCase().includes(q));
    }

    if (fileTrashMode) { renderTrash(); return; }
    let html = '<div class="top"><h1>记录<span class="sub">' + all.length + ' 条</span></h1></div>' +
      '<div class="record-tools"><label class="explorer-search">' + icon('search') +
      '<input id="recordSearch" class="text" placeholder="搜索记录、资料或分类" value="' + esc(recordQuery) + '"></label></div>';

    if (all.length) {
      const counts = {};
      all.forEach((r) => { const c = String(r.category || '').trim() || '未分类'; counts[c] = (counts[c] || 0) + 1; });
      let shown = cats.slice().sort((a, b) => (counts[b] || 0) - (counts[a] || 0)).slice(0, 4);
      if (recordFilter && shown.indexOf(recordFilter) < 0) shown = shown.slice(0, 3).concat([recordFilter]);
      const restN = cats.filter((c) => shown.indexOf(c) < 0).length;
      html += '<div class="cat-bar"><button class="chip ' + (!recordFilter ? 'on' : '') +
        '" data-act="record-filter" data-cat="">全部</button>';
      shown.forEach((c) => {
        html += '<button class="chip ' + (recordFilter === c ? 'on' : '') + '" data-act="record-filter" data-cat="' +
          esc(c) + '">' + esc(c) + '</button>';
      });
      html += '<button class="chip more" data-act="record-more-cats">更多' + (restN ? ' <em>' + restN + '</em>' : '') + '</button>';
      html += '</div>';
    }

    if (!list.length) {
      const empty = all.length ? (q || recordFilter ? '没有匹配的记录' : '这个分类下没有记录') : '还没有记录';
      html += '<div class="empty"><h2>' + empty + '</h2>' +
        '<p>' + (all.length ? '换个关键词或分类试试。' : '可以关联一份资料，也可以只写分类和内容；写日记不用关联。') + '</p>' +
        '<button class="btn primary" data-act="new-record">写第一条记录</button></div>';
      view.innerHTML = html;
      view.insertAdjacentHTML('beforeend',
        '<button class="fab" data-act="new-record" title="新建记录">' + icon('plus') + '</button>');
      return;
    }

    list.forEach((r) => {
      const cat = String(r.category || '').trim();
      const headLabel = r.paperName || (cat ? '仅分类' : '未关联资料');
      const hasHist = Array.isArray(r.history) && r.history.length;
      html += '<div class="record-card" data-act="view-record" data-id="' + esc(r.id) + '">' +
        '<div class="record-card-head"><span class="record-paper">' + icon('folder') + esc(headLabel) + '</span>' +
        (cat ? '<span class="record-cat">' + icon('tag') + esc(cat) + '</span>' : '') +
        '<span class="record-date">' + esc(fmtRecordTime(r.updatedAt || r.createdAt)) + '</span>' +
        '<button class="card-more" data-act="card-menu-toggle" title="更多">' + icon('more') + '</button></div>' +
        '<div class="record-title' + (String(r.title || '').trim() ? '' : ' no-title') + '">' +
        (String(r.title || '').trim() ? esc(r.title) : '暂无标题') + '</div>' +
        '<div class="record-body">' + esc(recordSnippet(r.content)) + '</div>' +
        (hasHist
          ? '<div class="record-meta">' + icon('refresh') + '<span>编辑 ' + r.history.length + ' 次</span>' +
            '<span>今天 ' + esc(fmtDelta(recordTodayDelta(r))) + '</span></div>'
          : '') +
        '<div class="card-menu hidden">' +
        '<button data-act="edit-record" data-id="' + esc(r.id) + '">' + icon('pencil') + '编辑</button>' +
        (hasHist ? '<button data-act="record-history" data-id="' + esc(r.id) + '">' + icon('refresh') + '历史</button>' : '') +
        '<button class="danger" data-act="delete-record" data-id="' + esc(r.id) + '">' + icon('trash') + '删除</button>' +
        '</div></div>';
    });
    view.innerHTML = html;
    view.insertAdjacentHTML('beforeend',
      '<button class="fab" data-act="new-record" title="新建记录">' + icon('plus') + '</button>');
  }

  // ── 资料库 ───────────────────────────────────────────────
  function fmtSize(n) {
    n = Number(n) || 0;
    if (n < 1024) return n + ' B';
    if (n < 1024 * 1024) return (n / 1024).toFixed(0) + ' KB';
    return (n / 1024 / 1024).toFixed(1) + ' MB';
  }
  function fmtDate(s) {
    if (!s) return '';
    const d = String(s).slice(0, 10);
    return d.slice(5).replace('-', '/');
  }
  function extLabel(f) {
    const e = (f.ext || '').replace('.', '').toUpperCase();
    if (['PNG', 'JPG', 'JPEG', 'WEBP', 'GIF'].indexOf(e) >= 0) return '图片';
    return e || '文件';
  }
  function fileView(f) {
    const e = db.fileEdits[f.id] || {};
    return Object.assign({}, f, {
      name: e.name != null ? e.name : f.name,
      category: e.category != null ? e.category : f.category,
      note: e.note != null ? e.note : f.note,
      _pending: !!(e.name != null || e.category != null || e.note != null),
    });
  }
  async function syncFiles(quiet) {
    await hydrateLocalFiles();
    if (tab === 'files') renderFiles();
    if (!quiet) toast('已刷新本机资料');
    return true;
  }

  function fileBadge(f) {
    const e = (f.ext || '').replace('.', '').toLowerCase();
    if (e === 'pdf') return { label: 'PDF', cls: 'pdf' };
    if (e === 'doc' || e === 'docx') return { label: 'DOC', cls: 'doc' };
    if (['png', 'jpg', 'jpeg', 'webp', 'gif'].indexOf(e) >= 0) return { label: 'IMG', cls: 'img' };
    return { label: (e || 'FILE').toUpperCase().slice(0, 4), cls: 'other' };
  }

  function normalizeCategory(v) {
    return String(v == null ? '' : v).trim().replace(/\s+/g, ' ').slice(0, 20);
  }

  function ensureCategory(name) {
    const c = normalizeCategory(name);
    if (!c || c === '待分类') return '';
    if (!Array.isArray(db.categories)) db.categories = [];
    if (!db.categories.some((x) => normalizeCategory(x) === c)) db.categories.push(c);
    return c;
  }

  function categoryNames() {
    const out = [];
    const add = (v) => {
      const c = normalizeCategory(v);
      if (c && c !== '待分类' && out.indexOf(c) < 0) out.push(c);
    };
    (db.categories || []).forEach(add);
    (db.filesCache || []).forEach((f) => add(f.category));
    (db.trashCache || []).forEach((f) => add(f.category));
    (db.records || []).forEach((r) => add(r.category));
    return out.sort((a, b) => a.localeCompare(b, 'zh-CN'));
  }

  function categoryStats(name) {
    const c = normalizeCategory(name);
    let files = 0;
    let records = 0;
    (db.filesCache || []).forEach((f) => { if (normalizeCategory(f.category) === c) files++; });
    (db.trashCache || []).forEach((f) => { if (normalizeCategory(f.category) === c) files++; });
    (db.records || []).forEach((r) => { if (normalizeCategory(r.category) === c) records++; });
    return { files: files, records: records };
  }

  function retagCategory(oldName, newName) {
    const oldC = normalizeCategory(oldName);
    const newC = normalizeCategory(newName);
    if (!oldC || oldC === newC) return 0;
    let changed = 0;
    (db.filesCache || []).forEach((f) => {
      if (normalizeCategory(f.category) === oldC) { f.category = newC || '待分类'; changed++; }
    });
    (db.trashCache || []).forEach((f) => {
      if (normalizeCategory(f.category) === oldC) { f.category = newC || '待分类'; changed++; }
    });
    (db.records || []).forEach((r) => {
      if (normalizeCategory(r.category) === oldC) { r.category = newC; changed++; }
    });
    Object.keys(db.fileEdits || {}).forEach((id) => {
      const e = db.fileEdits[id];
      if (e && normalizeCategory(e.category) === oldC) { e.category = newC || '待分类'; changed++; }
    });
    return changed;
  }

  function renameCategoryGroup(oldNames, target) {
    const wanted = [];
    (oldNames || []).forEach((x) => {
      const c = normalizeCategory(x);
      if (c && c !== '待分类' && wanted.indexOf(c) < 0) wanted.push(c);
    });
    const next = normalizeCategory(target);
    if (!next || next === '待分类') return false;
    wanted.forEach((oldC) => { if (oldC !== next) retagCategory(oldC, next); });
    db.categories = (db.categories || []).map(normalizeCategory)
      .filter((c) => c && c !== '待分类' && (wanted.indexOf(c) < 0 || c === next));
    ensureCategory(next);
    if (fileCategory && wanted.indexOf(fileCategory) >= 0) fileCategory = next;
    if (recordFilter && wanted.indexOf(recordFilter) >= 0) recordFilter = next;
    save();
    return true;
  }

  function deleteCategoryGroup(names) {
    const set = [];
    (names || []).forEach((x) => {
      const c = normalizeCategory(x);
      if (c && c !== '待分类' && set.indexOf(c) < 0) set.push(c);
    });
    if (!set.length) return { files: 0, records: 0 };
    let files = 0;
    let records = 0;
    (db.filesCache || []).forEach((f) => {
      if (set.indexOf(normalizeCategory(f.category)) >= 0) { f.category = '待分类'; files++; }
    });
    (db.trashCache || []).forEach((f) => {
      if (set.indexOf(normalizeCategory(f.category)) >= 0) { f.category = '待分类'; files++; }
    });
    (db.records || []).forEach((r) => {
      if (set.indexOf(normalizeCategory(r.category)) >= 0) { r.category = ''; records++; }
    });
    Object.keys(db.fileEdits || {}).forEach((id) => {
      const e = db.fileEdits[id];
      if (e && set.indexOf(normalizeCategory(e.category)) >= 0) e.category = '待分类';
    });
    db.categories = (db.categories || []).map(normalizeCategory)
      .filter((c) => c && c !== '待分类' && set.indexOf(c) < 0);
    if (set.indexOf(normalizeCategory(fileCategory)) >= 0) fileCategory = '';
    if (set.indexOf(normalizeCategory(recordFilter)) >= 0) recordFilter = '';
    save();
    return { files: files, records: records };
  }

  function selectedCategoryNames() {
    return Array.prototype.map.call(document.querySelectorAll('.cat-check:checked'), (el) => el.value);
  }

  function updateCategorySelection() {
    const checks = Array.prototype.slice.call(document.querySelectorAll('.cat-check'));
    const selected = checks.filter((el) => el.checked);
    const all = $('catAll');
    if (all) {
      all.checked = checks.length > 0 && selected.length === checks.length;
      all.indeterminate = selected.length > 0 && selected.length < checks.length;
    }
    const count = $('catSelectedCount');
    if (count) count.textContent = '已选 ' + selected.length + ' 个';
    ['catBatchRename', 'catBatchDelete'].forEach((id) => {
      const btn = $(id);
      if (btn) btn.disabled = selected.length === 0;
    });
  }

  function categoryRowHtml(name) {
    const s = categoryStats(name);
    return '<div class="cat-manage-row">' +
      '<input type="checkbox" class="cat-check" value="' + esc(name) + '" aria-label="选择分类">' +
      '<div class="cat-manage-main"><b>' + esc(name) + '</b><span>' + s.files + ' 份资料 · ' + s.records + ' 条记录</span></div>' +
      '<button class="btn ghost small" data-act="rename-category" data-cat="' + esc(name) + '">' + icon('pencil') + '改名</button>' +
      '<button class="btn danger small" data-act="delete-category" data-cat="' + esc(name) + '">' + icon('trash') + '删除</button></div>';
  }

  function openCategoryManager(opts) {
    opts = opts || {};
    const names = categoryNames();
    const rows = names.map(categoryRowHtml).join('');
    const html = '<div class="cat-manager-head"><div class="cat-manager-title"><h3>分类管理</h3>' +
      '<div class="sub">' + (names.length ? names.length + ' 个分类' : '还没有分类') + ' · 可新建、改名、合并或删除</div></div>' +
      '<button class="btn ghost small" data-act="close-modal">' + icon('check') + '完成</button></div>' +
      '<div class="cat-create"><input id="newCatName" class="text" maxlength="20" autocomplete="off" placeholder="输入新分类名称">' +
      '<button class="btn primary small" data-act="create-category">' + icon('plus') + '新建</button></div>' +
      (names.length
        ? '<div class="cat-manage-tools"><label class="cat-check-all"><input type="checkbox" id="catAll"><span>全选</span></label>' +
          '<span id="catSelectedCount" class="cat-selected">已选 0 个</span><span class="grow"></span>' +
          '<button class="btn small" id="catBatchRename" data-act="batch-rename-categories" disabled>' + icon('pencil') + '批量改名</button>' +
          '<button class="btn danger small" id="catBatchDelete" data-act="batch-delete-categories" disabled>' + icon('trash') + '批量删除</button></div>' +
          '<div class="cat-manage-list">' + rows + '</div>'
        : '<div class="cat-manage-empty">还没有分类，先在上面新建一个。</div>') +
      '<div class="hint">删除分类不会删除资料或记录；资料会回到“待分类”，记录会回到“未分类”。批量改名会把选中的分类合并成一个名字。</div>';
    openModal(html);
    if (typeof opts.scrollTop === 'number') modalBody.scrollTop = opts.scrollTop;
    updateCategorySelection();
    if (opts.focusCreate) setTimeout(() => { const el = $('newCatName'); if (el) el.focus(); }, 50);
  }

  function openQuickCategory() {
    openModal('<h3>新建分类</h3><div class="sub">只需要一个名字，之后可以改名或合并</div>' +
      '<div class="field"><input id="quickCatName" class="text" maxlength="20" autocomplete="off" placeholder="例如：期末复习"></div>' +
      '<div class="actions"><button class="btn" data-act="close-modal">' + icon('close') + '取消</button>' +
      '<button class="btn primary" data-act="create-quick-category">' + icon('check') + '创建</button></div>');
    setTimeout(() => { const el = $('quickCatName'); if (el) { try { el.focus(); } catch (e) {} } }, 80);
  }

  function createQuickCategory() {
    const input = $('quickCatName');
    const name = normalizeCategory(input && input.value);
    if (!name) { toast('先输入分类名称'); if (input) input.focus(); return; }
    if (name === '待分类') { toast('“待分类”是默认分类，不能新建'); return; }
    if (categoryNames().indexOf(name) >= 0) {
      closeModal();
      fileCategory = name;
      renderFiles();
      toast('分类已存在，已经帮你切过去');
      return;
    }
    ensureCategory(name);
    save();
    closeModal();
    fileCategory = name;
    renderFiles();
    toast('分类已创建：' + name);
  }

  function refreshCategoryViews() {
    if (tab === 'files') renderFiles();
    else if (tab === 'records') renderRecords();
    else if (tab === 'me') renderMe();
  }

  function rerenderCategoryManager(opts) {
    const top = modalBody.scrollTop;
    refreshCategoryViews();
    openCategoryManager(Object.assign({ scrollTop: top }, opts || {}));
  }

  function createCategoryFromInput() {
    const input = $('newCatName');
    const name = normalizeCategory(input && input.value);
    if (!name) { toast('先输入分类名称'); if (input) input.focus(); return; }
    if (name === '待分类') { toast('“待分类”是默认分类，不能新建'); return; }
    if (categoryNames().indexOf(name) >= 0) { toast('这个分类已经存在'); if (input) input.focus(); return; }
    ensureCategory(name);
    save();
    logLine('I', '创建分类：' + name);
    rerenderCategoryManager({ focusCreate: true });
    toast('分类已创建');
  }

  function sharedPendingItems() {
    if (!QB.hasNative() || !window.Native.sharedInfo) return [];
    try {
      const arr = JSON.parse(Native.sharedInfo() || '[]');
      return Array.isArray(arr) ? arr : [];
    } catch (e) { return []; }
  }

  function sharedStamp() {
    const d = new Date();
    return pad(d.getMonth() + 1) + '-' + pad(d.getDate()) + ' ' + pad(d.getHours()) + ':' + pad(d.getMinutes());
  }

  function openSharedImport(items) {
    if (!items || !items.length) return;
    const hasImage = items.some((it) => !it.text && /^image\//.test(String(it.mime || '')));
    const rows = items.map((it) => {
      const isText = !!it.text;
      const badge = isText ? { label: 'TXT', cls: 'other' } : fileBadge({ ext: localExt(it.name) });
      const sub = isText
        ? '文本 · ' + String(it.text || '').length + ' 字'
        : (it.name.split('.').pop().toUpperCase() + ' · ' + fmtSize(it.size));
      return '<div class="share-item"><span class="ftype ' + badge.cls + '">' + badge.label + '</span>' +
        '<div class="share-main"><b>' + esc(isText ? '分享文本' : it.name) + '</b><span>' + esc(sub) + '</span></div></div>';
    }).join('');
    const options = categoryNames().map((c) => '<option value="' + esc(c) + '"></option>').join('');
    openModal('<h3>导入分享内容</h3>' +
      '<div class="sub">收到 ' + items.length + ' 个项目 · 会复制到本机资料库，原文件不受影响</div>' +
      '<div class="share-list">' + rows + '</div>' +
      '<div class="field"><label>分类</label><input id="shareCategory" class="text" list="shareCats" maxlength="20" placeholder="可选择已有分类"><datalist id="shareCats">' + options + '</datalist></div>' +
      (hasImage ? '<label class="upload-raw"><input type="checkbox" id="shareRaw"><span><b>图片保留原图</b></span></label>' +
        '<div class="hint">默认把超过 700KB 的图片压到最长边 2000px、约 1.2MB 以内。</div>' : '') +
      '<div class="actions"><button class="btn" data-act="cancel-shared">' + icon('close') + '忽略</button>' +
      '<button class="btn primary" data-act="import-shared">' + icon('download') + '导入</button></div>');
  }

  async function importSharedItems() {
    const items = sharedPendingItems();
    if (!items.length) { closeModal(); return; }
    const category = (($('shareCategory') || {}).value || '').trim();
    const raw = !!($('shareRaw') && $('shareRaw').checked);
    let done = 0;
    let skipped = 0;
    const failed = [];
    for (const it of items) {
      try {
        if (it.text) {
          let name = '分享文本 ' + sharedStamp();
          let n = 2;
          while (db.filesCache.some((f) => f.name === name)) { name = '分享文本 ' + sharedStamp() + ' (' + n + ')'; n++; }
          const file = new File([it.text], name + '.txt', { type: 'text/plain' });
          await saveLocalFile(file, { presetName: name, presetCategory: category });
          try { if (Native.clearShared) Native.clearShared(it.token); } catch (e) {}
          done++;
          continue;
        }
        const dup = db.filesCache.find((f) => f.name === it.name && Number(f.size) === Number(it.size));
        if (dup) {
          try { if (Native.clearShared) Native.clearShared(it.token); } catch (e) {}
          skipped++;
          continue;
        }
        const url = 'https://app.local/shared/' + encodeURIComponent(it.token);
        const res = await fetch(url);
        if (!res.ok) throw new Error('HTTP ' + res.status);
        const blob = await res.blob();
        let file = new File([blob], it.name, { type: it.mime || blob.type || 'application/octet-stream' });
        if (!raw && isImageUpload(file)) {
          const c = await compressImageForUpload(file);
          if (c.changed) file = c.file;
        }
        if (file.size > MAX_FILE_BYTES) throw new Error('超过 ' + MAX_FILE_LABEL);
        await saveLocalFile(file, { presetCategory: category });
        try { if (Native.clearShared) Native.clearShared(it.token); } catch (e) {}
        done++;
      } catch (e) {
        failed.push(it.name || '文本');
      }
    }
    if (failed.length) {
      toast('已导入 ' + done + ' 个，' + failed.length + ' 个失败：' + failed[0]);
      const rest = sharedPendingItems();
      if (rest.length) { closeModal(); setTimeout(() => openSharedImport(rest), 100); }
      else closeModal();
    } else {
      closeModal();
      toast(done ? '已导入 ' + done + ' 个' + (skipped ? '，跳过重复 ' + skipped + ' 个' : '') : '没有导入内容');
    }
    if (tab === 'files') renderFiles();
  }

  function ignoreShared() {
    const items = sharedPendingItems();
    items.forEach((it) => { try { if (Native.clearShared) Native.clearShared(it.token); } catch (e) {} });
    closeModal();
    toast('已忽略分享内容');
  }

  function maybeOpenSharedImport() {
    if (!QB.hasNative() || !window.Native.sharedInfo) return;
    const items = sharedPendingItems();
    if (!items.length) return;
    if (modal && !modal.classList.contains('hidden')) {
      pendingSharedCheck = true;
      toast('收到 ' + items.length + ' 个分享内容，关闭当前窗口后导入');
      return;
    }
    openSharedImport(items);
  }

  window.__qbSharedChanged = function () {
    setTimeout(maybeOpenSharedImport, 60);
  };

  function materialCategories() {
    const out = [];
    (db.categories || []).forEach((x) => {
      const c = normalizeCategory(x);
      if (c && c !== '待分类' && out.indexOf(c) < 0) out.push(c);
    });
    db.filesCache.forEach((f) => {
      const c = normalizeCategory(f.category);
      const label = c || '待分类';
      if (out.indexOf(label) < 0) out.push(label);
    });
    return out;
  }

  function isTextFile(f) {
    const ext = (f && f.ext || '').toLowerCase();
    return ext === '.txt' || ext === '.md';
  }

  // 分类选择条：点一下就选中，不用弹出原生的下拉框
  // ── 二级小窗：分类 / 关联资料 ──────────────────────────────
  const PICK_CAT = {
    paper: { hidden: 'paperCategory', label: 'paperCatLabel' },
    record: { hidden: 'recordCategory', label: 'recordCatLabel' },
    edit: { hidden: 'editPaperCategory', label: 'editCatLabel' },
  };
  const PICK_PAPER = {
    record: { hidden: 'recordPaper', label: 'recordPaperLabel' },
  };
  let pickerTarget = '';

  function pickRow(label, labelId, text, act, target) {
    return '<div class="field"><label>' + label + '</label>' +
      '<button type="button" class="pick-row" data-act="' + act + '" data-target="' + target + '">' +
      '<span id="' + labelId + '">' + esc(text) + '</span><em>选择 ›</em></button></div>';
  }

  // 编辑页顶部的紧凑小胶囊：分类 / 关联资料还是点开居中小窗，但入口挪到最前面
  function pickChip(label, labelId, text, act, target) {
    return '<button type="button" class="chip-btn" data-act="' + act + '" data-target="' + target + '">' +
      '<i>' + label + '</i><span id="' + labelId + '">' + esc(text) + '</span></button>';
  }

  // ── 备注（0.4.6）：编辑页不再常驻一条输入框，改成胶囊按钮点开小窗填 ──────
  const NOTE_TARGET = {
    paper: { input: 'paperNote', label: 'paperNoteLabel' },
    edit: { input: 'editPaperNote', label: 'editPaperNoteLabel' },
  };
  let noteSheetTarget = 'paper';

  function openNoteSheet(target) {
    noteSheetTarget = NOTE_TARGET[target] ? target : 'paper';
    const cur = (($(NOTE_TARGET[noteSheetTarget].input) || {}).value || '').trim();
    showPicker('<div class="picker-head"><b>备注</b>' +
      '<button class="icon-btn" data-act="close-picker" title="关闭">' + icon('close') + '</button></div>' +
      '<div class="picker-body">' +
      '<textarea id="noteSheetText" class="text note-sheet-text" maxlength="120" rows="3" placeholder="一句话说明，比如来源、年份">' +
      esc(cur) + '</textarea>' +
      '<div class="picker-new note-actions"><button class="btn small" data-act="note-clear">清空</button>' +
      '<button class="btn primary small" data-act="note-save">保存</button></div>' +
      '<div class="hint tiny">最多 120 字，用来记来源、年份、版本这些</div></div>');
  }

  function applyNote(text) {
    const cfg = NOTE_TARGET[noteSheetTarget];
    if (!cfg) return;
    const val = String(text || '').trim().slice(0, 120);
    const input = $(cfg.input);
    if (input) input.value = val;
    const label = $(cfg.label);
    if (label) label.textContent = val || '未填';
    closePicker();
  }

  // ── Markdown 快捷格式条：放在正文上方，键盘从下面升起也挡不到 ────────
  function mdBar(targetId) {
    const b = (label, kind) => '<button type="button" class="md-btn" data-act="md" data-md="' + kind +
      '" data-target="' + targetId + '">' + label + '</button>';
    return '<div class="md-bar">' + b('时间', 'time') + b('H1', 'h1') +
      '<button type="button" class="md-btn md-strong" data-act="md" data-md="bold" data-target="' + targetId + '">B</button>' +
      '<button type="button" class="md-btn md-em" data-act="md" data-md="italic" data-target="' + targetId + '">I</button>' +
      b('列表', 'bullet') + '<span class="md-tip">Markdown</span></div>';
  }

  // 卡片三点菜单：用 fixed 贴着按钮展开，免得被列表容器的圆角/溢出裁掉
  function placeCardMenu(menu, btn) {
    menu.style.position = 'fixed';
    menu.style.right = 'auto';
    const r = btn.getBoundingClientRect();
    const mh = menu.offsetHeight || 0;
    const mw = menu.offsetWidth || 0;
    let top = r.bottom + 4;
    if (top + mh > window.innerHeight - 8) top = Math.max(8, r.top - mh - 4);
    const left = Math.max(8, Math.min(r.right - mw, window.innerWidth - mw - 8));
    menu.style.top = Math.round(top) + 'px';
    menu.style.left = Math.round(left) + 'px';
  }
  function clearCardMenuPos(menu) {
    menu.style.position = '';
    menu.style.top = '';
    menu.style.left = '';
    menu.style.right = '';
  }

  function nowText() {
    const d = new Date();
    return d.getFullYear() + '-' + pad(d.getMonth() + 1) + '-' + pad(d.getDate()) +
      ' ' + pad(d.getHours()) + ':' + pad(d.getMinutes());
  }

  function applyMdFormat(id, kind) {
    const ta = $(id);
    if (!ta) return;
    const v = ta.value || '';
    const start = ta.selectionStart == null ? v.length : ta.selectionStart;
    const end = ta.selectionEnd == null ? start : ta.selectionEnd;
    const sel = v.slice(start, end);
    const lineStart = v.lastIndexOf('\n', start - 1) + 1;
    let caret = start;
    if (kind === 'time') {
      const ins = nowText() + ' ';
      ta.setRangeText(ins, start, end, 'end');
      caret = start + ins.length;
    } else if (kind === 'h1') {
      // 只插入一个 #，不带空格：连按就能叠成 ##、###，方便写多级标题
      const hm = v.slice(lineStart).match(/^#+/);
      const hn = hm ? hm[0].length : 0;
      if (hn >= 6) { toast('最多 6 级标题'); return; }
      ta.setRangeText('#', lineStart, lineStart, 'end');
      caret = start + 1;
    } else if (kind === 'bullet') {
      if (v.slice(lineStart, lineStart + 2) === '- ') { toast('这一行已经是列表'); return; }
      ta.setRangeText('- ', lineStart, lineStart, 'end');
      caret = start + 2;
    } else if (kind === 'bold' || kind === 'italic') {
      const m = kind === 'bold' ? '**' : '*';
      if (sel) {
        ta.setRangeText(m + sel + m, start, end, 'select');
        caret = start + m.length + sel.length + m.length;
      } else {
        ta.setRangeText(m + m, start, end, 'end');
        caret = start + m.length;
      }
    }
    try { ta.focus(); ta.setSelectionRange(caret, caret); } catch (e) {}
    ta.dispatchEvent(new Event('input', { bubbles: true }));
  }

  function showPicker(html) {
    const box = $('pickerBox');
    const wrap = $('picker');
    if (!box || !wrap) return;
    box.innerHTML = html;
    wrap.classList.remove('hidden');
  }
  function closePicker() {
    const wrap = $('picker');
    if (wrap) wrap.classList.add('hidden');
    pickerTarget = '';
  }

  function openCatPicker(target) {
    pickerTarget = target;
    const cfg = PICK_CAT[target];
    const cur = (cfg && $(cfg.hidden) ? $(cfg.hidden).value : '') || '';
    const cats = categoryNames();
    let chips = '<button type="button" class="chip ' + (!cur ? 'on' : '') + '" data-act="picker-cat" data-cat="">待分类</button>';
    cats.forEach((c) => {
      chips += '<button type="button" class="chip ' + (cur === c ? 'on' : '') + '" data-act="picker-cat" data-cat="' + esc(c) + '">' + esc(c) + '</button>';
    });
    showPicker('<div class="picker-head"><b>选择分类</b>' +
      '<button class="icon-btn" data-act="close-picker" title="关闭">' + icon('close') + '</button></div>' +
      '<div class="picker-body"><div class="chip-bar wrap" id="pickerCatBar">' + chips + '</div>' +
      '<div class="picker-new"><input id="pickerNewCat" class="text" maxlength="20" autocomplete="off" placeholder="新建分类">' +
      '<button class="btn primary small" data-act="picker-create-cat">' + icon('plus') + '新建</button></div></div>');
  }

  function applyCategoryTo(target, name) {
    const cfg = PICK_CAT[target];
    if (!cfg) return;
    const hidden = $(cfg.hidden);
    if (hidden) hidden.value = name || '';
    const label = $(cfg.label);
    if (label) label.textContent = name || '待分类';
    scheduleDraft();
  }

  function openPaperPicker(target) {
    pickerTarget = target;
    showPicker('<div class="picker-head"><b>关联资料</b>' +
      '<button class="icon-btn" data-act="close-picker" title="关闭">' + icon('close') + '</button></div>' +
      '<div class="picker-body"><label class="explorer-search">' + icon('search') +
      '<input id="pickerPaperSearch" class="text" autocomplete="off" placeholder="搜索资料名称"></label>' +
      '<button type="button" class="picker-clear" data-act="picker-paper-clear">不关联资料</button>' +
      '<div class="picker-list" id="pickerPaperList"></div></div>');
    renderPickerPapers('');
  }

  function renderPickerPapers(query) {
    const box = $('pickerPaperList');
    if (!box) return;
    const q = String(query || '').trim().toLowerCase();
    let list = db.filesCache.map(fileView);
    if (q) list = list.filter((f) => [f.name, f.category].join(' ').toLowerCase().includes(q));
    box.innerHTML = list.length ? list.slice(0, 50).map((f) =>
      '<button type="button" class="picker-item" data-act="picker-paper" data-id="' + esc(f.id) + '" data-name="' + esc(f.name) + '">' +
      '<b>' + esc(f.name) + '</b><span>' + esc(f.category || '待分类') + ' · ' + esc(extLabel(f)) + '</span></button>'
    ).join('') : '<div class="picker-empty">没有找到资料</div>';
  }

  function applyPaperTo(target, id, name) {
    const cfg = PICK_PAPER[target];
    if (!cfg) return;
    const hidden = $(cfg.hidden);
    if (hidden) { hidden.value = id || ''; hidden.setAttribute('data-name', name || ''); }
    const label = $(cfg.label);
    if (label) label.textContent = name || '未关联资料';
    scheduleDraft();
  }


  function fmtPickedFile(f) {
    if (!f) return '';
    return fmtSize(f.size);
  }

  function updatePaperPickZone(f) {
    const zone = $('pickZone');
    const title = $('pickZoneTitle');
    const sub = $('pickZoneSub');
    if (!zone || !title || !sub) return;
    if (!f) {
      zone.classList.remove('picked', 'warn');
      title.textContent = '点这里选择文件';
      sub.textContent = 'PDF、Word（docx）、图片、txt / md，单个不超过 ' + MAX_FILE_LABEL;
      return;
    }
    const ext = ('.' + String(f.name || '').split('.').pop()).toLowerCase();
    zone.classList.add('picked');
    title.textContent = f.name;
    if (ext === '.doc') {
      zone.classList.add('warn');
      sub.textContent = '旧版 .doc 可能打不开，建议另存为 .docx 再传 · ' + fmtPickedFile(f);
    } else {
      zone.classList.remove('warn');
      sub.textContent = '已选 ' + fmtPickedFile(f) + ' · 点一下可以换文件';
    }
  }

  function openNewPaper(prefill) {
    prefill = prefill || {};
    const useText = !!prefill.text;
    const cat = normalizeCategory(prefill.category);
    openModal('<div class="editor-head">' +
      '<button class="editor-back" data-act="close-modal" title="返回">' + icon('back') + '</button>' +
      '<span class="editor-head-title">' + esc(prefill.title || '新建资料') + '</span>' +
      '<button class="editor-save" data-act="save-paper">保存</button></div>' +
      '<div class="editor-bar">' +
      '<div class="editor-meta">试卷、参考资料、笔记、日记都能放</div>' +
      '<div class="editor-chips">' +
      pickChip('分类', 'paperCatLabel', cat || '待分类', 'pick-cat', 'paper') +
      '<input type="hidden" id="paperCategory" value="' + esc(cat) + '">' +
      pickChip('备注', 'paperNoteLabel', prefill.note || '未填', 'edit-note', 'paper') +
      '<input type="hidden" id="paperNote" value="' + esc(prefill.note || '') + '">' +
      '</div></div>' +
      '<input id="paperName" class="editor-title" maxlength="80" placeholder="名称，例如：数据库期末卷" value="' + esc(prefill.name || '') + '">' +
      '<div id="paperTextBox"' + (useText ? '' : ' class="hidden"') + '>' +
      mdBar('paperText') +
      '<textarea id="paperText" class="editor-text" placeholder="把内容写在这里，或者从别处粘贴过来">' + esc(prefill.text || '') + '</textarea></div>' +
      '<div id="paperFileBox"' + (useText ? ' class="hidden"' : '') + '>' +
      '<label class="pick-zone" id="pickZone" for="paperFile">' + icon('upload') +
      '<b id="pickZoneTitle">点这里选择文件</b>' +
      '<span id="pickZoneSub">PDF、Word（docx）、图片、txt / md，单个不超过 ' + MAX_FILE_LABEL + '</span></label>' +
      '<input type="file" id="paperFile" class="file-hidden" accept=".pdf,.doc,.docx,.png,.jpg,.jpeg,.webp,.gif,.txt,.md">' +
      '</div>' +
      '<div class="editor-count" id="paperCount">' + (useText ? '共 ' + String(prefill.text || '').length + ' 字' : '') + '</div>' +
      '<div class="editor-foot">' +
      '<div class="editor-foot-inner">' +
      '<div class="kind-cards">' +
      '<button class="kind-card' + (useText ? '' : ' on') + '" data-act="paper-kind" data-kind="file">' + icon('upload') +
      '<b>上传文件</b><span>PDF / Word / 图片</span></button>' +
      '<button class="kind-card' + (useText ? ' on' : '') + '" data-act="paper-kind" data-kind="text">' + icon('list') +
      '<b>写文本</b><span>直接输入或粘贴</span></button></div>' +
      '</div></div>', { full: true });
    initDraft('paper-new');
  }

  function openEditPaper(id) {
    const f = db.filesCache.find((x) => x.id === id);
    if (!f) return;
    const textPaper = isTextFile(f);
    const cat = normalizeCategory(f.category === '待分类' ? '' : (f.category || ''));
    openModal('<div class="editor-head">' +
      '<button class="editor-back" data-act="close-modal" title="返回">' + icon('back') + '</button>' +
      '<span class="editor-head-title">资料</span>' +
      '<button class="editor-save" data-act="save-paper-edit" data-id="' + esc(id) + '">保存</button></div>' +
      '<div class="editor-bar">' +
      '<div class="editor-meta">' + esc(fmtRecordTime(f.updatedAt || f.createdAt)) +
      (Number(f.version) ? ' · 第 ' + Number(f.version) + ' 版' : '') + '</div>' +
      '<div class="editor-chips">' +
      pickChip('分类', 'editCatLabel', cat || '待分类', 'pick-cat', 'edit') +
      '<input type="hidden" id="editPaperCategory" value="' + esc(cat) + '">' +
      pickChip('备注', 'editPaperNoteLabel', f.note || '未填', 'edit-note', 'edit') +
      '<input type="hidden" id="editPaperNote" value="' + esc(f.note || '') + '">' +
      '</div></div>' +
      '<input id="editPaperName" class="editor-title" maxlength="80" placeholder="名称" value="' + esc(f.name) + '">' +
      (textPaper ? mdBar('editPaperText') + '<textarea id="editPaperText" class="editor-text" placeholder="内容">正在读取…</textarea>' +
        '<div class="editor-count" id="paperCount"></div>'
        : '<div class="editor-note-hint">这份资料是文件，正文在文件里改不了；名称、分类和备注可以改。</div>'), { full: true });
    if (textPaper) {
      (async () => {
        try {
          let body = '';
          const rec = await localGet(f.id);
          if (rec && rec.blob) {
            body = await rec.blob.text();
          } else {
            const url = await fileUrl(f);
            if (!url) throw new Error('本机文件不存在');
            const res = await fetch(url);
            if (!res.ok) throw new Error('HTTP ' + res.status);
            body = await res.text();
          }
          const el = $('editPaperText');
          if (el) el.value = body;
          const c = $('paperCount');
          if (c) c.textContent = '共 ' + body.length + ' 字';
        } catch (e) {
          const el = $('editPaperText');
          if (el) el.value = '';
          toast('读取正文失败：' + e.message);
        }
        // 正文读完再记基线，避免把“正在读取…”当成用户改过的内容
        initDraft('paper-edit:' + id);
      })();
    } else {
      initDraft('paper-edit:' + id);
    }
  }

  function openTextPaper(f) {
    openModal('<h3>' + esc(f.name) + '</h3><div class="sub">' + esc(f.category || '待分类') + '</div>' +
      '<pre class="text-paper" id="textPaperBody">正在读取…</pre>' +
      '<div class="actions"><button class="btn" data-act="close-modal">' + icon('close') + '关闭</button>' +
      '<button class="btn primary" data-act="edit-paper" data-id="' + esc(f.id) + '">' + icon('pencil') + '编辑</button></div>');
    (async () => {
      try {
        let text = '';
        const rec = await localGet(f.id);
        if (rec && rec.blob) {
          text = await rec.blob.text();
        } else {
          const url = await fileUrl(f);
          if (!url) throw new Error('本机文件不存在');
          const res = await fetch(url);
          if (!res.ok) throw new Error('HTTP ' + res.status);
          text = await res.text();
        }
        const el = $('textPaperBody');
        if (el) el.textContent = text || '（空文件）';
      } catch (e) {
        const el = $('textPaperBody');
        if (el) el.textContent = '读取失败：' + e.message;
      }
    })();
  }

  // ── 阅读态（0.4.6）：点记录/资料先进只读页，右下角铅笔再进编辑 ───────
  let recordViewRaw = false;  // false=渲染 Markdown，true=原文
  let recordViewId = '';
  let recordViewKind = 'record';

  function mdInline(s) {
    let x = esc(String(s || ''));
    x = x.replace(/`([^`]+)`/g, '<code>$1</code>');
    x = x.replace(/\*\*([^*]+)\*\*/g, '<strong>$1</strong>');
    x = x.replace(/(^|[^*])\*([^*\n]+)\*/g, '$1<em>$2</em>');
    x = x.replace(/\[([^\]]+)\]\((https?:[^)\s]+)\)/g, '<a href="$2" target="_blank" rel="noopener">$1</a>');
    return x;
  }

  /** 极简 Markdown → HTML：标题、列表、引用、代码块、行内样式；一行一段，保留换行语义 */
  function renderMd(text) {
    const lines = String(text || '').replace(/\r\n/g, '\n').split('\n');
    let out = '';
    let inCode = false;
    let codeBuf = [];
    let inList = false;
    const closeList = () => { if (inList) { out += '</ul>'; inList = false; } };
    for (let i = 0; i < lines.length; i++) {
      const ln = lines[i];
      if (/^\s*```/.test(ln)) {
        if (inCode) {
          out += '<pre><code>' + esc(codeBuf.join('\n')) + '</code></pre>';
          codeBuf = [];
          inCode = false;
        } else {
          closeList();
          inCode = true;
        }
        continue;
      }
      if (inCode) { codeBuf.push(ln); continue; }
      if (!ln.trim()) { closeList(); out += '<div class="md-gap"></div>'; continue; }
      const h = /^(#{1,4})\s+(.*)$/.exec(ln);
      if (h) {
        closeList();
        const lv = h[1].length;
        out += '<h' + (lv + 2) + ' class="md-h">' + mdInline(h[2]) + '</h' + (lv + 2) + '>';
        continue;
      }
      if (/^\s*([-*+]|\d+\.)\s+/.test(ln)) {
        if (!inList) { out += '<ul>'; inList = true; }
        out += '<li>' + mdInline(ln.replace(/^\s*([-*+]|\d+\.)\s+/, '')) + '</li>';
        continue;
      }
      if (/^\s*>\s?/.test(ln)) {
        closeList();
        out += '<blockquote>' + mdInline(ln.replace(/^\s*>\s?/, '')) + '</blockquote>';
        continue;
      }
      closeList();
      out += '<p class="md-p">' + mdInline(ln) + '</p>';
    }
    if (inCode) out += '<pre><code>' + esc(codeBuf.join('\n')) + '</code></pre>';
    closeList();
    return out;
  }

  function readerChips(items) {
    return '<div class="reader-chips">' + items.join('') + '</div>';
  }

  function readerToggleBtn() {
    return '<button class="editor-mode" data-act="record-view-mode" id="viewModeBtn">' +
      (recordViewRaw ? '原文' : '渲染') + '</button>';
  }

  function openRecordView(id) {
    const r = (db.records || []).find((x) => x.id === id);
    if (!r) return;
    recordViewId = r.id;
    recordViewKind = 'record';
    const content = String(r.content || '');
    const title = String(r.title || '').trim();
    const cat = String(r.category || '').trim();
    const paperName = r.paperName || ((r.paperId && (db.filesCache.find((f) => f.id === r.paperId) || {}).name) || '');
    const stamp = r.updatedAt || r.createdAt;
    const histN = Array.isArray(r.history) ? r.history.length : 0;
    const hasMd = /(^|\n)(#{1,4}\s|[-*+]\s|\d+\.\s|>\s|```)|`|\*\*/m.test(content);
    openModal(
      '<div class="editor-head">' +
      '<button class="editor-back" data-act="close-modal" title="返回">' + icon('back') + '</button>' +
      '<span class="editor-head-title">记录</span>' +
      (hasMd ? readerToggleBtn() : '<span class="editor-save"></span>') +
      '<button class="editor-more" data-act="view-more-record" data-id="' + esc(r.id) + '" title="更多">' + icon('more') + '</button>' +
      '</div>' +
      '<div class="reader-meta">' + esc(fmtRecordTime(stamp)) + (histN ? ' · 编辑 ' + histN + ' 次' : '') + '</div>' +
      readerChips([
        '<span class="chip-btn">分类<i>' + esc(cat || '未分类') + '</i></span>',
        '<span class="chip-btn">资料<i>' + esc(paperName || '未关联') + '</i></span>',
      ]) +
      '<div class="reader-scroll" id="readerScroll">' +
      (title ? '<h1 class="reader-title">' + esc(title) + '</h1>' : '') +
      '<div class="reader-body" id="readerBody">' +
      (content ? (recordViewRaw ? '<pre class="reader-pre">' + esc(content) + '</pre>' : '<div class="reader-md">' + renderMd(content) + '</div>')
        : '<p class="reader-empty">这条记录还没有正文。</p>') +
      '</div></div>' +
      '<button class="fab" data-act="view-edit-record" data-id="' + esc(r.id) + '" title="编辑">' + icon('pencil') + '</button>',
      { full: true }
    );
  }

  function openPaperView(id) {
    const f = db.filesCache.find((x) => x.id === id);
    if (!f) return;
    recordViewId = f.id;
    recordViewKind = 'paper';
    const cat = f.category || '待分类';
    openModal(
      '<div class="editor-head">' +
      '<button class="editor-back" data-act="close-modal" title="返回">' + icon('back') + '</button>' +
      '<span class="editor-head-title">资料</span>' +
      readerToggleBtn() +
      '<button class="editor-more" data-act="view-more-paper" data-id="' + esc(f.id) + '" title="更多">' + icon('more') + '</button>' +
      '</div>' +
      '<div class="reader-meta">' + esc(fmtRecordTime(f.updatedAt || f.createdAt)) + ' · ' + esc(fmtSize(f.size)) + '</div>' +
      readerChips(['<span class="chip-btn">分类<i>' + esc(cat) + '</i></span>']) +
      '<div class="reader-scroll"><h1 class="reader-title">' + esc(f.name) + '</h1>' +
      '<div class="reader-body" id="paperViewBody"><p class="reader-empty">正在读取…</p></div></div>' +
      '<button class="fab" data-act="view-edit-paper" data-id="' + esc(f.id) + '" title="编辑">' + icon('pencil') + '</button>',
      { full: true }
    );
    (async () => {
      try {
        let body = '';
        const rec = await localGet(f.id);
        if (rec && rec.blob) body = await rec.blob.text();
        else {
          const url = await fileUrl(f);
          if (!url) throw new Error('本机文件不存在');
          const res = await fetch(url);
          if (!res.ok) throw new Error('HTTP ' + res.status);
          body = await res.text();
        }
        const el = $('paperViewBody');
        if (el) {
          el.innerHTML = recordViewRaw
            ? '<pre class="reader-pre">' + esc(body) + '</pre>'
            : '<div class="reader-md">' + renderMd(body) + '</div>';
        }
      } catch (e) {
        const el = $('paperViewBody');
        if (el) el.innerHTML = '<p class="reader-empty">读取正文失败：' + esc(e.message) + '</p>';
      }
    })();
  }

  /** 阅读页右上“更多”：编辑 / 历史 / 删除 */
  function openReaderMenu(kind, id) {
    const isRecord = kind === 'record';
    const rec = isRecord ? (db.records || []).find((x) => x.id === id) : null;
    const hasHist = !!(rec && Array.isArray(rec.history) && rec.history.length);
    showPicker('<div class="picker-head"><b>操作</b>' +
      '<button class="icon-btn" data-act="close-picker" title="关闭">' + icon('close') + '</button></div>' +
      '<div class="picker-body">' +
      '<button class="pick-row" data-act="' + (isRecord ? 'view-edit-record' : 'view-edit-paper') + '" data-id="' + esc(id) + '">' + icon('pencil') + '编辑</button>' +
      (isRecord ? '' : '<button class="pick-row" data-act="open-external" data-id="' + esc(id) + '">' + icon('swap') + '用其他应用打开</button>') +
      (isRecord ? '' : '<button class="pick-row" data-act="view-file" data-id="' + esc(id) + '">' + icon('eye') + '在应用内预览</button>') +
      (hasHist ? '<button class="pick-row" data-act="record-history" data-id="' + esc(id) + '">' + icon('refresh') + '编辑历史</button>' : '') +
      '<button class="pick-row danger" data-act="' + (isRecord ? 'delete-record' : 'delete-file') + '" data-id="' + esc(id) + '">' + icon('trash') + '删除</button>' +
      '</div>');
  }

  // ── 分类筛选面板（0.4.6）：顶栏只放常用分类，"更多"里搜索 / 新建 ───────
  let filterSheetKind = 'record';

  function catFilterChips(q) {
    const cur = filterSheetKind === 'record' ? recordFilter : fileCategory;
    let cats = categoryNames();
    const counts = {};
    if (filterSheetKind === 'record') {
      (db.records || []).forEach((r) => { const c = String(r.category || '').trim() || '未分类'; counts[c] = (counts[c] || 0) + 1; });
      if (counts['未分类']) cats = cats.concat(['未分类']);
    } else {
      db.filesCache.forEach((f) => { const c = normalizeCategory(f.category) || '待分类'; counts[c] = (counts[c] || 0) + 1; });
    }
    cats = cats.slice().sort((a, b) => (counts[b] || 0) - (counts[a] || 0));
    const totalN = filterSheetKind === 'record' ? (db.records || []).length : db.filesCache.length;
    const ql = String(q || '').trim().toLowerCase();
    let chips = '<button type="button" class="chip ' + (!cur ? 'on' : '') + '" data-act="filter-cat" data-cat="">全部' +
      (totalN ? ' <em>' + totalN + '</em>' : '') + '</button>';
    let hit = 0;
    cats.forEach((c) => {
      if (ql && c.toLowerCase().indexOf(ql) < 0) return;
      hit++;
      chips += '<button type="button" class="chip ' + (cur === c ? 'on' : '') + '" data-act="filter-cat" data-cat="' + esc(c) + '">' +
        esc(c) + (counts[c] ? ' <em>' + counts[c] + '</em>' : '') + '</button>';
    });
    if (!hit && ql) chips += '<div class="hint tiny">没有匹配的分类，可在下面新建</div>';
    return chips;
  }

  function openCatFilterSheet(kind) {
    filterSheetKind = kind;
    showPicker('<div class="picker-head"><b>全部分类</b>' +
      '<button class="icon-btn" data-act="close-picker" title="关闭">' + icon('close') + '</button></div>' +
      '<div class="picker-body"><label class="explorer-search">' + icon('search') +
      '<input id="catFilterSearch" class="text" autocomplete="off" placeholder="搜索分类">' +
      '</label><div class="chip-bar wrap" id="catFilterChips">' + catFilterChips('') + '</div>' +
      '<div class="picker-new"><input id="catFilterNew" class="text" maxlength="20" autocomplete="off" placeholder="新建分类">' +
      '<button class="btn primary small" data-act="filter-cat-create">' + icon('plus') + '新建</button></div>' +
      '<div class="hint tiny">常用分类按条数排到前面，也能搜索或新建</div></div>');
  }

  function pickFilterCat(cat) {
    if (filterSheetKind === 'record') { recordFilter = cat || ''; }
    else { fileCategory = cat || ''; }
    closePicker();
    if (filterSheetKind === 'record') renderRecords();
    else renderFiles();
  }

  function createFilterCat() {
    const input = $('catFilterNew');
    const name = normalizeCategory(input && input.value);
    if (!name) { toast('先输入分类名称'); if (input) input.focus(); return; }
    if (name === '待分类') { toast('“待分类”是默认分类，不能新建'); return; }
    ensureCategory(name);
    save();
    pickFilterCat(name);
    toast('分类已创建并切换：' + name);
  }

  function renderFiles() {
    if (fileTrashMode) { renderTrash(); return; }
    const cats = materialCategories();
    if (fileCategory && cats.indexOf(fileCategory) < 0) fileCategory = '';
    const q = fileQuery.trim().toLowerCase();
    let list = db.filesCache.map(fileView);
    if (fileCategory) list = list.filter((f) => f.category === fileCategory);
    if (q) {
      list = list.filter((f) => [f.name, f.code, f.category, (f.tags || []).join(' '), f.note]
        .join(' ').toLowerCase().includes(q));
    }

    let html = '<div class="top"><h1>资料<span class="sub">' + db.filesCache.length + ' 份</span></h1>' +
      '<button class="btn ghost small" data-act="open-board-placeholder">' + icon('palette') + '画板</button>' +
      '<button class="icon-btn" data-act="sync-files" title="刷新">' + icon('refresh') + '</button>' +
      '<button class="btn ghost small" data-act="manage-categories">' + icon('tag') + '分类管理</button></div>';

    const fcounts = {};
    db.filesCache.forEach((f) => { const c = normalizeCategory(f.category) || '待分类'; fcounts[c] = (fcounts[c] || 0) + 1; });
    let fshown = cats.slice().sort((a, b) => (fcounts[b] || 0) - (fcounts[a] || 0)).slice(0, 4);
    if (fileCategory && fshown.indexOf(fileCategory) < 0) fshown = fshown.slice(0, 3).concat([fileCategory]);
    const frest = cats.filter((c) => fshown.indexOf(c) < 0).length;
    html += '<div class="cat-bar"><button class="chip ' + (!fileCategory ? 'on' : '') + '" data-act="paper-cat" data-cat="">全部</button>';
    fshown.forEach((c) => {
      html += '<button class="chip ' + (fileCategory === c ? 'on' : '') + '" data-act="paper-cat" data-cat="' + esc(c) + '">' + esc(c) + '</button>';
    });
    html += '<button class="chip more" data-act="paper-more-cats">更多' + (frest ? ' <em>' + frest + '</em>' : '') + '</button>';
    html += '</div>';

    html += '<div class="explorer-toolbar"><label class="explorer-search">' + icon('search') +
      '<input id="fileSearch" class="text" placeholder="搜索资料" value="' + esc(fileQuery) + '"></label>' +
      '</div>' +
      (QB.hasNative() ? '' : '<div class="drop-hint">也可以把文件拖到这里导入</div>');

    if (!list.length) {
      const empty = db.filesCache.length ? '没有匹配的资料' : '还没有资料';
      html += '<div class="empty"><h2>' + empty + '</h2><p>' +
        (db.filesCache.length ? '换个关键词或分类试试。' : '新建一份资料，上传 PDF / Word / 图片，或者直接写文本。') + '</p>' +
        (db.filesCache.length ? '' : '<button class="btn primary" data-act="new-paper">新建第一份资料</button>') + '</div>';
      view.innerHTML = html;
      view.insertAdjacentHTML('beforeend',
        '<button class="fab" data-act="new-paper" title="新建资料">' + icon('plus') + '</button>');
      return;
    }

    html += '<div class="paper-list">';
    list.forEach((f) => {
      const badge = fileBadge(f);
      const mine = !f.ownerId || !currentUser || f.ownerId === currentUser.id;
      html += '<div class="paper-row" data-act="' + (mine ? (isTextFile(f) ? 'view-paper' : 'file-view') : 'file-view') + '" data-id="' + esc(f.id) + '">' +
        '<span class="ftype ' + badge.cls + '">' + badge.label + '</span>' +
        '<div class="paper-main"><div class="paper-name">' + esc(f.name) + '</div>' +
        '<div class="paper-sub">' + esc(f.category || '待分类') + ' · ' + esc(fmtDate(f.updatedAt)) + ' · ' + esc(fmtSize(f.size)) + '</div></div>' +
        '<button class="card-more" data-act="card-menu-toggle" title="更多">' + icon('more') + '</button>' +
        '<div class="card-menu hidden">' +
        '<button data-act="view-file" data-id="' + esc(f.id) + '">' + icon('eye') + '查看内容</button>' +
        '<button data-act="open-external" data-id="' + esc(f.id) + '">' + icon('swap') + '用其他应用打开</button>' +
        (mine ? '<button data-act="edit-paper" data-id="' + esc(f.id) + '">' + icon('pencil') + '编辑</button>' +
          '<button class="danger" data-act="delete-file" data-id="' + esc(f.id) + '">' + icon('trash') + '删除</button>' : '') +
        '</div></div>';
    });
    html += '</div><div class="explorer-status">共 ' + list.length + ' 份</div>';
    view.innerHTML = html;
    view.insertAdjacentHTML('beforeend',
      '<button class="fab" data-act="new-paper" title="新建资料">' + icon('plus') + '</button>');
  }

  // 垃圾站：资料和记录共用一处，删掉先放这里，30 天后自动清掉
  const TRASH_KEEP_DAYS = 30;
  function trashLeftDays(item) {
    const t = Date.parse(item && item.trashedAt || '');
    if (!t) return TRASH_KEEP_DAYS;
    return Math.max(0, TRASH_KEEP_DAYS - Math.floor((Date.now() - t) / 86400000));
  }
  function pruneTrash() {
    const now = Date.now();
    const keep = [];
    const gone = [];
    (db.trashCache || []).forEach((x) => {
      const t = Date.parse(x && x.trashedAt || '');
      if (!t || now - t <= TRASH_KEEP_DAYS * 86400000) keep.push(x);
      else gone.push(x);
    });
    db.trashCache = keep;
    // 过期项目对应的文件也要真删，不然 trash/ 会一直涨
    if (docsNative()) {
      gone.forEach((x) => {
        if (x.kind !== 'record' && x.fileName) {
          try { Native.purgeDoc(x.fileName); } catch (e) {}
        }
      });
    }
    return gone.length;
  }

  function renderTrash() {
    const list = (db.trashCache || []).slice()
      .sort((a, b) => String(b.trashedAt || '').localeCompare(String(a.trashedAt || '')));
    const back = trashReturnTab === 'me' ? '我的' : (trashReturnTab === 'records' ? '记录' : '资料');
    let html = '<div class="top explorer-top"><h1>垃圾站<span class="sub">' + list.length +
      ' 个项目 · 保留 ' + TRASH_KEEP_DAYS + ' 天</span></h1>' +
      '<button class="btn ghost small" data-act="close-trash">返回' + back + '</button></div>';
    if (!list.length) {
      html += '<div class="explorer-empty"><div>垃圾站为空</div>' +
        '<div class="hint">删掉的资料和记录都会先放这里，' + TRASH_KEEP_DAYS + ' 天内可以还原，到期自动清掉</div></div>';
      view.innerHTML = html;
      return;
    }
    html += '<div class="explorer-table">' +
      '<div class="explorer-head trash-head"><span>名称</span><span class="col-date">删除日期</span><span class="col-actions">操作</span></div>';
    list.forEach((x) => {
      const isRec = x.kind === 'record';
      const badge = isRec ? { cls: 'rec', label: '记录' } : fileBadge(x);
      const name = isRec
        ? (String(x.title || '').trim() || recordSnippet(x.content) || '无标题记录')
        : String(x.name || '');
      const sub = isRec
        ? (String(x.content || '').replace(/\s+/g, ' ').trim().slice(0, 40) || '空记录')
        : (x.code || '');
      const left = trashLeftDays(x);
      html += '<div class="file-row trash-row">' +
        '<span class="ftype ' + badge.cls + '">' + badge.label + '</span>' +
        '<div class="file-primary"><div class="file-name">' + esc(name) + '</div>' +
        '<div class="file-sub">' + esc(sub) + '</div></div>' +
        '<span class="file-date">' + esc(fmtDate(x.trashedAt)) +
        '<i class="trash-left' + (left <= 3 ? ' warn' : '') + '">剩 ' + left + ' 天</i></span>' +
        '<div class="trash-actions"><button class="btn small" data-act="restore-file" data-id="' + esc(x.id) + '">' + icon('swap') + '还原</button>' +
        '<button class="btn danger small" data-act="purge-file" data-id="' + esc(x.id) + '">' + icon('trash') + '彻底删除</button></div></div>';
    });
    html += '</div>';
    view.innerHTML = html;
  }

  function openFileDetail(id) {
    const raw = db.filesCache.find((f) => f.id === id);
    if (!raw) return;
    const f = fileView(raw);
    const mine = !f.ownerId || !currentUser || f.ownerId === currentUser.id;
    const peers = db.filesCache.filter((x) => x.id !== id && x.category === f.category).slice(0, 8);
    const related = peers.length
      ? '<div class="related-index"><div class="label">相关资料</div><div class="related-list">' +
        peers.map((x) => '<button class="related-row" data-act="file-view" data-id="' + x.id + '"><span>' + esc(x.code) + '</span>' + esc(x.name) + '</button>').join('') +
        '</div></div>'
      : '';
    let preview = '';
    const ext = (f.ext || '').toLowerCase();
    if (['.png', '.jpg', '.jpeg', '.webp', '.gif'].indexOf(ext) >= 0) {
      preview = '<div class="file-preview-box" id="filePreviewBox"><div class="sub">正在读取…</div></div>';
    }
    openModal('<div class="detail-head"><h3>' + esc(f.code) + ' · ' + esc(f.name) + '</h3>' +
      '<button class="icon-btn" data-act="close-modal" title="关闭">' + icon('close') + '</button></div>' +
      '<div class="sub">' + extLabel(f) + ' · ' + fmtSize(f.size) + ' · v' + (f.version || 1) +
      ' · ' + fmtDate(f.updatedAt) + (!mine ? ' · 共享文件' : '') + (f._pending ? ' · 有本地未上传的修改' : '') + '</div>' +
      preview +
      (f.note ? '<div class="browse-answer" style="margin-top:10px"><div class="label">备注</div><div class="body">' + esc(f.note) + '</div></div>' : '') +
      related +
      '<div class="actions" style="margin-top:12px">' +
      '<button class="btn primary" data-act="view-file" data-id="' + f.id + '">' + icon('eye') + '打开</button>' +
      (f.marked ? '<button class="btn" data-act="open-marked" data-id="' + f.id + '">' + icon('eye') + '打开批注版</button>' : '') +
      (mine ? '<button class="btn" data-act="edit-paper" data-id="' + f.id + '">' + icon('pencil') + '编辑</button>' +
      '<button class="btn small" data-act="replace-file" data-id="' + f.id + '">' + icon('swap') + '替换</button>' +
      '<button class="btn danger small" data-act="delete-file" data-id="' + f.id + '">' + icon('trash') + '删除</button></div>' : '</div>') +
      (mine ? '<details class="edit-box"><summary>属性</summary>' +
      '<input class="text" id="feName" value="' + esc(f.name) + '" placeholder="文件名">' +
      '<input class="text" id="feCat" value="' + esc(f.category || '') + '" list="feCatList" placeholder="分类（可选）">' +
      '<datalist id="feCatList">' + categoryNames().map((c) => '<option value="' + esc(c) + '"></option>').join('') + '</datalist>' +
      '<textarea class="text" id="feNote" rows="3" placeholder="备注">' + esc(f.note || '') + '</textarea>' +
      '<div class="actions"><button class="btn primary" data-act="push-file-edit" data-id="' + f.id + '">保存修改</button></div></details>' : ''));
    if (preview) {
      (async () => {
        const url = await fileUrl(f);
        const box = $('filePreviewBox');
        if (!box) return;
        box.innerHTML = url
          ? '<img class="file-preview" src="' + esc(url) + '" alt="' + esc(f.name) + '">'
          : '<div class="sub">文件不在本机了</div>';
      })();
    }
  }

  function readFileEditForm() {
    return {
      name: ($('feName') && $('feName').value || '').trim(),
      category: ($('feCat') && $('feCat').value || '').trim(),
      note: ($('feNote') && $('feNote').value || '').trim(),
    };
  }

  function isImageUpload(file) {
    return !!(file && file.type && /^image\//.test(file.type));
  }

  function askUploadMode(files) {
    const images = files.filter(isImageUpload);
    return new Promise((resolve) => {
      uploadModeResolve = resolve;
      openModal('<h3>上传图片</h3>' +
        '<div class="sub">' + images.length + ' 张图片</div>' +
        '<label class="upload-raw"><input type="checkbox" id="rawUpload">' +
        '<span><b>上传原图（不压缩）</b></span></label>' +
        '<div class="hint">默认会把超过 700KB 的图片压到最长边 2000px、约 1.2MB 以内；勾选则保留原图。</div>' +
        '<div class="actions"><button class="btn" data-act="upload-mode-cancel">' + icon('close') + '取消</button>' +
        '<button class="btn primary" data-act="upload-mode-ok">' + icon('upload') + '开始上传</button></div>');
    });
  }

  // 上传前压缩图片：只处理照片/截图，PDF 与 docx 本身已是压缩容器，不动
  async function compressImageForUpload(file) {
    const info = { file, before: file ? file.size : 0, after: file ? file.size : 0, changed: false };
    if (!file || !file.type || !/^image\//.test(file.type)) return info;
    if (/^image\/(gif|svg\+xml)$/.test(file.type)) return info;
    if (file.size <= 700 * 1024) return info;
    try {
      const bitmap = await new Promise((resolve, reject) => {
        const img = new Image();
        const url = URL.createObjectURL(file);
        img.onload = () => { URL.revokeObjectURL(url); resolve(img); };
        img.onerror = () => { URL.revokeObjectURL(url); reject(new Error('图片解码失败')); };
        img.src = url;
      });
      const maxSide = 2000;
      const scale = Math.min(1, maxSide / Math.max(bitmap.naturalWidth, bitmap.naturalHeight));
      const w = Math.max(1, Math.round(bitmap.naturalWidth * scale));
      const h = Math.max(1, Math.round(bitmap.naturalHeight * scale));
      const canvas = document.createElement('canvas');
      canvas.width = w; canvas.height = h;
      const ctx = canvas.getContext('2d');
      ctx.fillStyle = '#fff'; ctx.fillRect(0, 0, w, h);
      ctx.drawImage(bitmap, 0, 0, w, h);
      let quality = 0.85;
      let blob = null;
      for (let i = 0; i < 3; i++) {
        blob = await new Promise((resolve) => canvas.toBlob((b) => resolve(b), 'image/jpeg', quality));
        if (!blob) break;
        if (blob.size <= 1.2 * 1024 * 1024 || quality <= 0.62) break;
        quality -= 0.1;
      }
      if (!blob) return info;
      if (blob.size >= file.size * 0.92 && scale === 1 && file.type === 'image/jpeg') return info;
      const base = file.name.replace(/\.(png|jpg|jpeg|webp|bmp|heic|heif)$/i, '') || '图片';
      const out = new File([blob], base + '.jpg', { type: 'image/jpeg', lastModified: Date.now() });
      info.file = out;
      info.after = out.size;
      info.changed = out.size < file.size;
      return info.changed ? info : { file, before: file.size, after: file.size, changed: false };
    } catch (e) {
      return info;
    }
  }

  function nextLocalCode() {
    let max = 0;
    (db.filesCache || []).concat(db.trashCache || []).forEach((f) => {
      const n = Number(String(f.code || '').replace(/\D/g, '')) || 0;
      if (n > max) max = n;
    });
    return 'F' + String(max + 1).padStart(4, '0');
  }

  function nextLocalNo() {
    let max = 0;
    (db.filesCache || []).concat(db.trashCache || []).forEach((f) => {
      const n = Number(f.no) || 0;
      if (n > max) max = n;
    });
    return max + 1;
  }

  function localExt(name) {
    const m = /\.([a-z0-9]+)$/i.exec(String(name || ''));
    return m ? '.' + m[1].toLowerCase() : '';
  }

  async function saveLocalFile(file, opts) {
    opts = opts || {};
    const ext = localExt(opts.presetName || file.name) || localExt(file.name);
    if (!ext) throw new Error('文件没有扩展名');
    const allowed = ['.pdf', '.doc', '.docx', '.png', '.jpg', '.jpeg', '.webp', '.gif', '.txt', '.md'];
    if (allowed.indexOf(ext) < 0) throw new Error('不支持 ' + ext);
    const old = opts.replaceId ? (db.filesCache || []).find((x) => x.id === opts.replaceId) : null;
    const id = old ? old.id : uid();
    const now = new Date().toISOString();
    const name = opts.presetName || (old ? old.name : file.name);
    let stored = null;
    if (docsNative()) {
      // 直接写成 docs/ 下的真文件，库里只记它的名字和大小
      stored = await writeDocFile(id, name, ext, file);
      if (old && old.fileName && old.fileName !== stored.fileName) {
        try { Native.trashDoc(old.fileName); Native.purgeDoc(old.fileName); } catch (e) {}
      }
    } else {
      await idbPut({ id, blob: file });
    }
    if (old?._url) { try { URL.revokeObjectURL(old._url); } catch (e) {} liveBlobUrls.delete(old._url); }
    const meta = old || {
      id: id,
      no: nextLocalNo(),
      code: nextLocalCode(),
      createdAt: now,
      ownerId: 'local',
      visibility: 'private',
    };
    meta.name = name;
    meta.ext = ext;
    meta.mime = file.type || '';
    meta.size = stored ? stored.size : file.size;
    meta.category = opts.presetCategory || (old ? old.category : '') || '待分类';
    ensureCategory(meta.category);
    meta.tags = old && Array.isArray(old.tags) ? old.tags : [];
    meta.note = opts.note != null ? opts.note : (old ? (old.note || '') : '');
    meta.version = old ? (Number(old.version) || 1) + 1 : 1;
    meta.updatedAt = now;
    meta.__local = true;
    meta._url = blobUrlFor(file);
    meta._missing = false;
    if (stored) {
      meta.fileName = stored.fileName;
      meta.mtime = stored.mtime;
      blobCache.set(id, { blob: file, key: stored.fileName + ':' + stored.size + ':' + stored.mtime });
    }
    if (!old) db.filesCache.push(meta);
    delete db.fileEdits[id];
    save();
    logLine('I', (old ? '替换资料 ' : '导入资料 ') + name + ext + ' · ' + fmtSize(meta.size) +
      (stored ? (' · 存为 ' + stored.fileName) : ' · 网页库存'));
    lanHostMirrorFile(meta, file);
    return meta;
  }

  async function uploadFile(file, replaceId, presetCategory, deferSync, rawUpload, presetName, presetNote) {
    if (!file) return false;
    let f = file;
    let savedMsg = rawUpload ? ' · 原图上传' : '';
    if (!rawUpload) {
      try {
        const c = await compressImageForUpload(file);
        if (c.changed) {
          f = c.file;
          savedMsg = ' · 已压缩 ' + fmtSize(c.before) + ' → ' + fmtSize(c.after);
        }
      } catch (e) {}
    }
    if (f.size > MAX_FILE_BYTES) { toast(f.name + ' 超过 ' + MAX_FILE_LABEL); return false; }
    toast('正在保存到本机…');
    try {
      const old = replaceId ? db.filesCache.find((x) => x.id === replaceId) : null;
      await saveLocalFile(f, {
        replaceId: old ? old.id : null,
        presetCategory: presetCategory,
        presetName: presetName,
        note: presetNote,
      });
      toast((replaceId ? '已替换，版本 +1' : '已保存到本机') + savedMsg);
      replaceFileId = null;
      clearDraft();
      closeModal();
      if (tab === 'files') renderFiles();
      return true;
    } catch (e) {
      logLine('W', '保存资料失败：' + f.name + ' · ' + ((e && e.message) || '未知错误'));
      toast('保存失败：' + e.message);
      return false;
    }
  }

  // ── 内置查看器：上下连续阅读 + 轻量侧栏批注 ───────────────
  function marksForPage(page) {
    if (!viewer) return [];
    const k = String(page || viewer.page || 1);
    if (!viewer.marks.pages[k]) viewer.marks.pages[k] = [];
    return viewer.marks.pages[k];
  }

  function viewerPageMarks() { return marksForPage(viewer ? viewer.page : 1); }

  function redrawPageMarks(page) {
    if (!viewer) return;
    const c = document.querySelector('#viewerPages .mark-canvas[data-page="' + page + '"]');
    if (!c) return;
    const ctx = c.getContext('2d');
    ctx.clearRect(0, 0, c.width, c.height);
    (viewer.marks.pages[String(page)] || []).forEach((o) => drawMarkObj(ctx, c.width, c.height, o));
  }

  function redrawMarks(page) {
    if (!viewer) return;
    if (page != null) { redrawPageMarks(page); return; }
    Array.prototype.forEach.call(document.querySelectorAll('#viewerPages .mark-canvas'), (c) => {
      redrawPageMarks(Number(c.getAttribute('data-page')));
    });
  }

  async function openViewer(id, opts) {
    const f = db.filesCache.find((x) => x.id === id);
    if (!f) return;
    // 冷启动时 IndexedDB 还没接上，先补一遍本机文件，否则会误报「文件不存在」
    if (f.__local && !(f._url && liveBlobUrls.has(f._url))) {
      await hydrateLocalFiles();
    }
    const extNow = (f.ext || '').toLowerCase();
    // Word 是能编辑的文档，默认交给外部应用（WPS 等）打开；
    // 想看只读预览时点菜单里的「查看内容」，会带 inApp 走应用内渲染
    if ((extNow === '.docx' || extNow === '.doc') && !(opts && opts.inApp)
        && docsNative()) {
      openExternalFile(f);
      return;
    }
    const marked = !!(opts && opts.marked && f.marked);
    const vf = marked ? Object.assign({}, f, {
      _marked: true,
      name: f.marked.name || f.name,
      ext: f.marked.ext || f.ext,
    }) : f;
    const ext = (vf.ext || '').toLowerCase();
    if (ext === '.txt' || ext === '.md') { openTextPaper(f); return; }
    let type = 'other';
    if (['.pdf'].includes(ext)) type = 'pdf';
    else if (['.png', '.jpg', '.jpeg', '.webp', '.gif'].includes(ext)) type = 'image';
    else if (['.docx'].includes(ext)) type = 'docx';
    if (!(await fileUrl(vf))) {
      toast('本机文件不存在，可能已被清理');
      return;
    }
    if (type === 'other') {
      toast('这种格式需要外部应用打开；PDF / 图片 / docx 可直接在资料库查看');
      openExternalFile(f);
      return;
    }
    const saved = marked ? {} : (db.fileMarks[id] || {});
    viewer = {
      fileId: id,
      file: vf,
      marked,
      type,
      page: 1,
      pageCount: 1,
      tool: '',
      annotating: false,
      penColor: '#c0483c',
      highColor: '#f0b429',
      showMarks: true,
      marks: { pages: JSON.parse(JSON.stringify(saved.pages || {})), note: saved.note || '' },
      drawing: null,
      pdf: null,
      observer: null,
      scrollHandler: null,
      selectionHandler: null,
      lastEditPage: 1,
      selectionText: '',
    };
    buildViewerShell();
    loadViewer();
  }

  function buildViewerShell() {
    const f = viewer.file;
    const readonly = viewer.marked;
    const canSave = !readonly && (!f.ownerId || !currentUser || f.ownerId === currentUser.id);
    const editable = !readonly;
    const drawable = editable && (viewer.type === 'pdf' || viewer.type === 'image');
    let side = '';
    if (editable) {
      side += '<button class="vside" id="annotBtn" data-act="viewer-panel" title="批注：点开画笔，再点收起，第三次退出"><span class="vside-ico">✎</span><span>批注</span></button>';
      if (drawable) {
        side += '<button class="vside" data-act="viewer-eye" id="eyeBtn"><span class="vside-ico">◉</span><span id="eyeLabel">标注</span></button>';
        side += '<button class="vside" data-act="viewer-undo"><span class="vside-ico">↶</span><span>撤销</span></button>';
      }
    }
    side = side ? '<div class="viewer-side">' + side + '</div>' : '';

    let panel = '';
    if (editable) {
      const tools = drawable
        ? '<div class="annot-tools">' +
          '<button class="vtool" data-act="vtool" data-tool="pen">画笔</button>' +
          '<button class="vtool" data-act="vtool" data-tool="high">高亮</button>' +
          '<button class="vtool" data-act="vtool" data-tool="text">文字</button>' +
          '<button class="vtool" data-act="vtool" data-tool="erase">橡皮</button></div>' +
          '<div class="annot-actions">' +
          '<button class="vtool" data-act="viewer-undo">撤销</button>' +
          '<button class="vtool" data-act="viewer-clear">清空本页</button>' +
          '<button class="vtool" data-act="viewer-clear-all">清空全部</button></div>' +
          '<div class="annot-list" id="annotList"></div>'
        : '<div class="annot-tip">长按正文选中文字</div>';
      panel = '<aside class="annot-panel hidden" id="annotPanel">' +
        '<div class="annot-head"><b>批注</b><button class="icon-btn" data-act="viewer-panel-close" title="收起面板，仍保持批注">✕</button></div>' +
        (drawable ? '<div class="annot-status"><span id="annotCount">0</span> 处笔迹</div>' : '<div class="annot-status">旁注</div>') +
        (drawable ? '<div class="annot-colors"><span>颜色</span>' +
          ['#c0483c', '#2f6fd0', '#2f7d4f', '#1d2a24', '#f0b429'].map((c) =>
            '<button class="vcolor" data-act="vcolor" data-color="' + c + '" style="--c:' + c + '" title="选择颜色 ' + c + '"></button>'
          ).join('') + '</div>' : '') +
        tools +
        '<div class="annot-note-label">' + (viewer.type === 'docx' ? '整份旁注' : '文字批注') + '</div>' +
        '<textarea id="vmNote" class="text" rows="3" placeholder="' + (viewer.type === 'docx' ? '写点说明或摘录…' : '写点文字批注…') + '">' + esc(viewer.marks.note || '') + '</textarea>' +
        '<button class="btn primary small" data-act="viewer-done" style="margin-top:8px">完成</button></aside>';
    }

    $('viewer').innerHTML =
      '<div class="viewer-bar"><button class="icon-btn" data-act="viewer-close">✕</button>' +
      '<div class="grow"><div class="viewer-title">' + esc(f.code || '') + ' · ' + esc(f.name) + '</div>' +
      '<div class="viewer-sub" id="viewerSub"></div></div>' +
      (canSave ? '<button class="btn primary small" data-act="viewer-upload">' + (viewer.type === 'docx' ? '保存旁注' : '保存副本') + '</button>' : '') +
      '<button class="icon-btn" data-act="viewer-more" title="更多">⋯</button></div>' +
      '<div class="viewer-main"><div class="viewer-stage" id="viewerStage"><div class="viewer-pages" id="viewerPages"></div></div>' +
      side + panel +
      '<div class="viewer-menu hidden" id="viewerMenu">' +
      '<button data-act="open-file" data-id="' + esc(f.id) + '">用其他应用打开</button>' +
      '<button data-act="viewer-detail" data-id="' + esc(f.id) + '">文件信息与替换</button>' +
      (viewer.marked ? '<button data-act="viewer-switch" data-id="' + esc(f.id) + '" data-to="original">查看原始文件</button>'
        : (f.marked ? '<button data-act="viewer-switch" data-id="' + esc(f.id) + '" data-to="marked">查看批注副本</button>' : '')) +
      '</div>' +
      (viewer.type === 'docx' && editable
        ? '<div class="docx-sel hidden" id="docxSel"><span id="docxSelText">已选中文字</span>' +
          '<button data-act="docx-copy">复制</button><button data-act="docx-note">加入旁注</button></div>'
        : '') +
      '</div>';
    $('viewer').classList.remove('hidden');
    refreshAnnotUI();
  }

  function updateViewerSub() {
    if (!viewer) return;
    const el = $('viewerSub');
    if (!el) return;
    if (viewer.marked) { el.textContent = '批注版 · 只读'; return; }
    if (viewer.type === 'pdf') el.textContent = '第 ' + viewer.page + ' / ' + viewer.pageCount + ' 页';
    else if (viewer.type === 'image') el.textContent = '图片';
    else el.textContent = '长按选中文字';
  }

  function refreshAnnotUI() {
    if (!viewer) return;
    const eye = $('eyeLabel');
    if (eye) eye.textContent = viewer.showMarks ? '标注' : '已隐藏';
    let total = 0;
    Object.keys(viewer.marks.pages).forEach((k) => { total += (viewer.marks.pages[k] || []).length; });
    const cnt = $('annotCount');
    if (cnt) cnt.textContent = String(total);
    $('viewer').classList.toggle('marks-hidden', !viewer.showMarks);
    $('viewer').classList.toggle('annotating', !!viewer.annotating && !viewer.marked);
    const side = $('annotBtn');
    if (side) {
      side.classList.toggle('on', !!viewer.annotating && !viewer.marked);
      const lbl = side.querySelector('span:last-child');
      if (lbl) lbl.textContent = viewer.annotating && !viewer.marked ? '批注中' : '批注';
    }
    const color = viewer.tool === 'high' ? viewer.highColor : viewer.penColor;
    Array.prototype.forEach.call(document.querySelectorAll('#viewer .vcolor'), (b) => {
      b.classList.toggle('on', b.getAttribute('data-color') === color);
    });
    Array.prototype.forEach.call(document.querySelectorAll('#viewer .vtool[data-tool]'), (b) => {
      b.classList.toggle('on', b.getAttribute('data-tool') === viewer.tool);
    });
    renderAnnotList();
    updateViewerSub();
  }

  function renderAnnotList() {
    const box = $('annotList');
    if (!box || !viewer) return;
    const rows = Object.keys(viewer.marks.pages)
      .map((k) => ({ page: Number(k), n: (viewer.marks.pages[k] || []).length }))
      .filter((x) => x.n > 0)
      .sort((a, b) => a.page - b.page);
    box.innerHTML = rows.length
      ? rows.map((x) => '<button class="annot-item" data-act="goto-page" data-page="' + x.page + '"><span>第 ' + x.page + ' 页</span><em>' + x.n + ' 处</em></button>').join('')
      : '<div class="annot-empty">还没有笔迹。选「画笔 / 高亮」后在页面里写。</div>';
  }

  function toggleViewerPanel(force) {
    if (!viewer) return;
    const panel = $('annotPanel');
    if (!panel) return;
    const open = !panel.classList.contains('hidden');
    if (typeof force === 'boolean') {
      panel.classList.toggle('hidden', !force);
      if (force && !viewer.marked) {
        viewer.annotating = true;
        viewer.tool = viewer.tool || 'pen';
        viewer.showMarks = true;
      }
    } else if (!open) {
      // 高亮但面板已收起：再点一次就是退出批注
      if (viewer.annotating && !viewer.marked) { exitAnnotation(); return; }
      // 当前没有展开：第一次打开并直接进入画笔
      if (viewer.marked) return;
      panel.classList.remove('hidden');
      viewer.annotating = true;
      viewer.tool = viewer.tool || 'pen';
      viewer.showMarks = true;
      toast(viewer.tool === 'pen' ? '批注已开启：画笔' : '继续批注：' + (viewer.tool === 'high' ? '高亮' : viewer.tool === 'text' ? '文字' : '橡皮'));
    } else if (viewer.annotating) {
      // 展开且正在批注：先收起面板，保持高亮和画笔，仍然可以继续写
      panel.classList.add('hidden');
      toast('批注面板已收起，仍可继续写；再点「批注中」退出');
    } else {
      panel.classList.add('hidden');
    }
    refreshAnnotUI();
  }

  function collapseViewerPanel() {
    if (!viewer) return;
    const panel = $('annotPanel');
    if (panel) panel.classList.add('hidden');
    // 关闭面板不等于退出批注：按钮继续高亮，当前笔迹继续生效
    refreshAnnotUI();
  }

  function exitAnnotation() {
    if (!viewer) return;
    viewer.drawing = null;
    viewer.annotating = false;
    viewer.tool = '';
    const panel = $('annotPanel');
    if (panel) panel.classList.add('hidden');
    refreshAnnotUI();
    toast('已退出批注');
  }

  function toggleViewerMarks() {
    if (!viewer) return;
    viewer.showMarks = !viewer.showMarks;
    if (!viewer.showMarks) { viewer.annotating = false; viewer.tool = ''; }
    refreshAnnotUI();
    toast(viewer.showMarks ? '已显示批注' : '已隐藏批注，原件内容不受影响');
  }

  function setViewerColor(color) {
    if (!viewer || viewer.marked || !color) return;
    if (viewer.tool === 'high') viewer.highColor = color;
    else viewer.penColor = color;
    if (viewer.tool === 'text') viewer.penColor = color;
    refreshAnnotUI();
  }

  function setViewerTool(tool) {
    if (!viewer || viewer.marked) return;
    viewer.tool = tool;
    viewer.annotating = !!tool;
    if (tool && !viewer.showMarks) viewer.showMarks = true;
    refreshAnnotUI();
    if (tool) toast(tool === 'pen' ? '画笔：直接在页面上写' : tool === 'high' ? '高亮：划重点' : tool === 'text' ? '文字：点页面输入' : '橡皮：点笔迹删除');
  }

  function onViewerScroll() {
    if (!viewer || viewer.type !== 'pdf') return;
    const stage = $('viewerStage');
    if (!stage) return;
    const at = stage.scrollTop + stage.clientHeight * 0.35;
    let cur = viewer.page;
    Array.prototype.forEach.call(stage.querySelectorAll('.pdf-page'), (s) => {
      if (s.offsetTop <= at) cur = Number(s.getAttribute('data-page'));
    });
    if (cur !== viewer.page) { viewer.page = cur; updateViewerSub(); }
  }

  function goToPage(n) {
    if (!viewer) return;
    const shell = document.querySelector('#viewerPages .pdf-page[data-page="' + n + '"]');
    const stage = $('viewerStage');
    if (!shell || !stage) return;
    stage.scrollTo({ top: Math.max(0, shell.offsetTop - 12), behavior: 'smooth' });
    viewer.page = Number(n);
    updateViewerSub();
  }

  async function loadViewer() {
    const f = viewer.file;
    const pages = $('viewerPages');
    try {
      if (viewer.type === 'image') {
        await loadImageViewer(f, pages);
      } else if (viewer.type === 'pdf') {
        await loadPdfViewer(f, pages);
      } else if (viewer.type === 'docx') {
        await loadDocxViewer(f, pages);
      }
    } catch (e) {
      if (pages) pages.innerHTML = '<div class="viewer-error">打不开这个文件：' + esc(e.message) + '</div>';
    }
    updateViewerSub();
  }

  async function loadPdfViewer(f, pages) {
    if (!window.pdfjsLib) throw new Error('PDF 组件没加载');
    pdfjsLib.GlobalWorkerOptions.workerSrc = 'js/vendor/pdf.worker.min.js';
    pages.innerHTML = '<div class="viewer-loading">正在打开 PDF…</div>';
    const srcBlob = await fileBlob(f);
    if (!srcBlob) throw new Error('文件不在本机了');
    const buf = await srcBlob.arrayBuffer();
    viewer.pdf = await pdfjsLib.getDocument({ data: new Uint8Array(buf) }).promise;
    viewer.pageCount = viewer.pdf.numPages;
    const first = await viewer.pdf.getPage(1);
    const vp1 = first.getViewport({ scale: 1 });
    let html = '';
    for (let i = 1; i <= viewer.pageCount; i++) {
      html += '<div class="pdf-page page-wrap" data-page="' + i + '" style="aspect-ratio:' + vp1.width + ' / ' + vp1.height + '">' +
        '<canvas class="base-canvas"></canvas><canvas class="mark-canvas" data-page="' + i + '"></canvas>' +
        '<span class="page-no">' + i + '</span></div>';
    }
    pages.innerHTML = html;
    const stage = $('viewerStage');
    viewer.observer = new IntersectionObserver((entries) => {
      entries.forEach((entry) => {
        const shell = entry.target;
        if (entry.isIntersecting) renderPdfPageAt(Number(shell.getAttribute('data-page')), shell);
        else unloadPdfPage(shell);
      });
    }, { root: stage, rootMargin: '1000px 0px' });
    Array.prototype.forEach.call(pages.querySelectorAll('.pdf-page'), (s) => viewer.observer.observe(s));
    viewer.scrollHandler = onViewerScroll;
    stage.addEventListener('scroll', viewer.scrollHandler, { passive: true });
    await renderPdfPageAt(1);
  }

  function unloadPdfPage(shell) {
    if (!viewer || viewer.drawing || !shell || shell.dataset.rendered !== '1') return;
    const base = shell.querySelector('.base-canvas');
    const mark = shell.querySelector('.mark-canvas');
    if (base) { base.width = 1; base.height = 1; }
    if (mark) { mark.width = 1; mark.height = 1; }
    shell.dataset.rendered = '';
    shell.classList.remove('rendered');
  }

  async function renderPdfPageAt(n, shell) {
    if (!viewer || !viewer.pdf) return;
    shell = shell || document.querySelector('#viewerPages .pdf-page[data-page="' + n + '"]');
    if (!shell || shell.dataset.rendered === '1' || shell.dataset.rendering === '1') return;
    shell.dataset.rendering = '1';
    try {
      const page = await viewer.pdf.getPage(n);
      if (!viewer) return;
      const base = shell.querySelector('.base-canvas');
      const mark = shell.querySelector('.mark-canvas');
      if (!base || !mark) return;
      const vp1 = page.getViewport({ scale: 1 });
      const avail = Math.max(240, Math.min(820, $('viewerPages').clientWidth || 820));
      const dpr = Math.min(2, window.devicePixelRatio || 1);
      const scale = (avail / vp1.width) * dpr;
      const vp = page.getViewport({ scale });
      base.width = Math.floor(vp.width);
      base.height = Math.floor(vp.height);
      base.style.width = '100%';
      const ctx = base.getContext('2d');
      ctx.fillStyle = '#fff'; ctx.fillRect(0, 0, base.width, base.height);
      await page.render({ canvasContext: ctx, viewport: vp }).promise;
      if (!viewer) return;
      mark.width = base.width;
      mark.height = base.height;
      shell.dataset.rendered = '1';
      shell.classList.add('rendered');
      setupMarkCanvas(mark, n);
      redrawPageMarks(n);
    } finally {
      if (shell) shell.dataset.rendering = '';
    }
  }

  async function loadImageViewer(f, pages) {
    const blob = await fileBlob(f);
    if (!blob) throw new Error('文件不在本机了');
    const objUrl = URL.createObjectURL(blob);
    return new Promise((resolve, reject) => {
      const img = new Image();
      img.onload = () => {
        try {
          const w = Math.min(img.naturalWidth, 2200);
          const h = Math.round(img.naturalHeight * w / img.naturalWidth);
          pages.innerHTML = '<div class="page-wrap image-page" data-page="1">' +
            '<canvas class="base-canvas"></canvas><canvas class="mark-canvas" data-page="1"></canvas></div>';
          const base = pages.querySelector('.base-canvas');
          const mark = pages.querySelector('.mark-canvas');
          base.width = w; base.height = h;
          base.style.width = '100%';
          const ctx = base.getContext('2d');
          ctx.fillStyle = '#fff'; ctx.fillRect(0, 0, w, h);
          ctx.drawImage(img, 0, 0, w, h);
          mark.width = w; mark.height = h;
          viewer.page = 1; viewer.pageCount = 1;
          setupMarkCanvas(mark, 1);
          redrawPageMarks(1);
          URL.revokeObjectURL(objUrl);
          resolve();
        } catch (e) { reject(e); }
      };
      img.onerror = () => { URL.revokeObjectURL(objUrl); reject(new Error('图片加载失败')); };
      img.src = objUrl;
    });
  }

  async function loadDocxViewer(f, pages) {
    if (!window.mammoth) throw new Error('Word 组件没加载');
    pages.innerHTML = '<div class="viewer-loading">正在打开 Word…</div>';
    const srcBlob = await fileBlob(f);
    if (!srcBlob) throw new Error('文件不在本机了');
    const buf = await srcBlob.arrayBuffer();
    const out = await mammoth.convertToHtml({ arrayBuffer: buf });
    pages.innerHTML = '<div class="docx-body">' + out.value + '</div>';
    viewer.page = 1; viewer.pageCount = 1;
    viewer.selectionHandler = onDocxSelection;
    document.addEventListener('selectionchange', viewer.selectionHandler);
  }

  function setupMarkCanvas(mark, page) {
    if (!mark) return;
    if (viewer && viewer.marked) { mark.style.pointerEvents = 'none'; return; }
    mark.onpointerdown = function (e) {
      if (!viewer || !viewer.annotating) return;
      viewer.page = page;
      viewer.lastEditPage = page;
      const p = eventPoint(e, mark);
      const color = viewer.tool === 'high' ? viewer.highColor : viewer.penColor;
      if (viewer.tool === 'text') {
        const t = (prompt('写点什么？') || '').trim();
        if (!t) return;
        marksForPage(page).push({ type: 'text', x: p[0], y: p[1], text: t, size: 0.04, color });
        redrawPageMarks(page); saveViewerMarks();
        e.preventDefault();
        return;
      }
      if (viewer.tool === 'erase') {
        eraseAt(page, p[0], p[1], mark.width, mark.height);
        e.preventDefault();
        return;
      }
      const o = viewer.tool === 'high'
        ? { type: 'high', color, width: 0.022, points: [p] }
        : { type: 'pen', color, width: 0.0035, points: [p] };
      viewer.drawing = { obj: o, page, canvas: mark };
      marksForPage(page).push(o);
      try { mark.setPointerCapture(e.pointerId); } catch (err) {}
      redrawPageMarks(page);
      e.preventDefault();
    };
    mark.onpointermove = function (e) {
      if (!viewer || !viewer.drawing || !viewer.drawing.canvas) return;
      const p = eventPoint(e, viewer.drawing.canvas);
      const pts = viewer.drawing.obj.points;
      const last = pts[pts.length - 1];
      if (Math.abs(p[0] - last[0]) < 0.0005 && Math.abs(p[1] - last[1]) < 0.0005) return;
      pts.push(p);
      const cv = viewer.drawing.canvas;
      drawSegment(cv.getContext('2d'), cv.width, cv.height, viewer.drawing.obj, last, p);
      e.preventDefault();
    };
    mark.onpointerup = function (e) {
      if (!viewer) return;
      viewer.drawing = null;
      saveViewerMarks();
      refreshAnnotUI();
      e.preventDefault();
    };
    mark.onpointercancel = function () { if (viewer) { viewer.drawing = null; saveViewerMarks(); refreshAnnotUI(); } };
  }

  function eventPoint(e, canvas) {
    const r = canvas.getBoundingClientRect();
    return [
      Math.max(0, Math.min(1, (e.clientX - r.left) / r.width)),
      Math.max(0, Math.min(1, (e.clientY - r.top) / r.height)),
    ];
  }

  function drawSegment(ctx, w, h, o, a, b) {
    ctx.save();
    ctx.globalAlpha = o.type === 'high' ? 0.35 : 1;
    ctx.strokeStyle = o.color;
    ctx.lineWidth = Math.max(1, o.width * w);
    ctx.lineCap = 'round';
    ctx.lineJoin = 'round';
    ctx.beginPath();
    ctx.moveTo(a[0] * w, a[1] * h);
    ctx.lineTo(b[0] * w, b[1] * h);
    ctx.stroke();
    ctx.restore();
  }

  function drawMarkObj(ctx, w, h, o) {
    if (o.type === 'text') {
      ctx.save();
      ctx.fillStyle = o.color || '#1d2a24';
      ctx.font = Math.max(11, o.size * h) + 'px -apple-system, "PingFang SC", sans-serif';
      ctx.textBaseline = 'top';
      ctx.fillText(o.text, o.x * w, o.y * h);
      ctx.restore();
      return;
    }
    const pts = o.points || [];
    for (let i = 1; i < pts.length; i++) drawSegment(ctx, w, h, o, pts[i - 1], pts[i]);
    if (pts.length === 1) drawSegment(ctx, w, h, o, pts[0], pts[0]);
  }

  function eraseAt(page, x, y, w, h) {
    const objs = marksForPage(page);
    for (let i = objs.length - 1; i >= 0; i--) {
      if (hitObject(objs[i], x, y, w, h)) {
        objs.splice(i, 1);
        redrawPageMarks(page); saveViewerMarks();
        return;
      }
    }
    toast('这里没有可擦的笔迹');
  }

  function hitObject(o, x, y, w, h) {
    if (o.type === 'text') {
      const tw = (o.text || '').length * o.size * 0.6;
      const th = o.size * 1.4;
      return x >= o.x && x <= o.x + tw && y >= o.y && y <= o.y + th;
    }
    const pts = o.points || [];
    const px = x * w, py = y * h;
    for (let i = 1; i < pts.length; i++) {
      const ax = pts[i - 1][0] * w, ay = pts[i - 1][1] * h;
      const bx = pts[i][0] * w, by = pts[i][1] * h;
      if (distToSeg(px, py, ax, ay, bx, by) < 14) return true;
    }
    return false;
  }

  function distToSeg(px, py, ax, ay, bx, by) {
    const dx = bx - ax, dy = by - ay;
    if (dx === 0 && dy === 0) return Math.hypot(px - ax, py - ay);
    let t = ((px - ax) * dx + (py - ay) * dy) / (dx * dx + dy * dy);
    t = Math.max(0, Math.min(1, t));
    return Math.hypot(px - (ax + t * dx), py - (ay + t * dy));
  }

  function saveViewerMarks() {
    if (!viewer || viewer.marked) return;
    const noteEl = $('vmNote');
    const note = noteEl ? noteEl.value : (viewer.marks.note || '');
    viewer.marks.note = note;
    const copy = {};
    Object.keys(viewer.marks.pages).forEach((k) => {
      if ((viewer.marks.pages[k] || []).length) copy[k] = viewer.marks.pages[k];
    });
    if (note.trim() || Object.keys(copy).length) {
      db.fileMarks[viewer.fileId] = { pages: copy, note, updatedAt: new Date().toISOString() };
    } else {
      delete db.fileMarks[viewer.fileId];
    }
    save();
    refreshAnnotUI();
  }

  function undoViewerMarks() {
    if (!viewer || viewer.marked) return;
    const p = viewer.lastEditPage || viewer.page;
    const arr = viewer.marks.pages[String(p)] || [];
    if (!arr.length) { toast('第 ' + p + ' 页没有可撤销的批注'); return; }
    arr.pop();
    redrawPageMarks(p);
    saveViewerMarks();
    toast('已撤销第 ' + p + ' 页的最后一处批注');
  }

  function clearViewerPage() {
    if (!viewer || viewer.marked) return;
    const p = viewer.page;
    if (!confirm('清空第 ' + p + ' 页的批注？原件内容不会动。')) return;
    viewer.marks.pages[String(p)] = [];
    redrawPageMarks(p);
    saveViewerMarks();
    toast('已清空本页批注');
  }

  function clearViewerAll() {
    if (!viewer || viewer.marked) return;
    if (!confirm('清空整份文件的手写批注？文字批注和原件都会保留。')) return;
    viewer.marks.pages = {};
    redrawMarks();
    saveViewerMarks();
    toast('已清空全部手写批注');
  }

  function onDocxSelection() {
    if (!viewer || viewer.type !== 'docx') return;
    const bar = $('docxSel');
    if (!bar) return;
    const sel = window.getSelection();
    const text = sel ? String(sel.toString() || '').trim() : '';
    let inside = false;
    try {
      const node = sel && sel.anchorNode;
      const el = node ? (node.nodeType === 1 ? node : node.parentElement) : null;
      inside = !!(el && el.closest && el.closest('.docx-body'));
    } catch (e) {}
    if (text && inside) {
      viewer.selectionText = text;
      const label = $('docxSelText');
      if (label) label.textContent = text.length > 36 ? text.slice(0, 36) + '…' : text;
      bar.classList.remove('hidden');
    } else if (!text) {
      bar.classList.add('hidden');
    }
  }

  function copyDocxSelection() {
    const text = viewer && viewer.selectionText;
    if (!text) { toast('先长按正文选中文字'); return; }
    const done = () => toast('已复制选中文字');
    if (navigator.clipboard && navigator.clipboard.writeText) {
      navigator.clipboard.writeText(text).then(done).catch(() => fallbackCopyText(text, done));
    } else fallbackCopyText(text, done);
  }

  function fallbackCopyText(text, done) {
    try {
      const ta = document.createElement('textarea');
      ta.value = text;
      ta.style.position = 'fixed'; ta.style.opacity = '0';
      document.body.appendChild(ta);
      ta.select();
      document.execCommand('copy');
      document.body.removeChild(ta);
      done();
    } catch (e) { toast('复制失败，请长按系统菜单复制'); }
  }

  function addDocxSelectionToNote() {
    const text = viewer && viewer.selectionText;
    if (!text) { toast('先长按正文选中文字'); return; }
    const bar = $('docxSel');
    if (bar) bar.classList.add('hidden');
    toggleViewerPanel(true);
    const ta = $('vmNote');
    if (!ta) return;
    const quoted = '「' + text + '」';
    ta.value = (ta.value.trim() ? ta.value.trim() + '\n' : '') + quoted;
    saveViewerMarks();
    toast('已加入旁注，自动存在本机');
  }

  function vtool(tool) {
    setViewerTool(tool);
  }

  function closeViewer() {
    saveViewerMarks();
    const v = viewer;
    const stage = $('viewerStage');
    if (v && v.observer) { try { v.observer.disconnect(); } catch (e) {} }
    if (v && v.scrollHandler && stage) { try { stage.removeEventListener('scroll', v.scrollHandler); } catch (e) {} }
    if (v && v.selectionHandler) { try { document.removeEventListener('selectionchange', v.selectionHandler); } catch (e) {} }
    const el = $('viewer');
    if (el) { el.classList.add('hidden'); el.innerHTML = ''; }
    if (v && v.pdf) { try { v.pdf.destroy(); } catch (e) {} }
    viewer = null;
  }

  async function uploadViewerMarks() {
    if (!viewer || viewer.marked) return;
    const f = viewer.file;
    const note = ($('vmNote') && $('vmNote').value || '').trim();
    saveViewerMarks();
    if (viewer.type === 'docx') {
      f.note = note;
      save();
      toast('旁注已保存在本机');
      return;
    }
    toast('正在生成批注副本…');
    try {
      let blob, ext;
      if (viewer.type === 'pdf') { blob = await buildAnnotatedPdf(); ext = '.pdf'; }
      else { blob = await buildAnnotatedImage(); ext = '.jpg'; }
      const name = f.name.replace(/\.(pdf|png|jpg|jpeg|webp|gif)$/i, '') + '-批注' + ext;
      const copy = new File([blob], name, { type: ext === '.pdf' ? 'application/pdf' : 'image/jpeg', lastModified: Date.now() });
      await saveLocalFile(copy, { presetCategory: f.category || '待分类' });
      toast('批注副本已保存到本机，原件未动');
      renderFiles();
    } catch (e) {
      toast('保存副本失败：' + e.message);
    }
  }

  function replaceCacheFile(file) {
    const idx = db.filesCache.findIndex((x) => x.id === file.id);
    if (idx >= 0) db.filesCache[idx] = file; else db.filesCache.push(file);
    delete db.fileEdits[file.id];
    save();
  }

  function showUpdatedFileDetail(file) {
    if (modal && !modal.classList.contains('hidden') && file) openFileDetail(file.id);
  }

  function blobToBase64(blob) {
    return new Promise((resolve, reject) => {
      const r = new FileReader();
      r.onload = () => resolve(r.result);
      r.onerror = reject;
      r.readAsDataURL(blob);
    });
  }

  async function buildAnnotatedImage() {
    const base = document.querySelector('#viewerPages .base-canvas');
    const c = document.createElement('canvas');
    c.width = base.width; c.height = base.height;
    const ctx = c.getContext('2d');
    ctx.fillStyle = '#fff'; ctx.fillRect(0, 0, c.width, c.height);
    ctx.drawImage(base, 0, 0);
    (viewer.marks.pages['1'] || []).forEach((o) => drawMarkObj(ctx, c.width, c.height, o));
    return new Promise((resolve) => c.toBlob((b) => resolve(b), 'image/jpeg', 0.88));
  }

  async function buildAnnotatedPdf() {
    const pdf = viewer.pdf;
    const pages = [];
    for (let i = 1; i <= pdf.numPages; i++) {
      const page = await pdf.getPage(i);
      const vp1 = page.getViewport({ scale: 1 });
      const vp = page.getViewport({ scale: 1.6 });
      const c = document.createElement('canvas');
      c.width = Math.floor(vp.width); c.height = Math.floor(vp.height);
      const ctx = c.getContext('2d');
      ctx.fillStyle = '#fff'; ctx.fillRect(0, 0, c.width, c.height);
      await page.render({ canvasContext: ctx, viewport: vp }).promise;
      const objs = (viewer.marks.pages[String(i)] || []);
      objs.forEach((o) => drawMarkObj(ctx, c.width, c.height, o));
      const url = c.toDataURL('image/jpeg', 0.85);
      pages.push({ jpeg: dataUrlBytes(url), pxW: c.width, pxH: c.height, w: vp1.width, h: vp1.height });
    }
    return imagesToPdf(pages);
  }

  function dataUrlBytes(url) {
    const b64 = url.split(',')[1];
    const bin = atob(b64);
    const out = new Uint8Array(bin.length);
    for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
    return out;
  }

  /** 把每页 JPEG 拼成一份只有图片的 PDF，用于“批注版”导出 */
  function imagesToPdf(pages) {
    const enc = new TextEncoder();
    const parts = [];
    let len = 0;
    const offsets = [];
    const add = (x) => {
      const b = typeof x === 'string' ? enc.encode(x) : x;
      parts.push(b);
      len += b.length;
    };
    add('%PDF-1.4\n');
    const total = 2 + pages.length * 3;
    const kids = pages.map((p, i) => (3 + i * 3) + ' 0 R').join(' ');
    offsets[1] = len;
    add('1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n');
    offsets[2] = len;
    add('2 0 obj\n<< /Type /Pages /Kids [' + kids + '] /Count ' + pages.length + ' >>\nendobj\n');
    pages.forEach((p, i) => {
      const po = 3 + i * 3, co = po + 1, io = po + 2;
      offsets[po] = len;
      add(po + ' 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 ' + Math.round(p.w) + ' ' + Math.round(p.h) +
        '] /Resources << /XObject << /Im0 ' + io + ' 0 R >> >> /Contents ' + co + ' 0 R >>\nendobj\n');
      const content = 'q ' + Math.round(p.w) + ' 0 0 ' + Math.round(p.h) + ' 0 0 cm /Im0 Do Q';
      offsets[co] = len;
      add(co + ' 0 obj\n<< /Length ' + content.length + ' >>\nstream\n' + content + '\nendstream\nendobj\n');
      offsets[io] = len;
      add(io + ' 0 obj\n<< /Type /XObject /Subtype /Image /Width ' + p.pxW + ' /Height ' + p.pxH +
        ' /ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode /Length ' + p.jpeg.length + ' >>\nstream\n');
      add(p.jpeg);
      add('\nendstream\nendobj\n');
    });
    const xref = len;
    add('xref\n0 ' + (total + 1) + '\n0000000000 65535 f \n');
    for (let i = 1; i <= total; i++) add(String(offsets[i]).padStart(10, '0') + ' 00000 n \n');
    add('trailer\n<< /Size ' + (total + 1) + ' /Root 1 0 R >>\nstartxref\n' + xref + '\n%%EOF\n');
    return new Blob(parts, { type: 'application/pdf' });
  }

  // ── 交给其他应用打开（Word / PDF / 图片都行）────────────
  // 文件本体在 IndexedDB 里，WebView 没法直接给外部应用，所以把内容写给
  // 安卓端一份到应用私有目录，再用 content:// 交给 WPS / 系统阅读器。
  // 外部应用改完保存回去，回到 App 时会比对修改时间自动读回来。
  function externalNameFor(f) {
    // 必须带扩展名：WPS / 系统阅读器靠文件名判断格式，没有 .docx 就认不出来
    return docFileName(f.id, f.name, f.ext);
  }

  async function openExternalFile(f) {
    if (!QB.hasNative() || !window.Native || !Native.openLocalDocEnd) {
      toast('网页版不能调其他应用；装到手机/平板上可以直接用 WPS 打开');
      return;
    }
    try {
      // 文件早就在 docs/ 里了，直接把它交出去；只有迁移前的老资料才现写一次
      if (!f.fileName || !docsNative()) {
        const blob = await fileBlob(f);
        if (!blob || !blob.size) { toast('文件不在本机了'); return; }
        const stored = await writeDocFile(f.id, f.name, f.ext, blob);
        f.fileName = stored.fileName;
        f.size = stored.size;
        f.mtime = stored.mtime;
        save();
      }
      const st = JSON.parse(Native.docStat(f.fileName) || '{}');
      if (!st.ok || !Number(st.size)) { toast('文件不在本机了，可能已被清理'); logLine('W', '外部打开失败，文件不在：' + f.fileName); return; }
      toast('正在用其他应用打开…');
      const out = JSON.parse(Native.openLocalDocEnd(f.fileName, f.mime || '') || '{}');
      if (!out.ok) { toast('打不开：' + (out.error || '未知错误')); logLine('W', '外部打开失败：' + f.fileName + ' · ' + (out.error || '')); return; }
      f.externalAt = Number(out.mtime) || 0;
      f.externalSize = Number(out.size) || f.size;
      save();
      logLine('I', '交给外部应用 ' + f.fileName + ' · ' + fmtSize(Number(out.size) || f.size));
      toast('已交给外部应用，改完保存后回到这里会自动同步');
    } catch (e) {
      logLine('E', '交给外部应用失败：' + e.message);
      toast('交给外部应用打开失败：' + e.message);
    }
  }

  // 回到前台时检查：外部应用是不是把这些文件改过了
  async function syncExternalEdits() {
    if (!QB.hasNative() || !window.Native || !Native.docStat || !Native.readDocChunk) return;
    // 只查真的交出去打开过的（externalAt>0）。自己写盘的文件 mtime 也在变，
    // 拿它当"可能被外部改过"会把刚导入的文件也误判成外部修改。
    const list = (db.filesCache || []).filter((f) => f.fileName && Number(f.externalAt) > 0);
    if (!list.length) return;
    let synced = 0;
    for (const f of list) {
      try {
        const s = JSON.parse(Native.docStat(f.fileName) || '{}');
        if (!s.ok || !s.mtime) continue;
        // 时间没明显变、大小也没变 → 不是外部改的（刚写出去的 1.5 秒内是我们自己写的）
        const grew = Number(s.size) !== Number(f.externalSize || f.size || 0);
        if (!grew && Number(s.mtime) <= Number(f.externalAt || 0) + 1500) continue;
        blobCache.delete(f.id);
        if (f._url) { try { URL.revokeObjectURL(f._url); } catch (e) {} liveBlobUrls.delete(f._url); f._url = ''; }
        f.size = Number(s.size) || f.size;
        f.mtime = Number(s.mtime) || f.mtime;
        f.version = (Number(f.version) || 1) + 1;
        f.updatedAt = new Date().toISOString();
        f.externalAt = Number(s.mtime) || 0;
        f.externalSize = Number(s.size) || f.size;
        f._missing = false;
        synced++;
      } catch (e) {}
    }
    if (synced) {
      save();
      logLine('I', '外部改动已同步 ' + synced + ' 个文件');
      toast('已同步 ' + synced + ' 个在外部改过的文件');
      if (tab === 'files') renderFiles();
    }
  }
  // ── 弹层 ─────────────────────────────────────────────────
  // 返回键统一由 JS 先判断：有弹层就先关弹层，安卓端拿到 false 才走系统返回。
  // （历史记录方式已经去掉：弹层没入栈时按返回会直接把 App 甩出去。）
  // opts.full：占满整屏的编辑页，不再是居中弹窗
  // 全屏页高度跟着键盘走：键盘弹起时 visualViewport 会变矮，这里把弹层缩到它的高度，
  // 正文区（textarea / 阅读区）自己滚动，光标永远落在键盘上方可见的地方。
  let vvTimer = 0;
  function applyFullViewport() {
    if (!modal.classList.contains('full')) return;
    const vv = window.visualViewport;
    const h = Math.round(vv ? vv.height : (window.innerHeight || 0));
    const t = Math.round(vv ? vv.offsetTop : 0);
    if (!h) return;
    modal.style.top = t + 'px';
    modal.style.height = h + 'px';
    modal.style.bottom = 'auto';
    // 键盘吃掉太多高度时，先藏掉备注行和字数，把空间让给正文
    modalBody.classList.toggle('kb-compact', h < 520);
  }
  function unlockFullViewport() {
    modal.style.top = '';
    modal.style.height = '';
    modal.style.bottom = '';
    modalBody.classList.remove('kb-compact');
  }
  function onViewportChange() {
    clearTimeout(vvTimer);
    vvTimer = setTimeout(applyFullViewport, 50);
  }
  window.addEventListener('resize', onViewportChange);
  if (window.visualViewport) {
    window.visualViewport.addEventListener('resize', onViewportChange);
    window.visualViewport.addEventListener('scroll', onViewportChange);
  }

  function openModal(html, opts) {
    const full = !!(opts && opts.full);
    if (full) {
      modalBody.innerHTML = html;
    } else {
      // 有底部操作条时，把内容放进独立滚动区，按钮固定在最下面，长表单也不会被压住
      const at = html.lastIndexOf('<div class="actions">');
      modalBody.innerHTML = at >= 0
        ? '<div class="sheet-scroll">' + html.slice(0, at) + '</div>' + html.slice(at)
        : html;
    }
    modal.classList.toggle('full', full);
    modalBody.classList.toggle('has-mdbar', full && html.indexOf('class="md-bar"') >= 0);
    modal.classList.remove('hidden');
    if (full) applyFullViewport();
  }
  function closeModal() {
    if (uploadModeResolve) {
      const cb = uploadModeResolve;
      uploadModeResolve = null;
      cb({ ok: false, raw: false });
    }
    if (draft.timer) { clearTimeout(draft.timer); draft.timer = 0; }
    draft.key = '';
    draft.baseline = {};
    draft.restored = false;
    modal.classList.add('hidden');
    modal.classList.remove('full');
    modalBody.innerHTML = '';
    unlockFullViewport();
    lanPage = null;
    if (lanPollTimer) { clearInterval(lanPollTimer); lanPollTimer = 0; }
    if (pendingSharedCheck) {
      pendingSharedCheck = false;
      setTimeout(maybeOpenSharedImport, 80);
    }
    // 从「我的」页打开的弹窗关掉后，行里的数字要跟着刷新（日志大小、垃圾站数量等）
    if (tab === 'me') {
      if (adminOpen) renderAdminPanel();
      else if (accountSettingsOpen) renderAccountSettings();
      else renderMe();
    }
  }

  function openAbout() {
    openModal('<h3>关于</h3><div class="about-version">QuizBook ' + esc(appVersion()) + '</div>' +
      '<div class="about-row"><div><b>检查更新</b><span>从 GitHub Releases 拉取最新版本</span></div>' +
      '<button class="btn small" data-act="check-update">' + icon('refresh') + '检查</button></div>' +
      '<div class="about-row"><div><b>GitHub 下载</b><span>xf94666/quizbook</span></div>' +
      '<button class="btn small" data-act="open-github">' + icon('external') + '打开</button></div>' +
      '<div class="actions"><button class="btn" data-act="close-modal">' + icon('close') + '关闭</button></div>');
  }

  // ── 更新（GitHub Releases）──────────────────────────────────
  function canInstallUpdates() {
    try {
      if (QB.hasNative() && window.Native.canInstall) return !!Native.canInstall();
    } catch (e) {}
    return true;
  }

  function openInstallPermissionModal() {
    openModal('<h3>先允许安装更新</h3>' +
      '<div class="confirm-text">Android 需要你允许「资料与记录」安装未知应用。打开后，在列表里找到「资料与记录」并开启开关；安装时如果出现“未查询到 ICP 备案”或“未经安全检测”，按提示继续即可。</div>' +
      '<div class="actions"><button class="btn" data-act="close-modal">以后再说</button>' +
      '<button class="btn primary" data-act="open-install-permission">去系统设置开启</button></div>');
  }

  function updateStatusText() {
    if (!updateInfo) return '启动时自动检查，也可以现在手动检查';
    if (updateInfo.downloading) {
      const pct = Number(updateInfo.progress) || 0;
      return desktopCanUpdate() ? '正在下载更新 ' + pct + '%' : '正在下载 v' + String(updateInfo.tag || '').replace(/^v/i, '') + '…';
    }
    if (updateInfo.error) {
      return (updateInfo.hasUpdate ? '下载失败，可重试：' : '检查失败：') + updateInfo.error;
    }
    if (updateInfo.hasUpdate) {
      return canInstallUpdates() ? '发现新版本 ' + updateInfo.tag + '，点击立即更新' : '发现新版本 ' + updateInfo.tag + '，请先允许安装更新';
    }
    return '已是最新版本 v' + (updateInfo.current || appVersion());
  }

  function refreshUpdateUI() {
    const el = $('updateStatus');
    if (el) el.textContent = updateStatusText();
    const btn = $('updateNow');
    if (btn) btn.classList.toggle('hidden', !(updateInfo && updateInfo.hasUpdate) || !!updateInfo.downloading);
  }

  function applyUpdateResult(res, autoDownload) {
    if (!res || !res.ok) {
      updateInfo = { ok: false, error: (res && res.error) || '网络错误' };
      refreshUpdateUI();
      logLine('W', '检查更新失败：' + updateInfo.error);
      if (!updateQuiet) toast('检查更新失败：' + ((res && res.error) || '网络错误'));
      return;
    }
    updateInfo = res;
    updateInfo.ok = true;
    updateInfo.downloading = false;
    refreshUpdateUI();
    if (res.hasUpdate) {
      toast('发现新版本 ' + res.tag + (autoDownload ? '，正在下载…' : '，点击立即更新'));
      if (autoDownload && !updateAutoStarted) {
        updateAutoStarted = true;
        setTimeout(() => { if (updateInfo && updateInfo.hasUpdate && !updateInfo.downloading) startUpdateDownload(); }, 600);
      }
    } else if (!updateQuiet) {
      toast('已是最新版本 ' + (res.current || appVersion()));
    }
  }

  async function checkUpdate(quiet) {
    if (desktopCanUpdate()) {
      updateQuiet = !!quiet;
      const el = $('updateStatus');
      if (el) el.textContent = '正在检查更新…';
      if (!quiet) toast('正在检查更新…');
      try {
        const res = await QB.api('/desktop/update/check');
        applyUpdateResult(res, false);
      } catch (e) {
        updateInfo = { ok: false, error: e.message || '无法检查' };
        refreshUpdateUI();
        if (!quiet) toast('检查失败：' + (e.message || '无法检查'));
      }
      return;
    }
    if (!QB.hasNative() || !window.Native.checkUpdate) {
      updateInfo = { ok: false, error: '网页预览不支持应用内更新' };
      refreshUpdateUI();
      if (!quiet) toast('网页预览不支持应用内更新');
      return;
    }
    updateQuiet = !!quiet;
    const el = $('updateStatus');
    if (el) el.textContent = '正在检查更新…';
    if (!quiet) toast('正在检查更新…');
    try { Native.checkUpdate(); } catch (e) {
      updateInfo = { ok: false, error: e.message || '无法检查' };
      refreshUpdateUI();
      if (!quiet) toast('检查失败：' + e.message);
    }
  }

  function openUpdateModal() {
    if (!updateInfo || !updateInfo.hasUpdate) return;
    const notes = updateInfo.notes ? esc(updateInfo.notes) : '（这个版本没有写更新说明）';
    openModal('<h3>发现新版本 ' + esc(updateInfo.tag) + '</h3>' +
      '<div class="sub">当前 ' + esc(updateInfo.current || appVersion()) + ' → ' + esc(updateInfo.tag) + '</div>' +
      '<div class="browse-answer" style="margin-top:12px"><div class="body">' + notes + '</div></div>' +
      '<div class="actions"><button class="btn" data-act="close-modal">以后再说</button>' +
      '<button class="btn primary" data-act="download-update">下载并安装</button></div>');
  }

  function startUpdateDownload() {
    if (!updateInfo || !updateInfo.hasUpdate || !updateInfo.url) { toast('没有可下载的更新'); return; }
    if (desktopCanUpdate()) { startDesktopUpdate(); return; }
    if (!canInstallUpdates()) {
      pendingUpdateAfterPermission = true;
      openInstallPermissionModal();
      return;
    }
    pendingUpdateAfterPermission = false;
    updateInfo.downloading = true;
    updateInfo.error = '';
    refreshUpdateUI();
    openModal('<h3>正在下载更新</h3><div class="sub">' + esc(updateInfo.tag) + '</div>' +
      '<div class="bar" style="margin:16px 0"><i id="upBar" style="width:0%"></i></div>' +
      '<div class="hint" id="upPct">0%</div>' +
      '<div class="hint">下载完会打开系统安装器；小米/红米可能提示“未查询到 ICP 备案”或“未经安全检测”，按提示点“继续安装/继续更新”，必要时勾选“已了解”。</div>');
    try { Native.downloadUpdate(updateInfo.url, updateInfo.tag); } catch (e) {
      updateInfo.downloading = false;
      updateInfo.error = e.message || '下载失败';
      refreshUpdateUI();
      toast('下载失败：' + e.message);
    }
  }

function stopDesktopUpdatePoll() {
    if (desktopUpdatePoll) {
      clearInterval(desktopUpdatePoll);
      desktopUpdatePoll = 0;
    }
  }

  function applyDesktopUpdateStatus(res) {
    if (!res) return;
    const pct = Math.max(0, Math.min(100, Number(res.progress) || 0));
    const installing = res.status === 'installing' || res.status === 'done';
    if (updateInfo) {
      updateInfo.progress = pct;
      if (res.tag) updateInfo.tag = res.tag;
    }
    const bar = $('upBar');
    if (bar) bar.style.width = (installing ? 100 : pct) + '%';
    const p = $('upPct');
    const label = installing || pct >= 100 ? '下载完成，正在重启更新…' : '下载中 ' + pct + '%';
    if (p) p.textContent = label;
    const el = $('updateStatus');
    if (el) el.textContent = installing || pct >= 100 ? '下载完成，正在重启更新…' : '正在下载更新 ' + pct + '%';
  }

  async function pollDesktopUpdate() {
    try {
      const res = await QB.api('/desktop/update/status');
      if (!res || !res.ok) {
        stopDesktopUpdatePoll();
        if (updateInfo) { updateInfo.downloading = false; updateInfo.error = (res && res.error) || '更新服务返回异常'; }
        refreshUpdateUI();
        toast('更新失败：' + ((res && res.error) || '更新服务返回异常'));
        return;
      }
      applyDesktopUpdateStatus(res);
      if (res.status === 'error') {
        stopDesktopUpdatePoll();
        if (updateInfo) { updateInfo.downloading = false; updateInfo.error = res.error || '更新失败'; }
        refreshUpdateUI();
        toast('更新失败：' + (res.error || '更新失败'));
      } else if (res.status === 'installing' || res.status === 'done') {
        stopDesktopUpdatePoll();
        if (updateInfo) updateInfo.downloading = false;
      }
    } catch (e) {
      // 更新脚本会先停掉旧服务，正在重启时请求断开是正常现象
      stopDesktopUpdatePoll();
      if (updateInfo) { updateInfo.downloading = false; updateInfo.progress = 100; }
      const el = $('updateStatus');
      if (el) el.textContent = '正在重启更新…';
    }
  }

  async function startDesktopUpdate() {
    if (!updateInfo || !updateInfo.hasUpdate) { toast('没有可下载的更新'); return; }
    updateInfo.downloading = true;
    updateInfo.progress = 0;
    updateInfo.error = '';
    refreshUpdateUI();
    openModal('<h3>正在下载更新</h3><div class="sub">' + esc(updateInfo.tag) + '</div>' +
      '<div class="bar" style="margin:16px 0"><i id="upBar" style="width:0%"></i></div>' +
      '<div class="hint" id="upPct">0%</div>' +
      '<div class="hint">下载完成后会自动重启并应用更新，本机资料与配置会保留。</div>');
    try {
      const res = await QB.api('/desktop/update/start', { method: 'POST', body: { tag: updateInfo.tag } });
      if (!res || !res.ok) {
        updateInfo.downloading = false;
        updateInfo.error = (res && res.error) || '更新失败';
        refreshUpdateUI();
        toast('更新失败：' + updateInfo.error);
        return;
      }
      applyDesktopUpdateStatus(res);
      if (res.status === 'downloading') {
        stopDesktopUpdatePoll();
        desktopUpdatePoll = setInterval(pollDesktopUpdate, 500);
      } else if (res.status === 'installing' || res.status === 'done') {
        if (updateInfo) updateInfo.downloading = false;
      }
    } catch (e) {
      updateInfo.downloading = false;
      updateInfo.error = e.message || '更新失败';
      refreshUpdateUI();
      toast('更新失败：' + updateInfo.error);
    }
  }

  window.__qbUpdate = function (res) {
    if (!res || !res.ok) {
      updateInfo = { ok: false, error: (res && res.error) || '网络错误' };
      refreshUpdateUI();
      logLine('W', '检查更新失败：' + updateInfo.error);
      if (!updateQuiet) toast('检查更新失败：' + ((res && res.error) || '网络错误'));
      return;
    }
    updateInfo = res;
    updateInfo.ok = true;
    refreshUpdateUI();
    if (res.hasUpdate) {
      toast('发现新版本 ' + res.tag + '，正在下载…');
      if (!updateAutoStarted) {
        updateAutoStarted = true;
        setTimeout(() => { if (updateInfo && updateInfo.hasUpdate && !updateInfo.downloading) startUpdateDownload(); }, 600);
      }
    } else if (!updateQuiet) {
      toast('已是最新版本 ' + (res.current || appVersion()));
    }
  };
  window.__qbUpdateProgress = function (pct) {
    const bar = $('upBar');
    const p = $('upPct');
    if (updateInfo) updateInfo.progress = pct;
    if (bar) bar.style.width = Math.max(0, Math.min(100, pct)) + '%';
    if (p) p.textContent = pct >= 100 ? '下载完成，正在打开安装器…' : '下载中 ' + pct + '%';
    const el = $('updateStatus');
    if (el) el.textContent = pct >= 100 ? '下载完成，正在打开安装器…' : '正在下载更新 ' + pct + '%';
  };
  window.__qbUpdateFailed = function () {
    updateAutoStarted = false;
    if (updateInfo) { updateInfo.downloading = false; updateInfo.error = '下载失败'; }
    refreshUpdateUI();
    toast('更新下载失败，可以到「我的」里重试');
  };

  window.__qbResume = function () {
    if (tab === 'me' && !authScreen) renderMe();
    setTimeout(maybeOpenSharedImport, 250);
    setTimeout(() => { syncExternalEdits(); }, 600);
    if (pendingUpdateAfterPermission && canInstallUpdates() && updateInfo && updateInfo.hasUpdate) {
      pendingUpdateAfterPermission = false;
      setTimeout(() => { if (updateInfo && updateInfo.hasUpdate) startUpdateDownload(); }, 350);
    }
  };

  // ── 导入 ─────────────────────────────────────────────────
  function b64ToBytes(b64) {
    const bin = atob(b64);
    const n = bin.length;
    const u8 = new Uint8Array(n);
    for (let i = 0; i < n; i++) u8[i] = bin.charCodeAt(i);
    return u8;
  }

  function fileToBase64(file) {
    return new Promise((resolve, reject) => {
      const r = new FileReader();
      r.onload = () => {
        const s = String(r.result || '');
        resolve(s.slice(s.indexOf(',') + 1));
      };
      r.onerror = reject;
      r.readAsDataURL(file);
    });
  }

  // ── 事件 ─────────────────────────────────────────────────
  // 输入就慢慢存草稿；切后台、离开页面时再补一次，防止进程被系统回收时内容丢失
  ['input', 'change'].forEach((evt) => {
    document.addEventListener(evt, function (e) {
      if (e.target && e.target.id === 'recordText') {
        const c = $('recordCount');
        if (c) c.textContent = '共 ' + String(e.target.value || '').length + ' 字';
      }
      if (e.target && e.target.id === 'editPaperText') {
        const c = $('paperCount');
        if (c) c.textContent = '共 ' + String(e.target.value || '').length + ' 字';
      }
      if (e.target && e.target.id === 'paperText') {
        const c = $('paperCount');
        if (c) c.textContent = '共 ' + String(e.target.value || '').length + ' 字';
      }
      if (!draft.key || !modalBody || !modalBody.contains(e.target)) return;
      scheduleDraft();
    }, true);
  });
  document.addEventListener('visibilitychange', function () {
    if (document.visibilityState === 'hidden') flushDraft();
  });
  window.addEventListener('pagehide', function () { flushDraft(); });

  // 安卓返回键：先关掉最上面的弹层（选择器 / 文件查看器 / 弹窗），关完才让系统决定退不退
  window.__qbBack = function () {
    // 在账号页按返回键：等同点“先不登录，回本机”，回到原来的页面并恢复底部标签
    if (authScreen && !$('forcePwOld')) { authBack(); return true; }
    const pk = $('picker');
    if (pk && !pk.classList.contains('hidden')) { closePicker(); return true; }
    const vw = $('viewer');
    if (vw && !vw.classList.contains('hidden')) { closeViewer(); return true; }
    if (!modal.classList.contains('hidden')) { tryCloseModal(); return true; }
    if (serverConfigOpen) { closeServerConfig(); return true; }
    if (accountDetailOpen) { closeAccountDetail(); return true; }
    if (accountSwitchOpen) { closeAccountSwitch(); return true; }
    if (accountSettingsOpen) { closeAccountSettings(); return true; }
if (ticketsOpen) { closeTicketsPage(); return true; }
    // 管理整页按返回键回到「我的」，别落到系统返回把 App 关掉
    if (adminOpen) { adminOpen = false; showTab('me'); return true; }
    return false;
  };

  document.addEventListener('click', function (e) {
    const vm = $('viewerMenu');
    if (vm && !vm.classList.contains('hidden') && !e.target.closest('#viewerMenu') && !e.target.closest('[data-act="viewer-more"]')) vm.classList.add('hidden');
    document.querySelectorAll('.card-menu').forEach(function (m) {
      if (!m.classList.contains('hidden') && !e.target.closest('.card-menu') &&
        !e.target.closest('[data-act="card-menu-toggle"]')) {
        m.classList.add('hidden');
        clearCardMenuPos(m);
      }
    });
    const pickerWrap = $('picker');
    if (pickerWrap && !pickerWrap.classList.contains('hidden') && e.target === pickerWrap) { closePicker(); return; }
    const tabBtn = e.target.closest('#tabs button[data-tab], .side-nav button[data-tab]');
    if (tabBtn) {
      fileTrashMode = false;
      showTab(tabBtn.getAttribute('data-tab'));
      return;
    }

    let b = e.target.closest('[data-act]');
    if (!b) {
      // 设置类的一行只有右侧一个可用按钮时，点这一行的任意位置都算点它
      const row = e.target.closest('.setting-row, .about-row');
      if (row) {
        const acts = Array.prototype.filter.call(row.querySelectorAll('[data-act]'), function (el) {
          return !el.disabled && !el.classList.contains('hidden');
        });
        if (acts.length === 1) b = acts[0];
      }
    }
    if (!b) {
      if (e.target === modal) tryCloseModal();
      return;
    }
    const act = b.getAttribute('data-act');

    // 卡片三点菜单：执行任何动作前先收起所有菜单
    if (act !== 'card-menu-toggle') {
      document.querySelectorAll('.card-menu:not(.hidden)').forEach(function (m) {
        m.classList.add('hidden');
        clearCardMenuPos(m);
      });
    }
    if (act === 'card-menu-toggle') {
      const card = b.closest('.record-card, .paper-row');
      const menu = card && card.querySelector('.card-menu');
      document.querySelectorAll('.card-menu').forEach(function (m) {
        if (m !== menu) {
          m.classList.add('hidden');
          m.style.position = '';
          m.style.top = '';
          m.style.left = '';
          m.style.right = '';
        }
      });
      if (menu) {
        const wasOpen = !menu.classList.contains('hidden');
        menu.classList.toggle('hidden');
        if (!wasOpen) placeCardMenu(menu, b); else clearCardMenuPos(menu);
      }
      return;
    }
    if (act === 'md') {
      applyMdFormat(b.getAttribute('data-target') || '', b.getAttribute('data-md') || '');
      return;
    }

    if (act === 'open-lan') { openLanSync(); return; }
    if (act === 'open-board-placeholder') { openSoonModal('画板模式：在画布上自由摆放文字、图片和资料卡片，后续版本开放。'); return; }
    if (act === 'open-devices-placeholder') { openSoonModal('登录设备：查看当前账号登录过的设备和最近活跃时间，后续版本开放。'); return; }
    if (act === 'open-mfa-placeholder') { openSoonModal('多步认证：登录时增加第二重身份验证，后续版本开放。'); return; }
    if (act === 'open-server-status' || act === 'open-server-config') { openServerConfig(); return; }
    if (act.indexOf('lan-') === 0) {
      if (b.tagName === 'INPUT' && b.type === 'checkbox') {
        // 勾选框点完再交给动作处理，避免同一次点击被重绘吃掉
        setTimeout(() => lanAction(act, b), 0);
      } else {
        lanAction(act, b);
      }
      return;
    }

    if (act === 'auth-submit') { submitAuth(); return; }
    if (act === 'unified-login') { startUnifiedLogin(); return; }
    if (act === 'shadow-set-pw') { shadowSetPassword(); return; }
    if (act === 'auth-mode') { switchAuthMode(b.getAttribute('data-mode')); return; }
    if (act === 'auth-back' || act === 'auth-back-switch') { authBack(); return; }
    if (act === 'auth-skip') { skipAuth(); return; }
    if (act === 'open-auth') { startAuth(); return; }
    if (act === 'open-account-settings') { openAccountSettings(); return; }
    if (act === 'account-settings-back') { closeAccountSettings(); return; }
    if (act === 'open-account-switch') { openAccountSwitch(); return; }
    if (act === 'account-switch-back') { closeAccountSwitch(); return; }
    if (act === 'account-switch-manage') { accountManage = !accountManage; renderAccountSwitch(); return; }
    if (act === 'account-switch-pick') { switchSavedAccount(b.getAttribute('data-key') || b.getAttribute('data-id') || ''); return; }
    if (act === 'account-switch-add') { openAddAccountFromSwitch(); return; }
    if (act === 'account-switch-remove') { removeSavedAccount(b.getAttribute('data-key') || b.getAttribute('data-id') || ''); return; }
    if (act === 'account-detail') { openAccountDetail(); return; }
    if (act === 'account-detail-back') { closeAccountDetail(); return; }
    if (act === 'auth-server-refresh') { refreshAuthServerStatus(); return; }
    if (act === 'auth-server-switch') { openServerConfig(); return; }
    if (act === 'server-add') { serverAdd(); return; }
    if (act === 'server-check') { serverCheck(b.getAttribute('data-server-id') || ''); return; }
    if (act === 'server-select') { serverSelect(b.getAttribute('data-server-id') || ''); return; }
    if (act === 'server-delete') { serverDelete(b.getAttribute('data-server-id') || ''); return; }
    if (act === 'server-config-back') { closeServerConfig(); return; }
    if (act === 'open-sync') { openSyncPanel(); return; }
    if (act === 'sync-check') {
      checkSync(false).then(function () {
        if (!modal.classList.contains('hidden')) openSyncPanel();
      });
      return;
    }
    if (act === 'sync-mark-latest') { confirmMarkLatest(); return; }
    if (act === 'sync-mark-confirm') {
      closeModal();
      commitSync({ force: true, baseSeq: (syncInfo && syncInfo.seq) || 0, silent: false });
      return;
    }
    if (act === 'sync-import-local') {
      const c = legacyCounts();
      openModal('<h3>并入本机数据</h3>' +
        '<div class="confirm-text">把未登录时保存的 ' + c.records + ' 条记录、' + c.files + ' 份资料、' + c.cats + ' 个分类复制到「' + esc(currentUser.name) + '」这个账号。</div>' +
        '<div class="hint">只复制，不删除本机模式里的原数据；文件原件也不会移动。以后想回本机模式仍能看到它们。</div>' +
        '<div class="actions"><button class="btn" data-act="close-modal">取消</button>' +
        '<button class="btn primary" data-act="sync-import-confirm">复制到这个账号</button></div>');
      return;
    }
    if (act === 'sync-import-confirm') {
      closeModal();
      const r = importLegacyData();
      if (tab === 'me') renderMe();
      toast('已并入 ' + r.records + ' 条记录、' + r.files + ' 份资料、' + r.cats + ' 个分类');
      checkSync(true);
      return;
    }
    if (act === 'sync-rename-device') { openDeviceRename(); return; }
    if (act === 'sync-rename-save') {
      const v = String(($('deviceNameInput') || {}).value || '').trim();
      renameDevice(v);
      closeModal();
      if (tab === 'me') renderMe();
      toast('本机名称已保存');
      checkSync(true);
      return;
    }
    if (act === 'logout') {
      openModal('<h3>退出登录</h3>' +
        '<div class="confirm-text">这台设备会回到本机模式。当前账号的资料仍留在这台设备里，下次登录还能看到；服务器上的同步指针不会删除。</div>' +
        '<div class="actions"><button class="btn" data-act="close-modal">取消</button>' +
        '<button class="btn danger" data-act="logout-confirm">退出登录</button></div>');
      return;
    }
    if (act === 'logout-confirm') { closeModal(); logout(); return; }
    if (act === 'open-change-name') { openChangeName(); return; }
    if (act === 'open-change-password') { openChangePassword(); return; }
    if (act === 'open-feedback') { openFeedback(); return; }
    if (act === 'tickets-back') { closeTicketsPage(); return; }
    if (act === 'tickets-new') { openFeedbackForm(); return; }
    if (act === 'tickets-refresh') { loadMyTickets(); return; }
    if (act === 'tickets-open') { openMyFeedback(b.getAttribute('data-id') || ''); return; }
    if (act === 'feedback-submit') { submitFeedback(); return; }
    if (act === 'admin-feedback-open') { openAdminFeedback(b.getAttribute('data-id') || ''); return; }
    if (act === 'admin-feedback-status') { setAdminFeedbackStatus(b.getAttribute('data-id') || '', b.getAttribute('data-status') || 'done'); return; }
    if (act === 'admin-feedback-update') { addAdminFeedbackUpdate(b.getAttribute('data-id') || ''); return; }
    if (act === 'admin-feedback-search') { searchAdminFeedback(); return; }
    if (act === 'admin-feedback-search-reset') { resetAdminFeedbackFilter(); return; }
    if (act === 'admin-feedback-resolve-toggle') { toggleResolveForm(); return; }
    if (act === 'admin-feedback-resolve') { resolveAdminFeedback(b.getAttribute('data-id') || ''); return; }
    if (act === 'change-name-submit') { submitChangeName(); return; }
    if (act === 'change-pw-submit') { submitChangePassword(); return; }
    if (act === 'force-pw-submit') { submitForcePassword(); return; }
    if (act === 'open-admin') { openAdminPanel(); return; }
    if (act === 'admin-back') { adminOpen = false; showTab('me'); return; }
    if (act === 'admin-refresh') { refreshAdminPanel(); return; }
    if (act === 'admin-set-role') { adminSetRole(b); return; }
    if (act === 'admin-invite-required') { adminSetInviteRequired(b.getAttribute('data-on') === '1'); return; }
    if (act === 'admin-invite-new') { adminNewInviteCode(); return; }
    if (act === 'admin-invite-copy') { adminCopyInvite(); return; }
    if (act === 'go-files') { showTab('files'); return; }
    if (act === 'go-records') { showTab('records'); return; }
    if (act === 'account-rename') { openAccountRename(); return; }
    if (act === 'account-rename-save') {
      const v = String(($('accountNameInput') || {}).value || '').trim();
      accountSaveName(v);
      closePicker();
      if (tab === 'me') render();
      if (lanPage) renderLanPage();
      toast(v ? '用户名已改成 ' + v : '已清空用户名，局域网里显示本机名称');
      return;
    }
    if (act === 'set-theme') {
      applyTheme(b.getAttribute('data-theme') === 'dark' ? 'dark' : 'light', true);
      if (tab === 'me') renderMe();
      return;
    }
    if (act === 'toggle-auto-update') {
      setAutoUpdate(!autoUpdateEnabled());
      if (tab === 'me') renderMe();
      toast(autoUpdateEnabled() ? '已开启启动自动检查' : '已关闭启动自动检查');
      return;
    }
    if (act === 'open-records') { recordsOpen = true; tab = 'me'; markTab('me'); render(); return; }
    if (act === 'close-records') { recordsOpen = false; markTab('me'); renderMe(); return; }
    if (act === 'check-update') { checkUpdate(false); return; }
    if (act === 'open-install-permission') {
      pendingUpdateAfterPermission = true;
      try {
        closeModal();
        if (QB.hasNative() && window.Native.openInstallSettings) Native.openInstallSettings();
        else toast('请到系统设置里允许安装未知应用');
      } catch (e) { toast('打不开权限设置：' + e.message); }
      return;
    }
    if (act === 'download-update') { startUpdateDownload(); return; }
    if (act === 'open-about') { openAbout(); return; }
    if (act === 'open-github') {
      const url = 'https://github.com/xf94666/quizbook/releases/latest';
      try {
        if (QB.hasNative() && window.Native.openUrl) Native.openUrl(url);
        else window.open(url, '_blank');
      } catch (e) { toast('打开失败：' + e.message); }
      return;
    }
    if (act === 'manage-categories') { openCategoryManager(); return; }
    if (act === 'import-shared') { (async () => { await importSharedItems(); })(); return; }
    if (act === 'cancel-shared') { ignoreShared(); return; }
    if (act === 'new-category') { openQuickCategory(); return; }
    if (act === 'create-quick-category') { createQuickCategory(); return; }
    if (act === 'pick-cat') { openCatPicker(b.getAttribute('data-target') || ''); return; }
    if (act === 'pick-paper') { openPaperPicker(b.getAttribute('data-target') || ''); return; }
    if (act === 'edit-note') { openNoteSheet(b.getAttribute('data-target') || ''); return; }
    if (act === 'note-save') { const t = $('noteSheetText'); applyNote(t ? t.value : ''); return; }
    if (act === 'note-clear') { const t = $('noteSheetText'); if (t) t.value = ''; applyNote(''); return; }
    if (act === 'close-picker') { closePicker(); return; }
    if (act === 'picker-cat') {
      applyCategoryTo(pickerTarget, b.getAttribute('data-cat') || '');
      closePicker();
      return;
    }
    if (act === 'picker-create-cat') {
      const inp = $('pickerNewCat');
      const name = normalizeCategory(inp ? inp.value : '');
      if (!name) { toast('先写分类名称'); return; }
      if (name === '待分类') { toast('“待分类”是默认分类'); return; }
      ensureCategory(name);
      save();
      applyCategoryTo(pickerTarget, name);
      toast('分类已就绪：' + name);
      closePicker();
      return;
    }
    if (act === 'picker-paper') {
      applyPaperTo(pickerTarget, b.getAttribute('data-id') || '', b.getAttribute('data-name') || '');
      closePicker();
      return;
    }
    if (act === 'picker-paper-clear') {
      applyPaperTo(pickerTarget, '', '');
      closePicker();
      return;
    }
    if (act === 'create-category') { createCategoryFromInput(); return; }
    if (act === 'rename-category') {
      const oldName = b.getAttribute('data-cat') || '';
      const target = normalizeCategory(prompt('把「' + oldName + '」改名为：', oldName));
      if (!target || target === oldName) return;
      if (target === '待分类') { toast('不能改成“待分类”'); return; }
      const merged = categoryNames().indexOf(target) >= 0;
      renameCategoryGroup([oldName], target);
      rerenderCategoryManager();
      toast(merged ? '已合并到「' + target + '」' : '分类已改名');
      return;
    }
    if (act === 'delete-category') {
      const name = b.getAttribute('data-cat') || '';
      const s = categoryStats(name);
      if (!confirm('删除分类「' + name + '」？\n' + s.files + ' 份资料会回到“待分类”，' + s.records + ' 条记录会回到“未分类”。\n资料和记录本身不会删除。')) return;
      deleteCategoryGroup([name]);
      rerenderCategoryManager();
      toast('分类已删除');
      return;
    }
    if (act === 'batch-rename-categories') {
      const selected = selectedCategoryNames();
      if (!selected.length) { toast('先勾选要改名的分类'); return; }
      const target = normalizeCategory(prompt('把选中的 ' + selected.length + ' 个分类合并为：', selected[0]));
      if (!target) return;
      if (target === '待分类') { toast('不能改成“待分类”'); return; }
      const merged = categoryNames().indexOf(target) >= 0 && selected.indexOf(target) < 0;
      renameCategoryGroup(selected, target);
      rerenderCategoryManager();
      toast(merged ? '已合并到「' + target + '」' : '已批量改名');
      return;
    }
    if (act === 'batch-delete-categories') {
      const selected = selectedCategoryNames();
      if (!selected.length) { toast('先勾选要删除的分类'); return; }
      let files = 0;
      let records = 0;
      selected.forEach((name) => { const s = categoryStats(name); files += s.files; records += s.records; });
      if (!confirm('删除选中的 ' + selected.length + ' 个分类？\n' + files + ' 份资料会回到“待分类”，' + records + ' 条记录会回到“未分类”。\n资料和记录本身不会删除。')) return;
      deleteCategoryGroup(selected);
      rerenderCategoryManager();
      toast('已删除 ' + selected.length + ' 个分类');
      return;
    }
    if (act === 'new-paper') { openNewPaper(); return; }
    if (act === 'view-record') { openRecordView(b.getAttribute('data-id')); return; }
    if (act === 'view-paper') { openPaperView(b.getAttribute('data-id')); return; }
    if (act === 'view-edit-record') { openRecordModal(b.getAttribute('data-id')); return; }
    if (act === 'view-edit-paper') { openEditPaper(b.getAttribute('data-id')); return; }
    if (act === 'view-more-record') { openReaderMenu('record', b.getAttribute('data-id')); return; }
    if (act === 'view-more-paper') { openReaderMenu('paper', b.getAttribute('data-id')); return; }
    if (act === 'record-more-cats') { openCatFilterSheet('record'); return; }
    if (act === 'paper-more-cats') { openCatFilterSheet('paper'); return; }
    if (act === 'filter-cat') { pickFilterCat(b.getAttribute('data-cat') || ''); return; }
    if (act === 'filter-cat-create') { createFilterCat(); return; }
    if (act === 'record-view-mode') {
      recordViewRaw = !recordViewRaw;
      if (recordViewKind === 'paper') openPaperView(recordViewId);
      else openRecordView(recordViewId);
      return;
    }
    if (act === 'edit-paper') { openEditPaper(b.getAttribute('data-id')); return; }
    if (act === 'save-paper-edit') {
      (async () => {
        const id = b.getAttribute('data-id');
        const f = db.filesCache.find((x) => x.id === id);
        if (!f) return;
        const name = (($('editPaperName') || {}).value || '').trim();
        if (!name) { toast('名称不能为空'); return; }
        const category = (($('editPaperCategory') || {}).value || '').trim() || '待分类';
        const note = (($('editPaperNote') || {}).value || '').trim();
        const now = new Date().toISOString();
        if (isTextFile(f)) {
          const el = $('editPaperText');
          const body = el ? el.value : '';
          if (body === '正在读取…') { toast('正文还在读取，请稍等一下'); return; }
          if (!body.trim()) { toast('正文不能为空'); return; }
          const base = name.replace(/[\\/:*?"<>|]/g, '_').slice(0, 80) || '资料';
          const ext = f.ext === '.md' ? '.md' : '.txt';
          const file = new File([body], base + ext, { type: ext === '.md' ? 'text/markdown' : 'text/plain' });
          try {
            if (docsNative()) {
              const stored = await writeDocFile(f.id, base, ext, file);
              if (f.fileName && f.fileName !== stored.fileName) {
                try { Native.trashDoc(f.fileName); Native.purgeDoc(f.fileName); } catch (e) {}
              }
              f.fileName = stored.fileName;
              f.size = stored.size;
              f.mtime = stored.mtime;
              blobCache.set(f.id, { blob: file, key: stored.fileName + ':' + stored.size + ':' + stored.mtime });
            } else {
              await localPut({ id: f.id, blob: file });
              f.size = file.size;
            }
          } catch (e) {
            toast('保存正文失败：' + e.message);
            return;
          }
          if (f._url) { try { URL.revokeObjectURL(f._url); } catch (e) {} liveBlobUrls.delete(f._url); }
          f._url = blobUrlFor(file);
          f.ext = ext;
          f.version = (Number(f.version) || 1) + 1;
        }
        f.name = name;
        f.category = category;
        ensureCategory(category);
        f.note = note;
        f.updatedAt = now;
        delete db.fileEdits[id];
        save();
        clearDraft();
        closeModal();
        if (tab === 'files') renderFiles();
        toast('已保存修改');
      })();
      return;
    }
    if (act === 'paper-kind') {
      const kind = b.getAttribute('data-kind') || 'file';
      Array.prototype.forEach.call(document.querySelectorAll('[data-act="paper-kind"]'), (x) => {
        x.classList.toggle('on', x === b);
      });
      const fileBox = $('paperFileBox');
      const textBox = $('paperTextBox');
      if (fileBox) fileBox.classList.toggle('hidden', kind !== 'file');
      if (textBox) textBox.classList.toggle('hidden', kind !== 'text');
      const pc = $('paperCount');
      if (pc) {
        const pt = $('paperText');
        pc.textContent = kind === 'text' && pt ? '共 ' + String(pt.value || '').length + ' 字' : '';
      }
      scheduleDraft();
      return;
    }
    if (act === 'paper-cat') {
      fileCategory = b.getAttribute('data-cat') || '';
      renderFiles();
      return;
    }
    if (act === 'save-paper') {
      (async () => {
        const name = (($('paperName') || {}).value || '').trim();
        const category = (($('paperCategory') || {}).value || '').trim() || '待分类';
        const note = (($('paperNote') || {}).value || '').trim();
        const kindBtn = document.querySelector('[data-act="paper-kind"].on');
        const kind = kindBtn ? kindBtn.getAttribute('data-kind') : 'file';
        if (!name) { toast('先写个名称'); return; }
        if (kind === 'text') {
          const text = (($('paperText') || {}).value || '').trim();
          if (!text) { toast('先写点内容'); return; }
          const base = name.replace(/[\\/:*?"<>|]/g, '_').slice(0, 80) || '资料';
          const file = new File([text], base + '.txt', { type: 'text/plain' });
          await uploadFile(file, null, category, false, false, name, note);
        } else {
          const input = $('paperFile');
          const file = input && input.files && input.files[0];
          if (!file) { toast('先选择要上传的文件'); return; }
          await uploadFile(file, null, category, false, false, name, note);
        }
      })();
      return;
    }
    if (act === 'new-record') { openRecordModal(''); return; }
    if (act === 'edit-record') { openRecordModal(b.getAttribute('data-id')); return; }
    if (act === 'record-history') { openRecordHistory(b.getAttribute('data-id')); return; }
    if (act === 'record-filter') {
      recordFilter = b.getAttribute('data-cat') || '';
      renderRecords();
      return;
    }
    if (act === 'save-record') {
      const id = b.getAttribute('data-id') || '';
      const content = (($('recordText') || {}).value || '').trim();
      const title = (($('recordTitle') || {}).value || '').trim().slice(0, 60);
      const paperId = ($('recordPaper') || {}).value || '';
      const category = (($('recordCategory') || {}).value || '').trim();
      if (!content) { toast('先写点记录内容'); return; }
      ensureCategory(category);
      const paper = db.filesCache.find((f) => f.id === paperId);
      const paperName = paper ? paper.name : '';
      const now = new Date().toISOString();
      if (id) {
        const rec = (db.records || []).find((x) => x.id === id);
        if (rec) {
          const before = String(rec.content || '').length;
          pushRecordHistory(rec, content.length - before);
          Object.assign(rec, { title: title, paperId: paperId, paperName: paperName, category: category, content: content, updatedAt: now });
        }
      } else {
        const rec = {
          id: uid(), title: title, paperId: paperId, paperName: paperName, category: category,
          content: content, createdAt: now, updatedAt: now,
        };
        pushRecordHistory(rec, content.length, true);
        db.records.push(rec);
      }
      save();
      clearDraft();
      closeModal();
      renderRecords();
      logLine('I', (id ? '记录已更新' : '记录已保存') + ' · ' + (category || '未分类') + ' · ' + content.length + ' 字');
      toast(id ? '记录已更新' : '记录已保存');
      return;
    }
    if (act === 'delete-record') {
      const id = b.getAttribute('data-id');
      if (!confirm('移入垃圾站？保留 ' + TRASH_KEEP_DAYS + ' 天，期间可以还原。')) return;
      const rec = (db.records || []).find((x) => x.id === id);
      if (!rec) return;
      db.records = (db.records || []).filter((x) => x.id !== id);
      db.trashCache.unshift(Object.assign({}, rec, { kind: 'record', trashed: true, trashedAt: new Date().toISOString() }));
      save();
      logLine('I', '移入垃圾站记录 · ' + (rec.category || '未分类'));
      closeModal();
      renderRecords();
      toast('已移入垃圾站，可在「我的」里还原');
      return;
    }
    if (act === 'upload-file') {
      replaceFileId = null;
      const input = $('fileAny');
      if (input) input.click();
      return;
    }
    if (act === 'sync-files') {
      (async () => {
        await syncFiles(false);
      })();
      return;
    }
    if (act === 'file-view') {
      const id = b.getAttribute('data-id');
      if (modal && !modal.classList.contains('hidden')) closeModal();
      const f = db.filesCache.find((x) => x.id === id);
      if (f && isTextFile(f)) openTextPaper(f);
      else openViewer(id);
      return;
    }
    if (act === 'file-detail') { openFileDetail(b.getAttribute('data-id')); return; }
    if (act === 'save-local-edit') {
      const id = b.getAttribute('data-id');
      const e = readFileEditForm();
      const f = db.filesCache.find((x) => x.id === id);
      if (!f) return;
      f.name = e.name || f.name;
      f.category = e.category || '待分类';
      ensureCategory(f.category);
      f.note = e.note;
      f.updatedAt = new Date().toISOString();
      delete db.fileEdits[id];
      save();
      toast('已保存到本机');
      openFileDetail(id);
      renderFiles();
      return;
    }
    if (act === 'push-file-edit') {
      const id = b.getAttribute('data-id');
      const e = readFileEditForm();
      const f = db.filesCache.find((x) => x.id === id);
      if (!f) return;
      f.name = e.name || f.name;
      f.category = e.category || '待分类';
      ensureCategory(f.category);
      f.note = e.note;
      f.updatedAt = new Date().toISOString();
      delete db.fileEdits[id];
      save();
      toast('已保存到本机');
      closeModal();
      renderFiles();
      return;
    }
    if (act === 'replace-file') {
      replaceFileId = b.getAttribute('data-id');
      closeModal();
      const input = $('fileAny');
      if (input) input.click();
      return;
    }
    if (act === 'open-file') {
      const f = db.filesCache.find((x) => x.id === b.getAttribute('data-id'));
      if (f) { if (viewer) closeViewer(); openExternalFile(f); }
      return;
    }
    if (act === 'view-file') {
      const id = b.getAttribute('data-id');
      const f = db.filesCache.find((x) => x.id === id);
      if (f && isTextFile(f)) { openTextPaper(f); return; }
      openViewer(id, { inApp: true });
      return;
    }
    if (act === 'open-external') {
      const f = db.filesCache.find((x) => x.id === b.getAttribute('data-id'));
      if (f) { closePicker(); openExternalFile(f); }
      return;
    }
    if (act === 'open-marked') {
      const f = db.filesCache.find((x) => x.id === b.getAttribute('data-id'));
      if (!f || !f.marked) return;
      openViewer(f.id, { marked: true });
      return;
    }
    if (act === 'viewer-close') { closeViewer(); return; }
    if (act === 'viewer-panel') { toggleViewerPanel(); return; }
    if (act === 'viewer-panel-close') { collapseViewerPanel(); return; }
    if (act === 'vcolor') { setViewerColor(b.getAttribute('data-color')); return; }
    if (act === 'viewer-eye') { toggleViewerMarks(); return; }
    if (act === 'vtool') { vtool(b.getAttribute('data-tool')); return; }
    if (act === 'viewer-undo') { undoViewerMarks(); return; }
    if (act === 'viewer-clear') { clearViewerPage(); return; }
    if (act === 'viewer-clear-all') { clearViewerAll(); return; }
    if (act === 'viewer-done') {
      saveViewerMarks();
      exitAnnotation();
      return;
    }
    if (act === 'viewer-more') {
      const menu = $('viewerMenu');
      if (menu) menu.classList.toggle('hidden');
      return;
    }
    if (act === 'viewer-detail') {
      const id = b.getAttribute('data-id');
      closeViewer();
      openFileDetail(id);
      return;
    }
    if (act === 'viewer-switch') {
      const id = b.getAttribute('data-id');
      const toMarked = b.getAttribute('data-to') === 'marked';
      closeViewer();
      openViewer(id, { marked: toMarked });
      return;
    }
    if (act === 'goto-page') { goToPage(Number(b.getAttribute('data-page'))); return; }
    if (act === 'docx-copy') { copyDocxSelection(); return; }
    if (act === 'docx-note') { addDocxSelectionToNote(); return; }
    if (act === 'viewer-upload') { uploadViewerMarks(); return; }
    if (act === 'delete-file') {
      const id = b.getAttribute('data-id');
      if (!confirm('移入垃圾站？保留 ' + TRASH_KEEP_DAYS + ' 天，期间可以还原。')) return;
      const f = db.filesCache.find((x) => x.id === id);
      if (!f) return;
      // 文件也挪进 trash/，不然垃圾站里只剩一条记录、原件早没了
      if (f.fileName && docsNative()) {
        try { Native.trashDoc(f.fileName); } catch (e) {}
      }
      blobCache.delete(id);
      db.filesCache = db.filesCache.filter((x) => x.id !== id);
      db.trashCache.unshift(Object.assign({}, f, { kind: 'file', trashed: true, trashedAt: new Date().toISOString() }));
      delete db.fileEdits[id];
      save();
      logLine('I', '移入垃圾站 ' + f.name + ' · ' + (f.fileName || '无文件'));
      toast('已移入垃圾站，可在「我的」里还原');
      closeModal();
      renderFiles();
      return;
    }
    if (act === 'open-logs') { openLogs(); return; }
    if (act === 'export-all-data') { exportAllData(); return; }
    if (act === 'logs-refresh') { openLogs(); return; }
    if (act === 'logs-clear') { clearLogs(); return; }
    if (act === 'open-docs-path') { openDocsPath(); return; }
    if (act === 'scan-docs') { scanDocs(); return; }
    if (act === 'import-orphans') { importOrphanDocs(); return; }
    if (act === 'open-trash') {
      const purged = pruneTrash();
      if (purged) save();
      trashReturnTab = tab;
      fileTrashMode = true;
      if (tab !== 'files') {
        showTab('files');
        markTab(trashReturnTab);   // 底部高亮停在来的那一页，垃圾站当作它的子页
      } else renderFiles();
      if (purged) toast('已自动清掉 ' + purged + ' 个超过 ' + TRASH_KEEP_DAYS + ' 天的项目');
      return;
    }
    if (act === 'close-trash') {
      fileTrashMode = false;
      const back = trashReturnTab;
      trashReturnTab = 'files';
      if (back === 'me' || back === 'records') showTab(back);
      else renderFiles();
      return;
    }
    if (act === 'restore-file') {
      const id = b.getAttribute('data-id');
      const x = db.trashCache.find((y) => y.id === id);
      if (!x) return;
      db.trashCache = db.trashCache.filter((y) => y.id !== id);
      const restored = Object.assign({}, x);
      delete restored.trashed;
      delete restored.trashedAt;
      delete restored.kind;
      if (x.kind === 'record') {
        db.records = db.records || [];
        db.records.push(restored);
        save();
        toast('已还原到记录');
        if (!db.trashCache.length) fileTrashMode = false;
        renderRecords();
        return;
      }
      db.filesCache.push(restored);
      db.filesCache.sort((a, b) => (a.no || 0) - (b.no || 0));
      // 文件也跟着从 trash/ 挪回来
      if (x.fileName && docsNative()) {
        try { Native.restoreDoc(x.fileName); } catch (e) {}
      }
      save();
      logLine('I', '从垃圾站还原 ' + (x.name || x.title || x.id) + (x.kind === 'record' ? ' · 记录' : ' · 资料'));
      toast('已还原到资料库');
      if (!db.trashCache.length) fileTrashMode = false;
      renderFiles();
      return;
    }
    if (act === 'purge-file') {
      const id = b.getAttribute('data-id');
      const item = (db.trashCache || []).find((x) => x.id === id);
      const isRec = !!(item && item.kind === 'record');
      if (!confirm(isRec ? '彻底删除？这条记录将无法恢复。' : '彻底删除？这会删掉本机保存的原件，不能恢复。')) return;
      (async () => {
        try {
          if (!isRec) {
            if (item && item.fileName && docsNative()) {
              try { Native.purgeDoc(item.fileName); } catch (e) {}
            } else {
              await localDelete(id);
            }
            blobCache.delete(id);
          }
          db.trashCache = db.trashCache.filter((x) => x.id !== id);
          save();
          logLine('I', '彻底删除 ' + (isRec ? '记录' : '资料') + ' ' + (item && (item.name || item.title) || id));
          toast(db.trashCache.length ? '已彻底删除' : '垃圾站已空，已返回');
          if (!db.trashCache.length) fileTrashMode = false;
          if (tab === 'records') renderRecords();
          else renderFiles();
        } catch (err) {
          logLine('E', '彻底删除失败：' + err.message);
          toast('彻底删除失败：' + err.message);
        }
      })();
      return;
    }
    if (act === 'upload-mode-ok') {
      const cb = uploadModeResolve;
      uploadModeResolve = null;
      const raw = !!($('rawUpload') && $('rawUpload').checked);
      closeModal();
      if (cb) cb({ ok: true, raw });
      return;
    }
    if (act === 'upload-mode-cancel') {
      const cb = uploadModeResolve;
      uploadModeResolve = null;
      closeModal();
      if (cb) cb({ ok: false, raw: false });
      return;
    }

    if (act === 'close-modal') { tryCloseModal(); return; }
    if (act === 'drop-draft') { restoreDraftBaseline(); return; }
    if (act === 'draft-save') {
      const btn = formSaveButton();
      closePicker();
      if (btn) btn.click();
      return;
    }
    if (act === 'draft-discard') {
      closePicker();
      clearDraft();
      closeModal();
      toast('已丢弃这次修改');
      return;
    }
  });

  document.addEventListener('focusin', function (e) {
    if (e.target && e.target.id === 'pickerPaperSearch') renderPickerPapers(e.target.value);
  });

  document.addEventListener('input', function (e) {
    if (e.target && e.target.id === 'fileSearch') {
      fileQuery = e.target.value || '';
      renderFiles();
      const box = $('fileSearch');
      if (box) { box.focus(); try { box.setSelectionRange(box.value.length, box.value.length); } catch (err) {} }
    }
    if (e.target && e.target.id === 'recordSearch') {
      recordQuery = e.target.value || '';
      renderRecords();
      const box = $('recordSearch');
      if (box) { box.focus(); try { box.setSelectionRange(box.value.length, box.value.length); } catch (err) {} }
    }
    if (e.target && e.target.id === 'pickerPaperSearch') renderPickerPapers(e.target.value);
    if (e.target && e.target.id === 'catFilterSearch') {
      const box = $('catFilterChips');
      if (box) box.innerHTML = catFilterChips(e.target.value);
    }
    if (e.target && e.target.id === 'vmNote') {
      saveViewerMarks();
    }
  });

  document.addEventListener('change', function (e) {
    const el = e.target;
    if (!el) return;
    if (el.id === 'catAll') {
      Array.prototype.forEach.call(document.querySelectorAll('.cat-check'), (x) => { x.checked = !!el.checked; });
      updateCategorySelection();
      return;
    }
    if (el.id === 'paperFile') {
      const f = el.files && el.files[0];
      updatePaperPickZone(f);
      if (f) {
        const nameEl = $('paperName');
        if (nameEl && !nameEl.value.trim()) {
          nameEl.value = String(f.name || '').replace(/\.[^.]+$/, '').slice(0, 80);
        }
      }
      return;
    }
    if (el.classList && el.classList.contains('cat-check')) updateCategorySelection();
  });

  // 文件选择
  document.addEventListener('keydown', function (e) {
    if (e.key === 'Enter' && e.target && e.target.id === 'adminFbSearch') {
      e.preventDefault();
      searchAdminFeedback();
      return;
    }
    if (e.key === 'Enter' && e.target && e.target.id === 'newCatName') {
      e.preventDefault();
      createCategoryFromInput();
      return;
    }
    if (e.key === 'Enter' && e.target && e.target.id === 'quickCatName') {
      e.preventDefault();
      createQuickCategory();
      return;
    }
    if (e.key === 'Enter' && e.target && e.target.id === 'pickerNewCat') {
      e.preventDefault();
      const btn = document.querySelector('[data-act="picker-create-cat"]');
      if (btn) btn.click();
      return;
    }
    if (e.key === 'Enter' && e.target && ['authName', 'authPassword', 'authPassword2', 'authInvite'].includes(e.target.id)) {
      e.preventDefault();
      submitAuth();
    }
  });
  async function importFileList(files) {
    if (!files || !files.length) return;
    let raw = false;
    if (files.some(isImageUpload)) {
      const opt = await askUploadMode(files);
      if (!opt.ok) return;
      raw = !!opt.raw;
    }
    let done = 0;
    for (let i = 0; i < files.length; i++) {
      const f = files[i];
      if (files.length > 1) toast('正在上传 ' + (i + 1) + ' / ' + files.length + '：' + f.name);
      const ok = await uploadFile(f, undefined, null, files.length > 1, raw && isImageUpload(f));
      if (ok) done++;
    }
    if (files.length > 1) {
      await syncFiles(true);
      if (tab === 'files') renderFiles();
      toast(done === files.length ? '已上传 ' + done + ' 个文件' : '上传完成 ' + done + ' / ' + files.length + '，失败的已提示');
    }
  }

  const anyInput = $('fileAny');
  if (anyInput) anyInput.addEventListener('change', async function () {
    const files = Array.from(this.files || []);
    const target = replaceFileId;
    this.value = '';
    replaceFileId = null;
    if (!files.length) return;
    let raw = false;
    if (files.some(isImageUpload)) {
      const opt = await askUploadMode(files);
      if (!opt.ok) return;
      raw = !!opt.raw;
    }
    if (target) { uploadFile(files[0], target, undefined, false, raw && isImageUpload(files[0])); return; }
    await importFileList(files);
  });

  let dragDepth = 0;
  function canDropFiles() {
    return !QB.hasNative() && !authScreen && tab === 'files' && !fileTrashMode &&
      modal.classList.contains('hidden') &&
      (!picker || picker.classList.contains('hidden')) &&
      (!viewer || viewer.classList.contains('hidden'));
  }
  function isFileDrag(e) {
    const dt = e && e.dataTransfer;
    if (!dt || !dt.types) return false;
    for (let i = 0; i < dt.types.length; i++) if (String(dt.types[i]) === 'Files') return true;
    return false;
  }
  function setDropOverlay(on) {
    const el = $('dropOverlay');
    if (!el) return;
    el.classList.toggle('hidden', !on);
    el.setAttribute('aria-hidden', on ? 'false' : 'true');
  }
  window.addEventListener('dragenter', function (e) {
    if (!isFileDrag(e) || !canDropFiles()) return;
    e.preventDefault();
    dragDepth++;
    setDropOverlay(true);
  });
  window.addEventListener('dragover', function (e) {
    if (!isFileDrag(e) || !canDropFiles()) return;
    e.preventDefault();
    if (e.dataTransfer) e.dataTransfer.dropEffect = 'copy';
  });
  window.addEventListener('dragleave', function (e) {
    if (!isFileDrag(e)) return;
    dragDepth = Math.max(0, dragDepth - 1);
    if (!dragDepth) setDropOverlay(false);
  });
  window.addEventListener('drop', function (e) {
    if (!isFileDrag(e) || !canDropFiles()) return;
    e.preventDefault();
    dragDepth = 0;
    setDropOverlay(false);
    const files = Array.from((e.dataTransfer && e.dataTransfer.files) || []);
    if (files.length) importFileList(files);
  });

  // ── 账户（单机）：账户名会出现在局域网里，让对面认得出是同一个账户 ─────────
  // 现在只有名字和 id；以后多设备同步（服务器时间戳）会用同一个 id 串起来
  const ACCOUNT_KEY = 'qb.account.v1';
  let accountDb = null;
  function accountLoad() {
    let d = null;
    try { d = JSON.parse(localStorage.getItem(ACCOUNT_KEY) || 'null'); } catch (e) {}
    if (!d || typeof d !== 'object') d = {};
    if (!d.id) d.id = 'ac-' + uid();
    if (typeof d.name !== 'string') d.name = '';
    if (!d.createdAt) d.createdAt = Date.now();
    return d;
  }
  function accountSave() {
    try { localStorage.setItem(ACCOUNT_KEY, JSON.stringify(accountDb)); } catch (e) {}
  }
  function accountName() { return String((accountDb && accountDb.name) || '').trim(); }
  function accountShortId() { return String((accountDb && accountDb.id) || '').replace(/^ac-/, '').slice(-6); }
  // 局域网显示名直接跟账号名走：登录时用服务器账号名，本机模式用本机账号名；没命名时退回设备名
  function accountLabel() {
    if (isLoggedIn()) return String(currentUser.name || '').trim() || (lanDb && lanDb.name) || '未命名账户';
    return accountName() || (lanDb && lanDb.name) || '未命名账户';
  }
  function accountForLan() {
    if (isLoggedIn()) return { id: currentUser.id || '', name: accountLabel() };
    return { id: accountDb ? accountDb.id : '', name: accountLabel() };
  }
  function lanPushAccountMeta() {
    const acc = accountForLan();
    try {
      if (QB.hasNative() && window.Native.lanSetMeta) {
        Native.lanSetMeta(JSON.stringify({ id: lanDb.id, name: lanDb.name, account: acc.name }));
      }
    } catch (e) {}
    if (lanHost) {
      try { lanHttp('/host/code', 'POST', { account: acc.name, accountId: acc.id }).catch(() => {}); } catch (e) {}
    }
  }

  function openAccountRename() {
    const cur = accountName();
    showPicker('<div class="picker-head"><b>用户名</b></div>' +
      '<div class="picker-body"><div class="field"><label>用户名</label>' +
      '<input id="accountNameInput" class="text" maxlength="20" autocomplete="off" placeholder="例如 小王的题库" value="' + esc(cur) + '">' +
      '<div class="hint">会作为局域网名称显示；留空时显示本机名称。</div></div></div>' +
      '<div class="picker-new"><button class="btn" data-act="close-picker">取消</button>' +
      '<button class="btn primary" data-act="account-rename-save">保存</button></div>');
  }
  function accountSaveName(name) {
    accountDb.name = String(name || '').trim().slice(0, 20);
    accountDb.updatedAt = Date.now();
    accountSave();
    lanPushAccountMeta();
  }

  // ── 局域网同步：配对 → 选方向/文件 → 双方确认 → 传数据 ────────────
  const LAN_KEY = 'qb.lan.v1';
  const LAN_PORT = 8787;
  const LAN_MAX_FILE = 8 * 1024 * 1024;
  let lanDb = null;
  let lanIncoming = [];      // 本机收到、等用户确认的配对 / 同步请求
  let lanPage = null;        // 同步页状态（null = 没打开）
  let lanPollTimer = 0;
  let lanBusy = false;
  let lanFlowSeq = 0;        // 离开当前页面/重选设备后，让还在等待的请求尽快停下
  let lanProbing = false;

  function lanDelay(ms) { return new Promise((r) => setTimeout(r, ms)); }

  function lanNewCode() { return String(Math.floor(100000 + Math.random() * 900000)); }
  function lanNewKey() {
    let s = '';
    const abc = 'abcdef0123456789';
    for (let i = 0; i < 32; i++) s += abc.charAt(Math.floor(Math.random() * 16));
    return s;
  }
  function lanLoad() {
    let d = null;
    try { d = JSON.parse(localStorage.getItem(LAN_KEY) || 'null'); } catch (e) {}
    if (!d || typeof d !== 'object') d = {};
    if (!d.id) d.id = 'dev-' + uid();
    if (!d.name) d.name = QB.hasNative() ? '我的手机' : '这台电脑';
    if (!d.code) d.code = lanNewCode();
    if (!Array.isArray(d.peers)) d.peers = [];
    d.port = Number(d.port) || LAN_PORT;
    return d;
  }
  if (!lanDb) lanDb = lanLoad();
  if (!accountDb) accountDb = accountLoad();

  // 电脑端：页面由 tools/lan-host.mjs 提供（地址就是 8787），服务由 Node 进程跑，
  // 这里页面自己不能再开端口，需要把"本机服务"切到那个进程上。
  let lanHost = null;
  let lanHostFull = null;
  let lanHostSyncAt = 0;
  let lanHostNewSync = false;
  function lanIsHostPage() {
    // 是不是跑在电脑端页面里，靠同源 /host/info 探测（普通网页没有这个接口会退回自己当客户端）
    return !QB.hasNative();
  }
  async function lanHostProbe() {
    if (!lanIsHostPage()) return null;
    try {
      const r = await lanHttp('/host/info', 'GET');
      lanHost = r;
      if (r.code) lanDb.code = String(r.code);
      if (r.id) lanDb.id = r.id;
      if (r.name) lanDb.name = r.name;
      if (r.account && !accountName() && !isLoggedIn()) { accountDb.name = String(r.account).slice(0, 20); accountSave(); }
      if (r.accountId && !accountDb.syncedId && !isLoggedIn()) { accountDb.syncedId = String(r.accountId); accountSave(); }
      lanDb.port = LAN_PORT;
      const pr = await lanHttp('/host/peers', 'GET');
      if (pr && Array.isArray(pr.peers)) {
        for (const p of pr.peers) {
          const ex = (lanDb.peers || []).find((x) => x.id === p.id);
          if (ex) Object.assign(ex, p); else lanDb.peers.push(p);
        }
      }
      lanSaveState();
      lanPushAccountMeta();
    } catch (e) {
      lanHost = null;
    }
    return lanHost;
  }
  async function lanHostCheckStore() {
    if (!lanHost) return;
    try {
      const st = await lanHttp('/host/store', 'GET');
      lanHostFull = st;
      lanHostSyncAt = Number(st.syncAt) || 0;
      lanHostNewSync = lanHostSyncAt > Number(lanDb.hostSyncAt || 0);
      if (lanPage) renderLanPage();
    } catch (e) {}
  }
  let lanHostSig = '';
  let lanHostMirrorTimer = 0;
  // 电脑端页面：把记录/分类镜像给本地 Node 服务，平板来拉时才拿得到
  function lanHostMirrorSoon() {
    let on = false;
    try { on = !!lanHost; } catch (e) { on = false; }
    if (!on) return;
    clearTimeout(lanHostMirrorTimer);
    lanHostMirrorTimer = setTimeout(() => {
      try {
        lanHttp('/host/store', 'POST', {
          records: db.records || [],
          categories: db.categories || [],
        }).catch(() => {});
      } catch (e) {}
    }, 700);
  }
  // 电脑端上传的资料文件也镜像一份，平板才拉得到
  async function lanHostMirrorFile(meta, blob) {
    let on = false;
    try { on = !!lanHost; } catch (e) { on = false; }
    if (!on || !meta || !blob || blob.size > 8 * 1024 * 1024) return;
    try {
      const data = await lanBlobToB64(blob);
      await lanHttp('/host/file', 'POST', {
        id: meta.id, name: meta.name, ext: meta.ext, mime: meta.mime, category: meta.category, data,
      });
    } catch (e) {}
  }
  async function lanHostPullIncoming() {
    if (!lanHost) return;
    try {
      const r = await lanHttp('/host/incoming', 'GET');
      const items = (r && r.items) || [];
      const sig = JSON.stringify(items.map((x) => [x.kind, x.requestId || (x.plan && x.plan.id), x.status || (x.plan && x.plan.status)]));
      if (sig === lanHostSig) return;
      lanHostSig = sig;
      lanIncoming = lanIncoming.filter((x) => !x.__host).concat(items.map((x) => Object.assign({}, x, { __host: true })));
      if (lanPage) renderLanPage();
    } catch (e) {}
  }

  function lanSaveState() {
    try {
      localStorage.setItem(LAN_KEY, JSON.stringify({
        id: lanDb.id, name: lanDb.name, code: lanDb.code, port: lanDb.port, peers: lanDb.peers, hostSyncAt: lanDb.hostSyncAt || 0,
      }));
    } catch (e) {}
  }

  function lanPeerByKey(key) {
    if (!key) return null;
    return (lanDb.peers || []).find((p) => p.key === key) || null;
  }
  // 虚拟网卡（198.18/169.254/常见 100、211 段）排后面，优先真实内网地址
  function lanPickIp(ips) {
    const list = (ips || []).filter((ip) => /^\d+\.\d+\.\d+\.\d+$/.test(String(ip)));
    const rank = (ip) => {
      if (/^192\.168\.(100|211)\./.test(ip)) return 9;
      if (/^198\.18\./.test(ip)) return 8;
      if (/^169\.254\./.test(ip)) return 7;
      if (/^192\.168\./.test(ip)) return 1;
      if (/^10\./.test(ip)) return 2;
      if (/^172\.(1[6-9]|2\d|3[01])\./.test(ip)) return 3;
      return 5;
    };
    return list.sort((a, b) => rank(a) - rank(b))[0] || '';
  }
  function lanSelfAddr() {
    try {
      if (QB.hasNative() && window.Native.lanInfo) {
        const info = JSON.parse(Native.lanInfo() || '{}');
        const ip = lanPickIp(info.ips);
        if (ip) return ip;
      }
    } catch (e) {}
    if (lanHost) {
      const ip = lanPickIp(lanHost.ips);
      if (ip) return ip;
    }
    const h = location.hostname;
    if (h && h !== 'localhost' && h !== '127.0.0.1') return h;
    return '127.0.0.1';
  }
  function lanNormalizeAddr(addr) {
    let a = String(addr || '').trim();
    if (!a) throw new Error('先填对方地址');
    if (!/^http:\/\//i.test(a)) a = 'http://' + a;
    a = a.replace(/\/+$/, '');
    if (!/:\d+$/.test(a)) a += ':' + LAN_PORT;
    return a;
  }

  const lanNativeWaiters = new Map();
  let lanNativeSeq = 0;
  function lanNativeDone(id, text) {
    const key = String(id || '');
    const done = lanNativeWaiters.get(key);
    if (!done) return;
    lanNativeWaiters.delete(key);
    done(text == null ? '' : String(text));
  }
  window.__qbLanFetchDone = function (id, text) { lanNativeDone(id, text); };
  window.__qbLanScanDone = function (id, text) { lanNativeDone(id, text); };
  function lanNativeCall(start, timeoutMs) {
    const ms = Number(timeoutMs) > 0 ? Number(timeoutMs) : 45000;
    return new Promise((resolve, reject) => {
      const id = 'lan-' + (++lanNativeSeq) + '-' + Date.now();
      const timer = setTimeout(() => {
        if (!lanNativeWaiters.delete(id)) return;
        reject(new Error('对方响应超时'));
      }, ms);
      lanNativeWaiters.set(id, (text) => { clearTimeout(timer); resolve(text); });
      try { start(id); } catch (e) { clearTimeout(timer); lanNativeWaiters.delete(id); reject(e); }
    });
  }
  function lanNativeFetchAsync(url, method, body, key, timeoutMs) {
    const ms = Number(timeoutMs) > 0 ? Number(timeoutMs) : 45000;
    return lanNativeCall((id) => {
      Native.lanFetchAsync(url, method || 'GET', body == null ? '' : JSON.stringify(body), key || '', ms, id);
    }, ms + 1500);
  }
  function lanNativeScanAsync(timeoutMs) {
    const ms = Number(timeoutMs) > 0 ? Number(timeoutMs) : 8000;
    return lanNativeCall((id) => { Native.lanScanAsync(id); }, ms);
  }

  async function lanHttp(url, method, body, key, timeoutMs) {
    const ms = Number(timeoutMs) > 0 ? Number(timeoutMs) : 45000;
    let text = '';
    if (QB.hasNative() && window.Native.lanFetchAsync) {
      text = await lanNativeFetchAsync(url, method, body, key, ms);
    } else if (QB.hasNative() && window.Native.lanFetch) {
      text = String(Native.lanFetch(url, method || 'GET', body == null ? '' : JSON.stringify(body), key || '') || '');
    } else {
      const headers = {};
      if (key) headers['X-QB-Key'] = key;
      if (body != null) headers['Content-Type'] = 'application/json';
      const ctrl = typeof AbortController !== 'undefined' ? new AbortController() : null;
      const timer = ctrl ? setTimeout(() => ctrl.abort(), ms) : 0;
      try {
        const res = await fetch(url, {
          method: method || 'GET',
          headers,
          body: body == null ? undefined : JSON.stringify(body),
          signal: ctrl ? ctrl.signal : undefined,
        });
        text = await res.text();
      } catch (e) {
        if (e && e.name === 'AbortError') throw new Error('对方响应超时');
        throw e;
      } finally {
        if (timer) clearTimeout(timer);
      }
    }
    let obj = null;
    try { obj = JSON.parse(text || '{}'); } catch (e) { throw new Error('对方返回的内容看不懂：' + String(text).slice(0, 60)); }
    if (obj && obj.__error) throw new Error(obj.__error);
    if (!obj || obj.ok === false) throw new Error((obj && obj.error) || '对方拒绝了请求');
    return obj;
  }

  function lanB64Encode(str) { return btoa(unescape(encodeURIComponent(str))); }
  function lanB64Decode(b64) { return decodeURIComponent(escape(atob(b64))); }
  function lanBlobToB64(blob) {
    return new Promise((resolve, reject) => {
      const fr = new FileReader();
      fr.onload = () => {
        const s = String(fr.result || '');
        resolve(s.slice(s.indexOf(',') + 1));
      };
      fr.onerror = () => reject(fr.error || new Error('读取文件失败'));
      fr.readAsDataURL(blob);
    });
  }
  function lanB64ToBlob(b64, mime) {
    const bin = atob(b64 || '');
    const arr = new Uint8Array(bin.length);
    for (let i = 0; i < bin.length; i++) arr[i] = bin.charCodeAt(i);
    return new Blob([arr], { type: mime || 'application/octet-stream' });
  }

  // 本机作为“被同步方”的接口处理
  async function lanExportData(items) {
    items = items || {};
    const out = { records: [], categories: [], files: [] };
    if (items.records) out.records = (db.records || []).map((r) => JSON.parse(JSON.stringify(r)));
    if (items.categories) out.categories = (db.categories || []).slice();
    for (const sel of (items.files || [])) {
      const id = sel && sel.id ? sel.id : sel;
      const f = (db.filesCache || []).find((x) => x.id === id);
      if (!f || (Number(f.size) || 0) > LAN_MAX_FILE) continue;
      const rec = await localGet(f.id);
      if (!rec || !rec.blob) continue;
      const b64 = await lanBlobToB64(rec.blob);
      out.files.push({
        id: f.id, name: f.name, ext: f.ext, mime: f.mime,
        category: f.category, size: f.size, data: b64,
      });
    }
    return out;
  }

  async function lanImportData(data, fromName) {
    let recN = 0, fileN = 0, catN = 0;
    (data.categories || []).forEach((c) => {
      if (c && db.categories.indexOf(c) < 0) { db.categories.push(c); catN++; }
    });
    (data.records || []).forEach((r) => {
      if (!r || !r.id) return;
      const old = (db.records || []).find((x) => x.id === r.id);
      if (old) Object.assign(old, r); else db.records.push(r);
      recN++;
    });
    for (const f of (data.files || [])) {
      if (!f || !f.data) continue;
      let blob;
      try { blob = lanB64ToBlob(f.data, f.mime); } catch (e) { continue; }
      if (!blob.size) continue;
      let name = String(f.name || '同步资料');
      if (!localExt(name)) name += '.txt';
      if ((db.filesCache || []).some((x) => x.name === name)) {
        name = name.replace(/(\.[^./]+)$/, '（来自' + String(fromName || '对方') + '）$1');
      }
      try {
        const meta = await saveLocalFile(new File([blob], name, { type: f.mime || 'application/octet-stream' }), {
          presetCategory: f.category || '待分类',
          presetName: name,
        });
        if (meta) fileN++;
      } catch (e) {}
    }
    save();
    if (tab === 'files') renderFiles();
    if (tab === 'records') renderRecords();
    return { records: recN, files: fileN, categories: catN };
  }

  function lanReplyTo(id, status, obj) {
    try {
      const b64 = lanB64Encode(JSON.stringify(obj));
      if (window.Native && Native.lanReply) Native.lanReply(String(id), status, b64);
    } catch (e) {}
  }

  async function lanServe(id, method, path, body, key) {
    let parsed;
    try { parsed = new URL('http://qb' + path); } catch (e) { lanReplyTo(id, 400, { ok: false, error: '路径不对' }); return; }
    const p = parsed.pathname;
    const q = {};
    parsed.searchParams.forEach((v, k) => { q[k] = v; });
    const bodyObj = body || {};

    try {
      if (p === '/qb/info' && method === 'GET') {
        // 不返回配对码：配对码只显示在本机屏幕上，不能让局域网里任何人一问就有
        lanReplyTo(id, 200, {
          ok: true, id: lanDb.id, name: lanDb.name, port: lanDb.port,
          account: accountLabel(), accountId: accountForLan().id,
          version: appVersion(),
          records: (db.records || []).length,
          files: (db.filesCache || []).length,
        });
        return;
      }
      if (p === '/qb/pair/request' && method === 'POST') {
        // 两种配对方式：code=输对屏幕上的配对码；confirm=不输码，等本机的人点“接受”
        const via = bodyObj.mode === 'confirm' ? 'confirm' : 'code';
        if (via === 'code' && String(bodyObj.code || '') !== String(lanDb.code)) {
          lanReplyTo(id, 403, { ok: false, error: '配对码不对' });
          return;
        }
        const requestId = 'pair-' + uid();
        const from = bodyObj.from || {};
        lanIncoming.push({ kind: 'pair', requestId, from, via, at: Date.now(), status: 'pending', key: '' });
        lanRefreshUiSoon();
        if (!lanPage || lanPage.step !== 'home') toast('有设备想配对，请在「我的 → 局域网同步」里确认');
        lanReplyTo(id, 200, { ok: true, requestId });
        return;
      }
      if (p === '/qb/pair/status' && method === 'GET') {
        const it = lanIncoming.find((x) => x.kind === 'pair' && x.requestId === q.requestId);
        if (!it) { lanReplyTo(id, 404, { ok: false, error: '找不到这个配对请求' }); return; }
        lanReplyTo(id, 200, { ok: true, status: it.status, key: it.key || '' });
        return;
      }

      const peer = lanPeerByKey(key);
      if (!peer) { lanReplyTo(id, 403, { ok: false, error: '这台设备还没和对方配对' }); return; }

      if (p === '/qb/snapshot' && method === 'GET') {
        lanReplyTo(id, 200, {
          ok: true,
          device: lanDb.name,
          records: (db.records || []).map((r) => ({
            id: r.id, title: r.title || '', category: r.category || '',
            content: String(r.content || '').slice(0, 80),
            size: String(r.content || '').length,
            updatedAt: r.updatedAt || r.createdAt || '',
          })),
          categories: (db.categories || []).slice(),
          files: (db.filesCache || []).map((f) => ({
            id: f.id, name: f.name, size: Number(f.size) || 0,
            ext: f.ext || '', category: f.category || '', mime: f.mime || '',
          })),
        });
        return;
      }
      if (p === '/qb/sync/plan' && method === 'POST') {
        const plan = {
          id: 'plan-' + uid(),
          dir: bodyObj.dir === 'push' ? 'push' : 'pull',
          from: bodyObj.from || { id: peer.id, name: peer.name },
          items: bodyObj.items || {},
          preview: bodyObj.preview || {},
          status: 'pending',
          at: Date.now(),
        };
        lanIncoming.push({ kind: 'plan', plan });
        lanRefreshUiSoon();
        if (!lanPage || lanPage.step !== 'home') toast('有设备请求同步，请在「我的 → 局域网同步」里确认');
        lanReplyTo(id, 200, { ok: true, planId: plan.id });
        return;
      }
      if (p === '/qb/sync/status' && method === 'GET') {
        const it = lanIncoming.find((x) => x.kind === 'plan' && x.plan.id === q.planId);
        if (!it) { lanReplyTo(id, 404, { ok: false, error: '找不到这个同步请求' }); return; }
        lanReplyTo(id, 200, { ok: true, status: it.plan.status, error: it.plan.reason || '' });
        return;
      }
      if (p === '/qb/sync/export' && method === 'GET') {
        const it = lanIncoming.find((x) => x.kind === 'plan' && x.plan.id === q.planId);
        if (!it) { lanReplyTo(id, 404, { ok: false, error: '找不到这个同步请求' }); return; }
        if (it.plan.dir !== 'pull') { lanReplyTo(id, 400, { ok: false, error: '方向不对' }); return; }
        if (it.plan.status !== 'accepted') { lanReplyTo(id, 403, { ok: false, error: '还没有在本机确认' }); return; }
        const data = await lanExportData(it.plan.items);
        it.plan.status = 'done';
        lanReplyTo(id, 200, { ok: true, data });
        lanRefreshUiSoon();
        return;
      }
      if (p === '/qb/sync/import' && method === 'POST') {
        const it = lanIncoming.find((x) => x.kind === 'plan' && x.plan.id === q.planId);
        if (!it) { lanReplyTo(id, 404, { ok: false, error: '找不到这个同步请求' }); return; }
        if (it.plan.dir !== 'push') { lanReplyTo(id, 400, { ok: false, error: '方向不对' }); return; }
        if (it.plan.status !== 'accepted') { lanReplyTo(id, 403, { ok: false, error: '还没有在本机确认' }); return; }
        const imported = await lanImportData(bodyObj.data || {}, (it.plan.from && it.plan.from.name) || '对方');
        it.plan.status = 'done';
        it.plan.imported = imported;
        lanReplyTo(id, 200, { ok: true, imported });
        lanRefreshUiSoon();
        return;
      }
      lanReplyTo(id, 404, { ok: false, error: '没有这个接口：' + p });
    } catch (e) {
      lanReplyTo(id, 500, { ok: false, error: e.message || String(e) });
    }
  }

  window.__qbLanHandle = function (id, method, path, bodyB64, key) {
    let body = null;
    if (bodyB64) {
      try { body = JSON.parse(lanB64Decode(bodyB64)); } catch (e) { body = null; }
    }
    lanServe(id, String(method || 'GET').toUpperCase(), String(path || '/'), body, key || '');
  };

  // 收到新请求时，如果正停在同步页就重绘一下
  let lanRefreshTimer = 0;
  function lanRefreshUiSoon() {
    clearTimeout(lanRefreshTimer);
    lanRefreshTimer = setTimeout(() => {
      if (lanPage && modal.classList.contains('full') && lanPage.step === 'home') renderLanPage();
    }, 400);
  }

  // 服务开关：安卓里由 Native 起真服务；网页预览（回归测试）只能当客户端
  function lanServerInfo() {
    if (lanHost) return { ok: true, running: true, port: Number(lanHost.port) || LAN_PORT, ips: lanHost.ips || [] };
    try {
      if (QB.hasNative() && window.Native.lanInfo) return JSON.parse(Native.lanInfo() || '{}');
    } catch (e) {}
    return { ok: false, running: false, port: 0, ips: [] };
  }
  async function lanToggleServer(on, quiet) {
    if (lanHost) {
      if (!quiet) toast('这台电脑的服务由本地程序提供，关掉程序窗口就会停');
      return;
    }
    if (!QB.hasNative() || !window.Native.lanStart) {
      if (!quiet) toast('网页预览不能开启局域网服务，装到手机上才能当被同步方');
      return;
    }
    try {
      if (on) {
        const r = JSON.parse(Native.lanStart(LAN_PORT) || '{}');
        if (!r.ok) throw new Error(r.error || '端口被占用');
        lanDb.port = r.port || LAN_PORT;
        lanSaveState();
        lanPushAccountMeta();
        if (!quiet) toast('已开启，同一 Wi-Fi 下能被搜到');
      } else {
        Native.lanStop();
        lanScanList = [];
        if (!quiet) toast('已关闭，别人搜不到本机了');
      }
    } catch (e) {
      toast('开启失败：' + e.message);
      logLine('W', '局域网服务开启失败：' + e.message);
    }
    renderLanPage();
  }

  const lanOnline = {};
  async function lanProbePeers() {
    if (lanProbing) return;
    const ps = lanDb.peers || [];
    if (!ps.length) return;
    lanProbing = true;
    try {
      await Promise.all(ps.map(async (p) => {
        try {
          await lanHttp(lanPeerUrl(p, '/qb/info'), 'GET', null, '', 5000);
          lanOnline[p.id] = true;
        } catch (e) {
          lanOnline[p.id] = false;
        }
      }));
    } finally {
      lanProbing = false;
    }
  }
  function lanPeerUrl(peer, path) {
    return 'http://' + peer.addr + ':' + (peer.port || LAN_PORT) + path;
  }

  function openLanSync() {
    lanFlowSeq++;
    logLine('I', '打开局域网同步');
    lanPage = {
      step: 'home', peer: null, dir: 'pull', wantRecords: true, wantCategories: false,
      files: [], snapshot: null, planId: '', message: '', busy: false, result: '', pairWait: '',
      pairMode: 'code', draftAddr: '', draftCode: '', scanBusy: false, incomingSeen: 0, discoverOff: false,
    };
    lanScanList = [];
    openModal(lanPageHtml(), { full: true });
    lanStartPoll();
    lanProbePeers().then(() => renderLanPage());
    // 进这一页就把「允许被发现」打开（和电脑端页面一样），手动关掉后本次不再自动拉起
    if (!lanPage.discoverOff && QB.hasNative() && window.Native.lanStart && !lanServerInfo().running) {
      lanToggleServer(true, true).then(() => renderLanPage());
    }
    lanHostProbe().then(() => {
      lanHostCheckStore();
      lanHostPullIncoming().then(() => renderLanPage());
    });
  }

  function lanStartPoll() {
    clearInterval(lanPollTimer);
    let tick = 0;
    lanPollTimer = setInterval(() => {
      if (!lanPage || !modal.classList.contains('full')) {
        clearInterval(lanPollTimer);
        lanPollTimer = 0;
        return;
      }
      tick++;
      if (lanHost) {
        lanHostPullIncoming();
        if (tick % 5 === 0) lanHostCheckStore();
      }
      if (lanPage.step === 'home' && tick % 5 === 0) {
        lanProbePeers().then(() => {
          if (lanPage && lanPage.step === 'home' && modal.classList.contains('full')) renderLanPage();
        });
      }
      // 有人来配对/要读写本机：主页收到就自动弹到确认页（返回后这一批不再弹）
      const n = lanPendingCount();
      if (n > (lanPage.incomingSeen || 0)) {
        lanPage.incomingSeen = n;
        if (lanPage.step === 'home') {
          lanPage.step = 'incoming';
          lanPage.message = '';
          renderLanPage();
        }
      } else if (!n) {
        lanPage.incomingSeen = 0;
      }
    }, 1200);
  }

  function lanPageHtml() {
    if (!lanPage) return '';
    if (lanPage.step === 'sync' || lanPage.step === 'waiting' || lanPage.step === 'done') return lanSyncHtml();
    if (lanPage.step === 'pick') return lanPickHtml();
    if (lanPage.step === 'manual') return lanManualHtml();
    if (lanPage.step === 'incoming') return lanIncomingHtml();
    return lanHomeHtml();
  }

  function lanHead(title, rightAct, rightText) {
    return '<div class="editor-head">' +
      '<button class="editor-back" data-act="lan-back-home" title="返回">' + icon('back') + '</button>' +
      '<span class="editor-head-title">' + esc(title) + '</span>' +
      (rightAct
        ? '<button class="editor-save" data-act="' + rightAct + '">' + esc(rightText || '刷新') + '</button>'
        : '<span class="editor-save"></span>') +
      '</div>';
  }

  function lanWrap(head, body) {
    return head + '<div class="lan-body">' + body + '</div>';
  }

  // ── 局域网同步：主页只放「本机」和「附近设备」两块 ──────────────
  let lanScanList = [];

  function lanPendingCount() {
    return (lanIncoming || []).filter((x) =>
      (x.kind === 'pair' && x.status === 'pending') ||
      (x.kind === 'plan' && x.plan && x.plan.status === 'pending')
    ).length;
  }

  /** 附近设备 = 已配对 + 刚刚搜到的（同一台只出现一次） */
  function lanDevices() {
    const peers = lanDb.peers || [];
    const out = [];
    const usedAddr = {};
    peers.forEach((p) => {
      out.push({
        id: p.id, name: p.name || '设备', account: p.account || '', addr: p.addr,
        port: Number(p.port) || LAN_PORT, key: p.key || '', online: !!lanOnline[p.id], paired: true,
      });
      usedAddr[(p.addr || '') + ':' + (Number(p.port) || LAN_PORT)] = true;
    });
    (lanScanList || []).forEach((d) => {
      const key = (d.host || '') + ':' + (Number(d.port) || LAN_PORT);
      if (usedAddr[key]) return;
      usedAddr[key] = true;
      out.push({
        id: 'scan-' + (d.host || '') + '-' + (Number(d.port) || LAN_PORT),
        name: d.name || d.account || '设备', account: d.account || '', addr: d.host,
        port: Number(d.port) || LAN_PORT, key: '', online: true, paired: false,
      });
    });
    return out;
  }

  function lanHomeHtml() {
    const srv = lanServerInfo();
    const pending = lanPendingCount();
    const devs = lanDevices();
    const head = lanHead('局域网同步', 'lan-scan', lanPage.scanBusy ? '搜索中…' : '搜索');
    let html = '';

    // 本机
    html += '<div class="lan-card lan-rows">' +
      '<div class="lan-card-head"><b>本机</b><span class="lan-state' + (srv.running ? ' on' : '') + '">' +
      (srv.running ? '正在被发现' : '未开启') + '</span></div>' +
      '<div class="lan-row" data-act="lan-toggle-discover">' +
      '<span class="lan-row-t">允许被发现</span>' +
      '<span class="lan-row-v">' + (srv.running ? '同一 Wi-Fi 下能被搜到' : '打开后别人才能搜到本机') +
      '<i class="lan-sw' + (srv.running ? ' on' : '') + '"></i></span></div>' +
      '<div class="lan-row">' +
      '<span class="lan-row-t">账号</span>' +
      '<span class="lan-row-v">' + esc(accountLabel()) + '</span></div>' +
      '<div class="lan-row" data-act="lan-new-code">' +
      '<span class="lan-row-t">配对码</span>' +
      '<span class="lan-row-v"><b class="lan-code">' + esc(lanDb.code) + '</b><i class="lan-arrow">' + icon('right') + '</i></span></div>' +
      '<div class="lan-row">' +
      '<span class="lan-row-t">本机地址</span>' +
      '<span class="lan-row-v">' + esc(srv.running ? (lanSelfAddr() + ':' + (srv.port || LAN_PORT)) : '未开服务') + '</span></div>' +
      (pending
        ? '<div class="lan-row lan-row-warn" data-act="lan-open-incoming">' +
          '<span class="lan-row-t">' + pending + ' 个请求等你确认</span>' +
          '<span class="lan-row-v">去确认<i class="lan-arrow">' + icon('right') + '</i></span></div>'
        : '') +
      '</div>';

    // 附近设备
    html += '<div class="lan-card lan-rows">' +
      '<div class="lan-card-head"><b>附近设备</b>' +
      '<button class="btn small" data-act="lan-scan">' + icon('search') + (lanPage.scanBusy ? '搜索中…' : '搜索') + '</button></div>' +
      (devs.length
        ? devs.map((d) =>
          '<div class="lan-row" data-act="lan-open-device" data-id="' + esc(d.id) + '">' +
          '<span class="lan-row-t"><b class="lan-dev-name">' + esc(d.name || '设备') + '</b>' +
          '<em class="lan-dev-sub">' + esc((d.account && d.account !== d.name ? d.account + ' · ' : '') + (d.addr || '') + ':' + d.port) + '</em></span>' +
          '<span class="lan-row-v">' + (d.paired ? (d.online ? '已配对 · 在线' : '已配对 · 未发现') : '可连接') +
          '<i class="lan-arrow">' + icon('right') + '</i></span></div>').join('')
        : '<div class="lan-empty">' + (lanPage.scanBusy
          ? '正在搜索同一 Wi-Fi 下开着「允许被发现」的设备…'
          : '点右上「搜索」查找同一 Wi-Fi 下开着这台设备的其它设备；搜不到也可以手动输入地址。') + '</div>') +
      '<div class="lan-row" data-act="lan-manual-addr"><span class="lan-row-t">手动输入地址</span>' +
      '<span class="lan-row-v">' + icon('right') + '</span></div>' +
      '</div>';

    if (lanPage.message) html += '<div class="lan-note">' + esc(lanPage.message) + '</div>';
    if (lanHost && lanHostNewSync) {
      html += '<div class="lan-note">电脑端收到了其它设备传过来的新数据，' +
        '<button class="text-btn" data-act="lan-host-load" style="display:inline;padding:0 4px;color:var(--green)">载入到这个页面</button></div>';
    }

    html += '<div class="hint">同步只合并数据、不改本机设置；删除操作暂不同步。每次同步都要双方各自确认，确认前不传任何数据。</div>';
    return lanWrap(head, html);
  }

  function lanDirBtn(key, name, sub, cur) {
    return '<button class="lan-dir' + (cur === key ? ' on' : '') + '" data-act="lan-pick-dir" data-dir="' + key + '">' +
      '<b>' + name + '</b><i>' + esc(sub) + '</i></button>';
  }

  /** 点某台设备之后：选发送方式 + 怎么连 */
  function lanPickHtml() {
    const p = lanPage;
    const peer = p.peer || {};
    const paired = !!peer.key || !!peer.paired;
    const dir = p.dir === 'push' ? 'push' : 'pull';
    const head = lanHead('连接到「' + (peer.name || '设备') + '」', '', '');
    let html = '';

    html += '<div class="lan-card"><div class="lan-card-head"><b>发送方式</b>' +
      '<span>' + esc((peer.addr || '') + ':' + (peer.port || LAN_PORT)) + '</span></div>' +
      lanDirBtn('pull', '从它接收', '把 ' + (peer.name || '对方') + ' 上的内容拿到这台设备；写进本机之前会先列出影响多少条', dir) +
      lanDirBtn('push', '发送给它', '把这台设备上的内容送过去，本机不改动', dir) +
      '</div>';

    if (paired) {
      html += '<div class="lan-card"><div class="lan-card-head"><b>连接</b></div>' +
        '<div class="lan-row"><span class="lan-row-t">已配对</span>' +
        '<span class="lan-row-v">不用再输配对码</span></div></div>';
    } else {
      const mode = p.pairMode === 'confirm' ? 'confirm' : 'code';
      html += '<div class="lan-card"><div class="lan-card-head"><b>怎么连</b></div>' +
        '<div class="lan-ways">' +
        '<button class="lan-way' + (mode === 'code' ? ' on' : '') + '" data-act="lan-pick-way" data-way="code">' +
        '<b>用配对码连接</b><i>核对对方设备上显示的 6 位数字</i></button>' +
        '<button class="lan-way' + (mode === 'confirm' ? ' on' : '') + '" data-act="lan-pick-way" data-way="confirm">' +
        '<b>不用码，对方确认</b><i>直接连，对方在自己设备上点允许才写入</i></button></div>' +
        (mode === 'code'
          ? '<label class="lan-field"><span>配对码</span><input id="lanCodeInput" class="lan-input" inputmode="numeric" maxlength="6" placeholder="对方设备上的 6 位数字" autocomplete="off" value="' + esc(p.draftCode || '') + '"></label>'
          : '<div class="lan-seg-note">不需要配对码。对方会在自己的设备上看到确认框，点了允许才会开始。</div>') +
        '</div>';
    }

    if (p.message) html += '<div class="lan-note">' + esc(p.message) + '</div>';

    html += '<div class="lan-actions">' +
      '<button class="btn" data-act="lan-back-home">返回</button>' +
      '<button class="btn primary" data-act="lan-pick-go"' + (p.busy ? ' disabled' : '') + '>' +
      (p.busy ? '连接中…' : (paired ? '下一步' : (p.pairMode === 'confirm' ? '下一步（等对方确认）' : '下一步'))) + '</button></div>';
    return lanWrap(head, html);
  }

  function lanManualHtml() {
    const p = lanPage;
    const head = lanHead('手动输入地址', '', '');
    const html = '<div class="lan-card">' +
'<label class="lan-field"><span>对方地址</span><input id="lanAddr" class="lan-input" placeholder="例如 192.168.1.10:8787" autocomplete="off" value="' + esc(p.draftAddr || '') + '"></label>' +
      '<div class="hint">在对方设备「局域网同步」的本机地址那一行抄过来。手机之间一般是 192.168.x.x:8787。</div>' +
      '</div>' +
      (p.message ? '<div class="lan-note">' + esc(p.message) + '</div>' : '') +
      '<div class="lan-actions"><button class="btn" data-act="lan-back-home">返回</button>' +
      '<button class="btn primary" data-act="lan-manual-go"' + (p.busy ? ' disabled' : '') + '>' + (p.busy ? '连接中…' : '下一步') + '</button></div>';
    return lanWrap(head, html);
  }

  /** 待确认的配对/同步请求，收在一页里，主页不常驻 */
  function lanIncomingHtml() {
    const head = lanHead('等你确认', '', '');
    const pairReqs = lanIncoming.filter((x) => x.kind === 'pair' && x.status === 'pending');
    const planReqs = lanIncoming.filter((x) => x.kind === 'plan' && x.plan.status === 'pending');
    let html = '';
    if (!pairReqs.length && !planReqs.length) {
      html = '<div class="lan-card"><div class="lan-empty">没有待确认的请求。</div></div>';
    }
    if (pairReqs.length) {
      html += '<div class="lan-card"><div class="lan-card-head"><b>想和本机配对</b><span>' + pairReqs.length + ' 个</span></div>' +
        pairReqs.map((it) => {
          const accName = (it.from && it.from.account && it.from.account.name) || '';
          const devName = (it.from && it.from.name) || '';
          return '<div class="lan-pending' + (it.via === 'confirm' ? ' needs-eye' : '') + '">' +
            '<div class="lan-pending-main"><b>' + esc(accName || devName || '一台设备') + '</b>' +
            '<span>' + (accName && devName ? esc(devName) + ' · ' : '') +
            esc((it.from && it.from.addr) || '局域网内设备') + ' 想和这台设备配对' +
            (it.via === 'confirm' ? '（对方没输配对码，直接请求确认；不认识就别接受）' : '') + '</span></div>' +
            '<div class="lan-acts"><button class="btn small" data-act="lan-pair-no" data-id="' + esc(it.requestId) + '">拒绝</button>' +
            '<button class="btn primary small" data-act="lan-pair-yes" data-id="' + esc(it.requestId) + '">接受</button></div></div>';
        }).join('') + '</div>';
    }
    if (planReqs.length) {
      html += '<div class="lan-card"><div class="lan-card-head"><b>想读写本机数据</b><span>确认前不传数据</span></div>' +
        planReqs.map((it) => {
          const pl = it.plan;
          const from = pl.from || {};
          const recN = Number(pl.preview && pl.preview.records) || 0;
          const fileN = Number(pl.preview && pl.preview.files) || 0;
          const dirText = pl.dir === 'pull' ? '想从这台设备拉取' : '想推送到这台设备';
          const samples = (pl.preview && pl.preview.samples) || [];
          return '<div class="lan-pending">' +
            '<div class="lan-pending-main"><b>' + esc(from.name || '对方') + '</b>' +
            '<span>' + dirText + ' ' + recN + ' 条记录、' + fileN + ' 份资料</span>' +
            (samples.length
              ? '<div class="lan-samples">' + samples.slice(0, 3).map((s) => '<div>' + esc(String(s).slice(0, 60)) + '</div>').join('') + '</div>'
              : '') +
            '</div><div class="lan-acts"><button class="btn small" data-act="lan-plan-no" data-id="' + esc(pl.id) + '">拒绝</button>' +
            '<button class="btn primary small" data-act="lan-plan-yes" data-id="' + esc(pl.id) + '">接受</button></div></div>';
        }).join('') + '</div>';
    }
    return lanWrap(head, html + '<div class="lan-actions"><button class="btn" data-act="lan-back-home">回到设备页</button></div>');
  }

  function lanSyncHtml() {
    const p = lanPage;
    const peer = p.peer || {};
    const head = lanHead('同步 · ' + (peer.name || '设备'), 'lan-refresh', '刷新');
    let html = '';

    if (p.step === 'waiting') {
      return lanWrap(head, '<div class="lan-card"><div class="lan-wait">' +
        '<div class="lan-spinner"></div>' +
        '<b>已发给 ' + esc(peer.name || '对方') + '，等它确认</b>' +
        '<span>对方在「局域网同步」里点“接受”之后才会开始传数据。</span>' +
        '</div><button class="btn" data-act="lan-cancel">取消这次同步</button></div>');
    }

    if (p.step === 'done') {
      return lanWrap(head, '<div class="lan-card"><div class="lan-done">' + icon('check') +
        '<b>' + esc(p.result || '同步完成') + '</b></div>' +
        '<button class="btn primary" data-act="lan-back-home">回到设备列表</button></div>');
    }

    const snap = p.snapshot;
    const dirPull = p.dir === 'pull';
    const recSource = dirPull ? ((snap && snap.records) || []) : (db.records || []);
    const fileSource = dirPull ? ((snap && snap.files) || []) : (db.filesCache || []);

    html += '<div class="lan-card">' +
      '<div class="lan-seg">' +
      '<button class="' + (dirPull ? 'on' : '') + '" data-act="lan-dir" data-dir="pull">从对方拉取</button>' +
      '<button class="' + (!dirPull ? 'on' : '') + '" data-act="lan-dir" data-dir="push">推给对方</button>' +
      '</div><div class="lan-seg-note">' +
      (dirPull ? '把 ' + esc(peer.name || '对方') + ' 上的内容拿到这台设备' : '把这台设备上的内容送到 ' + esc(peer.name || '对方')) +
      '</div></div>';

    html += '<div class="lan-card"><div class="lan-card-head"><b>要传什么</b></div>' +
      '<label class="lan-check"><input type="checkbox" data-act="lan-toggle-records"' + (p.wantRecords ? ' checked' : '') + '>' +
      '<span>做题记录<em>' + recSource.length + ' 条</em></span></label>' +
      '<label class="lan-check"><input type="checkbox" data-act="lan-toggle-cats"' + (p.wantCategories ? ' checked' : '') + '>' +
      '<span>分类<em>' + (((dirPull ? (snap && snap.categories) : db.categories) || []).length) + ' 个</em></span></label>' +
      '</div>';

    html += '<div class="lan-card"><div class="lan-card-head"><b>资料文件</b><span>可只挑其中几份</span></div>' +
      (fileSource.length
        ? '<div class="lan-file-list">' + fileSource.map((f) => {
          const on = (p.files || []).indexOf(f.id) >= 0;
          return '<label class="lan-check"><input type="checkbox" data-act="lan-toggle-file" data-id="' + esc(f.id) + '"' +
            (on ? ' checked' : '') + '><span>' + esc(f.name) + '<em>' + fmtSize(f.size) + '</em></span></label>';
        }).join('') + '</div>'
        : '<div class="hint">' + (dirPull ? '对方还没有资料' : '这台设备还没有资料') + '</div>') +
      (fileSource.some((f) => Number(f.size) > LAN_MAX_FILE) ? '<div class="hint">超过 8MB 的文件不在局域网同步范围内。</div>' : '') +
      '</div>';

    const recN = p.wantRecords ? recSource.length : 0;
    const fileN = (p.files || []).length;
    const samples = p.wantRecords
      ? recSource.slice(0, 3).map((r) => (r.title ? String(r.title) + '：' : '') + String(r.content || '').slice(0, 50))
      : [];
    html += '<div class="lan-preview"><b>预览：' + recN + ' 条记录、' + fileN + ' 份资料</b>' +
      (samples.length
        ? samples.map((s) => '<div>' + esc(s) + '</div>').join('')
        : '<div class="hint">还没有选择记录</div>') +
      '</div>';

    if (p.message) html += '<div class="lan-note">' + esc(p.message) + '</div>';

    html += '<div class="lan-actions">' +
      '<button class="btn" data-act="lan-back-home">返回</button>' +
      '<button class="btn primary" data-act="lan-start-sync"' + ((p.busy || (!recN && !fileN)) ? ' disabled' : '') + '>' +
      (p.busy ? '处理中…' : '开始同步') + '</button></div>';
    return lanWrap(head, html);
  }

  function renderLanPage() {
    if (!lanPage || !modal.classList.contains('full')) return;
    // 重绘前把已经输入的内容收起来，切配对方式时不会把地址清掉
    const a = $('lanAddr');
    if (a) lanPage.draftAddr = a.value;
    const c = $('lanCodeInput');
    if (c) lanPage.draftCode = c.value;
    modalBody.innerHTML = lanPageHtml();
  }

  async function lanWaitPair(base, requestId, cancelled) {
    const cancelError = () => { const e = new Error('已取消'); e.cancelled = true; return e; };
    const end = Date.now() + 120000;
    while (Date.now() < end) {
      if (cancelled && cancelled()) throw cancelError();
      await lanDelay(1200);
      if (cancelled && cancelled()) throw cancelError();
      let st;
      try {
        st = await lanHttp(base + '/qb/pair/status?requestId=' + encodeURIComponent(requestId), 'GET', null, '', 8000);
      } catch (e) {
        if (cancelled && cancelled()) throw cancelError();
        throw e;
      }
      if (cancelled && cancelled()) throw cancelError();
      if (st.status === 'accepted') {
        if (!st.key) throw new Error('对方没有给出配对密钥');
        return st.key;
      }
      if (st.status === 'rejected') throw new Error('对方拒绝了配对');
      if (st.status !== 'pending') throw new Error('对方的状态异常，请重试');
    }
    throw new Error('等太久没确认，请重试');
  }

  /** 搜索：安卓走 UDP 广播发现；网页预览只能探测已配对的设备 */
  async function lanScanNow() {
    if (!lanPage || lanPage.scanBusy) return;
    lanPage.scanBusy = true;
    lanPage.message = '';
    renderLanPage();
    await lanDelay(80);
    try {
      if (QB.hasNative() && window.Native.lanScan) {
        const raw = window.Native.lanScanAsync
          ? await lanNativeScanAsync(8000)
          : String(Native.lanScan() || '[]');
        lanScanList = JSON.parse(raw) || [];
        if (!lanScanList.length) {
          lanPage.message = '没搜到设备：确认两台在同一个 Wi-Fi、对方开着「允许被发现」，也可以手动输入地址。';
        }
      } else {
        lanScanList = [];
        await lanProbePeers();
        if (!(lanDb.peers || []).length) {
          lanPage.message = '网页预览不能自动发现设备；装到手机上，或直接用「手动输入地址」。';
        }
      }
    } catch (e) {
      lanPage.message = '搜索失败：' + e.message;
      logLine('W', '局域网搜索失败：' + e.message);
    }
    lanPage.scanBusy = false;
    renderLanPage();
    if (QB.hasNative()) lanProbePeers().then(() => renderLanPage());
  }

  /** 点某台设备：先记下它，进「发送方式」面板 */
  function lanOpenDevice(id) {
    const d = lanDevices().find((x) => x.id === id);
    if (!d) return;
    lanFlowSeq++;
    lanPage.busy = false;
    lanPage.step = 'pick';
    lanPage.peer = { id: d.id, name: d.name, account: d.account || '', addr: d.addr, port: d.port, key: d.key || '' };
    lanPage.dir = lanPage.dir === 'push' ? 'push' : 'pull';
    lanPage.draftCode = '';
    lanPage.message = '';
    renderLanPage();
  }

  /** 「下一步」：没配对就先配对（等对方接受），配好之后进内容选择 */
  async function lanPickGo() {
    const p = lanPage;
    if (!p || !p.peer || p.busy) return;
    const mySeq = ++lanFlowSeq;
    const cancelled = () => mySeq !== lanFlowSeq || lanPage !== p || p.step !== 'pick';
    let peer = p.peer;
    if (!peer.key) {
      const mode = p.pairMode === 'confirm' ? 'confirm' : 'code';
      const code = String(($('lanCodeInput') || {}).value || p.draftCode || '').trim();
      p.draftCode = code;
      if (mode === 'code' && !/^\d{6}$/.test(code)) {
        toast('配对码是对方屏幕上的 6 位数字');
        return;
      }
      p.busy = true;
      p.message = mode === 'code' ? '正在请求配对，等对方点「接受」…' : '已通知对方，请到对方设备上点「接受」…';
      renderLanPage();
      try {
        const base = 'http://' + peer.addr + ':' + (peer.port || LAN_PORT);
        const info = await lanHttp(base + '/qb/info', 'GET', null, '', 8000);
        if (cancelled()) { p.busy = false; return; }
        const r = await lanHttp(base + '/qb/pair/request', 'POST', {
          mode,
          code: mode === 'code' ? code : '',
          from: { id: lanDb.id, name: lanDb.name, addr: lanSelfAddr(), port: lanDb.port, account: accountForLan() },
        }, '', 10000);
        if (cancelled()) { p.busy = false; return; }
        const key = await lanWaitPair(base, r.requestId, cancelled);
        if (cancelled()) { p.busy = false; return; }
        peer = Object.assign({}, peer, {
          id: info.id || peer.id,
          name: info.name || peer.name,
          account: (info.account && String(info.account)) || peer.account || '',
          key,
          lastAt: Date.now(),
        });
        const ex = (lanDb.peers || []).find((x) => x.id === peer.id);
        if (ex) Object.assign(ex, peer); else lanDb.peers.push(peer);
        lanSaveState();
        lanOnline[peer.id] = true;
        if (lanHost) { try { await lanHttp('/host/peers', 'POST', { peer }); } catch (e) {} }
        lanScanList = (lanScanList || []).filter((d) => d.host !== peer.addr);
        p.peer = peer;
        p.busy = false;
        p.message = '';
        logLine('I', '局域网已配对：' + (peer.name || '对方'));
        toast('已和 ' + (peer.name || '对方') + ' 配对');
      } catch (e) {
        p.busy = false;
        if (cancelled() || (e && e.cancelled)) return;
        p.message = '没连上：' + e.message;
        logLine('W', '局域网配对失败：' + e.message);
        renderLanPage();
        return;
      }
    }
    if (cancelled()) return;
    await lanOpenSyncPanel(peer);
  }

  /** 手填地址后先探一下对方信息，再进面板选发送方式 */
  async function lanManualGo() {
    const p = lanPage;
    if (!p || p.busy) return;
    const raw = String(($('lanAddr') || {}).value || '').trim();
    if (!raw) { toast('先填对方地址'); return; }
    const base = lanNormalizeAddr(raw);
    const mySeq = ++lanFlowSeq;
    const stale = () => lanPage !== p || mySeq !== lanFlowSeq;
    p.draftAddr = raw;
    p.busy = true;
    p.message = '正在连接 ' + base + '…';
    renderLanPage();
    try {
      const info = await lanHttp(base + '/qb/info', 'GET', null, '', 8000);
      if (stale()) return;
      const port = Number((/:\d+$/.exec(base) || [''])[0].slice(1)) || LAN_PORT;
      const addr = base.replace(/^https?:\/\//, '').replace(/\/.*$/, '').replace(/:\d+$/, '');
      p.peer = {
        id: info.id || ('peer-' + uid()),
        name: info.name || '设备',
        account: (info.account && String(info.account)) || '',
        addr, port, key: '',
      };
      p.step = 'pick';
      p.busy = false;
      p.message = '';
      renderLanPage();
    } catch (e) {
      if (stale()) return;
      p.busy = false;
      p.message = '连不上 ' + base + '：' + e.message + '（确认同一 Wi-Fi、对方开着「允许被发现」）';
      logLine('W', '局域网连接失败：' + e.message);
      renderLanPage();
    }
  }

  async function lanDoPair() {
    if (lanPage.busy) return;
    const addr = ($('lanAddr') || {}).value || '';
    const mode = lanPage.pairMode === 'confirm' ? 'confirm' : 'code';
    const code = String(($('lanCodeInput') || {}).value || '').trim();
    if (mode === 'code' && !/^\d{6}$/.test(code)) { toast('配对码是对方屏幕上的 6 位数字'); return; }
    lanPage.busy = true;
    lanPage.message = '';
    try {
      const base = lanNormalizeAddr(addr);
      lanPage.message = '正在连接 ' + base + '…';
      renderLanPage();
      const info = await lanHttp(base + '/qb/info', 'GET');
      const r = await lanHttp(base + '/qb/pair/request', 'POST', {
        mode,
        code: mode === 'code' ? code : '',
        from: { id: lanDb.id, name: lanDb.name, addr: lanSelfAddr(), port: lanDb.port, account: accountForLan() },
      });
      lanPage.message = mode === 'code'
        ? '已发出配对请求，正在等对方点“接受”…'
        : '已通知对方，请到对方设备上点“接受”…（对方不接受就配不上）';
      renderLanPage();
      const key = await lanWaitPair(base, r.requestId);
      const m = /:(\d+)$/.exec(base);
      const peer = {
        id: info.id || ('peer-' + uid()),
        name: info.name || '设备',
        account: (info.account && String(info.account)) || '',
        addr: base.replace(/^https?:\/\//, '').replace(/:\d+$/, ''),
        port: Number(m && m[1]) || LAN_PORT,
        key,
        lastAt: Date.now(),
      };
      const ex = (lanDb.peers || []).find((p) => p.id === peer.id);
      if (ex) Object.assign(ex, peer); else lanDb.peers.push(peer);
      lanSaveState();
      lanOnline[peer.id] = true;
      if (lanHost) { try { await lanHttp('/host/peers', 'POST', { peer }); } catch (e) {} }
      lanPage.busy = false;
      lanPage.message = '已和 ' + peer.name + ' 配对，可以开始同步了';
      toast('配对成功：' + peer.name);
    } catch (e) {
      lanPage.busy = false;
      lanPage.message = '配对没成功：' + e.message;
      toast('配对没成功：' + e.message);
    }
    renderLanPage();
  }

  async function lanOpenSyncPanel(peer) {
    const p = lanPage;
    const mySeq = lanFlowSeq;
    const stale = () => lanPage !== p || mySeq !== lanFlowSeq;
    const keepDir = p.dir === 'push' ? 'push' : 'pull';
    p.step = 'sync';
    p.peer = peer;
    p.dir = keepDir;
    p.wantRecords = true;
    p.wantCategories = false;
    p.files = [];
    p.snapshot = null;
    p.message = '正在读取 ' + (peer.name || '对方') + ' 的数据清单…';
    p.busy = true;
    renderLanPage();
    try {
      const snap = await lanHttp(lanPeerUrl(peer, '/qb/snapshot'), 'GET', null, peer.key, 12000);
      if (stale()) return;
      p.snapshot = snap;
      p.busy = false;
      p.message = '';
      lanOnline[peer.id] = true;
    } catch (e) {
      if (stale()) return;
      p.busy = false;
      p.message = '读不到对方数据：' + e.message + '（确认两台在同一网络、对方服务开着）';
      logLine('W', '局域网读取清单失败：' + e.message);
      // 对方重启过，旧密钥失效：把这条配对清掉，回到「怎么连」，让人重新配一次
      if (peer.key && /配对|403|401|密钥|key/i.test(e.message)) {
        const ex = (lanDb.peers || []).find((x) => x.id === peer.id);
        if (ex) ex.key = '';
        lanSaveState();
        p.peer = Object.assign({}, peer, { key: '' });
        p.step = 'pick';
        p.message = '这台设备上的配对已经失效（对方可能重装或重启过），重新连一次：';
      }
    }
    renderLanPage();
  }

  async function lanStartSync() {
    const p = lanPage;
    if (!p || p.busy) return;
    const mySeq = ++lanFlowSeq;
    const cancelled = () => lanPage !== p || mySeq !== lanFlowSeq;
    const cancelError = () => { const e = new Error('已取消'); e.cancelled = true; return e; };
    const peer = p.peer;
    const items = {
      records: !!p.wantRecords,
      categories: !!p.wantCategories,
      files: (p.files || []).map((id) => {
        const src = p.dir === 'pull' ? ((p.snapshot && p.snapshot.files) || []) : (db.filesCache || []);
        const f = src.find((x) => x.id === id);
        return { id, name: f ? f.name : id };
      }),
    };
    const recSrc = p.dir === 'pull' ? ((p.snapshot && p.snapshot.records) || []) : (db.records || []);
    const preview = {
      records: items.records ? recSrc.length : 0,
      files: items.files.length,
      samples: items.records
        ? recSrc.slice(0, 3).map((r) => (r.title ? String(r.title) + '：' : '') + String(r.content || '').slice(0, 50))
        : [],
    };
    p.busy = true;
    p.message = '正在把这次同步发给对方…';
    renderLanPage();
    try {
      const r = await lanHttp(lanPeerUrl(peer, '/qb/sync/plan'), 'POST', {
        dir: p.dir,
        from: { id: lanDb.id, name: lanDb.name, addr: lanSelfAddr(), port: lanDb.port, account: accountForLan() },
        items,
        preview,
      }, peer.key, 12000);
      if (cancelled()) return;
      p.planId = r.planId;
      p.step = 'waiting';
      p.message = '';
      p.busy = false;
      renderLanPage();

      const end = Date.now() + 180000;
      let accepted = false;
      while (Date.now() < end) {
        if (cancelled()) throw cancelError();
        await lanDelay(1300);
        if (cancelled()) throw cancelError();
        const st = await lanHttp(lanPeerUrl(peer, '/qb/sync/status?planId=' + encodeURIComponent(r.planId)), 'GET', null, peer.key, 8000);
        if (cancelled()) throw cancelError();
        if (st.status === 'accepted' || st.status === 'done') { accepted = true; break; }
        if (st.status === 'rejected') throw new Error('对方拒绝了这次同步');
      }
      if (!accepted) throw new Error('对方一直没有确认');

      p.step = 'sync';
      p.busy = true;
      p.message = '对方已确认，正在传数据…';
      renderLanPage();

      if (p.dir === 'pull') {
        const res = await lanHttp(lanPeerUrl(peer, '/qb/sync/export?planId=' + encodeURIComponent(r.planId)), 'GET', null, peer.key, 60000);
        if (cancelled()) return;
        const imported = await lanImportData(res.data, peer.name);
        if (cancelled()) return;
        p.result = '已从 ' + (peer.name || '对方') + ' 拉取 ' + imported.records + ' 条记录、' + imported.files + ' 份资料';
      } else {
        const data = await lanExportData(items);
        if (cancelled()) return;
        const res = await lanHttp(lanPeerUrl(peer, '/qb/sync/import?planId=' + encodeURIComponent(r.planId)), 'POST', {
          planId: r.planId,
          data,
        }, peer.key, 60000);
        if (cancelled()) return;
        const im = res.imported || {};
        p.result = '已向 ' + (peer.name || '对方') + ' 推送 ' + (im.records || 0) + ' 条记录、' + (im.files || 0) + ' 份资料';
      }
      p.step = 'done';
      p.busy = false;
      p.message = '';
      logLine('I', p.result);
      toast(p.result);
    } catch (e) {
      if (cancelled() || (e && e.cancelled)) return;
      p.step = 'sync';
      p.busy = false;
      p.message = '同步没完成：' + e.message;
      logLine('W', '局域网同步失败：' + e.message);
      toast('同步没完成：' + e.message);
    }
    renderLanPage();
  }

  async function lanAction(act, btn) {
    const id = btn ? btn.getAttribute('data-id') : '';
    switch (act) {
      case 'lan-toggle-discover': {
        const srv = lanServerInfo();
        if (lanHost) { toast('电脑端的服务由本地程序提供，关掉程序窗口就停'); return; }
        lanPage.discoverOff = !!srv.running;
        await lanToggleServer(!srv.running);
        return;
      }
      case 'lan-scan':
        await lanScanNow();
        return;
      case 'lan-open-device':
        lanOpenDevice(id);
        return;
      case 'lan-open-incoming':
        lanPage.step = 'incoming';
        lanPage.message = '';
        renderLanPage();
        return;
      case 'lan-pick-dir':
        lanPage.dir = (btn && btn.getAttribute('data-dir')) === 'push' ? 'push' : 'pull';
        renderLanPage();
        return;
      case 'lan-pick-way':
        lanPage.pairMode = (btn && btn.getAttribute('data-way')) === 'confirm' ? 'confirm' : 'code';
        lanPage.message = '';
        renderLanPage();
        return;
      case 'lan-pick-go':
        await lanPickGo();
        return;
      case 'lan-manual-addr':
        lanPage.step = 'manual';
        lanPage.message = '';
        renderLanPage();
        return;
      case 'lan-manual-go':
        await lanManualGo();
        return;
      case 'lan-start':
        await lanToggleServer(true);
        return;
      case 'lan-stop':
        await lanToggleServer(false);
        return;
      case 'lan-new-code':
        if (lanHost) {
          try {
            const r = await lanHttp('/host/code', 'POST', { newCode: true });
            if (r && r.code) lanDb.code = String(r.code);
          } catch (e) {}
        } else {
          lanDb.code = lanNewCode();
        }
        lanSaveState();
        renderLanPage();
        toast('已换新的配对码');
        return;
      case 'lan-rename': {
        let name = '';
        try { name = prompt('这台设备的名字', lanDb.name) || ''; } catch (e) { name = ''; }
        name = String(name).trim().slice(0, 20);
        if (name) {
          lanDb.name = name;
          if (lanHost) lanHttp('/host/code', 'POST', { name }).catch(() => {});
          lanSaveState();
          renderLanPage();
        }
        return;
      }
      case 'lan-refresh':
        lanPage.message = '';
        renderLanPage();
        await lanProbePeers();
        renderLanPage();
        toast('已刷新');
        return;
      case 'lan-pair':
        await lanDoPair();
        return;
      case 'lan-pair-mode': {
        lanPage.pairMode = (btn && btn.getAttribute('data-mode')) === 'confirm' ? 'confirm' : 'code';
        lanPage.message = '';
        renderLanPage();
        return;
      }
      case 'lan-pair-yes': {
        const it = lanIncoming.find((x) => x.kind === 'pair' && x.requestId === id);
        if (lanHost) {
          try {
            const r = await lanHttp('/host/confirm', 'POST', { kind: 'pair', id, action: 'accept' });
            const peer = r.peer;
            if (peer) {
              const ex = (lanDb.peers || []).find((p) => p.id === peer.id);
              if (ex) Object.assign(ex, peer); else lanDb.peers.push(peer);
              lanSaveState();
              toast('已接受配对：' + (peer.name || '设备'));
            }
            lanHostSig = '';
            await lanHostPullIncoming();
          } catch (e) {
            toast('确认失败：' + e.message);
          }
          renderLanPage();
          return;
        }
        if (!it) return;
        const key = lanNewKey();
        it.status = 'accepted';
        it.key = key;
        const from = it.from || {};
        const peer = {
          id: from.id || ('peer-' + uid()),
          name: from.name || '设备',
          account: (from.account && from.account.name) || '',
          addr: from.addr || '',
          port: Number(from.port) || LAN_PORT,
          key,
          lastAt: Date.now(),
        };
        const ex = (lanDb.peers || []).find((p) => p.id === peer.id);
        if (ex) Object.assign(ex, peer); else lanDb.peers.push(peer);
        lanSaveState();
        toast('已接受配对：' + peer.name);
        renderLanPage();
        return;
      }
      case 'lan-pair-no': {
        if (lanHost) {
          try { await lanHttp('/host/confirm', 'POST', { kind: 'pair', id, action: 'reject' }); } catch (e) {}
          lanHostSig = '';
          await lanHostPullIncoming();
          renderLanPage();
          return;
        }
        const it = lanIncoming.find((x) => x.kind === 'pair' && x.requestId === id);
        if (it) it.status = 'rejected';
        renderLanPage();
        return;
      }
      case 'lan-plan-yes': {
        if (lanHost) {
          try { await lanHttp('/host/confirm', 'POST', { kind: 'plan', id, action: 'accept' }); } catch (e) { toast('确认失败：' + e.message); }
          lanHostSig = '';
          await lanHostPullIncoming();
          renderLanPage();
          toast('已确认，对方马上开始传');
          return;
        }
        const it = lanIncoming.find((x) => x.kind === 'plan' && x.plan.id === id);
        if (!it) return;
        it.plan.status = 'accepted';
        toast(it.plan.dir === 'pull' ? '已接受拉取请求，对方马上来取数据' : '已接受推送请求，等对方传数据过来');
        renderLanPage();
        return;
      }
      case 'lan-plan-no': {
        if (lanHost) {
          try { await lanHttp('/host/confirm', 'POST', { kind: 'plan', id, action: 'reject' }); } catch (e) {}
          lanHostSig = '';
          await lanHostPullIncoming();
          renderLanPage();
          return;
        }
        const it = lanIncoming.find((x) => x.kind === 'plan' && x.plan.id === id);
        if (it) {
          it.plan.status = 'rejected';
          it.plan.reason = '对方拒绝了';
        }
        renderLanPage();
        return;
      }
      case 'lan-host-load': {
        try {
          const r = await lanImportData(
            { records: (lanHostFull && lanHostFull.records) || [], categories: (lanHostFull && lanHostFull.categories) || [] },
            '电脑'
          );
          lanDb.hostSyncAt = lanHostSyncAt;
          lanHostNewSync = false;
          lanSaveState();
          toast('已载入 ' + r.records + ' 条记录');
        } catch (e) {
          toast('载入失败：' + e.message);
        }
        renderLanPage();
        return;
      }
      case 'lan-remove-peer':
        lanDb.peers = (lanDb.peers || []).filter((p) => p.id !== id);
        lanSaveState();
        renderLanPage();
        return;
      case 'lan-open-sync': {
        const peer = (lanDb.peers || []).find((p) => p.id === id);
        if (peer) await lanOpenSyncPanel(peer);
        return;
      }
      case 'lan-dir':
        lanPage.dir = btn.getAttribute('data-dir') === 'push' ? 'push' : 'pull';
        lanPage.files = [];
        renderLanPage();
        return;
      case 'lan-toggle-records':
        lanPage.wantRecords = !!btn.checked;
        renderLanPage();
        return;
      case 'lan-toggle-cats':
        lanPage.wantCategories = !!btn.checked;
        renderLanPage();
        return;
      case 'lan-toggle-file': {
        const fid = btn.getAttribute('data-id');
        const list = lanPage.files || [];
        if (btn.checked) {
          if (list.indexOf(fid) < 0) list.push(fid);
        } else {
          lanPage.files = list.filter((x) => x !== fid);
        }
        renderLanPage();
        return;
      }
      case 'lan-start-sync':
        await lanStartSync();
        return;
      case 'lan-cancel':
        lanFlowSeq++;
        lanPage.busy = false;
        lanPage.step = 'sync';
        lanPage.message = '已取消，对方那边也会看到这个请求过期';
        logLine('I', '局域网同步已取消');
        renderLanPage();
        return;
      case 'lan-back-home':
        lanFlowSeq++;
        if (lanPage) lanPage.busy = false;
        if (lanPage.step === 'home') { closeModal(); return; }
        lanPage.step = 'home';
        lanPage.peer = null;
        lanPage.snapshot = null;
        lanPage.planId = '';
        lanPage.message = '';
        lanPage.result = '';
        renderLanPage();
        return;
      default:
    }
  }

  function initSync() {
    showTab('files');
    syncFiles(true);
    if (autoUpdateEnabled() && canCheckUpdate()) setTimeout(() => checkUpdate(true), 2500);
  }

  // 把还留在网页数据库里的老资料搬到 docs/，只跑一次
  async function migrateToFiles() {
    if (!docsNative()) return;
    const all = (db.filesCache || []).concat(db.trashCache || []);
    const todo = all.filter((f) => !f.fileName && f.__local);
    if (!todo.length) return;
    let moved = 0;
    for (const f of todo) {
      try {
        const rec = await idbGet(f.id);
        if (!rec || !rec.blob || !rec.blob.size) continue;
        const stored = await writeDocFile(f.id, f.name, f.ext, rec.blob);
        f.fileName = stored.fileName;
        f.size = stored.size;
        f.mtime = stored.mtime;
        f._missing = false;
        if (f.trashed) { try { Native.trashDoc(f.fileName); } catch (e) {} }
        moved++;
      } catch (e) {}
    }
    if (moved) {
      save();
      logLine('I', '存量迁移：' + moved + ' 份资料从网页库搬到本地文件夹');
      toast('已把 ' + moved + ' 份资料搬到本地文件夹');
    }
  }

  function startCommon() {
    if (commonStarted) return;
    commonStarted = true;
    // 垃圾站只留 30 天，启动时先清一遍过期的
    const purgedTrash = pruneTrash();
    if (purgedTrash) save();
    logLine('I', '启动 v' + appVersion() + ' · ' + (QB.hasNative() ? '安卓' : (isDesktopApp() ? 'Windows' : '网页')) +
      ' · ' + (isLoggedIn() ? '账号 ' + currentUser.name : '本机模式') +
      ' · 资料 ' + (db.filesCache || []).length + ' 份 / 记录 ' + (db.records || []).length + ' 条');
    // 老资料还在网页数据库里：闲下来时搬到文件系统，搬完就能删掉那套猜谜逻辑
    setTimeout(() => { migrateToFiles(); }, 1200);
    setTimeout(maybeOpenSharedImport, 500);
    if (autoUpdateEnabled() && canCheckUpdate()) setTimeout(() => checkUpdate(true), 2500);
    // 电脑端（页面由 tools/lan-host.mjs 提供）：启动时接上本机服务，记录一变就镜像过去
    if (lanIsHostPage()) lanHostProbe().then(() => lanHostCheckStore());
  }

  async function boot() {
    initLogCapture();
    // Web 回调：地址栏带回 code/state 时先完成统一登录，再决定是否进入已有会话
    checkWebCallback();
    try {
      if (QB.hasNative() && window.Native.ready) Native.ready();
    } catch (e) {}

    const saved = savedAuth();
    if (saved && saved.token) {
      QB.setToken(saved.token);
      try {
        const r = await QB.api('/auth/me');
        if (r.user && r.user.mustChangePassword) {
          authToken = saved.token;
          currentUser = r.user;
          QB.setToken(saved.token);
          saveAuth();
          renderForcePassword();
          return;
        }
        await enterUser(saved.token, r.user, true);
        return;
      } catch (e) {
        if (e && e.status === 401) {
          logLine('W', '账号登录已失效，需要重新登录');
          clearAuth();
        } else if (saved.user && saved.user.id && saved.user.id !== 'local') {
          // 断网/超时/服务暂时不可用不能当成退出登录：保留账号身份，稍后再同步
          logLine('W', '启动时连不上服务器，保留账号「' + (saved.user.name || '') + '」离线使用：' + ((e && e.message) || '连接失败'));
          await enterUser(saved.token, saved.user, true);
          toast('暂时连不上服务器，已保留账号，稍后可重试');
          return;
        } else {
          logLine('W', '启动时连不上服务器，账号信息暂不可用：' + ((e && e.message) || '连接失败'));
          toast('暂时连不上服务器，先进入本机模式');
        }
      }
    }

    // 账号是可选功能：默认直接进本机模式，要用云同步时从「我的 → 账号与云同步」再登录
    await enterLocal();
  }

  boot();
})();

