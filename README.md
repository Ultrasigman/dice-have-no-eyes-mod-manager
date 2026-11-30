# Mod Manager

Manage local Lua mods from **Mods** in the Dice Have No Eyes main menu. The manager checks the title screen's patch points on startup and loads the original title if the patch fails.

## Install

Close the game. Download `Mod-Manager-v*.zip` from **Releases** and extract it directly into your game save folder. If installing from a checkout, copy the contents of `src/` into `src/` in the save folder.

- **Windows** — `%APPDATA%\dice_have_no_eyes\`
- **Steam Deck / Proton** — `steamapps/compatdata/4535880/pfx/drive_c/users/steamuser/AppData/Roaming/dice_have_no_eyes/` in your Steam library

## Use

Open **Mods** to see existing Lua overrides, including Animation Speed, Roll Selected, and Star Guts Pool. Select a row to change its state. Import a mod with **Choose ZIP** or by dropping a ZIP onto the menu. A supported ZIP contains one Lua source file at its game-relative path under `src/`. If another local file already occupies the path, the manager preserves it and reports the conflict.

Set the display name in a UTF-8 comment at the top of the mod's Lua file.

```lua
-- Mod Name: My Mod
```

The manager also recognizes the older heading `-- My Mod for Dice Have No Eyes.` and uses the file name when it finds no heading.

To import from GitHub, choose **Import from GitHub**, paste the public repository URL, and select **Check and import**. The manager downloads the one installation ZIP attached to the latest published release. The ZIP must contain one Lua source file at its game-relative path under `src/`. Its limit is 4 MiB, and the Lua file limit is 2 MiB. The manager checks the ZIP size, GitHub's SHA-256 digest when available, and the Lua syntax. Install code from authors you trust.

GitHub imports show the installed release tag and a link to their repository. Select **Check for updates** to compare the latest published releases, then **Update to …** or **Update all** to download selected updates. The list shows timeouts and other failures beside the affected mod. Confirm **Apply and restart** to finish. A disabled mod stays disabled when updated.

A mod can declare its tested game build as `local supported_build = "2026.11.27-76d72f4"`. The list shows a warning when that build differs from the running game's `BUILD_ID`, including for pending imports and updates. You can still install, update, and enable the mod. Enabled mods in this project attempt their patches and fall back to the original code if patch preparation fails.

For a copy installed with an earlier manager version or from a ZIP, import it from GitHub to link the repository if the installed Lua file exactly matches the release. The manager records the repository, release tag, and Lua hash under `mod-manager/releases/src/`. A locally changed file must match the release again before it can be linked.

Choose **Apply and restart** and confirm. Disabled files are kept under `mod-manager/disabled/` at their original relative paths. They can be enabled again from the list.

Select the trash icon next to an enabled or disabled mod to mark its Lua file for deletion. Use **Undo** to keep it, or confirm **Apply and restart** to remove it. After restarting, you can import the same mod again from GitHub or ZIP.

### Update Mod Manager

Install a release with self-update support once using the ZIP instructions above. **Check for updates** then also checks Mod Manager's official repository. Its row shows the installed release tag and offers **Update to …** when a newer release is available. **Update all** includes it. Confirm **Apply and restart** to install the downloaded package. If writing the package fails, the manager restores the files moved during the update.

The release workflow embeds the GitHub tag in `src/states/title.lua`. A checkout or local ZIP shows **Local build** and uses the baseline tag in that file to check for newer releases.

### Uninstall

To uninstall, close the game and remove `src/states/title.lua` and the manager's `src/mod_manager/` folder from the save folder. To recover a disabled mod manually, move its Lua file from `mod-manager/disabled/src/` back to the matching path in `src/`.
