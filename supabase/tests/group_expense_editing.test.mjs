// Checks who can edit the expenses of a group on a throwaway Postgres.
// Run it like group_access_rls.test.mjs.
import { as, check, db, denied, finish, id, migrateUntil, migration } from './rls_harness.mjs';

const TARGET = '20261226_group_expense_editing.sql';
await migrateUntil(TARGET);

// Alice and Mia share HOME. Bob left it. Eve is a stranger. Mia also has SIDE with Carl.
const ALICE = id(1), BOB = id(2), EVE = id(3), CARL = id(4), MIA = id(5);
const HOME = id(100), SIDE = id(101);

await db.exec(`
  INSERT INTO auth.users (id, email, email_confirmed_at) VALUES
    ('${ALICE}', 'a@x.it', now()), ('${BOB}', 'b@x.it', now()), ('${EVE}', 'e@x.it', now()),
    ('${CARL}', 'c@x.it', now()), ('${MIA}', 'm@x.it', now());
  INSERT INTO groups (id, name, created_by) VALUES ('${HOME}', 'Casa', '${ALICE}'), ('${SIDE}', 'Altro', '${MIA}');
  INSERT INTO group_members (group_id, user_id, role) VALUES
    ('${HOME}', '${ALICE}', 'admin'), ('${HOME}', '${BOB}', 'member'), ('${HOME}', '${MIA}', 'member'),
    ('${SIDE}', '${MIA}', 'admin'), ('${SIDE}', '${CARL}', 'member')
    ON CONFLICT DO NOTHING;
  INSERT INTO expenses (id, user_id, amount, group_id, paid_by, split_type) VALUES
    (1, '${ALICE}', 10, '${HOME}', '${ALICE}', 'equal'), (2, '${ALICE}', 20, NULL, NULL, NULL),
    (3, '${BOB}', 30, '${HOME}', '${BOB}', 'equal'), (4, NULL, 40, '${HOME}', '${ALICE}', 'equal');
  SELECT setval('expenses_id_seq', 100);
  DELETE FROM group_members WHERE user_id = '${BOB}';
`);
let r;
const refused = (x) => x.n === 0 || denied(x);

console.log('\n# Before');
r = await as(MIA, `UPDATE expenses SET amount = 11 WHERE id = 1`); check('a member could not edit the expense of another', refused(r), r);

const sql = migration(TARGET);
await db.exec(sql);
await db.exec(sql); // safe to run twice

console.log('\n# After: members edit');
for (const [n, what] of [[1, 'of another member'], [3, 'of a former member'], [4, 'without an owner']]) {
  r = await as(MIA, `UPDATE expenses SET amount = 11, description = 'x' WHERE id = ${n}`); check(`expense ${what}`, r.n === 1, r);
}
r = await as(MIA, `UPDATE expenses SET amount = 12, user_id = '${ALICE}', group_id = '${HOME}', paid_by = '${ALICE}' WHERE id = 1`); check('the app resends owner, group and payer', r.n === 1, r);
r = await as(MIA, `UPDATE expenses SET paid_by = '${MIA}' WHERE id = 1`); check('change of payer to a member', r.n === 1, r);
r = await as(ALICE, `UPDATE expenses SET group_id = NULL WHERE id = 1`); check('the owner makes it personal', r.n === 1, r);
r = await as(ALICE, `UPDATE expenses SET group_id = '${HOME}' WHERE id = 2`); check('the owner shares a personal one', r.n === 1, r);
r = await as(ALICE, `UPDATE expenses SET amount = 21 WHERE id = 2`); check('the owner edits a personal one', r.n === 1, r);
r = await as(BOB, `UPDATE expenses SET group_id = NULL WHERE id = 3`); check('a former member takes back their own', r.n === 1, r);

console.log('\n# After: still refused');
r = await as(MIA, `UPDATE expenses SET user_id = '${MIA}', group_id = NULL WHERE id = 1`); check('member takes the expense of another', refused(r), r);
r = await as(MIA, `UPDATE expenses SET user_id = '${MIA}' WHERE id = 1`); check('member becomes its owner', refused(r), r);
r = await as(MIA, `UPDATE expenses SET user_id = '${MIA}' WHERE id = 4`); check('member becomes owner of one without', refused(r), r);
r = await as(MIA, `UPDATE expenses SET group_id = '${SIDE}', paid_by = '${MIA}' WHERE id = 1`); check('member moves it to another group', refused(r), r);
r = await as(ALICE, `UPDATE expenses SET user_id = '${MIA}' WHERE id = 1`); check('owner hands it to someone else', refused(r), r);
r = await as(MIA, `UPDATE expenses SET paid_by = '${EVE}' WHERE id = 1`); check('payer outside the group', refused(r), r);
r = await as(MIA, `DELETE FROM expenses WHERE id = 1`); check('member deletes the expense of another', refused(r), r);
r = await as(MIA, `UPDATE expenses SET amount = 1 WHERE id = 2`); check('member edits a personal expense', refused(r), r);
r = await as(EVE, `UPDATE expenses SET amount = 1`); check('stranger edits', refused(r), r);
r = await as(BOB, `UPDATE expenses SET amount = 1 WHERE id = 1`); check('former member edits', refused(r), r);

finish();
