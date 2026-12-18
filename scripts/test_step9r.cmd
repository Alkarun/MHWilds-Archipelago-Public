@echo off
setlocal
call "%~dp0update_local_test.cmd"
exit /b %ERRORLEVEL%
