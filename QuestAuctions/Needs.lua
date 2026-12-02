-- Works out which items the quests in the log still ask for. The item
-- numbers come from QuestieDB, how many are still needed from the game's
-- quest log, and the price from Auctionator.

local _, ns = ...

-- Text and numbers the game will not let an addon read.
local function Hidden(value)
  return issecretvalue ~= nil and issecretvalue(value)
end

-- A table the addon may look inside. The game can hide a whole table as
-- well as a single value, and looking inside a hidden one raises an error.
local function Readable(value)
  return not Hidden(value) and type(value) == "table" and not (issecrettable ~= nil and issecrettable(value))
end

-- The item objectives QuestieDB lists for a quest, as item numbers in the
-- order they are listed. Empty for a quest it does not know. It is asked
-- each time and nothing is kept, because another addon can correct
-- QuestieDB's data after it was first read.
local function ItemsAskedFor(questID)
  local ids = {}
  local objectives = LibQuestieDB.Quest.Get(questID, "objectives")
  if type(objectives) ~= "table" then
    return ids
  end
  for _, objective in ipairs(objectives[3] or {}) do
    if type(objective) == "table" and type(objective[1]) == "number" then
      table.insert(ids, objective[1])
    end
  end
  return ids
end

-- The quest log's own item objectives, in its order. Nil when they cannot
-- be used, and then true while the log is still filling them in, false when
-- the game will not let them be read at all.
local function Progress(questID)
  local objectives = C_QuestLog.GetQuestObjectives(questID)
  if Hidden(objectives) then
    return nil, false
  elseif objectives == nil then
    return nil, true
  elseif not Readable(objectives) then
    return nil, false
  elseif #objectives == 0 then
    -- A quest that asks for items has rows, so a log with none is not done.
    return nil, true
  end
  local rows = {}
  for _, objective in ipairs(objectives) do
    if not Readable(objective) or Hidden(objective.type) then
      return nil, false
    elseif objective.type == nil and Hidden(objective.text) then
      -- Hidden words stay hidden, so they cannot say the row is on its way.
      return nil, false
    elseif objective.type == nil and objective.text ~= "" then
      -- A row with words but no type is still being filled in. Some quests
      -- keep a row with no words and no type for good, and that one is
      -- passed over, as Questie does.
      return nil, true
    end
    if objective.type == "item" then
      if Hidden(objective.finished) or Hidden(objective.numFulfilled) or Hidden(objective.numRequired) then
        return nil, false
      end
      table.insert(rows, objective)
    end
  end
  return rows
end

-- An item that binds when picked up, or is a quest item, cannot be sold at
-- the auction house. Nil while the game has not loaded the item.
local function CannotBeSold(itemID)
  local bind = select(14, C_Item.GetItemInfo(itemID))
  if bind == nil then
    return nil
  end
  return bind == Enum.ItemBind.OnAcquire or bind == Enum.ItemBind.Quest
end

local function Name(itemID)
  return C_Item.GetItemNameByID(itemID) or LibQuestieDB.Item.Get(itemID, "name") or ("item " .. itemID)
end

-- True for an item the game has been asked to load and has not answered
-- for, false for one it said it could not load, nil for one never asked for.
local askedToLoad = {}

-- Asks the game to load an item, once for each answer it gives. Its answer
-- is ITEM_DATA_LOAD_RESULT. Some clients have no way to ask.
local function AskToLoad(itemID)
  if askedToLoad[itemID] or not C_Item.RequestLoadItemDataByID then
    return
  end
  -- Noted first, because the game can answer before the call returns.
  askedToLoad[itemID] = true
  C_Item.RequestLoadItemDataByID(itemID)
end

-- True for an item the game was asked to load, so its answer matters here.
function ns.AskedToLoad(itemID)
  return askedToLoad[itemID] ~= nil
end

-- An item the game could not load is asked for again at the next look. It
-- stays one of the addon's own, so a later answer for it still matters.
ns.On("ITEM_DATA_LOAD_RESULT", function(itemID, loaded)
  if not loaded and askedToLoad[itemID] then
    askedToLoad[itemID] = false
  end
end)

local function NamedIn(row, name)
  local text = row.text
  return not Hidden(text) and type(text) == "string" and text:find(name, 1, true) ~= nil
end

-- The one free row whose text names the item. Nil when none does, or when
-- more than one does and the name alone cannot say which.
local function OnlyRowNaming(name, rows, taken)
  local only
  for _, row in ipairs(rows) do
    if not taken[row] and NamedIn(row, name) then
      if only then
        return nil
      end
      only = row
    end
  end
  return only
end

-- True when the row also names an item still without a row whose name
-- holds this one, as Heavy Wool Cloth holds Wool Cloth. The row is then
-- that item's, and giving it to the shorter name could hide a needed item.
local function NamesLonger(row, name, ids, rowOf)
  for index, itemID in ipairs(ids) do
    local other = Name(itemID)
    if not rowOf[index] and other ~= name and other:find(name, 1, true) and NamedIn(row, other) then
      return true
    end
  end
  return false
end

-- Gives each item the one free row that names it, and goes round again
-- while that settles anything, since a row taken can leave another item
-- with only one. True when a round settled something.
local function PairByName(ids, rows, rowOf, taken)
  local settled = false
  for index, itemID in ipairs(ids) do
    local name = Name(itemID)
    local row = not rowOf[index] and OnlyRowNaming(name, rows, taken)
    if row and not NamesLonger(row, name, ids, rowOf) then
      rowOf[index], taken[row], settled = row, true, true
    end
  end
  return settled
end

-- The quest log's row for each of QuestieDB's items. The two lists are not
-- known to be in the same order, so a row is matched by the item's name in
-- its text. What names cannot settle is matched in the order listed, but
-- only when there is a row for each item. Otherwise the order says nothing
-- of which row is whose, and an item no row names is left without one.
local function Pair(ids, rows)
  local rowOf, taken = {}, {}
  repeat
    local settled = PairByName(ids, rows, rowOf, taken)
  until not settled
  if #rows ~= #ids then
    return rowOf
  end
  local free = 1
  for index in ipairs(ids) do
    if not rowOf[index] then
      while taken[rows[free]] do
        free = free + 1
      end
      rowOf[index], taken[rows[free]] = rows[free], true
    end
  end
  return rowOf
end

local function Need(questID, itemID, row)
  local price, days = ns.Seen(itemID)
  local wanted
  if row and type(row.numRequired) == "number" and type(row.numFulfilled) == "number" then
    wanted = math.max(row.numRequired - row.numFulfilled, 0)
  end
  return { questID = questID, itemID = itemID, name = Name(itemID), wanted = wanted, price = price, days = days }
end

-- The items one quest still asks for that could be bought. Each has the
-- item's number and name, how many are still needed when the quest log says,
-- and the price and age Auctionator has for it, if any. The second value is
-- false while the quest log or the game's item data is not ready, and the
-- list may then be short of items it will hold later.
function ns.QuestNeeds(questID)
  local ids = ItemsAskedFor(questID)
  if #ids == 0 then
    return {}, true
  end
  local progress, loading = Progress(questID)
  -- Until its rows are there nothing says which items are finished, so a
  -- quest still loading is left out. The quest log says when it has changed.
  if loading then
    return {}, false
  end
  local rowOf = progress and Pair(ids, progress) or {}
  local needs, ready = {}, true
  for index, itemID in ipairs(ids) do
    local row = rowOf[index]
    if not (row and row.finished == true) then
      local cannotBeSold = CannotBeSold(itemID)
      if cannotBeSold == nil then
        -- Not loaded, so it may be one that cannot be sold. Left out for now.
        ready = false
        AskToLoad(itemID)
      elseif not cannotBeSold then
        table.insert(needs, Need(questID, itemID, row))
      end
    end
  end
  return needs, ready
end

-- Every quest in the log that still asks for an item that could be bought,
-- in the log's order: its number, its title and those items. The second
-- value is false while any quest or item was still loading, and the list
-- may then be short of quests or items it will hold later.
function ns.Needs()
  local quests, seen, whole = {}, {}, true
  for index = 1, C_QuestLog.GetNumQuestLogEntries() do
    local info = C_QuestLog.GetInfo(index)
    if Readable(info) and not Hidden(info.isHeader) and not info.isHeader and not Hidden(info.questID)
      and type(info.questID) == "number" and not seen[info.questID] then
      seen[info.questID] = true
      local needs, ready = ns.QuestNeeds(info.questID)
      whole = whole and ready
      if #needs > 0 then
        local title = not Hidden(info.title) and info.title or ("quest " .. info.questID)
        table.insert(quests, { questID = info.questID, title = title, needs = needs })
      end
    end
  end
  return quests, whole
end
