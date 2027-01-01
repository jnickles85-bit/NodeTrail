-- MightiePack / Modules / Whispers / Moderation.lua
--
-- Whispers moderation (Dec 29 2026): the block list (a day / a week /
-- forever) and the channel keyword filter rules.
--
-- Storage (all account-wide, on MightiePackWhisperDB, nil-safe for old saves):
--   account.blocks              map: block key -> block record (below)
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
  if type(pkg.ClockNow) == "function" then return pkg.ClockNow() end
  local clock = rawget(_G, "time")
  if type(clock) == "function" then
    local ok, value = pcall(clock)
    if ok and type(value) == "number" then
      return value
    end
  end
  if type(os) == "table" and type(os.time) == "function" then
    local ok, value = pcall(os.time)
    if ok and type(value) == "number" then
      return value
    end
  end
  return 0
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

-- The sanitised keyword list, cached per settings table. SanitizeKeywords
-- re-lowers every rule, so ChannelRuleBlocks must not pay it per channel
-- line: the cache is written by SetKeywords (the one writer AddKeyword /
-- RemoveKeyword route through) and keyed on the settings table itself, so
-- a new settings table never serves another table's rules.
local keywordCache = { settings = nil, list = nil, lowered = nil }

local function lowerKeywords(list)
  local lowered = {}
  for index, keyword in ipairs(list or {}) do
    lowered[index] = lowerText(keyword)
  end
  return lowered
end

function Moderation.Keywords(rt)
  local settings = settingsFor(rt)
  if type(settings) ~= "table" then
    return {}
  end
  if keywordCache.settings == settings and type(keywordCache.list) == "table" then
    return keywordCache.list
  end
  local list = Moderation.SanitizeKeywords(settings.keywordFilters)
  keywordCache.settings = settings
  keywordCache.list = list
  keywordCache.lowered = lowerKeywords(list)
  return list
end

function Moderation.SetKeywords(list, rt)
  local settings = settingsFor(rt)
  if type(settings) ~= "table" then
    return nil
  end
  settings.keywordFilters = Moderation.SanitizeKeywords(list)
  keywordCache.settings = settings
  keywordCache.list = settings.keywordFilters
  keywordCache.lowered = lowerKeywords(settings.keywordFilters)
  notifyChanged()
  return settings.keywordFilters
end

-- Appends one rule (duplicates and blanks are no-ops through Sanitize).
function Moderation.AddKeyword(text, rt)
  local value = trimText(text)
  if value == nil then
    return Moderation.Keywords(rt)
  end
  -- Keywords() returns the live saved table (the cache IS
  -- settings.keywordFilters once SetKeywords has run): appending in place
  -- would write the raw, unsanitised value into saved state before
  -- SetKeywords rebuilds the list. Copy first, append to the copy.
  local current = Moderation.Keywords(rt)
  local list = {}
  for i, keyword in ipairs(current) do
    list[i] = keyword
  end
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
function Moderation.MatchKeyword(text, keywords, loweredKeywords)
  if type(text) ~= "string" or text == "" then
    return nil
  end
  local lowered = lowerText(text)
  if lowered == nil then
    return nil
  end
  local list = keywords or {}
  local preLowered = type(loweredKeywords) == "table" and loweredKeywords
    or (list == keywordCache.list and keywordCache.lowered or nil)
  for index, keyword in ipairs(list) do
    local loweredKeyword = preLowered ~= nil and preLowered[index] or lowerText(keyword)
    if loweredKeyword ~= nil and string.find(lowered, loweredKeyword, 1, true) then
      return keyword
    end
  end
  return nil
end

-- ── Fight / PvP stand-down ──────────────────────────────────────────────────
-- True when the keyword filter must stand down: a boss encounter, combat or
-- a PvP instance is active. The sources, in order: the injectable
-- rt.isFightOrPvP seam (headless specs); else the client's own reads —
-- IsEncounterInProgress, then UnitAffectingCombat("player"),
-- InCombatLockdown, and IsInInstance (stand down only for the "pvp" and
-- "arena" instance types — a PvP realm outside any instance is not a
-- fight). FAIL OPEN: a throw or no readable API at all answers true
-- (stand down), so a channel line is never suppressed on an unknown state.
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
  local instance = rawget(_G, "IsInInstance")
  if type(instance) == "function" then
    known = true
    local ok, inside, instanceType = pcall(instance)
    if not ok then
      return true
    end
    if inside and (instanceType == "pvp" or instanceType == "arena") then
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
  return Moderation.MatchKeyword(text, keywords, keywordCache.lowered)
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
-- Throttled to one full scan per PRUNE_BUCKET_SECONDS of runtime clock:
-- IsBlocked runs up to 4x per whisper, and the scan is O(blocks). The
-- throttle never lets an expired block act past its lapse — IsBlocked
-- checks the one record it is asked about directly (below), so the first
-- read after an expiry answers nil even inside a throttle window; only
-- the bulk cleanup of other entries waits for the next bucket.
Moderation.PRUNE_BUCKET_SECONDS = 30
local fallbackPruneBucket = nil

function Moderation.PruneBlocks(rt)
  local blocks = blocksBucket(rt, false)
  if blocks == nil then
    return false
  end
  local now = nowOf(rt)
  local bucket = math.floor(now / Moderation.PRUNE_BUCKET_SECONDS)
  if type(rt) == "table" then
    if bucket == rt.moderationPruneBucket then
      return false
    end
    rt.moderationPruneBucket = bucket
  else
    if bucket == fallbackPruneBucket then
      return false
    end
    fallbackPruneBucket = bucket
  end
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

-- A record whose time has run out. PruneBlocks sweeps on a 30 s bucket, so
-- a reader that walks the bucket directly must skip lapsed records itself:
-- inside the window between a record's expiry and the next sweep the record
-- is still in the bucket, but it must never answer live.
local function isLapsed(record, now)
  return type(record.expiresAt) == "number" and now >= record.expiresAt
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
  -- Per-record expiry: PruneBlocks is throttled, so an expired entry can
  -- still sit in the bucket inside a throttle window — it must never
  -- answer live on the first read after its lapse.
  if type(record.expiresAt) == "number" and nowOf(rt) >= record.expiresAt then
    blocks[blockKey] = nil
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
  notifyChanged()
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
  notifyChanged()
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
  local now = nowOf(rt)
  for _, record in pairs(blocks) do
    if type(record) == "table" and record.characterName == canonical
      and not isLapsed(record, now) then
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
  local now = nowOf(rt)
  for _, record in pairs(blocks) do
    if type(record) == "table" and not isLapsed(record, now) then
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
  local name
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

return Moderation
