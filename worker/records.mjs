import {one, replay} from './database.mjs';
import {consumeUpload} from './uploads.mjs';
import {amount, ApiError, apiBase, date, invalid, koreanDay, notFound, readFields, reviewFields, uuid} from './validation.mjs';

const visitFields = {storeId: uuid, recordedDate: date, paidKrw: amount};
const newReviewFields = {visitId: uuid, menuId: uuid, ...reviewFields};
const visitColumns = 'id, store_id, recorded_date::text, verification, paid_krw';
const xpThreshold = level => Math.ceil(50 * (level - 1) ** 2 + 0.5 * (level - 1) ** 3);

function visitJson(visit) {
  return {id: visit.id, storeId: visit.store_id, recordedDate: visit.recorded_date,
    verification: visit.verification, paidKrw: visit.paid_krw};
}

function reviewJson(review, url) {
  return {
    id: review.id, storeId: review.store_id, menuId: review.menu_id,
    stars: review.stars, visibility: review.visibility, tags: review.tags,
    ...(review.body === null ? {} : {body: review.body}),
    photoUrl: new URL(`${apiBase}/reviews/${review.id}/photo`, url).href,
  };
}

export async function createVisit(tx, request, url, member, now) {
  const input = await readFields(request, visitFields, ['storeId', 'recordedDate']);
  input.paidKrw ??= null;
  return replay(tx, request, member, url.pathname, input, async () => {
    if (!await one(tx, 'select id from stores where id=$1', [input.storeId])) throw invalid('storeId');
    return visitJson(await one(tx, `
      insert into visits (member_id, store_id, recorded_date, activity_date, paid_krw)
      values ($1,$2,$3,$4,$5) returning ${visitColumns}
    `, [member, input.storeId, input.recordedDate, koreanDay(now), input.paidKrw]));
  });
}

export async function createReview(tx, request, url, member) {
  const input = await readFields(request, newReviewFields,
    ['visitId', 'menuId', 'foodUploadId', 'stars', 'visibility']);
  input.body ??= null;
  input.tags ??= [];
  return replay(tx, request, member, url.pathname, input, async () => {
    const visit = await one(tx, 'select store_id from visits where id=$1 and member_id=$2 for update',
      [input.visitId, member]);
    if (!visit) throw new ApiError(422, 'VISIT_MISMATCH', '내 방문 기록을 선택해 주세요.', 'visitId');
    if (!await one(tx, 'select id from menus where id=$1 and store_id=$2', [input.menuId, visit.store_id])) {
      throw invalid('menuId');
    }
    const asset = await consumeUpload(tx, input.foodUploadId, member);
    const {id} = await one(tx, `
      insert into reviews (member_id, store_id, visit_id, menu_id, food_asset_id, stars, visibility, body, tags)
      values ($1,$2,$3,$4,$5,$6,$7,$8,$9) returning id
    `, [member, visit.store_id, input.visitId, input.menuId, asset, input.stars,
      input.visibility, input.body, input.tags]);
    const xp = await one(tx, 'select * from award_visit_xp($1,$2)', [input.visitId, member]);
    return {reviewId: id, grantedXp: xp.granted, xpStatus: xp.status};
  });
}

export async function getReview(tx, id, member, url) {
  const review = await one(tx, `
    select id, store_id, menu_id, stars, visibility, body, tags from reviews
    where id=$1 and deleted_at is null and (member_id=$2 or visibility='public')
  `, [id, member]);
  if (!review) throw notFound();
  return reviewJson(review, url);
}

export async function getPhoto(tx, id, member) {
  const photo = await one(tx, `
    select u.final_bytes from reviews r join food_uploads u on r.food_asset_id=u.asset_id
    where r.id=$1 and r.deleted_at is null and (r.member_id=$2 or r.visibility='public')
  `, [id, member]);
  if (!photo) throw notFound();
  return photo.final_bytes;
}

async function lockReviewVisit(tx, id, member) {
  const visit = await one(tx, `
    select v.id from visits v join reviews r on r.visit_id=v.id
    where r.id=$1 and r.member_id=$2 and r.deleted_at is null for update of v
  `, [id, member]);
  if (!visit) throw notFound();
  const review = await one(tx, 'select * from reviews where id=$1 and deleted_at is null for update', [id]);
  if (!review) throw notFound();
  return review;
}

export async function patchReview(tx, request, id, member, url) {
  const patch = await readFields(request, reviewFields);
  const review = await lockReviewVisit(tx, id, member);
  let asset = review.food_asset_id;
  if (patch.foodUploadId) {
    const current = await one(tx, 'select id from food_uploads where asset_id=$1', [asset]);
    if (patch.foodUploadId !== current?.id) asset = await consumeUpload(tx, patch.foodUploadId, member);
  }
  const updated = await one(tx, `
    update reviews set food_asset_id=$2, stars=$3, visibility=$4, body=$5, tags=$6
    where id=$1 returning id, store_id, menu_id, stars, visibility, body, tags
  `, [id, asset, patch.stars ?? review.stars, patch.visibility ?? review.visibility,
    patch.body ?? review.body, patch.tags ?? review.tags]);
  return reviewJson(updated, url);
}

export async function deleteReview(tx, id, member) {
  const owned = await one(tx, 'select deleted_at from reviews where id=$1 and member_id=$2', [id, member]);
  if (!owned) throw notFound();
  if (!owned.deleted_at) {
    await tx.query(`
      select id from visits where id=(select visit_id from reviews where id=$1) for update
    `, [id]);
    await tx.query('update reviews set deleted_at=now() where id=$1 and deleted_at is null', [id]);
  }
}

export async function diary(tx, url, member) {
  const month = url.searchParams.get('month');
  if (!/^\d{4}-\d{2}$/.test(month ?? '') || !date(`${month}-01`)) throw invalid('month');
  const first = `${month}-01`;
  const {rows} = await tx.query(`
    select v.id as visit_id, v.recorded_date::text, v.paid_krw, v.verification,
           r.id, r.store_id, r.menu_id, r.stars, r.visibility, r.body, r.tags,
           s.paid_krw as total_paid_krw, s.visits_with_amount
    from visits v join reviews r on r.visit_id=v.id
    join monthly_spend s on s.member_id=v.member_id and s.month_start=$2::date
    where v.member_id=$1 and v.recorded_date >= $2::date
      and v.recorded_date < $2::date + interval '1 month' and r.deleted_at is null
    order by v.recorded_date desc, v.id, r.created_at, r.id
  `, [member, first]);
  const visits = new Map();
  for (const row of rows) {
    if (!visits.has(row.visit_id)) {
      visits.set(row.visit_id, {visit: visitJson({...row, id: row.visit_id}), reviews: []});
    }
    visits.get(row.visit_id).reviews.push(reviewJson(row, url));
  }
  const total = rows[0]?.total_paid_krw;
  return {month, visits: [...visits.values()], visitsWithAmount: Number(rows[0]?.visits_with_amount ?? 0),
    totalPaidKrw: total == null ? null : Number(total)};
}

export async function progress(tx, member, now) {
  const {xp, todaySlotsUsed} = await one(tx, `
    select (select coalesce(sum(l.delta),0)::int from visit_xp_ledger l
      join visit_xp_slots s on s.visit_id=l.visit_id where s.member_id=$1) as xp,
      (select count(*)::int from visit_xp_slots where member_id=$1 and activity_date=$2) as "todaySlotsUsed"
  `, [member, koreanDay(now)]);
  let level = 1;
  while (level < 100 && xp >= xpThreshold(level + 1)) level += 1;
  return {xp, level, todaySlotsUsed, nextLevelXp: level < 100 ? xpThreshold(level + 1) : null,
    title: null, badges: [], missions: []};
}

export async function catalog(tx) {
  const {rows: stores} = await tx.query(`
    select s.id, s.name, s.address, round(avg(r.stars),1)::float as "averageRating",
      count(r.id)::int as "reviewCount"
    from stores s left join reviews r on s.id=r.store_id and r.visibility='public' and r.deleted_at is null
    group by s.id order by s.name, s.id
  `);
  const {rows: menus} = await tx.query('select id, name, store_id as "storeId", null as "priceKrw" from menus order by name, id');
  return {stores, menus};
}
