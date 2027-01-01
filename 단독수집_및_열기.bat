@echo off
chcp 65001 >nul
cd /d "%~dp0"
echo [단독 데스크] RSS 단독 기사를 수집합니다...
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0collect.ps1"
echo.
echo 웹 대시보드를 엽니다...
start "" "%~dp0index.html"
