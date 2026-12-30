'use strict';
const $=s=>document.querySelector(s), $$=s=>Array.from(document.querySelectorAll(s)),clamp=(n,min,max)=>Math.max(min,Math.min(n,max));
const icon=(name,cls='')=>'<svg aria-hidden="true" class="od-icon '+cls+'" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.85" stroke-linecap="round" stroke-linejoin="round">'+(glyphs[name]||'')+'</svg>';
const desk=$('#desktop'),home=$('#home'),sheet=$('#sheet'),menu=$('#menu'),restore=$('#restore'),notice=$('#notice');
const displays=['鼠标所在显示器','内建显示器（3024 × 1964）','显示器 2（2560 × 1440）'];
const pref={screen:0,shortcut:'F1',confirm:true,restore:false};let mode='home',recording=false,menuAnchor=null,toastTimer,menuOps=[],returnFocus=null,launchPos={x:0,y:0};
function toast(message,symbol='check'){clearTimeout(toastTimer);notice.innerHTML=icon(symbol)+'<span></span>';notice.lastElementChild.textContent=message;notice.hidden=false;toastTimer=setTimeout(()=>notice.hidden=true,2350)}
function fillIcons(node=document){node.querySelectorAll('[data-i]').forEach(e=>e.innerHTML=icon(e.dataset.i))}
function hideMenu(){if(menuAnchor)menuAnchor.setAttribute('aria-expanded','false');menuAnchor=null;menu.hidden=true}
function pop(anchor,rows,opt={}){
 if(!menu.hidden&&menuAnchor===anchor&&anchor){hideMenu();return}
 hideMenu();menuAnchor=anchor;if(anchor)anchor.setAttribute('aria-expanded','true');menuOps=rows;menu.style.minWidth=opt.width?Math.min(innerWidth-16,opt.width)+'px':'';
 menu.innerHTML=rows.map((r,i)=>r==='-'?'<hr>':typeof r==='string'?'<strong>'+r+'</strong>':'<button role="menuitem" data-item="'+i+'" class="'+(r[4]?'selected':'')+'" '+(!r[2]?'disabled':'')+'>'+icon(r[0])+'<span>'+r[1]+'</span>'+(r[3]?'<kbd>'+r[3]+'</kbd>':'')+'</button>').join('');
 menu.hidden=false;const b=anchor?.getBoundingClientRect()||{left:opt.x,bottom:opt.y,top:opt.y},w=menu.offsetWidth,h=menu.offsetHeight;menu.style.left=clamp(b.left,8,innerWidth-w-8)+'px';menu.style.top=clamp(b.bottom+5+h>innerHeight&&b.top>h?b.top-5-h:b.bottom+5,6,innerHeight-h-6)+'px';
}
menu.onclick=e=>{const b=e.target.closest('[data-item]');if(!b)return;const fn=menuOps[+b.dataset.item]?.[2];hideMenu();fn?.()};
document.addEventListener('pointerdown',e=>{if(!menu.hidden&&!menu.contains(e.target)&&!menuAnchor?.contains(e.target))hideMenu()},true);
function dismiss(){recording=false;sheet.close()}
function modal(title,body,setup){
 if(!sheet.open)returnFocus=document.activeElement;hideMenu();recording=false;
 sheet.innerHTML='<div class="dialoghead"><h2 id="dialogTitle">'+title+'</h2><button class="roundBtn" id="dialogClose" aria-label="关闭">'+icon('x')+'</button></div>'+body;
 $('#dialogClose').onclick=dismiss;if(!sheet.open)sheet.showModal();setup?.()
}
sheet.addEventListener('close',()=>{recording=false;if(returnFocus?.isConnected&&returnFocus.offsetParent)returnFocus.focus({preventScroll:true});returnFocus=null});
sheet.addEventListener('pointerdown',e=>{if(e.target===sheet){const b=sheet.getBoundingClientRect();if(e.clientX<b.left||e.clientX>b.right||e.clientY<b.top||e.clientY>b.bottom)dismiss()}});
function ask(title,msg,onOK,ok='确定',extra=''){modal(title,'<p>'+msg+'</p>'+extra+'<div class="actions"><button id="back" class="plain">取消</button><button class="danger" id="agree">'+ok+'</button></div>',()=>{$('#back').onclick=dismiss;$('#agree').onclick=()=>{dismiss();onOK()}})}
function toggle(id,name,label){return '<button type="button" role="switch" class="switch" aria-label="'+label+'" id="'+id+'" aria-checked="'+pref[name]+'"></button>'}
function settings(){
 modal('Vistel 设置','<h3 class="section">截图</h3><div class="group"><div class="row">'+icon('keyboard')+'<span class="od-fill">截图快捷键</span><button id="record" class="plain record">'+pref.shortcut+'</button><button class="plain" id="reset">恢复 F1</button></div><div class="row">'+icon('circle-help')+'<span class="od-fill">点击关闭按钮时确认</span>'+toggle('confirm','confirm','点击关闭按钮时确认')+'</div></div><p id="keyHint" class="minor help" aria-live="polite">点击快捷键可重新录入，按 Esc 取消。若 F1 用于亮度调节，请按 Fn + F1。</p><h3 class="section">贴图</h3><div class="group"><div class="row">'+icon('pin')+'<span class="od-fill">启动时恢复贴图</span>'+toggle('recover','restore','启动时恢复贴图')+'</div></div><p class="minor help">仅在本机保存原图和编辑记录。关闭后会清除恢复数据，已导出的文件不受影响。</p><h3 class="section">隐私与权限</h3><div class="group"><div class="row">'+icon('monitor')+'<span class="od-fill">屏幕录制</span><span class="ok">'+icon('circle-check')+'已允许</span></div></div><p class="minor help">此处演示授权状态，不会访问你的屏幕。</p>',()=>{
 $('#record').onclick=()=>{recording=true;$('#record').textContent='请按键…';$('#record').classList.add('active');$('#keyHint').textContent='请按 F1–F12，或用 ⌘、⌥、⌃ 配合字母、数字或空格。'};
 $('#reset').onclick=()=>{pref.shortcut='F1';updateHome();settings()};
 $('#confirm').onclick=e=>{pref.confirm=!pref.confirm;e.currentTarget.setAttribute('aria-checked',pref.confirm)};
 $('#recover').onclick=e=>{if(pref.restore){ask('关闭贴图恢复？','本次演示将关闭贴图恢复。手动导出的文件会保留。',()=>{pref.restore=false;settings()},'关闭恢复');$('#back').onclick=settings}else{pref.restore=true;e.currentTarget.setAttribute('aria-checked',true)}};
 })
}
function keyName(e){return (e.metaKey?'⌘':'')+(e.ctrlKey?'⌃':'')+(e.altKey?'⌥':'')+(e.shiftKey?'⇧':'')+(e.code==='Space'?'空格':e.code?.match(/^(Key[A-Z]|Digit[0-9])$/)?e.code.slice(-1):e.key.toUpperCase())}
function about(){modal('关于 Vistel','<div class="intro aboutArt"><img src="Vistel/Glass/B-Float/macOS/Default.png" alt="Vistel 应用图标"><h2>Vistel</h2><p>截取屏幕，随手标注，贴在桌面。</p><p class="minor">交互设计稿使用模拟桌面。快捷键和偏好设置仅在当前页面生效。</p></div>')}
function help(){
 const pairs=[['开始截图',pref.shortcut],['选择窗口或全屏','单击窗口或桌面'],['框选区域','按住拖动'],['荧光笔 / 序号标注','B / N'],['添加文字','T 后单击选区'],['文字完成 / 换行','回车 / ⇧ 回车'],['取消文字修改','Esc'],['移动或修改标注文字','V 后拖动或双击'],['识别文字','O'],['长截图','S'],['转为贴图','I'],['复制并保留','⌘ C'],['复制并关闭','双击选区或回车'],['保存 PNG','⌘ S'],['退出截图','Esc']];
 modal('操作指南','<div class="group">'+pairs.map(a=>'<div class="row"><span class="od-fill">'+a[0]+'</span><span class="keys"><kbd>'+a[1]+'</kbd></span></div>').join('')+'</div><p class="minor help">在模拟桌面中试用以上操作。按键如被浏览器或系统占用，可点击对应按钮。</p>')
}
function updateHome(){$('#displayLabel').textContent=displays[pref.screen];$('#keycap').textContent=pref.shortcut}
function showHome(){hideMenu();mode='home';restore.hidden=true;home.hidden=false;$('#work').hidden=false;$('#capture').hidden=true;$('#floatTools').hidden=true;$('#top').hidden=false;$('#pinLayer').hidden=false;$('#scrollWindow').hidden=true;$('#home').style.translate='';launchPos={x:0,y:0}}
function minimize(){home.hidden=true;restore.hidden=false;mode='desktop'}
function start(){hideMenu();if(sheet.open)dismiss();window.startCapture?.()}
function showDisplays(){pop($('#screenChoice'),displays.map((title,i)=>[i===pref.screen?'check':i===1?'laptop':'monitor',title,()=>{pref.screen=i;updateHome()},'',i===pref.screen]),{width:$('#screenChoice').offsetWidth})}
function mainMenu(b){
 const open=['scan','截图',start,pref.shortcut],prefs=['settings','设置…',settings,'⌘ ,'],show=['app-window','显示主面板',showHome],hide=['minus','隐藏主面板',minimize,'⌘ H'],guide=['circle-help','操作指南',help],info=['info','关于 Vistel',about];
 const menus={app:[info,'-',prefs,'-',open,mode==='home'?hide:show],file:[open,'-',show,prefs],edit:[['clipboard','从剪贴板贴图',()=>window.pastePin?.(),'⌘ V'],['pin','显示全部贴图',()=>window.revealPins?.()]],win:[mode==='home'?hide:show,['move','居中主面板',showHome],['pin','显示全部贴图',()=>window.revealPins?.()]],help:[guide,info],tray:[open,show,'-',prefs,guide]};
 pop(b,menus[b.dataset.menu])
}
function draggable(handle,target,position,limit,apply){let grip=null;handle.addEventListener('pointerdown',e=>{if(e.button!==0||e.target.closest('button,input,select'))return;e.preventDefault();const box=target.getBoundingClientRect();grip={x:e.clientX,y:e.clientY,start:position(),box};handle.setPointerCapture(e.pointerId)});handle.addEventListener('pointermove',e=>{if(!grip)return;const dx=e.clientX-grip.x,dy=e.clientY-grip.y;apply(limit(grip.start,dx,dy,grip.box))});handle.addEventListener('lostpointercapture',()=>grip=null)}
draggable($('.chrome'),home,()=>launchPos,(p,dx,dy,b)=>({x:p.x+clamp(dx,10-b.left,innerWidth-10-b.right),y:p.y+clamp(dy,38-b.top,Math.max(0,innerHeight-10-b.bottom))}),p=>{launchPos=p;home.style.translate=p.x+'px '+p.y+'px'});
function clock(){const d=new Date(),f=n=>String(n).padStart(2,'0');$('#clock').textContent=(d.getMonth()+1)+'月'+d.getDate()+'日 周'+'日一二三四五六'[d.getDay()]+' '+f(d.getHours())+':'+f(d.getMinutes())}
clock();setInterval(clock,15000);fillIcons();updateHome();
$$('[data-menu]').forEach(b=>b.onclick=()=>mainMenu(b));$('#screenChoice').onclick=showDisplays;$('#launch').onclick=start;$('#gear').onclick=settings;$('#minimize').onclick=minimize;$('#closeHome').onclick=minimize;$('#centerHome').onclick=()=>{home.classList.toggle('expanded');showHome()};restore.onclick=showHome;
document.addEventListener('keydown',e=>{
 if(recording){e.preventDefault();if(e.key==='Escape'){settings();return}if(['Control','Alt','Shift','Meta'].includes(e.key))return;
 if(/^F([1-9]|1[012])$/.test(e.key)||((e.ctrlKey||e.metaKey||e.altKey)&&/^(Key[A-Z]|Digit\d|Space)$/.test(e.code))){pref.shortcut=keyName(e);updateHome();settings()}else $('#keyHint').textContent='此组合不可用，请使用功能键或加上 ⌘、⌃、⌥。';return}
 if(sheet.open)return;
 if(!menu.hidden){if(e.key==='Escape'){e.preventDefault();const a=menuAnchor;hideMenu();a?.focus();return}if(['ArrowDown','ArrowUp'].includes(e.key)){e.preventDefault();const list=$$('#menu button:enabled');list[(list.indexOf(document.activeElement)+(e.key==='ArrowDown'?1:list.length-1))%list.length]?.focus();return}}
 if(e.target.matches('input,textarea,[contenteditable=true]'))return;
 if((mode==='home'||mode==='desktop')&&keyName(e)===pref.shortcut){e.preventDefault();start();return}
 if(mode==='home'||mode==='desktop'){if(e.metaKey||e.ctrlKey){if(e.key===','){e.preventDefault();settings()}if(e.key.toLowerCase()==='h'){e.preventDefault();minimize()}if(e.key.toLowerCase()==='v'&&window.hasPinCopy){e.preventDefault();window.pastePin?.()}}else if(e.key==='Enter'&&!e.target.closest('button')&&mode==='home'){e.preventDefault();start()}else if(e.key==='Escape')minimize();return}
 window.captureKey?.(e)
});
window.addEventListener('resize',()=>{hideMenu();home.style.translate='';launchPos={x:0,y:0}});
