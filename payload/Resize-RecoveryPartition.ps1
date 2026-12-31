# SPDX-License-Identifier: MIT
# SPDX-FileCopyrightText: 2026 The W11Kit contributors
<#
.SYNOPSIS
    Makes the recovery partition 250 MB larger when it has less than 250 MB free, so the
    monthly updates of the recovery environment (Windows RE) have room. Run elevated.
    PostInstall.ps1 runs it once at first boot; it can be run again by hand:
        powershell -NoProfile -ExecutionPolicy Bypass -File C:\ProgramData\W11Kit\Resize-RecoveryPartition.ps1

.DESCRIPTION
    Microsoft asks for 250 MB free on the recovery partition. Setup's default partition
    leaves less, and each Windows RE update uses some of it; when it runs out, the update
    fails with 0x80070643. This follows Microsoft's own procedure (KB5028997, and its
    script in KB5035679):

    1. Checks, and changes nothing unless all hold: Windows RE is enabled, on a GPT disk,
       on a recovery partition (type de94bba4-06d1-4d40-a16a-bfd50179d6ac) on the same disk
       as C:, numbered right after C: and starting after it, with less than 250 MB free.
    2. reagentc /disable (moves Winre.wim back to C:\Windows\System32\Recovery).
    3. Shrinks C: by what is needed to free 250 MB between C: and the recovery partition
       (none if that much is unallocated there already).
    4. Deletes the recovery partition and creates it again in the space from the new end
       of C: to the old end of the recovery partition: same type, GPT attributes
       0x8000000000000001 (required, no drive letter), NTFS, label "Windows RE tools".
    5. reagentc /enable (moves Winre.wim onto the new partition) and checks that
       reagentc /info names a recovery partition again.

    If a step after 2 fails, it runs reagentc /enable before it stops, so Windows RE stays
    enabled: on the old partition if it still exists, otherwise on C:, which the validator
    reports (WARN "Windows RE on its own recovery partition"). Nothing on C: is touched but
    its free space.

    Output: one line per decision or step. Exit code 0 when nothing was needed or the
    resize worked, 1 when it failed.
#>
$ErrorActionPreference = 'Stop'
$need = 250MB
$recoveryType = '{de94bba4-06d1-4d40-a16a-bfd50179d6ac}'

# Native tools under 'Continue': output and exit code, never a terminating error.
function Invoke-Native([string]$Exe, [string[]]$Arguments) {
    $eap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    try {
        $out = @(& $Exe @Arguments 2>&1 | ForEach-Object { "$_".Trim() } | Where-Object { $_ })
        [pscustomobject]@{ Code = $LASTEXITCODE; Out = $out -join ' ' }
    } finally { $ErrorActionPreference = $eap }
}
function Get-WinReLocation {
    $info = (Invoke-Native "$env:SystemRoot\System32\reagentc.exe" @('/info')).Out
    if ($info -match '(?i)harddisk(\d+)\\partition(\d+)\\Recovery\\WindowsRE') {
        return [pscustomobject]@{ Disk = [int]$Matches[1]; Partition = [int]$Matches[2] }
    }
    return $null
}

$re = Get-WinReLocation
if (-not $re) { 'Windows RE is not enabled: nothing to do (the validator reports it).'; exit 0 }
$os = Get-Partition -DriveLetter $env:SystemDrive.Substring(0, 1)
if ($re.Disk -ne $os.DiskNumber) { "Windows RE is on disk $($re.Disk), Windows on disk $($os.DiskNumber): left as it is."; exit 0 }
if ($re.Partition -eq $os.PartitionNumber) { 'Windows RE is on C:, not on a recovery partition: left as it is (the validator reports it).'; exit 0 }
$disk = Get-Disk -Number $os.DiskNumber
if ("$($disk.PartitionStyle)" -ne 'GPT') { "Disk $($disk.Number) is $($disk.PartitionStyle), not GPT: left as it is."; exit 0 }
$rp = Get-Partition -DiskNumber $re.Disk -PartitionNumber $re.Partition
if ("$($rp.GptType)" -ne $recoveryType) { "Windows RE is on partition $($rp.PartitionNumber), type $($rp.GptType), not a recovery partition: left as it is."; exit 0 }
$vol = $rp | Get-Volume
$free = [int64]$vol.SizeRemaining
$where = "disk $($rp.DiskNumber) partition $($rp.PartitionNumber), $([math]::Round($rp.Size / 1MB)) MB, $([math]::Round($free / 1MB)) MB free"
if ($free -ge $need) { "Recovery partition: $where. Enough room: nothing to do."; exit 0 }
$osEnd = $os.Offset + $os.Size
$gap = $rp.Offset - $osEnd
if ($rp.PartitionNumber -ne $os.PartitionNumber + 1 -or $gap -lt 0) {
    "Recovery partition: $where, but not right after C: (partition $($os.PartitionNumber)): left as it is. To enlarge it by hand, see Microsoft's KB5028997."
    exit 0
}
$shrink = if ($gap -ge $need) { 0 } else { [int64]([math]::Ceiling(($need - $gap) / 1MB) * 1MB) }
$newOsSize = $os.Size - $shrink
$min = (Get-PartitionSupportedSize -DiskNumber $os.DiskNumber -PartitionNumber $os.PartitionNumber).SizeMin
if ($newOsSize -lt $min) { "C: can't shrink by $([math]::Round($shrink / 1MB)) MB (smallest possible size $([math]::Round($min / 1MB)) MB): left as it is."; exit 1 }
$newStart = $osEnd - $shrink
$newSizeMB = [math]::Floor(($rp.Offset + $rp.Size - $newStart) / 1MB)
"Recovery partition: $where. Microsoft asks for $($need / 1MB) MB free: shrinking C: by $([math]::Round($shrink / 1MB)) MB and recreating the partition at $newSizeMB MB."

$reagentc = "$env:SystemRoot\System32\reagentc.exe"
$r = Invoke-Native $reagentc @('/disable')
if ($r.Code -ne 0) { "reagentc /disable failed (exit code $($r.Code)): $($r.Out)"; exit 1 }
if (-not (Test-Path -LiteralPath "$env:SystemRoot\System32\Recovery\Winre.wim")) {
    $null = Invoke-Native $reagentc @('/enable')
    "reagentc /disable did not put Winre.wim in $env:SystemRoot\System32\Recovery: Windows RE enabled again, partition left as it is."
    exit 1
}
$dpScript = Join-Path $env:TEMP ("w11kit-recovery-{0}.txt" -f [guid]::NewGuid().ToString('N').Substring(0, 8))
try {
    if ($shrink) { Resize-Partition -DiskNumber $os.DiskNumber -PartitionNumber $os.PartitionNumber -Size $newOsSize }
    Remove-Partition -DiskNumber $rp.DiskNumber -PartitionNumber $rp.PartitionNumber -Confirm:$false
    Start-Sleep -Seconds 5
    # diskpart, as KB5028997 does it: the Storage cmdlets can't set the GPT attributes.
    # The offset (in KB) pins the partition right after C:, never in other free space.
    [IO.File]::WriteAllLines($dpScript, @(
            "select disk $($os.DiskNumber)",
            "create partition primary offset=$([int64]($newStart / 1KB)) size=$newSizeMB id=de94bba4-06d1-4d40-a16a-bfd50179d6ac",
            'gpt attributes=0x8000000000000001',
            'format quick fs=ntfs label="Windows RE tools"'), [Text.Encoding]::ASCII)
    $d = Invoke-Native "$env:SystemRoot\System32\diskpart.exe" @('/s', $dpScript)
    if ($d.Code -ne 0) { throw "diskpart failed (exit code $($d.Code)): $($d.Out)" }
} catch {
    $e = Invoke-Native $reagentc @('/enable')
    "Resize failed: $($_.Exception.Message). reagentc /enable: exit code $($e.Code) (reagentc /info shows where Windows RE is now; the validator reports it. To finish by hand, see Microsoft's KB5028997)."
    exit 1
} finally { Remove-Item -LiteralPath $dpScript -ErrorAction SilentlyContinue }

$r = Invoke-Native $reagentc @('/enable')
$after = Get-WinReLocation
if ($r.Code -ne 0 -or -not $after -or $after.Partition -eq $os.PartitionNumber) {
    "reagentc /enable: exit code $($r.Code); Windows RE is not on the new recovery partition: $($r.Out)"
    exit 1
}
$np = Get-Partition -DiskNumber $after.Disk -PartitionNumber $after.Partition
$nv = $np | Get-Volume
"Done: Windows RE on disk $($after.Disk) partition $($after.Partition), $([math]::Round($np.Size / 1MB)) MB, $([math]::Round($nv.SizeRemaining / 1MB)) MB free."
exit 0
