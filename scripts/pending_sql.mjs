import { createHash } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import { pathToFileURL } from 'node:url';

// Include only migrations pending on the deployed Supabase project, in dependency order.
const migrations = ['supabase-visits', 'register-store', 'menu-candidates', 'visit-calendar', 'profile', 'visit-reviews', 'public-feed', 'social', 'moderation', 'sanctions','verification','rankings','menu-boards','growth','receipts','store-history','location-review','store-submissions','contributions','naver','photo-cleanup','withdrawal'];

export async function migrationBundle() {
  const statements = ['begin;'];
  for (const name of migrations) {
    const file = new URL('../db/' + name + '.sql', import.meta.url);
    const sql = (await readFile(file, 'utf8')).trim();
    if (!sql.startsWith('begin;') || !sql.endsWith('commit;')) {
      throw new Error('Expected an explicit transaction in ' + name);
    }
    statements.push('-- ' + name, sql.slice('begin;'.length, -'commit;'.length).trim());
  }
  const body = statements.join('\n');
  const digest = createHash('sha256').update(body).digest('hex');
  // Only the applied bundle identifier is public. No schema introspection or user data.
  const sql = `${body}
create or replace function public.food_diary_bundle_id()
returns text language sql immutable security invoker set search_path='' as $$select '${digest}'::text$$;
revoke all on function public.food_diary_bundle_id() from public;
grant execute on function public.food_diary_bundle_id() to anon,authenticated;
commit;`;
  return {sql,digest};
}

export async function pendingSql() {
  return (await migrationBundle()).sql;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  console.log(await pendingSql());
}
