const hex=b=>Array.from(new Uint8Array(b),n=>n.toString(16).padStart(2,'0')).join('');
const hash=async s=>hex(await crypto.subtle.digest('SHA-256',new TextEncoder().encode(s)));
const token=()=>hex(crypto.getRandomValues(new Uint8Array(32)));

export default {async fetch(req,env){
 const origin=req.headers.get('Origin'),allowed=Boolean(env.SITE_ORIGIN)&&origin===env.SITE_ORIGIN;
 const path=new URL(req.url).pathname;
 if(req.method==='GET'&&path==='/'&&env.ASSETS)return env.ASSETS.fetch(req);
 const headers={'Content-Type':'application/json','Cache-Control':'no-store','Vary':'Origin','X-Content-Type-Options':'nosniff'};
 if(allowed)Object.assign(headers,{'Access-Control-Allow-Origin':origin,'Access-Control-Allow-Methods':'POST, OPTIONS','Access-Control-Allow-Headers':'Content-Type, Authorization'});
 const out=(status,obj)=>new Response(JSON.stringify(obj),{status,headers});
 if(!allowed)return out(403,{ok:false});
 if(req.method==='OPTIONS')return new Response(null,{status:204,headers});
 if(req.method!=='POST')return out(405,{ok:false});
 if(!['/api/login','/api/enroll','/api/tasks','/api/action','/api/logout'].includes(path))return out(404,{ok:false});
 if(!env.SUPABASE_SERVER_KEY||!env.LOGIN_LIMITER){console.warn('TW_PIN_CONFIG_MISSING',{keyPresent:Boolean(env.SUPABASE_SERVER_KEY),limiterPresent:Boolean(env.LOGIN_LIMITER)});return out(503,{ok:false});}
 async function rpc(name,body){
  let r; try {r=await fetch('https://fswvvriiqgkshkpqnahb.supabase.co/rest/v1/rpc/'+name,{method:'POST',headers:{apikey:env.SUPABASE_SERVER_KEY,'Content-Type':'application/json'},body:JSON.stringify(body),redirect:'manual'});}catch(e){const kind=e?.name==='TypeError'?'TYPE_ERROR':e?.name==='AbortError'?'ABORT':'OTHER';console.warn('TW_PIN_RPC_TRANSPORT',kind);throw Object.assign(new Error('RPC_TRANSPORT'),{status:503});}
  if(r.status>=300&&r.status<400){console.warn('TW_PIN_RPC_REDIRECT',r.status);throw Object.assign(new Error('RPC_REDIRECT_BLOCKED'),{status:503});}
  if(!r.ok){console.warn('TW_PIN_RPC_STATUS',r.status);}
  if(!r.ok)throw Object.assign(new Error('RPC_FAILED'),{status:r.status===401||r.status===403?403:r.status>=500?503:409});
  return r.json();
 }
 try{
  if(!req.headers.get('Content-Type')?.startsWith('application/json'))return out(415,{ok:false});
  const reader=req.body?.getReader(); if(!reader)return out(400,{ok:false});
  let bytes=0, chunks=[];for(;;){const x=await reader.read();if(x.done)break;bytes+=x.value.length;if(bytes>8192){await reader.cancel();return out(413,{ok:false});}chunks.push(x.value);}
  const body=JSON.parse(await new Response(new Blob(chunks)).text());if(!body||typeof body!=='object'||Array.isArray(body))return out(400,{ok:false});
  if(path==='/api/login'||path==='/api/enroll'){
   const ip=req.headers.get('CF-Connecting-IP');if(!ip)return out(403,{ok:false});
   const lim=await env.LOGIN_LIMITER.limit({key:ip});if(!lim.success)return out(429,{ok:false});
   if(path==='/api/enroll'){
    if(typeof body.code!=='string'||!/^[a-f0-9]{64}$/.test(body.code)||typeof body.pin!=='string'||!/^[0-9]{6,12}$/.test(body.pin))return out(400,{ok:false});
    const ok=await rpc('tw_pin_enroll',{p_code_hash:await hash(body.code),p_pin:body.pin});
    return ok===true?out(200,{ok:true}):out(403,{ok:false});
   }
   if(typeof body.username!=='string'||body.username.length>80||typeof body.pin!=='string'||!/^[0-9]{6,12}$/.test(body.pin))return out(401,{ok:false});
   const t=token();const ok=await rpc('tw_pin_login',{p_username:body.username.trim(),p_pin:body.pin,p_token_hash:await hash(t)});
   return ok===true?out(200,{ok:true,token:t}):out(401,{ok:false});
  }
  const auth=req.headers.get('Authorization')||'';if(!/^Bearer [a-f0-9]{64}$/.test(auth))return out(401,{ok:false});
  const p_token_hash=await hash(auth.slice(7));
  if(path==='/api/tasks'){const data=await rpc('tw_pin_tasks',{p_token_hash});return Array.isArray(data)?out(200,{ok:true,data}):out(502,{ok:false});}
  if(path==='/api/logout')return out(200,{ok:(await rpc('tw_pin_logout',{p_token_hash}))===true});
  if(typeof body.id!=='string'||!/^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/i.test(body.id)||typeof body.status!=='string'||!(body.expected_note===null||typeof body.expected_note==='string')||typeof body.note!=='string'||body.note.length>1000||!['ACCEPT','REJECT','COMPLETE','NOTE'].includes(body.action))return out(400,{ok:false});
  const data=await rpc('tw_pin_action',{p_token_hash,p_id:body.id,p_expected_status:body.status,p_expected_note:body.expected_note,p_action:body.action,p_note:body.note});
  return Array.isArray(data)&&data.length===1&&data[0].id===body.id?out(200,{ok:true,data}):out(502,{ok:false});
 }catch(e){if(!(e instanceof SyntaxError)&&!e.status)console.warn('TW_PIN_RUNTIME_FAILURE');return out(e instanceof SyntaxError?400:e.status||503,{ok:false});}
}};
