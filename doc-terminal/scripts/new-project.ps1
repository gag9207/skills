param([Parameter(Mandatory=$true)][string]$Dir, [string]$Template = 'gray-blue', [string]$Name = '')
# Create a document project folder from a template: pages.html + doc.css + doc.json + new-pages.html + img/.
# -Name "<doc name>" fills termTitle / docLabel / pdfName in doc.json. The browser storage key is always made unique,
# so two documents never share saved requests. Refuses to overwrite an existing pages.html. ASCII only (PowerShell 5.1).
$ErrorActionPreference = 'Stop'
$src = Join-Path (Split-Path $PSScriptRoot -Parent) "templates\$Template"
if (-not (Test-Path $src)) { throw "no template '$Template'. available: " + ((Get-ChildItem (Split-Path $src -Parent) -Directory).Name -join ', ') }
if (Test-Path "$Dir\pages.html") { throw "pages.html already exists in $Dir" }
New-Item -ItemType Directory -Force $Dir | Out-Null
Copy-Item "$src\*" $Dir -Recurse

$jf = Join-Path (Resolve-Path $Dir).Path 'doc.json'
$utf8 = New-Object System.Text.UTF8Encoding($false)
$j = [IO.File]::ReadAllText($jf, $utf8)
function Set-JsonStr([string]$text, [string]$k, [string]$v) {
  $v = $v.Replace('\', '/').Replace('"', "'")
  return [regex]::Replace($text, '("' + $k + '"\s*:\s*)"[^"]*"', { param($m) $m.Groups[1].Value + '"' + $v + '"' }, 1)
}
$key = 'doc-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + (Get-Random -Maximum 9999)
$j = Set-JsonStr $j 'key' $key
if ($Name) {
  $parent = Split-Path (Split-Path (Resolve-Path $Dir).Path -Parent) -Leaf
  $suffix = -join ([char[]](0xC18C, 0xD1B5, 0xD130, 0xBBF8, 0xB110))  # "sotong-terminal" in Hangul, kept ASCII here
  $file = ($Name -replace '\s+', '_') + '_' + $suffix
  $j = Set-JsonStr $j 'termTitle' $Name
  $j = Set-JsonStr $j 'pdfName' ($Name -replace '\s+', '_')
  $j = Set-JsonStr $j 'docLabel' ($parent + '/' + $file + '.html')
}
[IO.File]::WriteAllText($jf, $j, $utf8)

"project ready from template '$Template': $Dir (storage key $key)"
Get-ChildItem $Dir -Recurse -File | Select-Object -ExpandProperty FullName
