@echo off
echo Archon Gnosis - Microsoft 365 Copilot Dashboard
echo 1. Refresh licences, usage and agents
echo 2. Recheck history and agent credits, and import CSVs
echo 3. Open the last saved snapshot
echo 4. Preview sample data
set "history="
choice /c 1234 /n /m "Select 1-4: "
if errorlevel 4 (
    start "" "%~dp0Dashboard-Template.html"
    exit /b
)
if errorlevel 3 (
    if exist "%~dp0Dashboard.html" (
        start "" "%~dp0Dashboard.html"
        exit /b
    )
    echo Refresh first.
    pause
    exit /b
)
if errorlevel 2 set "history=-HistoryRefresh"
cls
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -File "%~dp0Refresh.ps1" %history%
if errorlevel 1 pause
