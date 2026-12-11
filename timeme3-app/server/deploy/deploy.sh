#!/usr/bin/env bash
# Deploys the TimeMe API on the itecony VPS. Run as `deploy` (no sudo):
#   bash /home/deploy/apps/TimeMe/repo/timeme3-app/server/deploy/deploy.sh
# Pulls from Itecony/TimeMe, installs dependencies, migrates the database and
# reloads the pm2 process. Touches only /home/deploy/apps/TimeMe and the
# timeme-api entry in pm2.
set -euo pipefail

ROOT=/home/deploy/apps/TimeMe
SERVER=$ROOT/repo/timeme3-app/server
export TIMEME_ENV_FILE=$ROOT/shared/.env

[ -f "$TIMEME_ENV_FILE" ] || { echo "Missing $TIMEME_ENV_FILE (run vps-root-setup.sh first)"; exit 1; }
mkdir -p "$ROOT/logs"

echo "== pull"
git -C "$ROOT/repo" pull --ff-only
git -C "$ROOT/repo" log --oneline -1

echo "== install"
cd "$SERVER"
npm ci --omit=dev --no-audit --no-fund

echo "== migrate"
node src/migrate.ts

echo "== restart"
pm2 startOrReload deploy/ecosystem.config.cjs --update-env
pm2 save

echo "== health"
for attempt in 1 2 3 4 5 6 7 8 9 10; do
  if curl -fsS http://127.0.0.1:4300/v1/health; then echo; exit 0; fi
  sleep 1
done
echo "API did not become healthy; see $ROOT/logs/api.err.log"
exit 1
