@echo off
title Misura dei tasti a piedi
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0misura-tasti.ps1" %*
echo.
pause
