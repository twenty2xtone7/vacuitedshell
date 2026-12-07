#!/usr/bin/env bash
# lens.sh — capture a screen region (or use a given image) and open it in Google Lens.
#
# Usage:
#   lens.sh [image]
#
# Without an argument the shell's own area picker is reused: it writes
# /tmp/caelestia-search.png and touches /tmp/caelestia-search.done once the region is picked,
# which is the same handshake the CLI used, so the picker needs no changes.
#
# The upload goes straight to lens.google.com/v3/upload, which answers 303 with the results URL
# in its Location header. Never route this through a third-party file host again: the CLI used
# uguu.se, which stopped resolving, and that is why Google Lens silently did nothing.
set -u

img="${1:-}"
png=/tmp/caelestia-search.png
done_file=/tmp/caelestia-search.done

notify() {
    notify-send -a caelestia-shell "Google Lens" "$1" ${2:+-u "$2"} 2>/dev/null || true
}

if [[ -z "$img" ]]; then
    rm -f "$png" "$done_file"

    if ! qs -c caelestia ipc call picker openSearch >/dev/null 2>&1; then
        notify "Could not open the area picker" low
        exit 1
    fi

    # The picker gives up on its own if nothing is selected; 30 s is plenty.
    for _ in $(seq 1 600); do
        [[ -e "$done_file" ]] && break
        sleep 0.05
    done
    rm -f "$done_file"

    [[ -s "$png" ]] || exit 0 # cancelled
    img="$png"
fi

if [[ ! -s "$img" ]]; then
    notify "No image to search" low
    exit 1
fi

url=$(curl -s -o /dev/null --connect-timeout 5 --max-time 30 -w '%{redirect_url}' \
    -F "encoded_image=@${img}" \
    "https://lens.google.com/v3/upload?stcs=$(date +%s)&hl=en" 2>/dev/null)

if [[ "$url" != https://* ]]; then
    notify "Upload failed, no results URL returned" low
    exit 1
fi

setsid xdg-open "$url" >/dev/null 2>&1 < /dev/null &
