// 桌面端远程服务器桥：本机服务只在回环地址运行。
// 页面仍然请求本机同源 API；这里把请求转发到配置的远端 QuizBook 服务器。
import fs from 'node:fs';
import path from 'node:path';
import http from 'node:http';
import https from 'node:https';
import tls from 'node:tls';
import crypto from 'node:crypto';

const MAX_BODY = 2 * 1024 * 1024;

function toPem(der) {
  const b64 = der.toString('base64').match(/.{1,64}/g) || [];
  return '-----BEGIN CERTIFICATE-----\n' + b64.join('\n') + '\n-----END CERTIFICATE-----\n';
}

function loadPinnedCert(certPaths) {
  for (const p of certPaths || []) {
    if (!p) continue;
    try {
      if (!fs.existsSync(p)) continue;
      const buf = fs.readFileSync(p);
      const text = buf.toString('utf8');
      const pem = text.includes('-----BEGIN CERTIFICATE-----') ? text : toPem(buf);
      const cert = new crypto.X509Certificate(pem);
      return { pem, raw: cert.raw, fingerprint: cert.fingerprint256, path: p };
    } catch (e) {}
  }
  return null;
}

export function normalizeRemoteServer(raw) {
  const input = String(raw == null ? '' : raw).trim();
  if (!input) return '';
  if (input.length > 300) throw new Error('服务器地址太长');
  let value = input;
  if (/^[a-z][a-z0-9+.-]*:\/\//i.test(value) && !/^https?:\/\//i.test(value)) {
    throw new Error('服务器地址只支持 http 或 https');
  }
  if (!/^https?:\/\//i.test(value)) value = 'https://' + value;
  let url;
  try { url = new URL(value); } catch (e) { throw new Error('服务器地址格式不对'); }
  if (url.protocol !== 'http:' && url.protocol !== 'https:') throw new Error('服务器地址只支持 http 或 https');
  if (!url.hostname) throw new Error('服务器地址格式不对');
  if (url.username || url.password) throw new Error('服务器地址不要带账号密码');
  if (url.search || url.hash) throw new Error('服务器地址不要带参数');
  const pathname = url.pathname.replace(/\/+$/, '');
  return url.origin + pathname;
}

function isLoopbackHost(host) {
  const h = String(host || '').toLowerCase();
  return h === 'localhost' || h === '127.0.0.1' || h === '::1' || h === '[::1]';
}

function proxyErrorText(err) {
  const code = String((err && err.code) || '');
  if (code === 'ECONNREFUSED') return '连不上服务器，请检查地址和端口';
  if (code === 'ENOTFOUND' || code === 'EAI_AGAIN') return '找不到服务器地址';
  if (code === 'ETIMEDOUT') return '连接服务器超时';
  if (/CERT|TLS|SSL/i.test(code)) return '服务器证书校验失败';
  return '连不上服务器';
}

export function createDesktopBridge(options) {
  const dataDir = options.dataDir;
  const localPort = Number(options.localPort) || 0;
  const configPath = path.join(dataDir, 'desktop-server.json');
  const pinned = loadPinnedCert(options.certPaths);

  let server = '';
  try {
    if (fs.existsSync(configPath)) {
      const saved = JSON.parse(fs.readFileSync(configPath, 'utf8') || '{}');
      server = normalizeRemoteServer(saved.server || '');
    }
  } catch (e) {
    server = '';
  }

  function save(serverValue) {
    const tmp = configPath + '.tmp';
    fs.writeFileSync(tmp, JSON.stringify({ server: serverValue || '' }, null, 2));
    fs.renameSync(tmp, configPath);
  }

  function getServer() { return server; }
  function hasPinnedCert() { return !!pinned; }
  function pinnedPath() { return pinned ? pinned.path : ''; }

  function setServer(raw) {
    const normalized = normalizeRemoteServer(raw);
    if (normalized) {
      const target = new URL(normalized);
      if (isLoopbackHost(target.hostname) && localPort && Number(target.port || (target.protocol === 'https:' ? 443 : 80)) === localPort) {
        throw new Error('不能填本机服务地址');
      }
    }
    save(normalized);
    server = normalized;
    return server;
  }

  function forward(req, res, url) {
    if (!server) return false;
    let base;
    try { base = new URL(server); } catch (e) {
      res.writeHead(502, { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store' });
      res.end(JSON.stringify({ ok: false, error: '服务器地址无效' }));
      return true;
    }

    const chunks = [];
    let size = 0;
    let tooLarge = false;
    req.on('data', (chunk) => {
      if (tooLarge) return;
      size += chunk.length;
      if (size > MAX_BODY) {
        tooLarge = true;
        res.writeHead(413, { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store' });
        res.end(JSON.stringify({ ok: false, error: '请求内容太大' }));
        return;
      }
      chunks.push(chunk);
    });
    req.on('error', () => {
      if (!res.headersSent) {
        res.writeHead(400, { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store' });
        res.end(JSON.stringify({ ok: false, error: '请求读取失败' }));
      }
    });
    req.on('end', () => {
      if (tooLarge || res.headersSent) return;
      const body = Buffer.concat(chunks);
      const headers = {};
      for (const name of ['authorization', 'content-type', 'accept', 'x-http-method-override']) {
        if (req.headers[name]) headers[name] = req.headers[name];
      }
      if (body.length) headers['content-length'] = String(body.length);

      const basePath = base.pathname.replace(/\/+$/, '');
      const targetPath = basePath + url.pathname + (url.search || '');
      const transport = base.protocol === 'https:' ? https : http;
      const requestOptions = {
        protocol: base.protocol,
        hostname: base.hostname,
        port: base.port || (base.protocol === 'https:' ? 443 : 80),
        path: targetPath,
        method: req.method,
        headers,
        timeout: 30000,
      };
      if (base.protocol === 'https:' && pinned) {
        requestOptions.ca = tls.rootCertificates.concat(pinned.pem);
        requestOptions.checkServerIdentity = (hostname, cert) => {
          if (cert && cert.raw && Buffer.compare(cert.raw, pinned.raw) === 0) return undefined;
          return tls.checkServerIdentity(hostname, cert);
        };
      }

      let finished = false;
      const fail = (err) => {
        if (finished) return;
        finished = true;
        if (!res.headersSent) {
          res.writeHead(502, { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store' });
          res.end(JSON.stringify({ ok: false, error: proxyErrorText(err) }));
        } else {
          try { res.destroy(); } catch (e) {}
        }
      };

      let remote;
      try { remote = transport.request(requestOptions, (pres) => {
        if (finished) { pres.resume(); return; }
        finished = true;
        const outHeaders = {
          'Content-Type': pres.headers['content-type'] || 'application/json; charset=utf-8',
          'Cache-Control': 'no-store',
          'X-Content-Type-Options': 'nosniff',
        };
        res.writeHead(pres.statusCode || 502, outHeaders);
        pres.pipe(res);
        pres.on('error', () => { try { res.destroy(); } catch (e) {} });
      }); } catch (e) { fail(e); return; }

      remote.on('timeout', () => {
        const err = new Error('timeout');
        err.code = 'ETIMEDOUT';
        remote.destroy(err);
      });
      remote.on('error', fail);
      remote.end(body.length ? body : undefined);
    });
    return true;
  }

  return { getServer, setServer, hasPinnedCert, pinnedPath, forward };
}