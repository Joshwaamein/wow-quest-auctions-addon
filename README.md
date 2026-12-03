# QuestAuctions

<p align="center">
  <img src="images/logo.png" alt="QuestAuctions logo: a checklist with two items ticked and a gold coin" width="160">
</p>

<p align="center">
  <a href="https://www.curseforge.com/wow/addons/questauctions">QuestAuctions on CurseForge</a>
</p>

A World of Warcraft addon for the WoW Forever client (build 1.60.1, interface
`16001`). It looks at the quests in your log, finds the items they still ask
for, and says which of those have been seen on the auction house and at what
price.

Status: version 0.3.0. The tests pass. Tried in the game: a quest that asks
for an item that can be traded was listed with how many are still needed, and
the line saying something is still loading went away within a few seconds.
The prices shown have not been compared with the auction house, and what
happens when the game never loads a quest or an item has only been run in the
tests.

## What it needs

Two other addons must be installed and enabled. The game will not load
QuestAuctions without them.

- [Auctionator](https://www.curseforge.com/wow/addons/auctionator), for the
  prices.
- QuestieDB, the quest database addon that
  [Questie](https://github.com/Questie/Questie) reads on this client, for
  which items a quest asks for. It is an addon folder of its own, named
  `QuestieDB`. Written against its version 1.1.6.

## Installing

Copy the `QuestAuctions` folder into the game's `_forever_/Interface/AddOns`
folder and restart the game.

## Using it

- `/qa` (or `/questauctions`) opens the window. `/qa` again, the Escape key or
  the close button closes it. The addon is also in the game's list of addons
  by the minimap.
- A button on the minimap opens the window too. Drag it round the minimap to
  move it. Where it sits is kept in `QuestAuctionsDB.minimap`.
- The window lists each quest in your log that still asks for an item you
  could buy, with how many are still needed and what was seen:

  ```
  Wool Would Be Great
      6x Wool Cloth: seen at 0g 3s 50c each, today
  ```

  An item with no price on record reads "not seen on the auction house". The
  list is redrawn while the window is open, a moment after your quest log
  changes, when the game finishes loading an item, and when Auctionator takes
  in new prices. While the game is still loading a quest or an item, the
  window and `/qa list` say so in one line, and `/qa search` searches what is
  known and says the list was not complete. An open window looks again every
  fifth of a second until nothing is loading.
- The window's "Search auction house" button, or `/qa search`, looks those
  items up in Auctionator's Shopping tab. The auction house must be open.
  This is the way to see what is for sale now. When a search cannot run, a
  line in chat says why.
- `/qa list` puts the same list in chat.
- When you accept a quest, one line is printed for each of its items that has
  a price on record. It can come up to about three seconds after you accept,
  while the game loads the quest and its items. The window's Announce button,
  or `/qa announce`, switches that off and on again. The choice is kept in
  `QuestAuctionsDB`.

## How it decides

- The quests come from the game's quest log.
- The items a quest asks for come from QuestieDB's item objectives. Items a
  quest needs that are not objectives are not looked at.
- How many are still needed comes from the quest log's own item objectives.
  Each is matched to QuestieDB's item by the item's name in the objective's
  text. Where names cannot decide and the two lists are the same length, they
  are matched by position.
- A quest whose item objectives the game has not loaded yet is left out until
  it has. One that still gives none two seconds after it was first seen in the
  log without them is listed with no counts. An objective the game gives with
  words but no kind is waited for in the same way, and passed over after
  that. When the quest log lists a
  different number of item objectives from
  QuestieDB, they are matched by name alone, and an item no objective names is
  listed with no count.
- An objective the quest log marks finished is left out.
- An item that binds when picked up, or is a quest item, cannot be sold at the
  auction house and is left out. An item the game has not loaded yet is left
  out until it has, because whether it binds is not known. If the game says
  it cannot load the item, or has not answered after five seconds, the item
  is listed without that check.
- The price and its age come from Auctionator
  (`GetAuctionPriceByItemID`, `GetAuctionAgeByItemID`).

## Limits

- **"Seen" is not "for sale now".** The price is the lowest one Auctionator
  last recorded for the item, from its scans and from searches made at the
  auction house. The item may have sold since, and one never scanned shows as
  not seen while it is for sale. Run an Auctionator scan for fresh prices, or
  use `/qa search`.
- Auctionator's record has no count of how many were for sale, so the addon
  cannot say whether there are enough.
- Matching the quest log to QuestieDB falls back to position when an
  objective's text does not name its item and both list the same number. That
  assumes both list a quest's item objectives in the same order, which has not
  been checked in the game.
- A quest QuestieDB does not know is skipped.
- `/qa search` searches by item name. Two items with the same name are
  searched once. A name wrapped in double quotes, or holding `;` or `^`, is
  left out of the search, because Auctionator reads those as its own search
  syntax.
- The addon's own text is in English only.

## Tests

The tests run the addon against a stand-in for the game client. With Docker:

```
docker build -t quest-auctions-tests tests
docker run --rm -v "<this folder>:/src:ro" quest-auctions-tests
```

That runs `luacheck` and then 227 checks. Without Docker, from this folder:
`luacheck . && lua5.1 tests/run.lua`.

## Libraries

Four libraries are in `QuestAuctions/Libs`, for the minimap button. They are
the same files AuctionReceipts carries. The game keeps one copy of each
however many addons carry it, the newest.

| File | Version | For | Where it is kept | Licence |
|---|---|---|---|---|
| `LibStub.lua` | 2 | Lets addons share libraries | [Ace3](https://github.com/WoWUIDev/Ace3) carries it | Public domain, stated in the file |
| `CallbackHandler-1.0.lua` | 8 | Needed by LibDataBroker | [Ace3](https://github.com/WoWUIDev/Ace3) | None stated in the file. The licence of the repository it is kept in is in `CallbackHandler-1.0-LICENSE.txt` |
| `LibDataBroker-1.1.lua` | 4 | Describes the minimap button | <https://github.com/tekkub/libdatabroker-1-1> | None stated in the file or its repository |
| `LibDBIcon-1.0.lua` | 57 | Draws the minimap button | <https://www.wowace.com/projects/libdbicon-1-0> | In `LibDBIcon-1.0-LICENSE.txt` |

The copies here were taken from other addons that embed them and have not
been compared with where they are kept.

## Licence

QuestAuctions is under the MIT licence, in `LICENSE`. The libraries in
`QuestAuctions/Libs` keep their own terms, listed under Libraries.

## Support

If this project is useful to you, consider supporting it:

- ☕ [Buy Me a Coffee](https://buymeacoffee.com/joshmein)
- ₿ BTC: `bc1qt4r02qp2w3gt8qfdepg89cmtfaaf6at33qd44r`
- Ξ ETH: `0xdBE0d9a2737cBB627F55c33Ac06AD66743731E15`
- ✕ XRP: `rPgJhTe2prZnrMFoUZ3pJj9MMKLmyDUy65`
