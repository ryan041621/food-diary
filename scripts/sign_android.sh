#!/usr/bin/env bash
# 안드로이드 시험 설치 파일을 고정 키로 다시 서명해 기존 앱 위에 업데이트되게 한다.
# 사용: scripts/sign_android.sh <서명 폴더> <입력.apk> <출력.apk>
# 서명 폴더는 공개 저장소에 올리지 않는다: current.keystore, previous-0.1.2.keystore, lineage
set -euo pipefail
keys=$1 input=$2 output=$3
expected=ef3ede7af2c5e728e9a31efeae6a6634406a9a402aef96dcf81d2a068ff34fa3
tools=$(ls -d "${ANDROID_HOME:?}"/build-tools/* | sort -V | tail -1)
pass=(--ks-pass pass:android --key-pass pass:android) # Android debug 키의 공통 암호

# 0.1.2만 다른 키로 서명됐다. lineage가 두 키를 이어 줘서 Android 9 이상은 어느 버전에서든 업데이트된다.
"$tools/apksigner" sign --lineage "$keys/lineage" --rotation-min-sdk-version 28 --out "$output" \
  --ks "$keys/previous-0.1.2.keystore" "${pass[@]}" \
  --next-signer --ks "$keys/current.keystore" "${pass[@]}" "$input"
"$tools/apksigner" verify --min-sdk-version 28 --print-certs "$output" | grep -q "$expected" ||
  { echo "서명 키가 다릅니다: $output" >&2; exit 1; }
echo "서명 확인: $output"
