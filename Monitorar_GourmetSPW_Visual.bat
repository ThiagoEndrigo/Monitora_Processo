@echo off
setlocal
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -STA -File "%~dp0Monitorar_GourmetSPW_Visual.ps1"
endlocal
