// Checks that tags and group rows stay in their context on a throwaway Postgres.
// Run it like group_access_rls.test.mjs.
import { as, check, db, denied, finish, id, migrateUntil, migration } from './rls_harness.mjs';

const FIRST = '20261229_entity_contexts.sql';
await migrateUntil(FIRST);

// Alice and Mia share HOME. Eve is a stranger with her own group.
const ALICE = id(1), MIA = id(2), EVE = id(3);
const HOME = id(100), EVES = id(101);
const HDOC = id(10), ADOC = id(11), MDOC = id(12), RDOC = id(13);
const HTASK = id(20), ATASK = id(21), MTASK = id(22), RES = id(40);
const THAI = id(30), PRIV = id(31), LOST = id(32), MTHAI = id(33);

await db.exec(`
  INSERT INTO auth.users (id, email, email_confirmed_at) VALUES
    ('${ALICE}', 'a@x.it', now()), ('${MIA}', 'm@x.it', now()), ('${EVE}', 'e@x.it', now());
  INSERT INTO groups (id, name, created_by) VALUES ('${HOME}', 'Casa', '${ALICE}'), ('${EVES}', 'Altro', '${EVE}');
  INSERT INTO group_members (group_id, user_id, role) VALUES
    ('${HOME}', '${ALICE}', 'admin'), ('${HOME}', '${MIA}', 'member'), ('${EVES}', '${EVE}', 'admin') ON CONFLICT DO NOTHING;
  INSERT INTO documents (id, user_id, group_id, title, document_type) VALUES
    ('${HDOC}', NULL, '${HOME}', 'H', 'todo'), ('${ADOC}', '${ALICE}', NULL, 'A', 'todo'),
    ('${MDOC}', '${MIA}', NULL, 'M', 'todo'), ('${RDOC}', NULL, '${HOME}', 'R', 'resource_list');
  INSERT INTO tasks (id, document_id, title) VALUES ('${HTASK}', '${HDOC}', 'H'), ('${ATASK}', '${ADOC}', 'A'), ('${MTASK}', '${MDOC}', 'M');
  INSERT INTO resource_items (id, document_id, title) VALUES ('${RES}', '${RDOC}', 'R');
  INSERT INTO tags (id, user_id, name, color) VALUES
    ('${THAI}', '${ALICE}', 'Thai', 'FF0000'), ('${PRIV}', '${ALICE}', 'Privato', NULL),
    ('${LOST}', '${EVE}', 'Eve', NULL), ('${MTHAI}', '${MIA}', 'Thai', NULL);
  INSERT INTO recurrences (tag_id, daily_frequency, hourly_frequency) VALUES ('${THAI}', 1, 2);
  -- Thai is used in both contexts by both, and Eve tagged a task of Mia while tasks were open to all.
  INSERT INTO task_tags (task_id, tag_id) VALUES ('${ATASK}', '${THAI}'), ('${HTASK}', '${THAI}'), ('${HTASK}', '${MTHAI}'), ('${MTASK}', '${LOST}');
  INSERT INTO resource_item_tags (resource_item_id, tag_id) VALUES ('${RES}', '${THAI}');
`);
const one = async (sql) => Object.values((await db.query(sql)).rows[0] ?? {})[0];
const refused = (r) => r.n === 0 || denied(r) || /context/.test(r.error ?? '');
const tag = (u, g, n, more = '') => `INSERT INTO tags (user_id, group_id, name${more && ', parent_tag_id'}) VALUES ('${u}', ${g ? `'${g}'` : 'NULL'}, '${n}'${more && `, '${more}'`}) RETURNING id`;
const link = (t, g) => `INSERT INTO task_tags (task_id, tag_id) VALUES ('${t}', '${g}')`;
const foreign = {
  wallets: `INSERT INTO wallets (user_id, group_id, name, type) VALUES ('U', G, 'w', 'bank') RETURNING id`,
  incomes: `INSERT INTO incomes (user_id, group_id, amount, description, category, date) VALUES ('U', G, 1, 'd', 'altro', now()) RETURNING id`,
  canvas_nodes: `INSERT INTO canvas_nodes (user_id, group_id, type, lexorank, title) VALUES ('U', G, 'folder', 'a', 't') RETURNING id`,
  investment_portfolios: `INSERT INTO investment_portfolios (user_id, group_id, name) VALUES ('U', G, 'p') RETURNING id`,
  recurring_transactions: `INSERT INTO recurring_transactions (user_id, group_id, title, amount, category, frequency, start_date, next_due_date) VALUES ('U', G, 't', 1, 'other', 'monthly', now(), now()) RETURNING id`,
  focus_sessions: null,
};
const cols = (await db.query(`SELECT column_name c, data_type d FROM information_schema.columns WHERE table_name = 'focus_sessions'
  AND is_nullable = 'NO' AND column_default IS NULL AND column_name <> 'user_id'`)).rows;
foreign.focus_sessions = `INSERT INTO focus_sessions (user_id, group_id${cols.map((c) => ', ' + c.c).join('')}) VALUES ('U', G${cols.map((c) => c.d === 'uuid' ? ', gen_random_uuid()' : /time|date/.test(c.d) ? ', now()' : /int|num/.test(c.d) ? ', 1' : ", 'focus'").join('')}) RETURNING id`;
const row = (t, u, g) => foreign[t].replace("'U'", `'${u}'`).replace('G,', g ? `'${g}',` : 'NULL,');
let r;

console.log('\n# Before: a stranger could write into a group');
for (const t of Object.keys(foreign)) { r = await as(EVE, row(t, EVE, HOME)); check(t, r.n === 1, r); }

const first = migration(FIRST);
await db.exec(first); await db.exec(first);

console.log('\n# Rows of a group are written by its members');
for (const t of Object.keys(foreign)) {
  r = await as(EVE, row(t, EVE, HOME)); check(`${t}: stranger refused`, denied(r), r);
  r = await as(MIA, row(t, MIA, HOME)); check(`${t}: member`, r.n === 1, r);
  r = await as(MIA, row(t, MIA, null)); check(`${t}: personal`, r.n === 1, r);
}

console.log('\n# Tags of a group');
r = await as(ALICE, tag(ALICE, HOME, 'Spesa'), { keep: true }); check('member creates one and reads it back', r.n === 1, r);
const GTAG = r.rows?.[0]?.id;
r = await as(MIA, `SELECT * FROM tags WHERE id = '${GTAG}'`); check('the others see it', r.n === 1, r);
r = await as(MIA, `UPDATE tags SET name = 'Spese' WHERE id = '${GTAG}'`); check('the others edit it', r.n === 1, r);
r = await as(MIA, `DELETE FROM tags WHERE id = '${GTAG}'`); check('the others delete it', r.n === 1, r);
r = await as(MIA, link(HTASK, GTAG)); check('the others use it', !r.error, r);
r = await as(EVE, `SELECT * FROM tags WHERE id = '${GTAG}'`); check('strangers do not see it', r.n === 0, r);
r = await as(EVE, tag(EVE, HOME, 'x')); check('strangers do not create one', denied(r), r);
r = await as(MIA, tag(MIA, HOME, 'Spesa')); check('same name twice in a group', /unique/.test(r.error ?? ''), r);
r = await as(MIA, tag(MIA, null, 'Spesa')); check('same name in another context', r.n === 1, r);
r = await as(ALICE, tag(ALICE, null, 'Thai')); check('same personal name twice', /unique/.test(r.error ?? ''), r);
r = await as(ALICE, `UPDATE tags SET group_id = '${HOME}' WHERE id = '${PRIV}'`); check('a tag does not change context', refused(r), r);
r = await as(MIA, `UPDATE tags SET group_id = NULL, user_id = '${MIA}' WHERE id = '${GTAG}'`); check('a member does not take a group tag', refused(r), r);
r = await as(ALICE, tag(ALICE, HOME, 'Figlio', PRIV)); check('parent from another context', refused(r), r);
r = await as(ALICE, tag(ALICE, HOME, 'Figlio', GTAG)); check('parent from the same context', r.n === 1, r);
r = await as(MIA, `SELECT * FROM tags WHERE id = '${PRIV}'`); check('personal tags stay private', r.n === 0, r);

console.log('\n# App builds without tag groups, before the second migration');
r = await as(ALICE, `INSERT INTO tags (user_id, name) VALUES ('${ALICE}', 'Nuovo') RETURNING id`); check('create a tag', r.n === 1, r);
r = await as(ALICE, link(HTASK, PRIV)); check('personal tag on a shared task', !r.error, r);
r = await as(MIA, `SELECT * FROM tags WHERE id = '${THAI}'`); check('tag of another member on a shared task', r.n === 1, r);
r = await as(ALICE, `UPDATE tags SET name = 'P' WHERE id = '${PRIV}' AND user_id = '${ALICE}'`); check('edit an own tag', r.n === 1, r);

console.log('\n# Leaving and deleting a group');
const kept = {};
for (const t of Object.keys(foreign)) kept[t] = (await as(ALICE, row(t, ALICE, HOME), { keep: true })).rows?.[0]?.id;
await db.exec(`DELETE FROM group_members WHERE group_id = '${HOME}' AND user_id = '${ALICE}'`);
for (const t of Object.keys(foreign).filter((t) => t !== 'focus_sessions')) {
  const own = `WHERE id = '${kept[t]}'`;
  r = await as(ALICE, `SELECT id FROM ${t} ${own}`); check(`${t}: who left still reads what they wrote`, r.n === 1, r);
  r = await as(ALICE, `UPDATE ${t} SET group_id = NULL ${own}`); check(`${t}: does not take it out`, refused(r), r);
  r = await as(ALICE, `DELETE FROM ${t} ${own}`); check(`${t}: does not delete it`, refused(r), r);
}
r = await as(MIA, `UPDATE incomes SET description = 'x' WHERE id = '${kept.incomes}'`); check('members still edit it', r.n === 1, r);
r = await as(ALICE, `SELECT * FROM tags WHERE id = '${GTAG}'`); check('who made a tag and left the group no longer sees it', r.n === 0, r);
r = await as(ALICE, `DELETE FROM tags WHERE id = '${GTAG}'`); check('nor deletes it', r.n === 0, r);
await db.exec(`DELETE FROM groups WHERE id = '${HOME}'`);
check('the tags of a deleted group go with it', await one(`SELECT count(*)::int FROM tags WHERE group_id IS NOT NULL`) === 0);
check('personal ones stay', await one(`SELECT count(*)::int FROM tags`) === 4);

finish();
