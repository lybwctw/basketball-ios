@echo off
setlocal
cd /d "%~dp0"
where node.exe >nul 2>&1
if errorlevel 1 for /f "delims=" %%D in ('powershell.exe -NoProfile -Command "(Get-AppxPackage OpenAI.CodexPrimaryRuntime*).InstallLocation"') do set "PATH=%%D\dependencies\node\bin;%PATH%"
node node_modules\expo\bin\cli login
if errorlevel 1 goto done
node node_modules\expo\bin\cli whoami
:done
pause
