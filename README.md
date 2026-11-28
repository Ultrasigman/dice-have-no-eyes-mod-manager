# Mod Manager

Manage local Lua mods from **Mods** in the Dice Have No Eyes main menu. Compatible with build `2026.11.27-76d72f4`.

## Install

Close the game and copy the contents of this repository's `src/` folder into `src/` in your game save folder. Keep the directory structure. The release ZIP can be extracted directly into the save folder.

- **Windows** — `%APPDATA%\dice_have_no_eyes\`
- **Steam Deck / Proton** — `steamapps/compatdata/4535880/pfx/drive_c/users/steamuser/AppData/Roaming/dice_have_no_eyes/` in your Steam library

## Use

Open **Mods** to see existing Lua overrides, including Animation Speed, Roll Selected, and Star Guts Pool. Select a row to change its state. Import a mod with **Choose ZIP** or by dropping a ZIP onto the menu. A supported ZIP contains one Lua source file at its game-relative path under `src/`. If another local file already occupies the path, the manager preserves it and reports the conflict.

Choose **Apply and restart** and confirm. Disabled files are kept under `mod-manager/disabled/` at their original relative paths. They can be enabled again from the list.

To uninstall, close the game and remove `src/states/title.lua` and the manager's `src/mod_manager/` folder from the save folder. To recover a disabled mod manually, move its Lua file from `mod-manager/disabled/src/` back to the matching path in `src/`.
