@echo off
setlocal
call "%~dp0update_local_test.cmd" -InstallStep9LoadoutInspector -CleanDebugData
exit /b %ERRORLEVEL%
