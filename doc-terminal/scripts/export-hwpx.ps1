# export-hwpx.ps1 - document project (pages.html) -> Hangul .hwpx
# Keeps the template's styles (fonts, paragraph/char shapes, outline numbering, bullets, borders)
# and rebuilds only the body text. Body pages only (data-sec="body"); covers/toc/dividers are not exported.
#   & export-hwpx.ps1 -Dir "<doc>\src" -Out "<doc>\name.hwpx" [-Template base.hwpx]
# ASCII only (PowerShell 5.1 breaks non-ASCII in BOM-less scripts). Korean text comes from pages.html.
param(
  [Parameter(Mandatory=$true)][string]$Dir,
  [Parameter(Mandatory=$true)][string]$Out,
  [string]$Template = ''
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
function CharPr([int]$base, [bool]$bold = $false, [string]$color = '', [string]$shade = '', [int]$height = 0) {
  $k = "c|$base|$bold|$color|$shade|$height"
  if ($script:cache.ContainsKey($k)) { return $script:cache[$k] }
  $x = Base-Xml 'charPr' $base
  $isBold = $x -match '<hh:bold/>'
  if (-not $bold -and -not $color -and -not $shade -and -not $height -and -not $isBold) { $script:cache[$k] = $base; return $base }
  $id = $script:charNext; $script:charNext++
  $x = [regex]::Replace($x, '^<hh:charPr id="\d+"', '<hh:charPr id="' + $id + '"')
  if ($height) { $x = [regex]::Replace($x, ' height="\d+"', ' height="' + $height + '"', 1) }
  if ($color) { $x = [regex]::Replace($x, 'textColor="[^"]*"', 'textColor="' + $color + '"', 1) }
  if ($shade) { $x = [regex]::Replace($x, 'shadeColor="[^"]*"', 'shadeColor="' + $shade + '"', 1) }
  if ($bold -and -not $isBold) { $x = $x.Replace('<hh:underline', '<hh:bold/><hh:underline') }
  if (-not $bold -and $isBold) { $x = $x.Replace('<hh:bold/>', '') }
  [void]$script:addChar.Append($x)
  $script:cache[$k] = $id; return $id
}
function ParaPr([int]$base, [string]$align = '', [int]$line = 0, [int]$left = -1, [int]$intent = 99999, [string]$heading = '', [int]$prev = -1) {
  $k = "p|$base|$align|$line|$left|$intent|$heading|$prev"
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
$P_PLAIN = 55                    # justify, 200%
$P_BUL = @{ 'd-b1' = 72; 'd-b2' = 75; 'd-b3' = 76 }
$P_BUL['d-b4'] = ParaPr 76 -heading '<hh:heading type="NUMBER" idRef="5" level="5"/>'
$P_BN = ParaPr 55 -left 4050 -intent -1950          # note line: mark at 54px, text at 80px
$P_CELL_L = ParaPr 55 -align 'LEFT' -line 130
$P_CELL_C = ParaPr 55 -align 'CENTER' -line 130
$P_CELL_R = ParaPr 55 -align 'RIGHT' -line 130
$P_CELL_J = ParaPr 55 -align 'JUSTIFY' -line 130
$P_FIG = @{ 'c' = (ParaPr 55 -align 'CENTER' -line 100); 'l' = (ParaPr 55 -align 'LEFT' -line 100); 'r' = (ParaPr 55 -align 'RIGHT' -line 100) }
$P_CAP = ParaPr 55 -align 'CENTER' -line 130
$P_OBJ = ParaPr 55 -align 'LEFT' -line 100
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
function Runs($runs, [int]$baseChar, [int]$noteChar = 0) {
  $sb = New-Object Text.StringBuilder
  foreach ($r in $runs) {
    if (-not $r.t) { continue }
    $b = $baseChar; if ($r.note -and $noteChar) { $b = $noteChar }
    $color = ''; $shade = ''
    if ($r.red) { $color = '#FF0000' }
    if ($r.tbd) { $shade = '#FEF3C7'; $color = '#92400E' }
    $cid = CharPr $b -bold:([bool]$r.b) -color $color -shade $shade
    [void]$sb.Append('<hp:run charPrIDRef="' + $cid + '"><hp:t>' + (Esc $r.t) + '</hp:t></hp:run>')
  }
  if ($sb.Length -eq 0) { [void]$sb.Append('<hp:run charPrIDRef="' + $baseChar + '"><hp:t/></hp:run>') }
  return $sb.ToString()
}
function Para([int]$paraPr, [string]$runsXml, [bool]$pageBreak = $false) {
  '<hp:p id="0" paraPrIDRef="' + $paraPr + '" styleIDRef="0" pageBreak="' + ([int]$pageBreak) + '" columnBreak="0" merged="0">' + $runsXml + '</hp:p>'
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
function Cell-Paras([string]$html, [string]$al, [bool]$head, [int]$cellW) {
  $base = $C_CELL; if ($head) { $base = $C_CELLB }
  $pp = $P_CELL_L
  if ($head -or $al -eq 'c') { $pp = $P_CELL_C } elseif ($al -eq 'r') { $pp = $P_CELL_R } elseif ($al -eq 'j' -or $al -eq 'd') { $pp = $P_CELL_J }
  $note = CharPr $C_CELL -height 900 -color '#333333'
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
    [void]$sb.Append((Para $pp (Runs $p $base $note)))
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
      $paras = Cell-Paras $in $al $head $w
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
  $cLab = CharPr $C_CELLB -height 950; $cLabK = CharPr $C_CELLB -height 950 -color '#FFFFFF'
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
        $x += Para $ppx (Runs $p $C_BODY)
      }
    }
    elseif ($el.tag -eq 'table' -and (Has-Class $a 'd-tl')) { $x = Conv-Table $el.outer $true }
    elseif ($el.tag -eq 'table') { $x = Conv-Table $el.outer $false }
    elseif ($el.tag -eq 'figure') { $x = Conv-Figure $el }
    elseif ($el.tag -eq 'div' -and (Has-Class $a 'd-figrow')) { $x = Conv-FigRow $el }
    elseif ($el.tag -eq 'div' -and (Has-Class $a 'd-flow')) { $x = Conv-Flow $el.inner }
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
if (Test-Path "$work\Preview\PrvImage.png") { Remove-Item "$work\Preview\PrvImage.png" -Force }
$pt = $text.ToString(); if ($pt.Length -gt 1000) { $pt = $pt.Substring(0, 1000) }
[IO.File]::WriteAllText("$work\Preview\PrvText.txt", $pt, $UTF8)
$set = Read-Utf8 "$work\settings.xml"
$set = [regex]::Replace($set, 'paraIDRef="\d+"', 'paraIDRef="0"')
[IO.File]::WriteAllText("$work\settings.xml", $set, $UTF8)

# check every XML part parses
foreach ($f in Get-ChildItem $work -Recurse -File | Where-Object { $_.Extension -in '.xml', '.hpf', '.rdf' }) {
  try { [xml](Read-Utf8 $f.FullName) | Out-Null } catch { throw "broken XML: $($f.Name): $($_.Exception.Message)" }
}

# zip: mimetype first and stored
if (Test-Path $Out) { Remove-Item $Out -Force }
$fs = [IO.File]::Open($Out, 'CreateNew')
$zip = New-Object IO.Compression.ZipArchive($fs, [IO.Compression.ZipArchiveMode]::Create)
function Add-Entry($full, $name, $level) {
  $e = $zip.CreateEntry($name, $level); $st = $e.Open(); $b = [IO.File]::ReadAllBytes($full); $st.Write($b, 0, $b.Length); $st.Dispose()
}
Add-Entry "$work\mimetype" 'mimetype' ([IO.Compression.CompressionLevel]::NoCompression)
foreach ($f in Get-ChildItem $work -Recurse -File) {
  $rel = $f.FullName.Substring($work.Length + 1).Replace('\', '/')
  if ($rel -eq 'mimetype') { continue }
  Add-Entry $f.FullName $rel ([IO.Compression.CompressionLevel]::Optimal)
}
$zip.Dispose(); $fs.Dispose()
Remove-Item $work -Recurse -Force
$kb = [Math]::Round((Get-Item $Out).Length / 1KB)
Write-Output ("hwpx: body sections $secNo, images " + $script:imgMap.Count + ", new char shapes " + ($script:charNext - $CHAR0) + " -> $Out ($kb KB)")
