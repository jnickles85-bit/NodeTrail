-- MightiePack / Modules / Whispers / Comm.lua
--
-- The MightiePack addon comm channel (prefix "MPWH"): the side channel between
-- two clients that both run MightiePack, the way WhisperMessenger's WMRX
-- channel works between two WhisperMessenger clients. WhisperMessenger parity
-- FOUNDATION card (Dec 28 2026, card t_7d645fda):
--   * presence — the "(Uses MP)" badge and the "(Invite)" hint (a hello /
--     capability handshake whose answer proves the contact runs the pack);
--   * true Seen receipts for pack peers (the plain-text local-inference Seen
--     stays exactly as it was for everyone else);
--   * typing-indicator transport ("typing…");
--   * reactions transport + storage (UI: the composer-extras card's
--     per-message menu, Window.lua);
--   * one-message reassembly of a long whisper on the pack receiver;
--   * the restricted-state step-aside behind the W-12 seam (rt.isRestricted).
--
-- ── WIRE FORMAT (version 1) ─────────────────────────────────────────────────
-- Prefix:  MPWH — registered with C_ChatInfo.RegisterAddonMessagePrefix.
-- Channel: WHISPER only. Character whispers go out with
--          C_ChatInfo.SendAddonMessage(prefix, payload, "WHISPER", target);
--          Battle.net contacts use the client's Battle.net game-data channel
--          (C_BattleNet.SendGameData / BNSendGameData) when the client has
--          one. On receive, a CHAT_MSG_ADDON must carry channel "WHISPER" (any
--          other channel is ignored); the BN_CHAT_MSG_ADDON event is its own
--          event (a game-data payload, not a chat channel), so the channel
--          the client reports there is not filtered — the prefix is the gate.
-- Frame:   "1|<TYPE>|<fields...>" — fields joined with "|". Anything that does
--          not parse, carries another version, another prefix or another
--          channel is dropped silently: never an error, never a Lua throw.
--
--   1|H|<caps>                 hello / capability handshake. <caps> is a
--                              decimal bit mask: 1 presence, 2 seen receipts,
--                              4 typing, 8 reactions, 16 long-whisper parts
--                              (v1 speaks 31). Sent when a thread is opened or
--                              whispered and no live presence is known; the
--                              peer answers with its own hello, and that
--                              answer is the "(Uses MP)" badge. A peer that
--                              never answers carries the "(Invite)" hint.
--   1|I|<wireId>|<fp>          identity: the whisper from the sender whose text
--                              fingerprints to <fp> carries this wire id. The
--                              receiver stamps it on its stored line so its See
--                              receipt (1|S) can name the message. Sent only
--                              while trueSeenReceipts is on (the toggle's "off
--                              = nothing sent on the channel": the long-whisper
--                              manifest carries its own wire id, so merge does
--                              not need it, and a reaction falls back to the
--                              message's stored id).
--   1|M|<wireId>|<n>|<joins>|<fp1>,<fp2>,…  (one fingerprint per part)
--                              long-whisper manifest: the next <n> whispers from
--                              the sender are parts 1..n of ONE message sharing
--                              <wireId>; <joins> has one char per part 2..n
--                              ("s" = a space joins that part, "n" = a hard
--                              cut) and <fp1>,… is each part's text fingerprint
--                              in order. The receiver stamps the parts and
--                              merges them into ONE stored line. The whispers
--                              themselves are unchanged — a non-pack recipient
--                              sees the client's own splitting, as before.
--   1|T|1 / 1|T|0              typing started / stopped. Receiver TTL 6 s; the
--                              sender re-sends at most once per 3 s.
--   1|S|<wireId>               Seen receipt: the outgoing message with this
--                              wire id has been read by the peer.
--   1|R|<S|D>|<messageId>|<key>|<sender>
--                              reaction set (S) / remove (D) on <messageId>
--                              (the message's wireId when it carries one, else
--                              its stored id) with emoji key <key> by <sender>.
--
-- <fp> is an 8-hex-digit fingerprint of the whisper's text (djb2, mod 2^31),
-- so a side message pairs with its whisper whether it arrives before OR after
-- it: the receiver matches the fingerprint against the recent unpaired
-- incoming lines instead of trusting event order (the client queues addon
-- messages behind its own throttle, so either order happens in game).
--
-- Limits (refused on send, ignored on receive):
--   payload 1..255 bytes (the client's addon-message cap) · wire id 1..32 of
--   [A-Za-z0-9-] · message id 1..48 of [A-Za-z0-9_.:-] · emoji key 1..24 of
--   [A-Za-z0-9_-] · sender 1..48 of [A-Za-z0-9#_-] · part count 2..8.
-- Rate limit: a token bucket per target — 4 tokens, one refilled every 2 s.
--   Anything over the limit is dropped (never queued) and counted in
--   rt.commStats.rateLimited.
-- TTLs: presence 300 s (a client that goes quiet stops counting as a pack
--   user); typing 6 s on the receiver (re-send every 3 s while typing);
--   side-message pairing 15 s (an identity / manifest only pairs with a
--   whisper that arrives inside that window); a client-refused send holds
--   "restricted" for 30 s.
--
-- ── RESTRICTED STATE (item 8 — the W-12 seam) ──────────────────────────────
-- Comm.IsRestricted(rt) is what Core.BuildRuntime's rt.isRestricted now calls
-- (it used to be hardcoded false; Filters.Sync reads it at Filters.lua:137-
-- 146). It answers YES from, in order: the cached ADDON_RESTRICTION_STATE_CHANGED
-- state for the types that block addon whisper traffic (Encounter,
-- ChallengeMode, PvPMatch, Chat); the client's own predicate
-- C_RestrictedActions.IsAddOnRestrictionActive(type) when it exists; the
-- client's chat-messaging lockdown C_ChatInfo.InChatMessagingLockdown(); and a
-- send the client refused with a restriction-like error (held 30 s). It is
-- FAIL-OPEN: a missing API, a throw or a secret answer all read as "not
-- restricted". While restricted: nothing is sent on the channel, the chat
-- filters step aside (whispers fall through to the default chat) and an open
-- typing indicator is dropped; when the state goes inactive the filters
-- re-sync and the channel resumes.

local _, pkg = ...
pkg = pkg or {}
local W = pkg.Whispers or {}
pkg.Whispers = W

local Identity = W.Identity
local Store = W.Store
local Transport = W.Transport

local Comm = {}
W.Comm = Comm

-- ── Constants ───────────────────────────────────────────────────────────────
Comm.PREFIX = "MPWH"
Comm.VERSION = "1"
Comm.MAX_PAYLOAD_BYTES = 255
Comm.MAX_PARTS = 8
Comm.CAPABILITY_BITS = 31
Comm.CAPS = { presence = 1, seen = 2, typing = 4, reactions = 8, parts = 16 }
Comm.PRESENCE_TTL = 300
Comm.HELLO_INTERVAL = 120
Comm.TYPING_TTL = 6
Comm.TYPING_RESEND_INTERVAL = 3
Comm.PART_TTL = 15
Comm.RATE_BUCKET_SIZE = 4
Comm.RATE_REFILL_SECONDS = 2
Comm.RESTRICTED_HOLD_SECONDS = 30

-- The user-facing words the window paints (pack tokens only; no bare colours).
Comm.BADGE_PEER = "(Uses MP)"
Comm.BADGE_INVITE = "(Invite)"
Comm.TYPING_TEXT = "typing…"

-- Enum.AddOnRestrictionType values that block addon whisper traffic, and the
-- Enum.AddOnRestrictionState numbers: Inactive 0, Activating 1, Active 2.
Comm.RESTRICTION_TYPES = { 1, 2, 3, 5 }
Comm.RESTRICTION_INACTIVE = 0
Comm.RESTRICTION_STATES_ACTIVE = { [1] = true, [2] = true }

Comm.EVENTS = {
  "CHAT_MSG_ADDON",
  "BN_CHAT_MSG_ADDON",
  "ADDON_RESTRICTION_STATE_CHANGED",
}

-- ── Small shared readers ────────────────────────────────────────────────────
local function nowOf(rt)
  if type(rt) == "table" and type(rt.now) == "function" then
    local ok, value = pcall(rt.now)
    if ok and type(value) == "number" then
      return value
    end
  end
  return 0
end

-- A secret value (12.0) is never inspected: treated as absent.
local function isSecret(value)
  local issecretvalue = rawget(_G, "issecretvalue")
  if type(issecretvalue) ~= "function" then
    return false
  end
  local ok, secret = pcall(issecretvalue, value)
  return (not ok) or secret == true
end

local function statsOf(rt)
  if type(rt.commStats) ~= "table" then
    rt.commStats = {}
  end
  return rt.commStats
end

local function bump(rt, name)
  local stats = statsOf(rt)
  stats[name] = (tonumber(stats[name]) or 0) + 1
end

-- ── Token validation ────────────────────────────────────────────────────────
-- Every field that crosses the wire is a bounded ASCII token; anything else
-- is refused on send and ignored on receive.
local function isToken(value, maxLength, pattern)
  if type(value) ~= "string" or value == "" or #value > maxLength then
    return false
  end
  return string.match(value, pattern) ~= nil
end

local function isWireId(value)
  return isToken(value, 32, "^[%w%-]+$")
end
Comm.IsWireId = isWireId

local function isMessageId(value)
  return isToken(value, 48, "^[%w_%-%.:]+$")
end

local function isEmojiKey(value)
  return isToken(value, 24, "^[%w_%-]+$")
end

local function isSenderToken(value)
  -- B-04: WoW Forever names are "First Surname", so the sender field
  -- carries a space. Admit any trimmed 1..48-byte string that is not
  -- the `|` frame delimiter and holds no ASCII control character
  -- (`%z\001-\031\127`; Lua 5.1 stops pattern parsing at a literal NUL,
  -- and `%c` can reject UTF-8 continuation bytes 0x80-0x9F under some
  -- C locales). The other isToken validators stay ASCII-strict — only
  -- senders widen.
  if type(value) ~= "string" then
    return false
  end
  local trimmed = (string.gsub(value, "^%s+", ""):gsub("%s+$", ""))
  if trimmed == "" or #trimmed > 48 then
    return false
  end
  return string.match(trimmed, "^[^|%z\001-\031\127]+$") ~= nil
end

local function trimName(value)
  if type(value) ~= "string" then
    return nil
  end
  local trimmed = (string.gsub(value, "^%s+", ""):gsub("%s+$", ""))
  if trimmed == "" then
    return nil
  end
  return trimmed
end

-- ── Text fingerprints ───────────────────────────────────────────────────────
-- djb2 over the bytes, kept under 2^31 so the format is an 8-hex string on
-- every Lua 5.1 build (a 32-bit signed lua_Integer cannot hold 2^32-1 on
-- Windows). Only ever called on text that already passed Ingest's secret
-- guard: a secret string is never measured.
local FINGERPRINT_MOD = 2147483648

local function fingerprint(text)
  if type(text) ~= "string" then
    return "00000000"
  end
  local hash = 5381
  for index = 1, #text do
    hash = (hash * 33 + string.byte(text, index)) % FINGERPRINT_MOD
  end
  return string.format("%08x", math.floor(hash))
end
Comm.Fingerprint = fingerprint

local function isFingerprint(value)
  return type(value) == "string" and string.match(value, "^%x%x%x%x%x%x%x%x$") ~= nil
end
Comm.IsFingerprint = isFingerprint

-- ── Encoders ────────────────────────────────────────────────────────────────
function Comm.EncodeHello(caps)
  local value = tonumber(caps)
  if value == nil or value < 0 then
    value = Comm.CAPABILITY_BITS
  end
  return Comm.VERSION .. "|H|" .. tostring(math.floor(value))
end

function Comm.EncodeIdentity(wireId, sourceText)
  if not isWireId(wireId) then
    return nil
  end
  local payload = Comm.VERSION .. "|I|" .. wireId .. "|" .. fingerprint(sourceText)
  if #payload > Comm.MAX_PAYLOAD_BYTES then
    return nil
  end
  return payload
end

function Comm.EncodeTyping(active)
  if active then
    return Comm.VERSION .. "|T|1"
  end
  return Comm.VERSION .. "|T|0"
end

function Comm.EncodeSeen(wireId)
  if not isWireId(wireId) then
    return nil
  end
  return Comm.VERSION .. "|S|" .. wireId
end

function Comm.EncodeReaction(operation, messageId, emojiKey, sender)
  local code
  if operation == "remove" then
    code = "D"
  elseif operation == "set" then
    code = "S"
  else
    return nil
  end
  if not isMessageId(messageId) or not isEmojiKey(emojiKey) or not isSenderToken(sender) then
    return nil
  end
  -- The wire carries the trimmed sender: padded input still decodes
  -- to the same name, and no receiver has to re-trim to key on it.
  sender = trimName(sender)
  local payload = table.concat({ Comm.VERSION, "R", code, messageId, emojiKey, sender }, "|")
  if #payload > Comm.MAX_PAYLOAD_BYTES then
    return nil
  end
  return payload
end

-- partTexts: array of the parts' texts (1..n); joins: one char per part 2..n,
-- "s" (space) or "n" (hard cut). The fingerprints of every part ride the
-- manifest so the receiver can pair them in any arrival order.
function Comm.EncodeManifest(wireId, partTexts, joins)
  if not isWireId(wireId) then
    return nil
  end
  if type(partTexts) ~= "table" then
    return nil
  end
  local partCount = #partTexts
  if partCount < 2 or partCount > Comm.MAX_PARTS then
    return nil
  end
  if type(joins) ~= "string" or #joins ~= partCount - 1 or string.match(joins, "^[sn]+$") == nil then
    return nil
  end
  local prints = {}
  for index = 1, partCount do
    prints[index] = fingerprint(partTexts[index])
  end
  local payload = table.concat({
    Comm.VERSION, "M", wireId, tostring(partCount), joins, table.concat(prints, ","),
  }, "|")
  if #payload > Comm.MAX_PAYLOAD_BYTES then
    return nil
  end
  return payload
end

-- ── Decoder (strict, never throws) ──────────────────────────────────────────
local MAX_FIELDS = 8

local function splitFields(payload)
  local fields = {}
  local start = 1
  while true do
    local sep = string.find(payload, "|", start, true)
    if sep == nil then
      fields[#fields + 1] = string.sub(payload, start)
      return fields
    end
    fields[#fields + 1] = string.sub(payload, start, sep - 1)
    start = sep + 1
    if #fields >= MAX_FIELDS then
      return nil
    end
  end
end

function Comm.Decode(payload)
  if type(payload) ~= "string" or isSecret(payload) then
    return nil
  end
  if payload == "" or #payload > Comm.MAX_PAYLOAD_BYTES then
    return nil
  end
  local fields = splitFields(payload)
  if fields == nil or fields[1] ~= Comm.VERSION then
    return nil
  end
  local kind = fields[2]
  if kind == "H" then
    if #fields ~= 3 then
      return nil
    end
    -- Digits only: tonumber alone would accept "31\0garbage" or " 31".
    if string.match(fields[3], "^%d+$") == nil then
      return nil
    end
    local caps = tonumber(fields[3])
    if caps == nil or caps < 0 then
      return nil
    end
    return { type = "hello", caps = math.floor(caps) }
  end
  if kind == "I" then
    if #fields ~= 4 or not isWireId(fields[3]) or not isFingerprint(fields[4]) then
      return nil
    end
    return { type = "identity", wireId = fields[3], fingerprint = fields[4] }
  end
  if kind == "M" then
    if #fields ~= 6 then
      return nil
    end
    local wireId, countText, joins, printList = fields[3], fields[4], fields[5], fields[6]
    if not isWireId(wireId) or string.match(countText, "^%d+$") == nil then
      return nil
    end
    local partCount = tonumber(countText)
    if partCount < 2 or partCount > Comm.MAX_PARTS then
      return nil
    end
    if #joins ~= partCount - 1 or string.match(joins, "^[sn]+$") == nil then
      return nil
    end
    local fingerprints = {}
    for item in string.gmatch(printList .. ",", "([^,]*),") do
      if not isFingerprint(item) or #fingerprints >= partCount then
        return nil
      end
      fingerprints[#fingerprints + 1] = item
    end
    if #fingerprints ~= partCount then
      return nil
    end
    return {
      type = "manifest",
      wireId = wireId,
      partCount = partCount,
      joins = joins,
      fingerprints = fingerprints,
    }
  end
  if kind == "T" then
    if #fields ~= 3 then
      return nil
    end
    if fields[3] == "1" then
      return { type = "typing", active = true }
    end
    if fields[3] == "0" then
      return { type = "typing", active = false }
    end
    return nil
  end
  if kind == "S" then
    if #fields ~= 3 or not isWireId(fields[3]) then
      return nil
    end
    return { type = "seen", wireId = fields[3] }
  end
  if kind == "R" then
    if #fields ~= 6 then
      return nil
    end
    local operation
    if fields[3] == "S" then
      operation = "set"
    elseif fields[3] == "D" then
      operation = "remove"
    else
      return nil
    end
    if not isMessageId(fields[4]) or not isEmojiKey(fields[5]) or not isSenderToken(fields[6]) then
      return nil
    end
    return {
      type = "reaction",
      operation = operation,
      messageId = fields[4],
      key = fields[5],
      sender = trimName(fields[6]),
    }
  end
  return nil
end

-- ── Session state (never saved) ─────────────────────────────────────────────
function Comm.Prepare(rt)
  if type(rt) ~= "table" then
    return false
  end
  rt.commPresence = type(rt.commPresence) == "table" and rt.commPresence or {}
  rt.commTyping = type(rt.commTyping) == "table" and rt.commTyping or {}
  rt.commTypingOut = type(rt.commTypingOut) == "table" and rt.commTypingOut or {}
  rt.commHelloAt = type(rt.commHelloAt) == "table" and rt.commHelloAt or {}
  rt.commHelloReplyAt = type(rt.commHelloReplyAt) == "table" and rt.commHelloReplyAt or {}
  rt.commRate = type(rt.commRate) == "table" and rt.commRate or {}
  rt.commRestriction = type(rt.commRestriction) == "table" and rt.commRestriction or {}
  rt.commExpect = type(rt.commExpect) == "table" and rt.commExpect or {}
  statsOf(rt)
  return true
end

-- ── Prefix registration ─────────────────────────────────────────────────────
function Comm.RegisterPrefix(rt)
  if type(rt) ~= "table" then
    return false
  end
  if rt.commPrefixRegistered == true then
    return true
  end
  local api = rt.chatApi
  if type(api) ~= "table" or type(api.RegisterAddonMessagePrefix) ~= "function" then
    return false
  end
  local ok, result = pcall(api.RegisterAddonMessagePrefix, Comm.PREFIX)
  if ok and (result == nil or result == true or result == 0) then
    rt.commPrefixRegistered = true
    return true
  end
  return false
end

-- ── Restricted state (the W-12 seam) ────────────────────────────────────────
-- Fail-open: an absent API, a throw or a secret answer all mean "not
-- restricted", because an unknown state must never silence the module.
function Comm.IsRestricted(rt)
  if type(rt) ~= "table" then
    return false
  end
  local cache = rt.commRestriction
  if type(cache) == "table" then
    for _, restrictionType in ipairs(Comm.RESTRICTION_TYPES) do
      if Comm.RESTRICTION_STATES_ACTIVE[cache[restrictionType]] == true then
        return true
      end
    end
  end
  local restrictedApi = rawget(_G, "C_RestrictedActions")
  if type(restrictedApi) == "table" and type(restrictedApi.IsAddOnRestrictionActive) == "function" then
    for _, restrictionType in ipairs(Comm.RESTRICTION_TYPES) do
      local ok, active = pcall(restrictedApi.IsAddOnRestrictionActive, restrictionType)
      if ok and not isSecret(active) and active == true then
        return true
      end
    end
  end
  local api = rt.chatApi
  if type(api) == "table" and type(api.InChatMessagingLockdown) == "function" then
    local ok, locked = pcall(api.InChatMessagingLockdown)
    if ok and not isSecret(locked) and locked == true then
      return true
    end
  end
  local heldUntil = tonumber(rt.commRestrictedUntil)
  if heldUntil ~= nil and heldUntil > nowOf(rt) then
    return true
  end
  return false
end

-- ADDON_RESTRICTION_STATE_CHANGED: cache the state from the event payload
-- (never re-query the API during its own dispatch), then re-sync the chat
-- filters so the module steps aside / resumes through the one seam.
function Comm.NoteRestrictionEvent(rt, restrictionType, newState)
  if type(rt) ~= "table" then
    return false
  end
  Comm.Prepare(rt)
  if type(restrictionType) ~= "number" or type(newState) ~= "number" then
    return false
  end
  rt.commRestriction[math.floor(restrictionType)] = math.floor(newState)
  bump(rt, "restrictionEvents")
  if type(W.Filters) == "table" and type(W.Filters.Sync) == "function" then
    pcall(W.Filters.Sync, rt)
  end
  if Comm.IsRestricted(rt) then
    Comm.StopTyping(rt)
  end
  if type(rt.scheduleRefresh) == "function" then
    pcall(rt.scheduleRefresh, "comm")
  end
  return true
end

-- ── Sending: rate limit, restriction, client refusal ────────────────────────
local function takeToken(rt, target, now)
  local bucket = rt.commRate[target]
  if type(bucket) ~= "table" then
    bucket = { tokens = Comm.RATE_BUCKET_SIZE, at = now }
    rt.commRate[target] = bucket
  end
  local elapsed = now - (tonumber(bucket.at) or now)
  if elapsed > 0 then
    bucket.tokens = math.min(Comm.RATE_BUCKET_SIZE,
      (tonumber(bucket.tokens) or 0) + (elapsed / Comm.RATE_REFILL_SECONDS))
    bucket.at = now
  end
  if (tonumber(bucket.tokens) or 0) < 1 then
    return false
  end
  bucket.tokens = bucket.tokens - 1
  return true
end

-- A client that refuses a send with a restriction-shaped error is a real
-- restricted signal: hold it for RESTRICTED_HOLD_SECONDS. Anything else is a
-- plain failure and changes nothing.
local function noteSendFailure(rt, err, now)
  local text = string.lower(tostring(err or ""))
  if string.find(text, "restrict", 1, true) ~= nil
    or string.find(text, "locked", 1, true) ~= nil
    or string.find(text, "not allowed", 1, true) ~= nil then
    rt.commRestrictedUntil = now + Comm.RESTRICTED_HOLD_SECONDS
    return true
  end
  return false
end

local function sendable(rt, payload)
  if type(rt) ~= "table" then
    return false
  end
  if type(payload) ~= "string" or payload == "" or #payload > Comm.MAX_PAYLOAD_BYTES then
    return false
  end
  return true
end

function Comm.SendPayload(rt, target, payload)
  if not sendable(rt, payload) then
    return false
  end
  if type(target) ~= "string" or target == "" then
    return false
  end
  Comm.Prepare(rt)
  if Comm.IsRestricted(rt) then
    bump(rt, "restrictedDrops")
    return false
  end
  local api = rt.chatApi
  if type(api) ~= "table" or type(api.SendAddonMessage) ~= "function" or not Comm.RegisterPrefix(rt) then
    bump(rt, "noApi")
    return false
  end
  local now = nowOf(rt)
  if not takeToken(rt, target, now) then
    bump(rt, "rateLimited")
    return false
  end
  local ok, result = pcall(api.SendAddonMessage, Comm.PREFIX, payload, "WHISPER", target)
  if not ok then
    noteSendFailure(rt, result, now)
    bump(rt, "sendErrors")
    return false
  end
  if result == false or (type(result) == "number" and result ~= 0) then
    -- Interface 16001 answers a NUMBER (0 = ok, 3 = throttled, 9 = error),
    -- not a boolean: a nonzero number is a refusal, not a send (KI-2b).
    bump(rt, "sendRefused")
    return false
  end
  bump(rt, "sent")
  return true
end

function Comm.SendBattleNetPayload(rt, gameAccountID, payload)
  if not sendable(rt, payload) then
    return false
  end
  if type(gameAccountID) ~= "number" then
    return false
  end
  Comm.Prepare(rt)
  if Comm.IsRestricted(rt) then
    bump(rt, "restrictedDrops")
    return false
  end
  local send
  local api = type(rt) == "table" and rt.bnetApi or nil
  local globalApi = rawget(_G, "C_BattleNet")
  if type(api) == "table" and type(api.SendGameData) == "function" then
    send = api.SendGameData
  elseif type(globalApi) == "table" and type(globalApi.SendGameData) == "function" then
    send = globalApi.SendGameData
  else
    send = rawget(_G, "BNSendGameData")
  end
  if type(send) ~= "function" then
    bump(rt, "noApi")
    return false
  end
  local now = nowOf(rt)
  local bucketKey = "bn:" .. tostring(gameAccountID)
  if not takeToken(rt, bucketKey, now) then
    bump(rt, "rateLimited")
    return false
  end
  local ok, err = pcall(send, gameAccountID, Comm.PREFIX, payload)
  if not ok then
    noteSendFailure(rt, err, now)
    bump(rt, "sendErrors")
    return false
  end
  if err == false or (type(err) == "number" and err ~= 0) then
    -- SendGameData answered a clean refusal: not a send, not an error. On
    -- Interface 16001 the refusal is a nonzero NUMBER (3 = throttled,
    -- 9 = error), not false (KI-2b).
    bump(rt, "sendRefused")
    return false
  end
  bump(rt, "sent")
  return true
end

-- The live gameAccountID for a Battle.net conversation, or nil when the
-- client cannot answer (the Battle.net channel is then simply unavailable).
function Comm.ResolveGameAccountID(rt, conversation)
  if type(rt) ~= "table" or type(conversation) ~= "table" then
    return nil
  end
  if type(Transport) ~= "table" or type(Transport.ResolveAccountInfo) ~= "function" then
    return nil
  end
  local ok, accountInfo = pcall(Transport.ResolveAccountInfo, rt.bnetApi,
    conversation.bnetAccountID, conversation.guid, conversation.battleTag)
  if not ok or type(accountInfo) ~= "table" then
    return nil
  end
  local gameAccountInfo = accountInfo.gameAccountInfo
  local rawID = type(gameAccountInfo) == "table" and gameAccountInfo.gameAccountID or nil
  if rawID == nil or isSecret(rawID) then
    return nil
  end
  local id = rawID
  if type(Transport.SanitizeAccountID) == "function" then
    id = Transport.SanitizeAccountID(rawID)
  end
  if type(id) ~= "number" then
    return nil
  end
  return id
end

-- Send one payload to a conversation (character whisper target or the
-- Battle.net game-data channel). Never throws; false on any refusal.
function Comm.Send(rt, conversationKey, payload)
  if type(rt) ~= "table" or conversationKey == nil or type(rt.store) ~= "table" then
    return false
  end
  local conversation = Store.Find(rt.store, conversationKey)
  if conversation == nil then
    return false
  end
  if conversation.channel == "BN" then
    local gameAccountID = Comm.ResolveGameAccountID(rt, conversation)
    if gameAccountID == nil then
      return false
    end
    return Comm.SendBattleNetPayload(rt, gameAccountID, payload)
  end
  local target = conversation.displayName or conversation.contactDisplayName
  return Comm.SendPayload(rt, target, payload)
end

-- ── Presence: the hello handshake, "(Uses MP)" and "(Invite)" ───────────────
function Comm.TouchPeer(rt, key, caps)
  if type(rt) ~= "table" or key == nil then
    return false
  end
  Comm.Prepare(rt)
  local now = nowOf(rt)
  local previous = rt.commPresence[key]
  local capability = tonumber(caps)
  if (capability == nil or capability == 0) and type(previous) == "table" then
    capability = tonumber(previous.caps) or 0
  end
  rt.commPresence[key] = {
    at = now,
    expiresAt = now + Comm.PRESENCE_TTL,
    caps = capability or 0,
  }
  return true
end

function Comm.IsPeerKey(rt, key)
  if type(rt) ~= "table" or key == nil then
    return false
  end
  local presence = type(rt.commPresence) == "table" and rt.commPresence[key] or nil
  if type(presence) ~= "table" then
    return false
  end
  return nowOf(rt) < (tonumber(presence.expiresAt) or 0)
end

-- Accepts a conversation key or a stored conversation record.
function Comm.IsPeer(rt, conversation)
  if type(rt) ~= "table" or conversation == nil then
    return false
  end
  if type(conversation) == "string" then
    return Comm.IsPeerKey(rt, conversation)
  end
  if type(conversation) == "table" then
    return Comm.IsPeerKey(rt, conversation.conversationKey)
  end
  return false
end

function Comm.PresenceRemaining(rt, key)
  if not Comm.IsPeerKey(rt, key) then
    return 0
  end
  local remaining = (tonumber(rt.commPresence[key].expiresAt) or 0) - nowOf(rt)
  if remaining < 0 then
    return 0
  end
  return remaining
end

-- Drop presence entries whose 300 s TTL has lapsed. Returns true when
-- anything was pruned, so the window can repaint the "(Uses MP)" badge off
-- on its own OnUpdate tick — not only when the next unrelated event arrives.
function Comm.PrunePresence(rt, now)
  if type(rt) ~= "table" or type(rt.commPresence) ~= "table" then
    return false
  end
  now = tonumber(now) or nowOf(rt)
  local pruned = false
  for key, presence in pairs(rt.commPresence) do
    if type(presence) == "table" and (tonumber(presence.expiresAt) or 0) <= now then
      rt.commPresence[key] = nil
      pruned = true
    end
  end
  return pruned
end

-- Hello: only to a thread with a stored conversation, only while no live
-- presence is known, at most once per HELLO_INTERVAL.
function Comm.Hello(rt, key)
  if type(rt) ~= "table" or key == nil then
    return false
  end
  Comm.Prepare(rt)
  if Comm.IsRestricted(rt) or Comm.IsPeerKey(rt, key) then
    return false
  end
  local now = nowOf(rt)
  local last = tonumber(rt.commHelloAt[key])
  if last ~= nil and now - last < Comm.HELLO_INTERVAL then
    return false
  end
  local sent = Comm.Send(rt, key, Comm.EncodeHello(Comm.CAPABILITY_BITS))
  if sent then
    rt.commHelloAt[key] = now
    bump(rt, "helloSent")
  end
  return sent
end

-- Answer a peer's hello — once per HELLO_INTERVAL, so two clients never
-- ping-pong hellos at each other.
local function replyHello(rt, key, now)
  local last = tonumber(rt.commHelloReplyAt[key])
  if last ~= nil and now - last < Comm.HELLO_INTERVAL then
    return false
  end
  local sent = Comm.Send(rt, key, Comm.EncodeHello(Comm.CAPABILITY_BITS))
  if sent then
    rt.commHelloReplyAt[key] = now
    bump(rt, "helloReplies")
  end
  return sent
end

-- ── Typing indicator transport ──────────────────────────────────────────────
function Comm.IsTyping(rt, key, now)
  if type(rt) ~= "table" or key == nil then
    return false
  end
  local expiresAt = type(rt.commTyping) == "table" and rt.commTyping[key] or nil
  if type(expiresAt) ~= "number" then
    return false
  end
  return (tonumber(now) or nowOf(rt)) < expiresAt
end

function Comm.SetTyping(rt, key, active, now)
  if type(rt) ~= "table" or key == nil then
    return false
  end
  Comm.Prepare(rt)
  now = tonumber(now) or nowOf(rt)
  local wasTyping = Comm.IsTyping(rt, key, now)
  if active then
    rt.commTyping[key] = now + Comm.TYPING_TTL
  else
    rt.commTyping[key] = nil
  end
  return wasTyping ~= (active == true)
end

function Comm.TypingRemaining(rt, key, now)
  if not Comm.IsTyping(rt, key, now) then
    return 0
  end
  return rt.commTyping[key] - (tonumber(now) or nowOf(rt))
end

local function typingAllowed(rt)
  local settings = type(W.ActiveSettings) == "function" and W.ActiveSettings(rt) or nil
  if type(settings) ~= "table" then
    return true
  end
  return settings.typingIndicators ~= false
end

-- Emit a throttled "typing" while the composer holds text, a "stopped" when
-- it empties or the selection changes. Never sent to a non-pack contact, and
-- never while typingIndicators is off (the toggle's "off = nothing sent" —
-- including the closing 1|T|0 when the toggle is switched off mid-signal: the
-- receiver's 6 s TTL ends the word).
function Comm.OnComposerText(rt, key, text)
  if type(rt) ~= "table" then
    return false
  end
  Comm.Prepare(rt)
  local out = rt.commTypingOut
  local hasText = type(text) == "string" and string.match(text, "%S") ~= nil
  if hasText and string.sub(text, 1, 1) == "/" then
    hasText = false
  end
  if hasText and string.match(text, "^%s*/") ~= nil then
    hasText = false
  end
  local sent = false
  if out.active and (not hasText or out.key ~= key) then
    local previousKey = out.key
    out.active = false
    out.key = nil
    if previousKey ~= nil and typingAllowed(rt) and not Comm.IsRestricted(rt)
      and Comm.IsPeerKey(rt, previousKey) then
      if Comm.Send(rt, previousKey, Comm.EncodeTyping(false)) then
        bump(rt, "typingSent")
        sent = true
      end
    end
  end
  if not hasText or key == nil then
    return sent
  end
  if not typingAllowed(rt) then
    return sent
  end
  if not Comm.IsPeerKey(rt, key) then
    return sent
  end
  local now = nowOf(rt)
  if out.active and out.key == key and now - (tonumber(out.lastSentAt) or 0) < Comm.TYPING_RESEND_INTERVAL then
    return sent
  end
  if Comm.IsRestricted(rt) then
    return sent
  end
  if Comm.Send(rt, key, Comm.EncodeTyping(true)) then
    out.active = true
    out.key = key
    out.lastSentAt = now
    bump(rt, "typingSent")
    return true
  end
  return sent
end

-- Ends the indicator: on send, on focus loss, on the window closing, and when
-- the channel goes restricted. Sends ONE "stopped" if we had told the peer we
-- were typing and the toggle is still on; always clears the local state.
function Comm.StopTyping(rt)
  if type(rt) ~= "table" then
    return false
  end
  Comm.Prepare(rt)
  local out = rt.commTypingOut
  if out.active ~= true then
    return false
  end
  local key = out.key
  out.active = false
  out.key = nil
  out.lastSentAt = nil
  if key ~= nil and typingAllowed(rt) and not Comm.IsRestricted(rt) and Comm.IsPeerKey(rt, key) then
    if Comm.Send(rt, key, Comm.EncodeTyping(false)) then
      bump(rt, "typingSent")
      return true
    end
  end
  return false
end

-- ── True Seen receipts ──────────────────────────────────────────────────────
local function receiptsAllowed(rt)
  local settings = type(W.ActiveSettings) == "function" and W.ActiveSettings(rt) or nil
  if type(settings) ~= "table" then
    return true
  end
  return settings.trueSeenReceipts ~= false
end
Comm.ReceiptsAllowed = receiptsAllowed

-- The newest incoming line that carries a wire id and has not been receipted.
function Comm.NextReceipt(conversation)
  if type(conversation) ~= "table" or type(conversation.messages) ~= "table" then
    return nil
  end
  local messages = conversation.messages
  for index = #messages, 1, -1 do
    local message = messages[index]
    if type(message) == "table" and message.direction == "in" and message.kind == "user"
      and isWireId(message.wireId) then
      if message.receiptSentAt ~= nil then
        return nil
      end
      return message
    end
  end
  return nil
end

-- Send the Seen receipt for the newest un-receipted incoming peer line.
function Comm.SyncReadReceipts(rt, key)
  if type(rt) ~= "table" or key == nil then
    return false
  end
  Comm.Prepare(rt)
  if not receiptsAllowed(rt) then
    return false
  end
  if not Comm.IsPeerKey(rt, key) or Comm.IsRestricted(rt) then
    return false
  end
  if type(rt.store) ~= "table" then
    return false
  end
  local message = Comm.NextReceipt(Store.Find(rt.store, key))
  if message == nil then
    return false
  end
  local payload = Comm.EncodeSeen(message.wireId)
  if payload == nil then
    return false
  end
  message.receiptSentAt = nowOf(rt)
  if not Comm.Send(rt, key, payload) then
    message.receiptSentAt = nil
    return false
  end
  bump(rt, "receiptsSent")
  return true
end

function Comm.OnConversationRead(rt, key)
  if type(rt) ~= "table" or key == nil then
    return false
  end
  return Comm.SyncReadReceipts(rt, key)
end

-- The peer acknowledged wireId: mark that outgoing line and every earlier
-- unseen outgoing line of the same conversation as seen at `now`. With
-- trueSeenReceipts off a peer's ack is ignored (the toggle's "off = nothing
-- shown on the channel"); the window falls back to today's local inference.
function Comm.MarkSeen(rt, key, wireId, now)
  if type(rt) ~= "table" or key == nil or not isWireId(wireId) or type(rt.store) ~= "table" then
    return 0
  end
  if not receiptsAllowed(rt) then
    return 0
  end
  local conversation = Store.Find(rt.store, key)
  if conversation == nil or type(conversation.messages) ~= "table" then
    return 0
  end
  local messages = conversation.messages
  local targetIndex
  for index = #messages, 1, -1 do
    local message = messages[index]
    if type(message) == "table" and message.direction == "out" and message.wireId == wireId then
      targetIndex = index
      break
    end
  end
  if targetIndex == nil then
    return 0
  end
  now = tonumber(now) or nowOf(rt)
  local changed = 0
  for index = targetIndex, 1, -1 do
    local message = messages[index]
    if type(message) == "table" and message.direction == "out" and message.kind == "user"
      and message.delivery == nil then
      if message.seenAt ~= nil then
        break
      end
      message.seenAt = now
      changed = changed + 1
    end
  end
  if changed > 0 then
    bump(rt, "receiptsReceived")
  end
  return changed
end

-- ── Reactions: transport + storage (the reaction UI is its own card) ────────
-- Composer extras wired the UI to this transport. The wire gate is the
-- comm channel's existing toggle honesty rule: `trueSeenReceipts` off means
-- nothing is sent on the channel for the feature — SendReaction refuses
-- before any payload, ApplyReaction refuses incoming frames, and the UI
-- disables the Reactions row the same way (Win.MessageMenuOptions). The
-- wire field is the message's shared `wireId` (the per-client `id` is a
-- line id the peer cannot resolve): SendReaction resolves the stored
-- message and encodes its wireId, and ApplyReaction matches on wireId
-- only — falling back to the local id only for a stored message that has
-- no wireId at all (a local-only apply), fail closed otherwise.
function Comm.FindMessage(conversation, messageId)
  if type(conversation) ~= "table" or type(conversation.messages) ~= "table" or messageId == nil then
    return nil
  end
  local messages = conversation.messages
  for index = #messages, 1, -1 do
    local message = messages[index]
    if type(message) == "table" and (message.id == messageId or message.wireId == messageId) then
      return message
    end
  end
  return nil
end

-- The stored message a reaction frame names. Wire id first, always: the
-- frame carries the shared id, so a local-id hit on a message that DOES
-- carry a (different) wireId is a different line on this client, never a
-- match. The id fallback exists only for a stored message with no wireId
-- at all — the local-only apply path for a line no peer identity ever
-- paired with.
local function findReactionTarget(conversation, messageId)
  if type(conversation) ~= "table" or type(conversation.messages) ~= "table" or messageId == nil then
    return nil
  end
  local messages = conversation.messages
  for index = #messages, 1, -1 do
    local message = messages[index]
    if type(message) == "table" and type(message.wireId) == "string" and message.wireId == messageId then
      return message
    end
  end
  for index = #messages, 1, -1 do
    local message = messages[index]
    if type(message) == "table" and message.id == messageId and message.wireId == nil then
      return message
    end
  end
  return nil
end

-- The local player's reaction identity: the full "First Surname"
-- display name when the client provides one (rt.localPlayerFullName,
-- from UnitFullName("player")), else the first name
-- (rt.localPlayerName, from UnitName("player")). A full name keys
-- the local reaction apart from a peer who shares the first name.
local function localReactionSender(rt)
  local full = type(rt) == "table" and trimName(rt.localPlayerFullName) or nil
  if full ~= nil and isSenderToken(full) then
    return full
  end
  return type(rt) == "table" and rt.localPlayerName or nil
end
Comm.LocalReactionSender = localReactionSender

-- The stored write behind every reaction: message.reactions[storageKey]
-- = emojiKey, so the reaction travels with the conversation record.
-- `storageKey` is decided by the caller (wire sender for a direct
-- ApplyReaction; the thread's display name for an incoming frame,
-- whose reactor IS the peer on that thread; the local identity for
-- ApplyLocalReaction) — this function only stores and toggles.
local function findReactionKey(reactions, storageKey)
  if type(reactions) ~= "table" or type(storageKey) ~= "string" then
    return nil
  end
  if reactions[storageKey] ~= nil then
    return storageKey
  end
  local ok, target = pcall(string.lower, storageKey)
  if not ok or type(target) ~= "string" then
    return nil
  end
  for existingKey in pairs(reactions) do
    if type(existingKey) == "string" then
      local okKey, lowered = pcall(string.lower, existingKey)
      if okKey and lowered == target then
        return existingKey
      end
    end
  end
  return nil
end

local function applyReactionStored(rt, key, messageId, operation, emojiKey, storageKey)
  if type(rt) ~= "table" or key == nil or type(rt.store) ~= "table" then
    return false
  end
  -- Toggle honesty, both halves: with trueSeenReceipts off an incoming
  -- reaction frame is refused here, exactly as MarkSeen refuses a Seen
  -- ack — nothing receipt-related is stored or painted.
  if not receiptsAllowed(rt) then
    return false
  end
  if not isMessageId(messageId) or type(storageKey) ~= "string" or storageKey == "" then
    return false
  end
  local message = findReactionTarget(Store.Find(rt.store, key), messageId)
  if message == nil then
    return false
  end
  local reactions = type(message.reactions) == "table" and message.reactions or nil
  local matchedKey = findReactionKey(reactions, storageKey)
  local existing = matchedKey ~= nil and reactions[matchedKey] or nil
  if operation == "remove" then
    if matchedKey == nil then
      return false
    end
    reactions[matchedKey] = nil
    if next(reactions) == nil then
      message.reactions = nil
    end
    return true
  end
  if operation ~= "set" or not isEmojiKey(emojiKey) then
    return false
  end
  if existing == emojiKey then
    return false
  end
  if reactions == nil then
    reactions = {}
    message.reactions = reactions
  end
  if matchedKey ~= nil and matchedKey ~= storageKey then
    reactions[matchedKey] = nil
  end
  reactions[storageKey] = emojiKey
  return true
end

-- Wire-facing apply: the frame's sender field is the storage key
-- (trimmed). Kept for callers holding a decoded frame directly.
function Comm.ApplyReaction(rt, key, messageId, operation, emojiKey, sender)
  if not isSenderToken(sender) then
    return false
  end
  return applyReactionStored(rt, key, messageId, operation, emojiKey, trimName(sender))
end

-- Local-only apply (the Window fallback when no wire reaction went
-- out): stored under the local identity, full name when available.
function Comm.ApplyLocalReaction(rt, key, messageId, operation, emojiKey)
  local sender = localReactionSender(rt)
  if not isSenderToken(sender) then
    return false
  end
  return applyReactionStored(rt, key, messageId, operation, emojiKey, trimName(sender))
end

function Comm.SendReaction(rt, key, messageId, emojiKey, operation)
  if type(rt) ~= "table" or key == nil then
    return false
  end
  Comm.Prepare(rt)
  if operation ~= "remove" then
    operation = "set"
  end
  -- The caller hands over whatever it holds (the Window path passes the
  -- local message id); the wire carries only the stored message's shared
  -- wireId. No stored message, or a message no wire id ever paired with,
  -- has no shared id to name — send nothing (the Window falls back to a
  -- local-only apply) instead of encoding a per-client line id.
  local message = Comm.FindMessage(Store.Find(rt.store, key), messageId)
  if type(message) ~= "table" or not isWireId(message.wireId) then
    return false
  end
  -- The wire sender is the FIRST name only: a peer still on main runs an
  -- isSenderToken that rejects any sender containing a space, so a
  -- full-name sender is dropped there as malformed. New receivers key an
  -- incoming reaction by the thread's displayName, so the first name
  -- loses nothing; the local copy is stored under the full-name identity
  -- by ApplyLocalReaction below.
  local payload = Comm.EncodeReaction(operation, message.wireId, emojiKey, rt.localPlayerName)
  if payload == nil then
    return false
  end
  -- Toggle honesty: trueSeenReceipts off sends nothing on the channel,
  -- reactions included (the UI disables the row the same way).
  if not receiptsAllowed(rt) then
    return false
  end
  if not Comm.IsPeerKey(rt, key) or Comm.IsRestricted(rt) then
    return false
  end
  if not Comm.Send(rt, key, payload) then
    return false
  end
  Comm.ApplyLocalReaction(rt, key, message.wireId, operation, emojiKey)
  return true
end

-- ── Incoming pairing: wire-id registration (M-04c / Ruth N1) ────────────────
-- Send's session used-wireId set is built from the store once and then kept
-- warm by the writers: local mints and outgoing echoes (Send.lua). A wireId
-- that a peer's identity / manifest pairs onto an INCOMING stored line is a
-- writer too — without this, an id stored after the set went warm is never
-- registered and NewWireId can reissue it (two stored lines share the id,
-- and a reaction can land on the wrong one). Every Comm write path that
-- stamps message.wireId calls this: stampPart (NoteIncoming / attachManifest
-- parts), the NoteIncoming identity pairing, and attachIdentity.
-- W.Send is looked up lazily (Send may load after Comm). No-op while the set
-- is cold for a STAMPED line: the line is in rt.store, so the next build
-- scans it in. An announcement whose whisper has not arrived yet registers
-- through the same call (pushExpectation) — Send keeps it as a reservation
-- the next build folds in, so a mint in between cannot reissue it.
local function rememberWireId(rt, wireId, reserve)
  if type(rt) ~= "table" or type(wireId) ~= "string" then
    return
  end
  if type(W.Send) == "table" and type(W.Send.RememberWireId) == "function" then
    pcall(W.Send.RememberWireId, rt, wireId, reserve)
  end
end

local function releaseWireId(rt, wireId)
  if type(rt) ~= "table" or type(wireId) ~= "string" then
    return
  end
  if type(W.Send) == "table" and type(W.Send.ReleaseWireId) == "function" then
    pcall(W.Send.ReleaseWireId, rt, wireId)
  end
end

local function hasPendingExpectationForWireId(rt, wireId)
  if type(rt) ~= "table" or type(rt.commExpect) ~= "table" or type(wireId) ~= "string" then
    return false
  end
  for _, list in pairs(rt.commExpect) do
    if type(list) == "table" then
      for _, item in ipairs(list) do
        if type(item) == "table" and item.wireId == wireId then
          return true
        end
      end
    end
  end
  return false
end

-- ── Long-whisper reassembly ─────────────────────────────────────────────────
local function pruneExpectations(rt, key, now)
  local list = rt.commExpect[key]
  if type(list) ~= "table" then
    return nil
  end
  local kept, expired = {}, nil
  for _, item in ipairs(list) do
    if now - (tonumber(item.at) or 0) <= Comm.PART_TTL then
      kept[#kept + 1] = item
    elseif type(item) == "table" and type(item.wireId) == "string" then
      if expired == nil then
        expired = {}
      end
      expired[#expired + 1] = item.wireId
    end
  end
  if #kept == 0 then
    rt.commExpect[key] = nil
  else
    rt.commExpect[key] = kept
  end
  if expired ~= nil then
    for _, wireId in ipairs(expired) do
      if not hasPendingExpectationForWireId(rt, wireId) then
        releaseWireId(rt, wireId)
      end
    end
  end
  if #kept == 0 then
    return nil
  end
  return kept
end

local function pushExpectation(rt, key, item)
  local list = rt.commExpect[key]
  if type(list) ~= "table" then
    list = {}
    rt.commExpect[key] = list
  end
  list[#list + 1] = item
  -- #486 note 3 (first window): an announced wireId is reserved the moment
  -- its expectation is queued, not only when the whisper lands and pairs.
  -- Until then the id sits in no stored line, so a local mint in between
  -- could reissue it and the pairing would stamp a second line with the
  -- same id. Pass reserve = true so it is kept even across a store swap
  -- until pairing or TTL expiry releases it.
  if type(item) == "table" and type(item.wireId) == "string" then
    rememberWireId(rt, item.wireId, true)
  end
end

-- Incoming lines from this conversation that are inside the pairing window
-- and carry no wire id yet — a side message that arrived second pairs here.
local function unpairedRecent(conversation, now)
  local out = {}
  if type(conversation) ~= "table" or type(conversation.messages) ~= "table" then
    return out
  end
  for _, message in ipairs(conversation.messages) do
    if type(message) == "table" and message.kind == "user" and message.direction == "in"
      and message.wireId == nil then
      local at = tonumber(message.sentAt) or 0
      if now - at <= Comm.PART_TTL then
        out[#out + 1] = message
      end
    end
  end
  return out
end

local function stampPart(rt, message, wireId, partIndex, partCount, joins)
  message.wireId = wireId
  rememberWireId(rt, wireId)
  message.partIndex = partIndex
  message.partCount = partCount
  if partIndex > 1 then
    local code = string.sub(joins, partIndex - 1, partIndex - 1)
    if code == "s" then
      message.join = " "
    else
      message.join = ""
    end
  end
end

-- Merge the parts of one incoming wire id into ONE stored line (the first
-- part stays, the rest are folded into it and removed). Returns true when a
-- merge happened.
function Comm.MergeReceivedParts(rt, key, wireId, partCount)
  if type(rt) ~= "table" or key == nil or not isWireId(wireId) or type(rt.store) ~= "table" then
    return false
  end
  partCount = tonumber(partCount)
  if partCount == nil then
    return false
  end
  partCount = math.floor(partCount)
  if partCount < 2 then
    return false
  end
  local conversation = Store.Find(rt.store, key)
  if conversation == nil or type(conversation.messages) ~= "table" then
    return false
  end
  local messages = conversation.messages
  local parts = {}
  for _, message in ipairs(messages) do
    if type(message) == "table" and message.kind == "user" and message.direction == "in"
      and message.wireId == wireId and tonumber(message.partIndex) ~= nil then
      parts[#parts + 1] = message
    end
  end
  if #parts < partCount then
    return false
  end
  table.sort(parts, function(left, right)
    return (tonumber(left.partIndex) or 0) < (tonumber(right.partIndex) or 0)
  end)
  local head = parts[1]
  local chunks = { tostring(head.text or "") }
  local removeSet = {}
  for index = 2, partCount do
    local part = parts[index]
    local join = part.join
    if join == nil then
      join = ""
    end
    chunks[#chunks + 1] = tostring(join) .. tostring(part.text or "")
    removeSet[part] = true
  end
  local headCounted = head.unreadCounted == true
  local unreadRemoved = 0
  for index = #messages, 1, -1 do
    local candidate = messages[index]
    if removeSet[candidate] == true then
      if candidate.unreadCounted == true then
        unreadRemoved = unreadRemoved + 1
      end
      table.remove(messages, index)
    end
  end
  head.text = table.concat(chunks)
  head.partIndex = 1
  head.partCount = partCount
  head.join = nil
  head.mergedAt = nowOf(rt)

  local unreadDecrement = unreadRemoved
  if unreadRemoved > 0 and not headCounted then
    head.unreadCounted = true
    unreadDecrement = unreadRemoved - 1
  end
  if unreadDecrement > 0 then
    local unread = tonumber(conversation.unreadCount) or 0
    if unread > 0 then
      conversation.unreadCount = math.max(0, unread - unreadDecrement)
    end
    local activity = tonumber(conversation.unreadActivityCount) or 0
    if activity > 0 then
      conversation.unreadActivityCount = math.max(0, activity - unreadDecrement)
    end
  end
  -- When the merged line is the newest line in the thread, the conversation's
  -- previews follow the whole text.
  if messages[#messages] == head and type(Store.MessageMetadata) == "table" then
    if type(Store.MessageMetadata.ApplyActivity) == "function" then
      Store.MessageMetadata.ApplyActivity(conversation, head)
    end
    if type(Store.MessageMetadata.ApplyIncoming) == "function" then
      Store.MessageMetadata.ApplyIncoming(conversation, head)
    end
  end
  bump(rt, "merged")
  return true
end

-- Called by Ingest right after an incoming whisper is stored: when a queued
-- identity or manifest names this line's text fingerprint, stamp the line
-- (and merge a long whisper's parts once the last one is in). Returns true
-- when the line was paired.
function Comm.NoteIncoming(rt, key, message)
  if type(rt) ~= "table" or key == nil or type(message) ~= "table" then
    return false
  end
  Comm.Prepare(rt)
  local now = nowOf(rt)
  local list = pruneExpectations(rt, key, now)
  if list == nil then
    return false
  end
  local print = fingerprint(message.text)
  for index, item in ipairs(list) do
    if item.kind == "identity" then
      if item.fingerprint == print then
        message.wireId = item.wireId
        rememberWireId(rt, item.wireId)
        table.remove(list, index)
        if #list == 0 then
          rt.commExpect[key] = nil
        end
        if not hasPendingExpectationForWireId(rt, item.wireId) then
          releaseWireId(rt, item.wireId)
        end
        bump(rt, "identitiesPaired")
        return true
      end
    elseif item.kind == "manifest" then
      local partIndex = tonumber(item.nextIndex) or 1
      if item.fingerprints[partIndex] == print then
        stampPart(rt, message, item.wireId, partIndex, item.partCount, item.joins)
        item.nextIndex = partIndex + 1
        if item.nextIndex > item.partCount then
          table.remove(list, index)
          if #list == 0 then
            rt.commExpect[key] = nil
          end
          if not hasPendingExpectationForWireId(rt, item.wireId) then
            releaseWireId(rt, item.wireId)
          end
          Comm.MergeReceivedParts(rt, key, item.wireId, item.partCount)
        end
        return true
      end
    end
  end
  return false
end

-- The side message arrived after its whisper: find the newest unpaired recent
-- line whose text fingerprints to `print`, or queue the expectation for the
-- line still to come.
local function attachIdentity(rt, key, wireId, print, now)
  local candidates = unpairedRecent(Store.Find(rt.store, key), now)
  for index = #candidates, 1, -1 do
    local message = candidates[index]
    if fingerprint(message.text) == print then
      message.wireId = wireId
      rememberWireId(rt, wireId)
      bump(rt, "identitiesPaired")
      return true
    end
  end
  pushExpectation(rt, key, { kind = "identity", wireId = wireId, fingerprint = print, at = now })
  return false
end

-- Same for a manifest: greedily pair the recent unpaired lines whose texts
-- match the manifest's fingerprints in order, and queue whatever is still
-- missing from partIndex on.
local function attachManifest(rt, key, message, now)
  local wireId, partCount, joins, fingerprints = message.wireId, message.partCount, message.joins, message.fingerprints
  local candidates = unpairedRecent(Store.Find(rt.store, key), now)
  local partIndex = 1
  for _, candidate in ipairs(candidates) do
    if partIndex > partCount then
      break
    end
    if fingerprint(candidate.text) == fingerprints[partIndex] then
      stampPart(rt, candidate, wireId, partIndex, partCount, joins)
      partIndex = partIndex + 1
    end
  end
  if partIndex > partCount then
    return Comm.MergeReceivedParts(rt, key, wireId, partCount)
  end
  pushExpectation(rt, key, {
    kind = "manifest",
    wireId = wireId,
    partCount = partCount,
    joins = joins,
    fingerprints = fingerprints,
    nextIndex = partIndex,
    at = now,
  })
  return false
end

-- ── Outgoing announcements (called by Send.lua) ─────────────────────────────
-- The wire id of a message we just sent, so the peer can name it in a Seen
-- receipt. Only ever sent to a known pack peer, and only while
-- trueSeenReceipts is on: 1|I exists for the receipt pairing — the
-- long-whisper manifest carries its own wire id, and a reaction falls back to
-- the message's stored id — so with the toggle off nothing goes out for it.
function Comm.AnnounceIdentity(rt, key, wireId, sourceText)
  if type(rt) ~= "table" or key == nil then
    return false
  end
  Comm.Prepare(rt)
  if not receiptsAllowed(rt) or not Comm.IsPeerKey(rt, key) or Comm.IsRestricted(rt) then
    return false
  end
  return Comm.Send(rt, key, Comm.EncodeIdentity(wireId, sourceText))
end

-- The manifest of a long whisper we just sent (parts 2..n carry their join).
function Comm.AnnounceParts(rt, key, wireId, parts)
  if type(rt) ~= "table" or key == nil or type(parts) ~= "table" or #parts < 2 then
    return false
  end
  Comm.Prepare(rt)
  if not Comm.IsPeerKey(rt, key) or Comm.IsRestricted(rt) then
    return false
  end
  local joins = {}
  local texts = {}
  for index = 1, #parts do
    texts[index] = parts[index].text
    if index > 1 then
      if parts[index].join == " " then
        joins[#joins + 1] = "s"
      else
        joins[#joins + 1] = "n"
      end
    end
  end
  local payload = Comm.EncodeManifest(wireId, texts, table.concat(joins))
  if payload == nil then
    return false
  end
  return Comm.Send(rt, key, payload)
end

-- ── Incoming ────────────────────────────────────────────────────────────────
local function resolveConversationKey(rt, senderName)
  if type(senderName) ~= "string" or senderName == "" or type(Identity) ~= "table" then
    return nil
  end
  local okFrom, contact = pcall(Identity.FromWhisper, senderName, nil, nil)
  if not okFrom or type(contact) ~= "table" or contact.canonicalName == "" then
    return nil
  end
  local okKey, canonical = pcall(Identity.BuildConversationKey, rt.localProfileId, contact.contactKey)
  if not okKey or canonical == nil then
    return nil
  end
  if Store.Find(rt.store, canonical) ~= nil then
    return canonical
  end
  -- Bundle A-1: a character whisper from a Battle.net friend's character now
  -- lives in the person's Battle.net thread; the thread remembers the
  -- character names that spoke in it (conversation.characterNames), so the
  -- side channel resolves by name to the one thread before any name guess.
  if type(Identity.ResolveConversationByCharacterName) == "function" then
    local okLinked, linked = pcall(Identity.ResolveConversationByCharacterName, rt, senderName)
    if okLinked and linked ~= nil then
      return linked
    end
  end
  if type(Identity.ResolveWhisperConversation) == "function" then
    local ok, resolved = pcall(Identity.ResolveWhisperConversation, rt, senderName, "WOW")
    if ok and resolved ~= nil then
      return resolved
    end
  end
  -- Fail closed: an unresolvable sender gets nil, so HandleAddonEvent
  -- bumps unresolvedSender and no phantom presence / typing entry is
  -- created under a guessed key. (Returning `canonical` here made a
  -- first-name-only sender silently swallowed.)
  return nil
end

-- A Battle.net addon message names a game account id: find the thread whose
-- resolved Battle.net account carries it (nil when nothing matches).
local function resolveBattleNetKey(rt, gameAccountID)
  if type(rt) ~= "table" or type(rt.store) ~= "table" or type(Transport) ~= "table" then
    return nil
  end
  local wanted = gameAccountID
  if type(Transport.SanitizeAccountID) == "function" then
    wanted = Transport.SanitizeAccountID(gameAccountID)
  end
  if type(wanted) ~= "number" then
    return nil
  end
  local exactFound, fallbackFound = nil, nil
  Store.ForEachConversation(rt.store, function(key, conversation)
    if exactFound ~= nil or type(conversation) ~= "table" or conversation.channel ~= "BN" then
      return
    end
    local gameAccountIDResolved = Comm.ResolveGameAccountID(rt, conversation)
    if gameAccountIDResolved == wanted then
      exactFound = key
      return
    end
    if fallbackFound == nil and type(conversation.bnetAccountID) == "number" and conversation.bnetAccountID == wanted then
      fallbackFound = key
    end
  end)
  return exactFound or fallbackFound
end

function Comm.HandleMessage(rt, key, message, now)
  if type(rt) ~= "table" or key == nil or type(message) ~= "table" then
    return false
  end
  Comm.Prepare(rt)
  now = tonumber(now) or nowOf(rt)
  -- Any well-formed payload from a contact proves the contact runs the pack.
  Comm.TouchPeer(rt, key, message.caps)
  if message.type == "hello" then
    bump(rt, "helloReceived")
    replyHello(rt, key, now)
  elseif message.type == "identity" then
    pruneExpectations(rt, key, now)
    local paired = attachIdentity(rt, key, message.wireId, message.fingerprint, now)
    if paired then
      bump(rt, "identitiesPairedLate")
    end
  elseif message.type == "manifest" then
    pruneExpectations(rt, key, now)
    attachManifest(rt, key, message, now)
  elseif message.type == "typing" then
    Comm.SetTyping(rt, key, message.active, now)
  elseif message.type == "seen" then
    Comm.MarkSeen(rt, key, message.wireId, now)
  elseif message.type == "reaction" then
    -- An incoming frame arrives on the reactor's thread (sender
    -- argument -> key), so the reactor IS this thread's peer: key
    -- the reaction by the thread's display name ("First Surname"),
    -- not by the wire sender field. An old peer that sends only its
    -- first name ("Alice") then cannot overwrite or clear the
    -- reaction of "Alice Smith" vs "Alice Jones" — each thread owns
    -- its own slot. The wire field is still validated at Decode.
    local conversation = Store.Find(rt.store, key)
    local storageKey = type(conversation) == "table"
      and type(conversation.displayName) == "string" and conversation.displayName ~= ""
      and conversation.displayName or message.sender
    applyReactionStored(rt, key, message.messageId, message.operation, message.key, storageKey)
  end
  if type(rt.scheduleRefresh) == "function" then
    pcall(rt.scheduleRefresh, "comm")
  end
  return true
end

-- CHAT_MSG_ADDON(prefix, text, channel, sender) /
-- BN_CHAT_MSG_ADDON(prefix, text, channel, senderGameAccountID).
function Comm.HandleAddonEvent(rt, eventName, prefix, payload, channel, senderArg)
  if type(rt) ~= "table" then
    return false
  end
  Comm.Prepare(rt)
  -- A secret value (restricted content) is never inspected: the message is
  -- dropped as malformed rather than measured or compared.
  if isSecret(prefix) or isSecret(channel) or isSecret(senderArg) then
    bump(rt, "malformed")
    return false
  end
  if prefix ~= Comm.PREFIX then
    bump(rt, "unknownPrefix")
    return false
  end
  bump(rt, "received")
  -- A character addon message rides the WHISPER channel only. The Battle.net
  -- addon event is its own event — the payload is game data, not a chat
  -- channel — so the channel the client reports there is the client's to name
  -- and not a filter (the prefix check above is that branch's gate).
  if eventName ~= "BN_CHAT_MSG_ADDON" and channel ~= "WHISPER" then
    bump(rt, "ignoredChannel")
    return false
  end
  local key
  if eventName == "BN_CHAT_MSG_ADDON" then
    key = resolveBattleNetKey(rt, senderArg)
  else
    key = resolveConversationKey(rt, senderArg)
  end
  if key == nil then
    bump(rt, "unresolvedSender")
    return false
  end
  local message = Comm.Decode(payload)
  if message == nil then
    bump(rt, "malformed")
    return false
  end
  return Comm.HandleMessage(rt, key, message)
end

function Comm.HandleEvent(rt, eventName, ...)
  if eventName == "CHAT_MSG_ADDON" or eventName == "BN_CHAT_MSG_ADDON" then
    return Comm.HandleAddonEvent(rt, eventName, ...)
  end
  if eventName == "ADDON_RESTRICTION_STATE_CHANGED" then
    return Comm.NoteRestrictionEvent(rt, ...)
  end
  return false
end

-- ── Event frame ─────────────────────────────────────────────────────────────
function Comm.CreateEventFrame(rt)
  local createFrame = rawget(_G, "CreateFrame")
  if type(createFrame) ~= "function" then
    return nil
  end
  local ok, frame = pcall(createFrame, "Frame", "MightiePackWhispersComm")
  if not ok or type(frame) ~= "table" then
    return nil
  end
  local Ingest = W.Ingest
  for _, eventName in ipairs(Comm.EVENTS) do
    if type(Ingest) == "table" and type(Ingest.RegisterEvent) == "function" then
      Ingest.RegisterEvent(frame, eventName)
    elseif type(frame.RegisterEvent) == "function" then
      pcall(frame.RegisterEvent, frame, eventName)
    end
  end
  if type(frame.SetScript) == "function" then
    pcall(frame.SetScript, frame, "OnEvent", function(_, event, ...)
      local okEvent = pcall(Comm.HandleEvent, rt, event, ...)
      if not okEvent then
        bump(rt, "handlerErrors")
      end
      return okEvent
    end)
  end
  rt.commFrame = frame
  return frame
end

-- Called by Core.Enable once the runtime exists.
function Comm.Enable(rt)
  if type(rt) ~= "table" then
    return false
  end
  Comm.Prepare(rt)
  Comm.RegisterPrefix(rt)
  Comm.CreateEventFrame(rt)
  return true
end

-- ── Diagnostic (/mpw comm) ──────────────────────────────────────────────────
function Comm.StatusLines(rt)
  rt = type(rt) == "table" and rt or W.runtime
  if type(rt) ~= "table" then
    return { "Whispers comm: not running." }
  end
  Comm.Prepare(rt)
  local stats = statsOf(rt)
  local conversations, peers = 0, 0
  if type(rt.store) == "table" then
    Store.ForEachConversation(rt.store, function(key)
      conversations = conversations + 1
      if Comm.IsPeerKey(rt, key) then
        peers = peers + 1
      end
    end)
  end
  local lines = {
    "comm channel: " .. Comm.PREFIX .. " v" .. Comm.VERSION
      .. " — prefix registered: " .. (rt.commPrefixRegistered == true and "yes" or "no"),
    "comm peers: " .. peers .. " live of " .. conversations .. " conversation(s)"
      .. " — presence TTL " .. Comm.PRESENCE_TTL .. "s",
    "comm stats: sent=" .. (stats.sent or 0) .. " received=" .. (stats.received or 0)
      .. " helloSent=" .. (stats.helloSent or 0) .. " helloReceived=" .. (stats.helloReceived or 0)
      .. " typingSent=" .. (stats.typingSent or 0)
      .. " receiptsSent=" .. (stats.receiptsSent or 0) .. " receiptsReceived=" .. (stats.receiptsReceived or 0)
      .. " merged=" .. (stats.merged or 0),
    "comm drops: rateLimited=" .. (stats.rateLimited or 0) .. " restricted=" .. (stats.restrictedDrops or 0)
      .. " malformed=" .. (stats.malformed or 0) .. " unknownPrefix=" .. (stats.unknownPrefix or 0)
      .. " unresolved=" .. (stats.unresolvedSender or 0) .. " noApi=" .. (stats.noApi or 0),
    "comm restricted: " .. (Comm.IsRestricted(rt) and "yes (channel silent, whispers fall through to default chat)"
      or "no"),
  }
  return lines
end
