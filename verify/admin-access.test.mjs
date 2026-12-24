import assert from 'node:assert/strict';
import {randomUUID as id} from 'node:crypto';
import {readFile} from 'node:fs/promises';
import {test} from 'node:test';
import {PGlite} from '@electric-sql/pglite';
import {pgcrypto} from '@electric-sql/pglite/contrib/pgcrypto';
import api from '../api/openapi.json' with {type:'json'};
import {hostedFixture} from './hosted-fixture.mjs';

test('QA-105 staff permissions through Worker and database', async t => {
  const db=new PGlite({extensions:{pgcrypto}});
  t.after(()=>db.close());
  await db.exec(`create role anon; create role authenticated; create schema auth;
    create function auth.uid() returns uuid language sql as $$select nullif(current_setting('test.subject'),'')::uuid$$;`);
  for(const file of ['core','supabase-visits','register-store','menu-candidates','visit-calendar','rollout','phase2','photo-pilot','diary-update','review-tags','store-location-candidates','ui-improvements','location-reports']){
    await db.exec(await readFile(new URL('../db/'+file+'.sql',import.meta.url),'utf8'));
  }
  const one=async(q,args=[])=>Object.values((await db.query(q,args)).rows[0])[0];
  const member=nickname=>one('insert into members(nickname,profile_completed) values($1,true) returning id',[nickname]);
  const author=await member('author'),mod=await member('reviewer'),reader=await member('auditor'),user=await member('member');
  await db.query("insert into staff values($1,'moderator'),($2,'moderator'),($3,'auditor')",[author,mod,reader]);
  const store=await one("insert into stores(name,address,origin) values('Cafe','street','admin_observed') returning id");
  const candidate=await one("insert into menu_candidates(store_id,contributor_id,name,price_krw) values($1,$2,'Soup',5000) returning id",[store,author]);
  const photo=id();
  const submission=await one(`insert into store_submissions(author,name,address,lat,lng,photo,digest,request_key)
    values($1,'Tea','Lane',37,127,$2,repeat('c',64),'submission-fixture') returning id`,[author,photo]);
  const menu=await one("insert into menus(store_id,name) values($1,'Tea') returning id",[store]);
  const visit=await one('insert into visits(member_id,store_id,recorded_date,activity_date,paid_krw) values($1,$2,current_date,current_date,654321) returning id',[user,store]);
  const asset=await one("insert into food_assets(member_id,storage_key,sha256) values($1,'private-photo-path',repeat('b',64)) returning id",[user]);
  const review=await one(`insert into reviews(member_id,store_id,visit_id,menu_id,food_asset_id,stars,body,visibility)
    values($1,$2,$3,$4,$5,5,'private-review-body','private') returning id`,[user,store,visit,menu,asset]);
  const report=await one("insert into reports(reporter,entity_type,entity_id,reason,request_key) values($1,'review',$2,'check','report-fixture') returning id",[author,review]);
  const {call}=await hostedFixture(t,()=>db,user,id().replaceAll('-','').repeat(2));
  const decision={approve:true,reason:'reviewed'};
  const dismiss={action:'dismiss',reason:'reviewed',expectedVersion:1};
  const reportPath='reports/'+report+'/actions';
  const menuPath='menus/'+candidate;
  const storePath='store-submissions/'+submission;
  const reads=['pending','reports','appeals','stores','store-locations/'+store,'store-submissions','menus','revisits','location-reports'];
  const writes=[
    ['POST',reportPath,dismiss],
    ['POST','appeals/'+id()+'/actions',{...dismiss,action:'accept'}],
    ['POST',menuPath,decision],
    ['POST','stores/'+store,{action:'close',reason:'reviewed'}],
    ['PUT',storePath,decision],
    ['PUT','revisits/'+visit,decision],
    ['PUT','store-locations/'+store,{version:0,province:'P',district:'D',town:'T',latitude:37,longitude:127,reason:'observed'}],
  ];
  async function admin(actor,status,path,method='GET',data,key=id()){
    const response=await call('admin/'+path,method,data,actor,{'idempotency-key':key});
    assert.equal(response.status,status,method+' '+path+' expected '+status+' got '+response.status);
    assert.match(response.headers.get('cache-control'),/no-store/);
    const result=await response.json();
    if(status>=400){
      assert.deepEqual(Object.keys(result).sort(),['code','message','requestId']);
      assert.match(result.requestId,/^[0-9a-f-]{36}$/);
    }
    return result;
  }

  await t.test('all documented staff routes enforce membership and read-only roles',async()=>{
    const routes=Object.entries(api.paths).filter(([path])=>path.startsWith('/admin/'))
      .flatMap(([path,ops])=>Object.keys(ops).map(m=>m.toUpperCase()+' '+path.slice(7).replace(/\{\w+\}/g,':id')));
    const tested=[...reads.map(path=>'GET '+path),...writes.map(([m,path])=>m+' '+path)];
    assert.deepEqual(tested.map(s=>s.replace(/[a-f0-9-]{36}/g,':id')).sort(),routes.sort());
    for(const path of reads){
      await admin(null,401,path);
      await admin(user,403,path);
      await admin(reader,['menus','revisits','location-reports'].includes(path)?403:200,path);
      await admin(mod,200,path);
    }
    for(const [method,path,body] of writes){
      for(const actor of [null,user,reader]) await admin(actor,actor?403:401,path,method,body);
    }
  });

  await t.test('private review text, payments, reporter and evidence stay out of audit views',async()=>{
    for(const actor of [mod,reader]){
      const queue=await admin(actor,200,'reports');
      assert.equal(queue.items[0].content,null);
      for(const value of [author,user,asset,visit,'654321','private-review-body','private-photo-path']){
        assert.ok(!JSON.stringify(queue).includes(value));
      }
      assert.equal((await call('visits/'+visit,'GET',undefined,actor)).status,404);
    }
    assert.deepEqual((await admin(reader,200,'store-submissions')).items,[]);
    assert.equal((await admin(mod,200,'store-submissions')).items[0].evidenceUploadId,photo);
  });

  await t.test('self-approval is forbidden and replay cannot duplicate or reverse a decision',async()=>{
    for(const [queue,path,method] of [['menus',menuPath,'POST'],['store-submissions',storePath,'PUT']]){
      assert.deepEqual((await admin(author,200,queue)).items,[]);
      await admin(author,403,path,method,decision);
      const key=id();
      const result=await admin(mod,200,path,method,decision,key);
      assert.deepEqual(await admin(mod,200,path,method,decision,key),result);
      await admin(mod,409,path,method,{...decision,approve:false},id());
    }
    const history=(await admin(reader,200,'store-submissions')).items[0];
    assert.equal(history.status,'accepted');
    for(const field of ['evidenceUploadId','lat','lng','author']) assert.ok(!(field in history));
    assert.equal(await one('select count(*)::int from menu_decisions where candidate_id=$1',[candidate]),1);
  });

  await t.test('role changes take effect before replay and leave one audit entry',async()=>{
    const key=id();
    const decide=status=>admin(mod,status,reportPath,'POST',dismiss,key);
    assert.deepEqual(await decide(200),await decide(200));
    await admin(mod,409,reportPath,'POST',dismiss);
    await db.query("update staff set role='auditor' where member_id=$1",[mod]);
    await decide(403);
    await admin(mod,403,menuPath,'POST',decision);
    const closed=(await admin(mod,200,'reports?status=closed')).items[0];
    assert.equal(closed.history.length,1);
    assert.equal(closed.history[0].reason,dismiss.reason);
    await db.query('delete from staff where member_id=$1',[mod]);
    for(const path of reads) await admin(mod,403,path);
    await decide(403);
    assert.equal(await one('select count(*)::int from admin_audit where report_id=$1',[report]),1);
    assert.equal((await (await call('me','GET',undefined,mod)).json()).moderationRole??null,null);
  });
});
