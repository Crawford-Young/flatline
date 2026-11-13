// node --test tools/probe/ — checks analyze-ride.mjs against hand-built captures with known answers.
import { test } from "node:test";
import assert from "node:assert/strict";
import { analyze, formatReport } from "./analyze-ride.mjs";

const HZ = 100;
const DT = 1 / HZ;
const SWIM = { max_speed: 8, acceleration: 100, braking: 120 };

// Build a capture from per-tick [speed along +x, wish x] pairs; position integrates the speed.
function capture(ticks, fires = []) {
  let x = 0;
  const samples = ticks.map(([v, wish], i) => {
    x += v * DT;
    return { t: i * DT, pos: [x, 0, 0], vel: [v, 0, 0], speed: v, wish: [wish, 0, 0], yaw: 0, pitch: 0 };
  });
  return {
    header: { probe: "ride_probe", tick_hz: HZ, sample_count: samples.length, swim: SWIM, weapon: {} },
    samples,
    fires,
  };
}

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
