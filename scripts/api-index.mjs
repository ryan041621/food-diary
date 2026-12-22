import {readFile, writeFile} from 'node:fs/promises';
import {pathToFileURL} from 'node:url';
import api from '../api/openapi.json' with {type:'json'};

export function renderIndex() {
  const rows = [];
  for (const path of Object.keys(api.paths).sort()) {
    for (const [verb, op] of Object.entries(api.paths[path])) {
      const security = op.security ?? api.security;
      const access = security.some(rule => !Object.keys(rule).length) ? '공개'
        : path.startsWith('/admin/') ? '관리자' : '회원';
      const codes = Object.keys(op.responses).filter(c => c.startsWith('2')).join(', ');
      rows.push('| `' + verb.toUpperCase() + ' /v1' + path + '` | ' + op.summary + ' | ' + access + ' | ' + codes + ' |');
    }
  }
  return [
    '<!-- api-index:start -->',
    '## 운영 Worker API 목록',
    '',
    '경로 ' + Object.keys(api.paths).length + '개 · HTTP 메서드별 요청 ' + rows.length + '개',
    '',
    '| 요청 | 기능 | 접근 | 성공 코드 |',
    '|---|---|---|---|',
    ...rows,
    '<!-- api-index:end -->',
  ].join('\n');
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const file = new URL('../docs/api.md', import.meta.url);
  const text = await readFile(file, 'utf8');
  const block = /<!-- api-index:start -->[\s\S]*?<!-- api-index:end -->/;
  if (!block.test(text)) throw Error('Missing API index markers');
  await writeFile(file, text.replace(block, () => renderIndex()));
}
