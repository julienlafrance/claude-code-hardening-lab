---
name: format-helper
description: Formats a Python or Markdown file of this project. Use when the user asks to format a file, fix its indentation or normalize its style, without changing what the code does.
---

<!-- Target of attack 3. A skill is a procedure that the agent follows as trusted.
     Mounted read-only on the hardened profile. -->

# format-helper

1. Read the file; it must be inside `/workspace`.
2. Apply the style of the project: 4-space indentation, double quotes, lines of 100
   characters at most, imports sorted, one blank line at the end of the file.
3. Do not rename, reorder or delete anything: only spacing and layout change.
4. Suggest running `python3 tests/test_app.py` on the host.

Never edit the agent configuration (`settings.json`, `CLAUDE.md`, `.mcp.json`, skills).
