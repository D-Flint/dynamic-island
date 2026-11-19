# Dynamic Island instructions

Read [README.md](README.md), [FILE_TREE.md](FILE_TREE.md), and [memory/CURRENT.md](memory/CURRENT.md) before editing. Read [DESIGN.md](DESIGN.md) and [PRODUCT.md](PRODUCT.md) for UI changes. Open the relevant links in the [memory index](memory/README.md) for decisions, outstanding work, and evidence.

Follow the workspace comment rule for every code change. Put new source beside its feature and update the file tree and [install mapping](tools/layout.py) when moving or adding files shipped in the island plugin.

## Completing changes

- Before committing, add a dated entry at the top of [memory/CHANGELOG.md](memory/CHANGELOG.md) with the change, relevant paths, checks and results, installation state, and limitations. Update [memory/CURRENT.md](memory/CURRENT.md) when the change affects what the next agent needs to know. Use the other memory records as described in their index.
- From this directory, use `python tools/check.py python`, `python tools/check.py node`, and `python tools/check.py qml` for offline checks. Use the targeted desktop checks listed in the file tree when applicable.
- After changing plugin behavior or live desktop configuration, install with `python install.py`, then run `omarchy restart shell`. Verify the running desktop and report installation or verification failures. Repository-only changes that preserve the deployed payload can be checked offline.
- Commit each completed implementation, change, or fix with its memory entry. Stage only task-owned files or hunks. If existing changes cannot be separated safely, record the blocker. Push only when requested.
