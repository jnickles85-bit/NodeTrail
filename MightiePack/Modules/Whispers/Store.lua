-- MightiePack / Modules / Whispers / Store.lua
--
-- The whisper history store (spec §8). Ported from WhisperMessenger v2.2.5
-- Model/ConversationStore.lua and the four behaviours it is built from:
-- NewRecord, MessageMetadata, ChronologicalInsert and StoreRetention. The
-- spec asks that the four stay separate behaviours rather than one merged
-- write path, so each keeps its own named sub-table here (the TOC load order
-- gives Whispers one Store.lua):
--
--   Store.NewRecord            the shape of a fresh conversation record
--   Store.MessageMetadata      how a line updates its conversation + compaction
--   Store.StoreRetention       age/count limits, capacity eviction, removal
--   Store.ChronologicalInsert  inserting a line at its real time
--
-- A store state is `Store.New(config, nowFn)`:
--   state.conversations   the SAVED table — aliased onto
--                         MightiePackWhisperDB.conversations by Core, never a
--                         copy (a copy silently forks history)
--   state.transient       session-only conversations: the unresolved Battle.net
--                         threads of A2. Never saved; a `bnet::<number>` key
--                         must never reach SavedVariables.
--   state.config          maxMessagesPerConversation / maxConversations /
--                         messageMaxAge / conversationMaxAge
--   state.now             injectable time()
--   state.messageRetentionAt  per-conversation earliest-expiry boundary cache
--
-- A4: no queued state anywhere. Pinned conversations are the only retention
-- exemption (age expiry and capacity eviction — the pinned message safety
-- cap still applies; see StoreRetention.PINNED_MAX_MESSAGES).
-- A7: every append path ignores a message whose id already exists in that
-- conversation (a self-whisper echo pair never double-inserts).

local _, pkg = ...
pkg = pkg or {}
local W = pkg.Whispers or {}
pkg.Whispers = W

local Retention = W.Retention
local Identity = W.Identity
local TextLimits = W.TextLimits

local Store = {}
W.Store = Store

-- ── State helpers ───────────────────────────────────────────────────────────
function Store.New(config, nowFn)
  return {
    config = type(config) == "table" and config or {},
    conversations = {},
    transient = {},
    -- Card 4: the group/channel thread bucket (cap maxThreads), separate
    -- from the whisper conversations bucket (cap maxConversations).
    threads = {},
    now = nowFn,
    messageRetentionAt = {},
  }
end

local function isThreadKey(key)
  return Identity ~= nil and type(Identity.IsThreadKey) == "function" and Identity.IsThreadKey(key) == true
end

local function isEphemeralKey(key)
  return Identity ~= nil and type(Identity.IsEphemeralKey) == "function" and Identity.IsEphemeralKey(key) == true
end

-- The bucket a key lives in: the saved table, or the session-only one for the
-- A2 unresolved Battle.net keys. Card 4: group:: / channel:: keys route to
-- the saved `threads` bucket (its own cap, bucket-scoped eviction).
local function bucketFor(state, key)
  if isThreadKey(key) then
    if type(state.threads) ~= "table" then
      state.threads = {}
    end
    return state.threads
  end
  if isEphemeralKey(key) then
    if type(state.transient) ~= "table" then
      state.transient = {}
    end
    return state.transient
  end
  if type(state.conversations) ~= "table" then
    state.conversations = {}
  end
  return state.conversations
end
Store.Bucket = bucketFor
Store.IsThreadKey = isThreadKey

-- A conversation record the store can read and write: a table carrying a
-- messages table. A hand-edited or truncated saved record (a bare string, or
-- a table with no messages table) is not one — it raises inside the retention
-- sweep and on any append — so every reader checks this first.
function Store.IsUsableConversation(conversation)
  return type(conversation) == "table" and type(conversation.messages) == "table"
end

-- A message entry the store can read and write: a table whose sentAt is a
-- number. A hand-edited or truncated saved conversation can hold a non-table
-- entry ("garbage", 42) inside its messages array — the record passes
-- IsUsableConversation, then the entry raises in the retention sweeps and on
-- append (W-01). A table entry whose sentAt is not a number ({},
-- "yesterday", true) raises inside Retention.IsExpired at Enable (Ruth's N1).
-- Every entry reader checks IsUsableMessage, and Store.SanitizeMessages moves
-- both kinds of bad entry aside under the _corrupt convention.
function Store.IsUsableMessage(entry)
  return type(entry) == "table" and type(entry.sentAt) == "number"
end

-- Removes every unusable entry from conversation.messages in place (the
-- usable entries keep their order) and returns the bad entries as an array,
-- or nil when every entry is usable. The bad entries are never dropped by the
-- store: the caller quarantines them under the _corrupt convention.
function Store.SanitizeMessages(conversation)
  if type(conversation) ~= "table" or type(conversation.messages) ~= "table" then
    return nil
  end
  local messages = conversation.messages
  local total = #messages
  local kept, bad = {}, nil
  for index = 1, total do
    local entry = messages[index]
    if Store.IsUsableMessage(entry) then
      kept[#kept + 1] = entry
    else
      bad = bad or {}
      bad[#bad + 1] = entry
    end
  end
  if bad == nil then
    return nil
  end
  for index = 1, #kept do
    messages[index] = kept[index]
  end
  for index = #kept + 1, total do
    messages[index] = nil
  end
  return bad
end

-- A bad message entry met at run time (a record that reached the store
-- without the Enable sweep) is quarantined the same way a malformed record
-- is: state.onCorruptMessages(key, entries) collects it (Core wires that to
-- account._corrupt.messageEntries), otherwise it is kept under
-- state.corruptMessageEntries. Returns true when entries were removed.
local function quarantineBadMessages(state, key, conversation)
  local bad = Store.SanitizeMessages(conversation)
  if bad == nil then
    return false
  end
  if type(state) == "table" and type(state.onCorruptMessages) == "function" then
    state.onCorruptMessages(key, bad)
    return true
  end
  if type(state) == "table" then
    state.corruptMessageEntries = type(state.corruptMessageEntries) == "table" and state.corruptMessageEntries or {}
    local collected = state.corruptMessageEntries[key]
    if type(collected) ~= "table" then
      collected = {}
      state.corruptMessageEntries[key] = collected
    end
    for _, entry in ipairs(bad) do
      collected[#collected + 1] = entry
    end
  end
  return true
end
Store.QuarantineBadMessages = quarantineBadMessages

function Store.Find(state, key)
  if type(state) ~= "table" or key == nil then
    return nil
  end
  return bucketFor(state, key)[key]
end

-- Visits every conversation: saved, then the thread bucket (Card 4), then
-- the session-only ones.
function Store.ForEachConversation(state, fn)
  if type(state) ~= "table" or type(fn) ~= "function" then
    return
  end
  for key, conversation in pairs(state.conversations or {}) do
    fn(key, conversation)
  end
  for key, conversation in pairs(state.threads or {}) do
    fn(key, conversation)
  end
  for key, conversation in pairs(state.transient or {}) do
    fn(key, conversation)
  end
end

-- ── NewRecord ───────────────────────────────────────────────────────────────
local NewRecord = {}
Store.NewRecord = NewRecord

local CONVERSATION_METADATA_FIELDS = {
  "channel", "displayName", "contactDisplayName", "guid", "bnetAccountID",
  "battleTag", "gameAccountName", "className", "classTag", "raceName",
  "raceTag", "factionName", "conversationID", "lastActivityAt",
  -- Card 4 thread metadata: family mirrors the key prefix (prefix is
  -- authoritative), plus the identity the read-only rule compares against.
  "family", "title", "guildName", "channelBaseName", "groupToken",
}

local function newConversation(key)
  return {
    messages = {},
    unreadCount = 0,
    unreadActivityCount = 0,
    lastPreview = nil,
    lastActivityAt = 0,
    lastActivityLineID = nil,
    lastIncomingSender = nil,
    lastIncomingPreview = nil,
    lastIncomingAt = nil,
    lastIncomingLineID = nil,
    guid = nil,
    bnetAccountID = nil,
    battleTag = nil,
    gameAccountName = nil,
    className = nil,
    classTag = nil,
    raceName = nil,
    raceTag = nil,
    factionName = nil,
    conversationKey = key,
  }
end

-- A fresh conversation record carrying metadata's known fields. It is not
-- stored: the caller stores it. Only the listed fields may be seeded.
function NewRecord.New(key, metadata)
  local conversation = newConversation(key)
  if Identity ~= nil and type(Identity.FamilyOfKey) == "function" then
    local family = Identity.FamilyOfKey(key)
    if family ~= "whisper" then
      conversation.family = family
    end
  end
  if type(metadata) == "table" then
    for _, field in ipairs(CONVERSATION_METADATA_FIELDS) do
      if metadata[field] ~= nil then
        conversation[field] = metadata[field]
      end
    end
  end
  return conversation
end

-- ── MessageMetadata ─────────────────────────────────────────────────────────
local MessageMetadata = {}
Store.MessageMetadata = MessageMetadata

local WHISPER_CHANNELS = { WOW = true, BN = true }

function MessageMetadata.IsIncomingUser(message)
  return type(message) == "table" and message.kind == "user" and message.direction == "in"
end

function MessageMetadata.IsOutgoingUser(message)
  return type(message) == "table" and message.kind == "user" and message.direction == "out"
end

-- A character's line kept in its Battle.net friend's chat keeps what marks it
-- as the character's, and leaves the chat's identity alone so replies still
-- go out over Battle.net.
local function isCharacterLineInBnetChat(conversation, message)
  return conversation ~= nil and conversation.channel == "BN" and message.channel == "WOW"
end

-- Bundle A-1: the character details a character line brings into the person's
-- Battle.net thread — class, race, faction — plus the character's name so a
-- side-channel message from that character resolves to the one thread. The
-- Battle.net identity (displayName, channel, battleTag, bnetAccountID,
-- gameAccountName) is never overwritten by a character line.
local function applyCharacterDetails(conversation, message)
  conversation.className = message.className or conversation.className
  conversation.classTag = message.classTag or conversation.classTag
  conversation.raceName = message.raceName or conversation.raceName
  conversation.raceTag = message.raceTag or conversation.raceTag
  conversation.factionName = message.factionName or conversation.factionName
  if conversation.guid == nil and message.guid ~= nil then
    conversation.guid = message.guid
  end
  if type(message.playerName) == "string" and message.playerName ~= "" and Identity ~= nil
    and type(Identity.NormalizeName) == "function" then
    local ok, canonical = pcall(Identity.NormalizeName, message.playerName)
    if ok and type(canonical) == "string" and canonical ~= "" then
      conversation.characterNames = type(conversation.characterNames) == "table" and conversation.characterNames or {}
      conversation.characterNames[canonical] = true
    end
  end
end

-- Bundle A-1: a linked character line (channel WOW carrying the friend's
-- BattleTag, marked by the ingest as a client-linked character whisper)
-- landing in a record that is not yet the person's Battle.net thread gives
-- that record the account's identity — the thread is the person's, the line
-- keeps the character's own name and class.
local function adoptLinkedBattleNetIdentity(conversation, message)
  if message.channel ~= "WOW" or message.linkedBattleNet ~= true then
    return false
  end
  if type(message.battleTag) ~= "string" or message.battleTag == "" then
    return false
  end
  if conversation.battleTag ~= nil or conversation.channel == "BN" then
    return false
  end
  conversation.channel = "BN"
  conversation.displayName = message.battleTag
  conversation.battleTag = message.battleTag
  conversation.bnetAccountID = message.bnetAccountID or conversation.bnetAccountID
  conversation.gameAccountName = message.gameAccountName or conversation.gameAccountName
  return true
end

-- Drops what the conversation already holds and nothing reads off the line
-- (spec §8.2). Never compacts a line with `delivery` — a resend needs its
-- fields.
function MessageMetadata.Compact(message, conversation)
  message.eventName = nil
  message.className = nil
  message.raceName = nil
  message.raceTag = nil
  message.factionName = nil
  -- Bundle A-1: the ingest's "this line came from a client-linked character"
  -- marker is never saved — the conversation's channel is the record of it.
  message.linkedBattleNet = nil
  if message.isCensored ~= true then
    message.isCensored = nil
  end
  -- Card 4 thread lines: keep the speaker identity the transcript paints
  -- (playerName, classTag, channel, mention, lineID, text, sentAt); drop
  -- person-only fields a thread line may have picked up.
  if isThreadKey(message.conversationKey)
    or (conversation ~= nil and conversation.family == "group")
    or (conversation ~= nil and conversation.family == "channel") then
    message.guid = nil
    message.bnetAccountID = nil
    message.battleTag = nil
    message.gameAccountName = nil
    message.senderName = nil
    message.senderClassTag = nil
    return
  end
  if not WHISPER_CHANNELS[message.channel] or message.delivery ~= nil then
    return
  end
  message.guid = nil
  message.bnetAccountID = nil
  message.battleTag = nil
  message.gameAccountName = nil
  if isCharacterLineInBnetChat(conversation, message) then
    return
  end
  if message.direction == "out" then
    -- The recipient and channel are the conversation's; a sent line shows
    -- only the character that sent it (senderName / senderClassTag).
    message.playerName = nil
    message.classTag = nil
    message.channel = nil
  elseif message.channel == "WOW" and conversation ~= nil and message.classTag == conversation.classTag then
    message.classTag = nil
  end
end

-- A character conversation whose class changes (the name now belongs to a new
-- character) first gives the old class to the lines that left it off.
local function keepEarlierClass(conversation, newClassTag)
  local oldClassTag = conversation.classTag
  if conversation.channel ~= "WOW" or oldClassTag == nil or newClassTag == nil or newClassTag == oldClassTag then
    return
  end
  for _, line in ipairs(conversation.messages or {}) do
    if type(line) == "table" and line.direction == "in" and line.kind == "user" and line.classTag == nil then
      line.classTag = oldClassTag
    end
  end
end

-- Only real chat is activity. A status line leaves list order and the
-- retention clock on the last real message, except in a dialog with no
-- activity yet, which must still age out.
function MessageMetadata.MovesActivity(conversation, message)
  return message.kind ~= "system" or (tonumber(conversation.lastActivityAt) or 0) == 0
end

function MessageMetadata.ApplyMoves(conversation, message, movesPreview, movesActivity)
  if movesPreview then
    conversation.lastPreview = message.text
  end
  if movesActivity then
    conversation.lastActivityAt = message.sentAt
    conversation.lastActivityLineID = message.lineID
  end
end

function MessageMetadata.ApplyActivity(conversation, message)
  MessageMetadata.ApplyMoves(conversation, message, true, MessageMetadata.MovesActivity(conversation, message))
end

function MessageMetadata.ApplyIncoming(conversation, message)
  conversation.lastIncomingSender = message.playerName or conversation.lastIncomingSender
  conversation.lastIncomingPreview = message.text
  conversation.lastIncomingAt = message.sentAt
  conversation.lastIncomingLineID = message.lineID
end

function MessageMetadata.ApplyContact(state, key, conversation, message)
  -- Card 4: a thread is not a person — a guild line must never rename the
  -- thread to its last speaker or give it the speaker's class.
  if isThreadKey(key) or (conversation ~= nil
    and (conversation.family == "group" or conversation.family == "channel")) then
    return
  end
  if isCharacterLineInBnetChat(conversation, message) then
    applyCharacterDetails(conversation, message)
    return
  end
  if adoptLinkedBattleNetIdentity(conversation, message) then
    applyCharacterDetails(conversation, message)
    return
  end
  local oldGuid = conversation.guid
  conversation.displayName = message.playerName or conversation.displayName
  conversation.guid = message.guid or conversation.guid
  conversation.className = message.className or conversation.className
  keepEarlierClass(conversation, message.classTag)
  conversation.classTag = message.classTag or conversation.classTag
  conversation.raceName = message.raceName or conversation.raceName
  conversation.raceTag = message.raceTag or conversation.raceTag
  conversation.factionName = message.factionName or conversation.factionName
  conversation.channel = message.channel or conversation.channel or "WOW"
  conversation.bnetAccountID = message.bnetAccountID or conversation.bnetAccountID
  conversation.battleTag = message.battleTag or conversation.battleTag
  conversation.gameAccountName = message.gameAccountName or conversation.gameAccountName
  if oldGuid ~= nil and conversation.guid ~= oldGuid and type(state.onConversationGUIDChanged) == "function" then
    state.onConversationGUIDChanged(key, oldGuid, conversation.guid)
  end
end

function MessageMetadata.Apply(state, key, conversation, message)
  MessageMetadata.ApplyActivity(conversation, message)
  if MessageMetadata.IsIncomingUser(message) then
    MessageMetadata.ApplyIncoming(conversation, message)
  end
  MessageMetadata.ApplyContact(state, key, conversation, message)
end

-- Greater sentAt, or equal and lineID >= latest (nil lineID either side =>
-- latest).
function MessageMetadata.IsLatest(message, latestAt, latestLineID)
  local sentAt = tonumber(message.sentAt) or 0
  local latestSentAt = tonumber(latestAt) or 0
  if sentAt ~= latestSentAt then
    return sentAt > latestSentAt
  end
  local lineID = tonumber(message.lineID)
  local latestLineIDNumber = tonumber(latestLineID)
  return lineID == nil or latestLineIDNumber == nil or lineID >= latestLineIDNumber
end

-- What a line that is not simply appended moves, as (movesPreview,
-- movesActivity). The preview shows the newest line of any kind; activity
-- follows the newest real line wherever it sits in the transcript.
function MessageMetadata.Moves(conversation, message, isNewestLine)
  local newerThanActivity = MessageMetadata.IsLatest(message, conversation.lastActivityAt, conversation.lastActivityLineID)
  local movesActivity = MessageMetadata.MovesActivity(conversation, message) and newerThanActivity
  return isNewestLine and newerThanActivity, movesActivity
end

-- ── StoreRetention ──────────────────────────────────────────────────────────
local StoreRetention = {}
Store.StoreRetention = StoreRetention

StoreRetention.REASON_CAPACITY = "capacity"
StoreRetention.REASON_EXPLICIT = "explicit"
StoreRetention.REASON_RETENTION = "retention"
StoreRetention.SWEEP_INTERVAL = 60
-- Fail-safe ceiling on the eviction passes one append may run (the bucket-
-- mismatch loop hardening): bad data can never freeze the client again.
StoreRetention.MAX_EVICT_PASSES = 200
-- M-04d: pinned conversations are exempt from age expiry and eviction, but
-- not from unbounded growth — a generous safety cap trims the oldest lines
-- past this many messages. Overridable per store via
-- state.config.pinnedMaxMessages.
StoreRetention.PINNED_MAX_MESSAGES = 2000
-- M-04b: absolute fail-safe on how many records one Apply pass may remove.
-- The collect+sort pass removes at most the computed excess, so this only
-- binds a corrupt state whose excess cannot be trusted; it is far above any
-- plausible store (a 500-conversation store over the 100 cap evicts 400).
StoreRetention.MAX_APPLY_EVICTIONS = 10000

-- The bucket a key ACTUALLY sits in, not only the one bucketFor routes it to.
-- A misplaced key (a group:: / channel:: thread key saved in `conversations`,
-- a whisper key saved in `threads`, an ephemeral unresolved::bn: key saved in
-- either) is counted by the bucket that holds it while bucketFor sends Remove
-- to the other one — so Remove deleted nothing while EvictOldest still
-- reported the key, and the caller's `while evicted ~= nil` spun forever (the
-- eviction bucket-mismatch loop). The routed bucket is checked first so a key
-- present in two buckets loses the copy the store reads first.
local function locateKeyBucket(state, key)
  if type(state) ~= "table" or key == nil then
    return nil
  end
  local preferred = bucketFor(state, key)
  if type(preferred) == "table" and preferred[key] ~= nil then
    return preferred
  end
  for _, name in ipairs({ "conversations", "threads", "transient" }) do
    local bucket = state[name]
    if type(bucket) == "table" and bucket ~= preferred and bucket[key] ~= nil then
      return bucket
    end
  end
  return nil
end

function StoreRetention.Remove(state, key, reason)
  local bucket = locateKeyBucket(state, key)
  if bucket == nil then
    return nil
  end
  local conversation = bucket[key]
  if state.messageRetentionAt then
    state.messageRetentionAt[key] = nil
  end
  bucket[key] = nil
  if type(state.onConversationRemoved) == "function" then
    state.onConversationRemoved(key, conversation, reason)
  end
  return conversation
end

-- Pinning is the only retention exemption (A4: no queued exemption): a
-- pinned conversation is exempt from age expiry and capacity eviction,
-- but NOT from the pinned message safety cap — pinning is not "keep
-- forever" for lines (#486 note 4).
local function isRetained(conversation)
  return conversation.pinned == true
end
StoreRetention.IsRetained = isRetained

function StoreRetention.IsExpired(state, conversation, lastActivityAt, now)
  return Retention.IsExpired(lastActivityAt, state.config.conversationMaxAge, now) and not isRetained(conversation)
end

-- A conversation that never held anything takes no place at the limit, so it
-- is never evicted either. A malformed record (not a table, or no messages
-- table) has nothing to read and counts as unused.
local function isUnused(conversation)
  if type(conversation) ~= "table" then
    return true
  end
  local messages = conversation.messages
  return (type(messages) ~= "table" or #messages == 0) and (tonumber(conversation.lastActivityAt) or 0) == 0
end

-- The capacity cap for a bucket: maxThreads for the thread bucket,
-- maxConversations for every other bucket (the saved whisper bucket and the
-- session-only transient bucket, exactly as EvictOldest always read them).
local function capForBucket(state, bucket)
  if bucket == state.threads then
    return state.config and state.config.maxThreads
  end
  return state.config and state.config.maxConversations
end

-- The message-count cap for a conversation: the generous pinned safety cap
-- (state.config.pinnedMaxMessages, else StoreRetention.PINNED_MAX_MESSAGES)
-- for pinned conversations, maxMessagesPerConversation otherwise.
local function messageCapFor(state, conversation)
  if type(conversation) == "table" and conversation.pinned then
    local configured = state.config and state.config.pinnedMaxMessages
    if type(configured) == "number" and configured >= 1 then
      return configured
    end
    return StoreRetention.PINNED_MAX_MESSAGES
  end
  return state.config and state.config.maxMessagesPerConversation
end

-- The message trim every retention path runs (AfterAppend / Apply /
-- ExpireAll), with one addition (#486 note 4): the FIRST time a pinned
-- conversation is actually trimmed by the safety cap in a session, print
-- one line saying so. Pinning reads as keep-forever; a silent trim is the
-- surprise the Options text now warns about. Once per state (session),
-- however many pinned chats trim afterwards.
local function trimMessagesWithNotice(state, conversation)
  local cap = messageCapFor(state, conversation)
  local before = type(conversation) == "table" and type(conversation.messages) == "table"
    and #conversation.messages or 0
  Retention.TrimMessages(type(conversation) == "table" and conversation.messages or nil, cap)
  local after = type(conversation) == "table" and type(conversation.messages) == "table"
    and #conversation.messages or 0
  if after < before and type(conversation) == "table" then
    local curUnread = tonumber(conversation.unreadCount) or 0
    if curUnread > 0 then
      local recounted = Store.CountUnansweredIncoming(conversation)
        + (tonumber(conversation.unreadActivityCount) or 0)
      if recounted < curUnread then
        conversation.unreadCount = recounted
      end
    end
  end
  if type(conversation) == "table" and conversation.pinned and type(state) == "table"
    and not state._pinnedTrimNoted and after < before then
    state._pinnedTrimNoted = true
    if type(pkg) == "table" and type(pkg.Print) == "function" then
      pkg.Print("A pinned chat passed " .. tostring(cap)
        .. " lines and was trimmed to the newest " .. tostring(cap)
        .. " — pinning exempts a chat from expiry and eviction, not from the safety cap.")
    end
  end
end

-- Removes the least recently active non-retained conversation while over
-- capacity. isNew: protectedKey was just created for a line, so it counts
-- while unused. Returns the removed key, or nil when nothing was evicted.
-- Card 4: eviction is bucket-scoped — `maxConversations` (100) caps the
-- whisper bucket, `maxThreads` (50) caps `state.threads`, and a bucket
-- never evicts from another. With a protectedKey only its bucket is
-- considered; without one (Apply / Unpin) every over-cap bucket is drained
-- in one pass.
function StoreRetention.EvictOldest(state, protectedKey, isNew)
  local function evictFrom(bucket)
    local cap = capForBucket(state, bucket)
    if type(cap) ~= "number" or cap < 1 then
      return nil
    end
    local count = 0
    for key, conversation in pairs(bucket or {}) do
      if (isNew and key == protectedKey) or not isUnused(conversation) then
        count = count + 1
      end
    end
    if count <= cap then
      return nil
    end
    local oldestKey = nil
    local oldestTime = math.huge
    for key, conversation in pairs(bucket or {}) do
      if key ~= protectedKey and not isUnused(conversation) and not isRetained(conversation) then
        local activity = tonumber(conversation.lastActivityAt) or 0
        if activity < oldestTime or (activity == oldestTime and (oldestKey == nil or key < oldestKey)) then
          oldestTime = activity
          oldestKey = key
        end
      end
    end
    if oldestKey then
      -- Report the key only when Remove actually deleted something; a key
      -- nothing removed must never be handed back to the caller's while loop.
      local removed = StoreRetention.Remove(state, oldestKey, StoreRetention.REASON_CAPACITY)
      if removed ~= nil then
        return oldestKey
      end
    end
    return nil
  end
  if protectedKey ~= nil then
    return evictFrom(bucketFor(state, protectedKey))
  end
  local first = evictFrom(state.threads)
  local second = evictFrom(state.conversations)
  return first or second
end

-- M-04b: the one-pass form of the EvictOldest drain for a full Apply pass.
-- One collect + one sort (O(N log N)) per bucket instead of re-counting and
-- re-scanning the bucket once per evicted record (O(N^2)). The per-bucket
-- math is EvictOldest's exactly: the count is the non-unused records
-- (retained and protected records still count toward the cap), candidates
-- are the non-unused, non-retained, non-protected records ordered by
-- oldest lastActivityAt (tie: lower key), and at most the excess over the
-- cap is removed — bounded by StoreRetention.MAX_APPLY_EVICTIONS as a
-- fail-safe. The SCOPE differs from EvictOldest, and the difference is
-- Apply's, not this function's (#486 note 2): EvictOldest with a
-- protectedKey considers only that key's bucket, while Apply runs this
-- over BOTH buckets with the protectedKey set — the protected key is
-- skipped as a candidate in its own bucket, and the other bucket still
-- drains. Returns the removed keys in eviction order.
local function evictBucketOverCap(state, bucket, protectedKey)
  local evicted = {}
  local cap = capForBucket(state, bucket)
  if type(cap) ~= "number" or cap < 1 or type(bucket) ~= "table" then
    return evicted
  end
  local count = 0
  local candidates = {}
  for key, conversation in pairs(bucket) do
    if not isUnused(conversation) then
      count = count + 1
    end
    if key ~= protectedKey and not isUnused(conversation) and not isRetained(conversation) then
      candidates[#candidates + 1] = {
        key = key,
        activity = tonumber(conversation.lastActivityAt) or 0,
      }
    end
  end
  local excess = count - cap
  if excess <= 0 then
    return evicted
  end
  table.sort(candidates, function(left, right)
    if left.activity ~= right.activity then
      return left.activity < right.activity
    end
    return left.key < right.key
  end)
  local budget = math.min(excess, StoreRetention.MAX_APPLY_EVICTIONS)
  for index = 1, math.min(budget, #candidates) do
    local removed = StoreRetention.Remove(state, candidates[index].key, StoreRetention.REASON_CAPACITY)
    if removed == nil then
      break
    end
    evicted[#evicted + 1] = candidates[index].key
  end
  return evicted
end

local function earlierBoundary(current, timestamp, maxAge)
  if type(timestamp) ~= "number" or timestamp == 0 or type(maxAge) ~= "number" then
    return current
  end
  local candidate = timestamp + maxAge
  if current == nil or candidate < current then
    return candidate
  end
  return current
end

local function findMessageRetentionBoundary(conversation, maxAge)
  local boundary
  for _, message in ipairs(conversation.messages or {}) do
    if type(message) == "table" then
      boundary = earlierBoundary(boundary, message.sentAt, maxAge)
    end
  end
  return boundary or math.huge
end

local function expireConversationMessages(state, key, conversation, now, force)
  state.messageRetentionAt = type(state.messageRetentionAt) == "table" and state.messageRetentionAt or {}
  if conversation.pinned then
    state.messageRetentionAt[key] = nil
    return
  end
  local boundary = state.messageRetentionAt[key]
  if boundary == nil then
    boundary = findMessageRetentionBoundary(conversation, state.config.messageMaxAge)
  end
  if force or type(now) ~= "number" or now > boundary then
    Retention.ExpireMessages(conversation.messages, state.config.messageMaxAge, now)
    boundary = findMessageRetentionBoundary(conversation, state.config.messageMaxAge)
  end
  state.messageRetentionAt[key] = boundary
end

-- Runs after every append to conversation `key`.
function StoreRetention.AfterAppend(state, key, conversation, message)
  local now = type(state.now) == "function" and state.now() or message.sentAt
  -- Pinned conversations are exempt from age expiry and eviction, but the
  -- message-count trim still applies: the generous pinned safety cap
  -- (M-04d) instead of maxMessagesPerConversation.
  trimMessagesWithNotice(state, conversation)

  state.messageRetentionAt = type(state.messageRetentionAt) == "table" and state.messageRetentionAt or {}
  local trackedBoundary = state.messageRetentionAt[key]
  if not conversation.pinned and trackedBoundary ~= nil then
    state.messageRetentionAt[key] = earlierBoundary(trackedBoundary, message.sentAt, state.config.messageMaxAge)
  end

  -- The cross-conversation sweep is throttled (60s); Apply / ExpireAll do the
  -- full pass on load / window open / status tick.
  local lastSweepAt = state.lastRetentionSweepAt
  if lastSweepAt ~= nil and type(now) == "number" and now >= lastSweepAt and now - lastSweepAt < StoreRetention.SWEEP_INTERVAL then
    expireConversationMessages(state, key, conversation, now, false)
    return
  end
  state.lastRetentionSweepAt = now

  local expired = {}
  Store.ForEachConversation(state, function(conversationKey, candidate)
    -- A malformed record is quarantined at Enable and replaced on append;
    -- the cross-conversation sweep skips one instead of raising.
    if not Store.IsUsableConversation(candidate) then
      return
    end
    -- A non-table message entry is quarantined aside too, never raised on (W-01).
    quarantineBadMessages(state, conversationKey, candidate)
    if conversationKey ~= key and StoreRetention.IsExpired(state, candidate, candidate.lastActivityAt, now) then
      expired[#expired + 1] = conversationKey
    else
      expireConversationMessages(state, conversationKey, candidate, now, false)
    end
  end)
  for _, conversationKey in ipairs(expired) do
    StoreRetention.Remove(state, conversationKey, StoreRetention.REASON_RETENTION)
  end

  -- Bounded: EvictOldest returns nil unless Remove deleted something, so a
  -- well-formed store drains in one pass per evicted record; the 200-pass cap
  -- is the fail-safe for a state that cannot be evicted (stop quietly, never
  -- raise, never spin).
  local passes = 0
  while passes < StoreRetention.MAX_EVICT_PASSES do
    local evicted = StoreRetention.EvictOldest(state, key)
    if evicted == nil then
      break
    end
    passes = passes + 1
  end
end

-- Full pass (load, window open, status tick). Returns the removed keys.
function StoreRetention.Apply(state, now, protectedKey)
  state.conversations = type(state.conversations) == "table" and state.conversations or {}
  state.threads = type(state.threads) == "table" and state.threads or {}
  state.messageRetentionAt = {}
  local removed = {}
  local expired = {}
  Store.ForEachConversation(state, function(key, conversation)
    -- A malformed record is quarantined at Enable (Core's SeedAccountStore
    -- sweep); a sweep over one never raises.
    if not Store.IsUsableConversation(conversation) then
      return
    end
    -- A non-table message entry is quarantined aside before the limits read it (W-01).
    quarantineBadMessages(state, key, conversation)
    if StoreRetention.IsExpired(state, conversation, conversation.lastActivityAt, now) then
      expired[#expired + 1] = key
    else
      trimMessagesWithNotice(state, conversation)
      expireConversationMessages(state, key, conversation, now, true)
    end
  end)
  for _, key in ipairs(expired) do
    StoreRetention.Remove(state, key, StoreRetention.REASON_RETENTION)
    removed[key] = true
  end
  -- M-04b: one collect + one sort per bucket (threads first, then
  -- conversations — the order EvictOldest's drain used), never the
  -- while-EvictOldest re-scan loop.
  for _, bucket in ipairs({ state.threads, state.conversations }) do
    for _, key in ipairs(evictBucketOverCap(state, bucket, protectedKey)) do
      removed[key] = true
    end
  end
  return removed
end

function StoreRetention.ExpireAll(state, now)
  state.messageRetentionAt = {}
  local expired = {}
  Store.ForEachConversation(state, function(key, conversation)
    -- Same guard as Apply: a malformed record (not a table, or no messages
    -- table) is dropped at Enable; the load-time sweep must never raise.
    if not Store.IsUsableConversation(conversation) then
      return
    end
    -- A non-table message entry is quarantined aside before the limits read it (W-01).
    quarantineBadMessages(state, key, conversation)
    if StoreRetention.IsExpired(state, conversation, conversation.lastActivityAt, now) then
      expired[#expired + 1] = key
    else
      trimMessagesWithNotice(state, conversation)
      expireConversationMessages(state, key, conversation, now, true)
    end
  end)
  for _, key in ipairs(expired) do
    StoreRetention.Remove(state, key, StoreRetention.REASON_RETENTION)
  end
end

-- ── ChronologicalInsert ─────────────────────────────────────────────────────
local ChronologicalInsert = {}
Store.ChronologicalInsert = ChronologicalInsert

-- Index where a message sent at sentAt (tie-broken by lineID) belongs, and
-- whether that is the end of the transcript.
function ChronologicalInsert.FindIndex(messages, sentAt, lineID)
  sentAt = tonumber(sentAt) or 0
  lineID = tonumber(lineID)
  local insertAt = #messages + 1
  for index, existing in ipairs(messages) do
    if type(existing) == "table" then
      local existingSentAt = tonumber(existing.sentAt) or 0
      local existingLineID = tonumber(existing.lineID)
      if existingSentAt > sentAt or (existingSentAt == sentAt and lineID and existingLineID and existingLineID > lineID) then
        insertAt = index
        break
      end
    end
  end
  return insertAt, insertAt == #messages + 1
end

local function indexOf(messages, message)
  for index, candidate in ipairs(messages) do
    if candidate == message then
      return index
    end
  end
  return nil
end

local function currentTime(state, message)
  return type(state.now) == "function" and state.now() or message.sentAt
end

-- Inserts message into the conversation at its real time and applies
-- retention. Returns: conversation, isNewest, kept, movesPreview, movesActivity.
function ChronologicalInsert.Insert(state, key, conversation, message)
  local messages = conversation.messages
  local insertAt, isNewest = ChronologicalInsert.FindIndex(messages, message.sentAt, message.lineID)
  table.insert(messages, insertAt, message)

  StoreRetention.AfterAppend(state, key, conversation, message)
  local storedConversation = Store.Find(state, key)
  if storedConversation ~= conversation then
    return storedConversation, isNewest, false, false, false
  end

  local messageIndex = indexOf(conversation.messages, message)
  if messageIndex == nil then
    if StoreRetention.IsExpired(state, conversation, conversation.lastActivityAt, currentTime(state, message)) then
      StoreRetention.Remove(state, key, StoreRetention.REASON_RETENTION)
    end
    return Store.Find(state, key), isNewest, false, false, false
  end

  local movesPreview, movesActivity = MessageMetadata.Moves(conversation, message, isNewest)
  local prospectiveLastActivityAt = conversation.lastActivityAt
  if movesActivity then
    prospectiveLastActivityAt = message.sentAt
  end
  if StoreRetention.IsExpired(state, conversation, prospectiveLastActivityAt, currentTime(state, message)) then
    table.remove(messages, messageIndex)
    StoreRetention.Remove(state, key, StoreRetention.REASON_RETENTION)
    return nil, isNewest, false, false, false
  end
  return conversation, isNewest, true, movesPreview, movesActivity
end

-- The player's own message, inserted at its real time. An older message never
-- rolls the preview or list order back past a newer one; unread is untouched.
function ChronologicalInsert.Outgoing(ensureConversation, state, key, message)
  local conversation = ensureConversation(state, key)
  local result, isNewest, kept, movesPreview, movesActivity = ChronologicalInsert.Insert(state, key, conversation, message)
  if not kept then
    return result, isNewest
  end
  MessageMetadata.ApplyMoves(conversation, message, movesPreview, movesActivity)
  -- Contact data is current only on the newest line.
  if isNewest and movesActivity then
    MessageMetadata.ApplyContact(state, key, conversation, message)
  end
  MessageMetadata.Compact(message, conversation)
  return conversation, isNewest
end

-- ── Store ───────────────────────────────────────────────────────────────────
function Store.EnsureConversation(state, key, metadata)
  local bucket = bucketFor(state, key)
  local conversation = bucket[key]
  if conversation ~= nil then
    if Store.IsUsableConversation(conversation) then
      -- A non-table entry left in the array is quarantined aside before the
      -- append reads or extends the transcript (W-01).
      quarantineBadMessages(state, key, conversation)
      return conversation, false
    end
    -- A malformed record (see Store.IsUsableConversation) cannot be written
    -- to: it is kept aside under the _corrupt convention and the conversation
    -- starts fresh instead of raising on the append that follows.
    bucket[key] = nil
    if type(state.onCorruptRecord) == "function" then
      state.onCorruptRecord(key, conversation)
    else
      state.corruptRecords = type(state.corruptRecords) == "table" and state.corruptRecords or {}
      state.corruptRecords[key] = conversation
    end
  end
  conversation = NewRecord.New(key, metadata)
  bucket[key] = conversation
  if not isEphemeralKey(key) then
    StoreRetention.EvictOldest(state, key, true)
  end
  return conversation, true
end

-- A7: true when this conversation already holds a line with that id.
function Store.HasMessageId(conversation, id)
  if type(conversation) ~= "table" or type(conversation.messages) ~= "table" or id == nil then
    return false
  end
  for _, existing in ipairs(conversation.messages) do
    if type(existing) == "table" and existing.id == id then
      return true
    end
  end
  return false
end

-- Returns the conversation when the line was stored, false when the id was
-- already there (no unread, no activity move).
function Store.AppendIncoming(state, key, message, isActive)
  if type(state) ~= "table" or key == nil or type(message) ~= "table" then
    return false
  end
  local existing = Store.Find(state, key)
  if existing ~= nil and Store.HasMessageId(existing, message.id) then
    return false
  end
  local conversation = Store.EnsureConversation(state, key)
  table.insert(conversation.messages, message)
  MessageMetadata.Apply(state, key, conversation, message)
  MessageMetadata.Compact(message, conversation)
  StoreRetention.AfterAppend(state, key, conversation, message)

  if message.kind == "user" and message.direction == "in" then
    conversation.activeStatus = nil
  end
  -- Bundle A-2: a muted thread collects silently — the line is stored, but no
  -- unread count (the rail pill, the badges and the rail auto-open all read
  -- unreadCount) — the original's mute behaviour.
  if not isActive and not Store.IsMuted(conversation) and MessageMetadata.IsIncomingUser(message) then
    -- Card 4: Groups count every incoming line; Channels count only a line
    -- where the player's name was said (mention). Whispers keep today's rule.
    local counts = true
    if Identity ~= nil and type(Identity.FamilyOfKey) == "function"
      and Identity.FamilyOfKey(key) == "channel" then
      counts = message.mention == true
    end
    if counts then
      conversation.unreadCount = (conversation.unreadCount or 0) + 1
      message.unreadCounted = true
    end
    if message.mention then
      conversation.hasUnreadMention = true
    end
  end
  return conversation
end

-- Replayed / late lines: insert by (sentAt, lineID) instead of appending.
function Store.InsertIncomingChronological(state, key, message, isActive)
  if type(state) ~= "table" or key == nil or type(message) ~= "table" then
    return false
  end
  local existing = Store.Find(state, key)
  if existing ~= nil and Store.HasMessageId(existing, message.id) then
    return false
  end
  local conversation = Store.EnsureConversation(state, key)
  local sentAt = tonumber(message.sentAt) or 0
  local lineID = tonumber(message.lineID)
  local result, isNewest, kept, movesPreview, movesActivity = ChronologicalInsert.Insert(state, key, conversation, message)
  if not kept then
    return result
  end

  MessageMetadata.ApplyMoves(conversation, message, movesPreview, movesActivity)
  if isNewest or movesActivity then
    if MessageMetadata.IsIncomingUser(message)
      and MessageMetadata.IsLatest(message, conversation.lastIncomingAt, conversation.lastIncomingLineID) then
      MessageMetadata.ApplyIncoming(conversation, message)
    end
  end
  -- Contact data is current only on the newest line.
  if isNewest then
    MessageMetadata.ApplyContact(state, key, conversation, message)
  end
  local activeStatus = conversation.activeStatus
  local statusSentAt = type(activeStatus) == "table" and tonumber(activeStatus.sentAt) or nil
  local statusLineID = type(activeStatus) == "table" and tonumber(activeStatus.lineID) or nil
  local supersedesStatus = statusSentAt == nil
    or sentAt > statusSentAt
    or (sentAt == statusSentAt and (lineID == nil or statusLineID == nil or lineID >= statusLineID))
  if supersedesStatus and message.kind == "user" and message.direction == "in" then
    conversation.activeStatus = nil
  end
  MessageMetadata.Compact(message, conversation)
  if not isActive and not Store.IsMuted(conversation) and MessageMetadata.IsIncomingUser(message) then
    local counts = true
    if Identity ~= nil and type(Identity.FamilyOfKey) == "function"
      and Identity.FamilyOfKey(key) == "channel" then
      counts = message.mention == true
    end
    if counts then
      conversation.unreadCount = (conversation.unreadCount or 0) + 1
      message.unreadCounted = true
    end
    if message.mention then
      conversation.hasUnreadMention = true
    end
  end
  return conversation
end

function Store.AppendOutgoing(state, key, message)
  if type(state) ~= "table" or key == nil or type(message) ~= "table" then
    return false
  end
  local existing = Store.Find(state, key)
  if existing ~= nil and Store.HasMessageId(existing, message.id) then
    return false
  end
  local conversation = Store.EnsureConversation(state, key)
  table.insert(conversation.messages, message)
  MessageMetadata.Apply(state, key, conversation, message)
  MessageMetadata.Compact(message, conversation)
  StoreRetention.AfterAppend(state, key, conversation, message)
  return conversation
end

function Store.InsertOutgoingChronological(state, key, message)
  if type(state) ~= "table" or key == nil or type(message) ~= "table" then
    return false, false
  end
  local existing = Store.Find(state, key)
  if existing ~= nil and Store.HasMessageId(existing, message.id) then
    return false, false
  end
  return ChronologicalInsert.Outgoing(Store.EnsureConversation, state, key, message)
end

-- AFK / DND / offline: not a message, no unread.
function Store.SetActiveStatus(state, key, status)
  local conversation = Store.EnsureConversation(state, key)
  conversation.activeStatus = status
  return conversation
end

function Store.MarkRead(state, key)
  local conversation = Store.EnsureConversation(state, key)
  conversation.unreadCount = 0
  conversation.unreadActivityCount = 0
  conversation.hasUnreadMention = nil
  if type(conversation.messages) == "table" then
    for _, message in ipairs(conversation.messages) do
      if type(message) == "table" and message.unreadCounted then
        message.unreadCounted = nil
      end
    end
  end
  return conversation
end

-- ── Per-contact data (WhisperMessenger parity Card 3, Bundle A-2) ────────────
-- Note, nickname, mute and "notify when online" live on the conversation
-- record itself (like the original's ContactPrefs) so they save, migrate and
-- expire with the thread. Every field is optional: an old save carries none of
-- them and every reader treats nil as "not set" (nil-safe). A blank / whitespace
-- string clears the field (sets it to nil), matching the original's Edit note /
-- Set nickname dialogs. None of these fields touch the conversation key: the
-- A-1 identity key is untouched.
Store.MAX_NICKNAME_CHARS = 32
Store.MAX_NOTE_BYTES = 255

function Store.IsMuted(conversation)
  return type(conversation) == "table" and conversation.muted == true
end

-- changes: any of { muted = bool, nickname = text, note = text,
-- notifyOnline = bool }. A missing conversation is ignored (prefs never create
-- one). Returns the conversation, or nil when the key names no record.
function Store.SetContactPrefs(state, key, changes)
  if type(state) ~= "table" or key == nil or type(changes) ~= "table" then
    return nil
  end
  local conversation = Store.Find(state, key)
  if type(conversation) ~= "table" then
    return nil
  end
  if changes.muted ~= nil then
    conversation.muted = changes.muted == true or nil
  end
  if changes.nickname ~= nil then
    local value = TextLimits ~= nil and TextLimits.Trim(changes.nickname) or nil
    if value ~= nil then
      value = TextLimits.CapChars(value, Store.MAX_NICKNAME_CHARS)
    end
    conversation.nickname = (type(value) == "string" and value ~= "") and value or nil
  end
  if changes.note ~= nil then
    local value = TextLimits ~= nil and TextLimits.Trim(changes.note) or nil
    if value ~= nil then
      value = TextLimits.CapBytes(value, Store.MAX_NOTE_BYTES)
    end
    conversation.note = (type(value) == "string" and value ~= "") and value or nil
  end
  if changes.notifyOnline ~= nil then
    conversation.notifyOnline = changes.notifyOnline == true or nil
  end
  return conversation
end

-- ── Drafts (composer extras) ──────────────────────────────────────────────
-- Unsent composer text lives ON the conversation record (`draft`, a plain
-- string) so it survives a thread switch and a /reload with the record.
-- Nil-safe for old saves: a record that never carried a draft reads as nil,
-- a non-string value reads as nil, and setting a draft never creates a
-- conversation (a held "+ New" target has no record to hold one). An empty
-- or blank draft is stored as nil, so clearing the box clears the draft.
-- Retention covers drafts for free: eviction / expiry / Remove drop the
-- whole record, draft included; pinned conversations keep theirs like
-- everything else. The byte cap is the composer's own (799): a draft is
-- never longer than the box that wrote it.
Store.DRAFT_MAX_BYTES = 799

function Store.GetDraft(conversation)
  if type(conversation) ~= "table" or type(conversation.draft) ~= "string" then
    return nil
  end
  return conversation.draft
end

function Store.SetDraft(state, key, text)
  if type(state) ~= "table" or key == nil then
    return nil
  end
  local conversation = Store.Find(state, key)
  if type(conversation) ~= "table" then
    return nil
  end
  if type(text) ~= "string" then
    conversation.draft = nil
    return conversation
  end
  -- Blank (whitespace-only) clears; anything else is stored verbatim —
  -- leading/trailing spaces are the composer's text, not padding to drop.
  local value = text
  if string.match(value, "^%s*$") ~= nil then
    conversation.draft = nil
    return conversation
  end
  if TextLimits ~= nil and type(TextLimits.CapBytes) == "function" then
    value = TextLimits.CapBytes(value, Store.DRAFT_MAX_BYTES)
  end
  conversation.draft = value
  return conversation
end

function Store.ClearDraft(state, key)
  if type(state) ~= "table" or key == nil then
    return nil
  end
  local conversation = Store.Find(state, key)
  if type(conversation) ~= "table" then
    return nil
  end
  conversation.draft = nil
  return conversation
end

-- Walks back from the newest line: counts incoming user lines until an
-- outgoing user line with no delivery (a real, delivered reply).
function Store.CountUnansweredIncoming(conversation)
  if type(conversation) ~= "table" then
    return 0
  end
  local count = 0
  local messages = conversation.messages or {}
  for index = #messages, 1, -1 do
    local message = messages[index]
    if MessageMetadata.IsOutgoingUser(message) and message.delivery == nil then
      break
    end
    if MessageMetadata.IsIncomingUser(message) then
      count = count + 1
    end
  end
  return count
end

function Store.MarkUnread(state, key)
  local conversation = Store.EnsureConversation(state, key)
  conversation.unreadCount = Store.CountUnansweredIncoming(conversation) + (tonumber(conversation.unreadActivityCount) or 0)
  return conversation
end

function Store.Pin(state, key)
  local conversation = Store.Find(state, key)
  if conversation then
    conversation.pinned = true
    if state.messageRetentionAt then
      state.messageRetentionAt[key] = nil
    end
  end
  return conversation
end

function Store.Unpin(state, key)
  local conversation = Store.Find(state, key)
  if conversation then
    conversation.pinned = false
    -- Honour state.now (a clock function; ExpireAll takes a number, so
    -- call it here — passing the function through would ignore the
    -- store's clock and break the expiry arithmetic).
    Store.ExpireAll(state, type(state.now) == "function" and state.now() or nil)
    -- #488 note 5: the one-pass drain, not the evict-one-and-rescan loop.
    -- EvictOldest with no protectedKey drains threads then conversations,
    -- one record per call; running evictBucketOverCap once per bucket in
    -- the same order reaches the identical end state in one collect+sort
    -- per bucket (its internal budget and nil-Remove break replace the
    -- old loop guard).
    evictBucketOverCap(state, state.threads, nil)
    evictBucketOverCap(state, state.conversations, nil)
  end
  return conversation
end

function Store.IsPinned(state, key)
  local conversation = Store.Find(state, key)
  return conversation ~= nil and conversation.pinned == true
end

function Store.Remove(state, key)
  return StoreRetention.Remove(state, key, StoreRetention.REASON_EXPLICIT)
end

function Store.SetSortOrder(state, key, order)
  local conversation = Store.Find(state, key)
  if conversation then
    conversation.sortOrder = order
  end
end

Store.ApplyRetention = StoreRetention.Apply
Store.ExpireAll = StoreRetention.ExpireAll

-- Moves every line and the visible metadata of `fromKey` onto `toKey`
-- (chronological merge, ids deduped), then retires the old record. Used when
-- an A1 quarantine thread or an A2 unresolved Battle.net conversation finds
-- its real key, and (Bundle A-1) when a character-keyed thread merges into
-- the person's Battle.net thread; nothing is orphaned.
--
-- `targetMetadata` (optional) is the canonical record's own identity — for A-1
-- the Battle.net account fields: it wins over the merged thread's metadata
-- when `toKey` is created, and fills the canonical record's gaps when it
-- already exists. State the target already carries wins; the merged thread
-- fills what it lacks (unread is summed, pinned is either's pin).
local MERGED_STATE_FIELDS = {
  "sortOrder", "note", "nickname", "muted", "notifyOnline",
  "className", "classTag", "raceName", "raceTag", "factionName",
}

-- Bundle A-1 (F1): a stored line's `id` is tostring(lineID or sentAt) — a
-- chat line id that restarts every UI session, so the same id in two threads
-- is usually two different lines. Two records are the same line only when
-- they describe the same event.
local function typedIdentityPart(value)
  if value == nil then
    return "n"
  end
  local s = tostring(value)
  return string.sub(type(value), 1, 1) .. #s .. ":" .. s
end

local function stringIdentityPart(value)
  local s = tostring(value)
  return #s .. ":" .. s
end

-- Exact hash key matching sameStoredLine's non-wireId fields:
-- id, direction, kind, text (exact equality), tostring(sentAt), tostring(lineID).
local function lineIdentityKey(message)
  return typedIdentityPart(message.id)
    .. typedIdentityPart(message.direction)
    .. typedIdentityPart(message.kind)
    .. typedIdentityPart(message.text)
    .. stringIdentityPart(message.sentAt)
    .. stringIdentityPart(message.lineID)
end

local function indexLine(byId, byIdentity, message)
  if type(message) ~= "table" then
    return
  end
  if message.id ~= nil then
    byId[message.id] = true
  end
  local idKey = lineIdentityKey(message)
  local entry = byIdentity[idKey]
  if entry == nil then
    entry = { hasNil = false, hasAny = false, wireIds = {} }
    byIdentity[idKey] = entry
  end
  entry.hasAny = true
  if message.wireId == nil then
    entry.hasNil = true
  else
    entry.wireIds[message.wireId] = true
  end
end

local function indexHasSameLine(byIdentity, message)
  local entry = byIdentity[lineIdentityKey(message)]
  if entry == nil then
    return false
  end
  if entry.hasNil or message.wireId == nil then
    return entry.hasAny
  end
  return entry.wireIds[message.wireId] == true
end

-- A colliding source line gets a fresh id so every line survives the merge
-- and ids stay unique in the merged thread (`-merge`, `-merge2`, … — the same
-- re-key shape Ingest.storePairedOutgoing uses for a reused line id).
local function freshMergedId(byId, baseId)
  local base = tostring(baseId)
  local candidate = base .. "-merge"
  local suffix = 1
  while byId[candidate] do
    suffix = suffix + 1
    candidate = base .. "-merge" .. tostring(suffix)
  end
  return candidate
end

function Store.MigrateConversation(state, fromKey, toKey, targetMetadata)
  if type(state) ~= "table" or fromKey == nil or toKey == nil or fromKey == toKey then
    return nil
  end
  -- Card 4: threads have no Battle.net friend to merge onto; never merge a
  -- thread key into (or out of) any other key.
  if isThreadKey(fromKey) or isThreadKey(toKey) then
    return nil
  end
  local fromBucket = bucketFor(state, fromKey)
  local source = fromBucket[fromKey]
  if type(source) ~= "table" then
    return nil
  end
  -- A non-table entry in the source is quarantined aside before retiring
  -- fromKey or merging (W-01).
  quarantineBadMessages(state, fromKey, source)

  local metadata = {}
  for _, field in ipairs(CONVERSATION_METADATA_FIELDS) do
    metadata[field] = source[field]
  end
  if type(targetMetadata) == "table" then
    for _, field in ipairs(CONVERSATION_METADATA_FIELDS) do
      if targetMetadata[field] ~= nil then
        metadata[field] = targetMetadata[field]
      end
    end
  end

  -- Retire source BEFORE EnsureConversation so the capacity check never sees
  -- cap + 1 and cannot evict a third conversation or source itself.
  if state.messageRetentionAt then
    state.messageRetentionAt[fromKey] = nil
  end
  fromBucket[fromKey] = nil

  local target = bucketFor(state, toKey)[toKey]
  local targetCreated = false
  if target == nil or not Store.IsUsableConversation(target) then
    target, targetCreated = Store.EnsureConversation(state, toKey, metadata)
  elseif type(targetMetadata) == "table" then
    -- the canonical thread keeps its own identity; the merged thread (and its
    -- account) only fills what the record is missing
    for _, field in ipairs(CONVERSATION_METADATA_FIELDS) do
      if target[field] == nil and metadata[field] ~= nil then
        target[field] = metadata[field]
      end
    end
  end
  if target.guid == nil and source.guid ~= nil then
    target.guid = source.guid
  end
  for _, field in ipairs(MERGED_STATE_FIELDS) do
    if target[field] == nil and source[field] ~= nil then
      target[field] = source[field]
    end
  end
  if type(source.characterNames) == "table" then
    target.characterNames = type(target.characterNames) == "table" and target.characterNames or {}
    for name in pairs(source.characterNames) do
      target.characterNames[name] = true
    end
  end
  -- Bundle A-1: a character thread merging into the person's Battle.net
  -- thread leaves its character's name on the account thread, so a side
  -- channel message from that character still resolves to the one thread.
  if source.channel == "WOW" and target.channel == "BN" and Identity ~= nil
    and type(Identity.NormalizeName) == "function" then
    local okName, canonical = pcall(Identity.NormalizeName, source.displayName or source.contactDisplayName)
    if okName and type(canonical) == "string" and canonical ~= "" then
      target.characterNames = type(target.characterNames) == "table" and target.characterNames or {}
      target.characterNames[canonical] = true
    end
  end

  -- Bundle A-1 (F1) + B4-62 (W13): hash-index existing target lines by id and
  -- by sameStoredLine identity (with wireId == nil wildcard semantics), append
  -- surviving source lines, then perform a single stable sort tagged with
  -- original order so equal (sentAt, lineID) entries preserve FIFO order.
  -- Bundle A-1 (F2): a line that relied on the source conversation's class
  -- carries that class itself after the merge when classes differ.
  local sourceClassTag = source.classTag
  local keepSourceClass = type(sourceClassTag) == "string" and sourceClassTag ~= ""
    and sourceClassTag ~= target.classTag
  target.messages = type(target.messages) == "table" and target.messages or {}
  local targetMessages = target.messages
  local byId = {}
  local byIdentity = {}
  for _, existing in ipairs(targetMessages) do
    indexLine(byId, byIdentity, existing)
  end
  local addedAny = false
  local skippedIncoming = 0
  if type(source.messages) == "table" then
    for _, message in ipairs(source.messages) do
      if type(message) == "table" then
        if not indexHasSameLine(byIdentity, message) then
          if keepSourceClass and message.direction == "in" and message.kind == "user"
            and message.classTag == nil then
            message.classTag = sourceClassTag
          end
          if message.id ~= nil and byId[message.id] then
            message.id = freshMergedId(byId, message.id)
          end
          indexLine(byId, byIdentity, message)
          targetMessages[#targetMessages + 1] = message
          addedAny = true
        elseif message.unreadCounted then
          skippedIncoming = skippedIncoming + 1
        end
      end
    end
  end
  if addedAny and #targetMessages > 1 then
    local tagged = {}
    for index, message in ipairs(targetMessages) do
      local isTable = type(message) == "table"
      tagged[index] = {
        message = message,
        sentAt = isTable and (tonumber(message.sentAt) or 0) or 0,
        lineID = isTable and tonumber(message.lineID) or nil,
        order = index,
      }
    end
    table.sort(tagged, function(left, right)
      if left.sentAt ~= right.sentAt then
        return left.sentAt < right.sentAt
      end
      local leftLine = left.lineID or math.huge
      local rightLine = right.lineID or math.huge
      if leftLine ~= rightLine then
        return leftLine < rightLine
      end
      return left.order < right.order
    end)
    for index, item in ipairs(tagged) do
      targetMessages[index] = item.message
    end
  end

  local sourceActivity = tonumber(source.lastActivityAt) or 0
  local targetActivity = tonumber(target.lastActivityAt) or 0
  if sourceActivity > targetActivity then
    target.lastPreview = source.lastPreview
    target.lastActivityAt = source.lastActivityAt
    target.lastActivityLineID = source.lastActivityLineID
  elseif sourceActivity == targetActivity or targetCreated then
    if target.lastPreview == nil and source.lastPreview ~= nil then
      target.lastPreview = source.lastPreview
    end
    if target.lastActivityLineID == nil and source.lastActivityLineID ~= nil then
      target.lastActivityLineID = source.lastActivityLineID
    end
  end
  if (tonumber(source.lastIncomingAt) or 0) > (tonumber(target.lastIncomingAt) or 0) then
    target.lastIncomingSender = source.lastIncomingSender
    target.lastIncomingPreview = source.lastIncomingPreview
    target.lastIncomingAt = source.lastIncomingAt
    target.lastIncomingLineID = source.lastIncomingLineID
  end
  local addedUnread = math.max(0, (tonumber(source.unreadCount) or 0) - skippedIncoming)
  target.unreadCount = (tonumber(target.unreadCount) or 0) + addedUnread
  local addedActivity = math.min(
    addedUnread,
    math.max(0, (tonumber(source.unreadActivityCount) or 0) - skippedIncoming)
  )
  target.unreadActivityCount = (tonumber(target.unreadActivityCount) or 0) + addedActivity
  if source.hasUnreadMention then
    target.hasUnreadMention = true
  end
  if source.pinned then
    target.pinned = true
  end
  trimMessagesWithNotice(state, target)
  -- Composer extras: an unsent draft follows the conversation into the
  -- merged thread (the target's own draft, if it has one, wins).
  if target.draft == nil and type(source.draft) == "string" and source.draft ~= "" then
    target.draft = source.draft
  end
  if target.activeStatus == nil then
    target.activeStatus = source.activeStatus
  end
  target.needsResolution = nil

  if type(state.onConversationRemoved) == "function" then
    state.onConversationRemoved(fromKey, source, StoreRetention.REASON_EXPLICIT)
  end
  return target
end
