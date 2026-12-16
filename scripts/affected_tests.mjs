// Runs only the tests that can have changed outcome since the last run: those that
// failed, and those that import, even indirectly, a file modified since then.
//   node scripts/affected_tests.mjs              run them
//   node scripts/affected_tests.mjs --list       only print them
//   node scripts/affected_tests.mjs --all        full suite: the new starting point
//   node scripts/affected_tests.mjs --base REF   compare with REF instead of the last run
// Without a previous run it compares with the point where the branch left origin/test.
// Flutter: $E2E_FLUTTER, or the one in the PATH.
import { spawnSync } from 'node:child_process';
import { copyFileSync, existsSync, mkdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { dirname, join, posix, relative, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = dirname(dirname(fileURLToPath(import.meta.url)));
const win = process.platform === 'win32';
const args = process.argv.slice(2);
const folder = join(root, 'build/affected_tests');
const stateFile = join(folder, 'state.json');
const baseAt = args.indexOf('--base');

function git(command, env) {
  const result = spawnSync('git', command, { cwd: root, encoding: 'utf8', env: { ...process.env, ...env }, maxBuffer: 1e8 });
  if (result.status !== 0) throw new Error(`git ${command.join(' ')}: ${result.stderr}`);
  return result.stdout.trim();
}

/** The working folder as it is now, new files included, without touching the real index. */
function snapshot() {
  mkdirSync(folder, { recursive: true });
  const index = join(folder, 'index');
  copyFileSync(resolve(root, git(['rev-parse', '--git-path', 'index'])), index);
  git(['add', '--all'], { GIT_INDEX_FILE: index });
  const tree = git(['write-tree'], { GIT_INDEX_FILE: index });
  rmSync(index);
  return tree;
}

/** Test files reaching any of the changed ones through import, export and part. */
function reachedBy(changed) {
  const files = git(['ls-files', '--cached', '--others', '--exclude-standard', 'lib', 'test'])
    .split('\n').filter((file) => file.endsWith('.dart') && existsSync(join(root, file)));
  const name = readFileSync(join(root, 'pubspec.yaml'), 'utf8').match(/^name:\s*(\S+)/m)[1];
  const users = new Map();
  for (const file of files) {
    const source = readFileSync(join(root, file), 'utf8');
    for (const [directive] of source.matchAll(/^\s*(?:import|export|part)\s[^;]*;/gm)) {
      for (const [, uri] of directive.matchAll(/['"]([^'"]+\.dart)['"]/g)) {
        if (/^(dart|package):/.test(uri) && !uri.startsWith(`package:${name}/`)) continue;
        const target = uri.startsWith('package:')
          ? `lib/${uri.slice(`package:${name}/`.length)}`
          : posix.normalize(posix.join(posix.dirname(file), uri));
        if (!users.has(target)) users.set(target, []);
        users.get(target).push(file);
      }
    }
  }
  const reached = new Set(changed);
  for (const file of reached) for (const user of users.get(file) ?? []) reached.add(user);
  return [...reached].filter((file) => file.endsWith('_test.dart') && existsSync(join(root, file)));
}

const previous = existsSync(stateFile) ? JSON.parse(readFileSync(stateFile, 'utf8')) : null;
const base = baseAt >= 0 ? args[baseAt + 1] : previous?.tree ?? git(['merge-base', 'HEAD', 'origin/test']);
const now = snapshot();
const changed = git(['diff', '--name-only', '--no-renames', base, now]).split('\n').filter(Boolean);
// What is not Dart code can change the outcome of any test
const shared = changed.filter((file) => /^(pubspec\.(yaml|lock)|assets\/|dart_test\.yaml|test\/(?!.*\.dart$))/.test(file));
const all = args.includes('--all') || shared.length > 0;
// { file: [names of the failed tests] }
const known = previous?.failed ?? {};
const failedBefore = Object.keys(known).filter((file) => existsSync(join(root, file)));
const tests = [...new Set([...reachedBy(changed), ...failedBefore])].sort();

console.log(`${changed.length} files changed since ${baseAt >= 0 || !previous ? base.slice(0, 12) : 'the last run'}, ` +
  `${failedBefore.length} test files failed before`);
if (shared.length && !args.includes('--all')) console.log(`full suite needed: ${shared.join(', ')} changed`);
if (changed.some((file) => file.startsWith('android/'))) {
  console.log('native code changed: Dart tests do not see it, see e2e/README.md');
}
if (args.includes('--list')) {
  console.log(all ? 'all tests' : tests.join('\n') || 'no tests');
  process.exit(0);
}
if (!all && !tests.length) {
  console.log('no tests to run');
  process.exit(0);
}

const report = join(folder, 'report.json');
rmSync(report, { force: true });
const flutter = process.env.E2E_FLUTTER || 'flutter';
console.log(`running ${all ? 'the full suite' : `${tests.length} test files`} with ${flutter}`);
const command = [...(win ? ['cmd', '/c'] : []), flutter, 'test', '--reporter', 'silent',
  '--file-reporter', `json:${relative(root, report).replaceAll('\\', '/')}`, ...(all ? [] : tests)];
const result = spawnSync(command[0], command.slice(1), { cwd: root, encoding: 'utf8', maxBuffer: 1e9 });
const events = existsSync(report)
  ? readFileSync(report, 'utf8').split('\n').filter(Boolean).map((line) => JSON.parse(line)) : [];
if (!events.some((event) => event.type === 'done')) {
  console.error((result.stdout + result.stderr).split('\n').slice(-30).join('\n'));
  console.error('The run did not finish: nothing recorded.');
  process.exit(2);
}

const suites = new Map(), started = new Map(), messages = new Map();
const failed = {}, fresh = [];
let passed = 0, broken = 0;
for (const event of events) {
  if (event.type === 'suite') suites.set(event.suite.id, relative(root, event.suite.path).replaceAll('\\', '/'));
  if (event.type === 'testStart') started.set(event.test.id, event.test);
  if (event.type === 'error' && !messages.has(event.testID)) messages.set(event.testID, event.error);
  if (event.type !== 'testDone') continue;
  if (event.result === 'success') { if (!event.hidden) passed++; continue; }
  const test = started.get(event.testID), file = suites.get(test.suiteID);
  broken++;
  (failed[file] ??= []).push(test.name);
  if (!known[file]?.includes(test.name)) {
    const message = (messages.get(event.testID) ?? '').trim().split('\n').slice(0, 3).join('\n     ');
    fresh.push(`FAIL ${file} · ${test.name}\n     ${message}`);
  }
}
// Details only for what is new: the rest has been seen already
console.log(fresh.slice(0, 10).join('\n'));
if (fresh.length > 10) console.log(`... and ${fresh.length - 10} more, in ${relative(root, report)}`);
if (broken > fresh.length) {
  console.log(`failed before too: ${broken - fresh.length} in ${failedBefore.filter((file) => failed[file]).join(', ')}`);
}
writeFileSync(stateFile, JSON.stringify({ tree: now, failed }));
console.log(`${passed} passed, ${broken} failed (${fresh.length} new)`);
process.exit(broken || result.status ? 1 : 0);
