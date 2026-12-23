// just test-probe — checks analyze-ride.mjs against hand-built captures with known answers.
import { test } from "node:test";
import assert from "node:assert/strict";
import { analyze, formatReport } from "./analyze-ride.mjs";

const HZ = 100;
const DT = 1 / HZ;
const SWIM = { max_speed: 8, acceleration: 100, braking: 120 };

// Build a capture from per-tick [speed along +x, wish x] pairs; position integrates the speed.
// `dashStarts` are the tick indices where a dash begins (omit for a version-1 capture with no dash data).
const DASH = { speed: 24, duration: 0.09, cooldown: 1 };
function capture(ticks, fires = [], dashStarts = undefined) {
  let x = 0;
  const dashes = [];
  const samples = ticks.map(([v, wish], i) => {
    if (dashStarts?.includes(i)) dashes.push({ t: i * DT, origin: [x, 0, 0], dir: [1, 0, 0] });
    x += v * DT;
    return { t: i * DT, pos: [x, 0, 0], vel: [v, 0, 0], speed: v, wish: [wish, 0, 0], yaw: 0, pitch: 0 };
  });
  const cap = {
    header: { probe: "ride_probe", tick_hz: HZ, sample_count: samples.length, swim: SWIM, weapon: {} },
    samples,
    fires,
  };
  if (dashStarts) {
    cap.header.version = 2;
    cap.header.dash = DASH;
    cap.dashes = dashes;
  }
  return cap;
}
// A 9-tick dash burst at 24 m/s (duration 0.09 s at 100 Hz) with the given wish.
const burst = (wish = 0, v = 24) => Array.from({ length: 9 }, () => [v, wish]);

const rest = (n) => Array.from({ length: n }, () => [0, 0]);
const hold = (n, v) => Array.from({ length: n }, () => [v, 1]);
// Ramp from rest at `rate` m/s per tick while wish is held.
const ramp = (n, rate) => Array.from({ length: n }, (_, i) => [Math.min((i + 1) * rate, 8), 1]);
// Coast after release at constant decel per tick until stopped.
const coast = (from, rate) => {
  const out = [];
  for (let v = from - rate; v > 0; v -= rate) out.push([v, 0]);
  out.push([0, 0]);
  return out;
};

test("duration and sample count", () => {
  const r = analyze(capture(rest(101)));
  assert.equal(r.sampleCount, 101);
  assert.ok(Math.abs(r.duration - 1.0) < 1e-9);
  assert.equal(r.headerSampleCount, 101);
});

test("speed comes from position deltas", () => {
  const cap = capture(hold(50, 2));
  cap.samples.forEach((s) => (s.speed = 999)); // the logged field must not be what is reported
  cap.samples.forEach((s) => (s.vel = [999, 0, 0]));
  const r = analyze(cap);
  assert.ok(Math.abs(r.maxSpeed - 2) < 1e-9);
  assert.ok(Math.abs(r.meanSpeed - 2) < 1e-9);
  assert.equal(r.maxLoggedSpeed, 999, "logged velocity reported separately as the cross-check");
});

test("mean speed averages every tick span", () => {
  const r = analyze(capture([[0, 0], [2, 1], [4, 1]]));
  assert.ok(Math.abs(r.meanSpeed - 3) < 1e-9);
});

test("time to 90% of max_speed from rest: worst case over episodes", () => {
  // Episode 1 ramps 1 m/s per tick: 7.2 reached on tick 8 -> 0.08 s.
  // Episode 2 ramps 0.5 m/s per tick: 7.2 reached on tick 15 -> 0.15 s.
  const r = analyze(capture([...rest(5), ...ramp(20, 1), ...coast(8, 1), ...rest(5), ...ramp(30, 0.5), ...rest(3)]));
  assert.equal(r.accel.episodes, 2);
  assert.ok(Math.abs(r.accel.worst - 0.15) < 1e-9, `worst ${r.accel.worst}`);
  assert.ok(Math.abs(r.accel.best - 0.08) < 1e-9, `best ${r.accel.best}`);
});

test("an input released before reaching 90% is counted incomplete, not timed", () => {
  const r = analyze(capture([...rest(5), ...ramp(3, 1), ...coast(3, 1), ...rest(5)]));
  assert.equal(r.accel.episodes, 0);
  assert.equal(r.accel.incomplete, 1);
  assert.equal(r.accel.worst, null);
});

test("input starting while still moving is not 'from rest'", () => {
  const r = analyze(capture([...rest(2), ...ramp(20, 1), [5, 0], ...ramp(20, 1)]));
  assert.equal(r.accel.episodes, 1);
});

test("stop distance after release: worst case over episodes", () => {
  // Release at 8 m/s, coast -2 per tick: 6,4,2,0 -> (6+4+2) * 0.01 = 0.12 m.
  // Release at 8 m/s, coast -1 per tick: 7..1,0 -> 28 * 0.01 = 0.28 m.
  const r = analyze(capture([...rest(2), ...hold(10, 8), ...coast(8, 2), ...rest(3), ...hold(10, 8), ...coast(8, 1), ...rest(3)]));
  assert.equal(r.stop.episodes, 2);
  assert.ok(Math.abs(r.stop.worst - 0.28) < 1e-9, `worst ${r.stop.worst}`);
  assert.ok(Math.abs(r.stop.worst_from_speed - 8) < 1e-9);
});

test("re-pressing before stopping makes the stop incomplete", () => {
  const r = analyze(capture([...rest(2), ...hold(10, 8), [6, 0], [4, 0], ...hold(5, 8), ...coast(8, 4), ...rest(2)]));
  assert.equal(r.stop.incomplete, 1);
  assert.equal(r.stop.episodes, 1);
});

test("a ride ending mid-coast leaves that stop incomplete", () => {
  const r = analyze(capture([...rest(2), ...hold(10, 8), [6, 0], [4, 0]]));
  assert.equal(r.stop.episodes, 0);
  assert.equal(r.stop.incomplete, 1);
});

test("shots fired counts fire events", () => {
  const fires = [{ t: 0, origin: [0, 0, 0], dir: [0, 0, -1] }, { t: 0.2, origin: [0, 0, 0], dir: [0, 0, -1] }];
  assert.equal(analyze(capture(rest(3), fires)).shots, 2);
});

test("header sample_count mismatch is flagged", () => {
  const cap = capture(rest(10));
  cap.header.sample_count = 12;
  assert.equal(analyze(cap).headerSampleCount, 12);
  assert.match(formatReport(analyze(cap)), /MISMATCH/);
});

test("report names every metric the ride check reads", () => {
  const text = formatReport(analyze(capture([...rest(5), ...ramp(20, 1), ...coast(8, 1), ...rest(5)])));
  for (const label of ["duration", "samples", "max speed", "mean speed", "time to 90%", "stop distance", "shots fired"]) {
    assert.match(text, new RegExp(label));
  }
});

test("a version-1 capture with no dash data still analyzes", () => {
  const r = analyze(capture([...rest(3), ...hold(10, 8), ...coast(8, 2)]));
  assert.equal(r.dash.count, 0);
  assert.equal(r.dash.shortest, null);
  assert.equal(r.dash.peakSpeed, null);
  assert.equal(r.dash.minGap, null);
  assert.equal(r.stop.episodes, 1);
  assert.match(formatReport(r), /dashes\s+0/);
});

test("dash count, distance from its start position, and peak speed", () => {
  // Dash 1 starts at tick 3: 9 ticks * 24 m/s * 0.01 s = 2.16 m. Dash 2 hits a wall: only 6 m/s ticks -> 0.54 m.
  const ticks = [...rest(3), ...burst(), ...rest(120), ...burst(0, 6), ...rest(3)];
  const r = analyze(capture(ticks, [], [3, 132]));
  assert.equal(r.dash.count, 2);
  assert.ok(Math.abs(r.dash.longest - 2.16) < 1e-9, `longest ${r.dash.longest}`);
  assert.ok(Math.abs(r.dash.shortest - 0.54) < 1e-9, `shortest ${r.dash.shortest}`);
  assert.ok(Math.abs(r.dash.peakSpeed - 24) < 1e-9, `peak ${r.dash.peakSpeed}`);
});

test("a v2/v3 capture checks the smallest gap between dash starts against its cooldown", () => {
  // Starts at ticks 3, 103 (1.00 s apart, equals cooldown: fine), 150 (0.47 s: too soon).
  const ticks = [...rest(3), ...burst(), ...rest(91), ...burst(), ...rest(38), ...burst(), ...rest(3)];
  const r = analyze(capture(ticks, [], [3, 103, 150]));
  assert.ok(Math.abs(r.dash.minGap - 0.47) < 1e-9, `gap ${r.dash.minGap}`);
  assert.equal(r.dash.gapRule, 1, "the cooldown was the gap rule before stamina");
  assert.equal(r.dash.gapOk, false);
  assert.match(formatReport(r), /MISMATCH: under the 1\.000 s min gap/);
  const ok = analyze(capture([...rest(3), ...burst(), ...rest(91), ...burst(), ...rest(3)], [], [3, 103]));
  assert.equal(ok.dash.gapOk, true);
  assert.doesNotMatch(formatReport(ok), /under the/);
});

test("swim max speed excludes dash travel; dash peak is reported separately", () => {
  const r = analyze(capture([...rest(3), ...hold(10, 8), ...burst(1), ...hold(5, 8), ...coast(8, 2)], [], [13]));
  assert.ok(Math.abs(r.maxSpeed - 8) < 1e-9, `swim max ${r.maxSpeed}`);
  assert.ok(Math.abs(r.dash.peakSpeed - 24) < 1e-9);
  assert.match(formatReport(r), /swim max speed\s+8\.000/);
  assert.match(formatReport(r), /dash peak speed\s+24\.000/);
});

test("dash spans are excluded from accel episodes", () => {
  // Pressed from rest, but the dash carries the cell past 90% at once: not a swim acceleration time.
  const r = analyze(capture([...rest(5), ...burst(1), ...hold(5, 8), ...rest(3)], [], [5]));
  assert.equal(r.accel.episodes, 0);
  assert.equal(r.accel.incomplete, 0);
  assert.equal(r.accel.dashExcluded, 1);
});

// --- format v3: run events and per-tick run state ---

const RUN_HEADER = {
  bacterium: { speed: 5, max_health: 30, attack_damage: 10, attack_interval: 1, attack_reach: 1.5, aggro_radius: 8 },
  waves: { base_count: 5, growth: 2, spawn_interval: 0.8, intermission: 4, initial_delay: 2 },
  tissue: { count: 12, unit_health: 50 },
  oxygen: { supply_rate: 1.5, consumption_rate: 1, max_level: 100 },
  player: { max_health: 100 },
};
// A v3 capture of `n` resting ticks; `state(i)` overrides the per-tick run state of sample i.
function runCapture(n, events = [], state = () => ({}), fires = []) {
  const cap = capture(rest(n), fires, []);
  cap.header.version = 3;
  Object.assign(cap.header, RUN_HEADER);
  cap.events = events;
  cap.samples.forEach((s, i) => Object.assign(s, { health: 100, oxygen: 100, wave: 0, bacteria: 0, tissue: 12 }, state(i)));
  return cap;
}
const bite = (t, health) => ({ t, type: "player_damage", amount: 10, health });

test("run end: reason and survival time from the run_end event", () => {
  const r = analyze(runCapture(10, [{ t: 0.05, type: "run_end", reason: "HYPOXIA", survival_time: 47.25 }]));
  assert.deepEqual(r.run.end, { reason: "HYPOXIA", survivalTime: 47.25, t: 0.05 });
  assert.match(formatReport(r), /run end\s+HYPOXIA, survived 47\.25 s/);
});

test("a capture without a run_end event reports the run not ended", () => {
  const r = analyze(runCapture(101));
  assert.equal(r.run.end, null);
  assert.match(formatReport(r), /run end\s+run not ended \(capture covers 1\.00 s\)/);
});

test("highest wave reached and each wave's start time", () => {
  const events = [{ t: 2, type: "wave_start", wave: 1 }, { t: 9.5, type: "wave_start", wave: 2 }];
  const r = analyze(runCapture(10, events));
  assert.equal(r.run.highestWave, 2);
  assert.deepEqual(r.run.waveStarts, [{ wave: 1, t: 2 }, { wave: 2, t: 9.5 }]);
  assert.match(formatReport(r), /waves\s+highest 2; started #1 at 2\.00 s, #2 at 9\.50 s/);
  assert.match(formatReport(analyze(runCapture(10))), /waves\s+highest 0; none started/);
});

test("kills and time to kill per bacterium, spawn to death: worst and best", () => {
  const events = [
    { t: 2, type: "spawn", id: 0, pos: [0, 0, 0], wave: 1 },
    { t: 3, type: "spawn", id: 1, pos: [0, 0, 0], wave: 1 },
    { t: 4, type: "spawn", id: 2, pos: [0, 0, 0], wave: 1 },
    { t: 4.25, type: "kill", id: 1 },
    { t: 8, type: "kill", id: 0 },
  ];
  const r = analyze(runCapture(10, events));
  assert.equal(r.run.kills, 2);
  assert.equal(r.run.spawned, 3);
  assert.ok(Math.abs(r.run.timeToKill.worst - 6) < 1e-9, `worst ${r.run.timeToKill.worst}`);
  assert.ok(Math.abs(r.run.timeToKill.best - 1.25) < 1e-9, `best ${r.run.timeToKill.best}`);
  const text = formatReport(r);
  assert.match(text, /kills\s+2 of 3 spawned/);
  assert.match(text, /time to kill\s+worst 6\.000 s, best 1\.250 s over 2 kills \(spawn to death\)/);
});

test("no kills leaves time to kill n/a", () => {
  const r = analyze(runCapture(10, [{ t: 2, type: "spawn", id: 0, pos: [0, 0, 0], wave: 1 }]));
  assert.equal(r.run.timeToKill.worst, null);
  assert.match(formatReport(r), /time to kill\s+worst n\/a s, best n\/a s over 0 kills/);
});

test("shots fired vs hits and accuracy", () => {
  const shot = (t) => ({ t, origin: [0, 0, 0], dir: [0, 0, -1] });
  const hit = (t, id) => ({ t, type: "hit", target: "bacterium", damage: 10, id });
  const r = analyze(runCapture(10, [hit(0.02, 0), hit(0.03, 0), hit(0.05, 1)], () => ({}), [shot(0), shot(0.01), shot(0.02), shot(0.04)]));
  assert.equal(r.run.hits, 3);
  assert.ok(Math.abs(r.run.accuracy - 75) < 1e-9);
  assert.deepEqual(r.run.hitsByTarget, { bacterium: 3 });
  assert.match(formatReport(r), /hits\s+3 of 4 shots, accuracy 75\.0% \(bacterium 3\)/);
  const none = analyze(runCapture(10));
  assert.equal(none.run.accuracy, null);
  assert.match(formatReport(none), /hits\s+0 of 0 shots, accuracy n\/a/);
});

test("damage taken comes from health deltas: a bite past death or into a sliver counts what was lost", () => {
  // 100 -> 90 -> 80 -> 5 (a 75 hp drop) -> 0 (5 lost though the bite was 10) -> 0 (overkill: 0 lost).
  const r = analyze(runCapture(10, [bite(1, 90), bite(3, 80), bite(5, 5), bite(7, 0), bite(7, 0)]));
  assert.ok(Math.abs(r.run.damage.total - 100) < 1e-9, `total ${r.run.damage.total}`);
  assert.equal(r.run.damage.bites, 5);
});

test("largest loss in any 1 s window: worst case, half-open, bites exactly 1 s apart never share one", () => {
  // Bites one second apart at tick times (k/60 s) never share a window; the 3-bite cluster does.
  const spaced = [bite(60 / 60, 90), bite(120 / 60, 80), bite(180 / 60, 70)];
  assert.ok(Math.abs(analyze(runCapture(10, spaced)).run.damage.worstWindow - 10) < 1e-9);
  const cluster = [...spaced, bite(6, 55), bite(6.5, 45), bite(6.99, 40), bite(9, 30)];
  const r = analyze(runCapture(10, cluster));
  assert.ok(Math.abs(r.run.damage.worstWindow - 30) < 1e-9, `window ${r.run.damage.worstWindow}`);
  assert.ok(Math.abs(r.run.damage.total - 70) < 1e-9);
  assert.match(formatReport(r), /damage taken\s+70\.0 hp over 7 bites, worst 1 s window 30\.0 hp/);
});

test("minimum health over every tick", () => {
  const r = analyze(runCapture(10, [], (i) => ({ health: [100, 90, 35, 35, 60][i] ?? 60 })));
  assert.equal(r.run.minHealth, 35);
  assert.match(formatReport(r), /min health\s+35\.0 of 100\.0 hp/);
});

test("tissue deaths with their times and tissue alive at the end", () => {
  const events = [{ t: 3.25, type: "tissue_death", unit: 4 }, { t: 6.5, type: "tissue_death", unit: 7 }];
  const r = analyze(runCapture(10, events, (i) => ({ tissue: i < 5 ? 11 : 10 })));
  assert.deepEqual(r.run.tissueDeaths, [{ unit: 4, t: 3.25 }, { unit: 7, t: 6.5 }]);
  assert.equal(r.run.tissueAlive, 10);
  assert.match(formatReport(r), /tissue lost\s+2 of 12: #4 at 3\.25 s, #7 at 6\.50 s; 10 alive at the end/);
  assert.match(formatReport(analyze(runCapture(10))), /tissue lost\s+0 of 12; 12 alive at the end/);
  const again = analyze(runCapture(10, [events[0], { t: 4, type: "tissue_healed", unit: 4 }, { ...events[0], t: 9 }]));
  assert.match(formatReport(again), /tissue lost\s+2 times \(12 units\): #4 at 3\.25 s, #4 at 9\.00 s; /, "a healed unit can die again");
});

test("oxygen minimum and final level, and peak live bacteria", () => {
  const r = analyze(runCapture(5, [], (i) => ({ oxygen: [100, 70, 40, 48, 55][i], bacteria: [0, 2, 6, 4, 3][i] })));
  assert.equal(r.run.oxygen.min, 40);
  assert.equal(r.run.oxygen.final, 55);
  assert.equal(r.run.peakBacteria, 6);
  assert.match(formatReport(r), /oxygen\s+min 40\.0, final 55\.0 \(of 100\)/);
  assert.match(formatReport(r), /peak bacteria\s+6 alive at once/);
});

test("v3 lines are appended: every earlier line is unchanged", () => {
  const ticks = [...rest(3), ...hold(10, 8), ...coast(8, 2)];
  const v2 = formatReport(analyze(capture(ticks, [], []))).split("\n");
  const cap = capture(ticks, [], []);
  cap.header.version = 3;
  Object.assign(cap.header, RUN_HEADER);
  cap.events = [];
  cap.samples.forEach((s) => Object.assign(s, { health: 100, oxygen: 100, wave: 0, bacteria: 0, tissue: 12 }));
  const v3 = formatReport(analyze(cap)).split("\n");
  // The "dash charges" line names the capture's own format version, so it differs by design.
  const versionFree = (lines) => lines.filter((line) => !line.startsWith("dash charges"));
  const old = versionFree(v2).filter((line) => !line.startsWith("run data"));
  const now = versionFree(v3);
  assert.deepEqual(now.slice(0, old.length), old);
  assert.ok(now.length > old.length);
});

test("v1 and v2 captures say they carry no run data", () => {
  for (const cap of [capture(rest(3)), capture(rest(3), [], [])]) {
    const r = analyze(cap);
    assert.equal(r.run, null);
    assert.match(formatReport(r), /run data\s+none \(format v[12] capture\)/);
    assert.doesNotMatch(formatReport(r), /run end/);
  }
});

test("dash spans are excluded from stop episodes", () => {
  // Release at 8 m/s, dash straight away (24 m/s), then coast: the stop is not a swim stop.
  const r = analyze(capture([...rest(2), ...hold(10, 8), ...burst(0), ...coast(8, 2), ...rest(3)], [], [12]));
  assert.equal(r.stop.episodes, 0);
  assert.equal(r.stop.incomplete, 0);
  assert.equal(r.stop.dashExcluded, 1);
});

// --- format v4: dash stamina (charges, refill, min gap) and the carried exit speed ---

const STAMINA_DASH = { speed: 24, duration: 0.09, min_gap: 0.05, charges: 3, refill_time: 1 };
// A v4 capture: `stamina(i)` is the charge count logged on sample i.
function v4Capture(ticks, dashStarts, stamina = () => 3, dash = STAMINA_DASH) {
  const cap = capture(ticks, [], dashStarts);
  cap.header.version = 4;
  cap.header.dash = dash;
  Object.assign(cap.header, RUN_HEADER);
  cap.events = [];
  cap.samples.forEach((s, i) => Object.assign(s, { health: 100, oxygen: 100, wave: 0, bacteria: 0, tissue: 12, stamina: stamina(i) }));
  return cap;
}
// Charges left after each of the five dashes below, as the rules give them (3 charges, 1 s refill).
const AFTER = new Map([[0, 2], [50, 1], [120, 1], [130, 0], [200, 0]]);
const logged = (i) => AFTER.get(i) ?? 0;

test("v4: the smallest gap is checked against the header's min gap", () => {
  const dash = { ...STAMINA_DASH, min_gap: 0.3 };
  // Starts at ticks 3, 33 (0.30 s: equals the gap, fine) and 50 (0.17 s: too soon).
  const r = analyze(v4Capture(rest(60), [3, 33, 50], () => 2, dash));
  assert.equal(r.dash.gapRule, 0.3);
  assert.equal(r.dash.gapOk, false);
  assert.match(formatReport(r), /dash start gap\s+smallest 0\.170 s \(MISMATCH: under the 0\.300 s min gap\)/);
  const ok = analyze(v4Capture(rest(60), [3, 33], () => 2, dash));
  assert.match(formatReport(ok), /\(min gap 0\.300 s respected\)/);
});

test("v4: never dashed with zero charges, replayed from charges and refill time", () => {
  // t 0 -> 2 left (refill timer starts), 0.5 -> 1, 1.2 (one back at 1.0) -> 1, 1.3 -> 0,
  // 2.0 (the second refill, timed from 1.0, not from the 1.3 spend) -> 0.
  const r = analyze(v4Capture(rest(210), [0, 50, 120, 130, 200], logged));
  assert.equal(r.dash.emptyDashes, 0);
  assert.equal(r.dash.loggedMismatches, 0);
  assert.match(formatReport(r), /dash charges\s+never dashed with zero charges \(3 charges, 1\.000 s refill; logged stamina agrees at 5 dashes\)/);
});

test("v4: a dash the stamina could not pay for is flagged", () => {
  // The fifth dash at 1.9 s comes 0.1 s before the second charge is back.
  const r = analyze(v4Capture(rest(210), [0, 50, 120, 130, 190], () => 0));
  assert.equal(r.dash.emptyDashes, 1);
  assert.match(formatReport(r), /dash charges\s+MISMATCH: 1 of 5 dashes had no charge/);
});

test("v4: logged stamina that disagrees with the replay is flagged", () => {
  const r = analyze(v4Capture(rest(60), [0, 50], () => 3));
  assert.equal(r.dash.emptyDashes, 0);
  assert.equal(r.dash.loggedMismatches, 2, "the log should read 2 then 1");
  assert.match(formatReport(r), /dash charges\s+MISMATCH: logged stamina differs from the replay at 2 of 2 dashes/);
});

test("v2 and v3 captures have no charges to check", () => {
  const r = analyze(capture(rest(30), [], [3]));
  assert.equal(r.dash.emptyDashes, null);
  assert.match(formatReport(r), /dash charges\s+n\/a \(format v2 capture: single cooldown\)/);
});

test("dash exit speed: the first tick after each dash, from position deltas", () => {
  const ticks = [...rest(3), ...burst(1), [20, 1], ...hold(10, 8), ...burst(1), [17, 1], ...hold(5, 8), ...rest(3)];
  const r = analyze(v4Capture(ticks, [3, 23]));
  assert.ok(Math.abs(r.dash.exitLowest - 17) < 1e-9, `lowest ${r.dash.exitLowest}`);
  assert.ok(Math.abs(r.dash.exitHighest - 20) < 1e-9, `highest ${r.dash.exitHighest}`);
  assert.match(formatReport(r), /dash exit speed\s+lowest 17\.000, highest 20\.000 m\/s/);
  assert.match(formatReport(analyze(capture(rest(3)))), /dash exit speed\s+lowest n\/a, highest n\/a/);
});

test("the carried speed after a dash is dash-affected: out of swim max speed and stop episodes", () => {
  // Burst, glide down from 16 m/s still over max_speed (8), release mid-glide, coast to rest.
  const ticks = [...rest(3), ...hold(10, 8), ...burst(1), [16, 1], [12, 0], [9, 0], ...coast(8, 2), ...rest(3)];
  const r = analyze(v4Capture(ticks, [13]));
  assert.ok(Math.abs(r.maxSpeed - 8) < 1e-9, `swim max ${r.maxSpeed}`);
  assert.equal(r.stop.episodes, 0);
  assert.equal(r.stop.dashExcluded, 1, "a release while carrying dash speed is not a swim stop");
  assert.match(formatReport(r), /swim max speed\s+8\.000 m\/s from position deltas, dash and carry spans excluded/);
});

test("the capture this format replaced still analyzes", () => {
  const cap = capture([...rest(3), ...hold(10, 8), ...coast(8, 2)], [], []);
  cap.header.version = 3;
  Object.assign(cap.header, RUN_HEADER);
  cap.events = [];
  cap.samples.forEach((s) => Object.assign(s, { health: 100, oxygen: 100, wave: 0, bacteria: 0, tissue: 12 }));
  const r = analyze(cap);
  assert.equal(r.version, 3);
  assert.equal(r.stop.episodes, 1);
  assert.match(formatReport(r), /dash charges\s+n\/a \(format v3 capture: single cooldown\)/);
});

// --- format v5: the magazine and reloads ---

test("v5: reload count, manual and automatic, from the reload events", () => {
  const cap = v4Capture(rest(30), []);
  cap.header.version = 5;
  cap.events = [
    { t: 0.05, type: "reload", manual: false },
    { t: 0.1, type: "reload", manual: true },
    { t: 0.2, type: "reload", manual: false },
  ];
  const r = analyze(cap);
  assert.deepEqual(r.reloads, { count: 3, manual: 1, automatic: 2 });
  assert.match(formatReport(r), /reloads\s+3 \(1 manual, 2 automatic\)/);
  cap.events = [];
  assert.match(formatReport(analyze(cap)), /reloads\s+0 \(0 manual, 0 automatic\)/);
});

test("v1 to v4 captures still analyze and say they carry no reload data", () => {
  const v4 = v4Capture([...rest(3), ...hold(10, 8), ...coast(8, 2)], []);
  for (const cap of [capture(rest(3)), capture(rest(3), [], []), runCapture(10), v4]) {
    const r = analyze(cap);
    assert.equal(r.reloads, null);
    assert.match(formatReport(r), /reloads\s+n\/a \(no reload data before format v5\)/);
  }
  assert.equal(analyze(v4).stop.episodes, 1, "the v4 motion lines still read");
});

// --- format v6: frame times, render times and the display ---

const DISPLAY = { adapter: "Test GPU 9000", renderer: "forward_plus (vulkan)", window: [1280, 720], refresh_hz: 144, vsync: "enabled" };
function v6Capture(frames, { display = DISPLAY, events = [] } = {}) {
  const cap = v4Capture(rest(30), []);
  cap.header.version = 6;
  cap.header.display = display;
  cap.events = events;
  cap.frames = frames;
  return cap;
}
const line = (r, label) => formatReport(r).split("\n").find((l) => l.startsWith(`${label} `));

test("v6: frame rate and frame times: average, median, percentiles, worst and when, slow frames", () => {
  // 100 frames: 90 of 5 ms, 6 of 10 ms, 2 of 25 ms (the limit itself is not over it), 30 ms, 60 ms (frame 50).
  const us = [...Array(49).fill(5000), 60000, ...Array(41).fill(5000), ...Array(6).fill(10000), 25000, 25000, 30000];
  const r = analyze(v6Capture({ frame_us: us, cpu_us: us.map(() => 1000), gpu_us: us.map(() => 2000) }));
  const total = us.reduce((a, b) => a + b, 0) / 1e6;
  assert.equal(r.frames.count, 100);
  assert.ok(Math.abs(r.frames.averageFps - 100 / total) < 1e-9);
  assert.deepEqual(r.frames.time, { count: 100, median: 5, p95: 10, p99: 30, worst: 60, over: [[2, 25], [1, 50]] });
  assert.ok(Math.abs(r.frames.worstAt - 0.305) < 1e-9, `the worst frame ends at ${r.frames.worstAt}`);
  assert.equal(line(r, "frame rate"), `frame rate         average ${(100 / total).toFixed(1)} fps, median 200.0 fps over 100 frames`);
  assert.equal(line(r, "frame time"),
    "frame time         median 5.00 ms, 95% within 10.00, 99% within 30.00, worst 60.00 at 0.3 s; 2 of 100 over 25 ms, 1 over 50 ms");
});

test("v6: v-sync jitter round 60 Hz counts no slow frames, a missed refresh does", () => {
  const us = [...Array(50).fill(16500), ...Array(49).fill(16900), 33300];
  const r = analyze(v6Capture({ frame_us: us, cpu_us: us.map(() => 1000), gpu_us: us.map(() => 2000) }));
  assert.deepEqual(r.frames.time.over, [[1, 25], [0, 50]]);
});

test("v6: GPU and CPU render times read the same way, without missing readings and the loading frames' late ones", () => {
  const n = 108;
  const loading = [0, 0, 232000, ...Array(5).fill(1000)];
  const gpu = [...loading, 0, 0, ...Array(93).fill(3000), 8000, 8000, 17000, 34000, 34000];
  const r = analyze(v6Capture({ frame_us: Array(n).fill(6944), cpu_us: [...loading, ...Array(100).fill(1500)], gpu_us: gpu }));
  assert.deepEqual(r.frames.gpu, { count: 98, median: 3, p95: 8, p99: 34, worst: 34, over: [[3, 16.7], [2, 33.3]] });
  assert.equal(line(r, "GPU time"),
    "GPU time           median 3.00 ms, 95% within 8.00, 99% within 34.00, worst 34.00; 3 of 98 over 16.7 ms, 2 over 33.3 ms");
  assert.equal(line(r, "CPU render time"),
    "CPU render time    median 1.50 ms, 95% within 1.50, 99% within 1.50, worst 1.50; 0 of 100 over 16.7 ms, 0 over 33.3 ms");
});

test("v7: GPU times apart for each look, without the late ones after a switch", () => {
  const gpu = [...Array(20).fill(2000), ...Array(20).fill(5000), ...Array(20).fill(3000)];
  const look = (name, frame) => ({ t: frame / 60, type: "look", look: name, frame });
  const capture = v6Capture({ frame_us: Array(60).fill(6944), cpu_us: Array(60).fill(1000), gpu_us: gpu },
    { events: [look("now", 0), look("b", 20), look("now", 40)] });
  assert.equal(analyze(capture).frames.looks, null, "a v6 capture has none");
  capture.header.version = 7;
  const { looks } = analyze(capture).frames;
  assert.deepEqual(looks.map((l) => [l.look, l.gpu.count, l.gpu.median, l.gpu.worst]), [["now", 24, 2, 3], ["b", 12, 5, 5]]);
  assert.match(formatReport(analyze(capture)), /in look b .*median 5\.00 ms/);
});

test("v8: the rules and looks played, and what healed; older files say there was no choice", () => {
  const cap = v6Capture({ frame_us: [], cpu_us: [], gpu_us: [] }, { events: [
    { t: 0, type: "look", look: "a", frame: 0 }, { t: 40, type: "tissue_healed", unit: 3 }, { t: 41.5, type: "look", look: "b", frame: 9 }] });
  assert.match(line(analyze(cap), "rules"), /today's \(no choice before format v8\)/);
  assert.match(line(analyze(cap), "look"), /today's \(no choice before format v7\)/);
  assert.equal(line(analyze(runCapture(10)), "tissue healed"), undefined);
  cap.header.version = 8;
  cap.header.rules = { name: "mark", heals: 2, wave_limit: 75, marks_bites: true };
  assert.equal(line(analyze(cap), "rules"), "rules              mark: heals 2 a clearing, the next wave once cleared or 75 s after the last, bites marked");
  assert.equal(line(analyze(cap), "look"), "look               a from 0.0 s, b from 41.5 s");
  assert.equal(line(analyze(cap), "tissue healed"), "tissue healed      #3 at 40.00 s");
  cap.header.rules = { name: "now", heals: 0, wave_limit: 0, marks_bites: false };
  assert.match(line(analyze(cap), "rules"), /now: heals 0 a clearing, each wave waits for the last, bites not marked/);
});

test("v6: the card and the window, with the sizes it was changed to", () => {
  const frames = { frame_us: [5000], cpu_us: [1000], gpu_us: [2000] };
  assert.equal(line(analyze(v6Capture(frames)), "display"),
    "display            Test GPU 9000, forward_plus (vulkan), window 1280x720, screen 144 Hz, v-sync enabled");
  const events = [{ t: 3.25, type: "window", size: [2560, 1440] }];
  assert.match(line(analyze(v6Capture(frames, { events })), "display"), /window 1280x720, 2560x1440 from 3\.25 s, screen/);
  const display = { ...DISPLAY, adapter: "", refresh_hz: -1 };
  assert.match(line(analyze(v6Capture(frames, { display })), "display"), /^display +unknown card, .*, screen rate unknown, /);
});

test("v6: a file without GPU times or without drawn frames says so", () => {
  const noGpu = analyze(v6Capture({ frame_us: Array(20).fill(5000), cpu_us: Array(20).fill(1000), gpu_us: Array(20).fill(0) }));
  assert.equal(noGpu.frames.gpu, null);
  assert.equal(line(noGpu, "GPU time"), "GPU time           none (the renderer gave no GPU times)");
  assert.match(line(noGpu, "frame time"), /median 5\.00 ms/);
  const undrawn = analyze(v6Capture({ frame_us: [], cpu_us: [], gpu_us: [] }));
  assert.equal(line(undrawn, "frame times"), "frame times        none (no frame was drawn, as in a headless ride)");
  assert.equal(line(undrawn, "GPU times"), "GPU times          none");
  const brief = analyze(v6Capture({ frame_us: [5000], cpu_us: [1000], gpu_us: [2000] }));
  assert.match(line(brief, "GPU time"), /none/, "too short to have a reading of its own");
  assert.match(line(brief, "CPU render time"), /none/);
});

test("v1 to v5 captures still analyze and say they carry no frame or GPU times", () => {
  const v5 = v4Capture([...rest(3), ...hold(10, 8), ...coast(8, 2)], []);
  v5.header.version = 5;
  for (const cap of [capture(rest(3)), capture(rest(3), [], []), runCapture(10), v4Capture(rest(3), []), v5]) {
    const r = analyze(cap);
    assert.equal(r.frames, null);
    assert.equal(line(r, "frame times"), "frame times        none (no frame data before format v6)");
    assert.equal(line(r, "GPU times"), "GPU times          none");
    assert.doesNotMatch(formatReport(r), /^display/m);
  }
  assert.equal(analyze(v5).stop.episodes, 1, "the v5 motion lines still read");
});

test("v6: a long ride at a high frame rate does not overflow the call stack", () => {
  const n = 300_000;
  const r = analyze(v6Capture({ frame_us: Array(n).fill(4000), cpu_us: Array(n).fill(500), gpu_us: Array(n).fill(900) }));
  assert.equal(r.frames.time.worst, 4);
});
