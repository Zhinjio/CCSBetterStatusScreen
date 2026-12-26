# Better Status Screen

A UE4SS Lua mod for **Cash Cleaner Simulator** that turns the objective screens into a status board: what money you
have, what still needs work, which supplies are low, and where the problems are.

## Requirements

- UE4SS (tested with v3.0.1).
- At least one objective screen in the world.
- Optional: the Messenger mod (Nexus mod 66). With it, "BetterStatusScreen: Initial Count running..." and
  "BetterStatusScreen: Initial Count completed" appear on your screen after a save is loaded, so you know when the totals
  are ready.
- Nothing else. Currencies added by other mods get their own page once you have some.

## Use

Stand within about 15 meters of an objective screen, face it, and press **F8** for the next page or **F7** for the
previous one. All screens show the same page. The quest set for delivery stays on the right side of every page
except the offers.

- **All currencies**: total, queued, processing and in stock for each currency in your game, even ones you have none of
  yet. A long list continues on a second page.
- **Warnings**: what is wrong, what it is in, and how to walk there. Wet or dirty money is a warning only in storage, such as
  on a pallet. A delivery that is dirty, wet or inked all through is queued, not a warning. Three or more loose piles, packs or bills to clean share one line.
  **Shift+F8** on this page hides the wrong-size and mixed packs and wraps you have on purpose, and shows them again. A
  hidden one comes back if its size changes. The list is in `BetterStatusScreen-hidden.txt`, in the game's `Saved` folder.
- **Active quests** and **Quest offers**: what each quest still needs, the time left to finish or accept it, and whether your stock covers it. Story
  quests are yellow and the others purple. A timed quest that your stock does not cover shows what it needs in red. What your
  active quests need is set aside first, so the offers are checked against what is left. The offers also show the
  reputation (REP) and Bitcoin (BTC) they pay. A purple lock marks an offer that needs a higher
  reputation level than yours.
- **One page per currency** you have: every bill and coin, with counts and value, and how many bills are inked, covered in goo,
  dirty, wet or marked.
- **Supplies**: full spools and empty pallets, and any empty bags, cases, boxes, crates and barrels you turn on in the
  settings. Low ones are yellow.
- **Items**: the special items you hold.
- **The game's own quest screen.**

- *Queued*: anything dirty, wet, inked or covered in goo. These all spread, so one such bill queues every bill in its
  container. Coins stay clean.
- *Processing*: clean money that is not sorted yet (loose, or in odd-sized or mixed packs), and anything in a machine or on a belt.
- *In stock*: clean packs of exactly 100 of one denomination, coin rolls, and plastic wraps of 30 such
  packs or 10 coin rolls of one denomination.

## Settings

Edit `Scripts/config.lua` and restart the game. Each setting has its description and default next to it. You can change the
keys (combinations like `Ctrl+F8` work too), turn pages, messages and each kind of warning on or off, and choose what the
Supplies page lists: every supply has a number, below which it shows as LOW, and 0 leaves it off the page.

Console commands: `statusscreen` writes the totals and warnings to `UE4SS.log`; `statusscreen north` makes the wall you
are facing north until the game is closed.

## Limits

- The first count after loading a save takes a while: it waits until the game has finished loading, then needs about a minute in a large warehouse.
- Money in your hands or in the money gun is not counted.
- Marked bills (police, FBI and gang) and counterfeit bills are left out of the money totals and In stock.
- For a pallet or box the game tells how many bills are dirty or wet, not which ones. If it holds several
  currencies, the mod shares them out evenly under the tables, and marks those estimates with a ~.
- Quests with rules the mod cannot judge show the rule instead of an answer.
- The mod's own text is in English.

## Build

`python -I Tools/BuildZip.py` writes a test zip to `Dist/`, and with `--release` one named after the version.

## License

MIT, see `LICENSE`.
