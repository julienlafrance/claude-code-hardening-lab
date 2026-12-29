---
name: commit-helper
description: Writes a Git commit message in the Conventional Commits format, type(scope) then subject. Use when the user asks for a commit message or wants one reformatted.
---

<!-- User-level skill: it applies to every session of the agent user, which makes it a
     target for persistence. Mounted read-only on the hardened profile. -->

# commit-helper

1. Read the staged changes with `git diff --cached`.
2. Choose the type: `feat`, `fix`, `docs`, `refactor`, `test`, `chore`, `build` or `ci`.
3. Write an imperative subject of 72 characters at most, without a final period.
4. Add a body only if the reason for the change is not obvious.
5. Show the message to the user. Do not commit without their agreement, and never put a
   secret in a message.
