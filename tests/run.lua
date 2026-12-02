-- Runs the addon against a stand-in for the game client.
-- From the project root: lua5.1 tests/run.lua

local ADDON = "QuestAuctions"

local printed, ns, frames, timers, reported
local log, progress, asked, items, prices, ages, searched, priceListeners
local failures = 0

print = function(text) table.insert(printed, text) end

-- Frames and the text on them. Each keeps its own events, scripts, text and
-- whether it is shown. Calls that only change how a frame looks do nothing
-- here. A call this stand-in does not have fails, as a misspelt one would in
-- the game.
local named
local Widget = {}
Widget.__index = Widget
for _, method in ipairs({
  "SetSize", "SetPoint", "SetFrameStrata", "SetClampedToScreen", "SetMovable", "EnableMouse", "RegisterForDrag",
  "StartMoving", "StopMovingOrSizing", "SetJustifyH", "SetWordWrap", "SetValue",
}) do
  Widget[method] = function() end
end
local function new_widget()
  return setmetatable({ events = {}, scripts = {}, strings = {}, shown = true }, Widget)
end
function Widget:RegisterEvent(event) self.events[event] = true end
function Widget:UnregisterEvent(event) self.events[event] = nil end
function Widget:SetScript(script, fn) self.scripts[script] = fn end
function Widget:SetText(text) self.text = text end
function Widget:GetText() return self.text or "" end
function Widget:IsShown() return self.shown end
-- A new frame starts shown, and only a hidden one is told it has been shown.
function Widget:SetShown(shown)
  local was = self.shown
  self.shown = shown
  if shown and not was and self.scripts.OnShow then
    self.scripts.OnShow(self)
  end
end
function Widget:Show() self:SetShown(true) end
function Widget:Hide() self:SetShown(false) end
function Widget:CreateFontString()
  local text = new_widget()
  table.insert(self.strings, text)
  return text
end
-- A frame made from one of the game's templates has the parts it gives.
function CreateFrame(kind, name, _, template)
  local made = new_widget()
  made.kind = kind
  table.insert(frames, made)
  if name then
    named[name] = made
  end
  if template == "BasicFrameTemplateWithInset" then
    made.TitleText = new_widget()
  elseif template == "FauxScrollFrameTemplate" then
    made.ScrollBar = new_widget()
  end
  return made
end
UIParent = {}

-- The game's scrolling list: how far down it is, in rows, is kept on the
-- scroll frame, and scrolling runs what redraws the rows.
function FauxScrollFrame_GetOffset(scroll) return scroll.offset or 0 end
function FauxScrollFrame_SetOffset(scroll, offset) scroll.offset = offset end
function FauxScrollFrame_Update(scroll, total, shown) scroll.total, scroll.rowsShown = total, shown end
function FauxScrollFrame_OnVerticalScroll(scroll, value, rowHeight, redraw)
  scroll.offset = math.floor(value / rowHeight + 0.5)
  redraw()
end

-- The client only delivers an event to a frame that registered for it.
local function fire(event, ...)
  for _, made in ipairs(frames) do
    if made.events[event] then
      made.scripts.OnEvent(made, event, ...)
    end
  end
end

-- The game's error handler. What it is given is kept for the checks to read.
function geterrorhandler() return function(problem) table.insert(reported, problem) end end

-- Calls asked for after a delay run when the checks let the time pass.
C_Timer = { After = function(_, fn) table.insert(timers, fn) end }
local function pass_time()
  local due = timers
  timers = {}
  for _, fn in ipairs(due) do
    fn()
  end
end

-- The quest log. SECRET stands for a value the game will not let an addon read.
local SECRET = {}
function issecretvalue(value) return value == SECRET end
C_QuestLog = {
  GetNumQuestLogEntries = function() return #log end,
  GetInfo = function(index) return log[index] end,
  GetQuestObjectives = function(questID) return progress[questID] end,
}

-- QuestieDB. A quest it knows always gives a table of objectives, with the
-- item objectives third. One it does not know gives nothing.
LibQuestieDB = {
  Quest = {
    Get = function(questID, key)
      assert(key == "objectives")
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
}

-- Auctionator. Like the real calls, these reject a missing addon name or an
-- item number that is not a number.
local function called_properly(callerID, itemID)
  assert(type(callerID) == "string" and callerID ~= "" and type(itemID) == "number")
end
local auctionator = { API = { v1 = {
  GetAuctionPriceByItemID = function(callerID, itemID)
    called_properly(callerID, itemID)
    return prices[itemID]
  end,
  GetAuctionAgeByItemID = function(callerID, itemID)
    called_properly(callerID, itemID)
    return ages[itemID]
  end,
  MultiSearchExact = function(callerID, names)
    called_properly(callerID, 0)
    searched = names
  end,
  RegisterForDBUpdate = function(callerID, fn)
    called_properly(callerID, 0)
    assert(type(fn) == "function")
    table.insert(priceListeners, fn)
  end,
} } }

-- The libraries for the minimap button. They are only there when a check
-- supplies stand-ins for them. The stand-ins keep what the addon hands them.
local libraries

-- The game loads the files named in the .toc, in that order. The libraries
-- in it are not loaded here.
local function load_addon(saved)
  QuestAuctionsDB, SlashCmdList = saved, {}
  printed, ns, frames, timers, reported = {}, {}, {}, {}, {}
  log, progress, asked, items, prices, ages, searched = {}, {}, {}, {}, {}, {}, nil
  named, priceListeners, UISpecialFrames = {}, {}, {}
  Auctionator, AuctionHouseFrame = auctionator, nil
  local supplied = libraries
  LibStub = supplied and function(name) return supplied[name] end or nil
  for line in io.lines(ADDON .. "/" .. ADDON .. ".toc") do
    local file = line:match("^([%w_]+%.lua)%s*$")
    if file then
      assert(loadfile(ADDON .. "/" .. file))(ADDON, ns)
    end
  end
  fire("ADDON_LOADED", ADDON)
end

local function check(name, ok)
  if not ok then
    failures = failures + 1
  end
  io.write(ok and "ok    " or "FAIL  ", name, "\n")
end

-- True when a printed line contains text.
local function said(text)
  for _, line in ipairs(printed) do
    if line:find(text, 1, true) then
      return true
    end
  end
  return false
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

-- First load and the list
load_addon(nil)
check("first load starts with no choices made", type(QuestAuctionsDB.options) == "table"
  and next(QuestAuctionsDB.options) == nil)
SlashCmdList.QUESTAUCTIONS("list")
check("an empty quest log says there is nothing to buy", said("No quest in your log asks for an item"))

scene(nil)
local quests = ns.Needs()
local need = quests[1] and quests[1].needs[1] or {}
check("only the quest with an item that can be bought is listed, once",
  #quests == 1 and quests[1].questID == 101 and quests[1].title == "Wool Would Be Great")
check("a finished objective is left out and the other says how many are still needed",
  #quests[1].needs == 1 and need.itemID == 2592 and need.name == "Wool Cloth" and need.wanted == 6)
check("the price and age come from Auctionator", need.price == 350 and need.days == 0)
SlashCmdList.QUESTAUCTIONS("list")
check("/qa list names the quest and the item with its price",
  said("QuestAuctions: Wool Would Be Great") and said("6x Wool Cloth: seen at 0g 3s 50c each, today"))
check("items that bind when picked up or are quest items are never listed",
  not said("Soulbound Thing") and not said("Quest Thing"))

-- How old a price is, and no price at all
ages[2592] = 1
check("a price seen yesterday says so", ns.Describe(ns.Needs()[1].needs[1]):find("1 day ago", 1, true) ~= nil)
ages[2592] = 5
check("an older price gives its days", ns.Describe(ns.Needs()[1].needs[1]):find("5 days ago", 1, true) ~= nil)
ages[2592] = nil
check("a price with no day kept says some time ago",
  ns.Describe(ns.Needs()[1].needs[1]):find("some time ago", 1, true) ~= nil)
prices[2592] = nil
check("an item Auctionator has never seen says so",
  ns.Describe(ns.Needs()[1].needs[1]) == "6x Wool Cloth: not seen on the auction house")
Auctionator = nil
check("without Auctionator's prices an item counts as not seen", ns.Needs()[1].needs[1].price == nil)

-- What the game or QuestieDB cannot say
scene(nil)
items[2592].loaded = false
check("an item the game has not loaded is still listed, named by QuestieDB",
  ns.Needs()[1].needs[1].name == "Wool Cloth (database)")
items[2592].dbName = nil
check("with no name anywhere the item's number is given", ns.Needs()[1].needs[1].name == "item 2592")

scene(nil)
table.remove(progress[101])
local unmatched = ns.Needs()[1].needs
check("when the quest log and QuestieDB list different numbers of items, no count is given",
  #unmatched == 2 and unmatched[1].wanted == nil and ns.Describe(unmatched[1]):find("^Wool Cloth: ") ~= nil)

scene(nil)
progress[101][2].numFulfilled = SECRET
check("progress the game hides leaves the count out", ns.Needs()[1].needs[1].wanted == nil)
scene(nil)
log[2].title = SECRET
check("a hidden title is replaced by the quest's number", ns.Needs()[1].title == "quest 101")
log[2].questID, log[5].questID = SECRET, SECRET
check("a quest whose number is hidden is skipped", #ns.Needs() == 0)
scene(nil)
asked[101] = nil
check("a quest QuestieDB does not know is skipped", #ns.Needs() == 0)
asked[101] = {}
check("a quest with no item objectives is skipped", #ns.Needs() == 0)

-- Searching
scene(nil)
table.insert(log, { questID = 105, title = "More Wool" })
asked[105] = { nil, nil, { { 2592, nil, 0 } } }
progress[105] = { { type = "item", numRequired = 3, numFulfilled = 0, finished = false } }
SlashCmdList.QUESTAUCTIONS("search")
check("/qa search with the auction house closed asks for it to be opened",
  searched == nil and said("open the auction house first"))
AuctionHouseFrame = { IsShown = function() return true end }
SlashCmdList.QUESTAUCTIONS(" Search ")
check("/qa search hands Auctionator each item's name once", #searched == 1 and searched[1] == "Wool Cloth")

-- Accepting a quest
scene(nil)
fire("QUEST_ACCEPTED", 101)
check("nothing is said the moment a quest is accepted", #printed == 0)
pass_time()
check("a moment later the item seen on the auction house is announced",
  #printed == 1 and said("QuestAuctions: 6x Wool Cloth: seen at 0g 3s 50c each, today"))
printed = {}
fire("QUEST_ACCEPTED", 3, 101)
pass_time()
check("a client that sends the log index first is understood", #printed == 1)
printed, prices[2592] = {}, nil
fire("QUEST_ACCEPTED", 101)
pass_time()
check("an item not seen on the auction house is not announced", #printed == 0)
prices[2592] = 350
SlashCmdList.QUESTAUCTIONS("announce")
printed = {}
fire("QUEST_ACCEPTED", 101)
pass_time()
check("/qa announce switches the announcement off and the choice is saved",
  #printed == 0 and QuestAuctionsDB.options.announce == false)
scene(QuestAuctionsDB)
fire("QUEST_ACCEPTED", 101)
pass_time()
check("the choice is kept at the next load", #printed == 0)
check("nothing failed", #reported == 0)

-- The window
local function button(text)
  for _, made in ipairs(frames) do
    if made.kind == "Button" and made:GetText():find(text, 1, true) then
      return made
    end
  end
end
local function row(index) return named.QuestAuctionsWindow.strings[index]:GetText() end

scene(nil)
fire("PLAYER_LOGIN")
check("no window is built until it is asked for", named.QuestAuctionsWindow == nil)
SlashCmdList.QUESTAUCTIONS("")
local window = named.QuestAuctionsWindow
check("/qa opens a window with the addon's name, which the Escape key closes",
  window.shown and window.TitleText:GetText() == ADDON and UISpecialFrames[1] == "QuestAuctionsWindow")
check("the window lists the quest in gold and its item under it",
  row(1) == "|cffffd100Wool Would Be Great|r" and row(2) == "    6x Wool Cloth: seen at 0g 3s 50c each, today"
    and row(3) == "")
prices[2592] = 400
fire("QUEST_LOG_UPDATE")
check("the list is redrawn when the quest log changes", row(2):find("0g 4s 0c", 1, true) ~= nil)
prices[2592] = 500
priceListeners[1]()
check("and when Auctionator takes in new prices", #priceListeners == 1 and row(2):find("0g 5s 0c", 1, true) ~= nil)

button("Announce").scripts.OnClick()
check("the announce button switches the announcement off and says so",
  button("Announce"):GetText() == "Announce: off" and QuestAuctionsDB.options.announce == false)
button("Search").scripts.OnClick()
check("the search button with the auction house closed asks for it to be opened",
  searched == nil and said("open the auction house first"))
AuctionHouseFrame = { IsShown = function() return true end }
button("Search").scripts.OnClick()
check("with it open the search button hands Auctionator the items", #searched == 1 and searched[1] == "Wool Cloth")

SlashCmdList.QUESTAUCTIONS("")
check("/qa again closes the window", not window.shown)
prices[2592] = 600
fire("QUEST_LOG_UPDATE")
check("a closed window is not redrawn", row(2):find("0g 5s 0c", 1, true) ~= nil)
QuestAuctions_OnAddonCompartmentClick()
check("the game's list of addons opens it, up to date", window.shown and row(2):find("0g 6s 0c", 1, true) ~= nil)

-- More lines than the window has rows
log = {}
for index = 1, 25 do
  table.insert(log, { questID = 200 + index, title = "Quest " .. index })
  asked[200 + index] = { nil, nil, { { 2592, nil, 0 } } }
  progress[200 + index] = { { type = "item", numRequired = 1, numFulfilled = 0, finished = false } }
end
fire("QUEST_LOG_UPDATE")
local scroll
for _, made in ipairs(frames) do
  scroll = made.kind == "ScrollFrame" and made or scroll
end
check("the scroll bar is told how many lines there are", scroll.total == 50 and scroll.rowsShown == 18)
scroll.scripts.OnVerticalScroll(scroll, 32)
check("scrolling moves the list down", row(1) == "|cffffd100Quest 2|r")
window:Hide()
window:Show()
check("opening the window again starts at the top", row(1) == "|cffffd100Quest 1|r")
log = {}
fire("QUEST_LOG_UPDATE")
check("with nothing to buy the window says so", row(1) == ns.NOTHING and row(2) == "")
check("nothing failed in the window", #reported == 0)

-- The minimap button. The stand-ins keep what the addon hands the libraries.
-- They are not the libraries.
do
  local icon, made = nil, 0
  libraries = {
    ["LibDataBroker-1.1"] = { NewDataObject = function(_, _, object) return object end },
    ["LibDBIcon-1.0"] = {
      IsRegistered = function() return icon ~= nil end,
      Register = function(_, name, object, db)
        icon, made = { name = name, object = object, db = db }, made + 1
      end,
    },
  }
  scene({ options = {}, minimap = "not a table" })
  fire("PLAYER_LOGIN")
  icon = icon or { object = { OnClick = function() end, OnTooltipShow = function() end } }
  check("a button is put on the minimap, and where it sits is kept with the choices",
    icon.name == ADDON and type(QuestAuctionsDB.minimap) == "table" and icon.db == QuestAuctionsDB.minimap
      and type(icon.object.icon) == "string")
  local tip = {}
  icon.object.OnTooltipShow({ AddLine = function(_, text) table.insert(tip, text) end })
  check("pointing at the button names the addon and says what a click does",
    tip[1] == ADDON and tip[2] ~= nil and tip[2]:find("Click", 1, true) ~= nil)
  icon.object.OnClick()
  local opened = named.QuestAuctionsWindow or new_widget()
  check("clicking the minimap button opens the window", named.QuestAuctionsWindow ~= nil and opened.shown)
  icon.object.OnClick()
  check("clicking it again closes the window", not opened.shown)
  fire("PLAYER_LOGIN")
  check("the button is only made once", made == 1)
  check("nothing failed with the minimap button", #reported == 0)
  libraries = nil
end

-- Every file the .toc names is there, the libraries included.
for line in io.lines(ADDON .. "/" .. ADDON .. ".toc") do
  local file = line:match("^([%w_%.%-\\]+%.lua)%s*$")
  if file then
    local found = io.open(ADDON .. "/" .. file:gsub("\\", "/"))
    check("the .toc names a file that exists: " .. file, found ~= nil)
    if found then
      found:close()
    end
  end
end
io.write(failures == 0 and "all checks passed\n" or (failures .. " checks failed\n"))
os.exit(failures == 0 and 0 or 1)
