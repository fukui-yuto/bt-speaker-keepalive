@echo off
rem Install or update. Double-click this file. No administrator rights needed.
rem Keep this file ASCII only.
cd /d "%~dp0"
if not exist "%~dp0src\setup.ps1" (
  echo.
  echo  [ERROR] src\setup.ps1 was not found.
  echo  If you opened the ZIP file directly, please extract it first
  echo  ^(right-click the ZIP - "Extract All"^), then run this file again.
  echo.
  pause
  exit /b 1
)
"%WINDIR%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -STA -File "%~dp0src\setup.ps1"
if errorlevel 1 pause
