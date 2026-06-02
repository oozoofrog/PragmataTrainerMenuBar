# PRAGMATA Trainer Menu Bar

Small macOS menu bar wrapper for PRAGMATA trainer tools on **CrossOver + Steam**.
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

## What it intentionally does not do

- It does not install REFramework, `dinput8.dll`, patch PAKs, or loose `natives` files.
- It does not auto-patch anything on launch.
- It includes the experimental upgrade-part patch binaries for transparency, but the menu does not expose them because the first candidate write did not change the visible in-game value.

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

and copies bundled trainer tools to:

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

## Manual configuration from the menu bar

Click the `PRAGMATA` menu bar item and use the **설정** section:

- `자동 탐색 다시 실행`
- `CrossOver wine 선택…`
- `PRAGMATA 폴더 선택…`
- `Bottle 이름 설정…`
- `설정 파일 위치 열기`
- `설정 초기화`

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
3. Click the `PRAGMATA` menu bar item.
4. Run `경로/실행 상태 확인`.
5. Use scan actions first when unsure.
6. Use write actions deliberately.

The app writes its last captured action log to the PRAGMATA game folder when available. If the game folder is not found, it writes to:

```text
~/Library/Application Support/PragmataTrainerMenuBar/_codex_pragmata_menubar_last.log
```

## Menu actions

- `탄약 9999 적용` → `pragmata_win_trainer.exe --infinite-ammo`
- `탄약 원복` → `pragmata_win_trainer.exe --restore-ammo`
- `탄약 상태 스캔` → `pragmata_win_trainer.exe --scan-ammo`
- `루나 필라멘트 9999 적용` → `pragmata_luna_patch.exe --patch-luna-filament`
- `루나 필라멘트 원복` → `pragmata_luna_patch.exe --restore-luna-filament`
- `루나 필라멘트 스캔` → `pragmata_luna_patch.exe --scan-luna-filament`
- `리소스 후보 스캔` → `pragmata_resource_probe.exe --scan-resource-pairs-nonzero`

## Validate locally

```bash
swift test
./script/build_and_run.sh --verify
```
