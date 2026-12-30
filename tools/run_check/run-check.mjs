// Runs run_check.gd headless, faster than real time but in normal physics steps, and fails on what
// the script cannot see itself: engine and script errors, warnings, leaks at exit, a crash, a hang.
// Usage: node run-check.mjs <godot> [--opening] [style:seed[:seconds] ...]
// --opening runs opening_check.gd instead.
import { spawnSync } from 'node:child_process';

const TIMEOUT_MS = 300_000;
const TROUBLE = /ERROR:|WARNING:|Failed to load|leaked/i;

const [godot = 'godot', ...runs] = process.argv.slice(2);
const opening = runs[0] === '--opening';
const script = `tools/run_check/${opening ? 'opening' : 'run'}_check.gd`;
const result = spawnSync(
  godot,
  ['--headless', '--fixed-fps', '60', '--path', '.', '-s', script, '--', ...runs],
  { encoding: 'utf8', timeout: TIMEOUT_MS, maxBuffer: 64 * 1024 * 1024 },
);
const output = `${result.stdout ?? ''}${result.stderr ?? ''}`;
process.stdout.write(output);

const problems = [];
if (result.error) problems.push(result.error.message);
if (result.status !== 0) problems.push(`godot exited with ${result.status ?? result.signal}`);
if (!/^RUN_CHECK: passed\s*$/m.test(output)) problems.push('the runs did not all pass');
const trouble = output.split('\n').filter((line) => TROUBLE.test(line));
if (trouble.length > 0) problems.push(`${trouble.length} engine errors or warnings, first: ${trouble[0].trim()}`);

for (const problem of problems) console.error(`run-check: ${problem}`);
process.exitCode = problems.length > 0 ? 1 : 0;
