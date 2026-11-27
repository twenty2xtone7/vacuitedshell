#!/usr/bin/env python3
"""Return a cached recording preview, generating it atomically when needed."""

import os
from pathlib import Path
import subprocess
import sys
import tempfile


def djb2(value: str) -> str:
    """Same hash as Wallpapers.djb2_hash and RecordingList.djb2 so the cache path is predictable."""
    h = 5381
    data = value.encode("utf-16-le")
    for index in range(0, len(data), 2):
        h = (h * 33 + int.from_bytes(data[index:index + 2], "little")) & 0xFFFFFFFF
    return str(h)


def thumbnail(source: Path, cache: Path) -> Path:
    target = cache / (djb2(str(source.resolve())) + ".jpg")
    cache.mkdir(parents=True, exist_ok=True)
    if target.is_file() and target.stat().st_size > 0:
        return target

    with tempfile.NamedTemporaryFile(dir=cache, suffix=".jpg", delete=False) as temporary:
        output = Path(temporary.name)
    try:
        for seek in ("1", "0"):
            result = subprocess.run(
                [
                    "ffmpeg", "-hide_banner", "-loglevel", "error", "-nostdin",
                    "-y", "-threads", "1", "-filter_threads", "1", "-ss", seek,
                    "-i", str(source), "-frames:v", "1", "-vf",
                    "format=yuv444p,scale=240:240:force_original_aspect_ratio=increase,"
                    "crop=240:240",
                    "-threads", "1", "-q:v", "5", str(output),
                ],
                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                timeout=15,
            )
            if result.returncode == 0 and output.stat().st_size > 0:
                os.replace(output, target)
                return target
        raise ValueError("Recording has no video frame")
    finally:
        output.unlink(missing_ok=True)


if __name__ == "__main__":
    try:
        print(thumbnail(Path(sys.argv[1]), Path(sys.argv[2])).as_uri())
    except (OSError, ValueError, subprocess.SubprocessError) as error:
        print(f"Recording preview unavailable: {error}", file=sys.stderr)
        sys.exit(1)
