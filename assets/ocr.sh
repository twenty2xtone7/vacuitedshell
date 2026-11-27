#!/usr/bin/env bash

set -euo pipefail

img="${1:-}"
remove_img=0

if [ -n "$img" ]; then
    if [ ! -f "$img" ]; then
        notify-send -a caelestia-shell -u low "OCR" "Input file not found"
        exit 1
    fi
    input_cmd=(cat -- "$img")
    remove_img=1
else
    if ! command -v slurp >/dev/null 2>&1 || ! command -v grim >/dev/null 2>&1; then
        notify-send -a caelestia-shell -u low "OCR" "slurp or grim not installed"
        exit 1
    fi
    region=$(slurp 2>/dev/null || true)
    [ -z "$region" ] && exit 0
    input_cmd=(grim -g "$region" -)
fi

if ! command -v tesseract >/dev/null 2>&1; then
    notify-send -a caelestia-shell -u low "OCR" "tesseract is not installed"
    [ "$remove_img" -eq 1 ] && rm -f -- "$img"
    exit 1
fi

# Prefer English, fall back to any installed language so a missing eng pack does not fail silently
lang=$(tesseract --list-langs 2>/dev/null | awk 'NR>1 && $0!="osd"{print; exit}')
[ -z "$lang" ] && lang=$(tesseract --list-langs 2>/dev/null | sed -n '2p')
tesseract --list-langs 2>/dev/null | grep -qx eng && lang=eng

text=$("${input_cmd[@]}" | tesseract stdin stdout -l "${lang:-eng}" 2>/dev/null | tr '\n' ' ' | sed 's/  */ /g; s/^ //; s/ $//')

if [ "$remove_img" -eq 1 ]; then
    rm -f -- "$img"
fi

if [ -n "$text" ]; then
    printf '%s' "$text" | wl-copy
    notify-send -a caelestia-shell "OCR" "Text copied to clipboard"
else
    notify-send -a caelestia-shell -u low "OCR" "No text detected"
fi
