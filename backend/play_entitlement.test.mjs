import test from 'node:test';
import assert from 'node:assert/strict';
import {checkPlay} from './play_entitlement.js';

const token = 'synthetic-token';
const record = {verified:true, productId:'datewise_premium_monthly', packageName:'com.datewise.ai',
  test:false, expiresAt:2000, subscriptionHash:'a'.repeat(64)};
const service = data => ({fetch:async()=>Response.json({...record,...data})});
test('Play requires independent confirmation and refuses stale and misrouted tokens',async()=>{
  assert.equal((await checkPlay(token,null,1,false)).code,'GUARD_UNAVAILABLE');
  for (const bad of [{verified:false},{productId:'other'},{packageName:'other'},{test:true},{subscriptionHash:''}]) {
    assert.equal((await checkPlay(token,service(bad),1,false)).code,'SUBSCRIPTION_INVALID');
  }
  assert.equal((await checkPlay(token,service({}),2000,false)).code,'SUBSCRIPTION_EXPIRED');
  assert.equal((await checkPlay(token,service({test:true}),1,true)).tx.environment,'Sandbox');
  assert.equal((await checkPlay(token,service({}),1,false)).tx.environment,'Production');
});
