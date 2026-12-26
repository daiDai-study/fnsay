"""Exercise download completion without contacting a model host."""

import io
import json
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from unittest.mock import patch

from runtime import download_model


class DownloadStorageTests(unittest.TestCase):
    def test_retry_keeps_marker_until_manifest_is_complete(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder).resolve()
            marker = root / ".fnsay-partial"
            marker.touch()
            manifest = root / "model-manifest.json"
            args = ["download_model", "test/asr", "test/asr", "modelScope", folder, "cohereFull"]
            with patch("sys.argv", args), redirect_stdout(io.StringIO()), \
                    patch.object(download_model, "download_model_scope") as fetch:
                fetch.side_effect = [OSError("interrupted"), root]
                with self.assertRaises(OSError):
                    download_model.main()
                self.assertTrue(marker.exists())
                self.assertFalse(manifest.exists())
                download_model.main()
                self.assertEqual(json.loads(manifest.read_text())["path"], str(root))
                self.assertFalse(marker.exists())
