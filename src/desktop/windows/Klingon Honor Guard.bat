@echo off
rem Klingon Honor Guard on OldUnreal 227k. The first start makes the game's part from your own install (a few minutes at most);
rem then the game starts. Options: --game-dir=DIR (your install), --remake-data (make the game's part again), a map name.
cd /d "%~dp0"
"Kit\python\python.exe" -I "Kit\games\khg\tools\launch_windows.py" %*
if errorlevel 1 pause
