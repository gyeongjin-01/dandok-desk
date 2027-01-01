@echo off
chcp 65001 >nul
schtasks /Delete /TN "DandokDeskCollector" /F
pause
