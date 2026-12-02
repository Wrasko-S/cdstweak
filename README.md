# Wrasko Tweaks

An unofficial [UE4SS](https://github.com/UE4SS-RE/RE-UE4SS) Lua mod for the PC game *Car Dealer Simulator*,
made by [Wrasko Games](https://wrasko.com). The mod's folder is called `CDSTweaks`.
It is a fan project and is not affiliated with the game's developer or publisher. No game files are included.

> **Test version. Back up your saves first.** Automatic listing and automatic store sales create real ads and
> accept real sales in your game. Both are off until you turn them on, and store sales are untested. The game
> crashed a few times during development. Two crashes came from an experimental feature that is not included
> here, and the cause of one earlier crash is unknown. A game update can break the mod. Use it at your own risk.

## Features

| Feature | Default | Status |
|---|---|---|
| More customers (shorter time between customers) | On, 1.5x | Runs in game; the effect has not been measured |
| Sales boost (more customers for a limited time) | Off | Turns on and off; the extra customer slots are not confirmed |
| Menu and status text in game | On | Works |
| List finished normal cars automatically | Off | Worked for the 3 cars tested |
| List finished dealer cars automatically | Off (same setting) | **Not tested** |
| Sell to customers in the store automatically | Off | **Not tested** |
| Low-stock alerts for workshop supplies | On | Works; it does **not** order anything |

**Automatic listing** only uses cars that are parked on a sales spot, at 100% technical condition, drivable,
not already listed, and that have a complete set of photos. All of the car's photos are added.

- **Normal cars:** 110% of the market value with photos and warranty. Fixed price, installments, online sale
  and warranty are turned on.
- **Dealer cars:** the fixed price, calculated from a small number of observed listings, without those three
  extra options. Check the first one yourself.

**Automatic store sales** only accept fixed-price ads when the customer offers the full listed price. For now
you must be on foot, within 30 metres of the customer, and not in a menu. Sales on installments may not pay the
full amount right away. Online sales are not accepted automatically.

This version was built by removing the experimental car-crushing feature from the development version. This
exact build has been checked for code structure but has not been started in the game.

## Requirements

- Car Dealer Simulator for Windows. Development and testing used the Steam version, as it was in late
  November and early December 2026.
- UE4SS **v4.0.0**. Other versions have not been tested. The mod needs `LoopInGameThreadWithDelay`.

## Installation

Download the mod from [Releases](https://github.com/Wrasko-S/cdstweak/releases). Each release has two ZIP files.
The **Source code** downloads that GitHub adds are not ready to install.

| File | Use it if |
|---|---|
| `WraskoTweaks-vX.XX-with-UE4SS.zip` | You don't have UE4SS installed for this game |
| `WraskoTweaks-vX.XX-mod-only.zip` | UE4SS v4.0.0 is already installed |

1. Close the game and back up `%LOCALAPPDATA%\CarDealerSimulator\Saved\SaveGames`.
2. Open the game folder: in Steam, right-click the game and choose **Manage → Browse local files**. Then go to
   `CarDealerSimulator\Binaries\Win64`.
3. Extract the ZIP file into `Win64`, and allow it to merge folders.
   - **With UE4SS:** `dwmapi.dll` and the `ue4ss` folder end up directly in `Win64`.
   - **Mod only:** the `CDSTweaks` folder ends up in `Win64\ue4ss\Mods\`. `enabled.txt` turns the mod on.
4. Start the game and load a save. The text "Wrasko Tweaks" and the version number should appear after a few
   seconds.

**Manual installation:** download `UE4SS_v4.0.0.zip` from the
[official UE4SS releases](https://github.com/UE4SS-RE/RE-UE4SS/releases) and extract it into `Win64`. Then copy
the `CDSTweaks` folder from this repository to `Win64\ue4ss\Mods\`.

**To remove only this mod**, close the game and delete `ue4ss\Mods\CDSTweaks`. If you don't use any other UE4SS
mods, you can also delete `dwmapi.dll` and the `ue4ss` folder from `Win64`. Removing the mod does not undo
changes that are already saved in your game.

## Keys

| Key | Action |
|---|---|
| K | Open or close the menu. Up/Down selects and Left/Right changes a setting |
| F6 | Show or hide the status text |
| Numpad 1 | Turn the sales boost on or off |
| F9 / F10 | Write diagnostic information to the UE4SS log |

The game still receives these key presses. Some of them may also do something in the game, so don't use the menu
while driving. UE4SS may also use F10 for its console.

## Settings

Most menu choices are saved in `Scripts\innstillinger.txt` (Norwegian for "settings"). They replace the defaults
at the top of `Scripts\main.lua`. Delete `innstillinger.txt` while the game is closed to reset them. The sales
boost and the status text's on/off state are not saved. The code comments and most log messages are in Norwegian.

## Troubleshooting

- **No text on screen:** load a save, wait a few seconds and press F6 once. Don't use the arrow keys while the
  text is missing, because the menu may be open without being visible.
- **Crash:** copy `Win64\ue4ss\UE4SS.log` **before** you start the game again, because a restart overwrites it.
- **Sharing logs:** logs and crash reports can contain your Windows user name, file paths and IDs. Read through
  them and remove personal information before you post them.

## Licence

No licence has been chosen for this mod yet. UE4SS, which is included in the `with-UE4SS` download, is
made by the UE4SS team and is distributed under its own MIT licence. That licence is included in the download.
