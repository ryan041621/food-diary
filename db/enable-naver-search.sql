-- DEV-071 · 한국 시간 기준 하루 1,000회. 기존 사용량과 사용일은 유지합니다.
-- Worker의 예산 키에 대한 SHA-256 검증값만 사용합니다.
insert into food_diary.naver_budget (singleton, secret_hash, daily_limit)
values (true, decode('2c40eec4aadada34199c653bfef12f9d626306b8ab44eba4deaa4ad4045e1d64', 'hex'), 1000)
on conflict (singleton) do update
set secret_hash = excluded.secret_hash,
    daily_limit = excluded.daily_limit
returning daily_limit;
