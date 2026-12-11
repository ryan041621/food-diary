import {Socket} from 'node:net';
import pg from 'pg';
import {ApiError, sha256} from './validation.mjs';

export function database(connectionString) {
  return {
    async transaction(operation) {
      const client = new pg.Client({connectionString, stream: () => new Socket(), connectionTimeoutMillis: 5000});
      await client.connect();
      try {
        await client.query('begin');
        await client.query('set local search_path = food_diary, pg_catalog');
        const result = await operation(client);
        await client.query('commit');
        return result;
      } catch (error) {
        await client.query('rollback');
        throw error;
      } finally {
        await client.end();
      }
    },
  };
}

export async function one(tx, sql, params) {
  return (await tx.query(sql, params)).rows[0];
}

export async function replay(tx, request, member, path, input, operation) {
  const key = request.headers.get('Idempotency-Key');
  if (!key || !/^[!-~]{16,128}$/.test(key)) {
    throw new ApiError(400, 'VALIDATION_ERROR', '재시도 키를 확인해 주세요.', 'Idempotency-Key');
  }
  const normal = Object.fromEntries(Object.entries(input).sort(([left], [right]) => left.localeCompare(right)));
  const fingerprint = await sha256(new TextEncoder().encode(JSON.stringify(normal)));
  const params = [member, path, key];
  const inserted = await tx.query(`
    insert into request_replays (member_id, path, key, fingerprint)
    values ($1, $2, $3, $4) on conflict do nothing
  `, [...params, fingerprint]);
  if (!inserted.rowCount) {
    const previous = await one(tx, `
      select fingerprint, response from request_replays where member_id=$1 and path=$2 and key=$3
    `, params);
    if (previous.fingerprint !== fingerprint) {
      throw new ApiError(409, 'IDEMPOTENCY_CONFLICT', '이 재시도 키로 다른 내용이 저장되었습니다.');
    }
    return previous.response;
  }
  const response = await operation();
  await tx.query('update request_replays set response=$4 where member_id=$1 and path=$2 and key=$3',
    [...params, response]);
  return response;
}
