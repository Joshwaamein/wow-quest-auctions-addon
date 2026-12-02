std = "lua51"

-- Other people's libraries, kept as they were published.
exclude_files = { "QuestAuctions/Libs" }

files["QuestAuctions"] = {
  read_globals = {
    "Auctionator", "AuctionFrame", "AuctionHouseFrame", "C_Item", "C_QuestLog", "C_Timer", "CreateFrame", "Enum",
    "LibQuestieDB", "geterrorhandler", "issecrettable", "issecretvalue",
    "FauxScrollFrame_GetOffset", "FauxScrollFrame_OnVerticalScroll", "FauxScrollFrame_SetOffset",
    "FauxScrollFrame_Update", "LibStub", "UIParent", "UISpecialFrames",
  },
  globals = {
    "QuestAuctionsDB", "QuestAuctions_OnAddonCompartmentClick", "SLASH_QUESTAUCTIONS1", "SLASH_QUESTAUCTIONS2",
    "SlashCmdList",
  },
}

-- The tests stand in for the game client, so they define its API.
files["tests"] = {
  globals = {
    "Auctionator", "AuctionFrame", "AuctionHouseFrame", "C_Item", "C_QuestLog", "C_Timer", "CreateFrame", "Enum",
    "LibQuestieDB", "QuestAuctionsDB", "SlashCmdList", "geterrorhandler", "issecrettable", "issecretvalue", "print",
    "FauxScrollFrame_GetOffset", "FauxScrollFrame_OnVerticalScroll", "FauxScrollFrame_SetOffset",
    "FauxScrollFrame_Update", "LibStub", "QuestAuctions_OnAddonCompartmentClick", "UIParent", "UISpecialFrames",
  },
}
