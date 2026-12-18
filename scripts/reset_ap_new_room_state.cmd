@echo off
setlocal
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0reset_ap_new_room_state.ps1" %*
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" echo [STOP] AP room reset preview/apply failed: %RC%
exit /b %RC%
