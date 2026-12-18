@echo off
setlocal

call "%~dp0update_local_test.cmd" ^
  -BuildAPWorld ^
  -InstallStep16SmithyScout ^
  -InstallStep16MantleEffectScout ^
  -InstallStep16MultiplayerScout ^
  -InstallStep16BazaarScout ^
  -InstallStep16TransitionScout ^
  -InstallStep16DevChecks ^
  -GenerateBazaarStatic ^
  -CleanDebugData ^
  %*

exit /b %ERRORLEVEL%
