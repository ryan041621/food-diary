// QA-104 · 무료 플랜용 논리 백업과 격리 복원.
// 백업: Supabase 관리 API에 읽기 전용 질의 두 번(구조 지문, 데이터 한 번에)만 보냅니다. 운영 DB에 쓰지 않습니다.
// 복원: 저장소 SQL로 새 PGlite를 만들고 구조 지문이 같을 때만 데이터를 넣어 표별 지문을 대조합니다.
// 화면에는 표 이름·건수·시간만 출력하고 행 내용·키는 출력하지 않습니다.
import {createCipheriv, createDecipheriv, createHash, randomBytes, scryptSync} from 'node:crypto';
import {mkdir, readFile, writeFile} from 'node:fs/promises';
import {dirname, relative, resolve, isAbsolute} from 'node:path';
import {fileURLToPath, pathToFileURL} from 'node:url';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');
export const FORMAT = 'food-diary-db-backup';
// 운영 Supabase에 적용된 순서(2026-12-21 운영 구조 지문과 일치 확인, 12-22 DEV-095 위치 후보·DEV-097 정기 삭제 적용).
export const schemaFiles = ['core','supabase-visits','register-store','menu-candidates','visit-calendar','rollout',
  'guest-search','phase2','photo-pilot','diary-update','nearby','review-tags','enable-naver-search','store-location-candidates','retention','ui-improvements','location-reports'];

const ident = name => {
  if (!/^[a-z_][a-z0-9_]*$/.test(name)) throw new Error('Unexpected table name');
  return name;
};

export const fingerprintSql = () => readFile(resolve(root, 'scripts/db_fingerprint.sql'), 'utf8');

// 표별 지문: 정렬한 to_jsonb 행 텍스트의 md5. 원본과 복원본에서 같은 식을 씁니다(세션 시간대 UTC).
const digestExpr = t => `(select jsonb_build_object('rows',count(*),'md5',md5(coalesce(string_agg(to_jsonb(r)::text,chr(10) order by to_jsonb(r)::text),'')))
    from food_diary.${ident(t)} r)`;
const rowsExpr = t => `(select coalesce(jsonb_agg(to_jsonb(r) order by to_jsonb(r)::text),'[]'::jsonb) from food_diary.${ident(t)} r)`;
// jsonb_build_object 인자 100개 제한 때문에 나눠서 합칩니다.
const objectOf = (tables, expr) => {
  const parts = [];
  for (let i = 0; i < tables.length; i += 40)
    parts.push('jsonb_build_object(' + tables.slice(i, i + 40).map(t => `'${ident(t)}',${expr(t)}`).join(',') + ')');
  return parts.length ? parts.join(' || ') : "'{}'::jsonb";
};

export const digestSql = tables => `select ${objectOf(tables, digestExpr)} as digests`;

// 한 문장 = 한 스냅숏. 모든 표가 같은 시점으로 저장됩니다.
export const snapshotSql = tables => `select jsonb_build_object(
  'taken_at', to_char(now() at time zone 'UTC','YYYY-MM-DD"T"HH24:MI:SS.US"Z"'),
  'timezone', current_setting('TimeZone'),
  'server_version', current_setting('server_version_num'),
  'sequences', (select coalesce(jsonb_object_agg(sequencename,last_value),'{}'::jsonb) from pg_sequences where schemaname='food_diary'),
  'digests', ${objectOf(tables, digestExpr)},
  'tables', ${objectOf(tables, rowsExpr)}) as snapshot`;

// query(sql) → 행 배열. 운영은 관리 API, 테스트는 PGlite를 넘깁니다.
export async function takeBackup(query) {
  const fingerprint = (await query(await fingerprintSql()))[0].fingerprint;
  const snapshot = (await query(snapshotSql(fingerprint.tables)))[0].snapshot;
  if (snapshot.timezone !== 'UTC') throw new Error('Backup session must use UTC');
  for (const t of fingerprint.tables)
    if (snapshot.tables[t]?.length !== snapshot.digests[t]?.rows) throw new Error('Incomplete table in snapshot: ' + t);
  return {format: FORMAT, version: 1, fingerprint, ...snapshot};
}

export function managementQuery({ref, token, fetchImpl = fetch}) {
  if (!/^[a-z0-9]{20}$/.test(ref || '') || !token) throw new Error('Supabase project ref and access token are required');
  return async sql => {
    const res = await fetchImpl(`https://api.supabase.com/v1/projects/${ref}/database/query`, {
      method: 'POST', headers: {authorization: 'Bearer ' + token, 'content-type': 'application/json'},
      body: JSON.stringify({query: sql, read_only: true})});
    if (!res.ok) throw new Error('Management API query failed: HTTP ' + res.status);
    return res.json();
  };
}

// 선택: BACKUP_PASSPHRASE가 있으면 AES-256-GCM(scrypt 키)으로 감쌉니다.
export function seal(backup, passphrase) {
  const body = Buffer.from(JSON.stringify(backup));
  const sha256 = createHash('sha256').update(body).digest('hex');
  if (!passphrase) return {text: body.toString(), sha256, encrypted: false};
  const salt = randomBytes(16), iv = randomBytes(12);
  const cipher = createCipheriv('aes-256-gcm', scryptSync(passphrase, salt, 32), iv);
  const data = Buffer.concat([cipher.update(body), cipher.final()]);
  return {text: JSON.stringify({format: FORMAT + '-sealed', version: 1, kdf: 'scrypt', salt: salt.toString('base64'),
    iv: iv.toString('base64'), tag: cipher.getAuthTag().toString('base64'), data: data.toString('base64')}), sha256, encrypted: true};
}

export function unseal(text, passphrase) {
  const outer = JSON.parse(text);
  if (outer.format === FORMAT) return outer;
  if (outer.format !== FORMAT + '-sealed') throw new Error('Not a food-diary backup');
  if (!passphrase) throw new Error('BACKUP_PASSPHRASE is required for this backup');
  const decipher = createDecipheriv('aes-256-gcm', scryptSync(passphrase, Buffer.from(outer.salt, 'base64'), 32), Buffer.from(outer.iv, 'base64'));
  decipher.setAuthTag(Buffer.from(outer.tag, 'base64'));
  return JSON.parse(Buffer.concat([decipher.update(Buffer.from(outer.data, 'base64')), decipher.final()]).toString());
}

export function compareFingerprints(expected, actual) {
  const diff = [];
  for (const key of new Set([...Object.keys(expected), ...Object.keys(actual)])) {
    const a = new Set(expected[key] || []), b = new Set(actual[key] || []);
    const missing = [...a].filter(x => !b.has(x)), extra = [...b].filter(x => !a.has(x));
    if (missing.length || extra.length) diff.push({key, missing: missing.length, extra: extra.length, sample: (missing[0] || extra[0]).slice(0, 120)});
  }
  return diff;
}

// 격리 DB(db: PGlite 등 exec/query 제공)에 저장소 SQL을 적용하고 백업을 넣은 뒤 대조합니다.
export async function restoreInto(db, backup, {sql = name => readFile(resolve(root, 'db', name + '.sql'), 'utf8')} = {}) {
  if (backup.format !== FORMAT || backup.version !== 1) throw new Error('Unsupported backup format');
  const started = performance.now();
  await db.exec(`do $$begin
    if not exists(select from pg_roles where rolname='anon') then create role anon; end if;
    if not exists(select from pg_roles where rolname='authenticated') then create role authenticated; end if;
  end$$;
  create schema if not exists auth;
  create or replace function auth.uid() returns uuid language sql stable as $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;`);
  for (const name of schemaFiles) await db.exec(await sql(name));
  await db.exec(`set search_path to "$user", public; set timezone to 'UTC'`);
  const fingerprint = (await db.query(await fingerprintSql())).rows[0].fingerprint;
  const schemaDiff = compareFingerprints(backup.fingerprint, fingerprint);
  if (schemaDiff.length) return {ok: false, stage: 'schema', schemaDiff};
  const schemaMs = performance.now() - started;

  const tables = backup.fingerprint.tables;
  const generated = new Set(backup.fingerprint.columns.filter(c => c.endsWith(' generated')).map(c => c.split(' ')[0]));
  await db.exec('begin');
  try {
    // 스키마 파일의 기본값 행(지역, 검색 한도 등)을 지우고 백업 행만 남깁니다. 트리거·FK는 적재 중에만 끕니다.
    await db.exec('set local session_replication_role = replica');
    await db.exec('truncate ' + tables.map(t => 'food_diary.' + ident(t)).join(', '));
    for (const t of tables) {
      const rows = backup.tables[t];
      if (!rows.length) continue;
      const cols = (await db.query(`select attname from pg_attribute where attrelid = $1::regclass and attnum > 0 and not attisdropped order by attnum`,
        ['food_diary.' + ident(t)])).rows.map(r => r.attname).filter(c => !generated.has(t + '.' + c));
      const list = cols.map(c => '"' + c.replaceAll('"', '""') + '"').join(',');
      await db.query(`insert into food_diary.${t} (${list}) overriding system value
        select ${list} from jsonb_populate_recordset(null::food_diary.${t}, $1::jsonb)`, [JSON.stringify(rows)]);
    }
    for (const [name, value] of Object.entries(backup.sequences || {}))
      if (value != null) await db.query('select setval($1::regclass, $2::bigint)', ['food_diary.' + ident(name), value]);
    await db.exec('commit');
  } catch (error) {
    await db.exec('rollback');
    throw error;
  }
  const loadMs = performance.now() - started - schemaMs;

  const digests = (await db.query(digestSql(tables))).rows[0].digests;
  const mismatched = tables.filter(t => digests[t].rows !== backup.digests[t].rows || digests[t].md5 !== backup.digests[t].md5);
  const rows = Object.fromEntries(tables.map(t => [t, digests[t].rows]).filter(([, n]) => n));
  return {ok: mismatched.length === 0, stage: mismatched.length ? 'data' : 'done', mismatched, rows,
    totalRows: Object.values(rows).reduce((a, b) => a + b, 0), schemaMs: Math.round(schemaMs), loadMs: Math.round(loadMs),
    totalMs: Math.round(performance.now() - started)};
}

const projectRef = () => process.env.SUPABASE_PROJECT_REF || (process.env.SUPABASE_DB_URL || '').match(/(?:db\.|postgres\.)([a-z0-9]{20})/)?.[1];

async function cli([command, target, ...rest]) {
  if (command === 'backup') {
    const outDir = resolve(target || resolve(root, '.food-diary-local/backups'));
    const inside = relative(root, outDir);
    if (!inside.startsWith('..') && !isAbsolute(inside) && !inside.startsWith('.food-diary-local'))
      throw new Error('Keep backups outside the repository or under .food-diary-local/ (git-ignored)');
    const started = performance.now();
    const backup = await takeBackup(managementQuery({ref: projectRef(), token: process.env.SUPABASE_ACCESS_TOKEN}));
    const sealed = seal(backup, process.env.BACKUP_PASSPHRASE);
    await mkdir(outDir, {recursive: true});
    const file = resolve(outDir, `food-diary-${backup.taken_at.replace(/[:.]/g, '').slice(0, 15)}Z.${sealed.encrypted ? 'enc.json' : 'json'}`);
    await writeFile(file, sealed.text, {mode: 0o600});
    await writeFile(file + '.sha256', sealed.sha256 + '\n', {mode: 0o600});
    const rows = Object.values(backup.digests).reduce((a, d) => a + d.rows, 0);
    console.log(JSON.stringify({file, takenAt: backup.taken_at, tables: backup.fingerprint.tables.length, rows,
      bytes: Buffer.byteLength(sealed.text), encrypted: sealed.encrypted, ms: Math.round(performance.now() - started)}));
    return 0;
  }
  if (command === 'restore') {
    if (!target) throw new Error('Usage: node scripts/db_backup.mjs restore <backup file> [--data-dir <dir>]');
    const backup = unseal(await readFile(target, 'utf8'), process.env.BACKUP_PASSPHRASE);
    const {PGlite} = await import('@electric-sql/pglite');
    const {pgcrypto} = await import('@electric-sql/pglite/contrib/pgcrypto');
    const at = rest.indexOf('--data-dir');
    const db = new PGlite({dataDir: at >= 0 ? rest[at + 1] : undefined, extensions: {pgcrypto}});
    try {
      const result = await restoreInto(db, backup);
      console.log(JSON.stringify({takenAt: backup.taken_at, ...result}));
      return result.ok ? 0 : 1;
    } finally { await db.close(); }
  }
  console.error('Usage: node --use-env-proxy scripts/db_backup.mjs backup [out dir] | restore <file> [--data-dir <dir>]');
  return 2;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  try { process.exitCode = await cli(process.argv.slice(2)); }
  catch (error) { console.error(error.message); process.exitCode = 1; }
}
