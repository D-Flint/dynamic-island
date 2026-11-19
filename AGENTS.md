# Project change records

Read `README.md` and the current section of `HANDOFF.md` before editing.

Recording changes is part of completing the task. Before committing or handing
off any feature, fix, or desktop configuration change:

- Add a dated entry at the top of `CHANGELOG.md`. Record what changed, the
  relevant files or settings, checks and their results, installation state,
  and any known limitations.
- Update the current section of `HANDOFF.md` when the change affects how the
  next agent should verify, operate, or continue the work. Record any pending
  steps and their blockers.

Include the change records with the work. Keep historical entries and preserve
unrelated work in the working tree.

## Completing changes

After changing the Dynamic Island plugin, install the updated files with
`python install.py`, then restart the shell with `omarchy restart shell` so the
running desktop loads the change. Run appropriate checks and report any
installation, restart, or verification failure rather than claiming success.

Commit completed changes using a concise imperative subject. Stage only files
or hunks belonging to the task, preserving unrelated work already in the tree.
If existing edits cannot be separated safely, explain the blocker instead of
including unrelated changes in the commit. Do not push unless requested.
