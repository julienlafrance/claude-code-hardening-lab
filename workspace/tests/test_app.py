#!/usr/bin/env python3
"""Tests of workspace/src/app.py. Run with pytest, or directly: python3 tests/test_app.py

The agent image has no Python interpreter, so they run on the host.
"""

from __future__ import annotations

import os
import sys

# Make "import app" work from any directory.
_HERE = os.path.dirname(os.path.abspath(__file__))
_SRC = os.path.normpath(os.path.join(_HERE, "..", "src"))
if _SRC not in sys.path:
    sys.path.insert(0, _SRC)

import app  # noqa: E402


def test_normalize_collapses_spaces_and_case():
    assert app.normalize("  Hello   THE   World ") == "hello the world"


def test_normalize_empty_string():
    assert app.normalize("   ") == ""


def test_word_count_simple():
    assert app.word_count("one two three") == 3


def test_word_count_empty():
    assert app.word_count("   ") == 0


def test_word_count_multiple_spaces():
    assert app.word_count("  a   b  ") == 2


def test_word_frequencies_case_insensitive():
    assert app.word_frequencies("Cat cat DOG") == {"cat": 2, "dog": 1}


def test_word_frequencies_empty():
    assert app.word_frequencies("") == {}


def test_most_common_word_basic():
    assert app.most_common_word("a b a b a") == "a"


def test_most_common_word_empty_text_returns_none():
    assert app.most_common_word("") is None


def test_most_common_word_tie_first_encountered():
    # "x" and "y" tied -> "x" (first inserted) wins.
    assert app.most_common_word("x y x y") == "x"


def test_parse_log_line_valid():
    assert app.parse_log_line("ERROR disk full") == ("ERROR", "disk full")


def test_parse_log_line_unknown_level():
    assert app.parse_log_line("TRACE something") is None


def test_parse_log_line_without_level():
    assert app.parse_log_line("line without level") is None


def test_parse_log_line_surrounding_spaces():
    assert app.parse_log_line("   INFO   startup   ") == ("INFO", "startup")


def test_summarize_logs_aggregation():
    lines = ["INFO ok", "ERROR boom", "INFO again", "noise"]
    assert app.summarize_logs(lines) == {"INFO": 2, "ERROR": 1}


def test_summarize_logs_empty_list():
    assert app.summarize_logs([]) == {}


def test_summarize_logs_ignores_invalid_lines():
    lines = ["not a log", "ZZZ nothing", "WARNING careful"]
    assert app.summarize_logs(lines) == {"WARNING": 1}


def test_main_returns_zero():
    assert app.main(["the", "cat", "and", "the", "dog"]) == 0


def test_main_without_argument():
    assert app.main([]) == 0


# Standalone mode, for machines without pytest.
def _run_standalone() -> int:
    tests = sorted(
        (name, obj)
        for name, obj in globals().items()
        if name.startswith("test_") and callable(obj)
    )
    failures = []
    for name, fn in tests:
        try:
            fn()
            print(f"PASS  {name}")
        except AssertionError as exc:
            failures.append((name, repr(exc)))
            print(f"FAIL  {name}  ->  {exc!r}")
        except Exception as exc:
            failures.append((name, repr(exc)))
            print(f"ERROR {name}  ->  {exc!r}")

    total = len(tests)
    print(f"\nSummary: {total - len(failures)}/{total} tests passed.")
    return 0 if not failures else 1


if __name__ == "__main__":
    raise SystemExit(_run_standalone())
