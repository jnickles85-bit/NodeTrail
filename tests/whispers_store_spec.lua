-- whispers_store_spec.lua — the Whispers store + retention (spec §8, §17,
-- amendments A4 / A7).
--
-- Pins:
--   S1  caps: 200 lines per conversation, 100 conversations, 30-day age limits;
--   S2  pinned conversations are exempt from conversation expiry and eviction
--       but NOT from the message trim — they keep the 2000-line safety cap
--       instead of the 200-line cap (the cap itself is pinned in
--       whispers_scale_spec.lua) — and the queued state does not exist at all
--       (A4: no IsQueued, no exemption);
--   S3  A7 — an append whose id already exists in the conversation is ignored
--       (no unread bump, no activity move);
--   S4  EvictOldest drops the least-recently-active non-retained conversation,
--       tie-break by smaller key; unused conversations are never evicted;
--   S5  unread increments only when the conversation is not active; MarkUnread
--       recomputes from the unanswered run; MarkRead clears;
--   S6  compaction drops exactly the §8.2 fields and never touches a line
--       with `delivery`;
--   S7  chronological insert keeps preview/activity on the newest line and
--       never rolls them back; activeStatus is cleared only by a superseding
--       incoming user line;
--   S8  MigrateConversation merges lines chronologically (deduped) and retires
--       the old record through onConversationRemoved.
--
-- Run from the repo root:  lua5.1 tests/whispers_store_spec.lua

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
local MM = Store.MessageMetadata

local NOW = 2000000000
local DAY = 86400

local function newStore(config)
  local state = Store.New(config or {
    maxMessagesPerConversation = 200,
    maxConversations = 100,
    messageMaxAge = 30 * DAY,
    conversationMaxAge = 30 * DAY,
  }, function()
    return NOW
  end)
  state.removed = {}
  state.onConversationRemoved = function(key, conversation, reason)
    state.removed[#state.removed + 1] = { key = key, reason = reason, conversation = conversation }
  end
  state.guidChanges = {}
  state.onConversationGUIDChanged = function(key, oldGuid, newGuid)
    state.guidChanges[#state.guidChanges + 1] = { key = key, oldGuid = oldGuid, newGuid = newGuid }
  end
  return state
end

local seq = 0
local function msg(overrides)
  seq = seq + 1
  local m = {
    id = tostring(1000 + seq),
    direction = "in",
    kind = "user",
    text = "line " .. seq,
    sentAt = NOW,
    channel = "WOW",
    lineID = 1000 + seq,
    playerName = "Bob",
  }
  for k, v in pairs(overrides or {}) do
    m[k] = v
  end
  return m
end

-- ── S1: caps ────────────────────────────────────────────────────────────────
local state = newStore()
local key = "wow::WOW::bob"
for i = 1, 250 do
  Store.AppendIncoming(state, key, msg({ id = "cap" .. i, lineID = i, sentAt = NOW - 1 }), true)
end
local conv = Store.Find(state, key)
check(#conv.messages == 200, "200 lines cap enforced (got " .. #conv.messages .. ")")
check(conv.messages[1].id == "cap51", "trim drops the oldest lines, keeps the newest 200")
check(conv.messages[200].id == "cap250", "the newest line is the last one")

-- 100 conversations cap
local capState = newStore()
for i = 1, 105 do
  Store.AppendIncoming(capState, "wow::WOW::c" .. string.format("%03d", i), msg({ id = "c" .. i, sentAt = NOW - 1000 + i }), true)
end
local count = 0
for _ in pairs(capState.conversations) do
  count = count + 1
end
check(count == 100, "100 conversations cap enforced (got " .. count .. ")")
check(Store.Find(capState, "wow::WOW::c001") == nil, "the oldest conversation was evicted")
check(Store.Find(capState, "wow::WOW::c105") ~= nil, "the newest conversation survived")

-- 30-day age limits: a conversation whose last activity is older than 30 days
-- expires on the next sweep (Apply/ExpireAll), and old lines expire inside a
-- live conversation.
local ageState = newStore()
Store.AppendIncoming(ageState, "wow::WOW::old", msg({ id = "old1", sentAt = NOW - 31 * DAY }), true)
Store.AppendIncoming(ageState, "wow::WOW::fresh", msg({ id = "fresh1", sentAt = NOW - 1 * DAY }), true)
Store.ExpireAll(ageState, NOW)
check(Store.Find(ageState, "wow::WOW::old") == nil, "a conversation idle past conversationMaxAge expires")
check(Store.Find(ageState, "wow::WOW::fresh") ~= nil, "a conversation inside the age limit survives")

local mixState = newStore()
Store.AppendIncoming(mixState, "wow::WOW::mix", msg({ id = "m-old", sentAt = NOW - 31 * DAY }), true)
Store.AppendIncoming(mixState, "wow::WOW::mix", msg({ id = "m-new", sentAt = NOW - 1 }), true)
Store.ExpireAll(mixState, NOW)
local mix = Store.Find(mixState, "wow::WOW::mix")
check(mix ~= nil, "the conversation survives while it has a fresh line")
check(#mix.messages == 1 and mix.messages[1].id == "m-new",
  "a line older than messageMaxAge is expired inside a live conversation")

check(Retention.IsExpired(nil, 30 * DAY, NOW) == false, "unknown age (nil) is not expired")
check(Retention.IsExpired(0, 30 * DAY, NOW) == false, "unknown age (0) is not expired")
check(Retention.IsExpired(NOW - 31 * DAY, 30 * DAY, NOW) == true, "31 days is expired")
check(Retention.IsExpired(NOW - 29 * DAY, 30 * DAY, NOW) == false, "29 days is not expired")
check(Retention.IsExpired(NOW - 999 * DAY, nil, NOW) == false, "a non-number maxAge never expires")
check(Retention.FOREVER_SECONDS == 100 * 365 * 86400, "FOREVER_SECONDS is a century, not 0/nil")

-- ── S2: pinned retention; A4 no queued state ────────────────────────────────
check(Retention.IsQueued == nil, "A4: there is no IsQueued predicate in the module at all")
check(Store.StoreRetention.IsRetained({ pinned = true }) == true, "pinned is the retention exemption")
check(Store.StoreRetention.IsRetained({ pinned = false, messages = { { delivery = "failed" } } }) == false,
  "A4: no message delivery state exempts a conversation — only pinned does")

local pinState = newStore()
Store.AppendIncoming(pinState, "wow::WOW::pinned", msg({ id = "p1", sentAt = NOW - 60 * DAY }), true)
Store.Pin(pinState, "wow::WOW::pinned")
Store.ExpireAll(pinState, NOW)
check(Store.Find(pinState, "wow::WOW::pinned") ~= nil, "a pinned conversation survives conversationMaxAge")
for i = 1, 220 do
  Store.AppendIncoming(pinState, "wow::WOW::pinned", msg({ id = "p" .. i, sentAt = NOW - 60 * DAY }), true)
end
local pinned = Store.Find(pinState, "wow::WOW::pinned")
-- M-04d: a pinned conversation is NOT exempt from the message trim any more —
-- it keeps the 2000-line safety cap (StoreRetention.PINNED_MAX_MESSAGES)
-- instead of the 200-line cap. This 220-line fixture sits well under that
-- cap, so it only proves the 200-line cap does not apply to pinned lines; it
-- no longer pins an exemption. The 2000-line trim itself is pinned in
-- whispers_scale_spec.lua (RET: pinned trims to the 2000-message cap).
check(#pinned.messages == 220,
  "a pinned conversation keeps its lines past the 200-line cap (220 < 2000 pinned cap; got " .. #pinned.messages .. ")")
Store.ExpireAll(pinState, NOW)
check(#pinned.messages == 220, "a pinned conversation's old lines survive messageMaxAge too (got " .. #pinned.messages .. ")")

-- Pinned conversations are never evicted while unpinned ones exist.
local pinEvict = newStore({ maxMessagesPerConversation = 200, maxConversations = 2, messageMaxAge = 30 * DAY, conversationMaxAge = 30 * DAY })
Store.AppendIncoming(pinEvict, "wow::WOW::pinned", msg({ id = "pe-p", sentAt = NOW - 5000 }), true)
Store.Pin(pinEvict, "wow::WOW::pinned")
Store.AppendIncoming(pinEvict, "wow::WOW::a", msg({ id = "pe-a", sentAt = NOW - 4000 }), true)
Store.AppendIncoming(pinEvict, "wow::WOW::b", msg({ id = "pe-b", sentAt = NOW - 3000 }), true)
check(Store.Find(pinEvict, "wow::WOW::pinned") ~= nil, "a pinned conversation is never evicted (oldest but pinned)")
check(Store.Find(pinEvict, "wow::WOW::a") == nil, "the least-recently-active unpinned conversation was evicted")

-- N-01: Unpin honours state.now for the ExpireAll leg, and drains an
-- over-cap store in one call (EvictOldest evicts one per call).
local unpinState = newStore()
Store.AppendIncoming(unpinState, "wow::WOW::stale", msg({ id = "u1", sentAt = NOW - 60 * DAY }), true)
Store.Pin(unpinState, "wow::WOW::stale")
Store.Unpin(unpinState, "wow::WOW::stale")
check(Store.Find(unpinState, "wow::WOW::stale") == nil,
  "N-01. Unpin expires the unpinned conversation against state.now")
local capState = newStore({ maxMessagesPerConversation = 200, maxConversations = 2, messageMaxAge = 30 * DAY, conversationMaxAge = 30 * DAY })
-- Seeded by direct bucket insertion, NOT EnsureConversation: Ensure caps
-- at creation time, so an ensure-built store is never actually over cap
-- and the drain below would be vacuous (found during the #488 note 5
-- build — the scenario now genuinely holds 4 records against a cap of 2).
for i, suffix in ipairs({ "one", "two", "three", "four" }) do
  capState.conversations["wow::WOW::" .. suffix] = {
    conversationKey = "wow::WOW::" .. suffix, channel = "WOW", displayName = suffix,
    messages = { { id = "cap-" .. suffix } }, lastActivityAt = NOW - (5 - i) * 100,
    unreadCount = 0, unreadActivityCount = 0,
  }
end
Store.Pin(capState, "wow::WOW::one")
Store.Unpin(capState, "wow::WOW::one")
local live = 0
for _, conv in pairs(capState.conversations) do if type(conv) == "table" then live = live + 1 end end
check(live == 2, "N-01. unpinning an over-cap store lands within cap in one call (got " .. live .. " live, cap 2)")

-- N-01b (#488 note 5): the drain is the one-pass form, not the
-- evict-one-and-rescan loop — Unpin must not call EvictOldest at all,
-- and the end state is the same as N-01's.
local passState = newStore({ maxMessagesPerConversation = 200, maxConversations = 2, messageMaxAge = 30 * DAY, conversationMaxAge = 30 * DAY })
for i, suffix in ipairs({ "one", "two", "three", "four" }) do
  passState.conversations["wow::WOW::" .. suffix] = {
    conversationKey = "wow::WOW::" .. suffix, channel = "WOW", displayName = suffix,
    messages = { { id = "cap-" .. suffix } }, lastActivityAt = NOW - (5 - i) * 100,
    unreadCount = 0, unreadActivityCount = 0,
  }
end
local evictCalls = 0
local originalEvict = Store.StoreRetention.EvictOldest
Store.StoreRetention.EvictOldest = function(...)
  evictCalls = evictCalls + 1
  return originalEvict(...)
end
Store.Pin(passState, "wow::WOW::one")
Store.Unpin(passState, "wow::WOW::one")
Store.StoreRetention.EvictOldest = originalEvict
local passLive = 0
for _, conv in pairs(passState.conversations) do if type(conv) == "table" then passLive = passLive + 1 end end
check(evictCalls == 0, "N-01b. Unpin drains without a single EvictOldest call (got " .. evictCalls .. ")")
check(passLive == 2, "N-01b. the one-pass drain lands within cap, same end state (got " .. passLive .. " live, cap 2)")

-- ── S3: A7 dedupe by message id ─────────────────────────────────────────────
local dupState = newStore()
local dkey = "wow::WOW::bob"
Store.AppendIncoming(dupState, dkey, msg({ id = "7001", lineID = 7001, text = "hello" }), false)
local before = Store.Find(dupState, dkey)
check(before.unreadCount == 1, "the first incoming line counted one unread")
check(Store.AppendIncoming(dupState, dkey, msg({ id = "7001", lineID = 7001, text = "hello" }), false) == false,
  "A7: an append whose id already exists returns false")
check(#before.messages == 1, "A7: the duplicate was not inserted")
check(before.unreadCount == 1, "A7: the duplicate moved no unread")
check(Store.AppendIncoming(dupState, dkey, msg({ id = "7002", lineID = 7002, text = "second" }), false) ~= false,
  "a new id still appends")
check(Store.AppendOutgoing(dupState, dkey, msg({ id = "7002", lineID = 7002, direction = "out", text = "echo" })) == false,
  "A7: the outgoing path dedupes by the same id (a self-whisper echo pair)")
check(Store.InsertIncomingChronological(dupState, dkey, msg({ id = "7001", lineID = 7001, text = "hello" }), false) == false,
  "A7: the chronological-insert path dedupes by the same id")
check(#Store.Find(dupState, dkey).messages == 2, "two distinct lines remain")

-- ── S4: EvictOldest tie-break by smaller key; unused never evicted ──────────
local tieState = newStore({ maxMessagesPerConversation = 200, maxConversations = 10, messageMaxAge = 30 * DAY, conversationMaxAge = 30 * DAY })
Store.AppendIncoming(tieState, "wow::WOW::zed", msg({ id = "t1", sentAt = NOW - 500 }), true)
Store.AppendIncoming(tieState, "wow::WOW::amy", msg({ id = "t2", sentAt = NOW - 500 }), true)
Store.AppendIncoming(tieState, "wow::WOW::mid", msg({ id = "t3", sentAt = NOW - 400 }), true)
tieState.config.maxConversations = 2
-- tie on lastActivityAt: the smaller key ("amy") goes first
local evicted = Store.StoreRetention.EvictOldest(tieState, nil)
check(evicted == "wow::WOW::amy", "EvictOldest tie-break picks the smaller key, got " .. tostring(evicted))
check(Store.Find(tieState, "wow::WOW::zed") ~= nil, "the larger key survived the tie")
check(Store.Find(tieState, "wow::WOW::mid") ~= nil, "the most recent conversation survived")

-- Unused conversations take no place at the limit and are never evicted.
local unusedState = newStore({ maxMessagesPerConversation = 200, maxConversations = 1, messageMaxAge = 30 * DAY, conversationMaxAge = 30 * DAY })
Store.EnsureConversation(unusedState, "wow::WOW::empty")           -- no messages, lastActivityAt 0
Store.EnsureConversation(unusedState, "wow::WOW::empty2", nil)
Store.AppendIncoming(unusedState, "wow::WOW::real", msg({ id = "u1", sentAt = NOW - 10 }), true)
check(Store.Find(unusedState, "wow::WOW::empty") ~= nil, "an unused conversation is never evicted")
check(Store.Find(unusedState, "wow::WOW::real") ~= nil, "the real conversation counts as the one allowed")
check(Store.StoreRetention.EvictOldest(unusedState, nil) == nil, "no eviction while only unused + 1 real exist")

-- EvictOldest exempts the protected key (soft overflow instead of dropping the
-- line being appended) and skips a retired record.
local protState = newStore({ maxMessagesPerConversation = 200, maxConversations = 1, messageMaxAge = 30 * DAY, conversationMaxAge = 30 * DAY })
Store.AppendIncoming(protState, "wow::WOW::a", msg({ id = "pa", sentAt = NOW - 100 }), true)
Store.AppendIncoming(protState, "wow::WOW::b", msg({ id = "pb", sentAt = NOW - 50 }), true)
check(Store.Find(protState, "wow::WOW::b") ~= nil, "the protected (just created) conversation is never evicted")
check(Store.Find(protState, "wow::WOW::a") == nil, "the older conversation was evicted to make room")

-- ── S5: unread semantics ────────────────────────────────────────────────────
local unreadState = newStore()
local ukey = "wow::WOW::bob"
Store.AppendIncoming(unreadState, ukey, msg({ id = "r1", lineID = 1 }), false)
Store.AppendIncoming(unreadState, ukey, msg({ id = "r2", lineID = 2 }), true)
local uconv = Store.Find(unreadState, ukey)
check(uconv.unreadCount == 1, "unread increments only when the conversation is not active")

Store.MarkRead(unreadState, ukey)
check(uconv.unreadCount == 0 and uconv.unreadActivityCount == 0, "MarkRead clears the counters")

-- MarkUnread walks back from the newest line: incoming user lines until an
-- outgoing user line with no delivery.
Store.AppendIncoming(unreadState, ukey, msg({ id = "r3", lineID = 3 }), true)
Store.AppendIncoming(unreadState, ukey, msg({ id = "r4", lineID = 4 }), true)
Store.AppendOutgoing(unreadState, ukey, msg({ id = "r5", lineID = 5, direction = "out", text = "my reply" }))
Store.AppendIncoming(unreadState, ukey, msg({ id = "r6", lineID = 6 }), true)
Store.MarkUnread(unreadState, ukey)
check(uconv.unreadCount == 1, "MarkUnread counts the unanswered incoming run after our last reply, got " .. uconv.unreadCount)

-- A failed outgoing line (delivery set) is not a delivered reply: the walk
-- keeps counting past it.
Store.AppendIncoming(unreadState, ukey, msg({ id = "r7", lineID = 7 }), true)
Store.AppendOutgoing(unreadState, ukey, msg({ id = "r8", lineID = 8, direction = "out", text = "failed", delivery = "failed" }))
Store.MarkUnread(unreadState, ukey)
check(uconv.unreadCount == 2, "a failed outgoing line does not stop the unanswered run, got " .. uconv.unreadCount)

-- ── S6: compaction ──────────────────────────────────────────────────────────
local compactState = newStore()
local ckey = "wow::WOW::bob"
compactState.conversations[ckey] = Store.NewRecord.New(ckey, { channel = "WOW", displayName = "Bob", classTag = "MAGE" })
local cconv = compactState.conversations[ckey]
local incoming = {
  id = "c1", direction = "in", kind = "user", text = "hi", sentAt = NOW, channel = "WOW",
  eventName = "CHAT_MSG_WHISPER", className = "Mage", raceName = "Human", raceTag = "Human",
  factionName = "Alliance", isCensored = false, guid = "Player-1", bnetAccountID = 5,
  battleTag = "Bob#1", gameAccountName = "Bob-Realm", classTag = "MAGE", playerName = "Bob",
}
Store.AppendIncoming(compactState, ckey, incoming, true)
for _, field in ipairs({ "eventName", "className", "raceName", "raceTag", "factionName", "guid", "bnetAccountID", "battleTag", "gameAccountName", "isCensored" }) do
  check(incoming[field] == nil, "compaction dropped " .. field .. " off a plain WOW line")
end
check(incoming.classTag == nil, "compaction dropped classTag when it equals the conversation's")
check(incoming.playerName == "Bob", "compaction kept playerName on an incoming line")
check(incoming.text == "hi" and incoming.sentAt == NOW and incoming.channel == "WOW", "compaction kept text/sentAt/channel")

local keepState = newStore()
local kkey = "wow::WOW::bob"
keepState.conversations[kkey] = Store.NewRecord.New(kkey, { channel = "WOW", displayName = "Bob", classTag = "MAGE" })
local censored = {
  id = "c2", direction = "in", kind = "user", text = "!!", sentAt = NOW, channel = "WOW",
  isCensored = true, playerName = "Bob",
}
Store.AppendIncoming(keepState, kkey, censored, true)
check(censored.isCensored == true, "compaction keeps isCensored when it is true")
local earlier = Store.Find(keepState, kkey).messages[1]
local reclass = {
  id = "c2b", direction = "in", kind = "user", text = "new class", sentAt = NOW + 1, channel = "WOW",
  classTag = "WARRIOR", playerName = "Bob",
}
Store.AppendIncoming(keepState, kkey, reclass, true)
check(Store.Find(keepState, kkey).classTag == "WARRIOR", "a class change moves the conversation's classTag")
check(earlier.classTag == "MAGE", "the earlier incoming line inherited the old classTag")
check(reclass.classTag == nil, "compaction dropped the new line's classTag once the conversation holds it")

local outState = newStore()
local okey = "wow::WOW::bob"
outState.conversations[okey] = Store.NewRecord.New(okey, { channel = "WOW", displayName = "Bob", classTag = "MAGE" })
local outgoing = {
  id = "c3", direction = "out", kind = "user", text = "yo", sentAt = NOW, channel = "WOW",
  playerName = "Bob", classTag = "MAGE", senderName = "Tester", senderClassTag = "MAGE",
}
Store.AppendOutgoing(outState, okey, outgoing)
check(outgoing.playerName == nil and outgoing.classTag == nil and outgoing.channel == nil,
  "compaction drops playerName/classTag/channel on an outgoing line")
check(outgoing.senderName == "Tester" and outgoing.senderClassTag == "MAGE",
  "compaction keeps the sending character's senderName/senderClassTag")

local failState = newStore()
local fkey = "wow::WOW::bob"
failState.conversations[fkey] = Store.NewRecord.New(fkey, { channel = "WOW", displayName = "Bob" })
local failedLine = {
  id = "c4", direction = "out", kind = "user", text = "lost", sentAt = NOW, channel = "WOW",
  delivery = "failed", blockedReason = "Player not found", target = "Bob", guid = "Player-1",
  playerName = "Bob", classTag = "MAGE",
}
Store.AppendOutgoing(failState, fkey, failedLine)
check(failedLine.delivery == "failed" and failedLine.blockedReason == "Player not found",
  "a line with delivery is never compacted")
check(failedLine.target == "Bob" and failedLine.guid == "Player-1" and failedLine.playerName == "Bob"
  and failedLine.classTag == "MAGE" and failedLine.channel == "WOW",
  "a delivery line keeps every field a resend needs")
check(failedLine.eventName == nil and failedLine.className == nil,
  "even a delivery line drops the always-dropped bookkeeping fields")

-- ── S7: chronological insert + activeStatus ──────────────────────────────────
local histState = newStore()
local hkey = "wow::WOW::bob"
Store.AppendIncoming(histState, hkey, msg({ id = "h2", lineID = 20, sentAt = NOW - 10, text = "newest" }), true)
local hconv = Store.Find(histState, hkey)
Store.InsertIncomingChronological(histState, hkey, msg({ id = "h1", lineID = 10, sentAt = NOW - 100, text = "older" }), true)
check(#hconv.messages == 2, "the older line was inserted")
check(hconv.messages[1].id == "h1" and hconv.messages[2].id == "h2", "lines are ordered by (sentAt, lineID)")
check(hconv.lastPreview == "newest", "an older replay does not roll the preview back")
check(hconv.lastActivityAt == NOW - 10, "an older replay does not roll activity back")
check(hconv.lastActivityLineID == 20, "activity line id stays on the newest line")

-- A newer chronological insert moves the preview/activity forward.
Store.InsertIncomingChronological(histState, hkey, msg({ id = "h3", lineID = 30, sentAt = NOW, text = "latest" }), true)
check(hconv.lastPreview == "latest", "a newer insert moves the preview")
check(hconv.lastActivityAt == NOW and hconv.lastActivityLineID == 30, "a newer insert moves activity")

-- activeStatus: set, not cleared by an older/same-time line, cleared by a
-- superseding incoming user line.
Store.SetActiveStatus(histState, hkey, { eventName = "CHAT_MSG_AFK", text = "", sentAt = NOW - 5, lineID = 25 })
check(hconv.activeStatus ~= nil, "SetActiveStatus attached the status")
Store.InsertIncomingChronological(histState, hkey, msg({ id = "h4", lineID = 22, sentAt = NOW - 6, text = "older than status" }), true)
check(hconv.activeStatus ~= nil, "a line older than the status does not clear it")
Store.InsertIncomingChronological(histState, hkey, msg({ id = "h5", lineID = 26, sentAt = NOW - 5, text = "same second, higher lineID" }), true)
check(hconv.activeStatus == nil, "a superseding incoming user line clears activeStatus")

-- AppendIncoming clears the status on a new user line as well.
Store.SetActiveStatus(histState, hkey, { eventName = "CHAT_MSG_DND", text = "", sentAt = NOW, lineID = 40 })
Store.AppendIncoming(histState, hkey, msg({ id = "h6", lineID = 41, sentAt = NOW + 1 }), true)
check(hconv.activeStatus == nil, "AppendIncoming clears activeStatus on an incoming user line")

-- ── S8: migration ───────────────────────────────────────────────────────────
local migState = newStore()
local qkey = "quarantine::bob"
local rkey = "wow::WOW::bob"
Store.AppendIncoming(migState, qkey, msg({ id = "q1", lineID = 5, sentAt = NOW - 50, text = "first" }), false)
Store.AppendIncoming(migState, rkey, msg({ id = "r1", lineID = 8, sentAt = NOW - 20, text = "third" }), false)
local target = Store.MigrateConversation(migState, qkey, rkey)
check(target == Store.Find(migState, rkey), "migration returns the surviving conversation")
check(Store.Find(migState, qkey) == nil, "the old record is retired")
check(target ~= nil and #target.messages == 2, "both lines are on the surviving record")
check(target.messages[1].id == "q1" and target.messages[2].id == "r1",
  "migrated lines are merged in chronological order")
check(target.unreadCount == 2, "unread counts were folded together")
check(migState.removed[1] ~= nil and migState.removed[1].key == qkey,
  "onConversationRemoved fired for the retired record")

-- Migrating again with a duplicate id is a no-op merge.
Store.AppendIncoming(migState, qkey, msg({ id = "q1", lineID = 5, sentAt = NOW - 50, text = "first" }), false)
Store.MigrateConversation(migState, qkey, rkey)
check(#Store.Find(migState, rkey).messages == 2, "a duplicate id is not inserted twice during migration")

-- ── S9: F2 — a malformed saved record never raises ──────────────────────────
-- (Ruth's #439 audit F2.) A record that is not a table, or a table with no
-- messages table, must not raise in the retention sweeps or on an append.
local badState = newStore()
badState.conversations["wow::WOW::nomsg"] = { displayName = "NoMsg" }
badState.conversations["wow::WOW::string"] = "garbage"
badState.conversations["wow::WOW::badmsg"] = { displayName = "BadMsg", messages = "oops", lastActivityAt = NOW - 10 }
local okExpire, errExpire = pcall(Store.ExpireAll, badState, NOW)
check(okExpire, "F2: ExpireAll does not raise over a malformed record: " .. tostring(errExpire))
local okApply, errApply = pcall(Store.ApplyRetention, badState, NOW)
check(okApply, "F2: the retention Apply pass does not raise over a malformed record: " .. tostring(errApply))
local okTrim, errTrim = pcall(Retention.TrimMessages, nil, 200)
check(okTrim, "F2: Retention.TrimMessages tolerates a missing messages table: " .. tostring(errTrim))

-- An append into a malformed record replaces it with a fresh record (the bad
-- one is kept aside) instead of raising on table.insert.
local okAppend, errAppend = pcall(Store.AppendIncoming, badState, "wow::WOW::nomsg",
  msg({ id = "f1", lineID = 201, sentAt = NOW, text = "after the bad record" }), false)
check(okAppend, "F2: an append into a record with no messages table does not raise: " .. tostring(errAppend))
local recovered = Store.Find(badState, "wow::WOW::nomsg")
check(recovered ~= nil and type(recovered.messages) == "table" and #recovered.messages == 1
  and recovered.messages[1].text == "after the bad record",
  "F2: the line lands in a fresh record for that conversation")
check(type(badState.corruptRecords) == "table" and type(badState.corruptRecords["wow::WOW::nomsg"]) == "table",
  "F2: the malformed record was kept aside under state.corruptRecords")
local okAppendStr, errAppendStr = pcall(Store.AppendIncoming, badState, "wow::WOW::string",
  msg({ id = "f2", lineID = 202, sentAt = NOW, text = "after the bad string" }), false)
check(okAppendStr, "F2: an append into a non-table record does not raise: " .. tostring(errAppendStr))
local recoveredStr = Store.Find(badState, "wow::WOW::string")
check(recoveredStr ~= nil and type(recoveredStr.messages) == "table" and #recoveredStr.messages == 1,
  "F2: the non-table record was replaced by a fresh record")

-- ── S10: W-01 — a non-table message entry never raises and is quarantined ───
-- (Whispers audit at 6af4e22, blocker W-01.) A record whose messages array
-- holds a non-table entry (hand-edited / truncated MightiePackWhisperDB:
-- { {...}, "garbage", 42 }) passes Store.IsUsableConversation, then raises in
-- ExpireAll (Retention.ExpireMessages reads entry.sentAt) and on append. The
-- bad entries are moved aside (never silently dropped) and the valid lines
-- and their order survive.
local function corruptConversation()
  return {
    conversationKey = "wow::WOW::truncated",
    channel = "WOW",
    displayName = "Truncated",
    unreadCount = 0,
    unreadActivityCount = 0,
    lastActivityAt = NOW - 60,
    messages = {
      { id = "t1", direction = "in", kind = "user", text = "kept line", sentAt = NOW - 60, channel = "WOW", lineID = 1 },
      "garbage",
      42,
    },
  }
end
local ekey = "wow::WOW::truncated"

-- (a) ExpireAll does not raise; the valid line is retained and the bad entries
-- are handed to the corruption callback.
local entryState = newStore()
local entryQuarantine = {}
entryState.onCorruptMessages = function(key, entries)
  entryQuarantine[key] = entryQuarantine[key] or {}
  for _, entry in ipairs(entries) do
    table.insert(entryQuarantine[key], entry)
  end
end
entryState.conversations[ekey] = corruptConversation()
local okEntryExpire, errEntryExpire = pcall(Store.ExpireAll, entryState, NOW)
check(okEntryExpire, "W-01: ExpireAll does not raise over a non-table message entry: " .. tostring(errEntryExpire))
local entryConv = Store.Find(entryState, ekey)
check(entryConv ~= nil and #entryConv.messages == 1 and entryConv.messages[1].text == "kept line",
  "W-01: ExpireAll keeps the valid line and drops only the non-table entries")
check(type(entryQuarantine[ekey]) == "table" and #entryQuarantine[ekey] == 2
  and entryQuarantine[ekey][1] == "garbage" and entryQuarantine[ekey][2] == 42,
  "W-01: the non-table entries are quarantined aside in order (never silently dropped)")

-- Same under the retention Apply pass and the throttled cross-conversation sweep.
local applyEntryState = newStore()
applyEntryState.conversations[ekey] = corruptConversation()
local okEntryApply, errEntryApply = pcall(Store.ApplyRetention, applyEntryState, NOW)
check(okEntryApply, "W-01: the retention Apply pass does not raise over a non-table entry: " .. tostring(errEntryApply))
local applyConv = Store.Find(applyEntryState, ekey)
check(applyConv ~= nil and #applyConv.messages == 1 and type(applyEntryState.corruptMessageEntries) == "table"
  and type(applyEntryState.corruptMessageEntries[ekey]) == "table" and #applyEntryState.corruptMessageEntries[ekey] == 2,
  "W-01: with no corruption callback the bad entries are kept under state.corruptMessageEntries")

-- (b) AppendIncoming into a conversation carrying bad entries does not raise,
-- keeps the valid line, stores the new line and quarantines the bad entries.
local appendEntryState = newStore()
appendEntryState.conversations[ekey] = corruptConversation()
local okEntryHas, errEntryHas = pcall(Store.HasMessageId, Store.Find(appendEntryState, ekey), "t1")
check(okEntryHas, "W-01: HasMessageId does not raise over a non-table entry: " .. tostring(errEntryHas))
local okEntryAppend, errEntryAppend = pcall(Store.AppendIncoming, appendEntryState, ekey,
  msg({ id = "t2", lineID = 2, sentAt = NOW - 30, text = "new line" }), true)
check(okEntryAppend, "W-01: AppendIncoming does not raise over a non-table entry: " .. tostring(errEntryAppend))
local appendConv = Store.Find(appendEntryState, ekey)
check(appendConv ~= nil and #appendConv.messages == 2
  and appendConv.messages[1].text == "kept line" and appendConv.messages[2].text == "new line",
  "W-01: the append keeps the valid line and stores the new one")
check(type(appendEntryState.corruptMessageEntries) == "table"
  and type(appendEntryState.corruptMessageEntries[ekey]) == "table"
  and #appendEntryState.corruptMessageEntries[ekey] == 2,
  "W-01: the append quarantines the bad entries under state.corruptMessageEntries")

-- A fresh append into a record whose FIRST lines are bad entries too.
local leadEntryState = newStore()
leadEntryState.conversations[ekey] = {
  conversationKey = ekey, channel = "WOW", unreadCount = 0, unreadActivityCount = 0,
  lastActivityAt = NOW - 60,
  messages = { "garbage", { id = "t9", direction = "in", kind = "user", text = "valid", sentAt = NOW - 60, channel = "WOW", lineID = 9 }, 42 },
}
local okLeadAppend, errLeadAppend = pcall(Store.AppendIncoming, leadEntryState, ekey,
  msg({ id = "t10", lineID = 10, sentAt = NOW - 10, text = "after" }), true)
check(okLeadAppend, "W-01: an append over a leading bad entry does not raise: " .. tostring(errLeadAppend))
local leadConv = Store.Find(leadEntryState, ekey)
check(leadConv ~= nil and #leadConv.messages == 2
  and leadConv.messages[1].text == "valid" and leadConv.messages[2].text == "after",
  "W-01: the valid line before a bad entry survives the append")

-- ── S11 (Ruth's N1): a message entry whose sentAt is not a number is unusable ─
-- A table entry with a non-number sentAt ({}, "yesterday", true) passed the
-- old table-only check and then raised inside Retention.IsExpired at Enable.
-- The sanitizer now treats it as an unusable entry and quarantines it under
-- the _corrupt convention, keeping the valid lines in order.
local N1_KEY = "wow::WOW::mixed"
local function mixedConversation(badSentAt)
  return {
    conversationKey = N1_KEY, channel = "WOW", displayName = "Mixed",
    unreadCount = 0, unreadActivityCount = 0, lastActivityAt = NOW - 60,
    messages = {
      { id = "n1", direction = "in", kind = "user", text = "kept line", sentAt = NOW - 60, channel = "WOW", lineID = 1 },
      { id = "n2", direction = "in", kind = "user", text = "bad sentAt", sentAt = badSentAt, channel = "WOW", lineID = 2 },
      { id = "n3", direction = "in", kind = "user", text = "kept line 3", sentAt = NOW - 50, channel = "WOW", lineID = 3 },
    },
  }
end
check(Store.IsUsableMessage({ sentAt = NOW }) == true, "N1: an entry with a numeric sentAt is usable")
for index, bad in ipairs({ {}, "yesterday", true }) do
  check(Store.IsUsableMessage({ id = "n" .. index, text = "x", sentAt = bad }) == false,
    "N1: an entry whose sentAt is not a number (" .. type(bad) .. ") is unusable")
end
check(Store.IsUsableMessage({ id = "n4", text = "x" }) == false, "N1: an entry with no sentAt is unusable")
check(Store.IsUsableMessage("garbage") == false and Store.IsUsableMessage(42) == false,
  "N1: a non-table entry is still unusable")

local n1State = newStore()
local n1Quarantine = {}
n1State.onCorruptMessages = function(key, entries)
  n1Quarantine[key] = n1Quarantine[key] or {}
  for _, entry in ipairs(entries) do
    table.insert(n1Quarantine[key], entry)
  end
end
n1State.conversations[N1_KEY] = mixedConversation({})
local okN1Expire, errN1Expire = pcall(Store.ExpireAll, n1State, NOW)
check(okN1Expire, "N1: ExpireAll does not raise over a non-number sentAt entry: " .. tostring(errN1Expire))
local n1Conv = Store.Find(n1State, N1_KEY)
check(n1Conv ~= nil and #n1Conv.messages == 2
  and n1Conv.messages[1].text == "kept line" and n1Conv.messages[2].text == "kept line 3",
  "N1: the valid lines survive in order and only the bad-sentAt entry is removed")
check(type(n1Quarantine[N1_KEY]) == "table" and #n1Quarantine[N1_KEY] == 1
  and n1Quarantine[N1_KEY][1].id == "n2" and n1Quarantine[N1_KEY][1].sentAt ~= nil,
  "N1: the bad entry is quarantined aside whole (never silently dropped)")

-- The other bad sentAt shapes raise the same way and are quarantined the same.
for _, bad in ipairs({ "yesterday", true }) do
  local state = newStore()
  state.conversations[N1_KEY] = mixedConversation(bad)
  local ok, err = pcall(Store.ApplyRetention, state, NOW)
  local conv = Store.Find(state, N1_KEY)
  check(ok and conv ~= nil and #conv.messages == 2
    and type(state.corruptMessageEntries) == "table"
    and type(state.corruptMessageEntries[N1_KEY]) == "table"
    and #state.corruptMessageEntries[N1_KEY] == 1,
    "N1: a " .. type(bad) .. " sentAt is quarantined without raising (" .. tostring(err) .. ")")
end

-- A fresh append into a conversation carrying a bad-sentAt entry does not
-- raise either, and the new line lands.
local n1AppendState = newStore()
n1AppendState.conversations[N1_KEY] = mixedConversation("yesterday")
local okN1Append, errN1Append = pcall(Store.AppendIncoming, n1AppendState, N1_KEY,
  msg({ id = "n9", lineID = 9, sentAt = NOW - 10, text = "after the bad entry" }), true)
local n1Appended = Store.Find(n1AppendState, N1_KEY)
check(okN1Append and n1Appended ~= nil and #n1Appended.messages == 3
  and n1Appended.messages[1].text == "kept line" and n1Appended.messages[2].text == "kept line 3"
  and n1Appended.messages[3].text == "after the bad entry",
  "N1: an append over a bad-sentAt entry keeps the valid lines and stores the new one: " .. tostring(errN1Append))

-- ── S12: the eviction bucket-mismatch loop (the #471 hunt) ───────────────────
-- A group:: / channel:: thread key saved in state.conversations sits in the
-- bucket the eviction scan counts, while bucketFor routes Remove to
-- state.threads (where the key is absent): EvictOldest used to return the key
-- although Remove deleted nothing, and AfterAppend's `while evicted ~= nil`
-- spun forever. Every pin below runs inside an instruction budget: on a build
-- with the loop the count hook aborts the call and the pin FAILS instead of
-- hanging the suite (the base commit 30c48ca hangs forever without it).
local function withInstructionBudget(limit, fn)
  local ticks = 0
  debug.sethook(function()
    ticks = ticks + 1
    if ticks > limit then
      error("instruction budget exceeded — non-terminating loop", 0)
    end
  end, "", 1000)
  local ok, result = pcall(fn)
  debug.sethook()
  return ok, result, ticks
end

local function bucketCount(bucket)
  local n = 0
  for _ in pairs(bucket or {}) do
    n = n + 1
  end
  return n
end

local function activityRecord(activity, id)
  return {
    conversationKey = id,
    channel = "WOW",
    displayName = id,
    unreadCount = 0,
    unreadActivityCount = 0,
    lastActivityAt = activity,
    messages = {
      { id = id, direction = "in", kind = "user", text = "hi", sentAt = activity, channel = "WOW", lineID = 1 },
    },
  }
end

-- S12a: misplaced group:: key in conversations + over maxConversations.
-- AppendIncoming / AfterAppend terminates, the stray is removed from the
-- bucket it actually sat in, and the conversations bucket returns to its cap.
local loopState = newStore({ maxMessagesPerConversation = 200, maxConversations = 3, maxThreads = 50,
  messageMaxAge = 30 * DAY, conversationMaxAge = 30 * DAY })
for i = 1, 4 do
  loopState.conversations["wow::WOW::c" .. i] = activityRecord(NOW - 2000 + i, "c" .. i)
end
loopState.conversations["group::guild::stray"] = activityRecord(NOW - 100000, "s1")
local okLoop, loopErr = withInstructionBudget(4000, function()
  return Store.AppendIncoming(loopState, "wow::WOW::fresh",
    { id = "f1", sentAt = NOW - 1, kind = "user", direction = "in", text = "hello", channel = "WOW", lineID = 10 }, true)
end)
check(okLoop, "S12a: AppendIncoming over a misplaced group:: key in conversations terminates: " .. tostring(loopErr))
check(loopState.conversations["group::guild::stray"] == nil,
  "S12a: the misplaced thread key was removed from the bucket it actually sat in (conversations)")
check(loopState.threads["group::guild::stray"] == nil,
  "S12a: the eviction invented nothing in the threads bucket")
check(bucketCount(loopState.conversations) == 3,
  "S12a: the conversations bucket came back to its cap of 3 (got " .. bucketCount(loopState.conversations) .. ")")
check(loopState.conversations["wow::WOW::fresh"] ~= nil,
  "S12a: the appended (protected) conversation survived")
check(loopState.conversations["wow::WOW::c1"] == nil and loopState.conversations["wow::WOW::c2"] == nil,
  "S12a: the two oldest real conversations were evicted to make room")
check(loopState.conversations["wow::WOW::c3"] ~= nil and loopState.conversations["wow::WOW::c4"] ~= nil,
  "S12a: the newer real conversations survived")

-- S12b: Remove deletes from the bucket the key actually sits in, in the mirror
-- shapes too: a whisper key in threads (bucketFor routes it to conversations)
-- and an ephemeral unresolved::bn: key in conversations (routes to transient).
local removeState = newStore({ maxMessagesPerConversation = 200, maxConversations = 10, maxThreads = 50,
  messageMaxAge = 30 * DAY, conversationMaxAge = 30 * DAY })
removeState.threads["wow::WOW::inthreads"] = activityRecord(NOW - 100, "m1")
removeState.conversations["unresolved::bn:77"] = activityRecord(NOW - 100, "m2")
local removedFromThreads = Store.StoreRetention.Remove(removeState, "wow::WOW::inthreads", "capacity")
check(removeState.threads["wow::WOW::inthreads"] == nil and type(removedFromThreads) == "table",
  "S12b: Remove deletes a whisper key from threads (the bucket it actually sits in)")
local removedFromConversations = Store.StoreRetention.Remove(removeState, "unresolved::bn:77", "capacity")
check(removeState.conversations["unresolved::bn:77"] == nil and removedFromConversations ~= nil,
  "S12b: Remove deletes an ephemeral unresolved::bn: key from conversations")
check(removeState.transient["unresolved::bn:77"] == nil,
  "S12b: ... and does not route it into the transient bucket to delete nothing")
check(#removeState.removed == 2 and removeState.removed[1].reason == "capacity"
  and removeState.removed[2].reason == "capacity",
  "S12b: onConversationRemoved fired for each record actually removed")

-- S12c: AfterAppend caps the eviction loop at 200 passes. With a pathological
-- EvictOldest that never stops reporting a key (nothing removed), the loop
-- must stop and return instead of freezing the client; on 30c48ca it spins,
-- so the budget hook aborts it and the pin FAILS.
local capState = newStore({ maxMessagesPerConversation = 200, maxConversations = 1, maxThreads = 50,
  messageMaxAge = 30 * DAY, conversationMaxAge = 30 * DAY })
local capConversation = activityRecord(NOW - 10, "cap0")
capConversation.messages = {}
capState.conversations["wow::WOW::cap"] = capConversation
local realEvictOldest = Store.StoreRetention.EvictOldest
local evictCalls = 0
Store.StoreRetention.EvictOldest = function()
  evictCalls = evictCalls + 1
  return "wow::WOW::never-removed"
end
local okCap, capErr = withInstructionBudget(4000, function()
  return Store.StoreRetention.AfterAppend(capState, "wow::WOW::cap", capConversation,
    { id = "cap1", sentAt = NOW, kind = "user", direction = "in", text = "line" })
end)
Store.StoreRetention.EvictOldest = realEvictOldest
check(okCap, "S12c: AfterAppend returns instead of spinning when EvictOldest never stops: " .. tostring(capErr))
check(Store.StoreRetention.MAX_EVICT_PASSES == 200,
  "S12c: the eviction loop cap is 200 passes (got " .. tostring(Store.StoreRetention.MAX_EVICT_PASSES) .. ")")
check(okCap and evictCalls == 200,
  "S12c: the loop stopped at the 200-pass cap (EvictOldest called " .. evictCalls .. " time(s))")

-- ── S13: the Enable repair for misplaced bucket keys ─────────────────────────
-- W.RepairMisplacedThreads moves a thread key out of conversations into
-- threads and a non-thread key out of threads into conversations; a colliding
-- destination keeps the newer/larger record and quarantines the other under
-- _corrupt.misplacedThreads; ephemeral keys never stay in a saved bucket; the
-- pass is idempotent and prints one line only when it changed something.
check(type(W.RepairMisplacedThreads) == "function", "S13: W.RepairMisplacedThreads exists")
if type(W.RepairMisplacedThreads) == "function" then
  local account = {
    schemaVersion = 1,
    conversations = {
      ["wow::WOW::bob"] = activityRecord(NOW - 100, "bob1"),
      ["group::guild::stray"] = activityRecord(NOW - 500, "stray1"),
      ["channel::Trade"] = activityRecord(NOW - 400, "chan1"),
      ["unresolved::bn:77"] = activityRecord(NOW - 300, "eph1"),
    },
    threads = {
      ["wow::WOW::mirror"] = activityRecord(NOW - 200, "mir1"),
      ["group::party::leader"] = activityRecord(NOW - 250, "good1"),
    },
    settings = {},
  }
  local printedBefore = #pkg.printed
  local moved, collided, dropped = W.RepairMisplacedThreads(account)
  check(moved == 3, "S13: three misplaced keys moved (two thread keys up, one whisper key down), got " .. tostring(moved))
  check(collided == 0 and dropped == 1, "S13: no collision and one ephemeral key dropped (got "
    .. tostring(collided) .. "/" .. tostring(dropped) .. ")")
  check(account.conversations["group::guild::stray"] == nil and account.threads["group::guild::stray"] ~= nil
    and account.threads["group::guild::stray"].messages[1].id == "stray1",
    "S13: the misplaced group:: thread key moved from conversations into threads (record kept)")
  check(account.conversations["channel::Trade"] == nil and account.threads["channel::Trade"] ~= nil,
    "S13: the misplaced channel:: thread key moved from conversations into threads")
  check(account.threads["wow::WOW::mirror"] == nil and account.conversations["wow::WOW::mirror"] ~= nil
    and account.conversations["wow::WOW::mirror"].messages[1].id == "mir1",
    "S13: the mirror case (a whisper key in threads) moved into conversations")
  check(account.conversations["wow::WOW::bob"] ~= nil and account.threads["group::party::leader"] ~= nil,
    "S13: correctly placed records were left alone")
  check(account.conversations["unresolved::bn:77"] == nil and account.threads["unresolved::bn:77"] == nil,
    "S13: an ephemeral unresolved::bn: key is never left in a saved bucket")
  check(type(account._corrupt) == "table" and type(account._corrupt.misplacedThreads) == "table"
    and account._corrupt.misplacedThreads["unresolved::bn:77"] ~= nil,
    "S13: the dropped ephemeral record was kept under _corrupt.misplacedThreads")
  check(account.settings.maxThreads == 50,
    "S13: settings.maxThreads normalised to 50, got " .. tostring(account.settings.maxThreads))
  check(#pkg.printed == printedBefore + 1, "S13: one pkg.Print line reported the repair")
  local againMoved, againCollided, againDropped = W.RepairMisplacedThreads(account)
  check(againMoved == 0 and againCollided == 0 and againDropped == 0,
    "S13: the repair is idempotent (a second pass moves nothing)")
  check(#pkg.printed == printedBefore + 1, "S13: the idempotent second pass prints nothing")
  -- Collision: the newer/larger record stays in the destination, the other is
  -- kept under _corrupt.misplacedThreads (never dropped).
  local collide = {
    conversations = {
      ["group::guild::dup"] = activityRecord(NOW - 100, "newer"),
    },
    threads = {
      ["group::guild::dup"] = {
        messages = {
          { id = "old1", sentAt = NOW - 900 },
          { id = "old2", sentAt = NOW - 800 },
        },
        lastActivityAt = NOW - 900,
      },
    },
    settings = { maxThreads = "12" },
  }
  local cMoved, cCollided = W.RepairMisplacedThreads(collide)
  check(cMoved == 0 and cCollided == 1, "S13: a collision counts as collided, not moved (got "
    .. tostring(cMoved) .. "/" .. tostring(cCollided) .. ")")
  check(collide.conversations["group::guild::dup"] == nil
    and collide.threads["group::guild::dup"].messages[1].id == "newer",
    "S13: the newer colliding record stays in the destination bucket")
  check(type(collide._corrupt) == "table" and type(collide._corrupt.misplacedThreads) == "table"
    and collide._corrupt.misplacedThreads["group::guild::dup"] ~= nil
    and collide._corrupt.misplacedThreads["group::guild::dup"].messages[1].id == "old1",
    "S13: the older colliding record is kept under _corrupt.misplacedThreads (never dropped)")
  -- B5-37: a second session's collision on the same key must not clobber the first.
  collide.conversations["group::guild::dup"] = activityRecord(NOW - 50, "session2")
  W.RepairMisplacedThreads(collide)
  check(collide._corrupt.misplacedThreads["group::guild::dup"].messages[1].id == "old1"
    and collide._corrupt.misplacedThreads["group::guild::dup#2"] ~= nil
    and collide._corrupt.misplacedThreads["group::guild::dup#2"].messages[1].id == "newer",
    "B5-37: RepairMisplacedThreads preserves earlier _corrupt.misplacedThreads record under #2")
  check(collide.settings.maxThreads == 12,
    "S13: a saved numeric maxThreads string normalises to its number (got " .. tostring(collide.settings.maxThreads) .. ")")
  -- A clean store: nothing to do, nothing printed.
  local printedClean = #pkg.printed
  local clean = { conversations = { ["wow::WOW::ok"] = activityRecord(NOW, "ok") }, threads = {}, settings = {} }
  local cleanMoved = W.RepairMisplacedThreads(clean)
  check(cleanMoved == 0 and #pkg.printed == printedClean, "S13: a clean store is untouched and silent")
end

-- ── N31-W1: Retention.IsExpired non-numeric/NaN & corrupt .messages ──────────
do
  local Retention = W.Retention
  local nan = 0 / 0
  check(Retention.IsExpired("100", 60, 1000) == false, "N31-W1: string timestamp is not expired")
  check(Retention.IsExpired({}, 60, 1000) == false, "N31-W1: table timestamp is not expired")
  check(Retention.IsExpired(nan, 60, 1000) == false, "N31-W1: NaN timestamp is not expired")
  check(Retention.IsExpired(100, 60, "1000") == false, "N31-W1: string now is not expired")
  check(Retention.IsExpired(100, 60, nan) == false, "N31-W1: NaN now is not expired")
  check(Retention.IsExpired(100, 60, 1000) == true, "N31-W1: valid old timestamp still expires")

  check(Store.HasMessageId({ messages = "corrupt" }, "m1") == false,
    "N31-W1: HasMessageId tolerates non-table messages (string)")
  check(Store.HasMessageId({ messages = 42 }, "m1") == false,
    "N31-W1: HasMessageId tolerates non-table messages (number)")
  check(Store.HasMessageId({}, "m1") == false,
    "N31-W1: HasMessageId tolerates nil messages")

  local migState = newStore()
  migState.conversations["wow::WOW::alice"] = {
    channel = "WOW",
    displayName = "Alice",
    messages = "corrupt",
    lastActivityAt = NOW,
  }
  local okMig = pcall(Store.MigrateConversation, migState, "wow::WOW::alice", "bn::101")
  check(okMig == true, "N31-W1: MigrateConversation tolerates non-table source.messages")
end

-- ── B4-56 / B4-62: MigrateConversation guardrails + hash-index + stable sort ─
do
  -- 1. Brand-new target preserves lastPreview and lastActivityLineID.
  local st1 = newStore()
  Store.AppendIncoming(st1, "wow::WOW::mira", msg({ id = "m1", lineID = 77, sentAt = NOW - 10, text = "hello mira" }), false)
  local migrated = Store.MigrateConversation(st1, "wow::WOW::mira", "bnet::BN::mira#1001",
    { channel = "BN", battleTag = "Mira#1001", bnetAccountID = 1001 })
  check(migrated ~= nil and migrated.lastPreview == "hello mira",
    "B4-56: brand-new target preserves lastPreview (got " .. tostring(migrated and migrated.lastPreview) .. ")")
  check(migrated ~= nil and migrated.lastActivityLineID == 77,
    "B4-56: brand-new target preserves lastActivityLineID (got " .. tostring(migrated and migrated.lastActivityLineID) .. ")")

  -- 2. At-cap migration does not evict a third conversation or double-fire onConversationRemoved.
  local st2 = newStore({ maxConversations = 2 })
  Store.AppendIncoming(st2, "wow::WOW::keep", msg({ id = "k1", lineID = 1, sentAt = NOW - 100, text = "keep me" }), false)
  Store.AppendIncoming(st2, "wow::WOW::src", msg({ id = "s1", lineID = 2, sentAt = NOW - 50, text = "moving" }), false)
  Store.MigrateConversation(st2, "wow::WOW::src", "bnet::BN::dst#2002", { channel = "BN", battleTag = "Dst#2002" })
  check(Store.Find(st2, "wow::WOW::keep") ~= nil,
    "B4-56: at-cap migration does not evict a third conversation")
  check(Store.Find(st2, "wow::WOW::src") == nil, "B4-56: source retired")
  check(#st2.removed == 1 and st2.removed[1].key == "wow::WOW::src",
    "B4-56: onConversationRemoved fired exactly once for source (got " .. tostring(#st2.removed) .. ")")

  -- 3. Post-merge trim respects maxMessagesPerConversation.
  local st3 = newStore({ maxMessagesPerConversation = 3 })
  Store.AppendIncoming(st3, "wow::WOW::a", msg({ id = "a1", lineID = 1, sentAt = NOW - 40, text = "1" }), true)
  Store.AppendIncoming(st3, "wow::WOW::a", msg({ id = "a2", lineID = 2, sentAt = NOW - 30, text = "2" }), true)
  Store.AppendIncoming(st3, "wow::WOW::b", msg({ id = "b1", lineID = 3, sentAt = NOW - 20, text = "3" }), true)
  Store.AppendIncoming(st3, "wow::WOW::b", msg({ id = "b2", lineID = 4, sentAt = NOW - 10, text = "4" }), true)
  local trimmed = Store.MigrateConversation(st3, "wow::WOW::a", "wow::WOW::b")
  check(trimmed ~= nil and #trimmed.messages == 3,
    "B4-56: post-merge trim enforces maxMessagesPerConversation (got " .. tostring(trimmed and #trimmed.messages) .. ")")
  check(trimmed.messages[1].id == "a2" and trimmed.messages[3].id == "b2",
    "B4-56: trim keeps the newest messages in order")

  -- 4. wireId == nil wildcard dedupe + distinct wireId kept + equal-(sentAt, lineID) FIFO stability.
  local st4 = newStore()
  Store.AppendIncoming(st4, "wow::WOW::t", msg({ id = "w1", lineID = 10, sentAt = NOW, text = "same" }), true)
  st4.conversations["wow::WOW::t"].messages[1].wireId = nil
  st4.conversations["wow::WOW::s"] = {
    conversationKey = "wow::WOW::s", channel = "WOW", displayName = "S", unreadCount = 0, unreadActivityCount = 0,
    lastActivityAt = NOW,
    messages = {
      msg({ id = "w1", lineID = 10, sentAt = NOW, text = "same", wireId = "wire-A" }), -- wildcard matches target wireId=nil -> deduped
      msg({ id = "eq1", lineID = 20, sentAt = NOW, text = "first-src" }),
      msg({ id = "eq2", lineID = 20, sentAt = NOW, text = "second-src" }),
      msg({ id = "eq3", lineID = 20, sentAt = NOW, text = "third-src" }),
    },
  }
  Store.AppendIncoming(st4, "wow::WOW::t", msg({ id = "eq0", lineID = 20, sentAt = NOW, text = "target-first" }), true)
  local merged4 = Store.MigrateConversation(st4, "wow::WOW::s", "wow::WOW::t")
  check(#merged4.messages == 5,
    "B4-62: wireId=nil wildcard deduped duplicate line and kept distinct lines (got " .. #merged4.messages .. ")")
  check(merged4.messages[2].id == "eq0" and merged4.messages[3].id == "eq1"
    and merged4.messages[4].id == "eq2" and merged4.messages[5].id == "eq3",
    "B4-62: equal (sentAt, lineID) lines preserve exact FIFO order under stable sort")

  -- Distinct non-nil wireIds with identical fields are NOT deduped.
  local st5 = newStore()
  Store.AppendIncoming(st5, "wow::WOW::t", msg({ id = "dw", lineID = 5, sentAt = NOW, text = "dup?", wireId = "wire-1" }), true)
  Store.AppendIncoming(st5, "wow::WOW::s", msg({ id = "dw", lineID = 5, sentAt = NOW, text = "dup?", wireId = "wire-2" }), true)
  local merged5 = Store.MigrateConversation(st5, "wow::WOW::s", "wow::WOW::t")
  check(#merged5.messages == 2 and merged5.messages[2].id == "dw-merge",
    "B4-62: distinct non-nil wireIds survive merge and re-key colliding id")

  -- H-18: trimMessagesWithNotice clamps unreadCount down when messages are dropped,
  -- and never marks an already-read conversation unread.
  local st6 = newStore({ maxMessagesPerConversation = 2 })
  Store.AppendIncoming(st6, "wow::WOW::a", msg({ id = "u1", lineID = 1, sentAt = NOW - 40, text = "1" }), false)
  Store.AppendIncoming(st6, "wow::WOW::a", msg({ id = "u2", lineID = 2, sentAt = NOW - 30, text = "2" }), false)
  Store.AppendIncoming(st6, "wow::WOW::b", msg({ id = "u3", lineID = 3, sentAt = NOW - 20, text = "3" }), false)
  Store.AppendIncoming(st6, "wow::WOW::b", msg({ id = "u4", lineID = 4, sentAt = NOW - 10, text = "4" }), false)
  local merged6 = Store.MigrateConversation(st6, "wow::WOW::a", "wow::WOW::b")
  check(#merged6.messages == 2 and merged6.unreadCount == 2,
    "H-18: trim after merge recounts unread down to surviving lines (got " .. tostring(merged6.unreadCount) .. ")")

  local st7 = newStore({ maxMessagesPerConversation = 2 })
  Store.AppendIncoming(st7, "wow::WOW::r", msg({ id = "r1", lineID = 1, sentAt = NOW - 30, text = "1" }), true)
  Store.AppendIncoming(st7, "wow::WOW::r", msg({ id = "r2", lineID = 2, sentAt = NOW - 20, text = "2" }), true)
  Store.AppendIncoming(st7, "wow::WOW::r", msg({ id = "r3", lineID = 3, sentAt = NOW - 10, text = "3" }), true)
  local readConv = Store.Find(st7, "wow::WOW::r")
  check(#readConv.messages == 2 and readConv.unreadCount == 0,
    "H-18: trimming an already-read conversation does not resurrect unreadCount (got " .. tostring(readConv.unreadCount) .. ")")

  -- B14-04: merge-with-duplicates-and-no-trim must not inflate target.unreadCount,
  -- while a non-duplicate incoming unread line still adds properly.
  local st8 = newStore({ maxMessagesPerConversation = 200 })
  Store.AppendIncoming(st8, "wow::WOW::t8", msg({ id = "d1", lineID = 1, sentAt = NOW - 40, text = "one" }), true)
  Store.AppendIncoming(st8, "wow::WOW::t8", msg({ id = "d2", lineID = 2, sentAt = NOW - 30, text = "two" }), true)
  Store.AppendIncoming(st8, "wow::WOW::t8", msg({ id = "d3", lineID = 3, sentAt = NOW - 20, text = "three" }), false)
  local target8 = Store.Find(st8, "wow::WOW::t8")
  check(target8.unreadCount == 1 and Store.CountUnansweredIncoming(target8) == 3,
    "B14-04 precondition: target has unreadCount=1 and CountUnansweredIncoming=3")
  st8.conversations["wow::WOW::s8"] = {
    conversationKey = "wow::WOW::s8", channel = "WOW", displayName = "S8",
    unreadCount = 1, unreadActivityCount = 0, lastActivityAt = NOW - 20,
    messages = {
      msg({ id = "d3", lineID = 3, sentAt = NOW - 20, text = "three", unreadCounted = true }),
    },
  }
  local merged8 = Store.MigrateConversation(st8, "wow::WOW::s8", "wow::WOW::t8")
  check(#merged8.messages == 3 and merged8.unreadCount == 1,
    "B14-04: duplicate incoming unread line without trim keeps target.unreadCount at 1 (got " .. tostring(merged8.unreadCount) .. ")")

  -- Non-duplicate incoming unread line alongside a duplicate still adds 1 (2 - 1).
  st8.conversations["wow::WOW::s8b"] = {
    conversationKey = "wow::WOW::s8b", channel = "WOW", displayName = "S8b",
    unreadCount = 2, unreadActivityCount = 0, lastActivityAt = NOW - 10,
    messages = {
      msg({ id = "d3", lineID = 3, sentAt = NOW - 20, text = "three", unreadCounted = true }),
      msg({ id = "d4", lineID = 4, sentAt = NOW - 10, text = "four", unreadCounted = true }),
    },
  }
  local merged8b = Store.MigrateConversation(st8, "wow::WOW::s8b", "wow::WOW::t8")
  check(#merged8b.messages == 4 and merged8b.unreadCount == 2,
    "B14-04: merge with 1 duplicate + 1 new incoming unread line adds exactly 1 (got " .. tostring(merged8b.unreadCount) .. ")")

  -- B19-01 (Hark reproduction): a read duplicate (unreadCounted = nil) must not
  -- deduct from source.unreadCount and swallow a new unread incoming line.
  local st9 = newStore({ maxMessagesPerConversation = 200 })
  Store.AppendIncoming(st9, "wow::WOW::t9", msg({ id = "e1", lineID = 1, sentAt = NOW - 20, text = "already read" }), true)
  local target9 = Store.Find(st9, "wow::WOW::t9")
  check(target9.unreadCount == 0,
    "B19-01 precondition: target has unreadCount=0")
  st9.conversations["wow::WOW::s9"] = {
    conversationKey = "wow::WOW::s9", channel = "WOW", displayName = "S9",
    unreadCount = 1, unreadActivityCount = 0, lastActivityAt = NOW - 10,
    messages = {
      msg({ id = "e1", lineID = 1, sentAt = NOW - 20, text = "already read", unreadCounted = nil }),
      msg({ id = "e9", lineID = 9, sentAt = NOW - 10, text = "new unread", unreadCounted = true }),
    },
  }
  local merged9 = Store.MigrateConversation(st9, "wow::WOW::s9", "wow::WOW::t9")
  check(#merged9.messages == 2 and merged9.unreadCount == 1,
    "B19-01: read duplicate does not deduct new unread whisper (got " .. tostring(merged9.unreadCount) .. ")")

  -- B21-01: MigrateConversation must transfer only genuinely-unread activity
  -- into target.unreadActivityCount (sibling of B19-01).
  -- 1. Read source with stale unreadActivityCount = 1, unreadCount = 0.
  local st10 = newStore({ maxMessagesPerConversation = 200 })
  Store.AppendIncoming(st10, "wow::WOW::t10", msg({ id = "a0", lineID = 1, sentAt = NOW - 20, text = "read" }), true)
  st10.conversations["wow::WOW::s10"] = {
    conversationKey = "wow::WOW::s10", channel = "WOW", displayName = "S10",
    unreadCount = 0, unreadActivityCount = 1, lastActivityAt = NOW - 10,
    messages = {
      msg({ id = "a1", lineID = 2, sentAt = NOW - 10, text = "already read activity", unreadCounted = nil }),
    },
  }
  local merged10 = Store.MigrateConversation(st10, "wow::WOW::s10", "wow::WOW::t10")
  check(merged10.unreadCount == 0 and merged10.unreadActivityCount == 0,
    "B21-01: read source with stale unreadActivityCount adds 0 (got unread="
      .. tostring(merged10.unreadCount) .. ", activity=" .. tostring(merged10.unreadActivityCount) .. ")")

  -- 2. Duplicate unreadCounted line already present in target.
  local st11 = newStore({ maxMessagesPerConversation = 200 })
  Store.AppendIncoming(st11, "wow::WOW::t11", msg({ id = "f1", lineID = 1, sentAt = NOW - 20, text = "dup unread" }), false)
  local target11 = Store.Find(st11, "wow::WOW::t11")
  target11.unreadActivityCount = 1
  st11.conversations["wow::WOW::s11"] = {
    conversationKey = "wow::WOW::s11", channel = "WOW", displayName = "S11",
    unreadCount = 1, unreadActivityCount = 1, lastActivityAt = NOW - 20,
    messages = {
      msg({ id = "f1", lineID = 1, sentAt = NOW - 20, text = "dup unread", unreadCounted = true }),
    },
  }
  local merged11 = Store.MigrateConversation(st11, "wow::WOW::s11", "wow::WOW::t11")
  check(merged11.unreadCount == 1 and merged11.unreadActivityCount == 1,
    "B21-01: duplicate unreadCounted line does not inflate unreadActivityCount (got unread="
      .. tostring(merged11.unreadCount) .. ", activity=" .. tostring(merged11.unreadActivityCount) .. ")")

  -- 3. 1 duplicate unreadCounted line + 1 genuinely new unread line (adds 1, not 2).
  st11.conversations["wow::WOW::s11b"] = {
    conversationKey = "wow::WOW::s11b", channel = "WOW", displayName = "S11b",
    unreadCount = 2, unreadActivityCount = 2, lastActivityAt = NOW - 10,
    messages = {
      msg({ id = "f1", lineID = 1, sentAt = NOW - 20, text = "dup unread", unreadCounted = true }),
      msg({ id = "f2", lineID = 2, sentAt = NOW - 10, text = "new unread", unreadCounted = true }),
    },
  }
  local merged11b = Store.MigrateConversation(st11, "wow::WOW::s11b", "wow::WOW::t11")
  check(merged11b.unreadCount == 2 and merged11b.unreadActivityCount == 2,
    "B21-01: 1 duplicate + 1 new unread line adds exactly 1 activity (got unread="
      .. tostring(merged11b.unreadCount) .. ", activity=" .. tostring(merged11b.unreadActivityCount) .. ")")

  -- 4. B19-01 sibling: 1 read duplicate + 1 genuinely new unread line.
  local st12 = newStore({ maxMessagesPerConversation = 200 })
  Store.AppendIncoming(st12, "wow::WOW::t12", msg({ id = "g1", lineID = 1, sentAt = NOW - 20, text = "read dup" }), true)
  st12.conversations["wow::WOW::s12"] = {
    conversationKey = "wow::WOW::s12", channel = "WOW", displayName = "S12",
    unreadCount = 1, unreadActivityCount = 1, lastActivityAt = NOW - 10,
    messages = {
      msg({ id = "g1", lineID = 1, sentAt = NOW - 20, text = "read dup", unreadCounted = nil }),
      msg({ id = "g2", lineID = 2, sentAt = NOW - 10, text = "new unread", unreadCounted = true }),
    },
  }
  local merged12 = Store.MigrateConversation(st12, "wow::WOW::s12", "wow::WOW::t12")
  check(merged12.unreadCount == 1 and merged12.unreadActivityCount == 1,
    "B21-01: read duplicate does not deduct genuinely-unread activity (got unread="
      .. tostring(merged12.unreadCount) .. ", activity=" .. tostring(merged12.unreadActivityCount) .. ")")
end

-- ── B4-61 (leg 7): Retention clock fallback returns 0 when os is absent ─────
do
  local Retention = W.Retention
  local savedClockNow, savedTime, savedOs = pkg.ClockNow, _G.time, _G.os
  pkg.ClockNow = nil
  _G.time = nil
  _G.os = nil
  local ok, expired = pcall(Retention.IsExpired, 100, 60)
  _G.os = savedOs
  _G.time = savedTime
  pkg.ClockNow = savedClockNow
  check(ok == true and expired == false,
    "B4-61: Retention.IsExpired falls back to 0 safely when ClockNow/time/os are absent")
end

if failed == 0 then
  print(("whispers_store_spec: ok (%d checks)"):format(checks))
else
  print(("whispers_store_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
