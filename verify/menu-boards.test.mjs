import {createHmac} from 'node:crypto';
import {pgcrypto} from '@electric-sql/pglite/contrib/pgcrypto';
import {pendingSql} from '../scripts/pending_sql.mjs';
import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {PGlite} from '@electric-sql/pglite';

test("private multi-page boards, independent decisions and weekly contribution XP", async t => {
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
  const author=await member('author'),mod=await member('mod'),viewer=await member('viewer');
  const subject=id=>one("select set_config('test.subject',$1,false)",[id]);
  const store=await one("insert into stores(name,address,origin) values('Cafe','street','admin_observed') returning id");
  const secret='a'.repeat(64);
  await db.query('insert into photo_signing(secret) values($1)',[secret]);
  await db.query("insert into staff values($1,'moderator'),($2,'moderator')",[mod,author]);
  await db.exec('set role authenticated');
  const board=()=>{
    const id=crypto.randomUUID(),hash_input=crypto.randomUUID().replaceAll('-','').repeat(2);
    return {id,hash_input,proof_input:createHmac('sha256',secret).update(['menu',author,id,hash_input].join(':')).digest('hex')};
  };
  const pages=[board(),board()],key=crypto.randomUUID();
  const submit=(images=pages,name='Rice',request=key)=>one('select public.food_diary_submit_board($1,$2,4500,$3,$4)',[store,name,JSON.stringify(images),request]);
  const read=()=>one('select public.food_diary_board_owner($1)',[pages[0].id]);
  const queue=()=>one('select public.food_diary_menu_queue()');
  const decide=(id,yes,k=id)=>one("select public.food_diary_decide_menu($1,$2,'checked',$3)",[id,yes,k]);
  const progress=()=>one('select public.food_diary_progress()');
  await subject(viewer);
  await assert.rejects(submit(),{code:'PT403'});
  await assert.rejects(queue(),{code:'PT403'});
  await subject(author);
  await assert.rejects(submit([...pages,pages[0]]),{code:'PT400'});
  await assert.rejects(submit(Array.from({length:7},board)),{code:'PT400'});
  const result=await submit();
  assert.deepEqual(await submit(),result);
  await assert.rejects(submit([...pages].reverse()),{code:'PT409'});
  await assert.rejects(submit(pages,'Other',crypto.randomUUID()),{code:'PT409'});
  assert.equal(await read(),author);
  assert.equal((await queue()).items.length,0);
  await assert.rejects(decide(result.id,true),{code:'PT403'});
  assert.equal((await progress()).xp,0);
  await subject(viewer);
  assert.equal(await read(),null);
  await assert.rejects(decide(result.id,true),{code:'PT403'});
  await subject(mod);
  assert.equal(await read(),author);
  assert.deepEqual((await queue()).items[0].boardIds,pages.map(p=>p.id));
  assert.equal((await decide(result.id,true)).status,'accepted');
  assert.equal((await decide(result.id,true)).status,'accepted');
  await assert.rejects(decide(result.id,false),{code:'PT409'});
  assert.equal(await read(),null);
  await subject(author);
  assert.equal((await submit()).status,'accepted');
  assert.equal(await read(),author);
  for(const approve of [true,false]){
    const item=await submit([board()],String(approve),crypto.randomUUID());
    await subject(mod);
    await assert.rejects(decide(item.id,approve,result.id),{code:'PT409'});
    await decide(item.id,approve);
    await subject(author);
  }
  assert.equal((await progress()).xp,50);
  assert.deepEqual((await progress()).badges,['메뉴판 기여자']);
  const catalog=await one('select public.food_diary_store_menus($1)',[store]);
  assert.equal(catalog.menus.length,2);
  assert.equal(catalog.menus[0].prices.length,1);
  await db.exec('reset role');
  assert.equal(await one('select count(*)::int from menu_decisions where moderator_id=$1 and reason is not null',[mod]),3);
});
