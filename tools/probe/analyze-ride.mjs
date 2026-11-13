// Reads a ride_probe capture (captures/ride_*.json) and prints the feel numbers for a ride.
// Usage: node tools/probe/analyze-ride.mjs [capture.json]   (default: the newest capture)
// Speeds are derived from position deltas between ticks (the logged velocity is printed only as
// a cross-check), and floor/ceiling claims report the worst case over every episode.
import { readFileSync, readdirSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

/** Below this speed (m/s) the cell counts as at rest. */
export const REST_SPEED = 0.1;
/** "Up to speed" threshold as a fraction of max_speed. */
export const SPEED_FRACTION = 0.9;

const len = (v) => Math.hypot(v[0], v[1], v[2]);
const isWishing = (s) => len(s.wish) > 1e-6;

export function analyze(capture) {
  const { header, samples, fires } = capture;
  const n = samples.length;
  // speeds[i] = distance covered over tick span (i-1, i) / its duration. speeds[0] has no span.
  const speeds = samples.map((s, i) => {
    if (i === 0) return s.speed;
    const prev = samples[i - 1];
    const d = len([s.pos[0] - prev.pos[0], s.pos[1] - prev.pos[1], s.pos[2] - prev.pos[2]]);
    return d / (s.t - prev.t);
  });
  const spans = speeds.slice(1);
  const maxSpeed = spans.length ? Math.max(...spans) : 0;
  const meanSpeed = spans.length ? spans.reduce((a, b) => a + b, 0) / spans.length : 0;
  const maxLoggedSpeed = n ? Math.max(...samples.map((s) => len(s.vel))) : 0;
  const target = SPEED_FRACTION * header.swim.max_speed;

  const accelTimes = [];
  let accelIncomplete = 0;
  const stops = [];
  let stopIncomplete = 0;
  for (let i = 1; i < n; i++) {
    const pressed = isWishing(samples[i]) && !isWishing(samples[i - 1]);
    const released = !isWishing(samples[i]) && isWishing(samples[i - 1]);
    if (pressed && speeds[i - 1] < REST_SPEED) {
      let j = i;
      while (j < n && isWishing(samples[j]) && speeds[j] < target) j++;
      if (j < n && isWishing(samples[j])) accelTimes.push(samples[j].t - samples[i - 1].t);
      else accelIncomplete++;
    }
    if (released) {
      let distance = 0;
      let j = i;
      let done = false;
      while (j < n && !isWishing(samples[j])) {
        distance += speeds[j] * (samples[j].t - samples[j - 1].t);
        if (speeds[j] < REST_SPEED) {
          done = true;
          break;
        }
        j++;
      }
      if (done) stops.push({ distance, fromSpeed: speeds[i - 1] });
      else stopIncomplete++;
    }
  }
  const worstStop = stops.reduce((w, s) => (w && w.distance >= s.distance ? w : s), null);

  return {
    sampleCount: n,
    headerSampleCount: header.sample_count,
    tickHz: header.tick_hz,
    duration: n ? samples[n - 1].t - samples[0].t : 0,
    swim: header.swim,
    weapon: header.weapon,
    maxSpeed,
    meanSpeed,
    maxLoggedSpeed,
    accel: {
      episodes: accelTimes.length,
      incomplete: accelIncomplete,
      worst: accelTimes.length ? Math.max(...accelTimes) : null,
      best: accelTimes.length ? Math.min(...accelTimes) : null,
    },
    stop: {
      episodes: stops.length,
      incomplete: stopIncomplete,
      worst: worstStop ? worstStop.distance : null,
      worst_from_speed: worstStop ? worstStop.fromSpeed : null,
    },
    shots: fires.length,
  };
}

const fmt = (v, digits = 3) => (v === null ? "n/a" : v.toFixed(digits));

export function formatReport(r) {
  const countNote = r.headerSampleCount === r.sampleCount ? "header agrees" : `MISMATCH: header says ${r.headerSampleCount}`;
  return [
    `duration           ${fmt(r.duration, 2)} s @ ${r.tickHz} Hz`,
    `samples            ${r.sampleCount} (${countNote})`,
    `tunables           swim ${JSON.stringify(r.swim)} weapon ${JSON.stringify(r.weapon)}`,
    `max speed          ${fmt(r.maxSpeed)} m/s from position deltas (logged velocity max ${fmt(r.maxLoggedSpeed)})`,
    `mean speed         ${fmt(r.meanSpeed)} m/s`,
    `time to 90% max    worst ${fmt(r.accel.worst)} s, best ${fmt(r.accel.best)} s over ${r.accel.episodes} from-rest presses (${r.accel.incomplete} released early)`,
    `stop distance      worst ${fmt(r.stop.worst)} m from ${fmt(r.stop.worst_from_speed, 2)} m/s over ${r.stop.episodes} releases (${r.stop.incomplete} cut short)`,
    `shots fired        ${r.shots}`,
  ].join("\n");
}

function latestCapture(dir) {
  const names = readdirSync(dir).filter((f) => /^ride_.*\.json$/.test(f)).sort();
  if (!names.length) throw new Error(`no ride_*.json captures in ${dir}`);
  return join(dir, names.at(-1));
}

if (process.argv[1] && import.meta.url === pathToFileURL(resolve(process.argv[1])).href) {
  const captures = join(dirname(fileURLToPath(import.meta.url)), "..", "..", "captures");
  const file = process.argv[2] ? resolve(process.argv[2]) : latestCapture(captures);
  console.log(`capture            ${file}`);
  console.log(formatReport(analyze(JSON.parse(readFileSync(file, "utf8")))));
}
