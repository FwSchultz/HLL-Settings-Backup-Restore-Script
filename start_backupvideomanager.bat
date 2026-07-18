@echo off
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0HLL_BackupVideoManager.ps1"
if errorlevel 1 pause
endlocal
