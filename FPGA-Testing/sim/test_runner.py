"""Exercise host result handling without a PYNQ installation."""
import importlib.util
import json
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("runner", ROOT / "scripts/run_pcb_test.py")
runner = importlib.util.module_from_spec(spec)
spec.loader.exec_module(runner)
CASE = json.loads((ROOT / "vectors/smoke.json").read_text())
EXPECTED = b"".join(w.to_bytes(4, "little") for w in CASE["expected_words"])


class Mailbox:
    """Model only host-visible responses; RTL protocol is tested separately."""
    def __init__(self, capture=EXPECTED, overflow=False, never_done=False):
        self.capture = capture
        self.overflow = overflow
        self.never_done = never_done
        self.status = 0x100  # Protocol version.
        self.writes = []
        self.reset_asserted = True

    def read(self, offset):
        assert offset == 8
        return self.status

    def write(self, offset, word):
        assert offset == 0
        op, address, payload = (word >> 28) & 7, (word >> 16) & 4095, word & 65535
        self.writes.append((op, address, payload))
        self.status = (self.status & 0x77FFFFFF) | (word & 0x80000000)
        if op == 4:
            self.status &= ~((1 << 30) | (1 << 29))
            self.reset_asserted = True
        elif op == 2:
            self.reset_asserted = False
            self.status = (word & 0x80000000) | 0x100 | (len(self.capture) << 16)
            self.status |= (1 << 30) if self.never_done else (1 << 29)
            if self.overflow:
                self.status |= 1 << 28
        elif op == 3:
            self.status = (self.status & ~255) | self.capture[address]


class RunnerTests(unittest.TestCase):
    def run_capture(self, data, **kwargs):
        mailbox = Mailbox(data, **kwargs)
        result = runner.Tester(mailbox).run(CASE)
        self.assertTrue(mailbox.reset_asserted)
        uploads = [v for v in mailbox.writes if v[0] == 0]
        self.assertEqual(len(uploads), 128)
        self.assertEqual(bytes(v[2] for v in uploads),
                         b"".join(w.to_bytes(4, "little") for w in CASE["program_words"]))
        return result

    def test_matching_capture(self):
        self.assertTrue(self.run_capture(EXPECTED)["passed"])

    def test_corrupted_byte(self):
        result = self.run_capture(EXPECTED[:2] + bytes([EXPECTED[2] ^ 1]) + EXPECTED[3:])
        self.assertFalse(result["passed"])
        self.assertEqual(result["first_mismatch"], 2)

    def test_missing_and_extra_bytes(self):
        for data, index in [(EXPECTED[:-1], 11), (EXPECTED + b"\x00", 12), (b"", 0)]:
            with self.subTest(length=len(data)):
                result = self.run_capture(data)
                self.assertFalse(result["passed"])
                self.assertEqual(result["first_mismatch"], index)

    def test_normal_mode(self):
        mailbox = Mailbox(b"")
        result = runner.Tester(mailbox).run(CASE, debug=False)
        self.assertTrue(result["passed"])
        self.assertIn((2, 0, 0), mailbox.writes)

    def test_overflow_and_timeout_abort(self):
        for kwargs, error in [({"overflow": True}, RuntimeError),
                              ({"never_done": True}, TimeoutError)]:
            with self.subTest(kwargs=kwargs):
                mailbox = Mailbox(**kwargs)
                with self.assertRaises(error):
                    runner.Tester(mailbox).run(CASE, timeout=0)
                self.assertTrue(mailbox.reset_asserted)

    def test_invalid_divider(self):
        mailbox = Mailbox()
        with self.assertRaises(ValueError):
            runner.Tester(mailbox).run(CASE, half_period=7)
        self.assertEqual(mailbox.writes, [])


if __name__ == "__main__":
    unittest.main()
