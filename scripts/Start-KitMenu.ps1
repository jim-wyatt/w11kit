# SPDX-License-Identifier: MIT
# SPDX-FileCopyrightText: 2026 The W11Kit contributors
<#
.SYNOPSIS
    The menu of Start-W11Kit.cmd: the kit's steps in order, each one a file in launchers\.

.DESCRIPTION
    Shows the steps and starts the launcher the user picks, on this console. It needs no
    administrator rights and changes nothing itself: a launcher that needs them shows the
    UAC prompt and goes on in a window of its own, and the menu comes back at once. In a
    console that is already elevated the launcher runs here, and the menu comes back when it
    ends. Not elevated on purpose: Run-Build.cmd reads this PC's keyboard, formats and time
    zone as the account that starts it (scripts\Invoke-KitLauncher.ps1).

    Each line names its launcher, because the kit's messages and pages do
    ("run Run-Harvest.cmd"). Options are for the launchers themselves.

.PARAMETER KitRoot
    The kit folder. Loaded as a scriptblock, $PSScriptRoot is empty: Start-W11Kit.cmd passes it.
#>
[CmdletBinding()]
param([Parameter(Mandatory = $true)][string]$KitRoot)

$ErrorActionPreference = 'Continue'   # the launchers are native commands: judged by what they print
$launchers = Join-Path $KitRoot 'launchers'
$steps = @(
    @{ Key = '1'; File = 'Run-Prepare.cmd';         Text = 'Check this PC and install the build tools' }
    @{ Key = '2'; File = 'New-Profile.cmd';         Text = 'Make a hardware profile for this PC' }
    @{ Key = '3'; File = 'Run-Harvest.cmd';         Text = "Collect this PC's drivers" }
    @{ Key = '4'; File = 'Run-Build.cmd';           Text = 'Build the ISO (offers 2, 3 and 5 when they apply)' }
    @{ Key = '5'; File = 'Run-VmTest.cmd';          Text = 'Test the newest ISO in a virtual machine' }
    @{ Key = '6'; File = 'Collect-Diagnostics.cmd'; Text = 'Something went wrong: collect a zip for a bug report' }
)

while ($true) {
    Write-Host ''
    Write-Host 'W11Kit - builds a Windows 11 Pro install ISO for YOUR OWN PC' -ForegroundColor Cyan
    Write-Host 'The first time: 1, then download Windows from Microsoft, then 4. Every step is explained in the guide:'
    Write-Host 'https://jim-wyatt.github.io/w11kit/docs/GUIDE.html'
    Write-Host ''
    foreach ($s in $steps) { Write-Host ('  {0}  {1,-54}{2}' -f $s.Key, $s.Text, $s.File) }
    Write-Host '  Q  Close this menu'
    Write-Host ''
    $answer = Read-Host 'Type a number and press Enter'
    if ($null -eq $answer -or $answer -match '^\s*q') { return }
    $step = $steps | Where-Object { $_.Key -eq $answer.Trim() } | Select-Object -First 1
    if (-not $step) {
        # Input that is not a keyboard has ended: don't ask forever
        if (-not $answer -and [Console]::IsInputRedirected) { return }
        Write-Host "'$answer' is not in the list." -ForegroundColor Yellow
        continue
    }
    $file = Join-Path $launchers $step.File
    if (-not (Test-Path -LiteralPath $file -PathType Leaf)) {
        # A kit update changed the folder while this menu was open, or the copy is incomplete
        Write-Host "$file is missing. Close this menu and start Start-W11Kit.cmd again. If it stays missing, get the kit again: https://jim-wyatt.github.io/w11kit/docs/GUIDE.html#step-2-get-the-kit" -ForegroundColor Yellow
        continue
    }
    Write-Host ''
    Write-Host "==> $($step.File)" -ForegroundColor Cyan
    & $file
    Write-Host ''
    Write-Host "$($step.File) runs in a window of its own if it asked for administrator rights. Wait until it ends before you start the next step." -ForegroundColor DarkGray
}
