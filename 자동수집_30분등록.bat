@echo off
chcp 65001 >nul
set SCRIPT=%~dp0collect.ps1
schtasks /Create /TN "DandokDeskCollector" /SC MINUTE /MO 30 /TR "powershell.exe -WindowStyle Hidden -NoProfile -ExecutionPolicy Bypass -File \"%SCRIPT%\"" /F
if %ERRORLEVEL% EQU 0 (
  echo [완료] 30분마다 단독 기사를 자동 수집하도록 등록했습니다.
) else (
  echo [오류] 예약 작업 등록에 실패했습니다.
)
pause
