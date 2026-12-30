-- Synthetic account SavedVariables fixture — FICTIONAL DATA ONLY.
-- Used by tests/whispers_session_stamp_spec.lua (S1): W.Enable must run with a
-- real-shaped account store (settings / conversations / threads) and no `os`
-- table. Every name, realm and message here is invented; nothing in this file
-- is copied from a player's client SavedVariables dump.

MightiePackWhisperDB = {
  schemaVersion = 1,
  settings = {
    maxMessagesPerConversation = 200,
    maxConversations = 100,
    maxThreads = 50,
    conversationMaxAge = 2592000,
    messageMaxAge = 2592000,
    sentSound = "chime",
    flashTaskbarOnWhisper = true,
    escClosesWindow = true,
  },
  conversations = {
    ["wow::WOW::alice"] = {
      conversationKey = "wow::WOW::alice",
      channel = "WOW",
      displayName = "Alice",
      contactDisplayName = "Alice",
      className = "Mage",
      classTag = "MAGE",
      raceName = "Human",
      raceTag = "Human",
      factionName = "Alliance",
      realmName = "TestRealm",
      unreadCount = 1,
      unreadActivityCount = 1,
      lastActivityAt = 1700000100,
      lastPreview = "hello from the fixture",
    },
  },
  threads = {
    ["bnet::BN::bob#1234"] = {
      threadKey = "bnet::BN::bob#1234",
      schemaVersion = 1,
      updatedAt = 1700000200,
      lines = {
        {
          id = "1",
          direction = "in",
          kind = "user",
          lineID = 1,
          channel = "BN",
          playerName = "Bob#1234",
          text = "fixture hello",
          sentAt = 1700000200,
        },
      },
    },
  },
}
