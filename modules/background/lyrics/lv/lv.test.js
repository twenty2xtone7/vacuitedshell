// Numeric checks on the ported renderer maths, in node.
//   node modules/background/lyrics/lv/lv.test.js
// Each case mirrors an assertion from ~/lyrics-viewer-cpp/tests/test_render.cpp or a
// formula the C++ view is known by; the numbers are the C++ suite's, not new ones.

const Lv = require('./lv.js');

let failures = 0;
let checks = 0;

function near(actual, expected, tol, what) {
    checks++;
    const ok = Math.abs(actual - expected) <= tol;
    if (!ok) {
        failures++;
        console.log(`FAIL ${what}: got ${actual}, want ${expected} ±${tol}`);
    }
}

function ok(cond, what) {
    checks++;
    if (!cond) {
        failures++;
        console.log(`FAIL ${what}`);
    }
}

// ---------------------------------------------------------------- easing
near(Lv.bezierAt(0, Lv.EASE), 0, 1e-6, 'bezier at 0');
near(Lv.bezierAt(1, Lv.EASE), 1, 1e-6, 'bezier at 1');
let prev = -1;
for (let i = 0; i <= 20; i++) {
    const v = Lv.bezierAt(i / 20, Lv.EASE);
    ok(v >= prev - 1e-6, `bezier monotonic at ${i / 20}`);
    prev = v;
}
// EASE(0.5) for cubic-bezier(.25,.1,.25,1) is ~0.8024
near(Lv.bezierAt(0.5, Lv.EASE), 0.8024, 0.002, 'EASE(0.5)');

// ---------------------------------------------------------------- scroll ramps
// "a line change scrolls smoothly instead of jumping": the 825 ms formula, which is the
// rel = 0 case (750 + ln(2)*80 + 20 ms) — the line being sung.
near(Lv.scrollDuration(0, 10), (750 + Math.log(2) * 80 + 20) / 1000, 1e-9,
     'the sung line itself takes 825 ms');
near(Lv.scrollDuration(-1, 10), 0.770, 1e-9, 'an upcoming line above takes 770 ms');
near(Lv.scrollDuration(-6, 10), 0.870, 1e-9, 'min(i,6) caps the 20 ms step');
ok(Lv.scrollDuration(1, -10) === 0.77, 'a line below, scrolling up, rides the above ramp');
ok(Lv.scrollDuration(2, 10) > 0.825, 'the second line below takes longer');
ok(Lv.isAbove(-1, 10) === true, 'the line above, while scrolling down, is above');
ok(Lv.isAbove(1, 10) === false, 'a line below, while scrolling down, is not');
ok(Lv.isAbove(1, -10) === true, 'a line below, while scrolling up, is above');
ok(Lv.isAbove(-1, -10) === false, 'a line above, while scrolling up, is not');
// A theme curve overrides the ramp (karaoke.cpp curve_duration).
near(Lv.curveDuration(-2, 10, [750, 80, 900, 120, 20]), (750 + Math.log(3) * 80) / 1000, 1e-9,
     'curve_duration, above');
near(Lv.curveDuration(3, 10, [750, 80, 900, 120, 20]), (900 + Math.log(4) * 120 + 60) / 1000, 1e-9,
     'curve_duration, below');
// scroll_secs folds into the ramp: + scroll_secs - 0.75
near(Lv.scrollAnimDuration(-1, 10, { scroll_secs: 1.05 }), 0.770 + 0.3, 1e-9,
     'scroll_secs lengthens the ramp');

// ---------------------------------------------------------------- word look
const style = {
    fill: 'sweep', sweep_ratio: 1.6, sweep_lead: 0.1, sweep_soft: null,
    line_fade_secs: 0.33, glow_ratio: 1.2, glow_min_secs: 1.2, glow_rem: 0.8,
    glow_alpha: 0.5, long_glow_alpha: 0.5, glow_ease: null
};
const word = { start: 10, dur: 0.8, line_synced: false, long_word: false };
const rem = 40;

// Before the word: nothing lights.
let look = Lv.wordLook(word, 9.9, style, [1.4, 1.5], 10, true, rem);
near(look.opacity, 0, 1e-9, 'a word before its time has no light');
near(look.start, -0.2, 1e-9, 'the unsung sweep starts at -0.2');
near(look.end, -0.1, 1e-9, 'and ends at -0.1');

// The sweep begins one lead ahead: at e=0 the ramp is already 0.1 * dur / (dur*ratio).
look = Lv.wordLook(word, 10, style, [1.4, 1.5], 10, true, rem);
const p0 = (0 + 0.8 * 0.1) / (0.8 * 1.6);
near(look.start, Lv.lerp(-0.2, 1.4, p0), 1e-9, 'sweep start after the lead');
near(look.end, Lv.lerp(-0.1, 1.5, p0), 1e-9, 'sweep end after the lead');

// At the end of the ramp the whole word is lit: 1.4 .. 1.5, the 0.1 soft edge.
look = Lv.wordLook(word, 10 + 0.8 * 1.6, style, [1.4, 1.5], 10, true, rem);
near(look.start, 1.4, 1e-6, 'fully swept start');
near(look.end, 1.5, 1e-6, 'fully swept end');

// The soft edge widens when the theme asks for sweep_soft.
const soft = Object.assign({}, style, { sweep_soft: 0.25 });
look = Lv.wordLook(word, 10.4, soft, [1.4, 1.5], 10, true, rem);
near(look.end - look.start, 0.25, 1e-9, 'sweep_soft sets the edge width');

// Line fill lights the whole line from its start, not from each word's.
const lineFill = Object.assign({}, style, { fill: 'line' });
look = Lv.wordLook({ start: 12, dur: 1, line_synced: false, long_word: false }, 10.5, lineFill,
                   [1.4, 1.5], 10, true, rem);
ok(look.opacity > 0, 'a line fill lights words that have not started');

// ---------------------------------------------------------------- glow
// from -> 0 across dur, then nothing.
near(Lv.glowRadius(0, 1.2, 32, Lv.EASE), 32, 1e-9, 'glow starts at its full radius');
near(Lv.glowRadius(1.2, 1.2, 32, Lv.EASE), 0, 1e-9, 'and is gone at dur');
near(Lv.glowRadius(-0.01, 1.2, 32, Lv.EASE), 0, 1e-9, 'no glow before the word');
ok(Lv.glowRadius(0.6, 1.2, 32, Lv.EASE) < 32 && Lv.glowRadius(0.6, 1.2, 32, Lv.EASE) > 0,
   'the glow decays between');

// "the glow decay has no frame-to-frame jumps": max step < 25 % of peak at 60 Hz.
let peak = Lv.glowRadius(0, 1.2, 32, Lv.EASE);
let lastV = peak;
let maxStep = 0;
for (let i = 1; i <= 72; i++) {
    const v = Lv.glowRadius(i / 60, 1.2, 32, Lv.EASE);
    maxStep = Math.max(maxStep, Math.abs(lastV - v));
    lastV = v;
}
ok(maxStep < 0.25 * peak, 'glow decay steps stay under 25 % of peak at 60 Hz');

// An invisible glow colour is skipped entirely.
const dimGlow = Object.assign({}, style, { glow_alpha: 0.01 });
look = Lv.wordLook(word, 10.2, dimGlow, [1.4, 1.5], 10, true, rem);
near(look.glow, 0, 1e-9, 'a glow below GLOW_INVISIBLE draws nothing');

// ---------------------------------------------------------------- letter wave
const waves = Lv.letterWaves(6, 0.8, 0.9);
ok(waves.length === 6, 'one wave per letter');
let waveMonotonic = true;
for (let i = 1; i < waves.length; i++) {
    if (waves[i][0] < waves[i - 1][0]) waveMonotonic = false;
}
ok(waveMonotonic, 'later letters are touched later');

// The crest happens at LETTER_WAVE_CREST of the wave, then it settles back.
const lw = { crest: 0.05, settle: 0.02, secs: 0.9, emphasis: 1.11, rest_scale: 1 };
let f = Lv.letterFloat(waves[2][0] + waves[2][1] * 0.4, waves[2], false, lw);
near(f[0], lw.crest, 0.002, 'a letter reaches its crest at 0.4 of its wave');
near(f[1], 1, 0.002, 'and is back to scale 1 there');
f = Lv.letterFloat(waves[2][0] + waves[2][1], waves[2], true, lw);
near(f[0], lw.settle, 1e-6, 'a long word settles at lw.settle');
near(f[1], 1, 1e-9, 'and at scale 1');
f = Lv.letterFloat(waves[2][0] - 0.1, waves[2], false, lw);
near(f[0], 0, 1e-9, 'an untouched letter has no lift');

// ---------------------------------------------------------------- wobble
ok(Lv.wobble(-0.1, 1)[0] === 0 && Lv.wobble(1.1, 1)[0] === 0, 'wobble is idle outside its window');
const wPeak = Lv.wobble(1 * 0.125, 1);
near(wPeak[0], 0.05, 0.002, 'wobble peaks at 0.05 em');
ok(wPeak[1] > 1.02, 'and scales the group up with it');
near(Lv.wobble(0.75, 1)[0], 0, 1e-9, 'wobble is back to rest at 0.75 of its time');

// ---------------------------------------------------------------- scroll target
const blocks = [];
for (let i = 0; i < 10; i++) blocks.push({ top: i * 100, height: 100, start: i * 2, dur: 2 });
// The active line centred at the anchor: block 4 spans 400..500, centre 450, minus 0.5*300.
near(Lv.scrollTarget(blocks, [4], 4, 4, 300, 0.5, 1000), 300, 1e-9, 'anchor centres the sung line');
// Clamped at the top of the content.
near(Lv.scrollTarget(blocks, [0], 0, 0, 300, 0.5, 1000), 0, 1e-9, 'first line clamps to 0');
// Clamped at the end of the content.
near(Lv.clampScroll(10000, 1000, 300), 700, 1e-9, 'scroll never passes content_h - view_h');
near(Lv.clampScroll(-5, 1000, 300), 0, 1e-9, 'and never goes negative');

// ---------------------------------------------------------------- line look
const lookStyle = { past: [[0.5, 0.1], [0.3, 0.2]], upcoming: [[0.6, 0]], past_line_synced: [], upcoming_line_synced: [] };
near(Lv.lineLook(lookStyle, 0, true, false)[0], 0.5, 1e-9, 'distance 0 reads the past table');
near(Lv.lineLook(lookStyle, 5, true, false)[0], 0.3, 1e-9, 'past the table, the last row holds');
near(Lv.lineLook(lookStyle, 1, false, false)[0], 0.6, 1e-9, 'upcoming reads its own table');

console.log(`\n${checks - failures}/${checks} checks passed`);
process.exit(failures === 0 ? 0 : 1);
