# Agents: live work and shared capacity

Implemented and installed as revision 34. The work is organized below into the
three requested review increments. Existing workspace changes were preserved.

## 1. Data correctness

`IslandModel.js` projects capacity by exact provider ID, with one account per
provider on this desktop. A session retains its exact provider/session identity.
Only live reporters contribute capacity. Each window selects the report with the
latest valid `observedAt`; ties and legacy reports use deterministic session/source
selection. Values, source and reset are selected together. Reports are never summed
or averaged. Window order is five-hour, weekly, other named windows, unspecified.

The optional quota field `observedAt` is an ISO-8601 timestamp with a timezone,
inside each `metadata.limits` entry (or the legacy `quota` entry). Python normalizes
it to UTC. Codex derives it from the rate-limit log event's own `timestamp`.
Missing/malformed/naive timestamps remain absent. Report publishing, heartbeats,
lifecycle events and rendering never invent an observation time. Attribution is
required, existing text sanitization remains, and metadata accepts up to sixteen
bounded windows.

Expired reports stay available as evidence but their capacity projection becomes
`awaiting` at the reset deadline. The UI omits the meter and current percentages,
shows “Awaiting updated usage”, and keeps the reported reset/source/time. It does
not fall back to an older conflicting report or assume a fresh allowance.
Remaining-only, allowance-only and reset-only reports retain their meaning.

Inspection (`selectedAgentKey`) and following (`effectiveFollowedAgentKey`) are
independent. Explicit following survives unrelated activity or disappearance;
missing inspection/following identities produce an unavailable session. Automatic
following can be restored explicitly. External bridge selection is inherited until
an explicit UI following choice. UI choices last for the current shell instance;
the bridge's existing persisted selection contract remains supported.

Validation: `node tests/unit/node/test_agent_capacity.mjs`, `node tests/unit/node/test_agent_indicators.mjs`,
`node tests/unit/node/test_harnesses.mjs`, `node --check IslandModel.js`, and 26 Python agent/Codex
regressions passed. New regressions cover timestamps surviving heartbeats, Codex
log event times, conflicting/legacy/expired reports, multiple providers, honest
percentages, duplicate names, deterministic state ordering and missing followers.

## 2. Functional interface

The compact pill reserves state and attention before eliding identity. Shared
capacity is labelled with provider and window, preferring five-hour then the first
explicitly named current window. Full text, including attention, is accessible.
Click remains inert; the existing hover expansion timings remain.

The overview places shared provider capacity above flat session rows. Both regions
are bounded and scroll independently. Provider sections are keyboard accessible;
arrows, Page Up/Down and Home/End scroll their capacity. Sessions use identity-only
ListModels, preserving delegates and focus across telemetry. State/action updates
are immediate, while sorting/removal waits until interaction leaves the list.
Waiting sorts first, then error, working, interrupted, ready and inactive.

Selecting a row opens its exact detail immediately. Follow, automatic follow,
provider-capacity navigation, expandable history, Back and explicit Agents panel
pinning work independently. The starting workspace had pinning stubbed off; the
Agents path is restored without enabling Music pinning. Pinned and hub Agents
views share selection but expose one visible content tree. Enter, Space, Tab,
Backspace/Back and Escape are supported; Back restores originating focus/scroll.

Validation: the Qt Agents suite passed 17 checks, including many sessions,
selection/following, disappearance, plain text, long metadata, bounded layouts,
scroll/focus stability and keyboard navigation. The shared Qt layout suite passed
11 checks. Desktop review additionally verified 320px (the configured minimum)
compact width, synthetic multi-provider telemetry, explicit pin/unpin and cleanup.
Model checks include smaller 140px budgets; desktop monitor geometry was not
changed to simulate a physically narrow screen.

## 3. Motion and desktop review

Pointer list/detail replacement uses a 160ms OutCubic opacity entrance through
`Style.duration`. The incoming content is immediately active and visible, with no
second accessible content tree. Rapid navigation retargets current opacity;
keyboard/accessibility navigation skips the transition. Overview icons are static.
Only the primary compact agent and inspected working agent loop; waiting/error
and completion use short state feedback. Loops stop when hidden or motion is off.
Quota readings and list ordering do not animate.

`python -B verify_agents.py` passed against the installed revision. It uses a
virtual pointer, real compositor captures and temporary labelled local reports.
All fixtures/probes are removed, appearance/layout/following/inspection and pointer
are restored, and the unpinned hub is left collapsed. No model request, remote
approval or provider action is sent.

Evidence:

- [Desktop results](review-assets/agents-redesign-verification.json)
- [Live island overview](review-assets/agents-redesign-live-island-overview.png)
- [Live island detail](review-assets/agents-redesign-live-island-detail.png)
- [Live notch overview](review-assets/agents-redesign-live-notch-overview.png)
- [Synthetic multi-provider overview](review-assets/agents-redesign-SYNTHETIC-overview.png)
- [Synthetic exact-session detail](review-assets/agents-redesign-SYNTHETIC-detail.png)
- [Actual pointer navigation recording](review-assets/agents-redesign-navigation.mp4)

Both appearances kept fixed compositor geometry. A temporary transparent test
surface beneath the island received margin clicks while pill clicks remained
contained. The recording is a silent 20fps sequence of actual compositor frames;
Qt tests additionally cover rapid interruption, hidden loops and reduced motion.
The desktop review toggled the island motion setting; the shell-wide motion setting
was not changed independently.
Screenshots use real telemetry unless their filename and content say SYNTHETIC.
Only Codex had live telemetry during this review; other providers were fixtures.

The pre-existing `node tests/unit/node/test_island_model.mjs` suite fails at line 27: it expects an
`actions` array to set notification priority to `action`, while the existing model
returns `important`. The same assertion fails against the saved original model.
Notification policy was left unchanged; the independent agent/model checks above
pass. `verify_layout.py` was inspected but its older click-to-expand assertions
conflict with the current hover-only design, so the focused desktop Agents review
and Qt layout suite cover this integration instead.

The eight feature/support files were backed up before scoped installation. The
successful final installation backup is
`backups/agents-redesign-20261111-010528/`. Hot rescan retained stale IPC handlers,
so installation used the standard `omarchy restart shell` command. No notification
service, global theme or packaged Omarchy file was edited.
