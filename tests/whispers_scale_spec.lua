-- whispers_scale_spec.lua — big-store scale regression (Neon audit M-04 + m-05).
--
-- 500 conversations x 200 messages through the real paths, asserting CALL
-- COUNTS and survivors, never wall-clock durations:
--   MIG  Ingest.MigrateLinkedThreads walks the Battle.net friend list ONCE
--        (cached guid -> accountInfo map), not once per conversation; a
--        BN_FRIEND_INFO_CHANGED invalidation re-walks once and resolves a
--        newly-added friend.
--   RET  StoreRetention.Apply drains an over-cap store in one collect+sort
--        per bucket (EvictOldest called 0 times), leaving exactly the
--        newest survivors, bucket-scoped; AfterAppend trims a pinned
--        conversation at the 2000-message safety cap, oldest first.
--   WIRE Send.NewWireId allocates from a session hash set: 0 store scans
--        once warm, a pre-used stored id is still skipped, and a malformed
--        (non-table) record does not raise.
--   QUA  Core's quarantine sweeps cover account.threads as well as
--        account.conversations.
--   OTG  OnTheGrind SaveSession keeps at most 200 history records, newest
--        first, with nextSessionID monotonic.
--
-- All names are fictional. Run from the repo root:
--   lua5.1 tests/whispers_scale_spec.lua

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
local Retention = W.Retention
local Ingest = W.Ingest
local Send = W.Send

local NOW = 2000000000
local HUGE_AGE = 1000000000000

local function base36(value)
  local digits = "0123456789abcdefghijklmnopqrstuvwxyz"
  local n = math.floor(tonumber(value) or 0)
  if n == 0 then return "0" end
  local out = {}
  while n > 0 do
    out[#out + 1] = string.sub(digits, (n % 36) + 1, (n % 36) + 1)
    n = math.floor(n / 36)
  end
  return string.reverse(table.concat(out))
end

local function seedConversation(store, key, fields, messages)
  local conversation = Store.NewRecord.New(key, fields)
  for field, value in pairs(fields) do
    conversation[field] = value
  end
  conversation.messages = messages or {}
  local bucket = Store.Bucket(store, key)
  bucket[key] = conversation
  return conversation
end

-- ── MIG: one friend-list walk for 500 conversations ─────────────────────────
local friends = {}
local function friendInfo(i)
  return {
    battleTag = "Friend" .. i .. "#" .. (1000 + i),
    bnetAccountID = 100 + i,
    accountName = "Friend" .. i,
    isOnline = true,
    gameAccountInfo = {
      characterName = "Char" .. i, realmName = "TestRealm", realmDisplayName = "TestRealm",
      playerGuid = "Player-1-" .. (1000 + i), className = "Mage", raceName = "Human",
      factionName = "Alliance", isOnline = true,
    },
  }
end
for i = 1, 20 do friends[i] = friendInfo(i) end

local friendCalls = 0
local bnetApi = {
  GetAccountInfoByGUID = function() return nil end, -- force the friend-list fallback
  GetNumFriends = function() return #friends end,
  GetFriendAccountInfo = function(index)
    friendCalls = friendCalls + 1
    return friends[index]
  end,
}
local rt, _ = H.NewRuntime(W, {
  bnetApi = bnetApi,
  now = function() return NOW end,
  playerInfoByGUID = function() return "Mage", "MAGE", "Human", "Human" end,
  -- Caps high: this section seeds 500 threads; the default 100 cap would
  -- evict sources mid-migration through EnsureConversation's EvictOldest.
  settings = { maxConversations = 10000, maxThreads = 10000, maxMessagesPerConversation = 200 },
})
for i = 1, 500 do
  local friendIndex = ((i - 1) % 20) + 1
  seedConversation(rt.store, "wow::WOW::char" .. i, {
    channel = "WOW", displayName = "Char" .. i,
    guid = "Player-1-" .. (1000 + friendIndex),
    lastActivityAt = 1000000 + i,
  }, { { id = "m" .. i, direction = "in", kind = "user", text = "hello", sentAt = 1000000 + i, channel = "WOW" } })
end

local merged = Ingest.MigrateLinkedThreads(rt)
check(merged == 500, "MIG: all 500 character threads migrate (got " .. tostring(merged) .. ")")
check(friendCalls <= 20, "MIG: friend list walked at most once for 500 conversations (GetFriendAccountInfo calls = " .. friendCalls .. ")")
local remaining = 0
for _ in pairs(rt.store.conversations) do remaining = remaining + 1 end
check(remaining == 20, "MIG: 500 threads collapse onto 20 Battle.net account threads (got " .. remaining .. ")")

local mergedAgain = Ingest.MigrateLinkedThreads(rt)
check(mergedAgain == 0, "MIG: a second migration pass is a no-op (got " .. tostring(mergedAgain) .. ")")
check(friendCalls <= 20, "MIG: cached map — second pass adds no friend-list walk (calls = " .. friendCalls .. ")")
local liveInfo = Ingest.ResolveLinkedBattleNetAccount(rt, "Player-1-1007")
check(type(liveInfo) == "table", "MIG: live-path resolution answers from the cached map")
check(friendCalls <= 20, "MIG: live-path resolution adds no friend-list walk (calls = " .. friendCalls .. ")")

-- A friend added later is invisible until the invalidation event fires.
friends[21] = friendInfo(21)
seedConversation(rt.store, "wow::WOW::char501", {
  channel = "WOW", displayName = "Char21", guid = "Player-1-1021", lastActivityAt = 2000000,
}, { { id = "m501", direction = "in", kind = "user", text = "new friend", sentAt = 2000000, channel = "WOW" } })
check(Ingest.ResolveLinkedBattleNetAccount(rt, "Player-1-1021") == nil,
  "MIG: newly-added friend is not in the stale cached map")
local callsBeforeEvent = friendCalls
Ingest.Dispatch(rt, "BN_FRIEND_INFO_CHANGED")
local mergedNew = Ingest.MigrateLinkedThreads(rt)
check(mergedNew == 1, "MIG: after BN_FRIEND_INFO_CHANGED the new friend's thread migrates (got " .. tostring(mergedNew) .. ")")
check(friendCalls == callsBeforeEvent + 21,
  "MIG: invalidation re-walks the friend list exactly once (calls " .. callsBeforeEvent .. " -> " .. friendCalls .. ", expected +" .. 21 .. ")")

-- ── MIG2: a live API answer never walks the friend list (#486 note 1) ──────
-- ResolveLinkedBattleNetAccount built the full friend map (one
-- GetFriendAccountInfo per friend) before trying the single-answer
-- GetAccountInfoByGUID. The API goes first now; the map is built only
-- when the API is missing or answers nil.
do
  local walkCalls = 0
  local liveApi = {
    GetAccountInfoByGUID = function(guid)
      if guid == "Player-1-1007" then return friendInfo(7) end
      return nil
    end,
    GetNumFriends = function() return #friends end,
    GetFriendAccountInfo = function(index)
      walkCalls = walkCalls + 1
      return friends[index]
    end,
  }
  local rtLive, _ = H.NewRuntime(W, {
    bnetApi = liveApi,
    now = function() return NOW end,
    playerInfoByGUID = function() return "Mage", "MAGE", "Human", "Human" end,
  })
  local info = Ingest.ResolveLinkedBattleNetAccount(rtLive, "Player-1-1007")
  check(type(info) == "table", "MIG2: the live API answer resolves the guid")
  check(walkCalls == 0, "MIG2: a live-API answer makes zero GetFriendAccountInfo calls (got " .. walkCalls .. ")")
  local info2 = Ingest.ResolveLinkedBattleNetAccount(rtLive, "Player-1-1008")
  check(type(info2) == "table" and walkCalls > 0,
    "MIG2: an API nil answer still falls back to the friend map")
end

-- ── RET: Apply in one collect+sort per bucket ──────────────────────────────
local function scaleState()
  local state = Store.New({
    maxMessagesPerConversation = 200,
    maxConversations = 100,
    maxThreads = 50,
    messageMaxAge = HUGE_AGE,
    conversationMaxAge = HUGE_AGE,
  }, function() return NOW end)
  state.onConversationRemoved = function() end
  return state
end

local function scaleMessages(firstId, baseSentAt)
  local messages = {}
  for j = 1, 200 do
    messages[j] = {
      id = "m" .. firstId .. "-" .. j, direction = "in", kind = "user",
      text = "line", sentAt = baseSentAt + j, channel = "WOW",
    }
  end
  return messages
end

local state = scaleState()
for i = 1, 500 do
  seedConversation(state, string.format("wow::WOW::c%03d", i), {
    channel = "WOW", displayName = "C" .. i, lastActivityAt = 1000 + i,
  }, scaleMessages(i, 500000 + i * 10))
end
for i = 1, 60 do
  seedConversation(state, string.format("group::guild::g%03d", i), {
    channel = "GUILD", displayName = "G" .. i, lastActivityAt = 2000 + i,
  }, scaleMessages(1000 + i, 600000 + i * 10))
end

local evictCalls, removeCalls = 0, 0
local originalEvict, originalRemove = Store.StoreRetention.EvictOldest, Store.StoreRetention.Remove
Store.StoreRetention.EvictOldest = function(...)
  evictCalls = evictCalls + 1
  return originalEvict(...)
end
Store.StoreRetention.Remove = function(...)
  removeCalls = removeCalls + 1
  return originalRemove(...)
end
local removed = Store.StoreRetention.Apply(state, NOW, nil)
Store.StoreRetention.EvictOldest, Store.StoreRetention.Remove = originalEvict, originalRemove

local convCount, threadCount = 0, 0
for _ in pairs(state.conversations) do convCount = convCount + 1 end
for _ in pairs(state.threads) do threadCount = threadCount + 1 end
check(convCount == 100, "RET: Apply evicts 500 conversations down to the 100 cap (got " .. convCount .. ")")
check(threadCount == 50, "RET: Apply evicts 60 threads down to the 50 cap, bucket-scoped (got " .. threadCount .. ")")
local survivorsOk = true
for i = 401, 500 do
  if Store.Find(state, string.format("wow::WOW::c%03d", i)) == nil then survivorsOk = false end
end
for i = 1, 400 do
  if Store.Find(state, string.format("wow::WOW::c%03d", i)) ~= nil then survivorsOk = false end
end
check(survivorsOk, "RET: survivors are exactly the 100 newest conversations (oldest evicted first)")
local threadSurvivorsOk = true
for i = 11, 60 do
  if Store.Find(state, string.format("group::guild::g%03d", i)) == nil then threadSurvivorsOk = false end
end
check(threadSurvivorsOk, "RET: thread survivors are the 50 newest threads")
check(evictCalls == 0, "RET: Apply never calls EvictOldest (collect+sort once per bucket, got " .. evictCalls .. " calls)")
check(removeCalls == 400 + 10, "RET: exactly one Remove per evicted record (got " .. removeCalls .. ", expected 410)")
local removedCount = 0
for _ in pairs(removed or {}) do removedCount = removedCount + 1 end
check(removedCount == 410, "RET: Apply reports the 410 removed keys (got " .. removedCount .. ")")

-- ── RET2: Apply with a protectedKey drains BOTH buckets (#486 note 2) ─────
-- EvictOldest with a protectedKey considers only that key's bucket; Apply
-- is NOT scoped that way — it runs the one-pass drain over threads AND
-- conversations with the protectedKey set, skipping only the protected
-- key itself as a candidate. This pins the behaviour the M-04b comment
-- now describes (the pin passes before and after the comment fix by
-- design: the behaviour was right, the comment's claim was not).
do
  local scoped = Store.New({
    maxMessagesPerConversation = 200,
    maxConversations = 2,
    maxThreads = 1,
    messageMaxAge = HUGE_AGE,
    conversationMaxAge = HUGE_AGE,
  }, function() return NOW end)
  scoped.onConversationRemoved = function() end
  local oneMsg = { { id = "x", direction = "in", kind = "user", text = "line", sentAt = 10, channel = "WOW" } }
  seedConversation(scoped, "wow::WOW::prot", { channel = "WOW", displayName = "Prot", lastActivityAt = 100 }, oneMsg)
  seedConversation(scoped, "wow::WOW::mid", { channel = "WOW", displayName = "Mid", lastActivityAt = 200 }, oneMsg)
  seedConversation(scoped, "wow::WOW::new", { channel = "WOW", displayName = "New", lastActivityAt = 300 }, oneMsg)
  seedConversation(scoped, "group::guild::told", { channel = "GUILD", displayName = "TOld", lastActivityAt = 50 }, oneMsg)
  seedConversation(scoped, "group::guild::tnew", { channel = "GUILD", displayName = "TNew", lastActivityAt = 60 }, oneMsg)
  Store.StoreRetention.Apply(scoped, NOW, "wow::WOW::prot")
  check(Store.Find(scoped, "group::guild::told") == nil and Store.Find(scoped, "group::guild::tnew") ~= nil,
    "RET2: Apply drains the threads bucket even when the protectedKey is a whisper key")
  check(Store.Find(scoped, "wow::WOW::prot") ~= nil,
    "RET2: the protected key survives its own bucket's drain despite being the oldest")
  check(Store.Find(scoped, "wow::WOW::mid") == nil and Store.Find(scoped, "wow::WOW::new") ~= nil,
    "RET2: the conversations drain skips the protected key and evicts the next-oldest")
end

-- Pinned conversations: a generous safety cap, oldest trimmed first.
local pinState = scaleState()
local pinKey = "wow::WOW::pinnedfriend"
seedConversation(pinState, pinKey, {
  channel = "WOW", displayName = "Pinned Friend", pinned = true, lastActivityAt = NOW,
}, {})
for i = 1, 2005 do
  Store.AppendIncoming(pinState, pinKey, {
    id = "pin" .. i, direction = "in", kind = "user", text = "line " .. i,
    sentAt = NOW - 2005 + i, channel = "WOW",
  }, true)
end
local pinned = Store.Find(pinState, pinKey)
-- One more line past the cap through the append path.
Store.AppendIncoming(pinState, pinKey, {
  id = "pin2006", direction = "in", kind = "user", text = "last",
  sentAt = NOW, channel = "WOW",
}, true)
check(#pinned.messages == 2000, "RET: pinned conversation trims to the 2000-message safety cap (got " .. #pinned.messages .. ")")
check(pinned.messages[1].id == "pin7", "RET: pinned trim drops the oldest lines first (first kept = " .. tostring(pinned.messages[1] and pinned.messages[1].id) .. ")")
-- #486 note 4 (optional half): the first pinned trim of a session says so,
-- once — pinning reads as keep-forever, and the appends above trimmed the
-- pinned conversation repeatedly, so exactly one notice line may exist.
local trimNotices = 0
for _, msg in ipairs(pkg.printed) do
  if msg:find("pinned chat passed", 1, true) then
    trimNotices = trimNotices + 1
  end
end
check(trimNotices == 1, "RET: the first pinned trim prints exactly one notice line (got " .. trimNotices .. ")")
check(pinned.messages[2000].id == "pin2006", "RET: pinned trim keeps the newest line")

local overrideState = scaleState()
overrideState.config.pinnedMaxMessages = 5
local overrideKey = "wow::WOW::pinnedoverride"
seedConversation(overrideState, overrideKey, {
  channel = "WOW", displayName = "Pinned Override", pinned = true, lastActivityAt = NOW,
}, {})
for i = 1, 8 do
  Store.AppendIncoming(overrideState, overrideKey, {
    id = "ov" .. i, direction = "in", kind = "user", text = "line",
    sentAt = NOW - 8 + i, channel = "WOW",
  }, true)
end
local overrideConv = Store.Find(overrideState, overrideKey)
Store.AppendIncoming(overrideState, overrideKey, {
  id = "ov9", direction = "in", kind = "user", text = "last", sentAt = NOW, channel = "WOW",
}, true)
check(#overrideConv.messages == 5, "RET: state.config.pinnedMaxMessages overrides the pinned cap (got " .. #overrideConv.messages .. ")")

-- ── WIRE: NewWireId from a session hash set ────────────────────────────────
local wireNow = 1700000000
local rtWire, _ = H.NewRuntime(W, { now = function() return wireNow end })
local wireState = Store.New({
  maxMessagesPerConversation = 200,
  maxConversations = 10000,
  maxThreads = 50,
  messageMaxAge = HUGE_AGE,
  conversationMaxAge = HUGE_AGE,
}, function() return wireNow end)
local preUsed = base36(wireNow) .. "-" .. base36(7)
for i = 1, 500 do
  local messages = scaleMessages(9000 + i, 700000 + i * 10)
  if i == 1 then messages[1].wireId = preUsed end
  seedConversation(wireState, string.format("wow::WOW::w%03d", i), {
    channel = "WOW", displayName = "W" .. i, lastActivityAt = 3000 + i,
  }, messages)
end
rtWire.store = wireState

local scanCalls = 0
local originalForEach = Store.ForEachConversation
Store.ForEachConversation = function(...)
  scanCalls = scanCalls + 1
  return originalForEach(...)
end
local warmId = Send.NewWireId(rtWire)
check(type(warmId) == "string", "WIRE: first NewWireId issues an id")
local scansAfterWarm = scanCalls
rtWire.messageReactionWireSequence = 6
local bumped = Send.NewWireId(rtWire)
check(bumped ~= preUsed, "WIRE: a pre-used stored wireId is skipped (got " .. tostring(bumped) .. ", pre-used " .. preUsed .. ")")
check(bumped == base36(wireNow) .. "-" .. base36(8), "WIRE: the bump lands on the next free sequence (got " .. tostring(bumped) .. ")")
scanCalls = 0
local issued = {}
local allUnique = true
for _ = 1, 5 do
  local id = Send.NewWireId(rtWire)
  if issued[id] then allUnique = false end
  issued[id] = true
end
check(allUnique, "WIRE: warm-set NewWireId issues unique ids")
check(scanCalls == 0, "WIRE: warm-set NewWireId performs no store scan (ForEachConversation calls = " .. scanCalls .. ")")
Store.ForEachConversation = originalForEach

-- A malformed (non-table) record must not raise in NewWireId.
local rtBad, _ = H.NewRuntime(W, { now = function() return wireNow end })
local badState = Store.New({
  maxMessagesPerConversation = 200, maxConversations = 100, maxThreads = 50,
  messageMaxAge = HUGE_AGE, conversationMaxAge = HUGE_AGE,
}, function() return wireNow end)
badState.conversations["wow::WOW::broken"] = "garbage"
badState.threads["group::guild::broken"] = { messages = { "junk", 42, { id = "ok", sentAt = NOW } } }
seedConversation(badState, "wow::WOW::good", {
  channel = "WOW", displayName = "Good", lastActivityAt = NOW,
}, { { id = "1", direction = "in", kind = "user", text = "hi", sentAt = NOW, channel = "WOW" } })
rtBad.store = badState
local okBad, badId = pcall(Send.NewWireId, rtBad)
check(okBad and type(badId) == "string", "WIRE: NewWireId does not raise over a malformed record (err = " .. tostring(badId) .. ")")

-- ── QUA: quarantine covers account.threads too ─────────────────────────────
local account = {
  conversations = {
    ["wow::WOW::good"] = { messages = { { id = "1", direction = "in", kind = "user", text = "kept", sentAt = 1, channel = "WOW" } } },
    ["wow::WOW::bad"] = "garbage",
  },
  threads = {
    ["group::guild::badthread"] = { displayName = "NoMessages" },
    ["group::guild::badmsg"] = { messages = { { id = "2", direction = "in", kind = "user", text = "kept", sentAt = 2, channel = "GUILD" }, "junk", 42 } },
  },
}
local convQuarantined = W.QuarantineMalformedConversations(account)
check(convQuarantined == 2, "QUA: malformed records quarantined from both buckets (got " .. tostring(convQuarantined) .. ", expected 2)")
check(account.conversations["wow::WOW::bad"] == nil and account.threads["group::guild::badthread"] == nil,
  "QUA: malformed records dropped from conversations and threads")
check(type(account._corrupt) == "table" and account._corrupt.conversationRecords["wow::WOW::bad"] == "garbage"
  and type(account._corrupt.conversationRecords["group::guild::badthread"]) == "table",
  "QUA: both malformed records kept under _corrupt.conversationRecords")
local msgQuarantined = W.QuarantineMalformedMessages(account)
check(msgQuarantined == 2, "QUA: malformed message entries quarantined from threads (got " .. tostring(msgQuarantined) .. ", expected 2)")
check(#account.threads["group::guild::badmsg"].messages == 1 and account.threads["group::guild::badmsg"].messages[1].id == "2",
  "QUA: thread's valid message stays, bad entries removed")

-- ── QUA2: the same key malformed in BOTH buckets (#486 note 7) ─────────────
-- Keyed by key alone, the second bucket's record overwrote the first in the
-- collection table: the first was dropped from its bucket but never kept
-- under _corrupt, while the printed count still claimed both.
local dupAccount = {
  conversations = {
    ["wow::WOW::dup"] = "garbage-conv",
    ["wow::WOW::dupmsg"] = { messages = { { id = "1", direction = "in", kind = "user", text = "kept", sentAt = 1, channel = "WOW" }, "junkA" } },
  },
  threads = {
    ["wow::WOW::dup"] = "garbage-thread",
    ["wow::WOW::dupmsg"] = { messages = { { id = "2", direction = "in", kind = "user", text = "kept", sentAt = 2, channel = "WOW" }, "junkB", 42 } },
  },
}
local dupConvCount = W.QuarantineMalformedConversations(dupAccount)
check(dupConvCount == 2, "QUA2: both buckets' malformed records counted (got " .. tostring(dupConvCount) .. ", expected 2)")
check(dupAccount.conversations["wow::WOW::dup"] == nil and dupAccount.threads["wow::WOW::dup"] == nil,
  "QUA2: the duplicated key is dropped from both buckets")
check(type(dupAccount._corrupt) == "table"
  and dupAccount._corrupt.conversationRecords["wow::WOW::dup"] == "garbage-conv"
  and dupAccount._corrupt.conversationRecords["threads#wow::WOW::dup"] == "garbage-thread",
  "QUA2: BOTH buckets' records are kept under _corrupt (first bucket plain, second bucket-namespaced)")
local dupMsgCount = W.QuarantineMalformedMessages(dupAccount)
check(dupMsgCount == 3, "QUA2: bad entries from both buckets counted (got " .. tostring(dupMsgCount) .. ", expected 3)")
local keptEntries = type(dupAccount._corrupt) == "table" and dupAccount._corrupt.messageEntries["wow::WOW::dupmsg"] or {}
check(#keptEntries == 3 and keptEntries[1] == "junkA" and keptEntries[2] == "junkB" and keptEntries[3] == 42,
  "QUA2: bad entries from BOTH buckets are kept under the one key, in bucket order")

-- ── B5-37: QuarantineMalformedConversations preserves earlier _corrupt entries ─
local prevCorrupt = {
  conversations = { ["bnet::BN::alice#1234"] = "session-2-bad" },
  threads = {},
  _corrupt = {
    conversationRecords = {
      ["bnet::BN::alice#1234"] = "session-1-bad",
    },
  },
}
check(W.QuarantineMalformedConversations(prevCorrupt) == 1,
  "B5-37: second-session malformed record counted")
check(prevCorrupt._corrupt.conversationRecords["bnet::BN::alice#1234"] == "session-1-bad"
  and prevCorrupt._corrupt.conversationRecords["bnet::BN::alice#1234#2"] == "session-2-bad",
  "B5-37: earlier session quarantined record is preserved under original key, new one under #2")
prevCorrupt.conversations["bnet::BN::alice#1234"] = "session-3-bad"
W.QuarantineMalformedConversations(prevCorrupt)
check(prevCorrupt._corrupt.conversationRecords["bnet::BN::alice#1234#3"] == "session-3-bad",
  "B5-37: third-session malformed record lands under #3")

-- ── OTG: SaveSession caps history at 200 ───────────────────────────────────
local otgClock = 1700000000
_G.time = function() return otgClock end
_G.OnTheGrindDB = nil
_G.MightiePackDB = { modules = { OnTheGrind = true } }
local otgPkg = {}
otgPkg.Print = function(msg) end
local function loadOtg(path)
  local chunk, err = loadfile(root .. "/MightiePack/" .. path)
  check(chunk ~= nil, "OTG: loadfile " .. path .. ": " .. tostring(err))
  if chunk then
    local ok, runErr = pcall(chunk, "MightiePack", otgPkg)
    check(ok, "OTG: load " .. path .. ": " .. tostring(runErr))
  end
end
loadOtg("Modules/OnTheGrind/PriceSources.lua")
loadOtg("Modules/OnTheGrind/Core.lua")
local O = otgPkg.OnTheGrind
check(type(O) == "table" and type(O.SaveSession) == "function", "OTG: module loaded with SaveSession")

local function saveOne(start)
  O.current = {
    start = start, mapID = 1429, zoneName = "Westfall", player = "Testchar-Testrealm",
    settings = { priceSource = "Auctionator", qualityFilter = 1 },
    loot = { { itemID = 1001, quantity = 1 } }, liv = 100, currencyLooted = 0, itemCount = 1,
    paused = false, pauseStart = nil, pauseTotal = 0,
  }
  otgClock = start + 10
  return O.SaveSession()
end
local lastRecord
for i = 1, 201 do
  lastRecord = saveOne(1700000000 + i * 100)
end
local hist = O.History()
check(#hist.sessions == 200, "OTG: 201 saves keep 200 history records (got " .. #hist.sessions .. ")")
check(hist.nextSessionID == 202, "OTG: nextSessionID stays monotonic past the cap (got " .. tostring(hist.nextSessionID) .. ")")
check(lastRecord ~= nil and lastRecord.id == 201, "OTG: newest record is id 201 (got " .. tostring(lastRecord and lastRecord.id) .. ")")
check(hist.sessions[#hist.sessions].id == 201, "OTG: newest record is last in the history")
check(hist.sessions[1].id == 2, "OTG: oldest record dropped, id 1 gone (first kept id = " .. tostring(hist.sessions[1] and hist.sessions[1].id) .. ")")
local beforeDedupe = #hist.sessions
O.current = {
  sessionID = lastRecord.id,
  start = 1700000000 + 201 * 100, mapID = 1429, zoneName = "Westfall", player = "Testchar-Testrealm",
  settings = { priceSource = "Auctionator", qualityFilter = 1 },
  loot = { { itemID = 1001, quantity = 1 } }, liv = 100, currencyLooted = 0, itemCount = 1,
  paused = false, pauseStart = nil, pauseTotal = 0,
}
otgClock = 1700000000 + 201 * 100 + 20
O.SaveSession() -- re-saving the same sessionID dedupes even at the cap
check(#hist.sessions == beforeDedupe, "OTG: re-saving the same sessionID dedupes even at the cap (got " .. #hist.sessions .. ")")
check(hist.nextSessionID == 202, "OTG: dedupe re-save leaves nextSessionID alone")

-- ── OTG2: a far-over-cap history trims in one pass (#486 note 5) ───────────
-- Seeded directly (SaveSession trims on every save, so 1,000 rows can only
-- exist by seeding): one more save must land at the 200 cap with the newest
-- kept in order — and must not do it with table.remove(hist.sessions, 1)
-- in a loop (the module's only table.remove call was that loop).
for i = 1, 1000 do
  hist.sessions[i] = { id = i, startTime = 1700000000 + i * 100 }
end
hist.nextSessionID = 1001
local removeCalls = 0
local originalRemove = table.remove
table.remove = function(...)
  removeCalls = removeCalls + 1
  return originalRemove(...)
end
saveOne(1700000000 + 1001 * 100)
table.remove = originalRemove
check(#hist.sessions == 200, "OTG2: a 1,001-row history trims to the 200 cap (got " .. #hist.sessions .. ")")
check(removeCalls == 0, "OTG2: the trim makes zero table.remove calls (got " .. removeCalls .. ")")
local orderOk = true
for k = 1, 200 do
  if hist.sessions[k] == nil or hist.sessions[k].id ~= 801 + k then orderOk = false end
end
check(orderOk and hist.sessions[1].id == 802 and hist.sessions[200].id == 1001,
  "OTG2: the newest 200 records are kept, in order (first = "
  .. tostring(hist.sessions[1] and hist.sessions[1].id) .. ", last = "
  .. tostring(hist.sessions[200] and hist.sessions[200].id) .. ")")

-- ── OTG3: a missing nextSessionID rebuilds past the surviving ids ──────────
-- #486 note 6: #sessions + 1 counts the CAPPED array — after front trims
-- the survivors carry far higher ids, and rebuilding from the count
-- reissues them. The rebuild is max(record.id) + 1.
hist.nextSessionID = nil
local rebuilt = O.History()
check(rebuilt.nextSessionID == 1002,
  "OTG3: nextSessionID rebuilds as max(id) + 1 (got " .. tostring(rebuilt.nextSessionID) .. ", expected 1002)")

if failed > 0 then
  io.stderr:write("whispers_scale_spec: " .. failed .. " of " .. checks .. " checks FAILED\n")
  os.exit(1)
end
print("whispers_scale_spec: " .. checks .. " checks passed")
