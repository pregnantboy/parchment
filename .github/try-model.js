// Scripted stand-in for the model: only Claude Code and the plugin are under test.
const http=require('http'),fs=require('fs');let n=0;const PG=process.env.HOME+'/Parchment/pantry/offline-lists.md';
const T=t=>({type:'text',text:t}),U=(name,input)=>({type:'tool_use',id:'toolu_'+String(++n).padStart(8,'0'),name,input});
const ASK=w=>U('AskUserQuestion',{questions:[{question:w+'Build this plan?',header:'Plan',multiSelect:false,options:[{label:'Build it',description:'Start on step 1'},{label:'Not yet',description:'Wait'}]}]});
const PAGE='# Offline lists\n\n> Lists go blank with no signal.\n\n## Approach\nHow?\n\n| | Save on phone | Last copy |\n|---|---|---|\n| Offline | Works | ❌ Read only |\n\n## Steps\n- [ ] Add a table\n- [ ] Save taps\n- [ ] Send in batches\n';
const BUILD=[[U('Edit',{file_path:PG,old_string:'- [ ] Add a table',new_string:'- [/] Add a table'})],[U('Bash',{command:'sleep 14; echo "x=1" > a.py',description:'w'})],[U('Edit',{file_path:PG,old_string:'- [/] Add a table',new_string:'- [x] Add a table'})],[T('First step done.')]];
const flows=[
 ['Ask for approval now, with the question',()=>[[ASK('')]]],
 ['<command-name>/parchment:start',()=>[[U('Read',{file_path:PG})],[U('Write',{file_path:PG,content:PAGE})],[ASK('')]]],
 ['MAKEITSIMPLER',()=>[[U('Edit',{file_path:PG,old_string:'Send in batches',new_string:'Send one at a time'})],[T('Step 3 now sends one edit at a time.')]]],
 ['WHYTABLE',()=>[[T('A table keeps unsent edits in order.')]]],
 ['approved the plan on',()=>[[U('Edit',{file_path:PG,old_string:'- [ ] Add a table',new_string:'- [/] Add a table'})],[U('Bash',{command:'sleep 14; echo "x=1" > a.py',description:'w'})],[U('Bash',{command:'echo "x=2" > b.py',description:'w'})],[U('Edit',{file_path:PG,old_string:'- [/] Add a table',new_string:'- [x] Add a table'})],[T('First step done.')]]],
 ['PLANIT',()=>[[U('Write',{file_path:'__PLAN__',content:'# P\n\nLong prose plan.\n\n1. A\n'})],[U('ExitPlanMode',{})],[U('Write',{file_path:'__PLAN__',content:PAGE.replace('Save taps','Save every tap')})],[U('ExitPlanMode',{})],[U('Edit',{file_path:'__PLAN__',old_string:'Save every tap',new_string:'Save taps first'})],[U('ExitPlanMode',{})],[U('Edit',{file_path:PG,old_string:'- [ ] Add a table',new_string:'- [/] Add a table'})],[T('Building.')]]],
 ['CARRYON',()=>[[T('Carrying on.')]]],
];
http.createServer((q,r)=>{let b='';q.on('data',d=>b+=d);q.on('end',()=>{let j={};try{j=JSON.parse(b)}catch{}
 if(!q.url.startsWith('/v1/messages')||q.method!=='POST'||q.url.includes('count_tokens')){r.writeHead(200,{'content-type':'application/json'});return r.end('{"input_tokens":10}')}
 const main=(j.tools||[]).length>3;const ms=j.messages||[];
 fs.appendFileSync('/tmp/req.jsonl',JSON.stringify({main,messages:ms})+'\n');
 let blocks=[T('ok')];
 const txt=m=>typeof m.content==='string'?m.content:(m.content||[]).filter(c=>c.type==='text').map(c=>c.text).join('\n');
 if(main){let at=-1,f=null;ms.forEach((m,i)=>{if(m.role!=='user')return;const t=txt(m);for(const [k,g] of flows)if((k.startsWith('<')||k=='approved the plan on'||/Ask for|TABLE|SIMPLER/.test(k))?t.includes(k):t.includes('GO '+k)){if(k=='approved the plan on'&&!/From Parchment: the user approved/.test(t))continue;at=i;f=g}});
  if(f){const k=ms.slice(at).filter(m=>m.role==='assistant').length;const p=(JSON.stringify(j).match(/\/Users\/runner[^"\\ ]*\/plans\/[^"\\ ]+\.md/)||[])[0];blocks=JSON.parse(JSON.stringify(f()[k]||[T('end')]).replace('__PLAN__',p||'NOPLAN'))}
  // Once a plan was asked about, react to what came back.
  const last=ms.map(m=>Array.isArray(m.content)?m.content.filter(c=>c.type==='tool_result').map(c=>JSON.stringify(c.content)).join(''):'');let q=-1;last.forEach((t,i)=>{if(/Build this plan|User has answered|approved your plan/.test(t))q=i});
  const newer=ms.findIndex((m,i)=>i>q&&m.role==='user'&&/From Parchment|GO |command-name/.test(txt(m).replace(/<system-reminder>\s*(PostToolUse|PostToolBatch)[\s\S]*?<\/system-reminder>/g,'')));
  if(q>=0&&newer<0){const k=ms.slice(q).filter(m=>m.role==='assistant').length,t=last[q];
   const R=/MAKEITSIMPLER/.test(t)?[[U('Edit',{file_path:PG,old_string:'Send in batches',new_string:'Send one at a time'})],[ASK('')]]:/WHYTABLE/.test(t)?[[ASK('A table keeps unsent edits in order. ')]]:/Build it|approved your plan/.test(t)?BUILD:[[T('Stopping there.')]];
   blocks=JSON.parse(JSON.stringify(R[k]||[T('end')]))}
 }
 const stop=blocks.some(x=>x.type==='tool_use')?'tool_use':'end_turn';
 const w=(e,d)=>r.write(`event: ${e}\ndata: ${JSON.stringify({type:e,...d})}\n\n`);
 if(!j.stream){r.writeHead(200,{'content-type':'application/json'});return r.end(JSON.stringify({id:'m',type:'message',role:'assistant',model:j.model,content:blocks,stop_reason:stop,usage:{input_tokens:1,output_tokens:1}}))}
 r.writeHead(200,{'content-type':'text/event-stream'});w('message_start',{message:{id:'m'+(++n),type:'message',role:'assistant',model:j.model,content:[],stop_reason:null,usage:{input_tokens:1000,output_tokens:1}}});
 blocks.forEach((b,i)=>{if(b.type==='text'){w('content_block_start',{index:i,content_block:{type:'text',text:''}});w('content_block_delta',{index:i,delta:{type:'text_delta',text:b.text}})}else{w('content_block_start',{index:i,content_block:{...b,input:{}}});w('content_block_delta',{index:i,delta:{type:'input_json_delta',partial_json:JSON.stringify(b.input)}})}w('content_block_stop',{index:i})});
 w('message_delta',{delta:{stop_reason:stop},usage:{output_tokens:5}});w('message_stop',{});r.end()})}).listen(8799,'127.0.0.1');

