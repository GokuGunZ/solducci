// Throwaway in-memory Postgres for the rule tests. It never connects to Supabase.
import { createRequire } from 'node:module';
import { readFileSync, readdirSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const require = createRequire(join(process.cwd(), 'x.js'));
const load = (name) => import(pathToFileURL(require.resolve(name)));
const { PGlite } = await load('@electric-sql/pglite');
const { uuid_ossp } = await load('@electric-sql/pglite/contrib/uuid_ossp');

const dir = join(dirname(fileURLToPath(import.meta.url)), '..', 'migrations');
// One-off moves of real legacy rows: nothing to do on an empty database.
const DATA_ONLY = /^(202501130[1-4]|20250119)_/;

export const db = new PGlite({ extensions: { uuid_ossp } });
// The parts of Supabase the migrations rely on.
await db.exec(`
  CREATE ROLE anon; CREATE ROLE authenticated; CREATE ROLE service_role BYPASSRLS;
  CREATE SCHEMA auth; CREATE SCHEMA storage;
  GRANT USAGE ON SCHEMA auth TO anon, authenticated;
  CREATE TABLE auth.users (id uuid PRIMARY KEY, email text, email_confirmed_at timestamptz,
    raw_user_meta_data jsonb DEFAULT '{}', raw_app_meta_data jsonb DEFAULT '{}',
    encrypted_password text, phone text UNIQUE, email_change text, phone_change text,
    confirmation_token text, recovery_token text, email_change_token_current text,
    email_change_token_new text, phone_change_token text, deleted_at timestamptz);
  CREATE UNIQUE INDEX ON auth.users (email);
  CREATE TABLE auth.sessions (id serial PRIMARY KEY, user_id uuid REFERENCES auth.users ON DELETE CASCADE);
  CREATE TABLE auth.identities (LIKE auth.sessions INCLUDING ALL);
  CREATE TABLE auth.mfa_factors (LIKE auth.sessions INCLUDING ALL);
  CREATE TABLE auth.one_time_tokens (LIKE auth.sessions INCLUDING ALL);
  CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS
    $$ SELECT nullif(current_setting('request.uid', true), '')::uuid $$;
  CREATE FUNCTION auth.jwt() RETURNS jsonb LANGUAGE sql STABLE AS
    $$ SELECT nullif(current_setting('request.jwt', true), '')::jsonb $$;
  CREATE FUNCTION auth.role() RETURNS text LANGUAGE sql STABLE AS $$ SELECT current_user::text $$;
  CREATE TABLE storage.buckets (id text PRIMARY KEY, name text, public boolean,
    file_size_limit bigint, allowed_mime_types text[]);
  CREATE TABLE storage.objects (id uuid PRIMARY KEY, bucket_id text, name text, owner_id text,
    UNIQUE (bucket_id, name));
  ALTER TABLE storage.objects ENABLE ROW LEVEL SECURITY;
  GRANT USAGE ON SCHEMA storage TO anon, authenticated;
  GRANT ALL ON storage.objects TO anon, authenticated;
  CREATE FUNCTION storage.foldername(name text) RETURNS text[] LANGUAGE sql AS
    $$ SELECT string_to_array(name, '/') $$;
  CREATE PUBLICATION supabase_realtime;
  ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON TABLES TO anon, authenticated, service_role;
  ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON FUNCTIONS TO anon, authenticated, service_role;
  -- Created by hand before migrations existed.
  CREATE TABLE expenses (id serial PRIMARY KEY, user_id text, amount numeric, description text,
    money_flow text, date timestamptz DEFAULT now(), type text, created_at timestamptz DEFAULT now());
`);

// Applies every migration numbered before target.
export async function migrateUntil(target) {
  const files = readdirSync(dir).filter((f) => f.endsWith('.sql')).sort();
  // A few files are numbered before the one that creates their tables, so whatever
  // fails is rolled back and tried again after the next file that succeeds.
  const skipped = files.filter((f) => DATA_ONLY.test(f));
  let waiting = files.filter((f) => f < target && !DATA_ONLY.test(f));
  while (waiting.length) {
    const errors = [];
    let applied = null;
    for (const f of waiting) {
      try { await db.exec(`BEGIN;\n${readFileSync(join(dir, f), 'utf8')}\n;COMMIT;`); applied = f; break; }
      catch (e) { await db.exec('ROLLBACK'); errors.push(`${f}: ${e.message}`); }
    }
    if (!applied) { console.error(`Migrations failed:\n${errors.join('\n')}`); process.exit(1); }
    if (errors.length) console.log(`(${applied} had to go before ${errors.length} earlier file)`);
    waiting = waiting.filter((f) => f !== applied);
  }
  console.log(`Earlier migrations applied; data-only skipped: ${skipped.length}`);
}

export const migration = (name) => readFileSync(join(dir, name), 'utf8');

// Runs as a client would, then undoes everything unless keep is set.
export async function as(uid, sql, { keep = false, role = uid ? 'authenticated' : 'anon', jwt = null } = {}) {
  await db.exec('BEGIN');
  try {
    await db.query(`SELECT set_config('request.uid', $1, true)`, [uid ?? '']);
    await db.query(`SELECT set_config('request.jwt', $1, true)`, [jwt ? JSON.stringify(jwt) : '']);
    await db.exec(`SET LOCAL ROLE ${role}`);
    const r = await db.query(sql);
    await db.exec(keep ? 'COMMIT' : 'ROLLBACK');
    return { rows: r.rows, n: r.affectedRows || r.rows.length };
  } catch (e) { await db.exec('ROLLBACK'); return { error: e.message, n: 0 }; }
}

let failed = 0;
export function check(name, ok, detail) {
  if (!ok) failed++;
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${name}${ok ? '' : ' -> ' + JSON.stringify(detail)}`);
}
export const denied = (r) => /row-level security|permission denied/.test(r.error ?? '');

export const id = (n) => `00000000-0000-0000-0000-${String(n).padStart(12, '0')}`;

export function finish() {
  console.log(`\n${failed ? failed + ' FAILED' : 'All passed'}`);
  process.exit(failed ? 1 : 0);
}
