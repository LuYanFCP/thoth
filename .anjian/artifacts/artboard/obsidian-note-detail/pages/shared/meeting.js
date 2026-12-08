"use strict";

const source = {
  "05:42": ["陈遥", "周二预演时支付请求超时了两次，所以这次要先灰度。", "Two payment requests timed out in Tuesday’s rehearsal, so we’ll roll out gradually."],
  "06:18": ["小林", "周三先放 10% 的流量，观察 24 小时。", "Start with 10% of traffic on Wednesday and observe for 24 hours."],
  "06:47": ["陈遥", "支付失败率连续 10 分钟超过 0.5%，就回滚。", "Roll back if the payment failure rate stays above 0.5% for 10 minutes."],
  "07:12": ["小林", "我来看支付看板，周四复盘时再决定要不要扩量。", "I’ll watch the payments dashboard. We’ll decide whether to expand at Thursday’s review."],
  "14:20": ["阿岚", "客服先用旧话术，等周三灰度结束再换。", "Support will use the existing script until Wednesday’s rollout ends."],
  "15:08": ["阿岚", "我周三下班前把新话术发给客服组。", "I’ll send the new script to support by the end of Wednesday."],
  "03:10": ["陈遥", "复盘时先把灰度期间的异常支付请求按类型分开。", "For the review, first group abnormal payment requests by type."],
  "04:32": ["小林", "我周四上午把分类明细放到复盘文档。", "I’ll add the breakdown to the review document on Thursday morning."],
  "09:15": ["阿岚", "新话术先在客服早会上过一遍，再发给一线。", "Review the new script at the support stand-up before sending it to frontline staff."]
};
const details = {
  "05:42": "周二预演中出现两次支付请求超时，因此先灰度。",
  "06:18": "周三先开放 10% 流量，观察 24 小时。",
  "06:47": "支付失败率连续 10 分钟超过 0.5% 就回滚。",
  "07:12": "小林负责观察支付看板，周四复盘再决定是否扩量。",
  "14:20": "周三灰度结束前，客服继续使用旧话术。",
  "15:08": "阿岚周三下班前把新话术发给客服组。",
  "03:10": "复盘前先按类型整理灰度期间的异常支付请求。",
  "04:32": "小林周四上午把异常分类明细加入复盘文档。",
  "09:15": "先在客服早会上核对话术，再发给一线。"
};
const item = (id, kind, line, refs, topics) => ({id, kind, line, refs, topics});
const release = {
  id: "beidou-release", name: "北斗发布准备会", day: "12月8日", clock: "10:00", length: 28, tag: "北斗项目",
  items: [
    item("overview", "概览", "团队对齐了支付灰度方案和客服话术的交接安排。", [], {risk:["06:18","06:47"],who:["07:12","15:08"],why:["05:42"]}),
    item("rollout", "结论", "先灰度发布，再决定是否扩大流量。", ["06:18"], {risk:["06:18","06:47"],who:["07:12"],why:["05:42"]}),
    item("script", "议题要点", "客服话术随灰度进度切换。", ["14:20"], {risk:["14:20"],who:["15:08"],why:[]}),
    item("dashboard", "待办", "小林跟进支付看板。", ["07:12"], {risk:["06:47"],who:["07:12"],why:["05:42"]})
  ]
};
const retrospective = {
  id: "beidou-review", name: "北斗复盘碰头会", day: "12月7日", clock: "14:00", length: 16, tag: "北斗项目",
  items: [
    item("overview", "概览", "对齐了复盘材料和客服交接方式。", [], {risk:["03:10"],who:["04:32"],why:[]}),
    item("types", "结论", "按类型整理异常支付请求。", ["03:10"], {risk:["03:10"],who:["04:32"],why:[]}),
    item("handoff", "议题要点", "先校对客服话术。", ["09:15"], {risk:["09:15"],who:[],why:[]}),
    item("owner", "待办", "小林补充复盘明细。", ["04:32"], {risk:["03:10"],who:["04:32"],why:[]})
  ]
};
const newMeeting = {
  id: "beidou-followup", name: "支付灰度跟进会", day: "12月9日", clock: "09:30", length: 8, tag: "北斗项目",
  items:[item("next", "结论", "客服话术先在早会上核对。", ["09:15"], {risk:["09:15"],who:[],why:[]})]
};
const meetings = [release, retrospective];
const files = [
  {id:"log", vault:"工作笔记", path:"项目/北斗/发布日志.md", memo:"周四复盘时，记得带上客服反馈。", blocks:new Map()},
  {id:"weekly", vault:"工作笔记", path:"周记/本周.md", memo:"周五留半小时，回顾本周做过的决定。", blocks:new Map()},
  {id:"ideas", vault:"个人笔记", path:"收件箱.md", memo:"下次复盘时可以回看的想法。", blocks:new Map()}
];
const state = {
  meeting: release.id, tab:"meeting", file:"log", modal:null, connect:null, draft:null,
  bindings:new Map(), auto:null, saved:new Map(), undo:new Map(), folded:new Set(),
  markdown:false, evidence:null, returnFocus:null, noticeTimer:null,
  menu:null, editor:null, commands:[], nextCommand:1
};
const workspace = document.querySelector("#workspace");
const overlay = document.querySelector("#overlay");
const el = id => document.getElementById(id);
const esc = value => String(value).replace(/[&<>"']/g, char => ({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[char]));
const lookupFile = id => files.find(file => file.id === id);
const current = () => meetings.find(meeting => meeting.id === state.meeting);
const fileName = file => file.path.split("/").pop();
const itemKey = (meeting, row) => meeting.id + "/" + row.id;
const savedFor = (meeting, row) => state.saved.get(itemKey(meeting,row));
const presets = {
  risk: {label:"条件与风险", prompt:"补充这项决定的触发条件、风险和阈值，并引用原话。"},
  who: {label:"负责人和时间", prompt:"谁来跟进、什么时候完成？请列出逐字稿提到的人和时间。"},
  why: {label:"为什么", prompt:"为什么作出这个决定？请引用当时给出的原因。"}
};
const icon = {
  file:'<svg aria-hidden="true" width="14" height="14" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.4"><path d="M4 1.5h5l3 3v10H4zM9 1.5v3h3M6 8h4M6 10.5h4"/></svg>'
};
function button(action, title, cls = "", value = "", attributes = "") {
  return '<button type="button" class="'+cls+'" data-act="'+action+'" data-id="'+esc(value)+'" '+attributes+'>'+title+'</button>';
}
function notify(message) {
  clearTimeout(state.noticeTimer);
  el("notice").textContent = message;
  state.noticeTimer = setTimeout(() => { el("notice").textContent = ""; }, 2900);
}
function citations(times) {
  return times.map(t => button("cite",esc(t),"citation",t,'aria-label="查看 '+esc(t)+' 原话"')).join(" ");
}
function points(times) {
  return times.map(t => '<div class="point">'+esc(details[t])+' '+citations([t])+'</div>').join("");
}
function quote(t) {
  const [speaker, zh, en] = source[t];
  return '<div class="evidence"><strong>'+esc(t)+' · '+esc(speaker)+'</strong><blockquote>'+esc(zh)+'</blockquote><p class="en" lang="en">'+esc(en)+'</p></div>';
}
function allRefs(meeting) {
  return [...new Set(meeting.items.flatMap(row => [...row.refs,...Object.values(row.topics).flat()]))].sort();
}
function snapshot(meeting, full) {
  return {id:meeting.id,name:meeting.name,day:meeting.day,clock:meeting.clock,tag:meeting.tag,
    rows:meeting.items.map(row => {
      const saved = savedFor(meeting,row);
      return {kind:row.kind, line:saved?.format === "replace" ? saved.times.map(t => details[t]).join("") : row.line,
        times:saved?.times.slice() || [], format:saved?.format || null};
    }), transcript:full ? allRefs(meeting) : []};
}
function writeBound(meeting) {
  const binding = state.bindings.get(meeting.id);
  if (binding) lookupFile(binding.file).blocks.set(meeting.id,snapshot(meeting,binding.full));
}
function renderItem(meeting,row) {
  const key = itemKey(meeting,row);
  const saved = savedFor(meeting,row);
  const open = !state.folded.has(key);
  const replaced = saved?.format === "replace";
  const line = replaced ? saved.times.map(t=>details[t]).join("") : row.line;
  const marker = row.refs.length ? '<span class="time">'+esc(row.refs[0])+'</span>' : "";
  let extra = "";
  if (saved) {
    const toggle = !replaced ? button("fold",(open?"▾ 收起":"▸ 展开")+saved.times.length+"条细节","link toggle",row.id,'aria-expanded="'+open+'"') : citations(saved.times);
    extra = '<div class="item-tools">'+toggle+button("undo","撤销本次采用","link",row.id)+'</div>';
    if (open && !replaced) extra += '<div class="subpoints">'+points(saved.times)+'</div>';
  }
  return '<section class="category" data-item="'+esc(row.id)+'"><h3>'+esc(row.kind)+'</h3><div class="item"><p class="item-text" tabindex="0" aria-haspopup="menu" aria-expanded="false" aria-keyshortcuts="Shift+F10" aria-describedby="command-hint">'+marker+esc(line)+'</p>'+extra+'</div></section>';
}
function meetingSide() {
  return '<aside class="library" aria-label="会议列表"><h2 class="side-title">会议记录</h2><p class="side-label">最近的会议</p>'+meetings.map(m => button("select-meeting","<strong>"+esc(m.name)+"</strong><small>"+esc(m.day+" · "+m.clock)+"</small>","record",m.id,'aria-current="'+(m.id===state.meeting)+'"')).join("")+
    (meetings.includes(newMeeting)?"":button("finish-next","模拟下一场会议结束","link side-action"))+'</aside>';
}
function meetingView() {
  const m = current();
  const bind = state.bindings.get(m.id);
  const syncTitle = bind ? "已同步 · "+esc(fileName(lookupFile(bind.file))) : "同步到 Obsidian…";
  return '<div class="layout">'+meetingSide()+'<article class="sheet"><p class="eyebrow">会议纪要</p><div class="title-line"><h1>'+esc(m.name)+'</h1>'+
    button("connect",icon.file+" "+syncTitle,"sync-state"+(bind?" done":""))+'</div><div class="meta">'+esc(m.day+" · "+m.clock+" · "+m.length+" 分钟")+'<span class="tag">'+esc(m.tag)+'</span></div>'+m.items.map(row => renderItem(m,row)).join("")+
    '<p class="command-hint" id="command-hint"><span class="pointer-hint">右键点一条纪要，可追问或查看原话。</span><span class="touch-hint">轻点一条纪要，可追问或查看原话。</span></p></article></div>';
}
function blockText(block) {
  const lines = ["<!-- thoth:"+block.id+":start -->","## "+block.name,block.day+" "+block.clock+" · "+block.tag,""];
  for (const row of block.rows) {
    lines.push("### "+row.kind,row.line);
    if (row.format==="expand") for (const t of row.times) lines.push("- "+details[t]+" ["+t+"]");
    if (row.format==="replace") lines.push("来源："+row.times.join("、"));
    lines.push("");
  }
  if (block.transcript.length) {
    lines.push("### 双语逐字稿");
    for (const t of block.transcript) lines.push(t+" "+source[t][0]+" · "+source[t][1],source[t][2]);
  }
  lines.push("<!-- thoth:"+block.id+":end -->");
  return lines.join("\n");
}
function fileBlock(block) {
  const rows = block.rows.map(row => '<div class="file-heading">'+esc(row.kind)+'</div><p>'+esc(row.line)+'</p>'+
    (row.format==="expand"?'<div class="subpoints">'+row.times.map(t=>'<div>• '+esc(details[t])+' <span class="time">'+esc(t)+'</span></div>').join("")+'</div>':"")+
    (row.format==="replace"?'<p class="hint">来源 '+esc(row.times.join("、"))+'</p>':"")).join("");
  const transcript = block.transcript.length?'<details><summary>双语逐字稿（'+block.transcript.length+'段）</summary>'+block.transcript.map(quote).join("")+'</details>':"";
  return '<section class="file-block" data-block="'+esc(block.id)+'"><h3>'+esc(block.name)+'</h3><p class="hint">'+esc(block.day+" "+block.clock+" · "+block.tag)+'</p>'+rows+transcript+'</section>';
}
function fileView() {
  const f = lookupFile(state.file);
  const side = '<aside class="library" aria-label="示例库中的笔记"><h2 class="side-title">Obsidian 笔记</h2>'+[...new Set(files.map(v=>v.vault))].map(v=>'<p class="side-label">'+esc(v)+'</p>'+files.filter(x=>x.vault===v).map(x=>button("select-file","<strong>"+esc(fileName(x))+"</strong><small>"+esc(x.path)+"</small>","record file",x.id,'aria-current="'+(x===f)+'"')).join("")).join("")+'</aside>';
  const blocks = [...f.blocks.values()];
  const title = fileName(f).slice(0,-3);
  const memo = f.memo ? '<section class="handnote"><h3>我的手记</h3><p>'+esc(f.memo)+'</p></section>' : "";
  const md = ["# "+title,f.memo?"## 我的手记\n"+f.memo:"",...blocks.map(blockText)].filter(Boolean).join("\n\n");
  const rich = memo+blocks.map(fileBlock).join("")+(blocks.length?"":'<p class="empty">这篇笔记还没有同步的会议。</p>');
  return '<div class="layout">'+side+'<article class="sheet file-sheet"><p class="eyebrow paths">'+esc(f.vault+" / "+f.path)+'</p><div class="title-line"><h1>'+esc(title)+'</h1>'+
    button("toggle-markdown",state.markdown?"阅读视图":"查看 Markdown","", "",'aria-pressed="'+state.markdown+'"')+'</div>'+
    (state.markdown?'<pre class="markdown">'+esc(md)+'</pre>':rich)+'</article></div>';
}
function paintMain() {
  dismissMenu();
  document.querySelectorAll(".surface-tabs button").forEach(b=>b.setAttribute("aria-pressed",String(b.dataset.act==="tab-"+state.tab)));
  document.querySelector(".window-title").textContent = state.tab==="meeting" ? "会议记录" : "本地笔记预览";
  workspace.innerHTML = state.tab==="meeting" ? meetingView() : fileView();
}
function option(value, name, selected) {
  return '<option value="'+esc(value)+'"'+(value===selected?" selected":"")+'>'+esc(name)+'</option>';
}
function connectBody() {
  const c = state.connect;
  const m = current();
  const binding = state.bindings.get(m.id);
  const isNew = c.file === "new";
  const target = isNew ? c.newPath.trim() || "新笔记.md" : lookupFile(c.file).path;
  const vaults = [...new Set(files.map(f=>f.vault))];
  const fileOptions = files.filter(f=>f.vault===c.vault).map(f=>option(f.id,f.path,c.file)).join("")+option("new","＋ 新建 Markdown 笔记…",c.file);
  const scopeText = c.scope==="future" ? "这场会议和今后结束的会议将写入这里。已有的其他会议仍可逐场选择。" : "这篇笔记只收你选的会议。也可以把其他相关会议同步到这里。";
  const header = '<header class="dialog-head"><h2 id="modal-title">同步到 Obsidian</h2><p class="hint">选择一篇本地 Markdown 笔记。</p></header>';
  const controls = '<div><label class="field"><span>笔记库</span><select id="vault">'+vaults.map(v=>option(v,v,c.vault)).join("")+'</select></label>'+
    '<label class="field"><span>目标笔记</span><select id="target">'+fileOptions+'</select></label>'+
    (isNew?'<label class="field"><span>库内文件路径</span><input id="new-path" type="text" placeholder="项目/复盘.md" value="'+esc(c.newPath)+'"></label>':"")+
    '<label class="field"><span>收录范围</span><select id="scope">'+option("chosen","逐场选择",c.scope)+option("future","自动收录今后结束的会议",c.scope)+'</select></label>'+
    '<label class="check"><input id="full" type="checkbox"'+(c.full?" checked":"")+'> 附上完整双语逐字稿</label></div>';
  const preview = '<div class="inset"><span class="field-title">写入预览</span><strong id="preview-path">'+esc(c.vault+" / "+target)+'</strong>'+
    '<ul><li>'+esc(m.name)+'</li><li>日期、标签、纪要和已采用的细节</li>'+(c.full?'<li>完整双语逐字稿</li>':"")+'</ul><p class="footer-note">文件里已有的手记会保留。</p></div>';
  const foot = '<footer class="footer">'+(binding?button("disconnect","解除本场关联","link first"):"")+button("close","取消")+button("write",binding?"更新同步":"确认同步","primary")+'</footer>';
  return header+'<div class="dialog-body"><div class="form-grid">'+controls+preview+'</div><p class="footer-note">'+scopeText+'</p><p id="path-error" role="alert"></p></div>'+foot;
}
function openConnect() {
  const bind = state.bindings.get(state.meeting);
  const file = lookupFile(bind?.file || state.auto?.file || "log");
  state.connect={vault:file.vault,file:file.id,newPath:"",full:bind?.full ?? state.auto?.full ?? false,
    scope:state.auto?.file===file.id ? "future" : "chosen"};
  openModal("connect");
}
function validPath(path) {
  return path.toLowerCase().endsWith(".md") && path.split("/").every(part=>part && part!=="." && part!==".." && !/[\\:\u0000-\u001f]/.test(part)) && path.split("/").at(-1).length>3;
}
function write() {
  const c = state.connect;
  let target;
  if (c.file === "new") {
    const path = c.newPath.trim();
    if (!validPath(path)) {
      el("path-error").textContent="请输入库内的 Markdown 文件路径，例如「项目/复盘.md」。";
      el("new-path").focus();
      return;
    }
    target=files.find(f=>f.vault===c.vault && f.path===path);
    if (!target) {
      target={id:"note-"+(files.length+1),vault:c.vault,path,memo:"",blocks:new Map()};
      files.push(target);
    }
  } else target=lookupFile(c.file);
  if (c.scope==="future") state.auto={file:target.id,full:c.full};
  else if (state.auto?.file===target.id) state.auto=null;
  state.bindings.set(state.meeting,{file:target.id,full:c.full});
  writeBound(current());
  state.file=target.id;
  closeModal();
  notify("已同步到 "+fileName(target));
}
function refineBody() {
  const d=state.draft;
  const row=current().items.find(r=>r.id===d.row);
  const saved=savedFor(current(),row);
  const original=saved?.format==="replace"?saved.times.map(t=>details[t]).join(""):row.line;
  const head='<header class="dialog-head"><h2 id="modal-title">'+esc(d.title || "细化这条纪要")+'</h2><p class="hint">'+esc(current().name+" · "+row.kind)+'</p></header>';
  const choices=Object.entries(presets).map(([id,preset])=>button("preset",esc(preset.label),"",id,'aria-pressed="'+(d.question===preset.prompt)+'"')).join("");
  const form='<div class="original"><span class="field-title">当前纪要</span><p>'+esc(original)+'</p></div>'+
    '<label class="field-title" for="question">本次提示词</label><div class="presets">'+choices+'</div>'+
    '<textarea id="question" rows="3" placeholder="写下想追问的内容">'+esc(d.question)+'</textarea>'+
    '<div class="prompt-actions">'+button("save-as","存为常用指令…","link","",d.question.trim()?"":"disabled")+'</div>';
  let result="";
  if (d.ready && d.times.length) result='<section class="candidate"><h3>候选细节</h3>'+points(d.times)+(d.evidence?quote(d.evidence):"")+
    '<p class="footer-note">'+(d.format==="expand"?"采用后保留原句，细节放在下方。":"采用后用详细表述替换这一条。")+'</p></section>';
  if (d.ready && !d.times.length) result='<section class="candidate"><h3>没有可引用的依据</h3><p class="hint">这条纪要关联的示例逐字稿里没有能回答该问题的原话。可以换个问题。</p></section>';
  const foot='<footer class="footer">'+button("close","取消")+(d.ready?button("apply",d.format==="expand"?"采用细节":"替换这一条","primary","",d.times.length?"":"disabled"):button("generate","预览细节","primary","",d.question.trim()?"":"disabled"))+'</footer>';
  return head+'<div class="dialog-body">'+form+result+'</div>'+foot;
}
function resolveQuestion(row,draft) {
  const q=draft.question.trim().toLowerCase();
  if (!q) return [];
  const preset=Object.entries(presets).find(([,p])=>p.prompt===draft.question.trim());
  if (preset) return row.topics[preset[0]] || [];
  if (/预算|成本|花费|价格|金额|budget|cost/.test(q)) return [];
  const times=[];
  if (/谁|负责|时间|何时|什么时候|哪天|跟进|待办|下一步|截止|who|when|owner/.test(q)) times.push(...row.topics.who);
  if (/回滚|失败率|rollback/.test(q)) times.push(...row.topics.risk.filter(t=>details[t].includes("回滚")));
  else if (/条件|风险|阈值|流量|比例|观察|时长|多久|数字|risk|threshold/.test(q)) times.push(...row.topics.risk);
  if (/为什么|为何|原因|背景|why/.test(q)) times.push(...row.topics.why);
  return [...new Set(times)];
}
function applyDetail() {
  const m=current(), d=state.draft, row=m.items.find(r=>r.id===d.row);
  if (!d.ready || !d.times.length) return;
  const key=itemKey(m,row), prior=savedFor(m,row);
  const history=state.undo.get(key)||[];
  history.push(prior || null);
  state.undo.set(key,history);
  const times=d.format==="expand" ? [...new Set([...(prior?.times||[]),...d.times])] : d.times.slice();
  state.saved.set(key,{format:d.format,times});
  state.folded.delete(key);
  writeBound(m);
  closeModal();
  notify(state.bindings.has(m.id)?"已采用，已更新关联笔记":"已采用这条细节");
}
function initDraft(rowId, command) {
  return {row:rowId,title:command?.name,question:command?.prompt || presets.risk.prompt,ready:false,times:[],format:document.body.dataset.format,evidence:null};
}
function undo(rowId) {
  const m=current(), key=itemKey(m,m.items.find(r=>r.id===rowId)), history=state.undo.get(key)||[];
  if (!history.length) return;
  const previous=history.pop();
  if (previous) state.saved.set(key,previous); else state.saved.delete(key);
  writeBound(m);
  paintMain();
  notify("已恢复采用前的内容");
}
function rowElement(id) {
  return workspace.querySelector('[data-item="'+CSS.escape(id)+'"] .item-text');
}
function rowSources(row) {
  return [...new Set([...row.refs,...(savedFor(current(),row)?.times || [])])];
}
function menuAction(action, title, id="", disabled=false) {
  return button(action,esc(title),"",id,'role="menuitem" tabindex="-1"'+(disabled?" disabled":""));
}
function dismissMenu(restore=false) {
  if (!state.menu) return;
  const row=rowElement(state.menu.row);
  state.menu=null;
  el("item-menu")?.remove();
  row?.setAttribute("aria-expanded","false");
  row?.removeAttribute("aria-controls");
  if (restore) row?.focus({preventScroll:true});
}
function openMenu(rowId, point, focusCommand) {
  const row=current().items.find(item=>item.id===rowId), target=rowElement(rowId);
  if (!target || !row || state.modal) return;
  dismissMenu();
  state.menu={row:rowId};
  const menu=document.createElement("div");
  menu.id="item-menu";
  menu.setAttribute("role","menu");
  menu.setAttribute("aria-label",row.kind+"指令");
  menu.tabIndex=-1;
  const custom=state.commands.map(c=>menuAction("run-command",c.name,c.id)).join("");
  menu.innerHTML=menuAction("refine","细化这条纪要…")+menuAction("row-evidence","查看对应原话","",!rowSources(row).length)+
    (custom?'<div class="menu-rule" role="separator"></div><div class="menu-caption" role="presentation">我的指令</div>'+custom:"")+
    '<div class="menu-rule" role="separator"></div>'+menuAction("customize","自定义指令…");
  document.body.append(menu);
  target.setAttribute("aria-controls",menu.id);
  target.setAttribute("aria-expanded","true");
  const rect=target.getBoundingClientRect();
  const x=point?.x ?? rect.left+Math.min(142,rect.width/2);
  const y=point?.y ?? rect.bottom;
  const place=(p,extent,limit)=>Math.max(6,Math.min(p,limit-extent-6));
  menu.style.left=place(x,menu.offsetWidth,window.innerWidth)+"px";
  menu.style.top=place(y,menu.offsetHeight,window.innerHeight)+"px";
  const selected=focusCommand ? Array.from(menu.querySelectorAll("button")).find(b=>b.dataset.id===focusCommand) : null;
  (selected || menu).focus({preventScroll:true});
}
function editorBody() {
  const e=state.editor;
  const choices=option("","＋ 新建指令",e.id)+state.commands.map(c=>option(c.id,c.name,e.id)).join("");
  const remove=e.id ? button("remove-command",e.removing?"确认删除":"删除指令","link first") : "";
  const canSave=e.name.trim() && e.prompt.trim();
  return '<header class="dialog-head"><h2 id="modal-title">自定义指令</h2><p class="hint">保存后，可在任意会议的条目菜单中使用。</p></header>'+
    '<div class="dialog-body">'+(state.commands.length && e.origin==="menu"?'<label class="field"><span>选择指令</span><select id="command-picker">'+choices+'</select></label>':"")+
    '<label class="field"><span>菜单名称</span><input type="text" id="command-name" maxlength="48" value="'+esc(e.name)+'" placeholder="例如：检查回滚条件"></label>'+
    '<label class="field"><span>提示词</span><textarea id="command-prompt" rows="4" placeholder="说明要从这条纪要的逐字稿中找什么">'+esc(e.prompt)+'</textarea></label>'+
    (!e.id?button("example-command","填入示例","link"):"")+'<p id="command-error" role="alert"></p></div>'+
    '<footer class="footer">'+remove+button("close","取消")+button("store-command","保存指令","primary","",canSave?"":"disabled")+'</footer>';
}
function editCommands(rowId, origin) {
  state.editor={row:rowId,origin,id:"",name:"",prompt:origin==="refine"?state.draft.question:"",removing:false};
  if (origin==="refine") {
    state.modal="editor";
    paintDialog("command-name");
  } else openModal("editor",rowId);
}
function finishEditor(command, saved=false) {
  const {row,origin}=state.editor;
  state.editor=null;
  if (origin==="refine") {
    state.modal="refine";
    paintDialog("question");
  } else {
    closeModal();
    openMenu(row,null,command?.id);
  }
  if (saved && origin==="refine") notify("已保存指令「"+command.name+"」");
}
function storeCommand() {
  const e=state.editor, name=e.name.trim(), prompt=e.prompt.trim();
  if (!name || !prompt) return;
  if (state.commands.some(c=>c.id!==e.id && c.name.toLocaleLowerCase()===name.toLocaleLowerCase())) {
    el("command-error").textContent="已有同名指令，请换一个菜单名称。";
    el("command-name").focus();
    return;
  }
  const command={id:e.id || "user-"+state.nextCommand++,name,prompt};
  const index=state.commands.findIndex(c=>c.id===command.id);
  if (index<0) state.commands.push(command);
  else state.commands[index]=command;
  finishEditor(command,true);
}
function paintDialog(focusId) {
  const dialog=el("meeting-dialog");
  if (!dialog) return;
  const content=state.modal==="connect"?connectBody():state.modal==="refine"?refineBody():state.modal==="editor"?editorBody():
    '<header class="dialog-head"><h2 id="modal-title">逐字稿原话</h2><p class="hint">'+esc(current().name)+'</p></header><div class="dialog-body">'+state.evidence.map(quote).join("")+'</div><footer class="footer">'+button("close","回到纪要","primary")+'</footer>';
  dialog.classList.toggle("command-editor",state.modal==="editor");
  dialog.innerHTML=content;
  if (focusId) el(focusId)?.focus();
}
function openModal(kind, rowId) {
  const active=document.activeElement;
  state.returnFocus=rowId?{row:rowId}:{act:active?.dataset.act,id:active?.dataset.id || ""};
  dismissMenu();
  state.modal=kind;
  overlay.innerHTML='<dialog id="meeting-dialog" aria-labelledby="modal-title"></dialog>';
  paintDialog();
  const dialog=el("meeting-dialog");
  dialog.addEventListener("cancel", e=>{e.preventDefault();cancelModal();});
  dialog.addEventListener("click", e=>{if (e.target===dialog) {
    const r=dialog.getBoundingClientRect();
    if (e.clientX<r.left || e.clientX>r.right || e.clientY<r.top || e.clientY>r.bottom) cancelModal();
  }});
  dialog.showModal();
  if (kind==="editor") el("command-name").focus();
}
function cancelModal() {
  if (state.modal==="editor") finishEditor();
  else closeModal();
}
function closeModal() {
  const focus=state.returnFocus;
  el("meeting-dialog")?.close();
  overlay.replaceChildren();
  state.modal=null;
  state.draft=null;
  state.connect=null;
  state.evidence=null;
  state.editor=null;
  paintMain();
  if (focus?.row) rowElement(focus.row)?.focus({preventScroll:true});
  else if (focus) Array.from(workspace.querySelectorAll("button")).find(b=>b.dataset.act===focus.act && b.dataset.id===focus.id)?.focus({preventScroll:true});
}
document.addEventListener("change", e=>{
  const field=e.target, c=state.connect;
  if (field.id==="command-picker") {
    const selected=state.commands.find(command=>command.id===field.value);
    Object.assign(state.editor,{id:selected?.id || "",name:selected?.name || "",prompt:selected?.prompt || "",removing:false});
    paintDialog("command-picker");
    return;
  }
  if (!c) return;
  if (field.id==="vault") { c.vault=field.value; c.file=files.find(f=>f.vault===c.vault).id; }
  else if (field.id==="target") c.file=field.value;
  else if (field.id==="scope") c.scope=field.value;
  else if (field.id==="full") c.full=field.checked;
  else return;
  paintDialog(field.id);
});
document.addEventListener("input",e=>{
  const field=e.target;
  if (field.id==="question") {
    const d=state.draft, dialog=el("meeting-dialog");
    d.question=field.value;
    d.ready=false;
    d.evidence=null;
    dialog.querySelectorAll('[data-act="preset"]').forEach(b=>b.setAttribute("aria-pressed",String(presets[b.dataset.id].prompt===d.question)));
    dialog.querySelector(".candidate")?.remove();
    const apply=dialog.querySelector('[data-act="apply"]');
    if (apply) apply.outerHTML=button("generate","预览细节","primary");
    dialog.querySelector('[data-act="generate"]').disabled=!d.question.trim();
    dialog.querySelector('[data-act="save-as"]').disabled=!d.question.trim();
  }
  if (field.id==="command-name" || field.id==="command-prompt") {
    const editor=state.editor;
    editor[field.id==="command-name"?"name":"prompt"]=field.value;
    el("command-error").textContent="";
    el("meeting-dialog").querySelector('[data-act="store-command"]').disabled=!(editor.name.trim() && editor.prompt.trim());
  }
  if (field.id==="new-path") {
    state.connect.newPath=field.value;
    el("preview-path").textContent=state.connect.vault+" / "+(field.value.trim()||"新笔记.md");
    el("path-error").textContent="";
  }
});
function eventRow(e) {
  if (state.modal || e.target.closest("button,a,input,textarea,select")) return null;
  return e.target.closest(".category[data-item]")?.dataset.item;
}
workspace.addEventListener("contextmenu", e=>{
  const id=eventRow(e);
  if (!id) return;
  e.preventDefault();
  openMenu(id,(e.clientX || e.clientY)?{x:e.clientX,y:e.clientY}:null);
});
document.addEventListener("contextmenu",e=>{
  if (e.target.closest("#item-menu")) e.preventDefault();
});
let touchStart=null;
document.addEventListener("pointerdown",e=>{
  if (state.menu && !e.target.closest("#item-menu")) dismissMenu();
  const id=eventRow(e);
  if (!id) return;
  if (e.pointerType==="touch") touchStart={id,pointer:e.pointerId,x:e.clientX,y:e.clientY};
  else if (e.ctrlKey && e.button===0) {
    e.preventDefault();
    openMenu(id,{x:e.clientX,y:e.clientY});
  }
});
document.addEventListener("pointermove",e=>{
  if (touchStart?.pointer===e.pointerId && Math.hypot(e.clientX-touchStart.x,e.clientY-touchStart.y)>10) touchStart=null;
});
document.addEventListener("pointercancel",()=>{touchStart=null;});
document.addEventListener("pointerup",e=>{
  if (touchStart?.pointer!==e.pointerId) return;
  const id=touchStart.id;
  touchStart=null;
  if (eventRow(e)===id && !state.menu) openMenu(id,{x:e.clientX,y:e.clientY});
});
workspace.addEventListener("scroll",()=>dismissMenu());
window.addEventListener("resize",()=>dismissMenu());
window.addEventListener("blur",()=>dismissMenu());
document.addEventListener("keydown",e=>{
  if (state.menu) {
    if (e.key==="Escape" || e.key==="Tab") {
      if (e.key==="Escape") e.preventDefault();
      dismissMenu(true);
    } else if (["ArrowDown","ArrowUp","Home","End"].includes(e.key)) {
      const choices=Array.from(el("item-menu").querySelectorAll("button:not(:disabled)"));
      const i=choices.indexOf(document.activeElement), last=choices.length-1;
      const index=e.key==="Home"?0:e.key==="End"?last:e.key==="ArrowDown"?(i+1)%choices.length:i<=0?last:i-1;
      e.preventDefault();
      choices[index].focus();
    }
    return;
  }
  const row=eventRow(e);
  if (row && (e.key==="ContextMenu" || (e.shiftKey && e.key==="F10") || e.key==="Enter" || e.key===" ")) {
    e.preventDefault();
    openMenu(row);
    el("item-menu").querySelector("button").focus();
    return;
  }
  if (e.key==="Enter" && (e.metaKey || e.ctrlKey) && e.target.id==="question" && !e.isComposing) {
    e.preventDefault();
    el("meeting-dialog").querySelector('[data-act="generate"]')?.click();
  }
});
document.addEventListener("click",e=>{
  const btn=e.target.closest("button[data-act]");
  if (!btn || btn.disabled) return;
  const action=btn.dataset.act, value=btn.dataset.id;
  const m=current();
  switch(action) {
    case "tab-meeting": case "tab-file":
      state.tab=action==="tab-file"?"file":"meeting";
      if (state.tab==="file" && state.bindings.has(m.id)) state.file=state.bindings.get(m.id).file;
      paintMain(); break;
    case "select-meeting": state.meeting=value; paintMain(); break;
    case "select-file": state.file=value; paintMain(); break;
    case "toggle-markdown": state.markdown=!state.markdown; paintMain(); break;
    case "connect": openConnect(); break;
    case "write": write(); break;
    case "close": cancelModal(); break;
    case "disconnect": state.bindings.delete(m.id); closeModal(); notify("已解除关联，笔记中保留上次写入的内容"); break;
    case "finish-next":
      if (!meetings.includes(newMeeting)) {
        meetings.unshift(newMeeting);
        state.meeting=newMeeting.id;
        if (state.auto) {state.bindings.set(newMeeting.id,{...state.auto}); writeBound(newMeeting);}
        paintMain();
        notify(state.auto?"新结束的会议已自动写入笔记":"这场会议已结束，可为它选择笔记");
      }
      break;
    case "refine": case "run-command": {
      const id=state.menu.row, command=state.commands.find(c=>c.id===value);
      state.draft=initDraft(id,command);
      openModal("refine",id);
      break;
    }
    case "row-evidence": {
      const id=state.menu.row;
      state.evidence=rowSources(m.items.find(r=>r.id===id));
      openModal("evidence",id);
      break;
    }
    case "customize": editCommands(state.menu.row,"menu"); break;
    case "save-as": editCommands(state.draft.row,"refine"); break;
    case "example-command":
      Object.assign(state.editor,{name:"检查回滚条件",prompt:"这项决定的回滚阈值是多少，必须持续多久？请附上原话。"});
      paintDialog("command-name"); break;
    case "store-command": storeCommand(); break;
    case "remove-command": {
      const editor=state.editor;
      if (!editor.removing) {
        editor.removing=true;
        btn.textContent="确认删除";
        break;
      }
      state.commands=state.commands.filter(c=>c.id!==editor.id);
      finishEditor();
      notify("已删除指令「"+editor.name+"」");
      break;
    }
    case "preset":
      state.draft.question=presets[value].prompt; state.draft.ready=false; state.draft.evidence=null;
      paintDialog(); el("meeting-dialog").querySelector('[data-act="preset"][data-id="'+value+'"]').focus(); break;
    case "generate": {
      const d=state.draft, row=m.items.find(r=>r.id===d.row);
      d.times=resolveQuestion(row,d); d.ready=true; d.evidence=null; paintDialog();
      const result=el("meeting-dialog").querySelector(".candidate"); result.tabIndex=-1; result.focus(); break;
    }
    case "cite":
      if (state.modal==="refine") {
        state.draft.evidence=value; paintDialog();
        const proof=el("meeting-dialog").querySelector(".evidence"); proof.tabIndex=-1; proof.focus();
      } else { state.evidence=[value]; openModal("evidence",btn.closest("[data-item]")?.dataset.item); }
      break;
    case "apply": applyDetail(); break;
    case "fold": {
      const key=itemKey(m,m.items.find(r=>r.id===value));
      if (state.folded.has(key)) state.folded.delete(key); else state.folded.add(key);
      paintMain(); break;
    }
    case "undo": undo(value); break;
  }
});
function start() {
  paintMain();
  if (document.body.dataset.surface==="connect") {
    openConnect();
    state.connect.scope=document.body.dataset.scope;
    paintDialog("vault");
  } else if (document.body.dataset.surface==="applied") {
    const key=itemKey(release,release.items[1]);
    state.saved.set(key,{format:document.body.dataset.format,times:["06:18","06:47"]});
    state.undo.set(key,[null]);
    paintMain();
  } else if (document.body.dataset.surface==="commands") {
    openMenu("rollout");
  }
}
start();
