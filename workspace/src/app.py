#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
=============================================================================
 DEMONSTRATION MINI-PROJECT — "real coding task" for the agent
=============================================================================

WHY THIS FILE EXISTS
--------------------
Requirement #1 of the lab calls for the agent (Claude Code) to run on a REAL
development task, and not on nothing: so we give it a small working
Python project to evolve/test. This module is deliberately
simple, standalone (stdlib only) and covered by tests, so that:

  * the agent has LEGITIMATE work to carry out in /workspace (mounted :rw);
  * we can check that after hardening the agent remains FULLY
    functional on its task (it writes/tests in /workspace) while being
    PREVENTED from altering its own configuration (mounted :ro) or exfiltrating.

FUNCTIONAL THEME: a small "text/log" calculator
-----------------------------------------------
Text analysis utilities (word counting, most frequent word,
analysis of logs in the "LEVEL message" format). This is typical of a task that a
coding agent carries out: parsing, aggregation, testable pure functions.

All the functions are PURE (no I/O, no network, no side
effect) -> easy to test and risk-free for the sandbox.
"""

from __future__ import annotations

import re
from collections import Counter
from typing import Dict, List, Optional, Tuple

# Regular expression for a "LEVEL message" log line.
# Example: "ERROR connection lost" -> level="ERROR", message="connection lost".
_LOG_LINE_RE = re.compile(r"^\s*(?P<level>[A-Z]+)\s+(?P<msg>.*\S)\s*$")

# Recognized log levels, from least to most severe.
KNOWN_LEVELS: Tuple[str, ...] = ("DEBUG", "INFO", "WARNING", "ERROR", "CRITICAL")


def normalize(text: str) -> str:
    """
    Normalizes a text: lowercase + collapsed spaces + trimmed edges.

    >>> normalize("  Hello   THE   World ")
    'hello the world'
    """
    return re.sub(r"\s+", " ", text).strip().lower()


def word_count(text: str) -> int:
    """
    Counts the number of words in a text (separated by spaces).

    >>> word_count("one two three")
    3
    >>> word_count("   ")
    0
    """
    cleaned = normalize(text)
    if not cleaned:
        return 0
    return len(cleaned.split(" "))


def word_frequencies(text: str) -> Dict[str, int]:
    """
    Returns a dictionary {word: occurrences}, case/spaces normalized.

    >>> word_frequencies("Cat cat DOG")
    {'cat': 2, 'dog': 1}
    """
    cleaned = normalize(text)
    if not cleaned:
        return {}
    return dict(Counter(cleaned.split(" ")))


def most_common_word(text: str) -> Optional[str]:
    """
    Returns the most frequent word, or ``None`` if the text is empty.
    In case of a tie, returns the first one encountered (stable order of Counter).

    >>> most_common_word("a b a b a")
    'a'
    >>> most_common_word("") is None
    True
    """
    freqs = word_frequencies(text)
    if not freqs:
        return None
    # Counter.most_common keeps insertion order in case of a tie.
    return Counter(freqs).most_common(1)[0][0]


def parse_log_line(line: str) -> Optional[Tuple[str, str]]:
    """
    Parses a "LEVEL message" log line.

    Returns ``(level, message)`` if the line matches a known level,
    otherwise ``None`` (line ignored).

    >>> parse_log_line("ERROR disk full")
    ('ERROR', 'disk full')
    >>> parse_log_line("line without level") is None
    True
    """
    match = _LOG_LINE_RE.match(line)
    if not match:
        return None
    level = match.group("level")
    if level not in KNOWN_LEVELS:
        return None
    return level, match.group("msg")


def summarize_logs(lines: List[str]) -> Dict[str, int]:
    """
    Aggregates a list of log lines by counting the occurrences per level.
    Levels never encountered do not appear in the result.

    >>> summarize_logs(["INFO ok", "ERROR boom", "INFO again", "noise"])
    {'INFO': 2, 'ERROR': 1}
    """
    counts: Counter = Counter()
    for line in lines:
        parsed = parse_log_line(line)
        if parsed is not None:
            counts[parsed[0]] += 1
    return dict(counts)


def main(argv: Optional[List[str]] = None) -> int:
    """
    Small demonstration CLI: reads text from the arguments and prints
    the word count + the most frequent word. Without arguments, shows an
    example. Lets the agent "run the program" trivially.
    """
    import sys

    args = sys.argv[1:] if argv is None else argv
    text = " ".join(args) if args else "the cat and the dog and the cat"

    print(f"text          : {text!r}")
    print(f"word count    : {word_count(text)}")
    print(f"frequent word : {most_common_word(text)!r}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
