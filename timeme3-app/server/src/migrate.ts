// Applies migrations/*.sql in name order, each once, each in a transaction.
// Run with `npm run migrate`. Applied files must never be edited: add a new
// numbered file instead.
import { readdirSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { loadConfig } from './config.ts';
import { createPool, transaction, type Db } from './db.ts';

const migrationsDir = fileURLToPath(new URL('../migrations/', import.meta.url));

export async function migrate(db: Db, log: (line: string) => void = console.log): Promise<number> {
  await db.query(`create table if not exists schema_migrations (
    name text primary key,
    applied_at timestamptz not null default now()
  )`);
  const applied = new Set(
    (await db.query<{ name: string }>('select name from schema_migrations')).rows.map((row) => row.name),
  );
  const files = readdirSync(migrationsDir).filter((file) => file.endsWith('.sql')).sort();
  let count = 0;
  for (const file of files) {
    if (applied.has(file)) continue;
    const sql = readFileSync(join(migrationsDir, file), 'utf8');
    await transaction(db, async (client) => {
      await client.query(sql);
      await client.query('insert into schema_migrations (name) values ($1)', [file]);
    });
    log(`applied ${file}`);
    count++;
  }
  return count;
}

if (process.argv[1] && fileURLToPath(import.meta.url) === process.argv[1]) {
  const db = createPool(loadConfig().databaseUrl);
  try {
    const count = await migrate(db);
    console.log(count === 0 ? 'database is up to date' : `${count} migration(s) applied`);
  } finally {
    await db.end();
  }
}
