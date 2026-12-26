// Plays seeds 1 to <seeds> for each player with autoplay.gd, several at once, and prints how they did.
// Fails on a broken rule, an engine error or a run that did not finish; how hard the game is never fails it.
// Usage: node autoplay.mjs <godot> [seeds] [rules=now|heal|mark] [player ...]
import { spawn } from 'node:child_process';
import { availableParallelism } from 'node:os';
import { isFatal, problemsIn, table } from './autoplay-table.mjs';

const PLAYERS = ['sharp', 'middling', 'sloppy', 'circler', 'perfect'];
const RULES = ['now', 'heal', 'mark']; // today's first
const TIMEOUT_MS = 900_000;

const [godot = 'godot', seeds = '5', ...rest] = process.argv.slice(2);
const asked = rest.filter((word) => word.startsWith('rules=')).map((word) => word.slice('rules='.length));
const rules = asked.at(-1) ?? RULES[0];
const names = rest.filter((word) => !word.startsWith('rules='));
const players = names.length > 0 ? [...new Set(names)] : PLAYERS;
const unknown = players.filter((name) => !PLAYERS.includes(name));
if (!/^[1-9]\d*$/.test(seeds) || unknown.length > 0 || !RULES.includes(rules)) {
  console.error(`autoplay: usage: just autoplay [seeds] [rules=${RULES.join('|')}] [${PLAYERS.join('|')} ...]`);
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
    const args = ['--headless', '--fixed-fps', '60', '--path', '.', '-s', 'tools/run_check/autoplay.gd', '--', `--rules=${rules}`, name];
    const child = spawn(godot, args);
    // Not spawn's own timeout, which keeps node waiting when godot could not be started.
    const timer = setTimeout(() => child.kill(), TIMEOUT_MS);
    let output = '';
    const read = (data) => {
      output += data;
      if (isFatal(output)) child.kill(); // the bot may have stopped, and the run would never end
    };
    const end = (status) => {
      clearTimeout(timer);
      resolve({ output, status });
    };
    child.stdout.on('data', read);
    child.stderr.on('data', read);
    child.on('error', (error) => end(error.message));
    child.on('close', (code, signal) => end(code ?? signal));
  });
}

await Promise.all(Array.from({ length: availableParallelism() }, work));
if (runs.length > 0) console.log(table(runs, players));
for (const problem of problems) console.error(`autoplay: ${problem}`);
process.exitCode = problems.length > 0 ? 1 : 0;
