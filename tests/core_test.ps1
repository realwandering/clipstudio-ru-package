# Checks that installer/CspPatch.cs builds the same bytes as tools/cspres.py on the synthetic
# fixture, and that the installer script parses. Runs on Windows PowerShell 5.1 and PowerShell 7.
#   powershell -File tests\core_test.ps1 -Work <scratch folder>
param([Parameter(Mandatory)][string]$Work)
$ErrorActionPreference = 'Stop'
$repo = Split-Path $PSScriptRoot -Parent

$errs = $null
[void][Management.Automation.Language.Parser]::ParseFile((Join-Path $repo 'installer\clipstudio-ru.ps1'), [ref]$null, [ref]$errs)
if (@($errs).Count) { $errs | ForEach-Object { Write-Host $_ }; exit 1 }

python (Join-Path $repo 'tests\fixture.py') $Work
if ($LASTEXITCODE) { exit 1 }

Add-Type -Path (Join-Path $repo 'installer\CspPatch.cs')
$tr = [CspRu.FlatJson]::Parse([IO.File]::ReadAllText((Join-Path $Work 'tr.json'), [Text.Encoding]::UTF8))
$r = [CspRu.CspRes]::Patch([IO.File]::ReadAllBytes((Join-Path $Work 'source.bin')), $tr)
if ($r.Error) { Write-Host "patch error: $($r.Error)"; exit 1 }
$want = [IO.File]::ReadAllBytes((Join-Path $Work 'expected.bin'))
if (-not [Linq.Enumerable]::SequenceEqual([byte[]]$r.Data, [byte[]]$want)) { Write-Host 'C# output differs from Python'; exit 1 }
if ($r.Replaced -ne 4) { Write-Host "replaced $($r.Replaced), expected 4"; exit 1 }

$full = [CspRu.FlatJson]::Parse([IO.File]::ReadAllText((Join-Path $repo 'translations\ru.json'), [Text.Encoding]::UTF8))
if ($full.Count -lt 10000) { Write-Host "ru.json parsed to $($full.Count) entries"; exit 1 }

Write-Host "core ok on PowerShell $($PSVersionTable.PSVersion): $($full.Count) translations"
