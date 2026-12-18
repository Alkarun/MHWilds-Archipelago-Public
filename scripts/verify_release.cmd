@echo off
setlocal
set "SCRIPT=%~dp0verify_release.ps1"

powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT%" %*
set "EXITCODE=%ERRORLEVEL%"

if not "%EXITCODE%"=="0" (
    echo.
    echo Release checksum verification failed with exit code %EXITCODE%.
)

exit /b %EXITCODE%
