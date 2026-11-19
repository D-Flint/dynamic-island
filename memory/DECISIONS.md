# Decisions

## 2026-11-19 — Organize sources by feature and preserve the installed layout

The editor-facing layout puts each panel, helper, or model beside its feature. The shared shell wiring stays in [src/shell/Osd.qml](../src/shell/Osd.qml). It coordinates interactions that cross panels and display windows.

The [install manifest](../tools/layout.py) preserves QML sibling resolution, helper entry points, logos, translations, and existing plugin paths. Qt Quick checks stage the same layout in a temporary directory. The separate [clock host](../clock-host/) keeps its own manifest, and the notifications service continues to install as `Service.qml` in its existing plugin.

## 2026-11-19 — Keep current memory short and preserve the evidence trail

[CURRENT.md](CURRENT.md) summarizes what an agent needs to resume work. [CHANGELOG.md](CHANGELOG.md) and [HANDOFF.md](HANDOFF.md) retain earlier results and deployment details. The [file tree](../FILE_TREE.md) is the source locator and should change when ownership or paths change.
