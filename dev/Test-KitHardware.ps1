# SPDX-License-Identifier: MIT
# SPDX-FileCopyrightText: 2026 The W11Kit contributors
<#
.SYNOPSIS
    Tests Test-KitWin11Processor (scripts\KitHardware.ps1): Microsoft's processor rule for
    Windows 11, one case per branch, with known processors' family, model and stepping.
    Pure: reads nothing from this PC. Loaded as a scriptblock like every kit script: pass
    -KitRoot. Exit code = the number of failed checks.
#>
param([string]$KitRoot)

$ErrorActionPreference = 'Stop'
if (-not $KitRoot) { throw 'Pass -KitRoot (the kit folder).' }
. ([scriptblock]::Create([IO.File]::ReadAllText((Join-Path $KitRoot 'scripts\KitHardware.ps1'))))

# Manufacturer, family, model, stepping, platform id, name, PC model, expected (pass = $true), what
$cases = @(
    @('AuthenticAMD', 25, 97, 2, $null, 'AMD Ryzen 7 7800X3D', '', $true, 'Ryzen 7000 (Zen 4)'),
    @('AuthenticAMD', 23, 8, 2, $null, 'AMD Ryzen 7 2700X', '', $true, 'Ryzen 2000 (Zen+): the first supported'),
    @('AuthenticAMD', 23, 1, 1, $null, 'AMD Ryzen 7 1700', '', $false, 'Ryzen 1000 (Zen): family 23 model 1'),
    @('AuthenticAMD', 23, 17, 0, $null, 'AMD Ryzen 5 2400G', '', $false, 'Raven Ridge: family 23 model 17'),
    @('AuthenticAMD', 21, 2, 0, $null, 'AMD FX-8350', '', $false, 'family below 23'),
    @('GenuineIntel', 6, 183, 1, $null, 'Intel Core i7-13700K', '', $true, '13th generation'),
    @('GenuineIntel', 6, 165, 5, $null, 'Intel Core i5-10400', '', $true, '10th generation (Comet Lake)'),
    @('GenuineIntel', 6, 158, 10, $null, 'Intel Core i7-8700', '', $true, '8th generation, stepping 10'),
    @('GenuineIntel', 6, 158, 9, 8, 'Intel Core', '', $true, 'model 158 stepping 9 with platform id 8'),
    @('GenuineIntel', 6, 158, 9, 2, 'Intel Core i7-7700', '', $false, 'model 158 stepping 9 with another platform id'),
    @('GenuineIntel', 6, 142, 9, 16, 'Intel Core', '', $true, 'model 142 stepping 9 with platform id 16'),
    @('GenuineIntel', 6, 142, 9, 64, 'Intel Core i7-7500U', '', $false, 'model 142 stepping 9 with another platform id'),
    @('GenuineIntel', 6, 158, 9, $null, 'Intel Core', '', $false, 'model 158 stepping 9, platform id unreadable'),
    @('GenuineIntel', 6, 94, 3, $null, 'Intel Core i7-6700K', '', $false, '6th generation: model 95 or lower'),
    @('GenuineIntel', 6, 85, 4, $null, 'Intel Xeon Gold', '', $true, 'model 85: the exception below 96'),
    @('GenuineIntel', 6, 158, 9, 2, 'Intel(R) Core(TM) i7-7820HQ CPU @ 2.90GHz', 'Precision 5520', $true, 'the i7-7820HQ exception, in a listed PC'),
    @('GenuineIntel', 6, 158, 9, 2, 'Intel(R) Core(TM) i7-7820HQ CPU @ 2.90GHz', 'Latitude 5580', $false, 'the i7-7820HQ in another PC'),
    @('CentaurHauls', 6, 15, 0, $null, 'VIA Nano', '', $false, 'another maker')
)
$failed = 0
foreach ($c in $cases) {
    $r = Test-KitWin11Processor -Manufacturer $c[0] -Family $c[1] -Model $c[2] -Stepping $c[3] -PlatformId $c[4] -Name $c[5] -PcModel $c[6]
    $ok = if ($c[7]) { $r -eq $true } else { $r -ne $true -and "$r".Length -gt 0 }
    if ($ok) { "ok    $($c[8])$(if ($r -ne $true) { ": $r" })" } else { "FAIL  $($c[8]): got '$r'"; $failed++ }
}
"$failed failed check(s)"
exit [Math]::Min($failed, 255)
