// The app's own interface, redrawn from Shared/Views.swift and App/PanelView.swift. Every function is pure: state in, HTML out.
const P = { background:'#262624', text:'#F5F4EE', secondary:'#B8B5A9', muted:'#96938A', line:'#3B3A36', clay:'#E08A6B',
  square:'#D97757', waiting:'#B1B9F9', done:'#8CC58F', hover:'#363532', pending:'#4C4A45' };
const stateColor = s => ({ waiting:P.waiting, working:P.clay, done:P.done, free:P.muted })[s];
const esc = s => s.replace(/&/g,'&amp;').replace(/</g,'&lt;').replace(/>/g,'&gt;');
const STR = {
  en: { chats:n=>`${n} chats`, now:'now', m:'m', h:'h', waiting:x=>`Waiting: ${x}`, idle:'Idle', short:{waiting:'waiting',working:'working',done:'done',free:'idle'},
        count:{waiting:n=>`${n} waiting`,working:n=>`${n} working`,done:n=>`${n} done`,free:n=>`${n} idle`}, more:n=>`${n} more idle` },
  ru: { chats:n=>`${n} ${n==1?'чат':n<5?'чата':'чатов'}`, now:'сейчас', m:'м', h:'ч', waiting:x=>`Ждёт вас: ${x}`, idle:'Свободен', short:{waiting:'ждёт вас',working:'в работе',done:'готово',free:'свободен'},
        count:{waiting:n=>`${n} ${n==1?'ждёт':'ждут'}`,working:n=>`${n} в работе`,done:n=>`${n} ${n==1?'готов':'готовы'}`,free:n=>`${n} ${n==1?'свободен':'свободны'}`}, more:n=>`ещё ${n} ${n==1?'свободен':'свободны'}` },
};
let L = STR.en;

// chat: {id,title,state,detail,step,total,age}  age = seconds since `since`
const line = c => c.state=='waiting' ? L.waiting(c.detail) : c.state=='working' ? c.detail+'…' : c.state=='done' ? c.detail : L.idle;
const clock = s => { s=Math.floor(s); return `${Math.floor(s/60)}:${String(s%60).padStart(2,'0')}`; };
const elapsed = c => { if (c.state=='working') return clock(c.age); const m=Math.floor(c.age/60); return m<1?L.now:m<60?m+L.m:Math.floor(m/60)+L.h; };
const lineColor = c => c.state=='working' ? P.secondary : stateColor(c.state);
const elbow = `<svg class="elbow" width="9" height="10" viewBox="-1 -1 9 10"><path d="M0 0V8H7" fill="none" stroke="${P.muted}"/></svg>`;

function sparkPath(r) { // SparkShape
  const arm=[]; for (let i=0;i<6;i++) { const a=90+60*i;
    arm.push(`<path transform="rotate(${a})" d="M${.14*r} ${-.04*r}L${.83*r} ${-.17*r}A${.17*r} ${.17*r} 0 0 1 ${.83*r} ${.17*r}L${.14*r} ${.04*r}Z"/>`); }
  return `<circle r="${.16*r}"/>${arm.join('')}`;
}
const spark = (size, color, scale=1, deg=0) => `<svg width="${size}" height="${size}" viewBox="${-size/2} ${-size/2} ${size} ${size}" style="display:block;overflow:visible"><g fill="${color}" transform="rotate(${deg}) scale(${scale})">${sparkPath(size/2)}</g></svg>`;

// MARK: quick panel. T is the running clock of its smooth animations.
function panelDot(c, T) {
  if (c.state=='free') return `<i class="dot" style="box-shadow:inset 0 0 0 1px ${P.muted}"></i>`;
  if (c.state!='waiting') return `<i class="dot" style="background:${stateColor(c.state)}"></i>`;
  const w=(T%1.6)/1.6;
  return `<i class="dot" style="background:${P.waiting}"><b style="transform:scale(${1+w});opacity:${1-w};box-shadow:0 0 0 .5px ${P.waiting},inset 0 0 0 .5px ${P.waiting}"></b></i>`;
}
function panelSquares(c, T) {
  let h=''; for (let i=1;i<=c.total;i++) h+=`<i class="sq" style="background:${i<=c.step?P.square:P.pending};opacity:${i==c.step?.65+.35*Math.cos(T*4):1}"></i>`;
  return `<span class="sqs">${h}</span>`;
}
function panelLine(c, T) {
  return `${elbow}${c.state=='working'&&c.step?panelSquares(c,T):''}<span style="color:${lineColor(c)}">${esc(line(c))}</span>`;
}
// `was` is the previous version of the chat and `mix` how far it has turned into the new one.
function panelRow(c, y, lit, T, was, mix) {
  const layers = (f) => was && mix<1 ? `<span class="lay" style="opacity:${1-mix}">${f(was)}</span><span class="lay" style="opacity:${mix}">${f(c)}</span>` : `<span class="lay">${f(c)}</span>`;
  return `<div class="row" style="transform:translateY(${y}px);z-index:${c.state=='waiting'?2:1}"><div class="hov" style="opacity:${lit}"></div>
    <div class="l1"><span class="dw">${layers(x=>panelDot(x,T))}</span><span class="name">${esc(c.title)}</span><span class="el">${elapsed(c)}</span>
      <span class="arr" style="color:${c.state=='waiting'?P.waiting:P.text};opacity:${lit};transform:translateX(${-3+5*lit}px)">›</span></div>
    <div class="l2">${layers(x=>panelLine(x,T))}</div></div>`;
}
function panel(rows, count, working, T) {
  return `<div class="panel" style="height:${45+1+50*count+16}px"><div class="ph">${spark(15,P.clay,working?.8+.2*Math.cos(T*2.6):1,working?(T%6)*60:0)}<span class="name">Claude Code</span><span class="el">${L.chats(count)}</span></div>
    <div class="pl"></div><div class="rows">${rows}</div></div>`;
}

// MARK: widgets. Their motion plays at one frame a second: the last digit of a running timer in the app's own fonts.
const digit = s => Math.floor(s)%10;
const motion = (font, size, color, d, box=size, dy=0) => `<i class="mo" style="width:${box}px;height:${box}px"><b style="font:${size}px/${size}px '${font}';width:${size}px;height:${size}px;color:${color};transform:translate(-50%,-50%) translateY(${dy}px)">${d}</b></i>`;
function wDot(c) {
  if (c.state=='waiting') return motion('CC Pulse',12,P.waiting,digit(c.age),7);
  return c.state=='free' ? `<i class="dot" style="box-shadow:inset 0 0 0 1px ${P.muted}"></i>` : `<i class="dot" style="background:${stateColor(c.state)}"></i>`;
}
function wSquares(c) {
  let h=''; for (let i=1;i<=c.total;i++) h+= i==c.step ? motion('CC Square',12,P.square,digit(c.age),7,-.25) : `<i class="sq" style="background:${i<c.step?P.square:P.line}"></i>`;
  return `<span class="sqs">${h}</span>`;
}
const wArrow = c => `<span style="color:${c.state=='waiting'?P.waiting:P.muted}">›</span>`;
// The line of text is pushed in from below when it changes.
const push = (c, was, mix, f) => was && mix<1 ? `<span class="lay" style="opacity:${1-mix};transform:translateY(${-15*mix}px)">${f(was)}</span><span class="lay" style="opacity:${mix};transform:translateY(${15*(1-mix)}px)">${f(c)}</span>` : `<span class="lay">${f(c)}</span>`;
function treeWidget(chats, opt={}) {
  const first=chats.find(c=>c.state=='working'), shown=chats.slice(0,5), hidden=chats.length-shown.length;
  return `<div class="widget large"><div class="wh">${motion('CC Spark',16,P.clay,first?digit(first.age):4)}<span class="name">Claude Code</span><span class="el">${L.chats(chats.length)}</span></div><div class="wl"></div>
    ${shown.map((c,i)=>{ const v=opt[c.id]||{}; const y=v.y??i*49; return `<div class="wrow" style="transform:translateY(${y}px)"><div class="l1"><span class="dw">${wDot(c)}</span><span class="name">${esc(c.title)}</span><span class="el">${elapsed(c)}</span>${wArrow(c)}</div>
      <div class="l2 clip">${push(c,v.was,v.mix,x=>`${elbow}${x.state=='working'&&x.step?wSquares(x):''}<span style="color:${lineColor(x)}">${esc(line(x))}</span>`)}</div></div>`}).join('')}
    ${hidden?`<div class="wf"><i class="dot" style="box-shadow:inset 0 0 0 1px ${P.muted}"></i><span>${L.more(hidden)}</span></div>`:''}</div>`;
}
function mediumWidget(chats, boxOpacity=1) {
  const f=chats.find(c=>c.state=='working')||chats[0], o=chats.find(c=>c.id!=f.id&&c.state!='free'), n=s=>chats.filter(c=>c.state==s).length;
  return `<div class="widget medium"><div class="m1">${motion('CC Spark',16,stateColor(f.state),f.state=='working'?digit(f.age):4)}<span style="color:${stateColor(f.state)}">${esc(line(f))}</span><span class="el">${elapsed(f)}</span>${wArrow(f)}</div>
    <div class="m2"><span class="name">${esc(f.title)}</span><span class="grow"></span>${f.step?wSquares(f):''}</div>
    ${o?`<div class="mb" style="border-color:${o.state=='waiting'?P.waiting:P.line};opacity:${boxOpacity}"><span style="color:${stateColor(o.state)}">&gt;</span><span class="t" style="color:${P.text}">${esc(o.title)}</span><span class="grow"></span><span style="color:${stateColor(o.state)}">${L.short[o.state]}</span>${wArrow(o)}</div>`:''}
    <div class="mc">${['waiting','working','done','free'].filter(s=>n(s)>(s=='waiting'?1:0)).map(s=>`<span style="color:${stateColor(s)}">${L.count[s](n(s))}</span>`).join('')}</div></div>`;
}
