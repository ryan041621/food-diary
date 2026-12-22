// docs/privacy-policy.md·docs/terms.md를 앱에서 보여 줄 app/lib/legal_text.dart로 옮긴다.
// 운영자 이름·문의 이메일·시행일은 docs/legal-info.json에서만 고친다.
// node scripts/legal-pages.mjs [--check]
import {readFileSync, writeFileSync} from 'node:fs';
import {pathToFileURL} from 'node:url';

const root = new URL('../', import.meta.url);
const read = path => readFileSync(new URL(path, root), 'utf8');
export const output = 'app/lib/legal_text.dart';

const cells = line => line.split('|').slice(1, -1).map(cell => cell.trim());

// 좁은 화면에서 읽을 수 있게 표를 '소제목 + 항목' 목록으로 바꾼다.
function flatten(lines) {
  const result = [];
  for (let i = 0; i < lines.length; i++) {
    if (!lines[i].startsWith('|')) { result.push(lines[i]); continue; }
    const header = cells(lines[i]);
    let title = '';
    for (i += 2; lines[i]?.startsWith('|'); i++) {
      const row = cells(lines[i]);
      if (row.length !== header.length) throw new Error('표 열 수 불일치: '+lines[i]);
      if (row[0] && row[0] !== title) result.push('### '+(title = row[0]));
      if (header.length === 2) result.push(row[1]);
      else row.slice(1).forEach((cell, n) => result.push('- '+header[n+1]+': '+cell));
    }
    i--;
  }
  return result;
}

export function page(source, info, start) {
  const from = source.indexOf('\n## '+start);
  if (from < 0) throw new Error('본문 시작을 찾지 못했어요: '+start);
  const body = source.slice(from+1).split('\n').filter(line => !line.startsWith('>'));
  const text = flatten(body).join('\n')
    .replaceAll('[운영자 이름]', info.operator || '푸드다이어리 운영자(이름 등록 예정)')
    .replaceAll('[문의 이메일]', info.email || '등록 예정')
    .replaceAll('[앱 게시일]', info.effectiveDate)
    .replace(/\[([^\]]+)\]\([^)]+\)/g, '$1')
    // 앱 내장 글꼴에 없는 문장부호
    .replaceAll('「', '').replaceAll('」', '').replaceAll('–', '~').replaceAll('—', '·')
    .replace(/\n{3,}/g, '\n\n').trim();
  const left = text.match(/\[[^\]]*\]|\bD\d\b|\bT\d\b/);
  if (left) throw new Error('채우지 않은 자리: '+left[0]);
  if (text.includes("'''")) throw new Error('본문에 따옴표 세 개를 쓸 수 없어요');
  return text;
}

export function build(info = JSON.parse(read('docs/legal-info.json'))) {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(info.effectiveDate)) throw new Error('effectiveDate 형식을 확인해 주세요');
  return `// scripts/legal-pages.mjs가 만든 파일입니다. 직접 고치지 마세요.
// 원본: docs/privacy-policy.md · docs/terms.md · docs/legal-info.json
const legalVersion = '${info.effectiveDate}';

const termsText = r'''
${page(read('docs/terms.md'), info, '제1조')}
''';

const privacyText = r'''
${page(read('docs/privacy-policy.md'), info, '1. ')}
''';
`;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  if (process.argv.includes('--check')) {
    if (read(output) !== build()) {
      console.error('앱의 약관 문서가 원본과 달라요. node scripts/legal-pages.mjs를 실행해 주세요.');
      process.exitCode = 1;
    }
  } else writeFileSync(new URL(output, root), build());
}
