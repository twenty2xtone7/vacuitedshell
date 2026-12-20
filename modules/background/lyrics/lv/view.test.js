// State-machine checks for the QML port, in node.
//   node modules/background/lyrics/lv/view.test.js
// These mirror tests/test_render.cpp: the scroll eases instead of jumping, the exiting
// line fades instead of vanishing, the line scale shrinks instead of snapping, and a click
// on a line seeks to its start.

const Lv = require('./lv.js');
const Layout = require('./layout.js');
const { View } = require('./view.js');

let failures = 0, checks = 0;
function near(a, b, tol, what) {
    checks++;
    if (Math.abs(a - b) > tol) { failures++; console.log(`FAIL ${what}: got ${a}, want ${b} ±${tol}`); }
}
function ok(c, what) {
    checks++;
    if (!c) { failures++; console.log(`FAIL ${what}`); }
}

const measure = (s) => Array.from(s).length * 10;
const style = {
    rem: 10, font_rem: [[0, 3]], line_height: 1.333, letter_spacing_em: 0,
    line_padding_rem: 2, padding_inline: [0, 0], word_gap_em: 0,
    anchor: 0.37, rest_scale: 0.95, active_scale: 1.0, scale_secs: 0.166,
    exit_fade: null, sung_fade: null, scroll_offset: 0.5, early_scroll: 0.54,
    scroll_secs: 0.75, scroll_ease: Lv.SCROLL_EASE,
    fill: 'sweep', sweep_ratio: 1.6, sweep_lead: 0.1, line_fade_secs: 0.33,
    glow_ratio: 1.2, glow_min_secs: 1.2, glow_rem: 0.8, glow_alpha: 0.5,
    long_glow_alpha: 0.5, glow_ease: null, sweep_soft: null
};

// Eight two-second lines, line-synced, so layout is one row each.
const lines = [];
for (let i = 0; i < 8; i++) {
    lines.push({ start: i * 2000, dur: 2000, text: 'line ' + i, parts: [] });
}

function makeView() {
    const v = new View(Lv, Layout);
    v.reset();
    return v;
}

function frameAt(t, now, extra) {
    const f = {
        lines: lines, key: 1, t: t, now: now, playing: true, width: 400, height: 200,
        style: style, scale: 1, sizePx: null, anchor: null, click: null, measure: measure
    };
    return Object.assign(f, extra || {});
}

// ---------------------------------------------------------------- selection
let view = makeView();
let out = view.update(frameAt(1.0, 0.0));
ok(out.active === 0, 'the first line is sung at t = 1');
out = view.update(frameAt(3.0, 0.2));
ok(out.active === 1, 'and the second at t = 3');

// ---------------------------------------------------------------- scroll eases
// A line change scrolls smoothly instead of jumping: ≥ 3 distinct positions, settled by 0.85 s.
view = makeView();
view.update(frameAt(1.0, 0.0));
const startY = view.blocks[2].top;
const ys = [];
let settledAt = null;
for (let i = 1; i <= 60; i++) {
    const now = i / 60;
    out = view.update(frameAt(3.0, now));
    const y = out.blocks[2] ? out.blocks[2].y : null;
    ys.push(y);
    if (settledAt === null && Math.abs(y - (startY - view.scrollTop)) < 0.5) settledAt = now;
}
const distinct = new Set(ys.map((v) => Math.round(v))).size;
ok(distinct >= 3, `the scroll has intermediate positions (${distinct})`);
ok(settledAt !== null && settledAt <= 0.85, `the scroll settles by 0.85 s (at ${settledAt})`);

// ---------------------------------------------------------------- exit fade & line scale
// Played continuously (no seek): line 0 ends at 2.05 s, so its light fades out over
// exit_fade and its scale shrinks back to rest instead of snapping.
view = makeView();
let lits = [];
let scales = [];
for (let i = 0; i <= 180; i++) {
    const t = 1.0 + i / 60;
    const now = i / 60;
    out = view.update(frameAt(t, now));
    if (out.blocks[0]) {
        lits.push(out.blocks[0].lit);
        scales.push(out.blocks[0].scale);
    }
    if (t > 3.0) break;
}
// From the last frame at full light: it only falls, and it is gone by exit_fade.
let peakAt = lits.indexOf(Math.max.apply(null, lits));
lits = lits.slice(peakAt);
scales = scales.slice(peakAt);
ok(lits[0] > 0.95, `the light is full on the exit frame (${lits[0]})`);
let monotonic = true;
for (let i = 1; i < lits.length; i++) if (lits[i] > lits[i - 1] + 1e-6) monotonic = false;
ok(monotonic, 'the light only ever falls');
ok(lits[lits.length - 1] < 0.1, `and is gone by exit_fade (${lits[lits.length - 1]})`);

ok(scales[0] > 0.98, `the exiting line starts near the active scale (${scales[0]})`);
ok(scales[scales.length - 1] < 0.97, `and ends near rest (${scales[scales.length - 1]})`);
ok(new Set(scales.map((v) => v.toFixed(4))).size >= 5,
   'the shrink is eased, not skipped');

// ---------------------------------------------------------------- click to seek
view = makeView();
out = view.update(frameAt(1.0, 0.0));
const target = out.blocks[3];
out = view.update(frameAt(1.0, 1 / 60, { click: { x: 10, y: target.y + 2 } }));
ok(out.seek !== null && Math.abs(out.seek - lines[3].start / 1000) < 1e-9,
   `a click on a line seeks to its start (${out.seek})`);

// ---------------------------------------------------------------- idle
// The view asks for no more frames when nothing moves and nothing plays.
view = makeView();
for (let i = 0; i < 40; i++) view.update(frameAt(1.0, i / 60));
out = view.update(frameAt(1.0, 40 / 60, { playing: false }));
ok(out.animating === false, 'paused and settled, the view stops asking for frames');

console.log(`\n${checks - failures}/${checks} checks passed`);
process.exit(failures === 0 ? 0 : 1);
