#!/usr/bin/env bash
# One-time TimeMe setup on the itecony VPS. Needs root:
#   sudo bash vps-root-setup.sh
# Adds only new things and is safe to re-run:
#   1. Postgres: login role "timeme" and databases "timeme" + "timeme_test".
#   2. /home/deploy/apps/TimeMe/shared/.env with the database URL and a
#      token-signing secret (kept if it already exists).
#   3. nginx site api-v1-timeme.itecony.net -> 127.0.0.1:4300, then reload.
#   4. Let's Encrypt certificate for that one domain (certbot --nginx).
# It does not modify other apps' databases, nginx sites or certificates.
set -euo pipefail

DOMAIN=api-v1-timeme.itecony.net
ROOT=/home/deploy/apps/TimeMe
ENV_FILE=$ROOT/shared/.env
SITE=/etc/nginx/sites-available/$DOMAIN
HERE=$(cd "$(dirname "$0")" && pwd)

[ "$(id -u)" = 0 ] || { echo "Run with sudo."; exit 1; }
[ -d "$ROOT" ] || { echo "$ROOT is missing."; exit 1; }
cd / # so "sudo -u postgres" doesn't warn about root's home directory

psql_admin() { sudo -u postgres psql -v ON_ERROR_STOP=1 -qAt "$@"; }

echo "== 1. Postgres"
if [ -f "$ENV_FILE" ]; then
  DB_PASSWORD=$(sed -n 's#^DATABASE_URL=postgres://timeme:\([^@]*\)@.*#\1#p' "$ENV_FILE")
  [ -n "$DB_PASSWORD" ] || { echo "Could not read the database password from $ENV_FILE"; exit 1; }
else
  DB_PASSWORD=$(openssl rand -hex 24)
fi
if [ "$(psql_admin -c "select 1 from pg_roles where rolname = 'timeme'")" = 1 ]; then
  echo "role timeme exists; setting its password to the one in .env"
  echo "alter role timeme with login password :'pw'" | psql_admin -v pw="$DB_PASSWORD"
else
  echo "create role timeme with login password :'pw'" | psql_admin -v pw="$DB_PASSWORD"
  echo "created role timeme"
fi
for db in timeme timeme_test; do
  if [ "$(psql_admin -c "select 1 from pg_database where datname = '$db'")" = 1 ]; then
    echo "database $db exists"
  else
    psql_admin -c "create database $db owner timeme"
    psql_admin -c "revoke all on database $db from public"
    echo "created database $db"
  fi
done

echo "== 2. Settings file"
install -d -o deploy -g deploy -m 700 "$ROOT/shared"
if [ -f "$ENV_FILE" ]; then
  echo "$ENV_FILE exists; left as is"
else
  umask 077
  cat > "$ENV_FILE" <<EOF
# TimeMe API settings. Readable by deploy only. Never commit this file.
HOST=127.0.0.1
PORT=4300
DATABASE_URL=postgres://timeme:$DB_PASSWORD@127.0.0.1:5432/timeme
JWT_SECRET=$(openssl rand -base64 48 | tr -d '\n')
CORS_ORIGINS=https://timeme.itecony.net

# Email for verification and password-reset codes. Until SMTP_HOST is set,
# sign-up skips verification and password reset is unavailable.
# SMTP_HOST=
# SMTP_PORT=587
# SMTP_SECURE=false
# SMTP_USER=
# SMTP_PASSWORD=
# MAIL_FROM=TimeMe <no-reply@itecony.net>

# Firebase service account for server-side weather alerts.
# FCM_PROJECT_ID=
# FCM_CLIENT_EMAIL=
# FCM_PRIVATE_KEY="-----BEGIN PRIVATE KEY-----\n...\n-----END PRIVATE KEY-----\n"
EOF
  chown deploy:deploy "$ENV_FILE"
  chmod 600 "$ENV_FILE"
  echo "wrote $ENV_FILE"
fi

echo "== 3. nginx"
if [ -e "$SITE" ]; then
  echo "$SITE exists; left as is"
else
  install -m 644 "$HERE/nginx-$DOMAIN.conf" "$SITE"
  echo "installed $SITE"
fi
ln -sfn "$SITE" "/etc/nginx/sites-enabled/$DOMAIN"
if ! nginx -t; then
  echo "nginx config test failed; removing the TimeMe site so other sites are unaffected"
  rm -f "/etc/nginx/sites-enabled/$DOMAIN"
  exit 1
fi
systemctl reload nginx
echo "nginx reloaded"

echo "== 4. HTTPS certificate"
certbot --nginx -d "$DOMAIN" --redirect --keep-until-expiring --non-interactive
nginx -t && systemctl reload nginx

echo
echo "Done. Postgres role/databases, $ENV_FILE, nginx site and certificate are in place."
