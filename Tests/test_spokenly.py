"""Run offline: .venv-spark/bin/python -B -m unittest Tests.test_spokenly"""

import os
import unittest
from pathlib import Path
from unittest.mock import patch

os.environ["HF_HUB_OFFLINE"] = "1"
from runtime import spokenly_cleanup_server as worker


class SpokenlyChecks(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        current = Path.home() / ".cache/fnsay/models"
        legacy = Path.home() / ".cache/open-typeless/models"
        default = legacy if not current.exists() and legacy.exists() else current
        cache = Path(os.getenv("FNSAY_MODEL_CACHE") or os.getenv("OPEN_TYPELESS_MODEL_CACHE") or default)
        cls.model, cls.tokenizer = worker.load_model(str(cache / "spokenly"))

    def test_matches_greedy(self):
        for source in (
            "嗯，请用 SwiftUI 调整 FnSay 的界面，然后在 Mac 上跑一遍 benchmark。",
            "我们把会议改到周三，不对，周四下午三点半，记得通知产品和设计团队。",
            "um could you could you send the updated API docs to the design team before lunch",
            "please send the report to John no sorry to Jane by 3:30 pm on Friday",
            "请检查今天的会议纪要，把所有待办事项发给设计团队。不要删掉旧版，先别发给客户，等我确认以后再说。"
            "把 API 的超时从 1.5 秒改为 0.8 秒，版本号是 v2.1.0，不是 v2.0.1。",
        ):
            with self.subTest(source=source):
                with patch.object(worker, "greedy", side_effect=AssertionError("unexpected fallback")):
                    fast = worker.cleanup(self.model, self.tokenizer, source)
                self.assertTrue(fast)
                self.assertEqual(fast, worker.cleanup(self.model, self.tokenizer, source, accelerate=False))
                if "FnSay" in source:
                    self.assertIn("FnSay", fast)

    def test_budget_and_eos(self):
        prompt = self.tokenizer.encode("text: hello\nout:")
        draft = self.tokenizer.encode(" Hello. This sentence should not be copied.")
        result = worker.verify_draft(self.model, self.tokenizer, prompt, draft, 32)
        self.assertEqual(result.strip(), worker.greedy(self.model, self.tokenizer, prompt, 32).strip())
        self.assertNotIn("This sentence", result)
        self.assertIsNone(worker.verify_draft(self.model, self.tokenizer, prompt, draft, 1))
        with self.assertRaises(RuntimeError):
            worker.greedy(self.model, self.tokenizer, prompt, 1)

    def test_fresh_fallback(self):
        source = "um could you could you send the updated API docs to the design team before lunch"
        normal = worker.cleanup(self.model, self.tokenizer, source, accelerate=False)
        with patch.object(worker, "trim_prompt_cache", side_effect=RuntimeError) as trim:
            self.assertEqual(worker.cleanup(self.model, self.tokenizer, source), normal)
            trim.assert_called()
        with patch.object(worker, "can_trim_prompt_cache", return_value=False):
            self.assertEqual(worker.cleanup(self.model, self.tokenizer, source), normal)

    def test_long_input(self):
        with patch.object(worker, "verify_draft") as verify, patch.object(worker, "greedy", return_value="ok") as greedy:
            worker.cleanup(self.model, self.tokenizer, " hello" * 1100)
            verify.assert_not_called()
            greedy.assert_called_once()
            with self.assertRaises(ValueError):
                worker.cleanup(self.model, self.tokenizer, " hello" * 2100)


if __name__ == "__main__":
    unittest.main()
