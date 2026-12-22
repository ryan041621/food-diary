import {migrationBundle} from './pending_sql.mjs';

async function check() {
  const {digest}=await migrationBundle();
  const project=new URL(process.env.SUPABASE_URL);
  const key=process.env.SUPABASE_PUBLISHABLE_KEY;
  if(project.protocol!=='https:' || !project.hostname.endsWith('.supabase.co') ||
     !key?.startsWith('sb_publishable_')) throw Error();
  const endpoint=new URL('/rest/v1/rpc/food_diary_bundle_id',project.origin);
  const response=await fetch(endpoint,{redirect:'error',signal:AbortSignal.timeout(15000),
    headers:{apikey:key,'cache-control':'no-cache'}});
  if(response.status===404 && (await response.json()).code==='PGRST202'){
    console.log('SQL 묶음 적용 기록 없음 · 운영 전환 대기');
    return 1;
  }
  if(!response.ok) throw Error();
  if(await response.json()!==digest){
    console.log('적용된 SQL 묶음이 현재 브랜치와 다릅니다. 운영 전환 대기');
    return 1;
  }
  console.log('SQL 묶음 일치 · 별도로 앱 동작과 권한을 점검하세요.');
  return 0;
}
try {process.exitCode=await check();}
catch { console.error('SQL 적용 여부 확인 불가 · 연결과 프로젝트 설정 확인 필요');process.exitCode=2; }
