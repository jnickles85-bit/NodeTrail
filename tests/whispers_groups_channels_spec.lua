-- whispers_groups_channels_spec.lua — Whispers Parity Card 4: Groups +
-- Channels tabs (APPROVED spec + Amendment A1).
--
-- Pins:
--   C1  keys: group::guild:: / group::officer:: / group::party:: / group::raid::
--       / channel::; FamilyOfKey / IsThreadKey; group & channel in
--       SHARED_KEY_FAMILIES (ConversationOwner never reads them as ids).
--   C2  Mention: word-boundary, case-insensitive detection; HighlightText
--       paints the original-case word and never alters stored text.
--   C3  Store: a third `threads` bucket, bucket-scoped eviction, maxThreads
--       50 default; thread metadata keeps family/title/guild/channel fields
--       and drops person identity; channel unread only on a mention.
--   C4  Ingest: guild / officer / party / raid / raid-warning lines land in
--       one thread per group (leader GUID token, Q5); INSTANCE_CHAT joins the
--       party thread; outgoing echoes record direction "out"; untracked
--       channels store nothing (Q1); channel notices store as system lines;
--       mentions set message.mention on both families (Q4).
--   C5  A1.2 session token: two runtimes with different sessionStamp never
--       share a leaderless fallback thread; two lines in one session share it.
--   C6  Send: thread sends go through SendChatMessage on the real chat type,
--       no split, no queue; >255 bytes refuses with a status reason; a
--       read-only (not-a-member) thread refuses; a channel send without a
--       resolvable channel index refuses.
--   C7  Actions: thread keys are not contacts; ThreadOf / ThreadReadOnly are
--       membership-based; ThreadMenuOptions has pin / read / export / stop
--       tracking (channels) / delete and no game actions.
--   C8  Core: maxThreads default 50 + fill key; activeTab / trackedChannels
--       fill; AlertIncoming alerts a thread only on a mention.
--   C9  Window: tab width geometry (122 @ 420, 102 @ 360, 228 @ 739);
--       ActiveTab / SelectTab persist activeTab and select the tab's most
--       recent thread; BuildEntries shows only the active family; TabUnread /
--       UnreadTotal count all three tabs (channels mention-only); the rail
--       caption names the tab; ClassWellColor falls to hearthCream below
--       4.5:1 on panelDeep; ThreadTitle / ThreadPreview.
--
-- Run from the repo root:  lua5.1 tests/whispers_groups_channels_spec.lua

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
local function eq(a, b, msg)
  check(a == b, tostring(msg) .. " (got " .. tostring(a) .. ", want " .. tostring(b) .. ")")
end

local H = dofile(root .. "/tests/support/whispers.lua")
local pkg, W = H.Load(root)
local Identity, Store, Ingest, Send, Actions, Mention = W.Identity, W.Store, W.Ingest, W.Send, W.Actions, W.Mention

-- ── C1: thread key shapes ───────────────────────────────────────────────────
eq(Identity.GROUP_PREFIX, "group::", "C1. group prefix")
eq(Identity.CHANNEL_PREFIX, "channel::", "C1. channel prefix")
eq(Identity.GroupKey("guild", "Sunset Knights"), "group::guild::sunset knights", "C1. guild key lowercases the token")
eq(Identity.GroupKey("party", "Player-00000001"), "group::party::player-00000001", "C1. party key carries the leader GUID")
eq(Identity.ChannelKey("Trade - City"), "channel::trade - city", "C1. channel key lowercases the base name")
eq(Identity.ChannelKey("  "), nil, "C1. a blank channel name builds no key")
eq(Identity.SessionGroupKey("party", "stamp-1"), "group::party::session::stamp-1", "C1. session fallback key shape")
eq(Identity.FamilyOfKey("group::raid::x"), "group", "C1. FamilyOfKey group")
eq(Identity.FamilyOfKey("channel::trade"), "channel", "C1. FamilyOfKey channel")
eq(Identity.FamilyOfKey("wow::WOW::bob"), "whisper", "C1. FamilyOfKey whisper")
check(Identity.IsThreadKey("group::guild::x") and Identity.IsThreadKey("channel::x")
  and not Identity.IsThreadKey("wow::WOW::bob"), "C1. IsThreadKey")
eq(Identity.ConversationOwner("group::guild::sunset knights"), nil,
  "C1. a group key is a shared family: ConversationOwner reads no profile id")
eq(Identity.ConversationOwner("channel::trade"), nil,
  "C1. a channel key is a shared family: ConversationOwner reads no profile id")

-- GroupLeaderToken: party scan, raid scan, fail closed.
local function leaderFor(family, leaders)
  return Identity.GroupLeaderToken(family, {
    unitExists = function(u) return leaders[u] ~= nil end,
    unitGUID = function(u) return leaders[u] end,
    unitIsGroupLeader = function(u) return leaders[u] ~= nil end,
  })
end
eq(leaderFor("party", { player = "player-1" }), "player-1", "C1. party leader is the player")
eq(leaderFor("party", { party2 = "leader-2" }), "leader-2", "C1. party leader found on party2")
eq(leaderFor("party", {}), nil, "C1. no leader fails closed")
eq(leaderFor("raid", { raid40 = "leader-40" }), "leader-40", "C1. raid scan reaches raid40")
eq(leaderFor("guild", { player = "player-1" }), nil, "C1. guild has no leader token")

-- ── C2: Mention ─────────────────────────────────────────────────────────────
check(Mention ~= nil, "C2. Mention module loads")
check(Mention.Matches("hi @Tester, ready?", "Tester"), "C2. @name matches")
check(Mention.Matches("Tester is here", "Tester"), "C2. bare name matches")
check(Mention.Matches("TESTER!", "Tester"), "C2. detection is case-insensitive")
check(not Mention.Matches("Testers are great", "Tester"), "C2. word boundary: Testers is not Tester")
check(not Mention.Matches("myTester", "Tester"), "C2. word boundary: myTester is not Tester")
check(not Mention.Matches("hello there", "Tester"), "C2. no mention")
check(not Mention.Matches(nil, "Tester") and not Mention.Matches("hi", nil), "C2. non-strings fail closed")
local painted = Mention.HighlightText("Hi TESTER, @tester and Tester!", "Tester", "abcdef")
check(painted ~= nil and painted:find("|cffabcdefTESTER|r", 1, true) ~= nil
  and painted:find("|cffabcdef@tester|r", 1, true) ~= nil
  and painted:find("|cffabcdefTester|r", 1, true) ~= nil,
  "C2. HighlightText paints every mention in its original case")
eq(Mention.HighlightText("no mention here", "Tester", "abcdef"), "no mention here", "C2. no mention paints unchanged")
eq(Mention.HighlightText("Testers", "Tester", "abcdef"), "Testers", "C2. boundary miss paints unchanged")
-- m-02: a mention inside a hyperlink / colour span is never spliced; a
-- plain occurrence in the same line still highlights.
local linked = "|cff0070dd|Hitem:1|h[Alice Smith's Helm]|h|r"
eq(Mention.HighlightText(linked, "Alice Smith", "dab05d"), linked,
  "m-02. HighlightText leaves a hyperlink containing the name byte-identical")
local mixed = Mention.HighlightText(linked .. " hi Alice Smith!", "Alice Smith", "dab05d")
check(mixed ~= nil and mixed:find(linked, 1, true) ~= nil
  and mixed:find("|cffdab05dAlice Smith|r", 1, true) ~= nil,
  "m-02. the link survives intact while the plain occurrence highlights (got " .. tostring(mixed) .. ")")
local coloured = Mention.HighlightText("|cff00ff00Alice Smith|r and Alice Smith", "Alice Smith", "dab05d")
check(coloured ~= nil and coloured:find("|cff00ff00Alice Smith|r", 1, true) ~= nil
  and coloured:find("|cffdab05dAlice Smith|r", 1, true) ~= nil,
  "m-02. a colour span is not spliced; the plain occurrence highlights (got " .. tostring(coloured) .. ")")
-- F1 (Ruth PR 488): a pipe that opens no recognised escape is plain text. A
-- line that also carries a highlighted mention keeps it verbatim, exactly as
-- the base formatter did — the tokeniser used to step over the "|" without
-- emitting it. Recognised escapes (|H..|h..|h, |c..|r, |T..|t, ||, |r) still
-- pass through whole.
eq(Mention.HighlightText("Alice | lol", "Alice", "abcdef"), "|cffabcdefAlice|r | lol",
  "F1. a stray pipe after a highlighted mention is kept verbatim")
eq(Mention.HighlightText("Alice and | then Bob", "Alice", "abcdef"), "|cffabcdefAlice|r and | then Bob",
  "F1. a stray pipe mid-line is kept verbatim")
eq(Mention.HighlightText("hi | Alice", "Alice", "abcdef"), "hi | |cffabcdefAlice|r",
  "F1. a stray pipe before a highlighted mention is kept verbatim")
eq(Mention.HighlightText("| | Alice", "Alice", "abcdef"), "| | |cffabcdefAlice|r",
  "F1. every stray pipe on the line is kept verbatim")
eq(Mention.HighlightText("|cff0000 Alice", "Alice", "abcdef"), "|cff0000 |cffabcdefAlice|r",
  "F1. an unclosed colour pipe is kept verbatim")
eq(Mention.HighlightText("|Ticon:1 Alice", "Alice", "abcdef"), "|Ticon:1 |cffabcdefAlice|r",
  "F1. an unclosed texture pipe is kept verbatim")
eq(Mention.HighlightText("|Hbad Alice", "Alice", "abcdef"), "|Hbad |cffabcdefAlice|r",
  "F1. an unclosed link pipe is kept verbatim")
eq(Mention.HighlightText("Alice |h Bob", "Alice", "abcdef"), "|cffabcdefAlice|r |h Bob",
  "F1. a stray |h is kept verbatim")
eq(Mention.HighlightText("Alice || Bob", "Alice", "abcdef"), "|cffabcdefAlice|r || Bob",
  "F1. a recognised || escape still passes through whole")
eq(Mention.HighlightText("Alice |r Bob", "Alice", "abcdef"), "|cffabcdefAlice|r |r Bob",
  "F1. a recognised |r escape still passes through whole")

-- ── C3: Store threads bucket ────────────────────────────────────────────────
local function freshStore(maxThreads)
  return Store.New({ maxThreads = maxThreads or 50, maxConversations = 100, maxMessagesPerConversation = 200,
    messageMaxAge = 2592000, conversationMaxAge = 2592000 }, function() return 1000 end)
end
local s = freshStore()
Store.EnsureConversation(s, "group::guild::sunset knights", { family = "group", channel = "GUILD", title = "Guild", guildName = "Sunset Knights" })
Store.EnsureConversation(s, "channel::trade - city", { family = "channel", channel = "CHANNEL", title = "Trade - City", channelBaseName = "Trade - City" })
Store.EnsureConversation(s, "wow::WOW::bob", {})
check(s.threads["group::guild::sunset knights"] ~= nil, "C3. group keys land in state.threads")
check(s.threads["channel::trade - city"] ~= nil, "C3. channel keys land in state.threads")
check(s.conversations["wow::WOW::bob"] ~= nil and s.conversations["group::guild::sunset knights"] == nil,
  "C3. whisper keys stay in state.conversations")
check(s.threads["group::guild::sunset knights"].family == "group", "C3. thread record stamps its family")
check(s.threads["channel::trade - city"].channelBaseName == "Trade - City", "C3. channel base name kept")

-- Eviction is bucket-scoped: 3 threads cap 2 keeps 2 threads and the whisper.
local s2 = freshStore(2)
for i, k in ipairs({ "group::party::p1", "group::party::p2", "group::party::p3" }) do
  Store.EnsureConversation(s2, k, { family = "group", channel = "PARTY", title = "Party" })
  s2.threads[k].lastActivityAt = i
end
Store.EnsureConversation(s2, "wow::WOW::alice", {})
Store.EnsureConversation(s2, "wow::WOW::bob", {})
Store.StoreRetention.EvictOldest(s2, nil, false)
local threadCount = 0
for _ in pairs(s2.threads) do threadCount = threadCount + 1 end
eq(threadCount, 2, "C3. threads evict to maxThreads")
check(s2.threads["group::party::p3"] ~= nil and s2.threads["group::party::p1"] == nil, "C3. oldest thread evicted first")
check(s2.conversations["wow::WOW::alice"] ~= nil and s2.conversations["wow::WOW::bob"] ~= nil,
  "C3. thread eviction never touches whispers")

-- Channel unread only on a mention; group unread on every incoming line.
local s3 = freshStore()
local chan = Store.EnsureConversation(s3, "channel::trade - city", { family = "channel", channel = "CHANNEL", title = "Trade - City", channelBaseName = "Trade - City" })
Store.AppendIncoming(s3, "channel::trade - city", { id = "1", direction = "in", kind = "user", text = "selling swords", sentAt = 1000 }, false)
eq(s3.threads["channel::trade - city"].unreadCount, 0, "C3. a plain channel line is not unread")
Store.AppendIncoming(s3, "channel::trade - city", { id = "2", direction = "in", kind = "user", text = "@Tester buy now", sentAt = 1001, mention = true }, false)
eq(s3.threads["channel::trade - city"].unreadCount, 1, "C3. a channel mention is unread")
check(s3.threads["channel::trade - city"].hasUnreadMention == true, "C3. hasUnreadMention flags the mention")
local grp = Store.EnsureConversation(s3, "group::guild::sunset knights", { family = "group", channel = "GUILD", title = "Guild", guildName = "Sunset Knights" })
Store.AppendIncoming(s3, "group::guild::sunset knights", { id = "1", direction = "in", kind = "user", text = "hello", sentAt = 1000 }, false)
eq(s3.threads["group::guild::sunset knights"].unreadCount, 1, "C3. every group line is unread")

-- Compact keeps thread fields, drops person identity.
local compacted = {
  id = "1", direction = "in", kind = "user", text = "hi", sentAt = 1000, conversationKey = "channel::trade",
  guid = "Player-1", senderName = "Alice", classTag = "PRIEST", playerName = "Alice", channel = "CHANNEL", mention = true,
}
Store.MessageMetadata.Compact(compacted, { channel = "CHANNEL" })
check(compacted.mention == true and compacted.playerName == "Alice" and compacted.channel == "CHANNEL",
  "C3. thread compact keeps mention / speaker / channel")
check(compacted.guid == nil and compacted.senderName == nil, "C3. thread compact drops person identity")
check(Store.MigrateConversation(freshStore(), "group::guild::x", "bnet::x", {}) == nil,
  "C3. threads never migrate onto a person key")

-- ── C4/C5: Ingest group + channel capture ───────────────────────────────────
local function makeRt(opts)
  opts = opts or {}
  local rt, clock = H.NewRuntime(W, {
    localPlayerName = "Tester",
    now = function() return 2000000 end,
    sessionStamp = opts.sessionStamp or "stamp-a",
    getGuildInfo = opts.getGuildInfo or function() return "Sunset Knights" end,
    getChannelName = opts.getChannelName or function()
      return 1, "Trade - City", "Trade - City" end,
    getChannelList = opts.getChannelList or function()
      return 1, "Trade - City", 2, "General" end,
    unitExists = opts.unitExists or function(u) return u == "player" end,
    unitGUID = opts.unitGUID or function(u) return u == "player" and "Player-00000001" or nil end,
    unitIsGroupLeader = opts.unitIsGroupLeader or function(u) return u == "player" end,
    playerInfoByGUID = opts.playerInfoByGUID or {},
  })
  if opts.track then
    rt.characterState.trackedChannels = { ["trade - city"] = true }
  end
  return rt
end

local function feed(rt, eventName, text, playerName, lineID)
  -- BuildPayload reads 12 varargs: text, playerName, _, channelName, _,
  -- _, _, channelIndex, channelBaseName, _, lineID, guid.
  return Ingest.Dispatch(rt, eventName, text, playerName, "", "", "", "", "", 0, "", "", lineID or "L1", nil)
end

local rt = makeRt()
local conv, result = feed(rt, "CHAT_MSG_GUILD", "welcome all", "Alice", "G1")
eq(result and result.conversationKey, "group::guild::sunset knights", "C4. guild line lands in the guild thread")
eq(conv and conv.family, "group", "C4. guild thread family")
eq(conv and conv.guildName, "Sunset Knights", "C4. guild name stamped from GetGuildInfo")
eq(conv and #conv.messages, 1, "C4. guild line stored")
eq(conv and conv.messages[1].channel, "GUILD", "C4. guild line keeps its channel")
eq(conv and conv.lastPreview, "Alice: welcome all", "C4. thread preview names the speaker")

local _, r2 = feed(rt, "CHAT_MSG_PARTY", "on me", "Bob", "P1")
eq(r2 and r2.conversationKey, "group::party::player-00000001", "C4. party line keys on the leader GUID (Q5)")
local _, r3 = feed(rt, "CHAT_MSG_INSTANCE_CHAT", "go", "Carol", "I1")
eq(r3 and r3.conversationKey, "group::party::player-00000001", "C4. INSTANCE_CHAT joins the party thread")
eq(rt.store.threads["group::party::player-00000001"].messages[2].channel, "INSTANCE_CHAT",
  "C4. instance line keeps its own channel")

local _, r4 = feed(rt, "CHAT_MSG_RAID_WARNING", "pull in 5", "Dan", "W1")
eq(r4 and r4.conversationKey, "group::raid::player-00000001", "C4. raid warning lands in the Raid thread")
eq(rt.store.threads["group::raid::player-00000001"].messages[1].channel, "RAID_WARNING",
  "C4. raid warning keeps its marked channel")

-- Outgoing echo: the player's own line records direction "out".
local _, r5 = feed(rt, "CHAT_MSG_GUILD", "my line", "Tester", "G2")
eq(r5 and r5.conversationKey, "group::guild::sunset knights", "C4. own guild echo lands in the same thread")
eq(rt.store.threads["group::guild::sunset knights"].messages[2].direction, "out", "C4. own line is outgoing")

-- Mention flag on both families (Q4).
local _, r6 = feed(rt, "CHAT_MSG_GUILD", "hey @Tester", "Eve", "G3")
eq(rt.store.threads["group::guild::sunset knights"].messages[3].mention, true, "C4. group mention flagged")
eq(rt.store.threads["group::guild::sunset knights"].messages[1].mention, nil, "C4. non-mention unflagged")

-- Officer is its own thread.
local _, r7 = feed(rt, "CHAT_MSG_OFFICER", "officer only", "Alice", "O1")
eq(r7 and r7.conversationKey, "group::officer::sunset knights", "C4. officer chat is its own thread")

-- Channel: untracked stores nothing (Q1); tracked stores lines and notices.
local rt2 = makeRt()
local _, rc0 = Ingest.Dispatch(rt2, "CHAT_MSG_CHANNEL", "hi", "Alice", "", "Trade - City", "", "", "", 1, "Trade - City", "", "C0", nil)
eq(rc0, nil, "C4. untracked channel line stores nothing (Q1)")
check(rt2.store.threads["channel::trade - city"] == nil, "C4. untracked channel builds no thread")

local rt3 = makeRt({ track = true })
local _, rc1 = Ingest.Dispatch(rt3, "CHAT_MSG_CHANNEL", "selling", "Alice", "", "Trade - City", "", "", "", 1, "Trade - City", "", "C1", nil)
eq(rc1 and rc1.conversationKey, "channel::trade - city", "C4. tracked channel line lands")
eq(rt3.store.threads["channel::trade - city"].unreadCount, 0, "C4. plain channel line is not unread (mention-only)")
Ingest.Dispatch(rt3, "CHAT_MSG_CHANNEL", "hi @Tester", "Bob", "", "Trade - City", "", "", "", 1, "Trade - City", "", "C2", nil)
eq(rt3.store.threads["channel::trade - city"].unreadCount, 1, "C4. channel mention is unread")
eq(rt3.store.threads["channel::trade - city"].messages[2].mention, true, "C4. channel mention flagged (Q4)")
Ingest.Dispatch(rt3, "CHAT_MSG_CHANNEL_NOTICE", "Alice joined Trade - City.", "Alice", "", "Trade - City", "", "", 0, "Trade - City")
eq(rt3.store.threads["channel::trade - city"].messages[3].kind, "system", "C4. channel notice stores as a system line")

-- C5: session-scoped fallback. No leader readable -> session key; same
-- session shares it, a new session stamp never does.
local noLeader = function() return false end
local rtA = makeRt({ sessionStamp = "login-1", unitIsGroupLeader = noLeader })
local _, ra = Ingest.Dispatch(rtA, "CHAT_MSG_PARTY", "first", "Alice", "", "", "", "", "", 0, "", "", "S1", nil)
local _, ra2 = Ingest.Dispatch(rtA, "CHAT_MSG_PARTY", "second", "Bob", "", "", "", "", "", 0, "", "", "S2", nil)
eq(ra and ra.conversationKey, "group::party::session::login-1", "C5. leaderless party falls back to the session key")
eq(ra2 and ra2.conversationKey, ra and ra.conversationKey, "C5. a second line in one session shares the fallback thread")
local rtB = makeRt({ sessionStamp = "login-2", unitIsGroupLeader = noLeader })
local _, rb = Ingest.Dispatch(rtB, "CHAT_MSG_PARTY", "first", "Alice", "", "", "", "", "", 0, "", "", "S1", nil)
check(rb and rb.conversationKey ~= (ra and ra.conversationKey), "C5. a new login never shares a fallback thread")
eq(rb and rb.conversationKey, "group::party::session::login-2", "C5. new login mints a new fallback thread")

-- ── C6: Send thread branch ──────────────────────────────────────────────────
local function sentRt(opts)
  opts = opts or {}
  local sent = {}
  local rt = makeRt(opts)
  rt.chatApi = { SendChatMessage = function(text, chatType, _, channelIndex)
    sent[#sent + 1] = { text = text, chatType = chatType, channelIndex = channelIndex }
  end }
  rt.scheduleRefresh = function() end
  return rt, sent
end

local rtSend, sent = sentRt()
check(Send.Handle(rtSend, { conversationKey = "group::guild::sunset knights", channel = "GUILD", text = "hello guild" }) == true,
  "C6. guild send proceeds")
eq(#sent, 1, "C6. one SendChatMessage call")
eq(sent[1].chatType, "GUILD", "C6. guild send uses GUILD")
check(Send.Handle(rtSend, { conversationKey = "group::party::player-00000001", channel = "PARTY", text = string.rep("a", 256) }) == false,
  "C6. a 256-byte group line is refused, never split")
eq(#sent, 1, "C6. refused line never reaches the client")
check(rtSend.sendStatusByConversation["group::party::player-00000001"] ~= nil
  and tostring(rtSend.sendStatusByConversation["group::party::player-00000001"].reason or ""):find("too long", 1, true) ~= nil,
  "C6. over-length refusal lands in the status band")

-- Channel send without a resolvable index refuses; with one it sends.
local rtCh, sentCh = sentRt({ track = true })
rtCh.getChannelName = function() return nil end
check(Send.Handle(rtCh, { conversationKey = "channel::trade - city", channel = "CHANNEL", text = "selling" }) == false,
  "C6. channel send without a resolvable index refuses")
eq(#sentCh, 0, "C6. unresolved channel send never reaches the client")
rtCh.getChannelName = function() return 1, "Trade - City", "Trade - City" end
Store.EnsureConversation(rtCh.store, "channel::trade - city", { family = "channel", channel = "CHANNEL", title = "Trade - City", channelBaseName = "Trade - City" })
check(Send.Handle(rtCh, { conversationKey = "channel::trade - city", channel = "CHANNEL", text = "selling" }) == true,
  "C6. channel send with an index proceeds")
eq(sentCh[1].channelIndex, 1, "C6. channel send carries the resolved index")

-- Read-only (not a member) refuses before any client call.
local rtRO, sentRO = sentRt()
rtRO.getGuildInfo = function() return "Other Guild" end
check(Send.Handle(rtRO, { conversationKey = "group::guild::sunset knights", channel = "GUILD", text = "hi" }) == false,
  "C6. a thread you are not in refuses Send")
eq(#sentRO, 0, "C6. read-only refusal never reaches the client")

-- ── C7: Actions threads ─────────────────────────────────────────────────────
eq(Actions.ContactOf(rt, "group::guild::sunset knights"), nil, "C7. a thread key is not a contact")
local thread = Actions.ThreadOf(rt, "group::guild::sunset knights")
check(thread ~= nil and thread.family == "group" and thread.title == "Guild — Sunset Knights",
  "C7. ThreadOf titles the guild thread")
eq(Actions.ThreadOf(rt, "wow::WOW::bob"), nil, "C7. ThreadOf returns nil for a whisper key")
eq(Actions.ThreadReadOnly(rt, "group::guild::sunset knights"), false, "C7. current guild is writable")
local rtLeft = makeRt()
rtLeft.getGuildInfo = function() return "Other Guild" end
eq(Actions.ThreadReadOnly(rtLeft, "group::guild::sunset knights"), true, "C7. a left guild is read-only")
eq(Actions.ThreadNotice(rtLeft, "group::guild::sunset knights"), "Not in this guild — read-only.",
  "C7. read-only notice names the guild")
eq(Actions.ThreadReadOnly(rt, "group::party::session::login-1"), true, "C7. a session-fallback thread is read-only")
local threadOpts = Actions.ThreadMenuOptions(rt, { family = "channel", conversation = { messages = { {} } } }, { pinned = false, unread = true })
local values = {}
for _, opt in ipairs(threadOpts) do values[#values + 1] = opt.value end
check(values[1] == "toggle_read" and values[2] == "pin" and values[3] == "export"
  and values[4] == "stop_tracking" and values[5] == "delete", "C7. channel thread menu: read/pin/export/stop-tracking/delete")
local groupOpts = Actions.ThreadMenuOptions(rt, { family = "group", conversation = { messages = {} } }, {})
check(#groupOpts == 4 and groupOpts[4].value == "delete", "C7. group thread menu has no stop-tracking")
check(Actions.JoinedChannels(rt3) ~= nil and #Actions.JoinedChannels(rt3) >= 2,
  "C7. JoinedChannels reads the varargs GetChannelList shape")

-- ── C8: Core defaults + alert gate ──────────────────────────────────────────
eq(W.SETTINGS_DEFAULTS.maxThreads, 50, "C8. maxThreads defaults to 50 (Q3)")
check(W.SETTINGS_FILL_KEYS ~= nil, "C8. settings fill keys exist")
local fillSeen = false
for _, k in ipairs(W.SETTINGS_FILL_KEYS) do if k == "maxThreads" then fillSeen = true end end
check(fillSeen, "C8. maxThreads is a fill key")
local char = {}
W.FillCharacterDefaults(char)
eq(char.activeTab, "whispers", "C8. activeTab fills to whispers")
check(type(char.trackedChannels) == "table" and next(char.trackedChannels) == nil, "C8. no channel tracked by default (Q1)")
local rtAlert = makeRt()
check(W.AlertIncoming(rtAlert, "group::guild::sunset knights",
  { kind = "user", direction = "in", text = "hello" }, false) == false,
  "C8. a plain group line never alerts")
check(W.AlertIncoming(rtAlert, "group::guild::sunset knights",
  { kind = "user", direction = "in", text = "hey @Tester", mention = true }, false) == true,
  "C8. a group mention alerts")
check(W.AlertIncoming(rtAlert, "wow::WOW::bob",
  { kind = "user", direction = "in", text = "hi" }, false) == true, "C8. whisper alerts unchanged")

-- ── C9: Window (Theme + window world) ───────────────────────────────────────
local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install({ width = 1920, height = 1080 })
local function loadWorld()
  local world = { pkg = { addonName = "MightiePack" } }
  world.pkg.printed = {}
  world.pkg.Print = function(msg) world.pkg.printed[#world.pkg.printed + 1] = tostring(msg) end
  local files = { "Theme.lua" }
  for _, name in ipairs({ "Identity.lua", "Mention.lua", "TextLimits.lua", "MessageSplit.lua", "Retention.lua",
    "Moderation.lua",
    "Store.lua", "Transport.lua", "Comm.lua", "Who.lua", "Pending.lua", "Ingest.lua", "Send.lua",
    "Filters.lua", "Core.lua", "Actions.lua" }) do
    files[#files + 1] = "Modules/Whispers/" .. name
  end
  files[#files + 1] = "Modules/Whispers/Window.lua"
  for _, rel in ipairs(files) do
    local chunk, err = loadfile(root .. "/MightiePack/" .. rel)
    check(chunk ~= nil, "C9. loadfile " .. rel .. ": " .. tostring(err))
    if chunk then
      local ok, e = pcall(chunk, "MightiePack", world.pkg)
      check(ok, "C9. load " .. rel .. ": " .. tostring(e))
    end
  end
  world.W = world.pkg.Whispers
  world.Win = world.W.Window
  world.Store = world.W.Store
  local account = { schemaVersion = 1, conversations = {}, settings = {} }
  local character = {}
  world.W.FillCharacterDefaults(character)
  world.W.FillSettingsDefaults(account.settings)
  _G.time = function() return 1000000 end
  world.rt = world.W.BuildRuntime({
    accountState = account, characterState = character,
    localProfileId = "tester-realm", localPlayerName = "Tester", localPlayerClassTag = "MAGE",
    now = function() return 1000000 end, chatApi = {}, bnetApi = {},
  })
  world.W.rt = world.rt
  world.account, world.character = account, character
  return world
end

local world = loadWorld()
local Win, M = world.Win, world.Win.METRICS
eq(Win.TabWidth(220), 65, "C9. tab width 65 inside the 220px sidebar")
eq(Win.TabWidth(180), 52, "C9. tab width 52 inside a 180px rail")
eq(Win.TabWidth(260), 78, "C9. tab width 78 inside a 260px rail")
eq(M.TAB_BAR_HEIGHT, 36, "C9. tab band is 36px at top of sidebar")
eq(Win.TabLeft(2, 220), 8 + 65 + 4, "C9. second tab sits one width + gap in")
eq(Win.ActiveTab(), "whispers", "C9. default active tab is whispers")

-- Seed one record per family; BuildEntries shows only the active tab's.
Store = world.Store
Store.EnsureConversation(world.rt.store, "wow::WOW::alice", { displayName = "Alice", lastActivityAt = 100 })
Store.EnsureConversation(world.rt.store, "group::guild::sunset knights",
  { family = "group", channel = "GUILD", title = "Guild", guildName = "Sunset Knights", lastActivityAt = 200 })
world.rt.store.threads["group::guild::sunset knights"].lastPreview = "Alice: hello"
Store.EnsureConversation(world.rt.store, "channel::trade - city",
  { family = "channel", channel = "CHANNEL", title = "Trade - City", channelBaseName = "Trade - City", lastActivityAt = 300 })
local whispers = Win.BuildEntries(world.rt, "")
eq(#whispers, 1, "C9. whispers tab lists only whispers")
eq(whispers[1].key, "wow::WOW::alice", "C9. whisper entry")
world.character.activeTab = "groups"
local groups = Win.BuildEntries(world.rt, "")
eq(#groups, 1, "C9. groups tab lists only groups")
eq(groups[1].displayName, "Guild — Sunset Knights", "C9. group row title")
eq(groups[1].preview, "Alice: hello", "C9. group row preview names the speaker")
eq(groups[1].classTag, nil, "C9. group rows carry no class icon")
world.character.activeTab = "channels"
eq(#Win.BuildEntries(world.rt, ""), 0,
  "C9. untracked channel rows are hidden (Q1 untick hides the row)")
Win.ToggleChannelTrack("Trade - City", true)
local chans = Win.BuildEntries(world.rt, "")
eq(#chans, 1, "C9. channels tab lists only channels (tracked)")
eq(chans[1].displayName, "Trade - City", "C9. channel row title")

-- TabUnread / UnreadTotal count all three tabs (Q2).
world.rt.store.threads["group::guild::sunset knights"].unreadCount = 2
world.rt.store.threads["channel::trade - city"].unreadCount = 1
world.rt.store.conversations["wow::WOW::alice"].unreadCount = 3
eq(Win.TabUnread("groups"), 2, "C9. group tab unread")
eq(Win.TabUnread("channels"), 1, "C9. channel tab unread")
eq(Win.TabUnread("whispers"), 3, "C9. whisper tab unread")
eq(Win.UnreadTotal(), 6, "C9. badge counts all three tabs (Q2)")
local tooltip = Win.UnreadTooltipLines()
eq(#tooltip, 3, "C9. tooltip lists every family")
check(tooltip[1]:find("Trade - City", 1, true) ~= nil, "C9. tooltip names the channel thread")

-- SelectTab persists and selects the tab's most recent thread.
Win.SelectTab("channels")
eq(world.character.activeTab, "channels", "C9. SelectTab persists activeTab")
eq(world.character.activeConversationKey, "channel::trade - city", "C9. SelectTab selects the tab's most recent thread")
eq(Win.ActiveTab(), "channels", "C9. ActiveTab reads the persisted tab")

-- ThreadTitle / ThreadPreview / ClassWellColor.
eq(Win.ThreadTitle({ family = "group", title = "Guild", guildName = "Sunset Knights" }), "Guild — Sunset Knights",
  "C9. thread title joins guild name")
eq(Win.ThreadTitle({ family = "channel", title = "Trade - City" }), "Trade - City", "C9. channel title")
eq(Win.ThreadTitle({ family = "whisper", displayName = "Alice" }), nil, "C9. whisper has no thread title")
eq(Win.ThreadPreview({ lastPreview = "Alice: hi" }), "Alice: hi", "C9. thread preview from lastPreview")
local wr, wg, wb = Win.ClassWellColor("DEATHKNIGHT")
check(wr ~= nil and wg ~= nil and wb ~= nil, "C9. ClassWellColor answers for a known class")
local ur, ug, ub = Win.ClassWellColor("NOTACLASS")
local tr, tg, tb = world.pkg.Theme.R("textPrimary")
check(math.abs(ur - tr) < 0.001 and math.abs(ug - tg) < 0.001 and math.abs(ub - tb) < 0.001,
  "C9. unknown class falls to textPrimary")

-- Untracked channel stays out of the checklist flow: ToggleChannelTrack.
eq(Win.ToggleChannelTrack("Trade - City", true), true, "C9. tracking a channel opts in")
check(world.character.trackedChannels["trade - city"] == true, "C9. tracked set records the lowercased base name")
eq(Win.ToggleChannelTrack("Trade - City", false), true, "C9. untracking opts out")
check(world.character.trackedChannels["trade - city"] == nil, "C9. untrack clears the entry")

-- ── Fix round (PR #471 audit t_209dbb04): B2 caption, B3 Seen gate ────────
-- B2: the rail caption is the tab's rail name (§2.1) — "Contacts" on the
-- Whispers tab, never the tab label "Whispers".
local railCaptions = M.RAIL_CAPTIONS or {}
eq(railCaptions.whispers, "Contacts", "B2. Whispers rail caption is Contacts (§2.1)")
eq(railCaptions.groups, "Groups", "B2. Groups rail caption is Groups")
eq(railCaptions.channels, "Channels", "B2. Channels rail caption is Channels")
eq(M.TAB_LABELS.whispers, "Whispers", "B2. the tab button still reads Whispers (caption != label)")

-- B3: group/channel threads paint no Seen line — neither the local
-- inference nor a read marker applies to a thread (§2.3).
local function threadSeen(key, meta)
  Store.EnsureConversation(world.rt.store, key, meta)
  local conv = Store.Find(world.rt.store, key)
  conv.messages = {
    { id = "o1", direction = "out", kind = "user", text = "mine", sentAt = 1000 },
    { id = "i1", direction = "in", kind = "user", text = "reply", sentAt = 2000, playerName = "Alice" },
  }
  conv.lastIncomingAt = 2000
  return conv
end
local guildConv = threadSeen("group::guild::sunset knights",
  { family = "group", channel = "GUILD", title = "Guild", guildName = "Sunset Knights" })
eq(Win.ReadMarkerIndex(guildConv), nil, "B3. a group thread takes no read marker")
for _, row in ipairs(Win.TranscriptRows(guildConv, {})) do
  eq(row.seenAt, nil, "B3. group thread row " .. tostring(row.id) .. " carries no seenAt")
end
local chanConv = threadSeen("channel::trade - city",
  { family = "channel", channel = "CHANNEL", title = "Trade - City", channelBaseName = "Trade - City" })
eq(Win.ReadMarkerIndex(chanConv), nil, "B3. a channel thread takes no read marker")
for _, row in ipairs(Win.TranscriptRows(chanConv, {})) do
  eq(row.seenAt, nil, "B3. channel thread row " .. tostring(row.id) .. " carries no seenAt")
end
-- Whisper control: the same shape still marks the answered line.
local whisperConv = Store.Find(world.rt.store, "wow::WOW::alice")
whisperConv.messages = {
  { id = "w1", direction = "out", kind = "user", text = "hi", sentAt = 1000 },
  { id = "w2", direction = "in", kind = "user", text = "yo", sentAt = 2000, playerName = "Alice" },
}
whisperConv.lastIncomingAt = 2000
eq(Win.ReadMarkerIndex(whisperConv), 1, "B3. a whisper thread still takes the read marker")
eq(Win.TranscriptRows(whisperConv, {})[1].seenAt, 2000, "B3. whisper row still carries seenAt")

-- N5: untracking hides the row again; the stored record stays.
Win.ToggleChannelTrack("Trade - City", false)
eq(#Win.BuildEntries(world.rt, ""), 0, "N5. untracking hides the channel row")
check(Store.Find(world.rt.store, "channel::trade - city") ~= nil, "N5. untracking keeps the stored record")

-- N5/N8: §2.1 empty-rail copy per tab.
world.character.activeTab = "groups"
eq(Win.EmptyRailText(), "No group chat yet — guild, party and raid chat will show up here.",
  "N5. groups empty-rail copy (§2.1)")
world.character.activeTab = "channels"
eq(Win.EmptyRailText(), "You have not joined any channels.",
  "N5. channels empty-rail copy, none joined (§2.1)")
world.character.activeTab = "whispers"
eq(Win.EmptyRailText(), "No chats yet", "N5. whispers empty-rail copy stands")

-- N7: the composer placeholder names the chat type only, never the
-- joined guild title.
eq(Win.ComposerPlaceholderFor({ family = "group", title = "Guild", guildName = "Sunset Knights" }),
  "Enter to send — Guild", "N7. guild placeholder is the chat type only")
eq(Win.ComposerPlaceholderFor({ family = "group", title = "Officer", guildName = "Sunset Knights" }),
  "Enter to send — Officer", "N7. officer placeholder is the chat type only")
eq(Win.ComposerPlaceholderFor({ family = "whisper", displayName = "Alice" }), "Enter to send...",
  "N7. whisper placeholder stands")

-- ── B4-58: single-colon guild token + 9-char session:: prefix ───────────────
do
  local rtColon = makeRt()
  rtColon.getGuildInfo = function() return "Dawn:Keepers" end
  eq(Actions.ThreadReadOnly(rtColon, "group::guild::dawn:keepers"), false,
    "B4-58. single colon inside guild token is preserved verbatim (writable)")
  eq(Actions.ThreadReadOnly(rtColon, "group::guild::dawn::keepers"), true,
    "B4-58. double colon does not match single-colon guild name")
  eq(Actions.ThreadReadOnly(rtColon, "group::party::session::abc123"), true,
    "B4-58. session:: prefix (9 chars) marks party fallback read-only")
  eq(Actions.ThreadReadOnly(rtColon, "group::raid::session::xyz789"), true,
    "B4-58. session:: prefix (9 chars) marks raid fallback read-only")
  local rtSingle = makeRt()
  rtSingle.unitIsGroupLeader = function(u) return u == "player" end
  rtSingle.unitExists = function(u) return u == "player" end
  rtSingle.unitGUID = function(u) return u == "player" and "session:abc" or nil end
  eq(Actions.ThreadReadOnly(rtSingle, "group::party::session:abc"), false,
    "H-16. single-colon 8-char 'session:' prefix is not treated as session:: fallback")
end

-- ── B4-59: Mention escapes |A...|a and |K...|k ──────────────────────────────
do
  local Mention = W.Mention
  check(Mention.Matches("check |Aatlas:Tester:16:16|a ok", "Tester") == false,
    "B4-59. |A...|a atlas escape does not false-mention the player")
  check(Mention.Matches("hi |Kbn:Tester|k friend", "Tester") == false,
    "B4-59. |K...|k Battle.net escape does not false-mention the player")
  check(Mention.Matches("|Aatlas:icon:16:16|a hey Tester", "Tester") == true,
    "B4-59. plain name after |A...|a still triggers a mention")
  check(Mention.Matches("|Kbn:other|k hey Tester", "Tester") == true,
    "B4-59. plain name after |K...|k still triggers a mention")
end

-- ── B4-61 (legs 5 & 8): unique channel notice IDs + GroupKey(family, nil) ───
do
  local rtN = makeRt()
  rtN.isChannelTracked = function() return true end
  rtN.now = function() return 1234567 end
  Ingest.Dispatch(rtN, "CHAT_MSG_CHANNEL_NOTICE", "Mira joined Trade - City.", "Mira", "", "Trade - City", "", "", 0, "Trade - City")
  Ingest.Dispatch(rtN, "CHAT_MSG_CHANNEL_NOTICE", "Orin joined Trade - City.", "Orin", "", "Trade - City", "", "", 0, "Trade - City")
  local chMsgs = rtN.store.threads["channel::trade - city"].messages
  eq(#chMsgs, 2, "B4-61 leg 5. two channel notices at the same timestamp are both kept")
  check(chMsgs[1].id ~= chMsgs[2].id,
    "B4-61 leg 5. same-second channel notices have distinct ids (" .. tostring(chMsgs[1].id) .. " vs " .. tostring(chMsgs[2].id) .. ")")
  eq(W.Identity.GroupKey("guild", nil), nil,
    "B4-61 leg 8. Identity.GroupKey returns nil when token is nil")
  eq(W.Identity.GroupKey("guild", ""), nil,
    "B4-61 leg 8. Identity.GroupKey returns nil when token is empty")
end

print(("-- whispers_groups_channels_spec: %d checks, %d failed"):format(checks, failed))
io.stdout:flush()
if failed > 0 then
  os.exit(1)
end
