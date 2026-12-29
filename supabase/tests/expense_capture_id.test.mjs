// Checks that a captured expense cannot be stored twice, on a throwaway Postgres.
// Run it like group_access_rls.test.mjs.
import { as, check, db, denied, finish, id, migrateUntil, migration } from './rls_harness.mjs';

const TARGET = '20261230_expense_capture_id.sql';
await migrateUntil(TARGET);

// Alice and Mia share HOME. Eve is a stranger.
const ALICE = id(1), EVE = id(3), MIA = id(5), HOME = id(100), CAPTURE = id(900), OTHER = id(901);

await db.exec(`
  INSERT INTO auth.users (id, email, email_confirmed_at) VALUES
    ('${ALICE}', 'a@x.it', now()), ('${EVE}', 'e@x.it', now()), ('${MIA}', 'm@x.it', now());
  INSERT INTO groups (id, name, created_by) VALUES ('${HOME}', 'Casa', '${ALICE}');
  INSERT INTO group_members (group_id, user_id, role) VALUES
    ('${HOME}', '${ALICE}', 'admin'), ('${HOME}', '${MIA}', 'member') ON CONFLICT DO NOTHING;
  INSERT INTO expenses (id, user_id, amount) VALUES (1, '${ALICE}', 10), (2, '${ALICE}', 20);
  SELECT setval('expenses_id_seq', 100);
`);
let r;
const sql = migration(TARGET);
await db.exec(sql);
await db.exec(sql); // safe to run twice

const keep = { keep: true };
const personal = (uid, capture) => `INSERT INTO expenses (user_id, amount, description, type, capture_id)
  VALUES ('${uid}', 5, 'x', 'altro', ${capture ? `'${capture}'` : 'NULL'}) RETURNING id`;
const shared = (uid, capture) => `INSERT INTO expenses
  (user_id, amount, description, type, group_id, paid_by, split_type, capture_id)
  VALUES ('${uid}', 10, 'x', 'altro', '${HOME}', '${uid}', 'equal', '${capture}') RETURNING id`;

console.log('\n# Existing expenses and installed versions');
r = await db.query('SELECT count(*)::int AS n FROM expenses WHERE capture_id IS NULL'); check('untouched', r.rows[0].n === 2, r);
r = await as(ALICE, personal(ALICE), keep); check('one without a key', r.n === 1, r);
r = await as(ALICE, personal(ALICE), keep); check('and another', r.n === 1, r);

console.log('\n# Captured');
r = await as(ALICE, personal(ALICE, CAPTURE), keep); check('the first time', r.n === 1, r);
r = await as(ALICE, personal(ALICE, CAPTURE), keep); check('not twice', /duplicate key/.test(r.error), r);
r = await as(ALICE, `SELECT id FROM expenses WHERE capture_id = '${CAPTURE}'`); check('found by its key', r.n === 1, r);
r = await as(EVE, `SELECT id FROM expenses WHERE capture_id = '${CAPTURE}'`); check('not by a stranger', r.n === 0, r);
r = await as(EVE, shared(EVE, OTHER)); check('a stranger cannot write in the group', r.n === 0 && !!r.error, r);
r = await as(MIA, shared(ALICE, OTHER)); check('nor a member as someone else', denied(r), r);

console.log('\n# Shares');
r = await as(ALICE, shared(ALICE, OTHER), keep); check('expense of the group', r.n === 1, r);
const expense = r.rows?.[0]?.id;
r = await as(ALICE, `INSERT INTO expense_splits (expense_id, user_id, amount, is_paid) VALUES
  (${expense}, '${ALICE}', 5, true), (${expense}, '${MIA}', 5, false)`, keep); check('both at once', r.n === 2, r);
r = await as(MIA, `DELETE FROM expenses WHERE capture_id = '${OTHER}'`); check('only its owner undoes it', r.n === 0 || denied(r), r);
r = await as(ALICE, `DELETE FROM expenses WHERE capture_id = '${OTHER}'`, keep); check('undone', r.n === 1, r);
r = await db.query('SELECT count(*)::int AS n FROM expense_splits'); check('its shares went with it', r.rows[0].n === 0, r);

finish();
