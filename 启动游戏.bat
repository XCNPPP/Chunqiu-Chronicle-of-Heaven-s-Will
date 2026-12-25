@echo off
setlocal
set "GODOT_EXE=D:\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64.exe"
set "LMS_CLI=D:\AI\tools\lmstydio\LM Studio\resources\app\.webpack\lms.exe"
set "LMSTUDIO_MODEL=qwen3vl-4b-instruct"

rem Try to wake the local LM Studio server and the downloaded Qwen model.
rem If this fails, the game still starts and falls back to its offline rule brain.
if exist "%LMS_CLI%" (
  echo Preparing local LM Studio server and %LMSTUDIO_MODEL%...
  "%LMS_CLI%" server start >nul 2>&1
  rem Load only once; repeated loads would create duplicate :2 instances.
  "%LMS_CLI%" ps 2>nul | findstr /i /c:"%LMSTUDIO_MODEL%" >nul
  if errorlevel 1 "%LMS_CLI%" load "%LMSTUDIO_MODEL%" -y --gpu max -c 8192 >nul 2>&1
)

if not exist "%GODOT_EXE%" (
  echo Godot 4.7.2 was not found at:
  echo %GODOT_EXE%
  echo Install Godot 4.7.2 there, or run project.godot with your Godot 4.7 editor.
  pause
  exit /b 1
)
start "" "%GODOT_EXE%" --path "%~dp0."
