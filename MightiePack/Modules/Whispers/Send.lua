-- MightiePack / Modules / Whispers / Send.lua
--
-- Outgoing whispers (spec §11). Ported from WhisperMessenger v2.2.5
-- Core/Bootstrap/SendHandler.lua, SendParts.lua and Model/OutgoingDelivery.lua.
--
-- Gate order (Send.Handle) — A4: there is NO lock predicate and NO queued
-- state. §11.1:
--   1. Availability. BN needs a RESOLVED BattleTag (A2): a stored tag that
--      disagrees with the payload, or a resolved account whose tag differs,
--      aborts. Unavailable => status "Send unavailable", no record, false.
--   2. Normalize text: P1 sends text as typed — no quest-link rewrite
--      (D4: clickable quest links degrade to plain text until WMQL/P3).
--   3. Split (§11.4). Parts => long-send path (§11.2).
--   4. Single send: wireId, Pending.Record BEFORE the gateway call, send.
--      A gateway-reported failure pops the pending entry and records
--      `delivery = "failed"`.
--
-- A3: no wire protocol. Pending-based pairing of our OWN sent parts is the
-- whole of it — no WMRX, no manifest, no receiver reassembly.
-- D4: text goes out as typed.
--
-- OutgoingDelivery lives here (spec §4 has no OutgoingDelivery.lua): the
-- delivery record shape, the read-only bubble action lists (failed =>
-- Retry/Discard, blocked => Discard only — never Send-now) and Discard's
-- activity recompute.

local _, pkg = ...
pkg = pkg or {}
local W = pkg.Whispers or {}
pkg.Whispers = W

local Identity = W.Identity
local TextLimits = W.TextLimits
local MessageSplit = W.MessageSplit
local Store = W.Store
local Transport = W.Transport
local Pending = W.Pending
local Comm = W.Comm

-- A comm-channel call from the send path must never cost a whisper: pcall'd
-- and resolved at call time (the channel is optional to the chat path).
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

local Send = {}
W.Send = Send

-- ── OutgoingDelivery ────────────────────────────────────────────────────────
local OutgoingDelivery = {}
Send.OutgoingDelivery = OutgoingDelivery

-- `delivery` on a stored outgoing line is only ever "failed" (the game
-- positively reported the whisper undeliverable) or "blocked" (legacy, never
-- sent). A normal send has NO delivery field. A4: "queued" does not exist.
local STATUS = {
  blocked = "notSent",
  failed = "notSent",
}

function OutgoingDelivery.Status(message)
  if type(message) ~= "table" or message.direction ~= "out" then
    return nil
  end
  return STATUS[message.delivery]
end

-- Read-only action lists shared across every bubble render. A4: no send_now.
local DISCARD_ONLY = { "discard" }
local RETRY_OR_DISCARD = { "retry", "discard" }
local NO_ACTIONS = {}

function OutgoingDelivery.Actions(message)
  local status = OutgoingDelivery.Status(message)
  if status == "notSent" then
    if message.delivery == "failed" then
      return RETRY_OR_DISCARD
    end
    return DISCARD_ONLY
  end
  return NO_ACTIONS
end

local function lastChatLine(messages)
  for index = #messages, 1, -1 do
    if messages[index].kind ~= "system" then
      return messages[index]
    end
  end
  return nil
end

-- After a line is removed the record describes the newest lines left: the
-- preview shows the newest line; the activity time comes from the newest chat
-- line (system lines are not activity). With no chat line left the
-- conversation keeps its age so retention can still expire it.
local function refreshActivity(conversation, messages)
  local last = messages[#messages]
  conversation.lastPreview = last and last.text or nil
  local chat = lastChatLine(messages)
  if chat then
    conversation.lastActivityAt = chat.lastSeenAt or chat.sentAt
    conversation.lastActivityLineID = chat.lineID
  else
    conversation.lastActivityLineID = nil
  end
end

local function refreshIncoming(conversation, messages)
  local MessageMetadata = Store.MessageMetadata
  for index = #messages, 1, -1 do
    if MessageMetadata.IsIncomingUser(messages[index]) then
      MessageMetadata.ApplyIncoming(conversation, messages[index])
      return
    end
  end
  conversation.lastIncomingPreview, conversation.lastIncomingAt, conversation.lastIncomingLineID = nil, nil, nil
  conversation.lastIncomingSender = nil
end

function OutgoingDelivery.Remove(store, conversationKey, message)
  local conversation = Store.Find(store, conversationKey)
  if conversation == nil or message == nil then
    return false
  end
  local messages = conversation.messages or {}
  for index = #messages, 1, -1 do
    if messages[index] == message then
      table.remove(messages, index)
      refreshActivity(conversation, messages)
      if Store.MessageMetadata.IsIncomingUser(message) then
        refreshIncoming(conversation, messages)
      end
      return true
    end
  end
  return false
end

-- Ids stay unique for records built in the same second.
local recordSequence = 0

-- fields: the send payload (target, displayName, channel, guid, text, ...).
-- profileId is the writing character (rt.localProfileId), so "You — <char>"
-- survives relogging to another character.
function OutgoingDelivery.BuildRecord(rt, fields, now, delivery, reason)
  recordSequence = recordSequence + 1
  return {
    id = tostring(now) .. "-" .. recordSequence,
    direction = "out",
    kind = "user",
    text = fields.text,
    sentAt = now,
    guid = fields.guid,
    target = fields.target,
    playerName = fields.displayName or fields.playerName or fields.target,
    channel = fields.channel or "WOW",
    bnetAccountID = fields.bnetAccountID,
    -- W-06: the failed/blocked record carries the BattleTag it was addressed
    -- to, so a Battle.net Retry does not lean on conversation.battleTag alone.
    battleTag = fields.battleTag,
    gameAccountName = fields.gameAccountName,
    replyTo = fields.replyTo,
    delivery = delivery,
    blockedReason = reason,
    profileId = rt and rt.localProfileId or nil,
  }
end

-- ── Wire ids (session-local pairing only — A3) ──────────────────────────────
local BASE36_DIGITS = "0123456789abcdefghijklmnopqrstuvwxyz"

local function base36(value)
  local n = math.floor(tonumber(value) or 0)
  if n < 0 then
    n = 0
  end
  if n == 0 then
    return "0"
  end
  local digits = {}
  while n > 0 do
    local remainder = n % 36
    digits[#digits + 1] = string.sub(BASE36_DIGITS, remainder + 1, remainder + 1)
    n = math.floor(n / 36)
  end
  return string.reverse(table.concat(digits))
end

-- M-04c: used wireIds live in a session hash set on the runtime
-- (rt.usedWireIds, built from the store once and keyed by the store table
-- it was built from, so swapping rt.store rebuilds it). NewWireId bumps
-- against the set instead of scanning every conversation and message on
-- every send. Malformed records (non-table conversations / messages) are
-- guarded out of the build scan and never raise.
local function ensureUsedWireIds(rt)
  if type(rt) ~= "table" then
    return nil
  end
  if type(rt.usedWireIds) == "table" and rt.usedWireIdsStore == rt.store then
    return rt.usedWireIds
  end
  local used = {}
  if type(Store) == "table" and type(Store.ForEachConversation) == "function" and type(rt.store) == "table" then
    Store.ForEachConversation(rt.store, function(_, conversation)
      if type(conversation) == "table" and type(conversation.messages) == "table" then
        for _, message in ipairs(conversation.messages) do
          if type(message) == "table" and type(message.wireId) == "string" then
            used[message.wireId] = true
          end
        end
      end
    end)
  end
  -- Collect wireIds currently referenced by active expectations so a store
  -- swap never drops an in-flight reservation even if its id happens to exist
  -- in the new store, and already-persisted ids can be pruned cleanly.
  local activeExpect = nil
  if type(rt.commExpect) == "table" then
    for _, list in pairs(rt.commExpect) do
      if type(list) == "table" then
        for _, item in ipairs(list) do
          if type(item) == "table" and type(item.wireId) == "string" then
            if activeExpect == nil then
              activeExpect = {}
            end
            activeExpect[item.wireId] = true
          end
        end
      end
    end
  end
  -- #486 note 3: ids reserved before their line exists (a queued Comm
  -- announcement) are folded in — the store scan cannot see them.
  -- Ids already persisted in rt.store (and not held by an active expectation)
  -- are pruned from rt.reservedWireIds so the table stays bounded.
  if type(rt.reservedWireIds) == "table" then
    for reservedId in pairs(rt.reservedWireIds) do
      if used[reservedId] then
        if activeExpect == nil or not activeExpect[reservedId] then
          rt.reservedWireIds[reservedId] = nil
        end
      else
        used[reservedId] = true
      end
    end
  end
  if activeExpect ~= nil then
    for expectId in pairs(activeExpect) do
      used[expectId] = true
    end
  end
  rt.usedWireIds = used
  rt.usedWireIdsStore = rt.store
  return used
end

-- Records a wireId in the warm set. When the set is cold (or `reserve` is
-- true for an announced expectation whose whisper has not landed yet), the id
-- is also kept in rt.reservedWireIds so the next build folds it in and a mint
-- in between cannot reissue it.
function Send.RememberWireId(rt, wireId, reserve)
  if type(rt) ~= "table" or type(wireId) ~= "string" then
    return
  end
  local warm = type(rt.usedWireIds) == "table" and rt.usedWireIdsStore == rt.store
  if warm then
    rt.usedWireIds[wireId] = true
  end
  if reserve == true or not warm then
    if type(rt.reservedWireIds) ~= "table" then
      rt.reservedWireIds = {}
    end
    rt.reservedWireIds[wireId] = true
  end
end

-- Releases a reservation from rt.reservedWireIds once the expectation pairs
-- onto a stored line or expires. Leaves rt.usedWireIds intact so an id seen
-- in this session is still guarded against collision while the set is warm.
function Send.ReleaseWireId(rt, wireId)
  if type(rt) ~= "table" or type(wireId) ~= "string" then
    return
  end
  if type(rt.reservedWireIds) == "table" then
    rt.reservedWireIds[wireId] = nil
  end
end

-- base36(now) + base36(sequence), bumped until unique against the session
-- used-wireId set.
function Send.NewWireId(rt)
  local used = ensureUsedWireIds(rt)
  local now = type(rt.now) == "function" and rt.now() or 0
  local sequence = (tonumber(rt.messageReactionWireSequence) or 0) + 1
  rt.messageReactionWireSequence = sequence
  local id = base36(now) .. "-" .. base36(sequence)
  while used ~= nil and used[id] do
    sequence = sequence + 1
    rt.messageReactionWireSequence = sequence
    id = base36(now) .. "-" .. base36(sequence)
  end
  if used ~= nil then
    used[id] = true
  end
  return id
end

-- ── Splitting ───────────────────────────────────────────────────────────────
local function partBytesFor(channel)
  if channel == "BN" then
    return TextLimits.BNET_PART_BYTES
  end
  return TextLimits.MESSAGE_MAX_BYTES
end
Send.PartBytesFor = partBytesFor

-- The parts of payload.text, or nil when it fits one whisper.
function Send.SplitParts(payload)
  local text = payload and payload.text
  if type(text) ~= "string" then
    return nil
  end
  local partBytes = partBytesFor(payload.channel)
  if #text <= partBytes then
    return nil
  end
  if (payload.channel or "WOW") == "BN" then
    -- A Battle.net whisper carries a whole long message in ONE part: there
    -- is nothing to split into, so an over-long BN text is one oversize part
    -- (and the send path refuses it rather than guessing).
    return { { text = text } }
  end
  return MessageSplit.Split(text, partBytes)
end

-- ── Transport + delivery bookkeeping ───────────────────────────────────────
local function transmit(rt, payload, text)
  if (payload.channel or "WOW") == "BN" then
    return Transport.SendBattleNetWhisper(rt.bnetApi, payload.bnetAccountID, text)
  end
  -- Called directly, never under pcall (spec §0.4).
  Transport.SendCharacterWhisper(rt.chatApi, payload.target, text)
  return true
end

local function playSentSound(rt)
  if type(W.PlaySentSound) == "function" then
    W.PlaySentSound(rt)
  end
end

local function refresh(rt)
  if type(rt.refreshWindow) == "function" then
    rt.refreshWindow()
  end
end

-- Record an unsent outgoing line (delivery "failed" or "blocked"). Returns
-- the stored record.
function Send.RecordDelivery(rt, payload, delivery, reason)
  if type(payload) ~= "table" or payload.conversationKey == nil then
    return nil
  end
  local now = type(rt.now) == "function" and rt.now() or 0
  local record = OutgoingDelivery.BuildRecord(rt, payload, now, delivery, reason)
  Store.AppendOutgoing(rt.store, payload.conversationKey, record)
  return record
end

local function popPending(rt, conversationKey)
  local pending = rt.pendingOutgoing and rt.pendingOutgoing[conversationKey]
  if type(pending) == "table" and #pending > 0 then
    table.remove(pending, #pending)
    if #pending == 0 then
      rt.pendingOutgoing[conversationKey] = nil
    end
  end
end

-- ── Battle.net target (A2) ──────────────────────────────────────────────────
local function isBattleTag(value)
  return type(value) == "string" and string.match(value, "^[^#]+#%d+$") ~= nil
end

-- Resolves the live bnetIDAccount for a Battle.net send and fills
-- payload.bnetAccountID. False (plus the short reason the composer status line
-- shows, W-01) when there is no resolved BattleTag, when the tags disagree, or
-- when no account id can be resolved.
function Send.PrepareBattleNetTarget(rt, payload, conversationKey)
  local conversation = Store.Find(rt.store, conversationKey)
  local storedBattleTag = conversation and conversation.battleTag or nil
  local payloadBattleTag = payload.battleTag
  if Transport.TagsDiffer(storedBattleTag, payloadBattleTag) then
    return false, "BattleTag mismatch"
  end
  local expectedBattleTag = storedBattleTag or payloadBattleTag
  if expectedBattleTag == nil and isBattleTag(payload.displayName) then
    expectedBattleTag = payload.displayName
  end
  if expectedBattleTag == nil then
    return false, "BattleTag not resolved"
  end

  local oldBnetAccountID = payload.bnetAccountID or (conversation and conversation.bnetAccountID)
  local guid = payload.guid or (conversation and conversation.guid)

  local accountInfo
  if oldBnetAccountID ~= nil then
    accountInfo = Transport.ResolveAccountInfo(rt.bnetApi, oldBnetAccountID, guid, expectedBattleTag)
  end
  if accountInfo ~= nil and accountInfo.battleTag ~= nil
    and not Transport.TagsEqual(accountInfo.battleTag, expectedBattleTag) then
    -- Stored tag and the resolved account disagree: abort, never mis-address.
    return false, "BattleTag mismatch"
  end
  if accountInfo == nil then
    accountInfo = Transport.ResolveFriendByBattleTag(rt.bnetApi, expectedBattleTag, guid)
  end
  if accountInfo ~= nil and accountInfo.battleTag ~= nil
    and not Transport.TagsEqual(accountInfo.battleTag, expectedBattleTag) then
    return false, "BattleTag mismatch"
  end

  local resolvedBnetAccountID
  if accountInfo ~= nil then
    resolvedBnetAccountID = Transport.SanitizeAccountID(accountInfo.bnetAccountID)
  end
  if type(resolvedBnetAccountID) ~= "number" then
    -- The session map battleTag -> live bnetIDAccount (A2).
    resolvedBnetAccountID = Transport.ResolveBattleNetIDForTag(rt, expectedBattleTag)
  end
  if type(resolvedBnetAccountID) ~= "number" then
    return false, "BattleTag not resolved"
  end

  payload.bnetAccountID = resolvedBnetAccountID
  if conversation then
    conversation.bnetAccountID = resolvedBnetAccountID
  end
  Transport.RememberBnetID(rt.bnetIDByBattleTag, expectedBattleTag, resolvedBnetAccountID)
  return true
end

-- ── Long sends (our own parts only — A3) ────────────────────────────────────
function Send.SendLong(rt, payload, parts)
  local partBytes = partBytesFor(payload.channel)
  if MessageSplit.HasOversizePart(parts, partBytes) then
    -- An uncuttable over-limit unit: send nothing, record the whole text as
    -- failed.
    Send.RecordDelivery(rt, payload, "failed", "Message too long")
    refresh(rt)
    return false
  end
  local wireId = payload.wireId or Send.NewWireId(rt)
  payload.wireId = wireId
  Send.RememberWireId(rt, wireId)
  local partCount = #parts
  -- Tell a known pack peer how many whispers make up this one message (the
  -- manifest names the wire id, the part count and the joins) — the receiver
  -- reassembles the parts into ONE stored line. A non-pack recipient gets
  -- nothing extra: the plain whispers are exactly what they were before.
  commCall("AnnounceParts", rt, payload.conversationKey, wireId, parts)
  for index, part in ipairs(parts) do
    Pending.Record(rt, payload, part.text, {
      wireId = wireId,
      replyTo = payload.replyTo,
      partIndex = index,
      partCount = partCount,
      join = part.join,
      fullText = payload.text,
    })
    if not transmit(rt, payload, part.text) then
      Pending.DropWire(rt, wireId)
      Send.RecordDelivery(rt, payload, "failed", "Send failed")
      refresh(rt)
      return false
    end
  end
  playSentSound(rt)
  refresh(rt)
  return true
end

-- ── Card 4: group / channel sends ───────────────────────────────────────────
-- Threads send on the client's own channels, directly, never split, never
-- queued, never via the comm channel. Refusals land in the shipped status
-- band with the short reason.
local THREAD_SEND_TYPES = { GUILD = true, OFFICER = true, PARTY = true, RAID = true, CHANNEL = true }

local function channelIndexFor(rt, payload, conversation)
  local baseName = payload.channelBaseName or (conversation and conversation.channelBaseName)
  local getChannelName = (rt and rt.getChannelName) or rawget(_G, "GetChannelName")
  if type(baseName) ~= "string" or baseName == "" or type(getChannelName) ~= "function" then
    return nil
  end
  local ok, id = pcall(getChannelName, baseName)
  if ok and type(id) == "number" and id > 0 then
    return id
  end
  return nil
end

local function refuse(rt, conversationKey, reason)
  rt.sendStatusByConversation = type(rt.sendStatusByConversation) == "table" and rt.sendStatusByConversation or {}
  rt.sendStatusByConversation[conversationKey] = Transport.FromStatus("Send unavailable", reason)
  refresh(rt)
  return false
end

local function threadReadOnly(rt, conversationKey, conversation)
  local Actions = W.Actions
  if type(Actions) == "table" and type(Actions.ThreadReadOnly) == "function" then
    local ok, readOnly = pcall(Actions.ThreadReadOnly, rt, conversationKey)
    if ok and readOnly then
      return true
    end
  end
  return false
end

function Send.HandleThread(rt, payload, conversationKey)
  -- Read-only outranks every other refusal (the A-2 rule).
  if threadReadOnly(rt, conversationKey, payload) then
    return refuse(rt, conversationKey, "Read-only")
  end
  if #payload.text > TextLimits.MESSAGE_MAX_BYTES then
    return refuse(rt, conversationKey, "Message too long")
  end
  if not Transport.CanSendGroupSay(rt.chatApi) then
    return refuse(rt, conversationKey, "No sender API")
  end
  local channelIndex
  if payload.channel == "CHANNEL" then
    channelIndex = channelIndexFor(rt, payload, Store.Find(rt.store, conversationKey))
    if channelIndex == nil then
      return refuse(rt, conversationKey, "Not in this channel")
    end
  end
  Transport.SendGroupSay(rt.chatApi, payload.channel, payload.text, channelIndex)
  rt.sendStatusByConversation = type(rt.sendStatusByConversation) == "table" and rt.sendStatusByConversation or {}
  rt.sendStatusByConversation[conversationKey] = nil
  playSentSound(rt)
  refresh(rt)
  return true
end

-- ── Send.Handle ─────────────────────────────────────────────────────────────
function Send.Handle(rt, payload)
  if type(rt) ~= "table" or type(payload) ~= "table" then
    return false
  end
  local text = payload.text
  if type(text) ~= "string" or TextLimits.Trim(text) == nil then
    return false
  end
  local channel = payload.channel or "WOW"
  payload.channel = channel

  local conversationKey = payload.conversationKey
  if conversationKey == nil then
    local contact
    if channel == "BN" then
      contact = Identity.FromBattleNet(payload.bnetAccountID, payload.accountInfo or payload)
    else
      contact = Identity.FromWhisper(payload.displayName or payload.target, payload.guid, payload)
    end
    conversationKey = Identity.BuildConversationKey(rt.localProfileId, contact.contactKey)
    payload.conversationKey = conversationKey
  end

  -- Card 4: group / channel thread sends take the thread branch before the
  -- whisper availability checks (no split, no pending, no comm).
  if THREAD_SEND_TYPES[channel] == true and Identity ~= nil
    and type(Identity.IsThreadKey) == "function" and Identity.IsThreadKey(conversationKey) then
    return Send.HandleThread(rt, payload, conversationKey)
  end

  -- 0. Bundle A-2: another character's history is read-only — never send into
  -- a thread that belongs to a different character (the Window also hides the
  -- composer and refuses the send; this is the send path's own gate).
  if type(Identity) == "table" and type(Identity.IsForeignCharacterConversation) == "function" then
    local stored = type(rt.store) == "table" and Store.Find(rt.store, conversationKey) or nil
    local okForeign, foreign = pcall(Identity.IsForeignCharacterConversation, conversationKey,
      stored, rt.localProfileId)
    if okForeign and foreign then
      return false
    end
  end

  -- 0b. Moderation: a blocked player is read-only until unblocked — the send
  -- is refused with the same W-01 status line the Window paints its read-only
  -- notice from (the Window also hides the composer for a blocked thread).
  local Moderation = W.Moderation
  if type(Moderation) == "table" and type(Moderation.IsConversationBlocked) == "function" then
    local stored = type(rt.store) == "table" and Store.Find(rt.store, conversationKey) or nil
    local okBlock, blocked = pcall(Moderation.IsConversationBlocked, rt, conversationKey, stored)
    if okBlock and blocked then
      return refuse(rt, conversationKey, "Blocked")
    end
  end

  -- 1. Availability — and, when it refuses, the short reason the window shows
  -- under the composer (W-01): a Battle.net target that cannot be addressed
  -- ("BattleTag mismatch" / "BattleTag not resolved") against a client with no
  -- sender function ("No sender API").
  local available, reason
  if channel == "BN" then
    available, reason = Send.PrepareBattleNetTarget(rt, payload, conversationKey)
    if available then
      available = Transport.CanSendBattleNetWhisper(rt.bnetApi)
      if not available then
        reason = "No sender API"
      end
    end
  else
    available = Transport.CanSendCharacterWhisper(rt.chatApi)
    if not available then
      reason = "No sender API"
    end
  end
  rt.sendStatusByConversation = type(rt.sendStatusByConversation) == "table" and rt.sendStatusByConversation or {}
  if not available then
    rt.sendStatusByConversation[conversationKey] = Transport.FromStatus("Send unavailable", reason)
    refresh(rt)
    return false
  end
  rt.sendStatusByConversation[conversationKey] = nil

  -- 2b. The comm channel (Comm.lua): hello a contact not yet known to run
  -- the pack (the answer is the "(Uses MP)" badge). A known peer is left
  -- alone — Hello no-ops while live presence stands.
  commCall("Hello", rt, conversationKey)

  -- 2. Normalize text: as typed (D4).
  payload.text = text

  -- 3. Split
  local parts = Send.SplitParts(payload)
  if parts ~= nil then
    return Send.SendLong(rt, payload, parts)
  end

  -- 4. Single send
  local wireId = payload.wireId or Send.NewWireId(rt)
  payload.wireId = wireId
  Send.RememberWireId(rt, wireId)
  -- Announce the wire id (with the text's fingerprint) to a known pack peer,
  -- so its Seen receipt and its reactions can name this line. A non-pack
  -- contact gets nothing extra.
  commCall("AnnounceIdentity", rt, conversationKey, wireId, text)
  Pending.Record(rt, payload, text, { wireId = wireId, replyTo = payload.replyTo })
  if not transmit(rt, payload, text) then
    popPending(rt, conversationKey)
    Send.RecordDelivery(rt, payload, "failed", "Send failed")
    refresh(rt)
    return false
  end
  playSentSound(rt)
  refresh(rt)
  return true
end

-- ── Bubble actions (engine side; P1b binds the buttons) ─────────────────────
-- Retry re-enters Send.Handle with the stored fields; when the gateway takes
-- it the failed line is removed (the echo records the real one).
function Send.Retry(rt, conversationKey, message)
  if type(rt) ~= "table" or type(message) ~= "table" then
    return false
  end
  local conversation = Store.Find(rt.store, conversationKey)
  local payload = {
    conversationKey = conversationKey,
    channel = message.channel or (conversation and conversation.channel) or "WOW",
    target = message.target,
    displayName = message.playerName,
    guid = message.guid,
    bnetAccountID = message.bnetAccountID,
    -- W-06: the tag the failed record carried, so the retry can address a
    -- Battle.net friend even when conversation.battleTag is missing.
    battleTag = message.battleTag,
    gameAccountName = message.gameAccountName,
    replyTo = message.replyTo,
    text = message.text,
  }
  local ok = Send.Handle(rt, payload)
  if ok then
    OutgoingDelivery.Remove(rt.store, conversationKey, message)
  end
  return ok
end

-- Discard removes the line and recomputes activity/previews from the rest.
function Send.Discard(rt, conversationKey, message)
  if type(rt) ~= "table" then
    return false
  end
  local removed = OutgoingDelivery.Remove(rt.store, conversationKey, message)
  if removed then
    refresh(rt)
  end
  return removed
end
