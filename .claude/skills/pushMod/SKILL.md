---
name: pushMod
description: Copy the WoW addon we were most recently working on (e.g. StatFood) from this repo's addons/ folder into D:/World of Warcraft/_forever_/Interface/AddOns so it can be tested in game. Use when the user types /pushMod or asks to push/deploy/install the mod to the game.
---

# pushMod (WowMods)

Copy one addon from `addons/<Name>/` in this repo to the game's AddOns folder.

Destination root: `D:\World of Warcraft\_forever_\Interface\AddOns`

## Steps

1. **Pick the addon.**
   - If the user named one (`/pushMod GoFish`), use it.
   - Otherwise use the addon we most recently edited in this conversation.
   - If the conversation gives no answer, take the folder under `addons/` with the newest modified file (ignore `addons/Reference`):
     `Get-ChildItem addons -Directory | Where-Object Name -ne Reference | Sort-Object { (Get-ChildItem $_.FullName -Recurse -File | Measure-Object LastWriteTime -Maximum).Maximum } -Descending | Select-Object -First 1`
   - Say which addon you picked. Check that `addons/<Name>/<Name>.toc` exists; stop if not.

2. **Check the destination root exists.** If it doesn't, stop and tell the user. Do not create it.

3. **Copy, replacing the old copy of that one addon only.** Never touch any other folder in AddOns.
   ```powershell
   robocopy "D:\Development\WowMods\addons\<Name>" "D:\World of Warcraft\_forever_\Interface\AddOns\<Name>" /MIR /XD .git /NFL /NDL /NJH /NJS
   ```
   `/MIR` removes files in the destination copy that no longer exist in the repo, which is wanted so deleted files don't linger. Robocopy exit codes 0-7 are success; 8 or more is a failure.
   If the destination `<Name>` is a junction made by `tools/link-addons.ps1`, do not copy (it would mirror onto the repo itself): report that it is already linked.

4. **Report** the addon, the destination path, and the file count copied. Remind the user to `/reload` in game (or restart if the .toc changed or the addon is new). SavedVariables live in `WTF`, so a copy never wipes saved settings.

Never commit or push git from this skill.
