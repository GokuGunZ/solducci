// Checks who can send and read feedback, on a throwaway Postgres.
// Run it like group_access_rls.test.mjs.
import { as, check, db, denied, finish, id, migrateUntil, migration } from './rls_harness.mjs';

const TARGET = '20261231_app_feedback.sql';
await migrateUntil(TARGET);

const ALICE = id(1), MIA = id(2), TESTER = id(9), ONE = id(900), TWO = id(901);
await db.exec(`
  INSERT INTO auth.users (id, email, email_confirmed_at) VALUES
    ('${ALICE}', 'a@x.it', now()), ('${MIA}', 'm@x.it', now()), ('${TESTER}', 'test@te.st', now());
  INSERT INTO profiles (id, email, nickname) VALUES ('${ALICE}', 'a@x.it', 'Alice')
    ON CONFLICT (id) DO UPDATE SET nickname = 'Alice';
`);
const sql = migration(TARGET);
await db.exec(sql);
await db.exec(sql); // safe to run twice

const keep = { keep: true };
const send = (key, message = 'Non va', kind = 'problem', context = '{"path":"/home"}') =>
  `INSERT INTO app_feedback (id, kind, message, context) VALUES ('${key}', '${kind}', '${message}', '${context}')`;
let r;

console.log('\n# Sending');
r = await as(ALICE, send(ONE), keep); check('anyone signed in', r.n === 1, r);
r = await as(ALICE, send(ONE), keep); check('not twice', /duplicate key/.test(r.error), r);
r = await as(null, send(TWO)); check('not without signing in', denied(r), r);
r = await as(ALICE, `INSERT INTO app_feedback (id, user_id, kind, message) VALUES ('${TWO}', '${MIA}', 'idea', 'x')`);
check('not as someone else', denied(r), r);
r = await as(ALICE, `INSERT INTO app_feedback (id, sender, kind, message) VALUES ('${TWO}', 'Mia', 'idea', 'x')`);
check('nor signing as someone else', denied(r), r);
r = await as(ALICE, send(TWO, '   ')); check('not empty', /check constraint/.test(r.error), r);
r = await as(ALICE, send(TWO, 'x'.repeat(4001))); check('not endless', /check constraint/.test(r.error), r);
r = await as(ALICE, send(TWO, 'x', 'spam')); check('not of an unknown kind', /check constraint/.test(r.error), r);
r = await as(ALICE, send(TWO, 'x', 'idea', JSON.stringify({ a: 'x'.repeat(16000) }))); check('nor with endless details', /check constraint/.test(r.error), r);

console.log('\n# Reading');
r = await as(TESTER, 'SELECT sender, message, context FROM app_feedback');
check('the test account', r.n === 1 && r.rows[0].message === 'Non va', r);
check('knows who sent it', /^Alice · a@x\.it$/.test(r.rows?.[0]?.sender), r);
r = await as(ALICE, 'SELECT * FROM app_feedback'); check('not the sender', r.n === 0, r);
r = await as(MIA, 'SELECT * FROM app_feedback'); check('nor anyone else', r.n === 0, r);
r = await as(null, 'SELECT * FROM app_feedback'); check('nor without signing in', denied(r), r);
r = await as(TESTER, 'SELECT can_read_app_feedback() AS ok'); check('the board is for the test account', r.rows[0].ok === true, r);
r = await as(ALICE, 'SELECT can_read_app_feedback() AS ok'); check('and nobody else', r.rows[0].ok === false, r);
r = await as(null, 'SELECT can_read_app_feedback()'); check('never without signing in', denied(r), r);
r = await as(ALICE, 'SELECT can_read_app_feedback() AS ok', { jwt: { email: 'test@te.st' } });
check('not even claiming its address', r.rows[0].ok === false, r);

console.log('\n# The list of readers');
r = await as(ALICE, `INSERT INTO app_feedback_readers VALUES ('${ALICE}')`); check('nobody adds themselves', denied(r), r);
r = await as(TESTER, 'SELECT * FROM app_feedback_readers'); check('nobody reads it', denied(r), r);

console.log('\n# Marking');
r = await as(ALICE, 'UPDATE app_feedback SET resolved = true'); check('not by others', r.n === 0, r);
r = await as(TESTER, `UPDATE app_feedback SET message = 'x'`); check('the text cannot change', denied(r), r);
r = await as(TESTER, 'DELETE FROM app_feedback'); check('nor be deleted', denied(r), r);
r = await as(TESTER, `UPDATE app_feedback SET resolved = true WHERE id = '${ONE}'`, keep); check('by the test account', r.n === 1, r);

await db.query('DELETE FROM auth.users WHERE id = $1', [ALICE]);
r = await db.query('SELECT count(*)::int AS n FROM app_feedback'); check('gone with the account', r.rows[0].n === 0, r);

finish();
