import test from 'node:test';
import assert from 'node:assert/strict';
import gateway from './gateway.mjs';
import {webcrypto} from 'node:crypto';
if(!globalThis.crypto)globalThis.crypto=webcrypto;
const origin='https://nem09999.github.io', bearer='a'.repeat(64);
const env={SITE_ORIGIN:origin,SUPABASE_SERVER_KEY:'fixture-not-real',LOGIN_LIMITER:{limit:async()=>({success:true})}};
function req(path,body={},headers={}){return new Request('https://example.test/api/'+path,{method:'POST',headers:{Origin:origin,'Content-Type':'application/json','CF-Connecting-IP':'192.0.2.1',...headers},body:JSON.stringify(body)});}
test('gateway authorization and request protocol',async()=>{
 let calls=[];globalThis.fetch=async(url,init)=>{calls.push({url,body:JSON.parse(init.body)});return Response.json(url.endsWith('login')?true:[]);};
 assert.equal((await gateway.fetch(req('login',{username:'x',pin:'123456'},{Origin:'https://evil.example'}),env)).status,403);
 assert.equal((await gateway.fetch(req('tasks'),env)).status,401);
 assert.equal((await gateway.fetch(req('login',{username:'x',pin:'1234'}),env)).status,401);
 assert.equal(calls.length,0);
 const r=await gateway.fetch(req('login',{username:'x',pin:'123456'}),env);assert.equal(r.status,200);
 const b=await r.json();assert.match(b.token,/^[a-f0-9]{64}$/);assert.notEqual(calls[0].body.p_token_hash,b.token);
 assert.equal((await gateway.fetch(req('tasks',{}, {Authorization:'Bearer '+bearer}),env)).status,200);
 assert.equal((await gateway.fetch(req('action',{id:'123',action:'ACCEPT'},{Authorization:'Bearer '+bearer}),env)).status,400);
 assert.equal((await gateway.fetch(req('login',{username:'x',pin:'123456'}),{...env,LOGIN_LIMITER:{limit:async()=>({success:false})}})).status,429);
 assert.equal((await gateway.fetch(req('login',{username:'x',pin:'123456'}),{SITE_ORIGIN:origin})).status,503);
 assert.equal((await gateway.fetch(req('action',{id:'12345678-1234-1234-1234-123456789012',status:'PENDING',expected_note:null,note:'',action:'ACCEPT'},{Authorization:'Bearer '+bearer}),env)).status,502);
});
test('one-time enrollment gateway hashes code and rejects invalid requests',async()=>{
 let called;globalThis.fetch=async(url,init)=>{called={url,body:JSON.parse(init.body)};return Response.json(true);};
 const code='b'.repeat(64);
 assert.equal((await gateway.fetch(req('enroll',{code:'bad',pin:'528193'}),env)).status,400);
 assert.equal((await gateway.fetch(req('enroll',{code,pin:'1234'}),env)).status,400);
 assert.equal((await gateway.fetch(req('enroll',{code,pin:'528193'}),env)).status,200);
 assert.match(called.url,/tw_pin_enroll$/);assert.notEqual(called.body.p_code_hash,code);
 assert.equal((await gateway.fetch(req('enroll',{code,pin:'528193'}),{...env,LOGIN_LIMITER:{limit:async()=>({success:false})}})).status,429);
});

test('upstream redirect is never followed and transport errors are masked',async()=>{
 let calls=0;globalThis.fetch=async(url,init)=>{calls++;assert.equal(init.redirect,'manual');return new Response(null,{status:302,headers:{Location:'https://untrusted.example/'}});};
 const r=await gateway.fetch(req('tasks',{}, {Authorization:'Bearer '+bearer}),env);
 assert.equal(r.status,503);assert.equal(calls,1);assert.deepEqual(await r.json(),{ok:false});
 globalThis.fetch=async()=>{throw new TypeError('fixture sensitive details');};
 assert.equal((await gateway.fetch(req('tasks',{}, {Authorization:'Bearer '+bearer}),env)).status,503);
 globalThis.fetch=async()=>new Response(null,{status:403});
 assert.equal((await gateway.fetch(req('tasks',{}, {Authorization:'Bearer '+bearer}),env)).status,403);
});
