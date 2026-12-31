# SPDX-License-Identifier: MIT
# SPDX-FileCopyrightText: 2026 The W11Kit contributors
<#
.SYNOPSIS
    Windows 11's hardware requirements, checked on the PC this runs on. Shared by
    Prepare-BuildPc.ps1, New-HardwareProfile.ps1 and Invoke-KitLauncher.ps1. Defines
    functions only.

    Loaded the scriptblock way (a policy may block .ps1 files):
        . ([scriptblock]::Create([IO.File]::ReadAllText((Join-Path $KitRoot 'scripts\KitHardware.ps1'))))

    The rules are Microsoft's, as its hardware readiness script applies them
    (HardwareReadiness.ps1, https://aka.ms/HWReadinessScript): a 64-bit processor of at
    least 2 logical processors above 1 GHz that is a supported Intel, AMD or Qualcomm model,
    a TPM whose specification version is 2 or higher, firmware that can do Secure Boot
    (UEFI), at least 4 GB of memory and a system drive of at least 64 GB. The kit bypasses
    none of them (docs\dev\DECISIONS.md, "Supported Windows 11 hardware only").
    Differences from Microsoft's script: Secure Boot that is possible but off is reported
    (it must be on for the install), and a check that can't be read is UNKNOWN, never a pass.

    Test-KitWin11Processor -Manufacturer -Family -Model -Stepping [-PlatformId] [-Name] [-PcModel]
        The processor-model rule alone, from its values (pure: no system access; the unit
        test dev\Test-KitHardware.ps1 calls it). Returns $true, or the reason it fails.

    Get-KitWin11Readiness
        Reads this PC and returns one row per requirement: Item, Result (PASS / FAIL /
        UNKNOWN / WARN), Detail, Why (what the requirement protects), Fix (what the PC's
        owner can do). TPM needs an elevated PowerShell; without it the TPM row is UNKNOWN.
#>

function Test-KitWin11Processor {
    param(
        [string]$Manufacturer,
        [int]$Family,
        [int]$Model,
        [int]$Stepping,
        [Nullable[int]]$PlatformId,   # 'Platform Specific Field 1', read only for two Intel models
        [string]$Name,
        [string]$PcModel
    )
    # Microsoft's one exception by name: an i7-7820HQ passes in two PC models.
    if ($Name -match 'i7-7820hq cpu @ 2\.90ghz' -and @('surface studio 2', 'precision 5520') -contains "$PcModel".Trim().ToLowerInvariant()) { return $true }
    switch -Regex ($Manufacturer) {
        '^GenuineIntel$' {
            # Before 8th-generation Core: family 6, model 95 or lower, except model 85.
            if ($Family -ge 6 -and $Model -le 95 -and -not ($Family -eq 6 -and $Model -eq 85)) {
                return "Intel family $Family model $Model is older than the supported generations"
            }
            # Models 142 and 158 at stepping 9 are both older and newer parts: the platform id tells.
            if ($Family -eq 6 -and ($Model -eq 142 -or $Model -eq 158) -and $Stepping -eq 9) {
                $want = if ($Model -eq 142) { 16 } else { 8 }
                if ($null -eq $PlatformId) { return "Intel family 6 model $Model stepping 9: its platform id could not be read" }
                if ($PlatformId -ne $want) { return "Intel family 6 model $Model stepping 9 with platform id $PlatformId is older than the supported generations" }
            }
            return $true
        }
        '^AuthenticAMD$' {
            # Before Ryzen 2000: a family below 23, or family 23 models 1 and 17.
            if ($Family -lt 23 -or ($Family -eq 23 -and ($Model -eq 1 -or $Model -eq 17))) {
                return "AMD family $Family model $Model is older than the supported generations"
            }
            return $true
        }
        default { return "processors made by '$Manufacturer' are not on Microsoft's lists" }
    }
}

function Get-KitWin11Readiness {
    $rows = New-Object System.Collections.Generic.List[object]
    $add = {
        param($Item, $Result, $Detail, $Why, $Fix)
        $rows.Add([pscustomobject]@{ Item = $Item; Result = $Result; Detail = $Detail; Why = $Why; Fix = $Fix })
    }

    # --- Processor ----------------------------------------------------------------------
    $cpuWhy = 'Microsoft supports Windows 11 only on the processors on its lists; on others it does not promise updates.'
    $cpuFix = 'No setting changes the processor. This PC stays on the Windows it has, or gets a supported processor or a new PC. Microsoft''s lists: https://learn.microsoft.com/windows-hardware/design/minimum/windows-processor-requirements'
    try {
        $cpu = @(Get-CimInstance Win32_Processor -ErrorAction Stop)[0]
        $pcModel = "$((Get-CimInstance Win32_ComputerSystem -ErrorAction SilentlyContinue).Model)"
        $label = "$($cpu.Name)".Trim()
        $problems = New-Object System.Collections.Generic.List[string]
        if ([int]$cpu.AddressWidth -ne 64) { $problems.Add("not 64-bit (address width $($cpu.AddressWidth))") }
        if ([int]$cpu.MaxClockSpeed -le 1000) { $problems.Add("$($cpu.MaxClockSpeed) MHz (more than 1000 needed)") }
        if ([int]$cpu.NumberOfLogicalProcessors -lt 2) { $problems.Add("$($cpu.NumberOfLogicalProcessors) logical processor(s) (2 needed)") }
        $arch = [int]$cpu.Architecture
        if ($arch -eq 12) {
            $problems.Add('ARM64: the kit builds x64 images only')
        } elseif ($arch -eq 9) {
            # Win32_Processor.Level and .Revision are the family and (model << 8 | stepping)
            # that Windows reports in SYSTEM_INFO, as Microsoft's script reads them.
            $rev = [int]$cpu.Revision
            $platformId = $null
            try { $platformId = [int](Get-ItemProperty 'HKLM:\HARDWARE\DESCRIPTION\System\CentralProcessor\0' -ErrorAction Stop).'Platform Specific Field 1' } catch { $platformId = $null }   # unreadable: the rule says so for the two models that need it
            $r = Test-KitWin11Processor -Manufacturer "$($cpu.Manufacturer)" -Family ([int]$cpu.Level) -Model (($rev -shr 8) -band 0xFF) -Stepping ($rev -band 0xFF) -PlatformId $platformId -Name $label -PcModel $pcModel
            if ($r -ne $true) { $problems.Add($r) }
        } else {
            $problems.Add("not an x64 processor (architecture $arch)")
        }
        if ($problems.Count) { & $add 'Processor' 'FAIL' "$label`: $($problems -join '; ')" $cpuWhy $cpuFix }
        else { & $add 'Processor' 'PASS' $label '' '' }
    } catch { & $add 'Processor' 'UNKNOWN' "could not be read: $($_.Exception.Message)" $cpuWhy '' }

    # --- TPM 2.0 --------------------------------------------------------------------------
    $tpmWhy = 'The TPM keeps BitLocker''s key and Windows Hello''s keys in hardware, so a stolen disk can''t be read elsewhere.'
    # Not elevated, Get-Tpm doesn't fail: it reports TpmPresent = False. So: administrators only.
    $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    try {
        if (-not $isAdmin) { throw 'not elevated' }
        $tpm = Get-Tpm -ErrorAction Stop
        if (-not $tpm.TpmPresent) {
            & $add 'TPM 2.0' 'FAIL' 'no TPM found' $tpmWhy 'Many PCs have one that is switched off in the BIOS/UEFI: turn on Intel PTT, AMD fTPM or "Security Device", then run this again.'
        } else {
            $spec = "$((Get-CimInstance -Namespace root\cimv2\Security\MicrosoftTpm -ClassName Win32_Tpm -ErrorAction Stop).SpecVersion)"
            $major = ($spec -split ',')[0].Trim() -as [int]
            if ($null -eq $major) { & $add 'TPM 2.0' 'UNKNOWN' "specification version unreadable ('$spec')" $tpmWhy '' }
            elseif ($major -lt 2) { & $add 'TPM 2.0' 'FAIL' "TPM $(($spec -split ',')[0].Trim()) (2.0 needed)" $tpmWhy 'Some PCs can switch the TPM to 2.0 in the BIOS/UEFI or with a firmware update from the PC''s maker; otherwise this PC can''t run Windows 11.' }
            else { & $add 'TPM 2.0' 'PASS' "TPM $(($spec -split ',')[0].Trim())" '' '' }
        }
    } catch { & $add 'TPM 2.0' 'UNKNOWN' 'not readable without administrator rights' $tpmWhy 'Run this from an administrator terminal (the kit''s launchers do that).' }

    # --- Secure Boot ----------------------------------------------------------------------
    $sbWhy = 'Secure Boot lets the firmware start only signed boot code, so malware can''t load before Windows. It needs UEFI firmware.'
    try {
        $sbOn = Confirm-SecureBootUEFI -ErrorAction Stop
        if ($sbOn) { & $add 'Secure Boot' 'PASS' 'on' '' '' }
        else { & $add 'Secure Boot' 'WARN' 'possible, but off' $sbWhy 'Turn it on in the BIOS/UEFI before you install (the guide, step 11: https://jim-wyatt.github.io/w11kit/docs/GUIDE.html#step-11-biosuefi-settings).' }
    } catch [System.PlatformNotSupportedException] {
        & $add 'Secure Boot' 'FAIL' 'not possible: the PC starts in legacy BIOS mode, or its firmware has no UEFI' $sbWhy 'If the BIOS has a UEFI mode: after a backup, convert the Windows disk to GPT with Microsoft''s MBR2GPT (https://learn.microsoft.com/windows/deployment/mbr-to-gpt), switch the BIOS to UEFI (CSM or Legacy off) and run this again. A PC without UEFI can''t run Windows 11.'
    } catch {
        & $add 'Secure Boot' 'UNKNOWN' 'not readable without administrator rights' $sbWhy 'Run this from an administrator terminal (the kit''s launchers do that).'
    }

    # --- Memory and disk ------------------------------------------------------------------
    try {
        $memGb = [math]::Round(((Get-CimInstance Win32_PhysicalMemory -ErrorAction Stop | Measure-Object -Property Capacity -Sum).Sum) / 1GB)
        if ($memGb -ge 4) { & $add 'Memory' 'PASS' "$memGb GB" '' '' }
        else { & $add 'Memory' 'FAIL' "$memGb GB (4 GB needed)" 'Windows 11 needs 4 GB to run.' 'Add memory, if the PC takes more.' }
    } catch { & $add 'Memory' 'UNKNOWN' "could not be read: $($_.Exception.Message)" '' '' }
    try {
        $sysDrive = (Get-CimInstance Win32_OperatingSystem -ErrorAction Stop).SystemDrive
        $diskGb = [math]::Round((Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$sysDrive'" -ErrorAction Stop).Size / 1GB)
        if ($diskGb -ge 64) { & $add 'System drive' 'PASS' "$sysDrive $diskGb GB" '' '' }
        else { & $add 'System drive' 'FAIL' "$sysDrive $diskGb GB (64 GB needed)" 'Windows 11 and its updates need 64 GB.' 'Install onto a larger disk.' }
    } catch { & $add 'System drive' 'UNKNOWN' "could not be read: $($_.Exception.Message)" '' '' }

    $rows
}
