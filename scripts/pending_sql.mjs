import { readFile } from 'node:fs/promises';
import { pathToFileURL } from 'node:url';

// Include only migrations pending on the deployed Supabase project, in dependency order.
const migrations = ['supabase-visits', 'register-store', 'menu-candidates', 'visit-calendar', 'profile', 'visit-reviews', 'public-feed', 'social', 'moderation', 'sanctions','verification','rankings','menu-boards','growth','receipts','store-history','location-review','store-submissions'];

export async function pendingSql() {
  const statements = ['begin;'];
  for (const name of migrations) {
    const file = new URL('../db/' + name + '.sql', import.meta.url);
    const sql = (await readFile(file, 'utf8')).trim();
    if (!sql.startsWith('begin;') || !sql.endsWith('commit;')) {
      throw new Error('Expected an explicit transaction in ' + name);
    }
    statements.push('-- ' + name, sql.slice('begin;'.length, -'commit;'.length).trim());
  }
  return [...statements, 'commit;'].join('\n');
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  console.log(await pendingSql());
}
