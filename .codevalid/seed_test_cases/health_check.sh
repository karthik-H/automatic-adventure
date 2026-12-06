#!/usr/bin/env bash
# Health check: builds the API, starts it against a fresh SQLite database and
# expects GET /health to answer {"status":"ok"}.
set -euo pipefail
cd "$(dirname "$0")/../.."

PORT="${PORT:-3456}"
export PORT
export DATABASE_URL="file:./healthcheck.db"
export JWT_SECRET="${JWT_SECRET:-healthcheck-secret}"

rm -f prisma/healthcheck.db prisma/healthcheck.db-journal
[ -d node_modules ] || npm ci --silent
npx prisma generate >/dev/null
npx prisma migrate deploy >/dev/null
npm run build --silent

node dist/server.js > /dev/null 2>&1 &
SERVER_PID=$!
trap 'kill "$SERVER_PID" 2>/dev/null || true; rm -f prisma/healthcheck.db prisma/healthcheck.db-journal' EXIT

for _ in $(seq 1 30); do
  if BODY="$(curl -fsS "http://localhost:${PORT}/health" 2>/dev/null)"; then
    if [ "$BODY" = '{"status":"ok"}' ]; then
      echo "HEALTH_OK: $BODY"
      exit 0
    fi
    echo "HEALTH_FAIL: unexpected body $BODY"
    exit 1
  fi
  sleep 0.5
done
echo "HEALTH_FAIL: server did not answer on port ${PORT}"
exit 1
