@echo off
setlocal

rem Step 13 is now part of the normal production updater. Keep this command as
rem a compatibility alias for existing local test notes/scripts.
call "%~dp0update_local_test.cmd"
if errorlevel 1 exit /b %ERRORLEVEL%

echo.
echo Step 13 is production-wired by update_local_test.cmd.
echo Open REFramework - Monster Hunter Wilds Archipelago - Tracker ^& Hints.
echo No APWorld rebuild/new seed is required for this client-only update.
exit /b 0
