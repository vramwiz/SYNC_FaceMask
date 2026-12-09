@echo off
setlocal

rem Copyright (c) 2026 VRAM????
rem SPDX-License-Identifier: GPL-3.0-only
rem Package SYNC_Apron and its corresponding source for local distribution.
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "%~dp0make_release_zip.ps1" %*
exit /b %errorlevel%
