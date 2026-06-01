# PRAGMATA Trainer Menu Bar

Small macOS menu bar wrapper for the existing PRAGMATA CrossOver trainer tools. The repository includes the Windows trainer sources, binaries, symbols, and manifest under `TrainerTools/win_mem_probe`.

## What it does

- Runs the verified Windows-side ammo trainer bundled from `TrainerTools/win_mem_probe` inside the `Steam` CrossOver bottle.
- Runs the verified Luna Filament patcher/restore/scan commands.
- Runs read-only ammo/resource scans.
- Opens the latest trainer log and the PRAGMATA game folder.
- Checks whether required paths exist and whether `PRAGMATA.exe` appears to be running.

## What it intentionally does not do

- It does not install REFramework, `dinput8.dll`, patch PAKs, or loose `natives` files.
- It does not auto-patch anything on launch.
- It includes the experimental upgrade-part patch binaries for transparency, but the menu does not expose them because the first candidate write did not change the visible in-game value.

## Usage

1. Start PRAGMATA through CrossOver/Steam first.
2. Launch this app:

   ```bash
   cd /Volumes/eyedisk/Bottles/Steam/PragmataTrainerMenuBar
   ./script/build_and_run.sh --verify
   ```

3. Click the `PRAGMATA` menu bar item.
4. Use scan actions first when unsure, then use write actions deliberately.

The app writes its last captured action log to:

`/Volumes/eyedisk/Bottles/Steam/drive_c/Program Files (x86)/Steam/steamapps/common/PRAGMATA/_codex_pragmata_menubar_last.log`
