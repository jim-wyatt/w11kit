@echo off
rem SPDX-License-Identifier: MIT
rem SPDX-FileCopyrightText: 2026 The W11Kit contributors
rem Collects what a bug report needs into one zip on your Desktop, with the computer name,
rem account names, serial numbers, MAC, e-mail and IP addresses and SIDs replaced. No administrator rights,
rem no changes. It never reads the passwords files or an answer file. Look inside the zip
rem before you attach it. What it collects: the comment at the top of
rem scripts\Get-KitDiagnostics.ps1.
setlocal
rem Started from PowerShell 7, PSModulePath lists its modules first, and Windows PowerShell 5.1
rem then can't find Get-FileHash and other cmdlets of its own: 5.1 takes its default path instead
set "PSModulePath="
rem The kit folder is the one above launchers\ (with a trailing backslash)
for %%I in ("%~dp0..") do set "W11KIT_ROOT=%%~fI"
if not "%W11KIT_ROOT:~-1%"=="\" set "W11KIT_ROOT=%W11KIT_ROOT%\"
rem One block: cmd.exe reads it whole before it runs it. A kit update can replace or remove this file
rem while it runs, and cmd.exe would go on reading at its old place in the new file.
setlocal EnableDelayedExpansion
(
    powershell -NoProfile -ExecutionPolicy Bypass -Command "& ([scriptblock]::Create([IO.File]::ReadAllText($env:W11KIT_ROOT + 'scripts\Get-KitDiagnostics.ps1'))) -KitRoot $env:W11KIT_ROOT"
    set "rc=!errorlevel!"
    pause
    exit /b !rc!
)
