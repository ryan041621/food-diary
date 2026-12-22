// One bounded page per scheduled run. Never log keys, credentials or bodies.
const uuid='[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}';
const objectKey=new RegExp('^(food|receipt|menu|store)/'+uuid+'/'+uuid+'[.]png$');

export async function cleanPhotos(env, now=Date.now(), send=fetch) {
  const mode=env.PHOTO_CLEANUP_MODE;
  if (!['preview','erase'].includes(mode)) return {enabled:false};
  const days=Number(env.PHOTO_CLEANUP_DAYS);
  const bucket=env.FOOD_PHOTOS;
  if (!Number.isInteger(days) || days<1 || days>3650 || !bucket ||
      !/^[a-f0-9]{64}$/.test(env.PHOTO_SIGNING_KEY??'') ||
      !env.SUPABASE_PUBLISHABLE_KEY?.startsWith('sb_publishable_')) throw Error('Cleanup configuration invalid');
  const project=new URL(env.SUPABASE_URL);
  if(project.protocol!=='https:' || !project.hostname.endsWith('.supabase.co')) throw Error('Invalid project');
  const stateKey='_maintenance/photos-v1-'+mode;
  const cursor=await (await bucket.get(stateKey))?.text();
  const page=await bucket.list({limit:100,...(cursor?{cursor}:{})});
  const keys=page.objects.filter(o=>objectKey.test(o.key) && o.uploaded.getTime()<now-days*86400000).map(o=>o.key);
  let eligible=[];
  if(keys.length){
    const batch_input=JSON.stringify({at:Math.floor(now/1000),mode,days,keys});
    const encode=value=>new TextEncoder().encode(value);
    const key=await crypto.subtle.importKey('raw',encode(env.PHOTO_SIGNING_KEY),{name:'HMAC',hash:'SHA-256'},false,['sign']);
    const sig=await crypto.subtle.sign('HMAC',key,encode('cleanup:v1:'+batch_input));
    const proof_input=Array.from(new Uint8Array(sig),b=>b.toString(16).padStart(2,'0')).join('');
    // Workers supports manual redirects. Reject 3xx below without forwarding the signed batch.
    const response=await send(new URL('/rest/v1/rpc/food_diary_cleanup_batch',project.origin),{
      method:'POST',redirect:'manual',headers:{apikey:env.SUPABASE_PUBLISHABLE_KEY,'content-type':'application/json'},
      body:JSON.stringify({batch_input,proof_input}),
    });
    if(!response.ok) throw Error('Cleanup authorization unavailable');
    eligible=await response.json();
    if(!Array.isArray(eligible) || eligible.some(k=>!keys.includes(k))) throw Error('Invalid cleanup batch');
    if(mode==='erase' && eligible.length) await bucket.delete(eligible);
  }
  // Advance only after the page is complete. Retrying a reserved key is safe.
  if(page.truncated) await bucket.put(stateKey,page.cursor);
  else if(cursor) await bucket.delete(stateKey);
  return {mode,scanned:page.objects.length,eligible:eligible.length,more:page.truncated};
}
