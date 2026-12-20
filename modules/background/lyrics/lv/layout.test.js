// Layout checks for the QML port, in node.
//   node modules/background/lyrics/lv/layout.test.js
// Mirrors the C++ suite's geometry assertions (tests/test_render.cpp): spaces keep their
// width, every row starts at the inline padding, long lines wrap and nothing overflows.

const Layout = require('./layout.js');

let failures = 0, checks = 0;
function near(a, b, tol, what) {
    checks++;
    if (Math.abs(a - b) > tol) { failures++; console.log(`FAIL ${what}: got ${a}, want ${b} ±${tol}`); }
}
function ok(c, what) {
    checks++;
    if (!c) { failures++; console.log(`FAIL ${what}`); }
}

// A deterministic stand-in for TextMetrics: 10 px per character, no kerning (the C++ shaped
// nothing either — layout_text sums one advance per code point).
const measure = (s) => Array.from(s).length * 10;

const style = {
    rem: 10, font_rem: [[0, 3]], line_height: 1.333, letter_spacing_em: 0,
    line_padding_rem: 2, padding_inline: [0, 0], word_gap_em: 0
};

// ---------------------------------------------------------------- metrics
const m = Layout.metrics(style, 400, 1, null);
near(m.size, 30, 1e-9, 'size = rem * font_rem');
near(m.rem, 10, 1e-9, 'rem is unchanged at the default size');
near(m.lineH, 30 * 1.333, 1e-9, 'line height');
near(m.padding, 20, 1e-9, 'line padding');
near(m.contentW, 400, 1e-9, 'content width with no inline padding');

// ---------------------------------------------------------------- spaces
// TTML gives the space its own part; the words must not merge ("I don'" / "tknowhimwell"
// in PORT.md bug 6 was a placement pass that forgot the space).
const spaced = {
    start: 0, dur: 3000, text: "I don't know him well",
    parts: [
        { start: 0, dur: 300, text: "I" },
        { start: 300, dur: 100, text: " " },
        { start: 400, dur: 400, text: "don't" },
        { start: 800, dur: 100, text: " " },
        { start: 900, dur: 300, text: "know" },
        { start: 1200, dur: 100, text: " " },
        { start: 1300, dur: 300, text: "him" },
        { start: 1600, dur: 100, text: " " },
        { start: 1700, dur: 800, text: "well" }
    ]
};
let out = Layout.relayout([spaced], style, 400, 1, null, measure);
ok(out.blocks.length === 1, 'one line, one block');
let words = out.blocks[0].words;
ok(words.length === 5, 'five tokens: the spaces are not words');
for (let i = 1; i < words.length; i++) {
    const gap = words[i].x - (words[i - 1].x + words[i - 1].w);
    ok(gap >= 3 && gap <= 40, `space ${i} keeps its width (got ${gap})`);
}
near(words[1].x - (words[0].x + words[0].w), 10, 1e-9, 'the gap is exactly one measured space');

// A trailing space at the end of a part separates it from the next word (enhanced LRC's
// "hold on " shape sits mid-line); a space after the last word has nothing to separate.
const trailing = {
    start: 0, dur: 2000, text: "hold on",
    parts: [{ start: 0, dur: 1000, text: "hold " }, { start: 1000, dur: 1000, text: "on" }]
};
out = Layout.relayout([trailing], style, 400, 1, null, measure);
const tw = out.blocks[0].words;
near(tw[1].x - (tw[0].x + tw[0].w), 10, 1e-9, 'a trailing space still separates the words');

// ---------------------------------------------------------------- left edge
ok(words[0].x === 0, 'the first word sits at the inline padding');
const inset = Object.assign({}, style, { padding_inline: [1, 1] });
out = Layout.relayout([spaced], inset, 400, 1, null, measure);
// padding_inline is in tenths of a rem: [1,1] with rem 10 puts the text 1 px in.
near(out.blocks[0].words[0].x, 1 * (10 / 10), 1e-6, 'inline padding moves the first word');

// ---------------------------------------------------------------- wrapping
// A line-synced text wraps at content_w into at most 8 rows.
const long = { start: 0, dur: 4000, text: "a".repeat(100), parts: [] };
out = Layout.relayout([long], style, 200, 1, null, measure);
const rows = out.blocks[0].words[0].galley.rows;
ok(rows.length > 1 && rows.length <= 8, `a long line wraps (${rows.length} rows)`);
for (const r of rows) ok(r.width <= 200 + 1e-6, `row width ${r.width} stays inside content_w`);

// Word-timed words never wrap, however long.
const oneWord = { start: 0, dur: 1000, parts: [{ start: 0, dur: 1000, text: "a".repeat(60) }] };
out = Layout.relayout([oneWord], style, 200, 1, null, measure);
ok(out.blocks[0].words[0].galley.rows.length === 1, 'a timed word is laid out on one row');

// ---------------------------------------------------------------- blocks
// Heights stack, and content_h is their sum.
const two = [
    { start: 0, dur: 1000, text: "one", parts: [] },
    { start: 1000, dur: 1000, text: "two", parts: [] }
];
out = Layout.relayout(two, style, 400, 1, null, measure);
near(out.blocks[1].top, out.blocks[0].height, 1e-9, 'the second block starts where the first ends');
near(out.contentH, out.blocks[0].height + out.blocks[1].height, 1e-9, 'content_h is the stack');
ok(out.blocks[0].height >= m.lineH + 2 * m.padding, 'a block is at least one line plus padding');

// An instrumental break has its own height and no words.
out = Layout.relayout([{ start: 0, dur: 5000, instrumental: true }], style, 400, 1, null, measure);
ok(out.blocks[0].words.length === 0, 'an instrumental line has no words');
near(out.blocks[0].height, m.size * 1.2 + m.padding, 1e-9, 'and its own height');

// ---------------------------------------------------------------- timings
// Part times are pro-rated by character: a 4-char run of a 2 s part takes 0.5 s per char.
const timed = { start: 0, dur: 2000, text: "abcd", parts: [{ start: 0, dur: 2000, text: "abcd" }] };
out = Layout.relayout([timed], style, 400, 1, null, measure);
ok(out.blocks[0].words.length === 1, 'one run');
near(out.blocks[0].words[0].start, 0, 1e-9, 'the run starts with its part');
near(out.blocks[0].words[0].dur, 2, 1e-9, 'and spans it');

console.log(`\n${checks - failures}/${checks} checks passed`);
process.exit(failures === 0 ? 0 : 1);
