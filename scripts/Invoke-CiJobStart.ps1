# SPDX-License-Identifier: MIT
# SPDX-FileCopyrightText: 2026 The W11Kit contributors
<#
.SYNOPSIS
    What a CI job on the build PC checks and cleans before it builds: memory for the test VM,
    old files in the work folder, free disk space. Loaded as a scriptblock by the image and
    test-cycle CI workflows; never asks anything.

.DESCRIPTION
    -Memory   Reports the PC's available memory. The test VM takes the memory that
              Test-IsoInHyperV.ps1 names ($vmMemoryGB) plus 1 GB for Hyper-V's overhead. When
              that is not available and WSL's memory (vmmem / vmmemWSL) is large, tries to drop the
              page cache of a WSL distro that is running under THIS account (the runner's service
              account usually has none, and then the script says so and does nothing else). Refuses
              (throws) when the memory still isn't there, in the first minute of the job and not
              after an hour of building. .wslconfig is never read or changed.

    -Prune    Frees space in the work folder, by explicit patterns only:
                releases\<build>-<yyyyMMdd-HHmm>   all but the newest -KeepReleases
                logs\*                             files older than -LogDays days
                install.wim, winre.wim, winre-export.wim, boot-export.wim, media\, scratch\
                                                   leftovers of a build; only when no build runs
                                                   and no image is mounted
                DriverExport.<yyyyMMdd-HHmmss>     the harvest's backups of an earlier export
              Never touched: DriverExport, DriverExport.zip, updates, baselines, installers, tools,
              source, accounts*, test-accounts.txt, *.cer, vmtest, ci, ISOs in the work folder
              itself. A link (junction, symbolic link) is never followed or removed. Then refuses
              (throws) when the work folder's drive has less than -MinFreeGB free, naming what
              uses the space.

    -PruneReleasesOnly   Only the releases rule (the image job calls it after publishing).
    -ReportOnly          Prints what -Prune would remove and removes nothing.
#>
[CmdletBinding()]
param(
    [string]$KitRoot,
    [string]$WorkRoot,
    [switch]$Memory,
    [switch]$Prune,
    [switch]$PruneReleasesOnly,
    [switch]$ReportOnly,
    [int]$KeepReleases = 2,
    [int]$LogDays = 90,
    [double]$MinFreeGB = 100,
    # Test hook: the available memory in GB, instead of reading this PC's
    [double]$AvailableGB = -1
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
if (-not $KitRoot -and $PSScriptRoot) { $KitRoot = Split-Path -Parent $PSScriptRoot }
if (-not $KitRoot) { throw 'Pass -KitRoot <kit folder>.' }
if (-not $WorkRoot) { $WorkRoot = Join-Path $KitRoot 'work' }
$WorkRoot = $WorkRoot.TrimEnd('\', '/')

function Say([string]$Text) { Write-Host "[job start] $Text" }
function Format-Gb([double]$Bytes) { if ($Bytes -lt 100MB) { '{0:N1} MB' -f ($Bytes / 1MB) } else { '{0:N1} GB' -f ($Bytes / 1GB) } }

# --- Memory ---------------------------------------------------------------------------------
function Get-VmMemoryGB {
    # The one place the VM's memory is set: $vmMemoryGB in Test-IsoInHyperV.ps1
    $file = Join-Path $KitRoot 'scripts\Test-IsoInHyperV.ps1'
    $line = Select-String -LiteralPath $file -Pattern '^\s*\$vmMemoryGB\s*=\s*(\d+)\s*(#.*)?$' | Select-Object -First 1
    if (-not $line) { throw "Cannot read the test VM's memory: no '`$vmMemoryGB = <n>' line in $file." }
    [int]$line.Matches[0].Groups[1].Value
}

function Get-AvailableGB {
    if ($AvailableGB -ge 0) { return $AvailableGB }
    # Available = free + standby (Windows gives standby pages to a starting VM), what WSL's vmmem
    # holds is not in it. Win32_PerfFormattedData_PerfOS_Memory is not localized, Get-Counter's names are.
    $perf = Get-CimInstance -ClassName Win32_PerfFormattedData_PerfOS_Memory -ErrorAction SilentlyContinue
    if ($perf -and $perf.AvailableMBytes) { return [double]$perf.AvailableMBytes / 1024 }
    $os = Get-CimInstance -ClassName Win32_OperatingSystem
    [double]$os.FreePhysicalMemory / 1MB   # KB -> GB
}

function Get-WslBytes {
    [double](@(Get-Process -Name vmmem, vmmemWSL -ErrorAction SilentlyContinue) | Measure-Object -Property WorkingSet64 -Sum).Sum
}

function Invoke-WslCacheDrop {
    # Only a distro that is already running under this account; never starts one (that would use
    # memory) and never touches .wslconfig. Returns a sentence for the log.
    $wsl = Get-Command wsl.exe -ErrorAction SilentlyContinue
    if (-not $wsl) { return 'wsl.exe is not on this account''s PATH: WSL''s page cache is not dropped.' }
    $old = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    try {
        $running = @(& $wsl.Source --list --running --quiet 2>$null | ForEach-Object { ($_ -replace "`0", '').Trim() } | Where-Object { $_ })
        if ($LASTEXITCODE -ne 0 -or -not $running.Count) {
            return 'no WSL distro is running under this account (WSL''s memory belongs to another account): its page cache is not dropped from here.'
        }
        $null = & $wsl.Source -d $running[0] -u root -- sh -c 'sync; echo 3 > /proc/sys/vm/drop_caches' 2>&1
        if ($LASTEXITCODE -ne 0) { return "dropping the page cache of WSL distro '$($running[0])' failed (exit code $LASTEXITCODE)." }
        return "dropped the page cache of WSL distro '$($running[0])'."
    } finally { $ErrorActionPreference = $old }
}

function Test-JobMemory {
    $vmGB = Get-VmMemoryGB
    $needGB = $vmGB + 1
    $total = [double](Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction SilentlyContinue).TotalVisibleMemorySize / 1MB
    $free = Get-AvailableGB
    $wslGB = (Get-WslBytes) / 1GB
    Say ('Memory: {0:N1} GB available of {1:N1} GB; the test VM needs {2} GB ({3} GB for the VM and 1 GB for Hyper-V); WSL holds {4:N1} GB.' -f $free, $total, $needGB, $vmGB, $wslGB)
    if ($free -ge $needGB) { return }
    if ($wslGB -ge 1) {
        $r = Invoke-WslCacheDrop
        Say "Not enough memory: $r"
        Start-Sleep -Seconds 5
        $free = Get-AvailableGB
        $wslGB = (Get-WslBytes) / 1GB
        Say ('Memory now: {0:N1} GB available; WSL holds {1:N1} GB.' -f $free, $wslGB)
        if ($free -ge $needGB) { return }
    }
    $todo = if ($wslGB -ge 1) { "WSL holds {0:N1} GB: in a terminal on this PC run 'wsl --shutdown' (or close the programs that use the memory)" -f $wslGB } else { 'close the programs that use the memory' }
    throw ('Not enough free memory for the VM test: {0:N1} GB available, {1} GB needed ({2} GB for the VM and 1 GB for Hyper-V). {3}, then run this workflow again.' -f $free, $needGB, $vmGB, $todo)
}

# --- Prune ----------------------------------------------------------------------------------
$state = @{ Freed = 0.0 }   # a hashtable: functions change its content, not the variable
# Names the prune must never match, checked again right before every delete
$neverNames = '^(DriverExport|DriverExport\.zip|DriverExport\.zip\.sha256|updates|baselines|installers|tools|source|vmtest|ci|accounts.*|test-accounts.*)$|\.cer$|^Win11Pro-.*|\.iso$|\.iso\.(sha256|manifest\.json)$'

function Test-IsLink($Item) { [bool]($Item.Attributes -band [IO.FileAttributes]::ReparsePoint) }

function Get-TreeBytes([string]$Path) {
    $sum = 0.0
    foreach ($f in @(Get-ChildItem -LiteralPath $Path -Recurse -Force -File -ErrorAction SilentlyContinue)) { $sum += $f.Length }
    $sum
}

function Test-TreeHasLink([string]$Path) {
    [bool](@(Get-ChildItem -LiteralPath $Path -Recurse -Force -ErrorAction SilentlyContinue) | Where-Object { Test-IsLink $_ } | Select-Object -First 1)
}

# $Item: a file or folder directly in $Parent (itself under the work folder). Returns the message.
function Remove-PrunedItem($Item, [string]$Parent, [string]$Label) {
    $parentFull = [IO.Path]::GetFullPath($Parent).TrimEnd('\')
    $full = [IO.Path]::GetFullPath($Item.FullName)
    if ((Split-Path $full -Parent).TrimEnd('\') -ne $parentFull) { return "kept $Label (not directly in $parentFull)" }
    $workFull = [IO.Path]::GetFullPath($WorkRoot).TrimEnd('\')
    if (-not ($full.StartsWith($workFull + '\', [StringComparison]::OrdinalIgnoreCase))) { return "kept $Label (outside the work folder)" }
    $isTop = ($parentFull -eq $workFull)
    if ($isTop -and $Item.Name -match $neverNames) { return "kept $Label (protected name)" }
    if (Test-IsLink $Item) { return "kept $Label (a link: never followed or removed)" }
    $bytes = if ($Item.PSIsContainer) { if (Test-TreeHasLink $full) { return "kept $Label (holds a link: never followed or removed)" }; Get-TreeBytes $full } else { [double]$Item.Length }
    if ($ReportOnly) { return ('would remove {0} ({1})' -f $Label, (Format-Gb $bytes)) }
    try {
        if ($Item.PSIsContainer) { Remove-Item -LiteralPath $full -Recurse -Force -ErrorAction Stop } else { Remove-Item -LiteralPath $full -Force -ErrorAction Stop }
        $state.Freed += $bytes
        return ('removed {0} ({1})' -f $Label, (Format-Gb $bytes))
    } catch { return ('COULD NOT remove {0}: {1}' -f $Label, $_.Exception.Message) }
}

function Invoke-ReleasesPrune {
    $rel = Join-Path $WorkRoot 'releases'
    if (-not (Test-Path -LiteralPath $rel -PathType Container)) { return }
    # Only folders named <build>-<yyyyMMdd-HHmm> (what the publish step makes), newest by that stamp
    $dirs = @(Get-ChildItem -LiteralPath $rel -Directory -Force | Where-Object { $_.Name -match '-(\d{8}-\d{4})$' } |
        Sort-Object @{ Expression = { $_.Name -replace '^.*-(\d{8}-\d{4})$', '$1' }; Descending = $true }, @{ Expression = 'LastWriteTime'; Descending = $true })
    $others = @(Get-ChildItem -LiteralPath $rel -Force | Where-Object { $dirs.FullName -notcontains $_.FullName })
    foreach ($o in $others) { Say "kept releases\$($o.Name) (not a release folder: name is not <build>-<yyyyMMdd-HHmm>)" }
    $i = 0
    foreach ($d in $dirs) {
        $i++
        if ($i -le $KeepReleases) { Say "kept releases\$($d.Name) (one of the newest $KeepReleases)"; continue }
        Say (Remove-PrunedItem $d $rel "releases\$($d.Name)")
    }
}

function Test-BuildRunning {
    [bool](@(Get-Process dism, DismHost, oscdimg -ErrorAction SilentlyContinue).Count)
}

function Test-ImageMounted {
    # $true, $false, or $null when it can't be told
    try { [bool]@(Get-WindowsImage -Mounted -ErrorAction Stop).Count } catch { $null }
}

function Invoke-WorkPrune {
    Invoke-ReleasesPrune
    if ($PruneReleasesOnly) { return }

    $logs = Join-Path $WorkRoot 'logs'
    if (Test-Path -LiteralPath $logs -PathType Container) {
        $cut = (Get-Date).AddDays(-$LogDays)
        foreach ($f in @(Get-ChildItem -LiteralPath $logs -File -Force | Where-Object { $_.LastWriteTime -lt $cut })) {
            Say (Remove-PrunedItem $f $logs "logs\$($f.Name)")
        }
    }

    # Leftovers of a build: only when none runs and no image is mounted (a mounted image's folder
    # must be unmounted with DISM, never deleted)
    $mounted = Test-ImageMounted
    $mountDirs = @('mount', 'mount-re', 'mount-boot') | ForEach-Object { Join-Path $WorkRoot $_ } |
        Where-Object { (Test-Path -LiteralPath $_ -PathType Container) -and (Get-ChildItem -LiteralPath $_ -Force -ErrorAction SilentlyContinue | Select-Object -First 1) }
    if (Test-BuildRunning) {
        Say 'kept the build leftovers (install.wim, media, scratch): a build is running'
    } elseif ($mounted -ne $false) {
        Say 'kept the build leftovers (install.wim, media, scratch): a Windows image is mounted, or DISM could not be asked'
    } else {
        foreach ($m in $mountDirs) { Say "NOTE: $m is not empty but no image is mounted: left as it is" }
        foreach ($name in 'install.wim', 'winre.wim', 'winre-export.wim', 'boot-export.wim', 'media', 'scratch') {
            $p = Join-Path $WorkRoot $name
            if (Test-Path -LiteralPath $p) { Say (Remove-PrunedItem (Get-Item -LiteralPath $p -Force) $WorkRoot $name) }
        }
    }

    foreach ($d in @(Get-ChildItem -LiteralPath $WorkRoot -Directory -Force | Where-Object { $_.Name -match '^DriverExport\.\d{8}-\d{6}$' })) {
        Say (Remove-PrunedItem $d $WorkRoot $d.Name)
    }
    if ($ReportOnly) { Say 'Prune report only: nothing was removed.' } else { Say ('Prune done: freed {0}.' -f (Format-Gb $state.Freed)) }
}

function Test-WorkFreeSpace {
    $root = [IO.Path]::GetPathRoot([IO.Path]::GetFullPath($WorkRoot))
    $drive = try { New-Object IO.DriveInfo $root } catch { $null }
    if (-not $drive -or -not $drive.IsReady) { Say "Free space: cannot read the free space of '$root': not checked."; return }
    $freeGB = $drive.AvailableFreeSpace / 1GB
    Say ('Free space on {0} {1:N1} GB (the job needs {2:N0} GB).' -f $drive.Name, $freeGB, $MinFreeGB)
    if ($freeGB -ge $MinFreeGB) { return }
    $items = @(Get-ChildItem -LiteralPath $WorkRoot -Force -ErrorAction SilentlyContinue | ForEach-Object {
        [pscustomobject]@{ Name = $_.Name; Bytes = $(if ($_.PSIsContainer -and -not (Test-IsLink $_)) { Get-TreeBytes $_.FullName } elseif ($_.PSIsContainer) { 0 } else { [double]$_.Length }) }
    } | Sort-Object Bytes -Descending)
    $sum = ($items | Measure-Object Bytes -Sum).Sum
    $top = ($items | Select-Object -First 6 | ForEach-Object { '{0} {1}' -f $_.Name, (Format-Gb $_.Bytes) }) -join ', '
    $rel = Join-Path $WorkRoot 'releases'
    $relText = ''
    if (Test-Path -LiteralPath $rel) {
        $r = @(Get-ChildItem -LiteralPath $rel -Directory -Force | ForEach-Object { '{0} {1}' -f $_.Name, (Format-Gb (Get-TreeBytes $_.FullName)) })
        if ($r.Count) { $relText = " Releases kept: $($r -join '; ')." }
    }
    throw ('Not enough free disk space to start: {0:N1} GB free on {1}, {2:N0} GB needed. The work folder {3} uses {4}; the largest: {5}.{6} The rest of the drive ({7}) is not the kit''s: free space there, or remove old ISOs (https://jim-wyatt.github.io/w11kit/docs/TROUBLESHOOTING.html#freeing-space).' -f $freeGB, $drive.Name, $MinFreeGB, $WorkRoot, (Format-Gb $sum), $top, $relText, (Format-Gb ($drive.TotalSize - $drive.AvailableFreeSpace - $sum)))
}

if ($Memory) { Test-JobMemory }
if ($Prune -or $PruneReleasesOnly) {
    if (-not (Test-Path -LiteralPath $WorkRoot -PathType Container)) { Say "No work folder yet ($WorkRoot): nothing to prune." }
    else { Invoke-WorkPrune }
    if ($Prune -and -not $ReportOnly) {
        Test-WorkFreeSpace
    }
}
