// just test-probe — checks autoplay-table.mjs against hand-built runs with known answers.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { isFatal, median, problemsIn, spread, table } from './autoplay-table.mjs';

const wave = (more = {}) => ({
  size: 5, start: 2, alive: 12, tissue_bites: 10, player_bites: 0, units_lost: 1, oxygen: 100, health: 100, peak: 4, cleared: 20, ...more,
});
const run = (more = {}) => ({
  player: 'sharp', rules: 'now', healed: 0, seed: 1, shots: 100, hits: 50, dashes: 0, faults: [], unnoticed_bites: 2, forgotten_bites: 1, target_bites: 1,
  other_bites: 0, drain: { 5: 10, 6: 20, 12: 70 }, gain: 0, end: 'HYPOXIA', time: 200, wave: 6, kills: 50, peak: 9,
  health: 100, oxygen: 0, wounds: [10, 20, 30, 40, 55, 60], waves: [wave()], ...more,
});
/** The cells of the first row that starts with `name` in the table under `title`. */
const row = (text, title, name) =>
  text.slice(text.indexOf(title)).split('\n').find((line) => line.startsWith(`| ${name} |`)).split('|').slice(1, -1).map((cell) => cell.trim());

test('median of an odd and of an even count', () => {
  assert.equal(median([9, 1, 5]), 5);
  assert.equal(median([1, 10, 2, 4]), 3);
});

test('a spread is one number when all agree', () => {
  assert.equal(spread([3, 1, 2]), '2 (1–3)');
  assert.equal(spread([2, 2.1]), '2');
  assert.equal(spread([]), '–');
});

test('a clean run has no problems', () => {
  assert.deepEqual(problemsIn('sharp:1', run(), 'AUTOPLAY: {"faults":["ERROR: no"]}\n', 0), []);
});

test('a broken rule, an engine error, a crash and a missing result are each a problem', () => {
  assert.deepEqual(problemsIn('sharp:1', run({ faults: ['stuck'] }), '', 0), ['sharp:1: stuck']);
  assert.deepEqual(problemsIn('sharp:1', run(), 'SCRIPT ERROR: bad\nat x\nWARNING: worse', 0), [
    'sharp:1: 2 engine errors, first: SCRIPT ERROR: bad',
  ]);
  assert.deepEqual(problemsIn('sharp:1', undefined, '', 'SIGSEGV'), ['sharp:1: godot ended with SIGSEGV', 'sharp:1: no result']);
});

test('only a script error ends a run early', () => {
  assert.ok(isFatal('hello\nSCRIPT ERROR: bad'));
  assert.ok(!isFatal('WARNING: worse\nAUTOPLAY: {"faults":["SCRIPT ERROR: quoted"]}'));
});

test('the players table: hit rate over all shots, and how runs ended', () => {
  const runs = [run(), run({ shots: 300, hits: 50, time: 220, health: 90, end: 'PLAYER_DEAD' })];
  assert.deepEqual(row(table(runs, ['sharp']), 'Middle run', 'sharp'), [
    'sharp', '2', 'oxygen 1, health 1', '210 (200–220)', '6', '50', '25%', '5 (0–10)', '55', '0',
  ]);
  assert.match(table(runs, ['sharp']), /^Rules: now\./);
});

test('a run that never loses the fifth unit is counted apart', () => {
  const runs = [run(), run({ wounds: [10, 20], end: 'NONE' })];
  assert.equal(row(table(runs, ['sharp']), 'Middle run', 'sharp').at(-2), '55, in 1 of 2');
});

test('bites and oxygen as shares', () => {
  const text = table([run()], ['sharp']);
  assert.deepEqual(row(text, 'Bites on tissue', 'sharp'), ['sharp', '4', '50%', '25%', '25%', '0%']);
  assert.deepEqual(row(text, 'Oxygen lost', 'sharp'), ['sharp', '30%', '0%', '0%', '70%']);
});

test('a wave counts only the runs that reached it, and its time only those that cleared it', () => {
  const second = wave({ size: 7, cleared: -1, alive: 9, tissue_bites: 30 });
  const text = table([run({ waves: [wave(), second] }), run({ waves: [wave({ cleared: 30 })] })], ['sharp']);
  assert.deepEqual(row(text, 'Waves, sharp', '1').slice(0, 5), ['1', '5', '2 of 2', '2', '25 (20–30)']);
  assert.deepEqual(row(text, 'Waves, sharp', '2').slice(0, 9), ['2', '7', '1 of 2', '0', '–', '4', '9', '1', '30']);
});

test('players come in the order asked for, without those that have no run', () => {
  const text = table([run(), run({ player: 'sloppy' })], ['sloppy', 'perfect', 'sharp']);
  assert.ok(text.indexOf('Waves, sloppy') < text.indexOf('Waves, sharp'));
  assert.ok(!text.includes('perfect'));
});
