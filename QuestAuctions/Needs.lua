-- Works out which items the quests in the log still ask for. The item
-- numbers come from QuestieDB, how many are still needed from the game's
-- quest log, and the price from Auctionator.

local _, ns = ...

-- Text and numbers the game will not let an addon read.
local function Hidden(value)
  return issecretvalue ~= nil and issecretvalue(value)
end

-- The item objectives QuestieDB lists for a quest, as item numbers in the
-- order they are listed. Empty for a quest it does not know.
local function ItemsAskedFor(questID)
  local objectives = LibQuestieDB.Quest.Get(questID, "objectives")
  local ids = {}
  for _, objective in ipairs(type(objectives) == "table" and objectives[3] or {}) do
    if type(objective) == "table" and type(objective[1]) == "number" then
      table.insert(ids, objective[1])
    end
  end
  return ids
end

-- The quest log's own item objectives, in its order. Nil when any of them
-- cannot be read.
local function Progress(questID)
  local rows = {}
  for _, objective in ipairs(C_QuestLog.GetQuestObjectives(questID) or {}) do
    if Hidden(objective) or Hidden(objective.type) then
      return nil
    end
    if objective.type == "item" then
      if Hidden(objective.finished) or Hidden(objective.numFulfilled) or Hidden(objective.numRequired) then
        return nil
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

-- The items one quest still asks for that could be bought. Each has the
-- item's number and name, how many are still needed when the quest log says,
-- and the price and age Auctionator has for it, if any.
function ns.QuestNeeds(questID)
  local ids = ItemsAskedFor(questID)
  local progress = Progress(questID)
  -- The two lists are matched by position, which only holds when they are
  -- the same length. Otherwise how many are needed is left unknown.
  local matched = progress ~= nil and #progress == #ids
  local needs = {}
  for index, itemID in ipairs(ids) do
    local row = matched and progress[index] or nil
    local finished = row ~= nil and row.finished == true
    if not finished and not CannotBeSold(itemID) then
      local price, days = ns.Seen(itemID)
      local wanted
      if row and type(row.numRequired) == "number" and type(row.numFulfilled) == "number" then
        wanted = math.max(row.numRequired - row.numFulfilled, 0)
      end
      table.insert(needs, {
        questID = questID, itemID = itemID, name = Name(itemID), wanted = wanted, price = price, days = days,
      })
    end
  end
  return needs
end

-- Every quest in the log that still asks for an item that could be bought,
-- in the log's order: its number, its title and those items.
function ns.Needs()
  local quests, seen = {}, {}
  for index = 1, C_QuestLog.GetNumQuestLogEntries() do
    local info = C_QuestLog.GetInfo(index)
    if type(info) == "table" and not Hidden(info.isHeader) and not info.isHeader and not Hidden(info.questID)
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
