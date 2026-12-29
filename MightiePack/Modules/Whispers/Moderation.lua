-- MightiePack / Modules / Whispers / Moderation.lua
--
-- Whispers moderation (WhisperMessenger-parity "Moderation — Requests tab +
-- spam protection", Dec 29 2026): the optional Requests surface for whispers
-- from strangers, the block list (a day / a week / forever) and the channel
-- keyword filter rules.
--
-- Storage (all account-wide, on MightiePackWhisperDB, nil-safe for old saves):
--   account.blocks              map: block key -> block record (below)
--   account.requests            map: conversation key -> held request record
--   account.settings.requestsTab  boolean, default OFF (the optional toggle)
--   account.settings.keywordFilters  array of plain strings (the rule list)
--
-- Block keys are the identity keys the contacts list already uses — the
-- contact's `contactKey`: `WOW::<lowercased name>` for a character and
-- `BN::<lowercased BattleTag>` for a Battle.net account. A block record:
--   { key, channel = "WOW"|"BN", displayName, name / characterName (the
--     lowercased character name a channel/group line is matched on),
--     battleTag, duration = "day"|"week"|"forever", createdAt,
--     expiresAt (nil = forever) }
-- Expiry is honoured on every read: an expired entry is pruned and the player
-- is unblocked. Blocking never deletes a thread: the thread is read-only
-- (Window) and sends are refused (Send) while the entry is live.
--
-- Requests: a held request record carries the same shape a conversation
-- record does (messages, displayName, channel, classTag, battleTag, ...) so
-- the transcript paints it with the one TranscriptRows path. While held it is
-- NOT a conversation: no thread in the store, no unread, no alert, no toast,
-- no auto-open. Accept moves its messages into one real conversation (in
-- order); Delete drops the record. Held requests answer to the store caps:
-- maxMessagesPerConversation trims lines, messageMaxAge / conversationMaxAge
-- expire lines / the whole request, and maxConversations caps how many
-- requests are held (oldest evicted first).
--
-- Keyword filter rules: plain substring match, case-insensitive (no Lua
-- patterns, no regex: string.find with plain = true). They apply to incoming
-- CHANNEL lines ONLY — never whispers, never guild / officer / party / raid.
-- While a boss encounter, combat or PvP is active the filter stands down
-- (the line is kept). FAIL OPEN: an unknown answer (no client API or a throw)
-- reads as "stand down", so a line is never suppressed on a guess.
--
-- Nothing here calls a protected API and nothing here writes a chat filter
-- function: the module's own ingest is the only surface the rules touch.

local _, pkg = ...
pkg = pkg or {}
local W = pkg.Whispers or {}
pkg.Whispers = W

local Identity = W.Identity
local Retention = W.Retention

local Moderation = {}
W.Moderation = Moderation

Moderation.DAY_SECONDS = 86400
Moderation.DURATIONS = { day = 86400, week = 7 * 86400 }
Moderation.FOREVER = "forever"

-- ── Small readers ───────────────────────────────────────────────────────────
local function trimText(value)
  if type(value) ~= "string" then
    return nil
  end
  local trimmed = string.match(value, "^%s*(.-)%s*$")
  if trimmed == nil or trimmed == "" then
    return nil
  end
  return trimmed
end
Moderation.Trim = trimText

-- Plain lowercased trimmed string (no patterns, no Ambiguate): the shape a
-- BattleTag block key and the keyword match use.
local function lowerText(value)
  local text = trimText(value)
  if text == nil then
    return nil
  end
  local ok, lowered = pcall(string.lower, text)
  if ok and type(lowered) == "string" then
    return lowered
  end
  return nil
end
Moderation.Lower = lowerText

-- A character name's canonical form: the same Identity.NormalizeName the
-- conversation keys are built with (ShortName + lower).
local function characterName(value)
  if type(Identity) ~= "table" or type(Identity.NormalizeName) ~= "function" then
    return ""
  end
  local ok, name = pcall(Identity.NormalizeName, value)
  if ok and type(name) == "string" then
    return name
  end
  return ""
end

local function nowOf(rt)
  if type(rt) == "table" and type(rt.now) == "function" then
    local ok, value = pcall(rt.now)
    if ok and type(value) == "number" then
      return value
    end
  end
  local clock = rawget(_G, "time")
  if type(clock) == "function" then
    local ok, value = pcall(clock)
    if ok and type(value) == "number" then
      return value
    end
  end
  return os.time()
end
Moderation.Now = nowOf

local function accountFor(rt)
  if type(rt) == "table" and type(rt.accountState) == "table" then
    return rt.accountState
  end
  if type(W.runtime) == "table" and type(W.runtime.accountState) == "table" then
    return W.runtime.accountState
  end
  local db = rawget(_G, "MightiePackWhisperDB")
  if type(db) == "table" then
    return db
  end
  return nil
end

local function settingsFor(rt)
  if type(W.ActiveSettings) == "function" then
    local ok, settings = pcall(W.ActiveSettings, rt)
    if ok and type(settings) == "table" then
      return settings
    end
  end
  local account = accountFor(rt)
  if type(account) == "table" and type(account.settings) == "table" then
    return account.settings
  end
  return nil
end

local function notifyChanged()
  if type(W.NotifySettingsChanged) == "function" then
    pcall(W.NotifySettingsChanged)
  end
end

-- ── Keyword filter rules ────────────────────────────────────────────────────
Moderation.MAX_KEYWORDS = 50
Moderation.MAX_KEYWORD_CHARS = 64

-- One writer shape: trimmed, blanks and non-strings dropped, duplicates folded
-- case-insensitively (first spelling wins), each capped in length and the list
-- capped at MAX_KEYWORDS — so a hand-edited save can never unbound the match.
function Moderation.SanitizeKeywords(list)
  local out, seen = {}, {}
  if type(list) ~= "table" then
    return out
  end
  for _, entry in ipairs(list) do
    local value = trimText(entry)
    if value ~= nil then
      if #value > Moderation.MAX_KEYWORD_CHARS then
        value = string.sub(value, 1, Moderation.MAX_KEYWORD_CHARS)
      end
      local lowered = lowerText(value)
      if lowered ~= nil and not seen[lowered] then
        seen[lowered] = true
        out[#out + 1] = value
        if #out >= Moderation.MAX_KEYWORDS then
          break
        end
      end
    end
  end
  return out
end

function Moderation.Keywords(rt)
  local settings = settingsFor(rt)
  if type(settings) ~= "table" then
    return {}
  end
  return Moderation.SanitizeKeywords(settings.keywordFilters)
end

function Moderation.SetKeywords(list, rt)
  local settings = settingsFor(rt)
  if type(settings) ~= "table" then
    return nil
  end
  settings.keywordFilters = Moderation.SanitizeKeywords(list)
  notifyChanged()
  return settings.keywordFilters
end

-- Appends one rule (duplicates and blanks are no-ops through Sanitize).
function Moderation.AddKeyword(text, rt)
  local value = trimText(text)
  if value == nil then
    return Moderation.Keywords(rt)
  end
  local list = Moderation.Keywords(rt)
  list[#list + 1] = value
  return Moderation.SetKeywords(list, rt)
end

-- Removes one rule by exact text, falling back to a case-insensitive match.
function Moderation.RemoveKeyword(text, rt)
  local list = Moderation.Keywords(rt)
  local wanted = trimText(text)
  if wanted == nil or #list == 0 then
    return list
  end
  local wantedLower = lowerText(wanted)
  local kept = {}
  for _, keyword in ipairs(list) do
    local matches = keyword == wanted or (wantedLower ~= nil and lowerText(keyword) == wantedLower)
    if not matches then
      kept[#kept + 1] = keyword
    end
  end
  return Moderation.SetKeywords(kept, rt)
end

-- Plain substring, case-insensitive. Returns the rule that matched, or nil.
-- No patterns and no regex: string.find with plain = true.
function Moderation.MatchKeyword(text, keywords)
  if type(text) ~= "string" or text == "" then
    return nil
  end
  local lowered = lowerText(text)
  if lowered == nil then
    return nil
  end
  for _, keyword in ipairs(keywords or {}) do
    local loweredKeyword = lowerText(keyword)
    if loweredKeyword ~= nil and string.find(lowered, loweredKeyword, 1, true) then
      return keyword
    end
  end
  return nil
end

-- ── Fight / PvP stand-down ──────────────────────────────────────────────────
-- True when the keyword filter must stand down: a boss encounter, combat or
-- PvP is active. The sources, in order: the injectable rt.isFightOrPvP seam
-- (headless specs); else the client's own reads — IsEncounterInProgress, then
-- UnitAffectingCombat("player"), InCombatLockdown, UnitIsPVP("player").
-- FAIL OPEN: a throw or no readable API at all answers true (stand down), so
-- a channel line is never suppressed on an unknown state.
function Moderation.FightSuspended(rt)
  local checker = type(rt) == "table" and rt.isFightOrPvP or nil
  if type(checker) == "function" then
    local ok, result = pcall(checker)
    if ok then
      return result == true
    end
    return true
  end
  local known = false
  local encounter = rawget(_G, "IsEncounterInProgress")
  if type(encounter) == "function" then
    known = true
    local ok, active = pcall(encounter)
    if not ok or active then
      return true
    end
  end
  local combat = rawget(_G, "UnitAffectingCombat")
  if type(combat) == "function" then
    known = true
    local ok, active = pcall(combat, "player")
    if not ok or active then
      return true
    end
  end
  local lockdown = rawget(_G, "InCombatLockdown")
  if type(lockdown) == "function" then
    known = true
    local ok, active = pcall(lockdown)
    if not ok or active then
      return true
    end
  end
  local pvp = rawget(_G, "UnitIsPVP")
  if type(pvp) == "function" then
    known = true
    local ok, active = pcall(pvp, "player")
    if not ok or active then
      return true
    end
  end
  if not known then
    return true
  end
  return false
end

-- The one channel-rule gate: returns the matching rule when the line must be
-- suppressed, or nil to keep it. No rules = nothing to do; the fight/PvP
-- stand-down suspends every rule at once.
function Moderation.ChannelRuleBlocks(rt, text)
  local keywords = Moderation.Keywords(rt)
  if #keywords == 0 then
    return nil
  end
  if Moderation.FightSuspended(rt) then
    return nil
  end
  return Moderation.MatchKeyword(text, keywords)
end

-- ── Block list ──────────────────────────────────────────────────────────────
local function blocksBucket(rt, create)
  local account = accountFor(rt)
  if account == nil then
    return nil
  end
  if type(account.blocks) ~= "table" then
    if not create then
      return nil
    end
    account.blocks = {}
  end
  return account.blocks
end

-- The block key for a contact (an Identity contact, an Actions.ContactOf
-- table, or a conversation record): its identity key when it has one, else the
-- Battle.net tag, else the character name.
function Moderation.BlockKeyForContact(contact)
  if type(contact) ~= "table" then
    return nil
  end
  local contactKey = contact.contactKey
  if type(contactKey) == "string"
    and (string.sub(contactKey, 1, 5) == "WOW::" or string.sub(contactKey, 1, 4) == "BN::") then
    return contactKey
  end
  local battleTag = lowerText(contact.battleTag)
  if battleTag ~= nil then
    return "BN::" .. battleTag
  end
  if contact.channel == "BN" then
    return nil
  end
  local name = characterName(contact.name or contact.displayName or contact.canonicalName)
  if name ~= "" then
    return "WOW::" .. name
  end
  return nil
end

-- The block key a conversation key names: `wow::WOW::bob` -> `WOW::bob`,
-- `bnet::BN::tag` -> `BN::tag`. Falls back to the record's identity fields.
function Moderation.BlockKeyForConversation(key, conversation)
  if type(key) == "string" then
    if string.sub(key, 1, 5) == "wow::" and string.sub(key, 6, 10) == "WOW::" then
      return string.sub(key, 6)
    end
    if string.sub(key, 1, 6) == "bnet::" and string.sub(key, 7, 10) == "BN::" then
      return string.sub(key, 7)
    end
  end
  return Moderation.BlockKeyForContact(conversation)
end

function Moderation.BlockKeyForName(name)
  local canonical = characterName(name)
  if canonical == "" then
    return nil
  end
  return "WOW::" .. canonical
end

-- Drops expired (and malformed) entries. Returns true when anything went.
function Moderation.PruneBlocks(rt)
  local blocks = blocksBucket(rt, false)
  if blocks == nil then
    return false
  end
  local now = nowOf(rt)
  local removed = false
  for key, record in pairs(blocks) do
    if type(record) ~= "table" then
      blocks[key] = nil
      removed = true
    elseif type(record.expiresAt) == "number" and now >= record.expiresAt then
      blocks[key] = nil
      removed = true
    end
  end
  return removed
end

function Moderation.ExpireBlocks(rt)
  return Moderation.PruneBlocks(rt)
end

-- The live block record for a block key, or nil (prunes expired first).
function Moderation.IsBlocked(rt, blockKey)
  if type(blockKey) ~= "string" then
    return nil
  end
  Moderation.PruneBlocks(rt)
  local blocks = blocksBucket(rt, false)
  if blocks == nil then
    return nil
  end
  local record = blocks[blockKey]
  if type(record) ~= "table" then
    return nil
  end
  return record
end

-- Writes (or refreshes) one block entry. duration: "day" | "week" | "forever"
-- (a missing duration means forever). Returns the record, or nil on a bad key
-- or duration.
function Moderation.Block(rt, blockKey, duration, contact)
  if type(blockKey) ~= "string" or blockKey == "" then
    return nil
  end
  local blocks = blocksBucket(rt, true)
  if blocks == nil then
    return nil
  end
  local choice = duration == nil and Moderation.FOREVER or duration
  local expiresAt = nil
  if choice ~= Moderation.FOREVER then
    local seconds = Moderation.DURATIONS[choice]
    if seconds == nil then
      return nil
    end
    expiresAt = nowOf(rt) + seconds
  end
  local record = {
    key = blockKey,
    channel = string.sub(blockKey, 1, 4) == "BN::" and "BN" or "WOW",
    duration = choice,
    createdAt = nowOf(rt),
    expiresAt = expiresAt,
  }
  if type(contact) == "table" then
    local displayName = trimText(contact.displayName) or trimText(contact.battleTag)
    if displayName == nil then
      displayName = trimText(contact.name)
    end
    if displayName ~= nil then
      record.displayName = displayName
    end
    local battleTag = trimText(contact.battleTag)
    if battleTag ~= nil then
      record.battleTag = battleTag
    end
    local canonical = nil
    if record.channel == "WOW" then
      canonical = characterName(contact.name or contact.displayName)
    elseif type(contact.gameAccountName) == "string" then
      -- A Battle.net block also matches that account's character on channel
      -- and group lines when the client told us the character name.
      canonical = characterName(contact.gameAccountName)
    end
    if canonical ~= nil and canonical ~= "" then
      record.name = canonical
      record.characterName = canonical
    end
  elseif record.channel == "WOW" then
    local fromKey = string.sub(blockKey, 6)
    if fromKey ~= "" then
      record.name = fromKey
      record.characterName = fromKey
    end
  end
  blocks[blockKey] = record
  return record
end

-- Blocks the player behind a contact for a day / a week / forever.
function Moderation.BlockContact(rt, contact, duration)
  local blockKey = Moderation.BlockKeyForContact(contact)
  if blockKey == nil then
    return nil
  end
  return Moderation.Block(rt, blockKey, duration, contact)
end

function Moderation.Unblock(rt, blockKey)
  if type(blockKey) ~= "string" then
    return false
  end
  local blocks = blocksBucket(rt, false)
  if blocks == nil or blocks[blockKey] == nil then
    return false
  end
  blocks[blockKey] = nil
  return true
end

-- Unblocks the player behind a contact (every key it can name: its identity
-- key and, for a merged Battle.net person, the Battle.net key too).
function Moderation.UnblockContact(rt, contact)
  local unblocked = false
  local blockKey = Moderation.BlockKeyForContact(contact)
  if blockKey ~= nil and Moderation.Unblock(rt, blockKey) then
    unblocked = true
  end
  if type(contact) == "table" and type(contact.battleTag) == "string" then
    local bnKey = "BN::" .. (lowerText(contact.battleTag) or "")
    if bnKey ~= "BN::" and Moderation.Unblock(rt, bnKey) then
      unblocked = true
    end
  end
  return unblocked
end

-- The live block record for a contact, or nil.
function Moderation.BlockStateForContact(rt, contact)
  if type(contact) ~= "table" then
    return nil
  end
  local blockKey = Moderation.BlockKeyForContact(contact)
  local record = Moderation.IsBlocked(rt, blockKey)
  if record ~= nil then
    return record
  end
  if type(contact.battleTag) == "string" then
    local bnKey = lowerText(contact.battleTag)
    if bnKey ~= nil then
      return Moderation.IsBlocked(rt, "BN::" .. bnKey)
    end
  end
  return nil
end

-- Whisper gate: the block record when this sender is blocked, else nil. A
-- character whisper is checked against its own name key and, when the client
-- links it to a Battle.net account, the Battle.net key as well.
function Moderation.IsWhisperBlocked(rt, contact, conversationKey)
  local candidates = {}
  local fromContact = Moderation.BlockKeyForContact(contact)
  if fromContact ~= nil then
    candidates[#candidates + 1] = fromContact
  end
  local fromKey = Moderation.BlockKeyForConversation(conversationKey, nil)
  if fromKey ~= nil then
    candidates[#candidates + 1] = fromKey
  end
  if type(contact) == "table" and type(contact.battleTag) == "string" then
    local battleTag = lowerText(contact.battleTag)
    if battleTag ~= nil then
      candidates[#candidates + 1] = "BN::" .. battleTag
    end
  end
  for _, blockKey in ipairs(candidates) do
    local record = Moderation.IsBlocked(rt, blockKey)
    if record ~= nil then
      return record
    end
  end
  if type(contact) == "table" and type(contact.displayName) == "string"
    and contact.channel ~= "BN" then
    return Moderation.IsSpeakerBlocked(rt, contact.displayName)
  end
  return nil
end

-- Speaker gate for channel / group lines: a line from a blocked player is
-- dropped at ingest. Matched on the speaker's character name against every
-- live block record's character name (a WOW block always carries one; a
-- Battle.net block carries its account's character name when known).
function Moderation.IsSpeakerBlocked(rt, playerName)
  local canonical = characterName(playerName)
  if canonical == "" then
    return nil
  end
  local direct = Moderation.IsBlocked(rt, "WOW::" .. canonical)
  if direct ~= nil then
    return direct
  end
  local blocks = blocksBucket(rt, false)
  if blocks == nil then
    return nil
  end
  for _, record in pairs(blocks) do
    if type(record) == "table" and record.characterName == canonical then
      return record
    end
  end
  return nil
end

-- Thread gate (Window read-only notice + Send refusal): is the conversation
-- behind `key` blocked? Checked by key, by the record's Battle.net tag and by
-- its character name.
function Moderation.IsConversationBlocked(rt, key, conversation)
  local fromKey = Moderation.BlockKeyForConversation(key, conversation)
  if fromKey ~= nil and Moderation.IsBlocked(rt, fromKey) ~= nil then
    return true
  end
  if type(conversation) ~= "table" then
    local record = type(key) == "string"
      and type(W.Store) == "table" and type(W.Store.Find) == "function" and type(rt) == "table"
      and type(rt.store) == "table" and W.Store.Find(rt.store, key) or nil
    conversation = record
  end
  if type(conversation) ~= "table" then
    return false
  end
  local battleTag = lowerText(conversation.battleTag)
  if battleTag ~= nil and Moderation.IsBlocked(rt, "BN::" .. battleTag) ~= nil then
    return true
  end
  if conversation.channel ~= "BN" then
    local name = characterName(conversation.displayName or conversation.contactDisplayName)
    if name ~= "" and Moderation.IsBlocked(rt, "WOW::" .. name) ~= nil then
      return true
    end
  end
  return false
end

-- Every live block record, sorted by key (the Settings list).
function Moderation.Blocks(rt)
  Moderation.PruneBlocks(rt)
  local blocks = blocksBucket(rt, false)
  local out = {}
  if blocks == nil then
    return out
  end
  for _, record in pairs(blocks) do
    if type(record) == "table" then
      out[#out + 1] = record
    end
  end
  table.sort(out, function(left, right)
    return tostring(left.key) < tostring(right.key)
  end)
  return out
end

-- A one-line label for a block record: "<name> — 1 day left" / "forever".
function Moderation.BlockLabel(record, now)
  if type(record) ~= "table" then
    return ""
  end
  local name = nil
  if type(record.displayName) == "string" and record.displayName ~= "" then
    name = record.displayName
  elseif type(record.battleTag) == "string" and record.battleTag ~= "" then
    name = record.battleTag
  else
    name = tostring(record.key or "?")
  end
  if type(record.expiresAt) ~= "number" then
    return name .. " — forever"
  end
  local left = record.expiresAt - (now or nowOf(nil))
  if left <= 0 then
    return name .. " — expiring"
  end
  if left >= 86400 then
    local days = math.ceil(left / 86400)
    return name .. " — " .. tostring(days) .. (days == 1 and " day left" or " days left")
  end
  if left >= 3600 then
    local hours = math.ceil(left / 3600)
    return name .. " — " .. tostring(hours) .. (hours == 1 and " hour left" or " hours left")
  end
  local minutes = math.max(1, math.ceil(left / 60))
  return name .. " — " .. tostring(minutes) .. (minutes == 1 and " minute left" or " minutes left")
end

-- ── Requests ────────────────────────────────────────────────────────────────
-- The optional Requests surface (default OFF). On: an incoming whisper from a
-- sender with no conversation record is held in the requests bucket instead
-- of opening a thread. Off: today's behaviour stands (every whisper opens /
-- lands in a normal thread, counts unread, alerts as usual).
function Moderation.RequestsEnabled(rt)
  local settings = settingsFor(rt)
  return type(settings) == "table" and settings.requestsTab == true
end

local function requestsBucket(rt, create)
  if type(rt) == "table" and type(rt.store) == "table" then
    if type(rt.store.requests) ~= "table" then
      if not create then
        return nil
      end
      rt.store.requests = {}
    end
    return rt.store.requests
  end
  local account = accountFor(rt)
  if account == nil then
    return nil
  end
  if type(account.requests) ~= "table" then
    if not create then
      return nil
    end
    account.requests = {}
  end
  return account.requests
end

function Moderation.Requests(rt)
  return requestsBucket(rt, false) or {}
end

function Moderation.FindRequest(rt, key)
  if type(key) ~= "string" then
    return nil
  end
  local bucket = requestsBucket(rt, false)
  if bucket == nil then
    return nil
  end
  local record = bucket[key]
  if type(record) ~= "table" then
    return nil
  end
  return record
end

function Moderation.RequestCount(rt)
  local count = 0
  local bucket = requestsBucket(rt, false)
  if bucket ~= nil then
    for _, record in pairs(bucket) do
      if type(record) == "table" then
        count = count + 1
      end
    end
  end
  return count
end

local REQUEST_METADATA_FIELDS = {
  "channel", "displayName", "contactDisplayName", "guid", "bnetAccountID",
  "battleTag", "gameAccountName", "className", "classTag", "raceName",
  "raceTag", "factionName",
}

local function metadataFromContact(contact)
  local metadata = {}
  if type(contact) ~= "table" then
    return metadata
  end
  for _, field in ipairs(REQUEST_METADATA_FIELDS) do
    if contact[field] ~= nil then
      metadata[field] = contact[field]
    end
  end
  return metadata
end

-- True when an incoming whisper must be held as a request: the Requests tab is
-- on, the sender has no conversation record yet (a stranger — a second line
-- from a held sender appends to the same held request), the key is a saved
-- one (an unresolved Battle.net id is session-only and stays a normal
-- ephemeral thread), it is not the player's own name, and no held "+ New"
-- draft already targets the key (that sender is already a contact in the
-- player's eyes).
function Moderation.ShouldHoldRequest(rt, conversationKey, payload, contact)
  if not Moderation.RequestsEnabled(rt) then
    return false
  end
  if type(rt) ~= "table" or type(rt.store) ~= "table" or type(conversationKey) ~= "string" then
    return false
  end
  if type(Identity) == "table" and type(Identity.IsEphemeralKey) == "function"
    and Identity.IsEphemeralKey(conversationKey) then
    return false
  end
  if type(W.Store) == "table" and type(W.Store.Find) == "function"
    and W.Store.Find(rt.store, conversationKey) ~= nil then
    return false
  end
  if type(rt.isDraftTarget) == "function" then
    local ok, targeted = pcall(rt.isDraftTarget, conversationKey)
    if ok and targeted == true then
      return false
    end
  end
  local mine = characterName(rt.localPlayerName)
  local theirs = type(payload) == "table" and characterName(payload.playerName) or ""
  if mine ~= "" and mine == theirs then
    return false
  end
  if type(contact) ~= "table" then
    return false
  end
  return true
end

local function recordHasMessageId(record, id)
  if type(record) ~= "table" or type(record.messages) ~= "table" or id == nil then
    return false
  end
  for _, message in ipairs(record.messages) do
    if type(message) == "table" and message.id == id then
      return true
    end
  end
  return false
end

-- Appends one held line to the request under `key` (creating the record on
-- the first line). Applies the store caps: the message cap trims the oldest
-- line, the message age drops old lines, an idle request (past
-- conversationMaxAge) is dropped, and the request count is capped at the
-- store's maxConversations (oldest request evicted first; the request being
-- appended is protected). Returns the held record.
function Moderation.HoldRequest(rt, key, contact, message)
  if type(rt) ~= "table" or type(rt.store) ~= "table" or type(key) ~= "string"
    or type(message) ~= "table" then
    return nil
  end
  local bucket = requestsBucket(rt, true)
  if bucket == nil then
    return nil
  end
  local config = type(rt.store.config) == "table" and rt.store.config or {}
  local now = nowOf(rt)
  local existing = bucket[key]
  local maxAge = tonumber(config.conversationMaxAge)
  if type(existing) == "table" and type(maxAge) == "number"
    and type(existing.lastActivityAt) == "number" and existing.lastActivityAt > 0
    and now - existing.lastActivityAt > maxAge then
    bucket[key] = nil
    existing = nil
  end
  local record = existing
  if type(record) ~= "table" then
    if type(W.Store) == "table" and type(W.Store.NewRecord) == "table"
      and type(W.Store.NewRecord.New) == "function" then
      record = W.Store.NewRecord.New(key, metadataFromContact(contact))
    else
      record = { messages = {} }
      for field, value in pairs(metadataFromContact(contact)) do
        record[field] = value
      end
    end
    record.messages = type(record.messages) == "table" and record.messages or {}
    record.request = true
    record.requestedAt = now
    record.unreadCount = 0
    bucket[key] = record
  end
  if recordHasMessageId(record, message.id) then
    Moderation.TrimRequests(rt, key)
    return record
  end
  table.insert(record.messages, message)
  if type(Retention) == "table" then
    if type(Retention.TrimMessages) == "function" then
      Retention.TrimMessages(record.messages, tonumber(config.maxMessagesPerConversation))
    end
    if type(Retention.ExpireMessages) == "function" then
      Retention.ExpireMessages(record.messages, tonumber(config.messageMaxAge), now)
    end
  end
  local sentAt = tonumber(message.sentAt) or now
  local speaker = message.playerName or (type(contact) == "table" and contact.displayName) or ""
  record.lastActivityAt = sentAt
  record.lastPreview = tostring(speaker) .. ": " .. tostring(message.text or "")
  record.lastIncomingAt = sentAt
  record.lastIncomingSender = message.playerName or (type(contact) == "table" and contact.displayName) or nil
  record.lastIncomingPreview = message.text
  record.lastIncomingLineID = message.lineID
  Moderation.TrimRequests(rt, key)
  return record
end

-- Expires idle requests, drops malformed entries and evicts the oldest
-- request while the count is over maxConversations (protectedKey is kept).
function Moderation.TrimRequests(rt, protectedKey)
  local bucket = requestsBucket(rt, false)
  if bucket == nil or type(rt) ~= "table" or type(rt.store) ~= "table" then
    return 0
  end
  local config = type(rt.store.config) == "table" and rt.store.config or {}
  local now = nowOf(rt)
  local maxAge = tonumber(config.conversationMaxAge)
  local removed = 0
  for key, record in pairs(bucket) do
    if type(record) ~= "table" then
      bucket[key] = nil
      removed = removed + 1
    elseif key ~= protectedKey and type(maxAge) == "number"
      and type(record.lastActivityAt) == "number" and record.lastActivityAt > 0
      and now - record.lastActivityAt > maxAge then
      bucket[key] = nil
      removed = removed + 1
    end
  end
  local cap = tonumber(config.maxConversations)
  if type(cap) == "number" and cap >= 1 then
    local count = 0
    for _ in pairs(bucket) do
      count = count + 1
    end
    while count > cap do
      local oldestKey, oldestAt = nil, math.huge
      for key, record in pairs(bucket) do
        if key ~= protectedKey and type(record) == "table" then
          local at = tonumber(record.lastActivityAt) or 0
          if at < oldestAt or (at == oldestAt and (oldestKey == nil or key < oldestKey)) then
            oldestAt, oldestKey = at, key
          end
        end
      end
      if oldestKey == nil then
        break
      end
      bucket[oldestKey] = nil
      removed = removed + 1
      count = count - 1
    end
  end
  return removed
end

function Moderation.ExpireRequests(rt)
  return Moderation.TrimRequests(rt, nil)
end

-- Accept: the sender becomes a normal contact. The held lines move into one
-- real conversation in order (chronological insert; ids deduped), the thread
-- is marked read, the Requests entry goes, and the window lands on the new
-- thread on the Whispers tab. Returns the conversation and the lines added,
-- or nil when no request is held under `key`.
function Moderation.AcceptRequest(rt, key)
  if type(rt) ~= "table" or type(rt.store) ~= "table" or type(key) ~= "string" then
    return nil
  end
  local bucket = requestsBucket(rt, false)
  local record = bucket ~= nil and bucket[key] or nil
  if type(record) ~= "table" then
    return nil
  end
  local Store = W.Store
  if type(Store) ~= "table" or type(Store.EnsureConversation) ~= "function" then
    return nil
  end
  local conversation = Store.Find(rt.store, key)
  if conversation == nil then
    conversation = Store.EnsureConversation(rt.store, key, metadataFromContact(record))
  end
  if type(conversation) ~= "table" then
    return nil
  end
  local before = #(conversation.messages or {})
  for _, message in ipairs(record.messages or {}) do
    if type(message) == "table" then
      Store.InsertIncomingChronological(rt.store, key, message, true)
    end
  end
  local after = Store.Find(rt.store, key)
  local added = (after ~= nil and type(after.messages) == "table" and #after.messages or before) - before
  bucket[key] = nil
  if type(Store.MarkRead) == "function" then
    Store.MarkRead(rt.store, key)
  end
  if type(rt.characterState) == "table" then
    rt.characterState.activeConversationKey = key
    rt.characterState.activeTab = "whispers"
  end
  if type(rt.scheduleRefresh) == "function" then
    rt.scheduleRefresh("moderation")
  end
  if type(rt.refreshWindow) == "function" then
    rt.refreshWindow()
  end
  return Store.Find(rt.store, key) or after, added
end

-- Delete: the held request and its lines go (no thread ever existed).
function Moderation.DeleteRequest(rt, key)
  if type(rt) ~= "table" or type(key) ~= "string" then
    return false
  end
  local bucket = requestsBucket(rt, false)
  if bucket == nil or type(bucket[key]) ~= "table" then
    return false
  end
  bucket[key] = nil
  if type(rt.characterState) == "table" and rt.characterState.activeConversationKey == key then
    rt.characterState.activeConversationKey = nil
  end
  if type(rt.scheduleRefresh) == "function" then
    rt.scheduleRefresh("moderation")
  end
  if type(rt.refreshWindow) == "function" then
    rt.refreshWindow()
  end
  return true
end

return Moderation
