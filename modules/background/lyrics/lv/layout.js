// The viewer's layout pass, ported from ~/lyrics-viewer-cpp/src/ui/karaoke.cpp (relayout,
// :298-446) and src/text/galley.cpp (layout_text, :25-71).
//
// The C++ measures with ImGui's atlas: one advance per code point, no kerning, no shaping.
// QML's Text is shaped, so the caller injects `measure(text) -> width` built from
// TextMetrics prefix deltas; everything below is the C++ arithmetic unchanged.
//
// Runs under node (require) and inside QML (import "layout.js" as Layout).

// One row of glyphs: [{cp, x, advance, spacing}], plus the row's pen width.
// `maxWidth <= 0` or `wrap === false`: one row, however long.
function layoutText(text, spacing, maxWidth, maxRows, wrap, measure) {
    var out = { rows: [], width: 0, height: 0 };
    if (!text) return out;
    var row = { glyphs: [], width: 0 };
    var pen = 0;
    var rows = 1;
    var chars = Array.from(text);
    for (var i = 0; i < chars.length; i++) {
        var ch = chars[i];
        var adv = measure(ch);
        if (wrap && maxWidth > 0 && pen > 0 && pen + adv > maxWidth && rows < maxRows) {
            row.width = pen;
            out.width = Math.max(out.width, pen);
            out.rows.push(row);
            row = { glyphs: [], width: 0 };
            pen = 0;
            rows++;
        }
        row.glyphs.push({ cp: ch.codePointAt(0), x: pen, advance: adv + spacing });
        pen += adv + spacing;
    }
    row.width = pen;
    out.width = Math.max(out.width, pen);
    out.rows.push(row);
    out.height = rows;
    return out;
}

// karaoke.cpp:346-393 — a line's timed parts split into whitespace / non-space runs, the
// part's time pro-rated by character. `line_synced` words carry dur 0 parts.
function wordTokens(line) {
    var words = [];
    var pendingSpace = false;
    var parts = line.parts || [];
    if (!parts.length) {
        words.push({ start: line.start / 1000, dur: line.dur / 1000, text: line.text || "",
                     line_synced: true, space_before: false });
        return words;
    }
    for (var p = 0; p < parts.length; p++) {
        var part = parts[p];
        var text = part.text || "";
        var chars = Array.from(text);
        var n = Math.max(1, chars.length);
        var base = part.start / 1000;
        var span = part.dur / 1000;
        var i = 0;
        while (i < chars.length) {
            var ws = /\s/.test(chars[i]);
            var j = i;
            while (j < chars.length && /\s/.test(chars[j]) === ws) j++;
            var run = chars.slice(i, j).join("");
            var c0 = i, c1 = j;
            i = j;
            if (ws) {
                pendingSpace = pendingSpace || words.length > 0;
                continue;
            }
            words.push({
                start: base + span * (c0 / n),
                dur: span * ((c1 - c0) / n),
                text: run,
                line_synced: part.dur === 0,
                space_before: pendingSpace
            });
            pendingSpace = false;
        }
    }
    return words;
}

// The style's derived numbers for one frame: karaoke.cpp:302-314.
function metrics(style, width, scale, sizePx) {
    var fontRem = (style.font_rem && style.font_rem.length) ? style.font_rem[0][1] : 3;
    var size = sizePx != null ? sizePx : style.rem * fontRem;
    size = Math.max(1, Math.round(size * (scale == null ? 1 : scale)));
    var rem = style.rem * (size / Math.max(1, style.rem * fontRem));
    var padding = rem * (style.line_padding_rem == null ? 2 : style.line_padding_rem);
    var inline = style.padding_inline || [0, 0];
    return {
        size: size,
        rem: rem,
        padding: padding,
        spacing: (style.letter_spacing_em || 0) * size,
        lineH: size * (style.line_height == null ? 1.333 : style.line_height),
        padL: inline[0] * (rem / 10),
        contentW: Math.max(40, width - (inline[0] + inline[1]) * (rem / 10))
    };
}

// karaoke.cpp:298-446 — every line to a block: {top, height, start, dur, instrumental,
// text, words:[{x,y,w,h,start,dur,text,line_synced,bg,long_word,space_before}]}.
function relayout(lines, style, width, scale, sizePx, measure) {
    var m = metrics(style, width, scale, sizePx);
    var blocks = [];
    var top = 0;

    for (var li = 0; li < lines.length; li++) {
        var line = lines[li];
        var block = {
            start: (line.start || 0) / 1000,
            dur: (line.dur || 0) / 1000,
            instrumental: !!line.instrumental,
            text: line.text || "",
            top: top,
            height: 0,
            words: []
        };

        if (block.instrumental) {
            block.height = m.size * 1.2 + m.padding;
            top += block.height;
            blocks.push(block);
            continue;
        }

        var words = wordTokens(line);
        var spaceW = Math.max(measure(" "), m.size * 0.25) + (style.word_gap_em || 0) * m.size;

        for (var wi = 0; wi < words.length; wi++) {
            var w = words[wi];
            // A word-timed word never wraps (max_width 0); a line-synced one wraps at
            // content_w into at most 8 rows (karaoke.cpp:377/389).
            var galley = w.line_synced
                ? layoutText(w.text, m.spacing, m.contentW, 8, true, measure)
                : layoutText(w.text, m.spacing, 0, 1, false, measure);
            w.galley = galley;
            w.w = galley.rows.length ? galley.rows[0].width : 0;
            w.h = m.lineH * galley.rows.length;
            w.long_word = w.dur > 1.5;
            w.bg = !!w.bg;
        }

        // Flow the words into rows (karaoke.cpp:395-417).
        var pen = 0, rowH = m.size, rowW = 0;
        var rowWidths = [], rowStart = [0];
        for (var k = 0; k < words.length; k++) {
            var first = rowStart[rowStart.length - 1] === k;
            var sp = (first || !words[k].space_before) ? 0 : spaceW;
            var adv = words[k].w + sp;
            if (pen > 0 && pen + adv > m.contentW) {
                rowWidths.push(pen);
                rowStart.push(k);
                pen = 0;
                rowH += m.lineH;
            }
            pen += (rowStart[rowStart.length - 1] === k) ? words[k].w : adv;
        }
        rowWidths.push(pen);
        if (rowWidths.length > 1) rowH += m.lineH;

        var blockH = Math.max(m.lineH, rowH);
        block.height = blockH + m.padding * 2;

        // Place them: each row starts at the inline padding (karaoke.cpp:419-435).
        var row = 0, pen2 = 0;
        var rowY = (blockH - rowWidths.length * m.lineH) * 0.5;
        for (var q = 0; q < words.length; q++) {
            if (row + 1 < rowStart.length && q >= rowStart[row + 1]) {
                row++;
                pen2 = 0;
                rowY += m.lineH;
            }
            var firstOfRow = rowStart[row] === q;
            var sp2 = (firstOfRow || !words[q].space_before) ? 0 : spaceW;
            words[q].x = m.padL + pen2 + sp2;
            words[q].y = rowY + (m.lineH - words[q].h) * 0.5;
            pen2 += words[q].w + sp2;
        }
        block.words = words;
        top += block.height;
        blocks.push(block);
    }

    return { blocks: blocks, contentH: top, metrics: m };
}

if (typeof module !== "undefined" && module.exports) {
    module.exports = {
        layoutText: layoutText, wordTokens: wordTokens, metrics: metrics, relayout: relayout
    };
}
