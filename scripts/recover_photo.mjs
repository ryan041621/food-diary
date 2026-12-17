import {createHash} from 'node:crypto';

const hash=data=>createHash('sha256').update(data).digest('hex');
const uuid='[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}';
const allowed=new RegExp('^(food|receipt|menu|store)/'+uuid+'/'+uuid+'[.]png$');

async function checkedBytes(key,file,expected) {
  if(!file) return null;
  const data=await file.arrayBuffer();
  const digest=hash(Buffer.from(data));
  const receiptWithoutDbHash=expected===null && key.startsWith('receipt/');
  if(file.customMetadata?.sha256!==digest || (!receiptWithoutDbHash && expected!==digest)) return null;
  return {data,digest};
}

// Supply an isolated, private destination and the current manifest, never the
// snapshot's historical attachment list. The caller keeps keys out of logs.
export async function recoverPhoto(key, backup, destination, manifest) {
  if(backup===destination) throw Error('Separate recovery bucket required');
  if(!allowed.test(key) || !manifest.has(hash(key))) return 'excluded';
  const original=await backup.get(key);
  if(!original) throw Error('Backup missing');
  const checked=await checkedBytes(key,original,manifest.get(hash(key)));
  if(!checked) throw Error('Backup checksum mismatch');
  const {data,digest}=checked;
  const result=await destination.put(key,data,{onlyIf:{etagDoesNotMatch:'*'},
    customMetadata:{sha256:digest},httpMetadata:{contentType:'image/png'}});
  if(!await checkedBytes(key,await destination.get(key),digest)) throw Error('Recovery verification failed');
  return result?'restored':'already-present';
}

// Enumerate all pages or stop. A partial listing cannot establish completeness.
async function* objectKeys(bucket) {
  const cursors=new Set();
  let cursor;
  do {
    const page=await bucket.list({limit:100,...(cursor?{cursor}:{})});
    if(typeof page.truncated!=='boolean' || !Array.isArray(page.objects)) throw Error();
    for(const {key} of page.objects) {
      if(typeof key!=='string') throw Error();
      yield key;
    }
    if(!page.truncated) return;
    cursor=page.cursor;
    if(typeof cursor!=='string' || !cursor || cursors.has(cursor)) throw Error();
    cursors.add(cursor);
  } while(cursor);
}

async function inspectDestination(destination,expected) {
  const present=new Set();
  let unexpected=0, conflicts=0;
  for await(const key of objectKeys(destination)) {
    const fp=hash(key);
    if(!expected.has(fp)) { unexpected++; continue; }
    if(present.has(fp)) throw Error();
    present.add(fp);
    if(!await checkedBytes(key,await destination.get(key),expected.get(fp))) conflicts++;
  }
  return {present,unexpected,conflicts};
}

// Use a frozen archive, a separate private destination and a trusted current
// manifest. A verified file set is not authorization to switch the database.
export async function recoverPhotoSet(backup,destination,manifest) {
  if(backup===destination) throw Error('Separate recovery bucket required');
  if(!(manifest instanceof Map)) throw Error('Current recovery manifest required');
  const isDigest=value=>typeof value==='string' && /^[a-f0-9]{64}$/.test(value);
  const expected=new Map(manifest);
  for(const [fp,value] of expected) {
    if(!isDigest(fp) || (value!==null && !isDigest(value))) throw Error('Invalid manifest');
  }
  const counts={verified:false,expected:expected.size,excluded:0,missing:0,corrupt:0,
    unexpected:0,conflicts:0,restored:0,alreadyPresent:0};
  const pending=new Set(expected.keys());
  const keys=[];
  try {
    for await(const key of objectKeys(backup)) {
      const fp=hash(key);
      if(!allowed.test(key) || !expected.has(fp)) {
        counts.excluded++;
        continue;
      }
      if(!pending.delete(fp)) throw Error();
      const original=await backup.get(key);
      if(!original) { counts.missing++; continue; }
      const checked=await checkedBytes(key,original,expected.get(fp));
      if(!checked) { counts.corrupt++; continue; }
      // Pin the receipt digest from the trusted archive for all later reads.
      expected.set(fp,checked.digest);
      keys.push(key);
    }
    counts.missing+=pending.size;
    if(counts.missing || counts.corrupt) return counts;
    const before=await inspectDestination(destination,expected);
    counts.unexpected=before.unexpected;
    counts.conflicts=before.conflicts;
    if(counts.unexpected || counts.conflicts) return counts;
    for(const key of keys) {
      if(before.present.has(hash(key))) { counts.alreadyPresent++; continue; }
      const result=await recoverPhoto(key,backup,destination,expected);
      if(result==='restored') counts.restored++;
      else if(result==='already-present') counts.alreadyPresent++;
      else throw Error();
    }
    // Reconcile the entire destination, including any unexpected stale files.
    const after=await inspectDestination(destination,expected);
    counts.unexpected=after.unexpected;
    counts.conflicts=after.conflicts;
    counts.missing=expected.size-after.present.size;
    counts.verified=!counts.missing && !counts.unexpected && !counts.conflicts;
    return counts;
  } catch {
    // Storage errors can contain credentials and object paths.
    throw Error('Recovery incomplete. Recheck isolated storage before retry.');
  }
}
