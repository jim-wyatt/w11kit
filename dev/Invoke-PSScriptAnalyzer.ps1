# SPDX-License-Identifier: MIT
# SPDX-FileCopyrightText: 2026 The W11Kit contributors
<#
.SYNOPSIS
    Runs PSScriptAnalyzer over the kit's *.ps1 files at a pinned version (the lint workflows).

.DESCRIPTION
    One script for every lint workflow, so they cannot drift.
    Downloads PSScriptAnalyzer -Version from the PowerShell Gallery into -WorkDir, checks the
    package's SHA-256 against -Sha256 and Microsoft's signature on the module's files, then
    analyzes every *.ps1 under -KitRoot. An error fails; so does a warning, except those
    reviewed in dev\pssa-known-warnings.txt, up to the count listed there. Style rules the kit
    breaks on purpose are left out.
    Run it as a scriptblock (docs/dev/GOTCHAS.md). Exit code 0: clean; 1: a failure.
#>
param(
    [Parameter(Mandatory)][string]$KitRoot,
    [Parameter(Mandatory)][string]$Version,
    [Parameter(Mandatory)][string]$Sha256,
    [Parameter(Mandatory)][string]$WorkDir
)
$ProgressPreference = 'SilentlyContinue'
New-Item -ItemType Directory -Force -Path $WorkDir | Out-Null
$pkg = Join-Path $WorkDir 'pssa.zip'
Invoke-WebRequest -UseBasicParsing -Uri "https://www.powershellgallery.com/api/v2/package/PSScriptAnalyzer/$Version" -OutFile $pkg
$hash = (Get-FileHash -Algorithm SHA256 $pkg).Hash
if ($hash -ne $Sha256) { "PSScriptAnalyzer $Version has SHA-256 $hash, not the pinned one"; exit 1 }
$dir = Join-Path $WorkDir 'pssa'
Expand-Archive -Path $pkg -DestinationPath $dir -Force
foreach ($f in 'PSScriptAnalyzer.psd1', 'PSScriptAnalyzer.psm1', 'Microsoft.Windows.PowerShell.ScriptAnalyzer.dll', 'Microsoft.Windows.PowerShell.ScriptAnalyzer.BuiltinRules.dll') {
    $sig = Get-AuthenticodeSignature (Join-Path $dir $f)
    if ($sig.Status -ne 'Valid' -or $sig.SignerCertificate.Subject -notlike 'CN=Microsoft Corporation,*') { "${f}: signature $($sig.Status) by $($sig.SignerCertificate.Subject)"; exit 1 }
}
# The execution policy is left as the machine has it. Where it refuses the module's files, the
# import fails and the check below stops the run.
Import-Module (Join-Path $dir 'PSScriptAnalyzer.psd1') -ErrorAction Stop
# A failed import is not always terminating: without the module nothing would be found, and the run would pass
if (-not (Get-Command Invoke-ScriptAnalyzer -ErrorAction SilentlyContinue)) { 'PSScriptAnalyzer did not load'; exit 1 }
Set-Location -LiteralPath $KitRoot
$root = (Get-Location).ProviderPath
# Write-Host: the kit's console output, on purpose. ShouldProcess, singular nouns,
# BOM, approved verbs: naming and style, not defects.
$exclude = 'PSAvoidUsingWriteHost', 'PSUseShouldProcessForStateChangingFunctions', 'PSUseSingularNouns',
           'PSUseBOMForUnicodeEncodedFile', 'PSUseApprovedVerbs'
$files = @(Get-ChildItem -Recurse -File -Filter *.ps1 | Where-Object { $_.Extension -eq '.ps1' -and $_.FullName -notmatch '\\\.git\\' })
$found = @(foreach ($f in $files) { Invoke-ScriptAnalyzer -Path $f.FullName -Severity Error, Warning -ExcludeRule $exclude })
$found | Group-Object Severity, RuleName | Sort-Object Count -Descending | Format-Table Count, Name -AutoSize | Out-String -Width 200
# The reviewed warnings: '<count> <rule> <file>' per line
$known = @{}
foreach ($line in [IO.File]::ReadAllLines((Join-Path $root 'dev\pssa-known-warnings.txt'))) {
    if ($line -match '^\s*(#|$)') { continue }
    if ($line -notmatch '^\s*(\d+)\s+(\S+)\s+(\S+)\s*$') { "dev/pssa-known-warnings.txt: can't read '$line'"; exit 1 }
    $known["$($Matches[3])|$($Matches[2])"] = [int]$Matches[1]
}
$seen = @{}
foreach ($r in $found) {
    $rel = $r.ScriptPath.Substring($root.Length + 1)
    $where = "file=$($rel -replace '\\', '/'),line=$($r.Line)"
    if ("$($r.Severity)" -eq 'Error') { "::error ${where}::$($r.RuleName): $($r.Message)"; continue }
    $key = "$rel|$($r.RuleName)"
    $seen[$key] = 1 + [int]$seen[$key]
    "${rel}:$($r.Line): $($r.RuleName): $($r.Message)"
}
$errors = @($found | Where-Object { "$($_.Severity)" -eq 'Error' }).Count
$over = @(foreach ($k in $seen.Keys) { if ($seen[$k] -gt [int]$known[$k]) { $k } })
foreach ($k in $over) { "::error::$($k -replace '\|', ': ') has $($seen[$k]) warning(s), $([int]$known[$k]) reviewed in dev/pssa-known-warnings.txt: fix the new one" }
$fewer = @(foreach ($k in $known.Keys) { if ([int]$seen[$k] -lt $known[$k]) { $k } })
foreach ($k in $fewer) { "${k}: $([int]$seen[$k]) warning(s), fewer than the $($known[$k]) listed: lower the count in dev/pssa-known-warnings.txt" }
"$($files.Count) PowerShell files: $errors error(s), $($found.Count - $errors) warning(s), $($over.Count) file and rule pair(s) over the reviewed count"
if ($errors -or $over.Count) { exit 1 }
exit 0
