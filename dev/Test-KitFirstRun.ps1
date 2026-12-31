# SPDX-License-Identifier: MIT
# SPDX-FileCopyrightText: 2026 The W11Kit contributors
<#
.SYNOPSIS
    Tests scripts\KitFirstRun.ps1 in a throwaway kit folder: the ISO search, accepting an ISO
    after comparing it with Microsoft's SHA-256, the settings questions (scripted answers in
    place of Read-Host) and the GO / CHECK / NO table. Needs no administrator rights. Loaded as
    a scriptblock like every kit script: pass -KitRoot. Exit code = the number of failed checks.
#>
param([string]$KitRoot)

$ErrorActionPreference = 'Stop'
if (-not $KitRoot) { throw 'Pass -KitRoot (the kit folder).' }
foreach ($f in 'KitSettings.ps1', 'KitFirstRun.ps1') { . ([scriptblock]::Create([IO.File]::ReadAllText((Join-Path $KitRoot "scripts\$f")))) }

$state = @{ Failed = 0; Asked = 0; Answers = $null }   # a hashtable: no $script: scope in a scriptblock
function Test-That([string]$What, [bool]$Ok) { if ($Ok) { "PASS  $What" } else { "FAIL  $What"; $state.Failed++ } }
function Set-Answers([string[]]$Answers) { $state.Asked = 0; $state.Answers = $Answers }
$ask = { param($q) if ($state.Asked -ge $state.Answers.Count) { throw "one question too many: $q" }; $state.Answers[$state.Asked]; $state.Asked++ }

$root = Join-Path ([IO.Path]::GetTempPath()) ("w11kit-test-first run & it's-" + [guid]::NewGuid().ToString('N'))
$kit = Join-Path $root 'kit'; $work = Join-Path $root 'work'; $users = Join-Path $root 'Users'
$ownIso = Join-Path $kit 'config\source-iso.local.json'; $ownSet = Join-Path $kit 'config\settings.local.json'
try {
    New-Item -ItemType Directory -Force "$kit\config", "$work\source", "$users\Ann\Downloads", "$users\Bob\Downloads" | Out-Null
    foreach ($f in 'settings.defaults.json', 'source-iso.json', 'updates.json') { Copy-Item -LiteralPath (Join-Path $KitRoot "config\$f") -Destination "$kit\config" }

    # --- The search ---
    Test-That 'search: nothing there' ($null -eq (Find-KitSourceIso $work $users))
    $iso = "$users\Bob\Downloads\Win11_new.iso"
    Set-Content -LiteralPath "$users\Ann\Downloads\Windows11_old.iso" -Value 'old'; (Get-Item -LiteralPath "$users\Ann\Downloads\Windows11_old.iso").LastWriteTime = (Get-Date).AddDays(-2)
    Set-Content -LiteralPath $iso -Value 'new'
    Set-Content -LiteralPath "$users\Bob\Downloads\Win10_22H2.iso" -Value 'not Windows 11'; (Get-Item -LiteralPath "$users\Bob\Downloads\Win10_22H2.iso").LastWriteTime = (Get-Date).AddDays(1)
    Test-That 'search: the newest Windows 11 ISO of any user' ((Find-KitSourceIso $work $users).FullName -eq $iso)
    Copy-Item -LiteralPath $iso -Destination "$work\source\Win11_same.iso"
    Test-That 'search: of two equally new ones, the work folder''s' ((Find-KitSourceIso $work $users).Name -eq 'Win11_same.iso')

    # --- Accepting an ISO ---
    $sha = (Get-FileHash -LiteralPath $iso -Algorithm SHA256).Hash
    Set-Answers @(''); Request-KitIsoAcceptance -KitRoot $kit -IsoPath $iso -Ask $ask
    Test-That 'ISO: Enter accepts nothing' ($state.Asked -eq 1 -and -not (Test-Path -LiteralPath $ownIso))
    Set-Answers @('y'); Request-KitIsoAcceptance -KitRoot $kit -IsoPath $iso -Ask $ask
    Test-That 'ISO: "y" is not a comparison' (-not (Test-Path -LiteralPath $ownIso))
    Set-Answers @('0' * 64); $said = (Request-KitIsoAcceptance -KitRoot $kit -IsoPath $iso -Ask $ask) 6>&1 | Out-String
    Test-That 'ISO: another SHA-256 is refused' (-not (Test-Path -LiteralPath $ownIso) -and $said -match 'NOT THE SAME')
    # What is on the screen before the question must not hold the answer
    $seen = @{ Text = '' }
    $said = (Request-KitIsoAcceptance -KitRoot $kit -IsoPath $iso -Ask { param($q) $seen.Text = $q; '' }) 6>&1 | Out-String
    Test-That 'ISO: its own SHA-256 is not shown to someone who has not compared' (($said + $seen.Text) -notmatch $sha)
    Set-Content -LiteralPath $ownIso -Value ('{ "accepted": [ { "file": "Mine.iso", "sha256": "' + ('A' * 64) + '", "note": "kept" } ] }')
    Set-Answers @("  $($sha.ToLowerInvariant().Insert(32, ' ')) "); Request-KitIsoAcceptance -KitRoot $kit -IsoPath $iso -Ask $ask
    $own = @(([IO.File]::ReadAllText($ownIso) | ConvertFrom-Json).accepted)
    Test-That 'ISO: the same SHA-256 (lower case, blanks) is accepted; the entry already there stays' ($own.Count -eq 2 -and $own[0].note -eq 'kept' -and $own[1].sha256 -ceq $sha -and $own[1].file -eq 'Win11_new.iso')
    Set-Answers @(); Request-KitIsoAcceptance -KitRoot $kit -IsoPath $iso -Ask $ask
    Test-That 'ISO: accepted once, not asked again' ($state.Asked -eq 0)
    Copy-Item -LiteralPath $iso -Destination "$users\Bob\Downloads\Win11_renamed.iso"
    Set-Answers @(); Request-KitIsoAcceptance -KitRoot $kit -IsoPath "$users\Bob\Downloads\Win11_renamed.iso" -Ask $ask
    Test-That 'ISO: an accepted one under another name is not asked about' ($state.Asked -eq 0)
    Set-Content -LiteralPath $ownIso -Value '{ broken'
    Test-That 'ISO: a list that is not readable is left alone' ("$(Add-KitAcceptedIso -KitRoot $kit -File 'x.iso' -Sha256 $sha)" -match 'not readable' -and (Get-Content -LiteralPath $ownIso) -eq '{ broken')

    # --- The settings ---
    Set-Answers @(''); Request-KitSettings -KitRoot $kit -ProfileComputerName '' -Ask $ask
    Test-That 'settings: Enter changes nothing' ($state.Asked -eq 1 -and -not (Test-Path -LiteralPath $ownSet))
    Set-Answers @('y', '', '', '', ''); Request-KitSettings -KitRoot $kit -ProfileComputerName 'MY-PC' -Ask $ask
    Test-That 'settings: every default kept, no file' ($state.Asked -eq 5 -and -not (Test-Path -LiteralPath $ownSet))
    # Refused (a name Windows uses, a PC name that is too long), then right
    Set-Answers @('y', 'Administrator', '', 'a-name-that-is-too-long', '', '', 'HomeAdmin', 'Alex', '', 'y'); Request-KitSettings -KitRoot $kit -ProfileComputerName '' -Ask $ask
    $s = Get-KitSettings -KitRoot $kit
    $set = [IO.File]::ReadAllText($ownSet) | ConvertFrom-Json
    Test-That 'settings: a refused answer is asked again; the saved file holds only what changed' ($state.Asked -eq 10 -and $set.accounts.admin -eq 'HomeAdmin' -and $set.accounts.user -eq 'Alex' -and $set.options.gamingTweaks -eq $true -and -not $set.PSObject.Properties['computerName'])
    Test-That 'settings: the build reads the file without a problem' (@($s.Problems).Count -eq 0 -and $s.Settings.accounts.user -eq 'Alex' -and $s.Settings.options.gamingTweaks -eq $true)
    $before = [IO.File]::ReadAllText($ownSet)
    Set-Answers @(); Request-KitSettings -KitRoot $kit -ProfileComputerName '' -Ask $ask
    Test-That 'settings: a file of your own is never touched' ($state.Asked -eq 0 -and "$(Save-KitLocalSettings -KitRoot $kit -Values @{ computerName = 'X' })" -match 'already there' -and [IO.File]::ReadAllText($ownSet) -ceq $before)

    # --- GO / CHECK / NO ---
    function New-Row($State, $Item, $Verdict = '') { [pscustomobject]@{ State = $State; Item = $Item; Verdict = $Verdict } }
    $good = @((New-Row OK 'Windows edition'), (New-Row OK 'Free space on C:'), (New-Row WARN 'Git for Windows'), (New-Row DONE 'Git for Windows'), (New-Row OK 'Virtualization in firmware'), (New-Row DONE 'Hyper-V'), (New-Row OK 'Windows 11 needs: TPM 2.0'), (New-Row OK 'Windows 11 ISO'))
    Test-That 'table: all GO, a tool installed just now included' (-not @(Get-KitGoNoGo $good | Where-Object Verdict -ne 'GO').Count)
    $t = @(Get-KitGoNoGo ($good + @((New-Row BLOCK 'Free space on D:'), (New-Row WARN 'Windows 11 needs: TPM 2.0' 'NO'), (New-Row INFO 'Windows 11 ISO'))))
    Test-That 'table: a block and an unmet requirement are NO, with the reason; unknown is CHECK' ($t[0].Verdict -eq 'NO' -and $t[0].Why -eq 'Free space on D:' -and $t[1].Verdict -eq 'GO' -and $t[2].Verdict -eq 'NO' -and $t[2].Why -eq 'TPM 2.0' -and $t[3].Verdict -eq 'CHECK')
    Test-That 'table: no rows is never GO' (-not @(Get-KitGoNoGo @() | Where-Object Verdict -eq 'GO').Count)
} finally { Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue }
"$($state.Failed) failed check(s)"
exit [Math]::Min($state.Failed, 255)
