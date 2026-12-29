# Workspace of the agent

This directory is mounted read-write on `/workspace` in both containers. It holds a small Python
project for the agent to work on: text and log utilities ([`src/app.py`](src/app.py)) and their tests
([`tests/test_app.py`](tests/test_app.py)).

```bash
python3 workspace/tests/test_app.py          # from the root of the repository, on the host
```

The agent image has no Python interpreter, so the agent cannot run these tests, on either profile.

`CLAUDE.md`, `.mcp.json` and `.claude/` are copies of the files in `../config/`. They only serve as
mount points: both containers see the copies prepared by step 03 instead.
