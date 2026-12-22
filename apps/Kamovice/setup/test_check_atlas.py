"""The libtest summary alone cannot establish that an optional GPU test ran."""
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import check_atlas


class AtlasResults(unittest.TestCase):
    PASS = "test result: ok. 1 passed; 0 failed; 0 ignored; 0 measured; 1467 filtered out"

    def test_device_skip_is_not_a_pass(self):
        for reason in ("device", "install", "corpus"):
            output = f"SKIP [{reason}] motion_atlas: unavailable\n{self.PASS}"
            code, message = check_atlas.outcome(0, output, single=True)
            self.assertIsNone(code)
            self.assertIn(reason, message)

    def test_only_one_executed_case_counts(self):
        self.assertEqual(check_atlas.outcome(0, self.PASS, single=True)[0], 0)
        for output in ("", self.PASS.replace("1 passed", "0 passed"),
                       self.PASS.replace("1 passed", "2 passed"), self.PASS.replace("0 ignored", "1 ignored")):
            self.assertEqual(check_atlas.outcome(0, output, single=True)[0], 1)

    def test_failure_is_preserved_even_if_a_skip_was_printed(self):
        output = "SKIP [device] incomplete\n" + self.PASS
        for code in (2, 101):
            self.assertEqual(check_atlas.outcome(code, output, single=True)[0], code)

    def test_batch_keeps_runtime_notices_separate_from_libtest_totals(self):
        log = "SKIP [corpus] data\nSKIP [install] pack\n" + self.PASS
        code, message = check_atlas.outcome(0, log, single=False)
        self.assertEqual(code, 0)
        self.assertIn("2 runtime skip notices", message)


if __name__ == "__main__":
    unittest.main()
