-- The /qa command lists the items your quests still ask for and what the
-- auction house was last seen to have. /qa search looks them up there.
-- Accepting a quest says so at once when one of its items has been seen.

local _, ns = ...

local PREFIX = "QuestAuctions: "
local ACCEPT_WAIT = 1 -- Seconds, for the quest log to hold the new quest.

-- One item in words: how many are needed, and what was seen.
function ns.Describe(need)
  local lot = need.wanted and ("%dx %s"):format(need.wanted, need.name) or need.name
  if not need.price then
    return ("%s: not seen on the auction house"):format(lot)
  end
  return ("%s: seen at %s each, %s"):format(lot, ns.FormatMoney(need.price), ns.Ago(need.days))
end

local function List()
  local quests = ns.Needs()
  if #quests == 0 then
    print(PREFIX .. "no quest in your log asks for an item that can be bought.")
    return
  end
  for _, quest in ipairs(quests) do
    print(PREFIX .. quest.title)
    for _, need in ipairs(quest.needs) do
      print("  " .. ns.Describe(need))
    end
  end
end

local function Search()
  local names, listed = {}, {}
  for _, quest in ipairs(ns.Needs()) do
    for _, need in ipairs(quest.needs) do
      if not listed[need.name] then
        listed[need.name] = true
        table.insert(names, need.name)
      end
    end
  end
  if #names == 0 then
    print(PREFIX .. "no quest in your log asks for an item that can be bought.")
  elseif not ns.Search(names) then
    print(PREFIX .. "open the auction house first, then type /qa search.")
  end
end

SLASH_QUESTAUCTIONS1 = "/qa"
SLASH_QUESTAUCTIONS2 = "/questauctions"
SlashCmdList.QUESTAUCTIONS = function(message)
  local word = message:lower():match("^%s*(%S*)")
  if word == "search" then
    Search()
  elseif word == "announce" then
    ns.SetOption("announce", not ns.Option("announce"))
    print(PREFIX .. "accepting a quest " .. (ns.Option("announce") and "is" or "is no longer") .. " announced.")
  else
    List()
  end
end

-- Some clients send the quest's place in the log before its number, and
-- Forever sends the number alone, so the number is the last one given.
ns.On("QUEST_ACCEPTED", function(first, second)
  local questID = second or first
  if type(questID) ~= "number" or not ns.Option("announce") then
    return
  end
  C_Timer.After(ACCEPT_WAIT, function()
    ns.Guarded(function()
      for _, need in ipairs(ns.QuestNeeds(questID)) do
        if need.price then
          print(PREFIX .. ns.Describe(need))
        end
      end
    end)
  end)
end)
