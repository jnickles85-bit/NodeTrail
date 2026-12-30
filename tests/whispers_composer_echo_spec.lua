-- whispers_composer_echo_spec.lua — the composer-send → `_INFORM` echo
-- round trip (live defect on 6af4e22, proven in game by Jeremy with
-- screenshots: a whisper sent from the Whispers window composer was delivered
-- — the default chat printed `To [GibZombie]` and GibZombie answered — but no
-- outgoing bubble ever entered the thread, and the Seen marker advanced past
-- where the line should have been).
--
-- The round trip is the WHOLE unit under test: the window builds the payload
-- (`Win.BuildPayload` / `Win.SendComposer`) → `Send.Handle` → the gateway →
-- the client fires `CHAT_MSG_*_INFORM` → `Ingest.HandleOutgoing`. It has to
-- end with exactly ONE stored outgoing line in the conversation the window is
-- showing, metadata intact (wireId, replyTo, partIndex/partCount/join), and
-- no line stranded in a conversation the window does not show.
--
-- Pins:
--   C1  composer → echo, WOW (window-built payload): one stored outgoing line
--       in the rendered thread, its text, its wireId, no duplicate, nothing
--       else created;
--   C2  the fresh-character variant — empty per-char state, first composer
--       send on that character (`Win.SendComposer` through the real EditBox
--       handler), first line of a brand-new thread;
--   C3  composer → echo, Battle.net thread, account resolves: one line;
--   C4  RED on 6af4e22 — the Battle.net echo cannot re-resolve the friend's
--       BattleTag (the live API has no account info for the id at echo time):
--       the line is filed into the session-only `unresolved::bn:<id>` thread,
--       invisible in the window's thread and gone at logout. It must land in
--       the thread the composer sent into;
--   C5  RED on 6af4e22 — the echo's account id points at a DIFFERENT friend
--       (Battle.net ids shift): the line must not land in that friend's
--       thread;
--   C6  stock-chat regression pin — an inform echo with no pending entry
--       still stores exactly one line (WOW and BN);
--   C7  long send — every part echo pairs back onto its own line with
--       wireId / partIndex / partCount / join, in the window's thread;
--   C8  A7 — a self-whisper echo pair (same lineID, no pending entry) still
--       stores ONE line;
--   C9  an echo that pairs with a pending entry whose chat lineID the
--       conversation already holds for a DIFFERENT line (chat line ids
--       restart each UI session) is stored, not swallowed;
--   C10 RED on 6b5c0aa — a reused chat lineID pointing at an OLDER line with
--       the SAME text (a) carrying its own wireId and (b) carrying none is
--       still a different line: the old line keeps its id/wireId/sentAt and
--       the new send stands as its own `<id>-out` line;
--   C11 N1 — a composer SELF-whisper still stores ONE line (the incoming
--       line and its echo share the chat line);
--   C12 N3 — a replayed paired echo colliding on the id inserts
--       chronologically, not appended after a later reply.
--
-- Run from the repo root:  lua5.1 tests/whispers_composer_echo_spec.lua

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

local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install({ width = 1920, height = 1080 })
tinsert, tremove, tsort, format = table.insert, table.remove, table.sort, string.format

-- The client's EditBox surface (what a real EditBox carries) — the composer is
-- driven through its real OnEnterPressed handler below.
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

-- ── A fresh copy of the pack's Whispers module (Theme + engine + window) ────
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
  if opts.settings then
    for key, value in pairs(opts.settings) do
      account.settings[key] = value
    end
  end
  world.account, world.character = account, character
  world.clock = opts.clock or { now = 1798432410 }
  _G.time = function() return world.clock.now end
  world.sent = {}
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

local function addConversation(world, key, fields)
  local conversation = world.Store.NewRecord.New(key, fields or {})
  for field, value in pairs(fields or {}) do
    if conversation[field] == nil then
      conversation[field] = value
    end
  end
  world.rt.store.conversations[key] = conversation
  return conversation
end

local function whisperArgs(text, name, lineID, guid)
  return text, name, "Common", nil, nil, nil, 0, 0, "", 0, lineID, guid
end

local function bnArgs(text, name, lineID, guid, bnetAccountID)
  return text, name, "Common", nil, nil, nil, 0, 0, "", 0, lineID, guid, bnetAccountID
end

-- A recording character gateway (the composer's whisper goes out through it).
local function characterGateway(world)
  local api = { calls = {} }
  function api.SendChatMessage(text, chatType, language, target)
    api.calls[#api.calls + 1] = { text = text, chatType = chatType, target = target }
  end
  world.rt.chatApi = api
  return api
end

-- A Battle.net friend: GibZombie#1629, account 19, on the warlock's realm.
local function gibzombieInfo()
  return {
    battleTag = "GibZombie#1629",
    bnetAccountID = 19,
    isOnline = true,
    accountName = "GibZombie",
    gameAccountInfo = {
      characterName = "GibZombie",
      realmName = "Whitemane",
      playerGuid = "Player-6796-0180E9BC",
      className = "Paladin",
      raceName = "Dwarf",
      factionName = "Alliance",
      isOnline = true,
    },
  }
end

local function otherFriendInfo()
  return {
    battleTag = "OtherFriend#9999",
    bnetAccountID = 19,
    isOnline = true,
    accountName = "OtherFriend",
    gameAccountInfo = {
      characterName = "Otherfriend",
      realmName = "Whitemane",
      playerGuid = "Player-6796-0000AAAA",
      className = "Mage",
      raceName = "Human",
      factionName = "Alliance",
      isOnline = true,
    },
  }
end

-- bnetApi whose account lookups can be switched off / pointed at another
-- friend, the way the live Battle.net API answers when the friend's account
-- entry is gone or the numeric id has shifted.
local function battleNetGateway()
  local api = { sends = {}, accountUp = true, wrongFriend = false }
  api.GetNumFriends = function() return 1 end
  api.GetFriendAccountInfo = function()
    if api.wrongFriend then return otherFriendInfo() end
    return gibzombieInfo()
  end
  api.GetAccountInfoByID = function(id)
    if id ~= 19 then return nil end
    if api.wrongFriend then return otherFriendInfo() end
    if api.accountUp then return gibzombieInfo() end
    return nil
  end
  api.GetAccountInfoByGUID = function(guid)
    if api.wrongFriend and guid == "Player-6796-0000AAAA" then return otherFriendInfo() end
    if api.accountUp and guid == "Player-6796-0180E9BC" then return gibzombieInfo() end
    return nil
  end
  api.SendWhisper = function(id, text)
    api.sends[#api.sends + 1] = { id = id, text = text }
    return true
  end
  return api
end

local BN_KEY = "bnet::BN::gibzombie#1629"

-- The Battle.net thread as it stands on the warlock (Mark Warlockberg) at the
-- moment of the live defect: history from the paladin's sessions plus the
-- warlock's own lines, the last one GibZombie's `okay`.
local function seedBattleNetThread(world)
  local conversation = addConversation(world, BN_KEY, {
    channel = "BN", displayName = "GibZombie#1629", battleTag = "GibZombie#1629",
    bnetAccountID = 19, gameAccountName = "Johnny Jerkins",
    className = "Paladin", classTag = "PALADIN", raceName = "Dwarf", raceTag = "Dwarf",
    factionName = "Alliance",
  })
  conversation.guid = "Player-6796-0180E9BC"
  table.insert(conversation.messages, {
    id = "13", direction = "out", kind = "user", lineID = 13, wireId = "tqqnb6-2",
    text = "Yeah he still has it, ill probably run him to stormwind to sit out side of the AH",
    sentAt = 1798432387, senderName = "Mark", senderClassTag = "WARLOCK",
  })
  table.insert(conversation.messages, {
    id = "14", direction = "in", kind = "user", lineID = 14, channel = "BN",
    playerName = "GibZombie#1629", text = "okay", sentAt = 1798432400, classTag = "PALADIN",
  })
  conversation.lastActivityAt = 1798432400
  conversation.lastActivityLineID = 14
  conversation.lastIncomingAt = 1798432400
  conversation.lastIncomingLineID = 14
  conversation.lastIncomingPreview = "okay"
  conversation.lastPreview = "okay"
  return conversation
end

-- The conversation the window paints as the thread (the rows the user sees).
local function renderedRows(world, key)
  local conversation = world.Store.Find(world.rt.store, key)
  local clashes = world.Win.CollectClashingBattleTags(world.rt.store)
  return world.Win.TranscriptRows(conversation, clashes)
end

local function renderedTexts(rows)
  local out = {}
  for i, row in ipairs(rows) do
    out[i] = tostring(row.direction) .. ":" .. tostring(row.text)
  end
  return out
end

local function renderedHas(rows, direction, text)
  for _, row in ipairs(rows) do
    if row.direction == direction and row.text == text then
      return true
    end
  end
  return false
end

local function countRendered(rows, direction, text)
  local n = 0
  for _, row in ipairs(rows) do
    if row.direction == direction and row.text == text then
      n = n + 1
    end
  end
  return n
end

local function storedOutLines(conversation)
  local out = {}
  for _, message in ipairs(conversation and conversation.messages or {}) do
    if message.direction == "out" then
      out[#out + 1] = message
    end
  end
  return out
end

local function otherConversations(world, key)
  local names = {}
  world.Store.ForEachConversation(world.rt.store, function(otherKey, conversation)
    if otherKey ~= key then
      names[#names + 1] = otherKey .. "=" .. #(conversation.messages or {})
    end
  end)
  return names
end

local LOST_TEXT = "this having to drink for mana is fun :X lol"

-- ── C1: composer → echo, WOW, window-built payload ──────────────────────────
do
  local world = freshWorld({ localProfileId = "tester-realm", localPlayerName = "Tester" })
  local Win, rt, Store, Ingest, W = world.Win, world.rt, world.Store, world.Ingest, world.W
  local chatApi = characterGateway(world)
  Win.Bind(rt)
  local key = "wow::WOW::bob"
  local bob = addConversation(world, key, { channel = "WOW", displayName = "Bob" })
  bob.guid = "Player-1-2"
  table.insert(bob.messages, { id = "700", direction = "in", kind = "user", lineID = 700,
    playerName = "Bob", text = "hey", sentAt = 1798432400 })
  bob.lastActivityAt = 1798432400
  bob.lastIncomingAt = 1798432400
  Win.Show()
  Win.Select(key)

  local payload = Win.BuildPayload(rt, Store.Find(rt.store, key), "hello from the composer")
  local sent = world.Send.Handle(rt, payload)
  check(sent == true, "C1: the composer send left the gateway")
  check(#chatApi.calls == 1 and chatApi.calls[1].text == "hello from the composer",
    "C1: SendChatMessage carried the composer text")
  check(world.Pending.Count(rt) == 1, "C1: one pending entry awaits its echo")

  world.clock.now = world.clock.now + 1
  Ingest.Dispatch(rt, "CHAT_MSG_WHISPER_INFORM", whisperArgs("hello from the composer", "Bob", 701, "Player-1-2"))

  local conversation = Store.Find(rt.store, key)
  local outgoing = storedOutLines(conversation)
  check(#outgoing == 1, "C1: exactly ONE stored outgoing line, got " .. tostring(#outgoing))
  check(outgoing[1] ~= nil and outgoing[1].text == "hello from the composer",
    "C1: the stored outgoing line carries the sent text")
  check(outgoing[1] ~= nil and outgoing[1].wireId ~= nil, "C1: the line carries its pending wireId")
  check(outgoing[1] ~= nil and outgoing[1].delivery == nil, "C1: a delivered line carries no delivery field")
  local rows = renderedRows(world, key)
  check(countRendered(rows, "out", "hello from the composer") == 1,
    "C1: the rendered thread shows exactly one outgoing bubble")
  check(renderedHas(rows, "in", "hey"), "C1: the incoming line is still rendered")
  check(#otherConversations(world, key) == 0,
    "C1: no line stranded in another conversation (" .. table.concat(otherConversations(world, key), ", ") .. ")")
  check(world.Pending.Count(rt) == 0, "C1: the pending entry was consumed")
end

-- ── C2: the fresh-character variant (first composer send on that character) ─
do
  local world = freshWorld({ localProfileId = "markwarlockberg-whitemane", localPlayerName = "Mark",
    localPlayerClassTag = "WARLOCK" })
  local Win, rt, Store, Ingest, W = world.Win, world.rt, world.Store, world.Ingest, world.W
  local chatApi = characterGateway(world)
  Win.Bind(rt)
  check(world.character.activeConversationKey == nil,
    "C2: a fresh character starts with no selected conversation")
  -- the player types a new whisper target and hits Enter (the + New flow)
  local key = Win.StartConversationWith("GibZombie")
  check(key == "wow::WOW::gibzombie", "C2: the new recipient keys the thread ingest will use, got " .. tostring(key))
  Win.Show()
  local composer = W.composer
  composer:SetText(LOST_TEXT)
  composer.cursor = #LOST_TEXT
  composer:GetScript("OnEnterPressed")(composer)
  check(#chatApi.calls == 1 and chatApi.calls[1].target == "GibZombie",
    "C2: Enter on the composer sends one whisper to the target")

  world.clock.now = world.clock.now + 1
  Ingest.Dispatch(rt, "CHAT_MSG_WHISPER_INFORM", whisperArgs(LOST_TEXT, "GibZombie", 15, "Player-6796-0180E9BC"))
  Ingest.Dispatch(rt, "CHAT_MSG_WHISPER", whisperArgs("haha yeah", "GibZombie", 16, "Player-6796-0180E9BC"))

  local conversation = Store.Find(rt.store, Win.ActiveKey())
  check(conversation ~= nil, "C2: the window is showing a conversation")
  local outgoing = storedOutLines(conversation)
  check(#outgoing == 1, "C2: exactly ONE stored outgoing line in the thread the window shows, got "
    .. tostring(#outgoing))
  check(outgoing[1] ~= nil and outgoing[1].text == LOST_TEXT, "C2: the lost line's text is stored")
  check(outgoing[1] ~= nil and outgoing[1].wireId ~= nil, "C2: the echoed line carries its pending wireId")
  local rows = renderedRows(world, Win.ActiveKey())
  check(countRendered(rows, "out", LOST_TEXT) == 1, "C2: the rendered thread shows the outgoing bubble once")
  check(renderedHas(rows, "in", "haha yeah"), "C2: the reply renders after it")
  local ordered = renderedTexts(rows)
  check(ordered[1] == "out:" .. LOST_TEXT and ordered[2] == "in:haha yeah",
    "C2: the send sits before the reply in the transcript (" .. table.concat(ordered, " | ") .. ")")
end

-- ── C3: composer → echo, Battle.net thread, the account resolves ────────────
do
  local world = freshWorld({ localProfileId = "markwarlockberg-whitemane", localPlayerName = "Mark",
    localPlayerClassTag = "WARLOCK", characterState = {} })
  local bnetApi = battleNetGateway()
  world.rt.bnetApi = bnetApi
  local Win, rt, Store, Ingest = world.Win, world.rt, world.Store, world.Ingest
  Win.Bind(rt)
  local conversation = seedBattleNetThread(world)
  Win.Show()
  Win.Select(BN_KEY)

  local payload = Win.BuildPayload(rt, conversation, LOST_TEXT)
  check(world.Send.Handle(rt, payload) == true, "C3: the Battle.net composer send left the gateway")
  check(#bnetApi.sends == 1 and bnetApi.sends[1].id == 19, "C3: BNSendWhisper was handed the live account id")

  world.clock.now = world.clock.now + 1
  Ingest.Dispatch(rt, "CHAT_MSG_BN_WHISPER_INFORM",
    bnArgs(LOST_TEXT, "GibZombie", 15, "Player-6796-0180E9BC", 19))

  local after = Store.Find(rt.store, BN_KEY)
  local outgoing = storedOutLines(after)
  check(#outgoing == 2, "C3: the thread holds the earlier send plus the new one, got " .. tostring(#outgoing))
  check(outgoing[2] ~= nil and outgoing[2].text == LOST_TEXT, "C3: the echoed line is the last outgoing line")
  check(outgoing[2] ~= nil and outgoing[2].wireId ~= nil, "C3: the echoed line carries its pending wireId")
  check(countRendered(renderedRows(world, BN_KEY), "out", LOST_TEXT) == 1,
    "C3: the rendered thread shows exactly one bubble for it")
  check(#otherConversations(world, BN_KEY) == 0,
    "C3: nothing stranded elsewhere (" .. table.concat(otherConversations(world, BN_KEY), ", ") .. ")")
end

-- ── C4: RED on 6af4e22 — the Battle.net echo cannot re-resolve the BattleTag ─
-- The composer sends into the friend's Battle.net thread; when the client
-- fires the inform echo the live account lookup answers nothing for that id
-- (the friend's account entry is gone / the numeric id shifted). The echo
-- used to be filed into the session-only `unresolved::bn:<id>` thread: never
-- in the thread the window shows, and gone at logout.
do
  local world = freshWorld({ localProfileId = "markwarlockberg-whitemane", localPlayerName = "Mark",
    localPlayerClassTag = "WARLOCK", characterState = {} })
  local bnetApi = battleNetGateway()
  world.rt.bnetApi = bnetApi
  local Win, rt, Store, Ingest = world.Win, world.rt, world.Store, world.Ingest
  Win.Bind(rt)
  local conversation = seedBattleNetThread(world)
  Win.Show()
  Win.Select(BN_KEY)

  local payload = Win.BuildPayload(rt, conversation, LOST_TEXT)
  check(world.Send.Handle(rt, payload) == true, "C4: the Battle.net composer send left the gateway")

  bnetApi.accountUp = false
  world.clock.now = world.clock.now + 1
  local _, echoInfo = Ingest.Dispatch(rt, "CHAT_MSG_BN_WHISPER_INFORM",
    bnArgs(LOST_TEXT, "GibZombie", 15, "Player-6796-0180E9BC", 19))
  check(echoInfo ~= nil and echoInfo.outgoingFromPendingSend == true,
    "C4: the echo paired with the pending send")
  check(echoInfo ~= nil and echoInfo.conversationKey == BN_KEY,
    "C4: the echo is filed in the conversation the composer sent into, got " .. tostring(echoInfo and echoInfo.conversationKey))

  local after = Store.Find(rt.store, BN_KEY)
  local outgoing = storedOutLines(after)
  check(#outgoing == 2, "C4: the thread the window shows holds the new outgoing line, got " .. tostring(#outgoing))
  check(outgoing[2] ~= nil and outgoing[2].text == LOST_TEXT, "C4: the sent text is in the thread")
  check(outgoing[2] ~= nil and outgoing[2].wireId ~= nil, "C4: the echoed line carries its pending wireId")
  check(countRendered(renderedRows(world, BN_KEY), "out", LOST_TEXT) == 1,
    "C4: the rendered thread shows exactly one outgoing bubble for it")
  check(#otherConversations(world, BN_KEY) == 0,
    "C4: no line stranded in another conversation (" .. table.concat(otherConversations(world, BN_KEY), ", ") .. ")")
  check(world.Pending.Count(rt) == 0, "C4: the pending entry was consumed, never left behind")
end

-- ── C5: RED on 6af4e22 — the echo's account id points at a DIFFERENT friend ─
do
  local world = freshWorld({ localProfileId = "markwarlockberg-whitemane", localPlayerName = "Mark",
    localPlayerClassTag = "WARLOCK", characterState = {} })
  local bnetApi = battleNetGateway()
  world.rt.bnetApi = bnetApi
  local Win, rt, Store, Ingest = world.Win, world.rt, world.Store, world.Ingest
  Win.Bind(rt)
  local conversation = seedBattleNetThread(world)
  Win.Show()
  Win.Select(BN_KEY)

  local payload = Win.BuildPayload(rt, conversation, LOST_TEXT)
  check(world.Send.Handle(rt, payload) == true, "C5: the Battle.net composer send left the gateway")

  bnetApi.wrongFriend = true
  world.clock.now = world.clock.now + 1
  Ingest.Dispatch(rt, "CHAT_MSG_BN_WHISPER_INFORM",
    bnArgs(LOST_TEXT, "GibZombie", 15, "Player-6796-0000AAAA", 19))

  local after = Store.Find(rt.store, BN_KEY)
  check(#storedOutLines(after) == 2,
    "C5: the line lands in the thread the composer sent into, got " .. tostring(#storedOutLines(after)))
  check(Store.Find(rt.store, "bnet::BN::otherfriend#9999") == nil,
    "C5: no conversation is opened for the friend the id now points at")
  check(countRendered(renderedRows(world, BN_KEY), "out", LOST_TEXT) == 1,
    "C5: the rendered thread shows the outgoing bubble once")
end

-- ── C6: stock-chat regression pin — inform with no pending entry ────────────
do
  local world = freshWorld({ localProfileId = "markwarlockberg-whitemane", localPlayerName = "Mark" })
  local Win, rt, Store, Ingest = world.Win, world.rt, world.Store, world.Ingest
  local bnetApi = battleNetGateway()
  rt.bnetApi = bnetApi
  Win.Bind(rt)
  local key = "wow::WOW::bob"
  addConversation(world, key, { channel = "WOW", displayName = "Bob" })
  local bnConversation = seedBattleNetThread(world)

  local _, wowInfo = Ingest.Dispatch(rt, "CHAT_MSG_WHISPER_INFORM",
    whisperArgs("typed in the Blizzard chat box", "Bob", 810, "Player-1-2"))
  check(wowInfo ~= nil and wowInfo.outgoingFromPendingSend == false,
    "C6: an inform echo with no pending entry consumes nothing")
  local bob = Store.Find(rt.store, key)
  check(#storedOutLines(bob) == 1 and bob.messages[1].text == "typed in the Blizzard chat box",
    "C6: the stock-chat WOW echo stores exactly one outgoing line")
  check(countRendered(renderedRows(world, key), "out", "typed in the Blizzard chat box") == 1,
    "C6: and the rendered thread shows it once")

  Ingest.Dispatch(rt, "CHAT_MSG_BN_WHISPER_INFORM",
    bnArgs("typed a BN whisper in the chat box", "GibZombie", 16, "Player-6796-0180E9BC", 19))
  local bnAfter = Store.Find(rt.store, BN_KEY)
  check(#storedOutLines(bnAfter) == 2 and storedOutLines(bnAfter)[2].text == "typed a BN whisper in the chat box",
    "C6: the stock-chat Battle.net echo stores exactly one line in the BN thread")
  check(#otherConversations(world, BN_KEY) == 1,
    "C6: only the WOW conversation exists besides the BN thread ("
      .. table.concat(otherConversations(world, BN_KEY), ", ") .. ")")
  check(bnConversation ~= nil, "C6: the BN thread is the one being compared")
end

-- ── C7: long send — every part echo pairs with its metadata ─────────────────
do
  local world = freshWorld({ localProfileId = "tester-realm", localPlayerName = "Tester" })
  local Win, rt, Store, Ingest = world.Win, world.rt, world.Store, world.Ingest
  local chatApi = characterGateway(world)
  local key = "wow::WOW::bob"
  addConversation(world, key, { channel = "WOW", displayName = "Bob", guid = "Player-1-2" })
  Win.Bind(rt)
  Win.Show()
  Win.Select(key)

  local longText = string.rep("part one of a long whisper. ", 6) .. string.rep("second half. ", 12)
  local payload = Win.BuildPayload(rt, Store.Find(rt.store, key), longText)
  check(world.Send.Handle(rt, payload) == true, "C7: the long composer send left the gateway")
  check(#chatApi.calls >= 2, "C7: the long whisper went out in parts, got " .. tostring(#chatApi.calls))
  local partCount = #chatApi.calls
  for index, call in ipairs(chatApi.calls) do
    world.clock.now = world.clock.now + 1
    Ingest.Dispatch(rt, "CHAT_MSG_WHISPER_INFORM", whisperArgs(call.text, "Bob", 900 + index, "Player-1-2"))
  end

  local conversation = Store.Find(rt.store, key)
  local outgoing = storedOutLines(conversation)
  check(#outgoing == partCount, "C7: one stored line per sent part, got " .. tostring(#outgoing)
    .. " for " .. tostring(partCount) .. " parts")
  local wireIds, partsSeen = {}, 0
  for _, line in ipairs(outgoing) do
    if line.wireId ~= nil then
      wireIds[line.wireId] = true
    end
    if line.partIndex ~= nil and line.partCount == partCount then
      partsSeen = partsSeen + 1
    end
  end
  local distinctWires = 0
  for _ in pairs(wireIds) do
    distinctWires = distinctWires + 1
  end
  check(distinctWires == 1, "C7: every part shares one wireId, saw " .. tostring(distinctWires))
  check(partsSeen == partCount, "C7: every echoed part carries partIndex/partCount, got " .. tostring(partsSeen))
  check(outgoing[1] ~= nil and outgoing[1].join == nil,
    "C7: the first part carries no join (nothing precedes it)")
  check(outgoing[2] ~= nil and outgoing[2].join ~= nil,
    "C7: a later part carries the join metadata")
  local rows = renderedRows(world, key)
  local renderedOut = 0
  for _, row in ipairs(rows) do
    if row.direction == "out" then
      renderedOut = renderedOut + 1
    end
  end
  check(renderedOut == partCount, "C7: the rendered thread paints every part, got " .. tostring(renderedOut))
  check(world.Pending.Count(rt) == 0, "C7: every pending part was consumed")
end

-- ── C8: A7 — a self-whisper echo pair still stores ONE line ─────────────────
do
  local world = freshWorld({ localProfileId = "tester-realm", localPlayerName = "Tester" })
  local rt, Store, Ingest = world.rt, world.Store, world.Ingest
  world.Win.Bind(rt)
  Ingest.Dispatch(rt, "CHAT_MSG_WHISPER", whisperArgs("to myself", "Tester", 60, "Player-1-1"))
  Ingest.Dispatch(rt, "CHAT_MSG_WHISPER_INFORM", whisperArgs("to myself", "Tester", 60, "Player-1-1"))
  local selfConv = Store.Find(rt.store, "wow::WOW::tester")
  check(selfConv ~= nil and #selfConv.messages == 1,
    "C8: A7 self-whisper echo pair stores ONE line, got " .. tostring(selfConv and #selfConv.messages))
end

-- ── C9: a reused chat lineID must not swallow the composer's line ───────────
-- Chat line ids restart with each UI session (the warlock's first line of the
-- session was lineID 8). A conversation that already holds an outgoing line
-- with that id from an earlier session must still take the new message.
do
  local world = freshWorld({ localProfileId = "tester-realm", localPlayerName = "Tester" })
  local Win, rt, Store, Ingest = world.Win, world.rt, world.Store, world.Ingest
  characterGateway(world)
  Win.Bind(rt)
  local key = "wow::WOW::bob"
  local bob = addConversation(world, key, { channel = "WOW", displayName = "Bob", guid = "Player-1-2" })
  table.insert(bob.messages, { id = "8", direction = "out", kind = "user", lineID = 8,
    text = "an earlier session's line", sentAt = 1798430000, senderName = "Tester" })
  bob.lastActivityAt = 1798430000
  Win.Show()
  Win.Select(key)

  local payload = Win.BuildPayload(rt, Store.Find(rt.store, key), LOST_TEXT)
  check(world.Send.Handle(rt, payload) == true, "C9: the composer send left the gateway")
  world.clock.now = world.clock.now + 1
  Ingest.Dispatch(rt, "CHAT_MSG_WHISPER_INFORM", whisperArgs(LOST_TEXT, "Bob", 8, "Player-1-2"))

  local after = Store.Find(rt.store, key)
  local outgoing = storedOutLines(after)
  check(#outgoing == 2, "C9: the earlier line and the new one both stand, got " .. tostring(#outgoing))
  local found, withWire = false, false
  for _, line in ipairs(outgoing) do
    if line.text == LOST_TEXT then
      found = true
      if line.wireId ~= nil then
        withWire = true
      end
    end
  end
  check(found, "C9: the composer's line is stored despite the reused chat line id")
  check(withWire, "C9: and it carries its pending wireId")
  check(countRendered(renderedRows(world, key), "out", LOST_TEXT) == 1,
    "C9: the rendered thread shows the new line exactly once")
  check(after.messages[1] ~= nil and after.messages[1].id == "8" and after.messages[1].text == "an earlier session's line",
    "C9: the earlier session's line is untouched")
end

-- ── C10: a reused chat lineID pointing at a SAME-TEXT line still stores ─────
-- Chat line ids restart with each UI session, and a long-lived profile can
-- hold an outgoing line from an earlier session with the same id AND the same
-- words (a friend gets told "ok" every day). The stored line is NOT this
-- send: pairing on id + direction + text alone would consume the pending
-- entry, stamp the new send's metadata onto the old line (leaving its sentAt
-- at the old session's) and store nothing new — the same
-- delivered-but-invisible defect the composer fix exists to remove.
do
  -- (a) the earlier line carries a wireId from its own send
  local world = freshWorld({ localProfileId = "tester-realm", localPlayerName = "Tester" })
  local Win, rt, Store, Ingest = world.Win, world.rt, world.Store, world.Ingest
  characterGateway(world)
  Win.Bind(rt)
  local key = "wow::WOW::bob"
  local bob = addConversation(world, key, { channel = "WOW", displayName = "Bob", guid = "Player-1-2" })
  table.insert(bob.messages, { id = "8", direction = "out", kind = "user", lineID = 8,
    text = "ok", sentAt = 1798430000, wireId = "old-1", senderName = "Tester" })
  bob.lastActivityAt = 1798430000
  Win.Show()
  Win.Select(key)

  local payload = Win.BuildPayload(rt, Store.Find(rt.store, key), "ok")
  check(world.Send.Handle(rt, payload) == true, "C10a: the composer send left the gateway")
  local echoAt = world.clock.now + 1
  world.clock.now = echoAt
  Ingest.Dispatch(rt, "CHAT_MSG_WHISPER_INFORM", whisperArgs("ok", "Bob", 8, "Player-1-2"))

  local after = Store.Find(rt.store, key)
  local outgoing = storedOutLines(after)
  check(#outgoing == 2, "C10a: the earlier same-text line and the new send both stand, got "
    .. tostring(#outgoing))
  check(#after.messages == 2, "C10a: the conversation holds both lines, got " .. tostring(#after.messages))
  check(after.messages[1] ~= nil and after.messages[1].id == "8" and after.messages[1].text == "ok"
      and after.messages[1].wireId == "old-1" and after.messages[1].sentAt == 1798430000,
    "C10a: the earlier session's line keeps its own id, wireId and sentAt")
  local newLine = after.messages[2]
  check(newLine ~= nil and newLine.direction == "out" and newLine.text == "ok",
    "C10a: the new send is stored as its own outgoing line")
  check(newLine ~= nil and newLine.id ~= "8" and newLine.id == "8-out",
    "C10a: the new send gets a fresh id, got " .. tostring(newLine and newLine.id))
  check(newLine ~= nil and newLine.wireId ~= nil and newLine.wireId ~= "old-1",
    "C10a: the new send carries its own wireId")
  check(newLine ~= nil and newLine.sentAt == echoAt,
    "C10a: the new send carries its own send time, got " .. tostring(newLine and newLine.sentAt))
  check(world.Pending.Count(rt) == 0, "C10a: the pending entry was consumed")
  check(countRendered(renderedRows(world, key), "out", "ok") == 2,
    "C10a: the rendered thread shows both sends")

  -- (b) the earlier line carries no wireId at all
  local world2 = freshWorld({ localProfileId = "tester-realm", localPlayerName = "Tester" })
  local Win2, rt2, Store2, Ingest2 = world2.Win, world2.rt, world2.Store, world2.Ingest
  characterGateway(world2)
  Win2.Bind(rt2)
  local bob2 = addConversation(world2, key, { channel = "WOW", displayName = "Bob", guid = "Player-1-2" })
  table.insert(bob2.messages, { id = "9", direction = "out", kind = "user", lineID = 9,
    text = "lol", sentAt = 1798430000, senderName = "Tester" })
  bob2.lastActivityAt = 1798430000
  Win2.Show()
  Win2.Select(key)

  local payload2 = Win2.BuildPayload(rt2, Store2.Find(rt2.store, key), "lol")
  check(world2.Send.Handle(rt2, payload2) == true, "C10b: the composer send left the gateway")
  local echoAt2 = world2.clock.now + 1
  world2.clock.now = echoAt2
  Ingest2.Dispatch(rt2, "CHAT_MSG_WHISPER_INFORM", whisperArgs("lol", "Bob", 9, "Player-1-2"))

  local after2 = Store2.Find(rt2.store, key)
  local outgoing2 = storedOutLines(after2)
  check(#outgoing2 == 2, "C10b: the earlier same-text line and the new send both stand, got "
    .. tostring(#outgoing2))
  check(#after2.messages == 2, "C10b: the conversation holds both lines, got " .. tostring(#after2.messages))
  check(after2.messages[1] ~= nil and after2.messages[1].id == "9" and after2.messages[1].text == "lol"
      and after2.messages[1].wireId == nil and after2.messages[1].sentAt == 1798430000,
    "C10b: the earlier line without a wireId is not stamped with the new send's metadata")
  local newLine2 = after2.messages[2]
  check(newLine2 ~= nil and newLine2.direction == "out" and newLine2.text == "lol",
    "C10b: the new send is stored as its own outgoing line")
  check(newLine2 ~= nil and newLine2.id ~= "9" and newLine2.id == "9-out",
    "C10b: the new send gets a fresh id, got " .. tostring(newLine2 and newLine2.id))
  check(newLine2 ~= nil and newLine2.wireId ~= nil, "C10b: the new send carries its own wireId")
  check(newLine2 ~= nil and newLine2.sentAt == echoAt2,
    "C10b: the new send carries its own send time, got " .. tostring(newLine2 and newLine2.sentAt))
  check(world2.Pending.Count(rt2) == 0, "C10b: the pending entry was consumed")
end

-- ── C11: a composer SELF-whisper still stores ONE line (N1) ─────────────────
-- The client fires the incoming line and its _INFORM echo for the same chat
-- line when you whisper yourself. Base stored one line (A7 dropped the echo);
-- with a pending entry the paired path must keep that single line rather than
-- painting the message twice (in and out).
do
  local world = freshWorld({ localProfileId = "tester-realm", localPlayerName = "Tester" })
  local Win, rt, Store, Ingest = world.Win, world.rt, world.Store, world.Ingest
  characterGateway(world)
  Win.Bind(rt)
  local key = "wow::WOW::tester"
  addConversation(world, key, { channel = "WOW", displayName = "Tester", guid = "Player-1-1" })
  Win.Show()
  Win.Select(key)

  local payload = Win.BuildPayload(rt, Store.Find(rt.store, key), "note to self")
  check(world.Send.Handle(rt, payload) == true, "C11: the self-whisper composer send left the gateway")
  Ingest.Dispatch(rt, "CHAT_MSG_WHISPER", whisperArgs("note to self", "Tester", 60, "Player-1-1"))
  local echoAt = world.clock.now + 1
  world.clock.now = echoAt
  Ingest.Dispatch(rt, "CHAT_MSG_WHISPER_INFORM", whisperArgs("note to self", "Tester", 60, "Player-1-1"))

  local after = Store.Find(rt.store, key)
  check(#after.messages == 1, "C11: a composer self-whisper stores ONE line, got " .. tostring(#after.messages))
  check(after.messages[1] ~= nil and after.messages[1].text == "note to self",
    "C11: the single stored line carries the message")
  check(world.Pending.Count(rt) == 0, "C11: the pending entry was consumed")
end

-- ── C12: a replayed paired echo colliding on the id keeps its real time (N3) ─
-- The duplicate-id fallback on the replayed path must insert chronologically,
-- not append after lines that came later.
do
  local world = freshWorld({ localProfileId = "tester-realm", localPlayerName = "Tester" })
  local Win, rt, Store, Ingest = world.Win, world.rt, world.Store, world.Ingest
  characterGateway(world)
  Win.Bind(rt)
  local key = "wow::WOW::bob"
  local bob = addConversation(world, key, { channel = "WOW", displayName = "Bob", guid = "Player-1-2" })
  table.insert(bob.messages, { id = "8", direction = "out", kind = "user", lineID = 8,
    text = "an earlier session's line", sentAt = 1798430000, senderName = "Tester" })
  table.insert(bob.messages, { id = "40", direction = "in", kind = "user", lineID = 40,
    text = "a later reply", sentAt = 1798432600, playerName = "Bob" })
  bob.lastActivityAt = 1798432600
  bob.lastActivityLineID = 40
  Win.Show()
  Win.Select(key)

  local payload = Win.BuildPayload(rt, Store.Find(rt.store, key), LOST_TEXT)
  check(world.Send.Handle(rt, payload) == true, "C12: the composer send left the gateway")
  local replayPayload = Ingest.BuildPayload(rt, "CHAT_MSG_WHISPER_INFORM",
    whisperArgs(LOST_TEXT, "Bob", 8, "Player-1-2"))
  replayPayload.replayedAt = 1798432420
  Ingest.HandlePayload(rt, "CHAT_MSG_WHISPER_INFORM", replayPayload)

  local after = Store.Find(rt.store, key)
  local outgoing = storedOutLines(after)
  check(#outgoing == 2, "C12: the earlier line and the replayed send both stand, got "
    .. tostring(#outgoing))
  check(after.messages[1] ~= nil and after.messages[1].id == "8" and after.messages[1].text == "an earlier session's line",
    "C12: the earlier session's line is first")
  check(after.messages[2] ~= nil and after.messages[2].text == LOST_TEXT,
    "C12: the replayed paired echo lands at its real time, before the later reply")
  check(after.messages[3] ~= nil and after.messages[3].id == "40",
    "C12: the later reply still stands after it")
  check(world.Pending.Count(rt) == 0, "C12: the pending entry was consumed")
end

print(string.format("whispers_composer_echo_spec: %d checks, %d failed", checks, failed))
if failed > 0 then
  os.exit(1)
end
