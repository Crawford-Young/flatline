// What a set of autoplay runs says about how hard the game is, as Markdown.

const TROUBLE = /ERROR:|WARNING:|Failed to load|leaked/i;
const FATAL_LOSS = 5; // units; with 8 of the 12 left, oxygen holds still, and with fewer it only falls

const sum = (numbers) => numbers.reduce((a, b) => a + b, 0);
const percent = (part, whole) => (whole > 0 ? `${((100 * part) / whole).toFixed(0)}%` : '–');

export function median(numbers) {
  const sorted = [...numbers].sort((a, b) => a - b);
  const middle = Math.floor(sorted.length / 2);
  return sorted.length % 2 ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2;
}

/** The median, and the lowest and highest when they differ from it once rounded. */
export function spread(numbers, digits = 0) {
  if (numbers.length === 0) return '–';
  const [low, high] = [Math.min(...numbers), Math.max(...numbers)].map((n) => n.toFixed(digits));
  const middle = median(numbers).toFixed(digits);
  return low === high ? middle : `${middle} (${low}–${high})`;
}

/** Whether a script has failed, which can leave a run that never ends. */
export const isFatal = (output) => /^SCRIPT ERROR:/m.test(output);

/** What went wrong in one run, apart from how it was played. */
export function problemsIn(name, run, output, status) {
  const problems = [];
  if (status !== 0) problems.push(`${name}: godot ended with ${status}`);
  if (!run) problems.push(`${name}: no result`);
  for (const fault of run?.faults ?? []) problems.push(`${name}: ${fault}`);
  const trouble = output.split('\n').filter((line) => !line.startsWith('AUTOPLAY: ') && TROUBLE.test(line));
  if (trouble.length > 0) problems.push(`${name}: ${trouble.length} engine errors, first: ${trouble[0].trim()}`);
  return problems;
}

export function table(runs, players) {
  const groups = players
    .map((player) => [player, runs.filter((run) => run.player === player)])
    .filter(([, own]) => own.length > 0);
  return [
    `Rules: ${runs[0].rules}. Middle run, with the lowest and highest in brackets.`,
    rows(
      ['player', 'runs', 'ended by', 'lasted, s', 'wave', 'kills', 'shots hit', 'health lost', `${FATAL_LOSS} units dead at, s`, 'units healed'],
      groups.map(([player, own]) => [player, own.length, ...overall(own)]),
    ),
    'Bites on tissue, by what the player was doing about that bacterium.',
    rows(
      ['player', 'bites a run', 'had never noticed it', 'had lost sight of it', 'was fighting it', 'was busy with another'],
      groups.map(([player, own]) => [player, ...bites(own)]),
    ),
    'Oxygen lost, by how many units of tissue were dead at the time.',
    rows(['player', ...DEAD.map(([name]) => name)], groups.map(([player, own]) => [player, ...drain(own)])),
    'Once no tissue is left, a wave has only the player to go for: its clearing time says nothing about how hard it is.',
    ...groups.map(([player, own]) => `Waves, ${player}.\n\n${waves(own)}`),
  ].join('\n\n');
}

const DEAD = [
  ['5 or 6 dead', 5, 6],
  ['7 or 8', 7, 8],
  ['9 or 10', 9, 10],
  ['11 or 12', 11, 12],
];

function overall(own) {
  const ends = [...new Set(own.map((run) => run.end))].map((end) => {
    const count = own.filter((run) => run.end === end).length;
    const name = { HYPOXIA: 'oxygen', PLAYER_DEAD: 'health', NONE: 'still alive' }[end] ?? end;
    return count === own.length ? name : `${name} ${count}`;
  });
  const lost = own.flatMap((run) => run.wounds.slice(FATAL_LOSS - 1, FATAL_LOSS));
  return [
    ends.join(', '),
    spread(own.map((run) => run.time)),
    spread(own.map((run) => run.wave)),
    spread(own.map((run) => run.kills)),
    percent(sum(own.map((run) => run.hits)), sum(own.map((run) => run.shots))),
    spread(own.map((run) => 100 - run.health)),
    lost.length === own.length ? spread(lost) : `${spread(lost)}, in ${lost.length} of ${own.length}`,
    spread(own.map((run) => run.healed)),
  ];
}

function bites(own) {
  const counts = ['unnoticed_bites', 'forgotten_bites', 'target_bites', 'other_bites'].map((key) => sum(own.map((run) => run[key])));
  return [(sum(counts) / own.length).toFixed(0), ...counts.map((count) => percent(count, sum(counts)))];
}

function drain(own) {
  const lost = (low, high) =>
    sum(own.flatMap((run) => Object.entries(run.drain).filter(([dead]) => dead >= low && dead <= high).map(([, o]) => o)));
  return DEAD.map(([, low, high]) => percent(lost(low, high), lost(0, 12)));
}

/** A wave counts for a run that reached it; its time to clear only where the run cleared it. */
function waves(own) {
  const last = Math.max(...own.map((run) => run.waves.length));
  return rows(
    ['wave', 'bacteria', 'reached', 'cleared', 'time to clear, s', 'most alive at once', 'tissue units at its start', 'units lost', 'bites on tissue', 'oxygen at its start'],
    Array.from({ length: last }, (_, i) => {
      const reached = own.map((run) => run.waves[i]).filter(Boolean);
      const cleared = reached.filter((wave) => wave.cleared >= 0);
      const of = (key) => spread(reached.map((wave) => wave[key]));
      return [
        i + 1,
        reached[0].size,
        `${reached.length} of ${own.length}`,
        cleared.length,
        spread(cleared.map((wave) => wave.cleared)),
        of('peak'),
        of('alive'),
        of('units_lost'),
        of('tissue_bites'),
        of('oxygen'),
      ];
    }),
  );
}

function rows(head, body) {
  return [head, head.map(() => '---'), ...body].map((cells) => `| ${cells.join(' | ')} |`).join('\n');
}
