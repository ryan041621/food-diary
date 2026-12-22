import {execFile} from 'node:child_process';
import {promisify} from 'node:util';
import test from 'node:test';

test('DB 설계 문서와 빈 DB 설치 결과가 일치하고 변경 이력에 모든 SQL이 있다', async () => {
  await promisify(execFile)(process.execPath, ['scripts/db-docs.mjs', '--check'], {
    cwd: new URL('../', import.meta.url)
  });
});
