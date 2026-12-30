@echo off
rem SPDX-License-Identifier: MIT
rem SPDX-FileCopyrightText: 2026 The W11Kit contributors
rem Start here: a menu of the kit's steps, in order (prepare this PC, build the ISO, test it, ...).
rem Each choice starts one file of the launchers\ folder, which asks for administrator rights itself;
rem this menu needs none and changes nothing. For options (-Preflight, -Profile <id>, ...), run the
rem files in launchers\ from a Command Prompt.
rem Loads scripts\Start-KitMenu.ps1 as a scriptblock so it runs even where a policy blocks .ps1 files.
setlocal
rem Started from PowerShell 7, PSModulePath lists its modules first, and Windows PowerShell 5.1
rem then can't find Get-FileHash and other cmdlets of its own: 5.1 takes its default path instead
set "PSModulePath="
set "W11KIT_ROOT=%~dp0"
rem One block: cmd.exe reads it whole before it runs it. A kit update can replace or remove this file
rem while it runs, and cmd.exe would go on reading at its old place in the new file.
(
    powershell -NoProfile -ExecutionPolicy Bypass -Command "& ([scriptblock]::Create([IO.File]::ReadAllText($env:W11KIT_ROOT + 'scripts\Start-KitMenu.ps1'))) -KitRoot $env:W11KIT_ROOT"
    exit /b
)
