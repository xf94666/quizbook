// 网络层：壳里走 Java 桥（HttpURLConnection），浏览器里走同源 fetch
// 这样页面永远不会触发混合内容 / CORS，服务器可以只有 http
(function () {
  const hasNative = () => !!(window.Native && typeof window.Native.api === 'function');
  const isDesktop = () => !!(window.__QB_DESKTOP && window.__QB_DESKTOP.desktop);
  const desktopServer = () => {
    if (!isDesktop()) return '';
    return String(window.__QB_DESKTOP.server || '');
  };

  async function desktopSetServer(server) {
    const res = await fetch('api/v1/desktop/server', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ server: String(server || '') }),
    });
    const text = await res.text();
    let data = null;
    try { data = JSON.parse(text); } catch (e) {}
    if (!res.ok || !data || !data.ok) {
      throw new Error((data && data.error) || '服务器地址保存失败');
    }
    if (!window.__QB_DESKTOP) window.__QB_DESKTOP = { desktop: true };
    window.__QB_DESKTOP.server = data.server || '';
    window.__QB_DESKTOP.hasCert = !!(data && data.hasCert);
    return data;
  }

  let token = '';
  function setToken(t) { token = String(t || ''); }
  function getToken() { return token; }

  // 壳里的 Java 桥是同步阻塞的：直接调会卡住 WebView 的界面线程。
  // 新壳用 apiAsync（后台线程跑网络，完成后回调 JS）；老壳没有这个方法才退回同步调用。
  const NATIVE_TIMEOUT = 12000;
  let cbSeq = 0;
  const cbPending = new Map();

  function nativeApi(pathname, method, body, tk) {
    return new Promise(function (resolve, reject) {
      if (!window.Native || typeof window.Native.apiAsync !== 'function') {
        try { resolve(window.Native.api(pathname, method, body, tk)); }
        catch (e) { reject(e); }
        return;
      }
      const id = 'qbapi_' + (++cbSeq);
      const timer = setTimeout(function () {
        if (!cbPending.has(id)) return;
        cbPending.delete(id);
        reject(new Error('连接超时（12 秒）'));
      }, NATIVE_TIMEOUT);
      cbPending.set(id, { resolve: resolve, timer: timer });
      try {
        window.Native.apiAsync(pathname, method, body, tk, id);
      } catch (e) {
        clearTimeout(timer);
        cbPending.delete(id);
        reject(e);
      }
    });
  }

  window.__qbApiDone = function (id, text) {
    const p = cbPending.get(id);
    if (!p) return;
    cbPending.delete(id);
    clearTimeout(p.timer);
    p.resolve(text);
  };

  async function raw(path, opt) {
    opt = opt || {};
    if (hasNative()) {
      const body = opt.body == null ? '' : JSON.stringify(opt.body);
      const text = await nativeApi('/api/v1' + path, opt.method || 'GET', body, token);
      if (text == null || text === '') throw new Error('服务器没有响应');
      return text;
    }
    const headers = {};
    if (opt.body != null) headers['Content-Type'] = 'application/json';
    if (token) headers.Authorization = 'Bearer ' + token;
    const res = await fetch('api/v1' + path, {
      method: opt.method || 'GET',
      headers,
      body: opt.body == null ? undefined : JSON.stringify(opt.body),
    });
    const text = await res.text();
    if (!res.ok) {
      const err = new Error('HTTP ' + res.status + ' ' + text.slice(0, 100));
      err.status = res.status;
      err.body = text;
      throw err;
    }
    return text;
  }

  async function api(path, opt) {
    let text;
    try {
      text = await raw(path, opt);
    } catch (e) {
      if (e && e.body) {
        try {
          const data = JSON.parse(e.body);
          e.data = data;
          if (data && data.error) e.message = data.error;
          if (data && data.code) e.code = data.code;
        } catch (err) {}
      }
      throw e;
    }
    let obj;
    try { obj = JSON.parse(text); } catch (e) { throw new Error('返回格式不对：' + text.slice(0, 80)); }
    if (obj && obj.__error) {
      const err = new Error(obj.__error);
      const m = /^HTTP (\d{3})/.exec(String(obj.__error));
      if (m) err.status = Number(m[1]);
      throw err;
    }
    return obj;
  }

  function serverBase() {
    if (hasNative() && window.Native.server) return Native.server();
    if (isDesktop() && desktopServer()) return desktopServer();
    // 挂在反向代理子路径下（例如 /quizbook/）时，地址也要带上这段前缀
    try {
      const dir = new URL('.', location.href);
      return (dir.origin + dir.pathname).replace(/\/+$/, '');
    } catch (e) {}
    return location.origin;
  }

  window.QB = window.QB || {};
  QB.api = api;
  QB.raw = raw;
  QB.hasNative = hasNative;
  QB.isDesktop = isDesktop;
  QB.desktopServer = desktopServer;
  QB.desktopSetServer = desktopSetServer;
  QB.serverBase = serverBase;
  QB.setToken = setToken;
  QB.getToken = getToken;
  QB.fileUrl = (p) => {
    const base = serverBase() + p;
    if (!token) return base;
    return base + (p.indexOf('?') >= 0 ? '&' : '?') + 'token=' + encodeURIComponent(token);
  };
})();
