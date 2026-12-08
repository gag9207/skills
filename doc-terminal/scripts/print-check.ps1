param([Parameter(Mandatory=$true)][string]$Html, [Parameter(Mandatory=$true)][string]$OutDir, [int]$Width = 1240)
# Verify PDF export the way the user does it: print the built terminal with headless Edge
# (the page's print CSS hides the terminal UI and prints only the active A4 pages),
# then render every PDF page to PNG so the result can be looked at and compared with a reference.
# Note: the print uses the layout saved in doc.json "default" (a fresh browser profile has no saved choice).
# ASCII only (PowerShell 5.1).
$ErrorActionPreference = 'Stop'
New-Item -ItemType Directory -Force $OutDir | Out-Null
$edge = "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe"
if (-not (Test-Path $edge)) { $edge = "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe" }
$pdf = Join-Path $OutDir 'print.pdf'
Remove-Item $pdf -ErrorAction SilentlyContinue
$prof = Join-Path $OutDir 'edge-profile'
# paths may contain spaces and Korean: percent-encode the URL and quote the file arguments
$url = ([Uri](Resolve-Path $Html).Path).AbsoluteUri
$p = Start-Process $edge -ArgumentList '--headless=new', '--disable-gpu', '--no-pdf-header-footer', "--user-data-dir=`"$prof`"", '--virtual-time-budget=4000', "--print-to-pdf=`"$pdf`"", $url -PassThru -WindowStyle Hidden
if (-not $p.WaitForExit(90000)) { $p.Kill(); throw 'Edge did not finish printing' }
if (-not (Test-Path $pdf)) { throw 'no PDF produced' }
$raw = [IO.File]::ReadAllText($pdf, [Text.Encoding]::GetEncoding(28591))
$pages = ([regex]::Matches($raw, '/Type\s*/Page[^s]')).Count
$a4 = $raw -match '/MediaBox \[0 0 59[45]\.\d+ 84[12]\.\d+\]'
"pdf: $pages pages, A4=$a4, {0:N0} KB -> $pdf" -f ((Get-Item $pdf).Length / 1KB)
# render pages in a child process (the WinRT renderer can keep the host process alive)
$q = Start-Process powershell -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"' + (Join-Path $PSScriptRoot 'pdf2png.ps1') + '"'), '-Pdf', "`"$pdf`"", '-OutDir', "`"$OutDir`"", '-Width', $Width -PassThru -WindowStyle Hidden
if (-not $q.WaitForExit(60000)) { $q.Kill() }
Remove-Item $prof -Recurse -Force -ErrorAction SilentlyContinue
Get-ChildItem $OutDir -Filter 'p*.png' | Sort-Object { [int]($_.BaseName.Substring(1)) } | ForEach-Object { "png: $($_.FullName)" }
