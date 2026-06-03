# PRAGMATA Trainer

Small macOS window app for PRAGMATA trainer tools on **CrossOver + Steam**.
The repository includes the Windows trainer sources, binaries, symbols, and manifest under `TrainerTools/win_mem_probe`.

> Use only for your own offline/single-player game session. The tool does not install REFramework, DLL proxies, loose `natives`, or patch PAK files.

## Requirements

- macOS
- CrossOver with a Steam bottle
- PRAGMATA installed through Steam inside that CrossOver bottle
- PRAGMATA running before you execute memory patch actions

## What it does

- Runs the bundled Windows-side ammo trainer inside the selected CrossOver bottle.
- Runs the bundled Luna Filament patcher/restore/scan commands.
- Runs read-only ammo/resource scans.
- Opens the latest trainer log and the PRAGMATA game folder.
- Auto-detects common CrossOver, bottle, Steam, and PRAGMATA paths.
- Lets you manually configure paths when auto-detection is not enough.

> 강화 부품 is not included in the default apply flow. Its current value `1` produces too many memory candidates and had a prior false-candidate write, so it stays out until a stable changed-value scan confirms the address structure.

## What it intentionally does not do

- It does not install REFramework, `dinput8.dll`, patch PAKs, or loose `natives` files.
- It does not auto-patch anything on launch.
- It includes the experimental upgrade-part patch binaries for transparency, but default apply/restore actions exclude them until a stable changed-value scan confirms the address structure.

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

## Auto-detection

On launch, the app tries to find:

1. CrossOver wine executable
   - `/Applications/CrossOver.app`
   - `~/Applications/CrossOver.app`
   - `/Volumes/*/Applications/CrossOver.app`
2. CrossOver bottle roots
   - `~/Library/Application Support/CrossOver/Bottles`
   - `/Volumes/*/Bottles`
3. PRAGMATA Steam install folders inside a bottle
   - `drive_c/Program Files (x86)/Steam/steamapps/common/PRAGMATA`
   - `drive_c/Program Files/Steam/steamapps/common/PRAGMATA`
4. Bundled trainer tools
   - app bundle `Contents/Resources/TrainerTools/win_mem_probe`
   - repository `TrainerTools/win_mem_probe`

The default bottle name is `Steam`, but if PRAGMATA is found inside another bottle folder, that bottle name can be used.

## Manual configuration

Open the app window and click `설정…`. The settings dialog only exposes these choices:

- `자동 탐색`: rerun path discovery.
- `PRAGMATA 폴더`: choose the Steam `steamapps/common/PRAGMATA` folder.
- `CrossOver wine`: choose the CrossOver `wine` executable.
- `취소`: close the dialog without changing paths.

The config file is stored at:

```text
~/Library/Application Support/PragmataTrainerMenuBar/config.json
```

Example config:

```json
{
  "bottleName" : "Steam",
  "gameRootPath" : "/Users/you/Library/Application Support/CrossOver/Bottles/Steam/drive_c/Program Files (x86)/Steam/steamapps/common/PRAGMATA",
  "winePath" : "/Applications/CrossOver.app/Contents/SharedSupport/CrossOver/CrossOver-Hosted Application/wine"
}
```

## Environment variable overrides

Advanced users can override discovery before launching the app:

```bash
export PRAGMATA_CROSSOVER_WINE="/Applications/CrossOver.app/Contents/SharedSupport/CrossOver/CrossOver-Hosted Application/wine"
export PRAGMATA_CROSSOVER_APP="/Applications/CrossOver.app"
export PRAGMATA_CROSSOVER_BOTTLES_DIR="$HOME/Library/Application Support/CrossOver/Bottles"
export PRAGMATA_CROSSOVER_BOTTLE="Steam"
export PRAGMATA_GAME_ROOT="$HOME/Library/Application Support/CrossOver/Bottles/Steam/drive_c/Program Files (x86)/Steam/steamapps/common/PRAGMATA"
export PRAGMATA_TRAINER_TOOLS="$(pwd)/TrainerTools/win_mem_probe"
```

## Usage

1. Start PRAGMATA through CrossOver/Steam first.
2. Launch this app.
3. Click `준비 상태 확인`.
4. Wait for the app to show one of these states:
   - `설정 필요`: fix paths in `설정…`.
   - `게임 미실행`: launch PRAGMATA and enter title/gameplay.
   - `게임 감지됨, 적용 대상 확인 필요`: enter gameplay/inventory and run the check again.
   - `적용 가능`: `값 적용…` is enabled.
5. Click `값 적용…` to apply ammo and Luna Filament values.
6. Use `값 원복…` to restore supported values.

The app writes its last captured action log to the PRAGMATA game folder when available. If the game folder is not found, it writes to:

```text
~/Library/Application Support/PragmataTrainerMenuBar/_codex_pragmata_menubar_last.log
```

## Window actions

The main window exposes the normal app controls directly:

- `준비 상태 확인`: refresh path, process, and apply-readiness checks.
- `값 적용…`: after an `적용 가능` readiness result, confirm and apply the supported ammo and Luna Filament values.
- `값 원복…`: confirm and restore the supported values.
- `마지막 로그 열기`: open the latest captured trainer log.
- `설정…`: open the settings dialog described above.

Individual ammo, Luna Filament, and resource-scan commands are internal implementation details, not separate user-facing window actions.

## Validate locally

```bash
swift test
./script/build_and_run.sh --verify
```
