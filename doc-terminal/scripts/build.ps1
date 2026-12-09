param([Parameter(Mandatory=$true)][string]$Dir, [Parameter(Mandatory=$true)][string]$Out, [string]$Designs)
# Assemble one self-contained document terminal HTML from a project folder:
#   pages.html (sections) + doc.css (base design, d- prefix) + doc.json (settings) + img/* (inlined as data URI)
#   + new-pages.html (optional: page blueprints for the terminal's add-page button)
#   + design library (skill designs/<category>/<id>.css, cover/<id>.html; the project's own designs/ folder adds or overrides by id)
# into assets/term.html (terminal UI). The same file works as a local page and as a claude.ai artifact.
# Design CSS of heading/bullet/table/box is scoped to [data-d-<category>="<id>"] (the terminal sets it on every page),
#   so keep those files simple: plain rules only, no @media/@font-face, no commas inside parentheses.
# Keep this file ASCII only: Windows PowerShell 5.1 misreads non-ASCII text in BOM-less scripts.
$ErrorActionPreference = 'Stop'
$u = New-Object System.Text.UTF8Encoding($false)
function ReadU($p) { [IO.File]::ReadAllText($p, $u) }
$root = Split-Path $PSScriptRoot -Parent
$assets = Join-Path $root 'assets'
if (-not $Designs) { $Designs = Join-Path $root 'designs' }
foreach ($need in 'pages.html', 'doc.css', 'doc.json') { if (-not (Test-Path (Join-Path $Dir $need))) { throw "missing $need in $Dir" } }
$warn = New-Object System.Collections.ArrayList

$cfgText = (ReadU "$Dir\doc.json").Trim()
$cfg = $cfgText | ConvertFrom-Json            # fails here if doc.json is not valid JSON
$pages = ReadU "$Dir\pages.html"
$newp = if (Test-Path "$Dir\new-pages.html") { ReadU "$Dir\new-pages.html" } else { '' }

# ---- design library ----
$cats = 'cover', 'heading', 'bullet', 'table', 'box'
function Get-Meta($css) {
  $m = @{}
  $c = [regex]::Match($css, '/\*[\s\S]*?\*/')
  if ($c.Success) { foreach ($x in [regex]::Matches($c.Value, '(?m)^\s*@(\w+)\s+(.+?)\s*$')) { $m[$x.Groups[1].Value] = $x.Groups[2].Value } }
  $m
}
function Get-Scoped($css, $attr) {
  $s = [regex]::Replace($css, '/\*[\s\S]*?\*/', '')
  $sb = New-Object Text.StringBuilder
  foreach ($m in [regex]::Matches($s, '([^{}]+)\{([^{}]*)\}')) {
    $sel = $m.Groups[1].Value.Trim()
    if ($sel.StartsWith('@')) { [void]$script:warn.Add("design rule skipped (at-rule not allowed) in ${attr}: $sel"); continue }
    $parts = [regex]::Split($sel, ',(?![^()]*\))') | ForEach-Object { "$attr " + $_.Trim() }
    [void]$sb.Append(($parts -join ',') + '{' + $m.Groups[2].Value.Trim() + "}`n")
  }
  $sb.ToString()
}
$lib = @{}
foreach ($cat in $cats) {
  $d = @{}
  foreach ($base in @($Designs, (Join-Path $Dir 'designs'))) {
    $p = Join-Path $base $cat
    if (-not (Test-Path $p)) { continue }
    foreach ($f in Get-ChildItem $p -Filter '*.css' -File) {
      $css = ReadU $f.FullName
      $h = Join-Path $p ($f.BaseName + '.html')
      $meta = Get-Meta $css
      $d[$f.BaseName] = @{ id = $f.BaseName; css = $css; meta = $meta; html = $(if (Test-Path $h) { ReadU $h } else { $null })
                           order = $(if ($meta.order) { [double]$meta.order } else { 99 }) }
    }
  }
  $lib[$cat] = @($d.Values | Sort-Object { $_.order }, { $_.id })
}

# covers: insert library covers that pages.html does not have yet at <!--{{COVERS}}-->
$chk0 = [regex]::Replace($pages, '<!--[\s\S]*?-->', '')
if ($pages.Contains('<!--{{COVERS}}-->')) {
  $ins = ''
  foreach ($x in $lib['cover']) {
    if ($chk0 -match ('data-cover="' + [regex]::Escape($x.id) + '"')) { continue }
    if ($x.html) { $ins += $x.html.Trim() + "`n`n" } else { [void]$warn.Add("cover design $($x.id) has no $($x.id).html") }
  }
  $pages = $pages.Replace('<!--{{COVERS}}-->', $ins)
}
# drop HTML comments from the page sources (they are notes for editors). Otherwise an example such as
# "{{logo_big}}" inside a comment gets replaced by the whole image and bloats the terminal file.
$pages = [regex]::Replace($pages, '<!--(?!\{\{)[\s\S]*?-->', '')
$newp = [regex]::Replace($newp, '<!--(?!\{\{)[\s\S]*?-->', '')

# design CSS (heading/bullet/table scoped, cover as is) and the option list for the terminal
$cssD = New-Object Text.StringBuilder
$dj = [ordered]@{}
foreach ($cat in $cats) {
  $opts = @()
  foreach ($x in $lib[$cat]) {
    [void]$cssD.Append("/* ---- design $cat/$($x.id) ---- */`n")
    if ($cat -eq 'cover') { [void]$cssD.Append($x.css.Trim() + "`n") } else { [void]$cssD.Append((Get-Scoped $x.css "[data-d-$cat=`"$($x.id)`"]")) }
    $o = [ordered]@{ id = $x.id; label = $(if ($x.meta.label) { $x.meta.label } else { $x.id }); hint = [string]$x.meta.hint; file = "designs/$cat/$($x.id).css" }
    if ($x.meta.format) { $o.format = @($x.meta.format -split '\|') }
    $opts += $o
  }
  $dj[$cat] = $opts
}
$designJson = ConvertTo-Json $dj -Depth 6 -Compress

# images: project img/ first, then the design library's */img folders
$imgDirs = @("$Dir\img") + @(Get-ChildItem $Designs -Directory -ErrorAction SilentlyContinue | ForEach-Object { Join-Path $_.FullName 'img' })
foreach ($dirI in $imgDirs) {
  if (-not (Test-Path $dirI)) { continue }
  foreach ($f in Get-ChildItem $dirI -File) {
    $tok = '{{' + $f.BaseName + '}}'
    if (-not ($pages.Contains($tok) -or $newp.Contains($tok))) { continue }
    $mime = switch ($f.Extension.ToLower()) { '.png' {'image/png'} '.svg' {'image/svg+xml'} '.webp' {'image/webp'} '.gif' {'image/gif'} default {'image/jpeg'} }
    $b = 'data:' + $mime + ';base64,' + [Convert]::ToBase64String([IO.File]::ReadAllBytes($f.FullName))
    $pages = $pages.Replace($tok, $b); $newp = $newp.Replace($tok, $b)
  }
}
$left = [regex]::Matches($pages + $newp, '\{\{[A-Za-z0-9_-]+\}\}') | ForEach-Object { $_.Value } | Sort-Object -Unique
if ($left) { [void]$warn.Add("no image for " + ($left -join ', ')) }

# checks: page count, duplicate titles, toc links that point nowhere, old heading class (comments ignored)
$chk = [regex]::Replace($pages, '<!--[\s\S]*?-->', '')
$titles = [regex]::Matches($chk,'<section class="page[^"]*"[^>]*data-title="([^"]*)"') | ForEach-Object { $_.Groups[1].Value }
$n = ([regex]::Matches($chk, '<section class="page')).Count
if ($titles.Count -ne $n) { [void]$warn.Add("$($n - $titles.Count) page(s) without data-title") }
$dup = $titles | Group-Object | Where-Object { $_.Count -gt 1 } | ForEach-Object { $_.Name }
if ($dup) { [void]$warn.Add("duplicate data-title: " + ($dup -join ', ')) }
$toc = [regex]::Matches($chk, 'data-toc-to="([^"]*)"') | ForEach-Object { $_.Groups[1].Value }
$bad = $toc | Where-Object { $titles -notcontains $_ }
if ($bad) { [void]$warn.Add("data-toc-to points to no page: " + ($bad -join ', ')) }
if ($chk -match 'class="d-bar') { [void]$warn.Add("old heading class d-bar found: use d-h (designs/heading)") }
$tbd = ([regex]::Matches($chk, 'class="tbd"')).Count
$bps = ([regex]::Matches([regex]::Replace($newp, '<!--[\s\S]*?-->', ''), '<template')).Count

$termPath = if (Test-Path "$Dir\term.html") { "$Dir\term.html" } else { Join-Path $assets 'term.html' }
$t = ReadU $termPath
foreach ($ph in '/*{{CSS_DOC}}*/', '<!--{{PAGES}}-->', '/*{{CFG}}*/{}', '{{TERM_TITLE}}') { if (-not $t.Contains($ph)) { throw "term.html lacks placeholder $ph" } }
$title = [Net.WebUtility]::HtmlEncode([string]$cfg.termTitle)
$t = $t.Replace('/*{{CSS_DOC}}*/', (ReadU "$Dir\doc.css")).Replace('/*{{CSS_DESIGNS}}*/', $cssD.ToString()).Replace('/*{{DESIGNS}}*/null', $designJson)
$t = $t.Replace('/*{{CFG}}*/{}', $cfgText).Replace('{{TERM_TITLE}}', $title).Replace('<!--{{NEWPAGES}}-->', $newp).Replace('<!--{{PAGES}}-->', $pages)
# HWPX export in the terminal: assets/hwpx.js + the gray-blue Hangul template (edit history left out), base64
if ($t.Contains('/*{{HWPXJS}}*/')) {
  $hjs = ReadU (Join-Path $assets 'hwpx.js')
  $tplH = Join-Path (Split-Path $assets -Parent) 'templates\gray-blue\hwpx\base.hwpx'
  if (Test-Path $tplH) {
    Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
    $ms = New-Object IO.MemoryStream
    $src = [IO.Compression.ZipFile]::OpenRead($tplH)
    $dst = New-Object IO.Compression.ZipArchive($ms, [IO.Compression.ZipArchiveMode]::Create, $true)
    foreach ($e in $src.Entries) {
      if ($e.FullName -like 'DocHistory/*') { continue }
      $lvl = if ($e.FullName -eq 'mimetype') { [IO.Compression.CompressionLevel]::NoCompression } else { [IO.Compression.CompressionLevel]::Optimal }
      $ne = $dst.CreateEntry($e.FullName, $lvl); $o = $ne.Open(); $i = $e.Open(); $i.CopyTo($o); $i.Close(); $o.Close()
    }
    $dst.Dispose(); $src.Dispose()
    $hjs = $hjs.Replace("/*{{HWPX}}*/''", "'" + [Convert]::ToBase64String($ms.ToArray()) + "'")
  } else { [void]$warn.Add('no Hangul template (templates/gray-blue/hwpx/base.hwpx): HWPX export off') }
  $t = $t.Replace('/*{{HWPXJS}}*/', $hjs)
}
$outDir = Split-Path $Out -Parent
if ($outDir -and -not (Test-Path $outDir)) { New-Item -ItemType Directory -Force $outDir | Out-Null }
[IO.File]::WriteAllText($Out, $t, $u)
foreach ($w in $warn) { "warning: $w" }
$dc = ($cats | ForEach-Object { "$_ " + $lib[$_].Count }) -join ', '
"designs: $dc | page blueprints: $bps"
"terminal: $n pages, $tbd blanks, {0:N2} MB -> $Out" -f ((Get-Item $Out).Length / 1MB)
