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

-- Searches the auction house for the named items, in Auctionator's Shopping
-- tab. False when the auction house is not open.
function ns.Search(names)
  local api = Api()
  if not api or not AuctionHouseFrame or not AuctionHouseFrame:IsShown() then
    return false
  end
  api.MultiSearchExact(ns.NAME, names)
  return true
end
