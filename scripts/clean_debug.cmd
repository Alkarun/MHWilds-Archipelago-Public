@echo off
setlocal
call "%~dp0update_local_test.cmd" -CleanDebugData
exit /b %ERRORLEVEL%
