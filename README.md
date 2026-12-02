# QuestAuctions

A World of Warcraft addon for the WoW Forever client (build 1.60.1, interface
`16001`). It looks at the quests in your log, finds the items they still ask
for, and says which of those have been seen on the auction house and at what
price.

Status: version 0.1.0. The tests pass. Nothing has been tried in the game yet.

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

- `/qa` (or `/questauctions`) lists each quest in your log that still asks for
  an item you could buy, with how many are still needed and what was seen:

  ```
  QuestAuctions: Wool Would Be Great
    6x Wool Cloth: seen at 0g 3s 50c each, today
  ```

  An item with no price on record reads "not seen on the auction house".
- `/qa search`, with the auction house open, looks those items up in
  Auctionator's Shopping tab. This is the way to see what is for sale now.
- When you accept a quest, one line is printed for each of its items that has
  a price on record. `/qa announce` switches that off and on again. The choice
  is kept in `QuestAuctionsDB`.

## How it decides

- The quests come from the game's quest log.
- The items a quest asks for come from QuestieDB's item objectives. Items a
  quest needs that are not objectives are not looked at.
- How many are still needed comes from the quest log's own item objectives,
  matched to QuestieDB's by position. When the two lists differ in length the
  count is left out.
- An objective the quest log marks finished is left out.
- An item that binds when picked up, or is a quest item, cannot be sold at the
  auction house and is left out.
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
- Matching the quest log to QuestieDB by position assumes both list a quest's
  item objectives in the same order. That has not been checked in the game.
- A quest QuestieDB does not know is skipped.
- An item the game has not loaded yet is listed without the binding check,
  named from QuestieDB.
- `/qa search` searches by item name. Two items with the same name are
  searched once.
- Only the English client is tested.

## Tests

The tests run the addon against a stand-in for the game client. With Docker:

```
docker build -t quest-auctions-tests tests
docker run --rm -v "<this folder>:/src:ro" quest-auctions-tests
```

That runs `luacheck` and then 29 checks. Without Docker, from this folder:
`luacheck . && lua5.1 tests/run.lua`.

## Licence

QuestAuctions is under the MIT licence, in `LICENSE`.

## Support

If this project is useful to you, consider supporting it:

- ☕ [Buy Me a Coffee](https://buymeacoffee.com/joshmein)
- ₿ BTC: `bc1qt4r02qp2w3gt8qfdepg89cmtfaaf6at33qd44r`
- Ξ ETH: `0xdBE0d9a2737cBB627F55c33Ac06AD66743731E15`
- ✕ XRP: `rPgJhTe2prZnrMFoUZ3pJj9MMKLmyDUy65`
