import {createHash} from 'node:crypto';

const hash=data=>createHash('sha256').update(data).digest('hex');
const uuid='[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}';
const allowed=new RegExp('^(food|receipt|menu|store)/'+uuid+'/'+uuid+'[.]png$');

// Supply an isolated, private destination and the current manifest, never the
// snapshot's historical attachment list. The caller keeps keys out of logs.
export async function recoverPhoto(key, backup, destination, manifest) {
  if(backup===destination) throw Error('Separate recovery bucket required');
  if(!allowed.test(key) || !manifest.has(hash(key))) return 'excluded';
  const original=await backup.get(key);
  if(!original) throw Error('Backup missing');
  const expected=manifest.get(hash(key));
  const data=await original.arrayBuffer();
  const digest=hash(Buffer.from(data));
  if(original.customMetadata?.sha256!==digest ||
    (expected!==digest && !(key.startsWith('receipt/') && expected===null)))
    throw Error('Backup checksum mismatch');
  const result=await destination.put(key,data,{onlyIf:{etagDoesNotMatch:'*'},
    customMetadata:{sha256:digest},httpMetadata:{contentType:'image/png'}});
  const copy=await destination.get(key);
  if(!copy || copy.customMetadata?.sha256!==digest || hash(Buffer.from(await copy.arrayBuffer()))!==digest)
    throw Error('Recovery verification failed');
  return result?'restored':'already-present';
}
