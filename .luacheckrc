std = "lua51"

files["QuestAuctions"] = {
  read_globals = {
    "Auctionator", "AuctionHouseFrame", "C_Item", "C_QuestLog", "C_Timer", "CreateFrame", "Enum",
    "LibQuestieDB", "geterrorhandler", "issecretvalue",
  },
  globals = {
    "QuestAuctionsDB", "SLASH_QUESTAUCTIONS1", "SLASH_QUESTAUCTIONS2", "SlashCmdList",
  },
}

-- The tests stand in for the game client, so they define its API.
files["tests"] = {
  globals = {
    "Auctionator", "AuctionHouseFrame", "C_Item", "C_QuestLog", "C_Timer", "CreateFrame", "Enum",
    "LibQuestieDB", "QuestAuctionsDB", "SlashCmdList", "geterrorhandler", "issecretvalue", "print",
  },
}
