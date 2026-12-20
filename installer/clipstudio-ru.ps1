#Requires -Version 5.1
<#
.SYNOPSIS
    Russian patch for Clip Studio Paint: finds the installed program and translates it in place.

.DESCRIPTION
    Translates the English UI of Clip Studio Paint, the CLIP STUDIO launcher, the filter plug-ins
    and the updater window on this computer, from translations\ru.json. Original files are copied
    to <install>\_clipstudio-ru\backup first, so "restore" brings English back. No CELSYS file is
    shipped with the patch: everything is built from the copy installed here.

.EXAMPLE
    install.cmd                 # interactive menu
    install.cmd install         # translate without questions
    install.cmd restore         # bring English back
    install.cmd status -Path "D:\CLIP STUDIO 1.5"
#>
[CmdletBinding()]
param(
    [Parameter(Position = 0)]
    [ValidateSet('menu', 'install', 'restore', 'status')]
    [string]$Action = 'menu',
    [string]$Path,
    [switch]$Yes,
    [switch]$Plain,
    [string]$ResultFile
)

$ErrorActionPreference = 'Stop'
$Here = $PSScriptRoot
$DataFile = Join-Path (Split-Path $Here -Parent) 'translations\ru.json'
$CoreFile = Join-Path $Here 'CspPatch.cs'
$RuCulture = [Globalization.CultureInfo]::GetCultureInfo('ru-RU')
$ProcNames = @('CLIPStudioPaint', 'CLIPStudio', 'CLIPStudioUpdater')

# ── terminal ────────────────────────────────────────────────────────────────

$Esc = [char]27
try { [Console]::OutputEncoding = New-Object Text.UTF8Encoding $false } catch { }
$Redirected = $false
try { $Redirected = [Console]::IsOutputRedirected } catch { }
$Vt = (-not $Redirected) -and ($Host.UI.SupportsVirtualTerminal -or [bool]$env:WT_SESSION)
$Color = $Vt -and -not $Plain -and -not $env:NO_COLOR
$Fancy = [bool]$env:WT_SESSION -or ($env:TERM_PROGRAM -eq 'vscode')

# Pastel tokens shared with gpu-free: sky for the question asked, mint for done,
# coral for failed, butter for "look at this", hues for the gradients.
$Themes = @{
    dark  = @{ accent = 'A9CCF5'; ok = 'A6E3B8'; err = 'F2A1A1'; warn = 'EFD39A'; dim = '8E92A9'
               hues = @('C9B8F2', 'A9CCF5', 'A8DEDA', 'A6E3B8', 'F7C4A5', 'F2B8D2') }
    light = @{ accent = '2F6FB0'; ok = '2E8A55'; err = 'C0444F'; warn = '94680A'; dim = '6B6F82'
               hues = @('A48BE0', '2F6FB0', '5FB3AB', '2E8A55', 'E39A6A', 'DD86AE') }
}
$ThemeName = $env:CSP_RU_THEME
if (-not $ThemeName) {
    $bg = 'Black'
    try { $bg = [string][Console]::BackgroundColor } catch { }
    $ThemeName = if ($bg -in @('White', 'Gray')) { 'light' } else { 'dark' }
}
if (-not $Themes.ContainsKey($ThemeName)) { $ThemeName = 'dark' }
$P = $Themes[$ThemeName]

function Get-Rgb([string]$hex) {
    , @([Convert]::ToInt32($hex.Substring(0, 2), 16), [Convert]::ToInt32($hex.Substring(2, 2), 16), [Convert]::ToInt32($hex.Substring(4, 2), 16))
}

function Get-Fg([int[]]$rgb) { "$Esc[38;2;$($rgb[0]);$($rgb[1]);$($rgb[2])m" }

function Format-Role([string]$role, [string]$text) {
    if (-not $Color -or -not $text) { return $text }
    (Get-Fg (Get-Rgb $P[$role])) + $text + "$Esc[39m"
}

function Format-Bold([string]$text) { if ($Color) { "$Esc[1m$text$Esc[22m" } else { $text } }

# Colour of a point 0..1 along the gradient through the given stops (smoothstep between stops).
function Get-GradientRgb([string[]]$stops, [double]$t) {
    if ($stops.Count -eq 1) { return (Get-Rgb $stops[0]) }
    $t = [Math]::Min(1.0, [Math]::Max(0.0, $t))
    $seg = [Math]::Min($stops.Count - 2, [int][Math]::Floor($t * ($stops.Count - 1)))
    $u = $t * ($stops.Count - 1) - $seg
    $u = $u * $u * (3 - 2 * $u)
    $a = Get-Rgb $stops[$seg]; $b = Get-Rgb $stops[$seg + 1]
    , @([int]($a[0] + ($b[0] - $a[0]) * $u), [int]($a[1] + ($b[1] - $a[1]) * $u), [int]($a[2] + ($b[2] - $a[2]) * $u))
}

function Format-Gradient([string]$text, [string[]]$stops) {
    if (-not $Color) { return $text }
    $sb = New-Object Text.StringBuilder
    $n = [Math]::Max(1, $text.Length - 1)
    for ($i = 0; $i -lt $text.Length; $i++) {
        [void]$sb.Append((Get-Fg (Get-GradientRgb $stops ($i / $n)))).Append($text[$i])
    }
    [void]$sb.Append("$Esc[39m")
    $sb.ToString()
}

# A progress bar with 1/8-cell precision, coloured along a gradient.
function Format-Bar([double]$fraction, [int]$width) {
    $fraction = [Math]::Min(1.0, [Math]::Max(0.0, $fraction))
    $eighths = if ($Fancy) { @('', '▏', '▎', '▍', '▌', '▋', '▊', '▉') } else { @('', '', '', '', '▌', '▌', '▌', '▌') }
    $cells = $fraction * $width
    $full = [int][Math]::Floor($cells)
    $part = [int][Math]::Floor(($cells - $full) * 8)
    $sb = New-Object Text.StringBuilder
    for ($i = 0; $i -lt $width; $i++) {
        $ch = if ($i -lt $full) { '█' } elseif ($i -eq $full -and $part -gt 0) { $eighths[$part] } else { $null }
        if ($ch) {
            if ($Color) { [void]$sb.Append((Get-Fg (Get-GradientRgb $P.hues[0..3] ($i / [Math]::Max(1, $width - 1))))) }
            [void]$sb.Append($ch)
        }
        else {
            [void]$sb.Append((Format-Role dim $(if ($Fancy) { '·' } else { '.' })))
        }
    }
    if ($Color) { [void]$sb.Append("$Esc[39m") }
    $sb.ToString()
}

$SpinFrames = if ($Fancy) { @('⠋', '⠙', '⠹', '⠸', '⠼', '⠴', '⠦', '⠧', '⠇', '⠏') } else { @('-', '\', '|', '/') }
$script:Spin = 0
function Get-Spinner { $script:Spin = ($script:Spin + 1) % $SpinFrames.Count; Format-Role accent $SpinFrames[$script:Spin] }

function Format-Count([int]$n) { [string]::Format($RuCulture, '{0:N0}', $n) }

function Get-Plural([int]$n, [string]$one, [string]$few, [string]$many) {
    $m10 = $n % 10; $m100 = $n % 100
    if ($m10 -eq 1 -and $m100 -ne 11) { return $one }
    if ($m10 -ge 2 -and $m10 -le 4 -and ($m100 -lt 12 -or $m100 -gt 14)) { return $few }
    $many
}

function Format-Strings([int]$n) { '{0} {1}' -f (Format-Count $n), (Get-Plural $n 'строка' 'строки' 'строк') }

function Format-Files([int]$n) { '{0} {1}' -f (Format-Count $n), (Get-Plural $n 'файл' 'файла' 'файлов') }

function Limit-Text([string]$text, [int]$max) {
    if ($text.Length -le $max) { return $text }
    $keep = [Math]::Max(4, $max - 1)
    $head = [int]($keep / 3)
    $text.Substring(0, $head) + '…' + $text.Substring($text.Length - ($keep - $head))
}

$script:Frame = New-Object Text.StringBuilder
function Add-Line([string]$text = '') { [void]$script:Frame.Append($text).Append($(if ($Vt) { "$Esc[K" } else { '' })).Append("`n") }
function Show-Frame {
    $body = $script:Frame.ToString()
    [void]$script:Frame.Clear()
    if ($Vt) { [Console]::Write("$Esc[H" + $body + "$Esc[J") }
    else { Clear-Host; [Console]::Write($body) }
}

function Get-Width { try { [Math]::Max(40, [Console]::WindowWidth) } catch { 80 } }

# ── data ────────────────────────────────────────────────────────────────────

function Initialize-Core {
    if (-not ('CspRu.CspRes' -as [type])) { Add-Type -Path $CoreFile }
    $script:Tr = [CspRu.FlatJson]::Parse([IO.File]::ReadAllText($DataFile, [Text.Encoding]::UTF8))
}

$script:Hasher = [Security.Cryptography.SHA256]::Create()
function Get-Sha([string]$file) {
    $fs = [IO.File]::OpenRead($file)
    try { [BitConverter]::ToString($script:Hasher.ComputeHash($fs)).Replace('-', '') } finally { $fs.Dispose() }
}

function Get-Components([string]$root) {
    $paint = Join-Path $root 'CLIP STUDIO PAINT'
    $launcher = Join-Path $root 'CLIP STUDIO'
    @(
        [pscustomobject]@{ Key = 'paint'; Name = 'Clip Studio Paint'; Busy = 'Переводим Clip Studio Paint'; Kind = 'res'
            Sources = @(@{ Dir = Join-Path $paint 'resource\english'; Tag = 'paint' }) }
        [pscustomobject]@{ Key = 'launcher'; Name = 'Лаунчер CLIP STUDIO'; Busy = 'Переводим лаунчер'; Kind = 'res'
            Sources = @(@{ Dir = Join-Path $launcher 'resource\english'; Tag = 'launcher' }) }
        [pscustomobject]@{ Key = 'filters'; Name = 'Фильтры'; Busy = 'Переводим фильтры'; Kind = 'pe'
            Sources = @(@{ Dir = Join-Path $paint 'PlugIn\PAINT'; Tag = 'filters' }) }
        [pscustomobject]@{ Key = 'updater'; Name = 'Окно обновления'; Busy = 'Переводим окно обновления'; Kind = 'res'
            Sources = @(@{ Dir = Join-Path $paint 'updater\resource\english'; Tag = 'updater-paint' },
                        @{ Dir = Join-Path $launcher 'updater\resource\english'; Tag = 'updater-launcher' }) }
    )
}

function Get-ComponentFiles($comp) {
    foreach ($src in $comp.Sources) {
        if (-not (Test-Path -LiteralPath $src.Dir -PathType Container)) { continue }
        foreach ($f in Get-ChildItem -LiteralPath $src.Dir -File) {
            if ($comp.Kind -eq 'pe' -and $f.Extension -ne '.dll') { continue }
            [pscustomobject]@{ Path = $f.FullName; Rel = "$($src.Tag)/$($f.Name)" }
        }
    }
}

function Get-StateDir([string]$root) { Join-Path $root '_clipstudio-ru' }

function Read-State([string]$root) {
    $files = @{}
    $f = Join-Path (Get-StateDir $root) 'state.json'
    if (Test-Path -LiteralPath $f) {
        $j = [IO.File]::ReadAllText($f, [Text.Encoding]::UTF8) | ConvertFrom-Json
        foreach ($p in $j.files.PSObject.Properties) {
            $files[$p.Name] = @{ orig = [string]$p.Value.orig; patched = [string]$p.Value.patched; n = [int]$p.Value.n }
        }
    }
    $files
}

function Write-State([string]$root, $files) {
    $dir = Get-StateDir $root
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir | Out-Null }
    $o = [ordered]@{ format = 1; files = [ordered]@{} }
    foreach ($k in ($files.Keys | Sort-Object)) {
        $v = $files[$k]
        $o.files[$k] = [ordered]@{ orig = $v.orig; patched = $v.patched; n = $v.n }
    }
    $tmp = Join-Path $dir 'state.json.tmp'
    [IO.File]::WriteAllText($tmp, ($o | ConvertTo-Json -Depth 5), (New-Object Text.UTF8Encoding $false))
    Move-Item -LiteralPath $tmp -Destination (Join-Path $dir 'state.json') -Force
}

# ── finding Clip Studio ─────────────────────────────────────────────────────

# A folder is an installation root when it holds "CLIP STUDIO PAINT\resource\english".
function Resolve-InstallRoot([string]$dir) {
    if (-not $dir) { return $null }
    try {
        $dir = $dir.Trim().Trim('"').TrimEnd('\')
        if (-not $dir -or -not [IO.Directory]::Exists($dir)) { return $null }
        $dir = [IO.Path]::GetFullPath($dir).TrimEnd('\')
    }
    catch { return $null }
    if (Test-Path -LiteralPath (Join-Path $dir 'CLIP STUDIO PAINT\resource\english')) { return $dir }
    if ((Test-Path -LiteralPath (Join-Path $dir 'resource\english')) -and (Test-Path -LiteralPath (Join-Path $dir 'CLIPStudioPaint.exe'))) {
        return (Split-Path $dir -Parent)
    }
    try {
        foreach ($sub in Get-ChildItem -LiteralPath $dir -Directory -ErrorAction Stop) {
            if (Test-Path -LiteralPath (Join-Path $sub.FullName 'CLIP STUDIO PAINT\resource\english')) { return $sub.FullName }
        }
    }
    catch { }
    $null
}

function Find-Installs {
    $cand = New-Object Collections.Generic.List[string]
    if ($Path) { $cand.Add($Path) }

    # The patch folder placed next to the program.
    $d = Split-Path $Here -Parent
    for ($i = 0; $i -lt 3 -and $d; $i++) { $cand.Add($d); $d = Split-Path $d -Parent }

    # Installer records.
    foreach ($key in @('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
            'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
            'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*')) {
        try {
            foreach ($e in Get-ItemProperty -Path $key -ErrorAction SilentlyContinue) {
                $name = [string]$e.PSObject.Properties['DisplayName'].Value
                if ($name -notlike '*CLIP STUDIO*') { continue }
                foreach ($prop in @('InstallLocation', 'DisplayIcon', 'UninstallString')) {
                    $v = [string]$e.PSObject.Properties[$prop].Value
                    if (-not $v) { continue }
                    $v = $v.Trim('"')
                    if ($v -match '^(.*?\.exe)') { $v = Split-Path $Matches[1] -Parent }
                    $cand.Add($v); $cand.Add((Split-Path $v -Parent))
                }
            }
        }
        catch { }
    }

    # Usual places and the top two levels of every fixed drive.
    foreach ($pf in @($env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:ProgramW6432)) {
        if ($pf) { $cand.Add((Join-Path $pf 'CELSYS')) }
    }
    foreach ($drive in [IO.DriveInfo]::GetDrives()) {
        if ($drive.DriveType -ne 'Fixed' -or -not $drive.IsReady) { continue }
        $r = $drive.RootDirectory.FullName
        try {
            foreach ($top in Get-ChildItem -LiteralPath $r -Directory -ErrorAction Stop) {
                if ($top.Name -like 'CLIP STUDIO*' -or $top.Name -like 'CELSYS*') { $cand.Add($top.FullName); continue }
                if ($top.Name -in @('Windows', '$Recycle.Bin', 'System Volume Information', 'ProgramData', 'Users')) { continue }
                try {
                    foreach ($sub in Get-ChildItem -LiteralPath $top.FullName -Directory -ErrorAction Stop) {
                        if ($sub.Name -like 'CLIP STUDIO*' -or $sub.Name -like 'CELSYS*') { $cand.Add($sub.FullName) }
                    }
                }
                catch { }
            }
        }
        catch { }
    }

    # Steam libraries.
    try {
        $steam = (Get-ItemProperty 'HKCU:\SOFTWARE\Valve\Steam' -ErrorAction Stop).SteamPath
        if ($steam) {
            $libs = @($steam)
            $vdf = Join-Path $steam 'steamapps\libraryfolders.vdf'
            if (Test-Path -LiteralPath $vdf) {
                foreach ($m in [regex]::Matches([IO.File]::ReadAllText($vdf), '"path"\s+"([^"]+)"')) { $libs += $m.Groups[1].Value.Replace('\\', '\') }
            }
            foreach ($lib in $libs) {
                $common = Join-Path $lib 'steamapps\common'
                if (Test-Path -LiteralPath $common) {
                    foreach ($g in Get-ChildItem -LiteralPath $common -Directory -ErrorAction SilentlyContinue) {
                        if ($g.Name -like '*CLIP STUDIO*') { $cand.Add($g.FullName) }
                    }
                }
            }
        }
    }
    catch { }

    $seen = @{}
    foreach ($c in $cand) {
        $root = Resolve-InstallRoot $c
        if ($root -and -not $seen.ContainsKey($root.ToLowerInvariant())) {
            $seen[$root.ToLowerInvariant()] = $true
            $root
        }
    }
}

# ── status, install, restore ────────────────────────────────────────────────

function Get-ComponentStatus($comp, $state) {
    $files = @(Get-ComponentFiles $comp)
    if ($files.Count -eq 0) { return [pscustomobject]@{ Code = 'missing'; Strings = 0 } }
    $translatable = 0; $patched = 0; $changed = 0; $untracked = 0; $n = 0
    foreach ($f in $files) {
        $st = $state[$f.Rel]
        if (-not $st) { $untracked++; continue }
        if ($st.patched -eq $st.orig) {
            if ((Get-Sha $f.Path) -ne $st.orig) { $changed++ }
            continue
        }
        $translatable++
        $cur = Get-Sha $f.Path
        if ($cur -eq $st.patched) { $patched++; $n += $st.n }
        elseif ($cur -ne $st.orig) { $changed++ }
    }
    $code = if ($patched -eq 0 -and $changed -eq 0) { 'en' }
    elseif ($changed -gt 0 -or $untracked -gt 0) { 'updated' }
    elseif ($patched -eq $translatable) { 'ru' }
    else { 'partial' }
    [pscustomobject]@{ Code = $code; Strings = $n }
}

function Test-AlreadyTranslated($comp, [string]$file) {
    if ($comp.Kind -eq 'pe') { return ([CspRu.PeStrings]::Inspect($file, 9, $null).Cyrillic -gt 0) }
    [CspRu.CspRes]::Patch([IO.File]::ReadAllBytes($file), $null).Cyrillic -gt 0
}

function Get-RunningApps {
    @(Get-Process -Name $ProcNames -ErrorAction SilentlyContinue | ForEach-Object { $_.ProcessName } | Sort-Object -Unique)
}

function Test-Writable([string]$root) {
    foreach ($comp in Get-Components $root) {
        foreach ($src in $comp.Sources) {
            if (-not (Test-Path -LiteralPath $src.Dir)) { continue }
            $probe = Join-Path $src.Dir ('.csp-ru-probe-' + [guid]::NewGuid().ToString('N'))
            try { [IO.File]::WriteAllBytes($probe, [byte[]]@()); Remove-Item -LiteralPath $probe -Force }
            catch { return $false }
        }
    }
    $true
}

function Copy-Over([string]$from, [string]$to) {
    $dir = Split-Path $to -Parent
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    [IO.File]::Copy($from, $to, $true)
}

# Runs install or restore over every component; $Report is called with (component, done, total).
function Invoke-Patch([string]$root, [string]$mode, [scriptblock]$Report) {
    $state = Read-State $root
    $stateDir = Get-StateDir $root
    $comps = @(Get-Components $root)
    $plan = @()
    foreach ($c in $comps) { $plan += , @($c, @(Get-ComponentFiles $c)) }
    $total = 0; foreach ($p in $plan) { $total += $p[1].Count }
    $done = 0
    $lines = New-Object Collections.Generic.List[object]
    $errors = New-Object Collections.Generic.List[string]

    foreach ($p in $plan) {
        $comp = $p[0]; $files = $p[1]
        if ($files.Count -eq 0) { continue }
        $replaced = 0; $restored = 0; $foreign = 0; $failed = 0; $skipped = 0
        foreach ($f in $files) {
            & $Report $comp $done $total
            $done++
            $bk = Join-Path $stateDir ('backup\' + $f.Rel.Replace('/', '\'))
            $st = $state[$f.Rel]
            try {
                $cur = Get-Sha $f.Path
                if ($mode -eq 'restore') {
                    if (-not $st) { continue }
                    if ($cur -eq $st.orig) { continue }
                    if ($cur -ne $st.patched) { $skipped++; continue }
                    if (-not (Test-Path -LiteralPath $bk) -or (Get-Sha $bk) -ne $st.orig) { $failed++; continue }
                    Copy-Over $bk $f.Path
                    $restored++
                    continue
                }

                # install: find the original, keep a copy of it, build the translation from it.
                if ($st -and $cur -eq $st.patched -and $st.patched -ne $st.orig) {
                    if (-not (Test-Path -LiteralPath $bk) -or (Get-Sha $bk) -ne $st.orig) { $failed++; continue }
                }
                elseif ($st -and $cur -eq $st.orig) {
                    if (-not (Test-Path -LiteralPath $bk) -or (Get-Sha $bk) -ne $cur) { Copy-Over $f.Path $bk }
                }
                else {
                    if (Test-AlreadyTranslated $comp $f.Path) { $foreign++; continue }
                    Copy-Over $f.Path $bk
                    $st = @{ orig = $cur; patched = $cur; n = 0 }
                    $state[$f.Rel] = $st
                }

                if ($comp.Kind -eq 'res') {
                    $data = [IO.File]::ReadAllBytes($bk)
                    $r = [CspRu.CspRes]::Patch($data, $script:Tr)
                    if ($r.Error) { $failed++; continue }
                    $new = if ($r.Data) { $r.Data } else { $data }
                    $tmp = $f.Path + '.csp-ru.tmp'
                    [IO.File]::WriteAllBytes($tmp, $new)
                    [IO.File]::Copy($tmp, $f.Path, $true)
                    Remove-Item -LiteralPath $tmp -Force
                }
                else {
                    $tmp = $f.Path + '.csp-ru.tmp'
                    [IO.File]::Copy($bk, $tmp, $true)
                    $r = [CspRu.PeStrings]::Translate($tmp, 9, $script:Tr)
                    if ($r.Error) { Remove-Item -LiteralPath $tmp -Force; $failed++; continue }
                    [IO.File]::Copy($tmp, $f.Path, $true)
                    Remove-Item -LiteralPath $tmp -Force
                }
                $st.patched = Get-Sha $f.Path
                $st.n = $r.Replaced
                $replaced += $r.Replaced
            }
            catch {
                $failed++
                if ($errors.Count -lt 6) { $errors.Add(('{0}: {1}' -f $comp.Name, $_.Exception.Message)) }
            }
            finally {
                if ($mode -eq 'install') { Write-State $root $state }
            }
        }
        & $Report $comp $done $total

        if ($mode -eq 'install') {
            if ($replaced -gt 0) { $lines.Add(@{ role = 'ok'; text = ('{0}: {1} на русском' -f $comp.Name, (Format-Strings $replaced)) }) }
            if ($foreign -gt 0) { $errors.Add(('{0}: {1} уже переведено другим способом. Верните оригинал (переустановите Clip Studio) и запустите снова.' -f $comp.Name, (Format-Files $foreign))) }
        }
        else {
            if ($restored -gt 0) { $lines.Add(@{ role = 'ok'; text = ('{0}: английский возвращён' -f $comp.Name) }) }
            if ($skipped -gt 0) { $lines.Add(@{ role = 'warn'; text = ('{0}: {1} обновилось после перевода и уже на английском' -f $comp.Name, (Format-Files $skipped)) }) }
        }
        if ($failed -gt 0) { $errors.Add(('{0}: не удалось обработать {1}' -f $comp.Name, (Format-Files $failed))) }
    }
    if ($mode -eq 'install' -and $lines.Count -gt 0) {
        $lines.Add(@{ role = 'dim'; text = 'Выберите в Clip Studio язык English: перевод стоит на его месте.' })
    }
    if ($mode -eq 'restore' -and $lines.Count -eq 0 -and $errors.Count -eq 0) {
        $lines.Add(@{ role = 'dim'; text = 'Clip Studio уже на английском.' })
    }
    [pscustomobject]@{ Ok = ($errors.Count -eq 0); Lines = [object[]]$lines.ToArray(); Errors = [string[]]$errors.ToArray() }
}

# Runs this script elevated for one action and reads its result back.
function Invoke-Elevated([string]$mode, [string]$root) {
    $dir = Get-StateDir $root
    $result = Join-Path $dir ('result-' + [guid]::NewGuid().ToString('N') + '.json')
    $exe = (Get-Process -Id $PID).Path
    $argList = '-NoProfile -ExecutionPolicy Bypass -File "{0}" {1} -Path "{2}" -Yes -ResultFile "{3}"' -f $PSCommandPath, $mode, $root, $result
    try { Start-Process -FilePath $exe -ArgumentList $argList -Verb RunAs -Wait | Out-Null }
    catch { return [pscustomobject]@{ Ok = $false; Lines = @(); Errors = @('Нужны права администратора, а запрос отклонён.') } }
    if (Test-Path -LiteralPath $result) {
        $r = [IO.File]::ReadAllText($result, [Text.Encoding]::UTF8) | ConvertFrom-Json
        Remove-Item -LiteralPath $result -Force
        $lines = @(foreach ($l in @($r.Lines)) { if ($l) { @{ role = $l.role; text = $l.text } } })
        return [pscustomobject]@{ Ok = [bool]$r.Ok; Lines = $lines; Errors = @($r.Errors | Where-Object { $_ }) }
    }
    [pscustomobject]@{ Ok = $false; Lines = @(); Errors = @('Окно администратора закрылось, не сообщив результат.') }
}

function Save-Result($res) {
    if (-not $ResultFile) { return }
    $dir = Split-Path $ResultFile -Parent
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    [IO.File]::WriteAllText($ResultFile, ($res | ConvertTo-Json -Depth 5), (New-Object Text.UTF8Encoding $false))
}

# ── screens ─────────────────────────────────────────────────────────────────

$StatusText = @{
    ru      = @('ok', 'русский')
    en      = @('dim', 'английский')
    partial = @('warn', 'переведён частично')
    updated = @('warn', 'обновился после перевода')
    missing = @('dim', 'не найден')
}

function Add-Header {
    Add-Line ''
    Add-Line ('  ' + (Format-Bold (Format-Gradient 'Clip Studio · русификатор' $P.hues[0..3])))
    Add-Line ('  ' + (Format-Role dim ('{0} перевода · Paint, лаунчер, фильтры, окно обновления' -f (Format-Strings $script:Tr.Count))))
    Add-Line ''
}

function Add-InstallBlock([string]$root, $statuses) {
    Add-Line ('  ' + (Format-Role accent (Limit-Text $root ((Get-Width) - 4))))
    foreach ($s in $statuses) {
        $t = $StatusText[$s.Status.Code]
        $label = Format-Role $t[0] $t[1]
        if ($s.Status.Code -eq 'ru' -and $s.Status.Strings -gt 0) { $label += Format-Role dim (' · ' + (Format-Strings $s.Status.Strings)) }
        Add-Line ('    {0,-22}{1}' -f $s.Comp.Name, $label)
    }
}

function Get-AllStatus([string]$root) {
    $state = Read-State $root
    @(foreach ($c in Get-Components $root) { [pscustomobject]@{ Comp = $c; Status = (Get-ComponentStatus $c $state) } })
}

function Show-Progress([string]$root, $comp, [int]$done, [int]$total, [string]$verb) {
    $w = [Math]::Min(48, (Get-Width) - 12)
    $frac = if ($total) { $done / $total } else { 1 }
    if ($script:InMenu) {
        Add-Header
        Add-Line ('  ' + (Format-Role accent (Limit-Text $root ((Get-Width) - 4))))
        Add-Line ''
        Add-Line ('  {0} {1}…' -f (Get-Spinner), $(if ($verb -eq 'install') { $comp.Busy } else { 'Возвращаем английский: ' + $comp.Name }))
        Add-Line ('    {0} {1}' -f (Format-Bar $frac $w), (Format-Role dim ('{0} %' -f [int]($frac * 100))))
        Show-Frame
    }
    elseif ($Vt) {
        $text = if ($verb -eq 'install') { $comp.Busy } else { 'Возвращаем английский: ' + $comp.Name }
        [Console]::Write("`r  {0} {1} {2}$Esc[K" -f (Get-Spinner), (Format-Bar $frac 24), (Limit-Text $text ((Get-Width) - 34)))
    }
}

function Write-Result($res) {
    foreach ($l in $res.Lines) { [Console]::WriteLine('  ' + (Format-Role $l.role $l.text)) }
    foreach ($e in $res.Errors) { [Console]::WriteLine('  ' + (Format-Role err $e)) }
}

# One install or restore, with the checks around it; returns the result.
function Start-Patch([string]$root, [string]$mode) {
    $running = Get-RunningApps
    if ($running.Count -gt 0) {
        $names = ($running | ForEach-Object { switch ($_) { 'CLIPStudioPaint' { 'Clip Studio Paint' } 'CLIPStudio' { 'лаунчер CLIP STUDIO' } default { 'обновление Clip Studio' } } }) -join ', '
        return [pscustomobject]@{ Ok = $false; Lines = @(); Errors = @("Закройте $names и повторите.") }
    }
    if (-not (Test-Writable $root)) {
        if ($ResultFile) { return [pscustomobject]@{ Ok = $false; Lines = @(); Errors = @('Нет прав на запись в папку Clip Studio.') } }
        if ($script:InMenu) {
            Add-Header
            Add-Line ('  ' + (Format-Role accent (Limit-Text $root ((Get-Width) - 4))))
            Add-Line ''
            Add-Line ('  ' + (Format-Role warn 'Папка защищена: продолжаем в окне администратора…'))
            Show-Frame
        }
        else { [Console]::WriteLine('  ' + (Format-Role warn 'Папка защищена: продолжаем в окне администратора…')) }
        return (Invoke-Elevated $mode $root)
    }
    $res = Invoke-Patch $root $mode { param($c, $d, $t) Show-Progress $root $c $d $t $mode }
    if (-not $script:InMenu -and $Vt) { [Console]::Write("`r$Esc[K") }
    $res
}

function Read-Folder {
    Add-Header
    Add-Line ('  ' + (Format-Role accent 'Папка, куда установлена Clip Studio'))
    Add-Line ('  ' + (Format-Role dim 'например  C:\Program Files\CELSYS\CLIP STUDIO 1.5'))
    Add-Line ''
    Show-Frame
    if ($Vt) { [Console]::Write("$Esc[?25h") }
    [Console]::Write('  › ')
    $line = [Console]::ReadLine()
    if ($Vt) { [Console]::Write("$Esc[?25l") }
    Resolve-InstallRoot $line
}

function Add-MenuFrame([string]$current, $statuses, $items, [int]$sel, $message) {
    Add-Header
    if ($current) { Add-InstallBlock $current $statuses }
    else { Add-Line ('  ' + (Format-Role warn 'Clip Studio не найдена. Укажите папку, куда она установлена.')) }
    Add-Line ''
    for ($i = 0; $i -lt $items.Count; $i++) {
        $it = $items[$i]
        if ($i -eq $sel) { Add-Line ('  ' + (Format-Role accent '›') + ' ' + (Format-Bold (Format-Role accent $it[1]))) }
        elseif (-not $it[2]) { Add-Line ('    ' + (Format-Role dim $it[1])) }
        else { Add-Line ('    ' + $it[1]) }
    }
    if ($message) {
        Add-Line ''
        foreach ($l in $message.Lines) { Add-Line ('  ' + (Format-Role $l.role $l.text)) }
        foreach ($e in $message.Errors) { Add-Line ('  ' + (Format-Role err $e)) }
    }
}

function Show-Menu {
    $installs = @(Find-Installs)
    $sel = 0
    $current = if ($installs.Count) { $installs[0] } else { $null }
    $message = $null
    $statuses = if ($current) { Get-AllStatus $current } else { @() }

    while ($true) {
        $anyRu = @($statuses | Where-Object { $_.Status.Code -in @('ru', 'partial', 'updated') }).Count -gt 0
        $allRu = $statuses.Count -gt 0 -and @($statuses | Where-Object { $_.Status.Code -notin @('ru', 'missing') }).Count -eq 0
        $items = @()
        if ($current) {
            $items += , @('install', $(if ($allRu) { 'Переустановить перевод' } else { 'Установить русский' }), $true)
            $items += , @('restore', 'Вернуть английский', $anyRu)
        }
        if ($installs.Count -gt 1) { $items += , @('switch', 'Другая копия Clip Studio', $true) }
        $items += , @('folder', $(if ($current) { 'Указать другую папку' } else { 'Указать папку с Clip Studio' }), $true)
        $items += , @('quit', 'Выйти', $true)
        if ($sel -ge $items.Count) { $sel = $items.Count - 1 }

        Add-MenuFrame $current $statuses $items $sel $message
        Show-Frame

        # (no switch here: `continue` inside a switch would not restart this loop)
        $k = [Console]::ReadKey($true)
        if ($k.Key -eq [ConsoleKey]::UpArrow) {
            do { $sel = ($sel - 1 + $items.Count) % $items.Count } while (-not $items[$sel][2])
            continue
        }
        if ($k.Key -eq [ConsoleKey]::DownArrow) {
            do { $sel = ($sel + 1) % $items.Count } while (-not $items[$sel][2])
            continue
        }
        if ($k.Key -eq [ConsoleKey]::Escape) { return }
        if ($k.Key -ne [ConsoleKey]::Enter) { continue }
        $choice = $items[$sel]
        if (-not $choice[2]) { continue }
        $message = $null
        switch ($choice[0]) {
            'quit' { return }
            'install' { $message = Start-Patch $current 'install'; $statuses = Get-AllStatus $current }
            'restore' { $message = Start-Patch $current 'restore'; $statuses = Get-AllStatus $current }
            'switch' {
                $idx = [Array]::IndexOf($installs, $current)
                $current = $installs[($idx + 1) % $installs.Count]
                $statuses = Get-AllStatus $current
            }
            'folder' {
                $root = Read-Folder
                if ($root) {
                    if ($installs -notcontains $root) { $installs = @($root) + $installs }
                    $current = $root; $statuses = Get-AllStatus $current; $sel = 0
                }
                else { $message = [pscustomobject]@{ Lines = @(); Errors = @('Там нет Clip Studio Paint.') } }
            }
        }
    }
}

if ($env:CSP_RU_NO_MAIN -eq '1') { return }  # lets tests dot-source the functions

# ── entry ───────────────────────────────────────────────────────────────────

$script:InMenu = $false
try {
    Initialize-Core
}
catch {
    [Console]::WriteLine('Не удалось загрузить русификатор: ' + $_.Exception.Message)
    if (-not $Yes) { [void](Read-Host 'Enter — закрыть') }
    exit 2
}

if ($Action -eq 'menu') {
    if ($Redirected -or -not $Vt) { $Action = 'status' }
}

if ($Action -eq 'menu') {
    $script:InMenu = $true
    [Console]::Write("$Esc[?1049h$Esc[?25l")
    try { Show-Menu }
    finally { [Console]::Write("$Esc[?25h$Esc[?1049l") }
    exit 0
}

$roots = @(if ($Path) { Resolve-InstallRoot $Path } else { Find-Installs })
$roots = @($roots | Where-Object { $_ })
if ($roots.Count -eq 0) {
    $res = [pscustomobject]@{ Ok = $false; Lines = @(); Errors = @('Clip Studio не найдена. Укажите папку: -Path "…\CLIP STUDIO 1.5"') }
    Save-Result $res
    Write-Result $res
    exit 1
}

$code = 0
[Console]::WriteLine('')
[Console]::WriteLine('  ' + (Format-Bold (Format-Gradient 'Clip Studio · русификатор' $P.hues[0..3])))
foreach ($root in $roots) {
    [Console]::WriteLine('')
    if ($Action -eq 'status') {
        $script:Frame.Clear() | Out-Null
        Add-InstallBlock $root (Get-AllStatus $root)
        [Console]::Write($script:Frame.ToString()); [void]$script:Frame.Clear()
        continue
    }
    [Console]::WriteLine('  ' + (Format-Role accent $root))
    $res = Start-Patch $root $Action
    Save-Result $res
    Write-Result $res
    if (-not $res.Ok) { $code = 1 }
    if ($Path -or $ResultFile) { break }
}
[Console]::WriteLine('')
if (-not $Yes -and -not $Redirected -and $Action -ne 'status') { [void](Read-Host '  Enter — закрыть') }
exit $code
