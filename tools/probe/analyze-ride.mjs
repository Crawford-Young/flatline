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
/** Float slack when comparing a measured gap between dash starts against the gap rule (s). */
const GAP_TOLERANCE = 1e-4;
/** Speed above max_speed (m/s) beyond which a span after a dash counts as carried dash speed. */
const CARRY_SLACK = 1e-6;
/** Slack on a refill that is due (s), as in Stamina.DUE_EPSILON. */
const REFILL_SLACK = 1e-4;

/** Replays the stamina rules over the dash starts: charges after each dash, and dashes with none left. */
function replayStamina(dashes, samples, header) {
  const { charges, refill_time: refill } = header.dash;
  let spent = 0;
  let elapsed = 0;
  let last = 0;
  let empty = 0;
  let mismatches = 0;
  for (const d of dashes) {
    if (spent > 0) {
      elapsed += d.t - last;
      while (spent > 0 && elapsed >= refill - REFILL_SLACK) {
        spent--;
        elapsed = Math.max(elapsed - refill, 0);
      }
      if (spent <= 0) elapsed = 0;
    } else elapsed = 0;
    last = d.t;
    if (charges - spent <= 0) {
      empty++;
      continue;
    }
    spent++;
    const at = samples.find((s) => s.t >= d.t - 1e-9);
    if (at && at.stamina !== undefined && at.stamina !== charges - spent) mismatches++;
  }
  return { empty, mismatches };
}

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
    return { t: d.t, distance: dist(samples[end].pos, d.origin), peak, end };
  });
  // A dash that ends above max_speed carries its speed: those spans are dash-affected too.
  const maxSwim = header.swim.max_speed;
  const exits = [];
  for (const st of dashStats) {
    if (st.end === undefined) continue;
    if (st.end + 1 < n) exits.push(speeds[st.end + 1]);
    for (let i = st.end + 1; i < n && !dashSpan[i] && speeds[i] > maxSwim + CARRY_SLACK; i++) dashSpan[i] = true;
  }
  const gaps = dashes.slice(1).map((d, i) => d.t - dashes[i].t);
  const minGap = gaps.length ? Math.min(...gaps) : null;
  const gapRule = header.dash?.min_gap ?? header.dash?.cooldown ?? 0;
  const stamina = (header.version ?? 1) >= 4 && header.dash?.charges !== undefined ? replayStamina(dashes, samples, header) : null;
  const distances = dashStats.map((d) => d.distance);

  const spans = speeds.slice(1).filter((_, i) => !dashSpan[i + 1]);
  const maxSpeed = spans.reduce((a, b) => Math.max(a, b), 0);
  const allSpans = speeds.slice(1);
  const meanSpeed = allSpans.length ? allSpans.reduce((a, b) => a + b, 0) / allSpans.length : 0;
  const maxLoggedSpeed = samples.reduce((a, s) => Math.max(a, len(s.vel)), 0);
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
      gapRule,
      gapOk: minGap === null || minGap >= gapRule - GAP_TOLERANCE,
      emptyDashes: stamina ? stamina.empty : null,
      loggedMismatches: stamina ? stamina.mismatches : null,
      exitLowest: min(exits),
      exitHighest: max(exits),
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
    reloads: analyzeReloads(capture),
    version: header.version ?? 1,
    rules: header.rules ?? null,
    looks: (header.version ?? 1) < 7 ? null : capture.events.filter((e) => e.type === "look").map((e) => ({ t: e.t, look: e.look })),
    run: analyzeRun(capture),
    frames: analyzeFrames(capture),
  };
}

/** Bites less than this far apart (s) share a damage window; the slack keeps tick-time floats 1 s apart out. */
export const DAMAGE_WINDOW = 1;
const WINDOW_SLACK = 1e-6;

// reduce, not spread: a long ride has more samples than a call may take arguments.
const min = (xs) => (xs.length ? xs.reduce((a, b) => Math.min(a, b)) : null);
const max = (xs) => (xs.length ? xs.reduce((a, b) => Math.max(a, b)) : null);

/** The run read from a format-3 capture's events and per-tick state (null before v3). */
export function analyzeRun(capture) {
  const { header, samples, fires } = capture;
  if ((header.version ?? 1) < 3) return null;
  const events = capture.events ?? [];
  const of = (type) => events.filter((e) => e.type === type);
  const last = samples.at(-1);

  const endEvent = of("run_end")[0];
  const waveStarts = of("wave_start").map((e) => ({ wave: e.wave, t: e.t }));

  const spawnTime = new Map(of("spawn").map((e) => [e.id, e.t]));
  const kills = of("kill");
  const killTimes = kills.filter((e) => spawnTime.has(e.id)).map((e) => e.t - spawnTime.get(e.id));

  const hits = of("hit");
  const hitsByTarget = {};
  for (const h of hits) hitsByTarget[h.target] = (hitsByTarget[h.target] ?? 0) + 1;

  // What each bite took is the drop in health it left, not its nominal amount (overkill is 0).
  const bites = of("player_damage");
  let health = header.player.max_health;
  const losses = bites.map((e) => {
    const loss = Math.max(health - e.health, 0);
    health = e.health;
    return { t: e.t, loss };
  });
  let worstWindow = losses.length ? 0 : null;
  for (let i = 0; i < losses.length; i++) {
    let sum = 0;
    for (let j = i; j < losses.length && losses[j].t - losses[i].t < DAMAGE_WINDOW - WINDOW_SLACK; j++) sum += losses[j].loss;
    worstWindow = Math.max(worstWindow, sum);
  }

  return {
    end: endEvent ? { reason: endEvent.reason, survivalTime: endEvent.survival_time, t: endEvent.t } : null,
    highestWave: max([0, ...waveStarts.map((w) => w.wave), ...samples.map((s) => s.wave)]),
    waveStarts,
    spawned: spawnTime.size,
    kills: kills.length,
    timeToKill: { worst: max(killTimes), best: min(killTimes), count: killTimes.length },
    hits: hits.length,
    hitsByTarget,
    accuracy: fires.length ? (100 * hits.length) / fires.length : null,
    damage: { total: losses.reduce((a, b) => a + b.loss, 0), bites: losses.length, worstWindow },
    maxHealth: header.player.max_health,
    minHealth: min([...samples.map((s) => s.health), ...bites.map((e) => e.health)]),
    tissueCount: header.tissue.count,
    tissueDeaths: of("tissue_death").map((e) => ({ unit: e.unit, t: e.t })),
    tissueHealed: of("tissue_healed").map((e) => ({ unit: e.unit, t: e.t })),
    tissueAlive: last ? last.tissue : header.tissue.count,
    oxygen: { min: min(samples.map((s) => s.oxygen)), final: last ? last.oxygen : null, max: header.oxygen.max_level },
    peakBacteria: max(samples.map((s) => s.bacteria)),
  };
}

/** Reload starts from a format-5 capture's events, manual and automatic (null before v5). */
export function analyzeReloads(capture) {
  if ((capture.header.version ?? 1) < 5) return null;
  const reloads = (capture.events ?? []).filter((e) => e.type === "reload");
  const manual = reloads.filter((e) => e.manual).length;
  return { count: reloads.length, manual, automatic: reloads.length - manual };
}

/** Render times over these (ms) are counted: one refresh of a 60 Hz and of a 30 Hz screen. */
const RENDER_LIMITS = [16.7, 33.3];
/** The same for frame times, half a refresh later: v-sync alone makes them jitter round the refresh. */
const FRAME_LIMITS = [25, 50];
/** Render times arrive a few frames late (2 on Vulkan, 5 on OpenGL), so a ride's first ones belong to its loading. */
const LATE_FRAMES = 8;

/** Spread of a list of times in µs, in ms (null for an empty list); percentiles are the nearest rank. */
function spread(us, limits) {
  if (!us.length) return null;
  const ms = Float64Array.from(us, (v) => v / 1000).sort();
  const rank = (p) => ms[Math.ceil(p * ms.length) - 1];
  const over = (limit) => ms.reduce((count, v) => count + (v > limit), 0);
  return { count: ms.length, median: rank(0.5), p95: rank(0.95), p99: rank(0.99), worst: ms.at(-1), over: limits.map((limit) => [over(limit), limit]) };
}

/** GPU times by the look they were drawn in (null before v7), without each switch's late ones. */
function gpuByLook(capture) {
  if (capture.header.version < 7) return null;
  const starts = capture.events.filter((e) => e.type === "look");
  const looks = new Map(starts.map((e) => [e.look, []]));
  starts.forEach((e, i) => {
    const times = capture.frames.gpu_us.slice(e.frame + LATE_FRAMES, starts[i + 1]?.frame);
    looks.get(e.look).push(...times.filter((us) => us > 0));
  });
  return [...looks].map(([look, us]) => ({ look, gpu: spread(us, RENDER_LIMITS) }));
}

/** Frame, render and GPU times from a format-6 capture's drawn frames (null before v6). */
export function analyzeFrames(capture) {
  if ((capture.header.version ?? 1) < 6) return null;
  const { frame_us: frame, cpu_us: cpu, gpu_us: gpu } = capture.frames;
  const measured = gpu.slice(LATE_FRAMES).filter((us) => us > 0);
  const rendered = cpu.slice(LATE_FRAMES);
  const seconds = (count) => frame.slice(0, count).reduce((a, b) => a + b, 0) / 1e6;
  return {
    display: capture.header.display,
    resizes: capture.events.filter((e) => e.type === "window").map((e) => ({ t: e.t, size: e.size })),
    count: frame.length,
    averageFps: frame.length ? frame.length / seconds(frame.length) : null,
    worstAt: seconds(frame.indexOf(max(frame)) + 1),
    time: spread(frame, FRAME_LIMITS),
    cpu: spread(rendered, RENDER_LIMITS),
    gpu: spread(measured, RENDER_LIMITS),
    looks: gpuByLook(capture),
  };
}

const fmt = (v, digits = 3) => (v === null ? "n/a" : v.toFixed(digits));

function formatChoices(r) {
  const rules = r.rules;
  const nextWave = rules?.wave_limit > 0 ? `the next wave once cleared or ${rules.wave_limit} s after the last` : "each wave waits for the last";
  return [
    `rules              ${rules ? `${rules.name}: heals ${rules.heals} a clearing, ${nextWave}, bites ${rules.marks_bites ? "" : "not "}marked` : "today's (no choice before format v8)"}`,
    `look               ${r.looks ? r.looks.map(({ t, look }) => `${look} from ${fmt(t, 1)} s`).join(", ") : "today's (no choice before format v7)"}`,
  ];
}

function formatRun(r) {
  const run = r.run;
  if (!run) return [`run data           none (format v${r.version} capture)`];
  const end = run.end ? `${run.end.reason}, survived ${fmt(run.end.survivalTime, 2)} s`
    : `run not ended (capture covers ${fmt(r.duration, 2)} s)`;
  const waves = run.waveStarts.length
    ? `started ${run.waveStarts.map((w) => `#${w.wave} at ${fmt(w.t, 2)} s`).join(", ")}` : "none started";
  const byTarget = Object.entries(run.hitsByTarget).map(([k, v]) => `${k} ${v}`).join(", ");
  const deaths = run.tissueDeaths.map((d) => `#${d.unit} at ${fmt(d.t, 2)} s`).join(", ");
  const kill = run.timeToKill;
  return [
    `run end            ${end}`,
    `waves              highest ${run.highestWave}; ${waves}`,
    `kills              ${run.kills} of ${run.spawned} spawned`,
    `hits               ${run.hits} of ${r.shots} shots, accuracy ${fmt(run.accuracy, 1)}%${byTarget ? ` (${byTarget})` : ""}`,
    `time to kill       worst ${fmt(kill.worst)} s, best ${fmt(kill.best)} s over ${kill.count} kills (spawn to death)`,
    `damage taken       ${fmt(run.damage.total, 1)} hp over ${run.damage.bites} bites, worst 1 s window ${fmt(run.damage.worstWindow, 1)} hp`,
    `min health         ${fmt(run.minHealth, 1)} of ${fmt(run.maxHealth, 1)} hp`,
    `tissue lost        ${run.tissueDeaths.length} ${run.tissueHealed.length ? `times (${run.tissueCount} units)` : `of ${run.tissueCount}`}${deaths ? `: ${deaths}` : ""}; ${run.tissueAlive} alive at the end`,
    ...(run.tissueHealed.length ? [`tissue healed      ${run.tissueHealed.map((h) => `#${h.unit} at ${fmt(h.t, 2)} s`).join(", ")}`] : []),
    `oxygen             min ${fmt(run.oxygen.min, 1)}, final ${fmt(run.oxygen.final, 1)} (of ${run.oxygen.max})`,
    `peak bacteria      ${run.peakBacteria ?? "n/a"} alive at once`,
  ];
}

function formatSpread(s, worstNote = "") {
  return `median ${fmt(s.median, 2)} ms, 95% within ${fmt(s.p95, 2)}, 99% within ${fmt(s.p99, 2)}, worst ${fmt(s.worst, 2)}${worstNote}; `
    + `${s.over[0][0]} of ${s.count} over ${s.over[0][1]} ms, ${s.over[1][0]} over ${s.over[1][1]} ms`;
}

function formatFrames(r) {
  const f = r.frames;
  if (!f) return ["frame times        none (no frame data before format v6)", "GPU times          none"];
  const { adapter, renderer, window, refresh_hz: refresh, vsync } = f.display;
  const sizes = [window.join("x"), ...f.resizes.map((e) => `${e.size.join("x")} from ${fmt(e.t, 2)} s`)].join(", ");
  const display = `display            ${adapter || "unknown card"}, ${renderer}, window ${sizes}, `
    + `screen ${refresh > 0 ? `${+refresh.toFixed(2)} Hz` : "rate unknown"}, v-sync ${vsync}`;
  if (!f.count) return [display, "frame times        none (no frame was drawn, as in a headless ride)", "GPU times          none"];
  return [
    display,
    `frame rate         average ${fmt(f.averageFps, 1)} fps, median ${fmt(1000 / f.time.median, 1)} fps over ${f.count} frames`,
    `frame time         ${formatSpread(f.time, ` at ${fmt(f.worstAt, 1)} s`)}`,
    `GPU time           ${f.gpu ? formatSpread(f.gpu) : "none (the renderer gave no GPU times)"}`,
    ...(f.looks?.length > 1 ? f.looks.map(({ look, gpu }) => `  in look ${look.padEnd(9)}${gpu ? formatSpread(gpu) : "none"}`) : []),
    `CPU render time    ${f.cpu ? formatSpread(f.cpu) : "none"}`,
  ];
}

export function formatReport(r) {
  const countNote = r.headerSampleCount === r.sampleCount ? "header agrees" : `MISMATCH: header says ${r.headerSampleCount}`;
  const gapNote = r.dash.minGap === null ? "fewer than two dashes"
    : r.dash.gapOk ? `min gap ${fmt(r.dash.gapRule)} s respected`
    : `MISMATCH: under the ${fmt(r.dash.gapRule)} s min gap`;
  const d = r.dash;
  const chargeNote = d.emptyDashes === null ? `n/a (format v${r.version} capture: single cooldown)`
    : d.emptyDashes > 0 ? `MISMATCH: ${d.emptyDashes} of ${d.count} dashes had no charge`
    : d.loggedMismatches > 0 ? `MISMATCH: logged stamina differs from the replay at ${d.loggedMismatches} of ${d.count} dashes`
    : `never dashed with zero charges (${r.dashTunables.charges} charges, ${fmt(r.dashTunables.refill_time)} s refill; logged stamina agrees at ${d.count} dashes)`;
  return [
    `duration          ${fmt(r.duration, 2)} s @ ${r.tickHz} Hz`,
    `samples            ${r.sampleCount} (${countNote})`,
    ...formatChoices(r),
    `tunables           swim ${JSON.stringify(r.swim)} weapon ${JSON.stringify(r.weapon)} dash ${JSON.stringify(r.dashTunables)}`,
    `swim max speed     ${fmt(r.maxSpeed)} m/s from position deltas, dash and carry spans excluded (logged velocity max ${fmt(r.maxLoggedSpeed)}, includes dashes)`,
    `dash peak speed    ${fmt(r.dash.peakSpeed)} m/s`,
    `mean speed         ${fmt(r.meanSpeed)} m/s (all ticks, dashes included)`,
    `time to 90% max    worst ${fmt(r.accel.worst)} s, best ${fmt(r.accel.best)} s over ${r.accel.episodes} from-rest presses (${r.accel.incomplete} released early, ${r.accel.dashExcluded} dash-affected skipped)`,
    `stop distance      worst ${fmt(r.stop.worst)} m from ${fmt(r.stop.worst_from_speed, 2)} m/s over ${r.stop.episodes} releases (${r.stop.incomplete} cut short, ${r.stop.dashExcluded} dash-affected skipped)`,
    `dashes             ${r.dash.count}`,
    `dash distance      shortest ${fmt(r.dash.shortest)} m, longest ${fmt(r.dash.longest)} m (start tick to the tick it ends)`,
    `dash start gap     smallest ${fmt(r.dash.minGap)} s (${gapNote})`,
    `dash charges       ${chargeNote}`,
    `dash exit speed    lowest ${fmt(d.exitLowest)}, highest ${fmt(d.exitHighest)} m/s (first tick after each dash)`,
    `shots fired        ${r.shots}`,
    `reloads            ${r.reloads ? `${r.reloads.count} (${r.reloads.manual} manual, ${r.reloads.automatic} automatic)` : "n/a (no reload data before format v5)"}`,
    ...formatFrames(r),
    ...formatRun(r),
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
