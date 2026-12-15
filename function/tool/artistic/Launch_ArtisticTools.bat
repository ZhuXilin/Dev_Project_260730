@echo off
setlocal EnableExtensions
title Artistic Tools Launcher

set "TOOLDIR=%~dp0"
set "PROFILE=%~dp0.browser-profile"
set "DOWNLOAD_DIR=%~dp0output"

if not exist "%DOWNLOAD_DIR%" mkdir "%DOWNLOAD_DIR%"
if not exist "%PROFILE%" mkdir "%PROFILE%"

rem Dedicated Chrome/Edge profile: no extensions (so no mouse-gesture addons),
rem no welcome screens, and downloads go straight to the output folder.
set "DLJSON=%DOWNLOAD_DIR:\=\\%"
> "%PROFILE%\Preferences" echo {"download":{"prompt_for_download":false,"default_directory":"%DLJSON%"},"profile":{"exit_type":"Normal","exited_cleanly":true},"browser":{"has_seen_welcome_page":true}}

set "BROWSER="
for %%P in ("%ProgramFiles%\Google\Chrome\Application\chrome.exe" "%ProgramFiles(x86)%\Google\Chrome\Application\chrome.exe" "%LOCALAPPDATA%\Google\Chrome\Application\chrome.exe") do if exist %%~P set "BROWSER=%%~P"
if not defined BROWSER for %%P in ("%ProgramFiles(x86)%\Microsoft\Edge\Application\msedge.exe" "%ProgramFiles%\Microsoft\Edge\Application\msedge.exe") do if exist %%~P set "BROWSER=%%~P"
if not defined BROWSER (
  echo Chrome or Edge was not found. Please install Chrome or Edge.
  pause
  exit /b 1
)

set "FLAGS=--user-data-dir=%PROFILE% --disable-extensions --no-first-run --no-default-browser-check --disable-sync --disable-features=Translate"

:menu
cls
echo Artistic Tools
echo.
echo   1  SpritesheetEditor
echo   2  TextureRescale
echo   3  Both tools (two windows)
echo   0  Exit
echo.
echo Press 0-3 to launch directly (no Enter needed).
choice /C 0123 /N /M "Select [0-3]: "
if errorlevel 4 goto launch3
if errorlevel 3 goto launch2
if errorlevel 2 goto launch1
exit /b 0

:launch1
start "" "%BROWSER%" %FLAGS% --app="%TOOLDIR%SpritesheetEditor.html"
exit /b 0

:launch2
start "" "%BROWSER%" %FLAGS% --app="%TOOLDIR%TextureRescale.html"
exit /b 0

:launch3
start "" "%BROWSER%" %FLAGS% --app="%TOOLDIR%SpritesheetEditor.html"
start "" "%BROWSER%" %FLAGS% --app="%TOOLDIR%TextureRescale.html"
exit /b 0
