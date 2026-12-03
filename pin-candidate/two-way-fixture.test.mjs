import test from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import fs from 'node:fs';
import {webcrypto} from 'node:crypto';
import gateway from './gateway.mjs';
if(!globalThis.crypto)globalThis.crypto=webcrypto;
const gasPath=process.env.TW_GAS_FIXTURE_SOURCE;
test('isolated same-record callback replay; outbound pilot gap explicitly measured',{skip:!gasPath},async()=>{
 const id='11111111-1111-4111-8111-111111111111',uid='22222222-2222-4222-8222-222222222222',chat='900000001';
 const row={id,assignee_user_id:uid,status:'PENDING',reply_note:null,content:'SYNTHETIC FIXTURE'};
 const props=new Map(),telegram=[],writes=[];
 const ctx=vm.createContext({
  PropertiesService:{getScriptProperties:()=>({getProperty:k=>props.get(k)||null,setProperty:(k,v)=>props.set(k,v),deleteProperty:k=>props.delete(k)})},
  LockService:{getScriptLock:()=>({tryLock:()=>true,releaseLock(){}})}
 });
 vm.runInContext(fs.readFileSync(gasPath,'utf8'),ctx);
 ctx.supabaseGetRows_=(table,query)=>table==='team_users'&&query.includes(chat)?[{id:uid,telegram_chat_id:chat}]:table==='team_tasks'&&query.includes(id)?[{...row}]:[];
 ctx.supabasePatchRow_=(table,query,patch)=>{assert.equal(table,'team_tasks');assert.ok(query.includes(id)&&query.includes(uid)&&query.includes('status=eq.'+row.status));Object.assign(row,patch);writes.push('TG');return {...row};};
 ctx.telegramRequest_=(method,payload)=>{telegram.push({method,payload});return {ok:true};};
 const origin='https://fixture.invalid',env={SITE_ORIGIN:origin,SUPABASE_SERVER_KEY:'fixture-only',LOGIN_LIMITER:{limit:async()=>({success:true})}};
 const originalFetch=globalThis.fetch;
 globalThis.fetch=async(url,init)=>{
  const body=JSON.parse(init.body);
  if(url.endsWith('tw_pin_action')){assert.equal(body.p_id,id);assert.equal(body.p_expected_status,row.status);assert.equal(body.p_expected_note,row.reply_note);assert.equal(body.p_action,'ACCEPT');row.status='IN_PROGRESS';row.reply_note='[Cloud] ACCEPT';writes.push('INDEX');return Response.json([{id,status:row.status,reply_note:row.reply_note}]);}
  if(url.endsWith('tw_pin_tasks'))return Response.json([{...row}]);
  throw new Error('Unexpected external route');
 };
 const call=(route,body)=>gateway.fetch(new Request(origin+'/api/'+route,{method:'POST',headers:{Origin:origin,'Content-Type':'application/json',Authorization:'Bearer '+'a'.repeat(64)},body:JSON.stringify(body)}),env);
 try {
  const action=await call('action',{id,status:'PENDING',expected_note:null,action:'ACCEPT',note:''});assert.equal(action.status,200);assert.equal(row.status,'IN_PROGRESS');
  assert.equal(telegram.length,0); // Known missing outbound integration; not a passing E2E claim.
  const update={update_id:123456,callback_query:{id:'fixture',from:{id:chat},data:'TASK_COMPLETE:'+id,message:{message_id:1,chat:{id:chat,type:'private'}}}};
  assert.equal(ctx.processTelegramUpdateOnce_(update).ok,true);assert.equal(row.status,'WAITING_REVIEW');
  const after=await (await call('tasks',{})).json();assert.equal(after.data.length,1);assert.equal(after.data[0].id,id);assert.equal(after.data[0].status,'WAITING_REVIEW');
  const telegramCount=telegram.length;
  assert.equal(ctx.processTelegramUpdateOnce_(update).duplicate,true);assert.equal(telegram.length,telegramCount);assert.deepEqual(writes,['INDEX','TG']);
  console.log(JSON.stringify({scope:'OFFLINE_MOCKS_RECOVERED_GAS',indexToTelegram:'FAIL_MISSING_OUTBOUND_ROUTE',telegramToIndex:'PASS_SIMULATED',duplicateReplay:'PASS_SIMULATED',rowCount:after.data.length,writes:writes.length}));
 } finally {globalThis.fetch=originalFetch;}
});
