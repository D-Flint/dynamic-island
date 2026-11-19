# Product

<!-- impeccable:product-schema 1 -->

## Platform

Native Linux desktop: Qt Quick / Quickshell on Omarchy and Hyprland.

## Product Purpose

A single bar capsule for the desktop clock, coding-session status, local media controls and synced lyrics, notifications, and system OSD events. The user delegated redesign planning and implementation.

## Capabilities and Constraints

- The clock remains inside the capsule. Calendar, format cycling and timezone selection retain the original clock host behavior.
- Hover expands; clicking pins; keyboard shortcut opens an accessible focus path. Escape returns keyboard focus.
- Island and notch are persisted appearances of the same interface.
- Notification delivery and DND decisions belong to the existing service. The capsule opens the original notification for reading, without executing a sender action.
- Media transport uses MPRIS; local artwork only. Synced lyrics use the existing bounded LRCLIB lookup and cache.
- Coding status combines the pinned Codex log with local OpenCode, Command Code and Antigravity adapters. Auto mode follows active work; an exact provider/session pin prevents other sessions taking over.
- Display selection defaults to following focus, or persists a chosen monitor. A disconnected choice temporarily follows focus and is restored on reconnection.
- Animation respects the shell's reduced-motion setting. The compositor surface stays fixed; transparent margins remain click-through.

## Evidence on Hand

Existing source, README.md, memory/HANDOFF.md, lifecycle and lyric unit tests, and live review captures in review-assets/. Product facts above reflect the installed project's behavior; no new product claims were added.
