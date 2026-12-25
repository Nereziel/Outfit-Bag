<p align="center">
  <img src="docs/logo.jpg" width="100%" alt="Outfit-Bag in gold letters over a Vice City sunset, with the four designer bags on a wet street">
</p>
<h1 align="center">Outfit-Bag</h1>
<p align="center"><strong>Pack three complete outfits, hair included, in a designer bag and change anywhere in Story Mode.</strong></p>
<p align="center">2.1.0 · VISE 0.9.10 recommended · by 1FalseMemory</p>
<p align="center">
  <a href="#installation">Installation</a> ·
  <a href="#features">Features</a> ·
  <a href="#save-your-hair-with-the-outfit">Hair</a> ·
  <a href="#your-first-outfit">First outfit</a> ·
  <a href="#the-bags">The bags</a> ·
  <a href="#buy-bags-in-the-stores">Stores</a> ·
  <a href="#keychains">Keychains</a> ·
  <a href="#controls">Controls</a> ·
  <a href="#troubleshooting">Help</a>
</p>

https://github.com/user-attachments/assets/cbc0f1cd-adea-4f55-be28-e4ed7c30928a

![Jason with the red leather backpack and Lucia beside him on a bridge over the river](docs/screens/hero.jpg)

The job went loud and every witness saw the black jacket. Your car is round the corner. Pop the trunk, sling the bag over your shoulder, and the person who walks out of the alley is dressed for the club.

**Outfit-Bag** gives Jason and Lucia their own outfit bag. It waits in the trunk of your car, sits on your back when you take it out, and holds three complete outfits for each of them. Pack a look once, then put it back on in a street, on a rooftop or in the middle of nowhere. No wardrobe, no drive home.

## New in 2.1

- Double firearm reserve capacity while carrying the bag; excess rounds are stored and restored when the bag is put away or taken out.
- Take or store the bag using the native trunk interaction or B, only at vehicles registered to either Jason or Lucia.
- Faster ammunition inventory checks during bag transitions.

The new integrations are experimental; test on a backup save.

## New in 2.0: the Big Bag Update

![A pile of leather bags, purses and duffels on a wet Vice City street at sunset](docs/screens/collection.jpg)

*Artwork. The real in-game designs are [below](#the-bags).*

- **28 new bags**, sold only in [ten clothing stores](#buy-bags-in-the-stores) marked on your map
- **New ways to wear them:** on the back, in front, on one shoulder or in the hand
- **12 [keychains](#keychains)** that swing when you move, up to three on a bag
- **A close-up camera** while you choose
- **An easier installer**, and an experimental one for Linux

https://github.com/user-attachments/assets/f93f570f-22c9-4816-9aa5-b77eeae1ae52

*The bags, colors, keychains and outfits in the F2 panel. The hair line has a shorter label now: **SAVED** or **NOT SAVED**.*

## Features

| | |
| --- | --- |
| **Three outfits each** | Jason and Lucia have separate bags with three places each. |
| **The complete look** | An outfit is everything you have on: clothes, shoes, hats, glasses, jewelry and hair. |
| **[Hair saved with it](#save-your-hair-with-the-outfit)** | Bring back the hair you packed, or keep the hair you have now. One key switches between them. |
| **Change anywhere** | Outdoors too, with a short fade to black. |
| **A bag you really carry** | Take it from an owned vehicle's trunk; it stays with you while you play. |
| **32 original designs** | 18 for Lucia and 14 for Jason, in 132 color versions. Six of the game's own backpacks can be worn too. |
| **[Four ways to wear them](#ways-to-wear-a-bag)** | Back, front, one shoulder or in the hand, depending on the bag. |
| **[Sold in stores](#buy-bags-in-the-stores)** | See a bag on your character before you pay. The four original bags are free. |
| **[Keychains](#keychains)** | 12 designs, up to three on a bag, all free. |
| **17 outfit names** | From Smart and Clubbing to Robbery and Stealth. |
| **[Bag on bikes](#bag-on-bikes)** | Optional: keep it on while you ride. |
| **Everything is saved** | Outfits, bags you bought, colors, keychains and settings are still there next time you play. |

## Save your hair with the outfit

> [!TIP]
> **Every outfit is packed together with the hair you had at that moment.** Press **3** in the F2 panel to get it back whenever you put that outfit on.

![Lucia in three packed outfits, each with its own hairstyle: pink with a headband, long braids, and blonde and pink waves](docs/screens/hair.jpg)

*Three outfits, three hairstyles, one bag.*

Give each outfit its own hair: one cut for the club, another for the robbery. Pack them once, and the whole look changes with a single press of Enter.

| Setting (key 3) | What happens when you change |
| --- | --- |
| **Keep the hair you have now** (default) | Only the clothes change. A fresh haircut is safe. |
| **The hair you packed it with** | The clothes *and* the hair change to the look you saved. |

- **To save a look with new hair:** get the haircut, put the outfit on, and pack it.
- **The panel shows which one is on:** `HAIR: SAVED` brings the packed hair back, `HAIR: NOT SAVED` keeps the hair you have now.
- **You never lose the packed hair.** It is stored with the outfit whichever setting is on, so you can switch at any time.
- **The setting covers all your outfits** and is remembered.
- **Stubble counts as hair**, so it follows the same setting.

![Jason in two complete outfits on the same rooftop](docs/screens/outfits.jpg)

*Two complete looks, down to the cap and shoes.*

## Extra ammunition in the bag (experimental)

Use the packaged release with VISE 0.9.10 and Story Mode 1.0.2.1. Both installers copy the included `plugins/outfit-bag-ammo.asi`. A source checkout alone does not include the compiled plugin.

Update both the script and plugin (1.2.3) together, then restart the game. The plugin does not refill weapons or change money.

Taking your bag from the trunk doubles the carry limit for default firearm ammunition. Putting it away stores only the excess. For example, with a stock cap of 100 and 170 rounds, you keep 100 and stash 70. Fire 40 without the bag and you get 130 when you take it again. Guns sharing ammunition share one reserve. Throwables and magazine sizes are unchanged.

Each character has a separate reserve in `scripts/.data/outfit_bag.json`. Like outfits this is shared across save slots and does not roll back with game saves. Back it up with your save. Wait for transfers to finish before switching characters or saving. The limit hook affects game-wide queries while the active protagonist carries the bag. Avoid other carry-limit hooks, including the one in [Rushzel's QoL](https://github.com/Rushzel/rushzel-qol) which provided the limit location, signature and firearm catalog lookup (MIT, see native/Rushzel-LICENSE.txt). Check the VISE log for incomplete transfers. Verify both buying and removing rounds on a backup save before regular play.

## Installation

[Download the latest release](../../releases/latest) · [Changelog](CHANGELOG.md)

Use **VISE 0.9.10 for Windows x64** with game version **1.0.2.1** for the new features. VISE is not included. Earlier VISE versions supported the original outfit features; the new integrations have not been verified on them.

1. Close the game. Right-click the ZIP and choose **Extract All**.
2. Open the new folder and double-click `Install.cmd`.
3. It finds your launcher and your game by itself. Press Enter to say yes, or type N to choose another folder.
4. Start the game, open the trunk of a car registered to Jason or Lucia, stand at it and press **B**.

The installer works offline and needs no admin rights. It never changes a game file. An older version of the script is kept as `outfit_bag.luau.old`, and files that were copied to a wrong folder by hand are moved out of the way.

**Please use the installer instead of copying files by hand.** VISE's texture plugin only looks for the game beside the launcher's `.exe`, or in a folder called `game` next to the launcher's folder. If yours is somewhere else, the installer makes a folder link with that name. Without it, the bags are completely black.

**Updating from 1.0.1?** Do the same. Your packed outfits stay.

**Something went wrong?** Run `Install.cmd` again; it does no harm. If you ask for help, send the file `install-log.txt` it leaves in its folder.

### Linux (PengVIn and others)

**Experimental:** nobody has tried this in the game on Linux yet. It is for a **Windows runner (`.exe`) under Proton or Wine**, such as PengVIn started with `run.sh`, with a compatible Windows VISE installation already working in it (0.9.10 recommended).

1. Close the game and extract the whole ZIP.
2. Open a terminal in the new folder and run:

```bash
bash Install.sh
```

3. It finds your runner and your game by itself. Press Enter to say yes, or type N to give another folder.
4. Start the game as you always do, open the trunk of a car registered to Jason or Lucia, stand at it and press **B**.

**The native Linux version of PengVIn can't show the bags yet.** VISE has no Linux version of the two plugins that load their models and colors (`vise-vfs` and `vise-textures`). The installer tells you if you have that version, and changes nothing.

Does it work for you, or not? Please open an issue with your runner, its version and the `install-log.txt`.

<details>
<summary><strong>Manual installation (Windows)</strong></summary>

1. Copy `mods`, `scripts` and `plugins` from the packaged ZIP into your runner folder and merge them with the folders there.
2. If your game is not beside the runner's `.exe`, open Command Prompt and create the link yourself. Replace both paths with your own:

```bat
mklink /J "C:\Path\To\Launcher\game" "C:\Path\To\GTA VI"
```

The link belongs **next to** the runner folder, not inside it. For LarpMoreBetter, that is beside `bin`.
</details>

### Compatibility

| Runner | Status |
| --- | --- |
| [Larp More Better](https://github.com/larp-more-better/larp-more-better) 0.8.1 with VISE 0.9.5 | Tested in Story Mode |
| Windows runners with VISE 0.9.10 | Recommended for the new integrations; live testing pending |
| Windows runners on Linux under Proton or Wine, such as PengVIn with `run.sh` | Experimental, not tested in the game |
| Native Linux runners | Not supported yet |
| Runners without `plugins/vise-textures.asi` | Not supported. The bags would have no colors |

Tested on one PC with frame generation on. If it works on your runner, open an issue and tell us, so it can be added to the table.

## Your first outfit

### 1 · Take the bag

Drive an owned vehicle to a quiet spot, get out and open the trunk. Stand still right at the trunk and **Take outfit bag** appears. It has its own button, separate from the game's trunk storage. Cars with the trunk in front work too. Both protagonists' registered vehicles are accepted regardless of the active character; street cars, NPC vehicles and unverified vehicles are not. Ownership is checked again when taking or storing the bag. The bag remains saved per character, not per vehicle.

![The Take outfit bag prompt at an open trunk](docs/screens/trunk.jpg)

Press **B** and the bag goes on your back. A small card at the bottom right shows which bag you have, its color and how many outfits are packed.

![Lucia with the red backpack and the card showing three packed outfits](docs/screens/card.jpg)

Press **B** at an open trunk again to put it back. While the bag is in the trunk, you can still choose its style and color, but the outfits stay locked.

### 2 · Pack what you're wearing

Dress your character the way you want, hair included. Then go indoors, press **F2**, choose an empty place and press **Enter**.

![Lucia's outfit bag with Clubbing, Bandit and Casual packed, set to bring back the packed hair](docs/screens/panel.jpg)

- **Name it** with **Left / Right**: Casual, Smart, Work, Suit, Night Out, Clubbing, Beach, Gym, Heist, Robbery, Bandit, Stealth, Disguise, Biker, Winter, Lucky or Spare.
- **Replace it** with what you're wearing now: press **Space** twice.
- **Take it out** for good: press **Delete** twice.

Both need a second press within three seconds, so one wrong key never costs you an outfit.

### 3 · Change anywhere

Press **F2**, choose a packed outfit and press **Enter**. The screen fades to black and you come back changed.

![Lucia in her Bandit outfit with the red quilted backpack, talking to Jason by the river](docs/screens/lucia-city.jpg)

*Lucia in her Bandit outfit, changed in the middle of town.*

You can't change while driving, swimming or falling, or within 8 seconds of shooting or getting hurt.

## The bags

Every bag below is an original model with its own leather, stitching and metalwork, by the fictional label *Casa Vice*. Choose **Style**, **Color** and **Wear** in the F2 panel. The bag changes on your character straight away.

The first two bags of each character are free. All the others are [sold in the stores](#buy-bags-in-the-stores).

### Lucia

![All 18 of Lucia's bags with their colors and the ways to wear them](docs/screens/lucia-bags.jpg)

<details>
<summary><strong>Every bag in every color</strong></summary>

![Lucia's 18 bags in all 74 color versions](docs/screens/lucia-colors.jpg)
</details>

### Jason

![All 14 of Jason's bags with their colors and the ways to wear them](docs/screens/jason-bags.jpg)

<details>
<summary><strong>Every bag in every color</strong></summary>

![Jason's 14 bags in all 58 color versions](docs/screens/jason-colors.jpg)
</details>

*Rendered previews of the mod's own models. Colors shift slightly with the game's lighting.*

Six of the game's own backpacks are in the stores too, from a gym drawstring to a leather box pack.

### In the game

![Lucia with the quilted backpack in white from behind and in front, and in red](docs/screens/lucia-backpack.jpg)

![Lucia with the pink quilted backpack, the yellow weekend bag and the red weekend bag](docs/screens/lucia.jpg)

![Jason with the red travel holdall and the black leather backpack](docs/screens/jason.jpg)

### Ways to wear a bag

- **Back:** every bag. Purses and duffels have a strap across the body.
- **Front:** the camera, saddle and half moon bags for Lucia; the chest pack, leather pouch and flight bag for Jason.
- **One shoulder:** backpacks and drawstring sacks.
- **In the hand:** bags with handles, such as the briefcase, the satchel and the gym duffels.

**Good to know about bags in the hand:** they were the hardest part of this update. Jason and Lucia close their fist around the handle and keep that arm still while they walk. The hand lets go when you stand at a car, because the game hides its own prompts while the arm is held.

The bags are fitted to each character's body and follow the spine as they move. They don't bend like cloth, so a strap can still clip slightly through clothes, most of all through bulky jackets and hoods, while walking, or when the body leans far forward.

The bags stay put, whatever the moves. We asked Jason to check:

https://github.com/user-attachments/assets/1b3610b3-542a-4e66-81d4-dbba7ad6b8ee

*He's wearing the Deco Weekender, now in stores.*

### Buy bags in the stores

The new bags are **sold only in the clothing stores**. They appear in the F2 panel once you've bought them.

1. Press **F2**, then **5**. That sets a route to the nearest of ten stores. They are also marked on the map as *Outfit Bags*.
2. Go in and press **B**.
3. Look through the collection: **Left / Right** changes the bag, **Up / Down** its color. You see each bag on your character before you pay. **Q** and **E** turn the camera, **8** changes how close it is.
4. Press **Enter** twice to buy it. You pay once and it's yours in every color.

Prices run from $35 for a gym drawstring to $12,000 for the Top Handle Satchel. It's paid from your cash, or from your bank if you don't carry enough. Jason and Lucia each have their own collection.

**Would you rather have every bag straight away?** Close the game, open `scripts\.data\outfit_bag.json` in the runner folder and add `"store":false`. Then there are no stores and all bags are free.

### Keychains

![The 12 keychains: palm tree, Vice star, dollar, lucky dice, eight ball, bullet, gold pistol, pizza slice, mixtape, dog tags, license plate and spray can](docs/screens/keychains.jpg)

Hang up to three on a bag, in the places it has for them. They swing when you move, and they are free. Choose them in the F2 panel.

### Bag on bikes

The bag comes off when you get into a vehicle and returns when you get out. Press **4** in the panel to keep it on while you ride a motorbike, bicycle or quad. This is off by default.

![Lucia pulling a wheelie with the red quilted backpack on and Jason riding behind her](docs/screens/bike.jpg)

![Lucia riding with the quilted backpack, Jason with the travel holdall, and Jason pulling a wheelie with the leather backpack](docs/screens/bikes.jpg)

*Works with backpacks and shoulder bags, wheelies included.*

## Controls

| Where | Action | Key |
| --- | --- | --- |
| Owned vehicle's open trunk | Take the bag out / put it back | B |
| Anywhere | Open the bag | F2 |
| Panel | Choose an outfit, style or color | ↑ ↓ |
| Panel | Pack into an empty place / put the outfit on | Enter |
| Panel | Change the name, style or color | ← → |
| Panel | Replace an outfit with what you're wearing | Space, twice |
| Panel | Take an outfit out for good | Delete, twice |
| Panel | Hair: keep yours / use the packed hair | 3 |
| Panel | Bag on bikes: on / off | 4 |
| Panel | Route to the nearest store | 5 |
| Panel | Store markers on the map: on / off | 6 |
| Panel | Take the bag from owned open trunks only / from owned cars even when shut | 7 |
| Panel, store | Turn the camera / change how close it is | Q, E / 8 |
| Clothing store | Look at the bags | B |
| Panel | Close | Backspace |

You need a keyboard: F2, B, Delete and the number keys have no controller buttons yet.

**Change the keys.** Close the game and open `scripts\.data\outfit_bag.json` in the runner folder. Add `"key":"F3"` for the panel or `"trunk_key":"G"` for the trunk, using the keys you want. Keep the commas between entries intact.

## Troubleshooting

- **The bag is completely black?** The texture plugin can't find your game. Look in `vise.log` for `[vise-textures] game folder was not found`, then run the installer again.
- **You carry a plain backpack?** The new models only load when the game starts. Restart it once.
- **No option at the trunk?** The trunk has to be open. Stand close to its middle and wait a second. If it never shows, press **7** in the F2 panel until it says *OWNED (EVEN SHUT)*: then the trunk may be shut, but the car must still be owned. If the ownership natives or inventory record are unavailable, the bag interaction is intentionally disabled.
- **Can't find the new bags in the panel?** They are sold in the [clothing stores](#buy-bags-in-the-stores). Press **5** in the panel for a route.
- **Your hair didn't change with the outfit?** Press **3** in the panel until it says *HAIR: SAVED*, then put the outfit on again.
- **An outfit says "Not loaded yet"?** The game hasn't loaded those clothes. Visit a wardrobe, then try again.
- **"Go indoors to pack an outfit"?** Packing works inside buildings. Changing works anywhere.
- **The bag appears a few seconds late?** That is on purpose. The mod waits until you have been playing for 5 seconds, so it can't disturb loading.
- **B or F2 does something else too?** Another mod uses the same key. [Choose a different one](#controls).

If you report a problem, include your runner and version, and the lines in `vise.log` that contain `outfit_bag` or `vise-textures`. Remove personal folder names first.

## Uninstalling

Close the game and delete these from the runner folder:

- `scripts\outfit_bag.luau` and the folder `scripts\outfit_bag`
- `plugins\outfit-bag-ammo.asi`
- `mods\textures\outfit_bag`
- the files in `mods\stream\addon` that start with `obag_`
- `scripts\.data\outfit_bag.json`, if you also want to delete your packed outfits and the bags you bought

If the installer made the `game` link and no other mod needs it, delete **the link itself**. Don't open it and delete what is inside: those are your real game files.

## Credits

Built on [VISE](https://github.com/letilav0/VISE) by letilav0, using its UI kit, body prop library and model and texture tools. Created by **1FalseMemory**. Mod and bag designs made with Claude Code. This is an independent Story Mode mod.

## License

The original script, installer and bag designs are available under the [MIT License](LICENSE). The packed models use a material setup from the game. Grand Theft Auto VI and its assets belong to their owners. Outfit-Bag is not affiliated with or endorsed by Rockstar Games or Take-Two Interactive.
