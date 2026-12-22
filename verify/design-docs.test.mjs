import assert from 'node:assert/strict';
import {readdirSync, readFileSync, statSync} from 'node:fs';
import {test} from 'node:test';

const docs = new URL('../docs/', import.meta.url);
const read = file => readFileSync(new URL(file, docs), 'utf8');
const requirements = read('requirements.md');
const functions = read('FUNCTION_SPEC.md');
const inventory = read('IA.md');
const screens = read('SCREEN_SPEC.md');
const acceptance = read('acceptance.md');
const section = (text, title) => text.split('## '+title+'\n')[1]?.split('\n## ')[0] ?? '';
const rows = text => text.split('\n').filter(line => line.startsWith('| '))
  .map(line => line.split('|').slice(1, -1).map(cell => cell.trim()));

function index(table, pattern, size) {
  const result = new Map();
  for (const row of rows(table)) {
    const match = pattern.exec(row[0]);
    if (!match) continue;
    const id = match[1];
    assert.equal(row.length, size, id);
    assert.ok(row.every(Boolean), id+' 빈 항목');
    assert.ok(!result.has(id), id+' 중복');
    result.set(id, row);
  }
  assert.ok(result.size, '목록 누락 '+pattern);
  return result;
}

function refs(cell, kind) {
  const file = kind === 'F' ? 'FUNCTION_SPEC' : 'SCREEN_SPEC';
  const ids = cell.split(' · ').map(link => {
    const id = link.match(/^\[([FS]-\d{3})\]/)?.[1];
    assert.equal(link, '['+id+']('+file+'.md#'+id?.toLowerCase()+')');
    assert.equal(id[0], kind);
    return id;
  });
  assert.equal(new Set(ids).size, ids.length, cell);
  return new Set(ids);
}

const features = index(functions, /^<a id="f-\d{3}"><\/a>(F-\d{3})$/, 7);
const views = index(inventory, /^\[(S-\d{3})\]/, 6);

test('설계 문서의 요구사항별 기능과 화면이 실제 연결과 일치한다', () => {
  const mvp = rows(section(requirements, 'MVP 인수 조건')).slice(1)
    .flatMap(row => row[0].split(' / '));
  const links = index(section(requirements, '기능과 화면 연결'), /^([A-Z]+-\d+)$/, 4);
  assert.deepEqual(new Set(links.keys()), new Set(mvp));
  for (const [id, row] of features) {
    assert.ok(row[0].includes('"'+id.toLowerCase()+'"'), id);
    for (const key of row[2].split(' · ')) assert.ok(links.has(key), id+' '+key);
    assert.match(row[6], /\(\.\.\/(app\/test\/.*_test\.dart|verify\/.*\.test\.mjs)\)/, id);
  }
  for (const [key, row] of links) {
    const ids = [...features.keys()].filter(id => features.get(id)[2].split(' · ').includes(key));
    assert.deepEqual(refs(row[2], 'F'), new Set(ids), key);
    const targets = ids.flatMap(id => {
      const cell = features.get(id)[3];
      return cell === '서버' ? [] : [...refs(cell, 'S')];
    });
    assert.deepEqual(row[3] === '서버' ? new Set() : refs(row[3], 'S'), new Set(targets), key);
  }
});

test('메뉴 목록·화면 상세·기능의 양방향 참조 및 필수 항목을 검사한다', () => {
  const specs = [...screens.matchAll(/^### (S-\d{3})$/gm)];
  assert.equal(specs.length, views.size);
  assert.deepEqual(new Set(specs.map(m => m[1])), new Set(views.keys()));
  for (const [id, row] of features) {
    if (row[3] === '서버') continue;
    for (const screen of refs(row[3], 'S')) {
      assert.ok(views.has(screen) && refs(views.get(screen)[5], 'F').has(id), id+' '+screen);
    }
  }
  for (const kind of ['화면', '상태', '대화상자']) {
    const count = [...views.values()].filter(row => row[2] === kind).length;
    assert.ok(inventory.includes(kind+' '+count+'개'), kind+' 수 갱신 필요');
  }
  for (const m of specs) {
    const id = m[1], row = views.get(id);
    refs(row[0], 'S');
    const body = screens.slice(m.index).split('\n##')[0];
    assert.ok(body.includes('**'+row[1]+'** · ['+row[2]+']') && body.includes(' · '+row[3]+' · '+row[4]+'\n'), id);
    for (const field of ['배치 및 이동','입력과 동작','예외와 복귀','데이터 출처'])
      assert.match(body, new RegExp('^- '+field+' — .+', 'm'), id);
    for (const f of refs(row[5], 'F')) {
      assert.ok(features.has(f) && refs(features.get(f)[3], 'S').has(id), id+' '+f);
    }
  }
});

test('케이스 ID, 기존 시나리오, 기능, 판정과 근거를 대조한다', () => {
  const cases = index(section(acceptance, '케이스별 판정'), /^<a id="qa-\d{3}-tc\d{2,}"><\/a>(QA-\d{3}-TC\d{2,})$/, 7);
  assert.equal(cases.size, rows(section(acceptance, '케이스별 판정')).filter(row => row[0] !== '케이스').length);
  for (const [feature, row] of features) {
    const linked = [...row[6].matchAll(/\[(QA-\d{3}-TC\d+)\]\(acceptance\.md#/g)].map(m => m[1]);
    assert.ok(linked.length, feature+' 케이스 누락');
    for (const tc of linked) assert.equal(cases.get(tc)?.[1], feature, tc);
  }
  const history = read('numbering.md') + acceptance.replace(section(acceptance, '케이스별 판정'), '');
  for (const [id, row] of cases) {
    assert.ok(history.includes(id.split('-TC')[0]), id+' QA 시나리오 누락');
    assert.ok(features.has(row[1]), id+' '+row[1]);
    assert.ok(features.get(row[1])[6].includes('['+id+'](acceptance.md#'+id.toLowerCase()+')'), id);
    assert.ok(['통과','실패','보류'].includes(row[5]), id);
    if (row[5] === '통과') assert.match(row[6], /\[.+?\]\(.+?\)/, id);
  }
});

test('운영 Flutter 화면의 Scaffold가 들어 있는 파일에 설계 근거가 있다', () => {
  // main.dart의 자체 화면은 로컬 fixture에서만 사용한다. 운영 진입점은 hosted_visits.dart다.
  for (const file of readdirSync(new URL('../app/lib/', docs))) {
    if (file === 'main.dart' || !file.endsWith('.dart')) continue;
    const path = '../app/lib/'+file;
    if (/\bScaffold\s*\(/.test(read(path))) assert.ok(screens.includes(']('+path+')'), path);
  }
});

test('설계 문서와 케이스의 로컬 파일과 상세 항목 링크가 유효하다', () => {
  const texts = [inventory, functions, screens, section(requirements,'기능과 화면 연결'),
    section(acceptance,'케이스별 판정')];
  for (const text of texts) {
    for (const [,path,anchor] of text.matchAll(/\]\((?!https?:)([^)#]+)(?:#([^)]+))?\)/g)) {
      assert.ok(statSync(new URL(path, docs)).isFile(), path);
      if (!anchor) continue;
      const target = read(path);
      const headings = [...target.matchAll(/^#+ (.+)$/gm)].map(m =>
        m[1].toLowerCase().replace(/[^\p{L}\p{N}_ -]/gu,'').replaceAll(' ','-'));
      assert.ok(headings.includes(anchor) || target.includes('<a id="'+anchor+'">'), path+'#'+anchor);
    }
  }
});
