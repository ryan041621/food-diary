import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFile,stat} from 'node:fs/promises';

const root = new URL('../',import.meta.url);
const read = path => readFile(new URL(path,root),'utf8');

// Check traceability only. Executing the referenced suites and checking the
// deployed version remain independent steps, even when this test passes.
test('QA-109 every MVP requirement has one evidence row, named tests and outstanding checks',async()=>{
  const requirements = await read('docs/requirements.md');
  const section = requirements.split('## MVP 인수 조건')[1]?.split('\n## ')[0];
  assert.ok(section,'MVP section missing');
  const ids = section.split('\n').filter(line=>line.startsWith('| '))
    .slice(1).flatMap(line=>line.split('|')[1].split('/').map(id=>id.trim()));
  assert.ok(ids.length>0);
  assert.equal(new Set(ids).size,ids.length,'Duplicate requirement');
  const audit = await read('docs/mvp-audit.md');
  const rows = audit.split('\n').filter(line=>/^\| [A-Z]+-\d+ \|/.test(line))
    .map(line=>line.split('|').slice(1,-1).map(cell=>cell.trim()));
  assert.deepEqual(rows.map(row=>row[0]).sort(),[...ids].sort());
  for(const row of rows) {
    const [id,,flutter,node]=row;
    assert.equal(row.length,6,id);
    assert.ok(row.every(Boolean),id+' missing evidence or follow-up');
    for(const [names,dir,suffix] of [[flutter,'app/test','_test.dart'],[node,'verify','.test.mjs']]){
      for(const name of names.split(', ')){
        assert.match(name,/^[\w-]+$/);
        const path=dir+'/'+name+suffix;
        assert.ok((await stat(new URL(path,root))).isFile(),id+' '+path);
      }
    }
  }
});
