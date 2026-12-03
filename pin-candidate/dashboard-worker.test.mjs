import test from 'node:test';
import assert from 'node:assert/strict';
import worker from './dashboard-worker.mjs';
test('dashboard bundle serves isolated login and fails closed',async()=>{
 const root=await worker.fetch(new Request('https://candidate.test/'),{});
 assert.equal(root.status,200);assert.match(root.headers.get('content-security-policy'),/frame-ancestors 'none'/);
 const html=await root.text();assert.match(html,/Ứng viên pilot/);assert.match(html,/Kích hoạt \/ đổi PIN/);assert.ok(!html.includes('sb_secret_'));
 const req=new Request('https://candidate.test/api/login',{method:'POST',headers:{Origin:'https://candidate.test','Content-Type':'application/json'},body:'{}'});
 assert.equal((await worker.fetch(req,{SITE_ORIGIN:'https://candidate.test'})).status,503);
});
