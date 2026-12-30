// The demo film: a desktop, a camera over it, and words on top. `seek(t)` draws the picture for second t and depends on nothing
// else, so render.js can take the frames in any order. To change the film, edit the words in X and the moments in T;
// demo.html?play&lang=ru plays it in a browser.
const lang = new URLSearchParams(location.search).get('lang')=='ru' ? 'ru' : 'en'; L = STR[lang];
const $ = id => document.getElementById(id), W = s => `<span class="w">${s}</span>`;
const X = {
  en: { report:'Export the report to Excel', sms:'Sign in with an SMS code', speed:'Speed up client search', bug:'Calendar bug', copy:'Landing page copy',
    table:'Building the table', q:'which date format?', dates:'Writing the dates', tests:'Running the tests', ok:'Done, all tests pass', logs:'Reading the logs', index:'Adding an index', pr:'Done, PR is open',
    c1:'Claude is working\nin three chats.', c1b:`Which one ${W('needs you?')}`, c2:'Every open chat,\nover any window.', c3:`The one ${W('waiting')}\n${W('for you')} goes first.`, c4:'Click it\nand answer.', c5:'Or swipe: the same\nlist as a widget.',
    ctl:'control', opt:'option', me:'Add a button that saves the report as an .xlsx file.', it:'The table is ready. One question before I write the dates.', card:'Which date format?', ans:'Writing the dates…',
    name:'Claude Chats', sub:'Free and open source, macOS 15 or later', no:'Unofficial project, not affiliated with Anthropic', clock:'Tue 14:32', menu:['Editor','File','Edit','View','Window','Help'] },
  ru: { report:'Экспорт отчёта в Excel', sms:'Вход по коду из SMS', speed:'Ускорить поиск клиентов', bug:'Ошибка в календаре', copy:'Тексты для лендинга',
    table:'Собираю таблицу', q:'формат дат?', dates:'Записываю даты', tests:'Запускаю тесты', ok:'Готово, тесты проходят', logs:'Читаю логи', index:'Добавляю индекс', pr:'Готово, PR открыт',
    c1:'Claude работает\nв трёх чатах.', c1b:`Какой ${W('ждёт вас?')}`, c2:'Все открытые чаты\nповерх любого окна.', c3:`Чат, который ${W('ждёт')}\n${W('вас')}, встаёт первым.`, c4:'Нажмите\nи ответьте.', c5:'Или свайп: тот же\nсписок в виджете.',
    ctl:'control', opt:'option', me:'Добавь кнопку, которая сохраняет отчёт в .xlsx.', it:'Таблица готова. Один вопрос, прежде чем записать даты.', card:'Какой формат дат?', ans:'Записываю даты…',
    name:'Чаты Claude', sub:'Бесплатно, открытый код, macOS 15 и новее', no:'Неофициальный проект, с Anthropic не связан', clock:'Вт 14:32', menu:['Редактор','Файл','Правка','Вид','Окно','Справка'] },
}[lang];

// MARK: time
const T = { c1:-1, c1b:.95, c1out:2.85, keys:3.05, press:3.75, show:3.83, step:5.75, wait:7.0, c3:7.15, cursor:8.15, click:9.75, chat:9.92, pick:12.0, c5:13.5, swipe:13.75, nc:13.93, done:15.85, plate:17.7, end:18.32, total:21.5 };
const clamp=(x,a=0,b=1)=>Math.min(b,Math.max(a,x)), mix=(a,b,k)=>a+(b-a)*k;
const ramp=(t,at,d)=>clamp((t-at)/d), outC=k=>1-(1-k)**3, inC=k=>k**3, io=k=>k*k*k*(k*(6*k-15)+10), inout=(t,a,b,d=.4)=>outC(ramp(t,a,d))*(1-io(ramp(t,b,.3)));
const smooth=(t,at,d)=>{ if(t<=at) return 0; const x=(t-at)*2*Math.PI/d; return 1-(1+x)*Math.exp(-x); };                // SwiftUI .smooth
const spring=(t,at,d,bounce)=>{ if(t<=at) return 0; const w=2*Math.PI/d, z=1-bounce, wd=w*Math.sqrt(1-z*z), x=t-at; return 1-Math.exp(-z*w*x)*(Math.cos(wd*x)+z*w/wd*Math.sin(wd*x)); };

// MARK: chats, sorted the way Collector.swift sorts them: state first, then the newest
const chats = [
  { id:'speed', title:X.speed, v:[{at:-99,state:'working',detail:X.logs,step:1,total:4,since:-64},{at:T.step,state:'working',detail:X.index,step:2,total:4,since:-64}] },
  { id:'sms', title:X.sms, v:[{at:-99,state:'working',detail:X.tests,step:5,total:5,since:-271},{at:T.done,state:'done',detail:X.ok,since:T.done}] },
  { id:'report', title:X.report, v:[{at:-99,state:'working',detail:X.table,step:2,total:4,since:-725},{at:T.wait,state:'waiting',detail:X.q,since:T.wait},{at:T.pick+.5,state:'working',detail:X.dates,step:3,total:4,since:-725}] },
  { id:'bug', title:X.bug, v:[{at:-99,state:'done',detail:X.pr,since:-490}] },
  { id:'copy', title:X.copy, v:[{at:-99,state:'free',since:-10810}] },
];
const ORD={waiting:0,working:1,done:2,free:3};
const verAt=(c,t)=>{ let k=0; while(k+1<c.v.length && c.v[k+1].at<=t) k++; return k; };
const chatAt=(c,k,t)=>({...c.v[k],id:c.id,title:c.title,age:Math.max(0,t-c.v[k].since)});
const list=t=>chats.map(c=>chatAt(c,verAt(c,t),t)).sort((a,b)=>ORD[a.state]-ORD[b.state]||b.since-a.since);
const EV=[...new Set(chats.flatMap(c=>c.v.slice(1).map(v=>v.at)))].sort((a,b)=>a-b);
function yOf(id,t,h,d){ let y=list(-1).findIndex(c=>c.id==id)*h, prev=y; for(const e of EV){ const n=list(e).findIndex(c=>c.id==id)*h; y+=(n-prev)*smooth(t,e,d); prev=n; } return y; }

// MARK: still parts
const hill=(d,f)=>`<path d="${d}" fill="${f}"/>`;
$('wall').innerHTML=`<svg width="1440" height="810" viewBox="0 0 1440 810" preserveAspectRatio="none"><defs><linearGradient id="sky" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#35354A"/><stop offset=".42" stop-color="#6E5A6B"/><stop offset=".68" stop-color="#B98069"/><stop offset="1" stop-color="#C99A78"/></linearGradient>
<linearGradient id="h1" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#8A5F5C"/><stop offset="1" stop-color="#6B4849"/></linearGradient><linearGradient id="h2" x1="1" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#7A4A40"/><stop offset="1" stop-color="#46302F"/></linearGradient><linearGradient id="h3" x1="1" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#4C312E"/><stop offset="1" stop-color="#241C1D"/></linearGradient></defs>
<rect width="1440" height="810" fill="url(#sky)"/><circle cx="1215" cy="392" r="58" fill="#E9B791" opacity=".85"/>${hill('M0 520C220 440 420 470 640 510S1090 380 1440 470V810H0Z','url(#h1)')}${hill('M0 610C260 560 520 640 800 600S1230 470 1440 560V810H0Z','url(#h2)')}${hill('M0 700C340 650 620 730 900 700S1300 610 1440 680V810H0Z','url(#h3)')}</svg>`;
const wifi='<svg width="16" height="12" viewBox="0 0 16 12" fill="none" stroke="#F5F4EE" stroke-width="1.7" stroke-linecap="round"><path d="M1.4 4.2a9.4 9.4 0 0 1 13.2 0M4 7a5.7 5.7 0 0 1 8 0"/><circle cx="8" cy="10" r=".7" fill="#F5F4EE"/></svg>', bat='<svg width="25" height="12" viewBox="0 0 25 12"><rect x=".5" y=".5" width="21" height="11" rx="3" fill="none" stroke="#F5F4EE" opacity=".6"/><rect x="2" y="2" width="15" height="8" rx="1.7" fill="#F5F4EE"/><path d="M23 4v4c1-.3 1.5-1 1.500-2S24 4.300 23 4Z" fill="#F5F4EE" opacity=".6"/></svg>';
$('menubar').innerHTML=X.menu.map((m,i)=>`<span style="font-weight:${i?400:600}">${m}</span>`).join('')+`<span class="r">${spark(14,'#F5F4EE')}${wifi}${bat}<span>${X.clock}</span></span>`;
document.querySelector('.side').innerHTML='Shared<br>&nbsp;&nbsp;<b>Model.swift</b><br>&nbsp;&nbsp;Views.swift<br>App<br>&nbsp;&nbsp;Collector.swift<br>&nbsp;&nbsp;Monitor.swift<br>&nbsp;&nbsp;PanelView.swift<br>&nbsp;&nbsp;Transcript.swift<br>Widget<br>&nbsp;&nbsp;ClaudeChatsWidget.swift'.replace('ClaudeChatsWidget','Widget');
// The file in the editor is this project's own Shared/Model.swift.
const code=`import Foundation

enum ChatState: String, Codable {
    case waiting, working, done, free

    var order: Int {
        switch self {
        case .waiting: 0
        case .working: 1
        case .done: 2
        case .free: 3
        }
    }
}

/// What a waiting chat needs when there is no question text to show.
enum ChatNeed: String, Codable {
    case answer, permission, planReview
}

struct Chat: Codable, Hashable, Identifiable {
    var id: String
    var title: String
    var state: ChatState
    /// Current step, the question for the user, or the outcome.
    var detail: String?
    var need: ChatNeed?
}`.split('\n');
const TYPE=22, typed=code[TYPE].length;
const paint=s=>s.trim().startsWith('///')?`<span class="c">${esc(s)}</span>`:esc(s).replace(/\b(import|enum|case|var|switch|self|struct)\b/g,'<span class="k">$1</span>').replace(/\b(String|Codable|Int|ChatState|ChatNeed|Chat|Hashable|Identifiable|Foundation)\b/g,'<span class="y">$1</span>').replace(/: (\d)$/,': <span class="s">$1</span>');
const arrow='<svg width="13" height="20" viewBox="0 0 13 20"><path d="M.8.900V15.600L4.300 12.300 6.500 17.500 8.900 16.500 6.700 11.400H11.500Z" fill="#111" stroke="#fff" stroke-width="1.100" stroke-linejoin="round"/></svg>';
const hand='<svg style="left:-6px;top:-1px" width="18" height="20" viewBox="0 0 18 20"><path d="M5.200 1.900C5.200.300 7.600.300 7.600 1.900V7.900C7.700 6.500 10 6.600 10.100 8 10.300 6.800 12.400 6.900 12.500 8.400 12.800 7.400 14.800 7.600 14.800 9.300V13.200C14.800 16.900 12.900 18.900 9.700 18.900 7 18.900 5.700 17.900 4.400 15.700L1.700 11.500C.900 10.100 2.700 9 3.800 10.200L5.200 11.800Z" fill="#111" stroke="#fff" stroke-width="1.100" stroke-linejoin="round"/></svg>';

// MARK: camera, [time it starts moving, duration, desktop point at the frame's top left, pixels per point]
const CAM=[[0,.01,0,0,1.3333],[3.5,1.35,1440-1920/2.42,0,2.42],[9.8,1.15,98,62,1.78],[12.95,1.25,1440-1920/1.93,14,1.93]];
function camera(t){ let v=[CAM[0][2],CAM[0][3],1920/CAM[0][4]]; for(const [at,d,x,y,s] of CAM){ const k=io(ramp(t,at,d)), n=[x,y,1920/s]; v=v.map((a,i)=>mix(a,n[i],k)); }
  const drift=ramp(t,0,3.4)*(1-ramp(t,3.5,1.35)); const w=v[2]*(1-.018*drift); return {x:v[0]+(v[2]-w)*.35,y:v[1]+(v[2]-w)*.2,s:1920/w}; }
const between=(t,keys)=>{ let [,x,y]=keys[0]; for(let i=1;i<keys.length;i++){ const [at,nx,ny,d]=keys[i], k=io(ramp(t,at,d)); x=mix(x,nx,k); y=mix(y,ny,k); } return [x,y]; };

function caption(html,top,a,b){ return html.split('\n').map((l,i,all)=>{ const k=inout(T.now,a+i*.07,b,.5), open=(all.slice(0,i).join('').match(/<span/g)||[]).length; return `<div class="cap" style="top:${top+i*76+22*(1-outC(ramp(T.now,a+i*.07,.55)))}px;opacity:${k}">${l}</div>`; }).join(''); }

function seek(t){
  T.now=t; const cam=camera(t); $('world').style.transform=`scale(${cam.s}) translate(${-cam.x}px,${-cam.y}px)`;
  // the work under everything
  const n=Math.floor(clamp((t+.3)/3.9)*typed+Math.sin(t*9)*.8), cut=clamp(n,4,typed);
  $('code').innerHTML=code.map((l,i)=>`<div n="${i+1}" class="${i==TYPE?'cur':''}">${i==TYPE?paint(l.slice(0,cut))+`<i class="caret" style="display:inline-block;opacity:${t<3.8||t%1<.5?1:0}"></i>`:paint(l)}</div>`).join('');
  // blur and shade behind the words
  const intro=1-io(ramp(t,T.c1out,.6)), zoomed=io(ramp(t,3.6,1.2)), onChat=io(ramp(t,9.8,1))*(1-io(ramp(t,12.8,.8)));
  const blur=Math.max(1.5*intro,4.5*zoomed);
  $('wall').style.filter=blur>.05?`blur(${blur}px)`:'';
  const A=[[.84,.76,.42],[.84,.78,.22],[.86,.5,.25]], al=[0,1,2].map(i=>mix(mix(A[0][i],A[1][i],1-intro),A[2][i],onChat)), at=px=>(cam.x+px/cam.s)/14.4;
  $('shade').style.background=`linear-gradient(90deg,rgba(17,16,16,${al[0]}) ${at(0)}%,rgba(17,16,16,${al[1]}) ${at(820)}%,rgba(17,16,16,${al[2]}) ${at(1300)}%)`;
  // Claude app window (an illustration, not the real one)
  const up=spring(t,T.chat,.42,.1), away=io(ramp(t,12.8,.8)), chat=$('chat');
  chat.style.opacity=clamp(up*1.6); chat.style.transform=`scale(${mix(.94,1,up)})`; chat.style.filter=away>.02?`blur(${4.5*away}px) brightness(${1-.74*away})`:'';
  $('editor').style.filter=blur>.05?`blur(${blur}px) brightness(${1-.25*onChat})`:'';
  const chosen=outC(ramp(t,T.pick,.18));
  chat.innerHTML=`<div class="lights"><i></i><i></i><i></i></div><div class="bar">${X.report}</div><div class="me">${X.me}</div><div class="it">${X.it}</div>
    <div id="card"><h3>${X.card}</h3>${['31.12.2026','12/31/2026','2026-12-31'].map((o,i)=>{ const over=i==0?outC(ramp(t,11.55,.15)):0; return `<div class="o" style="border-color:${i==0&&t>T.pick?P.waiting:'#4C4A45'};background:${i==0?`rgba(177,185,249,${.09*over+.12*chosen})`:'none'};opacity:${i?1-.55*chosen:1}">${o}</div>`; }).join('')}</div>
    <div id="ans" style="opacity:${outC(ramp(t,T.pick+.35,.3))}">${spark(17,P.clay,.8+.2*Math.cos(t*2.6),(t%6)*60)}<span>${X.ans}</span></div>`;
  // quick panel
  const shown=t<T.click+.08?spring(t,T.show,.38,.12):1-inC(ramp(t,T.click+.08,.2)), now=list(t);
  const lit=outC(ramp(t,9.0,.12))*(t<T.click+.08?1:0);
  $('panelBox').style.display=shown>0.001?'':'none'; $('panelBox').style.transform=`translateX(${376*(1-shown)}px)`;
  if(shown>0.001) $('panelBox').innerHTML=panel(now.map(c=>{ const src=chats.find(x=>x.id==c.id), k=verAt(src,t), was=k?chatAt(src,k-1,t):null; return panelRow(c,yOf(c.id,t,50,.35),c.id=='report'?lit:0,t+.6,was,k?smooth(t,src.v[k].at,.35):1); }).join(''),now.length,true,t+.6);
  // widgets
  const slide=outC(ramp(t,T.nc,.55)); $('nc').style.display=slide>0?'':'none'; $('nc').style.transform=`translateX(${400*(1-slide)}px)`;
  if(slide>0){ const o={}; for(const c of chats){ const k=verAt(c,t); o[c.id]={y:yOf(c.id,t,49,.6),was:k?chatAt(c,k-1,t):null,mix:k?smooth(t,c.v[k].at,.6):1}; } $('nc').innerHTML=treeWidget(now,o)+mediumWidget(now); const m=$('nc').querySelector('.medium'); m.style.opacity=1-ramp(t,T.plate+.05,.3); }
  // mouse
  const [cx,cy]=between(t,[[0,1120,330],[T.cursor,1388,121,.85],[10.45,700,346,1.05],[12.45,830,470,.8]]), press=t=>Math.max(0,1-Math.abs(t)/.12);
  const onLink=(t>9.0&&t<T.click+.2)||(t>11.5&&t<12.5), dip=1-.14*Math.max(press(t-T.click),press(t-T.pick));
  $('cursor').style.cssText=`transform:translate(${cx}px,${cy}px) scale(${dip});opacity:${ramp(t,T.cursor-.05,.2)*(1-ramp(t,12.7,.3))}`; $('cursor').innerHTML=onLink?hand:arrow;

  // MARK: words
  let h=caption(X.c1,390,T.c1,T.c1out)+caption(X.c1b,390+76*2+30,T.c1b,T.c1out)+caption(X.c2,330,T.keys,6.85)+caption(X.c3,420,T.c3,9.65)+caption(X.c4,420,10.6,12.8)+caption(X.c5,400,T.c5,17.55);
  const kin=inout(t,T.keys+.12,6.85,.5), glyph={ctl:'<svg width="34" height="34" viewBox="0 0 34 34"><path d="M7 20 17 10 27 20" fill="none" stroke="#F5F4EE" stroke-width="3" stroke-linecap="round" stroke-linejoin="round"/></svg>',opt:'<svg width="34" height="34" viewBox="0 0 34 34"><path d="M4 9H12L21 25H30M20 9H30" fill="none" stroke="#F5F4EE" stroke-width="3" stroke-linecap="round" stroke-linejoin="round"/></svg>'};
  if(kin>0) [['ctl',0],['opt',.07],['c',.14]].forEach(([k,d],i)=>{ const down=outC(ramp(t,T.press-.16+d,.07))*(1-outC(ramp(t,T.press+.32,.16)));
    h+=`<div class="key" style="left:${112+i*150}px;top:${548+20*(1-outC(ramp(t,T.keys+.12+d,.5)))+8*down}px;opacity:${kin};background:${down>.5?'#4A4842':'#3A3935'}"><div style="position:absolute;inset:0;border-radius:24px;z-index:-1;box-shadow:0 ${9-8*down}px 0 #1D1C1A,0 ${20-14*down}px 34px rgba(0,0,0,.4)"></div>${k=='c'?'<span class="big">C</span>':glyph[k]+`<span>${X[k]}</span>`}</div>`; });
  const pin=inout(t,T.c5+.12,17.55,.5);
  if(pin>0){ const k=outC(ramp(t,T.swipe,.6)), x=mix(372,140,k), touch=outC(ramp(t,T.swipe-.2,.2)), rest=1-.62*io(ramp(t,T.swipe+.6,.5));
    h+=`<div id="pad" style="opacity:${pin};top:${600+20*(1-outC(ramp(t,T.c5+.12,.5)))}px">${[72,132].map((y,i)=>`<b style="top:${y}px;left:${x+i*14+23}px;width:${Math.max(0,380-x)}px;background:linear-gradient(90deg,rgba(245,244,238,.26),rgba(245,244,238,0) 80%);opacity:${touch*k*(1-io(ramp(t,T.swipe+.5,.5)))}"></b><i style="top:${y}px;left:${x+i*14}px;opacity:${touch*.95*rest};transform:scale(${mix(1.25,1,touch)})"></i>`).join('')}</div>`; }
  // the film's own plan, in the app's squares
  const step=t<T.keys?1:t<T.c3?2:t<T.c5?3:4;
  h+=`<div id="plan" style="opacity:1">${[1,2,3,4].map(i=>`<i style="background:${i<=step?P.square:'#4C4A45'};opacity:${i==step?.65+.35*Math.cos(t*4):1}"></i>`).join('')}</div>`;
  $('over').innerHTML=h; $('over').style.opacity=1-ramp(t,T.plate+.1,.3);
  // the widget grows into the last card: they share one background
  const g=io(ramp(t,T.plate,.8)), a=[(1080-cam.x)*cam.s,(42-cam.y)*cam.s,344*cam.s,344*cam.s], pl=$('plate').style;
  pl.display=t>T.plate?'':'none'; pl.left=mix(a[0],0,g)+'px'; pl.top=mix(a[1],0,g)+'px'; pl.width=mix(a[2],1920,g)+'px'; pl.height=mix(a[3],1080,g)+'px'; pl.borderRadius=mix(22*cam.s,0,g)+'px'; pl.opacity=ramp(t,T.plate,.22);
  const e=(d,dy=26)=>`opacity:${outC(ramp(t,T.end+d,.5))};transform:translateY(${dy*(1-outC(ramp(t,T.end+d,.6)))}px)`;
  $('end').innerHTML=t<T.end?'':`<div class="row" style="${e(0)}"><i></i>${X.name}</div><svg class="e" width="40" height="46" style="${e(.12)}"><path d="M2 0V40H36" fill="none" stroke="${P.muted}" stroke-width="4"/></svg><div class="sub" style="${e(.12)}">${X.sub}</div><div class="url" style="${e(.3)}">github.com/Xtea-coder/claude-chats-widget</div><div class="no" style="${e(.5,0)}">${X.no}</div><div class="ico" style="${e(.1,40)}"><img src="icon.png"></div>`;
}
window.seek=seek; window.TOTAL=T.total;
if(new URLSearchParams(location.search).has('play')){ const s=performance.now(); (function f(){ seek(((performance.now()-s)/1000)%T.total); requestAnimationFrame(f); })(); }
