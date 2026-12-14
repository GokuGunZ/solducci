// Checks the group access rules on a throwaway in-memory Postgres.
// It never connects to Supabase. From a folder outside the repository:
//   npm install @electric-sql/pglite
//   node <repo>/supabase/tests/group_access_rls.test.mjs
import { createRequire } from 'node:module';
import { readFileSync, readdirSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const require = createRequire(join(process.cwd(), 'x.js'));
const load = (name) => import(pathToFileURL(require.resolve(name)));
const { PGlite } = await load('@electric-sql/pglite');
const { uuid_ossp } = await load('@electric-sql/pglite/contrib/uuid_ossp');

const dir = join(dirname(fileURLToPath(import.meta.url)), '..', 'migrations');
const TARGET = '20261215_group_access_rls.sql';
// One-off moves of real legacy rows: nothing to do on an empty database.
const DATA_ONLY = /^(202501130[1-4]|20250119)_/;

const db = new PGlite({ extensions: { uuid_ossp } });
// The parts of Supabase the migrations rely on.
await db.exec(`
  CREATE ROLE anon; CREATE ROLE authenticated; CREATE ROLE service_role BYPASSRLS;
  CREATE SCHEMA auth; CREATE SCHEMA storage;
  GRANT USAGE ON SCHEMA auth TO anon, authenticated;
  CREATE TABLE auth.users (id uuid PRIMARY KEY, email text, email_confirmed_at timestamptz,
    raw_user_meta_data jsonb DEFAULT '{}');
  CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS
    $$ SELECT nullif(current_setting('request.uid', true), '')::uuid $$;
  CREATE FUNCTION auth.role() RETURNS text LANGUAGE sql STABLE AS $$ SELECT current_user::text $$;
  CREATE TABLE storage.buckets (id text PRIMARY KEY, name text, public boolean,
    file_size_limit bigint, allowed_mime_types text[]);
  CREATE TABLE storage.objects (id uuid, bucket_id text, name text, owner uuid);
  CREATE FUNCTION storage.foldername(name text) RETURNS text[] LANGUAGE sql AS
    $$ SELECT string_to_array(name, '/') $$;
  CREATE PUBLICATION supabase_realtime;
  ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON TABLES TO anon, authenticated, service_role;
  ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON FUNCTIONS TO anon, authenticated, service_role;
  -- Created by hand before migrations existed.
  CREATE TABLE expenses (id serial PRIMARY KEY, user_id text, amount numeric, description text,
    money_flow text, date timestamptz DEFAULT now(), type text, created_at timestamptz DEFAULT now());
`);

const files = readdirSync(dir).filter((f) => f.endsWith('.sql')).sort();
// A few files are numbered before the one that creates their tables, so whatever
// fails is rolled back and tried again after the next file that succeeds.
const skipped = files.filter((f) => DATA_ONLY.test(f));
let waiting = files.filter((f) => f < TARGET && !DATA_ONLY.test(f));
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

const id = (n) => `00000000-0000-0000-0000-${String(n).padStart(12, '0')}`;
const ALICE = id(1), BOB = id(2), EVE = id(3), CARL = id(4), MIA = id(5);
const HOME = id(100), OTHER = id(101);
const mail = { [ALICE]: 'alice@x.it', [BOB]: 'bob@x.it', [EVE]: 'eve@x.it', [CARL]: 'carl@x.it', [MIA]: 'mia@x.it' };

// Runs as a client would, then undoes everything unless keep is set.
async function as(uid, sql, { keep = false, role = uid ? 'authenticated' : 'anon' } = {}) {
  await db.exec('BEGIN');
  try {
    await db.query(`SELECT set_config('request.uid', $1, true)`, [uid ?? '']);
    await db.exec(`SET LOCAL ROLE ${role}`);
    const r = await db.query(sql);
    await db.exec(keep ? 'COMMIT' : 'ROLLBACK');
    return { rows: r.rows, n: r.affectedRows || r.rows.length };
  } catch (e) { await db.exec('ROLLBACK'); return { error: e.message, n: 0 }; }
}
let failed = 0;
function check(name, ok, detail) {
  if (!ok) failed++;
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${name}${ok ? '' : ' -> ' + JSON.stringify(detail)}`);
}
const denied = (r) => /row-level security|permission denied/.test(r.error ?? '');

for (const u of Object.keys(mail)) {
  await db.query('INSERT INTO auth.users (id, email, email_confirmed_at) VALUES ($1, $2, now())', [u, mail[u]]);
}
await db.exec(`
  INSERT INTO groups (id, name, created_by) VALUES ('${HOME}', 'Casa', '${ALICE}'), ('${OTHER}', 'Altro', '${CARL}');
  INSERT INTO group_members (group_id, user_id, role) VALUES
    ('${HOME}', '${ALICE}', 'admin'), ('${HOME}', '${MIA}', 'member'), ('${OTHER}', '${CARL}', 'admin');
  INSERT INTO expenses (user_id, amount, group_id, paid_by) VALUES ('${ALICE}', 10, '${HOME}', '${ALICE}');
  -- A leftover permissive policy, as if added by hand from the dashboard.
  CREATE POLICY "manual leftover" ON groups FOR SELECT USING (true);
`);

const join_ = (g, u, role = 'member') =>
  `INSERT INTO group_members (group_id, user_id, role) VALUES ('${g}', '${u}', '${role}')`;
const invite = (g, from, to, extra = ['', '']) =>
  `INSERT INTO group_invites (group_id, inviter_id, invitee_email${extra[0]}) VALUES ('${g}', '${from}', '${to}'${extra[1]}) RETURNING *`;

// The same attacks must succeed before the migration, or the test proves nothing.
console.log('\n# Before');
let r0;
check('stranger joins a group', !(await as(EVE, join_(HOME, EVE, 'admin'))).error);
check('anonymous adds a member', !(await as(null, join_(HOME, EVE))).error);
check('anonymous reads profiles', (await as(null, 'SELECT * FROM profiles')).n === 5);
// Planted before the fix: an invite from someone who is not in the group.
check('stranger plants an invite', !(await as(EVE, invite(HOME, EVE, mail[EVE]), { keep: true })).error);
// Same, but rewritten so that it seems to come from a real member.
r0 = await as(EVE, invite(HOME, EVE, mail[EVE]), { keep: true });
r0 = await as(EVE, `UPDATE group_invites SET inviter_id = '${ALICE}', invitee_id = '${EVE}' WHERE id = '${r0.rows[0].id}'`, { keep: true });
check('stranger forges the sender of an invite', r0.n === 1, r0);
const stale = await as(MIA, `UPDATE group_invites SET status = 'rejected', invitee_id = '${MIA}' WHERE invitee_email = '${mail[EVE]}'`);
check('answering an invite had no effect', stale.n === 0, stale);

const before = await db.query(`SELECT (SELECT count(*) FROM group_members) m, (SELECT count(*) FROM group_invites) i, (SELECT count(*) FROM profiles) p`);
const sql = readFileSync(join(dir, TARGET), 'utf8');
await db.exec(sql);
await db.exec(sql); // safe to run twice
const after = await db.query(`SELECT (SELECT count(*) FROM group_members) m, (SELECT count(*) FROM group_invites) i, (SELECT count(*) FROM profiles) p`);

console.log('\n# After: refused');
check('no rows changed by the migration', JSON.stringify(before.rows) === JSON.stringify(after.rows));
let r;
for (const t of ['profiles', 'groups', 'group_members', 'group_invites']) {
  r = await as(null, `SELECT * FROM ${t}`); check(`anonymous sees no ${t}`, r.n === 0, r);
}
r = await as(null, join_(HOME, EVE)); check('anonymous adds a member', denied(r), r);
for (const role of ['member', 'admin']) {
  r = await as(EVE, join_(HOME, EVE, role)); check(`stranger joins as ${role}, planted invites included`, denied(r), r);
}
r = await as(EVE, 'SELECT * FROM groups'); check('stranger sees no groups', r.n === 0, r);
r = await as(EVE, 'SELECT * FROM group_members'); check('stranger sees no members', r.n === 0, r);
r = await as(EVE, 'SELECT * FROM profiles'); check('stranger sees only self', r.n === 1, r);
r = await as(EVE, 'SELECT * FROM expenses'); check('stranger sees no expenses', r.n === 0, r);
r = await as(EVE, invite(HOME, EVE, mail[EVE])); check('stranger invites self', denied(r), r);
r = await as(EVE, invite(HOME, ALICE, mail[EVE])); check('stranger invites as a member', denied(r), r);
r = await as(ALICE, join_(HOME, BOB)); check('member adds someone without consent', denied(r), r);
r = await as(MIA, `UPDATE group_members SET role = 'admin' WHERE user_id = '${MIA}'`); check('member promotes self', r.n === 0, r);
r = await as(MIA, `UPDATE groups SET created_by = '${MIA}' WHERE id = '${HOME}'`); check('member takes over the group', r.n === 0, r);
r = await as(ALICE, `UPDATE groups SET created_by = '${MIA}' WHERE id = '${HOME}'`); check('creator hands the group over', denied(r), r);
for (const f of [`calculate_group_debts('${HOME}')`, `get_user_groups('${ALICE}')`, `create_default_wallets_for_user('${ALICE}')`]) {
  for (const u of [null, EVE]) { r = await as(u, `SELECT * FROM ${f}`); check(`${u ? 'stranger' : 'anonymous'} calls ${f.split('(')[0]}`, denied(r), r); }
}
r = await as(null, 'SELECT * FROM my_pending_invites()'); check('anonymous calls the new helpers', denied(r), r);

console.log('\n# After: app flows');
const NEW = id(200);
r = await as(BOB, `INSERT INTO groups (id, name, created_by) VALUES ('${NEW}', 'Nuovo', '${BOB}') RETURNING *`, { keep: true });
check('create a group and read it back', r.n === 1, r);
r = await as(BOB, join_(NEW, BOB, 'admin'), { keep: true }); check('creator joins as admin', !r.error, r);
r = await as(BOB, `UPDATE groups SET name = 'N2' WHERE id = '${NEW}'`); check('creator renames the group', r.n === 1, r);
r = await as(BOB, `DELETE FROM groups WHERE id = '${NEW}'`); check('creator deletes the group', r.n === 1, r);
r = await as(MIA, `SELECT id FROM profiles WHERE email = '${mail[ALICE]}'`); check('"already a member" check still works', r.n === 1, r);
r = await as(ALICE, invite(HOME, ALICE, mail[BOB]), { keep: true }); check('member invites and reads it back', r.n === 1, r);
const inv = r.rows?.[0]?.id;
r = await as(MIA, `SELECT * FROM group_invites WHERE id = '${inv}'`); check('another member sees the pending invite', r.n === 1, r);
r = await as(BOB, `SELECT * FROM group_invites WHERE invitee_email = '${mail[BOB]}' AND status = 'pending'`); check('invitee sees the invite', r.n === 1, r);
r = await as(BOB, `SELECT name FROM groups WHERE id = '${HOME}'`); check('invitee sees the group name', r.n === 1, r);
r = await as(BOB, `SELECT nickname FROM profiles WHERE id = '${ALICE}'`); check('invitee sees the sender', r.n === 1, r);
r = await as(BOB, 'SELECT * FROM expenses'); check('invitee sees no expenses yet', r.n === 0, r);
r = await as(BOB, `SELECT * FROM group_members WHERE group_id = '${HOME}'`); check('invitee sees no members yet', r.n === 0, r);
r = await as(BOB, join_(HOME, BOB, 'admin')); check('invitee cannot join as admin', denied(r), r);
r = await as(BOB, join_(OTHER, BOB)); check('invite does not open other groups', denied(r), r);
r = await as(EVE, join_(HOME, EVE)); check('invite is not valid for someone else', denied(r), r);
for (const set of [`group_id = '${OTHER}'`, `invitee_email = 'eve@x.it'`, `expires_at = now() + interval '9 years'`]) {
  for (const u of [ALICE, BOB]) { r = await as(u, `UPDATE group_invites SET ${set} WHERE id = '${inv}'`); check(`${u === ALICE ? 'sender' : 'invitee'} cannot change ${set.split(' ')[0]}`, denied(r), r); }
}
// profiles.email is editable, so it must not be what opens the door.
await db.query(`DELETE FROM profiles WHERE id = $1`, [CARL]);
r = await as(EVE, `UPDATE profiles SET email = 'carl@x.it' WHERE id = '${EVE}'`, { keep: true });
await as(ALICE, invite(HOME, ALICE, 'carl@x.it'), { keep: true });
r = await as(EVE, join_(HOME, EVE)); check('editing the profile email opens nothing', denied(r), r);

const answer = (s, i = inv) => `UPDATE group_invites SET status = '${s}', invitee_id = '${BOB}', responded_at = now() WHERE id = '${i}'`;
await db.exec(`UPDATE group_invites SET expires_at = now() - interval '1 day' WHERE id = '${inv}'`);
r = await as(BOB, join_(HOME, BOB)); check('expired invite does not open the group', denied(r), r);
r = await as(BOB, answer('rejected')); check('expired invite can be dismissed', r.n === 1, r);
await db.exec(`UPDATE group_invites SET expires_at = now() + interval '7 days' WHERE id = '${inv}'`);
await db.exec(`UPDATE auth.users SET email_confirmed_at = NULL WHERE id = '${BOB}'`);
r = await as(BOB, join_(HOME, BOB)); check('unconfirmed address opens nothing', denied(r), r);
await db.exec(`UPDATE auth.users SET email_confirmed_at = now() WHERE id = '${BOB}'`);
r = await as(BOB, answer('rejected')); check('invitee rejects', r.n === 1, r);
r = await as(BOB, join_(HOME, BOB), { keep: true }); check('invitee joins', !r.error, r);
r = await as(BOB, answer('accepted'), { keep: true }); check('invite is marked accepted', r.n === 1, r);
r = await as(BOB, answer('pending')); check('answered invite cannot be reopened', r.n === 0, r);
r = await as(BOB, `SELECT g.*, (SELECT count(*)::int FROM group_members m WHERE m.group_id = g.id) c FROM groups g WHERE id = '${HOME}'`);
check('new member sees the group and the member count', r.rows?.[0]?.c === 3, r);
r = await as(BOB, 'SELECT * FROM expenses'); check('new member sees expenses', r.n === 1, r);
r = await as(BOB, `SELECT * FROM profiles WHERE id IN ('${ALICE}', '${MIA}')`); check('new member sees the others', r.n === 2, r);
r = await as(ALICE, `DELETE FROM group_members WHERE user_id = '${BOB}'`); check('removing others is unchanged: not allowed', r.n === 0, r);
r = await as(BOB, `DELETE FROM group_members WHERE group_id = '${HOME}' AND user_id = '${BOB}'`, { keep: true }); check('member leaves', r.n === 1, r);
r = await as(BOB, join_(HOME, BOB)); check('used invite does not let them back in', denied(r), r);
r = await as(BOB, 'SELECT * FROM expenses'); check('former member sees no group expenses', r.n === 0, r);
r = await as(BOB, `UPDATE profiles SET nickname = 'Bob' WHERE id = '${BOB}'`); check('edit own profile', r.n === 1, r);
r = await as(BOB, `UPDATE profiles SET nickname = 'x' WHERE id = '${ALICE}'`); check('edit another profile', r.n === 0, r);
await db.query(`INSERT INTO auth.users (id, email, email_confirmed_at) VALUES ($1, 'new@x.it', now())`, [id(9)]);
r = await as(id(9), 'SELECT * FROM profiles'); check('sign-up still creates a profile', r.n === 1, r);

console.log(`\n${failed ? failed + ' FAILED' : 'All passed'}`);
process.exit(failed ? 1 : 0);
