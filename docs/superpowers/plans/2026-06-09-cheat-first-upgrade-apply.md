# Cheat-First Upgrade Apply Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Rework the trainer window so cheat actions are the primary UI and add a guarded Upgrade Part apply action with default target value 33.

**Architecture:** Keep `TrainerCore.swift` as the presentation/command source of truth and `main.swift` as the narrow AppKit renderer. Extend the existing Upgrade Part probe into a guarded scanner/patcher: scan remains read-only, patch reuses the same signature and writes only when exactly one candidate matches.

**Tech Stack:** SwiftPM macOS app, AppKit, XCTest, Zig-built Windows PE helper C program.

---

### Task 1: Upgrade Part target configuration and command

**Files:**
- Modify: `/Volumes/eyedisk/develop/oozoofrog/PragmataTrainerMenuBar/Sources/PragmataTrainerCore/TrainerCore.swift`
- Modify: `/Volumes/eyedisk/develop/oozoofrog/PragmataTrainerMenuBar/Tests/PragmataTrainerCoreTests/TrainerCoreTests.swift`

- [ ] **Step 1: Write failing tests**
  - Assert default `upgradePartTarget == 33`.
  - Assert user config can override it.
  - Assert `TrainerAction.patchUpgradePart` runs `pragmata_upgrade_part_probe.exe --patch-upgrade-part 33` and is a write action.

- [ ] **Step 2: Run targeted tests and verify RED**
  - Run `swift test --filter TrainerCoreTests/testDefaultUpgradePartTargetIsThirtyThree`.
  - Expected: compile/test failure because properties/action do not exist yet.

- [ ] **Step 3: Implement minimal core changes**
  - Add `defaultUpgradePartTarget = 33`.
  - Add `upgradePartTarget` to `TrainerUserConfig` and `TrainerPaths`.
  - Add `patchUpgradePart` action and `applyUpgradePartCommands` plan.

- [ ] **Step 4: Run targeted tests and verify GREEN**
  - Run the new Upgrade Part command/config tests.

### Task 2: Guarded Windows patcher

**Files:**
- Modify: `/Volumes/eyedisk/develop/oozoofrog/PragmataTrainerMenuBar/TrainerTools/win_mem_probe/pragmata_upgrade_part_probe.c`
- Build: `/Volumes/eyedisk/develop/oozoofrog/PragmataTrainerMenuBar/TrainerTools/win_mem_probe/pragmata_upgrade_part_probe.exe`
- Modify: `/Volumes/eyedisk/develop/oozoofrog/PragmataTrainerMenuBar/Tests/PragmataTrainerCoreTests/TrainerCoreTests.swift`

- [ ] **Step 1: Write failing tests**
  - Assert C source includes `--patch-upgrade-part <target_value>`, `WriteProcessMemory`, `candidate_count == 1`, and does not contain `NEW_VALUE = 9999`.

- [ ] **Step 2: Run targeted test and verify RED**
  - Run `swift test --filter TrainerCoreTests/testUpgradePartProbeSupportsGuardedPatchMode`.

- [ ] **Step 3: Implement minimal patch mode**
  - Scan all readable regions with the current signature.
  - Store the one candidate value address if exactly one candidate matches.
  - In scan mode, print candidate and `writes=0`.
  - In patch mode, write target only when `candidates == 1`; otherwise print `writes=0` and return failure.

- [ ] **Step 4: Rebuild Windows helper**
  - Run `zig cc -target x86_64-windows-gnu -O2 -Wall -Wextra -o TrainerTools/win_mem_probe/pragmata_upgrade_part_probe.exe TrainerTools/win_mem_probe/pragmata_upgrade_part_probe.c`.

- [ ] **Step 5: Run targeted tests and a read-only live scan**
  - Run the source tests.
  - Run Wine helper with `--scan-upgrade-part` and confirm `writes=0`.

### Task 3: Cheat-first C layout

**Files:**
- Modify: `/Volumes/eyedisk/develop/oozoofrog/PragmataTrainerMenuBar/Sources/PragmataTrainerCore/TrainerCore.swift`
- Modify: `/Volumes/eyedisk/develop/oozoofrog/PragmataTrainerMenuBar/Sources/PragmataTrainerMenuBar/main.swift`
- Modify: `/Volumes/eyedisk/develop/oozoofrog/PragmataTrainerMenuBar/Tests/PragmataTrainerCoreTests/TrainerCoreTests.swift`

- [ ] **Step 1: Write failing presentation tests**
  - Assert cheat cards are ordered `Ammo`, `Luna Filament`, `강화 부품`.
  - Assert setup rows are ordered `Wine`, `Bottle`, `Luna Target`, `Upgrade Target`, `Address Cache`, `Log`.
  - Assert menu includes `강화 부품 적용…` instead of 조사.

- [ ] **Step 2: Run targeted tests and verify RED**
  - Run Swift tests for the new presentation cases.

- [ ] **Step 3: Implement minimal presentation and AppKit rendering**
  - Add `TrainerCheatActionPresentation` and `TrainerSetupPanelPresentation` in core.
  - Replace the bottom action bar with a two-column content area in `main.swift`.
  - Render cheat cards on the left and setup rows on the right.

- [ ] **Step 4: Run targeted tests and verify GREEN**
  - Run the new presentation tests.

### Task 4: Full verification

**Files:**
- Modify docs: `/Volumes/eyedisk/develop/oozoofrog/PragmataTrainerMenuBar/README.md`

- [ ] **Step 1: Update README**
  - Document C layout, Upgrade Target default 33, and guarded apply behavior.

- [ ] **Step 2: Run full verification**
  - `swift test`
  - `bash -n script/build_and_run.sh`
  - `Tests/ScriptTests/build_and_run_install_args_test.sh`
  - `git diff --check`
  - `./script/build_and_run.sh --verify`
  - Bundle checks for `pragmata_upgrade_part_probe.exe` present and unsafe `pragmata_upgrade_part_patch*` absent.

