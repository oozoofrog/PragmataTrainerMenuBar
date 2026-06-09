# PRAGMATA Trainer

Small macOS window app that runs bundled Windows-side PRAGMATA trainer tools inside a selected **CrossOver bottle**.
The repository includes the Windows trainer sources, binaries, symbols, and manifest under `TrainerTools/win_mem_probe`.

> Use only for your own offline/single-player game session. The tool does not install REFramework, DLL proxies, loose `natives`, or patch PAK files.

## Requirements

- macOS
- CrossOver
- A CrossOver bottle where PRAGMATA is already running
- PRAGMATA running before you execute memory patch actions

## Required app configuration

The app only needs the information required to run the bundled trainer executables in the same CrossOver bottle as PRAGMATA:

1. `winePath`: the CrossOver `wine` executable
2. `bottleName`: the CrossOver bottle name, defaulting to `Steam`
3. `lunaFilamentTarget`: the Luna Filament value to write, defaulting to `9999` but editable without an app-side cap
4. `upgradePartTarget`: the Upgrade Part value to write, defaulting to `33` but editable without an app-side cap

The app does **not** need:

- the `PRAGMATA.exe` file path
- the PRAGMATA Steam install folder
- the bottle root folder
- the Windows `drive_c` path
- an installed copy of the trainer tools inside the game folder

The Windows trainer processes find the running game process by the process name `PRAGMATA.exe`.

## What it does

- Runs the bundled Windows-side ammo trainer inside the configured CrossOver bottle.
- Runs the bundled Luna Filament scanner/patcher. The scanner locates the target from the Luna Filament hash/structure, not from a fixed current value.
- Runs the bundled Upgrade Part scanner/patcher. The patcher reuses the observed memory signature and writes only when exactly one candidate matches.
- Caches previously found Ammo/Luna memory addresses and the last observed Upgrade Part address/value, then revalidates write targets before falling back to a full memory scan.
- Runs read-only ammo/resource scans.
- Opens the latest trainer log.
- Installs the macOS window app to `~/Applications` by default.

> 강화 부품 uses a guarded apply flow. If the signature candidate count is not exactly one, it writes nothing and reports failure.

## What it intentionally does not do

- It does not install REFramework, `dinput8.dll`, patch PAKs, or loose `natives` files.
- It does not auto-patch anything on launch.
- It does not search for or require the PRAGMATA game folder.
- It does not use a fixed Luna Filament restore value; Luna values can change, so the default restore flow only restores ammo.
- It does not blindly trust cached memory addresses; cached addresses are read/signature-checked first, and stale cache falls back to a normal scan.
- It does not blindly patch Upgrade Part candidates; 강화 부품 writes only after the signature scanner finds exactly one candidate.

## Build and launch

```bash
git clone https://github.com/oozoofrog/PragmataTrainerMenuBar.git
cd PragmataTrainerMenuBar
./script/build_and_run.sh --verify
```

The script creates:

```text
dist/PragmataTrainerMenuBar.app
```

and includes bundled trainer tools at:

```text
dist/PragmataTrainerMenuBar.app/Contents/Resources/TrainerTools/win_mem_probe
```

The app icon is bundled at:

```text
dist/PragmataTrainerMenuBar.app/Contents/Resources/AppIcon.icns
```

## Install the app

Install the built window app to `~/Applications`:

```bash
./script/build_and_run.sh --install
```

Install the built window app to the system `/Applications` folder:

```bash
./script/build_and_run.sh --install /Applications
```

Install somewhere else by passing the target folder, or by setting `PRAGMATA_MENUBAR_INSTALL_DIR`:

```bash
./script/build_and_run.sh --install /path/to/install
PRAGMATA_MENUBAR_INSTALL_DIR=/path/to/install ./script/build_and_run.sh --install
```

Verify the installed app launches:

```bash
./script/build_and_run.sh --install --verify
./script/build_and_run.sh --install /Applications --verify
```

## Focused auto-detection

The app may auto-detect the CrossOver `wine` executable because `winePath` is required to run the bundled trainer tools. Detection is intentionally limited to CrossOver app locations such as `/Applications/CrossOver.app`, `~/Applications/CrossOver.app`, `/Volumes/*/Applications/CrossOver.app`, or `PRAGMATA_CROSSOVER_APP`.

The app does not auto-detect PRAGMATA install folders, bottle roots, Steam folders, `drive_c`, or `PRAGMATA.exe` paths because those are not required for this trainer.

## Manual configuration

Open the app window and click `설정…`. The settings dialog shows the current runtime values in one form:

- `Luna 목표값`: the Luna Filament value to write. The app stores it and passes it to the Windows patcher.
- `강화 부품`: the Upgrade Part value to write. The default is `33`, and the app stores edits in the same config file.
- `Bottle 이름`: the CrossOver bottle name where PRAGMATA is running.
- `Wine 경로`: the currently selected CrossOver `wine` executable.
- `Wine 선택`: choose the CrossOver `wine` executable manually.
- `Wine 자동 탐색`: clear the saved Wine path and rerun focused CrossOver wine detection.

The config file is stored at:

```text
~/Library/Application Support/PragmataTrainerMenuBar/config.json
```

Example config:

```json
{
  "bottleName" : "Steam",
  "lunaFilamentTarget" : 9999,
  "upgradePartTarget" : 33,
  "winePath" : "/Applications/CrossOver.app/Contents/SharedSupport/CrossOver/CrossOver-Hosted Application/wine"
}
```

## Environment variable overrides

Advanced users can provide the same required runtime information before launching the app:

```bash
export PRAGMATA_CROSSOVER_WINE="/Applications/CrossOver.app/Contents/SharedSupport/CrossOver/CrossOver-Hosted Application/wine"
export PRAGMATA_CROSSOVER_BOTTLE="Steam"
```

If only the CrossOver app path is known, the app can derive the required Wine path from:

```bash
export PRAGMATA_CROSSOVER_APP="/Applications/CrossOver.app"
```

## Usage

1. Start PRAGMATA through CrossOver/Steam first.
2. Launch this app.
3. Use the main window or the trainer icon in the macOS menu bar for the same trainer actions.
4. Use the left `Cheats` panel for trainer actions: `Ammo`, `Luna Filament`, and `강화 부품`.
5. Use the right `Setup` panel only for supporting values: `Wine`, `Bottle`, `Luna Target`, `Upgrade Target`, `Address Cache`, and `Log`.
6. Click `게임 연결 확인` to verify the game process and memory access quickly. This is a fast process/memory access check, not an apply location scan or write.
7. Watch the status badge:
   - `OFFLINE`: click `게임 연결 확인`, or launch PRAGMATA if the game is not running.
   - `NEEDS SETUP`: fix the required Setup row, such as `Wine` or `Bottle`.
   - `SCANNING`: wait while the trainer checks the game connection or applies a resource action.
   - `CONNECTED`: process and memory access are confirmed. `Ammo 적용…`, `Luna 적용…`, and `강화 부품 적용…` are enabled, and each action finds or revalidates its own target when executed.
   - `READY`: both apply target locations were found by an explicit scan/diagnostic path.
8. Click `Ammo 적용…` to apply the ammo feature only. The first successful full scan stores target addresses, and later runs try those cached addresses first.
9. Click `Luna 적용…` to apply the configured Luna Filament target only. The first successful full scan stores the Luna value address, and later runs revalidate it before scanning again.
10. Click `강화 부품 적용…` to apply the configured Upgrade Part target. The default target is `33`; the patcher writes only when exactly one signature candidate matches.
11. Use `원복` / `탄약 원복…` to restore ammo. `Ammo 적용…`, `Luna 적용…`, `강화 부품 적용…`, and `탄약 원복…` are independent actions; Luna Filament and Upgrade Part are not restored to hardcoded values.

The app writes its last captured action log to:

```text
~/Library/Application Support/PragmataTrainerMenuBar/_codex_pragmata_menubar_last.log
```

It also stores the internal fast-apply address cache at:

```text
~/Library/Application Support/PragmataTrainerMenuBar/target-address-cache.json
```

Delete that cache file to force the next apply action to run a full target scan.

## Window actions

The main window is split into a primary `Cheats` panel and a secondary `Setup` panel. Cheat actions stay on the left because they are the purpose of the trainer; setup rows stay on the right because they only support execution.

- `게임 연결 확인`: refresh Wine, bottle, bundled tools, PRAGMATA process, and memory access. This is fast verification only; it does not pre-scan Ammo or Luna Filament locations.
- `Ammo 적용…`: confirm and run the ammo trainer only. This is enabled after process/memory access is confirmed, then revalidates cached ammo addresses or finds the ammo target during apply.
- `Luna 적용…`: confirm and write the configured Luna Filament target only. This is enabled after process/memory access is confirmed, then revalidates the cached Luna Filament address or finds the target during apply.
- `강화 부품 적용…`: confirm and write the configured Upgrade Part target only when the signature scanner finds exactly one candidate.
- `탄약 원복…`: confirm and restore ammo. Luna Filament has no fixed baseline restore value.
- `Upgrade Target` row `수정`: change the configured Upgrade Part target. The default is `33`.
- `Address Cache` row `초기화`: clear the fast-apply address cache so the next apply action runs a full target scan or signature revalidation.
- `마지막 로그`: open the latest captured trainer log.
- `설정…`: open the broader settings form described above; prefer the main window Setup row actions for normal setup changes.

## Menu bar access

While the app is running, the macOS menu bar shows the trainer icon. It provides the same actions as the main window:

- `PRAGMATA Trainer 열기`
- `게임 연결 확인`
- `Ammo 적용…`
- `Luna 적용…`
- `강화 부품 적용…`
- `탄약 원복…`
- `설정…`
- `마지막 로그`
- `종료`

The menu bar actions use the same readiness rules as the main window buttons. For example, `Ammo 적용…` and `Luna 적용…` are enabled after process/memory access is confirmed, and each action performs its own target search during apply.

## Validate locally

```bash
swift test
Tests/ScriptTests/build_and_run_install_args_test.sh
./script/build_and_run.sh --verify
PRAGMATA_MENUBAR_INSTALL_DIR="$(mktemp -d)" ./script/build_and_run.sh --install
```
