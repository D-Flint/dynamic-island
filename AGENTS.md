# Project change records

Read `README.md` and the current section of `HANDOFF.md` before editing. For
implemented changes, add a dated entry to `CHANGELOG.md` describing behavior,
relevant implementation files, verification, installation state, and known
limitations. Update the current handoff when follow-up work or guidance changes.
Keep historical entries and preserve unrelated work in the working tree.

## Completing changes

After changing the Dynamic Island plugin, install the updated files with
`python install.py`, then restart the shell with `omarchy restart shell` so the
running desktop loads the change. Run appropriate checks and report any
installation, restart, or verification failure rather than claiming success.

Commit completed changes using a concise imperative subject. Stage only files
or hunks belonging to the task, preserving unrelated work already in the tree.
If existing edits cannot be separated safely, explain the blocker instead of
including unrelated changes in the commit. Do not push unless requested.
