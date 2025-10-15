#!/usr/bin/env bash
set -euo pipefail

# start.sh - Simple local runner for the frontend and backend
# - runs npm install (or npm ci), then npm start for the frontend on PORT=3002
# - runs ./API.bin from the BE/ directory with the provided flags
# - writes logs to ./logs and traps SIGINT/SIGTERM to clean up

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LOG_DIR="$ROOT_DIR/logs"
mkdir -p "$LOG_DIR"

echo "Root: $ROOT_DIR"

cleanup() {
  echo "Stopping processes..."
  if [ -n "${FRONTEND_PID-}" ] && kill -0 "$FRONTEND_PID" 2>/dev/null; then
    kill "$FRONTEND_PID" 2>/dev/null || true
  fi
  if [ -n "${BE_PID-}" ] && kill -0 "$BE_PID" 2>/dev/null; then
    kill "$BE_PID" 2>/dev/null || true
  fi
  wait 2>/dev/null || true
  echo "Stopped." 
}

trap cleanup INT TERM

# --- Frontend ---
echo "Starting frontend (install + start/build)..."
if [ ! -d "$ROOT_DIR/frontend" ]; then
  echo "Error: frontend directory not found at $ROOT_DIR/frontend" >&2
  exit 2
fi
cd "$ROOT_DIR/frontend"

# Prefer a reproducible install when a lockfile exists
if [ -f package-lock.json ] || [ -f pnpm-lock.yaml ]; then
  npm ci
else
  npm install
fi

# allow running in dev mode if first arg is --dev or env DEV=true
DEV_MODE=0
if [ "${1-}" = "--dev" ] || [ "${DEV-}" = "true" ] || [ "${DEV-}" = "1" ]; then
  DEV_MODE=1
fi

export PORT=3002

if [ "$DEV_MODE" -eq 1 ]; then
  echo "Running frontend in dev mode (npm run dev)"
  npm run dev > "$LOG_DIR/frontend.log" 2>&1 &
  FRONTEND_PID=$!
else
  # build then start
  if grep -q '"build"' package.json 2>/dev/null; then
    echo "Building frontend (npm run build). Logs: $LOG_DIR/build.log"
    npm run build > "$LOG_DIR/build.log" 2>&1 || {
      echo "Frontend build failed. Check $LOG_DIR/build.log" >&2
      exit 5
    }
  fi
  npm start > "$LOG_DIR/frontend.log" 2>&1 &
  FRONTEND_PID=$!
fi

echo "Frontend started (PID $FRONTEND_PID). Logs: $LOG_DIR/frontend.log"

# Wait for the frontend to start responding before starting backend
wait_for_url() {
  local url="$1"
  local timeout=${2:-60}
  local interval=1
  local waited=0
  echo "Waiting up to ${timeout}s for $url to respond..."
  while [ $waited -lt $timeout ]; do
    if curl -sSf --max-time 2 "$url" >/dev/null 2>&1; then
      echo "$url is responding"
      return 0
    fi
    sleep $interval
    waited=$((waited + interval))
  done
  return 1
}

if ! wait_for_url "http://localhost:3002" 60; then
  echo "Warning: frontend did not respond on http://localhost:3002 after 60s. Check $LOG_DIR/frontend.log" >&2
fi

# --- Backend ---
echo "Starting backend (BE/API.bin)..."
if [ ! -d "$ROOT_DIR/BE" ]; then
  echo "Error: BE directory not found at $ROOT_DIR/BE" >&2
  kill "$FRONTEND_PID" 2>/dev/null || true
  exit 3
fi
cd "$ROOT_DIR/BE"

if [ ! -f ./API.bin ]; then
  echo "Error: API.bin not found in $ROOT_DIR/BE" >&2
  kill "$FRONTEND_PID" 2>/dev/null || true
  exit 4
fi

if [ ! -x ./API.bin ]; then
  chmod +x ./API.bin || true
fi

./API.bin --fe "http://localhost:3002" --be 8000 > "$LOG_DIR/be.log" 2>&1 &
BE_PID=$!
echo "Backend started (PID $BE_PID). Logs: $LOG_DIR/be.log"

echo "Both services started. Press Ctrl+C to stop."

# Wait for any child process to exit; keep script alive so trap can clean up
wait
