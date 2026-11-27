#!/usr/bin/env bash
# scanqr.sh — decode QR code(s) from a screen region (or the full screen).
#
# Usage:
#   scanqr.sh [-f|--full] [-n|--no-open] [-- browser-cmd...]
#
# Behaviour:
#   * Captures the selected region (slurp) or the full screen (grim).
#   * Decodes every QR/barcode in the capture with ZXingReader (JSON mode).
#   * The first result is copied to the clipboard.
#   * http(s) results also open in the configured browser (xdg-open when no
#     browser is given), unless --no-open is passed.
#   * A notification reports the outcome; Esc / empty region cancels silently.
#
# No new dependency is introduced on the shell side: ZXingReader ships with
# the zxing-cpp package (Arch: `zxing-cpp`), which also provides ZXingWriter.
# grim/slurp are already required by the screenshot tooling.
set -u

capture="region"
no_open=0
browser=()

while [[ $# -gt 0 ]]; do
    case "$1" in
        -f | --full) capture="full"; shift ;;
        -n | --no-open) no_open=1; shift ;;
        --) shift; browser=("$@"); break ;;
        *) browser+=("$1"); shift ;;
    esac
done

for tool in grim slurp ZXingReader wl-copy notify-send; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        notify-send -a caelestia-shell -u low "Scan QR code" "Missing tool: $tool (install zxing-cpp and the usual wayland tools)"
        exit 1
    fi
done

tmpdir=$(mktemp -d)
trap 'rm -rf "$tmpdir"' EXIT
img="$tmpdir/qr.png"

if [[ "$capture" == "full" ]]; then
    if ! grim "$img" 2>/dev/null; then
        notify-send -a caelestia-shell -u low "Scan QR code" "Unable to capture the screen"
        exit 1
    fi
else
    region=$(slurp 2>/dev/null)
    [[ -z "$region" ]] && exit 0
    if ! grim -g "$region" "$img" 2>/dev/null; then
        notify-send -a caelestia-shell -u low "Scan QR code" "Unable to capture the selected region"
        exit 1
    fi
fi

# JSON mode emits one object per detected symbol; Text is the clean payload.
# Write to a temp file (not a pipe) so the Python handler can read it as a
# file while still receiving the browser command as argv.
ZXingReader -json "$img" > "$tmpdir/decode.json" 2>/dev/null

QR_NO_OPEN="$no_open" python3 - "$tmpdir/decode.json" "${browser[@]}" <<'PYEOF'
import json
import os
import re
import subprocess
import sys

path = sys.argv[1]
browser = sys.argv[2:]
no_open = os.environ.get("QR_NO_OPEN") == "1"


def notify(title, body, urgency="normal"):
    cmd = ["notify-send", "-a", "caelestia-shell"]
    if urgency != "normal":
        cmd += ["-u", urgency]
    cmd += ["--", title, body]
    try:
        subprocess.run(cmd, check=False)
    except OSError:
        pass


def copy(text):
    try:
        subprocess.run(["wl-copy"], input=text.encode("utf-8"), check=False)
        return True
    except OSError:
        return False


def open_url(url):
    if no_open:
        return
    opener = browser if browser else ["xdg-open"]
    try:
        subprocess.Popen(
            opener + [url],
            start_new_session=True,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
    except OSError:
        pass


try:
    with open(path, encoding="utf-8") as f:
        raw = f.read()
except OSError:
    notify("Scan QR code", "Unable to read decoder output", "low")
    sys.exit(1)

results = []
for line in raw.splitlines():
    line = line.strip()
    if not line:
        continue
    try:
        data = json.loads(line)
    except ValueError:
        continue
    text = data.get("Text") or data.get("HRI") or ""
    if text:
        results.append(text)

if not results:
    notify("Scan QR code", "No QR code detected in the selection", "low")
    sys.exit(0)

primary = results[0]
copied = copy(primary)
url_like = bool(re.match(r"^https?://", primary))

if len(results) > 1:
    suffix = f" ({len(results)} codes found)" + ("; first copied" if copied else "")
else:
    suffix = "" if copied else " (could not copy to clipboard)"

if url_like:
    open_url(primary)
    if no_open:
        body = f"{primary} (copied to clipboard)" if copied else primary
    else:
        body = f"{primary} (URL opened in browser)" if copied else f"{primary} (copied to clipboard)"
    notify("Scan QR code", body)
else:
    notify("Scan QR code", f"{primary}{suffix}")
PYEOF
