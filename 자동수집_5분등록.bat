@echo off
chcp 65001 >nul
schtasks /create /tn "DandokDesk_AutoCollect" /tr "powershell -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File \"%~dp0collect.ps1\"" /sc minute /mo 5 /f
echo.
echo [완료] 5분마다 자동으로 41개 RSS 피드를 모니터링하고 기사를 업데이트하도록 등록했습니다.
pause
