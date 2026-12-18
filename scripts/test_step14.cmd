@echo off
setlocal
call "%~dp0update_local_test.cmd" -InstallStep14RandomizerProbe -CleanDebugData -BuildAPWorld
if errorlevel 1 exit /b %ERRORLEVEL%
echo.
echo Step 14E runtime test ready: APWorld 0.0.14 / client 0.0.37 / quest level delta +/-3.
echo Generate a NEW seed with quest_randomizer=true before testing live substitution.
exit /b 0
