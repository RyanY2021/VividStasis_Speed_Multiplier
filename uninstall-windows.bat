@echo off
rem Removes the VividStasis Speed Multiplier mods: puts the game's own data.win back.
rem The work is done by install-windows.ps1 (plain text: you can read it first).
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0install-windows.ps1" -Uninstall %*
echo.
pause
