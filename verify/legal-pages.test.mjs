import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {test} from 'node:test';
import {build, output, page} from '../scripts/legal-pages.mjs';

test('QA-132 앱의 약관·처리방침이 원본 문서와 같다', () => {
  assert.equal(readFileSync(new URL('../'+output, import.meta.url), 'utf8'), build());
});

test('QA-132 운영자 정보는 한 곳에서 채우고 내부 메모는 앱에 싣지 않는다', () => {
  const blank = build({operator: '', email: '', effectiveDate: '2027-01-02'});
  assert.match(blank, /이름 등록 예정/);
  assert.match(blank, /legalVersion = '2027-01-02'/);
  assert.doesNotMatch(blank, /Ryan|Claude|결정 내용|운영 메모|legal-info\.json\)|「|–|—/);
  const filled = build({operator: '홍길동', email: 'help@example.org', effectiveDate: '2027-01-02'});
  assert.doesNotMatch(filled, /등록 예정/);
  assert.equal(filled.match(/help@example\.org/g).length, 2);
});

test('QA-132 표는 목록으로 바꾸고 모르는 자리 표시는 거절한다', () => {
  const info = {operator: 'A', email: 'B', effectiveDate: '2027-01-02'};
  assert.equal(page('x\n## 1. 표\n\n| 목적 | 항목 | 필수 |\n|---|---|---|\n| 가입 | 메일 | 예 |\n|  | 이름 | 아니오 |', info, '1. '),
    '## 1. 표\n\n### 가입\n- 항목: 메일\n- 필수: 예\n- 항목: 이름\n- 필수: 아니오');
  assert.throws(() => page('x\n## 1. 끝\n[미정 값]', info, '1. '), /채우지 않은 자리/);
});
