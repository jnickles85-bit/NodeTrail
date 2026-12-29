-- whispers_moderation_spec.lua — Whispers moderation: the optional Requests
-- tab + spam protection (block list + channel keyword filter rules).
-- (WhisperMessenger-parity "Moderation" card, Dec 29 2026.)
--
-- Pins:
--   R1  Requests toggle: settings default OFF, fill key, user setting,
--       Moderation.RequestsEnabled reads it;
--   R2  held path (toggle ON): a whisper from someone not in the contacts
--       list is held in the requests bucket — no conversation record, no
--       unread, no alert/sound/flash/toast, no auto-open; a second whisper
--       appends in order; an existing contact's whisper still threads
--       normally; duplicate ids never double-hold;
--   R3  toggle OFF keeps today's behaviour: a stranger whisper opens a normal
--       thread, counts unread and alerts;
--   R4  held requests respect the store caps (message cap, message age,
--       conversation age, maxConversations eviction);
--   R5  accept: sender becomes a contact — one thread, held lines in order,
--       marked read, request gone, window lands on it on the Whispers tab;
--   R6  delete: held lines go, no thread is created;
--   R7  Window: the Requests tab sits in the tab bar only when enabled
--       (TabOrder / TabCount / tab width / button shown-hidden / ActiveTab
--       fallback / SelectTab refused when off); BuildEntries lists the held
--       requests; TabUnread counts them; UnreadTotal does not;
--   R8  Window view: a request is selectable read-only (composer hidden,
--       Accept/Delete buttons shown, notice text), the context menu offers
--       Accept request / Delete request, the header names the sender;
--   B1  block keys + durations (day / week / forever) + storage in
--       account.blocks;
--   B2  expiry honoured, unblock, Blocks list, label;
--   B3  blocked whisper dropped at ingest (no record / no unread / no alert /
--       no receipt), BN key covers a linked character whisper;
--   B4  a blocked contact's thread is read-only (notice + send refused until
--       unblocked);
--   B5  the block list applies to channel AND group lines from the speaker;
--   B6  the context menu carries Block for 1 day / 1 week / Block forever,
--       and Unblock once blocked;
--   B7  old saves are nil-safe (blocks / requests / settings seeded; corrupt
--       values kept under _corrupt);
--   K1  keyword sanitize (trim, blanks, duplicates, caps);
--   K2  add / remove through the engine's setters;
--   K3  plain substring match, case-insensitive (no patterns: % . ( literals);
--   K4  CHANNELS ONLY — whispers, guild, officer, party and raid lines with a
--       matching keyword are stored; a tracked channel line is dropped;
--   K5  boss-fight / PvP stand-down (injectable seam + client reads), fail
--       open on unknown / throw.
--
-- Run from the repo root:  lua5.1 tests/whispers_moderation_spec.lua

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
local Identity, Store, Ingest, Send, Actions = W.Identity, W.Store, W.Ingest, W.Send, W.Actions
local Moderation = W.Moderation
check(type(Moderation) == "table", "Moderation module loads (W.Moderation)")

-- ── R1 / B7 / K1: settings + nil-safe stores ────────────────────────────────
eq(W.SETTINGS_DEFAULTS.requestsTab, false, "R1. requestsTab defaults OFF (optional as the original)")
check(W.SETTINGS_DEFAULTS.keywordFilters == nil, "K1. keywordFilters has no fill default (nil = no rules)")
local fillSeen, userSeen = false, false
for _, key in ipairs(W.SETTINGS_FILL_KEYS) do if key == "requestsTab" then fillSeen = true end end
for _, key in ipairs(W.USER_SETTINGS) do if key == "requestsTab" then userSeen = true end end
check(fillSeen, "R1. requestsTab is a settings fill key")
check(userSeen, "R1. requestsTab is a user setting (written through SetUserSetting)")

local fresh = { schemaVersion = 1, conversations = {}, settings = {} }
W.SeedAccountStore(fresh)
check(type(fresh.blocks) == "table" and next(fresh.blocks) == nil, "B7. SeedAccountStore seeds an empty blocks table")
check(type(fresh.requests) == "table" and next(fresh.requests) == nil, "B7. SeedAccountStore seeds an empty requests table")
local corrupt = { schemaVersion = 1, conversations = {}, settings = {}, blocks = "garbage", requests = 42 }
W.SeedAccountStore(corrupt)
check(type(corrupt.blocks) == "table" and corrupt._corrupt.blocks == "garbage",
  "B7. a non-table blocks value is kept under _corrupt and reset")
check(type(corrupt.requests) == "table" and corrupt._corrupt.requests == 42,
  "B7. a non-table requests value is kept under _corrupt and reset")
local oldSave = { schemaVersion = 1, conversations = {}, settings = {} }
W.FillSettingsDefaults(oldSave.settings)
eq(oldSave.settings.requestsTab, false, "R1. an old save fills requestsTab = false")
eq(#Moderation.Keywords({ accountState = oldSave }), 0, "K1. an old save reads no keyword rules")

-- ── Helpers ─────────────────────────────────────────────────────────────────
local function makeRt(opts)
  opts = opts or {}
  local clock = opts.clock or { now = 1000000 }
  local rt = H.NewRuntime(W, {
    localPlayerName = "Tester",
    now = function() return clock.now end,
    sessionStamp = "stamp-mod",
    getGuildInfo = opts.getGuildInfo or function() return "Sunset Knights" end,
    getChannelName = opts.getChannelName or function() return 1, "Trade - City", "Trade - City" end,
    getChannelList = opts.getChannelList or function() return 1, "Trade - City", "Trade - City" end,
    unitExists = opts.unitExists or function(u) return u == "player" end,
    unitGUID = opts.unitGUID or function(u) return u == "player" and "Player-00000001" or nil end,
    unitIsGroupLeader = opts.unitIsGroupLeader or function(u) return u == "player" end,
    playerInfoByGUID = opts.playerInfoByGUID or {},
    settings = opts.settings,
    accountState = opts.accountState,
  })
  if opts.track then
    rt.characterState.trackedChannels = { ["trade - city"] = true }
  end
  return rt, clock
end

local alerts = {}
local function trackAlerts(rt)
  alerts = {}
  rt.alertIncoming = function(key, message, isActive)
    alerts[#alerts + 1] = { key = key, message = message, isActive = isActive }
    return true
  end
end

local function whisperArgs(text, name, lineID, guid)
  return text, name, "", "", "", "", "", "", "", "", lineID or ("L" .. tostring(text)), guid
end

-- ── R2: the held path (toggle ON) ───────────────────────────────────────────
local rtOn, clockOn = makeRt({ settings = { requestsTab = true } })
trackAlerts(rtOn)
check(Moderation.RequestsEnabled(rtOn) == true, "R2. RequestsEnabled reads requestsTab = true")
local held, hr = Ingest.Dispatch(rtOn, "CHAT_MSG_WHISPER", whisperArgs("hey there", "Stranger", "S1"))
check(hr ~= nil and hr.held == true, "R2. a stranger whisper is held as a request")
check(hr and hr.stored == true and hr.held == true, "R2. the held result says stored + held")
eq(Store.Find(rtOn.store, "wow::WOW::stranger"), nil, "R2. no conversation record is created for a held request")
eq(#alerts, 0, "R2. a held request never alerts (no sound / flash / toast)")
eq(Moderation.RequestCount(rtOn), 1, "R2. the requests bucket holds one request")
local req = Moderation.FindRequest(rtOn, "wow::WOW::stranger")
check(req ~= nil and req.messages and #req.messages == 1, "R2. the held record holds the line")
eq(req and req.messages[1].text, "hey there", "R2. the held line text")
eq(req and req.unreadCount, 0, "R2. a held request is never unread")
eq(req and req.displayName, "Stranger", "R2. the held record carries the sender's name")
-- A second whisper from the same stranger appends, in order.
clockOn.now = clockOn.now + 5
local held2 = Ingest.Dispatch(rtOn, "CHAT_MSG_WHISPER", whisperArgs("second line", "Stranger", "S2"))
check(held2 ~= nil and held2.request == true, "R2. a second whisper from the held sender appends")
eq(#req.messages, 2, "R2. two held lines")
eq(req.messages[1].text .. "|" .. req.messages[2].text, "hey there|second line", "R2. held lines stay in order")
eq(Store.Find(rtOn.store, "wow::WOW::stranger"), nil, "R2. still no conversation after the second line")
eq(#alerts, 0, "R2. still no alert")
-- Duplicate line id: never double-held.
Ingest.Dispatch(rtOn, "CHAT_MSG_WHISPER", whisperArgs("second line", "Stranger", "S2"))
eq(#req.messages, 2, "R2. a duplicate line id is not held twice")
-- An existing contact still threads normally with the toggle on.
Store.EnsureConversation(rtOn.store, "wow::WOW::friend", { channel = "WOW", displayName = "Friend" })
local fconv, fres = Ingest.Dispatch(rtOn, "CHAT_MSG_WHISPER", whisperArgs("hi friend", "Friend", "F1"))
check(fres ~= nil and fres.held ~= true, "R2. a contact's whisper is NOT held as a request")
eq(Store.Find(rtOn.store, "wow::WOW::friend") ~= nil, true, "R2. the contact's thread exists")
eq(fconv and fconv.unreadCount, 1, "R2. the contact's whisper counts unread as before")
-- A self whisper is not a stranger.
Ingest.Dispatch(rtOn, "CHAT_MSG_WHISPER", whisperArgs("note to self", "Tester", "SELF1"))
eq(Moderation.FindRequest(rtOn, "wow::WOW::tester"), nil, "R2. a self whisper is never held as a request")

-- ── R3: toggle OFF keeps today's behaviour ──────────────────────────────────
local rtOff, clockOff = makeRt()
trackAlerts(rtOff)
check(Moderation.RequestsEnabled(rtOff) == false, "R3. RequestsEnabled is false by default")
local sconv, sres = Ingest.Dispatch(rtOff, "CHAT_MSG_WHISPER", whisperArgs("hello", "Stranger", "S1"))
check(sres ~= nil and sres.held ~= true, "R3. with the toggle off a stranger whisper is not held")
check(sconv ~= nil and Store.Find(rtOff.store, "wow::WOW::stranger") ~= nil,
  "R3. with the toggle off a stranger whisper opens a normal thread (today's rule)")
eq(sconv and sconv.unreadCount, 1, "R3. the stranger thread counts unread as today")
eq(#alerts, 1, "R3. the stranger whisper alerts (sound / flash / toast) as today")
eq(Moderation.RequestCount(rtOff), 0, "R3. nothing is held while the toggle is off")

-- ── R4: held requests respect the store caps ────────────────────────────────
local rtCap, clockCap = makeRt({ settings = { requestsTab = true, maxMessagesPerConversation = 3,
  conversationMaxAge = 100000, messageMaxAge = 100000 } })
trackAlerts(rtCap)
for i = 1, 5 do
  clockCap.now = 1000 + i
  Ingest.Dispatch(rtCap, "CHAT_MSG_WHISPER", whisperArgs("line " .. i, "Capper", "C" .. i))
end
local capReq = Moderation.FindRequest(rtCap, "wow::WOW::capper")
eq(capReq and #capReq.messages, 3, "R4. the message cap trims the oldest held lines")
eq(capReq and capReq.messages[1].text, "line 3", "R4. the newest lines survive the trim")
-- Message age: expire old held lines.
local rtAge, clockAge = makeRt({ settings = { requestsTab = true, messageMaxAge = 50, conversationMaxAge = 100000 } })
clockAge.now = 1000
Ingest.Dispatch(rtAge, "CHAT_MSG_WHISPER", whisperArgs("old line", "Aged", "A1"))
clockAge.now = 2000
Ingest.Dispatch(rtAge, "CHAT_MSG_WHISPER", whisperArgs("new line", "Aged", "A2"))
local ageReq = Moderation.FindRequest(rtAge, "wow::WOW::aged")
eq(ageReq and #ageReq.messages, 1, "R4. messageMaxAge drops held lines past the age")
eq(ageReq and ageReq.messages[1].text, "new line", "R4. the fresh held line stays")
-- Conversation age: the whole idle request expires (and the next line starts a fresh one).
local rtIdle, clockIdle = makeRt({ settings = { requestsTab = true, messageMaxAge = 100000, conversationMaxAge = 100 } })
clockIdle.now = 1000
Ingest.Dispatch(rtIdle, "CHAT_MSG_WHISPER", whisperArgs("first", "Idler", "I1"))
clockIdle.now = 5000
Moderation.ExpireRequests(rtIdle)
eq(Moderation.FindRequest(rtIdle, "wow::WOW::idler"), nil, "R4. an idle held request expires past conversationMaxAge")
-- Request count cap: maxConversations caps held requests, oldest evicted.
local rtMany, clockMany = makeRt({ settings = { requestsTab = true, maxConversations = 2, conversationMaxAge = 100000 } })
for _, name in ipairs({ "One", "Two", "Three" }) do
  clockMany.now = clockMany.now + 10
  Ingest.Dispatch(rtMany, "CHAT_MSG_WHISPER", whisperArgs("hi", name, "M" .. name))
end
eq(Moderation.RequestCount(rtMany), 2, "R4. held requests evict to maxConversations")
eq(Moderation.FindRequest(rtMany, "wow::WOW::one"), nil, "R4. the oldest held request was evicted first")
check(Moderation.FindRequest(rtMany, "wow::WOW::three") ~= nil, "R4. the newest held request survives")
eq(Store.Find(rtMany.store, "wow::WOW::one"), nil, "R4. eviction never creates a thread")

-- ── R5: accept ──────────────────────────────────────────────────────────────
local rtAcc, clockAcc = makeRt({ settings = { requestsTab = true } })
trackAlerts(rtAcc)
Ingest.Dispatch(rtAcc, "CHAT_MSG_WHISPER", whisperArgs("first held", "Askier", "A1"))
clockAcc.now = clockAcc.now + 3
Ingest.Dispatch(rtAcc, "CHAT_MSG_WHISPER", whisperArgs("second held", "Askier", "A2"))
eq(Moderation.RequestCount(rtAcc), 1, "R5. precondition: one held request")
local accepted, added = Moderation.AcceptRequest(rtAcc, "wow::WOW::askier")
check(accepted ~= nil and accepted.messages ~= nil, "R5. accept creates the conversation")
eq(Moderation.RequestCount(rtAcc), 0, "R5. the request leaves the requests bucket on accept")
check(Moderation.FindRequest(rtAcc, "wow::WOW::askier") == nil, "R5. no held record survives an accept")
local thread = Store.Find(rtAcc.store, "wow::WOW::askier")
check(thread ~= nil and #thread.messages == 2, "R5. the held lines moved into one thread")
eq(thread.messages[1].text .. "|" .. thread.messages[2].text, "first held|second held",
  "R5. accept keeps the held lines in order")
eq(thread.displayName, "Askier", "R5. the accept carries the sender's identity (contact)")
eq(thread.unreadCount, 0, "R5. the accepted thread is marked read (it was just viewed)")
eq(rtAcc.characterState.activeTab, "whispers", "R5. accept lands the window on the Whispers tab")
eq(rtAcc.characterState.activeConversationKey, "wow::WOW::askier", "R5. accept selects the new thread")
check(added == 2, "R5. accept reports the two lines added")
-- Now a normal contact: the next whisper lands on the thread, unread + alert.
clockAcc.now = clockAcc.now + 10
local after = Ingest.Dispatch(rtAcc, "CHAT_MSG_WHISPER", whisperArgs("third", "Askier", "A3"))
check(after ~= nil and after.request ~= true, "R5. after accept the sender is a normal contact")
eq(#Store.Find(rtAcc.store, "wow::WOW::askier").messages, 3, "R5. the next whisper appends to the thread")
eq(#alerts, 1, "R5. the contact's whisper alerts again")

-- ── R6: delete ──────────────────────────────────────────────────────────────
local rtDel = makeRt({ settings = { requestsTab = true } })
Ingest.Dispatch(rtDel, "CHAT_MSG_WHISPER", whisperArgs("spam", "Spammer", "D1"))
rtDel.characterState.activeConversationKey = "wow::WOW::spammer"
check(Moderation.DeleteRequest(rtDel, "wow::WOW::spammer") == true, "R6. delete removes the held request")
eq(Moderation.RequestCount(rtDel), 0, "R6. the requests bucket is empty after delete")
eq(Moderation.FindRequest(rtDel, "wow::WOW::spammer"), nil, "R6. the held lines went")
eq(Store.Find(rtDel.store, "wow::WOW::spammer"), nil, "R6. delete never creates a thread")
eq(rtDel.characterState.activeConversationKey, nil, "R6. delete clears the active key when it held the request")
check(Moderation.DeleteRequest(rtDel, "wow::WOW::spammer") == false, "R6. a second delete is a no-op")

-- ── B1 / B2 / B7: block list storage, durations, expiry, unblock ────────────
local rtB, clockB = makeRt()
local function contactFor(name, tag)
  if tag ~= nil then
    return { channel = "BN", battleTag = tag, displayName = tag }
  end
  return { channel = "WOW", displayName = name }
end
eq(Moderation.BlockKeyForContact(contactFor("Bob")), "WOW::bob", "B1. a WOW contact blocks on WOW::<name>")
eq(Moderation.BlockKeyForContact(contactFor(nil, "Bob#1234")), "BN::bob#1234", "B1. a BN contact blocks on BN::<tag>")
eq(Moderation.BlockKeyForConversation("wow::WOW::bob"), "WOW::bob", "B1. a wow conversation key maps to its block key")
eq(Moderation.BlockKeyForConversation("bnet::BN::bob#1234"), "BN::bob#1234", "B1. a bnet conversation key maps to its block key")
check(Moderation.BlockKeyForConversation("group::guild::x") == nil, "B1. a group key is not a person")

local dayRec = Moderation.BlockContact(rtB, contactFor("Bob"), "day")
eq(dayRec and dayRec.expiresAt, clockB.now + 86400, "B1. block for a day expires in 86400 s")
eq(rtB.accountState.blocks["WOW::bob"], dayRec, "B1. the block lives in account.blocks (module DB)")
eq(dayRec and dayRec.duration, "day", "B1. the record remembers its duration")
check(Moderation.IsBlocked(rtB, "WOW::bob") ~= nil, "B1. the player is blocked right after the block")
local weekRec = Moderation.BlockContact(rtB, contactFor("Carl"), "week")
eq(weekRec and weekRec.expiresAt, clockB.now + 7 * 86400, "B1. block for a week expires in 604800 s")
local foreverRec = Moderation.BlockContact(rtB, contactFor(nil, "Eve#55"), "forever")
eq(foreverRec and foreverRec.expiresAt, nil, "B1. a forever block has no expiry")
check(Moderation.Block(rtB, "WOW::x", "bogus") == nil, "B1. an unknown duration is refused")
-- Expiry honoured.
clockB.now = dayRec.expiresAt - 1
check(Moderation.IsBlocked(rtB, "WOW::bob") ~= nil, "B2. one second before expiry the block still stands")
clockB.now = dayRec.expiresAt
check(Moderation.IsBlocked(rtB, "WOW::bob") == nil, "B2. at expiry the block is gone")
eq(rtB.accountState.blocks["WOW::bob"], nil, "B2. the expired entry is pruned from account.blocks")
check(Moderation.IsBlocked(rtB, "BN::eve#55") ~= nil, "B2. the forever block still stands")
-- Unblock.
check(Moderation.Unblock(rtB, "BN::eve#55") == true, "B2. unblock removes the entry")
check(Moderation.IsBlocked(rtB, "BN::eve#55") == nil, "B2. the player is no longer blocked")
check(Moderation.Unblock(rtB, "BN::eve#55") == false, "B2. a second unblock is a no-op")
eq(#Moderation.Blocks(rtB), 1, "B2. the Blocks list carries the one live block")
check(Moderation.BlockLabel(weekRec, clockB.now):find("Carl", 1, true) ~= nil, "B2. the label names the player")
check(Moderation.BlockLabel(weekRec, clockB.now):find("days left", 1, true) ~= nil, "B2. the label says how long is left")
check(Moderation.BlockLabel(foreverRec, clockB.now):find("forever", 1, true) ~= nil, "B2. the forever label says forever")

-- ── B3: blocked whisper dropped at ingest ───────────────────────────────────
local rtDrop, clockDrop = makeRt()
trackAlerts(rtDrop)
Store.EnsureConversation(rtDrop.store, "wow::WOW::bob", { channel = "WOW", displayName = "Bob" })
Store.Find(rtDrop.store, "wow::WOW::bob").unreadCount = 2
Moderation.BlockContact(rtDrop, contactFor("Bob"), "week")
local droppedConv, droppedRes = Ingest.Dispatch(rtDrop, "CHAT_MSG_WHISPER", whisperArgs("buy gold", "Bob", "B1"))
check(droppedRes ~= nil and droppedRes.blocked == true, "B3. a blocked sender's whisper is dropped at ingest")
eq(droppedConv, nil, "B3. the drop returns no conversation")
local bobThread = Store.Find(rtDrop.store, "wow::WOW::bob")
eq(#bobThread.messages, 0, "B3. the blocked whisper is never stored")
eq(bobThread.unreadCount, 2, "B3. no unread is added for a blocked whisper")
eq(#alerts, 0, "B3. no alert / toast for a blocked whisper")
local _, freshRes = Ingest.Dispatch(rtDrop, "CHAT_MSG_WHISPER", whisperArgs("hi", "Nobody", "B2"))
eq(Moderation.FindRequest(rtDrop, "wow::WOW::nobody"), nil, "B3. a blocked drop never creates a request either")
check(freshRes ~= nil and freshRes.blocked ~= true, "B3. an unblocked stranger still lands normally")
-- BN block covers the linked character whisper (contact key is the BN key).
Store.EnsureConversation(rtDrop.store, "bnet::BN::tag#1", { channel = "BN", displayName = "Tag#1", battleTag = "Tag#1" })
Moderation.BlockContact(rtDrop, contactFor(nil, "Tag#1"), "forever")
local bnDropped, bnRes = Ingest.Dispatch(rtDrop, "CHAT_MSG_WHISPER", whisperArgs("char whisper", "CharName", "B3"))
-- (without a client link this is a plain character key; the BN record's name
--  only matches a character the client named. The direct BN key drops BN whispers.)
eq(Moderation.IsBlocked(rtDrop, "BN::tag#1") ~= nil, true, "B3. precondition: the BN block is live")
check(bnRes ~= nil and bnRes.blocked ~= true, "B3. an unlinked character name is not the BN account")

-- ── B4: blocked thread read-only + send refused ─────────────────────────────
local sent = {}
rtDrop.chatApi = { SendChatMessage = function(...) sent[#sent + 1] = { ... } end }
local blockedSend = Send.Handle(rtDrop, {
  conversationKey = "wow::WOW::bob", channel = "WOW", target = "Bob", displayName = "Bob", text = "hello",
})
eq(blockedSend, false, "B4. Send.Handle refuses a blocked contact")
eq(#sent, 0, "B4. nothing was sent to the blocked contact")
local status = rtDrop.sendStatusByConversation["wow::WOW::bob"]
check(status ~= nil and status.reason == "Blocked", "B4. the refusal records the Blocked reason")
Moderation.UnblockContact(rtDrop, contactFor("Bob"))
local allowedSend = Send.Handle(rtDrop, {
  conversationKey = "wow::WOW::bob", channel = "WOW", target = "Bob", displayName = "Bob", text = "hello",
})
check(allowedSend == true, "B4. unblocking lets the send go again")

-- ── B5 + K4: ingest rules on group/channel lines ────────────────────────────
local rtLines, clockLines = makeRt({ track = true })
trackAlerts(rtLines)
Moderation.BlockContact(rtLines, contactFor("Mouth"), "day")
local _, g1 = Ingest.Dispatch(rtLines, "CHAT_MSG_GUILD", "my guild line", "Mouth", "", "", "", "", "", 0, "", "", "G1", nil)
check(g1 ~= nil and g1.blocked == true, "B5. a blocked speaker's guild line is dropped")
eq(Store.Find(rtLines.store, "group::guild::sunset knights"), nil, "B5. the dropped guild line built no thread")
local _, g2 = Ingest.Dispatch(rtLines, "CHAT_MSG_GUILD", "ok line", "Nice", "", "", "", "", "", 0, "", "", "G2", nil)
check(g2 ~= nil and g2.stored == true, "B5. another speaker's guild line still lands")
local _, c1 = Ingest.Dispatch(rtLines, "CHAT_MSG_CHANNEL", "spam spam", "Mouth", "", "Trade - City", "", "", "", 1, "Trade - City", "", "C1", nil)
check(c1 ~= nil and c1.blocked == true, "B5. a blocked speaker's channel line is dropped")
local _, c2 = Ingest.Dispatch(rtLines, "CHAT_MSG_CHANNEL", "legit trade", "Nice", "", "Trade - City", "", "", "", 1, "Trade - City", "", "C2", nil)
check(c2 ~= nil and c2.stored == true, "B5. another speaker's channel line still lands")

-- ── K1/K2/K3: keyword rules ─────────────────────────────────────────────────
local rtK = makeRt({ settings = { requestsTab = false } })
local sanitized = Moderation.SanitizeKeywords({ "  Gold ", "", "gold", 42, "WTS", "  WTS  ", string.rep("x", 100) })
eq(#sanitized, 3, "K1. sanitize drops blanks / non-strings / case-insensitive duplicates")
eq(sanitized[1], "Gold", "K1. the first spelling of a duplicate wins")
eq(sanitized[2], "WTS", "K1. trimmed duplicate folded")
eq(#sanitized[3], Moderation.MAX_KEYWORD_CHARS, "K1. a rule caps at MAX_KEYWORD_CHARS")
local manyRules = {}
for i = 1, Moderation.MAX_KEYWORDS + 10 do manyRules[#manyRules + 1] = "rule" .. i end
eq(#Moderation.SanitizeKeywords(manyRules), Moderation.MAX_KEYWORDS, "K1. the rule list caps at MAX_KEYWORDS")
check(Moderation.SetKeywords({ "gold", "wts" }, rtK) ~= nil, "K2. SetKeywords writes the settings table")
eq(#Moderation.Keywords(rtK), 2, "K2. Keywords reads the saved list")
Moderation.AddKeyword("  tokens ", rtK)
eq(Moderation.Keywords(rtK)[3], "tokens", "K2. AddKeyword appends a trimmed rule")
Moderation.AddKeyword("gold", rtK)
eq(#Moderation.Keywords(rtK), 3, "K2. AddKeyword dedupes case-insensitively")
Moderation.RemoveKeyword("GOLD", rtK)
eq(#Moderation.Keywords(rtK), 2, "K2. RemoveKeyword removes case-insensitively")
eq(Moderation.Keywords(rtK)[1], "wts", "K2. the surviving rules keep their order")
-- K3: plain substring, case-insensitive, no Lua patterns.
local kw = { "gold", "50%", "a.b", "he(l)lo" }
eq(Moderation.MatchKeyword("WTS GOLD here", kw), "gold", "K3. match is case-insensitive substring")
eq(Moderation.MatchKeyword("selling gold", kw), "gold", "K3. plain substring matches")
eq(Moderation.MatchKeyword("50% off", kw), "50%", "K3. a percent sign is literal")
eq(Moderation.MatchKeyword("500 off", kw), nil, "K3. 50% is not a pattern (500 does not match)")
eq(Moderation.MatchKeyword("xa.by", kw), "a.b", "K3. a dot is literal")
eq(Moderation.MatchKeyword("xaky", kw), nil, "K3. a dot is not 'any character'")
eq(Moderation.MatchKeyword("say he(l)lo", kw), "he(l)lo", "K3. parentheses are literal")
eq(Moderation.MatchKeyword("say hello", kw), nil, "K3. parentheses are not a group")
eq(Moderation.MatchKeyword(nil, kw), nil, "K3. non-string text never matches")
eq(Moderation.MatchKeyword("gold", {}), nil, "K3. no rules, no match")

-- K4: channels only — whispers, guild, party and raid are never filtered.
local rtF = makeRt({ track = true, settings = { requestsTab = false, keywordFilters = { "gold" } },
  clock = { now = 5000 } })
rtF.isFightOrPvP = function() return false end
trackAlerts(rtF)
-- Whisper — never filtered.
local wconv = Ingest.Dispatch(rtF, "CHAT_MSG_WHISPER", whisperArgs("selling gold cheap", "Seller", "W1"))
check(wconv ~= nil and wconv.messages ~= nil, "K4. a whisper with the keyword is stored (never filtered)")
-- Guild / officer / party / raid — never filtered.
for _, eventName in ipairs({ "CHAT_MSG_GUILD", "CHAT_MSG_OFFICER", "CHAT_MSG_PARTY", "CHAT_MSG_RAID" }) do
  local _, r = Ingest.Dispatch(rtF, eventName, "gold run", "Speaker", "", "", "", "", "", 0, "", "", "G" .. eventName, nil)
  check(r ~= nil and r.stored == true and r.ruleBlocked ~= true,
    "K4. " .. eventName .. " with the keyword is stored (channels only)")
end
-- Tracked channel user line — filtered.
local _, chDrop = Ingest.Dispatch(rtF, "CHAT_MSG_CHANNEL", "WTS GOLD cheap", "Seller", "", "Trade - City", "", "", "", 1, "Trade - City", "", "C1", nil)
check(chDrop ~= nil and chDrop.ruleBlocked == true and chDrop.rule == "gold",
  "K4. a matching tracked channel line is suppressed (rule named)")
eq(chDrop and chDrop.stored, false, "K4. the suppressed channel line is not stored")
local chanThread = Store.Find(rtF.store, "channel::trade - city")
check(chanThread == nil, "K4. the suppressed line created no channel record")
local _, chKeep = Ingest.Dispatch(rtF, "CHAT_MSG_CHANNEL", "any healer for WC", "Nice", "", "Trade - City", "", "", "", 1, "Trade - City", "", "C2", nil)
check(chKeep ~= nil and chKeep.stored == true and chKeep.ruleBlocked ~= true,
  "K4. a channel line without the keyword is stored")
-- Own channel line is never suppressed.
local _, ownKeep = Ingest.Dispatch(rtF, "CHAT_MSG_CHANNEL", "buying gold", "Tester", "", "Trade - City", "", "", "", 1, "Trade - City", "", "C3", nil)
check(ownKeep ~= nil and ownKeep.stored == true, "K4. the player's own channel line is never filtered")
-- Channel notices are not keyword-filtered.
local _, noticeKeep = Ingest.Dispatch(rtF, "CHAT_MSG_CHANNEL_NOTICE", "gold joined Trade - City.", "gold", "", "Trade - City", "", "", 0, "Trade - City")
check(noticeKeep ~= nil and noticeKeep.stored == true, "K4. a channel notice is never keyword-filtered")
eq(#Store.Find(rtF.store, "channel::trade - city").messages, 3,
  "K4. the channel thread holds only the kept lines (unfiltered + own + notice)")

-- K5: boss-fight / PvP stand-down + fail open.
local rtFight = makeRt({ track = true, settings = { requestsTab = false, keywordFilters = { "gold" } } })
local fight = { active = true }
rtFight.isFightOrPvP = function() return fight.active end
local _, fDrop = Ingest.Dispatch(rtFight, "CHAT_MSG_CHANNEL", "gold gold", "Seller", "", "Trade - City", "", "", "", 1, "Trade - City", "", "F1", nil)
check(fDrop ~= nil and fDrop.stored == true and fDrop.ruleBlocked ~= true,
  "K5. a boss fight / PvP suspends the keyword filter (the line is kept)")
fight.active = false
local _, fKeep = Ingest.Dispatch(rtFight, "CHAT_MSG_CHANNEL", "gold gold", "Seller", "", "Trade - City", "", "", "", 1, "Trade - City", "", "F2", nil)
check(fKeep ~= nil and fKeep.ruleBlocked == true, "K5. out of the fight the rule applies again (fail-open is per line)")
-- A throwing seam fails open (keeps the line).
rtFight.isFightOrPvP = function() error("boom") end
local _, fThrow = Ingest.Dispatch(rtFight, "CHAT_MSG_CHANNEL", "gold gold", "Seller", "", "Trade - City", "", "", "", 1, "Trade - City", "", "F3", nil)
check(fThrow ~= nil and fThrow.stored == true and fThrow.ruleBlocked ~= true,
  "K5. a throwing fight check fails open (the line is kept)")
-- Client reads when no seam is injected: IsEncounterInProgress / combat / PvP.
local rtClient = makeRt({ track = true, settings = { requestsTab = false, keywordFilters = { "gold" } } })
local origEncounter, origLockdown, origCombat, origPvp = _G.IsEncounterInProgress, _G.InCombatLockdown,
  _G.UnitAffectingCombat, _G.UnitIsPVP
_G.IsEncounterInProgress = function() return false end
_G.InCombatLockdown = function() return false end
_G.UnitAffectingCombat = function() return false end
_G.UnitIsPVP = function() return false end
check(Moderation.FightSuspended(rtClient) == false, "K5. calm client reads: filter active")
_G.IsEncounterInProgress = function() return true end
check(Moderation.FightSuspended(rtClient) == true, "K5. IsEncounterInProgress true suspends the filter")
_G.IsEncounterInProgress = function() return false end
_G.UnitIsPVP = function() return true end
check(Moderation.FightSuspended(rtClient) == true, "K5. UnitIsPVP('player') true suspends the filter")
_G.UnitIsPVP = function() return false end
_G.UnitAffectingCombat = function() return true end
check(Moderation.FightSuspended(rtClient) == true, "K5. UnitAffectingCombat true suspends the filter")
_G.UnitAffectingCombat = function() return false end
_G.InCombatLockdown = function() return true end
check(Moderation.FightSuspended(rtClient) == true, "K5. InCombatLockdown true suspends the filter")
_G.IsEncounterInProgress, _G.InCombatLockdown, _G.UnitAffectingCombat, _G.UnitIsPVP =
  origEncounter, origLockdown, origCombat, origPvp
-- No API at all: unknown => fail open (suspended, the line is kept).
check(Moderation.FightSuspended(rtClient) == true, "K5. with no client API at all the filter stands down (fail open)")

-- ── B6: the contact menu's block rows ───────────────────────────────────────
local rtMenu, clockMenu = makeRt()
Store.EnsureConversation(rtMenu.store, "wow::WOW::bob", { channel = "WOW", displayName = "Bob" })
local contact = {
  key = "wow::WOW::bob", channel = "WOW", conversation = { messages = {} },
  name = "Bob", displayName = "Bob", isCharacter = true,
}
local function menuValues()
  local out, labels = {}, {}
  for _, row in ipairs(Actions.MenuOptions(rtMenu, contact, {})) do
    out[#out + 1] = row.value
    labels[row.value] = row.label
  end
  return out, labels
end
local vals, labels = menuValues()
local blockAt
for i, v in ipairs(vals) do if v == "block_day" then blockAt = i end end
check(blockAt ~= nil and vals[blockAt] == "block_day" and vals[blockAt + 1] == "block_week"
  and vals[blockAt + 2] == "block_forever", "B6. the menu carries Block for 1 day / 1 week / Block forever")
eq(labels.block_day, "Block for 1 day", "B6. the day row label")
eq(labels.block_week, "Block for 1 week", "B6. the week row label")
eq(labels.block_forever, "Block forever", "B6. the forever row label")
check(Actions.SelectGame(rtMenu, "wow::WOW::bob", "block_day") == true, "B6. choosing Block for 1 day blocks the contact")
local menuRec = Moderation.IsBlocked(rtMenu, "WOW::bob")
check(menuRec ~= nil and menuRec.expiresAt == rtMenu.now() + 86400, "B6. the menu block writes a 1-day expiry")
local vals2, labels2 = menuValues()
check(#vals2 == #vals - 2, "B6. a blocked contact gets one row instead of the three block rows")
local unblockAt = nil
for _, v in ipairs(vals2) do if v == "unblock" then unblockAt = true end end
check(unblockAt == true and labels2.unblock == "Unblock", "B6. a blocked contact's menu carries Unblock")
check(Actions.SelectGame(rtMenu, "wow::WOW::bob", "unblock") == true, "B6. choosing Unblock unblocks the contact")
check(Moderation.IsBlocked(rtMenu, "WOW::bob") == nil, "B6. the block entry is gone after Unblock")
local _, labels3 = menuValues()
check(labels3.block_forever == "Block forever", "B6. the block rows return after unblocking")

-- ── R7 / R8 / B4: the Window surface ────────────────────────────────────────
local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install({ width = 1920, height = 1080 })
local function loadWorld()
  local world = { pkg = { addonName = "MightiePack" } }
  world.pkg.printed = {}
  world.pkg.Print = function(msg) world.pkg.printed[#world.pkg.printed + 1] = tostring(msg) end
  local files = { "Theme.lua" }
  for _, name in ipairs({ "Identity.lua", "Mention.lua", "TextLimits.lua", "MessageSplit.lua", "Retention.lua",
    "Moderation.lua", "Store.lua", "Transport.lua", "Comm.lua", "Who.lua", "Pending.lua", "Ingest.lua", "Send.lua",
    "Filters.lua", "Core.lua", "Actions.lua" }) do
    files[#files + 1] = "Modules/Whispers/" .. name
  end
  files[#files + 1] = "Modules/Whispers/Window.lua"
  for _, rel in ipairs(files) do
    local chunk, err = loadfile(root .. "/MightiePack/" .. rel)
    check(chunk ~= nil, "W. loadfile " .. rel .. ": " .. tostring(err))
    if chunk then
      local ok, e = pcall(chunk, "MightiePack", world.pkg)
      check(ok, "W. load " .. rel .. ": " .. tostring(e))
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
  world.W.runtime = world.rt
  world.account, world.character = account, character
  return world
end

local world = loadWorld()
local Win, Ww, rtW, M = world.Win, world.W, world.rt, world.Win.METRICS
local StoreW = world.Store
local ModW = Ww.Moderation
Win.Bind(rtW)

-- R7: the Requests tab sits in the tab bar ONLY when enabled.
local orderOff = Win.TabOrder()
eq(#orderOff, 3, "R7. with requestsTab off the bar carries the three pinned tabs")
eq(Win.TabCount(), 3, "R7. TabCount is 3 when off")
local sawRequests = false
for _, t in ipairs(orderOff) do if t == "requests" then sawRequests = true end end
eq(sawRequests, false, "R7. the Requests tab is not in the bar when off")
eq(Win.TabWidth(420), 122, "R7. tab width at the 420 column is unchanged (122) when off")
Win.Show()
local tabsOff = Ww.tabs.requests
check(type(tabsOff) == "table" and tabsOff.button ~= nil, "R7. the Requests tab button is built with the others")
eq(type(tabsOff) == "table" and tabsOff.button:IsShown(), false, "R7. with the toggle off the Requests button is hidden")
eq(Win.TabEnabled("requests"), false, "R7. TabEnabled('requests') is false when off")
eq(Win.SelectTab("requests"), false, "R7. SelectTab refuses the disabled Requests tab")
eq(Win.ActiveTab(), "whispers", "R7. ActiveTab stays whispers when off")
world.character.activeTab = "requests"
eq(Win.ActiveTab(), "whispers", "R7. a saved activeTab = requests falls back to whispers when off")
world.character.activeTab = "whispers"
-- Enable the toggle through the real setting write.
Ww.SetUserSetting("requestsTab", true)
eq(world.account.settings.requestsTab, true, "R7. SetUserSetting writes requestsTab = true")
local orderOn = Win.TabOrder()
eq(#orderOn, 4, "R7. with requestsTab on the bar carries four tabs")
eq(orderOn[4], "requests", "R7. Requests is the fourth tab")
eq(Win.TabCount(), 4, "R7. TabCount is 4 when on")
local widthOn = Win.TabWidth(420, 4)
check(widthOn == math.floor((420 - 2 * M.TAB_PAD_X - M.SEND_RIGHT_INSET - 3 * M.TAB_INNER_GAP) / 4),
  "R7. four-tab width shares the column across four tabs")
Win.Refresh()
eq(tabsOff.button:IsShown(), true, "R7. with the toggle on the Requests button shows")
check(tabsOff.button:GetWidth() == widthOn, "R7. the Requests button takes the four-tab width")
Win.SelectTab("requests")
eq(world.character.activeTab, "requests", "R7. SelectTab('requests') works when enabled")
eq(Win.ActiveTab(), "requests", "R7. ActiveTab reads requests when enabled")

-- Held request through the real ingest, then the Requests tab lists it.
local rtW2 = world.rt
rtW2.alertIncoming = function() return true end
local heldW = Ww.Ingest.Dispatch(rtW2, "CHAT_MSG_WHISPER",
  "hello there", "Stranger", "", "", "", "", "", "", "", "WL1", nil)
check(heldW ~= nil and heldW.request == true, "R7. a stranger whisper is held on the live runtime")
eq(StoreW.Find(rtW2.store, "wow::WOW::stranger"), nil, "R7. no thread is created while held")
eq(Win.TabUnread("requests"), 1, "R7. the Requests tab count is the held request count")
eq(Win.UnreadTotal(), 0, "R7. held requests never count toward the unread badge")
local entries = Win.BuildEntries(rtW2, "")
eq(#entries, 1, "R7. the Requests tab lists the held request")
eq(entries[1].key, "wow::WOW::stranger", "R7. the held request row key")
eq(entries[1].displayName, "Stranger", "R7. the held request row names the sender")
eq(entries[1].preview, "Stranger: hello there", "R7. the held request row previews the line")
world.character.activeTab = "whispers"
eq(#Win.BuildEntries(rtW2, ""), 0, "R7. the held request is NOT in the Whispers rail until accepted")
world.character.activeTab = "requests"

-- R8: selecting a request shows it read-only with Accept / Delete.
Win.Show()
check(Win.Select("wow::WOW::stranger") == true, "R8. a held request is selectable")
eq(Win.ActiveKey(), "wow::WOW::stranger", "R8. the active key is the held request")
eq(Win.ReadOnlyNotice("wow::WOW::stranger"), Win.REQUEST_NOTICE, "R8. a held request is read-only (notice text)")
Win.Refresh()
check(type(Ww.requestAcceptBtn) == "table" and Ww.requestAcceptBtn:IsShown() == true,
  "R8. the Accept button shows while a held request is open")
check(type(Ww.requestDeleteBtn) == "table" and Ww.requestDeleteBtn:IsShown() == true,
  "R8. the Delete button shows while a held request is open")
check(type(Ww.composer) == "table" and Ww.composer:IsShown() == false,
  "R8. the composer is hidden for a held request (read-only)")
check(type(Ww.sendStatusLine) == "table" and Ww.sendStatusLine:GetText() == Win.REQUEST_NOTICE,
  "R8. the footer status line names the request notice")
check(type(Ww.title) == "table" and Ww.title:GetText() == "Stranger",
  "R8. the header names the request sender")
local reqRows = Win.ContextMenuOptions("wow::WOW::stranger")
eq(#reqRows, 2, "R8. the request context menu carries two rows")
eq(reqRows[1] and reqRows[1].value, "accept_request", "R8. row 1 is Accept request")
eq(reqRows[1] and reqRows[1].label, "Accept request", "R8. row 1 label")
eq(reqRows[2] and reqRows[2].value, "delete_request", "R8. row 2 is Delete request")
check(reqRows[2] and reqRows[2].danger == true, "R8. the Delete request row is the danger row")
-- Delete through the menu (no StaticPopup_Show on this host -> direct delete).
eq(Win.ContextMenuSelect({ value = "delete_request" }, "wow::WOW::stranger"), true,
  "R8. Delete request removes the held request")
eq(ModW.FindRequest(rtW2, "wow::WOW::stranger"), nil, "R8. the held request is gone after delete")
eq(StoreW.Find(rtW2.store, "wow::WOW::stranger"), nil, "R8. delete never created a thread")
Win.Refresh()
check(Ww.requestAcceptBtn:IsShown() == false, "R8. the Accept button hides once the request is gone")
check(Ww.composer:IsShown() == true or Win.ActiveKey() == nil, "R8. the composer returns when no request is open")
-- Accept through the real footer button.
Ww.Ingest.Dispatch(rtW2, "CHAT_MSG_WHISPER", "one", "Asker", "", "", "", "", "", "", "", "AL1", nil)
eq(Win.TabUnread("requests"), 1, "R8. the second request is counted on the tab")
eq(Win.Select("wow::WOW::asker"), true, "R8. the second held request is selectable")
Win.Refresh()
check(Ww.requestAcceptBtn:IsShown() == true, "R8. Accept shows for the second request")
local acceptClick = Ww.requestAcceptBtn:GetScript("OnClick")
check(type(acceptClick) == "function", "R8. the Accept button carries its click handler")
if type(acceptClick) == "function" then acceptClick(Ww.requestAcceptBtn) end
eq(ModW.FindRequest(rtW2, "wow::WOW::asker"), nil, "R8. the Accept button accepts the request")
local askerThread = StoreW.Find(rtW2.store, "wow::WOW::asker")
check(askerThread ~= nil and #askerThread.messages == 1, "R8. accept through the window created the thread")
eq(world.character.activeTab, "whispers", "R8. accept through the window switches to the Whispers tab")
eq(Win.TabUnread("requests"), 0, "R8. the Requests tab count drops back to zero")

-- B4: the Window's blocked-thread notice (and its composer hiding).
ModW.BlockContact(rtW2, { channel = "WOW", displayName = "Asker" }, "day")
Win.Select("wow::WOW::asker")
eq(Win.ReadOnlyNotice("wow::WOW::asker"), Win.BLOCKED_NOTICE, "B4. a blocked contact's thread is read-only (notice text)")
Win.Refresh()
check(Ww.composer:IsShown() == false, "B4. the composer is hidden on a blocked thread")
check(Ww.requestAcceptBtn:IsShown() == false, "B4. the Accept button is not shown for a blocked thread")
ModW.UnblockContact(rtW2, { channel = "WOW", displayName = "Asker" })
eq(Win.ReadOnlyNotice("wow::WOW::asker"), nil, "B4. unblocking clears the read-only notice")
Win.Refresh()
check(Ww.composer:IsShown() == true, "B4. the composer returns after unblocking")

print(("-- whispers_moderation_spec: %d checks, %d failed"):format(checks, failed))
io.stdout:flush()
if failed > 0 then
  os.exit(1)
end
