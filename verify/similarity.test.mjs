import {createHmac} from 'node:crypto';
import {pgcrypto} from '@electric-sql/pglite/contrib/pgcrypto';
import {pendingSql} from '../scripts/pending_sql.mjs';
import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {PGlite} from '@electric-sql/pglite';

test("signed patterns suggest only eligible public pairs without changing rewards", async t => {
  const db = new PGlite({extensions:{pgcrypto}});
  t.after(() => db.close());
  await db.exec(`create role anon; create role authenticated; create schema auth;
    create function auth.uid() returns uuid language sql as $$select nullif(current_setting('test.subject'),'')::uuid$$;`);
  for (const name of ['core','supabase-visits','register-store','menu-candidates','visit-calendar']) {
    await db.exec(await readFile(new URL('../db/'+name+'.sql',import.meta.url),'utf8'));
  }
  await db.exec(await pendingSql());
  const one=async(sql,args=[])=>Object.values((await db.query(sql,args)).rows[0])[0];
  const member=name=>one('insert into members(nickname,profile_completed) values($1,true) returning id',[name]);
  const actor=await member('Owner'),mod=await member('Mod'),audit=await member('Audit'),other=await member('Other');
  const store=await one("insert into stores(name,address,origin) values('Cafe','Street','admin_observed') returning id");
  const menu=await one("insert into menus(store_id,name) values($1,'Tea') returning id",[store]);
  await db.query("insert into staff values($1,'moderator'),($2,'auditor')",[mod,audit]);
  const secret='f'.repeat(64),pattern='10'.repeat(32);
  await db.query('insert into photo_signing(secret) values($1)',[secret]);
  const session=id=>one("select set_config('test.subject',$1,false)",[id]);
  const visit=async()=> (await one("select public.food_diary_create_visit($1,current_date,null,$2)",[store,crypto.randomUUID()])).id;
  const save=async(user,visitId,bits,expected=bits)=>{
    const photo=crypto.randomUUID(),hash=crypto.randomUUID().replaceAll('-','').repeat(2);
    const signature=createHmac('sha256',secret).update([user,photo,hash,expected].join(':')).digest('hex');
    return one("select public.food_diary_save_review($1,$2,$3,$4,$5,4,'nice','public',$6)",
      [visitId,menu,photo,hash,bits+':'+signature,photo]);
  };
  const compare=async()=> (await one("select public.food_diary_admin_reports('pending',null)")).items[0].photoComparison;
  const progress=()=>one('select public.food_diary_progress()');
  await db.exec('set role authenticated');
  await session(actor);
  const v=await visit();
  await assert.rejects(save(actor,v,pattern,'0'.repeat(64)),{code:'PT403'});
  const original=await save(actor,v,pattern);
  assert.equal(original.xpGranted,40);
  await save(actor,v,pattern);
  await save(actor,await visit(),'01010'+pattern.slice(5));
  await session(other);
  await save(other,await visit(),pattern);
  await one("select public.food_diary_report('review',$1,'photo',$2)",[original.id,crypto.randomUUID()]);
  await assert.rejects(compare(),{code:'PT403'});
  await session(mod);
  assert.equal(await compare(),null);
  await session(actor);
  const pair=await save(actor,await visit(),'0101'+pattern.slice(4));
  assert.equal(pair.xpGranted,40);
  const before=await progress();
  await session(audit);
  assert.equal(await compare(),null);
  await session(mod);
  assert.deepEqual(await compare(),{reported:original.id,candidate:pair.id,distance:4});
  await one('select public.food_diary_block($1,true)',[actor]);
  assert.equal(await compare(),null);
  await one('select public.food_diary_block($1,false)',[actor]);
  await session(actor);
  assert.deepEqual(await progress(),before);
  for(const action of ['private','public','delete']){
    await session(actor);
    await one('select public.food_diary_change_review($1,$2)',[pair.id,action]);
    await session(mod);
    assert.equal((await compare())?.candidate??null,action==='public'?pair.id:null);
  }
});
