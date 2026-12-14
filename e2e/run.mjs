// Runs the end-to-end flows on a dedicated emulator, against a fake backend.
//   node e2e/run.mjs                 all flows
//   node e2e/run.mjs capture bubble  only these
//   --build   rebuild the APK first     --stop   close the emulator at the end
//   --repeat N   run N times            --setup  recreate the emulator's saved state
import { spawn, spawnSync } from 'node:child_process';
import { existsSync, mkdirSync, readdirSync, readFileSync, rmSync, statSync, writeFileSync } from 'node:fs';
import { homedir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const root = dirname(here);
const win = process.platform === 'win32';
const args = process.argv.slice(2);
const flag = (name) => args.includes(name) && !!args.splice(args.indexOf(name), 1);
const build = flag('--build'), stop = flag('--stop'), setup = flag('--setup');
const at = args.indexOf('--repeat');
const repeat = at < 0 ? 1 : Number(args.splice(at, 2)[1]);

const sdk = process.env.ANDROID_HOME || join(process.env.LOCALAPPDATA || '', 'Android', 'Sdk');
const adb = join(sdk, 'platform-tools', win ? 'adb.exe' : 'adb');
const emulator = join(sdk, 'emulator', win ? 'emulator.exe' : 'emulator');
const flutter = process.env.E2E_FLUTTER || 'flutter';
const maestro = process.env.E2E_MAESTRO || 'maestro';
const AVD = 'Solducci_E2E', SERIAL = 'emulator-5584', SNAPSHOT = 'ready';
const apk = join(root, 'build/app/outputs/flutter-apk/app-release.apk');
const out = join(root, 'build/e2e');

const started = Date.now();
const say = (text) => console.log(`[${((Date.now() - started) / 1000).toFixed(0)}s] ${text}`);
const sleep = (ms) => new Promise((done) => setTimeout(done, ms));
const run = (command, options) => spawnSync(command[0], command.slice(1), { encoding: 'utf8', ...options });
// Batch files only start through the Windows shell
const script = (file) => (win ? ['cmd', '/c', file] : [file]);
const device = (...command) => run([adb, '-s', SERIAL, ...command]).stdout?.trim() ?? '';
const fail = (text) => { console.error(text); process.exit(1); };

function buildApk() {
  say('building the APK');
  // The address is the host machine as seen from the emulator.
  const result = run([...script(flutter), 'build', 'apk', '--release', '--target-platform', 'android-x64',
    '--dart-define=SUPABASE_URL=http://10.0.2.2:54399', '--dart-define=SUPABASE_ANON_KEY=anon'],
  { cwd: root });
  // Its idle daemon holds gigabytes the emulator needs
  run([...script(join(root, 'android', win ? 'gradlew.bat' : 'gradlew')), '--stop'], { cwd: join(root, 'android') });
  if (result.status !== 0) fail((result.stdout + result.stderr).split('\n').slice(-40).join('\n'));
}

/** A virtual device of our own: the developer's ones are left alone. */
function createDevice() {
  const base = join(process.env.ANDROID_AVD_HOME || join(homedir(), '.android', 'avd'));
  const folder = join(base, `${AVD}.avd`);
  if (existsSync(folder)) return;
  mkdirSync(folder, { recursive: true });
  writeFileSync(join(base, `${AVD}.ini`), `avd.ini.encoding=UTF-8\npath=${folder}\ntarget=android-35\n`);
  writeFileSync(join(folder, 'config.ini'), Object.entries({
    'AvdId': AVD, 'avd.ini.encoding': 'UTF-8', 'abi.type': 'x86_64', 'hw.cpu.arch': 'x86_64',
    'image.sysdir.1': ['system-images', 'android-35', 'google_apis_playstore', 'x86_64', ''].join(win ? '\\' : '/'),
    'tag.id': 'google_apis_playstore', 'PlayStore.enabled': 'true', 'hw.cpu.ncore': 4, 'hw.ramSize': 2048,
    'disk.dataPartition.size': '4G', 'hw.lcd.width': 1080, 'hw.lcd.height': 2400, 'hw.lcd.density': 420,
    'hw.keyboard': 'yes', 'hw.mainKeys': 'no', 'hw.gpu.enabled': 'yes', 'hw.gpu.mode': 'auto',
  }).map(([key, value]) => `${key}=${value}`).join('\n'));
}

const online = () => device('shell', 'getprop', 'sys.boot_completed') === '1';

async function boot() {
  createDevice();
  if (online() && !setup) return say('emulator already on');
  if (online()) await shutDown();
  say(setup ? 'starting the emulator from scratch' : 'starting the emulator');
  const command = ['-avd', AVD, '-port', SERIAL.split('-')[1], '-no-boot-anim', '-no-audio', '-no-snapshot-save',
    '-no-metrics', ...(setup ? ['-no-snapshot-load'] : ['-snapshot', SNAPSHOT]),
    ...(process.env.E2E_EMULATOR_ARGS?.split(' ') ?? [])];
  spawn(emulator, command, { detached: true, stdio: 'ignore' }).unref();
  const limit = Date.now() + 300_000;
  while (!online()) {
    if (Date.now() > limit) fail('The emulator did not start.');
    await sleep(1000);
  }
  say('emulator on');
  if (!setup) return;
  await sleep(30_000); // Lets a first boot settle before it is saved
  for (const scale of ['window_animation_scale', 'transition_animation_scale', 'animator_duration_scale']) {
    device('shell', 'settings', 'put', 'global', scale, '0');
  }
  device('shell', 'settings', 'put', 'global', 'hide_error_dialogs', '1');
  device('shell', 'settings', 'put', 'secure', 'show_ime_with_hard_keyboard', '1');
  // Useless here, and they keep the machine busy for minutes after every start
  for (const name of ['gms', 'apps.youtube.music', 'youtube', 'apps.photos', 'apps.maps', 'apps.docs', 'gm',
    'apps.messaging', 'googlequicksearchbox', 'apps.wellbeing', 'calendar', 'as', 'apps.restore', 'tts']) {
    device('shell', 'pm', 'disable-user', '--user', '0', `com.google.android.${name}`);
  }
  for (const name of ['com.android.vending', 'com.android.chrome']) {
    device('shell', 'pm', 'disable-user', '--user', '0', name);
  }
  await sleep(45_000);
  say(`saved state: ${device('emu', 'avd', 'snapshot', 'save', SNAPSHOT)}`);
}

async function shutDown() {
  device('emu', 'kill');
  while (online()) await sleep(500);
  await sleep(3000);
}

/** What the failed step was looking at, as text: much cheaper to read than a screenshot. */
function textOnScreen(flow) {
  const file = readdirSync(out, { recursive: true }).map(String)
    .filter((f) => f.split(/[\\/]/).includes(flow) && f.includes('screen-hierarchy') && f.endsWith('.json')).sort().pop();
  if (!file) return '  (not recorded)';
  const found = new Set();
  const visit = (node) => {
    if (!node || typeof node !== 'object') return;
    const a = node.attributes ?? node;
    const text = a.text || a.accessibilityText || a['content-desc'] || a.hintText;
    if (typeof text === 'string' && !String(a['resource-id'] ?? '').startsWith('com.android.systemui')) {
      found.add(`  ${JSON.stringify(text).slice(0, 100)}${a.checked === 'true' ? ' [on]' : ''}`);
    }
    Object.values(node).forEach(visit);
  };
  visit(JSON.parse(readFileSync(join(out, file), 'utf8')));
  return [...found].filter((l) => !/^  "[a-zA-Z0-9]"$/.test(l)).slice(0, 40).join('\n');
}

const all = readdirSync(join(here, 'flows')).filter((f) => f.endsWith('.yaml')).map((f) => f.slice(0, -5));
const flows = args.length ? args : all;
for (const flow of flows) if (!all.includes(flow)) fail(`No flow "${flow}". Available: ${all.join(', ')}`);

if (build) buildApk();
if (!existsSync(apk)) fail('No APK: run with --build.');
const server = spawn(process.execPath, [join(here, 'fake_supabase.js')], { stdio: 'ignore' });
let failures = 0;
try {
  await boot();
  // Only what the emulator reaches through this address is the fake backend.
  const installed = device('install', '-r', apk);
  if (!installed.includes('Success')) fail(`Install failed: ${installed}`);
  say(`installed (APK of ${statSync(apk).mtime.toLocaleString()})`);
  for (let round = 1; round <= repeat; round++) {
    // One run for all: starting Maestro costs more than some flows
    rmSync(out, { recursive: true, force: true });
    mkdirSync(out, { recursive: true });
    const result = run([...script(maestro), '--udid', SERIAL, 'test', '--test-output-dir', out,
      '--format', 'junit', '--output', join(out, 'report.xml'),
      ...flows.map((flow) => join(here, 'flows', `${flow}.yaml`))],
    { env: { ...process.env, MAESTRO_CLI_NO_ANALYTICS: '1', MAESTRO_CLI_ANALYSIS_NOTIFICATION_DISABLED: 'true' } });
    const text = (result.stdout + result.stderr).replace(/\x1b\[[0-9;?]*[A-Za-z]/g, '');
    writeFileSync(join(out, 'output.txt'), text);
    const report = existsSync(join(out, 'report.xml')) ? readFileSync(join(out, 'report.xml'), 'utf8') : '';
    for (const flow of flows) {
      const [, attributes, body] = report.match(
        new RegExp(`<testcase([^>]*name="${flow}"[^>]*?)(?:/>|>([\\s\\S]*?)</testcase>)`)) ?? [];
      const time = attributes?.match(/ time="([\d.]+)"/)?.[1] ?? '?';
      const ok = !!attributes && !/<failure|<error/.test(body ?? '');
      say(`${ok ? 'PASS' : 'FAIL'} ${flow} (${Math.round(time)}s)`);
      if (ok) continue;
      failures++;
      console.log(body?.match(/<failure[^>]*>([\s\S]*?)<\/failure>/)?.[1].trim()
        ?? text.split('\n').slice(-15).join('\n'));
      console.log(`on screen:\n${textOnScreen(flow)}`);
    }
    if (failures) console.log(`details: ${out}`);
  }
} finally {
  server.kill();
  if (stop) await shutDown();
}
say(failures ? `${failures} failed` : 'all passed');
process.exit(failures ? 1 : 0);
