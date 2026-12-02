@echo off
chcp 65001 > nul
set PYTHONUTF8=1
cd /d "%~dp0"
rem usage: double-click (2 hours) or  run_sample.bat 4   (4 hours, 0 = until Ctrl+C)
set HOURS=%1
if "%HOURS%"=="" set HOURS=2
where py >nul 2>nul
if %errorlevel%==0 (set PY=py -3) else (set PY=python)
%PY% -c "import lupa" 2>nul
if not %errorlevel%==0 (
  echo installing lupa ...
  %PY% -m pip install lupa
)
%PY% tools\sample_run.py --hours %HOURS%
pause
