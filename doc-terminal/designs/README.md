# 서식 디자인 모음 (designs/)

보고서의 **표지 · 개요(소제목) · 문단 글머리표 · 표 · 참고 상자** 디자인을 종류별 CSS 파일로 따로 관리한다. build.ps1이 이 폴더를 모두 읽어 터미널에 넣고, 사용자는 터미널 위쪽 「서식」 줄이나 「서식 디자인」 탭에서 고른다. 고른 것은 화면과 PDF에 바로 적용된다.

```
designs/
├── cover/    A.css + A.html (표지 1안) · B.css + B.html (표지 2안) · img/ (표지 그림)
├── heading/  gb.css (회색파랑이) · plain.css (단정형) · band.css (파랑 띠형)
├── bullet/   gb.css (회색파랑이 ❑❍-ㆍ) · gov.css (공문서형 □○-·) · arrow.css (화살표형 ▶▸–·)
├── table/    gb.css (회색파랑이) · line.css (선형) · blue.css (파랑 머리)
└── box/      gb.css (회색 상자) · line.css (선 상자) · band.css (파랑 띠) — 관련 규정·근거 같은 참고 문구
```

## 새 디자인 넣기

1. 같은 종류의 파일 하나를 복사해 새 이름으로 저장한다(파일 이름 = 디자인 id, 영문 소문자 권장).
2. 맨 위 주석의 `@` 줄을 고친다.
   ```css
   /* 설명은 자유롭게
   @label 화면에 보일 이름
   @hint 한 줄 설명(무엇이 다른지)
   @format {1}.|{1}.{2}|{3ko}.|{4})     ← 개요(heading)만: 4단계 번호 형식. {n}=그 단계 숫자, {3ko}=가나다
   @order 4                              ← 고르기 목록 순서(작을수록 앞)
   */
   ```
3. 규칙을 고친다. **쪽 안 표기(클래스)는 바꾸지 않는다** — 모든 디자인이 같은 표기를 꾸민다.
   | 종류 | 쪽 안 표기 |
   |---|---|
   | 개요 | `<div class="d-h l1~l4"><b class="n" data-hnum="1~4"></b><span class="t">제목</span></div>` |
   | 글머리표 | `<p class="d-b1~d-b4">`, 참고 `<p class="d-bn">` (기호는 `::before`) |
   | 표 | `<table class="d-t">` 안 `th`·`td` (`caption` 선택) |
   | 참고 상자 | `<div class="d-refbox"><div class="hd">※ 관련 규정 <span>(출처)</span></div><p>규정 1</p><p>규정 2</p></div>` (`p`마다 「-」가 붙음) |
   | 표지 | `<section class="page" data-sec="cover" data-cover="id">` — `id.html`에 견본 쪽을 함께 둔다 |
4. 다시 빌드하면 터미널에 나타난다. 프로젝트 하나에만 쓸 디자인은 그 프로젝트의 `원본/designs/<종류>/`에 두면 된다(같은 이름이면 이쪽이 이김).

## 지킬 것

- 개요 디자인: `.d-h.l1`(개요 2수준) 위 여백은 44px 안팎으로 크게, 쪽 맨 위(`.d-h.l1:first-child`)와 머리표 바로 아래(`.d-rh + .d-h.l1`)는 22px로 둔다 — 내용 덩어리가 바뀌는 것이 한눈에 보이게(사용자 요청).
- 개요·글머리표·표·참고 상자 CSS는 build가 `[data-d-heading="gb"] .d-h…`처럼 앞에 범위를 붙인다. 그래서 **평범한 규칙만** 쓴다: `@media`·`@font-face` 금지, 괄호 안 쉼표(`:is(a,b)`) 금지.
- 글꼴·색은 템플릿 doc.css의 변수를 쓴다: `--blue`(강조색) `--myeong` `--jungo` `--malgun` `--head` `--sym`. 다른 템플릿에서도 쓰이도록 `var(--blue,#03689D)`처럼 기본값을 붙인다.
- 칸·문단 정렬(`data-al`·`data-va`)과 한 줄 입력(`data-fit`)은 터미널이 디자인보다 우선해 적용한다. 디자인에서 `!important`를 쓰지 않는다.
- 표지 CSS는 범위 없이 그대로 들어가므로 클래스 이름을 표지마다 다르게(`d-ca-…`, `d-cb-…`) 짓는다.
- 표지 견본(`id.html`)은 `pages.html`에 `<!--{{COVERS}}-->` 자리가 있고 그 표지가 아직 없을 때만 build가 끼워 넣는다. 문서에 맞게 내용을 채운 표지는 `pages.html`에 직접 둔다.
