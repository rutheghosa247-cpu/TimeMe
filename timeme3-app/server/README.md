# timeme-api

TimeMe's backend: accounts, cloud sync of trips and settings, account export and deletion, and server-side weather alerts. Node 22 + Fastify + Postgres. Endpoint reference: [docs/BACKEND_AND_APIS.md](../docs/BACKEND_AND_APIS.md).

Node runs the TypeScript files directly (type stripping, Node 22.18 or later), so there's no build step. Only erasable syntax works: no `enum`, `namespace` or constructor parameter properties. `npm run typecheck` checks types.

## Run locally

```bash
npm ci
cp .env.example .env        # then set DATABASE_URL and JWT_SECRET
npm run migrate
npm start                   # http://127.0.0.1:4300/v1/health
```

## Test

```bash
npm run typecheck
npm test
```

The end-to-end tests in `test/api.test.ts` need a Postgres database whose name ends in `_test`. **It is wiped.** Set `TEST_DATABASE_URL`, otherwise they're skipped. To use `timeme_test` on the VPS from this PC, open a tunnel first: `ssh -N -L 55432:127.0.0.1:5432 itecony-vps`. Then use `postgres://timeme:<password>@127.0.0.1:55432/timeme_test`.

## Production (itecony VPS)

| What | Where |
|---|---|
| Code | `/home/deploy/apps/TimeMe/repo` (clone of `Itecony/TimeMe`, read-only deploy key) |
| Settings | `/home/deploy/apps/TimeMe/shared/.env` (mode 600) |
| Logs | `/home/deploy/apps/TimeMe/logs/` and `pm2 logs timeme-api` |
| Process | pm2 `timeme-api`, `127.0.0.1:4300` |
| Public URL | `https://api-v1-timeme.itecony.net` (nginx + Let's Encrypt) |
| Database | Postgres 12, database `timeme`, role `timeme`; `timeme_test` for tests |

**One-time setup (needs sudo):** run `sudo bash deploy/vps-root-setup.sh`. It creates the Postgres role and databases, the `.env` file, the nginx site and the HTTPS certificate. It only adds new things and is safe to re-run.

**Each deploy (as `deploy`, no sudo):**

```bash
bash /home/deploy/apps/TimeMe/repo/timeme3-app/server/deploy/deploy.sh
```

It pulls `Itecony/TimeMe`, runs `npm ci`, applies migrations, reloads pm2 and checks `/v1/health`.

Other apps share this VPS. Don't touch anything outside `/home/deploy/apps/TimeMe` except the TimeMe entries listed above.
