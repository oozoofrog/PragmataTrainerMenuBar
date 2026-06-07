# PRAGMATA Trainer Bauhaus Settings Matrix UI Design

Date: 2026-06-08
Status: Approved direction, pending implementation plan

## Goal

Turn the PRAGMATA Trainer window into a practical, saleable utility interface where required settings are easy to find, inspect, and correct. The selected direction is **A. Settings Matrix**: setup information is the main product surface, while game connection and trainer actions remain clearly separated.

## Product Principle

Aesthetic decoration is secondary. The UI should follow Bauhaus-style utility:

- Form follows function.
- Use a clear grid and direct labels.
- Expose every required setting on the main screen.
- Pair each setting with its most relevant action.
- Use color only for status, primary action, warning, or destructive/reset meaning.

## Current Problem

The current window shows a hero status, three summary cards, and a bottom action bar. It works functionally, but the settings that users must verify or change are hidden behind `설정…`. For a trainer that depends on CrossOver/Wine/Bottle/Luna values, this makes setup correction less obvious than it should be.

## Target Layout

The main window should be reorganized into four sections.

### 1. Header

Content:

- Product label: `PRAGMATA Trainer`
- Main title: `Setup first. Apply second.`
- Short explanation: `필요한 정보만 확인하고, 각 기능은 별도 실행합니다.`
- Status badge: `OFFLINE`, `NEEDS SETUP`, `CONNECTED`, `READY`, `SCANNING`, or `ERROR`

Purpose:

- Communicate the operating model immediately.
- Avoid implying that applying values is bundled with validation.

### 2. Settings Matrix

A table-like grid replaces the current summary cards.

Rows:

1. `Wine`
   - Shows current Wine path, truncated in the middle if long.
   - Action: `선택`
   - Opens a Wine path picker or equivalent settings flow.

2. `Bottle`
   - Shows current bottle name.
   - Action: `변경`
   - Opens bottle-name editing.

3. `Luna Target`
   - Shows current Luna Filament target.
   - Action: `수정`
   - Opens target-value editing.

4. `Address Cache`
   - Shows cache status, e.g. `없음`, `Luna cached`, `Ammo cached`, `Ammo/Luna cached`, or `부분 cache`.
   - Action: `초기화`
   - Clears the internal address cache after confirmation.

Purpose:

- Make all required runtime/configuration information inspectable without opening a secondary settings dialog.
- Let users correct the exact row that is wrong.

### 3. Connection Section

Content:

- Label: `Connection`
- Detail: `PRAGMATA.exe · memory access`
- Primary button: `게임 연결 확인`

Behavior:

- Runs the fast process/memory access check only.
- Does not pre-scan Ammo or Luna target locations.
- Keeps write actions visually separate.

### 4. Apply Section

Content:

- Label: `Apply`
- Buttons:
  - `Ammo 적용`
  - `Luna 적용`
  - `탄약 원복`
- Secondary utility action:
  - `마지막 로그`

Behavior:

- Ammo and Luna remain independent actions.
- Apply buttons become available after memory access is confirmed.
- Each action uses cached addresses when available, revalidates them, and falls back to full scan when stale.

## Visual Style

Use a practical Bauhaus-like treatment:

- Flat surfaces with strong rectangular grouping.
- Clear row borders instead of decorative cards.
- High contrast text.
- Minimal color palette:
  - Blue: primary connection/action.
  - Green: ready/confirmed.
  - Yellow: editable/warning.
  - Red: destructive or error.
  - Neutral system grays for background and secondary controls.
- Avoid sci-fi glass, gradients, visual noise, or game-themed decoration.

The app should feel like a reliable desktop utility, not an ornamental game overlay.

## Interaction Details

### Main settings actions

The main window should expose row-level actions. It is acceptable for the first implementation to reuse the existing modal settings flow internally, but the user-facing entry point must be row-specific.

- `Wine 선택` should focus the user on Wine path selection.
- `Bottle 변경` should focus the user on bottle name editing.
- `Luna Target 수정` should focus the user on Luna value editing.
- `Address Cache 초기화` should confirm before clearing the cache file.

### Existing Settings Button

The broad `설정…` action may remain as an overflow or menu-bar action, but it should no longer be the primary way to understand the app. The main window should be usable without opening it.

### Menu Bar

The menu bar can stay action-focused. It does not need the full settings matrix, but it should continue to open the main window for configuration work.

## Data Requirements

The UI needs these values from core state:

- Wine path
- Bottle name
- Luna target
- Trainer tools readiness
- Address cache summary
- Readiness status presentation

If necessary, add a small presentation model for settings rows so tests can verify labels, details, and actions without depending on AppKit layout internals.

## Testing Requirements

Add or update tests for:

- Settings matrix row presentation.
- Address cache summary states.
- Status copy for the selected layout.
- Existing action enablement behavior after connection.
- Cache reset behavior at the core/store level if exposed through core API.

Keep existing tests for fast connection probe, independent Ammo/Luna actions, cache command arguments, and helper-source fast path.

## Verification Requirements

Implementation is complete only when all pass:

- `bash -n script/build_and_run.sh`
- `Tests/ScriptTests/build_and_run_install_args_test.sh`
- `swift test`
- `git diff --check`
- `./script/build_and_run.sh --verify`
- A screenshot or visual inspection of the actual AppKit window showing the settings matrix.

## Out of Scope

- New onboarding wizard.
- New game-themed/sci-fi visual skin.
- Additional trainer features beyond Ammo, Luna Filament, restore, log, and cache reset.
- Automatic discovery of PRAGMATA install folder or `PRAGMATA.exe` path.
- Reworking the menu bar into a full settings UI.

## Open Implementation Notes

- Keep changes surgical: the main AppKit file can gain helper builders for matrix rows, but avoid a broad architecture rewrite.
- Prefer presentation structs in `TrainerCore.swift` for testable text/action state.
- Do not commit `.superpowers/` brainstorming artifacts.
