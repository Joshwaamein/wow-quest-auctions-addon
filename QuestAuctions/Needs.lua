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
-- order they are listed. Nil for a quest it does not know.
local function ReadItemsAskedFor(questID)
  local objectives = LibQuestieDB.Quest.Get(questID, "objectives")
  if type(objectives) ~= "table" then
    return nil
  end
  local ids = {}
  for _, objective in ipairs(objectives[3] or {}) do
    if type(objective) == "table" and type(objective[1]) == "number" then
      table.insert(ids, objective[1])
    end
  end
  return ids
end

local askedFor = {}

-- What QuestieDB says of a quest it knows does not change while the game
-- runs, so it is kept, and the quest is worked out once however often the
-- list is drawn. Empty for a quest it does not know, which is asked again.
local function ItemsAskedFor(questID)
  askedFor[questID] = askedFor[questID] or ReadItemsAskedFor(questID)
  return askedFor[questID] or {}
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
  end
  local rows = {}
  for _, objective in ipairs(objectives) do
    if not Readable(objective) or Hidden(objective.type) then
      return nil, false
    elseif objective.type == nil and (Hidden(objective.text) or objective.text ~= "") then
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

local askedToLoad = {}

-- Asks the game to load an item, once. Its answer is ITEM_DATA_LOAD_RESULT.
local function AskToLoad(itemID)
  if askedToLoad[itemID] then
    return
  end
  -- Noted first, because the game can answer before the call returns.
  askedToLoad[itemID] = true
  C_Item.RequestLoadItemDataByID(itemID)
end

-- True for an item the game was asked to load, so its answer matters here.
function ns.AskedToLoad(itemID)
  return askedToLoad[itemID] == true
end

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

-- Gives each item the one free row that names it, and goes round again
-- while that settles anything, since a row taken can leave another item
-- with only one. True when a round settled something.
local function PairByName(ids, rows, rowOf, taken)
  local settled = false
  for index, itemID in ipairs(ids) do
    local row = not rowOf[index] and OnlyRowNaming(Name(itemID), rows, taken)
    if row then
      rowOf[index], taken[row], settled = row, true, true
    end
  end
  return settled
end

-- The quest log's row for each of QuestieDB's items. The two lists are not
-- known to be in the same order, so a row is matched by the item's name in
-- its text. What names cannot settle is matched in the order listed.
local function Pair(ids, rows)
  local rowOf, taken = {}, {}
  repeat
    local settled = PairByName(ids, rows, rowOf, taken)
  until not settled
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
  -- Without a row for each item nothing says which are finished, so a quest
  -- still loading is left out. The quest log says when it has changed.
  if loading or (progress and #progress ~= #ids) then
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
-- in the log's order: its number, its title and those items.
function ns.Needs()
  local quests, seen = {}, {}
  for index = 1, C_QuestLog.GetNumQuestLogEntries() do
    local info = C_QuestLog.GetInfo(index)
    if Readable(info) and not Hidden(info.isHeader) and not info.isHeader and not Hidden(info.questID)
      and type(info.questID) == "number" and not seen[info.questID] then
      seen[info.questID] = true
      local needs = ns.QuestNeeds(info.questID)
      if #needs > 0 then
        local title = not Hidden(info.title) and info.title or ("quest " .. info.questID)
        table.insert(quests, { questID = info.questID, title = title, needs = needs })
      end
    end
  end
  return quests
end
