// The lyric viewer's maths, ported from ~/lyrics-viewer-cpp (lv::View and friends).
//
// This file is the single home of the algorithms: easing, the per-word fill, the glow
// radius, the scroll ramps, the letter wave, the wobble and the scroll target. It is
// written to run both inside QML (import "lv.js" as Lv) and under node (require), so the
// numeric behaviour can be tested headlessly against the C++ suite's assertions.
// Every formula and constant is traced to src/ui/karaoke.cpp; keep it that way.

// ---------------------------------------------------------------- constants
// karaoke.cpp:13-27
var RICHSYNC_OFFSET = 0.150;
var LINE_OFFSET = 0.115;
var ENDING_THRESHOLD = 0.5;
var TIME_JUMP = 0.5;
var SWIPE_LEAD = 0.1;
var SWIPE_DURATION = 1.6;
var SWIPE_START = [-0.2, 1.4];
var SWIPE_END = [-0.1, 1.5];
var GLOW_RATIO = 1.2;
var GLOW_MIN = 1.2;
var FADE_OUT = 0.5;
var LETTER_WAVE_CREST = 0.4;
var LONG_WORD = 1.5;
var GLOW_INVISIBLE = 0.02;

// ---------------------------------------------------------------- easing
// style/motion.hpp: Bezier::at — eight Newton steps, then bisection.
function bezierAt(x, c) {
    var x1 = c[0], y1 = c[1], x2 = c[2], y2 = c[3];
    if (x <= 0) return 0;
    if (x >= 1) return 1;
    function curve(t, a, b) {
        var u = 1 - t;
        return 3 * u * u * t * a + 3 * u * t * t * b + t * t * t;
    }
    function slope(t, a, b) {
        var u = 1 - t;
        return 3 * u * u * a + 6 * u * t * (b - a) + 3 * t * t * (1 - b);
    }
    var t = x;
    for (var i = 0; i < 8; i++) {
        var e = curve(t, x1, x2) - x;
        if (Math.abs(e) < 1e-6) return curve(t, y1, y2);
        var d = slope(t, x1, x2);
        if (Math.abs(d) < 1e-6) break;
        t = Math.min(1, Math.max(0, t - e / d));
    }
    var lo = 0, hi = 1;
    t = x;
    for (var k = 0; k < 40; k++) {
        var v = curve(t, x1, x2);
        if (Math.abs(v - x) < 1e-6) break;
        if (v < x) lo = t; else hi = t;
        t = (lo + hi) * 0.5;
    }
    return curve(t, y1, y2);
}

var EASE = [0.25, 0.1, 0.25, 1.0];
var EASE_IN = [0.42, 0.0, 1.0, 1.0];
var EASE_OUT = [0.0, 0.0, 0.58, 1.0];
var EASE_IN_OUT = [0.42, 0.0, 0.58, 1.0];
var SCROLL_EASE = [0.86, 0.0, 0.2, 1.0];

function lerp(a, b, t) { return a + (b - a) * t; }

function easeOut(t) {
    t = Math.min(1, Math.max(0, t));
    var u = 1 - t;
    return 1 - u * u * u;
}

function easeInOut(t) {
    t = Math.min(1, Math.max(0, t));
    return t < 0.5 ? 4 * t * t * t : 1 - Math.pow(-2 * t + 2, 3) / 2;
}

function clamp01(v) { return v < 0 ? 0 : (v > 1 ? 1 : v); }

// ---------------------------------------------------------------- glow
// karaoke.cpp glow_radius: from -> 0 with `ease`, then gone.
function glowRadius(e, dur, from, easeCurve) {
    if (e < 0 || e >= dur) return 0;
    return from * (1 - bezierAt(e / dur, easeCurve || EASE));
}

// ---------------------------------------------------------------- word look
// karaoke.cpp word_look: opacity, the two sweep cuts (fractions of the word box), glow.
// `w` mirrors lv::Word: {start, dur, text, line_synced, bg, long_word}.
// `style` mirrors lv::LyricStyle (snake_case, as in style/preset.hpp).
function wordLook(w, t, style, sweepEnd, lineStart, live, rem) {
    var glowAlpha = w.long_word ? style.long_glow_alpha : style.glow_alpha;
    var none = { opacity: 0, start: SWIPE_START[0], end: SWIPE_END[0], glow: 0, glowAlpha: glowAlpha };
    var full = { opacity: 1, start: SWIPE_START[1], end: SWIPE_END[1], glow: 0, glowAlpha: glowAlpha };
    if (!live) return none;
    var glowEase = style.glow_ease || EASE;
    var glowRem = glowAlpha < GLOW_INVISIBLE ? 0 : (style.glow_rem || 0) * rem;

    var e = t - (style.fill === "line" ? lineStart : w.start);
    if (e < 0) return none;

    if (style.fill === "line" || style.fill === "word") {
        var d = style.fill === "word" ? 0.18 : Math.max(0.01, style.line_fade_secs || 0.33);
        var p = bezierAt(e / d, EASE);
        return { opacity: p, start: SWIPE_START[1], end: SWIPE_END[1],
                 glow: glowRadius(e, style.glow_min_secs, glowRem, glowEase), glowAlpha: glowAlpha };
    }

    if (w.line_synced) {
        var ps = bezierAt(e / Math.max(0.01, style.line_fade_secs || 0.33), EASE);
        return { opacity: ps, start: SWIPE_START[1], end: SWIPE_END[1],
                 glow: glowRadius(e, style.glow_min_secs, glowRem, glowEase), glowAlpha: glowAlpha };
    }

    var dur = Math.max(0, w.dur);
    var sd = dur * Math.max(0.01, style.sweep_ratio || 1.6);
    var sweep = sd <= 0 ? 1 : clamp01((e + dur * Math.max(0, style.sweep_lead == null ? SWIPE_LEAD : style.sweep_lead)) / sd);
    var look = { opacity: 1, start: 0, end: 0, glow: 0, glowAlpha: glowAlpha };
    look.start = lerp(SWIPE_START[0], sweepEnd[0], sweep);
    look.end = (style.sweep_soft && style.sweep_soft > 0)
        ? look.start + style.sweep_soft
        : lerp(SWIPE_END[0], sweepEnd[1], sweep);
    look.glow = glowRadius(e, Math.max(dur * (style.glow_ratio || GLOW_RATIO), style.glow_min_secs),
                           glowRem, glowEase);
    look.glowAlpha = glowAlpha;
    return look;
}

// ---------------------------------------------------------------- letter wave
// karaoke.cpp letter_waves: (delay, duration) per letter on the default swipe ramp.
function letterWaves(n, d, floatSecs) {
    var out = [];
    var sd = d * SWIPE_DURATION;
    var lead = d * SWIPE_LEAD;
    var rise = floatSecs * LETTER_WAVE_CREST;
    for (var i = 0; i < n; i++) {
        if (sd <= 0) { out.push([0, floatSecs]); continue; }
        var sf = SWIPE_START[0], st = SWIPE_START[1];
        var ef = SWIPE_END[0], et = SWIPE_END[1];
        var begin = Math.min(sd, Math.max(0, sd * (i / n - ef) / (et - ef)));
        var finish = Math.min(sd, Math.max(0, sd * ((i + 1) / n - sf) / (st - sf)));
        var dur = Math.max(0.001, finish - begin);
        var touched = begin - lead;
        var lit = touched + dur;
        if (lit - rise > touched) out.push([touched, (lit - touched) / LETTER_WAVE_CREST]);
        else out.push([lit - rise, floatSecs]);
    }
    return out;
}

// karaoke.cpp letter_float: (lift in em, scale) for one letter this frame.
function letterFloat(e, wave, longWord, lw) {
    var p = (e - wave[0]) / wave[1];
    if (p < 0) return [0, lw.rest_scale == null ? 1 : lw.rest_scale];
    var t = Math.min(1, p);
    var peak = longWord ? lw.emphasis : 1;
    var restScale = lw.rest_scale == null ? 1 : lw.rest_scale;
    if (t < LETTER_WAVE_CREST) {
        var k = easeInOut(t / LETTER_WAVE_CREST);
        return [lw.crest * k, lerp(restScale, peak, k)];
    }
    var k2 = easeOut((t - LETTER_WAVE_CREST) / (1 - LETTER_WAVE_CREST));
    return [lerp(lw.crest, lw.settle, k2), lerp(peak, 1, k2)];
}

// karaoke.cpp wobble: the group's sideways pop — (translateX in em, scaleX).
function wobble(e, secs) {
    if (!(e >= 0 && e < secs)) return [0, 1];
    var p = bezierAt(e / secs, EASE);
    var peakX = 0.05, peakS = 1.025;
    if (p < 0.125) {
        var k = p / 0.125;
        return [peakX * k, lerp(1, peakS, k)];
    }
    if (p < 0.75) {
        var k2 = easeInOut((p - 0.125) / 0.625);
        return [lerp(peakX, 0, k2), lerp(peakS, 1, k2)];
    }
    return [0, 1];
}

// ---------------------------------------------------------------- scroll timing
function isAbove(rel, delta) {
    var up = delta < 0;
    return (rel < 0 && !up) || (rel > 0 && up);
}

// A theme's scroll_curve: seconds for a line `rel` lines from the sung one.
function curveDuration(rel, delta, c) {
    var i = Math.abs(rel);
    var log = Math.log(i + 1);
    var ms = isAbove(rel, delta) ? c[0] + log * c[1]
                                 : c[2] + log * c[3] + i * c[4];
    return ms / 1000;
}

// The extension's own ramp when the theme names no curve.
function scrollDuration(rel, delta) {
    var above = isAbove(rel, delta);
    var i = Math.abs(rel);
    if (above) return (750 + Math.min(i, 6) * 20) / 1000;
    return (750 + Math.log(i + 2) * 80 + (i + 1) * 20) / 1000;
}

function scrollAnimDuration(rel, delta, style) {
    if (style && style.scroll_curve) return curveDuration(rel, delta, style.scroll_curve);
    return scrollDuration(rel, delta) + ((style && style.scroll_secs) || 0.75) - 0.75;
}

// ---------------------------------------------------------------- line look
// karaoke.cpp line_look: opacity and blur by distance from the active line.
function lineLook(style, distance, past, lineSynced) {
    var table = past
        ? (lineSynced && style.past_line_synced && style.past_line_synced.length ? style.past_line_synced : style.past)
        : (lineSynced && style.upcoming_line_synced && style.upcoming_line_synced.length ? style.upcoming_line_synced : style.upcoming);
    if (!table || !table.length) return [1, 0];
    var i = Math.min(Math.max(0, distance), table.length - 1);
    return [table[i][0], table[i][1]];
}

// ---------------------------------------------------------------- scroll target
// karaoke.cpp 530-570: computeActiveLinesScrollTop plus the five clamps.
// `blocks` = [{top, height, start, dur}], `sung`/`active` = index arrays.
function scrollTarget(blocks, sung, anchorLine, last, viewH, anchor, contentH) {
    if (!sung.length) return 0;
    var centre = 0;
    for (var k = 0; k < sung.length; k++) {
        var b = blocks[sung[k]];
        centre += b.top + b.height / 2;
    }
    centre /= sung.length;

    var offset = viewH * anchor;
    var top = centre - offset;
    top = Math.max(top, blocks[last].top + blocks[last].height - viewH);
    top = Math.min(top, blocks[last].top);
    top = Math.min(top, blocks[sung[0]].top);
    top = Math.max(top, blocks[anchorLine].top + blocks[anchorLine].height - viewH);
    top = Math.min(top, blocks[anchorLine].top);
    return clampScroll(top, contentH, viewH);
}

function clampScroll(top, contentH, viewH) {
    return Math.min(Math.max(top, 0), Math.max(0, contentH - viewH));
}

// ---------------------------------------------------------------- exports
if (typeof module !== "undefined" && module.exports) {
    module.exports = {
        RICHSYNC_OFFSET: RICHSYNC_OFFSET, LINE_OFFSET: LINE_OFFSET,
        ENDING_THRESHOLD: ENDING_THRESHOLD, TIME_JUMP: TIME_JUMP,
        SWIPE_LEAD: SWIPE_LEAD, SWIPE_DURATION: SWIPE_DURATION,
        SWIPE_START: SWIPE_START, SWIPE_END: SWIPE_END,
        GLOW_RATIO: GLOW_RATIO, GLOW_MIN: GLOW_MIN, FADE_OUT: FADE_OUT,
        LETTER_WAVE_CREST: LETTER_WAVE_CREST, LONG_WORD: LONG_WORD,
        GLOW_INVISIBLE: GLOW_INVISIBLE,
        EASE: EASE, SCROLL_EASE: SCROLL_EASE,
        bezierAt: bezierAt, lerp: lerp, easeOut: easeOut, easeInOut: easeInOut,
        glowRadius: glowRadius, wordLook: wordLook,
        letterWaves: letterWaves, letterFloat: letterFloat, wobble: wobble,
        isAbove: isAbove, curveDuration: curveDuration, scrollDuration: scrollDuration,
        scrollAnimDuration: scrollAnimDuration, lineLook: lineLook,
        scrollTarget: scrollTarget, clampScroll: clampScroll
    };
}
