// Plays seeds 1 to <seeds> for each player with autoplay.gd, several at once, and prints how they did.
// Fails on a broken rule, an engine error or a run that did not finish; how hard the game is never fails it.
// Usage: node autoplay.mjs <godot> [seeds] [player ...]
import { spawn } from 'node:child_process';
import { availableParallelism } from 'node:os';
import { problemsIn, table } from './autoplay-table.mjs';

const PLAYERS = ['sharp', 'middling', 'sloppy', 'circler', 'perfect'];
const TIMEOUT_MS = 900_000;

const [godot = 'godot', seeds = '5', ...names] = process.argv.slice(2);
const players = names.length > 0 ? names : PLAYERS;
const unknown = players.filter((name) => !PLAYERS.includes(name));
if (!/^[1-9]\d*$/.test(seeds) || unknown.length > 0) {
  console.error(`autoplay: usage: just autoplay [seeds] [${PLAYERS.join('|')} ...]`);
  process.exit(2);
}

const waiting = players.flatMap((player) => Array.from({ length: Number(seeds) }, (_, i) => `${player}:${i + 1}`));
const total = waiting.length;
const runs = [];
const problems = [];

async function work() {
  for (let name = waiting.shift(); name; name = waiting.shift()) {
    const { output, status } = await play(name);
    const line = output.match(/^AUTOPLAY: (.*)$/m);
    const run = line && JSON.parse(line[1]);
    if (run) runs.push(run);
    problems.push(...problemsIn(name, run, output, status));
    console.error(`${runs.length}/${total} ${name} ${run ? `${run.end} at ${run.time.toFixed(0)} s` : 'no result'}`);
  }
}

function play(name) {
  return new Promise((resolve) => {
    const args = ['--headless', '--fixed-fps', '60', '--path', '.', '-s', 'tools/run_check/autoplay.gd', '--', name];
    const child = spawn(godot, args, { timeout: TIMEOUT_MS });
    let output = '';
    child.stdout.on('data', (data) => (output += data));
    child.stderr.on('data', (data) => (output += data));
    child.on('error', (error) => resolve({ output, status: error.message }));
    child.on('close', (code, signal) => resolve({ output, status: code ?? signal }));
  });
}

await Promise.all(Array.from({ length: availableParallelism() }, work));
if (runs.length > 0) console.log(table(runs, players));
for (const problem of problems) console.error(`autoplay: ${problem}`);
process.exitCode = problems.length > 0 ? 1 : 0;
