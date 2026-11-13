#!/bin/bash

BACKEND_PORT=8000
FRONTEND_PORT=5173
START_MONITORING=${START_MONITORING:-false}

port_is_listening() {
    local port="$1"
    ss -ltn "sport = :${port}" 2>/dev/null | tail -n +2 | grep -q .
}

command_exists() {
    command -v "$1" >/dev/null 2>&1
}

http_is_responding() {
    local url="$1"
    curl -fsS --max-time 3 "${url}" >/dev/null 2>&1
}

echo "🚀 Starting database via Docker..."
docker compose up db -d

if [[ "${START_MONITORING}" == "true" ]]; then
    echo "📈 Starting Prometheus/Grafana via Docker..."
    docker compose --profile monitoring up -d postgres-exporter prometheus grafana
else
    echo "ℹ️ Skipping Prometheus/Grafana. Set START_MONITORING=true to start them."
fi

echo "🐍 Starting Python Backend (FastAPI)..."
if http_is_responding "http://localhost:${BACKEND_PORT}/health"; then
    echo "ℹ️ Backend already responding on port ${BACKEND_PORT}; reusing the existing process."
elif port_is_listening "${BACKEND_PORT}"; then
    echo "⚠️ Port ${BACKEND_PORT} is already in use, but the UrbanBank health check did not respond quickly."
    echo "   Stop the process using that port or wait for it to become healthy before rerunning."
    exit 1
else
    (cd Backend && source ../.venv/bin/activate && uvicorn main:app --reload --host 0.0.0.0 --port "${BACKEND_PORT}" < /dev/null) &
    BACKEND_PID=$!
fi

echo "⚛️ Starting React/Vite Frontend..."
if http_is_responding "http://localhost:${FRONTEND_PORT}/"; then
    echo "ℹ️ Frontend already responding on port ${FRONTEND_PORT}; reusing it."
elif port_is_listening "${FRONTEND_PORT}"; then
    echo "ℹ️ Frontend port ${FRONTEND_PORT} is already in use; Vite will not be started again."
    echo "   If the page hangs, stop that process and rerun this script."
else
    (cd Frontend && npm run dev -- --host 0.0.0.0 --port "${FRONTEND_PORT}" < /dev/null) &
    FRONTEND_PID=$!
fi

# Clean up background processes when you press Ctrl+C
cleanup() {
    echo ""
    echo "🛑 Stopping local servers..."
    if [[ -n "${BACKEND_PID:-}" ]]; then
        kill "$BACKEND_PID" 2>/dev/null
    fi
    if [[ -n "${FRONTEND_PID:-}" ]]; then
        kill "$FRONTEND_PID" 2>/dev/null
    fi
    echo "🛑 Stopping database container..."
    docker compose stop db
    if [[ "${START_MONITORING}" == "true" ]]; then
        echo "🛑 Stopping monitoring containers..."
        docker compose stop postgres-exporter prometheus grafana
    fi
    echo "👋 All stopped. Goodbye!"
    exit
}

# Trap Ctrl+C (SIGINT) and run the cleanup function
trap cleanup SIGINT SIGTERM

echo "--------------------------------------------------------"
echo "✅ Local development services are running!"
echo "   - Frontend: http://localhost:${FRONTEND_PORT}"
echo "   - Backend:  http://localhost:${BACKEND_PORT}"
echo "   - Database: localhost:5432"
if [[ "${START_MONITORING}" == "true" ]]; then
    echo "   - Prometheus: http://localhost:9090"
    echo "   - Grafana: http://localhost:3001"
fi
echo ""
echo "Press Ctrl+C at any time to carefully shut down everything."
echo "--------------------------------------------------------"

# Keep the script running to catch the Ctrl+C
wait
