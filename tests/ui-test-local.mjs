import { spawn } from 'node:child_process';
import fs from 'node:fs';
import http from 'node:http';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const PORT = 8733;
const CDP_PORT = 9225;
const APP_URL = `http://127.0.0.1:${PORT}/`;
const CHROME = 'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe';
const outDir = path.dirname(fileURLToPath(import.meta.url));
const dataDir = path.join(outDir, 'local-test-data-' + Date.now());
const userData = path.join(outDir, 'chrome-local-' + Date.now());
const MIME = {
  '.html': 'text/html; charset=utf-8', '.js': 'application/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8', '.json': 'application/json; charset=utf-8',
  '.png': 'image/png', '.svg': 'image/svg+xml',
};

fs.mkdirSync(dataDir, { recursive: true });
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
// 纯静态服务：没有账号 API；应用启动不访问服务器，账号页也要填了地址点登录才连
const server = http.createServer((req, res) => {
  let p = decodeURIComponent(new URL(req.url, 'http://x').pathname);
  if (p === '/') p = '/index.html';
  if (p.startsWith('/api/')) {
    setTimeout(() => {
      res.writeHead(404, { 'Content-Type': 'application/json; charset=utf-8' });
      res.end('{"ok":false,"error":"no api in local test"}');
    }, 200);
    return;
  }
  const f = path.join(ROOT, 'web', p);
  if (!fs.existsSync(f) || !fs.statSync(f).isFile()) {
    res.writeHead(404, { 'Content-Type': 'text/plain' });
    res.end('not found');
    return;
  }
  res.writeHead(200, { 'Content-Type': MIME[path.extname(f)] || 'application/octet-stream' });
  fs.createReadStream(f).pipe(res);
});
await new Promise((resolve) => server.listen(PORT, '127.0.0.1', resolve));

const chrome = spawn(CHROME, [
  '--headless=new', '--disable-gpu', '--no-first-run', '--no-default-browser-check',
  '--remote-debugging-port=' + CDP_PORT, '--remote-allow-origins=*',
  '--user-data-dir=' + userData, '--window-size=390,844', APP_URL,
], { stdio: 'ignore' });

async function getPage() {
  for (let i = 0; i < 60; i++) {
    try {
      const list = await (await fetch(`http://127.0.0.1:${CDP_PORT}/json/list`)).json();
      const page = list.find((x) => x.type === 'page' && x.webSocketDebuggerUrl);
      if (page) return page;
    } catch (e) {}
    await sleep(250);
  }
  throw new Error('Chrome CDP page not found');
}
const page = await getPage();
const ws = new WebSocket(page.webSocketDebuggerUrl);
await new Promise((resolve, reject) => { ws.onopen = resolve; ws.onerror = reject; });
let seq = 0;
const pending = new Map();
const exceptions = [];
const apiRequests = [];
ws.onmessage = (ev) => {
  const msg = JSON.parse(ev.data);
  if (msg.method === 'Runtime.exceptionThrown') {
    const d = msg.params.exceptionDetails;
    exceptions.push((d.exception && (d.exception.description || d.exception.value)) || d.text || 'exception');
    return;
  }
  if (msg.method === 'Network.requestWillBeSent') {
    const url = msg.params.request.url || '';
    if (url.includes('/api/')) apiRequests.push(url);
    return;
  }
  if (!msg.id) return;
  const p = pending.get(msg.id);
  if (!p) return;
  pending.delete(msg.id);
  if (msg.error) p.reject(new Error(msg.error.message));
  else p.resolve(msg.result);
};
function send(method, params = {}) {
  return new Promise((resolve, reject) => {
    const id = ++seq;
    pending.set(id, { resolve, reject });
    ws.send(JSON.stringify({ id, method, params }));
  });
}
async function evalJs(expression) {
  const r = await send('Runtime.evaluate', { expression, awaitPromise: true, returnByValue: true, userGesture: true });
  if (r.exceptionDetails) {
    const d = r.exceptionDetails;
    throw new Error((d.exception && (d.exception.description || d.exception.value)) || d.text || 'evaluate failed');
  }
  return r.result && r.result.value;
}
await send('Page.enable');
await send('Runtime.enable');
await send('Network.enable');
await send('DOM.enable');
await send('Emulation.setDeviceMetricsOverride', { width: 390, height: 844, deviceScaleFactor: 1, mobile: true });
await sleep(2200);

const checks = [];
const check = (name, ok, extra = '') => {
  checks.push([name, !!ok, extra]);
  console.log((ok ? 'PASS ' : 'FAIL ') + name + (extra ? ' :: ' + extra : ''));
};
const body = () => evalJs('document.body.innerText');
const shot = async (name) => {
  const r = await send('Page.captureScreenshot', { format: 'png' });
  fs.writeFileSync(path.join(outDir, name), Buffer.from(r.data, 'base64'));
};
const modalText = () => evalJs(`(() => { const m = document.getElementById('modal'); return m && !m.classList.contains('hidden') ? document.getElementById('modalBody').innerText : ''; })()`);
const click = (selector) => evalJs(`(() => { const el = document.querySelector(${JSON.stringify(selector)}); if (!el) return false; el.click(); return true; })()`);
const waitFor = async (expr, ms = 6000) => {
  const end = Date.now() + ms;
  while (Date.now() < end) {
    try { if (await evalJs(expr)) return true; } catch (e) {}
    await sleep(150);
  }
  return false;
};

let text = await body();
check('启动就是资料页', text.includes('资料') && text.includes('新建'));
check('没有登录/服务器界面', !text.includes('登录') && !text.includes('连不上服务器') && !text.includes('确认密码'));
check('底部有三个入口', text.includes('资料') && text.includes('记录') && text.includes('我的'));
check('启动不拉服务器数据', apiRequests.length === 0, apiRequests.join(' | '));

await click('[data-act="new-paper"]');
await sleep(200);
const newPaperUI = await evalJs(`(() => ({
  datalist: document.querySelectorAll('#paperCats, datalist').length,
  catRow: !!document.querySelector('[data-act="pick-cat"][data-target="paper"]'),
  pickZone: !!document.getElementById('pickZone'),
  kinds: document.querySelectorAll('.kind-card').length,
}))()`);
check('新建页不依赖原生下拉', newPaperUI.datalist === 0, JSON.stringify(newPaperUI));
check('新建页分类是独立小窗入口', newPaperUI.catRow && newPaperUI.pickZone && newPaperUI.kinds === 2, JSON.stringify(newPaperUI));
await shot('local-editor-paper-file.png');

await evalJs(`(() => { document.getElementById('paperName').value = '本机语文卷'; return true; })()`);
await click('[data-act="pick-cat"][data-target="paper"]');
await sleep(250);
const pickerOpen = await evalJs(`(() => {
  const w = document.getElementById('picker');
  return JSON.stringify({ open: !!w && !w.classList.contains('hidden'), chips: document.querySelectorAll('#pickerCatBar .chip').length });
})()`);
check('分类点开是独立小窗', JSON.parse(pickerOpen).open && JSON.parse(pickerOpen).chips >= 1, pickerOpen);
await evalJs(`(() => { document.getElementById('pickerNewCat').value = '期末'; return true; })()`);
await click('[data-act="picker-create-cat"]');
await sleep(300);
const catCreatedInline = await evalJs(`(() => {
  const d = JSON.parse(localStorage.getItem('qb.local.v1') || '{}');
  const lbl = document.getElementById('paperCatLabel');
  const w = document.getElementById('picker');
  return JSON.stringify({ cats: d.categories || [], on: lbl ? lbl.textContent.trim() : '', closed: !!w && w.classList.contains('hidden') });
})()`);
check('新建资料可就地建分类并选中', JSON.parse(catCreatedInline).on === '期末' && JSON.parse(catCreatedInline).cats.includes('期末'), catCreatedInline);

await click('[data-act="paper-kind"][data-kind="text"]');
await sleep(150);
await evalJs(`(() => { document.getElementById('paperText').value = '一、阅读理解\\n这是完全保存在手机里的试卷。'; document.getElementById('paperText').dispatchEvent(new Event('input', { bubbles: true })); return true; })()`);
await shot('local-editor-paper.png');
await click('[data-act="save-paper"]');
await sleep(1000);
text = await body();
check('文本试卷保存到资料页', text.includes('本机语文卷') && text.includes('期末'));

const saved = await evalJs(`(() => {
  const db = JSON.parse(localStorage.getItem('qb.local.v1') || '{}');
  const f = (db.filesCache || [])[0] || {};
  return JSON.stringify({ count: (db.filesCache || []).length, name: f.name, local: f.__local, hasUrl: !!f._url });
})()`);
const savedObj = JSON.parse(saved);
check('本地元数据已写入', savedObj.count === 1 && savedObj.name === '本机语文卷' && savedObj.local === true, saved);
const idbOk = await evalJs(`new Promise((resolve) => {
  const req = indexedDB.open('quizbook-local', 1);
  req.onsuccess = () => {
    const db = req.result;
    const tx = db.transaction('files', 'readonly');
    const all = tx.objectStore('files').getAll();
    all.onsuccess = () => resolve(!!(all.result && all.result[0] && all.result[0].blob && all.result[0].blob.size > 0));
    all.onerror = () => resolve(false);
  };
  req.onerror = () => resolve(false);
})`);
check('文件 Blob 写入 IndexedDB', idbOk);

await click('.paper-row');
await sleep(900);
text = await modalText();
const editorDbg = await evalJs(`(() => {
  const m = document.getElementById('modal');
  const b = document.getElementById('modalBody');
  return JSON.stringify({ hidden: m.classList.contains('hidden'), full: m.classList.contains('full'), title: (b.querySelector('.editor-head-title') || {}).textContent, hasTitle: !!(b.querySelector('.reader-title')), hasFab: !!(b.querySelector('.fab[data-act="view-edit-paper"]')), hasTextarea: !!document.getElementById('editPaperText'), body: (b.querySelector('.reader-body') || {}).textContent || '' });
})()`);
const editorDbgObj = JSON.parse(editorDbg);
check('点资料行先进只读阅读页，正文可读',
  editorDbgObj.hidden === false && editorDbgObj.full === true && editorDbgObj.title === '资料'
    && editorDbgObj.hasTitle && editorDbgObj.hasFab && !editorDbgObj.hasTextarea
    && String(editorDbgObj.body || '').includes('完全保存在手机里'),
  editorDbg);
// 阅读页右下角铅笔进入编辑页
await click('.fab[data-act="view-edit-paper"]');
await sleep(800);
const paperEditLoaded = await evalJs(`(document.getElementById('editPaperText') || {}).value || ''`);
check('阅读页右下角铅笔能进编辑页并回填正文', paperEditLoaded.includes('完全保存在手机里'), paperEditLoaded.slice(0, 80));

// 三点菜单里保留“查看内容”，文本资料仍走原来的纯文本预览
await click('[data-act="close-modal"]');
await sleep(250);
await click('.card-more');
await sleep(350);
const paperMenu = await evalJs(`(() => {
  const m = document.querySelector('.paper-row .card-menu');
  if (!m) return null;
  return { open: !m.classList.contains('hidden'), items: [...m.querySelectorAll('button')].map((b) => b.textContent.trim()).join('|') };
})()`);
check('资料三点菜单有查看内容与编辑',
  !!paperMenu && paperMenu.open && paperMenu.items.includes('查看内容') && paperMenu.items.includes('编辑'),
  JSON.stringify(paperMenu));
await click('[data-act="view-file"]');
await sleep(700);
text = await modalText();
check('菜单里的查看内容能正常预览', text.includes('完全保存在手机里') && !text.includes('不支持预览'), text.slice(0, 300));

// 编辑 TXT：改名 + 改正文
await click('[data-act="close-modal"]');
await sleep(250);
await click('.paper-row');
await sleep(700);
await click('.fab[data-act="view-edit-paper"]');
await sleep(800);
const loadedBody = await evalJs(`(document.getElementById('editPaperText') || {}).value || ''`);
check('编辑页回填 TXT 正文', loadedBody.includes('完全保存在手机里'), loadedBody.slice(0, 80));

// 备注：不再是一条常驻输入框，收成和分类一样的胶囊，点开小窗填
const noteUI = await evalJs(`(() => {
  const chip = document.querySelector('[data-act="edit-note"][data-target="edit"]');
  const inp = document.getElementById('editPaperNote');
  return JSON.stringify({
    chip: !!chip, chipText: (document.getElementById('editPaperNoteLabel') || {}).textContent || '',
    hidden: !!inp && inp.type === 'hidden', foot: !!document.querySelector('.editor-foot'),
  });
})()`);
const noteUIo = JSON.parse(noteUI);
check('备注收成胶囊按钮，不再占一条输入框',
  noteUIo.chip && noteUIo.hidden && noteUIo.foot === false && noteUIo.chipText === '未填', noteUI);
await click('[data-act="edit-note"][data-target="edit"]');
await sleep(350);
const noteSheet = await evalJs(`JSON.stringify({ ta: !!document.getElementById('noteSheetText'), save: !!document.querySelector('[data-act="note-save"]'), picker: !document.getElementById('picker').classList.contains('hidden') })`);
const noteSheetO = JSON.parse(noteSheet);
check('点备注胶囊弹出小窗', noteSheetO.ta && noteSheetO.save && noteSheetO.picker, noteSheet);
await evalJs(`(() => { document.getElementById('noteSheetText').value = '老师给的往年卷'; return true; })()`);
await click('[data-act="note-save"]');
await sleep(350);
const noteAfter = await evalJs(`JSON.stringify({ label: (document.getElementById('editPaperNoteLabel') || {}).textContent, val: (document.getElementById('editPaperNote') || {}).value, closed: document.getElementById('picker').classList.contains('hidden') })`);
const noteAfterO = JSON.parse(noteAfter);
check('备注保存后胶囊显示内容', noteAfterO.label === '老师给的往年卷' && noteAfterO.val === '老师给的往年卷' && noteAfterO.closed, noteAfter);

await evalJs(`(() => {
  document.getElementById('editPaperName').value = '本机语文卷改';
  document.getElementById('editPaperText').value = '改过的正文，仍然在手机里。';
  document.getElementById('editPaperText').dispatchEvent(new Event('input', { bubbles: true }));
  return true;
})()`);
await click('[data-act="save-paper-edit"]');
await sleep(900);
text = await body();
check('TXT 可以改名并保存', text.includes('本机语文卷改'), text.slice(0, 300));
const savedNote = await evalJs(`(() => { const d = JSON.parse(localStorage.getItem('qb.local.v1') || '{}'); return (d.filesCache && d.filesCache[0] && d.filesCache[0].note) || ''; })()`);
check('备注跟着资料一起保存', savedNote === '老师给的往年卷', savedNote);
await click('.paper-row');
await sleep(700);
await click('.fab[data-act="view-edit-paper"]');
await sleep(800);
const editedTa = await evalJs(`(document.getElementById('editPaperText') || {}).value || ''`);
check('TXT 修改后的正文生效', editedTa.includes('改过的正文'), editedTa.slice(0, 80));
await click('[data-act="close-modal"]');
await sleep(200);

await evalJs('location.reload()');
await sleep(1800);
text = await body();
check('刷新后资料仍在', text.includes('本机语文卷'));
check('刷新后仍不拉服务器数据', apiRequests.length === 0, apiRequests.join(' | '));

// 分类管理：资料页入口、创建、改名、批量合并/删除
check('资料页有分类管理入口', text.includes('分类管理') && text.includes('分类'));
await click('[data-act="manage-categories"]');
await sleep(250);
let catModal = await modalText();
check('分类管理弹窗列出已有分类', catModal.includes('分类管理') && catModal.includes('期末'), catModal.slice(0, 400));
await shot('local-category-manager.png');
await evalJs(`(() => { document.getElementById('newCatName').value = '阶段测试'; return true; })()`);
await click('[data-act="create-category"]');
await sleep(300);
let catData = JSON.parse(await evalJs(`JSON.stringify(JSON.parse(localStorage.getItem('qb.local.v1') || '{}').categories || [])`));
check('可以手动新建分类', catData.includes('阶段测试'), JSON.stringify(catData));
await click('[data-act="close-modal"]');
await sleep(200);
text = await body();
check('新建分类显示在资料分类栏', text.includes('阶段测试'));
await click('[data-act="manage-categories"]');
await sleep(200);
await evalJs(`window.prompt = () => '期末复习';`);
await click('[data-act="rename-category"][data-cat="期末"]');
await sleep(350);
const renamedCat = await evalJs(`(() => { const d = JSON.parse(localStorage.getItem('qb.local.v1') || '{}'); return d.filesCache[0].category; })()`);
check('改名分类会同步资料', renamedCat === '期末复习', renamedCat);
// 单个删除未使用的分类
await evalJs(`window.confirm = () => true;`);
await click('[data-act="delete-category"][data-cat="阶段测试"]');
await sleep(300);
catData = JSON.parse(await evalJs(`JSON.stringify(JSON.parse(localStorage.getItem('qb.local.v1') || '{}').categories || [])`));
check('可以删除单个分类', !catData.includes('阶段测试'), JSON.stringify(catData));
// 新建两个分类，演示批量合并
for (const n of ['批量A', '批量B']) {
  await evalJs(`(() => { document.getElementById('newCatName').value = ${JSON.stringify(n)}; return true; })()`);
  await click('[data-act="create-category"]');
  await sleep(220);
}
await evalJs(`(() => {
  const a = document.querySelector('.cat-check[value="批量A"]');
  const b = document.querySelector('.cat-check[value="批量B"]');
  if (a) a.click(); if (b) b.click();
  return true;
})()`);
await sleep(150);
const batchReady = await evalJs(`(() => ({ disabled: document.getElementById('catBatchRename').disabled, checked: document.querySelectorAll('.cat-check:checked').length }))()`);
check('分类支持多选批量操作', batchReady.disabled === false && batchReady.checked === 2, JSON.stringify(batchReady));
await evalJs(`window.prompt = () => '合并分类';`);
await click('[data-act="batch-rename-categories"]');
await sleep(350);
catData = JSON.parse(await evalJs(`JSON.stringify(JSON.parse(localStorage.getItem('qb.local.v1') || '{}').categories || [])`));
check('可以批量合并分类', catData.includes('合并分类') && !catData.includes('批量A') && !catData.includes('批量B'), JSON.stringify(catData));
await evalJs(`window.confirm = () => true;`);
await click('.cat-check[value="合并分类"]');
await sleep(100);
await click('[data-act="batch-delete-categories"]');
await sleep(300);
catData = JSON.parse(await evalJs(`JSON.stringify(JSON.parse(localStorage.getItem('qb.local.v1') || '{}').categories || [])`));
check('可以批量删除分类', !catData.includes('合并分类'), JSON.stringify(catData));
await click('[data-act="close-modal"]');
await sleep(250);
text = await body();
check('资料页显示改名后的分类', text.includes('期末复习') && text.includes('分类管理'));

// 资料页分类栏只放常用（全部 + 4 个 + 更多），多出来的收进“更多”面板（可搜索 / 新建）
await click('[data-act="manage-categories"]');
await sleep(300);
for (const n of ['常用A', '常用B', '常用C', '常用D']) {
  await evalJs(`(() => { document.getElementById('newCatName').value = ${JSON.stringify(n)}; return true; })()`);
  await click('[data-act="create-category"]');
  await sleep(280);
}
await click('[data-act="close-modal"]');
await sleep(300);
const catBarUI = await evalJs(`(() => {
  const chips = [...document.querySelectorAll('.cat-bar .chip')];
  return { n: chips.length, more: !!document.querySelector('.cat-bar .chip.more'), moreTxt: (document.querySelector('.cat-bar .chip.more') || {}).textContent || '' };
})()`);
check('顶部分类栏只显示 全部 + 4 个常用 + 更多',
  catBarUI.n === 6 && catBarUI.more && /更多/.test(catBarUI.moreTxt), JSON.stringify(catBarUI));
await click('[data-act="paper-more-cats"]');
await sleep(400);
const morePanel = await evalJs(`(() => ({
  search: !!document.getElementById('catFilterSearch'),
  create: !!document.getElementById('catFilterNew'),
  manager: !!document.getElementById('newCatName'),
  chips: document.querySelectorAll('#catFilterChips .chip').length,
}))()`);
check('更多分类面板有搜索与新建',
  morePanel.search && morePanel.create && !morePanel.manager && morePanel.chips > 5, JSON.stringify(morePanel));
await evalJs(`(() => { document.getElementById('catFilterNew').value = '快捷分类'; return true; })()`);
await click('[data-act="filter-cat-create"]');
await sleep(450);
text = await body();
check('快捷分类创建成功', text.includes('快捷分类'), text.slice(0, 400));
await click('.cat-bar .chip[data-cat=""]');
await sleep(250);

await click('#tabs button[data-tab="records"]');
await sleep(300);
await click('[data-act="new-record"]');
await sleep(250);
const recordCatUI = await evalJs(`(() => ({
  datalist: document.querySelectorAll('datalist').length,
  title: !!document.getElementById('recordTitle'),
  catRow: !!document.querySelector('[data-act="pick-cat"][data-target="record"]'),
}))()`);
check('记录弹窗有标题与分类入口', recordCatUI.datalist === 0 && recordCatUI.title && recordCatUI.catRow, JSON.stringify(recordCatUI));

const editorUI = await evalJs(`(() => {
  const m = document.getElementById('modal');
  const b = document.getElementById('modalBody');
  const r = b.getBoundingClientRect();
  const back = document.querySelector('.editor-back');
  const save = document.querySelector('.editor-save');
  return {
    full: m.classList.contains('full'),
    w: Math.round(r.width), h: Math.round(r.height),
    vw: window.innerWidth, vh: window.innerHeight,
    radius: getComputedStyle(b).borderTopLeftRadius,
    backIcon: !!back,
    saveText: save ? save.textContent.trim() : '',
    titleCls: (document.getElementById('recordTitle') || {}).className || '',
    chips: !!document.querySelector('.editor-bar .editor-chips'),
    chipsAboveText: (() => {
      const c = document.querySelector('.editor-bar .editor-chips');
      const t = document.getElementById('recordText');
      if (!c || !t) return false;
      return Math.round(c.getBoundingClientRect().bottom) <= Math.round(t.getBoundingClientRect().top) + 1;
    })(),
  };
})()`);
check('记录编辑页整屏铺满而不是居中小窗',
  editorUI.full && editorUI.w >= editorUI.vw - 2 && editorUI.h >= editorUI.vh - 2 && editorUI.radius === '0px',
  JSON.stringify(editorUI));
check('编辑页顶栏是返回箭头 + 文字保存',
  editorUI.backIcon && editorUI.saveText === '保存' && editorUI.titleCls.includes('editor-title') && editorUI.chips,
  JSON.stringify(editorUI));
check('分类与关联资料在顶部一行小按钮，正文之前',
  editorUI.chips && editorUI.chipsAboveText, JSON.stringify(editorUI));
await shot('local-editor-new.png');
await click('[data-act="pick-paper"][data-target="record"]');
await sleep(250);
await evalJs(`(() => {
  const s = document.getElementById('pickerPaperSearch');
  s.value = '本机语文卷';
  s.dispatchEvent(new Event('input', { bubbles: true }));
  return true;
})()`);
await sleep(200);
const comboItems = await evalJs(`document.querySelectorAll('#pickerPaperList .picker-item').length`);
check('关联资料小窗可筛选', comboItems === 1, String(comboItems));
await click('#pickerPaperList .picker-item');
await sleep(200);
await click('[data-act="pick-cat"][data-target="record"]');
await sleep(250);
await evalJs(`(() => { document.getElementById('pickerNewCat').value = '错题'; return true; })()`);
await click('[data-act="picker-create-cat"]');
await sleep(250);
const recCatOn = await evalJs(`(() => { const l = document.getElementById('recordCatLabel'); return l ? l.textContent.trim() : ''; })()`);
check('记录可就地建分类并选中', recCatOn === '错题', recCatOn);
await evalJs(`(() => {
  document.getElementById('recordText').value = '本机记录：错题复习。';
  document.getElementById('recordText').dispatchEvent(new Event('input', { bubbles: true }));
  return true;
})()`);
const countText = await evalJs(`(() => { const c = document.getElementById('recordCount'); return c ? c.textContent.trim() : ''; })()`);
check('编辑页底部实时显示共 N 字', countText === '共 10 字', countText);
await click('[data-act="save-record"]');
await sleep(500);
text = await body();
check('做题记录保存在本机', text.includes('本机记录：错题复习') && text.includes('本机语文卷') && text.includes('错题'), text.slice(0, 500));

const titleBox = await evalJs(`(() => {
  const t = document.querySelector('.record-title');
  if (!t) return null;
  const r = t.getBoundingClientRect();
  return { h: Math.round(r.height), align: getComputedStyle(t).textAlign, cls: t.className };
})()`);
check('无标题记录标题行不被空态样式撑开', !!titleBox && titleBox.h < 40 && titleBox.align === 'start', JSON.stringify(titleBox));

const draftAfterSave = await evalJs(`(() => {
  const all = JSON.parse(localStorage.getItem('qb.drafts.v1') || '{}');
  return Object.keys(all).length;
})()`);
check('保存成功后不残留草稿', draftAfterSave === 0, String(draftAfterSave));

// 草稿保护：写一半的改动，先自动落在本机
await click('[data-act="new-record"]');
await sleep(250);
await evalJs(`(() => {
  const t = document.getElementById('recordText');
  t.value = '草稿里的半句话';
  t.dispatchEvent(new Event('input', { bubbles: true }));
  return true;
})()`);
await sleep(1100);
const draftSaved = await evalJs(`(() => {
  const all = JSON.parse(localStorage.getItem('qb.drafts.v1') || '{}');
  return (all['record-new'] && all['record-new'].fields.recordText) || null;
})()`);
check('写一半会自动存草稿', draftSaved === '草稿里的半句话', String(draftSaved));
await click('[data-act="close-modal"]');
await sleep(300);
const leaveTip = await evalJs(`(() => {
  const w = document.getElementById('picker');
  const box = document.getElementById('pickerBox');
  const acts = Array.from(box.querySelectorAll('[data-act]')).map((b) => b.getAttribute('data-act'));
  return { open: !w.classList.contains('hidden'), title: box.textContent.includes('还没保存'), acts: acts.join(',') };
})()`);
check('退出前给出“丢弃修改 / 保存修改”', leaveTip.open && leaveTip.title && leaveTip.acts === 'draft-discard,draft-save', JSON.stringify(leaveTip));
await click('[data-act="draft-discard"]');
await sleep(400);
const discarded = await evalJs(`(() => {
  const all = JSON.parse(localStorage.getItem('qb.drafts.v1') || '{}');
  const d = JSON.parse(localStorage.getItem('qb.local.v1') || '{}');
  return { kept: !!all['record-new'], recs: (d.records || []).length };
})()`);
check('丢弃修改后草稿清掉、记录不增加', !discarded.kept && discarded.recs === 1, JSON.stringify(discarded));

// 关掉一个空编辑页后立刻再开一个：新页必须还在，不能被上一步的 history 回退顺手关掉
await click('[data-act="new-record"]');
await sleep(200);
await click('[data-act="close-modal"]');
await sleep(120);
await click('[data-act="new-record"]');
await sleep(450);
const reopened = await evalJs(`(() => {
  const m = document.getElementById('modal');
  const b = document.getElementById('modalBody');
  return { open: !m.classList.contains('hidden'), full: m.classList.contains('full'), b: b.innerText.slice(0, 40) };
})()`);
check('关掉编辑页后马上再开，新页不会被回退误关', reopened.open && reopened.full && reopened.b.includes('新建记录'), JSON.stringify(reopened));
await click('[data-act="close-modal"]');
await sleep(300);

// 相当于系统把 WebView 回收：页面刷新后草稿也还在
await click('[data-act="new-record"]');
await sleep(250);
await evalJs(`(() => {
  const t = document.getElementById('recordText');
  t.value = '刷新前的半句话';
  t.dispatchEvent(new Event('input', { bubbles: true }));
  return true;
})()`);
await sleep(1100);
await evalJs('location.reload()');
await sleep(1800);
await evalJs(`(() => { document.querySelector('[data-tab="records"]').click(); return 1; })()`);
await sleep(400);
await click('[data-act="new-record"]');
await sleep(400);
const afterReload = await evalJs(`(() => ({
  text: (document.getElementById('recordText') || {}).value || '',
  note: !!document.getElementById('draftNote'),
}))()`);
check('页面被系统回收后草稿还在', afterReload.text === '刷新前的半句话' && afterReload.note, JSON.stringify(afterReload));
await click('[data-act="drop-draft"]');
await sleep(300);
await click('[data-act="close-modal"]');
await sleep(250);

// 退出确认里点“保存修改”，等于直接按了表单里的保存
await evalJs('window.confirm = () => true;');
await click('[data-act="new-record"]');
await sleep(250);
await evalJs(`(() => {
  const t = document.getElementById('recordText');
  t.value = '确认框里保存的内容';
  t.dispatchEvent(new Event('input', { bubbles: true }));
  return true;
})()`);
await sleep(1100);
await click('[data-act="close-modal"]');
await sleep(300);
await click('[data-act="draft-save"]');
await sleep(700);
const savedByConfirm = await evalJs(`(() => {
  const d = JSON.parse(localStorage.getItem('qb.local.v1') || '{}');
  const all = JSON.parse(localStorage.getItem('qb.drafts.v1') || '{}');
  return {
    recs: (d.records || []).filter((r) => r.content === '确认框里保存的内容').length,
    draft: !!all['record-new'],
  };
})()`);
check('确认框里能直接保存修改', savedByConfirm.recs === 1 && !savedByConfirm.draft, JSON.stringify(savedByConfirm));
await evalJs(`(() => {
  const btn = document.querySelector('[data-act="delete-record"]');
  if (btn) btn.click();
  return 1;
})()`);
await sleep(450);

// 资料表单：草稿要连同“写文本”这个切换状态一起恢复
await click('#tabs button[data-tab="files"]');
await sleep(300);
await click('[data-act="new-paper"]');
await sleep(300);
await click('[data-act="paper-kind"][data-kind="text"]');
await sleep(200);
await evalJs(`(() => {
  const n = document.getElementById('paperName');
  n.value = '草稿资料';
  n.dispatchEvent(new Event('input', { bubbles: true }));
  const t = document.getElementById('paperText');
  t.value = '草稿正文内容';
  t.dispatchEvent(new Event('input', { bubbles: true }));
  return true;
})()`);
await sleep(1100);
await evalJs('location.reload()');
await sleep(1800);
await click('[data-act="new-paper"]');
await sleep(400);
const paperDraft = await evalJs(`(() => {
  const tb = document.getElementById('paperTextBox');
  return {
    name: (document.getElementById('paperName') || {}).value || '',
    text: (document.getElementById('paperText') || {}).value || '',
    textVisible: !!(tb && !tb.classList.contains('hidden')),
  };
})()`);
check('资料草稿连同“写文本”状态一起恢复', paperDraft.name === '草稿资料' && paperDraft.text === '草稿正文内容' && paperDraft.textVisible, JSON.stringify(paperDraft));
await click('[data-act="drop-draft"]');
await sleep(300);
await click('[data-act="close-modal"]');
await sleep(250);
await click('#tabs button[data-tab="records"]');
await sleep(350);

const iconCount = await evalJs(`document.querySelectorAll('svg.ico').length`);
check('功能按钮使用统一图标', iconCount >= 6, String(iconCount));
const recCardUI = await evalJs(`(() => {
  const c = document.querySelector('.record-card');
  const m = document.querySelector('.record-card .card-more');
  const f = document.querySelector('.fab');
  return { act: c ? c.getAttribute('data-act') : '', more: !!m, fab: !!f, fabAct: f ? f.getAttribute('data-act') : '' };
})()`);
check('记录卡片整卡进阅读页，右侧三点、右下角圆形新建',
  recCardUI.act === 'view-record' && recCardUI.more && recCardUI.fab && recCardUI.fabAct === 'new-record',
  JSON.stringify(recCardUI));
const recMenuUI = await evalJs(`(() => {
  const btn = document.querySelector('.record-card .card-more');
  if (btn) btn.click();
  const m = document.querySelector('.record-card .card-menu');
  const del = m && m.querySelector('button.danger');
  return { open: !!m && !m.classList.contains('hidden'), danger: del ? getComputedStyle(del).color : '' };
})()`);
check('记录三点菜单展开且删除是红色',
  recMenuUI.open && /^rgb\(2\d\d, \d{1,2}, \d{1,2}\)$/.test(recMenuUI.danger) && Number(recMenuUI.danger.split(',')[1]) < 120,
  JSON.stringify(recMenuUI));
await evalJs(`(() => { document.querySelectorAll('.card-menu').forEach((m) => m.classList.add('hidden')); return true; })()`);
await sleep(150);

const recCount = await evalJs(`(() => { const d = JSON.parse(localStorage.getItem('qb.local.v1') || '{}'); return (d.records || []).length; })()`);
check('记录写入本地缓存', recCount === 1, String(recCount));

await evalJs(`(() => {
  const s = document.getElementById('recordSearch');
  s.value = '错题复习';
  s.dispatchEvent(new Event('input', { bubbles: true }));
  return true;
})()`);
await sleep(300);
text = await body();
check('记录页支持搜索', text.includes('本机记录：错题复习') && text.includes('错题'), text.slice(0, 500));

await evalJs(`(() => {
  const s = document.getElementById('recordSearch');
  s.value = '';
  s.dispatchEvent(new Event('input', { bubbles: true }));
  return true;
})()`);
await sleep(250);
await click('[data-act="new-record"]');
await sleep(200);
await click('[data-act="pick-cat"][data-target="record"]');
await sleep(250);
await evalJs(`(() => { document.getElementById('pickerNewCat').value = '只分类记录'; return true; })()`);
await click('[data-act="picker-create-cat"]');
await sleep(250);
await evalJs(`(() => {
  document.getElementById('recordText').value = '只写分类也能保存。';
  return true;
})()`);
await click('[data-act="save-record"]');
await sleep(400);
text = await body();
check('记录可以只填分类', text.includes('只分类记录') && text.includes('仅分类'), text.slice(0, 600));

// 编辑已有记录：先点卡片进阅读页，再点右下角铅笔进整屏编辑页
await click('.record-card');
await sleep(600);
const recViewUI = await evalJs(`(() => {
  const b = document.getElementById('modalBody');
  const r = b.querySelector('.reader-scroll');
  return { hasScroll: !!r, title: (b.querySelector('.reader-title') || {}).textContent || '', modeBtn: !!(b.querySelector('.editor-mode')), fab: !!(b.querySelector('.fab[data-act="view-edit-record"]')), ta: !!document.getElementById('recordText') };
})()`);
check('点记录卡片先进只读阅读页', recViewUI.hasScroll && recViewUI.fab && !recViewUI.ta, JSON.stringify(recViewUI));
await shot('local-record-view.png');
await click('.fab[data-act="view-edit-record"]');
await sleep(500);
const editRecUI = await evalJs(`(() => {
  const m = document.getElementById('modal');
  const b = document.getElementById('modalBody');
  const r = b.getBoundingClientRect();
  const meta = document.querySelector('.editor-meta');
  return {
    full: m.classList.contains('full'),
    w: Math.round(r.width), h: Math.round(r.height),
    vw: window.innerWidth, vh: window.innerHeight,
    meta: meta ? meta.textContent.trim() : '',
    count: (document.getElementById('recordCount') || {}).textContent || '',
    save: (document.querySelector('.editor-save') || {}).textContent || '',
  };
})()`);
check('编辑已有记录也是整屏页',
  editRecUI.full && editRecUI.w >= editRecUI.vw - 2 && editRecUI.h >= editRecUI.vh - 2 && editRecUI.save.trim() === '保存',
  JSON.stringify(editRecUI));
check('编辑页标题上方有一行时间元信息、字数按原文算',
  editRecUI.meta.length > 6 && editRecUI.count.includes('共'), JSON.stringify(editRecUI));
await shot('local-editor-edit.png');

// 纯文本编辑页的 Markdown 快捷格式条：固定在屏幕底部，键盘弹起时正好在键盘上沿
const mdUI = await evalJs(`(() => {
  const bar = document.querySelector('.md-bar');
  if (!bar) return { ok: false };
  const cs = getComputedStyle(bar);
  const r = bar.getBoundingClientRect();
  return {
    ok: true,
    pos: cs.position,
    bottom: cs.bottom,
    nearBottom: Math.abs(r.bottom - window.innerHeight) <= 2,
    btns: [...bar.querySelectorAll('.md-btn')].map((b) => b.getAttribute('data-md')).join(','),
  };
})()`);
check('记录编辑页有 Markdown 格式条，钉在屏幕底部',
  mdUI.ok && mdUI.pos === 'fixed' && mdUI.bottom === '0px' && mdUI.nearBottom, JSON.stringify(mdUI));
check('格式条只有常用的几种：时间 / H1 / 粗体 / 斜体 / 列表',
  mdUI.btns === 'time,h1,bold,italic,bullet', mdUI.btns);

await evalJs(`(() => {
  const ta = document.getElementById('recordText');
  ta.value = '粗体测试';
  ta.setSelectionRange(0, 4);
  ta.focus();
  return true;
})()`);
await click('[data-act="md"][data-md="bold"]');
await sleep(250);
let taVal = await evalJs(`document.getElementById('recordText').value`);
check('粗体按钮把选中文字包成 **…**', taVal.startsWith('**粗体测试**'), taVal);
await click('[data-act="md"][data-md="time"]');
await sleep(250);
taVal = await evalJs(`document.getElementById('recordText').value`);
check('时间按钮插入当时的时间', /\d{4}-\d{2}-\d{2} \d{2}:\d{2}/.test(taVal), taVal.slice(0, 80));

// 键盘弹起效果：窗口高度变小，编辑页高度不跟着缩，格式条落到新的视口底部（键盘上沿）
const beforeKb = await evalJs(`(() => ({ h: Math.round(document.getElementById('modalBody').getBoundingClientRect().height), vh: window.innerHeight }))()`);
await send('Emulation.setDeviceMetricsOverride', { width: 390, height: 480, deviceScaleFactor: 1, mobile: true });
await sleep(400);
const afterKb = await evalJs(`(() => {
  const body = document.getElementById('modalBody');
  const bar = document.querySelector('.md-bar');
  return {
    h: Math.round(body.getBoundingClientRect().height),
    vh: window.innerHeight,
    barBottom: Math.round(bar.getBoundingClientRect().bottom),
    barTop: Math.round(bar.getBoundingClientRect().top),
    taBottom: Math.round((document.getElementById('recordText') || {}).getBoundingClientRect().bottom),
  };
})()`);
check('键盘弹起时编辑页跟着缩到键盘上沿，正文不被格式条和键盘切开',
  afterKb.vh < beforeKb.vh && afterKb.h <= afterKb.vh + 2 && Math.abs(afterKb.barBottom - afterKb.vh) <= 2
    && afterKb.taBottom <= afterKb.barTop + 2 && afterKb.taBottom > afterKb.barTop - 120,
  JSON.stringify({ before: beforeKb, after: afterKb }));
await send('Emulation.setDeviceMetricsOverride', { width: 390, height: 844, deviceScaleFactor: 1, mobile: true });
await sleep(350);
await click('[data-act="close-modal"]');
await sleep(250);
await click('[data-act="draft-discard"]');
await sleep(300);

// 我的：默认浅色，可切深色，再切回浅色
await click('#tabs button[data-tab="me"]');
await sleep(300);
text = await body();
check('我的页存在外观与更新', text.includes('我的') && text.includes('外观') && text.includes('检查更新') && text.includes('自动检查更新'), text.slice(0, 600));
check('我的页有分类管理入口', text.includes('分类管理') && text.includes('管理'), text.slice(0, 600));
check('我的页有头像账号入口', text.includes('本机账号') && /未命名账户/.test(text), text.slice(0, 300));
const group0 = await evalJs(`(() => { const g = document.querySelectorAll('#view .settings-group')[0]; return g ? g.innerText : ''; })()`);
check('我的页保留局域网同步且没有单独的局域网名称设置', group0.includes('局域网同步') && !text.includes('局域网名称'), group0.slice(0, 200));
await click('[data-act="open-account-settings"]');
await sleep(300);
text = await body();
check('账号设置页有用户名和登录入口', text.includes('账号设置') && text.includes('用户名') && text.includes('登录或注册'), text.slice(0, 300));
await click('[data-act="account-settings-back"]');
await sleep(300);
// 模拟安卓壳：服务器连接和保存放到「服务器状态」，登录页只留账号密码
await evalJs(`(() => {
  window.__apiCalls = [];
  window.__savedServer = '';
  window.Native = {
    api: function (p) { window.__apiCalls.push(p); return '{"__error":"HTTP 404 no api in local test"}'; },
    apiAsync: function (p, m, b, t, id) {
      window.__apiCalls.push(p);
      setTimeout(function () { window.__qbApiDone(id, '{"__error":"HTTP 404 no api in local test"}'); }, 600);
    },
    server: function () { return window.__savedServer || 'http://127.0.0.1:8730'; },
    setServer: function (v) { window.__savedServer = v; },
  };
  return true;
})()`);
await click('[data-act="open-server-status"]');
check('服务器状态弹窗有服务器列表和添加输入框',
  await waitFor(`!document.getElementById('modal').classList.contains('hidden') && /已保存的服务器/.test(document.getElementById('modal').innerText) && !!document.getElementById('serverNewUrl')`),
  await modalText());
await evalJs(`(() => { document.getElementById('serverNewUrl').value = '192.168.1.10:8730'; return true; })()`);
await click('#modal [data-act="server-add-connect"]');
await sleep(800);
const server1 = await evalJs(`(() => ({
  saved: window.__savedServer,
  stored: JSON.parse(localStorage.getItem('qb.servers.v1') || '[]'),
  modal: document.getElementById('modal').innerText
}))()`);
check('保存并连接第一台服务器并记入列表',
  server1.saved === 'https://192.168.1.10:8730' && server1.stored.some((x) => x.url === 'https://192.168.1.10:8730') &&
  server1.modal.includes('https://192.168.1.10:8730') && server1.modal.includes('当前'),
  JSON.stringify({ saved: server1.saved, urls: server1.stored.map((x) => x.url) }));
await evalJs(`(() => { document.getElementById('serverNewUrl').value = '10.0.0.8:8730'; return true; })()`);
await click('#modal [data-act="server-add-connect"]');
await sleep(800);
const server2 = await evalJs(`(() => ({
  saved: window.__savedServer,
  stored: JSON.parse(localStorage.getItem('qb.servers.v1') || '[]'),
  rows: document.querySelectorAll('#modal .server-row').length,
  switchable: !!document.querySelector('#modal [data-act="server-switch"][data-url="https://192.168.1.10:8730"]')
}))()`);
check('可以保存多个服务器并切换当前服务器',
  server2.saved === 'https://10.0.0.8:8730' && server2.stored.length === 2 && server2.rows === 2 && server2.switchable,
  JSON.stringify({ saved: server2.saved, count: server2.stored.length, rows: server2.rows }));
await evalJs(`(() => { const b = document.querySelector('#modal [data-act="server-switch"][data-url="https://192.168.1.10:8730"]'); if (b) b.click(); return true; })()`);
await sleep(800);
const server3 = await evalJs(`(() => ({
  saved: window.__savedServer,
  currentRow: (document.querySelector('#modal .server-row.current .server-main span') || {}).innerText || ''
}))()`);
check('点已保存服务器可重新连接并标为当前',
  server3.saved === 'https://192.168.1.10:8730' && server3.currentRow === 'https://192.168.1.10:8730',
  JSON.stringify({ saved: server3.saved, currentRow: server3.currentRow }));
await evalJs(`(() => { const b = document.querySelector('#modal [data-act="server-remove"][data-url="https://10.0.0.8:8730"]'); if (b) b.click(); return true; })()`);
await sleep(700);
const server4 = await evalJs(`(() => ({
  stored: JSON.parse(localStorage.getItem('qb.servers.v1') || '[]'),
  rows: document.querySelectorAll('#modal .server-row').length
}))()`);
check('非当前服务器可以从列表移除', server4.stored.length === 1 && server4.stored[0].url === 'https://192.168.1.10:8730' && server4.rows === 1, JSON.stringify(server4));
await click('#modal [data-act="close-modal"]');
check('关闭服务器状态弹窗', await waitFor(`document.getElementById('modal').classList.contains('hidden')`));

const beforeAuthCalls = await evalJs(`window.__apiCalls.length`);
await click('[data-act="open-account-settings"]');
await sleep(250);
await click('[data-act="open-auth"]');
const authPage = await evalJs(`(() => ({
  server: !!document.getElementById('authServer'),
  line: (document.querySelector('.auth-server-line') || {}).innerText || '',
  calls: window.__apiCalls.length - ${beforeAuthCalls},
  topBack: !!document.querySelector('[data-act="auth-back"]'),
  noBrand: !document.querySelector('.auth-brand'),
  text: document.body.innerText
}))()`);
check('登录页只填账号密码，不再显示服务器地址输入并展示当前服务器',
  !authPage.server && authPage.line.includes('192.168.1.10') && authPage.calls === 0 && authPage.text.includes('密码'),
  JSON.stringify({ server: authPage.server, line: authPage.line, calls: authPage.calls }));
check('登录页只留返回、当前服务器和表单，不带品牌介绍',
  authPage.topBack && authPage.noBrand && !authPage.text.includes('服务器只记最新指纹') &&
  !authPage.text.includes('先不登录'),
  authPage.text.slice(0, 160));
await evalJs(`(() => {
  document.getElementById('authName').value = '小林';
  document.getElementById('authPassword').value = 'abc12345';
  return true;
})()`);
await click('[data-act="auth-submit"]');
const connectingText = await evalJs(`(() => (document.querySelector('[data-act="auth-submit"]') || {}).textContent || '')()`);
check('点了登录才显示正在连接', connectingText.includes('正在连接'), connectingText);
await sleep(1200);
const authFailed = await evalJs(`(() => ({
  saved: window.__savedServer,
  calls: window.__apiCalls.slice(${beforeAuthCalls}),
  toast: (document.getElementById('toast') || {}).innerText || '',
  still: !!document.querySelector('.auth-wrap')
}))()`);
check('登录只提交账号密码，不修改当前服务器', authFailed.saved === 'https://192.168.1.10:8730', authFailed.saved);
check('连不上时提示并停在账号页', authFailed.calls.length === 1 && authFailed.toast.length > 0 && authFailed.still,
  JSON.stringify({ toast: authFailed.toast, calls: authFailed.calls }));
// 账号页切后台再回来（安卓壳会调 __qbResume），不能把账号页盖成“我的”却留下隐藏的底部标签
await evalJs(`window.__qbResume && window.__qbResume()`);
await sleep(300);
const afterResume = await evalJs(`(() => ({
  stillAuth: !!document.querySelector('.auth-wrap') && !!document.getElementById('authName'),
  viewMy: document.querySelector('#view .top h1') ? document.querySelector('#view .top h1').textContent === '我的' : false,
  tabsHidden: document.getElementById('tabs').classList.contains('hidden')
}))()`);
check('账号页回到前台不会被“我的”页盖掉', afterResume.stillAuth && !afterResume.viewMy && afterResume.tabsHidden, JSON.stringify(afterResume));
const backHandled = await evalJs(`window.__qbBack()`);
await sleep(500);
const backState = await evalJs(`(() => ({
  auth: !!document.querySelector('.auth-wrap') || document.body.classList.contains('auth-mode'),
  tabsHidden: document.getElementById('tabs').classList.contains('hidden'),
  inSettings: document.body.innerText.includes('账号设置') && !!document.querySelector('[data-act="account-settings-back"]')
}))()`);
check('账号页按系统返回键回到来源页并恢复底部标签', backHandled === true && !backState.auth && !backState.tabsHidden && backState.inSettings, JSON.stringify(backState) + ' handled=' + backHandled);
const backAgain = await evalJs(`window.__qbBack()`);
await sleep(400);
const backState2 = await evalJs(`(() => ({
  auth: !!document.querySelector('.auth-wrap') || document.body.classList.contains('auth-mode'),
  title: document.querySelector('#view .top h1') ? document.querySelector('#view .top h1').textContent : ''
}))()`);
check('账号设置页再按系统返回键回到原页面', backAgain === true && !backState2.auth && backState2.title === '我的', JSON.stringify(backState2));
await click('[data-act="open-account-settings"]');
await sleep(250);
await click('[data-act="open-auth"]');
await sleep(250);
await click('[data-act="auth-back"]');
await sleep(300);
const afterAuthBack = await evalJs(`(() => ({
  auth: !!document.querySelector('.auth-wrap'),
  settings: document.body.innerText.includes('账号设置') && !!document.querySelector('[data-act="account-settings-back"]')
}))()`);
check('登录页左上角返回账号设置', !afterAuthBack.auth && afterAuthBack.settings, JSON.stringify(afterAuthBack));
await click('[data-act="account-settings-back"]');
await sleep(250);
await evalJs(`(() => { try { delete window.Native; } catch (e) {} return !window.Native; })()`);

// 账户改名：从账号设置进独立小窗，保存后写进 qb.account.v1，页面上换成新名字
await click('[data-act="open-account-settings"]');
await sleep(250);
await click('[data-act="account-rename"]');
await sleep(300);
const accPicker = await evalJs(`(() => {
  const w = document.getElementById('picker');
  return JSON.stringify({ open: !!w && !w.classList.contains('hidden'), text: (document.getElementById('pickerBox') || {}).innerText || '' });
})()`);
check('用户名改名是独立小窗', JSON.parse(accPicker).open && /用户名/.test(JSON.parse(accPicker).text), accPicker.slice(0, 120));
await evalJs(`(() => { document.getElementById('accountNameInput').value = '期末复习账户'; return true; })()`);
await click('[data-act="account-rename-save"]');
await sleep(400);
const accStored = await evalJs(`(() => {
  const a = JSON.parse(localStorage.getItem('qb.account.v1') || '{}');
  return JSON.stringify({ name: a.name, hasId: /^ac-/.test(a.id || '') });
})()`);
const accShow = await body();
const accShowParsed = JSON.parse(accStored);
check('用户名存下来了（带账户 id）', accShowParsed.name === '期末复习账户' && accShowParsed.hasId, accStored);
check('账号设置页显示新用户名', accShow.includes('期末复习账户') && accShow.includes('账号设置'), accShow.slice(0, 200));
await click('[data-act="account-rename"]');
await sleep(250);
await evalJs(`(() => { document.getElementById('accountNameInput').value = '   '; return true; })()`);
await click('[data-act="account-rename-save"]');
await sleep(300);
const accCleared = await evalJs(`(() => JSON.parse(localStorage.getItem('qb.account.v1') || '{}').name)()`);
check('用户名留空会退回本机名称', accCleared === '' && (await body()).includes('这台电脑'), String(accCleared));
await click('[data-act="account-settings-back"]');
await sleep(250);
const lightNow = await evalJs(`(() => ({ dark: document.body.classList.contains('theme-dark'), bg: getComputedStyle(document.body).backgroundColor }))()`);
check('默认是浅色主题', !lightNow.dark && lightNow.bg === 'rgb(243, 246, 250)', JSON.stringify(lightNow));
await shot('local-my-light.png');
await click('[data-act="set-theme"][data-theme="dark"]');
await sleep(300);
const darkNow = await evalJs(`(() => ({ dark: document.body.classList.contains('theme-dark'), bg: getComputedStyle(document.body).backgroundColor }))()`);
check('可以切换到深色主题', darkNow.dark, JSON.stringify(darkNow));
await shot('local-my-dark.png');
await click('[data-act="set-theme"][data-theme="light"]');
await sleep(250);
const lightAgain = await evalJs(`(() => !document.body.classList.contains('theme-dark'))()`);
check('可以切回浅色主题', lightAgain === true);

const updateStatus = await evalJs(`(() => { const b = document.querySelector('[data-act="check-update"]'); if (b) b.click(); return true; })()`);
await sleep(250);
const statusText = await evalJs(`(document.getElementById('updateStatus') || {}).textContent || ''`);
check('检查更新有明确反馈', /网页预览|检查/.test(statusText), statusText);

await click('[data-act="open-about"]');
await sleep(300);
text = await modalText();
check('关于只保留更新与 GitHub', text.includes('检查更新') && text.includes('GitHub 下载') && !text.includes('服务器') && !text.includes('账号'));
await click('[data-act="close-modal"]');
await sleep(200);

// 设置行整行可点：点左侧文字（不点右边按钮）也应该进分类管理
const rowHit = await evalJs(`(() => {
  const row = [...document.querySelectorAll('.setting-row')].find((r) => r.innerText.includes('分类管理'));
  if (!row) return 'no-row';
  const t = row.querySelector('.setting-title');
  if (!t) return 'no-title';
  t.click();
  return 'ok';
})()`);
await sleep(300);
text = await modalText();
check('点设置行左边文字也能进分类管理', rowHit === 'ok' && text.includes('分类管理'), rowHit + ' | ' + text.slice(0, 80));

// 安卓返回键：有弹层先关弹层（不能直接退应用），没有弹层才交回系统
const backOpen = await evalJs(`window.__qbBack ? window.__qbBack() : 'none'`);
await sleep(250);
const modalGone = await evalJs(`(() => document.getElementById('modal').classList.contains('hidden'))()`);
check('返回键先关掉弹层、不退出应用', backOpen === true && modalGone === true, JSON.stringify({ backOpen, modalGone }));
const backIdle = await evalJs(`window.__qbBack ? window.__qbBack() : 'none'`);
check('没有弹层时返回键交回系统', backIdle === false, String(backIdle));

await click('#tabs button[data-tab="files"]');
await sleep(250);
const png = path.join(outDir, 'local-tiny.png');
fs.writeFileSync(png, Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAusB9Y9Zl9sAAAAASUVORK5CYII=', 'base64'));
await click('[data-act="new-paper"]');
await sleep(200);
await evalJs(`(() => { document.getElementById('paperName').value = '本机图片卷'; return true; })()`);
const doc = await send('DOM.getDocument', { depth: -1 });
const input = await send('DOM.querySelector', { nodeId: doc.root.nodeId, selector: '#paperFile' });
await send('DOM.setFileInputFiles', { files: [png], nodeId: input.nodeId });
await click('[data-act="save-paper"]');
await sleep(1200);
text = await body();
check('图片试卷保存到本机', text.includes('本机图片卷'));

// 查看文件内容统一走卡片三点菜单里的“查看内容”
async function viewFileById(id) {
  await evalJs(`(() => {
    const row = document.querySelector('.paper-row[data-id="${id}"]');
    const more = row && row.querySelector('.card-more');
    if (more) more.click();
    return true;
  })()`);
  await sleep(300);
  await evalJs(`(() => {
    const b = document.querySelector('[data-act="view-file"][data-id="${id}"]');
    if (b) b.click();
    return true;
  })()`);
}

const ids = JSON.parse(await evalJs(`JSON.stringify(JSON.parse(localStorage.getItem('qb.local.v1') || '{}').filesCache.map((f) => f.id))`));
const imageId = ids[ids.length - 1];
await viewFileById(imageId);
await sleep(1100);
const imageOpen = await evalJs(`(() => { const v = document.getElementById('viewer'); const c = document.querySelector('#viewerPages .base-canvas'); return { open: !v.classList.contains('hidden'), w: c ? c.width : 0 }; })()`);
check('本机图片可在应用内打开', imageOpen.open && imageOpen.w > 0, JSON.stringify(imageOpen));
await click('[data-act="viewer-close"]');
await sleep(250);

await evalJs('window.confirm = () => true;');
await click(`.paper-row[data-id="${imageId}"] .card-more`);
await sleep(250);
await evalJs(`document.querySelector('[data-act="delete-file"][data-id="${imageId}"]').click(); true`);
await sleep(500);
const fileInTrash = await evalJs(`(() => { const d = JSON.parse(localStorage.getItem('qb.local.v1')||'{}'); const t = (d.trashCache||[]).find((x)=>x.id==='${imageId}')||{}; return JSON.stringify({ kind: t.kind||'', gone: (d.filesCache||[]).every((f)=>f.id!=='${imageId}') }); })()`);
const fileInTrashO = JSON.parse(fileInTrash);
check('本机文件移入垃圾站', fileInTrashO.kind === 'file' && fileInTrashO.gone, fileInTrash);

// 垃圾站入口在「我的」页，不在「资料」工具条
await click('#tabs button[data-tab="me"]');
await sleep(300);
text = await body();
check('垃圾站入口在「我的」页里', text.includes('垃圾站'));
await evalJs(`document.querySelector('.setting-row[data-act="open-trash"]').click(); true`);
await sleep(400);
text = await body();
check('垃圾站显示保留 30 天和剩余天数',
  text.includes('保留 30 天') && text.includes('本机图片卷') && text.includes('剩 30 天'), text.slice(0, 300));
await evalJs(`document.querySelector('[data-act="restore-file"][data-id="${imageId}"]').click(); true`);
await sleep(500);
const imgBack = await evalJs(`(() => {
  const d = JSON.parse(localStorage.getItem('qb.local.v1') || '{}');
  return JSON.stringify({ back: (d.filesCache || []).some((f) => f.id === '${imageId}'), inTrash: (d.trashCache || []).some((f) => f.id === '${imageId}') });
})()`);
const imgBackO = JSON.parse(imgBack);
check('垃圾站文件可还原', imgBackO.back && !imgBackO.inTrash, imgBack);

// 记录也会进垃圾站：用界面新建→删除→垃圾站里能看到→能还原；超过 30 天自动清掉
await click('#tabs button[data-tab="records"]');
await sleep(400);
await click('[data-act="new-record"]');
await sleep(400);
await evalJs(`(() => {
  document.getElementById('recordTitle').value = '待删记录';
  document.getElementById('recordText').value = '这条要被删掉，但还能捡回来。';
  return true;
})()`);
await click('[data-act="save-record"]');
await sleep(600);
const recId = await evalJs(`(() => {
  const d = JSON.parse(localStorage.getItem('qb.local.v1') || '{}');
  const r = (d.records || []).find((x) => (x.title || '') === '待删记录');
  return r ? r.id : '';
})()`);
check('界面新建的记录已保存', !!recId);
await evalJs(`(() => {
  const c = document.querySelector('.record-card[data-id="${recId}"]') || document.querySelector('.record-card');
  const m = c && c.querySelector('.card-more');
  if (m) m.click();
  return true;
})()`);
await sleep(300);
await evalJs(`(() => { const b = document.querySelector('[data-act="delete-record"]'); if (b) b.click(); return true; })()`);
await sleep(500);
const recDel = await evalJs(`(() => {
  const d = JSON.parse(localStorage.getItem('qb.local.v1') || '{}');
  const t = (d.trashCache || []).find((x) => x.id === '${recId}') || {};
  return JSON.stringify({ gone: (d.records || []).every((x) => x.id !== '${recId}'), kind: t.kind || '' });
})()`);
const recDelO = JSON.parse(recDel);
check('记录删除后进垃圾站而不是直接没了', recDelO.gone && recDelO.kind === 'record', recDel);

await click('#tabs button[data-tab="me"]');
await sleep(300);
await evalJs(`document.querySelector('.setting-row[data-act="open-trash"]').click(); true`);
await sleep(400);
text = await body();
check('垃圾站里能看到记录，并标出保留天数',
  text.includes('待删记录') && text.includes('记录') && text.includes('保留 30 天'), text.slice(0, 400));
await evalJs(`document.querySelector('[data-act="restore-file"][data-id="${recId}"]').click(); true`);
await sleep(500);
const restoredRec = await evalJs(`(() => {
  const d = JSON.parse(localStorage.getItem('qb.local.v1') || '{}');
  return JSON.stringify({ back: (d.records || []).some((x) => x.id === '${recId}'), inTrash: (d.trashCache || []).some((x) => x.id === '${recId}') });
})()`);
const restoredRecO = JSON.parse(restoredRec);
check('记录能从垃圾站还原', restoredRecO.back && !restoredRecO.inTrash, restoredRec);

// 超过 30 天：把页面时间往后推 40 天，进垃圾站时自动清掉
await click('#tabs button[data-tab="records"]');
await sleep(400);
await click('[data-act="new-record"]');
await sleep(400);
await evalJs(`(() => {
  document.getElementById('recordTitle').value = '会过期记录';
  document.getElementById('recordText').value = '放四十天再看。';
  return true;
})()`);
await click('[data-act="save-record"]');
await sleep(600);
const expId = await evalJs(`(() => {
  const d = JSON.parse(localStorage.getItem('qb.local.v1') || '{}');
  const r = (d.records || []).find((x) => (x.title || '') === '会过期记录');
  return r ? r.id : '';
})()`);
await evalJs(`(() => {
  const c = document.querySelector('.record-card[data-id="${expId}"]') || document.querySelector('.record-card');
  const m = c && c.querySelector('.card-more');
  if (m) m.click();
  return true;
})()`);
await sleep(300);
await evalJs(`(() => { const b = document.querySelector('[data-act="delete-record"]'); if (b) b.click(); return true; })()`);
await sleep(500);
await click('#tabs button[data-tab="me"]');
await sleep(300);
await evalJs(`(() => {
  window.__realNow = window.__realNow || Date.now;
  Date.now = () => window.__realNow() + 40 * 86400000;
  return true;
})()`);
await evalJs(`document.querySelector('.setting-row[data-act="open-trash"]').click(); true`);
await sleep(400);
const afterPrune = await evalJs(`(() => {
  const d = JSON.parse(localStorage.getItem('qb.local.v1') || '{}');
  return JSON.stringify({ ids: (d.trashCache || []).map((x) => x.id), text: document.body.innerText.slice(0, 120) });
})()`);
const afterPruneO = JSON.parse(afterPrune);
check('垃圾站只留 30 天，过期的自动清掉',
  afterPruneO.ids.length === 0 && afterPruneO.text.includes('垃圾站为空'), afterPrune);
await evalJs(`(() => { Date.now = window.__realNow; return true; })()`);
await evalJs(`(() => { const b = document.querySelector('[data-act="close-trash"]'); if (b) b.click(); return true; })()`);
await sleep(350);
await click('#tabs button[data-tab="files"]');
await sleep(350);

// 阅读页 ⋯ 菜单里的删除是红色（危险操作）
await click('#tabs button[data-tab="records"]');
await sleep(350);
await click('.record-card');
await sleep(600);
await click('[data-act="view-more-record"]');
await sleep(350);
const dangerColor = await evalJs(`(() => {
  const b = document.querySelector('.pick-row.danger');
  if (!b) return JSON.stringify({ ok: false });
  const c = getComputedStyle(b).color;
  const m = c.match(/\\d+/g) || [];
  return JSON.stringify({ ok: true, color: c, red: Number(m[0]), green: Number(m[1]), blue: Number(m[2]) });
})()`);
const dangerColorO = JSON.parse(dangerColor);
check('阅读页更多菜单里的删除是红色',
  dangerColorO.ok && dangerColorO.red > 150 && dangerColorO.green < 110 && dangerColorO.blue < 110, dangerColor);
await click('[data-act="close-picker"]');
await sleep(200);
await click('[data-act="close-modal"]');
await sleep(250);

async function addFilePaper(name, filePath) {
  await click('#tabs button[data-tab="files"]');
  await sleep(350);
  await click('[data-act="new-paper"]');
  await sleep(200);
  await evalJs(`(() => { document.getElementById('paperName').value = ${JSON.stringify(name)}; return true; })()`);
  const d = await send('DOM.getDocument', { depth: -1 });
  const inp = await send('DOM.querySelector', { nodeId: d.root.nodeId, selector: '#paperFile' });
  await send('DOM.setFileInputFiles', { files: [filePath], nodeId: inp.nodeId });
  await click('[data-act="save-paper"]');
  await sleep(1300);
}

await addFilePaper('本机PDF卷', 'D:\\Code\\Project\\vibe\\quizbook\\data\\library\\file_mx5mvkagp7zii\\original.pdf');
text = await body();
check('PDF 试卷保存到本机', text.includes('本机PDF卷'));
let latest = JSON.parse(await evalJs(`JSON.stringify(JSON.parse(localStorage.getItem('qb.local.v1') || '{}').filesCache.slice(-1)[0] || {})`));
await viewFileById(latest.id);
await sleep(2200);
const pdfOpen = await evalJs(`(() => { const v = document.getElementById('viewer'); return { open: !v.classList.contains('hidden'), pages: document.querySelectorAll('#viewerPages .pdf-page').length, text: (document.querySelector('#viewerPages .viewer-error') || {}).textContent || '' }; })()`);
check('本机 PDF 可在应用内打开', pdfOpen.open && pdfOpen.pages > 0, JSON.stringify(pdfOpen));
await click('[data-act="viewer-close"]');
await sleep(250);

await addFilePaper('本机Word卷', 'D:\\Code\\Project\\vibe\\quizbook\\data\\library\\file_mx5ljj2mkfqvr\\original.docx');
latest = JSON.parse(await evalJs(`JSON.stringify(JSON.parse(localStorage.getItem('qb.local.v1') || '{}').filesCache.slice(-1)[0] || {})`));
await viewFileById(latest.id);
await sleep(2600);
const docxText = String(await evalJs(`(() => (document.querySelector('#viewerPages .docx-body') || {}).innerText || '')`));
check('本机 Word 可在应用内打开', docxText.length > 0, docxText.slice(0, 40));
await click('[data-act="viewer-close"]');
await sleep(250);

// 列表卡片只留一小段：塞一条超长记录，确认卡片不会被整段正文撑长
await evalJs(`(() => {
  const db = JSON.parse(localStorage.getItem('qb.local.v1') || '{}');
  db.records = db.records || [];
  const now = new Date().toISOString();
  db.records.push({
    id: 'long-1',
    title: '很长很长的标题'.repeat(25),
    category: 'Study',
    content: '这是一段很长的正文内容，用来验证列表卡片不会把全文都铺出来。'.repeat(60),
    createdAt: now,
    updatedAt: now,
  });
  localStorage.setItem('qb.local.v1', JSON.stringify(db));
  return db.records.length;
})()`);
await evalJs('location.reload()');
await send('Runtime.enable');
await sleep(2600);
await click('[data-tab="records"]');
await sleep(700);
const longCard = await evalJs(`(() => {
  const bodyEl = document.querySelector('.record-body');
  const title = document.querySelector('.record-title');
  const card = document.querySelector('.record-card');
  if (!bodyEl || !card) return null;
  const cs = getComputedStyle(bodyEl);
  return {
    text: bodyEl.innerText,
    len: (bodyEl.innerText || '').length,
    bodyH: Math.round(bodyEl.getBoundingClientRect().height),
    lineH: Math.round(parseFloat(cs.lineHeight) || 0),
    clamp: cs.webkitLineClamp,
    cardH: Math.round(card.getBoundingClientRect().height),
    vh: window.innerHeight,
    titleOverflow: title ? title.scrollWidth > title.clientWidth + 1 : false,
    rawLen: JSON.parse(localStorage.getItem('qb.local.v1')).records.find((r) => r.id === 'long-1').content.length,
  };
})()`);
check('长记录在列表里只显示一小段（≤60 字 + 省略号）',
  !!longCard && longCard.rawLen > 1000 && longCard.len <= 64 && /…$/.test(longCard.text),
  longCard ? '原文 ' + longCard.rawLen + ' 字，卡片 ' + longCard.len + ' 字' : 'no card');
check('长记录卡片最多三行，不会撑成一屏',
  !!longCard && longCard.bodyH <= longCard.lineH * 3 + 2 && longCard.cardH < longCard.vh * 0.45,
  longCard ? 'body ' + longCard.bodyH + 'px / 行高 ' + longCard.lineH + ' / 卡 ' + longCard.cardH + 'px / 屏 ' + longCard.vh : 'no card');
check('超长标题在卡片里单行省略', !!longCard && longCard.titleOverflow, String(longCard && longCard.titleOverflow));
await shot('local-long-card.png');

// 重开应用后 DOCX 仍然能显示正文（0.4.5 上「导入后打开是空的」的回归）
const docxId = await evalJs(`(() => {
  const d = JSON.parse(localStorage.getItem('qb.local.v1') || '{}');
  const f = (d.filesCache || []).filter((x) => (x.ext || '') === '.docx').slice(-1)[0];
  return f ? f.id : '';
})()`);
await evalJs('location.reload()');
await sleep(1800);
await click('#tabs button[data-tab="files"]');
await sleep(400);
await viewFileById(docxId);
await sleep(2800);
const docxReload = await evalJs(`(() => {
  const b = document.querySelector('#viewerPages .docx-body');
  const v = document.getElementById('viewer');
  return JSON.stringify({
    open: !!v && !v.classList.contains('hidden'),
    len: b ? (b.innerText || '').length : 0,
    err: (document.querySelector('#viewerPages .viewer-error') || {}).textContent || '',
    missing: !!(JSON.parse(localStorage.getItem('qb.local.v1') || '{}').filesCache || []).find((x) => x.id === '${docxId}' && x._missing),
  });
})()`);
check('重开应用后 DOCX 仍能显示内容', JSON.parse(docxReload).len > 0, docxReload);
await click('[data-act="viewer-close"]');
await sleep(300);

// 资料菜单里能交给其他应用打开（网页版会提示装到手机上）
await click(`.paper-row[data-id="${docxId}"] .card-more`);
await sleep(250);
const hasExtBtn = await evalJs(`!!document.querySelector('[data-act="open-external"][data-id="${docxId}"]')`);
check('资料菜单里有「用其他应用打开」', hasExtBtn, String(hasExtBtn));
await evalJs(`document.querySelector('[data-act="open-external"][data-id="${docxId}"]').click(); true`);
await sleep(300);
const toastTxt = String(await evalJs(`(document.getElementById('toast') || {}).textContent || ''`));
check('网页版点开外部应用有明确提示', /网页版|装到/.test(toastTxt), toastTxt);
await click(`.paper-row[data-id="${docxId}"] .card-more`);
await sleep(200);

// 在电脑上用假的 Native 桥模拟安卓端：验证「交给外部应用」和「外部改完自动同步」两条链路
await evalJs(`(() => {
  window.__extFiles = {};
  window.__extCalls = [];
  window.__logs = ['11:00:00 [I] 启动 v0.4.6 · 安卓 · 资料 0 份 / 记录 0 条'];
  window.Native = {
    api: () => '{}',
    server: () => location.origin,
    version: () => '0.4.6',
    sharedInfo: () => '[]',
    saveDocBegin: (name) => {
      window.__extFiles[name] = { b64: '', mtime: Date.now(), trashed: false };
      window.__extCalls.push({ ev: 'save-begin', name: name });
      return JSON.stringify({ ok: true });
    },
    saveDocChunk: (name, b64) => {
      const f = window.__extFiles[name] || (window.__extFiles[name] = { b64: '', mtime: Date.now(), trashed: false });
      f.b64 += b64;
      f.mtime = Date.now();
      window.__extCalls.push({ ev: 'save-chunk', name: name, len: b64.length });
      return JSON.stringify({ ok: true, size: f.b64.length });
    },
    saveDocFinish: (name) => {
      const f = window.__extFiles[name];
      if (!f) return JSON.stringify({ ok: false, error: '文件不在' });
      f.mtime = Date.now();
      window.__extCalls.push({ ev: 'save-finish', name: name, len: f.b64.length });
      return JSON.stringify({ ok: true, file: name, size: f.b64.length, mtime: f.mtime });
    },
    openLocalDocEnd: (name, mime) => {
      const f = window.__extFiles[name];
      if (!f) return JSON.stringify({ ok: false, error: '文件不在' });
      f.mtime = Date.now();
      window.__extCalls.push({ ev: 'end', name: name, mime: mime, len: f.b64.length });
      return JSON.stringify({ ok: true, file: name, mtime: f.mtime, size: f.b64.length });
    },
    docStat: (name) => {
      const f = window.__extFiles[name];
      if (!f || f.trashed) return JSON.stringify({ ok: false, size: 0, mtime: 0 });
      return JSON.stringify({ ok: true, size: f.b64.length, mtime: f.mtime });
    },
    readDocChunk: (name, off, len) => {
      const f = window.__extFiles[name];
      if (!f) return JSON.stringify({ ok: false });
      const s = f.b64.slice(off, off + len);
      return JSON.stringify({ ok: true, data: s, read: s.length, total: f.b64.length });
    },
    trashDoc: (name) => {
      const f = window.__extFiles[name];
      if (!f) return JSON.stringify({ ok: false });
      f.trashed = true;
      return JSON.stringify({ ok: true });
    },
    restoreDoc: (name) => {
      const f = window.__extFiles[name];
      if (!f) return JSON.stringify({ ok: false });
      f.trashed = false;
      return JSON.stringify({ ok: true });
    },
    purgeDoc: (name) => {
      delete window.__extFiles[name];
      return JSON.stringify({ ok: true });
    },
    listDocs: () => JSON.stringify({
      dir: '/mock/docs', trash: '/mock/docs/trash',
      files: Object.keys(window.__extFiles).map((n) => ({ name: n, size: window.__extFiles[n].b64.length, mtime: window.__extFiles[n].mtime })),
    }),
    docsDirPath: () => JSON.stringify({ path: '/mock/docs', trash: '/mock/docs/trash' }),
    logLine: (lv, msg) => {
      window.__logs.push('11:00:00 [' + lv + '] ' + msg);
      return JSON.stringify({ ok: true });
    },
    logRead: (n) => JSON.stringify({
      ok: true, path: '/mock/logs', days: 30,
      text: window.__logs.slice(-(n || 300)).join('\\n'), lines: window.__logs.length,
    }),
    logInfo: () => JSON.stringify({
      ok: true, path: '/mock/logs', files: window.__logs.length ? 1 : 0,
      size: window.__logs.join('\\n').length, days: 30,
    }),
    logClear: () => { window.__logs = []; return JSON.stringify({ ok: true }); },
  };
  return true;
})()`);
const docxVersionBefore = await evalJs(`(() => {
  const d = JSON.parse(localStorage.getItem('qb.local.v1') || '{}');
  const f = (d.filesCache || []).find((x) => x.id === '${docxId}') || {};
  return JSON.stringify({ v: f.version || 0, size: f.size || 0 });
})()`);
await click(`.paper-row[data-id="${docxId}"]`);
await sleep(1500);
const extCall = await evalJs(`JSON.stringify({ calls: window.__extCalls, key: Object.keys(window.__extFiles)[0] || '' })`);
const extCallO = JSON.parse(extCall);
const extEnd = extCallO.calls.find((c) => c.ev === 'end') || {};
check('点 Word 卡片会交给外部应用（模拟桥）',
  extCallO.calls.length > 0 && !!extEnd.name && extEnd.name.indexOf(docxId) >= 0, extCall);

const storedMeta = await evalJs(`(() => {
  const d = JSON.parse(localStorage.getItem('qb.local.v1') || '{}');
  const f = (d.filesCache || []).find((x) => x.id === '${docxId}') || {};
  return JSON.stringify({ name: f.fileName || '', size: f.size || 0, mtime: f.mtime || 0,
    saved: window.__extCalls.filter((c) => c.ev === 'save-finish').length });
})()`);
const storedO = JSON.parse(storedMeta);
check('资料落成真文件，库里只存 fileName/size/mtime',
  /\.docx$/.test(storedO.name) && storedO.size > 0 && storedO.mtime > 0 && storedO.saved > 0, storedMeta);

await evalJs(`(() => {
  const k = Object.keys(window.__extFiles)[0];
  const bytes = new TextEncoder().encode('外部应用改过的内容');
  let bin = '';
  bytes.forEach((b) => { bin += String.fromCharCode(b); });
  window.__extFiles[k] = { b64: btoa(bin), mtime: Date.now() + 5000 };
  return true;
})()`);
await evalJs('window.__qbResume && window.__qbResume()');
await sleep(1500);
const synced = await evalJs(`(() => {
  const d = JSON.parse(localStorage.getItem('qb.local.v1') || '{}');
  const f = (d.filesCache || []).find((x) => x.id === '${docxId}') || {};
  const before = JSON.parse('${docxVersionBefore}');
  return JSON.stringify({ v: f.version || 0, before: before.v, size: f.size || 0, key: f.nativeName || '', toast: (document.getElementById('toast') || {}).textContent || '' });
})()`);
const syncedO = JSON.parse(synced);
check('外部改完回到应用会自动同步',
  syncedO.v > syncedO.before && syncedO.size !== JSON.parse(docxVersionBefore).size && /已同步/.test(syncedO.toast), synced);
await click('#tabs button[data-tab="files"]');
await sleep(250);

await click('#tabs button[data-tab="me"]');
await sleep(300);
const meRows = await evalJs(`(() => {
  const a = document.querySelector('[data-act="open-docs-path"]');
  const b = document.querySelector('[data-act="scan-docs"]');
  const c = document.querySelector('[data-act="open-logs"]');
  return JSON.stringify({ has: !!a && !!b, logs: !!c, text: (a ? a.textContent : '') + '|' + (b ? b.textContent : '') + '|' + (c ? c.textContent : '') });
})()`);
check('我的页有存储位置和扫描入口', JSON.parse(meRows).has, meRows);
check('我的页有运行日志入口', JSON.parse(meRows).logs, meRows);
await evalJs(`(() => { const a = document.querySelector('[data-act="open-docs-path"]'); if (a) a.click(); return true; })()`);
await sleep(300);
const pathTxt = await evalJs(`String((document.getElementById('modalBody') || {}).textContent || '')`);
check('存储位置弹窗显示真实路径', /mock\/docs/.test(pathTxt), pathTxt);
await evalJs(`(() => { const b = document.querySelector('#modalBody [data-act="close-modal"]'); if (b) b.click(); return true; })()`);
await sleep(200);

await evalJs(`(() => { window.__logs.push('12:34:56 [I] __NEWEST_LOG_LINE__'); return true; })()`);
await evalJs(`(() => { const a = document.querySelector('[data-act="open-logs"]'); if (a) a.click(); return true; })()`);
await sleep(300);
const logTxt = await evalJs(`String((document.getElementById('modalBody') || {}).textContent || '')`);
check('运行日志弹窗显示路径和最近日志', /mock\/logs/.test(logTxt) && /启动 v0\.4\./.test(logTxt), logTxt.slice(0, 400));
check('运行日志最新一条显示在最上面', logTxt.indexOf('__NEWEST_LOG_LINE__') >= 0 && logTxt.indexOf('__NEWEST_LOG_LINE__') < logTxt.indexOf('启动 v0.4.6'), logTxt.slice(0, 400));
await evalJs(`(() => { const b = document.querySelector('#modalBody [data-act="close-modal"]'); if (b) b.click(); return true; })()`);
await sleep(200);
await click('#tabs button[data-tab="files"]');
await sleep(200);

const overflow = await evalJs('document.documentElement.scrollWidth - window.innerWidth');
check('390px 无横向溢出', overflow <= 1, String(overflow));
check('无 JS 运行时异常', exceptions.length === 0, exceptions.join(' | '));

console.log('API_REQUESTS ' + JSON.stringify(apiRequests));
console.log('RESULT ' + (checks.every(([, ok]) => ok) ? 'PASS' : 'FAIL') + ' ' + checks.filter(([, ok]) => ok).length + '/' + checks.length);
ws.close();
chrome.kill();
try { server.close(); } catch (e) {}
setTimeout(() => { try { fs.rmSync(userData, { recursive: true, force: true }); } catch (e) {} try { fs.rmSync(dataDir, { recursive: true, force: true }); } catch (e) {} }, 400);
setTimeout(() => process.exit(checks.every(([, ok]) => ok) ? 0 : 1), 600);
