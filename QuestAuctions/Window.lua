-- The list in a window of its own, a button on the minimap that opens it,
-- and the addon's place in the game's list of addons by the minimap. The
-- window is built the first time it is asked for.

local _, ns = ...

local NAME = ns.NAME
local ROWS, ROW_HEIGHT = 18, 16
local WIDTH, HEIGHT = 520, 380
local ICON = "Interface\\Icons\\INV_Misc_Note_01"
local REFRESH_WAIT = 0.2 -- Seconds, for a run of quest log changes to end.

local window, scroll, announce
local rows, lines = {}, {}
local outOfDate = false
local RefreshSoon

local function ShowRows()
  local offset = FauxScrollFrame_GetOffset(scroll)
  for index, row in ipairs(rows) do
    row:SetText(lines[offset + index] or "")
  end
  -- Shows the scroll bar only when there are more lines than rows.
  FauxScrollFrame_Update(scroll, #lines, ROWS, ROW_HEIGHT)
end

-- One line as the window shows it. A quest's title is in gold, and its
-- items sit under it, set in from the left. A note is left as it is.
local function Shown(line)
  if line.title then
    return ("|cffffd100%s|r"):format(line.text)
  elseif line.note then
    return line.text
  end
  return "    " .. line.text
end

-- Fills the window in from the quest log as it stands now.
local function Refresh()
  lines = {}
  local found, whole = ns.Lines()
  for _, line in ipairs(found) do
    table.insert(lines, Shown(line))
  end
  announce:SetText(ns.Option("announce") and "Announce: on" or "Announce: off")
  ShowRows()
  if not whole then
    -- The wait for a quest's rows, and for an item the game gives no answer
    -- for, ends by the clock, and the game may say nothing when it does.
    -- One more look a little later lets the loading line go by itself.
    RefreshSoon()
  end
end

local function Button(text, fromLeft, onClick)
  local button = CreateFrame("Button", nil, window, "UIPanelButtonTemplate")
  button:SetSize(170, 22)
  button:SetPoint("TOPLEFT", fromLeft, -32)
  button:SetText(text)
  button:SetScript("OnClick", onClick)
  return button
end

local function Build()
  window = CreateFrame("Frame", "QuestAuctionsWindow", UIParent, "BasicFrameTemplateWithInset")
  window:SetSize(WIDTH, HEIGHT)
  window:SetPoint("CENTER")
  window:SetFrameStrata("HIGH")
  window:SetClampedToScreen(true)
  window:SetMovable(true)
  window:EnableMouse(true)
  window:RegisterForDrag("LeftButton")
  window:SetScript("OnDragStart", window.StartMoving)
  window:SetScript("OnDragStop", window.StopMovingOrSizing)
  window.TitleText:SetText(NAME)
  -- The Escape key closes the windows named in this list.
  table.insert(UISpecialFrames, "QuestAuctionsWindow")

  for index = 1, ROWS do
    local row = window:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row:SetPoint("TOPLEFT", 16, -44 - index * ROW_HEIGHT)
    row:SetSize(WIDTH - 56, ROW_HEIGHT)
    row:SetJustifyH("LEFT")
    row:SetWordWrap(false)
    rows[index] = row
  end
  scroll = CreateFrame("ScrollFrame", nil, window, "FauxScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -60)
  scroll:SetPoint("BOTTOMRIGHT", -34, 12)
  scroll:SetScript("OnVerticalScroll", function(_, value)
    FauxScrollFrame_OnVerticalScroll(scroll, value, ROW_HEIGHT, ShowRows)
  end)

  Button("Search auction house", 14, ns.SearchAll)
  announce = Button("", 190, function()
    ns.SetOption("announce", not ns.Option("announce"))
    Refresh()
  end)

  window:SetScript("OnShow", function()
    -- Opened afresh, the list starts at its top.
    FauxScrollFrame_SetOffset(scroll, 0)
    scroll.ScrollBar:SetValue(0)
    Refresh()
  end)
  -- A new frame starts shown. Hidden here, showing it fills in the list.
  window:Hide()
end

-- Opens the window, or closes it when it is open.
function ns.ToggleWindow()
  if not window then
    Build()
  end
  window:SetShown(not window:IsShown())
end

-- The list is kept up to date while it is on show.
local function RefreshIfOpen()
  if window and window:IsShown() then
    Refresh()
  end
end

-- The quest log says it has changed many times in a moment. The list is
-- marked out of date and drawn once, a little later, for all of them. A
-- window that is closed needs nothing: opening it fills it in.
function RefreshSoon()
  if outOfDate or not (window and window:IsShown()) then
    return
  end
  outOfDate = true
  C_Timer.After(REFRESH_WAIT, function()
    outOfDate = false
    ns.Guarded(RefreshIfOpen)
  end)
end

ns.On("QUEST_LOG_UPDATE", RefreshSoon)

-- The game's answer for an item the addon asked it to load changes the list.
ns.OnItemAnswered(RefreshSoon)

-- Some clients cannot be asked to load an item, and so never answer. The
-- game says this each time any item's data has come in, on every client and
-- for every addon's items, so only an item this list waits for is acted on.
ns.On("GET_ITEM_INFO_RECEIVED", function(itemID)
  if ns.Awaited(itemID) then
    RefreshSoon()
  end
end)

-- A button on the minimap, made the way the other addons make theirs. Where
-- it has been dragged to is kept with the addon's choices.
ns.On("PLAYER_LOGIN", function()
  local broker = LibStub and LibStub("LibDataBroker-1.1", true)
  local icons = LibStub and LibStub("LibDBIcon-1.0", true)
  if not broker or not icons or icons:IsRegistered(NAME) then
    return
  end
  local launcher = broker:NewDataObject(NAME, {
    type = "launcher",
    label = NAME,
    icon = ICON,
    OnClick = function()
      ns.ToggleWindow()
    end,
    OnTooltipShow = function(tooltip)
      tooltip:AddLine(NAME)
      tooltip:AddLine("Click to see which quest items the auction house has had.", 1, 1, 1)
    end,
  })
  -- The broker gives nothing when another addon already uses the name.
  if not launcher then
    return
  end
  if type(QuestAuctionsDB.minimap) ~= "table" then
    QuestAuctionsDB.minimap = {}
  end
  icons:Register(NAME, launcher, QuestAuctionsDB.minimap)
end)

-- Listened for apart from the minimap button, and after it, so that a
-- failure in Auctionator cannot leave the button out.
ns.On("PLAYER_LOGIN", function()
  ns.OnPrices(RefreshIfOpen)
end)

-- Named in the .toc file, which puts the addon in the game's list of addons
-- by the minimap. Clicking it there calls this.
function QuestAuctions_OnAddonCompartmentClick()
  ns.ToggleWindow()
end
