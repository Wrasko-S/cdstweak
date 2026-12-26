# Wrasko Tweaks

An unofficial [UE4SS](https://github.com/UE4SS-RE/RE-UE4SS) Lua mod for the PC game *Car Dealer Simulator*,
made by [Wrasko Games](https://wrasko.com). The mod's folder is called `CDSTweaks`.
It is a fan project and is not affiliated with the game's developer or publisher. No game files are included.

> **Test version. Back up your saves first.** Automatic listing, automatic store sales and crushing create
> real ads, accept real sales, spend in-game money and remove cars for good. Listing and sales are off until you
> turn them on, and crushing only happens when you press F8 twice. The game crashed a few times while an
> earlier crushing method was being developed. That method is no longer used. A game update can break the mod.
> Use it at your own risk.

## Features

| Feature | Default | Status |
|---|---|---|
| More customers (shorter time between customers) | On, 1.5x | Runs in game; the effect has not been measured |
| Sales boost (more customers for a limited time) | Off | Turns on and off; the extra customer slots are not confirmed |
| Menu and status text in game | On | Works |
| List finished cars automatically (normal and dealer cars) | Off | Works |
| Sell to customers in the store automatically | Off | Works |
| Crush the whole transporter load, with a trophy for each car (F8) | Common trophy | Works |
| Low-stock alerts for workshop supplies | On | Works |
| Order workshop supplies automatically | Off | Works |
| Deep pockets: more inventory slots | 25 (normal) | Works |
| Bigger warehouse: more storage space | 1x (normal) | Works |
| Refill the fuel tanks at the dealership | Off | Works |
| Automation waits at the mechanic when parts are missing | Off | Works |

**Mechanic waits for parts:** when automation is about to send a car to the mechanical workshop, the mod checks
the warehouse first. If it doesn't have enough whole (100%) parts for one car (4 brake discs, 4 brake calipers,
2 of each shock absorber and suspension pin, 1 battery, engine, clutch and each exhaust part), or not enough
whole fuses of the sizes that car needs, the car stays in the queue with the message "Mechanic awaits parts."
It goes in as soon as the parts are on the shelf, for example from a delivery or the part repair machine.
Parts and fuses in your own inventory don't count, because automation only uses the warehouse. Turn it on with
"Automation: wait for missing parts".

**Automatic ordering** checks every 30 seconds the variant of each workshop supply (foam, wax, polish,
sandpaper, putty, finishing and paint) that is selected at its station. When one is below the limit (25), it
orders 50 through the online shop, and several types go in the same order. The items and the delivery fee are
paid, and the delivery truck and your warehouse worker handle the rest as usual. It doesn't order the same item
again until it is on the shelf, and it orders nothing while your own shop cart has items in it. The purchase is
not shown as its own line in the bank app.

**Engine oil, coolant and brake fluid** are ordered the same way. The mod counts the bottles in your warehouse
(not your pockets, because automated cars only take bottles from the warehouse) and orders 10 when there are
fewer than 5. Both numbers can be changed in the menu.

**Fuel tank refill** fills the three underground tanks behind the dealership's fuel pump when they are below
25% together. You pay the gas station's price per litre plus a delivery fee ($2,000 by default), so you no longer
have to drive the mobile tank back and forth. The limit and the fee can be changed in the menu. The mod waits until the tank has
been low for two minutes, so it never pays while the game is still loading your save.

**Deep pockets** sets how many slots your inventory has, from 25 (the normal game) to 200. **Bigger warehouse**
multiplies the warehouse space you have from upgrades, from 1x (the normal game) to 5x.

**Automatic listing** only uses cars that are parked on a sales spot outside, at 100% technical condition,
drivable, not already listed, and whose photos together cover all photo points (one photo or several). All of
the car's photos are added. Cars that were taken back because the buyer stopped paying installments are listed
again too.

Just before a car is listed, broken fuses and dirty license plates are replaced with real parts from your
warehouse: one fuse of the right size per broken fuse, and one carplate kit per car. The game's mechanic leaves
broken 5A fuses in place, and cars in perfect condition are never sent to the body shop for new plates, so this
keeps such cars from getting stuck. If the part is not in the warehouse, the car waits.

- **Normal cars:** 110% of the market value with photos and warranty. Fixed price, installments, online sale
  and warranty are turned on.
- **Dealer cars:** the game's fixed price, without those three extra options.

**Automatic store sales** start the conversation with a waiting customer and accept it when the customer pays
the full price of a fixed-price ad. If the game has lowered a car's price ("NEW PRICE" on the sign), that price
is used. You must be on foot and not in a menu, but you can be anywhere. Bids below the price, customers who
want to sell you their car, and online sales are never accepted. The game pays installment sales over time and
holds back 30% of warranty sales until the warranty ends (see the bank app).

**Crushing (F8)** removes every car on the transporter while it stays parked at the dealership. Each car gives
the trophy type chosen in the menu (Common, Silver, Gold or Diamond, or none), and the game's normal trophy
price is paid. The trophies appear straight in your inventory. A type can only be used when it is unlocked for that car model: 10, 25 or 50 crushed cars of the
model for Silver, Gold or Diamond, the same as at the crusher. Everything is checked before anything happens:
that you own every car, that none is sold, listed or a wreck, and that you can afford all the trophies. Then the
transporter, its trailer and the cars disappear for 5 minutes (can be changed in the menu) while the load is
crushed. While it is hidden, it is not marked as busy in the game, so don't buy cars until it is back.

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

1. Close the game and back up your saves. They are the `*_SaveSlot.hrs` files in
   `%LOCALAPPDATA%\CarDealerSimulator\Saved`.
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
| F8 | Crush the transporter load. The first press shows what will happen; wait 2 seconds and press again within 10 seconds to confirm. Pressing F8 during crushing stops it |
| F6 | Show or hide the status text |
| Numpad 1 | Turn the sales boost on or off |
| F9 / F10 | Write diagnostic information to the UE4SS log |

The game still receives these key presses. Some of them may also do something in the game, so don't use the menu
while driving. UE4SS may also use F10 for its console. You can't crush while sitting in the transporter.

## Settings

Most menu choices are saved in `Scripts\settings.txt`. They replace the defaults at the top of
`Scripts\main.lua`. Delete `settings.txt` while the game is closed to reset them. The sales
boost and the status text's on/off state are not saved. The code comments and most log messages are in Norwegian.

**Update check:** when the game starts, the mod asks GitHub for the newest published version. If there is a
newer one, "Update available" is shown under the status text for one minute after a save is loaded, and in the
menu header. Nothing is downloaded. To turn it off, set `SjekkOppdatering = false` at the top of `Scripts\main.lua`.

## Troubleshooting

- **The game won't start: "CreateProcess() returned 11c7":** Windows has blocked one of UE4SS's files
  (`dwmapi.dll` or `ue4ss\UE4SS.dll`) because they were downloaded and are not signed. Close Steam's error, then
  right-click each of the two files, choose **Properties**, tick **Unblock** at the bottom and click **OK**. If
  there is no Unblock box, *Smart App Control* in Windows Security may be blocking them. In that case, delete
  `dwmapi.dll` from `Win64` to start the game without mods again.
- **No text on screen:** load a save, wait a few seconds and press F6 once. Don't use the arrow keys while the
  text is missing, because the menu may be open without being visible.
- **Auto-sell says STOPPED:** it stops after a sale it could not finish. Finish that sale yourself, then open the
  menu, select "Auto-sell in store" and press Left, then Right.
- **Crash:** copy `Win64\ue4ss\UE4SS.log` **before** you start the game again, because a restart overwrites it.
- **Sharing logs:** logs and crash reports can contain your Windows user name, file paths and IDs. Read through
  them and remove personal information before you post them.

## Licence

No licence has been chosen for this mod yet. UE4SS, which is included in the `with-UE4SS` download, is made by
the UE4SS team and is distributed under its own MIT licence. That licence is included in the download.
