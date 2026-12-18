@echo off
setlocal
call "%~dp0update_local_test.cmd" -InstallZoneStageProbe -CleanDebugData
exit /b %ERRORLEVEL%
