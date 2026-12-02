// 顧問工具：歷史紀錄、示範標記、列印品牌（node tests/consult_history.test.js）
const { chromium } = require('playwright'); const path = require('path'); const fs = require('fs');
const ROOT = path.join(__dirname, '..');
const fake = (state) => `window.__S=${JSON.stringify(state)};window.supabase={createClient(){const S=window.__S;let seq=100;
const q=(t)=>{const T=S.tables[t]=S.tables[t]||[];let f=[],op='select',v=null,one=false;
 const o={select(){return o},eq(k,x){f.push(r=>r[k]===x);return o},not(k,a,x){f.push(r=>r[k]!=null);return o},neq(k,x){f.push(r=>r[k]!==x);return o},in(k,x){f.push(r=>x.includes(r[k]));return o},gte(){return o},lte(){return o},order(){return o},limit(){return o},
 insert(x){op='insert';v=x;return o},update(x){op='update';v=x;return o},upsert(x){op='insert';v=x;return o},delete(){op='del';return o},
 single(){one=true;return o},maybeSingle(){one=true;return o},
 then(res,rej){let out;if(S.missing&&S.missing.includes(t))out={data:null,error:{message:'relation does not exist'}};
  else if(op==='select'){const rows=T.filter(r=>f.every(g=>g(r)));out={data:one?(rows[0]||null):JSON.parse(JSON.stringify(rows)),error:null}}
  else if(op==='insert'){const r=Object.assign({id:++seq,created_at:new Date().toISOString(),updated_at:new Date().toISOString()},JSON.parse(JSON.stringify(v)));T.push(r);const c=JSON.parse(JSON.stringify(r));out={data:one?c:[c],error:null}}
  else if(op==='update'){const rows=T.filter(r=>f.every(g=>g(r)));rows.forEach(r=>Object.assign(r,JSON.parse(JSON.stringify(v))));out={data:JSON.parse(JSON.stringify(rows)),error:null}}
  else {S.tables[t]=T.filter(r=>!f.every(g=>g(r)));out={data:null,error:null}}
  return Promise.resolve(out).then(res,rej)}};return o};
return {from:q,rpc:async()=>({data:[],error:null}),auth:{getSession:async()=>({data:{session:S.user?{user:S.user}:null}}),onAuthStateChange(){},signOut:async()=>{},signInWithPassword:async(a)=>({error:a.password==='badpass'?{message:'Invalid login credentials'}:null}),resetPasswordForEmail:async()=>({error:null})}}}}`;
const iso = d => new Date(Date.now() - d * 864e5).toISOString(), ds = d => iso(d).slice(0, 10);
const A = { id: 'a1', email: 'boss@x.com' }, U = { id: 'u1', email: 'o@x.com' };
const data = () => ({
  bom_profiles: [{ user_id: 'a1', role: 'admin', status: 'active' }],
  checkup_leads: [
    { id: 1, brand: '老王滷味', contact_name: '王先生', status: '新名單', created_at: iso(5), total: 58, phone: '0912', biz_type: '小吃', stores: 2 },
    { id: 2, brand: '小李咖啡', contact_name: '李小姐', status: '新名單', created_at: iso(0), total: 71 },
    { id: 3, brand: '阿明牛肉麵', contact_name: '阿明', status: '已成交', created_at: iso(40), total: 64 },
    { id: 4, brand: '陳家火鍋', contact_name: '陳先生', status: '已聯絡', created_at: iso(9), status_at: iso(5), total: 49 }],
  coach_clients: [
    { id: 7, name: '阿明牛肉麵', stage: '輔導中', stores: 5, biz_type: '麵食', brand_id: 'b1', lead_id: 3, visit_every_days: 14, goals: [] },
    { id: 8, name: '好食便當', stage: '洽談中', stores: 1, biz_type: '便當', goals: [] }],
  coach_actions: [{ id: 1, client_id: 7, title: '冷藏庫溫度紀錄', status: '待辦', due_on: ds(3), priority: '高' }],
  coach_visits: [{ id: 1, client_id: 7, visit_on: ds(20) }],
  coach_kpis: [],
  org_plans: [{ id: 21, client_id: 7, stores: 5, target_stores: 15, updated_at: iso(1), data: {}, rev: 1 }],
  fr_plans: [], fr_stores: [], fr_visits: [], fr_dues: [],
  sop_manuals: [{ id: 31, title: '阿明 門市 SOP 手冊', status: '已交付', version: 2, brand_id: 'b1', coach_client_id: null, sections: [], biz_type: '通用', updated_at: iso(2) }],
  qsc_audits: [{ audit_id: 'x', brand_id: 'b1', score: 82, audit_date: ds(4), kind: 'supervisor', open_count: 2, overdue_count: 1 }],
  bom_brands: [{ id: 'b1', name: '阿明牛肉麵' }]
});
let fail = 0; const log = (ok, ...m) => { if (!ok) fail++; console.log(ok ? 'PASS' : 'FAIL', ...m) };
async function open(br, st, vw, url) {
  const pg = await br.newPage({ viewport: vw }); pg.errs = [];
  pg.on('pageerror', e => pg.errs.push(e.message)); pg.on('dialog', d => { pg.errs.push('dialog ' + d.message()); d.dismiss() });
  await pg.route('**/supabase.js', r => r.fulfill({ contentType: 'application/javascript', body: fake(st) }));
  await pg.route('https://t.test/**', r => { const u = new URL(r.request().url()); let p = path.join(ROOT, decodeURIComponent(u.pathname)); if (p.endsWith('/')) p += 'index.html';
    if (!fs.existsSync(p)) return r.fulfill({ status: 404, body: '' });
    r.fulfill({ contentType: p.endsWith('.js') ? 'application/javascript' : p.endsWith('.css') ? 'text/css' : 'text/html', body: fs.readFileSync(p) }) });
  await pg.goto('https://t.test/' + url); await pg.waitForTimeout(500); return pg;
}
const clean = async (pg, name) => { const t = await pg.innerText('body'); const sw = await pg.evaluate(() => document.documentElement.scrollWidth > innerWidth);
  const bad = ['undefined', 'NaN', '[object'].filter(w => t.includes(w)); log(!bad.length && !sw && !pg.errs.length, name, bad.join(), sw ? 'h-scroll' : '', pg.errs.join(';')); return t };
const toastText = pg => pg.$$eval('.kit-toast', e => e.map(x => x.textContent).join('|'));


// 這次：各工具「移到歷史紀錄／放回」、示範／測試標記、列印套業主品牌
const LOGO = 'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';
const D2 = () => { const d = data();
  d.coach_clients.push({ id: 9, name: '示範A｜初心咖哩', stage: '輔導中', stores: 1, goals: [] });
  d.coach_clients[0].brand = { display: '阿明牛肉麵本舖', color: '#aa2233', logo: LOGO, slogan: '一碗好湯' };
  d.org_plans.push({ id: 22, client_id: 9, client_name: '示範A｜初心咖哩', stores: 1, target_stores: 3, updated_at: iso(3), data: {}, rev: 1 });
  d.fr_plans = [{ id: 41, name: '阿明加盟方案', status: '規劃中', coach_client_id: 7, data: {} }, { id: 42, name: '測試方案', status: '規劃中', data: {} }];
  d.sop_manuals.push({ id: 32, title: '測試 SOP', status: '草稿', version: 1, biz_type: '通用', sections: [], updated_at: iso(1) });
  return d };
(async () => {
  const br = await chromium.launch();
  for (const vw of [{ width: 1440, height: 900 }, { width: 375, height: 800 }]) {
    const W = vw.width;
    const cases = [
      ['consult/org/', 'org_plans', 22, '.plans'], ['consult/franchise/', 'fr_plans', 42, '.clients'],
      ['consult/sop/', 'sop_manuals', 32, 'tbody'], ['consult/coach/', 'coach_clients', 9, '.clients'],
      ['consult/case/', 'coach_clients', 9, '.clist'], ['checkup/leads/', 'checkup_leads', 2, '#app']];
    for (const [url, table, id, box] of cases) {
      const st = { user: A, tables: D2() };
      if (url.startsWith('checkup')) st.tables.checkup_leads[1].brand = '測試咖啡';
      const pg = await open(br, st, vw, url); await pg.waitForTimeout(700);
      const sel = `[data-kit-hide="${table}:${id}"]`;
      const tagged = await pg.$$eval('.kit-tag', e => e.map(x => x.textContent).join());
      log(!!(await pg.$(sel)) && /示範|測試/.test(tagged), url + ' has ✕ and demo/test tag', tagged, W);
      await pg.click(sel); await pg.waitForTimeout(400);
      const row = await pg.evaluate(([t, i]) => window.__S.tables[t].find(r => r.id === i).board_hidden_at, [table, id]);
      const sum = await pg.$eval('.kit-hist summary', e => e.textContent).catch(() => '');
      log(!!row && sum.includes('（1）') && !(await pg.$(sel)) && (await toastText(pg)).includes('歷史紀錄'), url + ' hide → history', sum, W);
      await pg.click('.kit-hist summary'); await pg.click(`[data-kit-unhide="${table}:${id}"]`); await pg.waitForTimeout(400);
      const back = await pg.evaluate(([t, i]) => window.__S.tables[t].find(r => r.id === i).board_hidden_at, [table, id]);
      log(back === null && !!(await pg.$(sel)), url + ' unhide', W);
      await clean(pg, url + ' clean ' + W); await pg.close();
    }
    // 列印：業主品牌封面＋顧問署名
    let pg = await open(br, { user: A, tables: D2() }, vw, 'consult/org/#p=21'); await pg.waitForTimeout(800);
    await pg.evaluate(() => dispatchEvent(new Event('beforeprint')));
    await pg.emulateMedia({ media: 'print' });
    const cov = await pg.$eval('.kit-print-cover', e => ({ t: e.innerText, img: !!e.querySelector('img'), vis: getComputedStyle(e).display })).catch(() => null);
    const end = await pg.$eval('.kit-print-end', e => e.innerText).catch(() => '');
    const col = await pg.evaluate(() => getComputedStyle(document.documentElement).getPropertyValue('--kit-brand').trim());
    log(cov && cov.vis !== 'none' && cov.img && cov.t.includes('阿明牛肉麵本舖') && cov.t.includes('總部組織與權責診斷報告') && cov.t.includes('品牌加辣餐飲顧問工作室') && cov.t.includes('僅供 阿明牛肉麵本舖') && end.includes('阿明牛肉麵本舖') && col === '#aa2233', 'print cover branded', JSON.stringify(cov && cov.t.slice(0, 80)), col, W);
    if (W > 500) await pg.screenshot({ path: path.join(__dirname, 'consult-print-cover.png') });
    await pg.emulateMedia({ media: 'screen' }); await pg.evaluate(() => dispatchEvent(new Event('afterprint')));
    log(!(await pg.$('.kit-print-cover')) && !(await pg.$('.kit-print-end')), 'print cover removed after print', W);
    await pg.close();
    // 沒有品牌資料時提醒
    pg = await open(br, { user: A, tables: D2() }, vw, 'consult/org/#p=22'); await pg.waitForTimeout(800);
    await pg.evaluate(() => dispatchEvent(new Event('beforeprint')));
    log((await toastText(pg)).includes('還沒設定品牌標誌'), 'print without brand → hint', W);
    await pg.evaluate(() => dispatchEvent(new Event('afterprint'))); await pg.close();
    // 營運輔導：客戶設定可填品牌並存檔
    pg = await open(br, { user: A, tables: D2() }, vw, 'consult/coach/#c=8&t=edit'); await pg.waitForTimeout(700);
    const has = !!(await pg.$('#f_bname')) && !!(await pg.$('#f_bcolor')) && !!(await pg.$('#f_blogo'));
    if (has) {
      await pg.fill('#f_bname', '好食便當 本店'); await pg.fill('#f_bslogan', '每天都想吃');
      await pg.$eval('#f_bcolor', e => { e.value = '#336699'; e.dispatchEvent(new Event('input', { bubbles: true })) });
      await pg.setInputFiles('#f_blogo', { name: 'l.png', mimeType: 'image/png', buffer: Buffer.from(LOGO.split(',')[1], 'base64') }); await pg.waitForTimeout(300);
      await pg.click('[data-save-client="8"]'); await pg.waitForTimeout(400);
    }
    const saved = await pg.evaluate(() => window.__S.tables.coach_clients.find(c => c.id === 8).brand);
    log(has && saved && saved.display === '好食便當 本店' && saved.color === '#336699' && /^data:image\/png/.test(saved.logo || ''), 'coach brand saved', JSON.stringify(saved && { ...saved, logo: saved.logo && saved.logo.slice(0, 22) }), W);
    await clean(pg, 'coach set ' + W); await pg.close();
  }
  await br.close(); console.log(fail ? fail + ' failed' : 'all passed'); process.exit(fail ? 1 : 0);
})();
