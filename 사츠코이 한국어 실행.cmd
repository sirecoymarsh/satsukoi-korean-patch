@echo off
setlocal
chcp 65001 >nul
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0satsukoi-ko\Start-Satsukoi.ps1" %*
if errorlevel 1 pause
