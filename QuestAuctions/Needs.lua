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

-- The number of the quest a quest log entry is for. Nil for a heading and
-- for an entry that cannot be read.
local function QuestOf(info)
  if not Readable(info) or Hidden(info.isHeader) or info.isHeader then
    return nil
  end
  local questID = info.questID
  if Hidden(questID) or type(questID) ~= "number" then
    return nil
  end
  return questID
end

-- True when the quest log holds the quest.
local function InLog(questID)
  for index = 1, C_QuestLog.GetNumQuestLogEntries() do
    if QuestOf(C_QuestLog.GetInfo(index)) == questID then
      return true
    end
  end
  return false
end

-- For each quest the log holds that was seen without its rows: when the
-- wait for them began, on the game's clock, in seconds.
local unfilled = {}
-- Some quests never get their rows. This long after the wait for one began
-- it is taken as it is, so that it is not waited for without end. Time is
-- counted and not looks, since looks can come many in a moment or none for
-- minutes.
local ROWS_WAIT = 2

-- Notes a look that found a quest without its rows, and says whether the
-- quest is still waited for. A quest the log does not hold yet has only
-- just been accepted, so its wait has not begun. Once the wait is over the
-- quest stays settled however long it goes unlooked at: rows that have not
-- come by then are not coming. The note is forgotten by a look that finds
-- every row with its kind, by the quest leaving the log, and by the quest
-- being accepted again.
local function WaitingForRows(questID, inLog)
  if not inLog then
    unfilled[questID] = nil
    return true
  end
  local now = GetTime()
  unfilled[questID] = unfilled[questID] or now
  return now - unfilled[questID] < ROWS_WAIT
end

-- A quest that has left the log is waited for afresh if it comes back.
-- Given the quests the log holds now, by number.
local function ForgetGone(held)
  for questID in pairs(unfilled) do
    if not held[questID] then
      unfilled[questID] = nil
    end
  end
end

-- A quest dropped and taken again can be back before anything looked at the
-- log without it, so accepting one starts its wait afresh too. Some clients
-- send the quest's place in the log before its number, so the number is the
-- last one given.
ns.On("QUEST_ACCEPTED", function(first, second)
  local questID = second or first
  if not Hidden(questID) and type(questID) == "number" then
    unfilled[questID] = nil
  end
end)

-- The item rows among the rows the quest log gave for a quest, in its
-- order. Nil when they cannot be used, and then true while the log is still
-- filling them in, false when the game will not let them be read at all.
-- Once the wait is over, a row still being filled in is passed over.
local function ItemRows(objectives, waitOver)
  if not Hidden(objectives) and (objectives == nil or (Readable(objectives) and #objectives == 0)) then
    -- A quest that asks for items has rows, so a log with none is not done.
    return nil, true
  end
  if not Readable(objectives) then
    return nil, false
  end
  local rows = {}
  for _, objective in ipairs(objectives) do
    if not Readable(objective) or Hidden(objective.type) then
      return nil, false
    elseif objective.type == nil and Hidden(objective.text) then
      -- Hidden words stay hidden, so they cannot say the row is on its way.
      return nil, false
    elseif not waitOver and objective.type == nil and type(objective.text) == "string" and objective.text ~= "" then
      -- A row with words but no type is still being filled in. Some quests
      -- keep a row with no words and no type for good, and that one is
      -- passed over, as Questie does. So is one with no text at all.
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

-- The quest log's own item objectives, in its order. Nil when they cannot
-- be used, and then true while the log is still filling them in, false when
-- the game will not let them be read at all or it gave none and the wait
-- for them is over. No rows and a row not yet filled in share the one wait.
-- When it is over, the rows that have their type are the ones used.
local function Progress(questID, inLog)
  local objectives = C_QuestLog.GetQuestObjectives(questID)
  local rows, filling = ItemRows(objectives)
  if not filling then
    unfilled[questID] = nil
    return rows, false
  end
  if WaitingForRows(questID, inLog) then
    return nil, true
  end
  return ItemRows(objectives, true), false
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

-- A name with nothing in it is no name. An empty one would be found in
-- every row's text.
local function NotEmpty(name)
  return name ~= "" and name or nil
end

local function Name(itemID)
  return NotEmpty(C_Item.GetItemNameByID(itemID)) or NotEmpty(LibQuestieDB.Item.Get(itemID, "name"))
    or ("item " .. itemID)
end

-- For an item the list waits on the game for and has had no answer for,
-- when it was first waited for, on the game's clock, in seconds. False for
-- one taken as one the game cannot load, nil for any other.
local askedToLoad = {}
local answerListeners = {}
-- The game may never answer, and some clients have no way to ask. This long
-- after an item was first waited for it is taken as one the game cannot
-- load, so that it is not waited for without end.
local LOAD_WAIT = 5

-- Asks the game to load an item, once until it answers. Its answer is
-- ITEM_DATA_LOAD_RESULT. Some clients have no way to ask and never answer,
-- and there only the clock ends the wait.
local function AskToLoad(itemID)
  if askedToLoad[itemID] then
    return
  end
  -- Noted first, because the game can answer before the call returns.
  askedToLoad[itemID] = GetTime()
  if C_Item.RequestLoadItemDataByID then
    C_Item.RequestLoadItemDataByID(itemID)
  end
end

-- True while an item the game has not loaded is still waited for. One whose
-- wait is over is noted as one the game cannot load.
local function WaitingToLoad(itemID)
  local since = askedToLoad[itemID]
  if since and GetTime() - since >= LOAD_WAIT then
    askedToLoad[itemID] = false
  end
  return askedToLoad[itemID] ~= false
end

-- True for an item whose data coming in can change the list: one waited
-- for, or one taken as one the game cannot load that loads after all.
function ns.Awaited(itemID)
  return askedToLoad[itemID] ~= nil
end

-- Calls fn each time the game answers for an item asked for here.
function ns.OnItemAnswered(fn)
  table.insert(answerListeners, fn)
end

-- The game sends this for every item anything loads, so only the ones asked
-- for here are acted on. An item it loaded can be asked for again, should
-- the game forget it. One it cannot load is no longer waited for, and stays
-- noted so that a later answer for it still matters.
ns.On("ITEM_DATA_LOAD_RESULT", function(itemID, loaded)
  if askedToLoad[itemID] == nil then
    return
  end
  if loaded then
    askedToLoad[itemID] = nil
  else
    askedToLoad[itemID] = false
  end
  for _, fn in ipairs(answerListeners) do
    ns.Guarded(fn)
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

-- The items one quest still asks for that could be bought, and false while
-- the quest log or the game's item data is not ready. Whether the quest log
-- holds the quest is given, since the wait for its rows does not begin
-- until it does.
local function NeedsOf(questID, inLog)
  local ids = ItemsAskedFor(questID)
  if #ids == 0 then
    return {}, true
  end
  local progress, loading = Progress(questID, inLog)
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
      if cannotBeSold == nil and WaitingToLoad(itemID) then
        -- Not loaded, so it may be one that cannot be sold. Left out for now.
        ready = false
        AskToLoad(itemID)
      elseif not cannotBeSold then
        -- An item the game says it cannot load, or gave no answer for in
        -- time, is listed as well, since nothing says whether it binds.
        table.insert(needs, Need(questID, itemID, row))
      end
    end
  end
  return needs, ready
end

-- The items one quest still asks for that could be bought. Each has the
-- item's number and name, how many are still needed when the quest log says,
-- and the price and age Auctionator has for it, if any. The second value is
-- false while the quest log or the game's item data is not ready, and the
-- list may then be short of items it will hold later.
function ns.QuestNeeds(questID)
  return NeedsOf(questID, InLog(questID))
end

-- Every quest in the log that still asks for an item that could be bought,
-- in the log's order: its number, its title and those items. The second
-- value is false while any quest or item was still loading, and the list
-- may then be short of quests or items it will hold later.
function ns.Needs()
  local quests, seen, whole = {}, {}, true
  for index = 1, C_QuestLog.GetNumQuestLogEntries() do
    local info = C_QuestLog.GetInfo(index)
    local questID = QuestOf(info)
    if questID and not seen[questID] then
      seen[questID] = true
      local needs, ready = NeedsOf(questID, true)
      whole = whole and ready
      if #needs > 0 then
        local title = not Hidden(info.title) and info.title or ("quest " .. questID)
        table.insert(quests, { questID = questID, title = title, needs = needs })
      end
    end
  end
  ForgetGone(seen)
  return quests, whole
end
