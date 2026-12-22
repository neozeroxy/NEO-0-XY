@echo off
setlocal

rem The server uses Windows 10's built-in PowerShell; no PHP or install is needed.
cd /d "%~dp0"

where powershell.exe >nul 2>nul
if errorlevel 1 (
    echo Windows PowerShell was not found. This app requires Windows 10.
    pause
    exit /b 1
)

start "ClassQuiz server - keep this window open" powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0server.ps1"
endlocal
