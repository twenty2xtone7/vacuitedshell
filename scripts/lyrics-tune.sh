#!/usr/bin/env bash
# lyrics-tune — adjust the three desktop-lyrics brightness knobs in one place.
#
#   lyrics-tune                 interactive fzf: pick knobs, then their alphas
#   lyrics-tune --show          print the current values and exit
#   lyrics-tune --set sung=0.9,unsung=0.85,inactive=0.6      apply directly
#   lyrics-tune --reset         back to 1.0 / 1.0 / 0.64
#   --no-deploy                 edit the sources only, don't install or restart
#
# Knobs (modules/background/DesktopLyrics.qml):
#   sung      opacity of the text a sweep has already passed (clamped to onSurface)
#   unsung    opacity of the waiting words inside the active line
#   inactive  opacity of the background lines' accent, apple/neon/editorial styles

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

def grab(pattern, default, cast=float):
    m = re.search(pattern, src)
    return cast(m.group(1)) if m else default

sung = grab(r'resolvedActiveColor : Qt\.alpha\(Colours\.palette\.m3onSurface, ([0-9.]+)\)', 1.0)
unsung = grab(r'const floor = Qt\.alpha\(resolvedInactiveColor, ([0-9.]+)\)', 1.0)
inactive = grab(r'stylePreset === "editorial" \? [0-9.]+ : ([0-9.]+)\)', 0.64)
print(f"{sung:.2f} {unsung:.2f} {inactive:.2f}")
PY
}

apply() {
    local sung=$1 unsung=$2 inactive=$3
    SING=$sung UNSUNG=$unsung INACT=$inactive python3 - "$QML" <<'PY'
import os, re, sys
path = sys.argv[1]
src = open(path).read()
sung, unsung, inactive = os.environ["SING"], os.environ["UNSUNG"], os.environ["INACT"]

# sung: normalise the clamped branch so the alpha is always explicit
src = re.sub(r'(resolvedActiveColor : )(?:Qt\.alpha\(Colours\.palette\.m3onSurface(?:, [0-9.]+)?\)|Colours\.palette\.m3onSurface)',
             lambda m: f"{m.group(1)}Qt.alpha(Colours.palette.m3onSurface, {sung})", src, count=1)
# unsung floor
src = re.sub(r'(const floor = Qt\.alpha\(resolvedInactiveColor, )[0-9.]+(\))',
             lambda m: f"{m.group(1)}{unsung}{m.group(2)}", src, count=1)
# inactive accent (apple/neon branch)
src = re.sub(r'(stylePreset === "editorial" \? [0-9.]+ : )[0-9.]+(\))',
             lambda m: f"{m.group(1)}{inactive}{m.group(2)}", src, count=1)

open(path, "w").write(src)
PY
}

show() {
    read -r s u i < <(current)
    printf '  sung      %.2f   (swept text)\n' "$s"
    printf '  unsung    %.2f   (waiting words in the active line)\n' "$u"
    printf '  inactive  %.2f   (background lines)\n' "$i"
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
    read -r s u i < <(current)
    local picked knobs=() sung=$s unsung=$u inactive=$i name val

    picked=$(printf '%s\n' \
        "$(printf 'sung\t%.2f\talpha of the text the sweep already passed' "$s")" \
        "$(printf 'unsung\t%.2f\talpha of the waiting words in the active line' "$u")" \
        "$(printf 'inactive\t%.2f\talpha of the background lines' "$i")" |
        fzf --multi --height=12 --reverse --delimiter='\t' --with-nth=1,2,3 \
            --header 'tab selects · enter confirms · esc cancels' \
            --prompt 'lyrics knobs> ') || exit 0

    while IFS=$'\t' read -r name _ _; do knobs+=("$name"); done <<<"$picked"

    for name in "${knobs[@]}"; do
        case $name in
        sung) val=$sung; label='sung (swept text)' ;;
        unsung) val=$unsung; label='unsung (waiting words)' ;;
        inactive) val=$inactive; label='inactive (background lines)' ;;
        *) continue ;;
        esac
        local choice
        choice=$(printf '%s\n' "${PRESETS[@]}" |
            fzf --height=14 --reverse --print-query \
                --header "$label · now $val · type 0-1 or pick one" \
                --prompt "$name> " | tail -1) || continue
        [[ $choice =~ ^(0(\.[0-9]+)?|1(\.0+)?)$ ]] || die "not an alpha between 0 and 1: $choice"
        case $name in
        sung) sung=$choice ;;
        unsung) unsung=$choice ;;
        inactive) inactive=$choice ;;
        esac
    done

    printf '\nNew values:\n'
    printf '  sung      %s\n  unsung    %s\n  inactive  %s\n' "$sung" "$unsung" "$inactive"
    printf '\nApply? [y/N] '
    read -r answer
    [[ $answer == [yY]* ]] || exit 0

    apply "$sung" "$unsung" "$inactive"
    deploy
}

case ${1:-} in
--show) show ;;
--reset) apply 1.0 1.0 0.64; deploy ;;
--set)
    [[ -n ${2:-} ]] || die 'usage: --set sung=0.9,unsung=0.85,inactive=0.6'
    read -r s u i < <(current)
    IFS=, read -ra pairs <<<"$2"
    for pair in "${pairs[@]}"; do
        key=${pair%%=*}
        val=${pair#*=}
        [[ $val =~ ^(0(\.[0-9]+)?|1(\.0+)?)$ ]] || die "bad alpha for $key: $val"
        case $key in
        sung) s=$val ;;
        unsung) u=$val ;;
        inactive) i=$val ;;
        *) die "unknown knob: $key (sung, unsung, inactive)" ;;
        esac
    done
    apply "$s" "$u" "$i"
    deploy
    ;;

-h | --help) sed -n '2,16p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//' ;;
'') interactive ;;
*) die "unknown option: $1 (try --help)" ;;
esac
