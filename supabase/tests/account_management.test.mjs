// Checks email change and account deletion on a throwaway in-memory Postgres.
// Never connects to Supabase. How to run it: see group_access_rls.test.mjs.
import { as, check, db, denied, finish, id, migrateUntil, migration } from './rls_harness.mjs';

const TARGET = '20270101_account_management.sql';
await migrateUntil(TARGET);

const ANNA = id(1), BOB = id(2), CARL = id(3), EVE = id(4);
const HOME = id(100), SOLO = id(101), BOBS = id(102);
const LEFT = id(103), FULL = id(104);
const PERSONAL = id(200), SHARED = id(201);
for (const [u, m] of [[ANNA, 'anna'], [BOB, 'bob'], [CARL, 'carl'], [EVE, 'eve']]) {
  await db.query(`INSERT INTO auth.users (id, email, email_confirmed_at, encrypted_password, raw_user_meta_data)
    VALUES ($1, $2, now(), 'hash', $3)`, [u, `${m}@x.it`, JSON.stringify({ nickname: m })]);
}
await db.exec(`
  INSERT INTO auth.sessions (user_id) VALUES ('${ANNA}'), ('${BOB}');
  INSERT INTO auth.identities (user_id) VALUES ('${ANNA}'), ('${BOB}');
  INSERT INTO groups (id, name, created_by) VALUES
    ('${HOME}', 'Casa', '${ANNA}'), ('${SOLO}', 'Solo', '${ANNA}'), ('${BOBS}', 'Bob', '${BOB}'),
    ('${LEFT}', 'Left', '${CARL}'), ('${FULL}', 'Full', '${ANNA}');
  INSERT INTO group_members (group_id, user_id, role, joined_at) VALUES
    ('${HOME}', '${ANNA}', 'admin', now() - interval '9 days'),
    ('${HOME}', '${CARL}', 'member', now() - interval '1 day'),
    ('${HOME}', '${BOB}', 'member', now() - interval '5 days'),
    ('${SOLO}', '${ANNA}', 'admin', now()),
    ('${BOBS}', '${BOB}', 'admin', now()), ('${BOBS}', '${ANNA}', 'member', now()),
    ('${LEFT}', '${ANNA}', 'member', now()), ('${FULL}', '${ANNA}', 'admin', now()),
    ('${FULL}', '${CARL}', 'member', now());
  INSERT INTO group_invites (group_id, inviter_id, invitee_email) VALUES
    ('${HOME}', '${ANNA}', 'new@x.it'), ('${BOBS}', '${BOB}', 'Anna@x.it'), ('${BOBS}', '${BOB}', 'eve@x.it');
  INSERT INTO expenses (id, user_id, amount, description, group_id, paid_by) VALUES
    (1001, '${ANNA}', 10, 'personal', NULL, NULL), (1002, '${ANNA}', 30, 'shared', '${HOME}', '${ANNA}'),
    (1003, '${BOB}', 20, 'bob personal', NULL, NULL), (1004, '${ANNA}', 5, 'alone', '${SOLO}', '${ANNA}'),
    (1005, '${ANNA}', 30, 'written for bob', '${HOME}', '${BOB}'),
    (1006, '${CARL}', 8, 'carl was here', '${FULL}', '${CARL}'), (1007, '${ANNA}', 9, 'anna alone', '${FULL}', '${ANNA}');
  DELETE FROM group_members WHERE group_id = '${FULL}' AND user_id = '${CARL}';
  UPDATE groups SET image_url = 'https://x/avatars/avatars/home.png' WHERE id = '${HOME}';
  INSERT INTO storage.objects (id, bucket_id, name, owner_id) VALUES
    ('${id(500)}', 'avatars', 'avatars/old.png', '${ANNA}'), ('${id(501)}', 'avatars', 'avatars/home.png', '${ANNA}'),
    ('${id(502)}', 'avatars', 'avatars/bob.png', '${BOB}');
  INSERT INTO expense_splits (expense_id, user_id, amount) VALUES
    (1002, '${ANNA}', 10), (1002, '${BOB}', 10), (1002, '${CARL}', 10);
  INSERT INTO documents (id, user_id, group_id, title, document_type) VALUES
    ('${PERSONAL}', '${ANNA}', NULL, 'mine', 'todo'), ('${SHARED}', NULL, '${HOME}', 'ours', 'todo');
  INSERT INTO tasks (id, document_id, title, assigned_to) VALUES
    ('${id(300)}', '${PERSONAL}', 'secret', '${ANNA}'), ('${id(301)}', '${SHARED}', 'dishes', '${ANNA}');
  INSERT INTO tags (id, user_id, name) VALUES ('${id(400)}', '${ANNA}', 'private'), ('${id(401)}', '${ANNA}', 'used');
  INSERT INTO tags (user_id, group_id, name) SELECT '${ANNA}', id, 'of the group' FROM groups WHERE id IN (SELECT group_id FROM group_members WHERE user_id = '${BOB}') LIMIT 1;
  INSERT INTO task_tags (task_id, tag_id) VALUES ('${id(300)}', '${id(400)}'), ('${id(301)}', '${id(401)}');
  INSERT INTO app_feedback (id, user_id, kind, message) VALUES
    ('${id(600)}', '${ANNA}', 'idea', 'from anna'), ('${id(601)}', '${BOB}', 'idea', 'from bob');
  INSERT INTO app_feedback_readers (user_id) VALUES ('${ANNA}'), ('${BOB}');
`);

const sql = migration(TARGET);
await db.exec(sql);
await db.exec(sql); // safe to run twice

const one = async (q) => Object.values((await db.query(q)).rows[0] ?? {})[0];
const count = async (q) => Number(await one(`SELECT count(*) FROM ${q}`));
const now = () => Math.floor(Date.now() / 1000);
const fresh = { amr: [{ method: 'password', timestamp: now() }] };
const remove = (uid, options) => as(uid, 'SELECT public.delete_my_account()', options);

console.log('\n# Email');
await db.exec(`UPDATE auth.users SET email = 'carl2@x.it' WHERE id = '${CARL}'`);
check('profile follows the new address', (await one(`SELECT email FROM profiles WHERE id = '${CARL}'`)) === 'carl2@x.it');
await db.exec(`UPDATE profiles SET email = 'taken@x.it' WHERE id = '${EVE}'`);
await db.exec(`UPDATE auth.users SET email = 'taken@x.it' WHERE id = '${CARL}'`);
check('a clash in profiles does not block the account', (await one(`SELECT email FROM auth.users WHERE id = '${CARL}'`)) === 'taken@x.it');

console.log('\n# Deletion: refused');
let r = await remove(null, { jwt: fresh });
check('anonymous', denied(r), r);
for (const [name, jwt] of [
  ['no sign-in time', {}],
  ['old sign-in', { amr: [{ method: 'password', timestamp: now() - 3600 }] }],
]) {
  r = await remove(ANNA, { jwt }); check(name, /recent_sign_in_required/.test(r.error), r);
}
check('nothing was touched', (await count(`expenses WHERE user_id = '${ANNA}'`)) === 5);

console.log('\n# Deletion: done');
r = await remove(ANNA, { jwt: fresh, keep: true });
check('accepted, and only pictures no longer shown are to remove', JSON.stringify(r.rows?.[0]) === '{"delete_my_account":["avatars/old.png"]}', r);
check('group of someone else left empty is gone', (await count(`groups WHERE id = '${LEFT}'`)) === 0);
check('someone who left keeps their expense, ours goes',
  (await one(`SELECT string_agg(id::text, ',') FROM expenses WHERE group_id = '${FULL}'`)) === '1006');
check('shared expense and all its shares stay', (await count('expense_splits WHERE expense_id = 1002')) === 3);
check('payer still known', (await one('SELECT paid_by FROM expenses WHERE id = 1002')) === ANNA);
check('personal expense gone', (await count('expenses WHERE id = 1001')) === 0);
check('group goes to the longest member, as admin',
  (await one(`SELECT created_by FROM groups WHERE id = '${HOME}'`)) === BOB
  && (await one(`SELECT role FROM group_members WHERE group_id = '${HOME}' AND user_id = '${BOB}'`)) === 'admin');
check('group left empty is gone with its expenses',
  (await count(`groups WHERE id = '${SOLO}'`)) === 0 && (await count('expenses WHERE id = 1004')) === 0);
check('no longer a member anywhere', (await count(`group_members WHERE user_id = '${ANNA}'`)) === 0);
check('only invites of other people stay', (await count('group_invites')) === 1);
check('personal document gone, shared one stays',
  (await one('SELECT string_agg(title, \',\') FROM documents')) === 'ours');
check('shared task stays, unassigned', (await count('tasks WHERE assigned_to IS NULL')) === 1 && (await count('tasks')) === 1);
check('only the labels of a group or used on shared things stay', (await one("SELECT string_agg(name, ',' ORDER BY name) FROM tags")) === 'of the group,used');
check('no session or identity left',
  (await count(`auth.sessions WHERE user_id = '${ANNA}'`)) + (await count(`auth.identities WHERE user_id = '${ANNA}'`)) === 0);
const traces = await one(`SELECT (SELECT u::text FROM auth.users u WHERE id = '${ANNA}') || (SELECT p::text FROM profiles p WHERE id = '${ANNA}')`);
check('no name, address or password left', !/anna|hash/i.test(traces), traces);
check('feedback of the account is gone, the rest stays',
  (await one("SELECT string_agg(message, ',') FROM app_feedback")) === 'from bob'
  && (await one('SELECT string_agg(user_id::text, \',\') FROM app_feedback_readers')) === BOB);
check('Bob is untouched', (await count('expenses WHERE id = 1003')) === 1 && (await count(`auth.sessions WHERE user_id = '${BOB}'`)) === 1);

r = await as(BOB, `SELECT nickname FROM profiles WHERE id = '${ANNA}'`);
check('others see "Utente eliminato"', r.rows?.[0]?.nickname === 'Utente eliminato', r);
r = await as(BOB, `SELECT * FROM profiles WHERE id = '${EVE}'`); check('strangers stay hidden', r.n === 0, r);
r = await as(null, 'SELECT * FROM profiles'); check('anonymous still sees no profile', r.n === 0, r);
r = await as(BOB, `UPDATE groups SET name = 'Casa 2' WHERE id = '${HOME}'`); check('the heir can manage the group', r.n === 1, r);
r = await as(BOB, 'UPDATE expenses SET amount = 33 WHERE id = 1005'); check('the payer can correct what the account wrote', r.n === 1, r);
r = await as(BOB, `SELECT name FROM tags WHERE id = '${id(401)}'`); check('the label on a shared task stays readable', r.n === 1, r);
r = await as(EVE, `SELECT name FROM tags WHERE id = '${id(401)}'`); check('strangers do not read it', r.n === 0, r);
r = await as(ANNA, `UPDATE profiles SET nickname = 'Anna' WHERE id = '${ANNA}'`); check('another device cannot put the name back', r.n === 0, r);
r = await as(EVE, `UPDATE profiles SET nickname = 'Eve 2' WHERE id = '${EVE}'`); check('others still edit their profile', r.n === 1, r);
r = await as(CARL, 'SELECT * FROM expenses WHERE id = 1006'); check('Carl still sees the expense', r.n === 1, r);
r = await as(BOB, 'SELECT * FROM expenses WHERE id = 1002'); check('members still see the shared expense', r.n === 1, r);
r = await remove(ANNA, { jwt: fresh }); check('a second call does nothing', !r.error, r);
await db.query(`INSERT INTO auth.users (id, email) VALUES ('${id(9)}', 'anna@x.it')`);
check('the address can register again', (await one(`SELECT email FROM profiles WHERE id = '${id(9)}'`)) === 'anna@x.it');

// Every column that names a user must be dealt with: a new table shows up here.
const cols = await db.query(`SELECT DISTINCT c.conrelid::regclass::text t FROM pg_constraint c
  WHERE c.contype = 'f' AND c.confrelid IN ('auth.users'::regclass, 'public.profiles'::regclass)
    AND c.connamespace = 'public'::regnamespace`);
const kept = ['profiles', 'expense_splits', 'entity_relations'];
const missing = cols.rows.map((x) => x.t.replace('public.', '')).filter((t) => !kept.includes(t) && !new RegExp(`(FROM|UPDATE) public\\.${t}\\b`).test(sql));
check('no table is forgotten', missing.length === 0, missing);
finish();
