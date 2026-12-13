// 局域网同步协议自测：真实 Node 对端服务 + 一个模拟平板的客户端
// 跑法：node tests\lan-test.mjs
import { spawn } from 'node:child_process';
import dgram from 'node:dgram';
import path from 'node:path';
import fs from 'node:fs';
import os from 'node:os';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const PORT = 8850;
const BASE = 'http://127.0.0.1:' + PORT;
const DATADIR = fs.mkdtempSync(path.join(os.tmpdir(), 'qb-lan-'));

let pass = 0;
let fail = 0;
function ok(cond, name, extra) {
  if (cond) {
    pass++;
    console.log('  PASS  ' + name);
  } else {
    fail++;
    console.log('  FAIL  ' + name + (extra ? '  →  ' + JSON.stringify(extra) : ''));
  }
}

async function call(pathname, { method = 'GET', body, key } = {}) {
  const headers = {};
  if (key) headers['X-QB-Key'] = key;
  if (body != null) headers['Content-Type'] = 'application/json';
  const res = await fetch(BASE + pathname, {
    method,
    headers,
    body: body == null ? undefined : JSON.stringify(body),
  });
  const text = await res.text();
  let obj = null;
  try { obj = JSON.parse(text); } catch (e) { obj = { __text: text }; }
  return { status: res.status, obj };
}

function udpProbe(port) {
  return new Promise((resolve) => {
    const s = dgram.createSocket('udp4');
    let got = null;
    const done = () => { try { s.close(); } catch (e) {} resolve(got); };
    s.on('message', (m) => { got = String(m); done(); });
    s.on('error', () => done());
    setTimeout(done, 2500);
    s.send(Buffer.from('QB_DISCOVER_V1'), port, '127.0.0.1');
  });
}
const child = spawn(process.execPath, [path.join(ROOT, 'tools', 'lan-host.mjs'), String(PORT)], {
  env: { ...process.env, QB_DATA: DATADIR, QB_UDP_PORT: '8858' },
  stdio: ['ignore', 'pipe', 'pipe'],
});
child.stdout.on('data', (d) => process.stdout.write('  [host] ' + d.toString()));
child.stderr.on('data', (d) => process.stderr.write('  [host:err] ' + d.toString()));

async function waitReady() {
  for (let i = 0; i < 60; i++) {
    try {
      const r = await call('/qb/info');
      if (r.status === 200 && r.obj.ok) return r.obj;
    } catch (e) {}
    await new Promise((r) => setTimeout(r, 150));
  }
  throw new Error('服务没起来');
}

const main = async () => {
  let info;
  try {
    info = await waitReady();
  } catch (e) {
    console.log('FAIL  服务启动：' + e.message);
    fail++;
    child.kill();
    process.exit(1);
  }
  console.log('\n[1] 基本信息');
  const host = await call('/host/info');
  ok(!('code' in info) || info.code === undefined, '对外 /qb/info 不再返回配对码（不然谁都能读到）');
  ok(!!host.obj.code && String(host.obj.code).length === 6, '本机页面上配对码是 6 位，实际 ' + host.obj.code);
  ok(info.name === '这台电脑', '设备名默认是“这台电脑”，实际 ' + info.name);
  ok(info.account === '这台电脑', '对外 /qb/info 带上账户名（没命名时用设备名），实际 ' + info.account);
  const udp = await udpProbe(8858);
  let uj = null;
  try { uj = JSON.parse(udp || '{}'); } catch (e) { uj = null; }
  ok(uj && uj.app === 'quizbook' && uj.port === PORT, 'UDP 发现能应答（app/port 正确），实际 ' + (udp || '无应答'));
  ok(!uj || !('code' in uj), 'UDP 应答里不带配对码');

  console.log('\n[2] 配对码校验');
  const bad = await call('/qb/pair/request', { method: 'POST', body: { code: '000000', from: { id: 'pad-1', name: '平板' } } });
  ok(bad.status === 403, '错的配对码被拒（403），实际 ' + bad.status);
  const noCode = await call('/qb/pair/request', { method: 'POST', body: { from: { id: 'pad-1', name: '平板' } } });
  ok(noCode.status === 403, '不带配对码、也没说明要对方确认，照样被拒（403），实际 ' + noCode.status);

  console.log('\n[2b] 无配对码配对：不输码，等电脑上的人点接受');
  const reqC = await call('/qb/pair/request', {
    method: 'POST',
    body: { mode: 'confirm', from: { id: 'pad-2', name: '平板（无码）', addr: '192.168.1.21', port: 8852, account: { id: 'ac-test', name: '小王的题库' } } },
  });
  ok(reqC.obj.ok === true && !!reqC.obj.requestId, '无码配对请求被受理');
  const pendC = await call('/qb/pair/status?requestId=' + reqC.obj.requestId);
  ok(pendC.obj.status === 'pending', '电脑上没点接受前，状态还是 pending，实际 ' + pendC.obj.status);
  const incC = await call('/host/incoming');
  const incPair = (incC.obj.items || []).find((x) => x.kind === 'pair' && x.requestId === reqC.obj.requestId);
  ok(!!incPair && incPair.via === 'confirm', '电脑端待确认列表里标出这是“无配对码”请求', incPair);
  ok(!!incPair && incPair.from && incPair.from.account && incPair.from.account.name === '小王的题库',
    '请求里带着账户名，电脑端认得出是谁', incPair && incPair.from && incPair.from.account);
  const cC = await call('/host/confirm', { method: 'POST', body: { kind: 'pair', id: reqC.obj.requestId, action: 'accept' } });
  ok(cC.obj.ok && cC.obj.peer && cC.obj.peer.key, '电脑端点接受后生成了密钥');
  const keyC = cC.obj.peer.key;
  const stC = await call('/qb/pair/status?requestId=' + reqC.obj.requestId);
  ok(stC.obj.status === 'accepted' && stC.obj.key === keyC, '无码配对也能拿到 accepted 和密钥');

  console.log('\n[3] 正常配对：请求 → 电脑端确认 → 拿到密钥');
  const req = await call('/qb/pair/request', {
    method: 'POST',
    body: { code: host.obj.code, from: { id: 'pad-1', name: '平板', addr: '192.168.1.20', port: 8851 } },
  });
  ok(req.obj.ok === true && !!req.obj.requestId, '配对请求被受理');
  const pend = await call('/qb/pair/status?requestId=' + req.obj.requestId);
  ok(pend.obj.status === 'pending', '确认前状态是 pending，实际 ' + pend.obj.status);
  const pre = await call('/qb/snapshot', { key: 'nokey' });
  ok(pre.status === 403, '没密钥读不到数据（403），实际 ' + pre.status);

  const c1 = await call('/host/confirm', { method: 'POST', body: { kind: 'pair', id: req.obj.requestId, action: 'accept' } });
  ok(c1.obj.ok && c1.obj.peer && c1.obj.peer.key, '电脑端点接受后生成了密钥');
  const key = c1.obj.peer.key;
  const st = await call('/qb/pair/status?requestId=' + req.obj.requestId);
  ok(st.obj.status === 'accepted' && st.obj.key === key, '发起方轮询拿到 accepted 和密钥');

  console.log('\n[4] 电脑端页面写入数据后，平板能看到清单');
  await call('/host/store', {
    method: 'POST',
    body: {
      records: [
        { id: 'r1', title: '高数期末', category: 'Study', content: '极限的定义与求法，洛必达法则' },
        { id: 'r2', title: '线代', category: 'Study', content: '矩阵的秩' },
      ],
      categories: [{ name: 'Study' }],
    },
  });
  const snap = await call('/qb/snapshot', { key });
  ok(snap.obj.records.length === 2, '快照里是 2 条记录，实际 ' + snap.obj.records.length);
  ok(String(snap.obj.records[0].content).length <= 80, '快照正文按 80 字截断');
  ok(snap.obj.files.length === 0, '还没有资料文件');
  const snapC = await call('/qb/snapshot', { key: keyC });
  ok(snapC.status === 200 && snapC.obj.records.length === 2, '无码配对拿到的密钥权限一样（能读清单）');

  console.log('\n[5] 平板发起“拉取”：先预览，电脑确认后才给数据');
  const plan1 = await call('/qb/sync/plan', {
    method: 'POST',
    key,
    body: {
      dir: 'pull',
      from: { id: 'pad-1', name: '平板' },
      items: { records: true, categories: true, files: [] },
      preview: { records: 2, files: 0, samples: ['高数期末：极限的定义…'] },
    },
  });
  ok(plan1.obj.ok && plan1.obj.planId, '同步请求被受理');
  const p1 = await call('/qb/sync/status?planId=' + plan1.obj.planId, { key });
  ok(p1.obj.status === 'pending', '确认前是 pending');
  const early = await call('/qb/sync/export?planId=' + plan1.obj.planId, { key });
  ok(early.status === 409 || early.status === 403, '没确认就取数据会被挡（' + early.status + '）');
  const c2 = await call('/host/confirm', { method: 'POST', body: { kind: 'plan', id: plan1.obj.planId, action: 'accept' } });
  ok(c2.obj.ok, '电脑端点接受');
  const ex = await call('/qb/sync/export?planId=' + plan1.obj.planId, { key });
  ok(ex.obj.ok && ex.obj.data.records.length === 2, '导出 2 条记录，实际 ' + (ex.obj.data.records || []).length);
  ok(ex.obj.data.categories.length === 1, '分类一起导出');
  const p2 = await call('/qb/sync/status?planId=' + plan1.obj.planId, { key });
  ok(p2.obj.status === 'done', '取完数据后状态变 done');

  console.log('\n[6] 平板发起“推送”：电脑确认后写入，并能在电脑页面看到');
  const plan2 = await call('/qb/sync/plan', {
    method: 'POST',
    key,
    body: { dir: 'push', from: { id: 'pad-1', name: '平板' }, items: { records: true, files: [] }, preview: { records: 1, files: 0, samples: ['平板上的记录'] } },
  });
  ok(plan2.obj.ok, '推送请求被受理');
  const c3 = await call('/host/confirm', { method: 'POST', body: { kind: 'plan', id: plan2.obj.planId, action: 'accept' } });
  ok(c3.obj.ok, '电脑端点接受');
  const fileB64 = Buffer.from('这是平板传过来的 txt 内容').toString('base64');
  const im = await call('/qb/sync/import', {
    method: 'POST',
    key,
    body: {
      planId: plan2.obj.planId,
      data: {
        records: [{ id: 'r3', title: '平板新记录', category: 'Study', content: '从平板推过来的' }],
        categories: [],
        files: [{ id: 'f1', name: '平板笔记.txt', ext: '.txt', mime: 'text/plain', category: 'Study', size: 30, data: fileB64 }],
      },
    },
  });
  ok(im.obj.ok && im.obj.imported.records === 1, '导入 1 条记录，实际 ' + (im.obj.imported || {}).records);
  ok(im.obj.imported.files === 1, '导入 1 份资料，实际 ' + (im.obj.imported || {}).files);
  const store = await call('/host/store');
  ok(store.obj.records.some((r) => r.id === 'r3'), '电脑页面能看到平板推来的记录');
  ok(store.obj.files.some((f) => f.id === 'f1' && f.size > 0), '资料文件落盘（大小 ' + ((store.obj.files.find((f) => f.id === 'f1') || {}).size) + ' 字节）');
  ok(store.obj.syncAt > 0, 'syncAt 记下了同步时间（页面可据此提示载入）');

  console.log('\n[7] 拒绝路径');
  const plan3 = await call('/qb/sync/plan', { method: 'POST', key, body: { dir: 'pull', from: { id: 'pad-1' }, items: { records: true }, preview: {} } });
  await call('/host/confirm', { method: 'POST', body: { kind: 'plan', id: plan3.obj.planId, action: 'reject' } });
  const p3 = await call('/qb/sync/status?planId=' + plan3.obj.planId, { key });
  ok(p3.obj.status === 'rejected', '拒绝后状态是 rejected');
  const ex3 = await call('/qb/sync/export?planId=' + plan3.obj.planId, { key });
  ok(ex3.status === 409 || ex3.status === 403, '被拒的请求取不到数据');

  console.log('\n[8] 页面能打开（服务顺带托管 web）');
  const page = await fetch(BASE + '/');
  ok(page.status === 200, '首页 200');
  const html = await page.text();
  ok(html.indexOf('QuizBook') >= 0 || html.indexOf('app.js') >= 0, '首页确实是 App 页面');

  child.kill();
  fs.rmSync(DATADIR, { recursive: true, force: true });
  console.log('\n结果：PASS ' + pass + ' / FAIL ' + fail);
  process.exit(fail ? 1 : 0);
};

main().catch((e) => {
  console.log('测试异常：' + (e && e.stack || e));
  child.kill();
  process.exit(1);
});
