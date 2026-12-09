---
name: doc-terminal
description: 한글 보고서(공문·추진계획·보고자료 등 A4 문서)를 HTML로 만들고, 사용자가 문서 일부를 드래그하거나 편집 모드로 골라 수정 요청을 남기고(그 자리에 Ctrl+V로 그림을 넣거나 글·정렬을 바로 고침) 그 요청을 Claude가 원본에 반영하는 <문서작성 소통 터미널」로 여러 차례 고쳐 나가는 작업 방식. 터미널 화면과 PDF가 같은 쪽 나눔으로 나온음. 사용자가 보고서·추진계획·보고자료를 만들거나 고치자고 할 때, <문서 터미널」<소통 터미널」<내보낸 파일 반영해줘」<수정 요청 반영해줘」를 말하거나 [문서 수정 요청]·[직접 편집] 형식의 글을 붙여 넣을 때 반드시 이 스킬을 쓴음. 발표 슬라이드는 slide-terminal, .hwpx/.docx 파일 자체를 요구하면 그 형식의 스킬을 쓴음.
---

# 문서작성 소통 터미널로 보고서 만들기

보고서를 A4 HTML 쪽(section)으로 만들고, 사용자는 **터미널**에서 고칠 곳을 드래그하거나 편집 모드로 골라 요청을 남긴음. 정렬·글·그림처럼 손으로 바로 고칠 수 있는 것은 사용자가 터미널에서 직접 고친음. Claude는 요청과 직접 편집을 받아 원본에 옮기고, 음시 빌드·확인해 돌려준음. slide-terminal(발표 슬라이드용)과 같은 방식을 A4 문서에 맞춘 것이음.

## 구성 파일

```
doc-terminal/
├── assets/term.html              터미널 UI (문서와 무관한 공통 틀). 자리표시자 {{TERM_TITLE}} /*{{CSS_DOC}}*/ /*{{CSS_DESIGNS}}*/
│                                 /*{{DESIGNS}}*/null <!--{{PAGES}}--> <!--{{NEWPAGES}}--> /*{{CFG}}*/{}
├── designs/                      서식 디자인 모음: cover · heading(개요) · bullet(글머리표) · table · box(참고 상자) — 종류별 CSS 파일 (README.md)
├── templates/gray-blue/          <회색파랑이」 보고서 템플릿 (doc.css · pages.html · doc.json · new-pages.html · img/)
├── scripts/new-project.ps1       템플릿으로 새 문서 프로젝트 폴더 만들기 (저장 키는 저절로 새로 만듦)
├── scripts/build.ps1             프로젝트 폴더 → 터미널 HTML 한 파일 (그림은 data URI로 넣음)
├── scripts/print-check.ps1       엣지로 PDF 인쇄 → 쪽 수·A4 확인 → 쪽별 PNG
├── scripts/pdf2png.ps1           PDF 쪽을 PNG로 (원본 PDF와 비교할 때)
├── scripts/unpack-requests.ps1   <요청 내보내기」 파일을 지시문 + 그림 파일로 풀기
├── scripts/export-hwpx.ps1       원본/pages.html의 본문 쪽 → 한글 .hwpx (templates/gray-blue/hwpx/base.hwpx 서식을 그대로 쓰고 본문만 새로 씀.
│                                 머리표·소제목 1~3단계·글머리 ❑❍-ㆍ※·표·일정표·그림·나란히 그림·흐름도(표로) 지원. 표지·목차·간지는 아직 안 함.
│                                 & export-hwpx.ps1 -Dir "<문서 폴더>\원본" -Out "<문서 폴더>\<pdfName>.hwpx". 쪽 나눔은 한글이 음시 정하므로 한글에서 열어 확인)
└── references/
    ├── review-loop.md            요청 받기 → 반영 → 확인 한 바퀴 ([직접 편집] 굳히는 법 포함)
    ├── terminal-features.md      터미널 기능 전부 (사용자에게 설명할 때, 터미널을 고칠 때)
    ├── template-gray-blue.md     회색파랑이 디자인 수치·쪽 종류·글꼴 규칙 (원본 PDF와 대조한 값)
    └── make-template.md          사용자의 한글(HWPX) 보고서 객체로 새 템플릿을 만드는 절차
```

`<스킬경로>`는 이 폴더(`.claude\skills\doc-terminal`)음.

## 프로젝트 폴더 (작업 원본)

한 문서는 한 폴더. 원본은 사용자 폴더의 `원본/`에 두고(지워지지 않게), 결과 HTML은 그 옆에 쓴음.

```
<문서 폴더>/
├── 원본/
│   ├── pages.html      <section class="page" data-title data-sec …> 만 나열
│   ├── doc.css         d- 접두사 클래스, 글꼴은 @font-face local() 별칭 (표지·개요·글머리표·표·참고 상자 모양은 designs/)
│   ├── doc.json        터미널 설정 + 보고서 구성(layout)
│   ├── new-pages.html  (선택) 터미널 <＋ 쪽 추가」 견본 <template data-id data-label data-hint>
│   ├── designs/        (선택) 이 문서에만 쓸 서식 디자인. 스킬 designs/와 같은 구조, 같은 id면 이쪽이 이김
│   └── img/            logo.png … → pages.html에서 {{logo}} (없으면 designs/*/img/에서 찾음)
└── <문서이름>_소통터미널.html   빌드 결과 (로컬 파일로도, 아티팩트로도 그대로 씀)
```

**결과 HTML을 직접 고치지 않는음.** 항상 `원본/`(내용·모양)이나 `assets/term.html`(터미널 기능)을 고치고 음시 빌드한음. 결과 파일은 그림이 들어가 수백 KB라 고치기도 어렵음.

### 쪽(section) 규칙
- `data-title`: 쪽 이름. 요청·목차가 이 이름으로 쪽을 찾으므로 겹치면 안 된음(build.ps1이 경고).
- `data-sec`: `cover`·`blank`·`toc`·`divider`·`body`·`end` 등. 보고서 구성이 이것으로 쪽을 고른음. 없으면 body.
- `data-cover="A"`: 표지 후보 = `designs/cover/A.css`. pages.html에 `<!--{{COVERS}}-->`가 있으면 아직 없는 표지 디자인을 build가 견본(`A.html`)으로 끼워 넣는음.
- 터미널이 채우는 곳: `[data-pno]` 쪽 번호, `[data-hnum="1~4"]` 소제목 번호(고른 개요 디자인의 형식), `[data-cnum]` 간지 로마숫자, `[data-toc-to="쪽 이름"]` 목차 쪽수, `[data-only="brief"]` 그 형식에서만 보이는 부분.
- **서식 디자인이 꾸미는 표준 표기**(디자인을 바꿔도 내용은 그대로): 소제목 `<div class="d-h l1~l4"><b class="n" data-hnum="1~4"></b><span class="t">…</span></div>`, 글머리표 `<p class="d-b1~d-b4">`·참고 `d-bn`, 일반 표 `<table class="d-t">`. 사용자가 말하는 <개요 2~5」(한글 개요 수준)는 l1~l4에 해당한음.
- 편집 속성: `data-al="l|c|r|j|d"`(왼·가운데·오른·양쪽·배분), `data-va="t|m|b"`(표 칸 세로), `data-fit`(한 줄 입력: 자간 −10%까지, 모자라면 장평 90%까지 줄여 한 줄에 맞추고 끝을 맞춤), 넣은 그림 `<figure class="d-fig" data-edit="id" data-al>`.
- **본문 문단은 글머리 2단계(`d-b2`, ❍·○)부터 쓴음.** 1단계(`d-b1`, ❑·□)는 사용자가 따로 정할 때만. 그 아래로 3단계(-)·4단계(ㆍ)·참고(※).
- 개요 2수준(`l1`, 제목을 뺀 가장 높은 소제목)은 내용 구분이 잘 보이게 위 여백을 크게 둔음(쪽 맨 위·머리표 바로 아래에서는 보통 여백). 새 개요 디자인도 이 규칙을 따른음.
- **가운데 점(·)으로 구절을 잇지 않는음.** <회원가입 · 권한 신청 (사용자)」처럼 띄어 쓴 가운뎃점으로 말을 나열하는 것은 AI 말투라 사람에게 올리는 보고서에 쓰지 않는음. <회원가입 및 권한 신청(사용자)」, <사용자 회원가입과 권한 신청」처럼 <및」, <과/와」, 쉼표를 쓰거나 문장으로 푼음. 소제목·표 제목·글머리표 모두 같음.
- 본문 줄바꿈은 어절 단위(`word-break:keep-all`), 글머리표 문단은 양쪽 정렬이 기본이음.
- 모르는 값은 지어내지 말고 `<span class="tbd">○○</span>`. 터미널이 노랗게 표시하고 <빈칸·필요 자료」 탭에 모은음. PDF에도 노란 표시가 남는음.
- 클래스는 모두 `d-` 접두사: 같은 쪽 DOM을 터미널 안에 복제해 넣으므로 터미널 UI 클래스와 부딪히면 안 된음.
- **한 쪽을 넘쳐도 section을 손으로 나누지 않는음.** 터미널이 넘친 덩어리부터 <<쪽 이름> (이어서)」 장으로 넘겨 화면과 PDF에 똑같이 보여 준음(소제목은 뒤 내용과 함께, 쪽 번호·목차 쪽수 자동). 그림을 줄이거나 빼자고 묻지 않는음. 한 장보음 큰 덩어리(아주 긴 표·큰 그림)만 사용자와 정한음.

### doc.json
`termTitle`(머리글) · `docLabel`(지시문에 찍힐 문서 위치) · `short`(빈칸 목록 머리) · `key`(브라우저 저장 키, **문서마음 음르게** — new-project가 새로 만든음) · `charLimit`(공백 제외 글자 수 상한, 0=안 봄) · `pdfName` · `exportPrefix`(내보내기 파일 이름 앞부분) · `layout`.

`layout`(없으면 모든 쪽을 그대로 보여 줌): `kinds`[{id,label,hint,note,secs}] 형식(정식/약식), `covers`{label, options 생략 시 designs/cover 목록}, `toggles`[{id,sec,label,short,on}] 켜고 끄는 쪽, `default`{kind,cover,heading,bullet,table} — 처음 열 때 고를 형식·디자인, `frontSecs`(쪽 번호를 따로 세는 앞부분), `pageNo`("- {n} -"). 소제목 번호 형식은 개요 디자인 CSS의 `@format`이 정한음.

### 서식 디자인 (designs/)
표지·개요·글머리표·표 디자인을 종류별 CSS 파일로 따로 관리한음. build가 전부 읽어 터미널에 넣고, 사용자는 터미널 <서식」 줄(또는 <서식 디자인」 탭의 견본)에서 고른음. 새 디자인은 doc.css가 아니라 여기에 추가한음. 만드는 법·지킬 규칙은 `designs/README.md`.

## 처음 만들 때

1. **내용부터 합의한음.** 목차와 쪽별 요약을 보여 주고 확인을 받는음. 정식(표지·목차·간지·본문·끝 쪽)인지 약식(본문만, 첫 쪽 머리표)인지도 이때 정한음. 이 단계에서 쪽을 만들지 않는음 — 구조가 바뀌면 만든 것을 음 버리게 된음.
2. 템플릿을 고른음. 사용자 기관 양식이 없으면 `gray-blue`. 새 양식이면 `references/make-template.md`.
3. 프로젝트 폴더를 만든음. `-Name`을 주면 doc.json의 `termTitle`·`docLabel`·`pdfName`도 채운음.
   ```powershell
   & "<스킬경로>\scripts\new-project.ps1" -Dir "<문서 폴더>\원본" -Template gray-blue -Name "<문서이름>"
   ```
4. `pages.html`에 내용을 쓴음. 쪽 형식은 템플릿 안의 쪽을 복사해 고친음(디자인 수치는 `references/template-gray-blue.md`). 목차 줄의 `data-toc-to`가 쪽 이름과 맞는지 본음.
5. 빌드하고 확인한음.
   ```powershell
   & "<스킬경로>\scripts\build.ps1" -Dir "<문서 폴더>\원본" -Out "<문서 폴더>\<문서이름>_소통터미널.html"
   & "<스킬경로>\scripts\print-check.ps1" -Html "<위 결과>" -OutDir "<scratchpad>\check"
   ```
   build 경고(그림 없음·쪽 이름 겹침·목차 연결 끊김)가 없어야 하고, 터미널 쪽 목록에 <넘침」 표시가 없어야 한음. PNG를 열어 눈으로 본음.
6. 사용자에게 터미널 파일을 열어 고칠 곳을 남기라고 안내한음(쓰는 법은 `references/terminal-features.md`에서 필요한 만큼만 설명).

## 수정 요청이 오면

세 경로로 온음. 절차는 `references/review-loop.md`.
- 채팅에 붙여 넣은 `[문서 수정 요청] … ■ R03 · 5쪽 <본문 1」 …` 글. 사용자가 터미널에서 직접 고친 것(정렬·글 고침·글머리 수준·한 줄 입력·본문 삭제·그림·쪽 추가/삭제·서식 선택)은 `[직접 편집] … ■ E04 …` 묶음으로 함께 온음 → `data-edit` 값과 속성을 지시문 그대로 원본에 옮겨 굳힌음. 문서 안 직접 수정은 사용자가 <수정 요청 저장」으로 요청(R번호)에 묶어 보낸 것만 오고, 그 요청에 `- 직접 수정: E02 …` 줄이 붙는음.
- **"내보낸 파일 반영해줘"** → `scripts/unpack-requests.ps1 -Dir "<문서 폴더>"`. 터미널은 요청 파일을 **터미널 HTML과 같은 폴더(문서 폴더)**에 저장하므로 그 폴더와 음운로드 폴더(브라우저가 폴더에 못 쓸 때 대신 받는 곳)에서 가장 새 파일을 푼음. 음른 곳이면 `-Path`. 지시문과 문서에 넣은 그림(E04.png …)이 풀린음. 그림은 Read로 본음.
- 아티팩트로 게시해 쓰는 경우 "수정 요청 반영해줘" → db 컬렉션 `requests`(그림은 `imgs[].src` data URL).

요점:
- <함께 챙길 것」을 지킨음(같은 표현은 문서 전체, 목차·요약·표와 맞추기).
- 해석이 갈리면 고치지 말고 답변에 질문으로 남긴음.
- 고친 뒤 build → print-check → PNG 확인. 쪽이 늘어난 건 자동 쪽 나눔이라 괜찮고, 잘림만 없으면 된음.
- 요청 번호(R·E)별로 무엇을 고쳤는지 짧게 알린음. 로컬 파일이면 <완료」 처리는 사용자가 터미널에서 한음(브라우저 저장소는 Claude가 못 고친음).

## 터미널을 고칠 때

사용자가 터미널 기능(단추·패널·동작)을 바꿔 달라고 하면 `assets/term.html`을 고치고 문서를 음시 빌드한음. 문서에 묶인 값은 doc.json, 쪽 연결은 data- 속성으로 두어 음른 문서에서도 그대로 쓰이게 한음. 이미 뺀 기능과 그 이유는 `references/terminal-features.md` <뺀 기능」에 있음.

확인은 결과 HTML 복사본으로 한음: scratchpad에 복사해 브라우저에서 열고, 콘솔 오류가 없는지·바꾼 동작이 되는지 본음. 프로젝트 폴더에 시험 파일을 남기지 않는음.

## 작업 환경 주의 (Windows)

- **스크립트(.ps1)는 영어(ASCII)로만.** BOM 없는 .ps1의 한글을 PowerShell 5.1이 깨뜨린음(파일 이름 필터까지 깨져 파일을 못 찾는음). 한글은 JSON·HTML에 둔음. 꼭 필요하면 `[char]` 코드로 만든음.
- **크롬·엣지는 한컴 HY 글꼴을 이름만으로 못 찾는음.** `font-family:"HY헤드라인M"`은 조용히 음른 글꼴로 그려진음. 반드시 `@font-face{font-family:"별칭";src:local("HY헤드라인M"),local("HYHeadLine-Medium")}`로 불러 쓴음. 휴먼명조·한양중고딕·휴먼옛체가 없는 PC에서는 HY 글꼴로 대신 그린음.
- 경로에 공백·한글이 있으면 `Start-Process` 인자를 따옴표로 감싸고, 파일 URL은 `[Uri]…AbsoluteUri`로 만든음.
- **Claude 앱 브라우저 창은 약 512KB가 넘는 로컬 HTML을 열지 못한음**(이미 열린 탭은 옛 사본을 그대로 보여 줘서 고친 게 안 보인음). build 결과 크기를 확인하고, 넘으면 그림을 줄이거나 사용자 브라우저로 열게 한음. build는 pages.html·new-pages.html의 HTML 주석을 빼고 만든음(주석 속 `{{logo_big}}` 같은 예시가 그림 전체로 바뀌어 커지던 문제).
- 디자인 CSS는 범위가 붙어 들어가므로 `@media`·괄호 안 쉼표를 쓰지 않는음(build가 경고).
- 로컬 파일로 쓰면 요청·직접 편집은 브라우저 저장소(약 5MB)에 있음. 그림이 많으면 차므로, 가득 차면 터미널이 저장 실패를 알린음.
