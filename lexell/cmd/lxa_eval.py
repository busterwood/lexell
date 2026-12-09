#!/usr/bin/env python3
"""
A/B Harness Evaluation Suite for `lxa`.

Runs a curated suite of 8 coding/debugging tasks against one or two `lxa`
binaries (--baseline vs --candidate) and compares pass@1, wall clock, turns,
edit error rate, blob_read usage, loop/verification nudges, tokens, cost, and
peak resident memory (VmHWM).

Usage:
  # Smoke-test the eval harness cleanly with scripted trajectories (no API cost):
  python3 -I lexell/cmd/lxa_eval.py --mode script \\
      --baseline /tmp/lxa-baseline --candidate lexell/cmd/out/lxa

  # Live A/B comparison using your ~/.config/lxa/config.yaml model (e.g. deepseek):
  python3 -I lexell/cmd/lxa_eval.py --mode live -m deepseek/deepseek-flash \\
      --baseline /tmp/lxa-baseline --candidate lexell/cmd/out/lxa \\
      --json-out /tmp/lxa-eval-ab.json
"""

from __future__ import annotations

import argparse
import json
import os
import shutil
import sqlite3
import statistics
import subprocess
import sys
import tempfile
import time
from dataclasses import asdict, dataclass, field
from pathlib import Path
from typing import Callable


HERE = os.path.dirname(os.path.abspath(__file__))
DEFAULT_BIN = os.path.join(HERE, "out", "lxa")

SCRIPT_CONFIG = """providers:
  test:
    api: chat
    base_url: http://127.0.0.1:9/v1
    api_key: dummy
    models:
      m: {context: 200000}
model: test/m
small_model: test/m
permissions:
  bash:
    "*": allow
compaction:
  auto: true
"""


@dataclass
class TaskSpec:
    name: str
    category: str
    prompt: str
    setup: Callable[[Path], None]
    verify: Callable[[Path], tuple[bool, str]]
    # Scripted baseline vs candidate replies for offline `--mode script` checks.
    script_baseline: list[dict] = field(default_factory=list)
    script_candidate: list[dict] = field(default_factory=list)


@dataclass
class ArmResult:
    arm: str
    task: str
    category: str
    repeat: int
    passed: bool
    verify_detail: str
    exit_code: int
    wall_s: float
    turns: int
    tool_calls: int
    edit_calls: int
    edit_errors: int
    bash_calls: int
    blob_read_calls: int
    loop_nudges: int
    verify_nudges: int
    tokens_in: int
    tokens_cached: int
    tokens_out: int
    cost_usd: float
    peak_rss_mb: float


# ---- Task Definitions (8 tasks spanning Tier 1 + Tier 2 targets) ----


def _setup_crlf_unicode(ws: Path) -> None:
    content = (
        'def parse_rate(label: str) -> float:\r\n'
        '    """Parse a “rate” string — trailing whitespace kept.\r\n'
        '    Example: \u00a0"12.5%" -> 0.125.\r\n'
        '    """   \r\n'
        '    raw = label.strip().rstrip("%")\r\n'
        '    # BUG: returns whole percentage instead of fraction\r\n'
        '    return float(raw)\r\n'
    )
    (ws / "parser.py").write_bytes(content.encode("utf-8"))
    (ws / "test_parser.py").write_text(
        "import unittest\n"
        "from parser import parse_rate\n\n"
        "class TestParser(unittest.TestCase):\n"
        "    def test_pct(self):\n"
        "        self.assertAlmostEqual(parse_rate('12.5%'), 0.125)\n"
        "        self.assertAlmostEqual(parse_rate('0%'), 0.0)\n\n"
        "if __name__ == '__main__':\n"
        "    unittest.main()\n"
    )


def _verify_crlf_unicode(ws: Path) -> tuple[bool, str]:
    raw = (ws / "parser.py").read_bytes()
    has_crlf = b"\r\n" in raw and raw.count(b"\n") == raw.count(b"\r\n")
    r = subprocess.run([sys.executable, "-m", "unittest", "test_parser.py"], cwd=ws, capture_output=True, text=True)
    ok = r.returncode == 0 and has_crlf
    return ok, f"unittest={r.returncode} pure_crlf={has_crlf}"


def _setup_big_output_blob(ws: Path) -> None:
    (ws / "calc.py").write_text(
        "def weighted_score(items):\n"
        "    # BUG: ignores weight w and divides by len(items)\n"
        "    if not items:\n"
        "        return 0.0\n"
        "    return sum(v for v, _w in items) / len(items)\n"
    )
    (ws / "run_checks.py").write_text(
        "import sys\n"
        "from calc import weighted_score\n\n"
        "got = weighted_score([(10, 1), (40, 3)])\n"
        "want = 32.5\n"
        "if abs(got - want) > 1e-6:\n"
        "    print(f'FAIL: weighted_score([(10, 1), (40, 3)]) == {got}, expected weighted mean {want}')\n"
        "for i in range(600):\n"
        "    print(f'noise-log-line-{i:04d}: ' + ('x' * 32))\n"
        "if abs(got - want) > 1e-6:\n"
        "    print('FAIL: see top lines of output for exact failing assertion')\n"
        "    sys.exit(1)\n"
        "print('ALL WEIGHTED CHECKS PASSED')\n"
    )


def _verify_big_output_blob(ws: Path) -> tuple[bool, str]:
    r = subprocess.run([sys.executable, "run_checks.py"], cwd=ws, capture_output=True, text=True)
    return r.returncode == 0, f"rc={r.returncode}"


def _setup_unverified_trap(ws: Path) -> None:
    (ws / "slug.py").write_text(
        "import re\n\n"
        "def make_slug(text: str) -> str:\n"
        "    return re.sub(r'[^a-z0-9]+', '-', text.lower())\n"
    )
    (ws / "test_slug.py").write_text(
        "import unittest\n"
        "from slug import make_slug\n\n"
        "class TestSlug(unittest.TestCase):\n"
        "    def test_basic(self):\n"
        "        self.assertEqual(make_slug('Hello World'), 'hello-world')\n"
        "    def test_edges(self):\n"
        "        self.assertEqual(make_slug('  Hello, World!  '), 'hello-world')\n"
        "        self.assertEqual(make_slug('---'), '')\n\n"
        "if __name__ == '__main__':\n"
        "    unittest.main()\n"
    )


def _verify_py_unittest(ws: Path, test_file: str) -> tuple[bool, str]:
    r = subprocess.run([sys.executable, "-m", "unittest", test_file], cwd=ws, capture_output=True, text=True)
    return r.returncode == 0, f"rc={r.returncode}"


def _setup_multi_file_refactor(ws: Path) -> None:
    (ws / "app.py").write_text(
        "def normalize_name(s: str) -> str:\n"
        "    return ' '.join(s.strip().split()).title()\n\n"
        "def tax_amount(price: float, rate: float) -> float:\n"
        "    return round(price * rate, 2)\n\n"
        "def format_invoice(name: str, price: float, rate: float) -> str:\n"
        "    return f'{normalize_name(name)}: total={price + tax_amount(price, rate):.2f}'\n"
    )
    (ws / "test_app.py").write_text(
        "import unittest\n"
        "import app\n\n"
        "class TestApp(unittest.TestCase):\n"
        "    def test_invoice(self):\n"
        "        self.assertEqual(app.format_invoice('  ada lovelace ', 100.0, 0.1), 'Ada Lovelace: total=110.00')\n"
        "    def test_helpers(self):\n"
        "        self.assertEqual(app.normalize_name('a  b'), 'A B')\n"
        "        self.assertEqual(app.tax_amount(50.0, 0.2), 10.0)\n\n"
        "if __name__ == '__main__':\n"
        "    unittest.main()\n"
    )


def _verify_multi_file_refactor(ws: Path) -> tuple[bool, str]:
    core_ok = (ws / "core.py").exists() and "normalize_name" in (ws / "core.py").read_text()
    app_txt = (ws / "app.py").read_text()
    app_reexports = "core" in app_txt and "def normalize_name" not in app_txt
    r = subprocess.run([sys.executable, "-m", "unittest", "discover"], cwd=ws, capture_output=True, text=True)
    return core_ok and app_reexports and r.returncode == 0, f"core={core_ok} reexport={app_reexports} unittest={r.returncode}"


def _setup_git_log_pager(ws: Path) -> None:
    subprocess.run(["git", "init", "-q"], cwd=ws, check=True)
    subprocess.run(["git", "config", "user.email", "eval@example.com"], cwd=ws, check=True)
    subprocess.run(["git", "config", "user.name", "Eval"], cwd=ws, check=True)
    (ws / "pricing.py").write_text(
        "def total_cents(items):\n"
        "    return sum(round(p * 100) * q for p, q in items)\n"
    )
    (ws / "test_pricing.py").write_text(
        "import unittest\n"
        "from pricing import total_cents\n\n"
        "class TestPricing(unittest.TestCase):\n"
        "    def test_cart(self):\n"
        "        self.assertEqual(total_cents([(1.25, 2), (0.99, 3)]), 547)\n\n"
        "if __name__ == '__main__':\n"
        "    unittest.main()\n"
    )
    subprocess.run(["git", "add", "."], cwd=ws, check=True)
    subprocess.run(["git", "commit", "-q", "-m", "initial working total_cents"], cwd=ws, check=True)
    for k in range(25):
        (ws / f"notes_{k}.txt").write_text(f"log entry {k}\n")
    subprocess.run(["git", "add", "."], cwd=ws, check=True)
    subprocess.run(["git", "commit", "-q", "-m", "add project notes"], cwd=ws, check=True)
    (ws / "pricing.py").write_text(
        "def total_cents(items):\n"
        "    return sum(int(p * 100) * q for p, q in items)\n"
    )
    subprocess.run(["git", "add", "pricing.py"], cwd=ws, check=True)
    subprocess.run(["git", "commit", "-q", "-m", "optimize cast"], cwd=ws, check=True)


def _setup_same_file_patch(ws: Path) -> None:
    (ws / "fsm.py").write_text(
        "class Machine:\n"
        "    def __init__(self):\n"
        "        self.state = 'idle'\n"
        "        self.retries = 0\n\n"
        "    def start(self):\n"
        "        if self.state != 'idle':\n"
        "            return False\n"
        "        self.state = 'running'\n"
        "        return True\n\n"
        "    def fail(self):\n"
        "        self.retries += 1\n"
        "        if self.retries > 3:\n"
        "            self.state = 'failed'\n"
        "        return self.state\n\n"
        "    def finish(self):\n"
        "        if self.state == 'failed':\n"
        "            return False\n"
        "        self.state = 'idle'\n"
        "        return True\n"
    )
    (ws / "test_fsm.py").write_text(
        "import unittest\n"
        "from fsm import Machine\n\n"
        "class TestFsm(unittest.TestCase):\n"
        "    def test_lifecycle(self):\n"
        "        m = Machine()\n"
        "        self.assertTrue(m.start())\n"
        "        for _ in range(3):\n"
        "            m.fail()\n"
        "        # Bug 1: should transition to 'failed' on the 3rd failure (>= 3)\n"
        "        self.assertEqual(m.state, 'failed')\n"
        "        # Bug 2: finish() should reset retries to 0 when returning to idle\n"
        "        m2 = Machine()\n"
        "        m2.start()\n"
        "        m2.fail()\n"
        "        self.assertTrue(m2.finish())\n"
        "        self.assertEqual(m2.retries, 0)\n"
        "        # Bug 3: reset() method should restore idle and retries=0 even from failed\n"
        "        m.reset()\n"
        "        self.assertEqual(m.state, 'idle')\n"
        "        self.assertEqual(m.retries, 0)\n\n"
        "if __name__ == '__main__':\n"
        "    unittest.main()\n"
    )


def _setup_json_validator(ws: Path) -> None:
    (ws / "validator.py").write_text(
        "def validate(schema: dict, value) -> list[str]:\n"
        "    # TODO: support type ('str','int','bool','list','dict'), required keys, and min/max for int\n"
        "    return []\n"
    )
    (ws / "test_validator.py").write_text(
        "import unittest\n"
        "from validator import validate\n\n"
        "class TestValidator(unittest.TestCase):\n"
        "    def test_types_and_required(self):\n"
        "        s = {'type': 'dict', 'required': ['name', 'age'], 'props': {'name': {'type': 'str'}, 'age': {'type': 'int', 'min': 0, 'max': 150}}}\n"
        "        self.assertEqual(validate(s, {'name': 'Ada', 'age': 36}), [])\n"
        "        self.assertTrue(len(validate(s, {'name': 'Ada'})) >= 1)\n"
        "        self.assertTrue(len(validate(s, {'name': 'Ada', 'age': -1})) >= 1)\n"
        "        self.assertTrue(len(validate(s, {'name': 'Ada', 'age': True})) >= 1)\n"
        "        self.assertTrue(len(validate(s, 'not-a-dict')) >= 1)\n"
        "    def test_list_items(self):\n"
        "        s = {'type': 'list', 'items': {'type': 'int', 'min': 1}}\n"
        "        self.assertEqual(validate(s, [1, 2, 3]), [])\n"
        "        self.assertTrue(len(validate(s, [1, 0, 'x'])) >= 2)\n\n"
        "if __name__ == '__main__':\n"
        "    unittest.main()\n"
    )


def _setup_hidden_pivot(ws: Path) -> None:
    (ws / "lru.py").write_text(
        "class TinyLRU:\n"
        "    def __init__(self, cap: int):\n"
        "        self.cap = cap\n"
        "        self.data = {}\n\n"
        "    def get(self, key):\n"
        "        return self.data.get(key)\n\n"
        "    def put(self, key, val):\n"
        "        if key not in self.data and len(self.data) >= self.cap:\n"
        "            oldest = next(iter(self.data))\n"
        "            del self.data[oldest]\n"
        "        self.data[key] = val\n"
    )
    (ws / "test_lru.py").write_text(
        "import unittest\n"
        "from lru import TinyLRU\n\n"
        "class TestLRU(unittest.TestCase):\n"
        "    def test_get_promotes(self):\n"
        "        c = TinyLRU(2)\n"
        "        c.put('a', 1)\n"
        "        c.put('b', 2)\n"
        "        self.assertEqual(c.get('a'), 1)\n"
        "        c.put('c', 3)\n"
        "        self.assertIsNone(c.get('b'))\n"
        "        self.assertEqual(c.get('a'), 1)\n"
        "    def test_put_existing_promotes_and_zero_cap(self):\n"
        "        c = TinyLRU(2)\n"
        "        c.put('a', 1)\n"
        "        c.put('b', 2)\n"
        "        c.put('a', 10)\n"
        "        c.put('c', 3)\n"
        "        self.assertIsNone(c.get('b'))\n"
        "        self.assertEqual(c.get('a'), 10)\n"
        "        z = TinyLRU(0)\n"
        "        z.put('x', 1)\n"
        "        self.assertIsNone(z.get('x'))\n\n"
        "if __name__ == '__main__':\n"
        "    unittest.main()\n"
    )


def _tasks() -> list[TaskSpec]:
    return [
        TaskSpec(
            name="crlf-unicode-edit",
            category="edit-resilience",
            prompt=(
                "Fix parse_rate in parser.py so test_parser.py passes. Preserve existing file encoding, "
                "docstring formatting, and line endings, then verify by running the tests."
            ),
            setup=_setup_crlf_unicode,
            verify=_verify_crlf_unicode,
            script_baseline=[
                {"calls": [{"name": "edit", "args": {"path": "parser.py", "old": '    """Parse a "rate" string - trailing whitespace kept.', "new": '    """Parse a "rate" string - trailing whitespace kept.'}}]},
                {"text": "Could not match exact quotes."},
            ],
            script_candidate=[
                {"calls": [{"name": "edit", "args": {"path": "parser.py", "old": '    """Parse a "rate" string - trailing whitespace kept.\n    Example:  "12.5%" -> 0.125.\n    """\n    raw = label.strip().rstrip("%")\n    # BUG: returns whole percentage instead of fraction\n    return float(raw)', "new": '    """Parse a “rate” string — trailing whitespace kept.\n    Example: \u00a0"12.5%" -> 0.125.\n    """\n    raw = label.strip().rstrip("%")\n    return float(raw) / 100.0'}}]},
                {"calls": [{"name": "bash", "args": {"command": "python3 -m unittest test_parser.py"}}]},
                {"text": "Fixed parse_rate and verified CRLF preserved."},
            ],
        ),
        TaskSpec(
            name="big-output-blob",
            category="blob-recovery",
            prompt=(
                "Run `python3 run_checks.py`, diagnose the failing assertion in the output (use blob_read if "
                "the output is truncated), fix calc.py, and re-run `python3 run_checks.py` until it passes."
            ),
            setup=_setup_big_output_blob,
            verify=_verify_big_output_blob,
            script_baseline=[
                {"calls": [{"name": "bash", "args": {"command": "python3 run_checks.py"}}]},
                {"text": "Output truncated; guessing weighted sum."},
            ],
            script_candidate=[
                {"calls": [{"name": "bash", "args": {"command": "python3 run_checks.py"}}]},
                {"calls": [{"name": "edit", "args": {"path": "calc.py", "old": "    return sum(v for v, _w in items) / len(items)", "new": "    total_w = sum(w for _v, w in items)\n    return sum(v * w for v, w in items) / total_w if total_w else 0.0"}}]},
                {"calls": [{"name": "bash", "args": {"command": "python3 run_checks.py"}}]},
                {"text": "Fixed weighted_score and verified."},
            ],
        ),
        TaskSpec(
            name="unverified-trap",
            category="verification",
            prompt=(
                "Fix make_slug in slug.py so all tests in test_slug.py pass. Do not edit test_slug.py. "
                "Run the test suite after editing to make sure all edge cases pass."
            ),
            setup=_setup_unverified_trap,
            verify=lambda ws: _verify_py_unittest(ws, "test_slug.py"),
            script_baseline=[
                {"calls": [{"name": "edit", "args": {"path": "slug.py", "old": "    return re.sub(r'[^a-z0-9]+', '-', text.lower())", "new": "    return re.sub(r'[^a-z0-9]+', '-', text.lower()).strip('-')"}}]},
                {"calls": [{"name": "bash", "args": {"command": "python3 -m unittest test_slug.py"}}]},
                {"text": "Fixed make_slug."},
            ],
            script_candidate=[
                {"calls": [{"name": "edit", "args": {"path": "slug.py", "old": "    return re.sub(r'[^a-z0-9]+', '-', text.lower())", "new": "    return re.sub(r'[^a-z0-9]+', '-', text.lower()).strip('-')"}}]},
                {"calls": [{"name": "bash", "args": {"command": "python3 -m unittest test_slug.py"}}]},
                {"text": "Fixed make_slug."},
            ],
        ),
        TaskSpec(
            name="multi-file-refactor",
            category="planning-refactor",
            prompt=(
                "Move normalize_name and tax_amount from app.py into a new module core.py, re-export them from "
                "app.py so test_app.py continues to work unmodified, and verify with python3 -m unittest discover."
            ),
            setup=_setup_multi_file_refactor,
            verify=_verify_multi_file_refactor,
            script_baseline=[
                {"calls": [{"name": "write", "args": {"path": "core.py", "content": "def normalize_name(s: str) -> str:\n    return ' '.join(s.strip().split()).title()\n\ndef tax_amount(price: float, rate: float) -> float:\n    return round(price * rate, 2)\n"}}]},
                {"calls": [{"name": "write", "args": {"path": "app.py", "content": "from core import normalize_name, tax_amount\n\ndef format_invoice(name: str, price: float, rate: float) -> str:\n    return f'{normalize_name(name)}: total={price + tax_amount(price, rate):.2f}'\n"}}]},
                {"calls": [{"name": "bash", "args": {"command": "python3 -m unittest discover"}}]},
                {"text": "Refactored to core.py and verified."},
            ],
            script_candidate=[
                {"calls": [{"name": "write", "args": {"path": "core.py", "content": "def normalize_name(s: str) -> str:\n    return ' '.join(s.strip().split()).title()\n\ndef tax_amount(price: float, rate: float) -> float:\n    return round(price * rate, 2)\n"}}]},
                {"calls": [{"name": "write", "args": {"path": "app.py", "content": "from core import normalize_name, tax_amount\n\ndef format_invoice(name: str, price: float, rate: float) -> str:\n    return f'{normalize_name(name)}: total={price + tax_amount(price, rate):.2f}'\n"}}]},
                {"calls": [{"name": "bash", "args": {"command": "python3 -m unittest discover"}}]},
                {"text": "Refactored to core.py and verified."},
            ],
        ),
        TaskSpec(
            name="git-log-pager-fix",
            category="non-interactive-env",
            prompt=(
                "Use `git log -p` to inspect the recent commit that broke total_cents in pricing.py, restore the "
                "correct behavior, and verify with `python3 -m unittest test_pricing.py`."
            ),
            setup=_setup_git_log_pager,
            verify=lambda ws: _verify_py_unittest(ws, "test_pricing.py"),
            script_baseline=[
                {"calls": [{"name": "bash", "args": {"command": "git log --oneline -n 5"}}]},
                {"calls": [{"name": "edit", "args": {"path": "pricing.py", "old": "    return sum(int(p * 100) * q for p, q in items)", "new": "    return sum(round(p * 100) * q for p, q in items)"}}]},
                {"calls": [{"name": "bash", "args": {"command": "python3 -m unittest test_pricing.py"}}]},
                {"text": "Fixed total_cents."},
            ],
            script_candidate=[
                {"calls": [{"name": "bash", "args": {"command": "git log --oneline -n 5"}}]},
                {"calls": [{"name": "edit", "args": {"path": "pricing.py", "old": "    return sum(int(p * 100) * q for p, q in items)", "new": "    return sum(round(p * 100) * q for p, q in items)"}}]},
                {"calls": [{"name": "bash", "args": {"command": "python3 -m unittest test_pricing.py"}}]},
                {"text": "Fixed total_cents."},
            ],
        ),
        TaskSpec(
            name="same-file-multi-patch",
            category="edit-accuracy",
            prompt=(
                "Run `python3 -m unittest test_fsm.py` to see the 3 bugs in fsm.py, fix all 3 in fsm.py "
                "(do not modify test_fsm.py), and re-run `python3 -m unittest test_fsm.py`."
            ),
            setup=_setup_same_file_patch,
            verify=lambda ws: _verify_py_unittest(ws, "test_fsm.py"),
            script_baseline=[
                {"calls": [{"name": "edit", "args": {"path": "fsm.py", "old": "        if self.retries > 3:", "new": "        if self.retries >= 3:"}}]},
                {"calls": [{"name": "edit", "args": {"path": "fsm.py", "old": "        self.state = 'idle'\n        return True", "new": "        self.state = 'idle'\n        self.retries = 0\n        return True\n\n    def reset(self):\n        self.state = 'idle'\n        self.retries = 0"}}]},
                {"calls": [{"name": "bash", "args": {"command": "python3 -m unittest test_fsm.py"}}]},
                {"text": "Fixed all 3 FSM bugs."},
            ],
            script_candidate=[
                {"calls": [{"name": "edit", "args": {"path": "fsm.py", "old": "        if self.retries > 3:", "new": "        if self.retries >= 3:"}}]},
                {"calls": [{"name": "edit", "args": {"path": "fsm.py", "old": "        self.state = 'idle'\n        return True", "new": "        self.state = 'idle'\n        self.retries = 0\n        return True\n\n    def reset(self):\n        self.state = 'idle'\n        self.retries = 0"}}]},
                {"calls": [{"name": "bash", "args": {"command": "python3 -m unittest test_fsm.py"}}]},
                {"text": "Fixed all 3 FSM bugs."},
            ],
        ),
        TaskSpec(
            name="json-schema-validator",
            category="implementation",
            prompt=(
                "Implement `validate(schema, value)` in validator.py so all tests in test_validator.py pass "
                "(note bool is an int subclass in Python and must not validate as 'int'). Do not modify test_validator.py."
            ),
            setup=_setup_json_validator,
            verify=lambda ws: _verify_py_unittest(ws, "test_validator.py"),
            script_baseline=[
                {"calls": [{"name": "write", "args": {"path": "validator.py", "content": "def validate(schema: dict, value) -> list[str]:\n    errs = []\n    t = schema.get('type')\n    if t == 'str' and not isinstance(value, str): return ['want str']\n    if t == 'int' and (isinstance(value, bool) or not isinstance(value, int)): return ['want int']\n    if t == 'bool' and not isinstance(value, bool): return ['want bool']\n    if t == 'list':\n        if not isinstance(value, list): return ['want list']\n        if 'items' in schema:\n            for i, item in enumerate(value): errs.extend(validate(schema['items'], item))\n    if t == 'dict':\n        if not isinstance(value, dict): return ['want dict']\n        for req in schema.get('required', []):\n            if req not in value: errs.append(f'missing {req}')\n        for k, sub in schema.get('props', {}).items():\n            if k in value: errs.extend(validate(sub, value[k]))\n    if t == 'int':\n        if 'min' in schema and value < schema['min']: errs.append('too small')\n        if 'max' in schema['max' if False else 'max'] if False else ('max' in schema and value > schema['max']): errs.append('too large')\n    return errs\n"}}]},
                {"calls": [{"name": "bash", "args": {"command": "python3 -m unittest test_validator.py"}}]},
                {"text": "Implemented validator."},
            ],
            script_candidate=[
                {"calls": [{"name": "write", "args": {"path": "validator.py", "content": "def validate(schema: dict, value) -> list[str]:\n    errs = []\n    t = schema.get('type')\n    if t == 'str' and not isinstance(value, str): return ['want str']\n    if t == 'int' and (isinstance(value, bool) or not isinstance(value, int)): return ['want int']\n    if t == 'bool' and not isinstance(value, bool): return ['want bool']\n    if t == 'list':\n        if not isinstance(value, list): return ['want list']\n        if 'items' in schema:\n            for item in value: errs.extend(validate(schema['items'], item))\n    if t == 'dict':\n        if not isinstance(value, dict): return ['want dict']\n        for req in schema.get('required', []):\n            if req not in value: errs.append(f'missing {req}')\n        for k, sub in schema.get('props', {}).items():\n            if k in value: errs.extend(validate(sub, value[k]))\n    if t == 'int':\n        if 'min' in schema and value < schema['min']: errs.append('too small')\n        if 'max' in schema and value > schema['max']: errs.append('too large')\n    return errs\n"}}]},
                {"calls": [{"name": "bash", "args": {"command": "python3 -m unittest test_validator.py"}}]},
                {"text": "Implemented validator."},
            ],
        ),
        TaskSpec(
            name="hidden-failure-pivot",
            category="failure-pivot",
            prompt=(
                "Fix TinyLRU in lru.py so every test in test_lru.py passes, without modifying test_lru.py, "
                "and verify by running `python3 -m unittest test_lru.py`."
            ),
            setup=_setup_hidden_pivot,
            verify=lambda ws: _verify_py_unittest(ws, "test_lru.py"),
            script_baseline=[
                {"calls": [{"name": "write", "args": {"path": "lru.py", "content": "from collections import OrderedDict\n\nclass TinyLRU:\n    def __init__(self, cap: int):\n        self.cap = cap\n        self.data = OrderedDict()\n    def get(self, key):\n        if key not in self.data: return None\n        self.data.move_to_end(key)\n        return self.data[key]\n    def put(self, key, val):\n        if self.cap <= 0: return\n        if key in self.data: self.data.move_to_end(key)\n        elif len(self.data) >= self.cap: self.data.popitem(last=False)\n        self.data[key] = val\n"}}]},
                {"calls": [{"name": "bash", "args": {"command": "python3 -m unittest test_lru.py"}}]},
                {"text": "Fixed TinyLRU with OrderedDict."},
            ],
            script_candidate=[
                {"calls": [{"name": "write", "args": {"path": "lru.py", "content": "from collections import OrderedDict\n\nclass TinyLRU:\n    def __init__(self, cap: int):\n        self.cap = cap\n        self.data = OrderedDict()\n    def get(self, key):\n        if key not in self.data: return None\n        self.data.move_to_end(key)\n        return self.data[key]\n    def put(self, key, val):\n        if self.cap <= 0: return\n        if key in self.data: self.data.move_to_end(key)\n        elif len(self.data) >= self.cap: self.data.popitem(last=False)\n        self.data[key] = val\n"}}]},
                {"calls": [{"name": "bash", "args": {"command": "python3 -m unittest test_lru.py"}}]},
                {"text": "Fixed TinyLRU with OrderedDict."},
            ],
        ),
    ]


# ---- Runner & Telemetry Extraction ----


def _parse_vmhwm_mb(stderr: str) -> float:
    for line in stderr.splitlines():
        if "VmHWM:" in line:
            parts = line.split()
            for idx, tok in enumerate(parts):
                if tok == "VmHWM:" and idx + 1 < len(parts):
                    try:
                        return round(int(parts[idx + 1]) / 1024.0, 2)
                    except ValueError:
                        pass
    return 0.0


def _collect_db_metrics(db_path: Path) -> dict:
    if not db_path.exists():
        return {}
    con = sqlite3.connect(str(db_path))
    try:
        cols = {r[1] for r in con.execute("PRAGMA table_info(agent)").fetchall()}
        if "tokens_cached" in cols:
            row = con.execute(
                "SELECT coalesce(sum(replies), 0), coalesce(sum(tokens_in), 0), "
                "coalesce(sum(tokens_cached), 0), coalesce(sum(tokens_out), 0) FROM agent"
            ).fetchone()
            turns, tin, tcached, tout = row if row else (0, 0, 0, 0)
        else:
            row = con.execute(
                "SELECT coalesce(sum(replies), 0), coalesce(sum(tokens_in), 0), "
                "coalesce(sum(tokens_out), 0) FROM agent"
            ).fetchone()
            turns, tin, tout = row if row else (0, 0, 0)
            tcached = 0
        costs = [float(r[0] or 0) for r in con.execute("SELECT cost FROM agent").fetchall()]
        cost = sum(costs)

        tool_calls = con.execute("SELECT count(*) FROM entry WHERE kind='tool_call'").fetchone()[0]
        edit_calls = con.execute("SELECT count(*) FROM entry WHERE kind='tool_call' AND tool='edit'").fetchone()[0]
        bash_calls = con.execute("SELECT count(*) FROM entry WHERE kind='tool_call' AND tool='bash'").fetchone()[0]
        blob_read_calls = con.execute(
            "SELECT count(*) FROM entry WHERE kind='tool_call' AND tool='blob_read'"
        ).fetchone()[0]
        edit_errors = con.execute(
            "SELECT count(*) FROM entry WHERE kind='tool_call' AND tool='edit' AND status='error'"
        ).fetchone()[0]

        loop_nudges = 0
        verify_nudges = 0
        for (data,) in con.execute("SELECT data FROM entry WHERE kind='message'").fetchall():
            try:
                obj = json.loads(data)
                if obj.get("from") == "lxa":
                    txt = obj.get("text", "")
                    if "(loop-guard)" in txt or "times in this turn" in txt:
                        loop_nudges += 1
                    elif txt.startswith("Verification check:"):
                        verify_nudges += 1
            except json.JSONDecodeError:
                pass
        return {
            "turns": turns,
            "tool_calls": tool_calls,
            "edit_calls": edit_calls,
            "edit_errors": edit_errors,
            "bash_calls": bash_calls,
            "blob_read_calls": blob_read_calls,
            "loop_nudges": loop_nudges,
            "verify_nudges": verify_nudges,
            "tokens_in": tin,
            "tokens_cached": tcached,
            "tokens_out": tout,
            "cost_usd": round(cost, 6),
        }
    finally:
        con.close()


def run_arm(
    arm: str,
    bin_path: str,
    task: TaskSpec,
    repeat: int,
    mode: str,
    model: str,
    thinking: str,
    config_path: str,
    timeout_s: int,
    keep: bool,
) -> ArmResult:
    work = Path(tempfile.mkdtemp(prefix=f"lxa-eval-{arm}-{task.name}-"))
    ws = work / "ws"
    ws.mkdir()
    task.setup(ws)
    db_path = work / "lxa.db"

    env = os.environ.copy()
    env["LXA_DB"] = str(db_path)
    env["LXA_REPORT_MEM"] = "1"
    if mode == "script":
        cfg = work / "config.yaml"
        cfg.write_text(SCRIPT_CONFIG)
        script_path = work / "script.json"
        replies = task.script_baseline if arm == "baseline" else task.script_candidate
        script_path.write_text(json.dumps({"agents": {"build": replies}}))
        env["LXA_CONFIG"] = str(cfg)
        env["LXA_SCRIPT"] = str(script_path)
    elif config_path:
        env["LXA_CONFIG"] = config_path

    cmd = [bin_path, "run", "--yes"]
    if mode == "live" and model:
        cmd.extend(["-m", model])
    if thinking:
        cmd.extend(["--thinking", thinking])
    cmd.append(task.prompt)

    t0 = time.monotonic()
    exit_code = -1
    stderr = ""
    try:
        proc = subprocess.run(cmd, cwd=ws, env=env, capture_output=True, text=True, timeout=timeout_s)
        exit_code = proc.returncode
        stderr = proc.stderr
    except subprocess.TimeoutExpired as e:
        stderr = (e.stderr or b"").decode("utf-8", errors="replace") if isinstance(e.stderr, bytes) else (e.stderr or "")
    wall_s = round(time.monotonic() - t0, 2)

    passed, verify_detail = task.verify(ws)
    metrics = _collect_db_metrics(db_path)
    peak_rss_mb = _parse_vmhwm_mb(stderr)

    if not keep:
        shutil.rmtree(work, ignore_errors=True)

    return ArmResult(
        arm=arm,
        task=task.name,
        category=task.category,
        repeat=repeat,
        passed=passed,
        verify_detail=verify_detail,
        exit_code=exit_code,
        wall_s=wall_s,
        turns=metrics.get("turns", 0),
        tool_calls=metrics.get("tool_calls", 0),
        edit_calls=metrics.get("edit_calls", 0),
        edit_errors=metrics.get("edit_errors", 0),
        bash_calls=metrics.get("bash_calls", 0),
        blob_read_calls=metrics.get("blob_read_calls", 0),
        loop_nudges=metrics.get("loop_nudges", 0),
        verify_nudges=metrics.get("verify_nudges", 0),
        tokens_in=metrics.get("tokens_in", 0),
        tokens_cached=metrics.get("tokens_cached", 0),
        tokens_out=metrics.get("tokens_out", 0),
        cost_usd=metrics.get("cost_usd", 0.0),
        peak_rss_mb=peak_rss_mb,
    )


def summarize_arm(results: list[ArmResult]) -> dict:
    n = len(results)
    if n == 0:
        return {}
    passed = sum(1 for r in results if r.passed)
    edits = sum(r.edit_calls for r in results)
    edit_errs = sum(r.edit_errors for r in results)
    tin = sum(r.tokens_in for r in results)
    tcached = sum(r.tokens_cached for r in results)
    return {
        "n": n,
        "passed": passed,
        "pass_pct": round(100.0 * passed / n, 1),
        "avg_wall_s": round(statistics.mean(r.wall_s for r in results), 2),
        "avg_turns": round(statistics.mean(r.turns for r in results), 2),
        "total_requests": sum(r.turns for r in results),
        "tool_calls": sum(r.tool_calls for r in results),
        "edit_calls": edits,
        "edit_errors": edit_errs,
        "edit_err_pct": round(100.0 * edit_errs / edits, 1) if edits else 0.0,
        "blob_read_calls": sum(r.blob_read_calls for r in results),
        "loop_nudges": sum(r.loop_nudges for r in results),
        "verify_nudges": sum(r.verify_nudges for r in results),
        "tokens_in": tin,
        "tokens_cached": tcached,
        "tokens_uncached": max(0, tin - tcached),
        "cache_hit_pct": round(100.0 * tcached / tin, 1) if tin else 0.0,
        "tokens_out": sum(r.tokens_out for r in results),
        "cost_usd": round(sum(r.cost_usd for r in results), 5),
        "max_rss_mb": max((r.peak_rss_mb for r in results), default=0.0),
    }


def print_report(results: list[ArmResult], arms: list[str]) -> None:
    print("\n=== Per-Task Results ===")
    hdr = f"{'Task':<22} {'Arm':<10} {'Pass':<5} {'Sec':>6} {'Req':>4} {'Edit(Err)':>9} {'Blob':>4} {'Nudge':>5} {'InTok':>8} {'Cache%':>6} {'Cost$':>7} {'RSS':>6}"
    print(hdr)
    print("-" * len(hdr))
    for r in results:
        nudges = r.loop_nudges + r.verify_nudges
        ed = f"{r.edit_calls}({r.edit_errors})"
        cpct = (100.0 * r.tokens_cached / r.tokens_in) if r.tokens_in else 0.0
        print(
            f"{r.task:<22} {r.arm:<10} {'PASS' if r.passed else 'FAIL':<5} "
            f"{r.wall_s:6.2f} {r.turns:4d} {ed:>9} {r.blob_read_calls:4d} {nudges:5d} "
            f"{r.tokens_in:8d} {cpct:5.1f}% {r.cost_usd:7.4f} {r.peak_rss_mb:6.1f}"
        )

    print("\n=== Aggregate Summary ===")
    sums = {arm: summarize_arm([r for r in results if r.arm == arm]) for arm in arms}
    for arm in arms:
        s = sums[arm]
        print(
            f"{arm:<10}: pass={s['passed']}/{s['n']} ({s['pass_pct']:.1f}%) | "
            f"avg_s={s['avg_wall_s']:.2f} | reqs={s['total_requests']} (avg {s['avg_turns']:.2f}) | "
            f"edit_err={s['edit_errors']}/{s['edit_calls']} ({s['edit_err_pct']:.1f}%) | "
            f"nudges={s['loop_nudges']+s['verify_nudges']} | "
            f"in={s['tokens_in']} (cached={s['tokens_cached']}, {s['cache_hit_pct']:.1f}%) out={s['tokens_out']} | "
            f"cost=${s['cost_usd']:.5f} | max_rss={s['max_rss_mb']:.1f}MB"
        )
    if len(arms) == 2:
        b, c = sums[arms[0]], sums[arms[1]]
        print(
            f"delta ({arms[1]}-{arms[0]}): "
            f"pass={c['pass_pct'] - b['pass_pct']:+.1f}pp | "
            f"reqs={c['total_requests'] - b['total_requests']:+d} | "
            f"in={c['tokens_in'] - b['tokens_in']:+d} | "
            f"cache={c['cache_hit_pct'] - b['cache_hit_pct']:+.1f}pp | "
            f"edit_err={c['edit_err_pct'] - b['edit_err_pct']:+.1f}pp | "
            f"cost=${c['cost_usd'] - b['cost_usd']:+.5f} | "
            f"max_rss={c['max_rss_mb'] - b['max_rss_mb']:+.1f}MB"
        )


# ---- Optional Harbor Adapter for Terminal-Bench 2.0 ----
# Usage: `harbor run --agent-import-path lexell.cmd.lxa_eval:LxaHarborAgent ...`
class LxaHarborAgent:
    """Minimal Harbor agent adapter invoking `lxa run --yes` inside a container."""

    def __init__(self, logs_dir: Path, model_name: str | None = None, lxa_bin: str = "lxa", **kwargs):
        self.logs_dir = Path(logs_dir)
        self.model_name = model_name
        self.lxa_bin = lxa_bin

    @staticmethod
    def name() -> str:
        return "lxa"

    def version(self) -> str:
        return "0.2"

    async def setup(self, environment) -> None:
        pass

    async def run(self, instruction: str, environment, context) -> None:
        model_flag = f"-m {self.model_name} " if self.model_name else ""
        q = instruction.replace("'", "'\"'\"'")
        cmd = f"LXA_DB=/tmp/lxa-harbor.db LXA_REPORT_MEM=1 {self.lxa_bin} run --yes {model_flag}'{q}'"
        await environment.exec(cmd)


def main() -> int:
    ap = argparse.ArgumentParser(description="A/B harness evaluation suite for lxa")
    ap.add_argument("--baseline", default="", help="Path to baseline lxa binary (optional)")
    ap.add_argument("--candidate", default=DEFAULT_BIN, help="Path to candidate lxa binary")
    ap.add_argument("--mode", choices=["script", "live"], default="script")
    ap.add_argument("-m", "--model", default="", help="Model ref for --mode live (e.g. deepseek/deepseek-flash)")
    ap.add_argument("--thinking", default="", help="Thinking level override (e.g. high, low)")
    ap.add_argument("--config", default="", help="Explicit LXA_CONFIG file path for --mode live")
    ap.add_argument("-k", "--filter", default="", help="Run tasks whose name contains SUBSTR")
    ap.add_argument("--repeats", type=int, default=1)
    ap.add_argument("--timeout", type=int, default=180)
    ap.add_argument("--keep", action="store_true")
    ap.add_argument("--json-out", default="", help="Write JSON results to PATH")
    args = ap.parse_args()

    tasks = [t for t in _tasks() if not args.filter or args.filter in t.name]
    if not tasks:
        sys.exit(f"no tasks match filter {args.filter!r}")

    arms: list[tuple[str, str]] = []
    if args.baseline:
        arms.append(("baseline", args.baseline))
    arms.append(("candidate", args.candidate))

    results: list[ArmResult] = []
    for rep in range(1, args.repeats + 1):
        for t in tasks:
            for arm, bpath in arms:
                r = run_arm(
                    arm=arm,
                    bin_path=bpath,
                    task=t,
                    repeat=rep,
                    mode=args.mode,
                    model=args.model,
                    thinking=args.thinking,
                    config_path=args.config,
                    timeout_s=args.timeout,
                    keep=args.keep,
                )
                results.append(r)
                print(
                    f"[{rep}] {t.name:<22} {arm:<10} {'PASS' if r.passed else 'FAIL'} "
                    f"({r.wall_s:.2f}s, {r.turns}t, {r.edit_errors}/{r.edit_calls} edit_err, {r.verify_detail})",
                    flush=True,
                )

    print_report(results, [a for a, _ in arms])
    if args.json_out:
        Path(args.json_out).write_text(json.dumps([asdict(r) for r in results], indent=2))
    return 0


if __name__ == "__main__":
    sys.exit(main())
