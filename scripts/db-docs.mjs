// Build documentation solely from an empty, in-memory PostgreSQL database.
import assert from 'node:assert/strict';
import {readFile, readdir, writeFile} from 'node:fs/promises';
import {PGlite} from '@electric-sql/pglite';
import {pgcrypto} from '@electric-sql/pglite/contrib/pgcrypto';
import {pendingSql} from './pending_sql.mjs';
import {terms} from './db-terms.mjs';

const root = new URL('../', import.meta.url);
const read = path => readFile(new URL(path, root), 'utf8');
const steps = ['core', 'rollout', 'guest-search', 'phase2', 'photo-pilot', 'diary-update', 'nearby', 'review-tags', 'store-location-candidates', 'retention', 'ui-improvements', 'location-reports'];

async function schema() {
  const db = new PGlite({extensions: {pgcrypto}});
  const rows = async sql => (await db.query(sql)).rows;
  try {
    await db.exec(`create role anon; create role authenticated; create schema auth;
      create function auth.uid() returns uuid language sql as $$select null::uuid$$;`);
    for (const name of steps) {
      const sql = await read('db/' + name + '.sql');
      if (name === 'rollout') assert.ok(sql.trim() === await pendingSql(), 'db/rollout.sql 갱신 필요');
      await db.exec(sql);
    }
    await db.exec('set search_path = food_diary, pg_catalog');
    const tables = await rows(`
      select relname as name, relkind as kind, relrowsecurity as rls
      from pg_class where relnamespace='food_diary'::regnamespace
      and relkind in ('r','p','v','m') order by relname`);
    const columns = await rows(`
      select c.relname as parent, a.attname as name, format_type(a.atttypid,a.atttypmod) as type,
        a.attnotnull as required, a.attidentity as identity, a.attgenerated as generated, pg_get_expr(d.adbin,d.adrelid) as value
      from pg_class c join pg_attribute a on c.oid=a.attrelid
      left join pg_attrdef d on d.adrelid=c.oid and d.adnum=a.attnum
      where c.relnamespace='food_diary'::regnamespace and c.relkind in ('r','p','v','m')
        and a.attnum>0 and not a.attisdropped order by c.relname,a.attnum`);
    const constraints = await rows(`
      select c.relname as parent, k.contype as kind, k.conname as name,
        target.relname as target, pg_get_constraintdef(k.oid) as def,
        array(select attname::text from unnest(k.conkey) with ordinality as n(num,pos)
          join pg_attribute on attrelid=c.oid and attnum=num order by pos) as fields,
        array(select attname::text from unnest(k.confkey) with ordinality as n(num,pos)
          join pg_attribute on attrelid=target.oid and attnum=num order by pos) as refs
      from pg_constraint k join pg_class c on c.oid=k.conrelid
      left join pg_class target on target.oid=k.confrelid
      where c.relnamespace='food_diary'::regnamespace order by c.relname,k.contype,k.conname`);
    const indexes = await rows(`
      select c.relname as parent, pg_get_indexdef(i.indexrelid) as def from pg_index i
      join pg_class c on c.oid=i.indrelid where c.relnamespace='food_diary'::regnamespace
      and not exists(select from pg_constraint k where k.conindid=i.indexrelid and k.contype in ('p','u','x'))
      order by c.relname,def`);
    const triggers = await rows(`
      select c.relname as parent, pg_get_triggerdef(t.oid) as def from pg_trigger t
      join pg_class c on c.oid=t.tgrelid where c.relnamespace='food_diary'::regnamespace
      and not t.tgisinternal order by c.relname,t.tgname`);
    for (const table of tables) {
      for (const [key, list] of Object.entries({columns, constraints, indexes, triggers})) {
        table[key] = list.filter(x => x.parent === table.name);
      }
    }
    return tables;
  } finally {
    await db.close();
  }
}

const code = value => '`' + value.replaceAll('|', '\\|') + '`';
const link = (file, name) => `[${name}](${file}.md#${name})`;
const sqlLink = name => `[${name}.sql](../db/${name}.sql)`;
const foreign = t => t.constraints.filter(k => k.kind === 'f');
const isView = t => ['v', 'm'].includes(t.kind);
const groupNames = [...new Set(Object.values(terms).map(t => t.group))];
const group = (tables, name) => tables.filter(t => terms[t.name].group === name);

function intro(title, tables) {
  const base = tables.filter(t => !isView(t));
  const views = tables.filter(isView);
  return [
    '# ' + title,
    '',
    '[설계 안내](data.md) · [관계도](ERD.md) · [테이블 명세](TABLE_SPEC.md) · [데이터 사전](DATA_DICTIONARY.md) · [변경 이력과 운영 상태](DB_CHANGELOG.md)',
    '',
    `저장소 SQL을 빈 로컬 DB에 적용한 ${code('food_diary')} 스키마입니다. 테이블 ${base.length}개(열 ${base.flatMap(t => t.columns).length}개), 외래키 ${base.flatMap(foreign).length}개, 뷰 ${views.length}개(출력 열 ${views.flatMap(t => t.columns).length}개)를 포함합니다.`,
    '',
    '> 운영 적용 대기분까지 포함합니다. 실제 반영 여부는 [변경 이력](DB_CHANGELOG.md)에서 확인하세요. [생성기](../scripts/db-docs.mjs)와 [용어 정의](../scripts/db-terms.mjs)를 수정한 뒤 `node scripts/db-docs.mjs`로 갱신합니다.',
    '',
  ];
}

// A composite FK counts as one edge. Only an unconditional key can limit the
// number of child rows. For instance, retired receipts still refer to visits.
function relationship(t, fk) {
  const optional = t.columns.some(c => fk.fields.includes(c.name) && !c.required);
  const unique = t.constraints.some(k => ['p','u'].includes(k.kind) &&
    k.fields.every(f => fk.fields.includes(f)));
  return [optional ? '0–1' : '1', unique ? '0–1' : '0–N'];
}

function erd(tables) {
  const lines = intro('푸드다이어리 테이블 관계도', tables);
  lines.push('## 방문 한 건이 연결하는 정보', '',
    '회원이 한 식당에서 메뉴 두 개를 먹고 각각 리뷰를 쓰면 방문 1행, 리뷰 2행, 음식 사진 2행이 연결됩니다. 결제 총액은 방문 1행에만 있습니다. 리뷰를 나중에 쓰면 그전까지는 리뷰가 0행입니다.', '',
    '```mermaid', 'erDiagram',
    '    members ||--o{ visits : records',
    '    stores ||--o{ visits : receives',
    '    stores ||--o{ menus : offers',
    '    visits ||--o{ reviews : contains',
    '    menus ||--o{ reviews : identifies',
    '    food_assets ||--o| reviews : illustrates',
    '    visits ||--o{ receipts : retains',
    '    visits ||--o| visit_xp_slots : earns',
    '    visit_xp_slots ||--o{ visit_xp_ledger : records', '```', '',
    '영수증은 교체 이력까지 여러 건이지만 현재 연결은 [부분 유일 인덱스](TABLE_SPEC.md#receipts)로 최대 한 장입니다. [보상 순번](TABLE_SPEC.md#visit_xp_slots)은 한 방문에 최대 하나이고, 하루 다섯 순번을 다 써도 리뷰는 계속 작성할 수 있습니다.', '',
    '## 영역별 전체 외래키', '',
    '화살표는 외래키를 가진 자식에서 참조하는 부모로 향합니다. 각 테이블은 자기 영역에서 한 번 정의하고, 다른 영역의 참조 대상은 다시 표시합니다. 선이 없는 상자는 해당 테이블에서 나가는 외래키가 없다는 뜻입니다.', '',
    '표의 **부모 수**는 자식 한 행이 참조하는 부모 행 수, **자식 수**는 부모 한 행을 참조할 수 있는 자식 행 수입니다. 기본키·유일 제약과 NULL 허용 여부를 기준으로 합니다. 개별 조건과 서비스 한도는 [명세](TABLE_SPEC.md)에서 확인합니다.', '');
  for (const name of groupNames) {
    const items = group(tables, name).filter(t => !isView(t));
    if (!items.length) continue;
    lines.push('### ' + name, '', '```mermaid', 'flowchart LR');
    const rows = [];
    for (const t of items) {
      lines.push(`    ${t.name}["${t.name}"]`);
      for (const fk of foreign(t)) {
        const fields = fk.fields.join(', ');
        lines.push(`    ${t.name} -->|"${fields}"| ${fk.target}`);
        const [parents, children] = relationship(t, fk);
        rows.push(`| ${link('TABLE_SPEC',t.name)} · ${code(fields)} | ${link('TABLE_SPEC',fk.target)} · ${code(fk.refs.join(', '))} | ${parents} | ${children} |`);
      }
    }
    lines.push('```', '');
    if (rows.length) lines.push('| 자식 · 외래키 | 부모 · 참조 열 | 부모 수 | 자식 수 |', '|---|---|---|---|', ...rows, '');
  }
  lines.push('## 외래키 없이 연결하는 정보', '',
    '- Supabase Auth의 사용자 ID를 `members.id`에 사용합니다. `withdrawals.member_id`와 `withdrawal_challenges.member_id`는 회원 외래키 없이 인증 사용자를 식별합니다. [접근 차단](../db/supabase-visits.sql)',
    '- `stores.region_id`는 [방문 지역 기록](../db/rankings.sql)에서 `regions.id`와 조인합니다. 프로필의 `members.region_id`도 직접 외래키가 없습니다.',
    '- `reports.entity_type`에 따라 `entity_id`의 대상이 리뷰·댓글·회원·식당·메뉴로 달라집니다. [신고 처리](../db/moderation.sql)',
    '- 메뉴 제안자 `contributor_id`와 투표자 `voter_id`는 [메뉴 제안 함수](../db/menu-candidates.sql)에서 인증 주체와 대조합니다.',
    '- [사진 객체](../db/photo-pilot.sql)는 종류와 경로로 연결합니다. [XP 일별 잠금](../db/core.sql)은 회원·기준일을 사용하며 지급 순번에서 잠금 행으로 향하는 외래키는 없습니다.', '',
    '조회용 뷰의 목적과 출력은 [테이블 명세](TABLE_SPEC.md#조회용-뷰)에서 확인합니다.', '');
  return lines.join('\n');
}

function spec(tables) {
  const lines = intro('푸드다이어리 테이블 명세서', tables);
  lines.push('## 읽는 법', '',
    '기본키(PK)는 한 행을 식별하고, 외래키(FK)는 참조할 수 있는 행을 제한합니다. `UNIQUE`는 중복을 막고 `CHECK`는 값의 범위를 제한합니다. 열별 `NOT NULL`은 데이터 사전에 표시합니다. PK·유일 제약의 자동 인덱스는 별도 인덱스 목록에서 생략합니다.', '',
    'RLS는 행 수준 보안 설정입니다. 접근 가능 여부는 스키마·테이블 권한, 함수 실행 권한, 함수 내부의 본인·역할 검사까지 함께 판단합니다. [접근 통제](data.md#접근-통제)와 [API 명세](api.md)를 참고하세요.', '',
    '## 빠른 찾기', '');
  for (const name of groupNames) {
    lines.push(`- **${name}** · ` + group(tables,name).map(t => `[${t.name}](#${t.name})`).join(' · '));
  }
  for (const name of groupNames) {
    lines.push('', '## ' + name);
    for (const t of group(tables, name)) {
      const {purpose, source} = terms[t.name];
      lines.push('', '### ' + t.name, '', purpose + ' · ' + (isView(t) ? '뷰' : '테이블') + ' · ' +
        `[열 ${t.columns.length}개](DATA_DICTIONARY.md#${t.name}) · 최초 정의 ${sqlLink(source)}`);
      if (isView(t)) continue;
      lines.push('', 'RLS ' + (t.rls ? '사용' : '미사용'), '');
      for (const kind of ['p','u','f','c','x']) {
        for (const k of t.constraints.filter(k => k.kind === kind)) lines.push('- ' + code(k.def));
      }
      for (const i of t.indexes) lines.push('- 인덱스 ' + code(i.def));
      for (const tr of t.triggers) lines.push('- 트리거 ' + code(tr.def));
    }
  }
  return lines.join('\n') + '\n';
}

function dictionary(tables) {
  const lines = intro('푸드다이어리 데이터 사전', tables);
  lines.push('## 표기 기준', '',
    '`NOT NULL`은 DB가 빈 값(NULL)을 거부하는 열입니다. 기본값이 있으면 입력을 생략할 수 있습니다. `NULL 허용`은 DB 열 기준이며 API 입력 조건과 다를 수 있습니다. 뷰는 조회 결과이므로 입력 제약을 표기하지 않습니다.', '',
    'PK는 기본키, FK는 외래키, UQ는 유일 제약에 참여하는 열입니다. 복합키의 조합과 조건부 인덱스는 테이블명을 눌러 확인합니다. 시간대가 있는 시각은 `timestamp with time zone`으로 표시합니다. 금액은 원, 경험치는 XP 단위입니다.', '',
    '사진·좌표·인증·개인 기록은 의미와 형식만 설명합니다. 실제 데이터와 운영 설정값은 싣지 않습니다.');
  for (const name of groupNames) {
    lines.push('', '## ' + name);
    for (const t of group(tables,name)) {
      lines.push('', '### ' + t.name, '', link('TABLE_SPEC',t.name) + ' · ' + terms[t.name].purpose, '',
        '| 열 | SQL 타입 | NULL 조건 | 기본값 또는 생성 방식 | 키 | 의미 |', '|---|---|---|---|---|---|');
      for (const c of t.columns) {
        const keys = Object.entries({p:'PK', f:'FK', u:'UQ'}).filter(([k]) =>
          t.constraints.some(x => x.kind === k && x.fields.includes(c.name))).map(([,v]) => v);
        const required = isView(t) ? '조회 결과' : c.required ? 'NOT NULL' : 'NULL 허용';
        const value = c.identity ? (c.identity === 'a' ? 'IDENTITY ALWAYS' : 'IDENTITY BY DEFAULT') :
          c.generated ? '계산식 ' + code(c.value) : c.value === null ? '—' : code(c.value);
        lines.push(`| ${code(c.name)} | ${code(c.type)} | ${required} | ${value} | ${keys.join('·') || '—'} | ${terms[t.name].fields[c.name]} |`);
      }
    }
  }
  return lines.join('\n') + '\n';
}

// Scan unbundled definitions too, so a new table outside the install sequence
// can't disappear from the documentation just because it has no term yet.
async function validate(tables) {
  const log = await read('docs/DB_CHANGELOG.md');
  const sources = new Map();
  for (const file of (await readdir(new URL('db/', root))).sort()) {
    if (!file.endsWith('.sql')) continue;
    assert.ok(log.includes('(../db/' + file + ')'), 'DB_CHANGELOG.md에 SQL 누락 · ' + file);
    if (['rollout.sql', 'diary-update.sql', 'gps-and-budget.sql'].includes(file)) continue;
    const sql = await read('db/' + file);
    const pattern = /^\s*create\s+(?:or replace\s+)?(?:table|view)\s+(?:if not exists\s+)?(?:food_diary\.)?(\w+)/gim;
    for (const [, name] of sql.matchAll(pattern)) {
      if (!sources.has(name)) sources.set(name, file.slice(0, -4));
    }
  }
  const names = tables.map(t => t.name).sort();
  assert.deepEqual([...sources.keys()].sort(), names, 'SQL 원본과 설치 순서를 확인하세요.');
  assert.deepEqual(Object.keys(terms).sort(), names, 'db-terms.mjs 테이블·뷰 설명 확인');
  for (const t of tables) {
    const term = terms[t.name];
    term.source = sources.get(t.name);
    assert.deepEqual(Object.keys(term.fields).sort(), t.columns.map(c => c.name).sort(), t.name + ' 열 설명 확인');
    assert.ok([term.purpose, ...Object.values(term.fields)].every(s => s.trim()), t.name + ' 설명 누락');
  }
}

const args = process.argv.slice(2);
assert.ok(args.length === 0 || (args.length === 1 && args[0] === '--check'), 'node scripts/db-docs.mjs [--check]');
const tables = await schema();
await validate(tables);
const documents = {ERD: erd(tables), TABLE_SPEC: spec(tables), DATA_DICTIONARY: dictionary(tables)};
for (const [name, body] of Object.entries(documents)) {
  const file = 'docs/' + name + '.md';
  if (args.includes('--check')) {
    assert.ok(await read(file) === body, file + ' 불일치 · node scripts/db-docs.mjs로 갱신하세요.');
  } else {
    await writeFile(new URL(file, root), body);
  }
}
console.log(`DB 설계 문서 ${args.length ? '대조' : '생성'} 완료 · 테이블·뷰 ${tables.length}개, 열 ${tables.flatMap(t => t.columns).length}개, 외래키 ${tables.flatMap(foreign).length}개`);
