import {pathToFileURL,fileURLToPath} from 'node:url';
import {resolve, join, extname, sep} from 'node:path';
import fs from 'node:fs/promises';
import http from 'node:http';
import {randomUUID} from 'node:crypto';
import {tmpdir} from 'node:os';
const args=process.argv.slice(2);
const stage=args[0]||'baseline';
if(!/^[a-zA-Z0-9-]+$/.test(stage)) throw Error('Use an alphanumeric run name');
const dst=await fs.mkdtemp(join(tmpdir(),'cpp-ui-'+stage+'-'));
console.log('Results',dst);
process.chdir(fileURLToPath(new URL('../mac-illustrated/',import.meta.url)));
const {createWorkbench}=await import(pathToFileURL(resolve("ui/scripts/workbench-fixture.mjs")));
const root=resolve("internal/desktopclient/web");
const server=http.createServer(async(req,res)=>{
 try{
  if(req.method!=='GET' || req.headers.host!=='127.0.0.1:'+server.address().port)throw Error('request');
  const key=decodeURIComponent(new URL(req.url,'http://127.0.0.1').pathname);
  const p=await fs.realpath(resolve(root,'.'+(key==='/'?'/index.html':key)));
  const base=await fs.realpath(root);
  if(!p.startsWith(base+sep))throw Error('path');
  const data=await fs.readFile(p);
  res.writeHead(200,{'Content-Type':({'.css':'text/css','.html':'text/html; charset=utf-8','.js':'application/javascript','.woff2':'font/woff2','.webp':'image/webp','.png':'image/png','.svg':'image/svg+xml','.json':'application/json'})[extname(p)]||'application/octet-stream'});res.end(data);
 }catch{res.writeHead(404);res.end('not found')}
});
await new Promise(r=>server.listen(0,'127.0.0.1',r));
process.env.CAGE_UI_URL='http://127.0.0.1:'+server.address().port+'/';
const width=Number(args[1])||1280,height=Number(args[2])||832;
const results=[],fixtures=[],dark=args.includes('dark'), screens=[];
const groups=['账户','密码保险箱','已归档会话','通用','外观','通知','远程连接','网络与代理','时区与语言','环境与恢复','关于'];
async function make(kind,init=false,run=false){
 const f=await createWorkbench({viewport:{width,height},waitForReady:false,
 ...(kind==='choose'?{clientContext:{mode:'none',desktop_gateway:true,window_only:true,connection_id:'',client_platform:'darwin',server_platform:'darwin',connection:{state:'disconnected'}}}:{}),
 initialization:{required:init,tracked:true,started:run},
 beforeNavigate:async(page,state)=>{
  await page.emulateMedia({colorScheme:dark?'dark':'light',reducedMotion:'reduce'});
  state.appearance.mode=dark?'dark':'light';
  if (kind==='new') state.account={exists:false,unlocked:false};
  if (kind==='lock') Object.assign(state.account,{unlocked:false,require_authentication:true});
  if (run) Object.assign(state.status,{vm_running:true, ready:true,guest_system:'debian-13',safety:{gate:{mode:'open',until:new Date(Date.now()+3600_000).toISOString()}}});
  if (run) state.account.guest_system='debian-13';
  if(kind==="lock") state.account.recovery_ready=true;
  state.status.local_vm_storage=true;
  const homedir='/Users/studio/Documents/画室';
  state.settings.workspace=homedir;state.status.projects=[homedir];state.status.environment_directory=homedir;
  for(const [url,data] of Object.entries({'vault':{entries:[],blocked:[]},'environment/guest-systems':{fresh:true,available:false},'environment/storage':{directory:homedir,default_directory:homedir},'client/about':{version:'0.2.8',commit:'c0ebd2357e47f0f366264ad2ec37a598f41912e7',modified:true}})){
   await page.route('**/api/'+url,r=>r.fulfill({json:data}));
  }
  page.setDefaultTimeout(5500);
 }});
 fixtures.push(f);
 return f;
}

import assert from "node:assert/strict";
const snapshots=[],fail=[];
async function run(scene,fn,{run=false,init=false}={}){
 const f=await make(scene,init,run);
 const p=f.page;
 const button=(name,el=p)=>el.getByRole("button",{name,exact:true}).first();
 const frame=async (label,number)=>{
   await p.waitForTimeout(220);
   await p.evaluate(()=>Promise.all([...document.images].filter(im=>im.complete||im.getBoundingClientRect().width).map(im=>im.decode().catch(()=>{}))));
   const proof=await p.evaluate(()=>{
   const $=s=>document.querySelector(s),rect=e=>e.getBoundingClientRect();
   const el=$('.cpp-inscription'),r=rect(el);
   const isVisible=elem=>rect(elem).width>0&&rect(elem).height>0&&getComputedStyle(elem).visibility!=='hidden'&&getComputedStyle(elem).display!=='none';
   const gallery=$('.cpp-mat');
   const inView=el=>rect(el).top>=-1&&rect(el).bottom<=innerHeight+1&&rect(el).left>=-1&&rect(el).right<=innerWidth+1;
   const head=[...document.querySelectorAll('.settings-content h3')].filter(isVisible).map(n=>n.innerText);
   return {
    chapter:Number(document.documentElement.dataset.bookPlate),title:document.title,phrase:el.innerText,
    font:getComputedStyle(el).fontSize,top:r.top,center:Math.abs(r.left+r.width/2-window.innerWidth/2),
    once:document.querySelectorAll('.cpp-inscription').length,
    badImages:[...document.images].filter(el=>isVisible(el)&&el.naturalWidth===0).length,
    scroll:document.documentElement.scrollWidth>innerWidth+1,
    count:document.querySelectorAll('.cpp-pigment').length,
    cards:[...document.querySelectorAll('.cpp-print')].filter(isVisible).map(el=>el.title),
    gallery:gallery?{n:Number(gallery.dataset.print),fits:inView(gallery),loaded:[...gallery.querySelectorAll('.cpp-filmstrip img')].filter(i=>i.naturalWidth>1).length}:null,
    buttons:[...document.querySelectorAll('button')].filter(isVisible).filter(el=>!el.closest('.settings-page')||el.closest('.settings-sidebar')).slice(-12).map(el=>el.getAttribute("aria-label")||el.innerText).filter(Boolean),
    headings:head,errors:[...document.querySelectorAll('[role=alert]')].filter(isVisible).map(e=>e.innerText.slice(0,45))};
   });
   snapshots.push({label,...proof,errorsJS:[...f.errors]});
   await p.mouse.move(3,2);
   await p.screenshot({path:join(dst,label+'.png'),animations:'disabled'});
   assert.equal(proof.title,"Claude C++");assert.equal(proof.phrase,"XX专为浪漫而生");assert(proof.center<1);assert.equal(proof.top,0);assert.equal(proof.once,1);assert.equal(proof.font,"9px");
   assert.equal(proof.badImages,0);assert(!proof.scroll);assert.deepEqual(f.errors,[]);
   if(number)assert.equal(proof.chapter,number);
   if(proof.gallery){assert(proof.gallery.fits);assert.equal(proof.gallery.loaded,8)}
   console.log("PASS",label,proof.chapter,proof.gallery?.n||"");
   return proof
 };
 try{await fn({p,f,button,frame})}catch(e){
    const err={scene,error:String(e).slice(0,750),where:e.stack?.split('\n').find(l=>l.includes('edition-qa.mjs'))};fail.push(err);console.log("ISSUE",scene,err.error);
    await p.screenshot({path:join(dst,scene+'-error.png')}).catch(()=>{});
  }finally{await f.browser.close()}
}
try{
await run('choose',async({p,button,frame})=>{
 await button('连接 SSH 主机').waitFor();
 await frame("01-start",1);
 const first=p.locator('.environment-picker .cpp-print');
 await first.focus();await first.press('Enter');await p.locator('.cpp-mat').waitFor();
 const proof=await frame('gallery-opening',1);assert.equal(proof.gallery.n,1);
 await p.keyboard.press('ArrowLeft');await p.locator('.cpp-mat[data-print="8"]').waitFor();
 await frame('gallery-wrap',1);
 for(const key of ['ArrowRight','End','Home','ArrowRight','ArrowRight']) await p.keyboard.press(key);
 await p.locator('.cpp-mat[data-print="3"]').waitFor();
 await button('下一幅').click();await p.locator('.cpp-mat[data-print="4"]').waitFor();
 await button('上一幅').click();await button('藤影').click();
 await p.locator('.cpp-mat[data-print="5"]').waitFor();
 await p.keyboard.press('Escape');await p.locator('.cpp-mat').waitFor({state:'hidden'});
 assert(await first.evaluate(e=>document.activeElement===e));
 await button('连接 SSH 主机').click();await p.locator('.ssh-sidebar').waitFor();
 await frame('ssh-list',4);
 if(await button("添加远程主机").isVisible())await button("添加远程主机").click();
 else if (await button("添加主机").isVisible())await button("添加主机").click();
 await frame('ssh-add',4);
});
await run('new',async({p,button,frame,f})=>{
 await p.locator('.account-entry').waitFor();
 await frame('02-account',2);
 const synthetic = 'Test!'+randomUUID();
 for(const [label,v] of [['用户名','画室'],['设置密码',synthetic],['确认密码',synthetic]])await p.getByLabel(label,{exact:true}).fill(v);
 const toggle=button('显示设置密码'); console.log('eye',await toggle.evaluate(el=>{const {x,y,width,height}=el.getBoundingClientRect();const a=document.elementFromPoint(x+width/2,y+height/2);return [x,y,width,height,a?.tagName,el.contains(a)]}));
 await toggle.click();assert.equal(await p.getByLabel('设置密码',{exact:true}).getAttribute('type'),'text');
 await button('隐藏设置密码').click();assert.equal(await p.getByLabel('设置密码',{exact:true}).getAttribute('type'),'password');
 await button("创建本地账户").click();
 await p.locator('.workspace-sidebar:not([inert])').waitFor();
 assert.equal(f.state.account.unlocked,true)
 console.log('PASS create on isolated mock');
});
await run('lock',async({p,button,frame})=>{
 await p.locator('.account-entry').waitFor();
 await frame("account-lock",2);
 await button('忘记密码？').click();
 await p.locator('.account-recovery').waitFor();await frame('recovery',5);
 await p.getByRole('button',{name:/返回密码登录|返回登录|取消|返回解锁/}).first().click();
 await frame('return-login',2);
});
await run('init',async({p,frame})=>{
 await p.locator('.initialization-storage').waitFor();await frame('06-storage',6);
 await p.getByRole('button',{name:/下一步.*配置代理/}).click();
 await p.locator('.initialization-proxy-cta').waitFor();
 await frame('04-reef',4);
 const choose=p.getByRole("button",{name:/添加来源|添加节点$/}).first();
 if(await choose.isVisible()){await choose.click();await frame('node-editor',4)}
},{init:true});
await run('ready',async({p,frame})=>{await p.locator('.initialization-ready').waitFor();await frame('08-ready',8)},{init:true,run:true});
await run('home',async({p,button,frame})=>{
 await p.locator('.workspace-sidebar:not([inert])').waitFor();
 await frame('07-home',7);
 await button('设置').click();
 const nav=p.locator('.settings-sidebar nav');
 const chapters=[2,5,7,3,3,3,4,4,4,6,8];
 for(const [i,label] of groups.entries()){
  await button(label,nav).click();
  const proof=await frame('setting-'+(i+1),chapters[i]);
  assert(proof.count>=12,'Missing illustrated controls');
  assert(proof.headings.filter(h=>h===label).length===1,'Duplicate headings '+label);
  if(i===4||i===10){
    await p.locator('.cpp-book-button').click();
    await p.locator('.cpp-mat[data-print="'+chapters[i]+'"]').waitFor();
    await p.keyboard.press('Escape');await p.locator('.cpp-mat').waitFor({state:'hidden'});
    assert(await p.locator('.settings-sidebar').isVisible(),'Escape should only close the gallery');
  }
 }
 await button('返回工作台').click();await p.locator('.settings-page').waitFor({state:'hidden'});
 await p.getByRole('button',{name:/^账户菜单，/}).first().click();
 await p.getByRole('menu',{name:'本地账户菜单'}).waitFor();await frame('menu',7);
 await p.keyboard.press('Escape');
});
await run('working',async({p,button,frame})=>{
 await p.locator('.workspace-sidebar:not([inert])').waitFor();
 await frame('work-ready',7);
 for (const [title,n,snap] of [['Claude 账号管理',2,'management'],['打开 Tailscale',4,'tailscale'],['插件',6,'plugin']]) {
    const nav=p.locator('.workspace-sidebar:not([inert])');
    const item=title==='插件'?nav.getByRole('button',{name:/插件/}).first():button(title,nav);
    if(await item.isVisible()){await item.click();
    if(snap==='plugin'){await p.locator('.plugin-sidebar[data-open="true"][data-plate="6"]').waitFor();await button("插件设置").click()}
    await p.locator('.management-page[data-plate="'+n+'"] .management-header').waitFor();await frame(snap,n)}
 }
},{run:true});
}finally{
 const result={width,height,theme:dark?'dark':'light',total:snapshots.length,fail,snapshots};
 await fs.writeFile(join(dst,'report.json'),JSON.stringify(result,null,2));
 console.log('STATES',snapshots.length,'ISSUES',fail.length);if(fail.length)process.exitCode=1;
 server.closeAllConnections();server.close()
}
