param([string]$Path, [string]$Dir, [string]$OutDir)
# Unpack a request export saved by the terminal's export button (<prefix>_YYYYMMDD-HHMM.json, default prefix is Korean for "document revision requests").
# The terminal saves the export next to the terminal HTML (the document folder); if the browser cannot, it falls back to Downloads.
# Without -Path, picks the newest doc-terminal-export file in -Dir (the document folder) and in the Downloads folder.
# Writes prompt.txt and the attached pictures (R01-<n>.png ...) into OutDir and prints the prompt and picture paths.
# ASCII only (PowerShell 5.1).
$ErrorActionPreference = 'Stop'
$u = New-Object System.Text.UTF8Encoding($false)
if (-not $Path) {
  $dl = $null
  try { $dl = (Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Shell Folders').'{374DE290-123F-4565-9164-39C4925E467B}' } catch {}
  if (-not $dl) { $dl = Join-Path $env:USERPROFILE 'Downloads' }
  $roots = @()
  if ($Dir) { $roots += $Dir }
  $roots += $dl
  $f = $roots | Where-Object { Test-Path -LiteralPath $_ } | ForEach-Object { Get-ChildItem -LiteralPath $_ -Filter '*.json' -File -ErrorAction SilentlyContinue } |
       Where-Object { $_.Name -match '_\d{8}-\d{4}( \(\d+\))?\.json$' } |
       Sort-Object LastWriteTime -Descending |
       Where-Object { [IO.File]::ReadAllText($_.FullName, $u).Contains('"doc-terminal-export/') } |
       Select-Object -First 1
  if (-not $f) { throw "no request export (*_YYYYMMDD-HHMM.json) in " + ($roots -join ' ; ') }
  $Path = $f.FullName
}
if (-not $OutDir) { $OutDir = Join-Path $env:TEMP ('doc-requests-' + [IO.Path]::GetFileNameWithoutExtension($Path).GetHashCode().ToString('x')) }
New-Item -ItemType Directory -Force $OutDir | Out-Null
$j = [IO.File]::ReadAllText($Path, $u) | ConvertFrom-Json
[IO.File]::WriteAllText((Join-Path $OutDir 'prompt.txt'), $j.prompt, $u)
"file: $Path"
"exported: $($j.exported) | requests: $($j.count) | images: $($j.images) | layout: $($j.layout)"
"----- prompt -----"
$j.prompt
"----- images -----"
function Save-Pic($name, $src, $how) {
  if ($src -notmatch '^data:image/(\w+);base64,(.+)$') { return }
  $ext = if ($Matches[1] -eq 'jpeg') { 'jpg' } else { $Matches[1] }
  # file name = picture name in the prompt (e.g. R01-<picture>1 or E03), taken from the JSON data
  $out = Join-Path $OutDir ("{0}.{1}" -f $name, $ext)
  [IO.File]::WriteAllBytes($out, [Convert]::FromBase64String($Matches[2]))
  "$name ($how) -> $out"
}
foreach ($r in $j.requests) { foreach ($g in $r.imgs) { Save-Pic $g.name $g.src $g.how } }
# pictures placed into the document with the terminal's edit mode: edits[] with src (bake into img/<id>.png)
foreach ($e in $j.edits) { if ($e.src) { Save-Pic $e.name $e.src ("edit " + $e.id) } }
if ($j.design) { "design: " + ($j.design | ConvertTo-Json -Compress) }
