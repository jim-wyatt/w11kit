# SPDX-License-Identifier: MIT
# SPDX-FileCopyrightText: 2026 The W11Kit contributors
<#
.SYNOPSIS
    Tests Update-KitToSignedRelease (scripts\KitUpdate.ps1) against real signed git tags.

.DESCRIPTION
    Builds a throwaway project in a temporary folder: an origin repository whose
    config\release-signers lists a test key made here, and kit clones of it. Then it publishes
    releases on origin, good and bad, and checks what the updater does with each:
      - a final release above its pre-release (v0.1.0 above v0.1.0-beta): Updated, then Current,
        and Current too for a second release tag on the same commit;
      - an old signed release published again under a newer name: Refused;
      - an unsigned tag, and a tag signed by a key not in the list: Refused;
      - a signed release that does not contain the kit's current commit: Refused;
      - a good release after all of them: Updated.
    And the launchers survive an update that changes the file cmd.exe is running: a real one
    (launchers\Collect-Diagnostics.cmd, which needs no elevation) with a stand-in script that
    replaces it, or deletes it, still waits for a key before the window closes and runs no
    line of the new file. Replaced, it also keeps the script's exit code; deleted, cmd.exe makes
    it 1 (only an update deletes a launcher, and an update ends with 1 anyway). The kit folder's name has a space, an apostrophe, an ampersand and brackets.
    Needs git 2.34 or newer and ssh-keygen (Git for Windows brings it). Loaded as a
    scriptblock like every kit script: pass -KitRoot. Exit code = the number of failed checks.
#>
param([string]$KitRoot, [string]$GitExe)

$ErrorActionPreference = 'Stop'
if (-not $KitRoot) { throw 'Pass -KitRoot (the kit folder).' }
if (-not $GitExe) { $GitExe = (Get-Command git.exe -ErrorAction Stop).Source }
# Git for Windows: cmd\git.exe, with ssh-keygen in usr\bin
$keygen = Join-Path (Split-Path (Split-Path $GitExe)) 'usr\bin\ssh-keygen.exe'
if (-not (Test-Path -LiteralPath $keygen)) { $keygen = (Get-Command ssh-keygen.exe -ErrorAction Stop).Source }

. ([scriptblock]::Create([IO.File]::ReadAllText((Join-Path $KitRoot 'scripts\KitUpdate.ps1'))))

$root = Join-Path ([IO.Path]::GetTempPath()) ('w11kit-test-update-' + [guid]::NewGuid().ToString('N'))
# The user's own git configuration stays out (tag.gpgSign there would sign the 'unsigned' tag)
$savedEnv = @{ GIT_CONFIG_GLOBAL = $env:GIT_CONFIG_GLOBAL; GIT_CONFIG_NOSYSTEM = $env:GIT_CONFIG_NOSYSTEM }
$origin = Join-Path $root 'origin'
$state = @{ Failed = 0 }   # a hashtable: no $script: scope in a scriptblock

function Invoke-Git([string]$Dir) {
    $old = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    try {
        $out = @(& $GitExe -C $Dir -c user.name=test -c user.email=test@example.invalid -c gpg.format=ssh @args 2>&1 | ForEach-Object { "$_" })
        if ($LASTEXITCODE) { throw "git $($args -join ' ') (exit code $LASTEXITCODE): $($out -join ' ')" }
        $out
    } finally { $ErrorActionPreference = $old }
}
function New-Commit([string]$Name) {
    Set-Content -LiteralPath (Join-Path $origin 'file.txt') -Value $Name
    Invoke-Git $origin add -A | Out-Null
    Invoke-Git $origin commit --quiet -m $Name | Out-Null
}
function New-Tag([string]$Name, [string]$Key) {
    if ($Key) { Invoke-Git $origin -c "user.signingkey=$Key" tag -s -m $Name $Name | Out-Null }
    else { Invoke-Git $origin tag -a -m $Name $Name | Out-Null }
}
function New-Kit([string]$Name, [string]$Tag) {
    $dir = Join-Path $root $Name
    Invoke-Git $root clone --quiet $origin $dir | Out-Null
    Invoke-Git $dir -c advice.detachedHead=false checkout --quiet $Tag | Out-Null
    $dir
}
function Test-Update([string]$Kit, [string]$Want, [string]$WantTag, [string]$What) {
    $r = Update-KitToSignedRelease -KitRoot $Kit -GitExe $GitExe
    if ($r.Result -eq $Want -and $r.Tag -eq $WantTag) { "PASS  $What`: $($r.Result) $($r.Tag)" }
    else { "FAIL  $What`: want $Want $WantTag, got $($r.Result) $($r.Tag): $($r.Message)"; $state.Failed++ }
}

try {
    New-Item -ItemType Directory -Path (Join-Path $origin 'config') -Force | Out-Null
    $env:GIT_CONFIG_GLOBAL = Join-Path $root 'empty.gitconfig'; Set-Content -LiteralPath $env:GIT_CONFIG_GLOBAL -Value ''
    $env:GIT_CONFIG_NOSYSTEM = '1'
    foreach ($k in 'trusted', 'other') {
        $old = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
        # '""': Windows PowerShell 5.1 drops an empty '' argument to a native program
        $out = & $keygen -q -t ed25519 -N '""' -C $k -f (Join-Path $root $k) 2>&1
        $ErrorActionPreference = $old
        if ($LASTEXITCODE) { throw "ssh-keygen failed (exit code $LASTEXITCODE): $out" }
    }
    $trusted = Join-Path $root 'trusted'; $other = Join-Path $root 'other'
    $pub = (Get-Content -LiteralPath "$trusted.pub" -Raw).Trim()
    Set-Content -LiteralPath (Join-Path $origin 'config\release-signers') -Value "test namespaces=`"git`" $pub"
    Invoke-Git $root init --quiet $origin | Out-Null

    New-Commit 'A'; New-Tag 'v0.1.0-beta' $trusted
    New-Commit 'B'; New-Tag 'v0.1.0' $trusted
    $kit = New-Kit 'kit1' 'v0.1.0-beta'
    Test-Update $kit 'Updated' 'v0.1.0' 'final above its pre-release'
    Test-Update $kit 'Current' 'v0.1.0' 'second run'
    # A second release tag on the same commit is the same release
    New-Tag 'v0.2.0' $trusted
    Test-Update $kit 'Current' 'v0.2.0' 'two tags on one commit'
    Invoke-Git $origin tag --delete 'v0.2.0' | Out-Null
    Invoke-Git $kit tag --delete 'v0.2.0' | Out-Null

    # The signed tag object of v0.1.0-beta, under the name v9.9.9
    $obj = Invoke-Git $origin rev-parse 'refs/tags/v0.1.0-beta'
    Invoke-Git $origin update-ref 'refs/tags/v9.9.9' "$obj" | Out-Null
    Test-Update (New-Kit 'kit2' 'v0.1.0') 'Refused' 'v9.9.9' 'old release under a newer name'
    Invoke-Git $origin tag --delete 'v9.9.9' | Out-Null

    New-Commit 'C'
    New-Tag 'v0.3.0' ''
    Test-Update (New-Kit 'kit3' 'v0.1.0') 'Refused' 'v0.3.0' 'unsigned tag'
    Invoke-Git $origin tag --delete 'v0.3.0' | Out-Null
    New-Tag 'v0.4.0' $other
    Test-Update (New-Kit 'kit4' 'v0.1.0') 'Refused' 'v0.4.0' 'tag signed by a key not in the list'
    Invoke-Git $origin tag --delete 'v0.4.0' | Out-Null

    # A signed release on another history (same files, no common commit)
    $main = (Invoke-Git $origin rev-parse --abbrev-ref HEAD) | Select-Object -First 1
    Invoke-Git $origin checkout --quiet --orphan other | Out-Null
    New-Commit 'D'; New-Tag 'v0.5.0' $trusted
    Invoke-Git $origin checkout --quiet $main | Out-Null
    Test-Update (New-Kit 'kit5' 'v0.1.0') 'Refused' 'v0.5.0' 'release without the current commit'
    Invoke-Git $origin tag --delete 'v0.5.0' | Out-Null

    New-Tag 'v0.6.0' $trusted
    Test-Update (New-Kit 'kit6' 'v0.1.0') 'Updated' 'v0.6.0' 'good release after the bad ones'

    # A launcher replaced or deleted while it runs (what the update's checkout does to it)
    foreach ($case in 'replaced', 'deleted') {
        $kit = Join-Path $root "it's a kit & (copy) $case"
        New-Item -ItemType Directory -Path "$kit\launchers", "$kit\scripts" -Force | Out-Null
        $cmd = "$kit\launchers\Collect-Diagnostics.cmd"
        Copy-Item -LiteralPath (Join-Path $KitRoot 'launchers\Collect-Diagnostics.cmd') -Destination $cmd
        $do = if ($case -eq 'replaced') { "[IO.File]::WriteAllText(`$f, ('echo STRAY-LINE' + [Environment]::NewLine) * 400)" } else { 'Remove-Item -LiteralPath $f' }
        Set-Content -LiteralPath "$kit\scripts\Get-KitDiagnostics.ps1" -Value "param([string]`$KitRoot) `$f = Join-Path `$KitRoot 'launchers\Collect-Diagnostics.cmd'; $do; 'child ran'; exit 7"
        $old = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
        $out = @($null | & $cmd 2>&1 | ForEach-Object { "$_" }) -join ' | '
        $rc = $LASTEXITCODE
        $ErrorActionPreference = $old
        $want = if ($case -eq 'replaced') { 7 } else { 1 }
        # The line after the script's: pause's prompt, which ends with dots in every language
        if ($rc -eq $want -and $out -match 'child ran \| [^|]*\. ?\. ?\.' -and $out -notmatch 'STRAY-LINE') { "PASS  launcher $case while it runs: it waits for a key, exit code $rc" }
        else { "FAIL  launcher $case while it runs: exit code $rc, output: $out"; $state.Failed++ }
    }
} catch {
    "FAIL  test setup: $($_.Exception.Message)"; $state.Failed++
} finally {
    $env:GIT_CONFIG_GLOBAL = $savedEnv.GIT_CONFIG_GLOBAL; $env:GIT_CONFIG_NOSYSTEM = $savedEnv.GIT_CONFIG_NOSYSTEM
    Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
}
"$($state.Failed) failed check(s)"
exit [Math]::Min($state.Failed, 255)
