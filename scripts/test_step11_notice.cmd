@echo off
setlocal
call "%~dp0update_local_test.cmd" -InstallStep11VanillaNoticeProbe -CleanDebugData
exit /b %ERRORLEVEL%
