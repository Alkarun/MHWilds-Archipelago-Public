@echo off
setlocal
call "%~dp0update_local_test.cmd" -RemoveStep9LoadoutProbe -InstallStep10Debug
exit /b %ERRORLEVEL%
