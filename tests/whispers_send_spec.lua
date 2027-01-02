-- whispers_send_spec.lua — the Whispers send path (spec §11, §11.6, §17,
-- amendments A2 / A3 / A4).
--
-- Pins:
--   W1  SendChatMessage is called DIRECTLY, never under pcall (the stub records
--       its caller frame: a pcall wrapper would show a C frame named pcall),
--       with the shape (text, "WHISPER", nil, target);
--   W2  the pending entry is recorded BEFORE the gateway call;
--   W3  a long WOW whisper goes out as link-safe parts (<= 255 bytes), each
--       part with its own pending entry (partIndex/partCount/join/fullText,
--       one wireId), and each echo pairs back onto its part;
--   W4  an uncuttable oversize part sends NOTHING and records the whole text
--       failed; BN carries one part (799 bytes) — over that is refused;
--   W5  an echo consumes exactly one pending entry: strict (text) first, then
--       a unique text-compatible soft match (channel + target + timing, the
--       echo's text visibly the sent text minus a stripped envelope); a second
--       echo finds nothing and an echo past the 15s window does not match;
--   W5b (W-05) the soft fallback never stamps another send's text: two sends
--       to one target inside the window leave the stripped echo of the newer
--       send carrying its own text (not the older send's), an echo matching no
--       pending text is a no-match stored with its own text, an echo fitting
--       two pending entries is ambiguous (no-match), and exact text still pairs
--       strictly with a second entry pending;
--   W6  a gateway-reported failure pops the pending entry and records
--       delivery="failed"; a failed part drops the whole wire and records the
--       whole text once;
--   W6b (W-06) OutgoingDelivery.BuildRecord carries battleTag and Send.Retry
--       re-sends a Battle.net line through the record's tag even when the
--       conversation holds none;
--   W7  A2 — a BN send aborts on a battleTag mismatch (stored vs payload, and
--       resolved vs expected) and never calls BNSendWhisper; the resolved
--       bnetAccountID comes from the BattleTag, not a stored number;
--   W8  wire ids are unique across stored messages;
--   W9  A4 — OutgoingDelivery has failed/blocked only: failed => Retry/Discard,
--       blocked => Discard only, no send_now anywhere; a normal send carries no
--       delivery field;
--   W10 Retry re-enters Send.Handle and removes the failed line on success;
--       Discard removes the line and recomputes preview/activity;
--   W11 unavailable gateway => status "Send unavailable", no record, false;
--       empty/whitespace text sends nothing.
--
-- Run from the repo root:  lua5.1 tests/whispers_send_spec.lua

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
local Send = W.Send
local Pending = W.Pending
local OD = Send.OutgoingDelivery

local KEY = "wow::WOW::bob"

-- A recording character gateway: captures the call shape AND the caller frame.
local function newChatApi(opts)
  opts = opts or {}
  local api = { calls = {}, pendingAtCall = {} }
  function api.SendChatMessage(text, chatType, language, target)
    local info = debug.getinfo(2, "nS")
    api.calls[#api.calls + 1] = {
      text = text, chatType = chatType, language = language, target = target,
      callerWhat = info and info.what, callerName = info and info.name,
    }
    if opts.onSend then
      opts.onSend(text)
    end
  end
  return api
end

local function sentTexts(api)
  local out = {}
  for i, call in ipairs(api.calls) do
    out[i] = call.text
  end
  return out
end

-- ── W1/W2: the direct call, pending before the gateway ──────────────────────
local rt, clock = H.NewRuntime(W)
local chatApi = newChatApi()
rt.chatApi = chatApi
rt.pendingOutgoing = {}
local pendingSeenAtCall = nil
local originalOnSend = nil
chatApi.calls = {}
rt.chatApi = {
  SendChatMessage = function(text, chatType, language, target)
    local info = debug.getinfo(2, "nS")
    chatApi.calls[#chatApi.calls + 1] = {
      text = text, chatType = chatType, language = language, target = target,
      callerWhat = info and info.what, callerName = info and info.name,
    }
    pendingSeenAtCall = Pending.Count(rt)
  end,
}

local ok = Send.Handle(rt, { conversationKey = KEY, channel = "WOW", target = "Bob", displayName = "Bob", guid = "Player-1-2", text = "hello Bob" })
check(ok == true, "Send.Handle returns true for a single whisper")
check(#chatApi.calls == 1, "exactly one SendChatMessage call")
local call = chatApi.calls[1]
check(call.text == "hello Bob", "the text is sent as typed (D4: no quest-link rewrite)")
check(call.chatType == "WHISPER", "SendChatMessage is called with chatType WHISPER")
check(call.language == nil, "language argument is nil")
check(call.target == "Bob", "the target argument is the whisper target")
check(call.callerWhat == "Lua" and call.callerName ~= "pcall",
  "SendChatMessage is called DIRECTLY, never under pcall (caller frame: " .. tostring(call.callerWhat) .. ")")
check(pendingSeenAtCall == 1, "the pending entry existed BEFORE the gateway call, got " .. tostring(pendingSeenAtCall))
check(Pending.Count(rt) == 1, "one pending entry remains awaiting its echo")

-- ── W5: echo pairing — strict, then soft, one entry each ────────────────────
local _, info1 = W.Ingest.HandlePayload(rt, "CHAT_MSG_WHISPER_INFORM", { text = "hello Bob", playerName = "Bob", lineID = 9001, guid = "Player-1-2" })
check(info1.outgoingFromPendingSend == true, "the echo consumed the pending entry")
check(Pending.Count(rt) == 0, "the pending entry is consumed, never reused")
local conv = Store.Find(rt.store, KEY)
check(conv ~= nil and #conv.messages == 1, "the echo stored one outgoing line")
check(conv.messages[1].direction == "out" and conv.messages[1].text == "hello Bob", "the stored line is the outgoing whisper")
check(conv.messages[1].delivery == nil, "a normally delivered line carries NO delivery field")
check(conv.messages[1].wireId ~= nil, "the outgoing line carries its wireId")
check(conv.messages[1].senderName == "Tester" and conv.messages[1].senderClassTag == "MAGE",
  "the outgoing line records the sending character (senderName / senderClassTag)")

local _, info2 = W.Ingest.HandlePayload(rt, "CHAT_MSG_WHISPER_INFORM", { text = "hello Bob", playerName = "Bob", lineID = 9002, guid = "Player-1-2" })
check(info2.outgoingFromPendingSend == false, "a second echo consumes nothing (no stale entry)")
check(#conv.messages == 2, "an unmatched echo still records (it was sent by another path)")

-- Soft match (W-05): the echo's text is what we sent with the quest-link
-- envelope stripped off it — a UNIQUE pending entry's text contains the echo
-- text, so the pending text wins and the entry is consumed.
local ENVELOPE_TEXT = "|cffa335ee|Hitem:19019|h[Thunderfury]|h|r real sent text"
Pending.Record(rt, { conversationKey = KEY, channel = "WOW", target = "Bob", displayName = "Bob", guid = "Player-1-2" }, ENVELOPE_TEXT, { wireId = "w-soft" })
local _, infoSoft = W.Ingest.HandlePayload(rt, "CHAT_MSG_WHISPER_INFORM", { text = "real sent text", playerName = "Bob", lineID = 9003, guid = "Player-1-2" })
check(infoSoft.outgoingFromPendingSend == true, "W-05: an echo that is the sent text minus a stripped envelope still matches softly")
check(conv.messages[#conv.messages].text == ENVELOPE_TEXT,
  "W-05: the outgoing record is built from the pending text when the echo differs")

-- Outside the 15s window the entry is pruned and no longer matches.
Pending.Record(rt, { conversationKey = KEY, channel = "WOW", target = "Bob", displayName = "Bob", guid = "Player-1-2" }, "late text", { wireId = "w-late" })
clock.now = clock.now + 16
local _, infoLate = W.Ingest.HandlePayload(rt, "CHAT_MSG_WHISPER_INFORM", { text = "late text", playerName = "Bob", lineID = 9004, guid = "Player-1-2" })
check(infoLate.outgoingFromPendingSend == false, "an echo past the 15s window does not match")
check(Pending.Count(rt) == 0, "the expired entry was pruned")

-- ── W5b (W-05): the soft fallback never stamps another send's text ──────────
-- Two sends to one target inside the 15 s window: the newer send's text carries
-- a quest-link envelope the echo has stripped. The old soft fallback (target +
-- timing alone) consumed the OLDER pending entry and stored its text as the
-- echo; the tightened fallback pairs only a text-compatible, unique entry.
local rtW05, w05Clock = H.NewRuntime(W)
local w05Calls = {}
rtW05.chatApi = { SendChatMessage = function(text, chatType, language, target)
  w05Calls[#w05Calls + 1] = { text = text, target = target }
end }
local W05_A = "|cffa335ee|Hitem:19019|h[Thunderfury]|h|r second message"
local W05_B = "first message"
check(Send.Handle(rtW05, { conversationKey = KEY, channel = "WOW", target = "Bob", displayName = "Bob", guid = "Player-1-2", text = W05_B }) == true,
  "W-05: send B (the older send) went out")
w05Clock.now = w05Clock.now + 1
check(Send.Handle(rtW05, { conversationKey = KEY, channel = "WOW", target = "Bob", displayName = "Bob", guid = "Player-1-2", text = W05_A }) == true,
  "W-05: send A (the newer send, with a quest-link envelope) went out inside the window")
check(Pending.Count(rtW05) == 2, "W-05: both sends are pending on the same target")
local _, infoW05A = W.Ingest.HandlePayload(rtW05, "CHAT_MSG_WHISPER_INFORM", { text = "second message", playerName = "Bob", lineID = 9101, guid = "Player-1-2" })
local w05Conv = Store.Find(rtW05.store, KEY)
local w05EchoA = w05Conv and w05Conv.messages[#w05Conv.messages]
check(infoW05A.outgoingFromPendingSend == true,
  "W-05: the stripped echo of send A still pairs (a unique text-compatible entry)")
check(w05EchoA ~= nil and w05EchoA.text == W05_A,
  "W-05: the echo of send A carries send A's text, not send B's (got " .. tostring(w05EchoA and w05EchoA.text) .. ")")
check(w05EchoA ~= nil and w05EchoA.text ~= W05_B, "W-05: the echo of send A never carries send B's text")
check(Pending.Count(rtW05) == 1 and rtW05.pendingOutgoing[KEY] ~= nil
  and rtW05.pendingOutgoing[KEY][1].text == W05_B,
  "W-05: send B's pending entry is untouched — the older entry was not consumed")
local _, infoW05B = W.Ingest.HandlePayload(rtW05, "CHAT_MSG_WHISPER_INFORM", { text = W05_B, playerName = "Bob", lineID = 9102, guid = "Player-1-2" })
check(infoW05B.outgoingFromPendingSend == true and Pending.Count(rtW05) == 0,
  "W-05: send B's own echo then pairs and empties the queue")
check(w05Conv.messages[#w05Conv.messages].text == W05_B, "W-05: send B's echo carries send B's text")

-- An echo whose text relates to none of the pending sends is a NO-MATCH: it is
-- stored with its own text, never stamped with a pending entry's text.
local rtW05n, _ = H.NewRuntime(W)
rtW05n.chatApi = { SendChatMessage = function() end }
check(Send.Handle(rtW05n, { conversationKey = KEY, channel = "WOW", target = "Bob", displayName = "Bob", guid = "Player-1-2", text = "alpha" }) == true,
  "precondition: send 1 pending")
check(Send.Handle(rtW05n, { conversationKey = KEY, channel = "WOW", target = "Bob", displayName = "Bob", guid = "Player-1-2", text = "beta" }) == true,
  "precondition: send 2 pending")
local _, infoOther = W.Ingest.HandlePayload(rtW05n, "CHAT_MSG_WHISPER_INFORM", { text = "from the stock chat box", playerName = "Bob", lineID = 9103, guid = "Player-1-2" })
local w05nConv = Store.Find(rtW05n.store, KEY)
check(infoOther.outgoingFromPendingSend == false,
  "W-05: an echo whose text matches no pending send pairs with nothing")
check(w05nConv ~= nil and w05nConv.messages[#w05nConv.messages].text == "from the stock chat box",
  "W-05: and is stored with its own text, never a pending send's")
check(Pending.Count(rtW05n) == 2, "W-05: no pending entry was consumed by the unrelated echo")

-- Ambiguous: a stripped echo whose text fits TWO pending entries => no-match
-- (prefer a no-match over a wrong-text match).
local rtW05amb, _ = H.NewRuntime(W)
rtW05amb.chatApi = { SendChatMessage = function() end }
Send.Handle(rtW05amb, { conversationKey = KEY, channel = "WOW", target = "Bob", displayName = "Bob", guid = "Player-1-2", text = "quest text one" })
Send.Handle(rtW05amb, { conversationKey = KEY, channel = "WOW", target = "Bob", displayName = "Bob", guid = "Player-1-2", text = "quest text two" })
local _, infoAmb = W.Ingest.HandlePayload(rtW05amb, "CHAT_MSG_WHISPER_INFORM", { text = "quest text", playerName = "Bob", lineID = 9104, guid = "Player-1-2" })
check(infoAmb.outgoingFromPendingSend == false,
  "W-05: a stripped echo compatible with two pending entries is ambiguous => no-match")
check(Pending.Count(rtW05amb) == 2, "W-05: an ambiguous echo consumes nothing")

-- Exact text still pairs strictly even with a second pending entry present.
local rtW05s, _ = H.NewRuntime(W)
rtW05s.chatApi = { SendChatMessage = function() end }
Send.Handle(rtW05s, { conversationKey = KEY, channel = "WOW", target = "Bob", displayName = "Bob", guid = "Player-1-2", text = "alpha" })
Send.Handle(rtW05s, { conversationKey = KEY, channel = "WOW", target = "Bob", displayName = "Bob", guid = "Player-1-2", text = "beta" })
local _, infoStrict = W.Ingest.HandlePayload(rtW05s, "CHAT_MSG_WHISPER_INFORM", { text = "beta", playerName = "Bob", lineID = 9105, guid = "Player-1-2" })
check(infoStrict.outgoingFromPendingSend == true, "W-05: an exact-text echo pairs strictly with two entries pending")
check(Pending.Count(rtW05s) == 1 and rtW05s.pendingOutgoing[KEY] ~= nil
  and rtW05s.pendingOutgoing[KEY][1].text == "alpha",
  "W-05: the exact-text echo consumed the matching entry, not the older one")

-- ── W3: a long WOW whisper — link-safe parts, one wireId, per-part pending ──
local rtLong, longClock = H.NewRuntime(W)
local longApi = newChatApi()
rtLong.chatApi = longApi
local link = "|cffa335ee|Hitem:19019:0:0:0:0:0:0:0:0|h[Thunderfury]|h|r"
local sentence = string.rep("word ", 40) .. link .. string.rep(" tail", 40)
check(#sentence > 255 and #sentence < 799, "the long sample is between one and four parts")
local okLong = Send.Handle(rtLong, { conversationKey = KEY, channel = "WOW", target = "Bob", displayName = "Bob", guid = "Player-1-2", text = sentence })
check(okLong == true, "the long send returns true")
check(#longApi.calls > 1, "the long whisper went out as multiple whispers")
local rebuilt = longApi.calls[1].text
for i = 2, #longApi.calls do
  local part = W.MessageSplit.Split(sentence, 255)[i]
  rebuilt = rebuilt .. (part and part.join or "") .. longApi.calls[i].text
end
local firstEntry = rtLong.pendingOutgoing[KEY] and rtLong.pendingOutgoing[KEY][1]
check(firstEntry ~= nil, "the first part has a pending entry")
check(firstEntry.partIndex == 1 and firstEntry.partCount == #longApi.calls,
  "the pending entry carries partIndex/partCount")
check(firstEntry.fullText == sentence, "the pending entry carries the whole text (fullText)")
check(firstEntry.join == nil, "part 1 has no join")
local wireIds = {}
for _, entry in ipairs(rtLong.pendingOutgoing[KEY] or {}) do
  wireIds[entry.wireId] = true
end
local wireCount = 0
for _ in pairs(wireIds) do
  wireCount = wireCount + 1
end
check(wireCount == 1, "every part of the long send shares ONE wireId")
for _, c in ipairs(longApi.calls) do
  check(#c.text <= 255, "every sent part is at most 255 bytes")
end
check(rtLong.store.conversations[KEY] == nil,
  "outgoing lines are written on the echo, never persisted optimistically")

-- Each part's echo pairs onto its own part and stampes its part metadata.
local allPaired = true
for index, c in ipairs(longApi.calls) do
  local _, partInfo = W.Ingest.HandlePayload(rtLong, "CHAT_MSG_WHISPER_INFORM", { text = c.text, playerName = "Bob", lineID = 7000 + index, guid = "Player-1-2" })
  if not partInfo.outgoingFromPendingSend then
    allPaired = false
  end
end
check(allPaired, "every part echo paired back onto its pending entry")
local lconv = Store.Find(rtLong.store, KEY)
check(lconv ~= nil and #lconv.messages == #longApi.calls, "one stored line per sent part")
local stamped = 0
for _, m in ipairs(lconv.messages) do
  if m.partIndex ~= nil and m.partCount == #longApi.calls and m.wireId ~= nil then
    stamped = stamped + 1
  end
end
check(stamped == #longApi.calls, "each echoed part line carries partIndex/partCount/wireId")

-- ── W4: an uncuttable oversize part sends nothing; BN is one part ───────────
local rtOver, _ = H.NewRuntime(W)
local overApi = newChatApi()
rtOver.chatApi = overApi
local giantLink = "|Hitem:1|h[" .. string.rep("A", 300) .. "]|h"
local okOver = Send.Handle(rtOver, { conversationKey = KEY, channel = "WOW", target = "Bob", displayName = "Bob", guid = "Player-1-2", text = giantLink })
check(okOver == false, "an uncuttable over-limit part returns false")
check(#overApi.calls == 0, "NOTHING was sent")
local overConv = Store.Find(rtOver.store, KEY)
check(overConv ~= nil and #overConv.messages == 1, "the whole text was recorded once")
local overRec = overConv.messages[1]
check(overRec.delivery == "failed", "the record is delivery=failed")
check(overRec.text == giantLink, "the failed record holds the WHOLE text")
check(Pending.Count(rtOver) == 0, "no pending entry was left behind")

-- BN: a 500-byte text fits one part; a 900-byte text is over BNET_PART_BYTES.
local rtBN, _ = H.NewRuntime(W)
local bnCalls = {}
rtBN.bnetApi = {
  GetAccountInfoByID = function(id)
    if id == 14 then
      return { bnetAccountID = 14, battleTag = "Bob#1234", isOnline = true, gameAccountInfo = { characterName = "Bobby", realmName = "Realm" } }
    end
    return nil
  end,
  SendWhisper = function(id, text)
    bnCalls[#bnCalls + 1] = { id = id, text = text }
    return true
  end,
}
local bnKey = "bnet::BN::bob#1234"
rtBN.store.conversations[bnKey] = Store.NewRecord.New(bnKey, { channel = "BN", displayName = "Bob#1234", battleTag = "Bob#1234", bnetAccountID = 14 })
local bnText = string.rep("b", 500)
local okBN = Send.Handle(rtBN, { conversationKey = bnKey, channel = "BN", battleTag = "Bob#1234", bnetAccountID = 14, displayName = "Bob#1234", text = bnText })
check(okBN == true, "a 500-byte BN text sends in one whisper")
check(#bnCalls == 1 and #bnCalls[1].text == 500, "the BN whisper carries the whole long message in one part")
check(bnCalls[1].id == 14, "BNSendWhisper received the resolved bnetAccountID")

local bnOver = string.rep("b", 900)
local okBNOver = Send.Handle(rtBN, { conversationKey = bnKey, channel = "BN", battleTag = "Bob#1234", bnetAccountID = 14, displayName = "Bob#1234", text = bnOver })
check(okBNOver == false, "a BN text over BNET_PART_BYTES is refused")
check(#bnCalls == 1, "nothing was sent for the oversize BN text")
local bnConv = Store.Find(rtBN.store, bnKey)
check(bnConv ~= nil and bnConv.messages[#bnConv.messages].delivery == "failed",
  "the oversize BN text is recorded failed")

-- ── W6: gateway failure => popped pending + failed record ───────────────────
local rtFail, _ = H.NewRuntime(W)
local failConvKey = "bnet::BN::bob#1234"
rtFail.bnetApi = {
  GetAccountInfoByID = function(id)
    if id == 14 then
      return { bnetAccountID = 14, battleTag = "Bob#1234", isOnline = true }
    end
    return nil
  end,
  SendWhisper = function()
    return false
  end,
}
rtFail.store.conversations[failConvKey] = Store.NewRecord.New(failConvKey, { channel = "BN", displayName = "Bob#1234", battleTag = "Bob#1234", bnetAccountID = 14 })
local okFail = Send.Handle(rtFail, { conversationKey = failConvKey, channel = "BN", battleTag = "Bob#1234", bnetAccountID = 14, displayName = "Bob#1234", text = "never lands" })
check(okFail == false, "a gateway-reported failure returns false")
check(Pending.Count(rtFail) == 0, "the pending entry was popped on failure")
local failConv = Store.Find(rtFail.store, failConvKey)
local failRec = failConv and failConv.messages[#failConv.messages]
check(failRec ~= nil and failRec.delivery == "failed", "the failed send was recorded with delivery=failed")
check(failRec.blockedReason == "Send failed", "the failed record names the reason 'Send failed'")
check(failRec.text == "never lands", "the failed record holds the text")

-- A BNSendWhisper that THROWS is caught by the gateway's pcall (never raised).
local rtThrow, _ = H.NewRuntime(W)
rtThrow.bnetApi = {
  GetAccountInfoByID = function() return { bnetAccountID = 14, battleTag = "Bob#1234" } end,
  SendWhisper = function() error("the client refused") end,
}
rtThrow.store.conversations[failConvKey] = Store.NewRecord.New(failConvKey, { channel = "BN", battleTag = "Bob#1234", bnetAccountID = 14 })
local okThrow, threw = pcall(Send.Handle, rtThrow, { conversationKey = failConvKey, channel = "BN", battleTag = "Bob#1234", bnetAccountID = 14, text = "boom" })
check(okThrow == true and threw == false, "BNSendWhisper is wrapped in pcall: a throw becomes a false return")

-- A failed part drops the whole wire and records the whole text ONCE.
local rtPart, _ = H.NewRuntime(W)
local partCalls = 0
rtPart.bnetApi = {
  SendWhisper = function(id, text)
    partCalls = partCalls + 1
    return partCalls == 1
  end,
}
rtPart.store.conversations[failConvKey] = Store.NewRecord.New(failConvKey, { channel = "BN", battleTag = "Bob#1234", bnetAccountID = 14 })
local okPart = Send.SendLong(rtPart, { conversationKey = failConvKey, channel = "BN", battleTag = "Bob#1234", bnetAccountID = 14, displayName = "Bob#1234", text = "whole message" }, {
  { text = "part one", join = nil },
  { text = "part two", join = " " },
})
check(okPart == false, "a failed part fails the long send")
check(partCalls == 2, "the loop stopped after the failed part")
check(Pending.Count(rtPart) == 0, "DropWire removed every pending entry of the message")
local partConv = Store.Find(rtPart.store, failConvKey)
check(partConv ~= nil and #partConv.messages == 1, "ONE failed record for the whole message")
check(partConv.messages[1].text == "whole message", "the failed record holds the whole text")
check(partConv.messages[1].delivery == "failed", "the record is delivery=failed")

-- ── W7: A2 — battleTag mismatch aborts; id comes from the tag ───────────────
local rtMismatch, _ = H.NewRuntime(W)
local mismatchCalls = 0
rtMismatch.bnetApi = {
  GetAccountInfoByID = function()
    return { bnetAccountID = 55, battleTag = "Eve#9999", isOnline = true }
  end,
  SendWhisper = function()
    mismatchCalls = mismatchCalls + 1
    return true
  end,
}
local mmKey = "bnet::BN::bob#1234"
rtMismatch.store.conversations[mmKey] = Store.NewRecord.New(mmKey, { channel = "BN", displayName = "Bob#1234", battleTag = "Bob#1234", bnetAccountID = 14 })
local okMM = Send.Handle(rtMismatch, { conversationKey = mmKey, channel = "BN", battleTag = "Bob#1234", bnetAccountID = 14, displayName = "Bob#1234", text = "wrong person?" })
check(okMM == false, "A2: a resolved account whose battleTag differs from the stored tag aborts the send")
check(mismatchCalls == 0, "BNSendWhisper was never called on a tag mismatch")
check(rtMismatch.sendStatusByConversation[mmKey] ~= nil
  and rtMismatch.sendStatusByConversation[mmKey].status == "Send unavailable"
  and rtMismatch.sendStatusByConversation[mmKey].reason == "BattleTag not resolved",
"the abort sets the 'Send unavailable' status with its reason (W-01)")

-- Stored tag vs payload tag disagree => abort before any lookup.
local rtTagClash, _ = H.NewRuntime(W)
local clashCalls = 0
rtTagClash.bnetApi = { SendWhisper = function() clashCalls = clashCalls + 1 return true end }
rtTagClash.store.conversations[mmKey] = Store.NewRecord.New(mmKey, { channel = "BN", battleTag = "Bob#1234", bnetAccountID = 14 })
local okClash = Send.Handle(rtTagClash, { conversationKey = mmKey, channel = "BN", battleTag = "Other#1111", bnetAccountID = 14, text = "hi" })
check(okClash == false and clashCalls == 0, "A2: stored tag vs payload tag disagreement aborts")

-- No BattleTag anywhere => no send (A2: never address by a number alone).
local rtNoTag, _ = H.NewRuntime(W)
local noTagCalls = 0
rtNoTag.bnetApi = {
  GetAccountInfoByID = function() return { bnetAccountID = 14 } end, -- no battleTag resolved
  SendWhisper = function() noTagCalls = noTagCalls + 1 return true end,
}
local okNoTag = Send.Handle(rtNoTag, { conversationKey = "unresolved::bn:14", channel = "BN", bnetAccountID = 14, text = "hello?" })
check(okNoTag == false and noTagCalls == 0, "A2: with no resolved BattleTag the BN send is unavailable")

-- The session map BattleTag -> live id drives a send when the lookup misses.
local rtMap, _ = H.NewRuntime(W)
local mapCalls = {}
rtMap.bnetApi = {
  GetAccountInfoByID = function() return nil end,
  SendWhisper = function(id, text) mapCalls[#mapCalls + 1] = id return true end,
}
rtMap.bnetIDByBattleTag["bob#1234"] = 77
local mapKey = "bnet::BN::bob#1234"
rtMap.store.conversations[mapKey] = Store.NewRecord.New(mapKey, { channel = "BN", battleTag = "Bob#1234" })
local okMap = Send.Handle(rtMap, { conversationKey = mapKey, channel = "BN", battleTag = "Bob#1234", text = "via the map" })
check(okMap == true and mapCalls[1] == 77, "A2: the session map supplies the live bnetIDAccount for BNSendWhisper")

-- ── W8: wire id uniqueness ──────────────────────────────────────────────────
local rtWire, _ = H.NewRuntime(W)
local id1 = Send.NewWireId(rtWire)
local id2 = Send.NewWireId(rtWire)
check(id1 ~= id2, "consecutive wire ids differ")
check(id1:match("^[0-9a-z]+%-[0-9a-z]+$") ~= nil, "a wire id is base36(now)-base36(sequence), got " .. id1)
rtWire.messageReactionWireSequence = 0
Store.AppendOutgoing(rtWire.store, KEY, { id = "stored-wire", direction = "out", kind = "user", text = "x", sentAt = clock.now, wireId = id1 })
local id3 = Send.NewWireId(rtWire)
check(id3 ~= id1, "a candidate already present on a stored message is bumped to the next sequence")
-- M-04c: issued ids stay reserved in the session hash set, so id2 (issued
-- above, though never stored) is skipped too — the bump lands past it.
check(id3 ~= id2, "an already-issued wire id stays reserved in the session set")
check(rtWire.messageReactionWireSequence == 3, "the bump lands on sequence 3, past both reserved ids")

-- ── W8b (B15-01): reservedWireIds fold across store swaps (no commExpect) ───
do
  local rtRes, _ = H.NewRuntime(W)
  local prefix = Send.NewWireId(rtRes):match("^([0-9a-z]+)%-")
  local res1 = prefix .. "-1"
  local res2 = prefix .. "-2"
  Send.RememberWireId(rtRes, res1, true)
  Send.RememberWireId(rtRes, res2, true)
  check(rtRes.reservedWireIds[res1] == true and rtRes.reservedWireIds[res2] == true,
    "B15-01: explicit reservations stored in rt.reservedWireIds")

  local storeB = Store.New(rtRes.store.config, rtRes.now)
  rtRes.store = storeB
  rtRes.messageReactionWireSequence = 0
  local minted1 = Send.NewWireId(rtRes)
  check(rtRes.usedWireIdsStore == storeB,
    "B15-01: usedWireIds rebuilt for storeB after swap")
  check(rtRes.usedWireIds[res1] == true and rtRes.usedWireIds[res2] == true,
    "B15-01: reserved ids folded into usedWireIds after store swap")
  check(minted1 ~= res1 and minted1 ~= res2 and rtRes.messageReactionWireSequence == 3,
    "B15-01: reserved ids are never re-issued after store swap (got " .. tostring(minted1) .. ")")
  check(rtRes.reservedWireIds[res1] == true and rtRes.reservedWireIds[res2] == true,
    "B15-01: unpersisted reservations remain in rt.reservedWireIds after swap")

  local storeC = Store.New(rtRes.store.config, rtRes.now)
  rtRes.store = storeC
  rtRes.messageReactionWireSequence = 0
  local minted2 = Send.NewWireId(rtRes)
  check(minted2 ~= res1 and minted2 ~= res2
    and rtRes.usedWireIds[res1] == true and rtRes.usedWireIds[res2] == true,
    "B15-01: reservations survive repeated store swaps")

  local rtCold, _ = H.NewRuntime(W)
  rtCold.now = rtRes.now
  Send.RememberWireId(rtCold, res1)
  rtCold.store = Store.New(rtCold.store.config, rtCold.now)
  local coldMinted = Send.NewWireId(rtCold)
  check(coldMinted ~= res1 and rtCold.usedWireIds[res1] == true,
    "B15-01: cold reservation before first NewWireId survives store swap")

  local storeD = Store.New(rtRes.store.config, rtRes.now)
  Store.AppendOutgoing(storeD, KEY, {
    id = "persisted-res1", direction = "out", kind = "user",
    text = "saved", sentAt = clock.now, wireId = res1,
  })
  rtRes.store = storeD
  rtRes.messageReactionWireSequence = 0
  local mintedD = Send.NewWireId(rtRes)
  check(rtRes.usedWireIds[res1] == true and rtRes.reservedWireIds[res1] == nil,
    "B15-01: persisted reserved id is pruned from rt.reservedWireIds while staying in usedWireIds")
  check(rtRes.usedWireIds[res2] == true and rtRes.reservedWireIds[res2] == true,
    "B15-01: unpersisted reservation stays folded alongside pruned persisted id")
  check(mintedD ~= res1 and mintedD ~= res2,
    "B15-01: minted id skips both persisted and still-reserved ids")
end

-- ── W9/W10: delivery records, actions, Retry/Discard ────────────────────────
local rtAct, _ = H.NewRuntime(W)
local actKey = KEY
local api2 = newChatApi()
rtAct.chatApi = api2
rtAct.now = function() return 1700000000 end
local rec = OD.BuildRecord(rtAct, { text = "lost one", target = "Bob", displayName = "Bob", guid = "Player-1-2", channel = "WOW", replyTo = "abc" }, 1700000000, "failed", "Player not found")
check(rec.id:match("^1700000000%-%d+$") ~= nil, "record id is tostring(now) .. '-' .. sequence, got " .. tostring(rec.id))
check(rec.direction == "out" and rec.kind == "user", "a delivery record is an outgoing user line")
check(rec.playerName == "Bob", "playerName falls back to displayName/target")
check(rec.channel == "WOW", "channel defaults to WOW")
check(rec.delivery == "failed" and rec.blockedReason == "Player not found", "delivery + blockedReason carried")
check(rec.profileId == "tester-realm", "profileId is the writing character")
check(rec.replyTo == "abc", "replyTo carried")
local rec2 = OD.BuildRecord(rtAct, { text = "lost two", target = "Bob" }, 1700000000, "blocked", "legacy")
check(rec2.id ~= rec.id, "record ids stay unique within the same second")
check(rec2.blockedReason == "legacy", "the legacy blocked record keeps its reason")

check(OD.Status(rec) == "notSent", "failed status is notSent")
check(OD.Status({ direction = "out", delivery = "queued" }) == nil,
  "A4: a 'queued' delivery value means nothing — the state does not exist")
local failedActions = OD.Actions(rec)
check(#failedActions == 2 and failedActions[1] == "retry" and failedActions[2] == "discard",
  "failed => Retry / Discard")
local blockedActions = OD.Actions(rec2)
check(#blockedActions == 1 and blockedActions[1] == "discard", "blocked => Discard only")
local normalActions = OD.Actions({ direction = "out", delivery = nil })
check(#normalActions == 0, "a normal outgoing line offers no action")
for _, action in ipairs(failedActions) do
  check(action ~= "send_now", "A4: no Send-now action exists")
end

-- Discard removes the line and recomputes preview/activity from what is left.
Store.AppendIncoming(rtAct.store, actKey, { id = "in1", direction = "in", kind = "user", text = "hello", sentAt = 1700000000 - 100, lineID = 1, channel = "WOW", playerName = "Bob" }, true)
Store.AppendIncoming(rtAct.store, actKey, rec, true)
local actConv = Store.Find(rtAct.store, actKey)
check(actConv.lastPreview == "lost one", "the failed line is the newest preview")
check(Send.Discard(rtAct, actKey, rec) == true, "Discard removes the failed line")
check(#actConv.messages == 1, "one line remains")
check(actConv.lastPreview == "hello", "Discard recomputed the preview from the remaining line")
check(actConv.lastActivityAt == 1700000000 - 100, "Discard recomputed the activity time")
check(Send.Discard(rtAct, actKey, rec) == false, "a second Discard finds nothing")

-- Retry re-enters Send.Handle with the stored fields; on success the failed
-- line is removed and the echo records the real one.
local retryRec = OD.BuildRecord(rtAct, { text = "try again", target = "Bob", displayName = "Bob", guid = "Player-1-2", channel = "WOW" }, 1700000000, "failed", "Player not found")
Store.AppendOutgoing(rtAct.store, actKey, retryRec)
local okRetry = Send.Retry(rtAct, actKey, retryRec)
check(okRetry == true, "Retry re-entered Send.Handle successfully")
check(#api2.calls == 1 and api2.calls[1].text == "try again", "the stored text was re-sent to the stored target")
check(api2.calls[1].target == "Bob", "the stored target was reused")
check(OD.Remove(rtAct.store, actKey, retryRec) == false, "the failed line was removed by Retry")
local _, retryEcho = W.Ingest.HandlePayload(rtAct, "CHAT_MSG_WHISPER_INFORM", { text = "try again", playerName = "Bob", lineID = 9100, guid = "Player-1-2" })
check(retryEcho.outgoingFromPendingSend == true, "the retried send pairs with its echo")
local retried = Store.Find(rtAct.store, actKey)
check(retried.messages[#retried.messages].text == "try again", "the delivered line is in the history")
check(retried.messages[#retried.messages].delivery == nil, "the delivered line carries no delivery field")

-- ── W6b (W-06): battleTag rides the failed record and Retry ─────────────────
local recBN = OD.BuildRecord(rtAct, {
  text = "bn lost one", target = "Bob#1234", displayName = "Bob#1234",
  battleTag = "Bob#1234", channel = "BN", bnetAccountID = 14,
}, 1700000000, "failed", "Send failed")
check(recBN.battleTag == "Bob#1234",
  "W-06: BuildRecord carries battleTag (got " .. tostring(recBN.battleTag) .. ")")
check(recBN.channel == "BN" and recBN.bnetAccountID == 14,
  "W-06: the BN failed record keeps its channel and bnetAccountID")

local rtBt, _ = H.NewRuntime(W)
local btCalls = {}
rtBt.bnetApi = {
  GetAccountInfoByID = function(id)
    if id == 101 then
      return { bnetAccountID = 101, battleTag = "Bob#1234", isOnline = true }
    end
    return nil
  end,
  SendWhisper = function(id, text) btCalls[#btCalls + 1] = { id = id, text = text } return true end,
}
local btKey = "bnet::BN::bob#1234"
-- The stored conversation holds NO battleTag and its display name is not a
-- tag: the retry can only address Bob through the failed record's own tag.
rtBt.store.conversations[btKey] = Store.NewRecord.New(btKey, { channel = "BN", displayName = "Bob" })
local btRec = OD.BuildRecord(rtBt, {
  text = "retry with the tag", target = "Bob", displayName = "Bob",
  battleTag = "Bob#1234", channel = "BN", bnetAccountID = 101,
}, 1700000000, "failed", "Send failed")
Store.AppendOutgoing(rtBt.store, btKey, btRec)
check(btRec.battleTag == "Bob#1234", "W-06: the failed BN record carries the battleTag")
local okBtRetry = Send.Retry(rtBt, btKey, btRec)
check(okBtRetry == true, "W-06: Retry re-sends a BN line whose conversation holds no stored battleTag")
check(#btCalls == 1 and btCalls[1].id == 101 and btCalls[1].text == "retry with the tag",
  "W-06: the retry reaches the resolved account with the failed record's tag")

-- ── W11: unavailable + empty text ───────────────────────────────────────────
local rtUnavail, _ = H.NewRuntime(W)
rtUnavail.chatApi = {} -- no SendChatMessage
local okUnavail = Send.Handle(rtUnavail, { conversationKey = KEY, channel = "WOW", target = "Bob", displayName = "Bob", text = "hello" })
check(okUnavail == false, "an unavailable character gateway returns false")
check(rtUnavail.sendStatusByConversation[KEY] ~= nil
  and rtUnavail.sendStatusByConversation[KEY].status == "Send unavailable"
  and rtUnavail.sendStatusByConversation[KEY].reason == "No sender API",
  "the unavailable gateway sets the 'Send unavailable' status with its reason (W-01)")
check(Store.Find(rtUnavail.store, KEY) == nil, "no record is written when the gateway is unavailable")
check(Pending.Count(rtUnavail) == 0, "no pending entry when the gateway is unavailable")

local rtEmpty, _ = H.NewRuntime(W)
local emptyApi = newChatApi()
rtEmpty.chatApi = emptyApi
check(Send.Handle(rtEmpty, { conversationKey = KEY, channel = "WOW", target = "Bob", text = "   " }) == false,
  "whitespace-only text sends nothing")
check(Send.Handle(rtEmpty, { conversationKey = KEY, channel = "WOW", target = "Bob", text = nil }) == false,
  "nil text sends nothing")
check(#emptyApi.calls == 0, "the gateway was never called for empty text")

if failed == 0 then
  print(("whispers_send_spec: ok (%d checks)"):format(checks))
else
  print(("whispers_send_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
