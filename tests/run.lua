-- Runs the addon against a stand-in for the game client.
-- From the project root: lua5.1 tests/run.lua

local ADDON = "QuestAuctions"

local printed, ns, frames, timers, reported, now
local log, progress, looked, asked, items, prices, ages, searched, priceListeners, requested, lookups
local failures = 0

print = function(text) table.insert(printed, text) end

local function check(name, ok)
  if not ok then
    failures = failures + 1
  end
  io.write(ok and "ok    " or "FAIL  ", name, "\n")
end

-- The game's error handler. What it is given is kept for the checks to read.
function geterrorhandler() return function(problem) table.insert(reported, problem) end end

-- The game runs an addon's scripts, slash commands and timers itself. An
-- error in one goes to the error handler and stops nothing else.
local function run(fn, ...)
  local ok, problem = pcall(fn, ...)
  if not ok then
    geterrorhandler()(problem)
  end
end

-- Errors no check asked about. A scene's are moved here when it ends, so
-- loading the next scene cannot throw them away, and the run fails on them.
local unseen = {}
local function end_scene()
  for _, problem in ipairs(reported or {}) do
    table.insert(unseen, tostring(problem))
  end
  reported = {}
end

-- True when nothing has gone to the error handler in this scene.
local function quiet() return #reported == 0 end

-- True when the error handler was given just this many errors. A check
-- that expects them has then seen them, so they do not fail the run.
local function failed(count)
  local seen = #reported
  reported = {}
  return seen == count
end

-- Frames and the text on them. Each kind of widget has only the calls that
-- kind has in the game, so a call made on the wrong kind fails as it would
-- there, and so does a misspelt one. Calls that only change how a widget
-- looks check what they are given and do nothing more.
local named
local POINTS = {
  TOPLEFT = true, TOP = true, TOPRIGHT = true, LEFT = true, CENTER = true, RIGHT = true,
  BOTTOMLEFT = true, BOTTOM = true, BOTTOMRIGHT = true,
}
local STRATA = { BACKGROUND = true, LOW = true, MEDIUM = true, HIGH = true, DIALOG = true }

local function extend(parent)
  local kind = {}
  for name, method in pairs(parent) do
    kind[name] = method
  end
  return kind
end
local function new_widget(methods, kind)
  return setmetatable({ kind = kind, events = {}, scripts = {}, shown = true }, { __index = methods })
end

-- What every widget has: a place, a size, and being shown or hidden.
local Region = {}
function Region.SetSize(_, width, height)
  assert(type(width) == "number" and type(height) == "number", "SetSize takes a width and a height")
end
function Region.SetPoint(_, point)
  assert(POINTS[point], "SetPoint takes the name of a corner, side or the centre")
end
function Region:IsShown() return self.shown end
-- A new widget starts shown, and only a hidden frame is told it has been shown.
function Region:SetShown(shown)
  local was = self.shown
  self.shown = shown and true or false
  if self.shown and not was and self.scripts and self.scripts.OnShow then
    run(self.scripts.OnShow, self)
  end
end
function Region:Show() self:SetShown(true) end
function Region:Hide() self:SetShown(false) end

local function set_text(self, text)
  assert(text == nil or type(text) == "string" or type(text) == "number", "SetText takes text")
  self.text = text
end
local function get_text(self) return self.text end

-- Text on a frame. It has no scripts and hears no events.
local FontString = extend(Region)
FontString.SetText, FontString.GetText = set_text, get_text
function FontString.SetJustifyH(_, side) assert(side == "LEFT" or side == "CENTER" or side == "RIGHT") end
function FontString.SetWordWrap(_, wrap) assert(type(wrap) == "boolean", "SetWordWrap takes true or false") end

-- The events this addon is known to use. The game raises an error for a
-- name that is not one of its events, and so does this for any other name.
local EVENTS = {
  ADDON_LOADED = true, PLAYER_LOGIN = true, QUEST_ACCEPTED = true, QUEST_LOG_UPDATE = true,
  ITEM_DATA_LOAD_RESULT = true, GET_ITEM_INFO_RECEIVED = true,
}
-- The scripts each kind of frame can be given.
local SCRIPTS = {
  Frame = {}, Button = { OnClick = true }, ScrollFrame = { OnVerticalScroll = true },
  Slider = { OnValueChanged = true },
}
for _, known in pairs(SCRIPTS) do
  for _, script in ipairs({ "OnEvent", "OnShow", "OnHide", "OnDragStart", "OnDragStop" }) do
    known[script] = true
  end
end

local Frame = extend(Region)
function Frame:RegisterEvent(event)
  if not EVENTS[event] then
    error(("Attempt to register unknown event %q"):format(tostring(event)), 2)
  end
  self.events[event] = true
end
function Frame:UnregisterEvent(event) self.events[event] = nil end
function Frame:SetScript(script, fn)
  assert(SCRIPTS[self.kind][script], ("a %s has no %s script"):format(self.kind, tostring(script)))
  assert(fn == nil or type(fn) == "function", "SetScript takes a function or nil")
  self.scripts[script] = fn
end
function Frame.SetFrameStrata(_, strata) assert(STRATA[strata], "SetFrameStrata takes the name of a layer") end
for _, method in ipairs({ "SetClampedToScreen", "SetMovable", "EnableMouse" }) do
  Frame[method] = function(_, on) assert(type(on) == "boolean", method .. " takes true or false") end
end
function Frame.RegisterForDrag(_, button) assert(button == "LeftButton" or button == "RightButton") end
function Frame.StartMoving() end
function Frame.StopMovingOrSizing() end
function Frame:CreateFontString()
  self.strings = self.strings or {}
  local text = new_widget(FontString, "FontString")
  table.insert(self.strings, text)
  return text
end

local Button = extend(Frame)
Button.SetText, Button.GetText = set_text, get_text

-- The bar beside a scrolling list. It keeps its value inside its range and
-- tells its script when the value changes, as the game's does.
local Slider = extend(Frame)
function Slider:SetValue(value)
  assert(type(value) == "number", "SetValue takes a number")
  local kept = math.max(self.low, math.min(self.high, value))
  if kept ~= self.value then
    self.value = kept
    if self.scripts.OnValueChanged then
      run(self.scripts.OnValueChanged, self, kept)
    end
  end
end
function Slider:GetValue() return self.value end
function Slider:SetMinMaxValues(low, high)
  self.low, self.high = low, high
  self:SetValue(self.value)
end

local ScrollFrame = extend(Frame)
function ScrollFrame:SetVerticalScroll(value)
  if self.scripts.OnVerticalScroll then
    run(self.scripts.OnVerticalScroll, self, value)
  end
end

local KINDS = { Frame = Frame, Button = Button, ScrollFrame = ScrollFrame, Slider = Slider }
-- A frame made from one of the game's templates has the parts it gives.
function CreateFrame(kind, name, _, template)
  local made = new_widget(assert(KINDS[kind], "CreateFrame takes a kind of frame"), kind)
  table.insert(frames, made)
  if name then
    named[name] = made
  end
  if template == "BasicFrameTemplateWithInset" then
    made.TitleText = new_widget(FontString, "FontString")
  elseif template == "FauxScrollFrameTemplate" then
    -- Moving the bar scrolls the frame it belongs to.
    local bar = new_widget(Slider, "Slider")
    bar.value, bar.low, bar.high = 0, 0, 0
    bar.scripts.OnValueChanged = function(_, value) made:SetVerticalScroll(value) end
    made.ScrollBar = bar
  end
  return made
end
UIParent = {}

-- The game's scrolling list. How far down it is, in rows, is kept on the
-- scroll frame. The bar's range comes from the number of lines and the
-- height of a row, so a list that shrinks pulls the bar back, and the bar
-- moving runs the addon's own scroll script. How often the list is drawn
-- is counted.
function FauxScrollFrame_GetOffset(scroll) return scroll.offset or 0 end
function FauxScrollFrame_SetOffset(scroll, offset) scroll.offset = offset end
function FauxScrollFrame_Update(scroll, total, shown, rowHeight)
  assert(type(total) == "number" and type(shown) == "number" and type(rowHeight) == "number",
    "FauxScrollFrame_Update takes the lines, the rows on show and the height of a row")
  scroll.total, scroll.rowsShown, scroll.rowHeight = total, shown, rowHeight
  scroll.updates = (scroll.updates or 0) + 1
  if total > shown then
    scroll:Show()
    scroll.ScrollBar:SetMinMaxValues(0, (total - shown) * rowHeight)
  else
    scroll.ScrollBar:SetValue(0)
    scroll:Hide()
  end
end
function FauxScrollFrame_OnVerticalScroll(scroll, value, rowHeight, redraw)
  scroll.ScrollBar:SetValue(value)
  scroll.offset = math.floor(value / rowHeight + 0.5)
  if redraw then
    redraw(scroll)
  end
end

-- The client only delivers an event to a frame that registered for it.
local function fire(event, ...)
  for _, made in ipairs(frames) do
    if made.events[event] then
      run(made.scripts.OnEvent, made, event, ...)
    end
  end
end

-- Calls asked for after a delay. Each keeps the delay it was given and is
-- due that long after it was asked for. Only what is due runs as time
-- passes, the earliest first, and a call may ask for another.
C_Timer = {
  After = function(delay, fn)
    assert(type(delay) == "number" and type(fn) == "function", "C_Timer.After takes seconds and a function")
    table.insert(timers, { delay = delay, due = now + delay, fn = fn })
  end,
}
local function pass_time(seconds)
  local stop = now + seconds
  while true do
    local first
    for index, timer in ipairs(timers) do
      if timer.due <= stop and (not first or timer.due < timers[first].due) then
        first = index
      end
    end
    if not first then
      break
    end
    local timer = table.remove(timers, first)
    now = timer.due
    run(timer.fn)
  end
  now = stop
end
-- The game's clock, in seconds. It moves only as the checks pass time.
function GetTime() return now end

-- Hidden values: what the game will not let an addon read. Looking inside
-- one, doing sums with it, joining it to text or ordering it fails, as in
-- the game. What the game does when asked for the type of one is not known
-- here, so the stricter reading is used: that fails too unless the addon
-- first asked whether the value is hidden. Lua cannot make an equality or
-- truth test fail, so each value handed out is noted, and one the addon
-- never asked about counts against the check.
local hidden, handed, misused = setmetatable({}, { __mode = "k" }), {}, {}
local function misuse(what)
  table.insert(misused, what)
  error(what, 3)
end
local function secret()
  local value = newproxy(true)
  local meta = getmetatable(value)
  for _, event in ipairs({
    "__add", "__sub", "__mul", "__div", "__mod", "__pow", "__unm", "__concat", "__len", "__lt", "__le", "__index",
    "__newindex", "__call",
  }) do
    meta[event] = function() misuse("a hidden value was worked with or looked inside") end
  end
  hidden[value] = { asked = false }
  table.insert(handed, value)
  return value
end
local plain_type = type
function type(...)
  local state = hidden[(...)]
  if state and not state.asked then
    misuse("the type of a hidden value was read before asking whether it is hidden")
  end
  return plain_type(...)
end
function issecretvalue(value)
  local state = hidden[value]
  if state then
    state.asked = true
  end
  return state ~= nil
end

-- Hides the named fields of a quest log entry or row. Each read of one
-- gives a new hidden value, so every read has to be asked about.
local function hide(row, ...)
  local fields = {}
  for _, field in ipairs({ ... }) do
    fields[field], row[field] = true, nil
  end
  return setmetatable(row, { __index = function(_, field) return fields[field] and secret() or nil end })
end

-- True when the addon was handed a hidden value, asked about every one it
-- was handed, and worked with none of them.
local function hidden_respected()
  local ok = #handed > 0 and #misused == 0
  for _, value in ipairs(handed) do
    ok = ok and hidden[value].asked
  end
  handed, misused = {}, {}
  return ok
end

-- The quest log. An entry the game has nothing for yet is kept as false
-- and answered with nil. SECRET_TABLE stands for a table the game will not
-- let an addon look inside. How often each quest's rows are asked for is
-- counted.
local SECRET_TABLE = setmetatable({}, { __index = function() error("a hidden table was looked inside") end })
function issecrettable(value) return value == SECRET_TABLE end
C_QuestLog = {
  GetNumQuestLogEntries = function() return #log end,
  GetInfo = function(index) return log[index] or nil end,
  GetQuestObjectives = function(questID)
    looked[questID] = (looked[questID] or 0) + 1
    return progress[questID]
  end,
}

-- QuestieDB. A quest it knows always gives a table of objectives, with the
-- item objectives third. One it does not know gives nothing. How often each
-- quest is asked for is counted.
LibQuestieDB = {
  Quest = {
    Get = function(questID, key)
      assert(key == "objectives")
      lookups[questID] = (lookups[questID] or 0) + 1
      return asked[questID]
    end,
  },
  Item = {
    Get = function(itemID, key)
      assert(key == "name")
      return items[itemID] and items[itemID].dbName
    end,
  },
}

-- Items. The binding numbers are the client's. The real call returns
-- thirteen values before the binding, and nothing for an item not loaded.
-- The game sends GET_ITEM_INFO_RECEIVED when it has an item's data. The
-- checks send it.
Enum = { ItemBind = { None = 0, OnAcquire = 1, OnEquip = 2, OnUse = 3, Quest = 4 } }
C_Item = {
  GetItemInfo = function(itemID)
    local item = items[itemID]
    if item and item.loaded then
      return item.name, "link", 1, 1, 1, "", "", 20, "", 0, 0, 0, 0, item.bind
    end
  end,
  GetItemNameByID = function(itemID)
    local item = items[itemID]
    return item and item.loaded and item.name or nil
  end,
  -- The game answers later, with ITEM_DATA_LOAD_RESULT. The checks send it.
  RequestLoadItemDataByID = function(itemID) table.insert(requested, itemID) end,
}

-- Auctionator. These check what the real calls check, in the same order,
-- and raise an error with the same words when a check fails.
local function compose_error(callerID, message)
  error("Contact the maintainer of " .. callerID .. " to resolve this problem. Details: " .. message)
end
local function verify_id(callerID)
  if type(callerID) ~= "string" or callerID == "" then
    error("Invalid callerID. Use the name of your add-on.")
  end
end
local function verify_item(callerID, itemID, usage)
  verify_id(callerID)
  if type(itemID) ~= "number" then
    compose_error(callerID, usage)
  end
end
-- A copy of a list when everything in it is text. Nothing otherwise.
local function strings_only(list)
  if type(list) ~= "table" then
    return nil
  end
  local copy = {}
  for _, item in ipairs(list) do
    if type(item) ~= "string" then
      return nil
    end
    table.insert(copy, item)
  end
  return copy
end
local function on_show(frame) return frame ~= nil and frame:IsShown() end
local auctionator = { API = { v1 = {
  GetAuctionPriceByItemID = function(callerID, itemID)
    verify_item(callerID, itemID, "Usage Auctionator.API.v1.GetAuctionPriceByItemID(string, number)")
    return prices[itemID]
  end,
  GetAuctionAgeByItemID = function(callerID, itemID)
    verify_item(callerID, itemID, "Usage Auctionator.API.v1.GetAuctionAgeByItemID(string, number)")
    return ages[itemID]
  end,
  MultiSearchExact = function(callerID, terms)
    verify_id(callerID)
    local names = strings_only(terms)
    if not names then
      compose_error(callerID, "Usage Auctionator.API.v1.MultiSearch(string, string[])")
    end
    for _, name in ipairs(names) do
      if name:match('^%s*".*"%s*$') or name:match(";^") then
        compose_error(callerID, 'Search term contains ; or ^ or is wrapped in "')
      end
    end
    if not on_show(AuctionHouseFrame) and not on_show(AuctionFrame) then
      compose_error(callerID, "Auction house is not open")
    end
    searched = names
  end,
  RegisterForDBUpdate = function(callerID, fn)
    verify_id(callerID)
    if type(fn) ~= "function" then
      compose_error(callerID, "Usage Auctionator.API.v1.RegisterForDBUpdate(string, function)")
    end
    table.insert(priceListeners, fn)
  end,
} } }

-- An auction house window, on show or not.
local function auction_window(shown)
  local window = new_widget(Frame, "Frame")
  window.shown = shown
  return window
end

-- The .toc file: its ## lines by name, and the files it lists in order.
local toc = { files = {} }
for line in io.lines(ADDON .. "/" .. ADDON .. ".toc") do
  local key, value = line:match("^##%s*([%w%-]+)%s*:%s*(.-)%s*$")
  local file = line:match("^([%w_%.%-\\]+%.lua)%s*$")
  if key then
    toc[key] = value
  elseif file then
    table.insert(toc.files, file)
  end
end

-- The names in a ## line that lists several, such as the addons needed.
local function listed(value)
  local names = {}
  for name in (value or ""):gmatch("[^,%s]+") do
    names[name] = true
  end
  return names
end

-- The libraries for the minimap button. They are only there when a check
-- supplies stand-ins for them. The stand-ins keep what the addon hands them.
local libraries

-- The game loads the files named in the .toc, in that order, and gives the
-- addon back only the saved table the .toc names. The libraries in it are
-- not loaded here. Errors the scene before left unseen are kept first.
local function load_addon(saved)
  end_scene()
  QuestAuctionsDB, QuestAuctions_OnAddonCompartmentClick = nil, nil
  SLASH_QUESTAUCTIONS1, SLASH_QUESTAUCTIONS2, SlashCmdList = nil, nil, {}
  if toc.SavedVariables then
    _G[toc.SavedVariables] = saved
  end
  printed, ns, frames, timers, now = {}, {}, {}, {}, 0
  log, progress, looked, asked, items, prices, ages, searched = {}, {}, {}, {}, {}, {}, {}, nil
  named, priceListeners, UISpecialFrames = {}, {}, {}
  requested, lookups, handed, misused = {}, {}, {}, {}
  Auctionator, AuctionHouseFrame, AuctionFrame = auctionator, nil, nil
  local supplied = libraries
  LibStub = supplied and function(name) return supplied[name] end or nil
  for _, file in ipairs(toc.files) do
    if not file:find("\\", 1, true) then
      run(assert(loadfile(ADDON .. "/" .. file)), ADDON, ns)
    end
  end
  fire("ADDON_LOADED", ADDON)
end

-- What the player types after a slash command. The game runs it.
local function slash(message) run(SlashCmdList.QUESTAUCTIONS, message) end

-- True when a printed line contains text.
local function said(text)
  for _, line in ipairs(printed) do
    if line:find(text, 1, true) then
      return true
    end
  end
  return false
end

-- Calls into the addon as the game would, so that an error it raises is
-- kept for the checks and does not end the run. Gives back what it returns.
local function call(fn, ...)
  local results = { pcall(fn, ...) }
  if not results[1] then
    geterrorhandler()(results[2])
    return nil
  end
  return unpack(results, 2)
end

-- The table the .toc tells the game to save, as the addon left it. Empty
-- when the addon keeps nothing under that name.
local function stored()
  local kept = toc.SavedVariables and _G[toc.SavedVariables]
  return plain_type(kept) == "table" and kept or {}
end

-- One of the saved choices. Nil for one never made.
local function choice(name)
  local options = stored().options
  if plain_type(options) == "table" then
    return options[name]
  end
end

-- A log with one heading and three quests. The first asks for wool (4 of 10
-- held) and linen (done), the second for two items that cannot be sold, and
-- the third for no items at all.
local function scene(saved)
  load_addon(saved)
  log = {
    { isHeader = true, title = "Elwynn Forest" },
    { questID = 101, title = "Wool Would Be Great" },
    { questID = 102, title = "Bound Things" },
    { questID = 103, title = "Kill Wolves" },
    { questID = 101, title = "Wool Would Be Great" },
  }
  asked = {
    [101] = { nil, nil, { { 2592, nil, 0 }, { 2589, nil, 0 } } },
    [102] = { nil, nil, { { 900, nil, 0 }, { 901, nil, 0 } } },
    [103] = { { { 299, nil, 0 } } },
  }
  progress = {
    [101] = {
      { type = "monster", numRequired = 8, numFulfilled = 1, finished = false },
      { type = "item", numRequired = 10, numFulfilled = 4, finished = false },
      { type = "item", numRequired = 5, numFulfilled = 5, finished = true },
    },
    [102] = {
      { type = "item", numRequired = 1, numFulfilled = 0, finished = false },
      { type = "item", numRequired = 1, numFulfilled = 0, finished = false },
    },
    [103] = { { type = "monster", numRequired = 8, numFulfilled = 0, finished = false } },
  }
  items = {
    [2592] = { name = "Wool Cloth", loaded = true, bind = Enum.ItemBind.None, dbName = "Wool Cloth (database)" },
    [2589] = { name = "Linen Cloth", loaded = true, bind = Enum.ItemBind.None },
    [900] = { name = "Soulbound Thing", loaded = true, bind = Enum.ItemBind.OnAcquire },
    [901] = { name = "Quest Thing", loaded = true, bind = Enum.ItemBind.Quest },
  }
  prices, ages = { [2592] = 350, [900] = 5, [901] = 5 }, { [2592] = 0 }
end

-- The first item of the first quest listed, or an empty table.
local function first_need()
  local quests = call(ns.Needs) or {}
  return quests[1] and quests[1].needs[1] or {}
end

-- One item in the addon's words. Empty when the addon fails to say.
local function describe(item) return call(ns.Describe, item) or "" end

-- First load and the list
load_addon(nil)
check("first load starts with no choices made",
  plain_type(stored().options) == "table" and next(stored().options) == nil and quiet())
check("the slash commands are /qa and /questauctions",
  SLASH_QUESTAUCTIONS1 == "/qa" and SLASH_QUESTAUCTIONS2 == "/questauctions")
slash("list")
check("an empty quest log says there is nothing to buy",
  #printed == 1 and said("QuestAuctions: No quest in your log asks for an item that can be bought.") and quiet())
printed = {}
slash("search")
check("/qa search with nothing to buy says so and searches for nothing",
  #printed == 1 and said("No quest in your log asks for an item") and searched == nil and quiet())

scene(nil)
local quests = call(ns.Needs) or {}
local need = quests[1] and quests[1].needs[1] or {}
check("only the quest with an item that can be bought is listed, once",
  #quests == 1 and quests[1].questID == 101 and quests[1].title == "Wool Would Be Great")
check("a finished objective is left out and the other says how many are still needed",
  #quests == 1 and #quests[1].needs == 1 and need.itemID == 2592 and need.name == "Wool Cloth" and need.wanted == 6)
check("the price and age come from Auctionator", need.price == 350 and need.days == 0)
slash("list")
check("/qa list names the quest and the item with its price",
  #printed == 2 and said("QuestAuctions: Wool Would Be Great")
    and said("  6x Wool Cloth: seen at 0g 3s 50c each, today"))
check("items that bind when picked up or are quest items are never listed",
  not said("Soulbound Thing") and not said("Quest Thing") and quiet())

-- How old a price is, and no price at all
ages[2592] = 1
check("a price seen yesterday says so", describe(first_need()):find("1 day ago", 1, true) ~= nil)
ages[2592] = 5
check("an older price gives its days", describe(first_need()):find("5 days ago", 1, true) ~= nil)
ages[2592] = nil
check("a price with no day kept says some time ago",
  describe(first_need()):find("some time ago", 1, true) ~= nil)
prices[2592] = nil
check("an item Auctionator has never seen says so",
  describe(first_need()) == "6x Wool Cloth: not seen on the auction house" and quiet())
prices[2592] = 12345
check("a price is given in gold, silver and copper",
  describe(first_need()):find("seen at 1g 23s 45c each", 1, true) ~= nil)

-- Auctionator gone, or there with less than the addon uses. The price is
-- still in Auctionator's record, so only the addon's own care leaves it out.
for _, case in ipairs({
  { "without Auctionator", nil },
  { "with an Auctionator that has no API", {} },
  { "with an Auctionator whose API has no version 1", { API = {} } },
}) do
  scene(nil)
  fire("PLAYER_LOGIN")
  local before = first_need()
  Auctionator = case[2]
  local without = first_need()
  check(case[1] .. " the item is still listed, with the price it had left out",
    before.price == 350 and without.itemID == 2592 and without.wanted == 6 and without.price == nil
      and without.days == nil and quiet())
  AuctionHouseFrame = auction_window(true)
  slash("search")
  check(case[1] .. " /qa search says the search is not there",
    #printed == 1 and said("Auctionator's search is not there.") and searched == nil and quiet())
  fire("PLAYER_LOGIN")
  check(case[1] .. " logging in fails nothing", #priceListeners == 1 and quiet())
end

-- What the game or QuestieDB cannot say
scene(nil)
items[900].loaded = false
quests = call(ns.Needs) or {}
check("an item the game has not loaded is left out, as it may be one that cannot be sold",
  #quests == 1 and quests[1].questID == 101 and quiet())
scene(nil)
items[2592].loaded = false
local unloaded, unloadedReady = call(ns.QuestNeeds, 101)
check("the quest is then not ready, and the game is asked to load the item",
  unloaded ~= nil and #unloaded == 0 and unloadedReady == false and #requested == 1 and requested[1] == 2592)
call(ns.QuestNeeds, 101)
check("the game is asked for an item only once", #requested == 1 and quiet())
fire("ITEM_DATA_LOAD_RESULT", 2592, false)
unloaded, unloadedReady = call(ns.QuestNeeds, 101)
check("an item the game says it cannot load is listed under QuestieDB's name, and is no longer waited for",
  unloaded ~= nil and #unloaded == 1 and unloaded[1].itemID == 2592 and unloaded[1].name == "Wool Cloth (database)"
    and unloaded[1].wanted == 6 and unloadedReady == true)
check("and it is not asked for again", #requested == 1 and quiet())
scene(nil)
items[900].loaded = false
call(ns.QuestNeeds, 102)
fire("ITEM_DATA_LOAD_RESULT", 900, false)
unloaded, unloadedReady = call(ns.QuestNeeds, 102)
check("it is listed without knowing whether it binds, by its number when nothing names it",
  unloaded ~= nil and #unloaded == 1 and unloaded[1].itemID == 900 and unloaded[1].name == "item 900"
    and unloadedReady == true)
items[900].loaded = true
unloaded, unloadedReady = call(ns.QuestNeeds, 102)
check("if the game loads it after all, it is left out as one that cannot be sold",
  unloaded ~= nil and #unloaded == 0 and unloadedReady == true and quiet())
scene(nil)
items[2592].loaded = false
call(ns.QuestNeeds, 101)
items[2592].loaded = true
fire("ITEM_DATA_LOAD_RESULT", 2592, true)
items[2592].loaded = false
call(ns.QuestNeeds, 101)
check("an item the game loaded and then forgot is asked for again", #requested == 2 and requested[2] == 2592)
call(ns.QuestNeeds, 101)
check("and then only once until the game answers", #requested == 2 and quiet())
scene(nil)
items[2592].loaded = false
local realRequest = C_Item.RequestLoadItemDataByID
C_Item.RequestLoadItemDataByID = nil
unloaded, unloadedReady = call(ns.QuestNeeds, 101)
C_Item.RequestLoadItemDataByID = realRequest
check("a client that cannot be asked to load an item fails nothing, and the quest is not ready",
  unloaded ~= nil and #unloaded == 0 and unloadedReady == false and quiet())

-- An item the game never answers for. It is waited for until five seconds
-- after it was first waited for, and then taken as one the game cannot load.
scene(nil)
items[900].loaded = false
call(ns.QuestNeeds, 102)
pass_time(4.5)
unloaded, unloadedReady = call(ns.QuestNeeds, 102)
check("an item the game has not answered for is still waited for four and a half seconds on",
  unloaded ~= nil and #unloaded == 0 and unloadedReady == false)
pass_time(0.5)
unloaded, unloadedReady = call(ns.QuestNeeds, 102)
check("five seconds after it was first waited for it is listed without knowing whether it binds, and not waited for",
  unloaded ~= nil and #unloaded == 1 and unloaded[1].itemID == 900 and unloaded[1].name == "item 900"
    and unloadedReady == true and #requested == 1 and quiet())
items[900].loaded = true
unloaded, unloadedReady = call(ns.QuestNeeds, 102)
check("if the game loads it after that, it is left out as one that cannot be sold",
  unloaded ~= nil and #unloaded == 0 and unloadedReady == true and quiet())
scene(nil)
items[2592].loaded = false
C_Item.RequestLoadItemDataByID = nil
call(ns.QuestNeeds, 101)
pass_time(5)
unloaded, unloadedReady = call(ns.QuestNeeds, 101)
C_Item.RequestLoadItemDataByID = realRequest
check("on a client that cannot be asked to load an item the wait ends after the same five seconds",
  unloaded ~= nil and #unloaded == 1 and unloaded[1].itemID == 2592 and unloaded[1].wanted == 6
    and unloadedReady == true and quiet())

-- Rows that are all there, each with its type, but not as many as QuestieDB
-- has items. That never changes, so the quest is listed from what the names
-- can pair, whatever the order.
scene(nil)
asked[101] = { nil, nil, { { 2592, nil, 0 } } }
progress[101] = {
  { type = "item", text = "Linen Cloth: 5/5", numRequired = 5, numFulfilled = 5, finished = true },
  { type = "item", text = "Wool Cloth: 4/10", numRequired = 10, numFulfilled = 4, finished = false },
}
local differing, differingReady = call(ns.QuestNeeds, 101)
check("with more item rows than QuestieDB has items, an item takes the row that names it",
  differing ~= nil and #differing == 1 and differing[1].itemID == 2592 and differing[1].wanted == 6
    and differingReady == true and quiet())
scene(nil)
progress[101] = { { type = "item", text = "Linen Cloth: 5/5", numRequired = 5, numFulfilled = 5, finished = true } }
differing, differingReady = call(ns.QuestNeeds, 101)
check("with fewer, an item whose row is finished is left out and one no row names is listed with no count",
  differing ~= nil and #differing == 1 and differing[1].itemID == 2592 and differing[1].wanted == nil
    and differingReady == true and quiet())
scene(nil)
items[2589].name = "Heavy Wool Cloth"
progress[101] = {
  { type = "item", text = "Heavy Wool Cloth: 5/5", numRequired = 5, numFulfilled = 5, finished = true },
}
differing = call(ns.QuestNeeds, 101)
check("a row is not given to an item whose name is only part of a longer item name the row holds",
  differing ~= nil and #differing == 1 and differing[1].itemID == 2592 and differing[1].wanted == nil and quiet())
scene(nil)
table.remove(progress[101])
differing, differingReady = call(ns.QuestNeeds, 101)
check("rows that name no item are paired with none, and each item is listed with no count",
  differing ~= nil and #differing == 2 and differing[1].wanted == nil and differing[2].wanted == nil
    and differingReady == true and #(call(ns.Needs) or {}) == 1 and quiet())
progress[101] = { progress[101][1] }
differing, differingReady = call(ns.QuestNeeds, 101)
check("so is each item of a quest whose rows are all for other things",
  differing ~= nil and #differing == 2 and differing[1].wanted == nil and differing[2].wanted == nil
    and differingReady == true and quiet())

-- The quest log while the game is still loading it
scene(nil)
log[2] = false
quests = call(ns.Needs) or {}
check("a quest log entry the game has nothing for yet is passed over, and the rest are listed",
  #quests == 1 and quests[1].questID == 101 and quiet())
scene(nil)
progress[101] = nil
local early, earlyReady = call(ns.QuestNeeds, 101)
check("a quest whose rows the quest log does not have yet is not listed, and is not ready",
  early ~= nil and #early == 0 and earlyReady == false and #(call(ns.Needs) or { 1 }) == 0 and quiet())
scene(nil)
progress[101] = {}
early, earlyReady = call(ns.QuestNeeds, 101)
check("nor is one the quest log gives no rows for", early ~= nil and #early == 0 and earlyReady == false and quiet())
progress[101] = { { text = "Wool Cloth: 4/10", finished = false }, { text = "Linen Cloth: 5/5", finished = true } }
early, earlyReady = call(ns.QuestNeeds, 101)
check("nor one whose rows have no type yet", early ~= nil and #early == 0 and earlyReady == false and quiet())
progress[101] = {
  { type = "item", numRequired = 10, numFulfilled = 4, finished = false },
  { text = "Linen Cloth: 5/5", finished = true },
}
early, earlyReady = call(ns.QuestNeeds, 101)
check("nor one with a single row that has no type yet",
  early ~= nil and #early == 0 and earlyReady == false and quiet())
progress[101][2].text = nil
early, earlyReady = call(ns.QuestNeeds, 101)
check("a row with no type and no text at all is passed over, and the quest is not waited for",
  early ~= nil and #early == 2 and early[1].wanted == nil and early[2].wanted == nil and earlyReady == true
    and quiet())
progress[101][2].text = 0
early, earlyReady = call(ns.QuestNeeds, 101)
check("so is a row with no type whose text is not words",
  early ~= nil and #early == 2 and earlyReady == true and quiet())
progress[101] = {
  { type = "item", numRequired = 10, numFulfilled = 4, finished = false },
  { type = "item", numRequired = 5, numFulfilled = 5, finished = true },
  { text = "Linen Cloth: 5/5", finished = true },
}
early, earlyReady = call(ns.QuestNeeds, 101)
check("nor one with a row still being filled in beside a complete row for each item",
  early ~= nil and #early == 0 and earlyReady == false and quiet())
progress[101] = { { type = "item", numRequired = 10, numFulfilled = 4, finished = false }, { finished = true } }
progress[101][2].type = "item"
local late, lateReady = call(ns.QuestNeeds, 101)
check("it is listed once its rows are complete",
  late ~= nil and #late == 1 and late[1].wanted == 6 and lateReady == true)
table.insert(progress[101], 1, { text = "", finished = false })
late, lateReady = call(ns.QuestNeeds, 101)
check("a row with no text and no type, which some quests keep for good, is passed over",
  late ~= nil and #late == 1 and late[1].wanted == 6 and lateReady == true and quiet())
scene(nil)
progress[101][2].numRequired = nil
late, lateReady = call(ns.QuestNeeds, 101)
check("a row that does not say how many are required leaves the count out",
  late ~= nil and #late == 1 and late[1].itemID == 2592 and late[1].wanted == nil and lateReady == true
    and describe(late[1]) == "Wool Cloth: seen at 0g 3s 50c each, today" and quiet())
progress[101][2].numRequired, progress[101][2].numFulfilled = 10, 12
late = call(ns.QuestNeeds, 101)
check("holding more than the quest asks for never gives a count below nothing",
  late ~= nil and #late == 1 and late[1].wanted == 0 and quiet())

-- A quest the log never gives rows for. It is waited for until two seconds
-- after it was first seen so and then taken as it is, so the list stops
-- saying it is loading. How often it is looked at in that time changes nothing.
do
  local function look()
    local found, complete = call(ns.Needs)
    return found or {}, complete
  end
  -- True when quest 101 is listed with both its items and no count, and
  -- nothing is still loading.
  local function settled(found, complete)
    return #found == 1 and found[1].questID == 101 and #found[1].needs == 2 and found[1].needs[1].wanted == nil
      and found[1].needs[2].wanted == nil and complete == true
  end
  -- Looks three times, a second apart, which sees the two second wait
  -- through. Gives what the last look found.
  local function watch()
    look()
    pass_time(1)
    look()
    pass_time(1)
    return look()
  end
  scene(nil)
  local rows = progress[101]
  progress[101] = nil
  local first, firstComplete = look()
  progress[101] = {}
  local second, secondComplete = look()
  check("a quest in the log with no rows is left out and waited for",
    #first == 0 and firstComplete == false and #second == 0 and secondComplete == false)
  local third, thirdComplete = look()
  check("a third look in the same moment does not end the wait", #third == 0 and thirdComplete == false)
  pass_time(1.5)
  local near, nearComplete = look()
  check("nor does a look a second and a half after it was first seen so", #near == 0 and nearComplete == false)
  pass_time(0.5)
  check("two seconds after it was first seen so its items are listed with no count, and nothing is still loading",
    settled(look()))
  progress[101] = rows
  local counted = look()
  check("when its rows come after all they are used",
    #counted == 1 and #counted[1].needs == 1 and counted[1].needs[1].wanted == 6)
  progress[101] = nil
  local after, afterComplete = look()
  check("and a look that found rows starts the wait again",
    #after == 0 and afterComplete == false and quiet())

  scene(nil)
  progress[101] = nil
  look()
  pass_time(2)
  check("a second look is enough when two seconds lie between the two", settled(look()) and quiet())

  -- Seen without rows once, then not looked at for longer than the wait.
  -- Rows that have not come in all that time are not coming, so the quest
  -- is listed at once and stays listed, however far apart the looks are.
  scene(nil)
  progress[101] = nil
  look()
  pass_time(60)
  check("a quest seen without rows once and still without them a minute later is listed at once",
    settled(look()) and quiet())
  pass_time(10)
  check("and it stays listed at a look ten seconds after that", settled(look()) and quiet())
  pass_time(600)
  check("and at one ten minutes after that", settled(look()) and quiet())

  scene(nil)
  progress[101] = nil
  look()
  pass_time(1.5)
  local entry = log[2]
  log[2], log[5] = false, false
  look()
  log[2] = entry
  pass_time(1)
  local back, backComplete = look()
  check("a quest that left the log and came back is waited for afresh",
    #back == 0 and backComplete == false and quiet())

  -- Dropped and taken again with no look in between, so only the game
  -- saying it was accepted can tell.
  scene({ options = { announce = false } })
  progress[101] = nil
  local before = settled(watch())
  fire("QUEST_ACCEPTED", 101)
  local again, againComplete = look()
  check("a settled quest that is accepted again is waited for afresh",
    before and #again == 0 and againComplete == false)
  before = settled(watch())
  fire("QUEST_ACCEPTED", 2, 101)
  again, againComplete = look()
  check("so is one accepted on a client that sends the log index first",
    before and #again == 0 and againComplete == false)
  watch()
  fire("QUEST_ACCEPTED", 102)
  check("accepting another quest leaves it settled", settled(look()) and #timers == 0 and quiet())

  scene(nil)
  progress[101] = nil
  entry = log[2]
  log[2], log[5] = false, false
  call(ns.QuestNeeds, 101)
  pass_time(3)
  local alone, aloneReady = call(ns.QuestNeeds, 101)
  check("a quest the log does not hold yet is waited for however long it is looked at",
    alone ~= nil and #alone == 0 and aloneReady == false)
  log[2] = entry
  alone, aloneReady = call(ns.QuestNeeds, 101)
  check("once the log holds it, that time has not counted and it is waited for",
    alone ~= nil and #alone == 0 and aloneReady == false)
  pass_time(2)
  alone, aloneReady = call(ns.QuestNeeds, 101)
  check("and it is settled two seconds after the log first held it",
    alone ~= nil and #alone == 2 and alone[1].wanted == nil and aloneReady == true and quiet())

  scene(nil)
  progress[101] = nil
  hide(log[2], "questID")
  hide(log[5], "questID")
  call(ns.QuestNeeds, 101)
  pass_time(3)
  alone, aloneReady = call(ns.QuestNeeds, 101)
  check("a quest whose log entry hides its number is not taken to be in the log",
    alone ~= nil and #alone == 0 and aloneReady == false and quiet() and hidden_respected())

  -- A row with words but no type, which the log may never fill in.
  scene(nil)
  progress[101] = {
    { type = "item", numRequired = 10, numFulfilled = 4, finished = false },
    { text = "Linen Cloth: 5/5", finished = true },
  }
  look()
  pass_time(1.5)
  local unfilled, unfilledComplete = look()
  check("a quest with a row that has words but no type is waited for in the same way",
    #unfilled == 0 and unfilledComplete == false)
  pass_time(0.5)
  check("and after the same two seconds it is listed with no count, so it is not left out for good",
    settled(look()))
  progress[101][2].type = "item"
  local filled = look()
  check("when the row gets its type after all the rows are used",
    #filled == 1 and #filled[1].needs == 1 and filled[1].needs[1].wanted == 6 and quiet())

  -- Rows that have their type beside one that never gets it. When the wait
  -- is over only that one is passed over.
  scene(nil)
  progress[101] = {
    { type = "item", text = "Linen Cloth: 5/5", numRequired = 5, numFulfilled = 5, finished = true },
    { text = "Speak to the tailor", finished = false },
    { type = "item", text = "Wool Cloth: 4/10", numRequired = 10, numFulfilled = 4, finished = false },
  }
  look()
  pass_time(2)
  local kept, keptComplete = look()
  check("when the wait is over the rows that have a type are kept: a finished item is left out, the other is counted",
    #kept == 1 and #kept[1].needs == 1 and kept[1].needs[1].itemID == 2592 and kept[1].needs[1].wanted == 6
      and keptComplete == true and quiet())
  progress[101] = {
    { type = "item", numRequired = 10, numFulfilled = 4, finished = false },
    { type = "item", numRequired = 5, numFulfilled = 5, finished = true },
    { text = "Linen Cloth: 5/5", finished = true },
  }
  pass_time(1)
  kept, keptComplete = look()
  check("kept rows that name no item are paired by their place when there is one for each item",
    #kept == 1 and #kept[1].needs == 1 and kept[1].needs[1].itemID == 2592 and kept[1].needs[1].wanted == 6
      and keptComplete == true and quiet())

  scene(nil)
  progress[101] = nil
  look()
  pass_time(1)
  progress[101] = { { text = "Wool Cloth: 4/10", finished = false } }
  unfilled, unfilledComplete = look()
  pass_time(1)
  check("a row with no type that follows no rows at all is waited for from when the quest was first seen with none",
    #unfilled == 0 and unfilledComplete == false and settled(look()) and quiet())
end

-- A name with nothing in it, from the game or from QuestieDB
do
  scene(nil)
  items[2592].name = ""
  check("an empty name from the game is passed over for the one QuestieDB has",
    first_need().name == "Wool Cloth (database)")
  items[2592].dbName = ""
  check("and an empty one from QuestieDB for the item's number", first_need().name == "item 2592" and quiet())
  progress[101] = {
    { type = "item", text = "Copper Bar: 5/5", numRequired = 5, numFulfilled = 5, finished = true },
  }
  local unnamed = call(ns.QuestNeeds, 101) or {}
  check("an item with no name is not given a row, though an empty name is found in every text",
    #unnamed == 2 and unnamed[1].itemID == 2592 and unnamed[1].wanted == nil and unnamed[2].itemID == 2589
      and quiet())
end

-- What QuestieDB can hold that is not an item objective
scene(nil)
asked[101] = { nil, nil, { "not an objective", 7, { "no number" }, { 2592, nil, 0 }, { 2589, nil, 0 } } }
late, lateReady = call(ns.QuestNeeds, 101)
check("anything in QuestieDB's list that is not an item number is passed over",
  late ~= nil and #late == 1 and late[1].itemID == 2592 and late[1].wanted == 6 and lateReady == true and quiet())
scene(nil)
asked[101] = "not a table"
check("a quest QuestieDB gives something other than a list for is skipped", #(call(ns.Needs) or { 1 }) == 0)
asked[101] = nil
check("a quest QuestieDB does not know is skipped", #(call(ns.Needs) or { 1 }) == 0)
asked[101] = { nil, nil, { { 2592, nil, 0 }, { 2589, nil, 0 } } }
quests = call(ns.Needs) or {}
check("a quest QuestieDB did not know is asked about again, and listed once it does",
  #quests == 1 and quests[1].questID == 101 and quiet())
scene(nil)
asked[101] = {}
check("a quest with no item objectives is skipped", #(call(ns.Needs) or { 1 }) == 0 and quiet())

-- QuestieDB's data put right by another addon after it was first read
scene(nil)
table.insert(log, { questID = 105, title = "More Wool" })
asked[105] = { nil, nil, { { 2589, nil, 0 } } }
progress[105] = { { type = "item", numRequired = 3, numFulfilled = 0, finished = false } }
local firstRead = call(ns.QuestNeeds, 105) or {}
asked[105] = { nil, nil, { { 2592, nil, 0 } } }
local corrected = call(ns.QuestNeeds, 105) or {}
check("an item number QuestieDB corrects after it was first read is the one listed from then on",
  #firstRead == 1 and firstRead[1].itemID == 2589 and #corrected == 1 and corrected[1].itemID == 2592 and quiet())

-- The quest log's rows in another order than QuestieDB's
scene(nil)
progress[101] = {
  { type = "item", text = "Linen Cloth: 5/5", numRequired = 5, numFulfilled = 5, finished = true },
  { type = "item", text = "Wool Cloth: 4/10", numRequired = 10, numFulfilled = 4, finished = false },
}
local byName = call(ns.QuestNeeds, 101) or {}
check("a row is matched to the item its text names, whatever the order",
  #byName == 1 and byName[1].itemID == 2592 and byName[1].wanted == 6)
items[2589].name = "Heavy Wool Cloth"
progress[101][1].text, progress[101][1].finished = "Heavy Wool Cloth: 5/5", true
byName = call(ns.QuestNeeds, 101) or {}
check("an item named in two rows takes the row no other item claims",
  #byName == 1 and byName[1].itemID == 2592 and byName[1].wanted == 6 and quiet())

-- Tables the game will not let an addon look inside
scene(nil)
log[2], log[5] = SECRET_TABLE, SECRET_TABLE
check("a quest log entry that cannot be looked inside is skipped", #(call(ns.Needs) or { 1 }) == 0 and quiet())
scene(nil)
progress[101] = SECRET_TABLE
local rowNeeds, rowReady = call(ns.QuestNeeds, 101)
check("rows that cannot be looked inside leave the count out, and no later look is asked for",
  rowNeeds ~= nil and #rowNeeds == 2 and rowNeeds[1].wanted == nil and rowReady == true and quiet())
scene(nil)
progress[101][2] = SECRET_TABLE
rowNeeds = call(ns.QuestNeeds, 101)
check("a row that cannot be looked inside leaves the count out",
  rowNeeds ~= nil and #rowNeeds == 2 and rowNeeds[1].wanted == nil and quiet())

-- A client that has no hidden values, or only one of the two questions
for _, case in ipairs({
  { "a client with no hidden values is read as it is", true, true },
  { "a client that cannot say a value is hidden is read as it is", true, false },
  { "a client that cannot say a table is hidden is read as it is", false, true },
}) do
  scene(nil)
  local hiddenValue, hiddenTable = issecretvalue, issecrettable
  issecretvalue, issecrettable = not case[2] and hiddenValue or nil, not case[3] and hiddenTable or nil
  local plain = call(ns.Needs) or {}
  issecretvalue, issecrettable = hiddenValue, hiddenTable
  check(case[1], #plain == 1 and plain[1].needs[1].wanted == 6 and quiet())
end

-- Values the game hides. Each case hides one thing the addon reads. The
-- addon has to ask about it before anything else and then leave it alone.
scene(nil)
log[2], log[5] = secret(), secret()
check("a hidden quest log entry is skipped", #(call(ns.Needs) or { 1 }) == 0 and quiet() and hidden_respected())
scene(nil)
hide(log[2], "isHeader")
hide(log[5], "isHeader")
check("an entry that hides whether it is a heading is skipped",
  #(call(ns.Needs) or { 1 }) == 0 and quiet() and hidden_respected())
scene(nil)
hide(log[2], "questID")
hide(log[5], "questID")
check("a quest whose number is hidden is skipped",
  #(call(ns.Needs) or { 1 }) == 0 and quiet() and hidden_respected())
scene(nil)
hide(log[2], "title")
quests = call(ns.Needs) or {}
check("a hidden title is replaced by the quest's number",
  #quests == 1 and quests[1].title == "quest 101" and quests[1].needs[1].wanted == 6 and quiet()
    and hidden_respected())

-- Returns the items of quest 101 after hiding something in its rows.
local function with_rows(change)
  scene(nil)
  change(progress[101])
  return call(ns.QuestNeeds, 101) or {}
end
-- True when both items are listed with no count, which is what the addon
-- gives when the quest log's rows cannot be used.
local function uncounted(needs)
  return #needs == 2 and needs[1].itemID == 2592 and needs[1].wanted == nil and needs[2].itemID == 2589
    and needs[2].wanted == nil and quiet() and hidden_respected()
end
scene(nil)
progress[101] = secret()
check("hidden rows leave the count out", uncounted(call(ns.QuestNeeds, 101) or {}))
check("a hidden row leaves the count out", uncounted(with_rows(function(rows) rows[2] = secret() end)))
for _, field in ipairs({ "type", "finished", "numFulfilled", "numRequired" }) do
  check("a row that hides its " .. field .. " leaves the count out",
    uncounted(with_rows(function(rows) hide(rows[2], field) end)))
end
local textHidden = with_rows(function(rows)
  rows[2].text, rows[3].text = "Wool Cloth: 4/10", "Linen Cloth: 5/5"
  hide(rows[2], "text")
end)
check("a row that hides its text is matched by its place in the list",
  #textHidden == 1 and textHidden[1].itemID == 2592 and textHidden[1].wanted == 6 and quiet() and hidden_respected())
scene(nil)
progress[101][1] = hide({ finished = false }, "text")
local untyped, untypedReady = call(ns.QuestNeeds, 101)
check("a row with no type and hidden text leaves the count out, and is not waited for",
  untypedReady == true and uncounted(untyped or {}))

-- Saying so while a quest or an item is still loading
scene(nil)
check("with nothing loading the list says it is whole", select(2, call(ns.Needs)) == true)
table.insert(log, { questID = 105, title = "More Wool" })
asked[105] = { nil, nil, { { 2592, nil, 0 } } }
-- A row still being filled in, which is waited for while no time passes.
progress[105] = { { text = "Wool Cloth: 0/3", finished = false } }
local known, whole = call(ns.Needs)
check("a quest still loading is left out, and the list says it is not whole",
  known ~= nil and #known == 1 and known[1].questID == 101 and whole == false)
slash("list")
check("/qa list then says some are still loading, above what it knows",
  #printed == 3 and printed[1] == "QuestAuctions: Some quests or items are still loading and will appear shortly."
    and said("QuestAuctions: Wool Would Be Great") and said("  6x Wool Cloth: seen at 0g 3s 50c each, today"))
printed, AuctionHouseFrame = {}, auction_window(true)
slash("search")
check("/qa search searches what is known, and one line says the list was not complete",
  searched ~= nil and #searched == 1 and searched[1] == "Wool Cloth" and #printed == 1
    and said("QuestAuctions: the list was not complete") and quiet())
log, printed, searched = { log[6] }, {}, nil
slash("list")
check("with nothing known yet /qa list says only that some are loading, not that no quest asks for an item",
  #printed == 1 and said("still loading and will appear shortly") and not said("No quest in your log"))
printed = {}
slash("search")
check("and /qa search says the same and searches for nothing",
  #printed == 1 and said("still loading and will appear shortly") and not said("No quest in your log")
    and searched == nil and quiet())
progress[105] = { { type = "item", numRequired = 3, numFulfilled = 0, finished = false } }
printed = {}
slash("list")
check("once the quest has loaded it is listed and the line is gone",
  #printed == 2 and said("QuestAuctions: More Wool") and not said("still loading") and quiet())

-- Searching
scene(nil)
table.insert(log, { questID = 105, title = "More Wool" })
asked[105] = { nil, nil, { { 2592, nil, 0 } } }
progress[105] = { { type = "item", numRequired = 3, numFulfilled = 0, finished = false } }
slash("search")
check("/qa search with the auction house closed asks for it to be opened",
  searched == nil and #printed == 1 and said("QuestAuctions: open the auction house first, then search again.")
    and quiet())
printed, AuctionHouseFrame = {}, auction_window(true)
slash(" Search ")
check("/qa search hands Auctionator each item's name once, and says nothing",
  searched ~= nil and #searched == 1 and searched[1] == "Wool Cloth" and #printed == 0 and quiet())

-- The older auction house window, which some clients have in place of the newer
scene(nil)
AuctionFrame = auction_window(true)
slash("search")
check("with only the older auction house window on show the search runs",
  searched ~= nil and #searched == 1 and searched[1] == "Wool Cloth" and #printed == 0 and quiet())
AuctionHouseFrame, searched = auction_window(false), nil
slash("search")
check("it also runs when the newer window is there but not on show",
  searched ~= nil and searched[1] == "Wool Cloth" and #printed == 0 and quiet())
AuctionFrame, searched = auction_window(false), nil
slash("search")
check("auction house windows that are not on show do not count as open",
  searched == nil and #printed == 1 and said("open the auction house first") and quiet())

-- Names Auctionator will not search for, and a search it refuses
scene(nil)
AuctionHouseFrame = auction_window(true)
table.insert(log, { questID = 106, title = "Odd Names" })
asked[106] = { nil, nil, { { 777, nil, 0 }, { 778, nil, 0 }, { 779, nil, 0 } } }
progress[106] = {
  { type = "item", numRequired = 1, numFulfilled = 0, finished = false },
  { type = "item", numRequired = 1, numFulfilled = 0, finished = false },
  { type = "item", numRequired = 1, numFulfilled = 0, finished = false },
}
items[777] = { name = '"Quoted"', loaded = true, bind = Enum.ItemBind.None }
items[778] = { name = "Semi;^Colon", loaded = true, bind = Enum.ItemBind.None }
items[779] = { name = "Hat^", loaded = true, bind = Enum.ItemBind.None }
slash("search")
check("names Auctionator rejects are left out and the rest are searched",
  searched ~= nil and #searched == 1 and searched[1] == "Wool Cloth" and #printed == 0 and quiet())
log, searched = { log[6] }, nil
slash("search")
check("when it would reject every name, one line says no search ran",
  searched == nil and #printed == 1 and said("none of the item names can be searched for") and quiet())
scene(nil)
AuctionHouseFrame = auction_window(true)
local realSearch = auctionator.API.v1.MultiSearchExact
auctionator.API.v1.MultiSearchExact = function() error("Details: the Shopping tab is missing") end
slash("search")
auctionator.API.v1.MultiSearchExact = realSearch
check("a search Auctionator fails is said in one line and raises nothing",
  #printed == 1 and said("Auctionator could not search") and said("the Shopping tab is missing") and quiet())

-- Accepting a quest
scene(nil)
fire("QUEST_ACCEPTED", 101)
check("nothing is said the moment a quest is accepted, and one look is due half a second later",
  #printed == 0 and #timers == 1 and timers[1].delay == 0.5)
pass_time(0.4)
check("nothing is said before that half second is up", #printed == 0 and #timers == 1)
pass_time(0.2)
check("once it is up the item seen on the auction house is announced",
  #printed == 1 and said("QuestAuctions: 6x Wool Cloth: seen at 0g 3s 50c each, today") and #timers == 0)
printed = {}
fire("QUEST_ACCEPTED", 3, 101)
pass_time(1)
check("a client that sends the log index first is understood", #printed == 1 and said("6x Wool Cloth"))
printed = {}
fire("QUEST_ACCEPTED")
fire("QUEST_ACCEPTED", "101")
check("a quest accepted with no number is not looked at", #timers == 0 and #printed == 0 and quiet())
prices[2592] = nil
fire("QUEST_ACCEPTED", 101)
pass_time(1)
check("an item not seen on the auction house is not announced", #printed == 0)
prices[2592] = 350
slash("announce")
check("/qa announce says accepting a quest is no longer announced",
  #printed == 1 and said("QuestAuctions: accepting a quest is no longer announced."))
printed = {}
fire("QUEST_ACCEPTED", 101)
pass_time(1)
check("/qa announce switches the announcement off and the choice is saved",
  #printed == 0 and #timers == 0 and choice("announce") == false)
scene(stored())
fire("QUEST_ACCEPTED", 101)
pass_time(1)
check("the choice is kept at the next load", #printed == 0)
slash("ANNOUNCE")
check("/qa announce again switches it back on and says so",
  #printed == 1 and said("QuestAuctions: accepting a quest is announced.") and choice("announce") == true)
check("nothing failed", quiet())

-- A quest the log does not hold yet when it is accepted
scene(nil)
local rows101 = progress[101]
progress[101] = nil
fire("QUEST_ACCEPTED", 101)
pass_time(0.5)
pass_time(0.5)
check("while the quest log has no rows for it nothing is said, and another look is due in half a second",
  #printed == 0 and #timers == 1 and timers[1].delay == 0.5 and looked[101] == 2)
progress[101] = rows101
pass_time(0.5)
check("once the rows are there the item is announced, and no more looks follow",
  #printed == 1 and said("6x Wool Cloth: seen at 0g 3s 50c each, today") and #timers == 0)
scene(nil)
items[2592].loaded = false
fire("QUEST_ACCEPTED", 101)
pass_time(0.5)
items[2592].loaded = true
pass_time(0.5)
check("an item the game had not loaded is announced once it has", #printed == 1 and #timers == 0)
scene(nil)
progress[101] = nil
log[2], log[5] = false, false
fire("QUEST_ACCEPTED", 101)
pass_time(2.9)
check("a quest with no rows is looked at every half second, five times in under three seconds",
  looked[101] == 5 and #timers == 1 and #printed == 0)
pass_time(60)
check("a quest that never gets its rows is looked at six times and then left",
  looked[101] == 6 and #timers == 0 and #printed == 0)
scene(nil)
progress[101] = nil
fire("QUEST_ACCEPTED", 101)
pass_time(60)
check("a quest the log holds that gives no rows is announced with no count two seconds after its first look, and left",
  looked[101] == 5 and #printed == 1 and said("QuestAuctions: Wool Cloth: seen at 0g 3s 50c each, today")
    and #timers == 0)
scene(nil)
items[2589].loaded, progress[101][3].finished = false, false
fire("QUEST_ACCEPTED", 101)
pass_time(60)
check("after the last look what is known is announced, once",
  #printed == 1 and said("6x Wool Cloth: seen at 0g 3s 50c each, today") and #timers == 0)
check("nothing failed while waiting for the quest log", quiet())

-- Listening for an event after the addon has loaded
scene(nil)
local heard
frames[1]:UnregisterEvent("QUEST_ACCEPTED")
ns.On("QUEST_ACCEPTED", function(questID) heard = questID end)
fire("QUEST_ACCEPTED", 103)
check("an event asked for after the addon has loaded is listened for", heard == 103 and quiet())
local after
call(function()
  ns.On("NOT_AN_EVENT_THE_GAME_HAS", function() end)
  after = true
end)
check("asking for an event the game does not have is reported and stops nothing", after == true and failed(1))
run(frames[1].scripts.OnEvent, frames[1], "NOBODY_ASKED_FOR_THIS")
check("an event nothing listens for is ignored", quiet())
scene(nil)
local second
ns.On("QUEST_LOG_UPDATE", function() error("the first listener failed") end)
ns.On("QUEST_LOG_UPDATE", function() second = true end)
fire("QUEST_LOG_UPDATE")
check("a listener that fails is reported and the next one still runs", second == true and failed(1))

-- The window
local function button(text)
  for _, made in ipairs(frames) do
    if made.kind == "Button" and (made:GetText() or ""):find(text, 1, true) then
      return made
    end
  end
end
local function click(text)
  local made = button(text)
  run(made and made.scripts.OnClick, made, "LeftButton")
end
-- The text of one row of the window. Words no row holds when it is not there.
local function row(index)
  local strings = named.QuestAuctionsWindow and named.QuestAuctionsWindow.strings
  return strings and strings[index] and strings[index]:GetText() or "(no such row)"
end
-- The window and its scrolling list. When the addon failed to build them,
-- empty ones stand in, so that the checks fail and the run goes on.
local function built()
  local list
  for _, made in ipairs(frames) do
    list = made.kind == "ScrollFrame" and made or list
  end
  return named.QuestAuctionsWindow or new_widget(Frame, "Frame"),
    list or CreateFrame("ScrollFrame", nil, nil, "FauxScrollFrameTemplate")
end

scene(nil)
fire("PLAYER_LOGIN")
fire("QUEST_LOG_UPDATE")
check("no window is built until it is asked for, and none is redrawn",
  named.QuestAuctionsWindow == nil and #timers == 0 and quiet())
slash("")
local window, scroll = built()
check("/qa opens a window with the addon's name, which the Escape key closes",
  window.shown and window.TitleText ~= nil and window.TitleText:GetText() == ADDON and #UISpecialFrames == 1
    and UISpecialFrames[1] == "QuestAuctionsWindow")
check("the window lists the quest in gold and its item under it",
  row(1) == "|cffffd100Wool Would Be Great|r" and row(2) == "    6x Wool Cloth: seen at 0g 3s 50c each, today"
    and row(3) == "" and row(18) == "" and window.strings ~= nil and #window.strings == 18)
check("the announce button starts by saying the announcement is on", button("Announce: on") ~= nil)
check("the scrolling list is told how many lines there are, how many rows show and how tall a row is",
  scroll.total == 2 and scroll.rowsShown == 18 and scroll.rowHeight == 16)
prices[2592] = 400
local drawn, read = scroll.updates or 0, lookups[101] or 0
fire("QUEST_LOG_UPDATE")
fire("QUEST_LOG_UPDATE")
fire("QUEST_LOG_UPDATE")
check("a run of quest log changes asks for one redraw, a fifth of a second later, and draws nothing yet",
  #timers == 1 and timers[1].delay == 0.2 and scroll.updates == drawn and row(2):find("0g 3s 50c", 1, true) ~= nil)
pass_time(0.19)
check("nothing is redrawn before that fifth of a second is up", scroll.updates == drawn and #timers == 1)
pass_time(0.02)
check("the list is then redrawn once for all of them",
  scroll.updates == drawn + 1 and #timers == 0 and row(2):find("0g 4s 0c", 1, true) ~= nil)
prices[2592] = 450
fire("QUEST_LOG_UPDATE")
pass_time(1)
check("a later change is redrawn too, and QuestieDB is asked about a quest once for each redraw",
  scroll.updates == drawn + 2 and row(2):find("0g 4s 50c", 1, true) ~= nil and lookups[101] == read + 2)
prices[2592] = 500
run(priceListeners[1])
check("and when Auctionator takes in new prices", #priceListeners == 1 and row(2):find("0g 5s 0c", 1, true) ~= nil)

click("Announce")
check("the announce button switches the announcement off and says so",
  button("Announce: off") ~= nil and button("Announce: on") == nil and choice("announce") == false)
click("Search")
check("the search button with the auction house closed asks for it to be opened",
  searched == nil and #printed == 1 and said("open the auction house first"))
AuctionHouseFrame = auction_window(true)
click("Search")
check("with it open the search button hands Auctionator the items",
  searched ~= nil and #searched == 1 and searched[1] == "Wool Cloth")

slash("")
check("/qa again closes the window", not window.shown)
prices[2592] = 600
fire("QUEST_LOG_UPDATE")
check("a closed window asks for no redraw", #timers == 0)
pass_time(1)
check("a closed window is not redrawn", row(2):find("0g 5s 0c", 1, true) ~= nil)
check("the .toc names the function the game's list of addons calls, and the addon has it",
  toc.AddonCompartmentFunc ~= nil and plain_type(_G[toc.AddonCompartmentFunc]) == "function")
run(toc.AddonCompartmentFunc and _G[toc.AddonCompartmentFunc])
check("the game's list of addons opens it, up to date", window.shown and row(2):find("0g 6s 0c", 1, true) ~= nil)
fire("QUEST_LOG_UPDATE")
window:Hide()
prices[2592] = 700
pass_time(1)
check("a window closed while a redraw is waiting is not redrawn", row(2):find("0g 6s 0c", 1, true) ~= nil)
window:Show()

-- More lines than the window has rows
local function fill_log(count)
  log = {}
  for index = 1, count do
    table.insert(log, { questID = 200 + index, title = "Quest " .. index })
    asked[200 + index] = { nil, nil, { { 2592, nil, 0 } } }
    progress[200 + index] = { { type = "item", numRequired = 1, numFulfilled = 0, finished = false } }
  end
  fire("QUEST_LOG_UPDATE")
  pass_time(1)
end
fill_log(25)
check("the scroll bar is told how many lines there are, and can go as far as the last row",
  scroll.total == 50 and scroll.rowsShown == 18 and scroll.rowHeight == 16 and scroll.ScrollBar.high == 512
    and scroll.shown)
scroll.ScrollBar:SetValue(32)
check("scrolling moves the list down",
  row(1) == "|cffffd100Quest 2|r" and row(18):find("1x Wool Cloth", 1, true) ~= nil)
window:Hide()
window:Show()
check("opening the window again starts at the top, with the scroll bar there too",
  row(1) == "|cffffd100Quest 1|r" and scroll.ScrollBar:GetValue() == 0)
scroll.ScrollBar:SetValue(512)
check("scrolled to the end, the last row shows the last line",
  row(17) == "|cffffd100Quest 25|r" and row(18):find("Wool Cloth", 1, true) ~= nil)
fill_log(10)
check("a list that shrinks while scrolled to the end still shows its rows, ending with its last line",
  scroll.total == 20 and scroll.ScrollBar:GetValue() == 32 and row(1) == "|cffffd100Quest 2|r"
    and row(17) == "|cffffd100Quest 10|r" and row(18):find("Wool Cloth", 1, true) ~= nil)
fill_log(2)
check("a list that shrinks to fewer lines than rows shows from its top, with no scroll bar",
  row(1) == "|cffffd100Quest 1|r" and row(4):find("Wool Cloth", 1, true) ~= nil and row(5) == ""
    and scroll.ScrollBar:GetValue() == 0 and not scroll.shown)
fill_log(0)
check("with nothing to buy the window says so", row(1) == ns.NOTHING and row(2) == "")
check("nothing failed in the window", quiet())

-- An item the game loads while the window is open
scene(nil)
items[2592].loaded = false
slash("")
check("an item the game has not loaded is not in the window, which says some are still loading",
  row(1) == ns.LOADING and row(2) == "")
check("a redraw that finds something still loading asks for one more, a fifth of a second later",
  #timers == 1 and timers[1].delay == 0.2)
pass_time(0.2)
check("and so does that one, once, while the item is still not loaded", #timers == 1 and row(1) == ns.LOADING)
items[2592].loaded = true
pass_time(0.2)
check("when the game has loaded the item the window lists it, and no longer says any are loading",
  row(1) == "|cffffd100Wool Would Be Great|r" and row(2):find("6x Wool Cloth", 1, true) ~= nil and row(3) == ""
    and quiet())
check("a redraw that finds nothing loading asks for no more", #timers == 0)
fire("ITEM_DATA_LOAD_RESULT", 55, true)
fire("ITEM_DATA_LOAD_RESULT", 55, false)
check("the game's answers for another addon's item ask for no redraw", #timers == 0)
fire("GET_ITEM_INFO_RECEIVED", 55, true)
check("nor does the data of another addon's item coming in", #timers == 0)
fire("GET_ITEM_INFO_RECEIVED", 2592, true)
check("the data of an item the addon is waiting for coming in asks for a redraw",
  #timers == 1 and timers[1].delay == 0.2)
pass_time(0.2)
fire("ITEM_DATA_LOAD_RESULT", 2592, true)
check("an item the addon asked for asks for a redraw a fifth of a second later",
  #timers == 1 and timers[1].delay == 0.2)
pass_time(0.2)
fire("ITEM_DATA_LOAD_RESULT", 2592, true)
fire("GET_ITEM_INFO_RECEIVED", 2592, true)
check("a later answer for an item no longer waited for asks for no redraw, nor does its data coming in",
  #timers == 0)
table.insert(log, { questID = 105, title = "More Wool" })
asked[105] = { nil, nil, { { 2592, nil, 0 } } }
fire("QUEST_LOG_UPDATE")
pass_time(0.2)
check("while a quest is still loading the window says so above the quests it knows",
  row(1) == ns.LOADING and row(2) == "|cffffd100Wool Would Be Great|r"
    and row(3):find("6x Wool Cloth", 1, true) ~= nil and row(4) == "" and quiet())
fire("QUEST_LOG_UPDATE")
pass_time(0.2)
fire("QUEST_LOG_UPDATE")
pass_time(0.2)
check("three redraws in under half a second do not settle a quest that has given no rows",
  row(1) == ns.LOADING and row(4) == "" and quiet())
progress[105] = { { type = "item", numRequired = 3, numFulfilled = 0, finished = false } }
pass_time(0.2)
check("rows that come in that time are used with their count, though the game says nothing more",
  row(1) == "|cffffd100Wool Would Be Great|r" and row(3) == "|cffffd100More Wool|r"
    and row(4) == "    3x Wool Cloth: seen at 0g 3s 50c each, today" and #timers == 0 and quiet())
progress[105] = nil
fire("QUEST_LOG_UPDATE")
pass_time(0.2)
pass_time(1.5)
check("a quest that gives no rows is still waited for a second and a half after it was first seen so",
  row(1) == ns.LOADING and row(4) == "" and #timers == 1)
pass_time(1)
check("once the two seconds are over it is listed with no count and the loading line goes, by itself",
  row(1) == "|cffffd100Wool Would Be Great|r" and row(3) == "|cffffd100More Wool|r"
    and row(4) == "    Wool Cloth: seen at 0g 3s 50c each, today" and row(5) == "" and #timers == 0 and quiet())

-- An item the game says it cannot load while the window is open
scene(nil)
items[2592].loaded = false
slash("")
fire("ITEM_DATA_LOAD_RESULT", 2592, false)
check("the game saying it cannot load an item the addon asked for asks for a redraw",
  #timers == 1 and timers[1].delay == 0.2 and row(1) == ns.LOADING)
pass_time(0.2)
check("the window then lists the item, no longer says any are loading, and asks for nothing more",
  row(1) == "|cffffd100Wool Would Be Great|r" and row(2):find("6x Wool Cloth (database)", 1, true) ~= nil
    and row(3) == "" and #timers == 0 and #requested == 1 and quiet())
items[2592].loaded = true
fire("ITEM_DATA_LOAD_RESULT", 2592, true)
check("the game loading it after all asks for a redraw too", #timers == 1 and timers[1].delay == 0.2)
pass_time(0.2)
check("and the window then gives it the game's name",
  row(2) == "    6x Wool Cloth: seen at 0g 3s 50c each, today" and #timers == 0 and quiet())

-- An item the game never answers for while the window is open. The window
-- looks again every fifth of a second, so the looks are counted by their timers.
scene(nil)
items[2592].loaded = false
slash("")
pass_time(4.9)
check("an item the game has not answered for keeps the window looking again, just under five seconds on",
  row(1) == ns.LOADING and row(2) == "" and #timers == 1)
pass_time(0.4)
check("once the five seconds are over the window lists it, no longer says any are loading, and looks no more",
  row(1) == "|cffffd100Wool Would Be Great|r" and row(2):find("6x Wool Cloth (database)", 1, true) ~= nil
    and row(3) == "" and #timers == 0 and #requested == 1 and quiet())
items[2592].loaded = true
fire("GET_ITEM_INFO_RECEIVED", 2592, true)
pass_time(0.2)
check("its data coming in after all is redrawn, with the game's name",
  row(2) == "    6x Wool Cloth: seen at 0g 3s 50c each, today" and #timers == 0 and quiet())

-- A client that cannot be asked to load an item. It gives no answer, so the
-- window goes by the game saying an item's data has come in.
scene(nil)
items[2592].loaded = false
C_Item.RequestLoadItemDataByID = nil
slash("")
items[2592].loaded = true
fire("GET_ITEM_INFO_RECEIVED", 2592, true)
fire("GET_ITEM_INFO_RECEIVED", 2589, true)
-- The window is already looking again every fifth of a second here, as the
-- item is still loading, so these two leave the one redraw that is due.
check("with items' data coming in one redraw is due, a fifth of a second later",
  #timers == 1 and timers[1].delay == 0.2 and row(1) == ns.LOADING)
pass_time(0.2)
C_Item.RequestLoadItemDataByID = realRequest
check("on a client that cannot be asked to load an item, the window lists it once its data has come in",
  row(1) == "|cffffd100Wool Would Be Great|r" and row(2):find("6x Wool Cloth", 1, true) ~= nil and row(3) == ""
    and #timers == 0 and #requested == 0 and quiet())
fire("GET_ITEM_INFO_RECEIVED", 55, true)
check("there too the data of another addon's item coming in asks for no redraw", #timers == 0)
fire("GET_ITEM_INFO_RECEIVED", 2592, true)
check("and the item stays one the addon waits for, as nothing answers for it, so its data still asks for one",
  #timers == 1 and timers[1].delay == 0.2)
pass_time(0.2)
slash("")
fire("GET_ITEM_INFO_RECEIVED", 2592, true)
check("a closed window asks for no redraw when an item's data comes in", #timers == 0 and quiet())

-- The minimap button. The stand-ins keep what the addon hands the libraries.
-- They are not the libraries.
do
  local icon, made = nil, 0
  -- Like the real ones: the broker gives nothing for a name already in use,
  -- and the icon library refuses an object with no icon.
  local taken = false
  local broker = {
    NewDataObject = function(_, _, object)
      if not taken then
        return object
      end
    end,
  }
  local icons = {
    IsRegistered = function() return icon ~= nil end,
    Register = function(_, name, object, db)
      assert(object.icon, "Can't register LDB objects without icons set!")
      icon, made = { name = name, object = object, db = db }, made + 1
    end,
  }
  libraries = { ["LibDataBroker-1.1"] = broker }
  scene(nil)
  fire("PLAYER_LOGIN")
  libraries = { ["LibDBIcon-1.0"] = icons }
  scene(nil)
  fire("PLAYER_LOGIN")
  check("with one of the two libraries missing no button is made and nothing fails", made == 0 and quiet())
  libraries = { ["LibDataBroker-1.1"] = broker, ["LibDBIcon-1.0"] = icons }
  taken = true
  scene(nil)
  fire("PLAYER_LOGIN")
  check("when another addon has the button's name, none is made and nothing fails",
    made == 0 and quiet() and stored().minimap == nil)
  taken = false
  local realListen = auctionator.API.v1.RegisterForDBUpdate
  auctionator.API.v1.RegisterForDBUpdate = function() error("Auctionator is not ready") end
  scene(nil)
  fire("PLAYER_LOGIN")
  auctionator.API.v1.RegisterForDBUpdate = realListen
  check("a failure in Auctionator is reported and does not leave the minimap button out", made == 1 and failed(1))
  realListen = auctionator.API.v1.RegisterForDBUpdate
  auctionator.API.v1.RegisterForDBUpdate = nil
  scene(nil)
  fire("PLAYER_LOGIN")
  auctionator.API.v1.RegisterForDBUpdate = realListen
  check("an Auctionator that cannot say when prices change fails nothing", #priceListeners == 0 and quiet())
  icon, made = nil, 0
  scene({ options = {}, minimap = "not a table" })
  fire("PLAYER_LOGIN")
  icon = icon or { object = { OnClick = function() end, OnTooltipShow = function() end } }
  check("a button is put on the minimap, and where it sits is kept with the choices",
    icon.name == ADDON and plain_type(stored().minimap) == "table" and icon.db == stored().minimap
      and plain_type(icon.object.icon) == "string")
  local tip = {}
  run(icon.object.OnTooltipShow, { AddLine = function(_, text) table.insert(tip, text) end })
  check("pointing at the button names the addon and says what a click does",
    tip[1] == ADDON and tip[2] ~= nil and tip[2]:find("Click", 1, true) ~= nil)
  run(icon.object.OnClick)
  local opened = built()
  check("clicking the minimap button opens the window", named.QuestAuctionsWindow ~= nil and opened.shown)
  run(icon.object.OnClick)
  check("clicking it again closes the window", not opened.shown)
  fire("PLAYER_LOGIN")
  check("the button is only made once", made == 1)
  check("nothing failed with the minimap button", quiet())
  libraries = nil
end

-- The .toc file. The game reads it before any of the addon's code runs.
scene({ options = { announce = false } })
check("the .toc names one saved table, and it is the one the addon keeps its choices in",
  toc.SavedVariables ~= nil and toc.SavedVariables:find("^[%a_][%w_]*$") ~= nil
    and choice("announce") == false and ns.Option("announce") == false)
local needed = listed(toc.Dependencies)
check("the .toc says the addon needs Auctionator and QuestieDB", needed.Auctionator and needed.QuestieDB)

-- What each library has to find already loaded when the game reaches it.
local LIBRARY_NEEDS = {
  { "Libs\\LibStub.lua" },
  { "Libs\\CallbackHandler-1.0.lua", "Libs\\LibStub.lua" },
  { "Libs\\LibDataBroker-1.1.lua", "Libs\\LibStub.lua", "Libs\\CallbackHandler-1.0.lua" },
  { "Libs\\LibDBIcon-1.0.lua", "Libs\\LibStub.lua", "Libs\\CallbackHandler-1.0.lua", "Libs\\LibDataBroker-1.1.lua" },
}
local place = {}
for index, file in ipairs(toc.files) do
  place[file] = place[file] or index
end
check("the .toc loads LibStub before anything else", toc.files[1] == "Libs\\LibStub.lua")
for _, library in ipairs(LIBRARY_NEEDS) do
  local met = place[library[1]] ~= nil
  for index = 2, #library do
    met = met and place[library[index]] ~= nil and place[library[index]] < place[library[1]]
  end
  check("the .toc loads " .. library[1] .. " after everything it needs", met)
end
local lastLibrary, firstOwn = 0, #toc.files + 1
for index, file in ipairs(toc.files) do
  if file:find("\\", 1, true) then
    lastLibrary = index
  else
    firstOwn = math.min(firstOwn, index)
  end
end
check("the .toc loads every library before the addon's own files", lastLibrary > 0 and lastLibrary < firstOwn)

-- Every file the .toc names is there, the libraries included.
for _, file in ipairs(toc.files) do
  local found = io.open(ADDON .. "/" .. file:gsub("\\", "/"))
  check("the .toc names a file that exists: " .. file, found ~= nil)
  if found then
    found:close()
  end
end

-- Errors the addon handed the game that no check expected.
end_scene()
for _, problem in ipairs(unseen) do
  io.write("unexpected error: ", problem, "\n")
end
check("no error went to the game's error handler that a check did not expect", #unseen == 0)
io.write(failures == 0 and "all checks passed\n" or (failures .. " checks failed\n"))
os.exit(failures == 0 and 0 or 1)
