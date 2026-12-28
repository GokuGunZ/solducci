// Checks the tag link and expense membership rules on a throwaway Postgres.
// Run it like group_access_rls.test.mjs.
import { as, check, db, denied, finish, id, migrateUntil, migration } from './rls_harness.mjs';

const TARGET = '20261218_tag_links_and_expense_members_rls.sql';
await migrateUntil(TARGET);

// Alice and Mia share HOME. Eve is a stranger. Bob left HOME. Mia also has SIDE with Carl.
const ALICE = id(1), BOB = id(2), EVE = id(3), CARL = id(4), MIA = id(5);
const HOME = id(100), SIDE = id(101);
const DOC = id(10), MDOC = id(11);                       // HOME's document, Mia's own
const TASK = id(20), TASK2 = id(21), MTASK = id(22);
const RES = id(40), RES2 = id(41), MRES = id(42);
// ATAG is on the shared task and resource, PTAG is on nothing shared, MTAG is Mia's.
const ATAG = id(30), PTAG = id(31), MTAG = id(32), ETAG = id(33);

await db.exec(`
  INSERT INTO auth.users (id, email, email_confirmed_at) VALUES
    ('${ALICE}', 'a@x.it', now()), ('${BOB}', 'b@x.it', now()), ('${EVE}', 'e@x.it', now()),
    ('${CARL}', 'c@x.it', now()), ('${MIA}', 'm@x.it', now());
  INSERT INTO groups (id, name, created_by) VALUES ('${HOME}', 'Casa', '${ALICE}'), ('${SIDE}', 'Altro', '${MIA}');
  INSERT INTO group_members (group_id, user_id, role) VALUES
    ('${HOME}', '${ALICE}', 'admin'), ('${HOME}', '${MIA}', 'member'),
    ('${SIDE}', '${MIA}', 'admin'), ('${SIDE}', '${CARL}', 'member')
    ON CONFLICT DO NOTHING;
  -- Expense 4 was paid by Bob while he was a member.
  INSERT INTO expenses (id, user_id, amount, group_id, paid_by, split_type) VALUES
    (1, '${ALICE}', 10, '${HOME}', '${ALICE}', 'equal'), (2, '${ALICE}', 20, NULL, NULL, NULL),
    (4, '${ALICE}', 40, '${HOME}', '${BOB}', 'equal'), (5, '${MIA}', 50, '${HOME}', '${ALICE}', 'equal');
  SELECT setval('expenses_id_seq', 100);
  INSERT INTO expense_splits (expense_id, user_id, amount) VALUES (1, '${ALICE}', 5), (1, '${MIA}', 5), (4, '${BOB}', 40);
  INSERT INTO documents (id, user_id, group_id, title, document_type) VALUES
    ('${DOC}', NULL, '${HOME}', 'D', 'todo'), ('${MDOC}', '${MIA}', NULL, 'M', 'todo');
  INSERT INTO tasks (id, document_id, title) VALUES ('${TASK}', '${DOC}', 'T'), ('${TASK2}', '${DOC}', 'T2'), ('${MTASK}', '${MDOC}', 'M');
  INSERT INTO resource_items (id, document_id, title) VALUES ('${RES}', '${DOC}', 'R'), ('${RES2}', '${DOC}', 'R2'), ('${MRES}', '${MDOC}', 'M');
  INSERT INTO tags (id, user_id, name) VALUES
    ('${ATAG}', '${ALICE}', 'shared'), ('${PTAG}', '${ALICE}', 'private'), ('${MTAG}', '${MIA}', 'mia'), ('${ETAG}', '${EVE}', 'eve');
  INSERT INTO task_tags (task_id, tag_id) VALUES ('${TASK}', '${ATAG}');
  INSERT INTO resource_item_tags (resource_item_id, tag_id) VALUES ('${RES}', '${ATAG}');
`);

const link = (table, item, tag) => table === 'task_tags'
  ? `INSERT INTO task_tags (task_id, tag_id) VALUES ('${item}', '${tag}')`
  : `INSERT INTO resource_item_tags (resource_item_id, tag_id) VALUES ('${item}', '${tag}')`;
const shared = { task_tags: [TASK, TASK2, MTASK], resource_item_tags: [RES, RES2, MRES] };
const seePrivate = `SELECT name FROM tags WHERE id = '${PTAG}'`;
const split = (e, u) => `INSERT INTO expense_splits (expense_id, user_id, amount) VALUES (${e}, '${u}', 1)`;
const expense = (owner, g, paid) => `INSERT INTO expenses (user_id, amount, group_id, paid_by) VALUES
  (${owner ? `'${owner}'` : 'NULL'}, 9, ${g ? `'${g}'` : 'NULL'}, ${paid ? `'${paid}'` : 'NULL'}) RETURNING id`;
// Under the earlier rules each of these was accepted.
const tightened = async () => {
  const out = {};
  for (const t of Object.keys(shared)) {
    // The link is kept only long enough to see what it reveals.
    await as(MIA, link(t, shared[t][1], PTAG), { keep: true });
    out[`${t}: a linked tag of another member becomes readable`] = await as(MIA, seePrivate);
    await db.exec(`DELETE FROM ${t} WHERE tag_id = '${PTAG}'`);
  }
  out.split = await as(MIA, split(1, CARL));
  out.personalSplit = await as(ALICE, split(2, MIA));
  out.payerOutside = await as(MIA, `UPDATE expenses SET group_id = '${SIDE}' WHERE id = 5`);
  out.payer = await as(MIA, expense(MIA, HOME, CARL));
  out.payerMove = await as(ALICE, `UPDATE expenses SET paid_by = '${EVE}' WHERE id = 1`);
  out.formerPayer = await as(BOB, `UPDATE expenses SET user_id = '${BOB}', group_id = NULL`);
  return out;
};
let r;

console.log('\n# Before: these must succeed, or the test proves nothing');
for (const [name, res] of Object.entries(await tightened())) {
  check(`accepted before: ${name}`, !res.error && res.n >= 1, res);
}

const sql = migration(TARGET);
const counts = async () => JSON.stringify((await Promise.all(['expenses', 'expense_splits', 'task_tags', 'resource_item_tags', 'tags']
  .map((t) => db.query(`SELECT count(*)::int c FROM ${t}`)))).map((x) => x.rows[0].c));
const before = await counts();
await db.exec(sql);
await db.exec(sql); // safe to run twice
check('no rows changed by the migration', before === await counts());

console.log('\n# After: tags linked to shared items must belong to the caller or be visible to them');
for (const t of Object.keys(shared)) {
  r = await as(MIA, link(t, shared[t][1], PTAG)); check(`${t}: member links a tag that is not theirs nor visible`, denied(r), r);
  r = await as(MIA, link(t, shared[t][2], PTAG)); check(`${t}: same tag on their own item`, denied(r), r);
  r = await as(MIA, seePrivate); check(`${t}: the tag stays unreadable`, r.n === 0, r);
  r = await as(EVE, link(t, shared[t][0], ETAG)); check(`${t}: stranger links to a shared item`, denied(r), r);
  // An update cannot swap a visible tag for a hidden one.
  const col = t === 'task_tags' ? 'task_id' : 'resource_item_id';
  r = await as(MIA, `UPDATE ${t} SET tag_id = '${PTAG}' WHERE ${col} = '${shared[t][0]}'`); check(`${t}: update swaps in a hidden tag`, denied(r) || r.n === 0, r);
}

console.log('\n# After: split users must be members of the expense group');
r = await as(MIA, split(1, CARL)); check('split for a member of another group of the caller', denied(r), r);
r = await as(MIA, split(1, EVE)); check('split for a stranger', denied(r), r);
r = await as(ALICE, split(2, MIA)); check('split of a personal expense for someone else', denied(r), r);

console.log('\n# After: payers must be members of the expense group');
r = await as(MIA, expense(MIA, HOME, CARL)); check('payer from another group of the caller', !!r.error, r);
r = await as(MIA, expense(null, HOME, EVE)); check('stranger as payer of a shared plan expense', !!r.error, r);
r = await as(ALICE, `UPDATE expenses SET paid_by = '${EVE}' WHERE id = 1`); check('payer changed to a stranger', !!r.error, r);
r = await as(MIA, `UPDATE expenses SET group_id = '${SIDE}' WHERE id = 5`); check('expense moved to a group its payer is not in', !!r.error, r);
r = await as(BOB, `UPDATE expenses SET user_id = '${BOB}', group_id = NULL`); check('former payer cannot take over group expenses', r.n === 0 || denied(r), r);
r = await as(BOB, `UPDATE expenses SET amount = 1 WHERE id = 4`); check('former payer cannot edit group expenses', r.n === 0 || denied(r), r);

console.log('\n# After: app flows');
for (const t of Object.keys(shared)) {
  const [item, item2, own] = shared[t];
  r = await as(ALICE, link(t, item2, PTAG)); check(`${t}: link own tag to a shared item`, !r.error, r);
  r = await as(MIA, link(t, own, MTAG)); check(`${t}: link own tag to an own item`, !r.error, r);
  r = await as(MIA, link(t, item2, ATAG)); check(`${t}: link a tag of another member already on a shared item`, !r.error, r);
  r = await as(MIA, `${link(t, item2, MTAG)}, ('${item}', '${MTAG}')`); check(`${t}: link several own tags at once`, r.n === 2, r);
  const col = t === 'task_tags' ? 'task_id' : 'resource_item_id';
  r = await as(MIA, `DELETE FROM ${t} WHERE ${col} = '${item}' AND tag_id = '${ATAG}'`); check(`${t}: member removes a tag of another member`, r.n === 1, r);
  r = await as(MIA, `SELECT * FROM tags WHERE id = '${ATAG}'`); check(`${t}: member reads the tag on a shared item`, r.n === 1, r);
}
r = await as(ALICE, `INSERT INTO expense_splits (expense_id, user_id, amount) VALUES (1, '${ALICE}', 6), (1, '${MIA}', 4)`); check('splits for the members', !r.error, r);
r = await as(MIA, split(1, MIA)); check('split for oneself', !r.error, r);
r = await as(ALICE, split(2, ALICE)); check('split of a personal expense for its owner', !r.error, r);
r = await as(ALICE, expense(ALICE, HOME, MIA)); check('group expense paid by another member', r.n === 1, r);
r = await as(MIA, expense(null, HOME, MIA)); check('group expense from a shared plan, no owner', r.n === 1, r);
r = await as(ALICE, expense(ALICE, null, null)); check('personal expense', r.n === 1, r);
r = await as(MIA, expense(MIA, SIDE, CARL)); check('expense paid by a member of the other group', r.n === 1, r);
r = await as(ALICE, `UPDATE expenses SET amount = 41 WHERE id = 4`); check('expense paid by a former member stays editable', r.n === 1, r);
r = await as(ALICE, `UPDATE expenses SET amount = 11, paid_by = '${MIA}' WHERE id = 1`); check('payer changed to another member', r.n === 1, r);
r = await as(ALICE, `UPDATE expenses SET group_id = NULL WHERE id = 4`); check('expense of a former payer becomes personal', r.n === 1, r);
r = await as(MIA, `UPDATE expense_splits SET is_paid = true WHERE user_id = '${MIA}' AND expense_id = 1`); check('member marks own split as paid', r.n === 1, r);
await db.exec(`UPDATE expenses SET paid_by = '${MIA}' WHERE id = 1`);
r = await as(MIA, `UPDATE expenses SET amount = 12 WHERE id = 1`); check('member payer edits the group expense', r.n === 1, r);
r = await as(MIA, `UPDATE expenses SET amount = 12, paid_by = '${MIA}' WHERE id = 1`); check('app update resends the same payer', r.n === 1, r);

finish();
