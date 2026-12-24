@echo off
setlocal EnableExtensions DisableDelayedExpansion
title Streetbound Map Builder - Local Safe Rebuild Backend
set "MAP_PYTHON="
set "MAP_PYTHON_PREFIX="
for /f "delims=" %%P in ('where.exe py.exe 2^>nul') do call :probe "%%P" -3
for /f "delims=" %%P in ('where.exe python.exe 2^>nul') do call :probe "%%P"
for /f "delims=" %%P in ('where.exe python3.exe 2^>nul') do call :probe "%%P"
if not defined MAP_PYTHON goto missing
echo Using "%MAP_PYTHON%" %MAP_PYTHON_PREFIX%
"%MAP_PYTHON%" %MAP_PYTHON_PREFIX% "%~dp0..\tools\map_editor_server.py"
goto done
:probe
if defined MAP_PYTHON exit /b 0
set "CANDIDATE=%~1"
if /i not "%CANDIDATE:WindowsApps=%"=="%CANDIDATE%" exit /b 0
"%CANDIDATE%" %~2 -I -c "import sys, json, hashlib, pathlib, http.server, threading, zipfile, xml.etree.ElementTree; sys.exit(1) if sys.version_info < (3, 9) else None" >nul 2>&1
if errorlevel 1 exit /b 0
set "MAP_PYTHON=%CANDIDATE%"
set "MAP_PYTHON_PREFIX=%~2"
exit /b 0
:missing
echo Working Python 3.9+ is required for safe game-map rebuilding.
echo Install Python from python.org or add a working Python executable to PATH.
echo The static Map Builder can still be viewed, but cannot apply to the game.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0serve.ps1"
:done
if errorlevel 1 (
  echo Could not launch the map editor. See map-editor\README.md.
  pause
)
