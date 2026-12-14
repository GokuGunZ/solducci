// Fake Supabase for end-to-end tests: auth with refresh-token rotation, documents and
// relations in memory. Any password is accepted. Never point a test build at the real one.
// GET /ctl reads the state; /ctl?reset=1, ?exp=45, ?offline=true ... change it.
const http=require('http'),crypto=require('crypto');
const S={exp:3600,delay:0,restDelay:0,offline:false,dropRefresh:false,naive:false,member:true};
const DEFAULTS={...S};
let toks={},docs={},rels=[],log=[];const uid='11111111-1111-4111-8111-111111111111';
const L=m=>{log.push(new Date().toISOString().slice(11,23)+' '+m);console.log(log[log.length-1])};
const b=o=>Buffer.from(JSON.stringify(o)).toString('base64url');
const jwt=()=>{const n=Math.floor(Date.now()/1000);return b({alg:'HS256',typ:'JWT'})+'.'+b({sub:uid,role:'authenticated',aud:'authenticated',exp:n+S.exp,iat:n,jti:crypto.randomUUID()})+'.c2ln'};
let active=null,revoked=false;
const issue=p=>{const t='rt'+(Object.keys(toks).length+1);toks[t]={parent:p,revoked:false,at:Date.now()};active=t;return t};
const sess=t=>{const n=Math.floor(Date.now()/1000);return{access_token:jwt(),token_type:'bearer',expires_in:S.exp,expires_at:n+S.exp,refresh_token:t,user:{id:uid,aud:'authenticated',role:'authenticated',email:'spike@example.test',app_metadata:{},user_metadata:{},created_at:'2026-01-01T00:00:00Z'}}};
http.createServer((q,r)=>{let d='';q.on('data',c=>d+=c).on('end',async()=>{
 const u=new URL(q.url,'http://x');const J=(c,o)=>{r.writeHead(c,{'content-type':'application/json'});r.end(JSON.stringify(o))};
 if(u.pathname=='/ctl'){for(const[k,v]of u.searchParams)if(k in S)S[k]=v=='true'?true:v=='false'?false:+v;if(u.searchParams.has('reset')){docs={};rels=[];log=[];Object.assign(S,DEFAULTS)}return J(200,{S,active,revoked,docs:Object.values(docs).map(x=>({id:x.id.slice(0,4),title:x.title,g:x.group_id?'GRUPPO':'personale',blocks:(x.metadata?.life_os?.blocks||[]).map(y=>y.content)})),rels:rels.length,log})}
 if(S.offline){q.socket.destroy();return}
 if(u.pathname=='/auth/v1/token'){const g=u.searchParams.get('grant_type'),o=JSON.parse(d||'{}');
  if(g=='password'){revoked=false;const t=issue(null);L('LOGIN '+t);return J(200,sess(t))}
  const t=toks[o.refresh_token];let out;
  if(!t||revoked){L('REFRESH '+o.refresh_token+' -> REJECT');await new Promise(z=>setTimeout(z,S.delay));return J(400,{code:400,error_code:'refresh_token_not_found',msg:'Invalid Refresh Token: Refresh Token Not Found'})}
  if(t.revoked){if(toks[active].parent==o.refresh_token){out=active;L('REFRESH '+o.refresh_token+' -> parent of active, returns '+active)}
   else if(Date.now()-t.at<10000){out=active;L('REFRESH '+o.refresh_token+' -> reuse interval, returns '+active)}
   else{revoked=true;L('REFRESH '+o.refresh_token+' -> REUSE DETECTED, FAMILY REVOKED');return J(400,{code:400,error_code:'refresh_token_already_used',msg:'Invalid Refresh Token: Already Used'})}}
  else{t.revoked=true;t.at=Date.now();out=issue(o.refresh_token);L('REFRESH '+o.refresh_token+' -> '+out)}
  const body=sess(out);await new Promise(z=>setTimeout(z,S.delay));if(S.dropRefresh){L('  response dropped');q.socket.destroy();return}
  return J(200,body)}
 if(u.pathname=='/auth/v1/logout'){L('LOGOUT');return J(204,{})}
 if(u.pathname.startsWith('/rest/v1/')){
  let p;try{p=JSON.parse(Buffer.from((q.headers.authorization||'').split('.')[1],'base64url'))}catch{}
  if(!p||p.exp*1000<Date.now()){L('REST 401');return J(401,{code:'PGRST301',message:'JWT expired'})}
  await new Promise(z=>setTimeout(z,S.restDelay));
  const one=(q.headers.accept||'').includes('pgrst.object'),id=(u.searchParams.get('id')||'').replace('eq.','');
  const send=a=>one?J(200,a[0]):J(200,a);const now=new Date().toISOString();
  if(u.pathname.endsWith('documents')){
   if(q.method=='GET')return send(Object.values(docs).filter(x=>{const g=u.searchParams.get('group_id');return(!id||x.id==id)&&(!g||(g=='is.null'?!x.group_id:'eq.'+x.group_id==g))}));
   let o=JSON.parse(d);if(Array.isArray(o))o=o[0];
   if(q.method=='POST'){if(docs[o.id])return J(409,{code:'23505',message:'duplicate'});docs[o.id]={created_at:now,...o};L('CREATE '+o.title);return send([docs[o.id]])}
   docs[id]={...docs[id],...o};L('UPDATE '+o.title+' blocks='+(o.metadata.life_os.blocks.length));return send([docs[id]])}
  if(u.pathname.endsWith('entity_relations')){
   if(q.method=='GET')return send(rels.filter(x=>'eq.'+x.source_id==u.searchParams.get('source_id')));
   let o=JSON.parse(d);if(Array.isArray(o))o=o[0];o={id:crypto.randomUUID(),...o};rels.push(o);return send([o])}}
 if(u.pathname.startsWith('/rest/v1/')){const n=u.pathname.slice(9);
   if(n=='group_members'&&q.method=='GET')return J(200,S.member?[{group_id:'22222222-2222-4222-8222-222222222222',user_id:uid}]:[]);
   if(n=='groups'&&q.method=='GET')return J(200,[{id:'22222222-2222-4222-8222-222222222222',name:'Casa',created_at:'2026-01-01T00:00:00Z',created_by:uid,member_count:[{count:1}]}]);
   if(q.method=='GET')return (q.headers.accept||'').includes('pgrst.object')?J(406,{code:'PGRST116',message:'0 rows'}):J(200,[]);return J(201,[])}
 J(404,{})})}).listen(54399,'127.0.0.1',()=>console.log('up'));
