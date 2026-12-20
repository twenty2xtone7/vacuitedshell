// The viewer's state machine, ported from ~/lyrics-viewer-cpp/src/ui/karaoke.cpp (View::show,
// :448-796). It owns selection, exit stamps, the scroll target and its animations, line
// scale and the lit-layer opacity, and hands the QML layer one model per frame.
//
// Constructed with the two pure libraries so the same code runs in QML and in node:
//   var view = new View(Lv, Layout);

function View(Lv, Layout) {
    this.Lv = Lv;
    this.Layout = Layout;
    this.reset();
}

View.prototype.reset = function () {
    this.blocks = [];
    this.states = [];
    this.scrolls = [];
    this.lastScroll = [];
    this.scrollTop = 0;
    this.scrollSet = false;
    this.active = -1;
    this.contentH = 0;
    this.layoutKey = null;
    this.layoutWidth = -1;
    this.lastT = 0;
    this.lastWall = 0;
    this.lastPlaying = false;
    this.exitSecs = 0.5;
    this.exitDelay = 0;
};

// One frame. `frame` = {lines, key, t, now, playing, width, height, style, scale, sizePx,
// anchor, click:{x,y}, measure}.
// Returns {animating, seek, active, blocks:[{y, scale, lit, block}]}.
View.prototype.update = function (frame) {
    var Lv = this.Lv;
    var s = frame.style;
    var out = { animating: false, seek: null, active: -1, blocks: [] };

    // 1. layout, cached on (key, width).
    if (!this.blocks.length || this.layoutKey !== frame.key ||
        Math.abs(this.layoutWidth - frame.width) > 0.5) {
        var laid = this.Layout.relayout(frame.lines, s, frame.width, frame.scale, frame.sizePx, frame.measure);
        this.blocks = laid.blocks;
        this.contentH = laid.contentH;
        this.metrics = laid.metrics;
        this.states = this.blocks.map(function () { return { selected: false, exit: null, exitT: 0 }; });
        this.scrollSet = false;
        this.scrolls = [];
        this.lastScroll = [];
        this.layoutKey = frame.key;
        this.layoutWidth = frame.width;
    }

    var blocks = this.blocks;
    var states = this.states;
    var n = blocks.length;
    if (!n) return out;

    var richsync = !!frame.richsync;
    var t = frame.t + (richsync ? Lv.RICHSYNC_OFFSET : Lv.LINE_OFFSET);
    var now = frame.now;

    // 2. Jump detection: paused time does not look like a seek.
    var drift = (frame.playing && this.lastPlaying)
        ? t - this.lastT - (now - this.lastWall)
        : t - this.lastT;
    var jumped = Math.abs(drift) > Lv.TIME_JUMP || this.lastWall === 0;
    this.lastPlaying = !!frame.playing;
    this.lastT = t;
    this.lastWall = now;

    // 3. Selection and the exit stamps.
    this.exitSecs = s.exit_fade ? Math.max(0.01, s.exit_fade[0]) : Lv.FADE_OUT;
    this.exitDelay = s.exit_fade ? s.exit_fade[1] : 0;
    var early = frame.playing ? 2.0 : 0.0;
    var activeReal = -1;
    for (var i = 0; i < n; i++) {
        var b = blocks[i];
        var next = (i + 1 < n) ? blocks[i + 1].start : Infinity;
        var end = Math.max(next, b.start + b.dur + 0.05);
        var st = states[i];
        var selected = t + early >= b.start && t < end;
        if (selected && !st.selected) {
            st.selected = true;
            st.exit = null;
        } else if (!selected && st.selected) {
            st.selected = false;
            var stale = end + Lv.FADE_OUT + 0.05;
            st.exit = ((frame.playing || jumped) && t <= stale) ? now : null;
            st.exitT = t;
        } else if (!selected && jumped) {
            st.exit = null;
        }
        if (st.exit !== null && (now - st.exit) > Math.max(this.exitSecs + this.exitDelay, s.scale_secs || 0.166)) {
            st.exit = null;
        }
        if (st.exit !== null) out.animating = true;
        if (selected && activeReal < 0) activeReal = i;
    }

    // 4. The lines the scroll follows.
    var scrollTime = t + (s.scroll_offset == null ? 0.5 : s.scroll_offset);
    var active = [];
    for (var a = 0; a < n; a++) {
        var ba = blocks[a];
        var na = (a + 1 < n) ? blocks[a + 1].start : Infinity;
        if (scrollTime >= ba.start - (s.early_scroll == null ? 0.54 : s.early_scroll) &&
            (scrollTime < na || scrollTime < ba.start + ba.dur)) {
            active.push(a);
        }
    }
    if (!active.length) active.push(0);

    // 5. A lyric only scrolls when the sung line changes, or on a seek.
    var newLyric = jumped;
    for (var q = 0; q < active.length; q++) {
        var idx = active[q];
        if (scrollTime >= blocks[idx].start && this.lastScroll.indexOf(idx) === -1) newLyric = true;
    }

    this.active = activeReal;

    // 6. The lines still being sung, and the one the view anchors to.
    var sung = [];
    for (var k = 0; k < active.length; k++) {
        var bi = blocks[active[k]];
        if (scrollTime < bi.start + bi.dur - Lv.ENDING_THRESHOLD || k === active.length - 1) sung.push(active[k]);
    }
    if (!sung.length) sung = active;

    var anchorLine = sung[sung.length - 1];
    for (var r = sung.length - 1; r >= 0; r--) {
        var br = blocks[sung[r]];
        if (br.start <= scrollTime && scrollTime < br.start + br.dur) { anchorLine = sung[r]; break; }
    }
    if (!(blocks[anchorLine].start <= scrollTime)) {
        anchorLine = sung[0];
        for (var r2 = sung.length - 1; r2 >= 0; r2--) {
            if (blocks[sung[r2]].start <= scrollTime) { anchorLine = sung[r2]; break; }
        }
    }

    // 7. Scroll target and the animation it starts.
    var anchor = frame.anchor == null ? s.anchor : frame.anchor;
    var target = Lv.scrollTarget(blocks, sung, anchorLine, active[active.length - 1],
                                 frame.height, anchor, this.contentH);
    if (!this.scrollSet) {
        this.scrollTop = target;
        this.scrollSet = true;
        this.lastScroll = active.slice();
    } else if (newLyric) {
        if (Math.abs(target - this.scrollTop) > 2.0) {
            this.scrolls.push({ start: now, delta: target - this.scrollTop, active: active[active.length - 1] });
            this.scrollTop = target;
        }
        this.lastScroll = active.slice();
    }
    var self = this;
    this.scrolls = this.scrolls.filter(function (anim) { return now - anim.start < 2.0; });
    out.animating = out.animating || this.scrolls.length > 0;
    if (frame.playing) out.animating = true;

    // 8. Per line: its y (with the scroll animations), its scale, its lit opacity.
    var originY = -this.scrollTop;
    var scaleEase = s.scale_ease || Lv.EASE;
    var scaleExitEase = s.scale_exit_ease || scaleEase;
    var scrollEase = s.scroll_ease || Lv.SCROLL_EASE;

    for (var li = 0; li < n; li++) {
        var block = blocks[li];
        var dy = 0;
        for (var ai = 0; ai < this.scrolls.length; ai++) {
            var anim = this.scrolls[ai];
            var rel = li - anim.active;
            var dur = Lv.scrollAnimDuration(rel, anim.delta, s);
            var p = Math.min(1, Math.max(0, (now - anim.start) / Math.max(0.01, dur)));
            dy += anim.delta * (1 - Lv.bezierAt(p, scrollEase));
        }
        var y = originY + block.top + dy;
        if (y > frame.height + 40 || y + block.height < -40) { out.blocks.push(null); continue; }

        var st2 = states[li];
        var lineScale = s.rest_scale == null ? 0.95 : s.rest_scale;
        if (st2.selected && t >= block.start) {
            var kk = Lv.bezierAt((t - block.start) / Math.max(0.001, s.scale_secs || 0.166), scaleEase);
            lineScale = Lv.lerp(lineScale, s.active_scale == null ? 1 : s.active_scale, kk);
            if (t < block.start + (s.scale_secs || 0.166)) out.animating = true;
        } else if (st2.exit !== null) {
            var ek = Lv.bezierAt((now - st2.exit) / Math.max(0.001, s.scale_secs || 0.166), scaleExitEase);
            lineScale = Lv.lerp(s.active_scale == null ? 1 : s.active_scale, lineScale, ek);
            if (now < st2.exit + (s.scale_secs || 0.166)) out.animating = true;
        }

        // The lit layer's opacity: full while sung, eased back over exit_fade after it ends.
        var endAlpha = s.sung_fade ? s.sung_fade[0] : 0;
        var lit = 0;
        if (st2.exit !== null) {
            var lp = Math.min(1, Math.max(0, (now - st2.exit - this.exitDelay) / this.exitSecs));
            lit = Lv.lerp(1, endAlpha, Lv.bezierAt(lp, Lv.EASE));
        } else if (li === activeReal) {
            lit = 1;
        }

        // The click a line answers with: its own start (karaoke.cpp:654-658).
        if (frame.click && out.seek === null && !block.instrumental &&
            frame.click.x >= 0 && frame.click.x <= frame.width &&
            frame.click.y >= y && frame.click.y <= y + block.height) {
            out.seek = block.start;
        }

        out.blocks.push({ y: y, scale: lineScale, lit: lit, selected: st2.selected, index: li });
    }

    out.active = activeReal;
    return out;
};

if (typeof module !== "undefined" && module.exports) {
    module.exports = { View: View };
}
