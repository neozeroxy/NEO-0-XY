@echo off
setlocal

rem Run this helper from anywhere; PHP serves the folder containing this file.
cd /d "%~dp0"

where php >nul 2>nul
if errorlevel 1 (
    echo PHP was not found. Install PHP 8.1 or newer and add php.exe to PATH.
    echo Setup instructions are in README.md.
    pause
    exit /b 1
)

start "ClassQuiz local server" php -S 192.168.1.111:8000
timeout /t 2 /nobreak >nul
start "" http://192.168.1.111:8000/host.php

echo ClassQuiz is running. Keep the server window open during class.
echo Press Ctrl+C in the server window to stop it.
endlocal
pause
