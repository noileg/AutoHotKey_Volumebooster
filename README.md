# AutoHotkey_Volumebooster

日本語: [README.ja.md](README.ja.md)

An AutoHotkey v2 script for per-app volume in the Windows Volume Mixer. One hotkey opens a window where you can adjust every app that is playing audio. Another hotkey toggles a volume boost for the apps you choose. The script remembers each app's volume and restores it when the app appears in the mixer again.

## Hotkeys
| Hotkey | Action |
|---|---|
| `Alt+V` | Show or hide the volume window. |
| `Alt+B` | Toggle the boost for the app set in the settings panel. |

Both can be changed. The volume window hotkey is `VolumeUIHotkey` in `VolumeBoost.ini`. Boost hotkeys are set per app in the settings panel.

## Volume window
The window lists every app that is playing audio, followed by remembered apps that are not playing (marked "idle"). System Sounds is not listed. Each row has `-` and `+` buttons, a slider, a percentage box, and a Remember checkbox.

- Changes are applied to the app immediately.
- Changing a row turns on Remember. The script then keeps the app's volume in `VolumeBoost.ini`, including changes made in the Windows Volume Mixer, and sets it again each time the app appears in the mixer. To forget an app, clear its Remember checkbox.
- `-` and `+` change the volume by 1% (`StepPercent`).
- The list follows apps as they start and stop playing. Refresh rebuilds it.
- Press `Alt+V` again, or `Esc` while the window is active, to close it.

## Boost
The boost multiplies the app's volume by the factor you set (1 to 20), up to 100%. Press the hotkey again to go back to the previous volume. The app must be playing audio when you press the hotkey.

Windows does not let an app's volume go above 100%, so the boost cannot make an app louder than its maximum. Keep the app at a low volume and boost it when you need more. For example, with a factor of 5, an app at 3% goes to 15%.

## Files
* `VolumeBoost.ahk`: The script (AutoHotkey v2).
* `VolumeBoostSettings-EN.hta`: The boost settings panel (English).
* `VolumeBoostSettings.hta`: The boost settings panel (Japanese).
* `VolumeBoost.ini`: Created on the first run. Holds the settings and the remembered volumes. The script reloads it when it changes.

## How to Use
1. Install [AutoHotkey v2](https://www.autohotkey.com/).
2. Put `VolumeBoost.ahk` and one of the settings panels in the same folder.
3. Run `VolumeBoost.ahk`. It creates `VolumeBoost.ini`.
4. Press `Alt+V` to open the volume window.
5. To set up the boost, open the settings panel, add an app by process name (e.g., `Microsoft.Media.Player.exe`), and set a factor and a hotkey. The first run adds `Microsoft.Media.Player.exe` with a factor of 5 on `Alt+B`.

## Settings (`VolumeBoost.ini`)
| Section | Key | Meaning | Default |
|---|---|---|---|
| `[General]` | `Language` | Language of the volume window and notices: `en` or `ja` | `en` |
| `[General]` | `VolumeUIHotkey` | Hotkey for the volume window | `!v` |
| `[General]` | `StepPercent` | Step of the `-` and `+` buttons, in percent | `1.0` |
| `[EntryN]` | `TargetProcess`, `BoostFactor`, `Hotkey` | One boost entry. Edit these with the settings panel. | |
| `[Volumes]` | process name | Remembered volume (0.0 to 1.0). Written by the script. | |

Hotkeys use AutoHotkey notation: `!` is Alt, `^` is Ctrl, `+` is Shift, and `#` is Win. For example, `!v` is Alt+V.

## Upgrading from the earlier version
The earlier version used `Alt+V` for the boost and stored one `DefaultVolume` in each `[EntryN]`. On its first run, this version moves those values to `[Volumes]` and changes a boost hotkey of `Alt+V` to `Alt+B`. It shows a notice when it changes a hotkey.

Replace the settings panel as well. When the earlier panel saves, it removes every section other than `[EntryN]`, which erases the remembered volumes.

## Windows Startup
To run the script automatically when Windows starts:
1. Right-click `VolumeBoost.ahk` and select **"Create shortcut"**.
2. Press `Win + R`, type `shell:startup`, and press Enter.
3. Move the shortcut into the folder that opens.

## Command-line Options
For troubleshooting, `VolumeBoost.ahk --list [file]` writes every audio session and its volume to `file` (default: `sessions.txt`) and exits. `VolumeBoost.ahk --set <process> <level> [file]` first sets the volume of `process` to `level` (0.0 to 1.0).

## Antivirus Warnings
If your antivirus software blocks the script, please restore the file from quarantine and add it to the exclusion list. This is a false positive caused by the low-level Windows API calls the script makes.
