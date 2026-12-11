import { PGlite } from '@electric-sql/pglite';
import { readFile } from 'node:fs/promises';

export const members = {
  'food-diary-demo': '00000000-0000-4000-8000-000000000001',
  'food-diary-other': '00000000-0000-4000-8000-000000000002',
};
export const storeId = '00000000-0000-4000-8000-000000000010';
export const menus = [
  ['00000000-0000-4000-8000-000000000011', '제육볶음'],
  ['00000000-0000-4000-8000-000000000012', '순두부찌개'],
  ['00000000-0000-4000-8000-000000000013', '김치찌개'],
];

export async function openDatabase(dataDir) {
  const db = new PGlite(dataDir);
  try {
    const sql = await readFile(new URL('../db/core.sql', import.meta.url), 'utf8');
    await db.transaction(async tx => {
      const { rows: [schema] } = await tx.query("select to_regclass('food_diary.members') as members");
      if (!schema.members) await tx.exec(sql);
      await tx.exec(`
        create table if not exists food_diary.local_uploads (
          id uuid primary key default gen_random_uuid(),
          member_id uuid not null references food_diary.members,
          content_type text not null,
          byte_length integer not null,
          expires_at timestamptz not null default now() + interval '15 minutes',
          content bytea,
          status text not null default 'pending' check (status in ('pending', 'ready', 'rejected'))
        );
        create table if not exists food_diary.local_requests (
          member_id uuid not null references food_diary.members,
          path text not null,
          key text not null,
          payload jsonb not null,
          result jsonb,
          primary key (member_id, path, key)
        );
      `);
      for (const [memberId, nickname] of Object.values(members).map((id, index) => [id, '테스트 회원 ' + (index + 1)])) {
        await tx.query('insert into food_diary.members (id, nickname) values ($1, $2) on conflict do nothing', [memberId, nickname]);
      }
      await tx.query(`insert into food_diary.stores (id, name, address, origin)
        values ($1, '대륭식당', '독산동', 'admin_observed') on conflict do nothing`, [storeId]);
      for (const [id, name] of menus) {
        await tx.query('insert into food_diary.menus (id, store_id, name) values ($1, $2, $3) on conflict do nothing', [id, storeId, name]);
      }
    });
    await db.exec('set search_path = food_diary, pg_catalog');
    return db;
  } catch (error) {
    await db.close();
    throw error;
  }
}
