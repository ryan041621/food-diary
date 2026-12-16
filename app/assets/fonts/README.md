# DiaryHangul

[Noto Sans CJK KR Regular 2.004](https://github.com/notofonts/noto-cjk/tree/Sans2.004)에서 한글과 일부 기호를 추출했습니다. 원본의 저작권과 SIL Open Font License 1.1은 [OFL.txt](OFL.txt)에 있으며 앱에도 함께 배포합니다.

Debian의 fonts-noto-cjk와 fonttools를 사용해 이 디렉터리에서 다시 생성할 수 있습니다. 앱 빌드에는 별도 설치가 필요 없습니다. 다른 TTC 버전을 사용할 경우 1번 글꼴이 한국어 Regular인지 확인합니다.

```sh
pyftsubset /usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc \
  --font-number=1 --no-hinting --name-IDs=0,1,2,3,4,5,6,13,14 \
  --unicodes=U+1100-11FF,U+3130-318F,U+A960-A97F,U+AC00-D7A3,U+D7B0-D7FF,U+20A9,U+FFE6,U+3000-3002,U+00B7,U+2026,U+2605-2606 \
  --output-file=DiaryHangul.otf
```

교체 시 현대 한글 11,172자, 자모, 호환 자모 및 확장 자모를 확인합니다.

```python
from fontTools.ttLib import TTFont
cmap = TTFont('DiaryHangul.otf').getBestCmap()
for start, end in [(0xAC00, 0xD7A3), (0x1100, 0x11FF), (0x3131, 0x318E),
                   (0xA960, 0xA97C), (0xD7B0, 0xD7C6), (0xD7CB, 0xD7FB)]:
    assert all(code in cmap for code in range(start, end + 1))
```
