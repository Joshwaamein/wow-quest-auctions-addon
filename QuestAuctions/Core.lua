-- QuestAuctions says which items your quests ask for have been seen on the
-- auction house. This file holds what the other files share: the saved
-- choices and the game events they listen for.

local addonName, ns = ...

ns.NAME = addonName

local handlers = {}
local frame = CreateFrame("Frame")
local loaded = false

-- Calls handler with the event's arguments each time the game fires event.
function ns.On(event, handler)
  handlers[event] = handlers[event] or {}
  table.insert(handlers[event], handler)
  if loaded then
    -- Asked for after the addon has loaded, the event is listened for at once.
    -- The game raises an error for an event it does not have.
    ns.Guarded(frame.RegisterEvent, frame, event)
  end
end

-- Choices kept between sessions. One never set starts switched on.
function ns.Option(name)
  local chosen = QuestAuctionsDB.options[name]
  if chosen == nil then
    return true
  end
  return chosen
end

function ns.SetOption(name, on)
  QuestAuctionsDB.options[name] = on
end

function ns.FormatMoney(copper)
  return ("%dg %ds %dc"):format(math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100)
end

-- Runs fn so that a failure is passed to the game's error handler and does
-- not stop the caller.
function ns.Guarded(fn, ...)
  local ok, problem = pcall(fn, ...)
  if not ok then
    geterrorhandler()(problem)
  end
end

frame:RegisterEvent("ADDON_LOADED")
frame:SetScript("OnEvent", function(self, event, ...)
  if event ~= "ADDON_LOADED" then
    for _, handler in ipairs(handlers[event] or {}) do
      ns.Guarded(handler, ...)
    end
  elseif ... == addonName then
    -- Saved data only exists from this point, so nothing listens before it.
    if type(QuestAuctionsDB) ~= "table" then
      QuestAuctionsDB = {}
    end
    if type(QuestAuctionsDB.options) ~= "table" then
      QuestAuctionsDB.options = {}
    end
    self:UnregisterEvent("ADDON_LOADED")
    loaded = true
    for name in pairs(handlers) do
      -- The game raises an error for an event it does not have.
      ns.Guarded(self.RegisterEvent, self, name)
    end
  end
end)
