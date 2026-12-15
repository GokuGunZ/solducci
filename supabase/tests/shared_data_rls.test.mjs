// Checks the rules on expenses, lists, tags and avatars on a throwaway Postgres.
// Run it like group_access_rls.test.mjs.
import { as, check, db, denied, finish, id, migrateUntil, migration } from './rls_harness.mjs';

const TARGET = '20261216_shared_data_rls.sql';
await migrateUntil(TARGET);

// Alice and Mia share HOME. Eve is a stranger with an account. Bob left HOME.
const ALICE = id(1), BOB = id(2), EVE = id(3), MIA = id(5);
const HOME = id(100), EVES = id(101);
const DOC = id(10), PRIV = id(11), EDOC = id(12);       // group, Alice's own, Eve's own
const TASK = id(20), PTASK = id(21), ETASK = id(22);
const TAG = id(30), PTAG = id(31), MTAG = id(32), ETAG = id(33); // TAG is on the shared task, PTAG is not
const RES = id(40), ERES = id(41), PAN = id(50), EPAN = id(51);

await db.exec(`
  INSERT INTO auth.users (id, email, email_confirmed_at) VALUES
    ('${ALICE}', 'a@x.it', now()), ('${BOB}', 'b@x.it', now()), ('${EVE}', 'e@x.it', now()), ('${MIA}', 'm@x.it', now());
  INSERT INTO groups (id, name, created_by) VALUES ('${HOME}', 'Casa', '${ALICE}'), ('${EVES}', 'Eve', '${EVE}');
  INSERT INTO group_members (group_id, user_id, role) VALUES
    ('${HOME}', '${ALICE}', 'admin'), ('${HOME}', '${MIA}', 'member'), ('${EVES}', '${EVE}', 'admin');
  INSERT INTO expenses (id, user_id, amount, group_id, paid_by, split_type) VALUES
    (1, '${ALICE}', 10, '${HOME}', '${ALICE}', 'equal'), (2, '${ALICE}', 20, NULL, NULL, NULL),
    (3, '${EVE}', 30, NULL, NULL, NULL), (4, '${BOB}', 40, '${HOME}', '${BOB}', 'equal');
  SELECT setval('expenses_id_seq', 100);
  INSERT INTO expense_splits (expense_id, user_id, amount) VALUES (1, '${ALICE}', 5), (1, '${MIA}', 5), (4, '${BOB}', 40);
  INSERT INTO documents (id, user_id, group_id, title, document_type) VALUES
    ('${DOC}', NULL, '${HOME}', 'D', 'todo'), ('${PRIV}', '${ALICE}', NULL, 'P', 'todo'), ('${EDOC}', '${EVE}', NULL, 'E', 'todo');
  INSERT INTO tasks (id, document_id, title) VALUES ('${TASK}', '${DOC}', 'T'), ('${PTASK}', '${PRIV}', 'P'), ('${ETASK}', '${EDOC}', 'E');
  INSERT INTO tags (id, user_id, name) VALUES
    ('${TAG}', '${ALICE}', 'shared'), ('${PTAG}', '${ALICE}', 'private'), ('${MTAG}', '${MIA}', 'mia'), ('${ETAG}', '${EVE}', 'eve');
  INSERT INTO task_tags (task_id, tag_id) VALUES ('${TASK}', '${TAG}');
  INSERT INTO recurrences (task_id, tag_id, hourly_frequency, daily_frequency) VALUES
    ('${TASK}', NULL, 1, 1), (NULL, '${TAG}', 1, 1), (NULL, '${PTAG}', 1, 1);
  INSERT INTO task_completions (task_id, notes) VALUES ('${TASK}', 'n');
  INSERT INTO resource_items (id, document_id, title) VALUES ('${RES}', '${DOC}', 'R'), ('${ERES}', '${EDOC}', 'ER');
  INSERT INTO resource_item_tags (resource_item_id, tag_id) VALUES ('${RES}', '${MTAG}');
  INSERT INTO resource_item_reads (resource_item_id, user_id) VALUES ('${RES}', '${ALICE}');
  INSERT INTO asterisk_items (document_id, content) VALUES ('${DOC}', 'A');
  INSERT INTO shopping_list_items (document_id, name) VALUES ('${DOC}', 'S');
  INSERT INTO pantry_items (id, document_id, name) VALUES ('${PAN}', '${DOC}', 'P'), ('${EPAN}', '${EDOC}', 'EP');
  INSERT INTO pantry_quantities (pantry_item_id, quantity) VALUES ('${PAN}', 1);
  INSERT INTO storage.objects (id, bucket_id, name, owner_id) VALUES
    ('${id(60)}', 'avatars', 'avatars/1_a.png', '${ALICE}'), ('${id(61)}', 'avatars', 'avatars/2_e.png', '${EVE}');
  CREATE POLICY "manual leftover" ON expenses FOR ALL USING (true);
  CREATE POLICY "manual avatars" ON storage.objects FOR DELETE USING (bucket_id = 'avatars');
`);

const expense = (u, g, paid) => `INSERT INTO expenses (user_id, amount, group_id, paid_by) VALUES
  (${u ? `'${u}'` : 'NULL'}, 9, ${g ? `'${g}'` : 'NULL'}, ${paid ? `'${paid}'` : 'NULL'}) RETURNING *`;
const split = (e, u) => `INSERT INTO expense_splits (expense_id, user_id, amount) VALUES (${e}, '${u}', 1)`;
const rec = (col, v) => `INSERT INTO recurrences (${col}, hourly_frequency, daily_frequency) VALUES ('${v}', 1, 1) RETURNING *`;
const TABLES = ['tags', 'recurrences', 'task_completions', 'resource_item_tags', 'resource_item_reads',
  'expenses', 'expense_splits', 'asterisk_items', 'shopping_list_items', 'resource_items', 'pantry_items', 'pantry_quantities'];
// Inserts aimed at Alice's data, and the same rows as a member would write them.
const plant = {
  asterisk_items: `INSERT INTO asterisk_items (document_id, content) VALUES ('${DOC}', 'x')`,
  shopping_list_items: `INSERT INTO shopping_list_items (document_id, name) VALUES ('${DOC}', 'x')`,
  resource_items: `INSERT INTO resource_items (document_id, title) VALUES ('${DOC}', 'x')`,
  pantry_items: `INSERT INTO pantry_items (document_id, name) VALUES ('${DOC}', 'x')`,
  pantry_quantities: `INSERT INTO pantry_quantities (pantry_item_id, quantity) VALUES ('${PAN}', 2)`,
  task_completions: `INSERT INTO task_completions (task_id) VALUES ('${TASK}')`,
  recurrences: rec('task_id', TASK),
  expense_splits: split(1, ALICE),
};
let r;

console.log('\n# Before: these must succeed, or the test proves nothing');
for (const t of ['asterisk_items', 'task_completions', 'expense_splits']) {
  r = await as(null, plant[t]); check(`anonymous writes into ${t}`, !r.error, r);
}
r = await as(null, 'DELETE FROM tags WHERE true'); check('anonymous deletes every tag', r.n === 4, r);
r = await as(EVE, `UPDATE recurrences SET daily_frequency = 9`); check('stranger edits recurrences', r.n === 3, r);
r = await as(EVE, `DELETE FROM storage.objects WHERE name LIKE '%1_a%'`); check('stranger deletes an avatar', r.n === 1, r);

// Planted under the old rules: Alice's private tag linked to Eve's resource.
r = await as(null, `INSERT INTO resource_item_tags VALUES ('${ERES}', '${PTAG}')`, { keep: true }); check('anonymous links a private tag', !r.error, r);

const counts = async () => JSON.stringify((await Promise.all(TABLES.map((t) => db.query(`SELECT count(*)::int c FROM ${t}`)))).map((x) => x.rows[0].c));
const before = await counts();
const sql = migration(TARGET);
await db.exec(sql);
await db.exec(sql); // safe to run twice
check('no rows changed by the migration', before === await counts());

console.log('\n# After: refused');
for (const t of TABLES) {
  r = await as(null, `SELECT * FROM ${t}`); check(`anonymous sees no ${t}`, r.n === 0, r);
  r = await as(null, `DELETE FROM ${t} WHERE true`); check(`anonymous deletes no ${t}`, r.n === 0, r);
}
for (const [t, q] of Object.entries(plant)) {
  r = await as(null, q); check(`anonymous writes into ${t}`, denied(r), r);
  r = await as(EVE, q); check(`stranger writes into ${t}`, denied(r), r);
}
for (const [t, n] of Object.entries({ tags: 1, recurrences: 0, task_completions: 0, resource_item_tags: 1, resource_item_reads: 0,
  expenses: 1, expense_splits: 0, asterisk_items: 0, shopping_list_items: 0, resource_items: 1, pantry_items: 1, pantry_quantities: 0 })) {
  r = await as(EVE, `SELECT * FROM ${t}`); check(`stranger sees only own ${t}`, r.n === n, r);
  r = await as(EVE, `DELETE FROM ${t} WHERE true`); check(`stranger deletes only own ${t}`, r.n === n, r);
}
r = await as(EVE, expense(EVE, HOME, EVE)); check('stranger adds an expense to the group', denied(r), r);
r = await as(EVE, expense(ALICE, null, EVE)); check('stranger adds a personal expense to someone else', denied(r), r);
r = await as(EVE, `UPDATE expenses SET group_id = '${HOME}' WHERE id = 3`); check('stranger moves an expense into the group', denied(r), r);
r = await as(MIA, `UPDATE expense_splits SET expense_id = 2 WHERE user_id = '${MIA}'`); check('member moves a split to a private expense', denied(r), r);
r = await as(MIA, split(2, ALICE)); check('member splits a private expense', denied(r), r);
for (const t of ['resource_items', 'pantry_items']) {
  r = await as(EVE, `UPDATE ${t} SET document_id = '${DOC}'`); check(`stranger moves own ${t} into the group`, denied(r), r);
}
r = await as(EVE, `INSERT INTO tags (user_id, name) VALUES ('${ALICE}', 'x')`); check('stranger creates a tag for someone else', denied(r), r);
r = await as(EVE, `UPDATE tags SET user_id = '${ALICE}'`); check('stranger gives a tag to someone else', denied(r), r);
r = await as(EVE, rec('tag_id', TAG)); check('stranger adds a tag recurrence', denied(r), r);
r = await as(EVE, `INSERT INTO resource_item_tags VALUES ('${RES}', '${ETAG}')`); check('stranger tags a shared resource', denied(r), r);
r = await as(EVE, `INSERT INTO resource_item_reads (resource_item_id, user_id) VALUES ('${ERES}', '${ALICE}')`); check('stranger marks as read for someone else', denied(r), r);
r = await as(EVE, `SELECT * FROM tags WHERE id = '${PTAG}'`); check('a planted link does not reveal a private tag', r.n === 0, r);
r = await as(EVE, `INSERT INTO task_tags VALUES ('${ETASK}', '${PTAG}')`, { keep: true });
r = await as(EVE, `SELECT t.name, r.id FROM tags t LEFT JOIN recurrences r ON r.tag_id = t.id WHERE t.id = '${PTAG}'`); check('linking a known tag id reveals nothing', r.n === 0, r);
r = await as(EVE, expense(ALICE, EVES, EVE)); check('stranger files an expense under someone else', denied(r), r);
r = await as(EVE, `INSERT INTO expenses (user_id, amount, group_id, paid_by) VALUES ('${EVE}', 9, '${EVES}', '${EVE}') RETURNING id`, { keep: true });
r = await as(EVE, split(r.rows[0].id, ALICE)); check('stranger charges a split to someone else', denied(r), r);
r = await as(MIA, `UPDATE expenses SET paid_by = '${MIA}', group_id = '${HOME}' WHERE id = 4`); check('a group expense cannot be kept on a non-member', r.n === 0 || denied(r), r);
r = await as(MIA, `SELECT * FROM tags WHERE id = '${PTAG}'`); check('member does not see private tags', r.n === 0, r);
r = await as(MIA, `SELECT * FROM recurrences`); check('member sees only recurrences of shared things', r.n === 2, r);
r = await as(MIA, `UPDATE tags SET name = 'x' WHERE id = '${TAG}'`); check('member cannot rename a tag of others', r.n === 0, r);
r = await as(BOB, split(4, BOB)); check('former member cannot change group splits', denied(r), r);
r = await as(BOB, `DELETE FROM expense_splits WHERE expense_id = 4`); check('former member cannot delete group splits', r.n === 0, r);
r = await as(BOB, `UPDATE expenses SET amount = 1 WHERE id = 4`); check('former member cannot edit group expenses', denied(r), r);
r = await as(null, `SELECT can_access_document('${DOC}')`); check('anonymous calls the new helpers', denied(r), r);
for (const [who, u] of [['anonymous', null], ['stranger', EVE]]) {
  r = await as(u, `SELECT * FROM storage.objects WHERE owner_id = '${ALICE}'`); check(`${who} cannot list avatars of others`, r.n === 0, r);
  r = await as(u, `DELETE FROM storage.objects WHERE name LIKE '%1_a%'`); check(`${who} cannot delete avatars of others`, r.n === 0, r);
  r = await as(u, `UPDATE storage.objects SET name = 'x' WHERE name LIKE '%1_a%'`); check(`${who} cannot replace avatars of others`, r.n === 0, r);
}

console.log('\n# After: app flows');
for (const [t, q] of Object.entries(plant)) { r = await as(MIA, q); check(`member writes into ${t}`, !r.error, r); }
for (const t of ['asterisk_items', 'shopping_list_items', 'pantry_items', 'pantry_quantities', 'task_completions']) {
  r = await as(MIA, `SELECT * FROM ${t}`); check(`member sees ${t}`, r.n === 1, r);
  r = await as(MIA, `DELETE FROM ${t} WHERE true`); check(`member deletes from ${t}`, r.n === 1, r);
}
r = await as(ALICE, expense(ALICE, null, null)); check('personal expense', r.n === 1, r);
r = await as(ALICE, expense(ALICE, HOME, MIA)); check('group expense paid by another member', r.n === 1, r);
r = await as(MIA, expense(null, HOME, MIA)); check('group expense from a shared plan, no owner', r.n === 1, r);
r = await as(MIA, 'SELECT * FROM expenses'); check('member sees group expenses, not private ones', r.n === 2, r);
r = await as(ALICE, 'DELETE FROM expense_splits WHERE expense_id = 1', { keep: true }); check('editing: old splits removed', r.n === 2, r);
r = await as(ALICE, `INSERT INTO expense_splits (expense_id, user_id, amount) VALUES (1, '${ALICE}', 6), (1, '${MIA}', 4)`, { keep: true }); check('editing: new splits added', !r.error, r);
r = await as(MIA, `SELECT s.* FROM expense_splits s JOIN expenses e ON e.id = s.expense_id WHERE e.group_id = '${HOME}' AND e.id = 1`); check('member sees the balance data', r.n === 2, r);
r = await as(MIA, `UPDATE expense_splits SET is_paid = true WHERE user_id = '${MIA}' AND expense_id = 1`); check('member marks own split as paid', r.n === 1, r);
r = await as(ALICE, `UPDATE expenses SET group_id = NULL WHERE id = 1`, { keep: true }); check('group expense becomes personal', r.n === 1, r);
r = await as(ALICE, 'DELETE FROM expense_splits WHERE expense_id = 1', { keep: true }); check('its splits are removed afterwards', r.n === 2, r);
r = await as(ALICE, `UPDATE expenses SET group_id = '${HOME}' WHERE id = 1`); check('personal expense becomes shared', r.n === 1, r);
r = await as(BOB, 'SELECT * FROM expenses'); check('former member still sees own expense', r.n === 1, r);

r = await as(ALICE, `INSERT INTO tags (user_id, name) VALUES ('${ALICE}', 'new') RETURNING *`); check('create a tag and read it back', r.n === 1, r);
r = await as(ALICE, `UPDATE tags SET name = 'z' WHERE id = '${TAG}'`); check('rename own tag', r.n === 1, r);
r = await as(MIA, `SELECT * FROM tags WHERE id = '${TAG}'`); check('member reads the tag on a shared task', r.n === 1, r);
r = await as(ALICE, `SELECT * FROM tags WHERE id = '${MTAG}'`); check('member reads the tag on a shared resource', r.n === 1, r);
r = await as(ALICE, rec('tag_id', PTAG)); check('recurrence on own tag', r.n === 1, r);
r = await as(MIA, `UPDATE recurrences SET daily_frequency = 2 WHERE task_id = '${TASK}'`); check('member edits a shared task recurrence', r.n === 1, r);
r = await as(MIA, `DELETE FROM recurrences WHERE task_id = '${TASK}'`); check('member removes a shared task recurrence', r.n === 1, r);
r = await as(ALICE, `DELETE FROM resource_item_tags WHERE resource_item_id = '${RES}'`, { keep: true }); check('saving a resource: tags removed', r.n === 1, r);
r = await as(ALICE, `INSERT INTO resource_item_tags VALUES ('${RES}', '${MTAG}')`, { keep: true }); check('saving a resource: tag of another member restored', !r.error, r);
const read = (u) => `INSERT INTO resource_item_reads (resource_item_id, user_id, read_at) VALUES ('${RES}', '${u}', now())
  ON CONFLICT (resource_item_id, user_id) DO UPDATE SET read_at = excluded.read_at`;
for (const [n, u] of [['first time', MIA], ['again', ALICE]]) { r = await as(u, read(u)); check(`mark as read, ${n}`, !r.error, r); }
r = await as(ALICE, `DELETE FROM resource_item_reads WHERE user_id = '${ALICE}'`); check('mark as unread', r.n === 1, r);
// What Storage runs for an upload with upsert, under a new name.
r = await as(MIA, `INSERT INTO storage.objects (id, bucket_id, name, owner_id) VALUES ('${id(62)}', 'avatars', 'avatars/3_m.png', '${MIA}')
  ON CONFLICT (bucket_id, name) DO UPDATE SET owner_id = excluded.owner_id RETURNING *`); check('upload an avatar', r.n === 1, r);
r = await as(EVE, `INSERT INTO storage.objects (id, bucket_id, name, owner_id) VALUES ('${id(63)}', 'avatars', 'avatars/1_a.png', '${EVE}')
  ON CONFLICT (bucket_id, name) DO UPDATE SET owner_id = excluded.owner_id`); check('an upload cannot overwrite the avatar of someone else', denied(r), r);

r = await as(ALICE, split(1, MIA)); check('split charged to another member', !r.error, r);
r = await as(MIA, `UPDATE expenses SET amount = 11 WHERE id = 1`); check('payer cannot edit what they did not pay', r.n === 0, r);
r = await as(ALICE, `UPDATE expenses SET amount = 11, paid_by = '${MIA}' WHERE id = 1`); check('owner edits a group expense', r.n === 1, r);
r = await as(null, `SELECT * FROM storage.objects`); check('manual avatar policy removed', r.n === 0, r);
r = await as(EVE, `DELETE FROM storage.objects WHERE owner_id = '${ALICE}'`); check('manual avatar policy cannot delete others', r.n === 0, r);
r = await as(EVE, `SELECT user_can_access_document('${ALICE}', '${DOC}')`); check('helper about other users is not callable', denied(r), r);

finish();
