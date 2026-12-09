# export-hwpx.ps1 - document project (pages.html) -> Hangul .hwpx
# Keeps the template's styles (fonts, paragraph/char shapes, outline numbering, bullets, borders)
# and rebuilds only the body text. Body pages only (data-sec="body"); covers/toc/dividers are not exported.
#   & export-hwpx.ps1 -Dir "<doc>\src" -Out "<doc>\name.hwpx" [-Template base.hwpx]
# ASCII only (PowerShell 5.1 breaks non-ASCII in BOM-less scripts). Korean text comes from pages.html.
param(
  [Parameter(Mandatory=$true)][string]$Dir,
  [Parameter(Mandatory=$true)][string]$Out,
  [string]$Template = '',
  [string]$Terminal = ''    # built terminal HTML; its one-line fit results (data-fit) become char spacing / ratio. Default: newest terminal .html next to -Dir
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem, System.Drawing
$skill = Split-Path -Parent $PSScriptRoot
if (-not $Template) { $Template = Join-Path $skill 'templates\gray-blue\hwpx\base.hwpx' }
$INV = [Globalization.CultureInfo]::InvariantCulture
$UTF8 = New-Object Text.UTF8Encoding $false
function Read-Utf8($p) { [IO.File]::ReadAllText($p, [Text.Encoding]::UTF8) }
function Esc([string]$s) { [Security.SecurityElement]::Escape($s) }
function Dec([string]$s) { [Net.WebUtility]::HtmlDecode($s) }
function Num([double]$d) { $d.ToString('0.######', $INV) }

# ---------- page geometry (HWPUNIT; 1px at 96dpi = 75) ----------
$HPX = 75
$TEXTW = 48190          # A4 width 59528 - margins 5669*2

# ---------- unpack template ----------
$work = Join-Path ([IO.Path]::GetTempPath()) ('hwpx-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
[IO.Compression.ZipFile]::ExtractToDirectory($Template, $work)
$header = Read-Utf8 "$work\Contents\header.xml"
$secXml = Read-Utf8 "$work\Contents\section0.xml"
$hpf = Read-Utf8 "$work\Contents\content.hpf"

# template paragraphs (raw, without repeated xmlns)
[xml]$sx = $secXml
$PROTO = @($sx.DocumentElement.ChildNodes | ForEach-Object { [regex]::Replace($_.OuterXml, ' xmlns:\w+="[^"]*"', '') })
function Find-Proto([scriptblock]$test, [string]$what) {
  foreach ($p in $PROTO) { if (& $test $p) { return $p } }
  throw "template part not found: $what"
}
$pFirst = $PROTO[0]
$secRun = [regex]::Match($pFirst, '(?s)<hp:run [^>]*>\s*<hp:secPr.*?</hp:run>').Value
$pnum = [regex]::Match($pFirst, '<hp:ctrl><hp:pageNum [^>]*/></hp:ctrl>').Value
if (-not $secRun) { throw 'template secPr not found' }
$secRun += '<hp:run charPrIDRef="9">' + $pnum + '</hp:run>'
$pHead = Find-Proto { param($p) $p -match 'colCnt="2"' -and $p -match 'styleIDRef="2"' -and $p -match 'binaryItemIDRef' } 'report header table'
$pL1 = Find-Proto { param($p) $p -match '<hp:rect' -and $p -match 'styleIDRef="3"' } 'heading level 1'
$pL2 = Find-Proto { param($p) $p -match '<hp:rect' -and $p -match 'styleIDRef="4"' } 'heading level 2'
$pL3 = Find-Proto { param($p) $p -match '<hp:rect' -and $p -match 'styleIDRef="5"' } 'heading level 3'
# reference boxes (div.d-refbox): the template's two boxes, cloned and refilled
#   title box: 4x3 table whose gray title cell (borderFill 9) sits on the top border
#   dash box : 1x1 table, dashed border, light sky fill (borderFill 41)
$pBoxTitle = Find-Proto { param($p) $p -match 'rowCnt="4" colCnt="3"' -and $p -match '<hp:tc [^>]*borderFillIDRef="9"' } 'title box (4x3 table)'
$pBoxDash = Find-Proto { param($p) $p -match 'rowCnt="1" colCnt="1"' -and $p -match '<hp:tc [^>]*borderFillIDRef="41"' } 'dash box (1x1 table)'

# ---------- unique ids for cloned / new objects ----------
$script:uid = 1800000000
function Next-Id { $script:uid++; return $script:uid }
function Renew-Ids([string]$x) {
  $x = [regex]::Replace($x, 'instid="\d+"', { param($m) 'instid="' + (Next-Id) + '"' })
  $x = [regex]::Replace($x, '(<hp:(?:container|rect|tbl|pic) id=")(\d{3,})"', { param($m) $m.Groups[1].Value + (Next-Id) + '"' })
  return $x
}
function Set-Texts([string]$x, [string[]]$texts) {
  # replace the n-th non-empty <hp:t> with texts[n]; texts beyond are left
  $script:ti = 0
  return [regex]::Replace($x, '<hp:t>[^<]*</hp:t>', {
      param($m)
      $i = $script:ti; $script:ti++
      if ($i -lt $texts.Count -and $null -ne $texts[$i]) { return '<hp:t>' + (Esc $texts[$i]) + '</hp:t>' }
      return $m.Value
    })
}

# ---------- header additions (char / para shapes, border fills) ----------
function Get-Count([string]$tag) { [int]([regex]::Match($header, '<hh:' + $tag + ' itemCnt="(\d+)"').Groups[1].Value) }
$CHAR0 = Get-Count 'charProperties'
$script:charNext = $CHAR0
$script:paraNext = Get-Count 'paraProperties'
$script:bfNext = (Get-Count 'borderFills') + 1
$script:addChar = New-Object Text.StringBuilder
$script:addPara = New-Object Text.StringBuilder
$script:addBf = New-Object Text.StringBuilder
$script:cache = @{}
function Base-Xml([string]$kind, [int]$id) {
  $re = '(?s)<hh:' + $kind + ' id="' + $id + '".*?</hh:' + $kind + '>'
  $m = [regex]::Match($header, $re)
  if (-not $m.Success) { $m = [regex]::Match($script:addChar.ToString() + $script:addPara.ToString(), $re) }  # a shape added here
  if (-not $m.Success) { throw "$kind $id not in template" }
  return $m.Value
}
function CharPr([int]$base, [bool]$bold = $false, [string]$color = '', [string]$shade = '', [int]$height = 0, [int]$spacing = 0, [int]$ratio = 0) {
  $k = "c|$base|$bold|$color|$shade|$height|$spacing|$ratio"
  if ($script:cache.ContainsKey($k)) { return $script:cache[$k] }
  $x = Base-Xml 'charPr' $base
  $isBold = $x -match '<hh:bold/>'
  if (-not $bold -and -not $color -and -not $shade -and -not $height -and -not $spacing -and -not $ratio -and -not $isBold) { $script:cache[$k] = $base; return $base }
  $id = $script:charNext; $script:charNext++
  $x = [regex]::Replace($x, '^<hh:charPr id="\d+"', '<hh:charPr id="' + $id + '"')
  if ($height) { $x = [regex]::Replace($x, ' height="\d+"', ' height="' + $height + '"', 1) }
  if ($color) { $x = [regex]::Replace($x, 'textColor="[^"]*"', 'textColor="' + $color + '"', 1) }
  if ($shade) { $x = [regex]::Replace($x, 'shadeColor="[^"]*"', 'shadeColor="' + $shade + '"', 1) }
  if ($spacing) { $x = [regex]::Replace($x, '<hh:spacing [^>]*/>', { param($m) [regex]::Replace($m.Value, '="-?\d+"', '="' + $spacing + '"') }) }
  if ($ratio) { $x = [regex]::Replace($x, '<hh:ratio [^>]*/>', { param($m) [regex]::Replace($m.Value, '="\d+"', '="' + $ratio + '"') }) }
  if ($bold -and -not $isBold) { $x = $x.Replace('<hh:underline', '<hh:bold/><hh:underline') }
  if (-not $bold -and $isBold) { $x = $x.Replace('<hh:bold/>', '') }
  [void]$script:addChar.Append($x)
  $script:cache[$k] = $id; return $id
}
function ParaPr([int]$base, [string]$align = '', [int]$line = 0, [int]$left = -1, [int]$intent = 99999, [string]$heading = '', [int]$prev = -1, [string]$wrap = '') {
  $k = "p|$base|$align|$line|$left|$intent|$heading|$prev|$wrap"
  if ($script:cache.ContainsKey($k)) { return $script:cache[$k] }
  $x = Base-Xml 'paraPr' $base
  $id = $script:paraNext; $script:paraNext++
  $x = [regex]::Replace($x, '^<hh:paraPr id="\d+"', '<hh:paraPr id="' + $id + '"')
  if ($align) { $x = [regex]::Replace($x, '<hh:align horizontal="\w+"', '<hh:align horizontal="' + $align + '"') }
  if ($line) { $x = [regex]::Replace($x, '<hh:lineSpacing type="PERCENT" value="\d+"', '<hh:lineSpacing type="PERCENT" value="' + $line + '"') }
  if ($left -ge 0) { $x = [regex]::Replace($x, '<hc:left value="-?\d+"', '<hc:left value="' + $left + '"') }
  if ($intent -ne 99999) { $x = [regex]::Replace($x, '<hc:intent value="-?\d+"', '<hc:intent value="' + $intent + '"') }
  if ($prev -ge 0) { $x = [regex]::Replace($x, '<hc:prev value="-?\d+"', '<hc:prev value="' + $prev + '"') }
  if ($heading) { $x = [regex]::Replace($x, '<hh:heading [^>]*/>', $heading) }
  if ($wrap) { $x = [regex]::Replace($x, 'lineWrap="\w+"', 'lineWrap="' + $wrap + '"') }
  [void]$script:addPara.Append($x)
  $script:cache[$k] = $id; return $id
}
function BorderFill([string]$l, [string]$r, [string]$t, [string]$b, [string]$fill = '') {
  # each side: 'TYPE|width mm|#color' e.g. 'SOLID|0.12|#999999' or 'NONE'
  $k = "b|$l|$r|$t|$b|$fill"
  if ($script:cache.ContainsKey($k)) { return $script:cache[$k] }
  function side($name, $v) {
    if ($v -eq 'NONE' -or -not $v) { return '<hh:' + $name + ' type="NONE" width="0.12 mm" color="#000000"/>' }
    $p = $v.Split('|'); return '<hh:' + $name + ' type="' + $p[0] + '" width="' + $p[1] + ' mm" color="' + $p[2] + '"/>'
  }
  $id = $script:bfNext; $script:bfNext++
  $x = '<hh:borderFill id="' + $id + '" threeD="0" shadow="0" centerLine="NONE" breakCellSeparateLine="0"><hh:slash type="NONE" Crooked="0" isCounter="0"/><hh:backSlash type="NONE" Crooked="0" isCounter="0"/>' +
  (side 'leftBorder' $l) + (side 'rightBorder' $r) + (side 'topBorder' $t) + (side 'bottomBorder' $b) + '<hh:diagonal type="SOLID" width="0.1 mm" color="#000000"/>'
  if ($fill) { $x += '<hc:fillBrush><hc:winBrush faceColor="' + $fill + '" hatchColor="' + $fill + '" alpha="0"/></hc:fillBrush>' }
  $x += '</hh:borderFill>'
  [void]$script:addBf.Append($x)
  $script:cache[$k] = $id; return $id
}

# template ids (gray-blue): body text char 9 (Human Myeongjo 13pt), table text 27 (Malgun 11pt), table head 29 (bold)
$C_BODY = 9; $C_CELL = 27; $C_CELLB = 29
# table text uses the template's paragraph style 2 in Hangul's list, "pyo" (style id 1: paraPr 25 + charPr 10)
$S_CELL = 1; $C_TCELL = 10
$P_PLAIN = 55                    # justify, 200%
# template bullets (heading level is 0-based; paraHead level = it + 1):
#   numbering 32: level 1 = box (Wingdings q), level 2 = circle (Wingdings m)  -> paraPr 72 is level 2 (circle)
#   numbering 5 : level 3 = " - ", level 4 = " . "(middle dot)                -> paraPr 75 / 76
$P_BUL = @{ 'd-b2' = 72; 'd-b3' = 75; 'd-b4' = 76 }
$P_BUL['d-b1'] = ParaPr 72 -heading '<hh:heading type="NUMBER" idRef="32" level="1"/>'
$P_BN = ParaPr 55 -left 4050 -intent -1950          # note line: mark at 54px, text at 80px
$P_CELL_L = ParaPr 25 -align 'LEFT'
$P_CELL_C = ParaPr 25 -align 'CENTER'
$P_CELL_R = ParaPr 25 -align 'RIGHT'
$P_CELL_J = ParaPr 25 -align 'JUSTIFY'
# tables/pictures are placed treat-as-char; the paragraph holding them follows style 1 in Hangul's list, "batanggeul" (style id 0: paraPr 50 + charPr 9). Only the alignment is set.
$P_FIG = @{ 'c' = (ParaPr 50 -align 'CENTER'); 'l' = (ParaPr 50 -align 'LEFT'); 'r' = (ParaPr 50 -align 'RIGHT') }
$P_CAP = ParaPr 55 -align 'CENTER' -line 130
$P_OBJ = ParaPr 50 -align 'LEFT'
$ALIGN = @{ 'l' = 'LEFT'; 'c' = 'CENTER'; 'r' = 'RIGHT'; 'j' = 'JUSTIFY'; 'd' = 'DISTRIBUTE' }

# ---------- images ----------
$script:imgNo = ([regex]::Matches($hpf, 'id="image(\d+)"') | ForEach-Object { [int]$_.Groups[1].Value } | Measure-Object -Maximum).Maximum
$script:imgMap = @{}
$script:hpfAdd = New-Object Text.StringBuilder
function Find-Img([string]$key) {
  foreach ($ext in 'png', 'jpg', 'jpeg', 'gif', 'bmp') {
    $p = Join-Path $Dir "img\$key.$ext"; if (Test-Path $p) { return $p }
  }
  $d = Get-ChildItem (Join-Path $skill 'designs') -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.BaseName -eq $key } | Select-Object -First 1
  if ($d) { return $d.FullName }
  return $null
}
function Add-Img([string]$key) {
  if ($script:imgMap.ContainsKey($key)) { return $script:imgMap[$key] }
  $p = Find-Img $key
  if (-not $p) { Write-Warning "image not found: $key"; return $null }
  $script:imgNo++
  $ext = [IO.Path]::GetExtension($p).TrimStart('.').ToLower(); if ($ext -eq 'jpeg') { $ext = 'jpg' }
  $bid = 'image' + $script:imgNo
  Copy-Item $p "$work\BinData\$bid.$ext"
  $im = [Drawing.Image]::FromFile($p); $w = $im.Width; $h = $im.Height; $im.Dispose()
  [void]$script:hpfAdd.Append('<opf:item id="' + $bid + '" href="BinData/' + $bid + '.' + $ext + '" media-type="image/' + $ext + '" isEmbeded="1"/>')
  $r = @{ id = $bid; w = $w; h = $h }
  $script:imgMap[$key] = $r; return $r
}
function Pic($img, [int]$w) {
  $ow = $img.w * $HPX; $oh = $img.h * $HPX
  $h = [int][Math]::Round($w * $img.h / $img.w)
  $sx = Num ($w / $ow); $sy = Num ($h / $oh)
  return '<hp:pic id="' + (Next-Id) + '" zOrder="0" numberingType="PICTURE" textWrap="TOP_AND_BOTTOM" textFlow="BOTH_SIDES" lock="0" dropcapstyle="None" href="" groupLevel="0" instid="' + (Next-Id) + '" reverse="0">' +
  '<hp:offset x="0" y="0"/><hp:orgSz width="' + $ow + '" height="' + $oh + '"/><hp:curSz width="' + $w + '" height="' + $h + '"/><hp:flip horizontal="0" vertical="0"/>' +
  '<hp:rotationInfo angle="0" centerX="' + [int]($w / 2) + '" centerY="' + [int]($h / 2) + '" rotateimage="1"/>' +
  '<hp:renderingInfo><hc:transMatrix e1="1" e2="0" e3="0" e4="0" e5="1" e6="0"/><hc:scaMatrix e1="' + $sx + '" e2="0" e3="0" e4="0" e5="' + $sy + '" e6="0"/><hc:rotMatrix e1="1" e2="0" e3="0" e4="0" e5="1" e6="0"/></hp:renderingInfo>' +
  '<hc:img binaryItemIDRef="' + $img.id + '" bright="0" contrast="0" effect="REAL_PIC" alpha="0"/>' +
  '<hp:imgRect><hc:pt0 x="0" y="0"/><hc:pt1 x="' + $ow + '" y="0"/><hc:pt2 x="' + $ow + '" y="' + $oh + '"/><hc:pt3 x="0" y="' + $oh + '"/></hp:imgRect>' +
  '<hp:imgClip left="0" right="' + $ow + '" top="0" bottom="' + $oh + '"/><hp:inMargin left="0" right="0" top="0" bottom="0"/><hp:imgDim dimwidth="' + $ow + '" dimheight="' + $oh + '"/><hp:effects/>' +
  '<hp:sz width="' + $w + '" widthRelTo="ABSOLUTE" height="' + $h + '" heightRelTo="ABSOLUTE" protect="0"/>' +
  '<hp:pos treatAsChar="1" affectLSpacing="0" flowWithText="1" allowOverlap="0" holdAnchorAndSO="0" vertRelTo="PARA" horzRelTo="PARA" vertAlign="TOP" horzAlign="LEFT" vertOffset="0" horzOffset="0"/>' +
  '<hp:outMargin left="0" right="0" top="0" bottom="0"/></hp:pic>'
}

# ---------- HTML helpers ----------
$VOID = @('img', 'br', 'col', 'hr', 'input', 'meta', 'link')
function Get-Children([string]$html) {
  # top-level elements of an HTML fragment: @{tag; attrs; inner; outer}
  $out = New-Object Collections.ArrayList
  $i = 0; $n = $html.Length
  while ($i -lt $n) {
    $lt = $html.IndexOf('<', $i); if ($lt -lt 0) { break }
    if ($html.Substring($lt).StartsWith('<!--')) { $e = $html.IndexOf('-->', $lt); if ($e -lt 0) { break }; $i = $e + 3; continue }
    $m = [regex]::Match($html.Substring($lt), '^<([a-zA-Z][\w-]*)([^>]*)>')
    if (-not $m.Success) { $i = $lt + 1; continue }
    $tag = $m.Groups[1].Value.ToLower(); $attrs = $m.Groups[2].Value
    $openEnd = $lt + $m.Length
    if ($VOID -contains $tag -or $attrs.TrimEnd().EndsWith('/')) {
      [void]$out.Add(@{ tag = $tag; attrs = $attrs; inner = ''; outer = $m.Value }); $i = $openEnd; continue
    }
    $depth = 1; $j = $openEnd
    $re = New-Object Text.RegularExpressions.Regex ('<(/?)' + $tag + '\b[^>]*>'), 'IgnoreCase'
    while ($depth -gt 0) {
      $mm = $re.Match($html, $j); if (-not $mm.Success) { $j = $n; break }
      if ($mm.Groups[1].Value -eq '/') { $depth-- } elseif (-not $mm.Value.EndsWith('/>')) { $depth++ }
      $j = $mm.Index + $mm.Length
      if ($depth -eq 0) { $closeStart = $mm.Index }
    }
    if ($depth -ne 0) { $closeStart = $n }
    [void]$out.Add(@{ tag = $tag; attrs = $attrs; inner = $html.Substring($openEnd, $closeStart - $openEnd); outer = $html.Substring($lt, $j - $lt) })
    $i = $j
  }
  return , $out
}
function Attr([string]$attrs, [string]$name) {
  $m = [regex]::Match($attrs, '\b' + $name + '\s*=\s*"([^"]*)"'); if ($m.Success) { return $m.Groups[1].Value }
  if ([regex]::IsMatch($attrs, '\b' + $name + '(\s|$|>)')) { return '' }
  return $null
}
function Has-Class([string]$attrs, [string]$c) { $v = Attr $attrs 'class'; return ($null -ne $v -and (' ' + $v + ' ').Contains(' ' + $c + ' ')) }
function Text-Of([string]$html) { (Dec ([regex]::Replace(([regex]::Replace($html, '<br\s*/?>', ' ')), '<[^>]+>', ''))).Trim() -replace '\s+', ' ' }

# inline HTML -> list of paragraphs; each paragraph = list of runs @{t; b; tbd; red; note}
function Inline([string]$html) {
  $paras = New-Object Collections.ArrayList
  $cur = New-Object Collections.ArrayList
  $stack = New-Object Collections.ArrayList   # flags per open tag
  $tok = [regex]::Matches($html, '<[^>]+>|[^<]+')
  foreach ($t in $tok) {
    $v = $t.Value
    if ($v.StartsWith('<')) {
      if ($v -match '^<br') { [void]$paras.Add($cur); $cur = New-Object Collections.ArrayList; continue }
      if ($v -match '^</') { if ($stack.Count) { $top = $stack[$stack.Count - 1]; $stack.RemoveAt($stack.Count - 1); if ($top -eq 'note') { [void]$paras.Add($cur); $cur = New-Object Collections.ArrayList } }; continue }
      if ($v -match '^<(img|col|wbr)') { continue }
      $f = ''
      if ($v -match '^<(b|strong)[\s>]') { $f = 'b' }
      elseif ($v -match 'class="[^"]*\btbd\b') { $f = 'tbd' }
      elseif ($v -match 'class="[^"]*\bd-red\b') { $f = 'red' }
      elseif ($v -match 'class="[^"]*\bd-cnote\b') { $f = 'note'; [void]$paras.Add($cur); $cur = New-Object Collections.ArrayList }
      [void]$stack.Add($f); continue
    }
    $txt = Dec $v
    $txt = $txt -replace '[\r\n\t]+', ' '
    if (-not $txt) { continue }
    $r = @{ t = $txt; b = $stack.Contains('b'); tbd = $stack.Contains('tbd'); red = $stack.Contains('red'); note = $stack.Contains('note') }
    [void]$cur.Add($r)
  }
  [void]$paras.Add($cur)
  # trim leading/trailing spaces per paragraph, drop empty ones (but keep at least one)
  $res = New-Object Collections.ArrayList
  foreach ($p in $paras) {
    if ($p.Count) { $p[0].t = $p[0].t.TrimStart(); $p[$p.Count - 1].t = $p[$p.Count - 1].t.TrimEnd() }
    $s = ($p | ForEach-Object { $_.t }) -join ''
    if ($s.Trim()) { [void]$res.Add($p) }
  }
  if (-not $res.Count) { [void]$res.Add((New-Object Collections.ArrayList)) }
  return , $res
}
function Runs($runs, [int]$baseChar, [int]$noteChar = 0, $fit = $null) {
  $fsp = 0; $fra = 0; if ($fit) { $fsp = $fit.sp; $fra = $fit.ra }
  $sb = New-Object Text.StringBuilder
  foreach ($r in $runs) {
    if (-not $r.t) { continue }
    $b = $baseChar; if ($r.note -and $noteChar) { $b = $noteChar }
    $color = ''; $shade = ''
    if ($r.red) { $color = '#FF0000' }
    if ($r.tbd) { $shade = '#FEF3C7'; $color = '#92400E' }
    $bb = (Base-Xml 'charPr' $b) -match '<hh:bold/>'   # a bold base (table head etc.) stays bold
    $cid = CharPr $b -bold:([bool]$r.b -or $bb) -color $color -shade $shade -spacing $fsp -ratio $fra
    [void]$sb.Append('<hp:run charPrIDRef="' + $cid + '"><hp:t>' + (Esc $r.t) + '</hp:t></hp:run>')
  }
  if ($sb.Length -eq 0) { [void]$sb.Append('<hp:run charPrIDRef="' + $baseChar + '"><hp:t/></hp:run>') }
  return $sb.ToString()
}
# Every paragraph Hangul saves carries a linesegarray (line layout cache). Hangul recomputes it on open,
# but a paragraph without one makes the file look "not written by Hangul" and the security check
# refuses it unless the document security level is lowered. So each new paragraph gets a placeholder.
$LINESEG = '<hp:linesegarray><hp:lineseg textpos="0" vertpos="0" vertsize="1400" textheight="1400" baseline="1190" spacing="1400" horzpos="0" horzsize="48188" flags="393216"/></hp:linesegarray>'
function Para([int]$paraPr, [string]$runsXml, [bool]$pageBreak = $false, [int]$style = 0) {
  '<hp:p id="0" paraPrIDRef="' + $paraPr + '" styleIDRef="' + $style + '" pageBreak="' + ([int]$pageBreak) + '" columnBreak="0" merged="0">' + $runsXml + $LINESEG + '</hp:p>'
}
function ObjPara([string]$obj, [int]$paraPr = 0) {
  if (-not $paraPr) { $paraPr = $P_OBJ }
  Para $paraPr ('<hp:run charPrIDRef="' + $C_BODY + '">' + $obj + '<hp:t/></hp:run>')
}

# ---------- tables ----------
# cells: list of @{r; c; rs; cs; w; bf; paras(xml); va}
function Table($cells, [int[]]$colW, [int[]]$rowH, [int]$tblBf, [int]$margin = 141, [int]$marginLR = 510) {
  $rows = $rowH.Count; $cols = $colW.Count
  $W = ($colW | Measure-Object -Sum).Sum; $H = ($rowH | Measure-Object -Sum).Sum
  $sb = New-Object Text.StringBuilder
  [void]$sb.Append('<hp:tbl id="' + (Next-Id) + '" zOrder="0" numberingType="TABLE" textWrap="TOP_AND_BOTTOM" textFlow="BOTH_SIDES" lock="0" dropcapstyle="None" pageBreak="CELL" repeatHeader="1" rowCnt="' + $rows + '" colCnt="' + $cols + '" cellSpacing="0" borderFillIDRef="' + $tblBf + '" noAdjust="0">')
  [void]$sb.Append('<hp:sz width="' + $W + '" widthRelTo="ABSOLUTE" height="' + $H + '" heightRelTo="ABSOLUTE" protect="0"/>')
  [void]$sb.Append('<hp:pos treatAsChar="1" affectLSpacing="0" flowWithText="1" allowOverlap="0" holdAnchorAndSO="0" vertRelTo="PARA" horzRelTo="PARA" vertAlign="TOP" horzAlign="LEFT" vertOffset="0" horzOffset="0"/>')
  [void]$sb.Append('<hp:outMargin left="0" right="0" top="0" bottom="0"/><hp:inMargin left="' + $marginLR + '" right="' + $marginLR + '" top="' + $margin + '" bottom="' + $margin + '"/>')
  for ($r = 0; $r -lt $rows; $r++) {
    [void]$sb.Append('<hp:tr>')
    foreach ($c in ($cells | Where-Object { $_.r -eq $r } | Sort-Object { $_.c })) {
      $w = 0; for ($k = $c.c; $k -lt $c.c + $c.cs; $k++) { $w += $colW[$k] }
      $h = 0; for ($k = $c.r; $k -lt $c.r + $c.rs; $k++) { $h += $rowH[$k] }
      $va = 'CENTER'; if ($c.va) { $va = $c.va }
      [void]$sb.Append('<hp:tc name="" header="' + ([int]($r -eq 0 -and $c.head)) + '" hasMargin="0" protect="0" editable="0" dirty="0" borderFillIDRef="' + $c.bf + '">')
      [void]$sb.Append('<hp:subList id="" textDirection="HORIZONTAL" lineWrap="BREAK" vertAlign="' + $va + '" linkListIDRef="0" linkListNextIDRef="0" textWidth="0" textHeight="0" hasTextRef="0" hasNumRef="0">' + $c.paras + '</hp:subList>')
      [void]$sb.Append('<hp:cellAddr colAddr="' + $c.c + '" rowAddr="' + $c.r + '"/><hp:cellSpan colSpan="' + $c.cs + '" rowSpan="' + $c.rs + '"/><hp:cellSz width="' + $w + '" height="' + $h + '"/><hp:cellMargin left="' + $marginLR + '" right="' + $marginLR + '" top="' + $margin + '" bottom="' + $margin + '"/></hp:tc>')
    }
    [void]$sb.Append('</hp:tr>')
  }
  [void]$sb.Append('</hp:tbl>')
  return $sb.ToString()
}
function Col-Widths([string]$tblHtml, [int]$total) {
  $cols = [regex]::Matches($tblHtml, '<col\b([^>]*)>') | ForEach-Object { $m = [regex]::Match($_.Groups[1].Value, 'width:\s*([\d.]+)px'); if ($m.Success) { [double]$m.Groups[1].Value } else { -1 } }
  return , @($cols)
}
function Fit-Widths($px, [int]$ncols, [int]$total) {
  $px = @($px); while ($px.Count -lt $ncols) { $px += -1 }
  $fixed = ($px | Where-Object { $_ -gt 0 } | Measure-Object -Sum).Sum
  $free = @($px | Where-Object { $_ -le 0 }).Count
  $restPx = [Math]::Max(40, 642 - $fixed)
  $w = @($px | ForEach-Object { if ($_ -gt 0) { $_ } else { $restPx / [Math]::Max(1, $free) } })
  $sum = ($w | Measure-Object -Sum).Sum
  $res = @($w | ForEach-Object { [int][Math]::Floor($_ * $total / $sum) })
  $res[$res.Count - 1] += $total - ($res | Measure-Object -Sum).Sum
  return , $res
}
function Est-Height([string]$text, [int]$cellW, [int]$charH) {
  $inner = [Math]::Max(1000, $cellW - 1020)
  $len = 0; foreach ($ch in $text.ToCharArray()) { if ([int]$ch -gt 0x2E80) { $len += $charH } else { $len += [int]($charH * 0.55) } }
  $lines = [Math]::Max(1, [Math]::Ceiling($len / $inner))
  return [int]($lines * $charH * 1.3 + 600)
}
function Cell-Paras([string]$html, [string]$al, [bool]$head, [int]$cellW, [bool]$oneLine = $false) {
  $base = $C_TCELL; if ($head) { $base = CharPr $C_TCELL -bold $true }
  $pp = $P_CELL_L
  if ($head -or $al -eq 'c') { $pp = $P_CELL_C } elseif ($al -eq 'r') { $pp = $P_CELL_R } elseif ($al -eq 'j' -or $al -eq 'd') { $pp = $P_CELL_J }
  $note = CharPr $C_TCELL -height 900 -color '#333333'
  $sb = New-Object Text.StringBuilder
  # figures inside a cell
  foreach ($fm in [regex]::Matches($html, '(?s)<figure\b.*?</figure>')) {
    $k = [regex]::Match($fm.Value, '\{\{(\w+)\}\}').Groups[1].Value
    $img = if ($k) { Add-Img $k } else { $null }
    if ($img) { [void]$sb.Append((ObjPara (Pic $img ([int](($cellW - 1020) * 0.95))) $P_FIG['c'])) }
  }
  $html = [regex]::Replace($html, '(?s)<figure\b.*?</figure>', '')
  foreach ($p in (Inline $html)) {
    $isNote = ($p.Count -and $p[0].note)
    $ppl = if ($oneLine) { ParaPr $pp -wrap 'SQUEEZE' } else { $pp }
    [void]$sb.Append((Para $ppl (Runs $p $base $note) $false $S_CELL))
  }
  return $sb.ToString()
}

# general table (table.d-t): gray header row, thin #999 inner lines, no outer verticals
function Conv-Table([string]$outer, [bool]$timeline = $false) {
  $rowsHtml = @([regex]::Matches($outer, '(?s)<tr\b[^>]*>(.*?)</tr>') | ForEach-Object { $_.Groups[1].Value })
  $grid = @(); foreach ($rh in $rowsHtml) { $grid += , @([regex]::Matches($rh, '(?s)<(t[hd])\b([^>]*)>(.*?)</t[hd]>')) }
  $ncols = 0; foreach ($row in $grid) { $c = 0; foreach ($cm in $row) { $cs = Attr $cm.Groups[2].Value 'colspan'; if ($cs) { $c += [int]$cs } else { $c++ } }; if ($c -gt $ncols) { $ncols = $c } }
  $colW = Fit-Widths (Col-Widths $outer 0) $ncols $TEXTW
  $cells = New-Object Collections.ArrayList
  $rowH = @()
  $kFill = @('#E6EEF7', '#C1D6ED', '#A0BEE0', '#719FD1', '#2B5686', '#18304B', '#0E1C2C')
  for ($r = 0; $r -lt $grid.Count; $r++) {
    $c = 0; $maxH = 0
    foreach ($cm in $grid[$r]) {
      $tag = $cm.Groups[1].Value; $at = $cm.Groups[2].Value; $in = $cm.Groups[3].Value
      $cs = Attr $at 'colspan'; $cs = if ($cs) { [int]$cs } else { 1 }
      $rs = Attr $at 'rowspan'; $rs = if ($rs) { [int]$rs } else { 1 }
      $head = ($tag -eq 'th')
      $first = ($c -eq 0); $last = ($c + $cs -ge $ncols)
      $line = 'SOLID|0.12|#999999'; $topLine = if ($r -eq 0) { 'SOLID|0.4|#333333' } else { $line }
      if ($head) {
        $bf = BorderFill $(if ($first) { 'NONE' } else { $line }) $(if ($last) { 'NONE' } else { $line }) $topLine 'SOLID|0.12|#999999' '#E5E5E5'
      }
      elseif ($timeline -and (Has-Class $at 'k')) {
        $bf = BorderFill 'NONE' 'NONE' $line $line $kFill[[Math]::Min($r - 1, $kFill.Count - 1)]
      }
      else {
        $bf = BorderFill $(if ($first -or ($timeline -and $c -eq 1)) { 'NONE' } else { $line }) $(if ($last) { 'NONE' } else { $line }) $line $line
      }
      $w = 0; for ($k = $c; $k -lt [Math]::Min($ncols, $c + $cs); $k++) { $w += $colW[$k] }
      $al = Attr $at 'data-al'
      if ($timeline -and (Has-Class $at 'd')) { $al = 'c'; $in = '<b>' + $in + '</b>' }
      $paras = Cell-Paras $in $al $head $w ($null -ne (Attr $at 'data-fit'))
      $va = switch (Attr $at 'data-va') { 't' { 'TOP' } 'b' { 'BOTTOM' } default { 'CENTER' } }
      [void]$cells.Add(@{ r = $r; c = $c; rs = $rs; cs = $cs; bf = $bf; paras = $paras; va = $va; head = $head })
      $hh = Est-Height (Text-Of $in) $w 1100; if ($in -match '<figure') { $hh = 2000 }
      if ($rs -eq 1 -and $hh -gt $maxH) { $maxH = $hh }
      $c += $cs
    }
    if ($timeline -and $r -gt 0) { $maxH = [Math]::Max($maxH, 4650) }
    $rowH += [Math]::Max($maxH, 1700)
  }
  return ObjPara (Table $cells $colW $rowH (BorderFill 'NONE' 'NONE' 'NONE' 'NONE') 141 510)
}

# flow diagram (div.d-flow): boxes with a label row, arrows between
function Conv-Flow([string]$inner) {
  $ch = Get-Children $inner; $st = @($ch | Where-Object { Has-Class $_.attrs 'st' })
  $n = $st.Count; if (-not $n) { return '' }
  $arW = 900; $boxW = [int][Math]::Floor(($TEXTW - $arW * ($n - 1)) / $n)
  $colW = @(); for ($i = 0; $i -lt $n; $i++) { $colW += $boxW; if ($i -lt $n - 1) { $colW += $arW } }
  $colW[$colW.Count - 1] += $TEXTW - ($colW | Measure-Object -Sum).Sum
  $gray = 'SOLID|0.12|#999999'; $blue = 'SOLID|0.12|#03689D'
  $cLab = CharPr $C_CELLB -bold $true -height 950; $cLabK = CharPr $C_CELLB -bold $true -height 950 -color '#FFFFFF'
  $cBody = CharPr $C_CELL -height 1000; $cAr = CharPr $C_CELL -height 1000 -color '#03689D'
  $cells = New-Object Collections.ArrayList
  for ($i = 0; $i -lt $n; $i++) {
    $k = Has-Class $st[$i].attrs 'k'
    $lab = [regex]::Match($st[$i].inner, '(?s)<i\b[^>]*>(.*?)</i>').Groups[1].Value
    $body = [regex]::Match($st[$i].inner, '(?s)<b\b[^>]*>(.*?)</b>').Groups[1].Value
    $ln = if ($k) { $blue } else { $gray }
    $bfL = BorderFill $ln $ln $ln $ln $(if ($k) { '#03689D' } else { '#E5E5E5' })
    $bfB = BorderFill $ln $ln $ln $ln
    $col = $i * 2
    $lp = ''; foreach ($p in (Inline $lab)) { $lp += Para $P_CELL_C (Runs $p $(if ($k) { $cLabK } else { $cLab })) }
    $bp = ''; foreach ($p in (Inline $body)) { $bp += Para $P_CELL_C (Runs $p $cBody) }
    [void]$cells.Add(@{ r = 0; c = $col; rs = 1; cs = 1; bf = $bfL; paras = $lp })
    [void]$cells.Add(@{ r = 1; c = $col; rs = 1; cs = 1; bf = $bfB; paras = $bp })
    if ($i -lt $n - 1) {
      $arr = Para $P_CELL_C ('<hp:run charPrIDRef="' + $cAr + '"><hp:t>' + [char]0x25B6 + '</hp:t></hp:run>')
      [void]$cells.Add(@{ r = 0; c = $col + 1; rs = 2; cs = 1; bf = (BorderFill 'NONE' 'NONE' 'NONE' 'NONE'); paras = $arr })
    }
  }
  return ObjPara (Table $cells $colW @(1700, 3200) (BorderFill 'NONE' 'NONE' 'NONE' 'NONE') 100 100)
}

function Fig-Key([string]$outer) { [regex]::Match($outer, '\{\{(\w+)\}\}').Groups[1].Value }
function Fig-Pct([string]$outer) { $m = [regex]::Match($outer, '<img\b[^>]*style="[^"]*width:\s*([\d.]+)%'); if ($m.Success) { [double]$m.Groups[1].Value } else { 60 } }
function Conv-Figure($el) {
  $k = Fig-Key $el.outer; $img = if ($k) { Add-Img $k } else { $null }
  if (-not $img) { return '' }
  $al = Attr $el.attrs 'data-al'; if (-not $al -or -not $P_FIG.ContainsKey($al)) { $al = 'c' }
  $w = [int]($TEXTW * (Fig-Pct $el.outer) / 100)
  $x = ObjPara (Pic $img $w) $P_FIG[$al]
  $cap = [regex]::Match($el.outer, '(?s)<figcaption[^>]*>(.*?)</figcaption>').Groups[1].Value
  if ($cap) { $x += Para $P_CAP (Runs (Inline $cap)[0] (CharPr $C_CELL -height 1000 -color '#333333')) }
  return $x
}
function Conv-FigRow($el) {
  $ch = Get-Children $el.inner; $figs = @($ch | Where-Object { $_.tag -eq 'figure' })
  if (-not $figs.Count) { return '' }
  $m = [regex]::Match($el.attrs, 'width:\s*([\d.]+)%'); $pct = if ($m.Success) { [double]$m.Groups[1].Value } else { 100 }
  $total = [int]($TEXTW * $pct / 100); $gap = 1050
  $flex = @($figs | ForEach-Object { $f = [regex]::Match($_.attrs, 'flex:\s*([\d.]+)'); if ($f.Success) { [double]$f.Groups[1].Value } else { 1 } })
  $sumF = ($flex | Measure-Object -Sum).Sum
  $avail = $total - $gap * ($figs.Count - 1)
  $cells = New-Object Collections.ArrayList; $colW = @(); $maxH = 0; $col = 0
  for ($i = 0; $i -lt $figs.Count; $i++) {
    $w = [int]($avail * $flex[$i] / $sumF)
    $k = Fig-Key $figs[$i].outer; $img = if ($k) { Add-Img $k } else { $null }
    $pw = [int]($w * (Fig-Pct $figs[$i].outer) / 100)
    $cx = if ($img) { ObjPara (Pic $img $pw) $P_FIG['c'] } else { Para $P_CELL_C '' }
    $cap = [regex]::Match($figs[$i].outer, '(?s)<figcaption[^>]*>(.*?)</figcaption>').Groups[1].Value
    if ($cap) { $cx += Para $P_CAP (Runs (Inline $cap)[0] (CharPr $C_CELL -height 1000 -color '#333333')) }
    if ($img) { $hh = [int]($pw * $img.h / $img.w); if ($hh -gt $maxH) { $maxH = $hh } }
    [void]$cells.Add(@{ r = 0; c = $col; rs = 1; cs = 1; bf = (BorderFill 'NONE' 'NONE' 'NONE' 'NONE'); paras = $cx; va = 'TOP' })
    $colW += $w; $col++
    if ($i -lt $figs.Count - 1) { [void]$cells.Add(@{ r = 0; c = $col; rs = 1; cs = 1; bf = (BorderFill 'NONE' 'NONE' 'NONE' 'NONE'); paras = (Para $P_CELL_C '') }); $colW += $gap; $col++ }
  }
  return ObjPara (Table $cells $colW @([Math]::Max(1000, $maxH)) (BorderFill 'NONE' 'NONE' 'NONE' 'NONE') 0 0) $P_FIG['c']
}
function Conv-ReportHead([string]$outer) {
  $title = Text-Of ([regex]::Match($outer, '(?s)<td[^>]*class="t"[^>]*>(.*?)</td>').Groups[1].Value)
  $r1 = [regex]::Match($outer, '(?s)<tr[^>]*class="r1"[^>]*>(.*?)</tr>').Groups[1].Value
  $tds = @([regex]::Matches($r1, '(?s)<td\b[^>]*>(.*?)</td>') | ForEach-Object { $_.Groups[1].Value })
  $label = if ($tds.Count -gt 0) { Text-Of $tds[0] } else { $null }
  $dept = $null; $date = $null
  if ($tds.Count -gt 1) {
    $date = Text-Of ([regex]::Match($tds[1], '(?s)<span[^>]*d-red[^>]*>(.*?)</span>').Groups[1].Value)
    $dept = Text-Of ([regex]::Replace($tds[1], '(?s)<span[^>]*d-red[^>]*>.*?</span>', ''))
  }
  $x = Renew-Ids (Set-Texts $pHead @($title, $label, $dept, $date))
  # title table: 47600 wide (template 47624 fits the body exactly), the cut taken from the wide right column; centered
  $HEADW = 47600
  $mW = [regex]::Match($x, '<hp:tbl [^>]*>\s*<hp:sz width="(\d+)"')
  if ($mW.Success) {
    $d = [int]$mW.Groups[1].Value - $HEADW
    if ($d -ne 0) {
      $x = $x.Substring(0, $mW.Groups[1].Index) + $HEADW + $x.Substring($mW.Groups[1].Index + $mW.Groups[1].Length)
      $x = [regex]::Replace($x, '(<hp:cellAddr colAddr="1" rowAddr="\d+"\s*/>\s*<hp:cellSpan [^>]*/>\s*<hp:cellSz width=")(\d+)', { param($m) $m.Groups[1].Value + ([int]$m.Groups[2].Value - $d) })
    }
  }
  $pid0 = [regex]::Match($x, '^<hp:p [^>]*paraPrIDRef="(\d+)"').Groups[1].Value
  if ($pid0) { $x = [regex]::Replace($x, '^(<hp:p [^>]*paraPrIDRef=")\d+', '${1}' + (ParaPr ([int]$pid0) -align 'CENTER')) }
  return $x
}
function Conv-Heading($el) {
  $t = Text-Of ([regex]::Match($el.inner, '(?s)<span[^>]*class="t"[^>]*>(.*?)</span>').Groups[1].Value)
  if (-not $t) { $t = Text-Of $el.inner }
  $proto = $pL1
  if (Has-Class $el.attrs 'l2') { $proto = $pL2 } elseif (Has-Class $el.attrs 'l3') { $proto = $pL3 }
  elseif (Has-Class $el.attrs 'l4') { return Para (ParaPr 55) (Runs @(@{ t = $t; b = $true }) $C_BODY) }
  $x = Renew-Ids (Set-Texts $proto @($t))
  return ([regex]::Replace($x, ' pageBreak="1"', ' pageBreak="0"'))
}

# reference box: <div class="d-refbox"><div class="hd">title <span>(source)</span></div><p>line</p>...</div>
# with a title line (.hd) -> title box, without -> dash box (same rule as designs/box/gb.css)
function Fill-Cell([string]$tbl, [int]$col, [int]$row, [string]$paras, [int]$height = 0) {
  $re = '(?s)<hp:tc [^>]*>(?:(?!</hp:tc>).)*?<hp:cellAddr colAddr="' + $col + '" rowAddr="' + $row + '"\s*/>.*?</hp:tc>'
  $m = [regex]::Match($tbl, $re); if (-not $m.Success) { throw "box cell $col,$row not found" }
  $tc = [regex]::Replace($m.Value, '(?s)(<hp:subList [^>]*>).*?(</hp:subList>)', { param($x) $x.Groups[1].Value + $paras + $x.Groups[2].Value })
  if ($height) { $tc = [regex]::Replace($tc, '(<hp:cellSz width="\d+" height=")\d+"', '${1}' + $height + '"') }
  return $tbl.Substring(0, $m.Index) + $tc + $tbl.Substring($m.Index + $m.Length)
}
function Conv-Box($el) {
  $ch = Get-Children $el.inner
  $hd = $ch | Where-Object { $_.tag -eq 'div' -and (Has-Class $_.attrs 'hd') } | Select-Object -First 1
  $lines = @($ch | Where-Object { $_.tag -eq 'p' })
  $useTitle = [bool]$hd
  $proto = if ($useTitle) { $pBoxTitle } else { $pBoxDash }
  $bodyCell = if ($useTitle) { [regex]::Match($proto, '(?s)<hp:tc [^>]*>(?:(?!</hp:tc>).)*?<hp:cellAddr colAddr="0" rowAddr="3"\s*/>').Value } else { $proto }
  $cNorm = [int][regex]::Match($bodyCell, 'charPrIDRef="(\d+)"').Groups[1].Value
  $pBase = [int][regex]::Match($bodyCell, 'paraPrIDRef="(\d+)"').Groups[1].Value
  if ($useTitle) { $cNorm = 10; $pBase = 25 }    # body cell of the title box: Hanyang Jungothic 11pt
  $pLine = ParaPr $pBase -align 'LEFT' -left 0 -intent -900     # "- " hanging indent
  $pHd = ParaPr $pBase -align 'LEFT' -left 0 -intent 0
  # title runs: text before <span> bold, the span (source) normal
  $hdRuns = @()
  if ($hd) {
    $sp = [regex]::Match($hd.inner, '(?s)<span[^>]*>(.*?)</span>')
    $main = Text-Of ([regex]::Replace($hd.inner, '(?s)<span[^>]*>.*?</span>', ''))
    if ($main) { $hdRuns += @{ t = $main; b = $true } }
    if ($sp.Success) { $hdRuns += @{ t = ' ' + (Text-Of $sp.Groups[1].Value); b = $false } }
  }
  $bodyXml = ''; $len = 0
  if ($hd -and -not $useTitle) { $bodyXml += Para $pHd (Runs $hdRuns $cNorm); $len += 1 }
  foreach ($p in $lines) {
    foreach ($runs in (Inline $p.inner)) {
      $runs.Insert(0, @{ t = '- ' }) | Out-Null
      $bodyXml += Para $pLine (Runs $runs $cNorm)
      $tx = ($runs | ForEach-Object { $_.t }) -join ''; $len += [Math]::Max(1, [Math]::Ceiling($tx.Length / 44))
    }
  }
  if (-not $bodyXml) { $bodyXml = Para $pLine (Runs @() $cNorm) }
  $bodyH = [int]($len * 1100 * 1.75 + 800)
  if ($useTitle) {
    $x = Fill-Cell $proto 1 0 (Para $pHd (Runs $hdRuns 24))
    $x = Fill-Cell $x 0 3 $bodyXml $bodyH
    $top = 2431   # title rows
  } else {
    $x = Fill-Cell $proto 0 0 $bodyXml $bodyH
    $top = 0
  }
  $x = [regex]::Replace($x, '(<hp:tbl [^>]*>\s*<hp:sz width="\d+" widthRelTo="\w+" height=")\d+"', '${1}' + ($top + $bodyH) + '"')
  $x = [regex]::Replace($x, ' pageBreak="1"', ' pageBreak="0"')
  return (Renew-Ids $x)
}

# ---------- one-line fit (data-fit) ----------
# The terminal measures each data-fit element and shrinks letter spacing (to -10%) then width (to 90%).
# Open the built terminal headless, read those results, and use them as Hangul char spacing / ratio.
$script:FITMAP = @{}
function Norm-Text([string]$s) { ($s -replace '\s+', ' ').Trim() }
function Fit-Of([string]$html) { $k = Norm-Text (Text-Of $html); if ($script:FITMAP.ContainsKey($k)) { return $script:FITMAP[$k] }; return $null }
function Load-Fit {
  $page = $Terminal
  if (-not $page) {
    $page = Get-ChildItem (Split-Path $Dir -Parent) -Filter '*.html' -File | Sort-Object LastWriteTime -Descending |
      Where-Object { Select-String -Path $_.FullName -Pattern 'id="lib"' -SimpleMatch -Quiet } | Select-Object -First 1 -ExpandProperty FullName
  }
  if (-not $page -or -not (Test-Path $page)) { Write-Warning 'one-line fit: no terminal html found (run build.ps1 first); data-fit is ignored'; return }
  $edge = @("${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
  if (-not $edge) { Write-Warning 'one-line fit: Edge not found; data-fit is ignored'; return }
  $tmp = Join-Path ([IO.Path]::GetTempPath()) ('hwpxfit-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
  New-Item -ItemType Directory $tmp | Out-Null
  $h = Read-Utf8 $page
  $js = "setTimeout(function(){var o=[];LIB.forEach(function(p){p.querySelectorAll('[data-fit]').forEach(function(e){o.push([e.textContent.replace(/\s+/g,' ').trim(),e.getAttribute('data-fit-st')||''])})});var d=document.createElement('pre');d.id='FITRES';d.textContent=JSON.stringify(o);document.body.append(d);},2500);"
  $i = $h.LastIndexOf('})();'); if ($i -lt 0) { Write-Warning 'one-line fit: terminal script not found'; return }
  [IO.File]::WriteAllText("$tmp\t.html", $h.Insert($i, $js), $UTF8)
  $out = "$tmp\dom.txt"; $url = ([Uri]"$tmp\t.html").AbsoluteUri
  Start-Process -FilePath 'cmd.exe' -ArgumentList ('/c ""' + $edge + '" --headless=new --disable-gpu --user-data-dir="' + $tmp + '\prof" --virtual-time-budget=15000 --dump-dom "' + $url + '" > "' + $out + '""') -WindowStyle Hidden
  $txt = $null
  for ($q = 0; $q -lt 45; $q++) { Start-Sleep 1; if (Test-Path $out) { $d = ""; try { $fs = New-Object IO.FileStream($out, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite); $sr = New-Object IO.StreamReader($fs, [Text.Encoding]::UTF8); $d = $sr.ReadToEnd(); $sr.Close() } catch { }; $m = [regex]::Match($d, '(?s)<pre id="FITRES">(.*?)</pre>'); if ($m.Success) { $txt = Dec $m.Groups[1].Value; break } } }
  Get-CimInstance Win32_Process -Filter "Name='msedge.exe'" | Where-Object { $_.CommandLine -like "*$tmp*" } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
  Start-Sleep -Milliseconds 300; Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
  if (-not $txt) { Write-Warning 'one-line fit: terminal did not answer in time; data-fit is ignored'; return }
  foreach ($r in ($txt | ConvertFrom-Json)) {
    $st = ([string]$r[1]).Split(':'); $v = $null
    switch ($st[0]) { 'ls' { $v = @{ sp = [int]$st[1]; ra = 0 } } 'sx' { $v = @{ sp = [int]$st[1]; ra = [int]$st[2] } } 'fail' { $v = @{ sp = -10; ra = 90 } } }
    if ($v) { $script:FITMAP[(Norm-Text ([string]$r[0]))] = $v }
  }
}
# not used any more: one-line paragraphs are exported as Hangul's own one-line option (lineWrap SQUEEZE),
# so Hangul squeezes them with its real fonts. Load-Fit (browser-measured spacing) is kept only for reference.

# ---------- read the document ----------
$pagesHtml = Read-Utf8 (Join-Path $Dir 'pages.html')
$sections = [regex]::Matches($pagesHtml, '(?s)<section\b([^>]*)>(.*?)</section>')
$body = New-Object Text.StringBuilder
$text = New-Object Text.StringBuilder
$firstPara = $true
$secNo = 0
foreach ($s in $sections) {
  $sec = Attr $s.Groups[1].Value 'data-sec'
  if ($sec -and $sec -ne 'body') { continue }
  $secNo++
  $els = Get-Children $s.Groups[2].Value
  $startOfPage = $true; $afterHead = $false
  foreach ($el in $els) {
    $x = ''
    $a = $el.attrs
    if ((Attr $a 'data-pno') -ne $null -or (Has-Class $a 'd-pno')) { continue }
    if ($el.tag -eq 'table' -and (Has-Class $a 'd-rh')) { $x = Conv-ReportHead $el.outer }
    elseif ($el.tag -eq 'div' -and (Has-Class $a 'd-h')) {
      if ((Has-Class $a 'l1') -and -not $startOfPage -and -not $afterHead) { [void]$body.Append((Para $P_PLAIN (Runs @() $C_BODY))) }
      $x = Conv-Heading $el
    }
    elseif ($el.tag -eq 'p') {
      $cls = (Attr $a 'class'); $pp = $P_PLAIN; $pre = ''
      foreach ($b in 'd-b1', 'd-b2', 'd-b3', 'd-b4') { if (Has-Class $a $b) { $pp = $P_BUL[$b] } }
      if (Has-Class $a 'd-bn') { $pp = $P_BN; $pre = [string][char]0x203B + ' ' }
      $al = Attr $a 'data-al'
      $ps = Inline $el.inner
      foreach ($p in $ps) {
        if ($pre) { $p.Insert(0, @{ t = $pre }) | Out-Null; $pre = '' }
        $ppx = $pp; if ($al -and $ALIGN.ContainsKey($al)) { $ppx = ParaPr $pp -align $ALIGN[$al] }
        if ($null -ne (Attr $a 'data-fit')) { $ppx = ParaPr $ppx -wrap 'SQUEEZE' }
        $x += Para $ppx (Runs $p $C_BODY)
      }
    }
    elseif ($el.tag -eq 'table' -and (Has-Class $a 'd-tl')) { $x = Conv-Table $el.outer $true }
    elseif ($el.tag -eq 'table') { $x = Conv-Table $el.outer $false }
    elseif ($el.tag -eq 'figure') { $x = Conv-Figure $el }
    elseif ($el.tag -eq 'div' -and (Has-Class $a 'd-figrow')) { $x = Conv-FigRow $el }
    elseif ($el.tag -eq 'div' -and (Has-Class $a 'd-flow')) { $x = Conv-Flow $el.inner }
    elseif ($el.tag -eq 'div' -and (Has-Class $a 'd-refbox')) { $x = Conv-Box $el }
    else {
      $t = Text-Of $el.inner
      if ($t) { Write-Warning ("exported as plain text: <" + $el.tag + " " + (Attr $a 'class') + ">"); $x = Para $P_PLAIN (Runs (Inline $el.inner)[0] $C_BODY) }
    }
    if (-not $x) { continue }
    if ($startOfPage -and $secNo -gt 1) { $x = [regex]::Replace($x, '^(<hp:p [^>]*?)pageBreak="0"', '$1pageBreak="1"') }
    if ($firstPara) {
      # section settings + page number go into the first paragraph
      $x = [regex]::Replace($x, '^(<hp:p [^>]*>)', { param($m) $m.Groups[1].Value + $secRun })
      $x = [regex]::Replace($x, '^(<hp:p [^>]*?)pageBreak="1"', '$1pageBreak="0"')
      $firstPara = $false
    }
    [void]$body.Append($x)
    $t2 = Text-Of $el.inner; if ($t2) { [void]$text.AppendLine($t2) }
    $startOfPage = $false
    $afterHead = ($el.tag -eq 'table' -and (Has-Class $a 'd-rh'))
  }
}
if ($firstPara) { throw 'no body page found in pages.html' }

# ---------- write parts ----------
$root = $secXml.Substring(0, $secXml.IndexOf('<hp:p '))
[IO.File]::WriteAllText("$work\Contents\section0.xml", $root + $body.ToString() + '</hs:sec>', $UTF8)

function Add-Items([string]$xml, [string]$tag, [string]$items, [int]$count) {
  $xml = [regex]::Replace($xml, '<hh:' + $tag + ' itemCnt="\d+"', '<hh:' + $tag + ' itemCnt="' + $count + '"')
  return $xml.Replace('</hh:' + $tag + '>', $items + '</hh:' + $tag + '>')
}
$header = Add-Items $header 'charProperties' $script:addChar.ToString() $script:charNext
$header = Add-Items $header 'paraProperties' $script:addPara.ToString() $script:paraNext
$header = Add-Items $header 'borderFills' $script:addBf.ToString() ($script:bfNext - 1)
[IO.File]::WriteAllText("$work\Contents\header.xml", $header, $UTF8)

# manifest: new images in, edit history out (it holds the template's old text)
$hpf = $hpf.Replace('<opf:item id="section0"', $script:hpfAdd.ToString() + '<opf:item id="section0"')
$hpf = [regex]::Replace($hpf, '<opf:item id="(historylastdoc|versionlog\d+)"[^>]*/>', '')
$title = ([regex]::Match($pagesHtml, '(?s)<td[^>]*class="t"[^>]*>(.*?)</td>').Groups[1].Value)
if ($title) { $hpf = [regex]::Replace($hpf, '<opf:title>[^<]*</opf:title>', '<opf:title>' + (Esc (Text-Of $title)) + '</opf:title>') }
[IO.File]::WriteAllText("$work\Contents\content.hpf", $hpf, $UTF8)
if (Test-Path "$work\DocHistory") { Remove-Item "$work\DocHistory" -Recurse -Force }
# the template's thumbnail shows the template's text: replace it with a blank page of the same size
# (keep the part itself: files saved by Hangul always have one)
if (Test-Path "$work\Preview\PrvImage.png") {
  $pv = [Drawing.Image]::FromFile("$work\Preview\PrvImage.png"); $pw = $pv.Width; $ph = $pv.Height; $pv.Dispose()
  $bm = New-Object Drawing.Bitmap $pw, $ph; $g = [Drawing.Graphics]::FromImage($bm); $g.Clear([Drawing.Color]::White); $g.Dispose()
  $bm.Save("$work\Preview\PrvImage.png", [Drawing.Imaging.ImageFormat]::Png); $bm.Dispose()
}
$pt = $text.ToString(); if ($pt.Length -gt 1000) { $pt = $pt.Substring(0, 1000) }
[IO.File]::WriteAllText("$work\Preview\PrvText.txt", $pt, $UTF8)
$set = Read-Utf8 "$work\settings.xml"
$set = [regex]::Replace($set, 'paraIDRef="\d+"', 'paraIDRef="0"')
[IO.File]::WriteAllText("$work\settings.xml", $set, $UTF8)

# check every XML part parses
foreach ($f in Get-ChildItem $work -Recurse -File | Where-Object { $_.Extension -in '.xml', '.hpf', '.rdf' }) {
  try { [xml](Read-Utf8 $f.FullName) | Out-Null } catch { throw "broken XML: $($f.Name): $($_.Exception.Message)" }
}

# zip: mimetype first and STORED (method 0). Hangul rejects the file ("invalid document") otherwise.
# .NET ZipArchive writes even NoCompression entries as Deflate (method 8), so a small zip writer is used.
if (-not ('HwpxZip' -as [type])) {
Add-Type -TypeDefinition @'
using System; using System.IO; using System.IO.Compression; using System.Text; using System.Collections.Generic;
public static class HwpxZip {
  static uint[] T;
  static uint Crc(byte[] b) {
    if (T == null) { T = new uint[256]; for (uint i = 0; i < 256; i++) { uint c = i; for (int k = 0; k < 8; k++) c = (c & 1) != 0 ? 0xEDB88320u ^ (c >> 1) : c >> 1; T[i] = c; } }
    uint r = 0xFFFFFFFFu; foreach (byte x in b) r = T[(r ^ x) & 0xFF] ^ (r >> 8); return r ^ 0xFFFFFFFFu;
  }
  public static void Write(string outPath, string[] names, string[] files) {
    using (var fs = new FileStream(outPath, FileMode.CreateNew)) using (var w = new BinaryWriter(fs)) {
      var cen = new MemoryStream(); var cw = new BinaryWriter(cen); int n = 0;
      ushort dt = (ushort)(((DateTime.Now.Year - 1980) << 9) | (DateTime.Now.Month << 5) | DateTime.Now.Day);
      ushort tm = (ushort)((DateTime.Now.Hour << 11) | (DateTime.Now.Minute << 5) | (DateTime.Now.Second / 2));
      for (int i = 0; i < names.Length; i++) {
        byte[] raw = File.ReadAllBytes(files[i]); bool store = names[i] == "mimetype";
        byte[] data = raw;
        if (!store) { var ms = new MemoryStream(); using (var ds = new DeflateStream(ms, CompressionLevel.Optimal, true)) ds.Write(raw, 0, raw.Length); data = ms.ToArray(); }
        byte[] nm = Encoding.UTF8.GetBytes(names[i]); uint crc = Crc(raw); uint off = (uint)fs.Position;
        ushort flag = (ushort)(store ? 0 : 0x0800); ushort meth = (ushort)(store ? 0 : 8);
        w.Write(0x04034b50u); w.Write((ushort)20); w.Write(flag); w.Write(meth); w.Write(tm); w.Write(dt);
        w.Write(crc); w.Write((uint)data.Length); w.Write((uint)raw.Length); w.Write((ushort)nm.Length); w.Write((ushort)0); w.Write(nm); w.Write(data);
        cw.Write(0x02014b50u); cw.Write((ushort)20); cw.Write((ushort)20); cw.Write(flag); cw.Write(meth); cw.Write(tm); cw.Write(dt);
        cw.Write(crc); cw.Write((uint)data.Length); cw.Write((uint)raw.Length); cw.Write((ushort)nm.Length); cw.Write((ushort)0); cw.Write((ushort)0);
        cw.Write((ushort)0); cw.Write((ushort)0); cw.Write(0u); cw.Write(off); cw.Write(nm); n++;
      }
      uint cdOff = (uint)fs.Position; byte[] cd = cen.ToArray(); w.Write(cd);
      w.Write(0x06054b50u); w.Write((ushort)0); w.Write((ushort)0); w.Write((ushort)n); w.Write((ushort)n); w.Write((uint)cd.Length); w.Write(cdOff); w.Write((ushort)0);
    }
  }
}
'@ -ReferencedAssemblies System.IO.Compression
}
if (Test-Path $Out) { Remove-Item $Out -Force }
# entry order: mimetype, then the template's own order, then anything new (images)
$tz = [IO.Compression.ZipFile]::OpenRead($Template); $order = @($tz.Entries | ForEach-Object { $_.FullName }); $tz.Dispose()
$all = @(Get-ChildItem $work -Recurse -File | ForEach-Object { $_.FullName.Substring($work.Length + 1).Replace('\', '/') })
$names = @('mimetype') + @($order | Where-Object { $_ -ne 'mimetype' -and $all -contains $_ }) + @($all | Where-Object { $_ -ne 'mimetype' -and $order -notcontains $_ })
$files = @($names | ForEach-Object { Join-Path $work ($_.Replace('/', '\')) })
[HwpxZip]::Write($Out, [string[]]$names, [string[]]$files)
Remove-Item $work -Recurse -Force
$kb = [Math]::Round((Get-Item $Out).Length / 1KB)
Write-Output ("hwpx: body sections $secNo, images " + $script:imgMap.Count + ", new char shapes " + ($script:charNext - $CHAR0) + " -> $Out ($kb KB)")
