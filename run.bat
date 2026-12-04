@echo off
setlocal enableextensions
cd /d "%~dp0"

echo === DeckMind AI ===

if not exist ".env" (
    echo Creating .env from .env.example...
    copy /y ".env.example" ".env" >nul
)

echo [1/4] Starting database...
set "DB_RUNNING="
for /f %%i in ('docker ps --filter "name=deckmind-db" --filter "status=running" -q') do set "DB_RUNNING=%%i"
if defined DB_RUNNING (
    echo Database already running.
) else (
    docker compose up -d
    if errorlevel 1 (
        echo Docker failed to start. Is Docker Desktop running?
        pause
        exit /b 1
    )
)

echo Waiting for the database to be ready...
:waitdb
docker exec deckmind-db pg_isready -U deckmind -d deckmind >nul 2>&1
if errorlevel 1 (
    timeout /t 1 /nobreak >nul
    goto waitdb
)
echo Database is ready.

echo [2/4] Checking backend...
if not exist "backend\.venv" (
    echo Creating backend virtual environment and installing dependencies...
    python -m venv backend\.venv
    backend\.venv\Scripts\python.exe -m pip install -q -r backend\requirements.txt
)

echo [3/4] Checking frontend...
if not exist "web\node_modules" (
    echo Installing frontend dependencies...
    pushd web
    call npm install
    popd
)

echo [4/4] Launching backend and frontend...
start "DeckMind backend" cmd /k "backend\.venv\Scripts\python.exe -m uvicorn backend.app.main:app --reload --port 8000"
start "DeckMind web" cmd /k "cd web && npm run dev"

timeout /t 4 /nobreak >nul
start "" "http://localhost:5173"

echo.
echo Backend:  http://127.0.0.1:8000
echo Frontend: http://localhost:5173
echo (Close the two new windows to stop the backend and frontend. The database keeps running in Docker; stop it with "docker compose down".)
endlocal
