import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {pendingSql} from '../scripts/pending_sql.mjs';

test('operator SQL matches the transaction tested for the current release', async () => {
  const release=await readFile(new URL('../db/rollout.sql',import.meta.url),'utf8');
  assert.ok(release===await pendingSql()+'\n',
    'Refresh the operator file with node scripts/pending_sql.mjs > db/rollout.sql');
});
