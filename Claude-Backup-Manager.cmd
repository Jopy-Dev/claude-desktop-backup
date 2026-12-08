@echo off
rem Claude Desktop Backup Manager
rem Copyright 2026 Mark Jommer (https://github.com/Jopy-Dev/claude-desktop-backup)
rem Licensed under the Apache License, Version 2.0. See LICENSE and NOTICE.
rem Derivative works must keep this notice and the NOTICE file (Apache-2.0 Section 4).
rem SPDX-License-Identifier: Apache-2.0
rem Claude Desktop Backup Manager: menu for Backup, Restore, Soft Reset, Hard Reset and online backups.
rem Runs scripts\ClaudeManager.ps1 with PowerShell 7. Help: Claude-Backup-Manager.cmd -?
rem One action without the menu: Claude-Backup-Manager.cmd -Action Backup|Restore|SoftReset|HardReset|Status
setlocal
set "SCRIPT=%~dp0scripts\ClaudeManager.ps1"
set "PWSH="
for /f "delims=" %%P in ('where pwsh.exe 2^>nul') do if not defined PWSH set "PWSH=%%P"
if not defined PWSH if exist "%ProgramFiles%\PowerShell\7\pwsh.exe" set "PWSH=%ProgramFiles%\PowerShell\7\pwsh.exe"
if not defined PWSH (
  echo PowerShell 7 is required. Install it with:  winget install --id Microsoft.PowerShell --exact
  set "RC=1"
  goto :done
)
if "%~1"=="-?" (
  "%PWSH%" -NoLogo -NoProfile -Command "Get-Help -Detailed -Name '%SCRIPT%'"
  set "RC=0"
  goto :done
)
"%PWSH%" -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT%" %*
set "RC=%ERRORLEVEL%"
:done
rem Keep the window open after an error when started by double-click from Explorer.
if not "%RC%"=="0" echo %cmdcmdline% | find /i "%~nx0" >nul && pause
exit /b %RC%
