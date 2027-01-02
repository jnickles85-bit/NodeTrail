-- whispers_ingest_spec.lua — Whispers ingest (spec §10, §17, amendments
-- A1 / A2 / A3 / A6 / A7).
--
-- Pins:
--   G1  the registered event set is the 9 live whisper events + the 2
--       lifecycle events, and NEVER CHAT_MSG_ADDON / BN_CHAT_MSG_ADDON (A3);
--   G2  the payload mapping for every live event (arg 11 lineID, arg 12 guid,
--       arg 13 bnetAccountID on Battle.net events; CAN_LOCAL_WHISPER_TARGET_
--       RESPONSE guid+status; CHAT_MSG_SYSTEM text only);
--   G3  a secret value becomes nil (never string-operated), and a line whose
--       text is secret is the only thing dropped;
--   G4  AFK / DND and BN_PLAYER_OFFLINE set activeStatus only — no message,
--       no unread; a status for a conversation we do not hold creates nothing;
--   G5  A1 — an unkeyable whisper still lands (quarantine::unknown), and an
--       ambiguous sender lands in quarantine::<name> with needsResolution and
--       migrates onto the real thread once it resolves;
--   G6  A7 — a self-whisper echo pair (same lineID) stores ONE line;
--   G7  CAN_LOCAL_WHISPER_TARGET_RESPONSE fills availabilityByGUID and the
--       300s whisper-proof outranks "Offline";
--   G8  CHAT_MSG_SYSTEM matching ERR_CHAT_PLAYER_NOT_FOUND_S consumes the
--       pending WOW send and records ONE failed record with the WHOLE text
--       (multi-part: the rest of the wire is dropped) and marks offline;
--   G9  the echo path records a matching line once (pending stamp: wireId,
--       replyTo, part fields) and an unmatched echo still records;
--   G10 failsafe: 3 CONSECUTIVE handler errors set rt.filtersDisabled, call
--       Filters.Sync (unregistering), print once — and the store keeps
--       recording afterwards.
--
-- Run from the repo root:  lua5.1 tests/whispers_ingest_spec.lua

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
local Ingest = W.Ingest
local Filters = W.Filters

local function whisperArgs(text, name, lineID, guid)
  return text, name, "Common", nil, nil, nil, 0, 0, "", 0, lineID, guid
end

local function bnArgs(text, name, lineID, guid, bnetAccountID)
  return text, name, "Common", nil, nil, nil, 0, 0, "", 0, lineID, guid, bnetAccountID
end

-- ── G1: the event set ───────────────────────────────────────────────────────
local expected = {
  "CHAT_MSG_WHISPER", "CHAT_MSG_WHISPER_INFORM", "CHAT_MSG_AFK", "CHAT_MSG_DND",
  "CAN_LOCAL_WHISPER_TARGET_RESPONSE", "CHAT_MSG_BN_WHISPER",
  "CHAT_MSG_BN_WHISPER_INFORM", "CHAT_MSG_BN_WHISPER_PLAYER_OFFLINE",
  "CHAT_MSG_SYSTEM", "PLAYER_ENTERING_WORLD", "PLAYER_LOGOUT",
  -- Card 4: group + channel capture.
  "CHAT_MSG_GUILD", "CHAT_MSG_OFFICER", "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER",
  "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER", "CHAT_MSG_RAID_WARNING",
  "CHAT_MSG_INSTANCE_CHAT", "CHAT_MSG_INSTANCE_CHAT_LEADER",
  "CHAT_MSG_CHANNEL", "CHAT_MSG_CHANNEL_NOTICE", "CHAT_MSG_CHANNEL_NOTICE_USER",
  "CHANNEL_UI_UPDATE", "CHANNEL_COUNT_UPDATED",
  -- M-04a: friend-list change events invalidate the cached guid -> accountInfo map.
  "BN_FRIEND_INFO_CHANGED", "BN_FRIEND_ACCOUNT_ONLINE",
}
local registeredSet = {}
for _, eventName in ipairs(Ingest.EVENTS) do
  registeredSet[eventName] = true
end
for _, eventName in ipairs(expected) do
  check(registeredSet[eventName] == true, "Ingest.EVENTS contains " .. eventName)
end
local eventCount = 0
for _ in pairs(registeredSet) do
  eventCount = eventCount + 1
end
check(eventCount == #expected, "no event beyond the 27 is registered (got " .. eventCount .. ")")
check(registeredSet["CHAT_MSG_ADDON"] == nil, "A3: CHAT_MSG_ADDON is not registered in P1")
check(registeredSet["BN_CHAT_MSG_ADDON"] == nil, "A3: BN_CHAT_MSG_ADDON is not registered in P1")

-- The frame route registers exactly those events on the client frame.
local createdFrame
_G.CreateFrame = function()
  createdFrame = { events = {}, scripts = {} }
  function createdFrame.RegisterEvent(self, ev) self.events[ev] = true end
  function createdFrame.SetScript(self, name, fn) self.scripts[name] = fn end
  return createdFrame
end
local rtFrame = H.NewRuntime(W)
local frame = Ingest.CreateEventFrame(rtFrame)
check(frame ~= nil and frame == createdFrame, "CreateEventFrame built the event frame")
local frameEvents = 0
for eventName in pairs(createdFrame.events) do
  frameEvents = frameEvents + 1
  check(registeredSet[eventName] == true, "the frame registered only ingest events, got " .. tostring(eventName))
end
check(frameEvents == #expected, "the frame registered all 27 events (got " .. frameEvents .. ")")
check(type(createdFrame.scripts.OnEvent) == "function", "the frame carries an OnEvent script")
_G.CreateFrame = nil

-- Unknown-event tolerance: a RegisterEvent that throws "unknown event" is
-- skipped; any other error re-raises.
local tolerant = {
  RegisterEvent = function()
    error("Attempt to register unknown event \"NOPE\"")
  end,
}
check(Ingest.RegisterEvent(tolerant, "NOPE") == false, "an unknown-event error is skipped silently")
local strict = {
  RegisterEvent = function()
    error("something else broke")
  end,
}
local okStrict, errStrict = pcall(Ingest.RegisterEvent, strict, "CHAT_MSG_WHISPER")
check(okStrict == false and tostring(errStrict):find("something else", 1, true) ~= nil,
  "any other registration error is re-raised")

-- ── G2: payload mapping ─────────────────────────────────────────────────────
local rt = H.NewRuntime(W)
rt.playerInfoByGUID = function(guid)
  if guid == "Player-1-2" then
    return "Mage", "MAGE", "Human", "Human"
  end
  return nil
end
rt.bnetApi = {
  GetAccountInfoByID = function(id)
    if id == 14 then
      return { bnetAccountID = 14, battleTag = "Bob#1234", isOnline = true, gameAccountInfo = { characterName = "Bobby", realmName = "Realm", playerGuid = "Player-1-2" } }
    end
    return nil
  end,
}

local payload = Ingest.BuildPayload(rt, "CHAT_MSG_WHISPER", whisperArgs("hello", "Bob-Realm", 42, "Player-1-2"))
check(payload.text == "hello", "CHAT_MSG_WHISPER payload text")
check(payload.playerName == "Bob-Realm", "CHAT_MSG_WHISPER payload playerName")
check(payload.lineID == 42, "CHAT_MSG_WHISPER payload lineID is arg 11")
check(payload.guid == "Player-1-2", "CHAT_MSG_WHISPER payload guid is arg 12")
check(payload.playerInfo ~= nil and payload.playerInfo.classTag == "MAGE", "playerInfo resolved through GetPlayerInfoByGUID")

payload = Ingest.BuildPayload(rt, "CHAT_MSG_WHISPER_INFORM", whisperArgs("my line", "Bob", 43, "Player-1-2"))
check(payload.text == "my line" and payload.playerName == "Bob" and payload.lineID == 43 and payload.guid == "Player-1-2",
  "CHAT_MSG_WHISPER_INFORM payload maps the same fields")

payload = Ingest.BuildPayload(rt, "CHAT_MSG_AFK", whisperArgs("afk msg", "Bob", 44, "Player-1-2"))
check(payload.text == "afk msg" and payload.playerName == "Bob" and payload.lineID == 44 and payload.guid == "Player-1-2",
  "CHAT_MSG_AFK payload maps text/playerName/lineID/guid")
payload = Ingest.BuildPayload(rt, "CHAT_MSG_DND", whisperArgs("dnd msg", "Bob", 45, "Player-1-2"))
check(payload.text == "dnd msg" and payload.playerName == "Bob", "CHAT_MSG_DND payload maps the same fields")

payload = Ingest.BuildPayload(rt, "CHAT_MSG_BN_WHISPER", bnArgs("bn hello", "Bob-Realm", 46, "Player-1-2", 14))
check(payload.channel == "BN", "CHAT_MSG_BN_WHISPER payload channel BN")
check(payload.bnetAccountID == 14, "CHAT_MSG_BN_WHISPER payload bnetAccountID is arg 13")
check(payload.accountInfo ~= nil and payload.accountInfo.battleTag == "Bob#1234", "accountInfo resolved via Transport.ResolveAccountInfo")
check(payload.playerInfo ~= nil and payload.playerInfo.raceTag == "Human", "playerInfo resolved from the resolved playerGuid")
payload = Ingest.BuildPayload(rt, "CHAT_MSG_BN_WHISPER_INFORM", bnArgs("bn out", "Bob-Realm", 47, "Player-1-2", 14))
check(payload.text == "bn out" and payload.channel == "BN" and payload.bnetAccountID == 14,
  "CHAT_MSG_BN_WHISPER_INFORM maps the same fields")
payload = Ingest.BuildPayload(rt, "CHAT_MSG_BN_WHISPER_PLAYER_OFFLINE", bnArgs("offline", "Bob-Realm", 48, "Player-1-2", 14))
check(payload.channel == "BN" and payload.bnetAccountID == 14, "BN_PLAYER_OFFLINE maps channel + account id")

payload = Ingest.BuildPayload(rt, "CAN_LOCAL_WHISPER_TARGET_RESPONSE", "Player-1-2", 2)
check(payload.guid == "Player-1-2", "CAN_LOCAL_WHISPER_TARGET_RESPONSE maps guid")
check(payload.status == "Offline", "a numeric status code normalizes through the availability table")
payload = Ingest.BuildPayload(rt, "CAN_LOCAL_WHISPER_TARGET_RESPONSE", "Player-1-2", "CanWhisper")
check(payload.status == "CanWhisper", "a string status passes through")

payload = Ingest.BuildPayload(rt, "CHAT_MSG_SYSTEM", "No player named 'Ghost' is currently playing.")
check(payload.text == "No player named 'Ghost' is currently playing." and payload.playerName == nil and payload.lineID == nil,
  "CHAT_MSG_SYSTEM maps text only")

-- ── G3: secret values become nil ────────────────────────────────────────────
local realSecret = _G.issecretvalue
_G.issecretvalue = function(v)
  return type(v) == "string" and v == "SECRET"
end
payload = Ingest.BuildPayload(rt, "CHAT_MSG_WHISPER", whisperArgs("visible", "SECRET", "SECRET", "Player-1-2"))
check(payload.text == "visible", "a plain value survives the secret screen")
check(payload.playerName == nil, "a secret playerName becomes nil")
check(payload.lineID == nil, "a secret lineID becomes nil")
payload = Ingest.BuildPayload(rt, "CHAT_MSG_BN_WHISPER", bnArgs("visible", "Bob", 50, "SECRET", "SECRET"))
check(payload.bnetAccountID == nil, "a secret bnetAccountID becomes nil")
check(payload.guid == nil, "a secret guid becomes nil")

-- A secret text leaves nothing to store: the one line that is dropped.
local secretRT = H.NewRuntime(W)
local storedSecret, infoSecret = Ingest.HandlePayload(secretRT, "CHAT_MSG_WHISPER", { text = "SECRET", playerName = "Bob", lineID = 1, guid = "Player-1-2" })
check(storedSecret == nil and infoSecret == nil, "a line whose text is secret is dropped (no text at all)")
check(Store.Find(secretRT.store, "wow::WOW::bob") == nil, "nothing was stored for a textless line")

-- A secret playerName with visible text: the line still lands (A1) — the
-- canonical name is empty => quarantine::unknown.
local storedUnkeyable, infoUnkeyable = Ingest.HandlePayload(secretRT, "CHAT_MSG_WHISPER", { text = "still here", playerName = "SECRET", lineID = 2, guid = "Player-1-2" })
check(storedUnkeyable ~= nil, "A1: a secret (unkeyable) sender name still lands")
check(infoUnkeyable ~= nil and infoUnkeyable.conversationKey == "quarantine::unknown",
  "A1: an unkeyable name files under quarantine::unknown, got " .. tostring(infoUnkeyable and infoUnkeyable.conversationKey))
check(storedUnkeyable.messages[1].text == "still here", "the quarantined line keeps its text")
check(storedUnkeyable.needsResolution == true, "the quarantine thread carries needsResolution")
_G.issecretvalue = realSecret

-- ── G4: AFK / DND / offline set status only ─────────────────────────────────
local rtStatus = H.NewRuntime(W)
Ingest.Dispatch(rtStatus, "CHAT_MSG_WHISPER", whisperArgs("hi", "Bob", 10, "Player-1-2"))
local statusKey = "wow::WOW::bob"
local statusConv = Store.Find(rtStatus.store, statusKey)
check(statusConv ~= nil and #statusConv.messages == 1 and statusConv.unreadCount == 1,
  "the incoming whisper landed with one unread")
Ingest.Dispatch(rtStatus, "CHAT_MSG_AFK", whisperArgs("brb", "Bob", 11, "Player-1-2"))
check(statusConv.activeStatus ~= nil and statusConv.activeStatus.eventName == "CHAT_MSG_AFK",
  "CHAT_MSG_AFK attaches a status")
check(#statusConv.messages == 1, "AFK adds no message")
check(statusConv.unreadCount == 1, "AFK does not move unread")
Ingest.Dispatch(rtStatus, "CHAT_MSG_DND", whisperArgs("busy", "Bob", 12, "Player-1-2"))
check(statusConv.activeStatus ~= nil and statusConv.activeStatus.eventName == "CHAT_MSG_DND",
  "CHAT_MSG_DND replaces the status")
check(#statusConv.messages == 1 and statusConv.unreadCount == 1, "DND adds no message and no unread")

-- A status for a name we hold no conversation with creates nothing.
Ingest.Dispatch(rtStatus, "CHAT_MSG_AFK", whisperArgs("afk", "Stranger", 13, "Player-1-9"))
check(Store.Find(rtStatus.store, "wow::WOW::stranger") == nil,
  "AFK for an unknown name creates no conversation")

-- A newer incoming user line clears the status (Store §8.3, through ingest).
Ingest.Dispatch(rtStatus, "CHAT_MSG_WHISPER", whisperArgs("back?", "Bob", 14, "Player-1-2"))
check(statusConv.activeStatus == nil, "a newer incoming whisper cleared the AFK/DND status")

-- BN_PLAYER_OFFLINE: status only, no message, no unread.
local rtOff = H.NewRuntime(W)
rtOff.bnetApi = {
  GetAccountInfoByID = function(id)
    if id == 14 then
      return { bnetAccountID = 14, battleTag = "Bob#1234", isOnline = true }
    end
    return nil
  end,
}
Ingest.Dispatch(rtOff, "CHAT_MSG_BN_WHISPER", bnArgs("yo", "Bobby", 20, "Player-1-2", 14))
local bnConv = Store.Find(rtOff.store, "bnet::BN::bob#1234")
check(bnConv ~= nil and #bnConv.messages == 1, "the BN whisper landed")
Ingest.Dispatch(rtOff, "CHAT_MSG_BN_WHISPER_PLAYER_OFFLINE", bnArgs("offline", "Bobby", 21, "Player-1-2", 14))
check(bnConv.activeStatus ~= nil and bnConv.activeStatus.offline == true, "BN_PLAYER_OFFLINE sets the offline status")
check(#bnConv.messages == 1 and bnConv.unreadCount == 1, "BN_PLAYER_OFFLINE adds no message and no unread")

-- ── G5: A1 — ambiguous sender lands in quarantine, then migrates ────────────
local rtAmbig = H.NewRuntime(W)
rtAmbig.store.conversations["wow::WOW::bob-elwynn"] = Store.NewRecord.New("wow::WOW::bob-elwynn", { channel = "WOW", displayName = "Bob-Elwynn" })
rtAmbig.store.conversations["wow::WOW::bob-stormwind"] = Store.NewRecord.New("wow::WOW::bob-stormwind", { channel = "WOW", displayName = "Bob-Stormwind" })
local ambConv, ambInfo = Ingest.HandlePayload(rtAmbig, "CHAT_MSG_WHISPER", { text = "who am i", playerName = "Bob", lineID = 30, guid = "Player-1-2" })
check(ambInfo ~= nil and ambInfo.conversationKey == "quarantine::bob",
  "A1: an ambiguous sender files under quarantine::bob, got " .. tostring(ambInfo and ambInfo.conversationKey))
check(ambInfo ~= nil and ambInfo.quarantined == true and ambInfo.needsResolution == true, "A1: the outcome is flagged quarantined")
check(ambConv ~= nil and ambConv.needsResolution == true, "A1: the quarantine thread carries needsResolution")
check(#ambConv.messages == 1 and ambConv.messages[1].text == "who am i", "A1: the line DISPLAYS in the quarantine thread")
check(rtAmbig.store.conversations["wow::WOW::bob"] == nil, "the ambiguous line did not guess a real thread")

-- A later qualified whisper resolves to the real thread: the quarantine lines
-- move over rather than staying orphaned.
local resConv, resInfo = Ingest.HandlePayload(rtAmbig, "CHAT_MSG_WHISPER", { text = "it's me, Elwynn", playerName = "Bob-Elwynn", lineID = 31, guid = "Player-1-2" })
check(resInfo.conversationKey == "wow::WOW::bob-elwynn", "the qualified whisper keys the real thread")
local elwynn = Store.Find(rtAmbig.store, "wow::WOW::bob-elwynn")
check(#elwynn.messages == 2, "A1: the quarantined line migrated onto the real thread")
check(elwynn.messages[1].text == "who am i" and elwynn.messages[2].text == "it's me, Elwynn",
  "the migrated line sits before the new one in time order")
check(Store.Find(rtAmbig.store, "quarantine::bob") == nil, "the quarantine thread was retired")

-- ── G6: A7 — self-whisper echo pair stores ONE line ────────────────────────
local rtSelf = H.NewRuntime(W)
Ingest.Dispatch(rtSelf, "CHAT_MSG_WHISPER", whisperArgs("to myself", "Tester", 60, "Player-1-1"))
Ingest.Dispatch(rtSelf, "CHAT_MSG_WHISPER_INFORM", whisperArgs("to myself", "Tester", 60, "Player-1-1"))
local selfConv = Store.Find(rtSelf.store, "wow::WOW::tester")
check(selfConv ~= nil and #selfConv.messages == 1,
  "A7: the self-whisper echo pair (same lineID) stored ONE line, got " .. tostring(selfConv and #selfConv.messages))

-- ── G7: availability — whisper proof outranks Offline for 300s ──────────────
local rtAvail, availClock = H.NewRuntime(W)
Ingest.Dispatch(rtAvail, "CHAT_MSG_WHISPER", whisperArgs("hi", "Bob", 70, "Player-1-2"))
local avail = rtAvail.availabilityByGUID["Player-1-2"]
check(avail ~= nil and avail.confirmedByWhisper == true, "a whisper proves the target reachable")
Ingest.Dispatch(rtAvail, "CAN_LOCAL_WHISPER_TARGET_RESPONSE", "Player-1-2", "Offline")
avail = rtAvail.availabilityByGUID["Player-1-2"]
check(avail ~= nil and avail.canWhisper == true, "the whisper proof outranks a fresh 'Offline' within 300s")
availClock.now = availClock.now + 301
Ingest.Dispatch(rtAvail, "CAN_LOCAL_WHISPER_TARGET_RESPONSE", "Player-1-2", "Offline")
avail = rtAvail.availabilityByGUID["Player-1-2"]
check(avail ~= nil and avail.status == "Offline" and avail.canWhisper == false,
  "after 300s the availability check's Offline wins")
Ingest.Dispatch(rtAvail, "CAN_LOCAL_WHISPER_TARGET_RESPONSE", "Player-1-3", "CanWhisper")
check(rtAvail.availabilityByGUID["Player-1-3"] ~= nil and rtAvail.availabilityByGUID["Player-1-3"].canWhisper == true,
  "CAN_LOCAL_WHISPER_TARGET_RESPONSE fills availabilityByGUID")

-- ── G8: failed whisper via CHAT_MSG_SYSTEM ──────────────────────────────────
local realTemplate = _G.ERR_CHAT_PLAYER_NOT_FOUND_S
_G.ERR_CHAT_PLAYER_NOT_FOUND_S = "No player named '%s' is currently playing."
local rtFail = H.NewRuntime(W)
local failApi = { calls = {} }
rtFail.chatApi = { SendChatMessage = function(text, chatType, language, target) failApi.calls[#failApi.calls + 1] = text end }
local ghostKey = "wow::WOW::ghost"
Store.EnsureConversation(rtFail.store, ghostKey, { channel = "WOW", displayName = "Ghost" })
-- a two-part long whisper to Ghost
local longText = "first part " .. string.rep("x", 250) .. " second part " .. string.rep("y", 60)
local okSend = W.Send.Handle(rtFail, { conversationKey = ghostKey, channel = "WOW", target = "Ghost", displayName = "Ghost", guid = "Player-1-9", text = longText })
check(okSend == true, "the long whisper to Ghost left the gateway")
check(#failApi.calls >= 2, "it went out in parts")
check(W.Pending.Count(rtFail) == #failApi.calls, "one pending entry per part")
local failedConv, failedInfo = Ingest.Dispatch(rtFail, "CHAT_MSG_SYSTEM", "No player named 'Ghost' is currently playing.")
check(failedInfo ~= nil and failedInfo.delivery == "failed", "the system line was recognised as our failed send")
check(W.Pending.Count(rtFail) == 0, "the pending entries (the whole wire) were consumed")
local ghost = Store.Find(rtFail.store, ghostKey)
check(ghost ~= nil and #ghost.messages == 1, "ONE failed record for the whole multi-part message")
local ghostRec = ghost.messages[1]
check(ghostRec.delivery == "failed", "the record carries delivery=failed")
check(ghostRec.blockedReason == "Player not found", "the record names the reason 'Player not found'")
check(ghostRec.text == longText, "the failed record holds the WHOLE text")
check(rtFail.availabilityByGUID["Player-1-9"] ~= nil and rtFail.availabilityByGUID["Player-1-9"].status == "Offline",
  "the GUID was marked offline")

-- An unrelated CHAT_MSG_SYSTEM line is ignored.
local before = #ghost.messages
Ingest.Dispatch(rtFail, "CHAT_MSG_SYSTEM", "You are now away.")
check(#Store.Find(rtFail.store, ghostKey).messages == before, "an unrelated system line records nothing")
_G.ERR_CHAT_PLAYER_NOT_FOUND_S = realTemplate

-- ── G9: echo path ───────────────────────────────────────────────────────────
local rtEcho = H.NewRuntime(W)
local echoKey = "wow::WOW::bob"
rtEcho.chatApi = { SendChatMessage = function() end }
W.Send.Handle(rtEcho, { conversationKey = echoKey, channel = "WOW", target = "Bob", displayName = "Bob", guid = "Player-1-2", text = "outgoing one", replyTo = "r-1" })
local echoConv, echoInfo = Ingest.Dispatch(rtEcho, "CHAT_MSG_WHISPER_INFORM", whisperArgs("outgoing one", "Bob", 80, "Player-1-2"))
check(echoInfo.outgoingFromPendingSend == true, "the echo paired with the pending send")
check(#echoConv.messages == 1, "the echo stored the outgoing line")
check(echoConv.messages[1].replyTo == "r-1", "the pending entry's replyTo was stamped on the line")
check(echoConv.messages[1].wireId ~= nil, "the pending entry's wireId was stamped on the line")
check(echoConv.unreadCount == 0, "our own echo lands read")
local _, echoInfo2 = Ingest.Dispatch(rtEcho, "CHAT_MSG_WHISPER_INFORM", whisperArgs("from another client", "Bob", 81, "Player-1-2"))
check(echoInfo2.outgoingFromPendingSend == false, "an unmatched echo consumes nothing")
check(#Store.Find(rtEcho.store, echoKey).messages == 2, "an unmatched echo still records")

-- ── G10: failsafe — 3 consecutive errors, store keeps recording ─────────────
local rtSafe = H.NewRuntime(W, { settings = { hideFromDefaultChat = true } })
local filterCalls = { add = {}, remove = {} }
_G.ChatFrame_AddMessageEventFilter = function(eventName, fn)
  filterCalls.add[#filterCalls.add + 1] = { eventName = eventName, fn = fn }
end
_G.ChatFrame_RemoveMessageEventFilter = function(eventName, fn)
  filterCalls.remove[#filterCalls.remove + 1] = { eventName = eventName, fn = fn }
end
Filters.Sync(rtSafe)
check(Filters.AreRegistered() == true, "hiding is on: the chat filters are registered before the errors")
local printedBefore = #pkg.printed
rtSafe.alertIncoming = function()
  error("ingest blew up")
end
local okDispatched = pcall(Ingest.Dispatch, rtSafe, "CHAT_MSG_WHISPER", whisperArgs("one", "Bob", 90, "Player-1-2"))
check(okDispatched == true, "a handler error never escapes Dispatch")
check(rtSafe.filtersDisabled ~= true, "one error does not disable hiding")
Ingest.Dispatch(rtSafe, "CHAT_MSG_WHISPER", whisperArgs("two", "Bob", 91, "Player-1-2"))
check(rtSafe.filtersDisabled ~= true, "two consecutive errors do not disable hiding")
Ingest.Dispatch(rtSafe, "CHAT_MSG_WHISPER", whisperArgs("three", "Bob", 92, "Player-1-2"))
check(rtSafe.filtersDisabled == true, "the third consecutive error sets rt.filtersDisabled for the session")
check(Filters.AreRegistered() == false, "the failsafe unregistered the chat filters")
check(#pkg.printed == printedBefore + 1, "the failsafe printed exactly once")
local afterTrip = true
for _, msg in ipairs(pkg.printed) do
  if msg:find("no longer hidden from the default chat", 1, true) then
    afterTrip = afterTrip and true
  end
end
check(afterTrip, "the failsafe message says whispers are shown again until /reload")

-- The store keeps recording after the failsafe tripped.
rtSafe.alertIncoming = nil
local afterConv = Ingest.HandlePayload(rtSafe, "CHAT_MSG_WHISPER", { text = "still stores", playerName = "Bob", lineID = 93, guid = "Player-1-2" })
check(afterConv ~= nil, "the store keeps recording after the failsafe trips")

check(Store.Find(rtSafe.store, "wow::WOW::bob") ~= nil, "the post-failsafe line is in the store")
check(Filters.AreRegistered() == false, "hiding stays off after the failsafe")

-- ── G10b: friend events do not reset the error count (#486 note 8) ─────────
-- BN_FRIEND_* events are no-op successes (guid-map invalidation only).
-- Counting one as a recovery let routine friend traffic defeat the
-- 3-consecutive-errors failsafe: error, error, friend online, error
-- never tripped.
local rtFriend = H.NewRuntime(W, { settings = { hideFromDefaultChat = true } })
Filters.Sync(rtFriend)
rtFriend.alertIncoming = function()
  error("ingest blew up")
end
Ingest.Dispatch(rtFriend, "CHAT_MSG_WHISPER", whisperArgs("one", "Bob", 90, "Player-1-2"))
Ingest.Dispatch(rtFriend, "CHAT_MSG_WHISPER", whisperArgs("two", "Bob", 91, "Player-1-2"))
check(rtFriend.filtersDisabled ~= true, "G10b: two errors, failsafe not yet tripped")
Ingest.Dispatch(rtFriend, "BN_FRIEND_ACCOUNT_ONLINE")
check(rtFriend.filtersDisabled ~= true, "G10b: the friend event itself trips nothing")
Ingest.Dispatch(rtFriend, "CHAT_MSG_WHISPER", whisperArgs("three", "Bob", 92, "Player-1-2"))
check(rtFriend.filtersDisabled == true, "G10b: the third error trips the failsafe despite the friend event in between")
rtFriend.alertIncoming = nil

-- Consecutive: a success resets the count (2 errors + success + 2 errors = no trip).
local rtReset = H.NewRuntime(W, { settings = { hideFromDefaultChat = true } })
Filters.Sync(rtReset)
rtReset.alertIncoming = function() error("boom") end
Ingest.Dispatch(rtReset, "CHAT_MSG_WHISPER", whisperArgs("e1", "Bob", 100, "Player-1-2"))
Ingest.Dispatch(rtReset, "CHAT_MSG_WHISPER", whisperArgs("e2", "Bob", 101, "Player-1-2"))
rtReset.alertIncoming = nil
Ingest.Dispatch(rtReset, "CHAT_MSG_WHISPER", whisperArgs("ok", "Bob", 102, "Player-1-2"))
rtReset.alertIncoming = function() error("boom") end
Ingest.Dispatch(rtReset, "CHAT_MSG_WHISPER", whisperArgs("e3", "Bob", 103, "Player-1-2"))
Ingest.Dispatch(rtReset, "CHAT_MSG_WHISPER", whisperArgs("e4", "Bob", 104, "Player-1-2"))
check(rtReset.filtersDisabled ~= true, "a success in between resets the consecutive error count")
_G.ChatFrame_AddMessageEventFilter = nil
_G.ChatFrame_RemoveMessageEventFilter = nil
Filters.Unregister()

-- ── G11: F1 — the active selection follows a migrating thread ───────────────
-- (Ruth's #439 audit F1.) The wrapper must re-point the active selection at
-- the surviving key; Store.MigrateConversation retires the old record through
-- onConversationRemoved, which clears the active key first.
local rtActive = H.NewRuntime(W)
rtActive.store.conversations["wow::WOW::bob-elwynn"] = Store.NewRecord.New("wow::WOW::bob-elwynn", { channel = "WOW", displayName = "Bob-Elwynn" })
rtActive.store.conversations["wow::WOW::bob-stormwind"] = Store.NewRecord.New("wow::WOW::bob-stormwind", { channel = "WOW", displayName = "Bob-Stormwind" })
local qConvF1, qInfoF1 = Ingest.HandlePayload(rtActive, "CHAT_MSG_WHISPER", { text = "who am i", playerName = "Bob", lineID = 130, guid = "Player-1-2" })
check(qInfoF1 ~= nil and qInfoF1.conversationKey == "quarantine::bob" and qConvF1 ~= nil,
  "F1 setup: the ambiguous sender lands in quarantine::bob")
rtActive.characterState.activeConversationKey = "quarantine::bob"
local _, resInfoF1 = Ingest.HandlePayload(rtActive, "CHAT_MSG_WHISPER", { text = "it's me, Elwynn", playerName = "Bob-Elwynn", lineID = 131, guid = "Player-1-2" })
check(resInfoF1 ~= nil and resInfoF1.conversationKey == "wow::WOW::bob-elwynn",
  "F1 setup: the qualified whisper resolves to the real thread")
local elwynnF1 = Store.Find(rtActive.store, "wow::WOW::bob-elwynn")
check(elwynnF1 ~= nil and #elwynnF1.messages == 2, "F1: both lines sit on the surviving thread after migration")
check(Store.Find(rtActive.store, "quarantine::bob") == nil, "F1: the quarantine record was retired")
check(rtActive.characterState.activeConversationKey == "wow::WOW::bob-elwynn",
  "F1: the active selection follows the migration onto the surviving key, got "
    .. tostring(rtActive.characterState.activeConversationKey))

-- A migration while a DIFFERENT conversation is active leaves that selection
-- alone.
local rtOther = H.NewRuntime(W)
rtOther.store.conversations["wow::WOW::bob-elwynn"] = Store.NewRecord.New("wow::WOW::bob-elwynn", { channel = "WOW", displayName = "Bob-Elwynn" })
rtOther.store.conversations["wow::WOW::bob-stormwind"] = Store.NewRecord.New("wow::WOW::bob-stormwind", { channel = "WOW", displayName = "Bob-Stormwind" })
rtOther.store.conversations["wow::WOW::alice"] = Store.NewRecord.New("wow::WOW::alice", { channel = "WOW", displayName = "Alice" })
Ingest.HandlePayload(rtOther, "CHAT_MSG_WHISPER", { text = "who am i", playerName = "Bob", lineID = 132, guid = "Player-1-2" })
rtOther.characterState.activeConversationKey = "wow::WOW::alice"
local _, resInfoOther = Ingest.HandlePayload(rtOther, "CHAT_MSG_WHISPER", { text = "it's me, Elwynn", playerName = "Bob-Elwynn", lineID = 133, guid = "Player-1-2" })
check(resInfoOther ~= nil and resInfoOther.conversationKey == "wow::WOW::bob-elwynn", "F1: the other-active migration ran")
check(Store.Find(rtOther.store, "wow::WOW::bob-elwynn") ~= nil and #Store.Find(rtOther.store, "wow::WOW::bob-elwynn").messages == 2,
  "F1: the quarantine lines moved while a different conversation was active")
check(rtOther.characterState.activeConversationKey == "wow::WOW::alice",
  "F1: a migration leaves a different active selection alone, got " .. tostring(rtOther.characterState.activeConversationKey))

-- ── G11 (Item 3, Dec 28 2026): the sender's class is captured on ingest and
-- persisted on the conversation record ─────────────────────────────────────
-- The rail's class icon (Window.lua W32) reads the class off the conversation
-- record, so the DATA PATH has to hold end to end: a WOW whisper's GUID is
-- resolved through GetPlayerInfoByGUID (Transport.ResolvePlayerInfo), carried
-- on the contact and the line, and stored on the conversation — the account's
-- own SavedVariables table. A thread that has no class yet is BACKFILLED by
-- the next whisper; a Battle.net thread with no class known keeps nil (no
-- guessed class). Green on f9e5686: the path already held, these are the pins.
do
  local classByGuid = {
    ["Player-1-2"] = { "Mage", "MAGE", "Human", "Human" },
  }
  local function classInfo(guid)
    local row = classByGuid[guid]
    if row then return row[1], row[2], row[3], row[4] end
    return nil
  end
  local function whisperArgs(text, name, lineID, guid)
    return text, name, "Common", nil, nil, nil, 0, 0, "", 0, lineID, guid
  end

  -- 1. A fresh character whisper: class captured + stored on the record, and
  -- the very same record is the SavedVariables one (account.conversations).
  local rtClass = H.NewRuntime(W, { playerInfoByGUID = classInfo })
  local builtClass = Ingest.BuildPayload(rtClass, "CHAT_MSG_WHISPER", whisperArgs("hey", "Bob-Realm", 201, "Player-1-2"))
  check(builtClass ~= nil and builtClass.playerInfo ~= nil and builtClass.playerInfo.classTag == "MAGE",
    "G11: the payload carries the class GetPlayerInfoByGUID answered")
  local storedClass, metaClass = Ingest.HandlePayload(rtClass, "CHAT_MSG_WHISPER", builtClass)
  check(storedClass ~= nil and metaClass ~= nil and metaClass.conversationKey == "wow::WOW::bob-realm",
    "G11: the whisper landed in the character's thread")
  local record = Store.Find(rtClass.store, "wow::WOW::bob-realm")
  check(record ~= nil and record.classTag == "MAGE" and record.className == "Mage",
    "G11: the conversation record carries the sender's class (got "
      .. tostring(record and record.classTag) .. " / " .. tostring(record and record.className) .. ")")
  local saved = rtClass.accountState.conversations["wow::WOW::bob-realm"]
  check(saved ~= nil and saved == record and saved.classTag == "MAGE",
    "G11: the class is on the SavedVariables record (account.conversations), not session-only")
  -- The line itself need not repeat it (compaction drops what the record holds).
  check(record.messages[1] ~= nil and record.messages[1].direction == "in",
    "G11: precondition — the incoming line is stored")

  -- 2. Backfill: a saved thread from before classes were kept has no classTag;
  -- the next fresh whisper fills it in (and persists it).
  local rtBack = H.NewRuntime(W, { playerInfoByGUID = classInfo })
  local legacy = Store.NewRecord.New("wow::WOW::bob", { channel = "WOW", displayName = "Bob" })
  legacy.messages = { { id = "1", direction = "in", kind = "user", text = "old line", sentAt = 900000, channel = "WOW" } }
  rtBack.accountState.conversations["wow::WOW::bob"] = legacy
  rtBack.store.conversations["wow::WOW::bob"] = legacy
  check(legacy.classTag == nil and legacy.className == nil,
    "G11: precondition — the saved record has no class")
  Ingest.HandlePayload(rtBack, "CHAT_MSG_WHISPER",
    Ingest.BuildPayload(rtBack, "CHAT_MSG_WHISPER", whisperArgs("fresh line", "Bob", 202, "Player-1-2")))
  local backfilled = Store.Find(rtBack.store, "wow::WOW::bob")
  check(backfilled ~= nil and #backfilled.messages == 2 and backfilled.classTag == "MAGE"
    and backfilled.className == "Mage",
    "G11: a fresh whisper backfills a classless thread (got " .. tostring(backfilled and backfilled.classTag) .. ")")
  check(rtBack.accountState.conversations["wow::WOW::bob"].classTag == "MAGE",
    "G11: the backfilled class is persisted on the saved record")

  -- 3. A whisper whose GUID answers no class (a Battle.net thread, or a client
  -- that cannot name the sender): nil is kept — no guessed class.
  local rtNoClass = H.NewRuntime(W, {
    playerInfoByGUID = function() return nil end,
    bnetApi = {
      GetAccountInfoByID = function(id)
        return { bnetAccountID = id, battleTag = "Bob#1234",
          gameAccountInfo = { characterName = "Bobby", realmName = "Realm" } }
      end,
    },
  })
  Ingest.HandlePayload(rtNoClass, "CHAT_MSG_BN_WHISPER",
    Ingest.BuildPayload(rtNoClass, "CHAT_MSG_BN_WHISPER",
      "hi", "Bobby-Realm", "Common", nil, nil, nil, 0, 0, "", 0, 203, "Player-1-2", 14))
  local bnRecord = Store.Find(rtNoClass.store, "bnet::BN::bob#1234")
  check(bnRecord ~= nil and bnRecord.channel == "BN" and bnRecord.classTag == nil,
    "G11: a Battle.net thread with no class known keeps classTag nil (got "
      .. tostring(bnRecord and bnRecord.classTag) .. ")")
end

-- ── G12 (W-08): a line with no text at all is dropped — the empty string too ─
-- Ruth's W-08: Ingest dropped only text == nil, so an empty-string whisper was
-- stored as a message, contradicting the drop site's own rule.
local rtEmptyText = H.NewRuntime(W)
local emptyConv, emptyInfo = Ingest.HandlePayload(rtEmptyText, "CHAT_MSG_WHISPER", { text = "", playerName = "Bob", lineID = 70, guid = "Player-1-2" })
check(emptyConv == nil and emptyInfo == nil, "W-08: an empty-string incoming whisper is dropped")
check(Store.Find(rtEmptyText.store, "wow::WOW::bob") == nil,
  "W-08: no conversation is created by an empty-string whisper")
Ingest.Dispatch(rtEmptyText, "CHAT_MSG_WHISPER", whisperArgs("", "Bob", 71, "Player-1-2"))
check(Store.Find(rtEmptyText.store, "wow::WOW::bob") == nil,
  "W-08: the event path drops an empty-string whisper too")
local emptyConv2, emptyInfo2 = Ingest.HandlePayload(rtEmptyText, "CHAT_MSG_WHISPER_INFORM", { text = "", playerName = "Bob", lineID = 72, guid = "Player-1-2" })
check(emptyConv2 == nil and emptyInfo2 == nil, "W-08: an empty-string _INFORM echo is dropped")
check(Store.Find(rtEmptyText.store, "wow::WOW::bob") == nil,
  "W-08: no outgoing line is stored for an empty-string echo")
local emptyBN, emptyBNInfo = Ingest.HandlePayload(rtEmptyText, "CHAT_MSG_BN_WHISPER", { text = "", playerName = "Bob", lineID = 73, channel = "BN", bnetAccountID = 14 })
check(emptyBN == nil and emptyBNInfo == nil, "W-08: an empty-string BN whisper is dropped")
-- The drop is one condition (nil or empty string), not a wider filter: a
-- non-empty whisper on the same runtime still lands.
local okNonEmpty = Ingest.HandlePayload(rtEmptyText, "CHAT_MSG_WHISPER", { text = "hi", playerName = "Bob", lineID = 74, guid = "Player-1-2" })
check(okNonEmpty ~= nil and Store.Find(rtEmptyText.store, "wow::WOW::bob") ~= nil,
  "W-08: a normal whisper still lands")
-- Whitespace-only text is not the same as no text: it is kept (the drop is
-- exactly nil or "").
local wsConv = Ingest.HandlePayload(rtEmptyText, "CHAT_MSG_WHISPER", { text = "   ", playerName = "Bob", lineID = 75, guid = "Player-1-2" })
check(wsConv ~= nil and wsConv.messages[#wsConv.messages].text == "   ",
  "W-08: whitespace-only text is not dropped (the rule is no text at all)")

-- ── B4-61 (leg 4): secret playerGuid scrubbed before ResolvePlayerInfo ──────
do
  local savedSecret = _G.issecretvalue
  local secretGuid = { __secret = true }
  _G.issecretvalue = function(v) return v == secretGuid end
  local seenGuids = {}
  local rtSec = H.NewRuntime(W, {
    bnetApi = {
      GetAccountInfoByID = function(id)
        return {
          bnetAccountID = id,
          battleTag = "Mira#4321",
          gameAccountInfo = { gameAccountID = 900, playerGuid = secretGuid, characterName = "Mira" },
        }
      end,
    },
    playerInfoByGUID = function(guid)
      seenGuids[#seenGuids + 1] = guid
      return nil
    end,
  })
  local built = Ingest.BuildPayload(rtSec, "CHAT_MSG_BN_WHISPER",
    "hi", "Mira", "Common", nil, nil, nil, 0, 0, "", 0, 301, "Player-1-99", 42)
  _G.issecretvalue = savedSecret
  check(built.guid == nil, "B4-61 leg 4: secret playerGuid is scrubbed on BN payload")
  check(#seenGuids == 0,
    "B4-61 leg 4: ResolvePlayerInfo never receives a secret playerGuid (calls = " .. #seenGuids .. ")")
end

-- ── B5-38: no-op channel events do not reset rt.ingestErrorCount ────────────
do
  local rtNoOp = H.NewRuntime(W)
  rtNoOp.ingestErrorCount = 2
  local _, _, flag1 = Ingest.Dispatch(rtNoOp, "CHANNEL_COUNT_UPDATED")
  check(flag1 == true and rtNoOp.ingestErrorCount == 2,
    "B5-38: CHANNEL_COUNT_UPDATED returns isNoOp=true and leaves ingestErrorCount intact")
  local _, _, flag2 = Ingest.Dispatch(rtNoOp, "CHANNEL_UI_UPDATE")
  check(flag2 == true and rtNoOp.ingestErrorCount == 2,
    "B5-38: CHANNEL_UI_UPDATE returns isNoOp=true and leaves ingestErrorCount intact")
  local _, _, flag3 = Ingest.Dispatch(rtNoOp, "BN_FRIEND_INFO_CHANGED")
  check(flag3 == true and rtNoOp.ingestErrorCount == 2,
    "B5-38: BN_FRIEND_INFO_CHANGED returns isNoOp=true and leaves ingestErrorCount intact")
  local _, _, flag4 = Ingest.Dispatch(rtNoOp, "BN_FRIEND_ACCOUNT_ONLINE")
  check(flag4 == true and rtNoOp.ingestErrorCount == 2,
    "B5-38: BN_FRIEND_ACCOUNT_ONLINE returns isNoOp=true and leaves ingestErrorCount intact")
end

-- ── B5-44 (Ingest): outgoing senderName prefers localPlayerFullName ─────────
do
  local rtFull = H.NewRuntime(W, {
    localPlayerName = "Alice",
    localPlayerFullName = "Alice Carter",
  })
  local mFull = Ingest.BuildMessage(rtFull, { text = "hi", lineID = 901 }, nil, "out", "user", 1000)
  check(mFull.senderName == "Alice Carter",
    "B5-44: outgoing senderName uses localPlayerFullName when present (got " .. tostring(mFull.senderName) .. ")")
  local rtShort = H.NewRuntime(W, {
    localPlayerName = "Alice",
  })
  local mShort = Ingest.BuildMessage(rtShort, { text = "hi", lineID = 902 }, nil, "out", "user", 1001)
  check(mShort.senderName == "Alice",
    "B5-44: outgoing senderName falls back to localPlayerName (got " .. tostring(mShort.senderName) .. ")")
end

if failed == 0 then
  print(("whispers_ingest_spec: ok (%d checks)"):format(checks))
else
  print(("whispers_ingest_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
