-- whispers_one_contact_spec.lua — Bundle A-1: one person, one contact.
--
-- Jeremy's live catch (Dec 28 2026, 19:53 ET): a Battle.net friend and their
-- characters were split into separate rail entries and separate threads
-- (Hellswarden the account vs Crushin Waves the warrior). The original
-- WhisperMessenger keeps character whispers and Battle.net friend whispers in
-- ONE list entry and ONE thread per person.
--
-- Canonical thread: the Battle.net account key `bnet::BN::<lowercased tag>`
-- (Identity.BuildConversationKey) — history follows the account across the
-- friend's characters. The only link that merges anything is the one the
-- CLIENT asserts: a character GUID -> Battle.net account info
-- (C_BattleNet.GetAccountInfoByGUID, or a friend-list gameAccountInfo whose
-- playerGuid is that GUID) carrying a resolved BattleTag. Unknown link, a
-- missing BattleTag or the player's own character/account => nothing merges.
--
-- Pins:
--   A1  a character whisper from a BNet friend's character resolves to the
--       account's conversation key; a saved split (both threads present)
--       merges: history kept in chronological order, ids deduped, unread
--       summed, pin/note/nickname/sortOrder carried, the character thread
--       retires, ONE conversation/rail row left; the active selection follows
--       the merge;
--   A2  a second load changes nothing (idempotent; the saved state is
--       byte-for-byte the same state after a second sweep and a second Enable);
--   A3  saved split threads merge on load (Enable) and on PLAYER_ENTERING_WORLD;
--   A4  fail closed: no client link (missing API, nil answer, no/empty/secret
--       BattleTag), the player's own character/account, and a different
--       person's character all leave the threads alone — never merge across
--       people; the friend-list fallback resolves by gameAccountInfo.playerGuid;
--   A5  a character whisper from a linked character with NO Battle.net thread
--       yet creates the account's thread (account identity) and moves the
--       character thread in; BN-first then character is the same one thread;
--   A6  after the merge, a Battle.net whisper and a character whisper (another
--       character of the same account) both land in the one thread — both
--       messages, no new character thread;
--   A7  the character's line keeps the character's name and class on the
--       bubble while the thread keeps the account identity (displayName =
--       BattleTag, channel BN, battleTag, bnetAccountID) — replies go out over
--       Battle.net exactly as before (Send.lua untouched);
--   A8  rail/display: ONE row per person, name = the BattleTag through the
--       existing DisplayName rule (#number hidden unless two friends share
--       the name part), class icon/colour data (classTag) kept;
--   A9  no Send routing change: a send from the merged thread calls
--       BNSendWhisper with the live account id (never SendChatMessage), and an
--       unlinked character thread still sends by character whisper;
--   A10 the comm side channel still finds the merged thread: a chat addon
--       message from the friend's character resolves to the account's thread
--       (conversation.characterNames);
--   A11 the "+ New" draft flow: typing a linked character's name, sending, and
--       the echo migrating the held thread onto the account key keeps one
--       thread (wireId intact), moves the active selection, and lands a reply
--       in the same thread.
--
-- Run from the repo root:  lua5.1 tests/whispers_one_contact_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)[/\\]tests[/\\][^/\\]+$") or "."

local failed, checks = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

local H = dofile(root .. "/tests/support/whispers.lua")
local pkg, W = H.Load(root)
local Store = W.Store
local Ingest = W.Ingest
local Identity = W.Identity

local WOW_KEY = "wow::WOW::crushin waves"
local BN_KEY = "bnet::BN::hellswarden#1234"
local BOB_WOW_KEY = "wow::WOW::bob"
local BOB_BN_KEY = "bnet::BN::otherfriend#9999"

local function whisperArgs(text, name, lineID, guid)
  return text, name, "Common", nil, nil, nil, 0, 0, "", 0, lineID, guid
end

local function bnArgs(text, name, lineID, guid, bnetAccountID)
  return text, name, "Common", nil, nil, nil, 0, 0, "", 0, lineID, guid, bnetAccountID
end

-- ── The client's Battle.net surface ─────────────────────────────────────────
-- Hellswarden#1234 (account 40): the account whose warrior Crushin Waves
-- (Player-1-40) whispered. A second character (Secondwind, Player-1-41) sits
-- on the same account. OtherFriend#9999 (account 55) is a different person.
local function hellswardenInfo()
  return {
    battleTag = "Hellswarden#1234",
    bnetAccountID = 40,
    accountName = "Hellswarden",
    isOnline = true,
    gameAccountInfo = {
      characterName = "Crushin Waves", realmName = "Whitemane", realmDisplayName = "Whitemane",
      playerGuid = "Player-1-40", className = "Warrior", raceName = "Orc",
      factionName = "Horde", isOnline = true,
    },
  }
end

local function secondwindInfo()
  return {
    battleTag = "Hellswarden#1234",
    bnetAccountID = 40,
    accountName = "Hellswarden",
    isOnline = true,
    gameAccountInfo = {
      characterName = "Secondwind", realmName = "Whitemane", realmDisplayName = "Whitemane",
      playerGuid = "Player-1-41", className = "Warrior", raceName = "Orc",
      factionName = "Horde", isOnline = true,
    },
  }
end

local function otherFriendInfo()
  return {
    battleTag = "OtherFriend#9999",
    bnetAccountID = 55,
    accountName = "OtherFriend",
    isOnline = true,
    gameAccountInfo = {
      characterName = "Bob", realmName = "Whitemane", realmDisplayName = "Whitemane",
      playerGuid = "Player-1-55", className = "Mage", raceName = "Human",
      factionName = "Alliance", isOnline = true,
    },
  }
end

local function ownAccountInfo()
  return {
    battleTag = "Tester#0001",
    bnetAccountID = 14,
    accountName = "Tester",
    isOnline = true,
    gameAccountInfo = {
      characterName = "Tester", realmName = "Testrealm", realmDisplayName = "Testrealm",
      playerGuid = "Player-1-1", className = "Mage", raceName = "Human",
      factionName = "Alliance", isOnline = true,
    },
  }
end

local function friendGateway()
  local api = { sends = {}, accountUp = true, byGuidCalls = 0 }
  api.GetAccountInfoByGUID = function(guid)
    api.byGuidCalls = api.byGuidCalls + 1
    if not api.accountUp then
      return nil
    end
    if guid == "Player-1-40" then
      return hellswardenInfo()
    end
    if guid == "Player-1-41" then
      return secondwindInfo()
    end
    if guid == "Player-1-55" then
      return otherFriendInfo()
    end
    if guid == "Player-1-1" then
      return ownAccountInfo()
    end
    return nil
  end
  api.GetAccountInfoByID = function(id)
    if not api.accountUp then
      return nil
    end
    if id == 40 then
      return hellswardenInfo()
    end
    if id == 55 then
      return otherFriendInfo()
    end
    if id == 14 then
      return ownAccountInfo()
    end
    return nil
  end
  api.SendWhisper = function(id, text)
    api.sends[#api.sends + 1] = { id = id, text = text }
    return true
  end
  return api
end

local function playerInfoFor(guid)
  if guid == "Player-1-40" or guid == "Player-1-41" then
    return "Warrior", "WARRIOR", "Orc", "Orc"
  end
  if guid == "Player-1-55" then
    return "Mage", "MAGE", "Human", "Human"
  end
  if guid == "Player-1-1" then
    return "Mage", "MAGE", "Human", "Human"
  end
  return nil
end

-- ── Seeding helpers ─────────────────────────────────────────────────────────
local function seed(runtime, key, fields, messages)
  local conversation = Store.NewRecord.New(key, fields)
  for field, value in pairs(fields) do
    conversation[field] = value
  end
  conversation.messages = messages or {}
  runtime.store.conversations[key] = conversation
  return conversation
end

-- The split as it exists in Jeremy's saved data: the warrior's character
-- thread and the account's Battle.net thread, both holding history.
local function seedSplit(runtime)
  seed(runtime, WOW_KEY, {
    channel = "WOW", displayName = "Crushin Waves", contactDisplayName = "Crushin Waves",
    guid = "Player-1-40", className = "Warrior", classTag = "WARRIOR",
    raceName = "Orc", raceTag = "Orc", factionName = "Horde",
    unreadCount = 1, unreadActivityCount = 0, pinned = true,
    note = "Brother", nickname = "Crush", sortOrder = 7,
    lastActivityAt = 999400, lastActivityLineID = 12, lastPreview = "are you around",
    lastIncomingAt = 999400, lastIncomingLineID = 12, lastIncomingPreview = "are you around",
    lastIncomingSender = "Crushin Waves",
  }, {
    { id = "10", direction = "in", kind = "user", lineID = 10, text = "hey from my warrior",
      sentAt = 999100, channel = "WOW", playerName = "Crushin Waves", classTag = "WARRIOR" },
    { id = "11", direction = "out", kind = "user", lineID = 11, text = "yo",
      sentAt = 999200, senderName = "Tester", senderClassTag = "MAGE" },
    { id = "12", direction = "in", kind = "user", lineID = 12, text = "are you around",
      sentAt = 999400, channel = "WOW", playerName = "Crushin Waves" },
  })
  seed(runtime, BN_KEY, {
    channel = "BN", displayName = "Hellswarden#1234", battleTag = "Hellswarden#1234",
    bnetAccountID = 40, gameAccountName = "Crushin Waves-Whitemane",
    unreadCount = 2, unreadActivityCount = 0, pinned = false,
    lastActivityAt = 999500, lastActivityLineID = 21, lastPreview = "on my way",
    lastIncomingAt = 999300, lastIncomingLineID = 20, lastIncomingPreview = "bnet hello",
    lastIncomingSender = "Hellswarden#1234",
  }, {
    { id = "20", direction = "in", kind = "user", lineID = 20, text = "bnet hello",
      sentAt = 999300, channel = "BN", playerName = "Hellswarden#1234", classTag = "WARRIOR" },
    { id = "21", direction = "out", kind = "user", lineID = 21, text = "on my way",
      sentAt = 999500, senderName = "Tester", senderClassTag = "MAGE" },
  })
end

local function seedSplitForBob(runtime)
  seed(runtime, BOB_WOW_KEY, {
    channel = "WOW", displayName = "Bob", guid = "Player-1-55",
    className = "Mage", classTag = "MAGE", raceName = "Human", raceTag = "Human",
    factionName = "Alliance", unreadCount = 1, unreadActivityCount = 0,
    lastActivityAt = 999250, lastPreview = "bob wow",
  }, {
    { id = "30", direction = "in", kind = "user", lineID = 30, text = "bob wow",
      sentAt = 999250, channel = "WOW", playerName = "Bob", classTag = "MAGE" },
  })
  seed(runtime, BOB_BN_KEY, {
    channel = "BN", displayName = "OtherFriend#9999", battleTag = "OtherFriend#9999",
    bnetAccountID = 55, gameAccountName = "Bob-Whitemane",
    unreadCount = 0, unreadActivityCount = 0, lastActivityAt = 999050, lastPreview = "bob bn",
  }, {
    { id = "31", direction = "in", kind = "user", lineID = 31, text = "bob bn",
      sentAt = 999050, channel = "BN", playerName = "OtherFriend#9999", classTag = "MAGE" },
  })
end

local function messageIds(conversation)
  local ids = {}
  for _, message in ipairs(conversation and conversation.messages or {}) do
    ids[#ids + 1] = tostring(message.id)
  end
  return table.concat(ids, ",")
end

local function messageTexts(conversation)
  local texts = {}
  for _, message in ipairs(conversation and conversation.messages or {}) do
    texts[#texts + 1] = tostring(message.text)
  end
  return table.concat(texts, " | ")
end

local function conversationCount(runtime)
  local count = 0
  Store.ForEachConversation(runtime.store, function()
    count = count + 1
  end)
  return count
end

-- The load-time merge pass (Bundle A-1). On a build without it the call is a
-- clean -1, so the pin fails instead of raising.
local function migrateLinked(runtime)
  if type(Ingest.MigrateLinkedThreads) ~= "function" then
    return -1
  end
  return Ingest.MigrateLinkedThreads(runtime)
end

local function snapshot(conversation)
  if type(conversation) ~= "table" then
    return "nil"
  end
  return table.concat({
    tostring(conversation.conversationKey),
    tostring(conversation.channel),
    tostring(conversation.displayName),
    tostring(conversation.battleTag),
    tostring(conversation.bnetAccountID),
    tostring(conversation.classTag),
    tostring(conversation.unreadCount),
    tostring(conversation.pinned),
    tostring(conversation.note),
    tostring(conversation.nickname),
    tostring(conversation.sortOrder),
    tostring(conversation.lastPreview),
    tostring(conversation.lastActivityAt),
    messageIds(conversation),
  }, "|")
end

-- ── A1: a character whisper from a BNet friend's character + the merge ──────
local function assertMerged(conversation, unreadExpected, label)
  check(conversation ~= nil, label .. ": the merged account thread exists")
  if conversation == nil then
    return
  end
  check(conversation.channel == "BN", label .. ": the merged thread is the Battle.net thread (channel BN)")
  check(conversation.displayName == "Hellswarden#1234", label .. ": displayName is the BattleTag, got "
    .. tostring(conversation.displayName))
  check(conversation.battleTag == "Hellswarden#1234", label .. ": battleTag is the account's")
  check(conversation.bnetAccountID == 40, label .. ": bnetAccountID is the account's")
  check(conversation.classTag == "WARRIOR", label .. ": the character's class is kept, got "
    .. tostring(conversation.classTag))
  check(conversation.pinned == true, label .. ": pinned carried (either thread's pin pins the merged thread)")
  check(conversation.note == "Brother", label .. ": note carried, got " .. tostring(conversation.note))
  check(conversation.nickname == "Crush", label .. ": nickname carried, got " .. tostring(conversation.nickname))
  check(conversation.sortOrder == 7, label .. ": sortOrder carried, got " .. tostring(conversation.sortOrder))
  check(conversation.unreadCount == unreadExpected, label .. ": unread summed (" .. tostring(unreadExpected)
    .. "), got " .. tostring(conversation.unreadCount))
  check(type(conversation.characterNames) == "table" and conversation.characterNames["crushin waves"] == true,
    label .. ": the thread remembers the character name that spoke in it")
end

do
  local gateway = friendGateway()
  local rt, clock = H.NewRuntime(W, {
    bnetApi = gateway,
    playerInfoByGUID = playerInfoFor,
  })
  seedSplit(rt)
  rt.characterState.activeConversationKey = WOW_KEY

  local stored, info = Ingest.Dispatch(rt, "CHAT_MSG_WHISPER",
    whisperArgs("still here?", "Crushin Waves", 50, "Player-1-40"))
  check(info ~= nil and info.conversationKey == BN_KEY,
    "A1: a linked character whisper resolves to the account's conversation key, got "
      .. tostring(info and info.conversationKey))
  check(Store.Find(rt.store, WOW_KEY) == nil, "A1: the old character thread retired")
  check(conversationCount(rt) == 1, "A1: ONE conversation left for the person, got " .. conversationCount(rt))
  check(rt.characterState.activeConversationKey == BN_KEY,
    "A1: the active selection follows the merge, got " .. tostring(rt.characterState.activeConversationKey))

  local conversation = Store.Find(rt.store, BN_KEY)
  -- 1 (character thread) + 2 (account thread) + 1 (the new incoming line, thread inactive)
  assertMerged(conversation, 4, "A1")
  check(messageIds(conversation) == "10,11,20,12,21,50",
    "A1: history from both sides is kept in chronological order with no duplicate ids, got "
      .. messageIds(conversation))
  check(messageTexts(conversation) == "hey from my warrior | yo | bnet hello | are you around | on my way | still here?",
    "A1: both sides' lines are intact, got " .. messageTexts(conversation))
  local newLine = conversation.messages[#conversation.messages]
  check(newLine ~= nil and newLine.text == "still here?", "A1: the new whisper is the newest line")
  check(newLine ~= nil and newLine.channel == "WOW", "A1: the character line stays a character line (channel WOW)")
  check(newLine ~= nil and newLine.playerName == "Crushin Waves",
    "A1: the line keeps the character's name, got " .. tostring(newLine and newLine.playerName))
  check(newLine ~= nil and newLine.classTag == "WARRIOR", "A1: the line keeps the character's class")
  check(newLine ~= nil and newLine.linkedBattleNet == nil, "A1: the ingest marker is never saved on the line")
  check(newLine ~= nil and newLine.battleTag == nil, "A1: the account fields are compacted off the character line")
  check(conversation.lastPreview == "still here?", "A1: the preview follows the newest line")
  check(conversation.lastActivityAt == clock.now, "A1: activity follows the newest line")
  check(W.Transport.LookupBnetID(rt.bnetIDByBattleTag, "Hellswarden#1234") == 40,
    "A1: the session map BattleTag -> account id is remembered for BNSendWhisper")

  -- ── A2: a second load changes nothing (same saved store) ──────────────────
  local account = rt.accountState
  local before = snapshot(Store.Find(rt.store, BN_KEY))
  local rt2 = H.NewRuntime(W, {
    accountState = account,
    bnetApi = friendGateway(),
    playerInfoByGUID = playerInfoFor,
  })
  local mergedAgain = migrateLinked(rt2)
  check(mergedAgain == 0, "A2: a second sweep merges nothing, got " .. tostring(mergedAgain))
  Ingest.Dispatch(rt2, "PLAYER_ENTERING_WORLD")
  check(conversationCount(rt2) == 1, "A2: still one conversation after a second load, got " .. conversationCount(rt2))
  check(snapshot(Store.Find(rt2.store, BN_KEY)) == before,
    "A2: the second load leaves the merged thread identical (" .. before .. " vs "
      .. snapshot(Store.Find(rt2.store, BN_KEY)) .. ")")
  check(Store.Find(rt2.store, WOW_KEY) == nil, "A2: no character thread is re-created")
end

-- ── A3: saved split threads merge on load (MigrateLinkedThreads + Enable) ──
do
  local rt = H.NewRuntime(W, { bnetApi = friendGateway(), playerInfoByGUID = playerInfoFor })
  seedSplit(rt)
  local merged = migrateLinked(rt)
  check(merged == 1, "A3: the saved split merges on load (1 thread moved), got " .. tostring(merged))
  check(Store.Find(rt.store, WOW_KEY) == nil and conversationCount(rt) == 1,
    "A3: one conversation left, the character thread retired")
  local conversation = Store.Find(rt.store, BN_KEY)
  -- 1 (character thread) + 2 (account thread); no new line on a load merge
  assertMerged(conversation, 3, "A3")
  check(messageIds(conversation) == "10,11,20,12,21",
    "A3: both threads' history kept in chronological order, got " .. messageIds(conversation))
  local before = snapshot(conversation)
  check(migrateLinked(rt) == 0, "A3: a second pass is a no-op")
  check(snapshot(Store.Find(rt.store, BN_KEY)) == before, "A3: the second pass changes nothing")

  -- The PLAYER_ENTERING_WORLD path merges a split the same way.
  local worldRt = H.NewRuntime(W, { bnetApi = friendGateway(), playerInfoByGUID = playerInfoFor })
  seedSplit(worldRt)
  Ingest.Dispatch(worldRt, "PLAYER_ENTERING_WORLD")
  check(Store.Find(worldRt.store, BN_KEY) ~= nil and Store.Find(worldRt.store, WOW_KEY) == nil
    and conversationCount(worldRt) == 1,
    "A3: PLAYER_ENTERING_WORLD merges the saved split")
end

-- ── A3b: the real Enable path (load) — and a reload changes nothing ─────────
do
  local savedGlobals = {
    CreateFrame = _G.CreateFrame,
    C_AddOns = _G.C_AddOns,
    SlashCmdList = _G.SlashCmdList,
    ChatFrameUtil = _G.ChatFrameUtil,
    C_BattleNet = _G.C_BattleNet,
    UnitName = _G.UnitName,
    UnitClass = _G.UnitClass,
    UnitGUID = _G.UnitGUID,
    GetRealmName = _G.GetRealmName,
    BNGetInfo = _G.BNGetInfo,
    time = _G.time,
    InCombatLockdown = _G.InCombatLockdown,
    MightiePackWhisperDB = _G.MightiePackWhisperDB,
    MightiePackWhisperCharDB = _G.MightiePackWhisperCharDB,
    SLASH_MPW1 = _G.SLASH_MPW1,
    SLASH_WM1 = _G.SLASH_WM1,
  }
  local gateway = friendGateway()
  _G.CreateFrame = function(kind)
    local frame = { kind = kind, events = {}, scripts = {} }
    function frame.RegisterEvent(self, eventName) self.events[eventName] = true end
    function frame.UnregisterEvent(self, eventName) self.events[eventName] = nil end
    function frame.SetScript(self, scriptName, fn) self.scripts[scriptName] = fn end
    return frame
  end
  _G.C_AddOns = { DoesAddOnExist = function() return false end }
  _G.SlashCmdList = {}
  _G.ChatFrameUtil = { AddMessageEventFilter = function() end, RemoveMessageEventFilter = function() end }
  _G.C_BattleNet = gateway
  _G.UnitName = function() return "Tester" end
  _G.UnitClass = function() return "Mage", "MAGE" end
  _G.UnitGUID = function() return "Player-1-1" end
  _G.GetRealmName = function() return "Testrealm" end
  _G.BNGetInfo = function() return 14 end
  _G.time = function() return 1000000 end
  _G.InCombatLockdown = function() return false end

  local account = { schemaVersion = 1, conversations = {}, settings = {} }
  local charDB = { window = {} }
  _G.MightiePackWhisperDB = account
  _G.MightiePackWhisperCharDB = charDB
  -- Seed the split into the saved tables (the shape the addon left behind).
  local seedRuntime = H.NewRuntime(W, { accountState = account, bnetApi = gateway, playerInfoByGUID = playerInfoFor })
  seedSplit(seedRuntime)

  local _, W1 = H.Load(root)
  local def1 = {}
  check(W1.Enable(def1) == true, "A3b: Enable starts over the saved split")
  check(Store.Find(W1.runtime.store, WOW_KEY) == nil and Store.Find(W1.runtime.store, BN_KEY) ~= nil
    and conversationCount(W1.runtime) == 1,
    "A3b: Enable merged the saved split on load (one conversation: " .. conversationCount(W1.runtime) .. ")")
  assertMerged(Store.Find(W1.runtime.store, BN_KEY), 3, "A3b")
  check(messageIds(Store.Find(W1.runtime.store, BN_KEY)) == "10,11,20,12,21",
    "A3b: history intact after the Enable merge")
  local afterFirstLoad = snapshot(Store.Find(W1.runtime.store, BN_KEY))

  -- Reload: a second module load over the SAME saved tables.
  local _, W2 = H.Load(root)
  local def2 = {}
  check(W2.Enable(def2) == true, "A3b: a second load starts")
  check(conversationCount(W2.runtime) == 1, "A3b: still one conversation after the reload")
  check(snapshot(Store.Find(W2.runtime.store, BN_KEY)) == afterFirstLoad,
    "A3b: the reload changed nothing (" .. afterFirstLoad .. " vs "
      .. snapshot(Store.Find(W2.runtime.store, BN_KEY)) .. ")")

  -- restore
  for name, value in pairs(savedGlobals) do
    _G[name] = value
  end
end

-- ── A4: fail closed — never merge across different people ───────────────────
do
  -- (a) no link API at all: the character stays its own contact.
  local rt = H.NewRuntime(W, { bnetApi = {}, playerInfoByGUID = playerInfoFor })
  seedSplit(rt)
  local _, info = Ingest.Dispatch(rt, "CHAT_MSG_WHISPER",
    whisperArgs("no link here", "Crushin Waves", 50, "Player-1-40"))
  check(info ~= nil and info.conversationKey == WOW_KEY,
    "A4a: with no client link the character stays its own thread, got " .. tostring(info and info.conversationKey))
  check(Store.Find(rt.store, WOW_KEY) ~= nil and Store.Find(rt.store, BN_KEY) ~= nil and conversationCount(rt) == 2,
    "A4a: both threads are left alone")
  check(#Store.Find(rt.store, WOW_KEY).messages == 4, "A4a: the new line landed in the character thread")

  -- (b) the client answers with no BattleTag (and with an empty one).
  for _, badTag in ipairs({ "", false, 42 }) do
    local badApi = {
      GetAccountInfoByGUID = function(guid)
        if guid ~= "Player-1-40" then return nil end
        local infoTable = hellswardenInfo()
        infoTable.battleTag = badTag
        return infoTable
      end,
    }
    local badRt = H.NewRuntime(W, { bnetApi = badApi, playerInfoByGUID = playerInfoFor })
    seedSplit(badRt)
    local _, badInfo = Ingest.Dispatch(badRt, "CHAT_MSG_WHISPER",
      whisperArgs("no tag", "Crushin Waves", 50, "Player-1-40"))
    check(badInfo ~= nil and badInfo.conversationKey == WOW_KEY and conversationCount(badRt) == 2,
      "A4b: an account with no resolved BattleTag is no link (tag=" .. tostring(badTag) .. ")")
  end

  -- (c) a secret BattleTag is no link and never raises.
  local secretTag = "secret#tag"
  local realSecret = _G.issecretvalue
  _G.issecretvalue = function(value)
    return value == secretTag
  end
  local secretApi = {
    GetAccountInfoByGUID = function(guid)
      if guid ~= "Player-1-40" then return nil end
      local infoTable = hellswardenInfo()
      infoTable.battleTag = secretTag
      return infoTable
    end,
  }
  local secretRt = H.NewRuntime(W, { bnetApi = secretApi, playerInfoByGUID = playerInfoFor })
  seedSplit(secretRt)
  local okSecret, secretInfo = pcall(Ingest.Dispatch, secretRt, "CHAT_MSG_WHISPER",
    whisperArgs("secret tag", "Crushin Waves", 50, "Player-1-40"))
  _G.issecretvalue = realSecret
  check(okSecret, "A4c: a secret BattleTag never raises into ingest")
  check(okSecret and secretInfo ~= nil and secretInfo.conversationKey == WOW_KEY,
    "A4c: a secret BattleTag is no link (fail closed)")
  check(conversationCount(secretRt) == 2, "A4c: the threads stay apart")

  -- (d) the player's own character / own account never links (self-whisper).
  local selfRt = H.NewRuntime(W, { bnetApi = friendGateway(), playerInfoByGUID = playerInfoFor })
  selfRt.localPlayerGuid = "Player-1-1"
  selfRt.localBnetAccountID = 14
  Ingest.Dispatch(selfRt, "CHAT_MSG_WHISPER", whisperArgs("to myself", "Tester", 60, "Player-1-1"))
  check(Store.Find(selfRt.store, "wow::WOW::tester") ~= nil,
    "A4d: a self-whisper stays the character's own thread")
  check(Store.Find(selfRt.store, "bnet::BN::tester#0001") == nil,
    "A4d: the player's own account key is never created")
  -- own account even when the GUID is not the local player (an alt's guid).
  local altRt = H.NewRuntime(W, { bnetApi = friendGateway(), playerInfoByGUID = playerInfoFor })
  altRt.localPlayerGuid = "Player-2-99"
  altRt.localBnetAccountID = 14
  local altApi = friendGateway()
  altApi.GetAccountInfoByGUID = function(guid)
    if guid == "Player-1-1" then
      return ownAccountInfo()
    end
    return nil
  end
  altRt.bnetApi = altApi
  Ingest.Dispatch(altRt, "CHAT_MSG_WHISPER", whisperArgs("my alt", "Altchar", 61, "Player-1-1"))
  check(Store.Find(altRt.store, "wow::WOW::altchar") ~= nil
    and Store.Find(altRt.store, "bnet::BN::tester#0001") == nil,
    "A4d: the player's own account id is never linked, whatever the character")

  -- (e) two different friends' splits merge only with their own account.
  local twoRt = H.NewRuntime(W, { bnetApi = friendGateway(), playerInfoByGUID = playerInfoFor })
  seedSplit(twoRt)
  seedSplitForBob(twoRt)
  seed(twoRt, "wow::WOW::stranger", {
    channel = "WOW", displayName = "Stranger", guid = "Player-9-9",
    unreadCount = 0, unreadActivityCount = 0, lastActivityAt = 999010, lastPreview = "stranger line",
  }, {
    { id = "40", direction = "in", kind = "user", lineID = 40, text = "stranger line",
      sentAt = 999010, channel = "WOW", playerName = "Stranger" },
  })
  Ingest.Dispatch(twoRt, "CHAT_MSG_WHISPER", whisperArgs("from the warrior", "Crushin Waves", 50, "Player-1-40"))
  check(Store.Find(twoRt.store, BN_KEY) ~= nil and Store.Find(twoRt.store, WOW_KEY) == nil,
    "A4e: Hellswarden's split merged to the account thread")
  check(Store.Find(twoRt.store, BOB_WOW_KEY) ~= nil and Store.Find(twoRt.store, BOB_BN_KEY) ~= nil,
    "A4e: OtherFriend's threads are untouched by Hellswarden's merge")
  check(Store.Find(twoRt.store, "wow::WOW::stranger") ~= nil,
    "A4e: a character with no client link stays its own contact")
  check(conversationCount(twoRt) == 4, "A4e: 4 conversations (Hellswarden, Bob x2, Stranger), got "
    .. conversationCount(twoRt))
  local hells = Store.Find(twoRt.store, BN_KEY)
  check(not messageTexts(hells):find("bob", 1, true), "A4e: no Bob line leaked into Hellswarden's thread")
  check(not messageTexts(hells):find("stranger", 1, true), "A4e: no stranger line leaked into Hellswarden's thread")

  Ingest.Dispatch(twoRt, "CHAT_MSG_WHISPER", whisperArgs("from bob", "Bob", 70, "Player-1-55"))
  check(Store.Find(twoRt.store, BOB_WOW_KEY) == nil and Store.Find(twoRt.store, BOB_BN_KEY) ~= nil,
    "A4e: Bob's own split merges onto OtherFriend's account thread")
  check(conversationCount(twoRt) == 3, "A4e: 3 conversations after Bob's merge, got " .. conversationCount(twoRt))
  local bobConversation = Store.Find(twoRt.store, BOB_BN_KEY)
  check(bobConversation.unreadCount == 2, "A4e: Bob's unread summed (1 + 0 + the new line), got "
    .. tostring(bobConversation.unreadCount))
  check(bobConversation.displayName == "OtherFriend#9999" and bobConversation.bnetAccountID == 55,
    "A4e: Bob's thread kept OtherFriend's identity")
  check(not messageTexts(bobConversation):find("Crushin", 1, true)
    and not messageTexts(bobConversation):find("from the warrior", 1, true),
    "A4e: Hellswarden's lines are not in Bob's thread")

  -- (f) the friend-list fallback (no GetAccountInfoByGUID): a friend whose
  -- gameAccountInfo.playerGuid is the whisperer's GUID asserts the link.
  local friendListApi = {
    GetNumFriends = function() return 1 end,
    GetFriendAccountInfo = function(index)
      if index == 1 then
        return hellswardenInfo()
      end
      return nil
    end,
  }
  local listRt = H.NewRuntime(W, { bnetApi = friendListApi, playerInfoByGUID = playerInfoFor })
  seedSplit(listRt)
  local _, listInfo = Ingest.Dispatch(listRt, "CHAT_MSG_WHISPER",
    whisperArgs("via the friend list", "Crushin Waves", 50, "Player-1-40"))
  check(listInfo ~= nil and listInfo.conversationKey == BN_KEY and conversationCount(listRt) == 1,
    "A4f: the friend-list gameAccountInfo.playerGuid link merges the split, got "
      .. tostring(listInfo and listInfo.conversationKey))
  -- a friend whose playerGuid is a DIFFERENT character is not a link.
  local otherListApi = {
    GetNumFriends = function() return 1 end,
    GetFriendAccountInfo = function() return otherFriendInfo() end,
  }
  local otherListRt = H.NewRuntime(W, { bnetApi = otherListApi, playerInfoByGUID = playerInfoFor })
  seedSplit(otherListRt)
  local _, otherListInfo = Ingest.Dispatch(otherListRt, "CHAT_MSG_WHISPER",
    whisperArgs("not that friend", "Crushin Waves", 50, "Player-1-40"))
  check(otherListInfo ~= nil and otherListInfo.conversationKey == WOW_KEY and conversationCount(otherListRt) == 2,
    "A4f: a friend list entry for another character is not a link (fail closed)")
end

-- ── A5: no Battle.net thread yet; and BN-first then character ───────────────
do
  -- character whisper first, only the character thread saved: the account
  -- thread is created with the account's identity and the history moves in.
  local rt = H.NewRuntime(W, { bnetApi = friendGateway(), playerInfoByGUID = playerInfoFor })
  seed(rt, WOW_KEY, {
    channel = "WOW", displayName = "Crushin Waves", guid = "Player-1-40",
    className = "Warrior", classTag = "WARRIOR", raceName = "Orc", raceTag = "Orc",
    factionName = "Horde", unreadCount = 1, unreadActivityCount = 0,
    lastActivityAt = 999400, lastPreview = "are you around",
  }, {
    { id = "10", direction = "in", kind = "user", lineID = 10, text = "hey from my warrior",
      sentAt = 999100, channel = "WOW", playerName = "Crushin Waves", classTag = "WARRIOR" },
  })
  local _, info = Ingest.Dispatch(rt, "CHAT_MSG_WHISPER",
    whisperArgs("new line", "Crushin Waves", 50, "Player-1-40"))
  check(info ~= nil and info.conversationKey == BN_KEY,
    "A5: a linked character whisper keys the account thread even with no BN history, got "
      .. tostring(info and info.conversationKey))
  check(Store.Find(rt.store, WOW_KEY) == nil and conversationCount(rt) == 1,
    "A5: the character thread moved onto the account's key")
  local conversation = Store.Find(rt.store, BN_KEY)
  check(conversation ~= nil and conversation.channel == "BN", "A5: the created thread is a Battle.net thread")
  check(conversation ~= nil and conversation.displayName == "Hellswarden#1234"
    and conversation.battleTag == "Hellswarden#1234" and conversation.bnetAccountID == 40,
    "A5: the created thread carries the account identity")
  check(conversation ~= nil and conversation.classTag == "WARRIOR",
    "A5: the character's class is kept on the created thread")
  check(conversation ~= nil and messageIds(conversation) == "10,50",
    "A5: the old character line and the new line are both there in order, got " .. messageIds(conversation))
  check(conversation ~= nil and conversation.unreadCount == 2,
    "A5: unread carried (1) plus the new inactive line (1), got " .. tostring(conversation and conversation.unreadCount))

  -- BN whisper first: the account's thread is created and the saved character
  -- thread the client links to it (same character GUID) moves in at first sight.
  local bnRt = H.NewRuntime(W, { bnetApi = friendGateway(), playerInfoByGUID = playerInfoFor })
  seed(bnRt, WOW_KEY, {
    channel = "WOW", displayName = "Crushin Waves", guid = "Player-1-40",
    className = "Warrior", classTag = "WARRIOR", unreadCount = 1, unreadActivityCount = 0,
    lastActivityAt = 999400, lastPreview = "are you around",
  }, {
    { id = "10", direction = "in", kind = "user", lineID = 10, text = "hey from my warrior",
      sentAt = 999100, channel = "WOW", playerName = "Crushin Waves", classTag = "WARRIOR" },
  })
  local _, bnInfo = Ingest.Dispatch(bnRt, "CHAT_MSG_BN_WHISPER",
    bnArgs("bnet first", "Hellswarden#1234", 20, "Player-1-40", 40))
  check(bnInfo ~= nil and bnInfo.conversationKey == BN_KEY,
    "A5: the BN whisper resolves to the account key, got " .. tostring(bnInfo and bnInfo.conversationKey))
  check(Store.Find(bnRt.store, WOW_KEY) == nil and conversationCount(bnRt) == 1,
    "A5: the character thread linked by the account's character GUID moved in at first sight")
  local bnThread = Store.Find(bnRt.store, BN_KEY)
  check(bnThread ~= nil and messageIds(bnThread) == "10,20",
    "A5: the old character line precedes the BN line, got " .. messageIds(bnThread))
  check(bnThread ~= nil and bnThread.channel == "BN" and bnThread.battleTag == "Hellswarden#1234",
    "A5: the account thread keeps the account identity")
end

-- ── A6: both kinds land in the one thread after the merge ───────────────────
do
  local gateway = friendGateway()
  local rt, clock = H.NewRuntime(W, { bnetApi = gateway, playerInfoByGUID = playerInfoFor })
  seedSplit(rt)
  local _, charInfo = Ingest.Dispatch(rt, "CHAT_MSG_WHISPER",
    whisperArgs("warrior line", "Crushin Waves", 50, "Player-1-40"))
  check(charInfo ~= nil and charInfo.conversationKey == BN_KEY, "A6: the character whisper merged into the account thread")

  clock.now = clock.now + 10
  local _, bnInfo = Ingest.Dispatch(rt, "CHAT_MSG_BN_WHISPER",
    bnArgs("account line", "Hellswarden#1234", 60, "Player-1-40", 40))
  check(bnInfo ~= nil and bnInfo.conversationKey == BN_KEY,
    "A6: a Battle.net whisper lands in the same thread, got " .. tostring(bnInfo and bnInfo.conversationKey))

  clock.now = clock.now + 10
  local _, secondCharInfo = Ingest.Dispatch(rt, "CHAT_MSG_WHISPER",
    whisperArgs("second character line", "Secondwind", 70, "Player-1-41"))
  check(secondCharInfo ~= nil and secondCharInfo.conversationKey == BN_KEY,
    "A6: another character of the same account lands in the same thread, got "
      .. tostring(secondCharInfo and secondCharInfo.conversationKey))

  check(conversationCount(rt) == 1, "A6: ONE conversation for the person, got " .. conversationCount(rt))
  local conversation = Store.Find(rt.store, BN_KEY)
  local texts = messageTexts(conversation)
  check(texts:find("warrior line", 1, true) ~= nil and texts:find("account line", 1, true) ~= nil
    and texts:find("second character line", 1, true) ~= nil,
    "A6: all three lines are in the one thread: " .. texts)
  check(messageIds(conversation) == "10,11,20,12,21,50,60,70",
    "A6: chronological order kept across both kinds, got " .. messageIds(conversation))
  local lastLine = conversation.messages[#conversation.messages]
  check(lastLine ~= nil and lastLine.playerName == "Secondwind" and lastLine.classTag == "WARRIOR"
    and lastLine.channel == "WOW",
    "A6: the second character's line keeps its name/class while the thread stays the account's")
  check(conversation.displayName == "Hellswarden#1234" and conversation.channel == "BN",
    "A6: neither character line overwrote the account identity")
  check(type(conversation.characterNames) == "table"
    and conversation.characterNames["crushin waves"] == true
    and conversation.characterNames["secondwind"] == true,
    "A6: both character names are remembered on the thread")
end

-- ── A7/A9: the merged thread's identity + Send routing unchanged ────────────
do
  local gateway = friendGateway()
  local rt = H.NewRuntime(W, { bnetApi = gateway, playerInfoByGUID = playerInfoFor })
  local chatApi = { calls = {} }
  function chatApi.SendChatMessage(text, chatType, language, target)
    chatApi.calls[#chatApi.calls + 1] = { text = text, chatType = chatType, target = target }
  end
  rt.chatApi = chatApi
  seedSplit(rt)
  Ingest.Dispatch(rt, "CHAT_MSG_WHISPER", whisperArgs("hello", "Crushin Waves", 50, "Player-1-40"))
  local conversation = Store.Find(rt.store, BN_KEY)
  check(conversation.channel == "BN" and conversation.battleTag == "Hellswarden#1234",
    "A9: the merged thread is a Battle.net target (channel BN + BattleTag)")

  -- A send from the merged thread: the same Send.Handle payload the window
  -- builds (channel BN) goes out through BNSendWhisper with the live id.
  local sent = W.Send.Handle(rt, {
    conversationKey = BN_KEY,
    channel = conversation.channel,
    target = conversation.displayName,
    displayName = conversation.displayName,
    guid = conversation.guid,
    battleTag = conversation.battleTag,
    bnetAccountID = conversation.bnetAccountID,
    gameAccountName = conversation.gameAccountName,
    text = "reply from the merged thread",
  })
  check(sent == true, "A9: the send from the merged thread left the gateway")
  check(#gateway.sends == 1 and gateway.sends[1].id == 40 and gateway.sends[1].text == "reply from the merged thread",
    "A9: BNSendWhisper was handed the live account id (40), got " .. tostring(gateway.sends[1] and gateway.sends[1].id))
  check(#chatApi.calls == 0, "A9: no character whisper went out for a Battle.net send")

  -- An unlinked character thread still sends as a character whisper.
  local plainRt = H.NewRuntime(W, { bnetApi = friendGateway(), playerInfoByGUID = playerInfoFor })
  local plainChat = { calls = {} }
  function plainChat.SendChatMessage(text, chatType, language, target)
    plainChat.calls[#plainChat.calls + 1] = { text = text, chatType = chatType, target = target }
  end
  plainRt.chatApi = plainChat
  local sentPlain = W.Send.Handle(plainRt, {
    conversationKey = "wow::WOW::stranger",
    channel = "WOW",
    target = "Stranger",
    displayName = "Stranger",
    text = "plain character whisper",
  })
  check(sentPlain == true and #plainChat.calls == 1 and plainChat.calls[1].target == "Stranger",
    "A9: an unlinked character contact still sends by character whisper")
  check(#plainRt.bnetApi.sends == 0, "A9: no Battle.net send for a character contact")
end

-- ── A10: the comm side channel still finds the merged thread ────────────────
do
  local rt = H.NewRuntime(W, { bnetApi = friendGateway(), playerInfoByGUID = playerInfoFor })
  seedSplit(rt)
  Ingest.Dispatch(rt, "CHAT_MSG_WHISPER", whisperArgs("hello", "Crushin Waves", 50, "Player-1-40"))
  local handled = W.Comm.HandleAddonEvent(rt, "CHAT_MSG_ADDON", "MPWH", "1|T|1", "WHISPER", "Crushin Waves")
  check(handled == true, "A10: a chat addon message from the friend's character resolves to the merged thread")
  check(type(rt.commPresence) == "table" and rt.commPresence[BN_KEY] ~= nil,
    "A10: the side-channel presence landed on the account's thread key")
  check(rt.commPresence["wow::WOW::crushin waves"] == nil,
    "A10: nothing was filed under a retired character key")
  -- An unknown character name still does not resolve into the thread.
  local resolver = Identity.ResolveConversationByCharacterName
  check(type(resolver) == "function", "A10: Identity.ResolveConversationByCharacterName exists")
  if type(resolver) == "function" then
    local unknownKey = resolver(rt, "Nobody")
    check(unknownKey == nil, "A10: an unknown sender name resolves to nothing (fail closed)")
    check(resolver(rt, "Crushin Waves-Whitemane") == BN_KEY,
      "A10: a realm-qualified sender name resolves to the one thread too")
  end
end

-- ── A8/A11: window layer — rail row, display name, class, send + + New ──────
local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install({ width = 1920, height = 1080 })
tinsert, tremove, tsort, format = table.insert, table.remove, table.sort, string.format

local baseCreateFrame = CreateFrame
local function addEditBoxSurface(f)
  f.maxBytes = nil
  f.cursor = 0
  f.focused = false
  local baseSetText = f.SetText
  function f:SetText(text)
    baseSetText(self, text)
    if type(self.scripts) == "table" and type(self.scripts.OnTextChanged) == "function" then
      self.scripts.OnTextChanged(self)
    end
  end
  function f:SetMaxBytes(n) self.maxBytes = n end
  function f:GetMaxBytes() return self.maxBytes end
  function f:SetCursorPosition(p) self.cursor = p end
  function f:GetCursorPosition() return self.cursor or 0 end
  function f:SetFocus() self.focused = true end
  function f:ClearFocus() self.focused = false end
  function f:HasFocus() return self.focused == true end
  function f:SetMultiLine(v) self.multiLine = v end
  function f:SetAutoFocus(v) self.autoFocus = v end
  function f:SetTextInsets(l, r, t, b) self.insets = { l, r, t, b } end
  function f:Insert(text)
    local cur = self.text or ""
    cur = cur .. tostring(text or "")
    baseSetText(self, cur)
    self.cursor = #cur
    if type(self.scripts) == "table" and type(self.scripts.OnTextChanged) == "function" then
      self.scripts.OnTextChanged(self)
    end
  end
end
CreateFrame = function(kind, name, parent, template)
  local f = baseCreateFrame(kind, name, parent, template)
  if kind == "EditBox" then
    addEditBoxSurface(f)
  end
  if type(f.CreateFontString) == "function" and f._hyperlinkSurface ~= true then
    f._hyperlinkSurface = true
    local baseCreateFontString = f.CreateFontString
    f.CreateFontString = function(self, ...)
      local fs = baseCreateFontString(self, ...)
      if type(fs) == "table" and fs.SetHyperlinksEnabled == nil then
        fs.hyperlinksEnabled = false
        fs.SetHyperlinksEnabled = function(s, flag)
          s.hyperlinksEnabled = flag and true or false
        end
      end
      return fs
    end
  end
  return f
end

local ENGINE_FILES = {
  "Identity.lua", "TextLimits.lua", "MessageSplit.lua", "Retention.lua", "Moderation.lua",
  "Store.lua", "Transport.lua", "Comm.lua", "Who.lua", "Pending.lua", "Ingest.lua", "Send.lua",
  "Filters.lua", "Core.lua",
}

local function freshWorld(opts)
  opts = opts or {}
  local world = { pkg = { addonName = "MightiePack" } }
  world.pkg.printed = {}
  world.pkg.Print = function(msg)
    world.pkg.printed[#world.pkg.printed + 1] = tostring(msg)
  end
  local files = { "Theme.lua" }
  for _, name in ipairs(ENGINE_FILES) do
    files[#files + 1] = "Modules/Whispers/" .. name
  end
  files[#files + 1] = "Modules/Whispers/Window.lua"
  for _, rel in ipairs(files) do
    local path = root .. "/MightiePack/" .. rel
    local chunk, err = loadfile(path)
    check(chunk ~= nil, "loadfile " .. rel .. ": " .. tostring(err))
    if chunk then
      local ok, e = pcall(chunk, "MightiePack", world.pkg)
      check(ok, "load " .. rel .. ": " .. tostring(e))
    end
  end
  world.W = world.pkg.Whispers
  world.Win = world.W and world.W.Window
  world.Store = world.W and world.W.Store
  world.Ingest = world.W and world.W.Ingest
  world.Send = world.W and world.W.Send
  world.Pending = world.W and world.W.Pending
  local account = opts.accountState or { schemaVersion = 1, conversations = {}, settings = {} }
  account.conversations = account.conversations or {}
  account.settings = account.settings or {}
  local character = opts.characterState or {}
  world.W.FillCharacterDefaults(character)
  world.W.FillSettingsDefaults(account.settings)
  world.account, world.character = account, character
  world.clock = opts.clock or { now = 1798432410 }
  _G.time = function() return world.clock.now end
  world.rt = world.W.BuildRuntime({
    accountState = account,
    characterState = character,
    localProfileId = opts.localProfileId or "tester-realm",
    localPlayerName = opts.localPlayerName or "Tester",
    localPlayerClassTag = opts.localPlayerClassTag or "MAGE",
    now = function() return world.clock.now end,
    chatApi = opts.chatApi or {},
    bnetApi = opts.bnetApi or {},
    playerInfoByGUID = opts.playerInfoByGUID,
  })
  return world
end

local function addConversation(world, key, fields, messages)
  local conversation = world.Store.NewRecord.New(key, fields or {})
  for field, value in pairs(fields or {}) do
    conversation[field] = value
  end
  conversation.messages = messages or {}
  world.rt.store.conversations[key] = conversation
  return conversation
end

local function findEntry(entries, key)
  for _, entry in ipairs(entries) do
    if entry.key == key then
      return entry
    end
  end
  return nil
end

local function findRow(rows, text)
  for _, row in ipairs(rows) do
    if row.text == text then
      return row
    end
  end
  return nil
end

do
  -- A8: one rail row, BattleTag display name (#number hidden), class kept.
  local gateway = friendGateway()
  local chatApi = { calls = {} }
  function chatApi.SendChatMessage(text, chatType, language, target)
    chatApi.calls[#chatApi.calls + 1] = { text = text, chatType = chatType, target = target }
  end
  local world = freshWorld({
    bnetApi = gateway,
    playerInfoByGUID = playerInfoFor,
    chatApi = chatApi,
  })
  local Win, rt, Ingest, Store, Send = world.Win, world.rt, world.Ingest, world.Store, world.Send
  Win.Bind(rt)
  Win.Show()
  local wowThread = addConversation(world, WOW_KEY, {
    channel = "WOW", displayName = "Crushin Waves", guid = "Player-1-40",
    className = "Warrior", classTag = "WARRIOR", raceName = "Orc", raceTag = "Orc",
    factionName = "Horde", unreadCount = 1, unreadActivityCount = 0, pinned = true,
    note = "Brother", nickname = "Crush", lastActivityAt = 999400,
    lastPreview = "are you around", lastIncomingAt = 999400,
  }, {
    { id = "10", direction = "in", kind = "user", lineID = 10, text = "hey from my warrior",
      sentAt = 999100, channel = "WOW", playerName = "Crushin Waves", classTag = "WARRIOR" },
    { id = "11", direction = "out", kind = "user", lineID = 11, text = "yo",
      sentAt = 999200, senderName = "Tester", senderClassTag = "MAGE" },
    { id = "12", direction = "in", kind = "user", lineID = 12, text = "are you around",
      sentAt = 999400, channel = "WOW", playerName = "Crushin Waves" },
  })
  world.clock.now = 1000000
  addConversation(world, BN_KEY, {
    channel = "BN", displayName = "Hellswarden#1234", battleTag = "Hellswarden#1234",
    bnetAccountID = 40, gameAccountName = "Crushin Waves-Whitemane",
    unreadCount = 2, unreadActivityCount = 0, pinned = false,
    lastActivityAt = 999500, lastPreview = "on my way", lastIncomingAt = 999300,
  }, {
    { id = "20", direction = "in", kind = "user", lineID = 20, text = "bnet hello",
      sentAt = 999300, channel = "BN", playerName = "Hellswarden#1234", classTag = "WARRIOR" },
    { id = "21", direction = "out", kind = "user", lineID = 21, text = "on my way",
      sentAt = 999500, senderName = "Tester", senderClassTag = "MAGE" },
  })
  local _, info = Ingest.Dispatch(rt, "CHAT_MSG_WHISPER",
    whisperArgs("still here?", "Crushin Waves", 50, "Player-1-40"))
  check(info ~= nil and info.conversationKey == BN_KEY, "A8: the live whisper merged into the account thread")

  local entries = Win.BuildEntries(rt)
  check(#entries == 1, "A8: ONE rail row for the person, got " .. #entries)
  local entry = findEntry(entries, BN_KEY)
  check(entry ~= nil, "A8: the row is the account's thread")
  -- Bundle A-2: the thread carries the A-1 fixture's nickname "Crush", so the
  -- row shows the NICKNAME (the display override) while the real name — the
  -- BattleTag with #number hidden — stays reachable (entry.realName).
  check(entry ~= nil and entry.displayName == "Crush" and entry.realName == "Hellswarden"
    and entry.nickname == "Crush",
    "A8: the row shows the nickname and keeps the real BattleTag name, got "
      .. tostring(entry and entry.displayName) .. " / " .. tostring(entry and entry.realName))
  check(entry ~= nil and entry.classTag == "WARRIOR",
    "A8: the class icon/colour data is kept, got " .. tostring(entry and entry.classTag))
  check(entry ~= nil and entry.pinned == true, "A8: the row is pinned (either thread's pin)")
  check(entry ~= nil and entry.unread == 4, "A8: the unread badge is the summed count (4), got "
    .. tostring(entry and entry.unread))

  -- The bubbles: the character's line keeps the character's name + class; the
  -- account's line keeps the BattleTag.
  local conversation = Store.Find(rt.store, BN_KEY)
  local clashes = Win.CollectClashingBattleTags(rt.store)
  local rows = Win.TranscriptRows(conversation, clashes)
  local characterRow = findRow(rows, "still here?")
  check(characterRow ~= nil and characterRow.sender == "Crushin Waves",
    "A8: the character's bubble shows the character's name, got " .. tostring(characterRow and characterRow.sender))
  check(characterRow ~= nil and characterRow.classTag == "WARRIOR"
    and characterRow.bubbleClassTag == "WARRIOR",
    "A8: the character's bubble keeps the class colour")
  local accountRow = findRow(rows, "bnet hello")
  check(accountRow ~= nil and accountRow.sender == "Hellswarden",
    "A8: the account's bubble shows the BattleTag through the DisplayName rule, got "
      .. tostring(accountRow and accountRow.sender))
  local outRow = findRow(rows, "yo")
  check(outRow ~= nil and outRow.sender == "You", "A8: our lines still read 'You'")

  -- A9: the window's payload for the merged thread is a Battle.net send.
  local payload = Win.BuildPayload(rt, conversation, "reply from the merged thread")
  check(payload.channel == "BN", "A9: the merged thread's payload is channel BN, got " .. tostring(payload.channel))
  check(payload.battleTag == "Hellswarden#1234" and payload.bnetAccountID == 40,
    "A9: the payload carries the account's BattleTag + account id")
  check(payload.guid == "Player-1-40", "A9: the payload carries the character guid")
  check(Send.Handle(rt, payload) == true, "A9: the composer send left the gateway")
  check(#gateway.sends == 1 and gateway.sends[1].id == 40, "A9: the send walked BNSendWhisper with account id 40")
  check(#chatApi.calls == 0, "A9: nothing went out as a character whisper")
  world.clock.now = world.clock.now + 1
  Ingest.Dispatch(rt, "CHAT_MSG_BN_WHISPER_INFORM",
    bnArgs("reply from the merged thread", "Hellswarden#1234", 60, "Player-1-40", 40))
  local afterEcho = Store.Find(rt.store, BN_KEY)
  local echoed
  for _, message in ipairs(afterEcho.messages) do
    if message.text == "reply from the merged thread" then
      echoed = message
    end
  end
  check(echoed ~= nil and echoed.wireId ~= nil, "A9: the echo landed in the merged thread with its wireId")
  check(world.Pending.Count(rt) == 0, "A9: the pending entry was consumed")
  check(#Win.BuildEntries(rt) == 1, "A9: still one rail row after the send")

  -- A8 clash rule: a second friend sharing the name part shows the full tags.
  addConversation(world, "bnet::BN::hellswarden#5678", {
    channel = "BN", displayName = "Hellswarden#5678", battleTag = "Hellswarden#5678",
    bnetAccountID = 56, lastActivityAt = 999000, lastPreview = "other",
  })
  local clashed = Win.BuildEntries(rt)
  local mergedEntry = findEntry(clashed, BN_KEY)
  check(mergedEntry ~= nil and mergedEntry.displayName == "Crush"
    and mergedEntry.realName == "Hellswarden#1234",
    "A8: with a clashing friend the nickname still shows and the real name carries the whole tag, got "
      .. tostring(mergedEntry and mergedEntry.displayName) .. " / "
      .. tostring(mergedEntry and mergedEntry.realName))
end

do
  -- A11: the "+ New" draft flow to a linked character's name.
  local gateway = friendGateway()
  local chatApi = { calls = {} }
  function chatApi.SendChatMessage(text, chatType, language, target)
    chatApi.calls[#chatApi.calls + 1] = { text = text, chatType = chatType, target = target }
  end
  local world = freshWorld({
    bnetApi = gateway,
    playerInfoByGUID = playerInfoFor,
    chatApi = chatApi,
    localPlayerName = "Tester",
  })
  local W = world.W
  local Win, rt, Ingest, Store = world.Win, world.rt, world.Ingest, world.Store
  Win.Bind(rt)
  Win.Show()
  world.clock.now = 1000000
  local key = Win.StartConversationWith("Crushin Waves")
  check(key == WOW_KEY, "A11: the typed character name keys the character thread first, got " .. tostring(key))
  local composer = W.composer
  composer:SetText("first line to the warrior")
  composer.cursor = #composer.text
  composer:GetScript("OnEnterPressed")(composer)
  check(#chatApi.calls == 1 and chatApi.calls[1].target == "Crushin Waves",
    "A11: the first line went out as a character whisper")

  world.clock.now = world.clock.now + 1
  local _, echoInfo = Ingest.Dispatch(rt, "CHAT_MSG_WHISPER_INFORM",
    whisperArgs("first line to the warrior", "Crushin Waves", 15, "Player-1-40"))
  check(echoInfo ~= nil and echoInfo.conversationKey == BN_KEY and echoInfo.outgoingFromPendingSend == true,
    "A11: the echo pairs and lands on the account's thread, got " .. tostring(echoInfo and echoInfo.conversationKey))
  check(Store.Find(rt.store, WOW_KEY) == nil and Store.Find(rt.store, BN_KEY) ~= nil,
    "A11: the held character thread moved onto the account key")
  check(Win.ActiveKey() == BN_KEY,
    "A11: the active selection followed the merge, got " .. tostring(Win.ActiveKey()))
  local conversation = Store.Find(rt.store, BN_KEY)
  check(conversation ~= nil, "A11: the account thread exists after the echo")
  if conversation ~= nil then
    check(conversation.channel == "BN" and conversation.displayName == "Hellswarden#1234"
      and conversation.battleTag == "Hellswarden#1234",
      "A11: the thread carries the account identity")
    local outgoing
    for _, message in ipairs(conversation.messages) do
      if message.direction == "out" and message.text == "first line to the warrior" then
        outgoing = message
      end
    end
    check(outgoing ~= nil and outgoing.wireId ~= nil,
      "A11: the echoed send is stored once in the merged thread with its wireId")
  end
  check(world.Pending.Count(rt) == 0, "A11: the pending entry was consumed")
  check(#Win.BuildEntries(rt) == 1, "A11: one rail row for the person")

  world.clock.now = world.clock.now + 1
  Ingest.Dispatch(rt, "CHAT_MSG_WHISPER", whisperArgs("haha yeah", "Crushin Waves", 16, "Player-1-40"))
  local afterReply = Store.Find(rt.store, BN_KEY)
  check(afterReply ~= nil and #afterReply.messages == 2, "A11: the reply lands in the same thread")
  check(#Win.BuildEntries(rt) == 1, "A11: still one rail row after the reply")
  local rows = {}
  if afterReply ~= nil then
    rows = Win.TranscriptRows(afterReply, Win.CollectClashingBattleTags(rt.store))
  end
  local ordered = {}
  for _, row in ipairs(rows) do
    ordered[#ordered + 1] = tostring(row.direction) .. ":" .. tostring(row.text)
  end
  check(ordered[1] == "out:first line to the warrior" and ordered[2] == "in:haha yeah",
    "A11: the send sits before the reply in the transcript (" .. table.concat(ordered, " | ") .. ")")
end

-- ── A12 (F1): a merge keeps a distinct line whose chat line id collides ─────
-- Ruth's audit t_ef7b0e11, F1: ids are per-session chat lineIDs that restart
-- every session, so deduping merged lines on id alone silently dropped a
-- character-thread line sharing an id with a Battle.net-thread line. The
-- merge must dedupe on the line's real identity (or re-key the colliding
-- source line) so every distinct line survives and ids stay unique.
do
  local rt = H.NewRuntime(W, { bnetApi = friendGateway(), playerInfoByGUID = playerInfoFor })
  seed(rt, WOW_KEY, {
    channel = "WOW", displayName = "Crushin Waves", contactDisplayName = "Crushin Waves",
    guid = "Player-1-40", className = "Warrior", classTag = "WARRIOR",
    unreadCount = 0, unreadActivityCount = 0, lastActivityAt = 999200, lastPreview = "yo",
  }, {
    { id = "10", direction = "in", kind = "user", lineID = 10, text = "hey from my warrior",
      sentAt = 999100, channel = "WOW", playerName = "Crushin Waves", classTag = "WARRIOR" },
    { id = "11", direction = "out", kind = "user", lineID = 11, text = "yo",
      sentAt = 999200, senderName = "Tester", senderClassTag = "MAGE", wireId = "w-source-11" },
  })
  seed(rt, BN_KEY, {
    channel = "BN", displayName = "Hellswarden#1234", battleTag = "Hellswarden#1234",
    bnetAccountID = 40, gameAccountName = "Crushin Waves-Whitemane",
    unreadCount = 0, unreadActivityCount = 0, lastActivityAt = 999700, lastPreview = "bnet later",
  }, {
    { id = "10", direction = "in", kind = "user", lineID = 10, text = "bnet hello",
      sentAt = 999300, channel = "BN", playerName = "Hellswarden#1234" },
    { id = "11", direction = "out", kind = "user", lineID = 11, text = "on my way",
      sentAt = 999500, senderName = "Tester", senderClassTag = "MAGE", wireId = "w-target-11" },
    { id = "12", direction = "in", kind = "user", lineID = 12, text = "bnet later",
      sentAt = 999700, channel = "BN", playerName = "Hellswarden#1234" },
  })
  local merged = migrateLinked(rt)
  check(merged == 1, "A12 (F1): the saved split's WOW thread merged (1), got " .. tostring(merged))
  local conversation = Store.Find(rt.store, BN_KEY)
  check(conversation ~= nil and #(conversation.messages or {}) == 5,
    "A12 (F1): 5 lines in (2 WOW + 3 BN), 5 lines out, got "
      .. tostring(conversation and #(conversation.messages or {})))
  if conversation ~= nil then
    check(messageTexts(conversation)
      == "hey from my warrior | yo | bnet hello | on my way | bnet later",
      "A12 (F1): every source line survived in chronological order, got " .. messageTexts(conversation))
    check(messageIds(conversation) == "10-merge,11-merge,10,11,12",
      "A12 (F1): the colliding source lines were re-keyed and the target ids kept, got "
        .. messageIds(conversation))
    local seenIds, unique = {}, true
    for _, message in ipairs(conversation.messages) do
      if seenIds[tostring(message.id)] then
        unique = false
      end
      seenIds[tostring(message.id)] = true
    end
    check(unique, "A12 (F1): message ids are unique in the merged thread")
    check(Store.HasMessageId(conversation, "10") and Store.HasMessageId(conversation, "10-merge"),
      "A12 (F1): both the target line and the kept source line are addressable by id")

    -- Later lookups find the right line: the target's id resolves to the
    -- target's line, the re-keyed source id to the source's line.
    local Comm = W.Comm
    local byTargetId = Comm.FindMessage(conversation, "10")
    check(byTargetId ~= nil and byTargetId.text == "bnet hello",
      "A12 (F1): a lookup by the shared id finds the target's line, got "
        .. tostring(byTargetId and byTargetId.text))
    local byMergedId = Comm.FindMessage(conversation, "10-merge")
    check(byMergedId ~= nil and byMergedId.text == "hey from my warrior",
      "A12 (F1): a lookup by the re-keyed id finds the merged source line, got "
        .. tostring(byMergedId and byMergedId.text))
    local byWire = Comm.FindMessage(conversation, "w-source-11")
    check(byWire ~= nil and byWire.text == "yo",
      "A12 (F1): a lookup by wireId finds the merged outgoing line")

    -- Receipts find the right line: a Seen ack for the merged outgoing line
    -- stamps that line only, not the target's colliding outgoing line.
    local marked = Comm.MarkSeen(rt, BN_KEY, "w-source-11", 1000600)
    check(marked == 1, "A12 (F1): the receipt marked one line, got " .. tostring(marked))
    local yoLine, targetOutLine
    for _, message in ipairs(conversation.messages) do
      if message.text == "yo" then
        yoLine = message
      elseif message.text == "on my way" then
        targetOutLine = message
      end
    end
    check(yoLine ~= nil and yoLine.seenAt == 1000600,
      "A12 (F1): the receipt stamped the merged source line, got "
        .. tostring(yoLine and yoLine.seenAt))
    check(targetOutLine ~= nil and targetOutLine.seenAt == nil,
      "A12 (F1): the target's colliding line was not stamped, got "
        .. tostring(targetOutLine and targetOutLine.seenAt))
  end
end

-- ── A12b: the no-collision merge still keeps every line (12 in → 12 out) ────
do
  local rt = H.NewRuntime(W, { bnetApi = friendGateway(), playerInfoByGUID = playerInfoFor })
  local wowMessages, bnMessages = {}, {}
  for i = 1, 7 do
    wowMessages[#wowMessages + 1] = {
      id = tostring(10 + i - 1), direction = "in", kind = "user", lineID = 10 + i - 1,
      text = "wow line " .. i, sentAt = 999100 + i * 10, channel = "WOW",
      playerName = "Crushin Waves", classTag = "WARRIOR",
    }
  end
  seed(rt, WOW_KEY, {
    channel = "WOW", displayName = "Crushin Waves", guid = "Player-1-40",
    className = "Warrior", classTag = "WARRIOR", unreadCount = 0, unreadActivityCount = 0,
    lastActivityAt = 999170, lastPreview = "wow line 7",
  }, wowMessages)
  for i = 1, 5 do
    bnMessages[#bnMessages + 1] = {
      id = tostring(20 + i - 1), direction = "in", kind = "user", lineID = 20 + i - 1,
      text = "bnet line " .. i, sentAt = 999500 + i * 10, channel = "BN",
      playerName = "Hellswarden#1234", classTag = "WARRIOR",
    }
  end
  seed(rt, BN_KEY, {
    channel = "BN", displayName = "Hellswarden#1234", battleTag = "Hellswarden#1234",
    bnetAccountID = 40, gameAccountName = "Crushin Waves-Whitemane",
    unreadCount = 0, unreadActivityCount = 0, lastActivityAt = 999550, lastPreview = "bnet line 5",
  }, bnMessages)
  local merged = migrateLinked(rt)
  local conversation = Store.Find(rt.store, BN_KEY)
  check(merged == 1 and conversation ~= nil and #(conversation.messages or {}) == 12,
    "A12b: the no-collision merge keeps all 12 lines (7 WOW + 5 BN), got "
      .. tostring(conversation and #(conversation.messages or {})))
  if conversation ~= nil then
    check(messageIds(conversation) == "10,11,12,13,14,15,16,20,21,22,23,24",
      "A12b: no-collision ids stay untouched and chronological, got " .. messageIds(conversation))
  end
end

-- ── A13 (F2): merged character history keeps its own class colour ───────────
-- Ruth's audit t_ef7b0e11, F2: the old WOW lines were compacted with no
-- line-level classTag, so after merging into the BN thread (classTag HUNTER
-- from Ghost Hordes) Crushin Waves' warrior lines rendered bubbleClassTag =
-- HUNTER. Every merged character line renders in its own character's class;
-- the friend's class is untouched.
do
  local gateway = friendGateway()
  local world = freshWorld({ bnetApi = gateway, playerInfoByGUID = playerInfoFor })
  local Win, rt, MigrateIngest, Store = world.Win, world.rt, world.Ingest, world.Store
  Win.Bind(rt)
  Win.Show()
  addConversation(world, WOW_KEY, {
    channel = "WOW", displayName = "Crushin Waves", contactDisplayName = "Crushin Waves",
    guid = "Player-1-40", className = "Warrior", classTag = "WARRIOR",
    raceName = "Orc", raceTag = "Orc", factionName = "Horde",
    unreadCount = 0, unreadActivityCount = 0, lastActivityAt = 999400,
    lastPreview = "are you around",
  }, {
    { id = "10", direction = "in", kind = "user", lineID = 10, text = "hey from my warrior",
      sentAt = 999100, channel = "WOW", playerName = "Crushin Waves" },
    { id = "12", direction = "in", kind = "user", lineID = 12, text = "are you around",
      sentAt = 999400, channel = "WOW", playerName = "Crushin Waves" },
    { id = "13", direction = "in", kind = "user", lineID = 13, text = "explicit class line",
      sentAt = 999450, channel = "WOW", playerName = "Crushin Waves", classTag = "WARRIOR" },
  })
  addConversation(world, BN_KEY, {
    channel = "BN", displayName = "Hellswarden#1234", battleTag = "Hellswarden#1234",
    bnetAccountID = 40, gameAccountName = "Crushin Waves-Whitemane",
    className = "Hunter", classTag = "HUNTER",
    unreadCount = 0, unreadActivityCount = 0, lastActivityAt = 999600, lastPreview = "bnet hello",
  }, {
    { id = "20", direction = "in", kind = "user", lineID = 20, text = "bnet hello",
      sentAt = 999600, channel = "BN", playerName = "Hellswarden#1234" },
  })
  local merged = type(MigrateIngest.MigrateLinkedThreads) == "function"
    and MigrateIngest.MigrateLinkedThreads(rt) or -1
  check(merged == 1, "A13 (F2): the saved WOW thread merged into the BN thread, got " .. tostring(merged))
  local conversation = Store.Find(rt.store, BN_KEY)
  check(conversation ~= nil and conversation.classTag == "HUNTER",
    "A13 (F2): the friend's class is untouched (HUNTER), got "
      .. tostring(conversation and conversation.classTag))
  check(conversation ~= nil and conversation.className == "Hunter",
    "A13 (F2): the friend's class name is untouched (Hunter), got "
      .. tostring(conversation and conversation.className))
  if conversation ~= nil then
    local rows = Win.TranscriptRows(conversation, Win.CollectClashingBattleTags(rt.store))
    for _, text in ipairs({ "hey from my warrior", "are you around", "explicit class line" }) do
      local row = findRow(rows, text)
      check(row ~= nil and row.bubbleClassTag == "WARRIOR",
        "A13 (F2): merged warrior line \"" .. text .. "\" renders WARRIOR, got "
          .. tostring(row and row.bubbleClassTag))
      check(row ~= nil and row.classTag == "WARRIOR",
        "A13 (F2): merged warrior line \"" .. text .. "\" carries classTag WARRIOR, got "
          .. tostring(row and row.classTag))
    end
    local friendRow = findRow(rows, "bnet hello")
    check(friendRow ~= nil and friendRow.bubbleClassTag == "HUNTER",
      "A13 (F2): the friend's own line still renders HUNTER, got "
        .. tostring(friendRow and friendRow.bubbleClassTag))
  end
end

if failed == 0 then
  print(("whispers_one_contact_spec: ok (%d checks)"):format(checks))
else
  print(("whispers_one_contact_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
