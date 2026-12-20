# Porting the C++ viewer to QML-native

The desktop lyrics renderer becomes a QML/JS implementation of the viewer in
`~/lyrics-viewer-cpp` (`lv::View` and everything it depends on). The C++ tree is the source of
truth for behaviour: same algorithms, same constants, same state transitions. The Qt/C++ plugin
bridge (`LyricsCanvas`, `QQuickFramebufferObject`, ImGui, the OpenGL FBO) is abandoned and removed;
`CPP-PORT.md` is kept only as the record of that attempt.

What stays: the `Lyrics` service and providers, `Players`, the config surface, the popover, the
Nexus page, the overlay window, the widget's own position integrator.

---

## 1. Subsystem map

| # | Subsystem | C++ (source of truth) | Behaviour to reproduce | QML technology |
|---|---|---|---|---|
| 1 | Data model | `include/lyrics/model.hpp` | `Line{start,dur,text,parts,bg,instrumental,agent}`, `Part{start,dur,text,bg}`, `Sync{None,Line,Word}` | existing `Lyrics.richLines` (`groups`/`syllables`/`trailingSpace`/`isWordSynced`) — no new data |
| 2 | Frame contract | `include/ui/karaoke.hpp` `Frame`, `Out` | `t` (song), `now` (wall), `playing`, `size`, `style`, `accent`, `scale`, `size_px`, `padding`, `anchor`; out `animating`, `seek`, `active_h` | one `QtObject` "view state" + JS update; `animating` drives a `FrameAnimation` |
| 3 | Text layout | `src/text/galley.cpp` | per-codepoint advance, **no kerning, no shaping**; `letter_spacing` added per glyph; wrap = start a new row when `pen + advance > max_width` and `rows < max_rows` | `TextMetrics.advanceWidth(prefix)` deltas → per-char advances in JS, cached per (font, size, string) |
| 4 | Blocks / words | `karaoke.cpp` `relayout` | parts → whitespace/non-space runs, time pro-rated by character; `space_w = max(space advance, 0.25em) + word_gap_em`; rows flow left at `pad_l`; block height `line_h + 2·padding`; `content_h` | JS layout pass producing `{top,height,words[{x,y,w,h,start,dur,text,…}]}` |
| 5 | Selection | `karaoke.cpp` 474–500 | selected while `t + (playing?2:0) ∈ [start, end)`; on leave stamp `exit = now`, `exit_t = t`; clear after `max(exit_fade+delay, scale_secs, line_exit)`; `jumped` when `|drift| > 0.5` | JS state array, one entry per block |
| 6 | Scroll | `karaoke.cpp` 502–592 | active set by `scroll_time = t + scroll_offset` within `[start − early_scroll, next)`; centre of sung lines − `view_h·anchor`, then the five clamps, then `[0, content_h − view_h]`; `|Δ| > 2px` pushes `ScrollAnim{start, delta, active}`; per line `dy = Σ delta·(1 − scroll_ease(p))` | JS ticker + per-line `y` binding (no `NumberAnimation`: the formula is per line and per animation) |
| 7 | Line scale | `karaoke.cpp` 619–638 | `rest → active` with `scale_ease` from `b.start` over `scale_secs`; on exit `active → rest` with `scale_exit_ease` from the stamp | `scale` on the line item, origin `(rect.centerX, y + h/2)` |
| 8 | Word look | `karaoke.cpp` `word_look` 102–145 | three fills (`Sweep` default, `Word` 0.18 s, `Line` `line_fade_secs`); `p = clamp((e + dur·sweep_lead)/(dur·sweep_ratio),0,1)`; `start = lerp(−0.2, sweep_end.0, p)`, `end = lerp(−0.1, sweep_end.1, p)` or `start + sweep_soft`; `sung_fade` settle after the word ends | JS per frame, feeding the shader uniforms |
| 9 | Sweep paint | `karaoke.cpp` `push_gradient_quad` 197–240 | one quad per glyph, cut at `xs/xe` in **word space**, alpha 1 left of `xs`, 0 right of `xe`, linear between | `ShaderEffect` over the word box: `fill = 1 − ramp(xs, xe)`, `rgb = mix(unsung, sung, fill)` — the shell's existing `karaokeword.frag` pattern with the port's uniforms |
| 10 | Glow | `karaoke.cpp` `paint_glow` 153–194, `glow_radius` | Gaussian over the lit glyph mask, `σ = radius/2`, radius `from·(1 − glow_ease(e/dur))`; `dur = max(word_dur·glow_ratio, glow_min_secs)`; exit tail over `glow_fade_secs`; `long_glow_alpha` for `dur > 1.5 s`; skipped below `0.02` alpha | `ShaderEffectSource` of the lit layer → `MultiEffect`/Gaussian blur, tinted `glow_color`, alpha per formula (this is nearer the Rust original than the port's 19 taps) |
| 11 | Three-pass order | `karaoke.cpp` 721–792 | every glow, then every resting copy, then every lit copy | three sibling layers per line, in that `z` order |
| 12 | Letter wave | `letter_waves`, `letter_float` (32–65) | per-letter `(delay, duration)` from the swipe ramp; crest → settle, `emphasis` for long words | per-letter `Text` items for wave words only (advances from #3), transforms in JS |
| 13 | Wobble | `wobble` (68–81) | `translateX·peak 0.05em`, `scaleX` to 1.025, `EASE` over `wobble_secs` | same item transform as #12 |
| 14 | Instrumental | `karaoke.cpp` 660–667 | `♪` filled with the break's progress, `dim_alpha → 1` | `Text` + the same progress fill (existing `InstrumentalDots` stays for `qml` mode) |
| 15 | Click to seek | 654–658 | click inside a block returns `start` | `TapHandler` per line → `Players.position` via the widget |
| 16 | Timing | `karaoke.cpp` 459–466 | `RICHSYNC_OFFSET 0.150`, `LINE_OFFSET 0.115`; drift test drives `jumped` | consumes the widget's `effectiveTime`; no new clock |

Line-distance tables (`past`, `upcoming`, `line_look`) exist in the model but the port's paint uses
`dim_alpha` only. The QML port mirrors the port, not the Rust original; the tables become live only
if the C++ side starts using them.

## 2. Technology decisions

| Need | Choice | Why |
|---|---|---|
| State machine, easing, layout maths | plain JS (`.js` libraries) | pure functions, unit-testable in `node`, no QML dependency |
| Text position | `TextMetrics.advanceWidth` on prefixes | reproduces the port's non-kerned per-codepoint advances, which QML's shaped `Text` would not |
| Glyph painting | `Text` per word (dim + lit copies) | keeps Qt's rasteriser; no per-glyph items except for wave words |
| Sweep | `ShaderEffect` masked by the lit `Text` | per-pixel edge, continuous across glyphs, matches `push_gradient_quad` |
| Glow | blurred `ShaderEffectSource` | Gaussian at σ = radius/2 |
| Scroll | JS ticker writing per-line `y` | the port's `Σ delta·(1−ease(p))` is not a single property animation |
| Frame clock | `FrameAnimation` (already used by the widget) | same driver as the current renderer, honours game mode |

No `Canvas` in the hot path (CPU raster); no per-frame QML object churn.

## 3. Verification

1. **Numeric parity, headless.** Port the `lv_tests` render assertions (`tests/test_render.cpp`,
   17 cases) to JS tests with injected advances: scroll settling times, exit-fade monotonicity,
   line-scale easing, dim/lit alignment, space widths, `word_look` fractions, glow decay steps.
   Run with `node` — no GPU, no compositor.
2. **Layout parity.** Same fixture (`assets/testdata/unison-hey-boyyy.json`), compare block tops,
   heights and `content_h` against the C++ binary's `View::blocks()` on the same font size.
3. **Widget check.** Three fixtures (word-timed TTML, line-timed LRC, instrumental break) at one
   timestamp in `qml` and `qml2` mode, same assets, screenshot + pixel measurement.

## 4. Slices

1. JS core: `bezier`, `ease`, `word_look`, `glow_radius`, `letter_waves`, `letter_float`, `wobble`,
   `scroll_duration`, `curve_duration`, `line_look` — with the node test suite.
2. JS layout: advances, galley rows, blocks, spaces, `content_h`.
3. JS view state: selection, exit, scroll target + clamps, `ScrollAnim`s, line scale, `active_h`.
4. QML: `LvLine` / `LvWord` items (dim, lit, shader, glow), driven by the state object.
5. QML wire-up: `DesktopLyrics.qml` renderer option, keeping `qml` as default until parity is shown.
6. Instrumental, click-to-seek, letter wave, wobble.
