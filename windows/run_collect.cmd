@echo off
chcp 65001 >nul
title PC state collector
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0pc_collect.ps1" %*
echo.
pause
