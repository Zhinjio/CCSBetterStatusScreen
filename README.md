# Better Status Screen

A UE4SS Lua mod for **Cash Cleaner Simulator** that turns the objective screens into a status board: what money you
have, what still needs work, which supplies are low, and where the problems are.

## Requirements

- UE4SS (tested with v3.0.1).
- At least one objective screen in the world.
- Nothing else. Currencies added by other mods get their own page.

## Use

Stand within about 15 meters of an objective screen, face it, and press **F8** for the next page or **Shift+F8** for the
previous one. All screens show the same page. The quest set for delivery stays on the right side of every page.

- **All currencies**: total, in stock and processing for each currency.
- **Warnings**: what is wrong, what it is in, and how to walk there.
- **One page per currency**: every bill and coin, with counts and value.
- **Supplies**: full spools and empty pallets. Low ones are yellow.
- **Items**: the special items you hold.
- **The game's own quest screen.**

*In stock* means clean packs of 100 of one denomination, coin rolls and plastic-wrapped blocks. *Processing* is
everything else: loose money, odd-sized or mixed packs, anything dirty, wet, stained or covered in goo, and anything in a
machine.

## Settings

Edit `Scripts/config.lua` and restart the game. The key, the low-supply limits, the Warnings and Items pages, and each
kind of warning can be changed there.

Console commands: `statusscreen` writes the totals and warnings to `UE4SS.log`; `statusscreen north` makes the wall you
are facing north until the game is closed.

## Limits

- The first count after loading a save takes a while (about 30 seconds in a large warehouse).
- Money in your hands or in the money gun is not counted.
- Counterfeit bills are included in the totals.
- For a pallet or box the game tells how many bills are dirty, not which packs they are in. If it holds several
  denominations, all of its money counts as processing until it is clean.
- The mod's own text is in English.

## Build

`python -I Tools/BuildZip.py` writes the zip to `Dist/`.

## License

MIT, see `LICENSE`.
