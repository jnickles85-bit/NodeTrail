-- MightiePack / Modules / Whispers / Pending.lua
--
-- The pending-outgoing queue (spec §11.5): what we sent and have not seen the
-- `_INFORM` echo of yet. Ported from WhisperMessenger v2.2.5
-- Core/EventRouter/PendingOutgoing.lua.
--
-- Map `rt.pendingOutgoing[conversationKey] -> array` of entries:
--   { text, createdAt, channel, guid, bnetAccountID, displayName, target,
--     wireId, replyTo, fullText, partIndex, partCount, join }
-- The pending entry is what pairs our own sent parts with their echoes — the
-- only pairing P1 has (A3: no WMRX wire protocol, no receiver reassembly).
--
-- Entries older than 15s are pruned on record and on resolve. Resolve tries
-- strict (channel + target + exact text) then a unique soft match (channel +
-- target + timing, with the echo's text visibly the sent text with something
-- stripped off it — W-05); a later echo never matches a consumed entry, and a
-- stored echo never carries another send's text.

local _, pkg = ...
pkg = pkg or {}
local W = pkg.Whispers or {}
pkg.Whispers = W

local Identity = W.Identity

local Pending = {}
W.Pending = Pending

Pending.PENDING_MATCH_WINDOW_SECONDS = 15
local PENDING_MATCH_WINDOW_SECONDS = Pending.PENDING_MATCH_WINDOW_SECONDS

-- ── Target matching helpers ─────────────────────────────────────────────────
local function canonicalName(name, guid)
  if name == nil or name == "" then
    return ""
  end
  local contact = Identity.FromWhisper(name, guid, {})
  return contact.canonicalName or ""
end

local function baseName(canonical)
  if canonical == nil or canonical == "" then
    return ""
  end
  return string.match(canonical, "^([^-]+)") or canonical
end

local function namesLikelySame(leftName, leftGuid, rightName, rightGuid)
  local leftCanonical = canonicalName(leftName, leftGuid)
  local rightCanonical = canonicalName(rightName, rightGuid)
  if leftCanonical == "" or rightCanonical == "" then
    return false
  end
  if leftCanonical == rightCanonical then
    return true
  end
  return baseName(leftCanonical) == baseName(rightCanonical)
end

-- Secret-safe comparison: a secret bnetAccountID throws on ==.
local function matchBNetAccountIDs(left, right)
  local ok, bothPresent, matches = pcall(function()
    local present = left ~= nil and right ~= nil
    return present, present and left == right
  end)
  if not ok then
    return true, false
  end
  return bothPresent, matches
end

function Pending.TargetMatches(pending, payload, sentAt)
  if type(pending) ~= "table" then
    return false
  end
  local payloadChannel = payload.channel or "WOW"
  if (pending.channel or "WOW") ~= payloadChannel then
    return false
  end
  if type(sentAt) == "number" and type(pending.createdAt) == "number" then
    if sentAt < pending.createdAt or (sentAt - pending.createdAt) > PENDING_MATCH_WINDOW_SECONDS then
      return false
    end
  end

  if payloadChannel == "BN" then
    local bothPresent, matches = matchBNetAccountIDs(pending.bnetAccountID, payload.bnetAccountID)
    if bothPresent then
      return matches
    end
    return namesLikelySame(pending.displayName or pending.target, pending.guid, payload.playerName, payload.guid)
  end

  if pending.guid ~= nil and payload.guid ~= nil then
    return pending.guid == payload.guid
  end
  return namesLikelySame(pending.displayName or pending.target, pending.guid, payload.playerName, payload.guid)
end

local function pendingMatchesOutgoing(pending, payload, sentAt)
  if not Pending.TargetMatches(pending, payload, sentAt) then
    return false
  end
  if pending.text ~= nil and payload.text ~= nil and pending.text ~= payload.text then
    return false
  end
  return true
end

-- W-05: the soft fallback's text test. An echo may pair with a pending entry
-- whose text it does not equal only when the echo's text is what we sent with
-- something stripped from it (the quest-link envelope the client removes): the
-- echo text is a non-empty substring of the pending text. A different send's
-- text, or an unrelated echo, is not a match — never a wrong-text match.
local function softTextCompatible(pendingText, payloadText)
  if type(pendingText) ~= "string" or type(payloadText) ~= "string" then
    return false
  end
  if pendingText == payloadText then
    return true
  end
  if payloadText == "" or pendingText == "" then
    return false
  end
  return string.find(pendingText, payloadText, 1, true) ~= nil
end

local function softCandidateMatches(pending, payload, sentAt)
  return Pending.TargetMatches(pending, payload, sentAt)
    and softTextCompatible(pending.text, payload.text)
end

local function isPendingExpired(pending, sentAt)
  if type(sentAt) ~= "number" or type(pending) ~= "table" or type(pending.createdAt) ~= "number" then
    return false
  end
  return sentAt - pending.createdAt > PENDING_MATCH_WINDOW_SECONDS
end

local function pruneExpiredQueues(rt, sentAt)
  if type(rt) ~= "table" or type(rt.pendingOutgoing) ~= "table" then
    return
  end
  for key, queue in pairs(rt.pendingOutgoing) do
    if type(queue) == "table" then
      for index = #queue, 1, -1 do
        if isPendingExpired(queue[index], sentAt) then
          table.remove(queue, index)
        end
      end
      if #queue == 0 then
        rt.pendingOutgoing[key] = nil
      end
    end
  end
end

function Pending.PruneExpired(rt, now)
  pruneExpiredQueues(rt, now)
end

local function consumeFromQueue(queue, payload, sentAt, matchFn)
  if type(queue) ~= "table" or #queue == 0 then
    return nil
  end
  for index = #queue, 1, -1 do
    if isPendingExpired(queue[index], sentAt) then
      table.remove(queue, index)
    end
  end
  for index = 1, #queue do
    local entry = queue[index]
    if matchFn(entry, payload, sentAt) then
      return table.remove(queue, index)
    end
  end
  return nil
end

local function consumeAtKey(rt, key, payload, sentAt, matchFn)
  local queue = rt.pendingOutgoing[key]
  local entry = consumeFromQueue(queue, payload, sentAt, matchFn)
  if type(queue) == "table" and #queue == 0 then
    rt.pendingOutgoing[key] = nil
  end
  return entry
end

-- Try a matcher across the conversation's queue first, then spill into the
-- other queues (an echo may land on a conversation key built differently).
-- Returns the entry AND the conversation key it was recorded under — the
-- key the composer sent into, which is where the echo's line belongs.
local function consumeWithMatcher(rt, conversationKey, payload, sentAt, matchFn)
  local entry = consumeAtKey(rt, conversationKey, payload, sentAt, matchFn)
  if entry ~= nil then
    return entry, conversationKey
  end
  for key in pairs(rt.pendingOutgoing) do
    if key ~= conversationKey then
      entry = consumeAtKey(rt, key, payload, sentAt, matchFn)
      if entry ~= nil then
        return entry, key
      end
    end
  end
  return nil, nil
end

-- ── Record / resolve ────────────────────────────────────────────────────────

-- W-05: the soft fallback pairs only when exactly ONE live pending entry is
-- text-compatible with the echo (across the conversation's own queue and the
-- spill queues alike). Two sends to one target inside the 15 s window, or an
-- echo whose text relates to none of them, is a no-match: the echo is stored as
-- it came rather than stamped with another send's text and wire metadata.
local function consumeUniqueSoftMatch(rt, conversationKey, payload, sentAt)
  if type(rt) ~= "table" or type(rt.pendingOutgoing) ~= "table" then
    return nil, nil
  end
  local keys = {}
  if conversationKey ~= nil then
    keys[#keys + 1] = conversationKey
  end
  for key in pairs(rt.pendingOutgoing) do
    if key ~= conversationKey then
      keys[#keys + 1] = key
    end
  end
  local foundEntry, foundKey, foundQueue, foundIndex, count = nil, nil, nil, nil, 0
  for _, key in ipairs(keys) do
    local queue = rt.pendingOutgoing[key]
    if type(queue) == "table" then
      for index = #queue, 1, -1 do
        if isPendingExpired(queue[index], sentAt) then
          table.remove(queue, index)
        end
      end
      for index = 1, #queue do
        if softCandidateMatches(queue[index], payload, sentAt) then
          count = count + 1
          if count == 1 then
            foundEntry, foundKey, foundQueue, foundIndex = queue[index], key, queue, index
          end
        end
      end
      if #queue == 0 then
        rt.pendingOutgoing[key] = nil
      end
    end
  end
  if count ~= 1 then
    return nil, nil
  end
  table.remove(foundQueue, foundIndex)
  if #foundQueue == 0 then
    rt.pendingOutgoing[foundKey] = nil
  end
  return foundEntry, foundKey
end

-- payload carries the conversationKey and/or the target fields; metadata
-- carries wireId, replyTo, fullText, partIndex, partCount, join.
-- Returns conversationKey, entry.
function Pending.Record(rt, payload, text, metadata)
  payload = type(payload) == "table" and payload or {}
  local conversationKey = payload.conversationKey
  if conversationKey == nil then
    local contact
    if (payload.channel or "WOW") == "BN" then
      contact = Identity.FromBattleNet(payload.bnetAccountID, payload.accountInfo or payload)
    else
      contact = Identity.FromWhisper(payload.displayName or payload.target, payload.guid, payload)
    end
    conversationKey = Identity.BuildConversationKey(rt.localProfileId, contact.contactKey)
  end
  local now = type(rt.now) == "function" and rt.now() or 0
  pruneExpiredQueues(rt, now)
  rt.pendingOutgoing = type(rt.pendingOutgoing) == "table" and rt.pendingOutgoing or {}
  rt.pendingOutgoing[conversationKey] = rt.pendingOutgoing[conversationKey] or {}
  metadata = type(metadata) == "table" and metadata or {}
  local entry = {
    text = text,
    createdAt = now,
    channel = payload.channel or "WOW",
    guid = payload.guid,
    bnetAccountID = payload.bnetAccountID,
    displayName = payload.displayName,
    target = payload.target,
    wireId = metadata.wireId,
    replyTo = metadata.replyTo,
    fullText = metadata.fullText,
    partIndex = metadata.partIndex,
    partCount = metadata.partCount,
    join = metadata.join,
  }
  table.insert(rt.pendingOutgoing[conversationKey], entry)
  return conversationKey, entry
end

-- Drop every pending entry of one message (all parts of a long whisper).
function Pending.DropWire(rt, wireId)
  if wireId == nil or type(rt) ~= "table" or type(rt.pendingOutgoing) ~= "table" then
    return
  end
  for key, queue in pairs(rt.pendingOutgoing) do
    if type(queue) == "table" then
      for index = #queue, 1, -1 do
        if queue[index].wireId == wireId then
          table.remove(queue, index)
        end
      end
      if #queue == 0 then
        rt.pendingOutgoing[key] = nil
      end
    end
  end
end

-- Resolve a CHAT_MSG_*_INFORM echo against the pending queue.
-- Returns (fromPending, pendingText, entry, pendingKey); the matched entry is
-- consumed. pendingKey is the conversation the pending entry was recorded
-- under — the one the composer sent into.
function Pending.Resolve(rt, conversationKey, payload, sentAt)
  local entry, entryKey = consumeWithMatcher(rt, conversationKey, payload, sentAt, pendingMatchesOutgoing)
  if entry == nil then
    entry, entryKey = consumeUniqueSoftMatch(rt, conversationKey, payload, sentAt)
  end
  if entry == nil then
    return false, nil, nil, nil
  end
  return true, entry.text, entry, entryKey
end

-- Remove and return the oldest pending entry the predicate accepts, with its
-- conversation key. Entries past the echo window as of `now` are pruned.
function Pending.ConsumeWhere(rt, predicate, now)
  if type(rt.pendingOutgoing) ~= "table" then
    return nil, nil
  end
  for key in pairs(rt.pendingOutgoing) do
    local entry = consumeAtKey(rt, key, nil, now, predicate)
    if entry ~= nil then
      return key, entry
    end
  end
  return nil, nil
end

function Pending.Count(rt)
  local count = 0
  if type(rt) == "table" and type(rt.pendingOutgoing) == "table" then
    for _, queue in pairs(rt.pendingOutgoing) do
      if type(queue) == "table" then
        count = count + #queue
      end
    end
  end
  return count
end
