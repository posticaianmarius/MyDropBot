@echo off
setlocal
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0Send-ToPhone.ps1" -PairSavedMessages
if errorlevel 1 pause
