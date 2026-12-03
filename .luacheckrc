std = "lua51"

-- Other people's libraries, kept as they were published. The dist folder is
-- not part of the project: it holds release zips and copies of saved files.
exclude_files = { "QuestAuctions/Libs", "dist" }

-- The parts of the game and of Auctionator the addon uses. Each is listed
-- by name, so a misspelt one is reported and not left to fail in the game.
files["QuestAuctions"] = {
  read_globals = {
    Auctionator = { fields = { API = { fields = { v1 = { fields = {
      "GetAuctionAgeByItemID", "GetAuctionPriceByItemID", "MultiSearchExact", "RegisterForDBUpdate",
    } } } } } },
    C_Item = { fields = { "GetItemInfo", "GetItemNameByID", "RequestLoadItemDataByID" } },
    C_QuestLog = { fields = { "GetInfo", "GetNumQuestLogEntries", "GetQuestObjectives" } },
    C_Timer = { fields = { "After" } },
    Enum = { fields = { ItemBind = { fields = { "OnAcquire", "Quest" } } } },
    LibQuestieDB = { fields = { Item = { fields = { "Get" } }, Quest = { fields = { "Get" } } } },
    "AuctionFrame", "AuctionHouseFrame", "CreateFrame", "GetTime", "geterrorhandler", "issecrettable",
    "issecretvalue",
    "FauxScrollFrame_GetOffset", "FauxScrollFrame_OnVerticalScroll", "FauxScrollFrame_SetOffset",
    "FauxScrollFrame_Update", "LibStub", "UIParent", "UISpecialFrames",
  },
  globals = {
    "QuestAuctionsDB", "QuestAuctions_OnAddonCompartmentClick", "SLASH_QUESTAUCTIONS1", "SLASH_QUESTAUCTIONS2",
    "SlashCmdList",
  },
}

-- The tests stand in for the game client, so they define its API. They
-- also replace type, to see what the addon asks of a hidden value.
files["tests"] = {
  globals = {
    "Auctionator", "AuctionFrame", "AuctionHouseFrame", "C_Item", "C_QuestLog", "C_Timer", "CreateFrame", "Enum",
    "GetTime",
    "LibQuestieDB", "QuestAuctionsDB", "SlashCmdList", "geterrorhandler", "issecrettable", "issecretvalue", "print",
    "FauxScrollFrame_GetOffset", "FauxScrollFrame_OnVerticalScroll", "FauxScrollFrame_SetOffset",
    "FauxScrollFrame_Update", "LibStub", "QuestAuctions_OnAddonCompartmentClick", "SLASH_QUESTAUCTIONS1",
    "SLASH_QUESTAUCTIONS2", "UIParent", "UISpecialFrames", "type",
  },
}
