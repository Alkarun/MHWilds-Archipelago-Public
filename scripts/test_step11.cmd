@echo off
setlocal
call "%~dp0update_local_test.cmd" -InstallStep11RewardWriteTest -CleanDebugData -BuildAPWorld
exit /b %ERRORLEVEL%
