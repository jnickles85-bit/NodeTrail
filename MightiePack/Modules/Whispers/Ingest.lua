-- MightiePack / Modules / Whispers / Ingest.lua
--
-- The live-event ingest for Whispers (spec §10): one event frame, the
-- payload mapping, the never-drop dispatch (A1/A2), the outgoing echo path
-- (pending pairing) and the system-line failure path (failed sends).
-- Ported from WhisperMessenger v2.2.5 Core/Bootstrap/EventBridge/LivePayload.lua,
-- Core/EventRouter/*.lua (IncomingWhisper, OutgoingWhisper, WhisperMessage,
-- FailedWhisper) and WhisperIngestFailsafe.lua.
--
-- Events (9 live + 2 lifecycle; §10): CHAT_MSG_WHISPER,
-- CHAT_MSG_WHISPER_INFORM, CHAT_MSG_AFK, CHAT_MSG_DND,
-- CAN_LOCAL_WHISPER_TARGET_RESPONSE, CHAT_MSG_BN_WHISPER,
-- CHAT_MSG_BN_WHISPER_INFORM, CHAT_MSG_BN_WHISPER_PLAYER_OFFLINE,
-- CHAT_MSG_SYSTEM, PLAYER_ENTERING_WORLD, PLAYER_LOGOUT.
-- A3 (superseded Dec 28 2026 — the WhisperMessenger parity FOUNDATION card):
-- CHAT_MSG_ADDON / BN_CHAT_MSG_ADDON are registered by Modules/Whispers/Comm.lua
-- on their own frame ("MightiePackWhispersComm"), never here — the chat event
-- frame's list above is unchanged, so a chat whisper never waits on the comm
-- channel.
--
-- Dispatch rules:
--   * A1 — a whisper that cannot be keyed or resolves ambiguously lands in a
--     quarantine thread (displays, needsResolution) or, for a BN line with no
--     BattleTag yet, in the in-memory unresolved conversation (A2). It is
--     never dropped; only a line with no text at all is.
--   * A7 — the store's append paths ignore a duplicate message id (self-
--     whisper echo pairs).
--   * Failsafe — 3 consecutive handler errors set rt.filtersDisabled for the
--     session, unregister the chat filters, print once. The store keeps
--     recording; only hiding stops.
--
-- `delivery`-free outgoing lines come from the `_INFORM` echo, never written
-- optimistically (settled, do not "fix"). The echo pairs with its pending
-- entry FIRST and stores the line in the conversation that entry was recorded
-- under — the one the composer sent into — because the echo's own contact
-- resolution reads live data again and can disagree with it (a Battle.net
-- account id the API no longer answers for lands on the session-only
-- `unresolved::bn:<id>` thread, or on another friend's thread when the numeric
-- id has shifted). A stock-chat echo (no pending entry) keeps resolving its
-- key exactly as before.

local _, pkg = ...
pkg = pkg or {}
local W = pkg.Whispers or {}
pkg.Whispers = W

local Identity = W.Identity
local Store = W.Store
local Transport = W.Transport
local Pending = W.Pending
local Comm = W.Comm
local Mention = W.Mention
local Moderation = W.Moderation

-- Moderation perf counters: Core.lua loads after this file, so the counter
-- table is resolved at call time (a harness that never loads Core no-ops).
local function moderationCounter(name)
  local perf = W.PerfCounters
  if type(perf) == "table" and type(perf.Increment) == "function" then
    pcall(perf.Increment, name)
  end
end

-- A comm-channel call from ingest must never cost a whisper: pcall'd and
-- resolved at call time (the channel is optional to the chat path).
local function commCall(name, ...)
  if type(Comm) ~= "table" then
    return
  end
  local fn = Comm[name]
  if type(fn) ~= "function" then
    return
  end
  pcall(fn, ...)
end

local Ingest = {}
W.Ingest = Ingest

Ingest.EVENTS = {
  "CHAT_MSG_WHISPER",
  "CHAT_MSG_WHISPER_INFORM",
  "CHAT_MSG_AFK",
  "CHAT_MSG_DND",
  "CAN_LOCAL_WHISPER_TARGET_RESPONSE",
  "CHAT_MSG_BN_WHISPER",
  "CHAT_MSG_BN_WHISPER_INFORM",
  "CHAT_MSG_BN_WHISPER_PLAYER_OFFLINE",
  "CHAT_MSG_SYSTEM",
  "PLAYER_ENTERING_WORLD",
  "PLAYER_LOGOUT",
  -- Card 4: group + channel capture (registration is pcall'd with
  -- unknown-event tolerance; instance-chat probes fall back safely).
  "CHAT_MSG_GUILD",
  "CHAT_MSG_OFFICER",
  "CHAT_MSG_PARTY",
  "CHAT_MSG_PARTY_LEADER",
  "CHAT_MSG_RAID",
  "CHAT_MSG_RAID_LEADER",
  "CHAT_MSG_RAID_WARNING",
  "CHAT_MSG_INSTANCE_CHAT",
  "CHAT_MSG_INSTANCE_CHAT_LEADER",
  "CHAT_MSG_CHANNEL",
  "CHAT_MSG_CHANNEL_NOTICE",
  "CHAT_MSG_CHANNEL_NOTICE_USER",
  "CHANNEL_UI_UPDATE",
  "CHANNEL_COUNT_UPDATED",
  -- M-04a: the Battle.net friend list changed — the cached guid ->
  -- accountInfo map is stale and must be rebuilt on next lookup.
  "BN_FRIEND_INFO_CHANGED",
  "BN_FRIEND_ACCOUNT_ONLINE",
}

-- Event name -> (family, send type, line channel). INSTANCE_CHAT joins the
-- party thread (send type PARTY when the thread is sent from; the line keeps
-- its own channel so the transcript can tell it apart).
Ingest.GROUP_EVENT_MAP = {
  CHAT_MSG_GUILD = { family = "guild", sendType = "GUILD", lineChannel = "GUILD", title = "Guild" },
  CHAT_MSG_OFFICER = { family = "officer", sendType = "OFFICER", lineChannel = "OFFICER", title = "Officer" },
  CHAT_MSG_PARTY = { family = "party", sendType = "PARTY", lineChannel = "PARTY", title = "Party" },
  CHAT_MSG_PARTY_LEADER = { family = "party", sendType = "PARTY", lineChannel = "PARTY", title = "Party" },
  CHAT_MSG_RAID = { family = "raid", sendType = "RAID", lineChannel = "RAID", title = "Raid" },
  CHAT_MSG_RAID_LEADER = { family = "raid", sendType = "RAID", lineChannel = "RAID", title = "Raid" },
  CHAT_MSG_RAID_WARNING = { family = "raid", sendType = "RAID", lineChannel = "RAID_WARNING", title = "Raid" },
  CHAT_MSG_INSTANCE_CHAT = { family = "party", sendType = "PARTY", lineChannel = "INSTANCE_CHAT", title = "Party" },
  CHAT_MSG_INSTANCE_CHAT_LEADER = { family = "party", sendType = "PARTY", lineChannel = "INSTANCE_CHAT", title = "Party" },
}

Ingest.MAX_CONSECUTIVE_ERRORS = 3

-- A whisper that went through (either way) outranks the whisper check's
-- "Offline" for this long (WhisperMessage.lua:64-91).
Ingest.WHISPER_PROOF_SECONDS = 5 * 60

-- ── Secret-value guard ──────────────────────────────────────────────────────
-- Any issecretvalue(v) that answers true (or throws) => the value is nil.
-- A secret value is never string-operated.
local function withoutSecret(value)
  local issecretvalue = rawget(_G, "issecretvalue")
  if type(issecretvalue) == "function" then
    local ok, secret = pcall(issecretvalue, value)
    if not ok or secret then
      return nil
    end
  end
  return value
end
Ingest.WithoutSecret = withoutSecret

local function sanitizePayload(payload)
  if type(payload) ~= "table" then
    return nil
  end
  local clean = {}
  for key, value in pairs(payload) do
    if type(value) == "table" then
      clean[key] = value
    else
      clean[key] = withoutSecret(value)
    end
  end
  return clean
end

-- ── Payload mapping (spec §10 table) ────────────────────────────────────────
-- CHAT_MSG argument positions: arg1 text, arg2 playerName, arg11 lineID,
-- arg12 guid, arg13 bnetAccountID (Battle.net events only).
function Ingest.BuildPayload(rt, eventName, ...)
  if eventName == "CAN_LOCAL_WHISPER_TARGET_RESPONSE" then
    local guid, status = ...
    return {
      guid = withoutSecret(guid),
      status = Transport.NormalizeAvailabilityStatus(withoutSecret(status)),
      rawStatus = withoutSecret(status),
    }
  end
  if eventName == "CHAT_MSG_SYSTEM" then
    local text = ...
    return { text = withoutSecret(text) }
  end
  -- Card 4 group/channel lines: arg1 text, arg2 playerName, arg4 channelName,
  -- arg8 channelIndex, arg9 channelBaseName, arg11 lineID, arg12 guid.
  if Ingest.GROUP_EVENT_MAP ~= nil and Ingest.GROUP_EVENT_MAP[eventName] ~= nil then
    local text, playerName, _, channelName, _, _, _, channelIndex, channelBaseName, _, lineID, guid = ...
    return {
      text = withoutSecret(text),
      playerName = withoutSecret(playerName),
      lineID = withoutSecret(lineID),
      guid = withoutSecret(guid),
      channelName = withoutSecret(channelName),
      channelIndex = withoutSecret(channelIndex),
      channelBaseName = withoutSecret(channelBaseName),
      playerInfo = Transport.ResolvePlayerInfo(rt and rt.playerInfoByGUID, withoutSecret(guid)),
      groupEvent = Ingest.GROUP_EVENT_MAP[eventName],
    }
  end
  if eventName == "CHAT_MSG_CHANNEL" then
    local text, playerName, _, channelName, _, _, _, channelIndex, channelBaseName, _, lineID, guid = ...
    return {
      text = withoutSecret(text),
      playerName = withoutSecret(playerName),
      lineID = withoutSecret(lineID),
      guid = withoutSecret(guid),
      channelName = withoutSecret(channelName),
      channelIndex = withoutSecret(channelIndex),
      channelBaseName = withoutSecret(channelBaseName),
      playerInfo = Transport.ResolvePlayerInfo(rt and rt.playerInfoByGUID, withoutSecret(guid)),
    }
  end
  if eventName == "CHAT_MSG_CHANNEL_NOTICE" or eventName == "CHAT_MSG_CHANNEL_NOTICE_USER" then
    local text, playerName, _, channelName, _, _, _, _, channelBaseName = ...
    return {
      text = withoutSecret(text),
      playerName = withoutSecret(playerName),
      channelName = withoutSecret(channelName),
      channelBaseName = withoutSecret(channelBaseName),
    }
  end
  if eventName == "CHAT_MSG_BN_WHISPER" or eventName == "CHAT_MSG_BN_WHISPER_INFORM"
    or eventName == "CHAT_MSG_BN_WHISPER_PLAYER_OFFLINE" then
    local text, playerName, _, _, _, _, _, _, _, _, lineID, rawGuid, rawBnetAccountID = ...
    -- Filed by account, so a secret sender GUID must not block the whisper.
    local guid = withoutSecret(rawGuid)
    local bnetAccountID = Transport.SanitizeAccountID(rawBnetAccountID)
    local bnetApi = (rt and rt.bnetApi) or rawget(_G, "C_BattleNet") or {}
    local accountInfo
    if bnetAccountID ~= nil then
      accountInfo = Transport.ResolveAccountInfo(bnetApi, bnetAccountID, guid)
    end
    local gameAccountInfo = type(accountInfo) == "table" and accountInfo.gameAccountInfo or nil
    local gameAccountID = Transport.SanitizeAccountID(gameAccountInfo and gameAccountInfo.gameAccountID)
    local playerGuid = withoutSecret((type(gameAccountInfo) == "table" and gameAccountInfo.playerGuid) or guid)
    local playerInfo = Transport.ResolvePlayerInfo(rt and rt.playerInfoByGUID, playerGuid)
    return {
      text = withoutSecret(text),
      playerName = withoutSecret(playerName),
      lineID = withoutSecret(lineID),
      guid = playerGuid,
      channel = "BN",
      bnetAccountID = bnetAccountID,
      gameAccountID = gameAccountID,
      accountInfo = accountInfo,
      playerInfo = playerInfo,
    }
  end
  local text, playerName, _, _, _, _, _, _, _, _, lineID, guid = ...
  local cleanGuid = withoutSecret(guid)
  return {
    text = withoutSecret(text),
    playerName = withoutSecret(playerName),
    lineID = withoutSecret(lineID),
    guid = cleanGuid,
    playerInfo = Transport.ResolvePlayerInfo(rt and rt.playerInfoByGUID, cleanGuid),
  }
end

-- ── Contact + conversation key (A1 / A2) ────────────────────────────────────
local function fillContactIdentity(contact, playerInfo)
  playerInfo = type(playerInfo) == "table" and playerInfo or {}
  contact.className = contact.className or playerInfo.className
  contact.classTag = contact.classTag or playerInfo.classTag
  contact.raceName = contact.raceName or playerInfo.raceName
  contact.raceTag = contact.raceTag or playerInfo.raceTag
  contact.factionName = contact.factionName or playerInfo.factionName or Identity.InferFaction(playerInfo.raceTag)
  return contact
end

local function quarantineContact(payload, displayName, reason)
  local name = type(displayName) == "string" and displayName ~= "" and displayName or "Unknown"
  local contact = {
    channel = payload.channel == "BN" and "BN" or "WOW",
    contactKey = nil,
    canonicalName = Identity.NormalizeName(name),
    displayName = Identity.ShortName(name) or name,
    guid = payload.guid,
    bnetAccountID = payload.bnetAccountID,
    needsResolution = true,
  }
  fillContactIdentity(contact, payload.playerInfo)
  return contact, Identity.QuarantineKey(name), {
    needsResolution = true,
    reason = reason or "unresolved",
    quarantined = true,
  }
end

-- ── One person, one contact (Bundle A-1) ────────────────────────────────────
-- Canonical thread: the Battle.net account key `bnet::BN::<lowercased tag>`
-- (Identity.BuildConversationKey) — history follows the account across the
-- friend's characters. A character whisper from a character the client links
-- to that account, and any Battle.net whisper from the account, land there.
-- The metadata a merged Battle.net thread is seeded with (the account's own
-- identity; the character thread's class/race data carries when the account
-- has none).
local function battleNetThreadMetadata(accountInfo, bnetAccountID, battleTag, playerInfo)
  local bn = Identity.FromBattleNet(bnetAccountID, accountInfo, playerInfo)
  return {
    channel = "BN",
    displayName = bn.displayName,
    battleTag = bn.battleTag or battleTag,
    bnetAccountID = bn.bnetAccountID or bnetAccountID,
    gameAccountName = bn.gameAccountName,
    guid = bn.guid,
    className = bn.className,
    classTag = bn.classTag,
    raceName = bn.raceName,
    raceTag = bn.raceTag,
    factionName = bn.factionName,
  }
end

-- Returns contact, conversationKey, info. info.needsResolution marks a
-- quarantine / unresolved thread; info.reason says why. Never nil: A1 says a
-- whisper we cannot file cleanly still has a thread that displays.
function Ingest.BuildConversationContact(rt, payload)
  local playerInfo = type(payload.playerInfo) == "table" and payload.playerInfo or {}

  if payload.channel == "BN" then
    local bnetAccountID = payload.bnetAccountID
    if bnetAccountID == nil then
      -- No account id at all: nothing to key by, so quarantine by name (A1).
      return quarantineContact(payload, payload.playerName, "no-account-id")
    end
    local contact = Identity.FromBattleNet(bnetAccountID, payload.accountInfo, playerInfo)
    if contact.canonicalName == "" then
      -- A2: no resolved BattleTag yet. Session-ephemeral, in memory only.
      local key = Identity.UnresolvedBattleNetKey(bnetAccountID)
      contact.needsResolution = true
      contact.contactKey = nil
      contact.displayName = payload.playerName or contact.displayName or ("Battle.net " .. tostring(bnetAccountID))
      rt.unresolvedKeyByBnetID = type(rt.unresolvedKeyByBnetID) == "table" and rt.unresolvedKeyByBnetID or {}
      rt.unresolvedKeyByBnetID[bnetAccountID] = key
      return contact, key, { needsResolution = true, reason = "no-battletag", ephemeral = true }
    end
    local conversationKey = Identity.BuildConversationKey(rt.localProfileId, contact.contactKey)
    -- A2: the session map BattleTag -> live bnetIDAccount for BNSendWhisper.
    rt.bnetIDByBattleTag = type(rt.bnetIDByBattleTag) == "table" and rt.bnetIDByBattleTag or {}
    Transport.RememberBnetID(rt.bnetIDByBattleTag, contact.battleTag, bnetAccountID)
    -- A2: an unresolved in-memory conversation migrates onto the BattleTag key.
    local unresolvedKey = type(rt.unresolvedKeyByBnetID) == "table" and rt.unresolvedKeyByBnetID[bnetAccountID] or nil
    if unresolvedKey ~= nil then
      Ingest.MigrateConversation(rt, unresolvedKey, conversationKey)
      rt.unresolvedKeyByBnetID[bnetAccountID] = nil
    end
    -- A-1: the account's thread is the person's thread — any character-keyed
    -- thread the client links to this account's character GUID moves in.
    local accountInfo = payload.accountInfo
    local gameAccountInfo = type(accountInfo) == "table" and accountInfo.gameAccountInfo or nil
    local linkedGuid = (type(gameAccountInfo) == "table" and gameAccountInfo.playerGuid) or nil
    if linkedGuid ~= nil or payload.guid ~= nil then
      local metadata = battleNetThreadMetadata(accountInfo, bnetAccountID, contact.battleTag, playerInfo)
      Ingest.MergeLinkedCharacterThreads(rt, conversationKey, metadata, { linkedGuid, payload.guid })
    end
    return contact, conversationKey, {}
  end

  -- WOW character whisper
  local playerName = payload.playerName
  if playerName == nil then
    return quarantineContact(payload, nil, "no-name")
  end
  local contact = Identity.FromWhisper(playerName, payload.guid, playerInfo)
  if contact.canonicalName == "" then
    -- Unkeyable name (a secret string, or an empty one): quarantine (A1).
    return quarantineContact(payload, playerName, "unkeyable-name")
  end
  local canonicalKey = Identity.BuildConversationKey(rt.localProfileId, contact.contactKey)

  -- A-1: one person, one contact. When the client links this character to a
  -- Battle.net friend, the person's thread is the Battle.net account key; the
  -- character's own thread (and any thread keyed to the same character) moves
  -- in, and the line lands there. Unknown link => the character stays its own
  -- contact (fail closed).
  local accountInfo, linkedBnetID, linkedBattleTag = Ingest.ResolveLinkedBattleNetAccount(rt, payload.guid)
  if accountInfo ~= nil then
    local linkedContact, bnContact = Identity.FromLinkedWhisper(playerName, payload.guid, playerInfo,
      accountInfo, linkedBnetID)
    if bnContact ~= nil then
      local bnKey = Identity.BuildConversationKey(rt.localProfileId, bnContact.contactKey)
      local metadata = battleNetThreadMetadata(accountInfo, linkedBnetID, linkedBattleTag, playerInfo)
      rt.bnetIDByBattleTag = type(rt.bnetIDByBattleTag) == "table" and rt.bnetIDByBattleTag or {}
      Transport.RememberBnetID(rt.bnetIDByBattleTag, bnContact.battleTag, bnContact.bnetAccountID)
      Ingest.MigrateConversation(rt, canonicalKey, bnKey, metadata)
      Ingest.MigrateQuarantineAliases(rt, contact.displayName or playerName, bnKey)
      local accountGuid = (type(accountInfo.gameAccountInfo) == "table" and accountInfo.gameAccountInfo.playerGuid) or nil
      Ingest.MergeLinkedCharacterThreads(rt, bnKey, metadata, { payload.guid, accountGuid })
      return linkedContact, bnKey, {}
    end
  end

  local quarantineKey = Identity.QuarantineKey(contact.displayName or playerName)
  if Store.Find(rt.store, canonicalKey) ~= nil then
    Ingest.MigrateQuarantineAliases(rt, contact.displayName or playerName, canonicalKey)
    return contact, canonicalKey, {}
  end
  local resolvedKey, matchCount = Identity.ResolveWhisperConversation(rt, contact.displayName or playerName, "WOW")
  if type(matchCount) == "number" and matchCount > 1 then
    -- A1: ambiguous name resolution lands in a quarantine thread — never
    -- nil, never dropped.
    local qContact = contact
    qContact.needsResolution = true
    return qContact, quarantineKey, {
      needsResolution = true,
      reason = "ambiguous",
      quarantined = true,
    }
  end
  local targetKey = resolvedKey or canonicalKey
  -- A1: the name resolved uniquely now; the quarantined lines move over.
  Ingest.MigrateQuarantineAliases(rt, contact.displayName or playerName, targetKey)
  return contact, targetKey, {}
end

-- Moves a quarantine / unresolved record onto its real key and keeps the
-- active selection pointing at the surviving conversation. The selection is
-- read BEFORE the migration: Store.MigrateConversation retires the old record
-- through onConversationRemoved, which clears activeConversationKey when it
-- names fromKey — so a check after the call would be reading nil.
-- `targetMetadata` (optional, Bundle A-1) is the canonical record's own
-- identity — the Battle.net account fields when a character thread merges
-- into the person's Battle.net thread.
function Ingest.MigrateConversation(rt, fromKey, toKey, targetMetadata)
  if fromKey == nil or toKey == nil or fromKey == toKey then
    return nil
  end
  local charState = rt.characterState
  local wasActive = type(charState) == "table" and charState.activeConversationKey == fromKey
  local target = Store.MigrateConversation(rt.store, fromKey, toKey, targetMetadata)
  if target ~= nil and type(charState) == "table" then
    if wasActive then
      charState.activeConversationKey = toKey
    end
    -- P2: a tab's remembered key moves with its conversation too.
    if type(charState.activeKeyByTab) == "table" then
      for tab, remembered in pairs(charState.activeKeyByTab) do
        if remembered == fromKey then
          charState.activeKeyByTab[tab] = toKey
        end
      end
    end
  end
  return target
end

-- ── One person, one contact (Bundle A-1) helpers ────────────────────────────
-- The client-asserted character GUID -> Battle.net account link. Returns
-- (accountInfo, bnetAccountID, battleTag) only when the CLIENT names a
-- resolved BattleTag for the GUID and the account is not the player's own
-- character/account; nil otherwise. Fail closed: an unknown link (missing
-- API, nil answer, no BattleTag, a secret value) leaves the two threads apart
-- — never guess, never merge across different people.
--
-- M-04a: the guid -> accountInfo map is built ONCE per session (one full
-- friend-list walk, keyed by gameAccountInfo.playerGuid) and cached on the
-- runtime (rt.bnetGuidMap, tied to the bnetApi table it was built from).
-- BN_FRIEND_INFO_CHANGED / BN_FRIEND_ACCOUNT_ONLINE invalidate the cache
-- (HandlePayload), so a friend added later resolves on the next lookup.
-- Migration and the live whisper path both go through
-- ResolveLinkedBattleNetAccount, so neither rescans the friend list per
-- whisper.
--
-- #486 note 1: the single-answer API goes FIRST — a warm map hit, then
-- GetAccountInfoByGUID, and the full friend-list walk only when the API
-- is missing or answers nil. Building the map to answer one guid was the
-- expensive path (one GetFriendAccountInfo call per friend).

-- Friend-list length, mirroring Transport's numFriends resolution (the
-- C_BattleNet method first, the BNGetNumFriends global second). Returns nil
-- when no friend-list surface exists.
local function bnetFriendCount(bnetApi)
  if type(bnetApi) ~= "table" or type(bnetApi.GetFriendAccountInfo) ~= "function" then
    return nil
  end
  local getNumFriends = nil
  if type(bnetApi.GetNumFriends) == "function" then
    getNumFriends = bnetApi.GetNumFriends
  else
    local global = rawget(_G, "BNGetNumFriends")
    if type(global) == "function" then
      getNumFriends = global
    end
  end
  if type(getNumFriends) ~= "function" then
    return nil
  end
  local ok, count = pcall(getNumFriends)
  if not ok or type(count) ~= "number" then
    return nil
  end
  return count
end

local function buildBnetGuidMap(bnetApi)
  local map = {}
  local count = bnetFriendCount(bnetApi)
  if count == nil then
    return map
  end
  for index = 1, count do
    local ok, info = pcall(bnetApi.GetFriendAccountInfo, index)
    if ok and type(info) == "table" and Transport.ResolvedBattleTag(info) ~= nil then
      local okMatch, guid = pcall(function()
        local gameInfo = info.gameAccountInfo
        if type(gameInfo) ~= "table" then
          return nil
        end
        return Transport.SanitizeAccountID(gameInfo.playerGuid)
      end)
      if okMatch and guid ~= nil then
        map[guid] = info
      end
    end
  end
  return map
end

local function bnetGuidMapFor(rt, bnetApi)
  if type(rt.bnetGuidMap) ~= "table" or rt.bnetGuidMapApi ~= bnetApi then
    rt.bnetGuidMap = buildBnetGuidMap(bnetApi)
    rt.bnetGuidMapApi = bnetApi
  end
  return rt.bnetGuidMap
end

-- Drops the cached guid -> accountInfo map; the next lookup re-walks the
-- friend list once. Unknown-event tolerant by construction (called only
-- from the event handler, never from a registration).
function Ingest.InvalidateBnetGuidMap(rt)
  if type(rt) == "table" then
    rt.bnetGuidMap = nil
    rt.bnetGuidMapApi = nil
  end
end

function Ingest.ResolveLinkedBattleNetAccount(rt, guid)
  if type(rt) ~= "table" or guid == nil then
    return nil
  end
  local bnetApi = rt.bnetApi or rawget(_G, "C_BattleNet") or {}
  if type(bnetApi) ~= "table" then
    return nil
  end
  if rt.localPlayerGuid ~= nil and Transport.ValuesEqual(rt.localPlayerGuid, guid) then
    return nil
  end
  local cleanGuid = Transport.SanitizeAccountID(guid)
  if cleanGuid == nil then
    return nil
  end
  -- Warm map first (no build), then the single-answer API, and only then
  -- the friend-list walk (#486 note 1).
  local map = nil
  if type(rt.bnetGuidMap) == "table" and rt.bnetGuidMapApi == bnetApi then
    map = rt.bnetGuidMap
  end
  local accountInfo = map ~= nil and map[cleanGuid] or nil
  if accountInfo == nil and type(bnetApi.GetAccountInfoByGUID) == "function" then
    local ok, info = pcall(bnetApi.GetAccountInfoByGUID, cleanGuid)
    if ok and type(info) == "table" and Transport.ResolvedBattleTag(info) ~= nil then
      accountInfo = info
      if map ~= nil then
        map[cleanGuid] = info
      end
    end
  end
  if accountInfo == nil then
    map = bnetGuidMapFor(rt, bnetApi)
    accountInfo = map[cleanGuid]
  end
  if type(accountInfo) ~= "table" then
    return nil
  end
  local battleTag = Transport.ResolvedBattleTag(accountInfo)
  if battleTag == nil then
    return nil
  end
  local bnetAccountID = Transport.SanitizeAccountID(accountInfo.bnetAccountID)
  if bnetAccountID ~= nil and rt.localBnetAccountID ~= nil
    and Transport.ValuesEqual(bnetAccountID, rt.localBnetAccountID) then
    return nil
  end
  return accountInfo, bnetAccountID, battleTag
end

-- Every stored character-keyed thread whose last-known GUID is one of
-- `linkedGuids` (the account's game character GUID, and/or the GUID that just
-- whispered) moves onto the account's thread. Only the GUIDS the client
-- asserted are read — a stored WOW thread with another GUID is untouched.
function Ingest.MergeLinkedCharacterThreads(rt, toKey, metadata, linkedGuids)
  if type(rt) ~= "table" or type(rt.store) ~= "table" or toKey == nil
    or type(linkedGuids) ~= "table" then
    return 0
  end
  local keys = {}
  for key, conversation in pairs(rt.store.conversations or {}) do
    if type(conversation) == "table" and conversation.channel == "WOW"
      and not Identity.IsQuarantineKey(key) and conversation.needsResolution ~= true then
      for _, guid in ipairs(linkedGuids) do
        if guid ~= nil and Transport.ValuesEqual(conversation.guid, guid) then
          keys[#keys + 1] = key
          break
        end
      end
    end
  end
  table.sort(keys)
  local merged = 0
  for _, key in ipairs(keys) do
    if key ~= toKey and Store.Find(rt.store, key) ~= nil then
      Ingest.MigrateConversation(rt, key, toKey, metadata)
      merged = merged + 1
    end
  end
  return merged
end

-- Bundle A-1 migration on load: saved split threads merge the same way a
-- live whisper does. Each saved character-keyed thread asks the client
-- whether its last-known GUID belongs to a Battle.net friend; when the client
-- says yes, the thread moves onto that account's key — creating it if the
-- friend has no Battle.net thread yet. Idempotent: a merged thread no longer
-- has a character key to migrate, so a second pass changes nothing.
function Ingest.MigrateLinkedThreads(rt)
  local store = type(rt) == "table" and rt.store or nil
  if type(store) ~= "table" or type(store.conversations) ~= "table" then
    return 0
  end
  local pending = {}
  for key, conversation in pairs(store.conversations) do
    if type(conversation) == "table" and conversation.channel == "WOW"
      and not Identity.IsQuarantineKey(key) and conversation.needsResolution ~= true
      and conversation.guid ~= nil then
      local accountInfo, bnetAccountID, battleTag = Ingest.ResolveLinkedBattleNetAccount(rt, conversation.guid)
      if accountInfo ~= nil then
        local playerInfo = Transport.ResolvePlayerInfo(rt.playerInfoByGUID, conversation.guid)
        local bn = Identity.FromBattleNet(bnetAccountID, accountInfo, playerInfo)
        if bn.contactKey ~= nil then
          local bnKey = Identity.BuildConversationKey(rt.localProfileId, bn.contactKey)
          if bnKey ~= key then
            pending[#pending + 1] = {
              key = key,
              toKey = bnKey,
              metadata = battleNetThreadMetadata(accountInfo, bnetAccountID, battleTag, playerInfo),
            }
          end
        end
      end
    end
  end
  table.sort(pending, function(left, right)
    return left.key < right.key
  end)
  local merged = 0
  for _, item in ipairs(pending) do
    if Store.Find(store, item.key) ~= nil then
      if Ingest.MigrateConversation(rt, item.key, item.toKey, item.metadata) ~= nil then
        merged = merged + 1
      end
    end
  end
  return merged
end

-- A1 migration: a quarantine thread may be keyed by the ambiguous short name
-- ("quarantine::bob") while the resolving line carries the realm-qualified
-- name ("Bob-Elwynn"). Try both the full display name and its base name.
function Ingest.MigrateQuarantineAliases(rt, displayName, toKey)
  if type(displayName) ~= "string" or displayName == "" then
    return
  end
  local candidates = { Identity.QuarantineKey(displayName) }
  local baseName = string.match(displayName, "^([^%-]+)")
  if baseName ~= nil and baseName ~= displayName then
    candidates[#candidates + 1] = Identity.QuarantineKey(baseName)
  end
  for _, fromKey in ipairs(candidates) do
    if fromKey ~= toKey and Store.Find(rt.store, fromKey) ~= nil then
      Ingest.MigrateConversation(rt, fromKey, toKey)
    end
  end
end

-- ── Message record (spec §8.2) ──────────────────────────────────────────────
local function setIfPresent(message, field, value)
  if value ~= nil then
    message[field] = value
  end
end

local function checkCensored(rt, lineID)
  if lineID == nil then
    return nil
  end
  local chatApi = (rt and rt.chatApi) or rawget(_G, "C_ChatInfo")
  if type(chatApi) ~= "table" or type(chatApi.IsChatLineCensored) ~= "function" then
    return nil
  end
  local ok, censored = pcall(chatApi.IsChatLineCensored, lineID)
  if ok and censored == true then
    return true
  end
  return nil
end

-- id = tostring(lineID or sentAt); optional fields written only when present
-- (nil fields are never written — halves table size and keeps saved data clean).
function Ingest.BuildMessage(rt, payload, contact, direction, kind, sentAt)
  local senderClassTag
  local senderName
  if direction == "out" then
    -- The sending character, so "You – <char>" survives relogging.
    senderClassTag = rt and rt.localPlayerClassTag
    senderName = (rt and type(rt.localPlayerFullName) == "string" and rt.localPlayerFullName ~= ""
      and rt.localPlayerFullName) or (rt and rt.localPlayerName)
  end
  local message = {
    id = tostring(payload.lineID or sentAt),
    direction = direction,
    kind = kind,
    text = payload.text,
    sentAt = sentAt,
    channel = (contact and contact.channel) or payload.channel or "WOW",
  }
  setIfPresent(message, "lineID", payload.lineID)
  setIfPresent(message, "guid", payload.guid or (contact and contact.guid))
  setIfPresent(message, "playerName", (contact and contact.displayName) or payload.playerName)
  setIfPresent(message, "bnetAccountID", (contact and contact.bnetAccountID) or payload.bnetAccountID)
  setIfPresent(message, "battleTag", (contact and contact.battleTag) or payload.battleTag)
  setIfPresent(message, "gameAccountName", (contact and contact.gameAccountName) or payload.gameAccountName)
  setIfPresent(message, "className", (contact and contact.className) or payload.className)
  setIfPresent(message, "classTag", (contact and contact.classTag) or payload.classTag)
  setIfPresent(message, "senderClassTag", senderClassTag)
  setIfPresent(message, "senderName", senderName)
  setIfPresent(message, "raceName", (contact and contact.raceName) or payload.raceName)
  setIfPresent(message, "raceTag", (contact and contact.raceTag) or payload.raceTag)
  setIfPresent(message, "factionName", (contact and contact.factionName) or payload.factionName)
  setIfPresent(message, "isCensored", payload.isCensored or checkCensored(rt, payload.lineID))
  -- Bundle A-1: a character whisper from a client-linked Battle.net friend's
  -- character: the conversation it lands on is the person's Battle.net thread.
  -- The marker lets the store adopt the account identity if no record exists
  -- yet; Compact drops it off the saved line.
  if contact ~= nil and contact.linkedBattleNet == true then
    message.linkedBattleNet = true
  end
  return message
end

-- ── Availability proofs ─────────────────────────────────────────────────────
function Ingest.IsWhisperProofFresh(confirmed, now)
  return type(confirmed) == "table"
    and confirmed.confirmedAt ~= nil
    and type(now) == "number"
    and now - confirmed.confirmedAt < Ingest.WHISPER_PROOF_SECONDS
end

function Ingest.ConfirmWhisperAvailability(rt, payload, contact)
  local guid = payload.guid or (contact and contact.guid)
  if guid == nil then
    return
  end
  local now = type(rt.now) == "function" and rt.now() or 0
  local at = payload.replayedAt or now
  if now - at >= Ingest.WHISPER_PROOF_SECONDS then
    return
  end
  rt.availabilityByGUID = type(rt.availabilityByGUID) == "table" and rt.availabilityByGUID or {}
  local existing = rt.availabilityByGUID[guid]
  if existing and existing.confirmedByWhisper and existing.confirmedAt and existing.confirmedAt >= at then
    return
  end
  local availability = Transport.FromStatus("CanWhisper")
  availability.confirmedByWhisper = true
  availability.confirmedAt = at
  rt.availabilityByGUID[guid] = availability
end

local function markOffline(rt, guid)
  if guid == nil then
    return
  end
  rt.availabilityByGUID = type(rt.availabilityByGUID) == "table" and rt.availabilityByGUID or {}
  local offline = Transport.FromStatus("Offline")
  offline.notPlayingAt = type(_G.time) == "function" and _G.time() or (type(rt.now) == "function" and rt.now() or nil)
  rt.availabilityByGUID[guid] = offline
end

-- ── Handlers ────────────────────────────────────────────────────────────────
local function markNeedsResolution(rt, conversationKey, info)
  if type(info) == "table" and info.needsResolution then
    local conversation = Store.Find(rt.store, conversationKey)
    if conversation ~= nil then
      conversation.needsResolution = true
      if type(info.reason) == "string" then
        conversation.resolutionReason = info.reason
      end
    end
  end
end

local function scheduleRefresh(rt)
  if type(rt.scheduleRefresh) == "function" then
    rt.scheduleRefresh()
  end
end

-- ── Card 4: group / channel capture ─────────────────────────────────────────
-- Outgoing lines arrive on the same event as incoming (no _INFORM for
-- guild/party/raid/channel): direction is decided by whether the speaker's
-- short name is the player's. Threads never touch the comm channel.

local function guildNameOf(rt)
  local getGuildInfo = (rt and rt.getGuildInfo) or rawget(_G, "GetGuildInfo")
  if type(getGuildInfo) ~= "function" then
    return nil
  end
  local ok, name = pcall(getGuildInfo, "player")
  if ok and type(name) == "string" and name ~= "" then
    return name
  end
  return nil
end

local function leaderTokenFor(rt, family)
  if type(Identity.GroupLeaderToken) ~= "function" then
    return nil
  end
  return Identity.GroupLeaderToken(family, {
    unitIsGroupLeader = rt and rt.unitIsGroupLeader,
    unitGUID = rt and rt.unitGUID,
    unitExists = rt and rt.unitExists,
  })
end

-- The thread key for a group event. Party/raid: the leader's GUID (Q5); a
-- line with no live leader lands on the last token this session saw, else
-- the session-scoped fallback (Amendment A1.2) — never a literal, never
-- merged across logins.
local function groupKeyFor(rt, spec)
  local family = spec.family
  if family == "guild" or family == "officer" then
    return Identity.GroupKey(family, string.lower(guildNameOf(rt) or "unknown"))
  end
  local leader = leaderTokenFor(rt, family)
  if leader ~= nil then
    rt.lastGroupToken = type(rt.lastGroupToken) == "table" and rt.lastGroupToken or {}
    rt.lastGroupToken[family] = leader
    return Identity.GroupKey(family, leader)
  end
  local last = type(rt.lastGroupToken) == "table" and rt.lastGroupToken[family] or nil
  if type(last) == "string" and last ~= "" then
    return Identity.GroupKey(family, last)
  end
  return Identity.SessionGroupKey(family, rt.sessionStamp)
end

local function isOwnSpeaker(rt, playerName)
  if type(playerName) ~= "string" or playerName == "" or type(rt) ~= "table" then
    return false
  end
  -- WoW Forever chat events carry the full "First Surname", while
  -- rt.localPlayerName is the first name only. When the runtime
  -- knows the full name (rt.localPlayerFullName), compare full to
  -- full — a first-name-only comparison would file the player's own
  -- guild / party / raid / channel lines as incoming.
  local full = type(rt.localPlayerFullName) == "string" and rt.localPlayerFullName ~= ""
    and rt.localPlayerFullName or nil
  if full ~= nil then
    local mineFull = Identity.ShortName(full) or full
    local theirsFull = Identity.ShortName(playerName) or playerName
    local okA, a = pcall(string.lower, mineFull)
    local okB, b = pcall(string.lower, theirsFull)
    return okA and okB and a ~= "" and a == b
  end
  -- No full name available: exact (ShortName) match only. A
  -- "First Surname" line must NOT be claimed as own on the first
  -- name alone — that would steal a peer's line.
  if type(rt.localPlayerName) ~= "string" or rt.localPlayerName == "" then
    return false
  end
  local mine = Identity.ShortName(rt.localPlayerName) or rt.localPlayerName
  local theirs = Identity.ShortName(playerName) or playerName
  local okA, a = pcall(string.lower, mine)
  local okB, b = pcall(string.lower, theirs)
  return okA and okB and a ~= "" and a == b
end

-- Speaker class, first answer wins: the GUID lookup, then the party/raid
-- unit matching the name, then the session cache. Never guessed.
local function resolveSpeakerClass(rt, payload, playerName)
  local playerInfo = type(payload.playerInfo) == "table" and payload.playerInfo or nil
  if playerInfo ~= nil and type(playerInfo.classTag) == "string" and playerInfo.classTag ~= "" then
    return playerInfo.classTag
  end
  local unitName = rawget(_G, "UnitName")
  local unitClass = rawget(_G, "UnitClass")
  if type(unitName) == "function" and type(unitClass) == "function" then
    local want = Identity.ShortName(playerName) or playerName
    local units = { "party1", "party2", "party3", "party4" }
    for index = 1, 40 do
      units[#units + 1] = "raid" .. tostring(index)
    end
    for _, unit in ipairs(units) do
      local okName, name = pcall(unitName, unit)
      if okName and type(name) == "string" and (Identity.ShortName(name) or name) == want then
        local okClass, _, englishClass = pcall(unitClass, unit)
        if okClass and type(englishClass) == "string" and englishClass ~= "" then
          return string.upper(englishClass)
        end
      end
    end
  end
  local cache = type(rt.classByName) == "table" and rt.classByName or nil
  if cache ~= nil and type(playerName) == "string" then
    local ok, lowered = pcall(string.lower, playerName)
    if ok then
      return cache[lowered]
    end
  end
  return nil
end

local function rememberSpeakerClass(rt, payload, playerName, classTag)
  if type(classTag) ~= "string" or type(playerName) ~= "string" then
    return
  end
  rt.classByName = type(rt.classByName) == "table" and rt.classByName or {}
  local ok, lowered = pcall(string.lower, playerName)
  if ok then
    rt.classByName[lowered] = classTag
  end
end

local function storeThreadLine(rt, key, message, metadata)
  local isActive = type(rt.isConversationOpen) == "function" and rt.isConversationOpen(key) == true or false
  local existing = Store.Find(rt.store, key)
  if existing == nil and type(metadata) == "table" then
    Store.EnsureConversation(rt.store, key, metadata)
  end
  local stored = Store.AppendIncoming(rt.store, key, message, isActive)
  if stored ~= false then
    local conversation = Store.Find(rt.store, key)
    if conversation ~= nil and message.direction == "in" and message.kind == "user" then
      -- The rail preview names the speaker: "<Speaker>: <text>".
      conversation.lastPreview = (message.playerName or "") .. ": " .. tostring(message.text or "")
    end
    -- One alert gate: a mention only (Groups and Channels alike). Ordinary
    -- group chatter stores and counts but never toasts / sounds / flashes.
    local muted = Store.IsMuted ~= nil and Store.IsMuted(Store.Find(rt.store, key))
    if message.mention == true and not muted and not isActive and type(rt.alertIncoming) == "function" then
      rt.alertIncoming(key, message, isActive)
    end
  end
  scheduleRefresh(rt)
  return Store.Find(rt.store, key), { conversationKey = key, stored = stored ~= false }
end

local function threadMessage(rt, payload, key, direction, kind, lineChannel, sentAt)
  local speaker = Identity.ShortName(payload.playerName) or payload.playerName
  local classTag = resolveSpeakerClass(rt, payload, payload.playerName)
  rememberSpeakerClass(rt, payload, payload.playerName, classTag)
  local message = {
    id = tostring(payload.lineID or sentAt),
    direction = direction,
    kind = kind,
    text = payload.text,
    sentAt = sentAt,
    channel = lineChannel,
    playerName = speaker,
    conversationKey = key,
  }
  if payload.lineID ~= nil then
    message.lineID = payload.lineID
  end
  if payload.guid ~= nil then
    message.guid = payload.guid
  end
  if classTag ~= nil then
    message.classTag = classTag
  end
  if direction == "in" and Mention ~= nil and type(Mention.Mark) == "function" then
    -- Full name first (when known), first name as the fallback: a
    -- "@First Last" line is a mention, and a near-name must not be
    -- claimed on the first token alone.
    Mention.Mark(message, rt.localPlayerName, rt.localPlayerFullName)
  end
  return message
end

function Ingest.HandleGroupLine(rt, eventName, payload)
  local spec = Ingest.GROUP_EVENT_MAP[eventName]
  if type(spec) ~= "table" or type(payload.text) ~= "string" or payload.text == "" then
    return nil, nil
  end
  local key = groupKeyFor(rt, spec)
  if key == nil then
    return nil, nil
  end
  -- Moderation: the block list applies to channel AND group lines from the
  -- blocked speaker — the line is dropped at ingest (never stored, never
  -- counted). Keyword rules are channels-only and never touch these lines.
  if Moderation ~= nil and type(Moderation.IsSpeakerBlocked) == "function"
    and payload.playerName ~= nil and not isOwnSpeaker(rt, payload.playerName)
    and Moderation.IsSpeakerBlocked(rt, payload.playerName) ~= nil then
    moderationCounter("ignored")
    return nil, { conversationKey = key, stored = false, blocked = true }
  end
  local sentAt = type(rt.now) == "function" and rt.now() or 0
  local direction = isOwnSpeaker(rt, payload.playerName) and "out" or "in"
  local message = threadMessage(rt, payload, key, direction, "user", spec.lineChannel, sentAt)
  local metadata = {
    family = "group",
    channel = spec.sendType,
    title = spec.title,
    groupToken = string.sub(key, #("group::" .. spec.family .. "::") + 1),
  }
  if spec.family == "guild" or spec.family == "officer" then
    metadata.guildName = guildNameOf(rt) or "unknown"
  end
  return storeThreadLine(rt, key, message, metadata)
end

function Ingest.HandleChannelLine(rt, eventName, payload)
  local baseName = payload.channelBaseName or payload.channelName
  if type(baseName) ~= "string" or baseName == "" then
    return nil, nil
  end
  -- Q1 opt-in: an untracked channel is ignored — not stored, not counted,
  -- not scanned for a mention. The addon never joins or leaves a channel.
  local tracked = type(rt.isChannelTracked) == "function" and rt.isChannelTracked(baseName) == true
  if not tracked then
    return nil, nil
  end
  local key = Identity.ChannelKey(baseName)
  if key == nil then
    return nil, nil
  end
  local sentAt = type(rt.now) == "function" and rt.now() or 0
  if eventName == "CHAT_MSG_CHANNEL_NOTICE" or eventName == "CHAT_MSG_CHANNEL_NOTICE_USER" then
    local text = type(payload.text) == "string" and payload.text ~= "" and payload.text or baseName
    rt.channelNoticeSeq = (tonumber(rt.channelNoticeSeq) or 0) + 1
    local message = {
      id = tostring(sentAt) .. "-n" .. tostring(rt.channelNoticeSeq),
      direction = "in",
      kind = "system",
      text = text,
      sentAt = sentAt,
      channel = "CHANNEL",
      conversationKey = key,
    }
    return storeThreadLine(rt, key, message, {
      family = "channel", channel = "CHANNEL", title = baseName, channelBaseName = baseName,
    })
  end
  if type(payload.text) ~= "string" or payload.text == "" then
    return nil, nil
  end
  local direction = isOwnSpeaker(rt, payload.playerName) and "out" or "in"
  -- Moderation: incoming channel lines answer to the block list (the speaker)
  -- and to the keyword filter rules — CHANNELS ONLY (whispers and
  -- guild/party/raid never reach this branch), suspended while a boss fight
  -- or PvP is active (Moderation.ChannelRuleBlocks fails open to "keep").
  if direction == "in" and Moderation ~= nil then
    if type(Moderation.IsSpeakerBlocked) == "function" and payload.playerName ~= nil
      and Moderation.IsSpeakerBlocked(rt, payload.playerName) ~= nil then
      moderationCounter("ignored")
      return nil, { conversationKey = key, stored = false, blocked = true }
    end
    if type(Moderation.ChannelRuleBlocks) == "function" then
      local rule = Moderation.ChannelRuleBlocks(rt, payload.text)
      if rule ~= nil then
        moderationCounter("ruleBlocked")
        return nil, { conversationKey = key, stored = false, ruleBlocked = true, rule = rule }
      end
    end
  end
  local message = threadMessage(rt, payload, key, direction, "user", "CHANNEL", sentAt)
  return storeThreadLine(rt, key, message, {
    family = "channel", channel = "CHANNEL", title = baseName, channelBaseName = baseName,
  })
end

function Ingest.HandleIncoming(rt, eventName, payload)
  local contact, conversationKey, info = Ingest.BuildConversationContact(rt, payload)
  local sentAt = type(payload.replayedAt) == "number" and payload.replayedAt
    or (type(rt.now) == "function" and rt.now() or 0)
  -- Moderation: a blocked player's whisper is dropped at ingest — never
  -- stored, no unread, no alert, no toast, no receipt (their existing thread
  -- stays read-only until they are unblocked).
  if Moderation ~= nil and type(Moderation.IsWhisperBlocked) == "function"
    and Moderation.IsWhisperBlocked(rt, contact, conversationKey) ~= nil then
    moderationCounter("ignored")
    scheduleRefresh(rt)
    return nil, { conversationKey = conversationKey, stored = false, blocked = true }
  end
  local isActive = type(rt.isConversationOpen) == "function" and rt.isConversationOpen(conversationKey) == true or false
  local message = Ingest.BuildMessage(rt, payload, contact, "in", "user", sentAt)

  Ingest.ConfirmWhisperAvailability(rt, payload, contact)

  local stored
  if payload.replayedAt then
    stored = Store.InsertIncomingChronological(rt.store, conversationKey, message, isActive)
  else
    stored = Store.AppendIncoming(rt.store, conversationKey, message, isActive)
  end
  markNeedsResolution(rt, conversationKey, info)

  if stored ~= false then
    -- The comm channel (Comm.lua): stamp a waiting identity / manifest on the
    -- line and merge a long whisper's parts; then, when the thread is on
    -- screen, acknowledge it with a true Seen receipt.
    commCall("NoteIncoming", rt, conversationKey, message)
    -- Bundle A-2: a muted thread collects silently — the line is stored (the
    -- store also skips its unread count), but no alert (sound, taskbar flash,
    -- toast) fires and nothing is acknowledged as read for it.
    local muted = Store.IsMuted ~= nil and Store.IsMuted(Store.Find(rt.store, conversationKey))
    if not muted and type(rt.alertIncoming) == "function" then
      rt.alertIncoming(conversationKey, message, isActive)
    end
    if isActive and not muted then
      commCall("OnConversationRead", rt, conversationKey)
    end
  end
  scheduleRefresh(rt)
  return Store.Find(rt.store, conversationKey), {
    conversationKey = conversationKey,
    stored = stored ~= false,
    needsResolution = type(info) == "table" and info.needsResolution == true or false,
    quarantined = type(info) == "table" and info.quarantined == true or false,
    ephemeral = type(info) == "table" and info.ephemeral == true or false,
  }
end

-- The stored line IS this send (not a different line reusing its chat line
-- id). Chat line ids restart every UI session, so id + direction + text can
-- point at an older send of the same words; the send's own identity is the
-- tell: the stored line's wireId (minted unique across the store by
-- Send.NewWireId) when it carries one, otherwise the send time.
local function storedLineIsThisSend(existing, outgoing, entry)
  if existing == nil or existing.direction ~= "out" or existing.text ~= outgoing.text then
    return false
  end
  if existing.wireId ~= nil then
    return existing.wireId == entry.wireId
  end
  return existing.sentAt ~= nil and existing.sentAt == outgoing.sentAt
end

-- A self-whisper fires the incoming line and its `_INFORM` echo for the SAME
-- chat line: the stored "in" side shares the id, and A7's settled behaviour
-- is one line for the pair. A line from an earlier session cannot be it — its
-- send time is outside the window between the composer's send (the pending
-- entry's createdAt) and the echo.
local function storedIncomingIsSameLine(existing, entry, outgoing)
  if existing == nil or existing.direction ~= "in" or existing.text ~= outgoing.text then
    return false
  end
  local storedAt, recordedAt, echoAt = existing.sentAt, entry.createdAt, outgoing.sentAt
  if type(storedAt) ~= "number" or type(recordedAt) ~= "number" or type(echoAt) ~= "number" then
    return false
  end
  return storedAt >= recordedAt - 1 and storedAt <= echoAt + 1
end

-- Insert under a fresh id. A replayed echo keeps its real time (N3): the
-- chronological insert, not an append at the end.
local function insertPairedOutgoing(rt, conversationKey, outgoing, chronological)
  if chronological then
    local _, insertedNewest = Store.InsertOutgoingChronological(rt.store, conversationKey, outgoing)
    local stored = Store.HasMessageId(Store.Find(rt.store, conversationKey), outgoing.id)
    return stored, insertedNewest ~= false
  end
  return Store.AppendOutgoing(rt.store, conversationKey, outgoing) ~= false, true
end

-- A7 drops a line whose id the conversation already holds. When the line came
-- from a pending send that is only right when the stored line IS this send:
-- then the pending metadata is stamped onto it. A reused chat line id (chat
-- line ids restart every UI session) points at a DIFFERENT line — even when
-- it carries the same text — so the new message gets its own id instead of
-- being swallowed. Returns (stored, isNewest): true when the conversation
-- holds the line afterwards.
local function storePairedOutgoing(rt, conversationKey, outgoing, entry, chronological)
  local conversation = Store.Find(rt.store, conversationKey)
  if conversation == nil then
    return false, false
  end
  local existing
  for _, message in ipairs(conversation.messages or {}) do
    if message.id == outgoing.id then
      existing = message
      break
    end
  end
  if storedLineIsThisSend(existing, outgoing, entry) then
    if existing.wireId == nil then
      existing.wireId = entry.wireId
    end
    if existing.replyTo == nil then
      existing.replyTo = entry.replyTo
    end
    if existing.partIndex == nil then
      existing.partIndex = entry.partIndex
    end
    if existing.partCount == nil then
      existing.partCount = entry.partCount
    end
    if existing.join == nil then
      existing.join = entry.join
    end
    return true, false
  end
  if storedIncomingIsSameLine(existing, entry, outgoing) then
    return true, false
  end
  if existing == nil then
    return false, false
  end
  local baseId = tostring(outgoing.id)
  local candidate = baseId .. "-out"
  local suffix = 1
  while Store.HasMessageId(conversation, candidate) do
    suffix = suffix + 1
    candidate = baseId .. "-out" .. tostring(suffix)
  end
  outgoing.id = candidate
  return insertPairedOutgoing(rt, conversationKey, outgoing, chronological)
end

-- The contact a stored conversation describes — what a composer-paired echo
-- stamps on its line when the echo's own resolution could not name the
-- contact (a Battle.net account the live API no longer answers for).
local function contactFromConversation(conversation)
  if type(conversation) ~= "table" then
    return nil
  end
  return {
    channel = conversation.channel,
    displayName = conversation.displayName or conversation.contactDisplayName,
    guid = conversation.guid,
    bnetAccountID = conversation.bnetAccountID,
    battleTag = conversation.battleTag,
    gameAccountName = conversation.gameAccountName,
    className = conversation.className,
    classTag = conversation.classTag,
    raceName = conversation.raceName,
    raceTag = conversation.raceTag,
    factionName = conversation.factionName,
  }
end

function Ingest.HandleOutgoing(rt, eventName, payload)
  local contact, resolvedKey = Ingest.BuildConversationContact(rt, payload)
  local sentAt = type(payload.replayedAt) == "number" and payload.replayedAt
    or (type(rt.now) == "function" and rt.now() or 0)

  local fromPending, pendingText, entry, pendingKey = Pending.Resolve(rt, resolvedKey, payload, sentAt)
  -- The pending entry knows the conversation the composer sent into. The
  -- echo's own resolution reads live data again (the name, the Battle.net
  -- account id on the event) and can disagree with it — an unresolved
  -- `unresolved::bn:<id>` thread, or another friend's thread when the numeric
  -- id has shifted. A consumed pending entry must never leave the line in a
  -- conversation the window is not showing: promote it into the pending
  -- entry's conversation.
  local conversationKey = resolvedKey
  if entry ~= nil and pendingKey ~= nil and pendingKey ~= resolvedKey then
    local pendingConversation = Store.Find(rt.store, pendingKey)
    if pendingConversation ~= nil then
      conversationKey = pendingKey
      contact = contactFromConversation(pendingConversation) or contact
    end
  end

  Ingest.ConfirmWhisperAvailability(rt, payload, contact)
  local informPayload = payload
  if pendingText ~= nil and pendingText ~= payload.text then
    -- Classic can strip a quest-link envelope from the echo; the pending text
    -- is what was actually sent.
    informPayload = {}
    for key, value in pairs(payload) do
      informPayload[key] = value
    end
    informPayload.text = pendingText
  end

  local outgoing = Ingest.BuildMessage(rt, informPayload, contact, "out", "user", sentAt)
  if entry ~= nil then
    outgoing.wireId = entry.wireId
    -- Keep Send's used-wireId set warm: an id minted by NewWireId is
    -- already in it, but a caller-supplied id must not be re-issued.
    if type(W.Send) == "table" and type(W.Send.RememberWireId) == "function" then
      pcall(W.Send.RememberWireId, rt, outgoing.wireId)
    end
    outgoing.replyTo = entry.replyTo
    setIfPresent(outgoing, "partIndex", entry.partIndex)
    setIfPresent(outgoing, "partCount", entry.partCount)
    setIfPresent(outgoing, "join", entry.join)
  end

  -- A replayed reply older than the newest message leaves unread alone.
  local isNewest = true
  local appended
  if payload.replayedAt then
    local storedConversation, insertedNewest = Store.InsertOutgoingChronological(rt.store, conversationKey, outgoing)
    isNewest = insertedNewest ~= false
    appended = type(storedConversation) == "table"
  else
    appended = Store.AppendOutgoing(rt.store, conversationKey, outgoing) ~= false
  end
  if not appended and entry ~= nil then
    local stored, fallbackNewest = storePairedOutgoing(rt, conversationKey, outgoing, entry,
      payload.replayedAt ~= nil)
    if stored and payload.replayedAt then
      isNewest = fallbackNewest == true
    end
  end
  if isNewest then
    Store.MarkRead(rt.store, conversationKey)
  end
  scheduleRefresh(rt)
  return Store.Find(rt.store, conversationKey), {
    conversationKey = conversationKey,
    outgoingFromPendingSend = fromPending == true,
  }
end

-- AFK / DND: a status on an existing conversation only — not a message, no
-- unread, nothing to create for a name we have never talked to.
function Ingest.HandleStatus(rt, eventName, payload)
  local _, conversationKey = Ingest.BuildConversationContact(rt, payload)
  local conversation = Store.Find(rt.store, conversationKey)
  if conversation == nil then
    return nil, { conversationKey = conversationKey, statusOnly = true }
  end
  conversation.activeStatus = {
    eventName = eventName,
    text = payload.text,
    sentAt = type(rt.now) == "function" and rt.now() or 0,
    lineID = payload.lineID,
  }
  scheduleRefresh(rt)
  return conversation, { conversationKey = conversationKey, statusOnly = true }
end

-- CHAT_MSG_BN_WHISPER_PLAYER_OFFLINE: status only, no message, no unread.
function Ingest.HandleOffline(rt, eventName, payload)
  local _, conversationKey = Ingest.BuildConversationContact(rt, payload)
  local conversation = Store.Find(rt.store, conversationKey)
  if conversation == nil then
    return nil, { conversationKey = conversationKey, statusOnly = true }
  end
  conversation.activeStatus = {
    eventName = eventName,
    text = payload.text,
    sentAt = type(rt.now) == "function" and rt.now() or 0,
    lineID = payload.lineID,
    offline = true,
  }
  scheduleRefresh(rt)
  return conversation, { conversationKey = conversationKey, statusOnly = true }
end

-- CAN_LOCAL_WHISPER_TARGET_RESPONSE -> rt.availabilityByGUID[guid]. A whisper
-- that went through (confirmedByWhisper) outranks the check's "Offline" for
-- 300s.
function Ingest.HandleAvailability(rt, payload)
  local guid = payload.guid
  if guid == nil then
    return nil
  end
  rt.availabilityByGUID = type(rt.availabilityByGUID) == "table" and rt.availabilityByGUID or {}
  local existing = rt.availabilityByGUID[guid]
  local availability = Transport.FromStatus(payload.status)
  availability.rawStatus = payload.rawStatus
  if availability.status == "Offline" and existing and existing.notPlayingAt then
    availability.notPlayingAt = existing.notPlayingAt
  end
  local now = type(rt.now) == "function" and rt.now() or 0
  if existing ~= nil and existing.canWhisper and existing.confirmedByWhisper
    and Ingest.IsWhisperProofFresh(existing, now)
    and (availability.status == "Offline" or availability.status == "WrongFaction") then
    return existing
  end
  rt.availabilityByGUID[guid] = availability
  if (existing == nil or existing.status ~= availability.status) and type(rt.onAvailabilityChanged) == "function" then
    rt.onAvailabilityChanged(guid)
  end
  return availability
end

local function namedBy(template, text, name)
  return type(name) == "string" and name ~= "" and string.format(template, name) == text
end

-- CHAT_MSG_SYSTEM matching ERR_CHAT_PLAYER_NOT_FOUND_S exactly for a pending
-- WOW send (no GUID in the failure => match by target/display name) =>
-- consume the pending entry, drop the rest of its wire, record ONE
-- delivery="failed" record with the WHOLE text. Mark the GUID offline.
function Ingest.HandleSystem(rt, payload)
  local text = payload.text
  local template = rawget(_G, "ERR_CHAT_PLAYER_NOT_FOUND_S")
  if type(text) ~= "string" or type(template) ~= "string" or type(rt.pendingOutgoing) ~= "table" then
    return nil, nil
  end
  local now = type(rt.now) == "function" and rt.now() or 0
  local conversationKey, entry = Pending.ConsumeWhere(rt, function(pending)
    if (pending.channel or "WOW") ~= "WOW" then
      return false
    end
    return namedBy(template, text, pending.target) or namedBy(template, text, pending.displayName)
  end, now)
  if entry == nil then
    return nil, nil
  end
  if entry.wireId ~= nil and (entry.partCount or 1) > 1 then
    Pending.DropWire(rt, entry.wireId)
    entry.text = entry.fullText or entry.text
  end
  local sentAt = entry.createdAt or now or 0
  local Send = W.Send
  local record = Send and Send.OutgoingDelivery and Send.OutgoingDelivery.BuildRecord(rt, entry, sentAt, "failed", "Player not found")
  if record == nil then
    return nil, nil
  end
  Store.AppendOutgoing(rt.store, conversationKey, record)
  local conversation = Store.Find(rt.store, conversationKey)
  markOffline(rt, record.guid or (conversation and conversation.guid))
  scheduleRefresh(rt)
  return conversation, { conversationKey = conversationKey, delivery = "failed", blockedReason = "Player not found" }
end

-- ── Failsafe (WhisperIngestFailsafe.lua) ────────────────────────────────────
local function reportError(err)
  local getErrorHandler = rawget(_G, "geterrorhandler")
  local handler = type(getErrorHandler) == "function" and getErrorHandler() or nil
  if type(handler) == "function" then
    handler(err)
  end
  return err
end
Ingest.ReportError = reportError

function Ingest.TripFailsafe(rt)
  if rt.filtersDisabled then
    return
  end
  rt.filtersDisabled = true
  if W.Filters and type(W.Filters.Sync) == "function" then
    W.Filters.Sync(rt)
  end
  if type(pkg.Print) == "function" then
    pkg.Print("Whispers hit repeated ingest errors, so whispers are no longer hidden from the default chat until /reload.")
  end
end

-- Dispatch. Payload building and handling are wrapped together: 3 CONSECUTIVE
-- handler errors set rt.filtersDisabled for the session, unregister the chat
-- filters and print once. The store keeps recording; only hiding stops.
-- Returns the handler's own results (so the spec and callers can read them).
local function packResults(ok, ...)
  return ok, { n = select("#", ...), ... }
end

function Ingest.Dispatch(rt, eventName, ...)
  local args = { n = select("#", ...), ... }
  local ok, results = packResults(xpcall(function()
    return Ingest.HandleEvent(rt, eventName, unpack(args, 1, args.n))
  end, reportError))
  if ok then
    -- #486 note 8: no-op events (BN friend guid-map invalidation and channel
    -- UI/count refreshes) return a 3rd value isNoOp = true — they do not
    -- reset the count. Counting one as a recovery let routine background
    -- traffic between two errors defeat the failsafe entirely.
    if results[3] ~= true then
      rt.ingestErrorCount = 0
    end
    return unpack(results, 1, results.n)
  end
  rt.ingestErrorCount = (tonumber(rt.ingestErrorCount) or 0) + 1
  if rt.ingestErrorCount >= Ingest.MAX_CONSECUTIVE_ERRORS then
    Ingest.TripFailsafe(rt)
  end
  return nil
end

function Ingest.HandleEvent(rt, eventName, ...)
  local payload = Ingest.BuildPayload(rt, eventName, ...)
  return Ingest.HandlePayload(rt, eventName, payload)
end

function Ingest.HandlePayload(rt, eventName, payload)
  if type(payload) ~= "table" then
    return nil, nil
  end
  payload = sanitizePayload(payload)
  if payload == nil then
    return nil, nil
  end

  -- M-04a: the friend list changed — drop the cached guid -> accountInfo
  -- map so the next lookup re-walks it once and sees new friends.
  if eventName == "BN_FRIEND_INFO_CHANGED" or eventName == "BN_FRIEND_ACCOUNT_ONLINE" then
    Ingest.InvalidateBnetGuidMap(rt)
    return nil, nil, true
  end

  if eventName == "PLAYER_ENTERING_WORLD" then
    if W.Filters and type(W.Filters.Sync) == "function" then
      W.Filters.Sync(rt)
    end
    if type(rt.onEnteringWorld) == "function" then
      rt.onEnteringWorld(rt)
    end
    -- Bundle A-1: the Battle.net friends list can arrive after ADDON_LOADED;
    -- re-run the (idempotent, fail-closed) linked-thread merge once the world
    -- is up so a saved split still merges on this load.
    Ingest.MigrateLinkedThreads(rt)
    return nil, nil
  end
  if eventName == "PLAYER_LOGOUT" then
    if type(rt.onLogout) == "function" then
      rt.onLogout(rt)
    end
    return nil, nil
  end

  -- Only a line with no text at all is dropped (§7) — nil (a secret value or a
  -- missing arg) and the empty string (W-08) — checked per handler below, after
  -- quarantining has had its chance to file the line.

  if eventName == "CHAT_MSG_WHISPER" or eventName == "CHAT_MSG_BN_WHISPER" then
    if payload.text == nil or payload.text == "" then
      return nil, nil
    end
    return Ingest.HandleIncoming(rt, eventName, payload)
  end
  if eventName == "CHAT_MSG_WHISPER_INFORM" or eventName == "CHAT_MSG_BN_WHISPER_INFORM" then
    if payload.text == nil or payload.text == "" then
      return nil, nil
    end
    return Ingest.HandleOutgoing(rt, eventName, payload)
  end
  if eventName == "CHAT_MSG_AFK" or eventName == "CHAT_MSG_DND" then
    return Ingest.HandleStatus(rt, eventName, payload)
  end
  if eventName == "CHAT_MSG_BN_WHISPER_PLAYER_OFFLINE" then
    return Ingest.HandleOffline(rt, eventName, payload)
  end
  if eventName == "CAN_LOCAL_WHISPER_TARGET_RESPONSE" then
    return Ingest.HandleAvailability(rt, payload), nil
  end
  if eventName == "CHAT_MSG_SYSTEM" then
    return Ingest.HandleSystem(rt, payload)
  end
  -- Card 4: group + channel capture. CHANNEL_UI_UPDATE / CHANNEL_COUNT_UPDATED
  -- never store a message; they only refresh the + checklist (Window reads
  -- the live channel list on open), so they are a no-op here.
  if eventName == "CHANNEL_UI_UPDATE" or eventName == "CHANNEL_COUNT_UPDATED" then
    return nil, nil, true
  end
  if Ingest.GROUP_EVENT_MAP ~= nil and Ingest.GROUP_EVENT_MAP[eventName] ~= nil then
    return Ingest.HandleGroupLine(rt, eventName, payload)
  end
  if eventName == "CHAT_MSG_CHANNEL" or eventName == "CHAT_MSG_CHANNEL_NOTICE"
    or eventName == "CHAT_MSG_CHANNEL_NOTICE_USER" then
    return Ingest.HandleChannelLine(rt, eventName, payload)
  end
  return nil, nil
end

-- ── Event frame ─────────────────────────────────────────────────────────────
-- RegisterEvent is pcall'd per event with unknown-event tolerance
-- (EventUtils.lua): "unknown event" is skipped silently, any other error is
-- re-raised.
function Ingest.IsUnknownEventError(err)
  return string.find(string.lower(tostring(err or "")), "unknown event", 1, true) ~= nil
end

function Ingest.RegisterEvent(frame, eventName)
  if type(frame) ~= "table" or type(frame.RegisterEvent) ~= "function" then
    return false
  end
  local ok, err = pcall(frame.RegisterEvent, frame, eventName)
  if ok then
    return true
  end
  if Ingest.IsUnknownEventError(err) then
    return false
  end
  error(err)
end

function Ingest.CreateEventFrame(rt)
  local createFrame = rawget(_G, "CreateFrame")
  if type(createFrame) ~= "function" then
    return nil
  end
  local ok, frame = pcall(createFrame, "Frame")
  if not ok or type(frame) ~= "table" then
    return nil
  end
  for _, eventName in ipairs(Ingest.EVENTS) do
    Ingest.RegisterEvent(frame, eventName)
  end
  if type(frame.SetScript) == "function" then
    pcall(frame.SetScript, frame, "OnEvent", function(_, event, ...)
      Ingest.Dispatch(rt, event, ...)
    end)
  end
  rt.eventFrame = frame
  return frame
end
