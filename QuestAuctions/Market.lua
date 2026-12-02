-- What Auctionator's record of auction house prices says about an item.
-- Auctionator fills that record from scans and searches, so this is what
-- was last seen there, not what is for sale at this moment.

local _, ns = ...

local function Api()
  return Auctionator and Auctionator.API and Auctionator.API.v1
end

-- The lowest price last seen for one of the item, in copper, and how many
-- days ago it was seen. Nothing when Auctionator has never seen the item.
-- The days are nil when Auctionator no longer keeps the day it was seen.
function ns.Seen(itemID)
  local api = Api()
  if not api then
    return nil
  end
  local price = api.GetAuctionPriceByItemID(ns.NAME, itemID)
  if not price then
    return nil
  end
  return price, api.GetAuctionAgeByItemID(ns.NAME, itemID)
end

-- Calls fn each time Auctionator has taken in new prices.
function ns.OnPrices(fn)
  local api = Api()
  if api and api.RegisterForDBUpdate then
    api.RegisterForDBUpdate(ns.NAME, function()
      ns.Guarded(fn)
    end)
  end
end

-- "today", "1 day ago", "5 days ago", or words for an unknown day.
function ns.Ago(days)
  if not days then
    return "some time ago"
  elseif days <= 0 then
    return "today"
  elseif days == 1 then
    return "1 day ago"
  end
  return ("%d days ago"):format(days)
end

local function OnShow(frame)
  return frame ~= nil and frame:IsShown()
end

-- Auctionator refuses a name wrapped in double quotes, and reads ; and ^ as
-- part of its own search wording, not as part of a name.
local function CanBeSearched(name)
  return not name:find('^%s*".*"%s*$') and not name:find("[;^]")
end

-- Searches the auction house for the named items, in Auctionator's Shopping
-- tab. True when the search ran. Otherwise false, and why in words. The
-- game has one auction house window or the other, depending on the client.
function ns.Search(names)
  local api = Api()
  if not api then
    return false, "Auctionator's search is not there."
  end
  if not OnShow(AuctionHouseFrame) and not OnShow(AuctionFrame) then
    return false, "open the auction house first, then search again."
  end
  local accepted = {}
  for _, name in ipairs(names) do
    if CanBeSearched(name) then
      table.insert(accepted, name)
    end
  end
  if #accepted == 0 then
    return false, "none of the item names can be searched for."
  end
  -- Auctionator raises an error for anything else it will not search.
  local ok, problem = pcall(api.MultiSearchExact, ns.NAME, accepted)
  if not ok then
    return false, "Auctionator could not search: " .. tostring(problem)
  end
  return true
end
