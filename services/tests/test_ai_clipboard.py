"""Image clipboard imports without reading the user's clipboard in tests."""

import base64
import importlib.util
import io
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from PIL import Image

SCRIPT = Path(__file__).resolve().parents[2] / "assets/scripts/ai_clipboard.py"


class ClipboardImage(unittest.TestCase):
    def setUp(self):
        spec = importlib.util.spec_from_file_location("ai_clipboard", SCRIPT)
        assert spec is not None and spec.loader is not None
        self.module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(self.module)

    def png(self):
        buffer = io.BytesIO()
        Image.new("RGB", (12, 9), "red").save(buffer, format="PNG")
        return buffer.getvalue()

    def test_image_becomes_png_attachment_with_private_preview(self):
        with tempfile.TemporaryDirectory() as cache:
            with patch.object(self.module, "read_clipboard", side_effect=[b"text/plain\nimage/png\n", self.png()]):
                result = self.module.capture(Path(cache))
            self.assertEqual(result["kind"], "image")
            with Image.open(io.BytesIO(base64.b64decode(result["image_base64"]))) as image:
                self.assertEqual(image.size, (12, 9))
                self.assertEqual(image.getpixel((0, 0)), (255, 0, 0))
            preview = Path(result["preview_path"])
            self.assertEqual(preview.stat().st_mode & 0o777, 0o600)
            self.assertTrue(preview.read_bytes().startswith(b"\x89PNG"))

    def test_text_uses_normal_editor_paste(self):
        with patch.object(self.module, "read_clipboard", return_value=b"text/plain\n") as read:
            self.assertEqual(self.module.capture(Path("unused")), {"kind": "text"})
            self.assertEqual(read.call_count, 1)

    def test_invalid_image_is_not_attached(self):
        with patch.object(self.module, "read_clipboard", side_effect=[b"image/png\n", b"not an image"]):
            with self.assertRaises(ValueError):
                self.module.capture(Path("unused"))

    def test_large_payload_is_rejected(self):
        with patch.object(self.module, "MAX_BYTES", 10), patch.object(self.module, "read_clipboard", side_effect=[b"image/png\n", self.png()]):
            with self.assertRaises(ValueError):
                self.module.capture(Path("unused"))

    def test_stale_previews_are_pruned_but_recent_ones_kept(self):
        with tempfile.TemporaryDirectory() as cache:
            cache = Path(cache)
            old, recent = cache / "paste-old.png", cache / "paste-recent.png"
            old.write_bytes(b"old")
            recent.write_bytes(b"recent")
            stamp = self.module.time.time() - 2 * 24 * 60 * 60
            import os
            os.utime(old, (stamp, stamp))
            with patch.object(self.module, "read_clipboard", side_effect=[b"image/png\n", self.png()]):
                self.module.capture(cache)
            self.assertFalse(old.exists())
            self.assertTrue(recent.exists())


if __name__ == "__main__":
    unittest.main()
