# AGENTS.md — FamilyLine_Diagrams Satellite Extension

Local agent instructions for `FamilyLine_Diagrams/` (Visual Diagrams: Family Tree & Diplomacy/Feuds Map).

## Required Reading
1. [../specs/specs.md](../specs/specs.md) — Master architecture overview.
2. [../specs/extensions/diagrams.md](../specs/extensions/diagrams.md) — Normative specification for this extension.
3. [../specs/modules/extension-platform.md](../specs/modules/extension-platform.md) — Allowed `FamilyLineAPI` contract.

## Owned Files
- `FamilyLine_Diagrams.toc`
- `LayoutEngine.lua` — Pure, frame-free geometry & layout builders (`BuildFamilyTreeLayout`, `BuildDiplomacyGraphLayout`, `BuildFocusedRelationshipLayout`).
- `DiagramsTab.lua` — Pooled WoW `CreateLine()` canvas, filters/search toolbar, tooltip, and `FamilyLineAPI` registration.
- Tests: [../Tests/test_ext_diagrams.lua](../Tests/test_ext_diagrams.lua)

## Strict Boundaries
- **NEVER** access Core's private `ns.*` table; communicate exclusively via global `FamilyLineAPI` (`API_VERSION >= 2`, with feature detection for v3 Feuds/Allied spotlight APIs).
- **NEVER** modify `Core/*`, `UI/*`, `Bootstrap.lua`, or `FamilyLine.toc` from a Diagrams-only task.
- Keep `LayoutEngine.lua` 100% pure Lua (zero WoW frames) so all layouts are unit-testable in `luajit`.
- Reuse pooled card frames and `CreateLine()` objects across redraws (zero frame leaks).
- English (`enUS`) default strings only via `FamilyLineAPI.RegisterExtensionStrings("diagrams", "enUS", ...)`.

## Verification
```bash
luajit Tests/run_tests.lua
```
