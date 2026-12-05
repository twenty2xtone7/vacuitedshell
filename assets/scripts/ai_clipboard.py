#!/usr/bin/env python3
"""Import a clipboard image for a user-initiated chat paste."""

import base64
import io
import json
import os
from pathlib import Path
import subprocess
import tempfile
import time

from PIL import Image, UnidentifiedImageError

MAX_BYTES = 10 * 1024 * 1024
MAX_PIXELS = 25_000_000
IMAGE_TYPES = ("image/png", "image/jpeg", "image/webp", "image/bmp", "image/tiff", "image/gif")


def read_clipboard(*args):
    with tempfile.TemporaryFile() as output:
        proc = subprocess.run(["wl-paste", *args], stdout=output,
                              stderr=subprocess.DEVNULL, timeout=8, check=False)
        if proc.returncode:
            raise ValueError("Clipboard is empty or unavailable")
        if output.tell() > MAX_BYTES:
            raise ValueError("Clipboard image exceeds the 10 MiB limit")
        output.seek(0)
        return output.read(MAX_BYTES + 1)


def capture(cache):
    types = read_clipboard("--list-types").decode("utf-8", errors="replace").splitlines()
    mime = next((kind for kind in IMAGE_TYPES if kind in types), None)
    if mime is None:
        return {"kind": "text"}
    raw = read_clipboard("--no-newline", "--type", mime)
    if len(raw) > MAX_BYTES:
        raise ValueError("Clipboard image exceeds the 10 MiB limit")
    try:
        with Image.open(io.BytesIO(raw)) as image:
            if image.width * image.height > MAX_PIXELS:
                raise ValueError("Clipboard image is too large (25 megapixel limit)")
            image.load()
            png = io.BytesIO()
            image.convert("RGBA" if "A" in image.getbands() else "RGB").save(png, format="PNG")
            data = png.getvalue()
    except (UnidentifiedImageError, OSError, Image.DecompressionBombError) as error:
        raise ValueError("Clipboard does not contain a readable image") from error
    if len(data) > MAX_BYTES:
        raise ValueError("Converted clipboard image exceeds the 10 MiB limit")
    cache.mkdir(parents=True, exist_ok=True, mode=0o700)
    cutoff = time.time() - 24 * 60 * 60
    for stale in cache.glob("paste-*.png"):
        try:
            if stale.stat().st_mtime < cutoff:
                stale.unlink()
        except OSError:
            pass
    fd, name = tempfile.mkstemp(prefix="paste-", suffix=".png", dir=cache)
    with os.fdopen(fd, "wb") as output:
        output.write(data)
    return {"kind": "image", "image_base64": base64.b64encode(data).decode("ascii"),
            "preview_path": name}


def main():
    cache = Path(os.environ.get("XDG_CACHE_HOME", str(Path.home() / ".cache"))) / "caelestia/chat-images"
    try:
        result = capture(cache)
    except (ValueError, OSError, subprocess.TimeoutExpired) as error:
        result = {"kind": "error", "error": str(error)}
    print(json.dumps(result))


if __name__ == "__main__":
    main()
