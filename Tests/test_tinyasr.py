"""Offline: .venv-qwen-mlx/bin/python -B -m unittest Tests.test_tinyasr"""

import hashlib
import io
import json
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from unittest.mock import patch

from runtime import download_model as download
from runtime.qwen_asr_server import TinyASR


class TinyASRTests(unittest.TestCase):
    def test_only_verified_language_packs_are_installed(self):
        names = {"zh.tzf", "en-ru-uk.tzf", "tinylid.bin", "silero_vad.onnx"}
        self.assertEqual(set(download.TINYASR_FILES), names)
        hashes = {name: hashlib.sha256(name.encode()).hexdigest() for name in names}

        def fetch(name, staging):
            path = staging / download.TINYASR_REVISION[:12] / name
            path.parent.mkdir(exist_ok=True)
            path.write_bytes(b"bad" if name == "zh.tzf" and broken else name.encode())
            return path

        with tempfile.TemporaryDirectory() as folder, redirect_stdout(io.StringIO()), \
                patch.dict(download.TINYASR_FILES, hashes), \
                patch("tinyasr_kit.models.fetch_model", side_effect=fetch) as fetch_model, \
                patch.object(download, "choose_source") as probe, \
                patch.object(download, "estimate_hugging_face_size") as estimate, \
                patch.object(download, "download_hugging_face") as snapshot:
            root = Path(folder)
            manifest = root / "model-manifest.json"
            args = ["download_model", download.TINYASR_ID, download.TINYASR_ID, "automatic", folder, "tinyASR"]
            with patch("sys.argv", args):
                broken = True
                with self.assertRaisesRegex(RuntimeError, "校验失败"):
                    download.main()
                self.assertFalse(manifest.exists())
                broken = False
                args[3] = "modelScope"
                download.main()
                installed = json.loads(manifest.read_text())
                self.assertEqual(installed["source"], "huggingFace")
                self.assertEqual(installed["revision"], download.TINYASR_REVISION)
                directory = Path(installed["path"])
                self.assertEqual({file.name for file in directory.iterdir()}, names)
                (directory / "tinylid.bin").write_bytes(b"corrupt")
                fetch_model.reset_mock()
                download.main()
                self.assertEqual([c.args[0] for c in fetch_model.call_args_list], ["tinylid.bin"])
            probe.assert_not_called()
            estimate.assert_not_called()
            snapshot.assert_not_called()

    def test_detection_silence_language_override_and_spacing(self):
        with patch("tinyasr_kit._native.LanguageIdentifier"), patch("tinyasr_kit._native.Recognizer"):
            model = TinyASR(Path("/unused"))
        detect = model.identifier.detect
        detect.return_value = None
        self.assertEqual(model.transcribe([0.0], None), ("", None))
        detect.assert_called_once_with([0.0], ["zh-Hans", "en"])
        detect.reset_mock()
        decode = model.recognizers["zh-Hans"].transcribe
        decode.return_value = [[{"text": "你"}, {"text": "好。", "join": True}], [{"text": "再见。", "join": True}]]
        self.assertEqual(model.transcribe([0.1], "Chinese"), ("你好。再见。", "Chinese"))
        decode.assert_called_once_with([0.1], "zh-Hans", beam_size=1)
        detect.assert_not_called()
        detect.return_value = ("en", 0.99)
        model.recognizers["en"].transcribe.return_value = [[{"text": "Hello,"}], [{"text": "world!"}]]
        self.assertEqual(model.transcribe([0.2], None), ("Hello, world!", "English"))
        with self.assertRaises(ValueError):
            model.transcribe([0.1], "French")
