# SPDX-License-Identifier: MIT
# SPDX-FileCopyrightText: 2026 The W11Kit contributors
<#
.SYNOPSIS
    Checks every hardware profile (profiles\*\profile.json) with Test-KitProfile, the same
    function the build and the harvest run (scripts\KitProfile.ps1), so the profile rules
    exist once. Then it tests Test-KitProfile itself: one broken profile per rule must be
    refused, and a good one accepted. Loaded as a scriptblock like every kit script: pass
    -KitRoot. Exit code = the number of errors.

    Errors:   anything Test-KitProfile refuses; JSON that doesn't parse (ConvertFrom-Json
              also refuses two keys that differ only in case); no 'generic' profile (the
              build's fallback); a rule case that doesn't behave.
    Warnings: what the build accepts but docs\reference\PROFILES.md doesn't use: unknown
              fields, a value or id not in lower case, a field written in another case,
              'class' or 'vendor' on a check type that ignores it, two profiles with the
              same isoTag, a profile folder without profile.json.

    -Path checks only the files given (no generic check, no rule cases).
#>
param([string]$KitRoot, [string[]]$Path)

$ErrorActionPreference = 'Stop'
if (-not $KitRoot) { throw 'Pass -KitRoot (the kit folder).' }
. ([scriptblock]::Create([IO.File]::ReadAllText((Join-Path $KitRoot 'scripts\KitProfile.ps1'))))

$top = 'schemaVersion', 'id', 'displayName', 'description', 'match', 'computerName', 'isoTag',
       'productKey', 'drivers', 'power', 'security', 'checks', 'firmwareHints'
$errors = 0; $warnings = 0
function Out-Err([string]$Msg) { $Msg; Set-Variable errors ($errors + 1) -Scope 1 }
function Out-Warn([string]$Msg) { "warning: $Msg"; Set-Variable warnings ($warnings + 1) -Scope 1 }
function Get-Rel([string]$File) {
    $root = (Resolve-Path -LiteralPath $KitRoot).ProviderPath.TrimEnd('\') + '\'
    if ($File.StartsWith($root, [StringComparison]::OrdinalIgnoreCase)) { $File.Substring($root.Length) -replace '\\', '/' } else { $File }
}
# Names as written in the file (PowerShell looks them up in any case)
function Get-Names($O) { if ($O -is [System.Management.Automation.PSCustomObject]) { @($O.PSObject.Properties.Name) } else { @() } }

$files = if ($Path) { @($Path | ForEach-Object { (Resolve-Path -LiteralPath $_).ProviderPath }) }
         else { @(Get-ChildItem (Join-Path $KitRoot 'profiles') -Directory | Sort-Object Name | ForEach-Object { Join-Path $_.FullName 'profile.json' } | Where-Object { Test-Path -LiteralPath $_ }) }
$tags = @{}
foreach ($f in $files) {
    $name = Get-Rel $f
    try { $p = [IO.File]::ReadAllText($f) | ConvertFrom-Json } catch { Out-Err "${name}: not valid JSON: $($_.Exception.Message)"; continue }
    $folder = Split-Path (Split-Path $f -Parent) -Leaf
    $bad = @(Test-KitProfile $p $folder)
    foreach ($m in $bad) { Out-Err "${name}: $m" }
    if ($bad.Count) { continue }

    # Warnings: accepted by the build, not as documented
    foreach ($k in Get-Names $p) {
        $doc = $top | Where-Object { $_ -eq $k } | Select-Object -First 1
        if (-not $doc) { Out-Warn "${name}: unknown field '$k' (see docs/reference/PROFILES.md)" }
        elseif ($doc -cne $k) { Out-Warn "${name}: field '$k': documented as '$doc'" }
    }
    if ($p.id -cne $folder) { Out-Warn "${name}: id '$($p.id)': use lower case, exactly the folder name '$folder'" }
    foreach ($v in @(@('productKey', $p.productKey), @('power.mode', $p.power.mode), @('security.kernelDmaProtection', $p.security.kernelDmaProtection))) {
        if ($v[1] -cne "$($v[1])".ToLowerInvariant()) { Out-Warn "${name}: $($v[0]) '$($v[1])': write it in lower case" }
    }
    if ((Get-Names $p) -contains 'description' -and $null -ne $p.description -and $p.description -isnot [string]) { Out-Warn "${name}: description should be a string" }
    if ($null -ne $p.firmwareHints -and ($p.firmwareHints -isnot [System.Management.Automation.PSCustomObject] -or @($p.firmwareHints.PSObject.Properties | Where-Object { $_.Value -isnot [string] }).Count)) {
        Out-Warn "${name}: firmwareHints should be an object of strings"
    }
    $i = 0
    foreach ($c in @($p.checks | Where-Object { $null -ne $_ })) {
        $i++
        $n = "checks[$i]"
        $names = Get-Names $c
        $extra = @($names | Where-Object { $_ -notin 'area', 'name', 'type', 'match', 'vendor', 'class' })
        if ($extra.Count) { Out-Warn "${name}: ${n}: unknown field(s) $($extra -join ', ')" }
        if ($names -contains 'class' -and -not ($c.class -is [string] -and $c.class.Trim())) { Out-Warn "${name}: $n.class should be a non-empty string" }
        if ($names -contains 'class' -and $c.type -ne 'pnp') { Out-Warn "${name}: $n.class is used only by type 'pnp'" }
        if ($names -contains 'vendor' -and $c.type -ne 'video') { Out-Warn "${name}: $n.vendor is used only by type 'video'" }
    }
    $tag = "$($p.isoTag)".ToLowerInvariant()
    if (-not $tags.ContainsKey($tag)) { $tags[$tag] = New-Object System.Collections.Generic.List[string] }
    $tags[$tag].Add($name)
}
foreach ($t in $tags.Keys | Sort-Object) {
    if ($tags[$t].Count -gt 1) { Out-Warn "isoTag '$t' used by $($tags[$t] -join ', ') (their ISOs get the same name)" }
}

if (-not $Path) {
    if (-not (Test-Path -LiteralPath (Join-Path $KitRoot 'profiles\generic\profile.json'))) { Out-Err 'profiles/generic/profile.json is missing (the build falls back to it)' }
    foreach ($d in @(Get-ChildItem (Join-Path $KitRoot 'profiles') -Directory | Sort-Object Name)) {
        if (-not (Test-Path -LiteralPath (Join-Path $d.FullName 'profile.json'))) { Out-Warn "profiles/$($d.Name)/ has no profile.json (the build ignores it)" }
    }

    # Test-KitProfile itself: a good profile passes, and each change below is refused
    # with a message that names the field.
    $good = @'
{ "schemaVersion": 1, "id": "rule-test", "displayName": "Rule test", "match": { "manufacturer": "^Maker$", "model": "^Model 1$" },
  "computerName": "PC-1", "isoTag": "RuleTest", "productKey": "generic",
  "drivers": { "providers": ".", "skipInf": null }, "power": { "mode": "hibernate", "wakeOnLan": { "adapter": "Ethernet", "label": "LAN", "advanced": {} } },
  "security": { "kernelDmaProtection": "required" },
  "checks": [ { "area": "Graphics", "name": "GPU", "type": "video", "match": "GPU", "vendor": "^Maker" } ] }
'@
    $cases = @(
        @('the good profile', $null, $null),
        @('schemaVersion missing', { param($p) $p.PSObject.Properties.Remove('schemaVersion') }, 'schemaVersion'),
        @('schemaVersion 2', { param($p) $p.schemaVersion = 2 }, 'newer than this kit reads'),
        @('schemaVersion 1.5', { param($p) $p.schemaVersion = 1.5 }, 'whole number'),
        @('a required field missing', { param($p) $p.PSObject.Properties.Remove('security') }, "missing field 'security'"),
        @('id with a space', { param($p) $p.id = 'rule test' }, "id 'rule test'"),
        @('id not the folder', { param($p) $p.id = 'other' }, 'differs from its folder name'),
        @('displayName blank', { param($p) $p.displayName = ' ' }, 'displayName'),
        @('match.model not a regex', { param($p) $p.match.model = '([' }, 'match.model'),
        @('computerName all digits', { param($p) $p.computerName = '1234' }, 'computerName'),
        @('computerName 16 characters', { param($p) $p.computerName = 'A123456789012345' }, 'computerName'),
        @('isoTag with a hyphen', { param($p) $p.isoTag = 'Rule-Test' }, 'isoTag'),
        @('isoTag 24 characters', { param($p) $p.isoTag = 'A' * 24 }, 'isoTag'),
        @('productKey unknown', { param($p) $p.productKey = 'oem' }, 'productKey'),
        @('drivers.providers empty', { param($p) $p.drivers.providers = '' }, 'drivers.providers'),
        @('drivers.skipInf not a regex', { param($p) $p.drivers.skipInf = '(' }, 'drivers.skipInf'),
        @('power.mode unknown', { param($p) $p.power.mode = 'sleep' }, 'power.mode'),
        @('wakeOnLan.label missing', { param($p) $p.power.wakeOnLan.label = $null }, 'wakeOnLan.label'),
        @('wakeOnLan.advanced a string', { param($p) $p.power.wakeOnLan.advanced = 'x' }, 'wakeOnLan.advanced'),
        @('kernelDmaProtection unknown', { param($p) $p.security.kernelDmaProtection = 'off' }, 'kernelDmaProtection'),
        @('checks not an array', { param($p) $p.checks = $p.checks[0] }, 'checks must be an array'),
        @('a check type unknown', { param($p) $p.checks[0].type = 'disk' }, 'checks[1].type'),
        @('a check match not a regex', { param($p) $p.checks[0].match = '[' }, 'checks[1].match'),
        @('a check vendor not a regex', { param($p) $p.checks[0].vendor = '(' }, 'checks[1].vendor')
    )
    $caseFailed = 0
    foreach ($c in $cases) {
        $p = $good | ConvertFrom-Json
        if ($c[1]) { & $c[1] $p }
        $got = @(Test-KitProfile $p 'rule-test')
        $ok = if ($c[2]) { $got.Count -and ($got -join ' | ').Contains($c[2]) } else { -not $got.Count }
        if (-not $ok) { Out-Err "rule case '$($c[0])': expected $(if ($c[2]) { "a message with '$($c[2])'" } else { 'no message' }), got '$($got -join ' | ')'"; $caseFailed++ }
    }
    "rule cases: $($cases.Count - $caseFailed) of $($cases.Count) behave"
}

$summary = "$($files.Count) profile(s): $errors error(s), $warnings warning(s)"
if ($errors) { "PROFILES FAIL: $summary" } else { "PROFILES OK: $summary" }
exit [Math]::Min($errors, 255)
