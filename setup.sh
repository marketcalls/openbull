#!/usr/bin/env bash
# OpenBull local setup: Postgres + Redis via Docker, backend via uv, frontend via npm.
# Requirements: git, docker, uv (https://docs.astral.sh/uv/), Python 3.12+, Node 20+, npm.
set -euo pipefail

REPO_URL="https://github.com/marketcalls/openbull.git"
DIR="openbull"

need() { command -v "$1" >/dev/null 2>&1 || { echo "Missing required tool: $1"; exit 1; }; }
for t in git docker uv node npm python3; do need "$t"; done

# 1. Get the code (skip if already inside the repo)
if [ ! -f pyproject.toml ] || ! grep -q "openbull" pyproject.toml 2>/dev/null; then
  [ -d "$DIR" ] || git clone "$REPO_URL" "$DIR"
  cd "$DIR"
fi

# 2. Postgres and Redis containers (reuse if they already exist)
start_container() {
  local name="$1"; shift
  if docker ps -a --format '{{.Names}}' | grep -qx "$name"; then
    docker start "$name" >/dev/null
  else
    docker run -d --name "$name" "$@" >/dev/null
  fi
}
start_container ob-pg -e POSTGRES_PASSWORD=123456 -e POSTGRES_DB=openbull -p 5432:5432 postgres:16
start_container ob-redis -p 6379:6379 redis:7

echo "Waiting for Postgres..."
for _ in $(seq 1 30); do
  docker exec ob-pg pg_isready -U postgres >/dev/null 2>&1 && break
  sleep 1
done

# 3. .env with freshly generated secrets (only if .env does not exist)
if [ ! -f .env ]; then
  cp .env.example .env
  KEY=$(python3 -c "import secrets; print(secrets.token_hex(32))")
  PEPPER=$(python3 -c "import secrets; print(secrets.token_hex(32))")
  sed -i.bak -E "s|^APP_SECRET_KEY[[:space:]]*=.*|APP_SECRET_KEY = \"${KEY}\"|; s|^ENCRYPTION_PEPPER[[:space:]]*=.*|ENCRYPTION_PEPPER = \"${PEPPER}\"|" .env
  rm -f .env.bak
  echo "Created .env with new APP_SECRET_KEY and ENCRYPTION_PEPPER."
else
  echo ".env already exists, leaving it unchanged."
fi

# 4. Backend deps and database migrations
uv sync
uv run migrate_all.py

# 5. Frontend deps
(cd frontend && npm install)

# 6. Run backend and frontend together; Ctrl+C stops both
cleanup() { kill "${BACK_PID:-}" "${FRONT_PID:-}" 2>/dev/null || true; }
trap cleanup EXIT INT TERM

uv run uvicorn backend.main:app --host 127.0.0.1 --port 8000 --reload &
BACK_PID=$!
(cd frontend && npm run dev) &
FRONT_PID=$!

echo
echo "OpenBull is starting:"
echo "  App:        http://127.0.0.1:5173   (create the admin account at /setup)"
echo "  Backend:    http://127.0.0.1:8000"
echo "  WebSocket:  ws://127.0.0.1:8765"
echo "Then add broker credentials at /broker/config and use the Sandbox toggle for simulated trading."
wait
