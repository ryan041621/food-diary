// Run only on a private temporary cluster. No external connection string is accepted.
import {mkdtemp,readFile,rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {createRequire} from 'node:module';
import {execFileSync} from 'node:child_process';
import {createHmac,randomUUID} from 'node:crypto';
import assert from 'node:assert/strict';
import {pendingSql} from './pending_sql.mjs';

const {Client}=createRequire(import.meta.url)('pg');
const root=await mkdtemp(join(tmpdir(),'food-diary-test-'));
const data=join(root,'data');
const clients=[];
const run=(file,args)=>execFileSync(join(process.env.PG_BIN||'',file),args,{
  cwd:root,env:{PATH:process.env.PATH,LANG:'C',HOME:root},encoding:'utf8',timeout:30000});
const one=async(client,sql,args=[])=>Object.values((await client.query(sql,args)).rows[0])[0];
let started=false;
try {
  run('initdb',['-D',data,'-U','postgres','-A','trust','--no-locale','--encoding=UTF8']);
  run('pg_ctl',['-D',data,'-l',join(root,'server.log'),'-o',"-c listen_addresses='' -k . -c unix_socket_permissions=0700",'-w','start']);
  started=true;
  for(let i=0;i<9;i++){
    const c=new Client({host:data,port:5432,database:'postgres',user:'postgres',ssl:false,
      connectionTimeoutMillis:5000,statement_timeout:15000});
    await c.connect();
    clients.push(c);
  }
  const [admin,...sessions]=clients;
  assert.equal(new Set(await Promise.all(clients.map(c=>one(c,'select pg_backend_pid()')))).size,9);
  await admin.query(`create role anon; create role authenticated; create schema auth;
    create function auth.uid() returns uuid language sql as $$select nullif(current_setting('test.subject'),'')::uuid$$;`);
  await admin.query(await readFile(new URL('../db/core.sql',import.meta.url),'utf8'));
  await admin.query(await pendingSql());
  await admin.query(await pendingSql());
  const actor=await one(admin,"insert into members(nickname,profile_completed) values('owner',true) returning id");
  const store=await one(admin,"insert into stores(name,address,origin) values('Cafe','Road','admin_observed') returning id");
  const menu=await one(admin,"insert into menus(store_id,name) values($1,'Tea') returning id",[store]);
  const secret='7'.repeat(64);
  await admin.query("insert into photo_signing(secret) values($1)",[secret]);
  await Promise.all(sessions.map(async c=>{
    await c.query('set role authenticated');
    await one(c,"select set_config('test.subject',$1,false)",[actor]);
  }));
  const reserve=c=>one(c,'select public.food_diary_reserve_naver($1)',[secret]);
  assert.equal(await reserve(sessions[0]),'disabled');
  await admin.query("insert into naver_budget(secret_hash,daily_limit) values(sha256(convert_to($1,'UTF8')),3)",[secret]);
  assert.equal(await one(sessions[0],"select public.food_diary_reserve_naver(repeat('a',64))"),'disabled');
  const reservations=await Promise.all(sessions.map(reserve));
  assert.equal(reservations.filter(s=>s==='reserved').length,3);
  assert.equal(reservations.filter(s=>s==='limited').length,5);
  await admin.query('update naver_budget set usage_day=usage_day-1');
  assert.equal(await reserve(sessions[0]),'reserved');
  assert.equal(await one(admin,'select used from naver_budget'),1);
  console.log('PASS · Naver quota · 8 requests · 3 reservations · KST rollover');
  const visit=(c,key=randomUUID(),amount=3000)=>one(c,"select public.food_diary_create_visit($1,(now() at time zone 'Asia/Seoul')::date,$2,$3)",[store,amount,key]);
  const review=(c,id,photo=randomUUID())=>{
    const hash=photo.replaceAll('-','').repeat(2);
    const proof=createHmac('sha256',secret).update([actor,photo,hash].join(':')).digest('hex');
    return one(c,"select public.food_diary_save_review($1,$2,$3,$4,$5,4,'test','private',$6)",[id,menu,photo,hash,proof,photo]);
  };
  const key=randomUUID(),photo=randomUUID();
  const retry=await Promise.all(sessions.map(c=>visit(c,key)));
  assert.equal(new Set(retry.map(r=>r.id)).size,1);
  const first=retry[0].id;
  await assert.rejects(visit(sessions[0],key,4000),{code:'PT409'});
  const results=await Promise.all(sessions.map(c=>review(c,first,photo)));
  assert.ok(results.every(r=>r.id===results[0].id && r.xpGranted===40));
  assert.equal(await one(admin,'select count(*)::int from reviews'),1);
  assert.equal(await one(admin,'select sum(paid_krw)::int from visits'),3000);
  const extra=await Promise.all(sessions.map(c=>review(c,first)));
  assert.ok(extra.every(r=>r.xpGranted===0));
  const visits=await Promise.all(sessions.map(c=>visit(c)));
  const awards=await Promise.all(sessions.map((c,i)=>review(c,visits[i].id)));
  assert.equal(awards.filter(x=>x.xpGranted===40).length,4);
  assert.equal(awards.filter(x=>x.xpStatus==='daily_limit').length,4);
  const progress=await one(sessions[0],'select public.food_diary_progress()');
  assert.equal(progress.todaySlotsUsed,5);
  assert.equal(progress.xp,210);
  assert.equal(await one(admin,'select count(*)::int from reviews'),17);
  assert.equal(await one(admin,'select count(*)::int from record_mission_credits'),1);
  console.log('PASS · 8 parallel sessions · 9 visits · 17 reviews · 5 slots · 210 XP');

  // Independent approval transactions compete for the same five daily slots.
  await Promise.all(sessions.map(async(c,i)=>{
    await c.query('reset role');
    const id=await one(c,'insert into food_diary.menu_candidates(store_id,contributor_id,name) values($1,$2,$3) returning id',[store,actor,'menu'+i]);
    await one(c,'select food_diary.review_menu_candidate($1,true)',[id]);
    await c.query('set role authenticated');
  }));
  assert.equal((await one(sessions[0],'select public.food_diary_progress()')).contributionXp,50);
  console.log('PASS · 8 menu approvals · 5 contribution credits');

  // An in-flight transaction must not reopen a withdrawn profile after commit.
  const [closer,stale]=sessions;
  const session=sid=>one(closer,"select set_config('request.jwt.claims',$1,false)",
    [JSON.stringify({session_id:sid,amr:[{method:'password',timestamp:Math.floor(Date.now()/1000)}]})]);
  await session('before');
  const {challenge}=await one(closer,'select public.food_diary_begin_withdrawal()');
  await session('after');
  await closer.query('begin');
  await one(closer,'select public.food_diary_withdraw($1)',[challenge]);
  const blocked=assert.rejects(one(stale,"select public.food_diary_put_profile('again',null,null,null)"),{code:'PT401'});
  for(let i=0;i<100;i++){
    if(await one(admin,'select cardinality(pg_blocking_pids($1))>0',[stale.processID])) break;
    if(i===99) throw Error('Concurrent writer did not wait for withdrawal');
    await new Promise(resolve=>setTimeout(resolve,10));
  }
  await closer.query('commit');
  await blocked;
  assert.equal(await one(admin,'select count(*)::int from visits'),0);
  assert.equal(await one(admin,'select count(*)::int from contribution_credits'),0);
  console.log('PASS · stale profile update blocked across withdrawal commit');
} finally {
  await Promise.allSettled(clients.map(c=>c.end()));
  if(started) run('pg_ctl',['-D',data,'-m','fast','-w','stop']);
  await rm(root,{recursive:true,force:true});
}
