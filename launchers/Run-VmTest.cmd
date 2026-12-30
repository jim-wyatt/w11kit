@echo off
rem SPDX-License-Identifier: MIT
rem SPDX-FileCopyrightText: 2026 The W11Kit contributors
rem Elevated launcher for scripts\Test-IsoInHyperV.ps1 (Hyper-V test install of the built ISO;
rem needs Hyper-V on this PC: Run-Prepare.cmd). Ends with RESULT: PASS / FAIL (exit code 0 / 1).
rem Options pass through, e.g. -KeepVm or -IsoPath "D:\My ISOs\Win11Pro-....iso".
rem Loads the script as a scriptblock so it runs even where a policy blocks .ps1 files
rem (so $PSScriptRoot is empty: the kit folder is passed as -KitRoot).
setlocal
rem Started from PowerShell 7, PSModulePath lists its modules first, and Windows PowerShell 5.1
rem then can't find Get-FileHash and other cmdlets of its own: 5.1 takes its default path instead
set "PSModulePath="
rem The arguments travel in environment variables (scripts\Invoke-KitLauncher.ps1), so quoted
rem paths with spaces or apostrophes survive the elevation intact.
rem The kit folder is the one above launchers\ (with a trailing backslash)
for %%I in ("%~dp0..") do set "W11KIT_ROOT=%%~fI"
if not "%W11KIT_ROOT:~-1%"=="\" set "W11KIT_ROOT=%W11KIT_ROOT%\"
set "W11KIT_SELF=%~f0"
set "W11KIT_ARGS=%*"
rem Elevated? fltmc needs admin rights and no service (net session needs the Server service, which the image disables)
fltmc >nul 2>&1
if errorlevel 1 (
    powershell -NoProfile -Command "& ([scriptblock]::Create([IO.File]::ReadAllText($env:W11KIT_ROOT + 'scripts\Invoke-KitLauncher.ps1'))) -Elevate"
    exit /b
)
rem One block: cmd.exe reads it whole before it runs it. A kit update can replace or remove this file
rem while it runs, and cmd.exe would go on reading at its old place in the new file.
setlocal EnableDelayedExpansion
(
    powershell -NoProfile -ExecutionPolicy Bypass -Command "& ([scriptblock]::Create([IO.File]::ReadAllText($env:W11KIT_ROOT + 'scripts\Invoke-KitLauncher.ps1'))) -Script 'scripts\Test-IsoInHyperV.ps1'"
    set "rc=!errorlevel!"
    pause
    exit /b !rc!
)
