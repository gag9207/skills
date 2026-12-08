# 한글(HWPX) 보고서 객체로 새 템플릿 만들기

사용자가 「평소 쓰는 보고서 양식」을 .hwpx로 주면 그 디자인을 `templates/<이름>/`으로 옮긴다. 「회색파랑이」를 이렇게 만들었다.

1. **원본 두 가지를 받는다**: .hwpx(구조·수치)와 그것을 한글에서 PDF로 바꾼 파일(눈으로 맞출 기준). PDF가 없으면 사용자에게 만들어 달라고 한다 — HWPX만으로는 실제 모양을 정확히 알 수 없다.
2. **HWPX를 푼다**: zip이다. `Contents/header.xml`에 글꼴·문단 모양·글머리(numbering), `Contents/section0.xml`에 쪽 내용, `BinData/`에 그림.
   - 길이 단위 HWPUNIT ÷ 75 ≈ px. 줄 간격 200% ≈ CSS line-height 2.
   - 글머리 기호가 Wingdings 사설 영역 문자면 바꾼다: U+F071 → ❑, U+F06D → ❍.
   - numbering의 autoIndent=1은 「줄이 바뀌면 글 시작에 맞춤」(내어쓰기) → padding-left + ::before 절대 위치.
   - BMP 그림은 PNG로 바꿔 img/에 의미 있는 이름으로 둔다.
3. **PDF를 쪽별 PNG로 만든다**: `scripts/pdf2png.ps1 -Pdf <원본.pdf> -OutDir <scratchpad>\ref`. 1240px 폭이면 ÷1.5625가 A4 px.
4. **템플릿 폴더를 만든다**: `templates/gray-blue`를 복사해 시작. doc.css의 `@font-face` 별칭을 그 양식의 글꼴로 바꾸고, 쪽 종류마다 section을 하나씩 만든다. 터미널이 채울 곳에는 `data-pno`·`data-hnum`·`data-toc-to`·`data-only`를 단다.
5. **나란히 놓고 맞춘다**: 빌드 → `scripts/print-check.ps1` → 원본 PNG와 같은 크기로 나란히 붙여 본다(System.Drawing으로 두 그림을 한 장에). 위치·크기·굵기·글꼴이 다른 곳을 고치고 반복한다. 다 맞으면 `references/template-<이름>.md`에 수치를 기록한다.

## 자주 걸린 것
- 글꼴이 이상하게 가늘거나 굵으면 먼저 **글꼴이 실제로 잡혔는지** 본다. 브라우저 콘솔에서 같은 글을 `font-family:"그 글꼴",monospace`와 `monospace`로 각각 그려 너비가 같으면 못 찾은 것 → `@font-face local()`로 해결.
- 글꼴에 없는 문자(예: HY신명조 기울임의 `&nbsp;`)는 네모로 나온다 → 일반 공백을 쓰고 감싸는 요소로 간격을 만든다.
- 큰 로마숫자 Ⅰ처럼 글꼴마다 폭이 다른 글자는 `transform:scaleX()`로 원본 비율에 맞춘다.
