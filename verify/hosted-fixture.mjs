import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {Miniflare} from 'miniflare';

// Each test uses one serial, in-memory DB. Resolve it at request time so a
// restore can replace the instance. No requests go to an external service.
export async function hostedFixture(t,database,defaultUser,token) {
  const file=name=>readFile(new URL('../'+name,import.meta.url),'utf8');
  const one=async(q,p=[])=>Object.values((await database().query(q,p)).rows[0])[0];
  const worker=new Miniflare({
    compatibilityDate:'2026-07-30',
    modules:await Promise.all(['supabase.mjs','food-photos.mjs','naver.mjs','public-restaurants.mjs','photo-cleanup.mjs','visit-check.html'].map(async path =>
      ({path,type:path.endsWith('.html')?'Text':'ESModule',contents:await file('worker/'+path)}))),
    bindings:{DIARY_PILOT_TOKEN:token,SUPABASE_URL:'https://project.example',SUPABASE_PUBLISHABLE_KEY:'sb_publishable_test'},
    outboundService:async req=>{
      const actor=req.headers.get('authorization')?.slice(7)??'';
      if(req.url.endsWith('/auth/v1/user'))return Response.json({id:actor});
      const name=new URL(req.url).pathname.split('/').at(-1);
      assert.match(name,/^food_diary_[a-z_]+$/);
      const data=await req.json();
      for(const key of Object.keys(data)) assert.match(key,/^[a-z_]+$/);
      const args=Object.keys(data).map((k,i)=>k+'=> $'+(i+1));
      const vals=Object.entries(data).map(([k,v])=>['patch_input','boards_input'].includes(k)?JSON.stringify(v):v);
      await database().exec(actor?'set role authenticated':'set role anon');
      try{
        await one("select set_config('test.subject',$1,false)",[actor]);
        await one("select set_config('request.headers',$1,false)",[JSON.stringify({'x-diary-pilot':req.headers.get('x-diary-pilot')})]);
        return Response.json((await one('select public.'+name+'('+args.join(',')+')',vals))??null);
      }catch(e){
        if(!e.code?.startsWith('PT') && e.code!=='42883')console.error(name,e.code);
        return new Response(null,{status:e.code?.startsWith('PT')?Number(e.code.slice(2)):500});
      }finally{await database().exec('reset role');}
    }
  });
  t.after(()=>worker.dispose());
  const call=(path,method='GET',data,user=defaultUser,headers={})=>worker.dispatchFetch('http://localhost/v1/'+path,{
    method,body:Buffer.isBuffer(data)?data:JSON.stringify(data),headers:{
      ...(user?{authorization:'Bearer '+user}:{}),'content-type':Buffer.isBuffer(data)?'image/png':'application/json',
      'idempotency-key':crypto.randomUUID(),...headers}});
  return {worker,call};
}
