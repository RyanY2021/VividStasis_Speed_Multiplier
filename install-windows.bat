@echo off
rem Installs the VividStasis Speed Multiplier mods into vivid/stasis.
rem Double-click it, or drag the game folder onto it. The work is done by
rem install-windows.ps1 (plain text: you can read it first).
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0install-windows.ps1" %*
echo.
pause
