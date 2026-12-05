#!/usr/bin/env bash
# lyrics-tune — adjust the desktop-lyrics brightness knobs in one place.
#
#   lyrics-tune                 interactive fzf: pick knobs, then their alphas
#   lyrics-tune --show          print the current values and exit
#   lyrics-tune --set sung=0.9,inactive=0.6      apply directly
#   lyrics-tune --reset         back to 1.0 / 0.64
#   --no-deploy                 edit the sources only, don't install or restart
#
# Knobs (modules/background/DesktopLyrics.qml):
#   sung      opacity of the text a sweep has already passed (clamped to onSurface)
#   inactive  opacity of the inactive tone, shared by the background lines and by
#             the waiting words of the active line (apple/auto colours: `.76` below)
#
# Waiting words are not a separate colour: they are the inactive tone, so a line's
# tone never changes when it becomes active.

set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
QML="${QML_PATH:-$REPO/modules/background/DesktopLyrics.qml}"
PRESETS=(1.0 0.95 0.9 0.85 0.8 0.75 0.7 0.65 0.6 0.5 0.4)
DEPLOY=1

# --no-deploy is a modifier, not a mode: accept it anywhere
args=()
for arg in "$@"; do
    if [[ $arg == --no-deploy ]]; then DEPLOY=0; else args+=("$arg"); fi
done
set -- ${args[@]+"${args[@]}"}

die() {
    printf 'lyrics-tune: %s\n' "$*" >&2
    exit 1
}

[[ -f $QML ]] || die "not found: $QML"

current() {
    python3 - "$QML" <<'PY'
import re, sys
src = open(sys.argv[1]).read()

def grab(pattern, default, last=False):
    hits = re.findall(pattern, src)
    if not hits:
        return default
    return float(hits[-1] if last else hits[0])

sung = grab(r'resolvedActiveColor : Qt\.alpha\(Colours\.palette\.m3onSurface, ([0-9.]+)\)', 1.0)
inactive = grab(r'return Qt\.alpha\(safeSecondary, ([0-9.]+)\)', 0.76, last=True)
print(f"{sung:.2f} {inactive:.2f}")
PY
}

apply() {
    local sung=$1 inactive=$2
    SING=$sung INACT=$inactive python3 - "$QML" <<'PY'
import os, re, sys
path = sys.argv[1]
src = open(path).read()
sung, inactive = os.environ["SING"], os.environ["INACT"]

# sung: normalise the clamped branch so its alpha is always explicit
src = re.sub(r'(resolvedActiveColor : )(?:Qt\.alpha\(Colours\.palette\.m3onSurface(?:, [0-9.]+)?\)|Colours\.palette\.m3onSurface)',
             lambda m: f"{m.group(1)}Qt.alpha(Colours.palette.m3onSurface, {sung})", src, count=1)
# inactive tone as auto colours use it: rewrite the last safeSecondary branch (apple),
# leaving the editorial/minimal/neon ones alone
hits = list(re.finditer(r'return Qt\.alpha\(safeSecondary, [0-9.]+\)', src))
if hits:
    last = hits[-1]
    src = src[:last.start()] + f'return Qt.alpha(safeSecondary, {inactive})' + src[last.end():]

open(path, "w").write(src)
PY
}

show() {
    read -r s i < <(current)
    printf '  sung      %.2f   (swept text)\n' "$s"
    printf '  inactive  %.2f   (background lines and waiting words)\n' "$i"
}

deploy() {
    # A QML_PATH override means we are editing something other than the live sources
    # (a scratch copy); never install that over the user's shell.
    if [[ -n ${QML_PATH:-} ]]; then
        printf 'Edited %s — QML_PATH set, so nothing was installed.\n' "$QML"
        return
    fi
    if ((DEPLOY == 0)); then
        printf '\nEdited %s — not deploying (--no-deploy).\n' "$QML"
        return
    fi
    printf '\nBuilding QML install…\n'
    (cd "$REPO" && ./install.sh -y --qml-only >/tmp/lyrics-tune-install.log 2>&1) ||
        die "install failed, see /tmp/lyrics-tune-install.log"

    local sig uid=${UID:-$(id -u)}
    sig=$(basename "$(ls -1d "${XDG_RUNTIME_DIR:-/run/user/$uid}"/hypr/*/ 2>/dev/null | head -1)" 2>/dev/null || true)
    printf 'Restarting the shell…\n'
    (
        cd /
        WAYLAND_DISPLAY=${WAYLAND_DISPLAY:-wayland-1} \
            XDG_RUNTIME_DIR=${XDG_RUNTIME_DIR:-/run/user/$uid} \
            HYPRLAND_INSTANCE_SIGNATURE=$sig \
            setsid caelestia shell -r -d >/tmp/caelestia-shell.log 2>&1 &
    )
    sleep 12
    if command -v qs >/dev/null; then
        WAYLAND_DISPLAY=${WAYLAND_DISPLAY:-wayland-1} XDG_RUNTIME_DIR=${XDG_RUNTIME_DIR:-/run/user/$uid} \
            qs -c caelestia ipc call lyrics status 2>/dev/null |
            python3 -c 'import json,sys
try: print("resolved:", json.load(sys.stdin).get("colors"))
except Exception: print("resolved: (lyrics not reporting)")' || true
    fi
}

interactive() {
    command -v fzf >/dev/null || die "fzf is required for the interactive mode"
    read -r s i < <(current)
    local picked knobs=() sung=$s inactive=$i name val choice

    picked=$(printf '%s\n' \
        "$(printf 'sung\t%.2f\talpha of the text the sweep already passed' "$s")" \
        "$(printf 'inactive\t%.2f\talpha of the inactive tone (lines and waiting words)' "$i")" |
        fzf --multi --height=10 --reverse --delimiter='\t' --with-nth=1,2,3 \
            --header 'tab selects · enter confirms · esc cancels' \
            --prompt 'lyrics knobs> ') || exit 0

    while IFS=$'\t' read -r name _ _; do knobs+=("$name"); done <<<"$picked"

    for name in "${knobs[@]}"; do
        case $name in
        sung) val=$sung; label='sung (swept text)' ;;
        inactive) val=$inactive; label='inactive (lines and waiting words)' ;;
        *) continue ;;
        esac
        choice=$(printf '%s\n' "${PRESETS[@]}" |
            fzf --height=14 --reverse --print-query \
                --header "$label · now $val · type 0-1 or pick one" \
                --prompt "$name> " | tail -1) || continue
        [[ $choice =~ ^(0(\.[0-9]+)?|1(\.0+)?)$ ]] || die "not an alpha between 0 and 1: $choice"
        case $name in
        sung) sung=$choice ;;
        inactive) inactive=$choice ;;
        esac
    done

    printf '\nNew values:\n'
    printf '  sung      %s\n  inactive  %s\n' "$sung" "$inactive"
    printf '\nApply? [y/N] '
    read -r answer
    [[ $answer == [yY]* ]] || exit 0

    apply "$sung" "$inactive"
    deploy
}

case ${1:-} in
--show) show ;;
--reset) apply 1.0 0.64; deploy ;;
--set)
    [[ -n ${2:-} ]] || die 'usage: --set sung=0.9,inactive=0.6'
    read -r s i < <(current)
    IFS=, read -ra pairs <<<"$2"
    for pair in "${pairs[@]}"; do
        key=${pair%%=*}
        val=${pair#*=}
        [[ $val =~ ^(0(\.[0-9]+)?|1(\.0+)?)$ ]] || die "bad alpha for $key: $val"
        case $key in
        sung) s=$val ;;
        inactive) i=$val ;;
        *) die "unknown knob: $key (sung, inactive)" ;;
        esac
    done
    apply "$s" "$i"
    deploy
    ;;
-h | --help) sed -n '2,18p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//' ;;
'') interactive ;;
*) die "unknown option: $1 (try --help)" ;;
esac
