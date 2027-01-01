-- MightiePack / Modules / Whispers / Identity.lua
--
-- Conversation identity for the Whispers module (P1a). Ported from the
-- WhisperMessenger v2.2.5 teardown (Model/Identity/Identity.lua +
-- Factions.lua), pack-idiomatic: `local _, pkg = ...`, `pkg.Whispers.Identity`.
-- Design spec: Agent's Vault, Tech/Whispers Module — Design Spec §7 + §20.
--
-- Binding amendments this file carries:
--   A1  never drop a whisper. A name that cannot be resolved to one unique
--       stored conversation is filed in a quarantine thread keyed
--       `quarantine::<normalized name>` (displays, carries needsResolution);
--       zero or many matches never return nil-and-drop.
--   A2  a Battle.net conversation key needs a RESOLVED BattleTag. There is no
--       `bnet::<number>` key: an account with no resolved tag gets a
--       session-ephemeral key (`unresolved::bn:<id>`, never persisted) that
--       migrates onto the BattleTag key when resolution lands.
--   A9  Lua 5.1's `string.lower` does not fold accented capitals (É, Ä, Ø):
--       a whisper from `Élandra` keys on the raw accented name. Documented
--       limit, not a bug — the accented-capital thread split is expected.

local _, pkg = ...
pkg = pkg or {}
local W = pkg.Whispers or {}
pkg.Whispers = W

local Identity = {}
W.Identity = Identity

-- Quarantine / ephemeral key prefixes (A1 / A2). Both are module constants so
-- no other file spells them by hand.
local QUARANTINE_PREFIX = "quarantine::"
Identity.QUARANTINE_PREFIX = QUARANTINE_PREFIX
Identity.EPHEMERAL_BN_PREFIX = "unresolved::bn:"

-- Card 4 thread key prefixes (spec §2.6): group and channel threads are
-- account-level families keyed by the family word itself.
local GROUP_PREFIX = "group::"
local CHANNEL_PREFIX = "channel::"
Identity.GROUP_PREFIX = GROUP_PREFIX
Identity.CHANNEL_PREFIX = CHANNEL_PREFIX

-- ── Faction inference (Model/Identity/Factions.lua) ─────────────────────────
local ALLIANCE_RACES = {
  Human = true, Dwarf = true, NightElf = true, Gnome = true, Draenei = true,
  Worgen = true, VoidElf = true, LightforgedDraenei = true, DarkIronDwarf = true,
  KulTiran = true, Mechagnome = true,
}

local HORDE_RACES = {
  Orc = true, Scourge = true, Tauren = true, Troll = true, BloodElf = true,
  Goblin = true, Nightborne = true, HighmountainTauren = true, MagharOrc = true,
  ZandalariTroll = true, Vulpera = true,
}

-- Returns English tokens like UnitFactionGroup ("Alliance" / "Horde").
-- The raceTag may be tainted on a restricted client, so the table lookup is
-- pcall'd: a secret table index throws.
function Identity.InferFaction(raceTag)
  if raceTag == nil then
    return nil
  end
  local ok, isAlliance = pcall(function()
    return ALLIANCE_RACES[raceTag]
  end)
  if ok and isAlliance then
    return "Alliance"
  end
  local ok2, isHorde = pcall(function()
    return HORDE_RACES[raceTag]
  end)
  if ok2 and isHorde then
    return "Horde"
  end
  return nil
end

-- Ambiguate(name, "none"): drops the realm for same-realm players and
-- detaints chat-event names. Returns the name unchanged when the API is
-- missing or rejects the value (a secret string during chat lockdown) — a
-- secret value must never throw into SavedVariables.
function Identity.ShortName(name)
  if name == nil then
    return nil
  end
  local ambiguate = rawget(_G, "Ambiguate")
  if type(ambiguate) == "function" then
    local ok, short = pcall(ambiguate, name, "none")
    if ok and short ~= nil then
      return short
    end
  end
  return name
end

-- ShortName, then pcall(string.lower); failure => "". An empty canonical name
-- cannot be keyed, so the line goes to the quarantine thread (A1); only a
-- line with no text at all is dropped.
-- A9: string.lower is byte-wise ASCII in Lua 5.1 and leaves accented capitals
-- (É, Ä, Ø) alone — `Élandra` keys on `Élandra`, not `élandra`.
function Identity.NormalizeName(name)
  if name == nil then
    return ""
  end
  local short = Identity.ShortName(name)
  local ok, lowered = pcall(string.lower, short)
  if ok and type(lowered) == "string" then
    return lowered
  end
  return ""
end
Identity.normalizeName = Identity.NormalizeName

-- Lowercased `name .. "-" .. realmName` (name alone when the realm is
-- missing); nil when the name is empty.
function Identity.BuildLocalProfileId(name, realmName)
  if type(name) ~= "string" or name == "" then
    return nil
  end
  if type(realmName) == "string" and realmName ~= "" then
    return Identity.NormalizeName(name .. "-" .. realmName)
  end
  return Identity.NormalizeName(name)
end

-- The writing character's profile id: BuildLocalProfileId(UnitFullName("player")).
-- "current" is the TEST-HARNESS fallback only — when no identity API exists
-- at all. In game the unit APIs always answer, so "current" never happens.
function Identity.ResolveLocalProfileId(opts)
  opts = type(opts) == "table" and opts or {}
  if opts.localProfileId ~= nil then
    return opts.localProfileId
  end
  local getUnitFullName = opts.unitFullName or rawget(_G, "UnitFullName")
  local getUnitName = opts.unitName or rawget(_G, "UnitName")
  local getNormRealm = opts.getNormalizedRealmName or rawget(_G, "GetNormalizedRealmName")
  local getRealm = opts.getRealmName or rawget(_G, "GetRealmName")
  local hasIdentityApi = type(getUnitFullName) == "function" or type(getUnitName) == "function"
  if not hasIdentityApi then
    return "current"
  end

  local name, realm
  if type(getUnitFullName) == "function" then
    local ok, n, r = pcall(getUnitFullName, "player")
    if ok then
      name, realm = n, r
    end
  elseif type(getUnitName) == "function" then
    local ok, n = pcall(getUnitName, "player")
    if ok then
      name = n
    end
  end
  if type(realm) ~= "string" or realm == "" then
    if type(getNormRealm) == "function" then
      local ok, r = pcall(getNormRealm)
      if ok and type(r) == "string" then
        realm = r
      end
    end
  end
  if type(realm) ~= "string" or realm == "" then
    if type(getRealm) == "function" then
      local ok, r = pcall(getRealm)
      if ok and type(r) == "string" then
        realm = r
      end
    end
  end
  local id = Identity.BuildLocalProfileId(name, realm)
  if id == nil or id == "" then
    return "unknown"
  end
  return id
end

-- ── Contacts ────────────────────────────────────────────────────────────────
function Identity.FromWhisper(fullName, guid, playerInfo)
  playerInfo = type(playerInfo) == "table" and playerInfo or {}
  fullName = Identity.ShortName(fullName)
  local canonical = Identity.NormalizeName(fullName)
  return {
    channel = "WOW",
    contactKey = "WOW::" .. canonical,
    canonicalName = canonical,
    displayName = fullName,
    guid = guid,
    className = playerInfo.className,
    classTag = playerInfo.classTag,
    raceName = playerInfo.raceName,
    raceTag = playerInfo.raceTag,
    factionName = playerInfo.factionName or Identity.InferFaction(playerInfo.raceTag),
  }
end

local function buildGameAccountName(accountInfo)
  local gameAccountInfo = type(accountInfo) == "table" and accountInfo.gameAccountInfo or nil
  if type(gameAccountInfo) ~= "table" then
    return nil
  end
  local characterName = gameAccountInfo.characterName
  local realmName = gameAccountInfo.realmName or gameAccountInfo.realmDisplayName
  if characterName and realmName then
    return characterName .. "-" .. realmName
  end
  return characterName or realmName
end

-- A Battle.net contact. The stable key is the resolved BattleTag ONLY (A2):
-- a numeric bnetAccountID is session-ephemeral, so persisting under
-- `bnet::14` orphans history next session. With no battleTag the contact is
-- flagged `unresolved` and contactKey is nil; Ingest keys it
-- session-ephemeral (`unresolved::bn:<id>`, in memory only).
function Identity.FromBattleNet(bnetAccountID, accountInfo, playerInfo)
  playerInfo = type(playerInfo) == "table" and playerInfo or {}
  local info = type(accountInfo) == "table" and accountInfo or nil
  local gameAccountInfo = info and info.gameAccountInfo or nil
  if type(gameAccountInfo) ~= "table" then
    gameAccountInfo = nil
  end
  local battleTag = info and info.battleTag or nil
  if type(battleTag) == "string" and battleTag == "" then
    battleTag = nil
  end
  if type(battleTag) ~= "string" then
    battleTag = nil
  end

  local canonical = battleTag and Identity.NormalizeName(battleTag) or ""
  local gameAccountName = buildGameAccountName(info)
  local displayName = battleTag
    or (info and info.accountName)
    or gameAccountName
    or playerInfo.playerName
    or (bnetAccountID ~= nil and ("Battle.net " .. tostring(bnetAccountID)) or "Unknown")

  return {
    channel = "BN",
    contactKey = canonical ~= "" and ("BN::" .. canonical) or nil,
    canonicalName = canonical,
    displayName = displayName,
    battleTag = battleTag,
    accountName = info and info.accountName or nil,
    bnetAccountID = bnetAccountID,
    gameAccountName = gameAccountName,
    guid = gameAccountInfo and gameAccountInfo.playerGuid or nil,
    className = playerInfo.className or (gameAccountInfo and gameAccountInfo.className or nil),
    classTag = playerInfo.classTag or nil,
    raceName = playerInfo.raceName or (gameAccountInfo and gameAccountInfo.raceName or nil),
    raceTag = playerInfo.raceTag or nil,
    factionName = (gameAccountInfo and gameAccountInfo.factionName)
      or (playerInfo.factionName or Identity.InferFaction(playerInfo.raceTag))
      or nil,
    unresolved = canonical == "" and true or nil,
  }
end

-- A character whisper from a character the CLIENT links to a Battle.net
-- account (Bundle A-1, one person one contact). The line stays a character
-- whisper — channel WOW, the character's own name and class travel on it —
-- but the conversation it resolves to is the person's Battle.net thread:
-- contactKey is the account key, so history follows the account across
-- characters (see the shared-key note above BuildConversationKey). Returns
-- the linked character contact plus the Battle.net contact (nil when the
-- account carries no resolved BattleTag — caller keeps the character thread).
function Identity.FromLinkedWhisper(fullName, guid, playerInfo, accountInfo, bnetAccountID)
  local character = Identity.FromWhisper(fullName, guid, playerInfo)
  local bn = Identity.FromBattleNet(bnetAccountID, accountInfo, playerInfo)
  if bn.contactKey == nil then
    return character, nil
  end
  character.linkedBattleNet = true
  character.contactKey = bn.contactKey
  character.battleTag = bn.battleTag
  character.bnetAccountID = bn.bnetAccountID
  character.gameAccountName = bn.gameAccountName
  return character, bn
end

-- ── Conversation keys ───────────────────────────────────────────────────────
-- Shared, not per-character (spec §0 correction 1): `wow::WOW::<name>` and
-- `bnet::BN::<battletag>` — history follows the account across characters.
-- The localProfileId prefix survives only for unknown contactKey shapes
-- (and the P2 group/channel families).
function Identity.BuildConversationKey(localProfileId, contactKey)
  if type(contactKey) ~= "string" then
    return tostring(localProfileId) .. "::" .. tostring(contactKey)
  end
  if string.sub(contactKey, 1, 4) == "BN::" then
    return "bnet::" .. contactKey
  end
  if string.sub(contactKey, 1, 5) == "WOW::" then
    return "wow::" .. contactKey
  end
  return tostring(localProfileId) .. "::" .. contactKey
end

-- ── Conversation ownership (Bundle A-2: cross-character read-only history) ──
-- Whisper history is account-wide: `wow::WOW::<name>` and `bnet::BN::<tag>`
-- are shared keys every character sees and writes. The fallback key shape
-- `Identity.BuildConversationKey(localProfileId, contactKey)` — the
-- `<profileId>::<contactKey>` family (P2 group/channel families, and any
-- contactKey that is not WOW::/BN::) — belongs to ONE character, and a record
-- may also name its owner outright (`conversation.ownerProfileId`, the
-- original's field). That key/owner is the only thing that makes a thread
-- "another character's history": a shared `wow::` / `bnet::` / quarantine /
-- unresolved key is never foreign.
local SHARED_KEY_FAMILIES = { wow = true, bnet = true, quarantine = true, unresolved = true,
  group = true, channel = true }

-- The profile id that owns this conversation, or nil when the key is one of
-- the shared account-wide families (or unreadable).
function Identity.ConversationOwner(key, conversation)
  if type(conversation) == "table" and type(conversation.ownerProfileId) == "string"
    and conversation.ownerProfileId ~= "" then
    return conversation.ownerProfileId
  end
  if type(key) ~= "string" then
    return nil
  end
  local owner = string.match(key, "^([^:]+)::")
  if owner == nil or owner == "" then
    return nil
  end
  if SHARED_KEY_FAMILIES[string.lower(owner)] then
    return nil
  end
  return owner
end

-- True when this conversation belongs to ANOTHER of the player's characters:
-- its owner profile id is known and differs from the current character's
-- localProfileId. Fail closed: a missing owner or no local profile id reads
-- as not foreign (a shared thread).
function Identity.IsForeignCharacterConversation(key, conversation, localProfileId)
  local owner = Identity.ConversationOwner(key, conversation)
  if owner == nil then
    return false
  end
  if type(localProfileId) ~= "string" or localProfileId == "" then
    return false
  end
  return string.lower(owner) ~= string.lower(localProfileId)
end

-- Same rule, by key alone (Send.Handle has the key but not always the record).
function Identity.IsForeignCharacterKey(key, localProfileId)
  return Identity.IsForeignCharacterConversation(key, nil, localProfileId)
end

-- ── Quarantine (A1) and ephemeral (A2) keys ────────────────────────────────
function Identity.QuarantineKey(displayName)
  local name = displayName
  if type(name) == "string" then
    name = string.match(name, "^%s*(.-)%s*$")
  end
  local normalized = Identity.NormalizeName(name)
  if normalized == "" then
    normalized = "unknown"
  end
  return QUARANTINE_PREFIX .. normalized
end

function Identity.IsQuarantineKey(key)
  return type(key) == "string" and string.sub(key, 1, #QUARANTINE_PREFIX) == QUARANTINE_PREFIX
end

-- Session-ephemeral key for a Battle.net account whose BattleTag is not
-- resolved yet. Never written to SavedVariables (Store keeps it in memory).
function Identity.UnresolvedBattleNetKey(bnetAccountID)
  return Identity.EPHEMERAL_BN_PREFIX .. tostring(bnetAccountID)
end

function Identity.IsEphemeralKey(key)
  return type(key) == "string"
    and string.sub(key, 1, #Identity.EPHEMERAL_BN_PREFIX) == Identity.EPHEMERAL_BN_PREFIX
end

-- ── Resolution ──────────────────────────────────────────────────────────────
local function conversationDisplayName(conversation)
  if type(conversation) ~= "table" then
    return nil
  end
  return conversation.displayName or conversation.contactDisplayName
end

-- A quarantined or unresolved thread is not a real contact: it must never
-- take part in resolution (or a quarantine thread would match itself forever).
local function participates(conversation, key)
  if type(conversation) ~= "table" then
    return false
  end
  if key ~= nil and Identity.IsQuarantineKey(key) then
    return false
  end
  if conversation.needsResolution == true then
    return false
  end
  return true
end

local function normalizedValue(value)
  if type(value) == "number" then
    value = tostring(value)
  end
  if type(value) ~= "string" then
    return ""
  end
  return Identity.NormalizeName(value)
end

local function matchConversations(conversations, channel, matches)
  local matchedKey, count = nil, 0
  for key, conversation in pairs(conversations) do
    if type(conversation) == "table" and conversation.channel == channel
      and participates(conversation, key) and matches(conversation) then
      count = count + 1
      matchedKey = key
    end
  end
  if count == 1 then
    return matchedKey, 1
  end
  return nil, count
end

-- All conversations visible to resolution: the saved ones and the session's
-- ephemeral ones (A2 unresolved conversations are real targets once the tag
-- lands).
local function conversationSource(runtime)
  local store = runtime and runtime.store
  if type(store) ~= "table" then
    return {}
  end
  return {
    conversations = type(store.conversations) == "table" and store.conversations or {},
    transient = type(store.transient) == "table" and store.transient or {},
  }
end

local function matchAcross(source, channel, matches)
  local keyA, countA = matchConversations(source.conversations, channel, matches)
  local keyB, countB = matchConversations(source.transient, channel, matches)
  local total = (countA or 0) + (countB or 0)
  if total == 1 then
    return keyA or keyB, 1
  end
  return nil, total
end

-- Returns the unique stored conversation key matching target on channel, and
-- the number of matches seen. key is nil for zero or many matches (callers
-- use ResolveOrQuarantine to file an ambiguous line — A1 — never drop it).
--   WOW: exact display-name match, then base name before "-" when the target
--        carries no realm.
--   BN:  by bnetAccountID, then battleTag / gameAccountName / displayName.
function Identity.ResolveWhisperConversation(runtime, target, channel)
  local source = conversationSource(runtime)
  local targetCanonical = normalizedValue(target)
  if targetCanonical == "" then
    return nil, 0
  end

  if channel == "WOW" then
    local exactKey, exactCount = matchAcross(source, "WOW", function(conversation)
      return normalizedValue(conversationDisplayName(conversation)) == targetCanonical
    end)
    if exactKey ~= nil then
      return exactKey, 1
    end
    if exactCount > 1 then
      return nil, exactCount
    end
    if string.find(targetCanonical, "-", 1, true) ~= nil then
      return nil, 0
    end
    return matchAcross(source, "WOW", function(conversation)
      local name = normalizedValue(conversationDisplayName(conversation))
      local baseName = string.match(name, "^([^%-]+)")
      return baseName == targetCanonical
    end)
  end

  if channel == "BN" then
    local byAccountID, idCount = matchAcross(source, "BN", function(conversation)
      return normalizedValue(conversation.bnetAccountID) == targetCanonical
    end)
    if byAccountID ~= nil then
      return byAccountID, 1
    end
    if idCount > 1 then
      return nil, idCount
    end
    return matchAcross(source, "BN", function(conversation)
      return normalizedValue(conversation.battleTag) == targetCanonical
        or normalizedValue(conversation.gameAccountName) == targetCanonical
        or normalizedValue(conversationDisplayName(conversation)) == targetCanonical
    end)
  end

  return nil, 0
end

-- A1: the key a whisper or a reply lands on. The unique stored conversation
-- when there is exactly one match; otherwise the quarantine thread for that
-- display name. Never nil (as long as a target was given at all).
function Identity.ResolveOrQuarantine(runtime, target, channel)
  local key = Identity.ResolveWhisperConversation(runtime, target, channel)
  if key ~= nil then
    return key, false
  end
  return Identity.QuarantineKey(target), true
end

-- Bundle A-1: a Battle.net thread remembers the character names that have
-- spoken in it (conversation.characterNames). A side-channel message naming a
-- character (a chat addon message's sender) resolves to the person's thread
-- when EXACTLY ONE stored conversation lists that character — zero or many
-- matches return nil (fail closed, never guess).
function Identity.ResolveConversationByCharacterName(runtime, name)
  local canonical = normalizedValue(name)
  if canonical == "" then
    return nil
  end
  local source = conversationSource(runtime)
  local base = string.match(canonical, "^([^%-]+)") or canonical
  local found, count = nil, 0
  local function scan(map)
    for key, conversation in pairs(map) do
      if type(conversation) == "table" and participates(conversation, key)
        and type(conversation.characterNames) == "table" then
        local hit = false
        for alias in pairs(conversation.characterNames) do
          local normalizedAlias = normalizedValue(alias)
          if normalizedAlias == canonical
            or (string.match(normalizedAlias, "^([^%-]+)") or normalizedAlias) == base then
            hit = true
            break
          end
        end
        if hit then
          count = count + 1
          found = key
        end
      end
    end
  end
  scan(source.conversations)
  scan(source.transient)
  if count == 1 then
    return found
  end
  return nil
end

-- ── Card 4: group / channel thread keys ─────────────────────────────────────
-- The family of a conversation key, from its prefix — the one classifier.
-- `whisper` covers every person key (wow::, bnet::, quarantine::,
-- unresolved:: and the <profileId>:: fallback); `group` and `channel` are
-- the thread families. The prefix is authoritative.
function Identity.FamilyOfKey(key)
  if type(key) ~= "string" then
    return "whisper"
  end
  if string.sub(key, 1, #GROUP_PREFIX) == GROUP_PREFIX then
    return "group"
  end
  if string.sub(key, 1, #CHANNEL_PREFIX) == CHANNEL_PREFIX then
    return "channel"
  end
  return "whisper"
end

function Identity.IsThreadKey(key)
  local family = Identity.FamilyOfKey(key)
  return family == "group" or family == "channel"
end

-- group::<family>::<token> — family is guild / officer / party / raid.
-- The token is a guild name (lowercased), a leader GUID, or the
-- session-scoped fallback (SessionGroupKey).
function Identity.GroupKey(family, token)
  if type(family) ~= "string" or family == "" then
    return nil
  end
  if token == nil then
    return nil
  end
  local tokenText = type(token) == "string" and token or tostring(token)
  if tokenText == "" then
    return nil
  end
  -- The key is case-folded once here so every caller (ingest, Window, specs)
  -- builds the same thread for the same group.
  return GROUP_PREFIX .. string.lower(family) .. "::" .. string.lower(tokenText)
end

-- The leaderless fallback key, session-scoped (Amendment A1.2): the stamp is
-- minted once per login by Core.BuildRuntime and never reused, so two
-- logins with no leader never share a fallback thread.
function Identity.SessionGroupKey(family, sessionStamp)
  if type(family) ~= "string" or family == "" then
    return nil
  end
  if type(sessionStamp) ~= "string" or sessionStamp == "" then
    return nil
  end
  return GROUP_PREFIX .. string.lower(family) .. "::session::" .. sessionStamp
end

-- channel::<baseName> — baseName lowercased; the zone channels already
-- carry the zone in their name, so two zones never pool.
function Identity.ChannelKey(baseName)
  if type(baseName) ~= "string" then
    return nil
  end
  local trimmed = string.match(baseName, "^%s*(.-)%s*$")
  if trimmed == nil or trimmed == "" then
    return nil
  end
  return CHANNEL_PREFIX .. string.lower(trimmed)
end

-- The live party/raid leader's GUID (Q5: one thread per group), or nil when
-- no leader can be read. opts injects the client reads for headless specs;
-- otherwise rawget(_G, ...) with pcall, failing closed. The player's own
-- GUID is the leader's when the player leads.
function Identity.GroupLeaderToken(family, opts)
  opts = type(opts) == "table" and opts or {}
  if family ~= "party" and family ~= "raid" then
    return nil
  end
  local unitIsGroupLeader = opts.unitIsGroupLeader or rawget(_G, "UnitIsGroupLeader")
  local unitGUID = opts.unitGUID or rawget(_G, "UnitGUID")
  local unitExists = opts.unitExists or rawget(_G, "UnitExists")
  if type(unitIsGroupLeader) ~= "function" or type(unitGUID) ~= "function" then
    return nil
  end
  local units
  if family == "party" then
    units = { "player", "party1", "party2", "party3", "party4" }
  else
    units = { "player" }
    for index = 1, 40 do
      units[#units + 1] = "raid" .. tostring(index)
    end
  end
  for _, unit in ipairs(units) do
    local existsOk = true
    if unit ~= "player" and type(unitExists) == "function" then
      local ok, exists = pcall(unitExists, unit)
      existsOk = ok and exists == true
    end
    if existsOk then
      local okLeader, isLeader = pcall(unitIsGroupLeader, unit)
      if okLeader and isLeader == true then
        local okGuid, guid = pcall(unitGUID, unit)
        if okGuid and type(guid) == "string" and guid ~= "" then
          return guid
        end
      end
    end
  end
  return nil
end
