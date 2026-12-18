@echo off
setlocal
set "SCRIPT=%~dp0update_local_test.ps1"

powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT%" %*
set "EXITCODE=%ERRORLEVEL%"

if not "%EXITCODE%"=="0" (
    echo.
    echo MHWilds Archipelago updater failed with exit code %EXITCODE%.
)

exit /b %EXITCODE%
