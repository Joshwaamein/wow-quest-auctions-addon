-- The window opens with /qa, the minimap button, or the game's list of
-- addons by the minimap. /qa list puts the same list in chat, /qa search
-- looks the items up at the auction house, and accepting a quest says so at
-- once when one of its items has been seen.

local _, ns = ...

local PREFIX = "QuestAuctions: "
-- The quest log takes a moment to hold a new quest: seconds between looks,
-- and how many more looks follow the first.
local ACCEPT_STEP, ACCEPT_RETRIES = 0.5, 5

-- One item in words: how many are needed, and what was seen.
function ns.Describe(need)
  local lot = need.wanted and ("%dx %s"):format(need.wanted, need.name) or need.name
  if not need.price then
    return ("%s: not seen on the auction house"):format(lot)
  end
  return ("%s: seen at %s each, %s"):format(lot, ns.FormatMoney(need.price), ns.Ago(need.days))
end

ns.NOTHING = "No quest in your log asks for an item that can be bought."
ns.LOADING = "Some quests or items are still loading and will appear shortly."

-- The list as lines of text, for chat and for the window: a line for each
-- quest's title, then one for each of its items. A note comes first while
-- anything is still loading, since the list may then be short. An empty
-- list is one note, and says nothing to buy only when nothing is loading.
-- The second value is false while anything is still loading.
function ns.Lines()
  local lines = {}
  local quests, whole = ns.Needs()
  if not whole then
    table.insert(lines, { text = ns.LOADING, note = true })
  end
  for _, quest in ipairs(quests) do
    table.insert(lines, { text = quest.title, title = true })
    for _, need in ipairs(quest.needs) do
      table.insert(lines, { text = ns.Describe(need) })
    end
  end
  if #lines == 0 then
    table.insert(lines, { text = ns.NOTHING, note = true })
  end
  return lines, whole
end

local function List()
  for _, line in ipairs(ns.Lines()) do
    print((line.title or line.note) and (PREFIX .. line.text) or ("  " .. line.text))
  end
end

-- Looks every listed item up at the auction house, or says why it cannot.
-- While anything is still loading it searches what is known and says so.
function ns.SearchAll()
  local names, listed = {}, {}
  local quests, whole = ns.Needs()
  for _, quest in ipairs(quests) do
    for _, need in ipairs(quest.needs) do
      if not listed[need.name] then
        listed[need.name] = true
        table.insert(names, need.name)
      end
    end
  end
  if #names == 0 then
    print(PREFIX .. (whole and ns.NOTHING or ns.LOADING))
    return
  end
  local ran, why = ns.Search(names)
  if not ran then
    print(PREFIX .. why)
  elseif not whole then
    print(PREFIX .. "the list was not complete, as some quests or items were still loading. Search again shortly.")
  end
end

SLASH_QUESTAUCTIONS1 = "/qa"
SLASH_QUESTAUCTIONS2 = "/questauctions"
SlashCmdList.QUESTAUCTIONS = function(message)
  local word = message:lower():match("^%s*(%S*)")
  if word == "search" then
    ns.SearchAll()
  elseif word == "announce" then
    ns.SetOption("announce", not ns.Option("announce"))
    print(PREFIX .. "accepting a quest " .. (ns.Option("announce") and "is" or "is no longer") .. " announced.")
  elseif word == "list" then
    List()
  else
    ns.ToggleWindow()
  end
end

local Announce

local function AnnounceLater(questID, retries)
  C_Timer.After(ACCEPT_STEP, function()
    ns.Guarded(Announce, questID, retries)
  end)
end

-- Says which of a quest's items have been seen. While the quest log or the
-- game's item data is not ready it looks again a little later. After the
-- last look it says what it can, so a quest is announced once.
function Announce(questID, retries)
  local needs, ready = ns.QuestNeeds(questID)
  if not ready and retries > 0 then
    AnnounceLater(questID, retries - 1)
    return
  end
  for _, need in ipairs(needs) do
    if need.price then
      print(PREFIX .. ns.Describe(need))
    end
  end
end

-- Some clients send the quest's place in the log before its number, and
-- Forever sends the number alone, so the number is the last one given.
ns.On("QUEST_ACCEPTED", function(first, second)
  local questID = second or first
  if type(questID) ~= "number" or not ns.Option("announce") then
    return
  end
  AnnounceLater(questID, ACCEPT_RETRIES)
end)
