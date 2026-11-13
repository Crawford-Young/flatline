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

const dist = (a, b) => len([a[0] - b[0], a[1] - b[1], a[2] - b[2]]);
/** Float slack when comparing a measured gap between dash starts against the cooldown (s). */
const GAP_TOLERANCE = 1e-4;

export function analyze(capture) {
  const { header, samples, fires } = capture;
  const dashes = capture.dashes ?? [];
  const n = samples.length;
  // speeds[i] = distance covered over tick span (i-1, i) / its duration. speeds[0] has no span.
  const speeds = samples.map((s, i) => {
    if (i === 0) return s.speed;
    const prev = samples[i - 1];
    return dist(s.pos, prev.pos) / (s.t - prev.t);
  });

  // A dash starts on the tick whose sample first shows its motion; it covers ceil(duration * hz)
  // tick spans. Its first span starts at the recorded origin (there is no earlier sample to diff).
  const dashSpan = new Array(n).fill(false);
  const dashStats = dashes.map((d) => {
    const start = samples.findIndex((s) => s.t >= d.t - 1e-9);
    if (start < 0) return { t: d.t, distance: 0, peak: 0 };
    const ticks = Math.ceil(header.dash.duration * header.tick_hz - 1e-6);
    const end = Math.min(start + ticks - 1, n - 1);
    let peak = 0;
    for (let i = start; i <= end; i++) {
      dashSpan[i] = true;
      const from = i === start ? d.origin : samples[i - 1].pos;
      const dt = i === 0 ? 1 / header.tick_hz : samples[i].t - samples[i - 1].t;
      peak = Math.max(peak, dist(samples[i].pos, from) / dt);
    }
    return { t: d.t, distance: dist(samples[end].pos, d.origin), peak };
  });
  const gaps = dashes.slice(1).map((d, i) => d.t - dashes[i].t);
  const minGap = gaps.length ? Math.min(...gaps) : null;
  const cooldown = header.dash?.cooldown ?? 0;
  const distances = dashStats.map((d) => d.distance);

  const spans = speeds.slice(1).filter((_, i) => !dashSpan[i + 1]);
  const maxSpeed = spans.length ? Math.max(...spans) : 0;
  const allSpans = speeds.slice(1);
  const meanSpeed = allSpans.length ? allSpans.reduce((a, b) => a + b, 0) / allSpans.length : 0;
  const maxLoggedSpeed = n ? Math.max(...samples.map((s) => len(s.vel))) : 0;
  const target = SPEED_FRACTION * header.swim.max_speed;

  const accelTimes = [];
  let accelIncomplete = 0;
  let accelDashExcluded = 0;
  const stops = [];
  let stopIncomplete = 0;
  let stopDashExcluded = 0;
  for (let i = 1; i < n; i++) {
    const pressed = isWishing(samples[i]) && !isWishing(samples[i - 1]);
    const released = !isWishing(samples[i]) && isWishing(samples[i - 1]);
    if (pressed && speeds[i - 1] < REST_SPEED) {
      let j = i;
      while (j < n && isWishing(samples[j]) && speeds[j] < target && !dashSpan[j]) j++;
      if (j < n && dashSpan[j] && isWishing(samples[j])) accelDashExcluded++;
      else if (j < n && isWishing(samples[j])) accelTimes.push(samples[j].t - samples[i - 1].t);
      else accelIncomplete++;
    }
    if (released) {
      let distance = 0;
      let j = i;
      let done = false;
      let dashed = dashSpan[i - 1];
      while (!dashed && j < n && !isWishing(samples[j])) {
        if (dashSpan[j]) {
          dashed = true;
          break;
        }
        distance += speeds[j] * (samples[j].t - samples[j - 1].t);
        if (speeds[j] < REST_SPEED) {
          done = true;
          break;
        }
        j++;
      }
      if (dashed) stopDashExcluded++;
      else if (done) stops.push({ distance, fromSpeed: speeds[i - 1] });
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
    dashTunables: header.dash ?? null,
    maxSpeed,
    meanSpeed,
    maxLoggedSpeed,
    dash: {
      count: dashes.length,
      shortest: distances.length ? Math.min(...distances) : null,
      longest: distances.length ? Math.max(...distances) : null,
      peakSpeed: dashStats.length ? Math.max(...dashStats.map((d) => d.peak)) : null,
      minGap,
      cooldown,
      gapOk: minGap === null || minGap >= cooldown - GAP_TOLERANCE,
    },
    accel: {
      episodes: accelTimes.length,
      incomplete: accelIncomplete,
      dashExcluded: accelDashExcluded,
      worst: accelTimes.length ? Math.max(...accelTimes) : null,
      best: accelTimes.length ? Math.min(...accelTimes) : null,
    },
    stop: {
      episodes: stops.length,
      incomplete: stopIncomplete,
      dashExcluded: stopDashExcluded,
      worst: worstStop ? worstStop.distance : null,
      worst_from_speed: worstStop ? worstStop.fromSpeed : null,
    },
    shots: fires.length,
  };
}

const fmt = (v, digits = 3) => (v === null ? "n/a" : v.toFixed(digits));

export function formatReport(r) {
  const countNote = r.headerSampleCount === r.sampleCount ? "header agrees" : `MISMATCH: header says ${r.headerSampleCount}`;
  const gapNote = r.dash.minGap === null ? "fewer than two dashes"
    : r.dash.gapOk ? `cooldown ${fmt(r.dash.cooldown)} s respected`
    : `MISMATCH: under the ${fmt(r.dash.cooldown)} s cooldown`;
  return [
    `duration          ${fmt(r.duration, 2)} s @ ${r.tickHz} Hz`,
    `samples            ${r.sampleCount} (${countNote})`,
    `tunables           swim ${JSON.stringify(r.swim)} weapon ${JSON.stringify(r.weapon)} dash ${JSON.stringify(r.dashTunables)}`,
    `swim max speed     ${fmt(r.maxSpeed)} m/s from position deltas, dash spans excluded (logged velocity max ${fmt(r.maxLoggedSpeed)}, includes dashes)`,
    `dash peak speed    ${fmt(r.dash.peakSpeed)} m/s`,
    `mean speed         ${fmt(r.meanSpeed)} m/s (all ticks, dashes included)`,
    `time to 90% max    worst ${fmt(r.accel.worst)} s, best ${fmt(r.accel.best)} s over ${r.accel.episodes} from-rest presses (${r.accel.incomplete} released early, ${r.accel.dashExcluded} dash-affected skipped)`,
    `stop distance      worst ${fmt(r.stop.worst)} m from ${fmt(r.stop.worst_from_speed, 2)} m/s over ${r.stop.episodes} releases (${r.stop.incomplete} cut short, ${r.stop.dashExcluded} dash-affected skipped)`,
    `dashes             ${r.dash.count}`,
    `dash distance      shortest ${fmt(r.dash.shortest)} m, longest ${fmt(r.dash.longest)} m (start tick to the tick it ends)`,
    `dash start gap     smallest ${fmt(r.dash.minGap)} s (${gapNote})`,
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
