-- whispers_comm_spec.lua — the MightiePack addon comm channel (Comm.lua).
--
-- WhisperMessenger parity FOUNDATION card (Dec 28 2026, t_7d645fda). The
-- module's chat ingest never registered CHAT_MSG_ADDON; Comm.lua is that
-- channel, built on the prefix MPWH. This spec pins the contract the later
-- parity cards consume:
--
--   C1  presence: the hello/capability round trip turns the badge on, silence
--       and the TTL turn it off, and a contact who does not run the pack keeps
--       the plain-text fallback (no identity, no manifest, no typing, no
--       receipts — only the hello);
--   C2  true Seen receipts: a peer's ack marks the outgoing line seen, our ack
--       answers a peer's line that carries a wire id, a second read sends
--       nothing, a contact without the pack keeps today's local-inference
--       Seen (unchanged), and trueSeenReceipts off = nothing sent for receipts
--       (no 1|I per whisper, no 1|S ack, a peer's 1|S ignored — toggle on
--       unchanged);
--   C3  typing: throttled emit (once per 3 s), re-send, ends on empty text / on
--       send (StopTyping) / on focus loss, receiver TTL 6 s, toggle off = zero
--       sends (including the closing 1|T|0 when toggled off mid-signal), never
--       to a non-peer;
--   C4  reactions: payload round trip (set / remove), stored on the message
--       under a message id, malformed payloads ignored;
--   C5  long whisper: the manifest names wire id + part count + joins, the
--       pack receiver merges the parts into ONE stored line (manifest first or
--       last), and the non-pack path sends no manifest at all;
--   C6  garbage: unknown prefix, wrong version, malformed payload, wrong
--       channel, oversize, non-string — no error, no state change;
--   C7  restricted state: the W-12 seam (rt.isRestricted) answers from the
--       ADDON_RESTRICTION_STATE_CHANGED cache, the client predicates and a
--       restriction-shaped send refusal; while restricted the filters step
--       aside (whispers fall through to default chat), the channel is silent
--       and an open typing signal stops; it resumes when the state clears;
--       fail-open on a missing / throwing / secret predicate;
--   C8  combat: the whole surface runs under InCombatLockdown without a throw
--       and without calling a protected setter;
--   C9  the window + Settings: the header badge "(Uses MP)" / "(Invite)" and
--       its repaint on the presence TTL, the "typing…" line in the header and
--       the rail, the two Pack Settings toggles (off = nothing sent / a peer's
--       ack not shown) and the /mpw comm diagnostic;
--   C10 the Battle.net branch: SendGameData send, BN_CHAT_MSG_ADDON receive on
--       whatever channel the client reports, refusal paths, toggle scoping;
--   C11 incoming peer wire ids register in Send's used-wireId set, so the local
--       minter never reissues one (every Comm pairing write path: NoteIncoming
--       identity / manifest, attachIdentity, attachManifest — Ruth N1).
--
-- Run from the repo root:  lua5.1 tests/whispers_comm_spec.lua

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
local Comm = W.Comm
check(type(Comm) == "table", "Comm.lua loads into W.Comm")

-- ── The client stub: the addon-message channel + the whisper gateway ────────
local function newChatApi()
  local api = { sent = {}, prefixes = {}, whispers = {} }
  api.RegisterAddonMessagePrefix = function(prefix)
    api.prefixes[prefix] = true
    return true
  end
  api.SendAddonMessage = function(prefix, text, channel, target)
    api.sent[#api.sent + 1] = { prefix = prefix, text = text, channel = channel, target = target }
    return true
  end
  api.InChatMessagingLockdown = function()
    return api.lockdown == true
  end
  api.SendChatMessage = function(text, chatType, language, target)
    api.whispers[#api.whispers + 1] = { text = text, chatType = chatType, target = target }
  end
  return api
end

local function whisperArgs(text, name, lineID, guid)
  return text, name, "Common", nil, nil, nil, 0, 0, "", 0, lineID, guid
end

local function seedRig(opts)
  opts = opts or {}
  local api = newChatApi()
  local settings = opts.settings or {}
  local rt, clock = H.NewRuntime(W, {
    chatApi = api,
    settings = settings,
    localPlayerName = opts.localPlayerName or "Tester",
    clock = opts.clock,
  })
  Comm.Enable(rt)
  return rt, clock, api
end

-- A whisper from Alice lands through the real ingest path; returns the key.
local function incoming(rt, text, name, lineID)
  local _, info = W.Ingest.HandleEvent(rt, "CHAT_MSG_WHISPER", whisperArgs(text, name or "Alice", lineID or 1, "Player-1-1"))
  return info and info.conversationKey
end

local function deliver(rt, payload, sender)
  return Comm.HandleEvent(rt, "CHAT_MSG_ADDON", Comm.PREFIX, payload, "WHISPER", sender or "Alice")
end

local function texts(api)
  local out = {}
  for _, entry in ipairs(api.sent) do
    out[#out + 1] = entry.text
  end
  return out
end

local function countText(api, wanted)
  local n = 0
  for _, entry in ipairs(api.sent) do
    if entry.text == wanted then
      n = n + 1
    end
  end
  return n
end

-- ── Codec: every encoder round-trips through the decoder ────────────────────
do
  local hello = Comm.Decode(Comm.EncodeHello(Comm.CAPABILITY_BITS))
  check(hello ~= nil and hello.type == "hello" and hello.caps == 31, "codec: hello round trip (caps 31)")
  local fp = Comm.Fingerprint("hello there")
  check(#fp == 8 and string.match(fp, "^%x+$") ~= nil, "codec: fingerprint is 8 hex digits (" .. tostring(fp) .. ")")
  check(fp == Comm.Fingerprint("hello there") and fp ~= Comm.Fingerprint("hello there!"),
    "codec: the fingerprint is stable and text-specific")
  local id = Comm.Decode(Comm.EncodeIdentity("ab-12", "hello there"))
  check(id ~= nil and id.type == "identity" and id.wireId == "ab-12" and id.fingerprint == fp,
    "codec: identity round trip (wire id + text fingerprint)")
  local typingOn = Comm.Decode(Comm.EncodeTyping(true))
  local typingOff = Comm.Decode(Comm.EncodeTyping(false))
  check(typingOn ~= nil and typingOn.type == "typing" and typingOn.active == true, "codec: typing on")
  check(typingOff ~= nil and typingOff.type == "typing" and typingOff.active == false, "codec: typing off")
  local seen = Comm.Decode(Comm.EncodeSeen("w-7"))
  check(seen ~= nil and seen.type == "seen" and seen.wireId == "w-7", "codec: seen round trip")
  local manifest = Comm.Decode(Comm.EncodeManifest("long-1", { "AAA", "BBB", "CCC" }, "sn"))
  check(manifest ~= nil and manifest.type == "manifest" and manifest.wireId == "long-1"
    and manifest.partCount == 3 and manifest.joins == "sn", "codec: manifest round trip")
  check(manifest ~= nil and type(manifest.fingerprints) == "table" and #manifest.fingerprints == 3
    and manifest.fingerprints[2] == Comm.Fingerprint("BBB"), "codec: manifest carries each part's fingerprint")
  local reaction = Comm.Decode(Comm.EncodeReaction("set", "msg-1", "heart", "Alice"))
  check(reaction ~= nil and reaction.type == "reaction" and reaction.operation == "set"
    and reaction.messageId == "msg-1" and reaction.key == "heart" and reaction.sender == "Alice",
    "codec: reaction set round trip")
  local removed = Comm.Decode(Comm.EncodeReaction("remove", "msg-1", "heart", "Alice"))
  check(removed ~= nil and removed.operation == "remove", "codec: reaction remove round trip")
  -- Encoders refuse what the wire cannot carry.
  check(Comm.EncodeIdentity("has space", "x") == nil and Comm.EncodeIdentity("", "x") == nil,
    "codec: bad wire id refused")
  check(Comm.EncodeSeen(nil) == nil, "codec: nil wire id refused")
  check(Comm.EncodeManifest("w-1", { "only one" }, "") == nil, "codec: one-part manifest refused")
  check(Comm.EncodeManifest("w-1", { "a", "b", "c" }, "s") == nil, "codec: joins length mismatch refused")
  check(Comm.EncodeManifest("w-1", { "a", "b", "c" }, "sx") == nil, "codec: bad join char refused")
  check(Comm.EncodeManifest("w-1", { "a", "b" }, "s", nil) ~= nil, "codec: a two-part manifest encodes")
  check(Comm.EncodeReaction("bogus", "m", "heart", "Alice") == nil, "codec: unknown reaction op refused")
  check(Comm.EncodeReaction("set", "m", "", "Alice") == nil, "codec: empty emoji key refused")
  -- Decoder refusals.
  local bad = {
    "", "garbage", "1", "1|", "1|Z|1", "2|H|31", "1|H|", "1|H|x",
    "1|H|31\0garbage", "1|H| 31", "1|H|31.5",
    "1|I|", "1|I|bad id", "1|I|ab-1", "1|I|ab-1|not-a-fp", "1|I|ab-1|1234",
    "1|M|w-1|1||", "1|M|w-1|3|sn", "1|M|w-1|3|sx|aaaa0000,bbbb0000,cccc0000",
    "1|M|w-1|3|sn|aaaa0000,bbbb0000", "1|M|w-1|3|sn|zzzzzzzz,bbbb0000,cccc0000",
    "1|T|2", "1|T|", "1|S|", "1|S|bad id", "1|R|S|m|heart", "1|R|X|m|heart|Alice",
    "1|R|S|m||Alice", "1|H|31|extra", "1|R|S|m|heart|Alice|more",
  }
  for _, payload in ipairs(bad) do
    local okDecode, decoded = pcall(Comm.Decode, payload)
    check(okDecode and decoded == nil, "decoder refuses: " .. tostring(payload))
  end
  local okType = pcall(Comm.Decode, 42)
  check(okType and Comm.Decode(42) == nil and Comm.Decode(nil) == nil and Comm.Decode({}) == nil,
    "decoder refuses non-strings without throwing")
  check(Comm.Decode(string.rep("1|H|", 60)) == nil, "decoder refuses an oversize payload")
end

-- ── C1: presence — the hello handshake, the TTL, the plain-text fallback ────
do
  local rt, clock, api = seedRig()
  local key = incoming(rt, "hey", "Alice", 1)
  check(key ~= nil, "C1: a whisper from Alice seeds a conversation")
  check(api.prefixes[Comm.PREFIX] == true, "C1: Comm.Enable registered the MPWH prefix")

  -- No presence before any answer.
  check(Comm.IsPeerKey(rt, key) == false, "C1: no presence before the handshake")

  -- Our hello goes out on the channel to the contact.
  api.sent = {}
  local sentHello = Comm.Hello(rt, key)
  check(sentHello == true, "C1: Comm.Hello sends")
  check(#api.sent == 1 and api.sent[1].prefix == "MPWH" and api.sent[1].text == "1|H|31"
    and api.sent[1].channel == "WHISPER" and api.sent[1].target == "Alice",
    "C1: the hello is 1|H|31 on MPWH, channel WHISPER, to Alice")
  -- A second hello inside the interval is throttled.
  check(Comm.Hello(rt, key) == false and #api.sent == 1, "C1: a second hello inside HELLO_INTERVAL is not sent")

  -- The contact's own hello answers: the badge turns on, and we answer once.
  api.sent = {}
  check(deliver(rt, "1|H|31", "Alice") == true, "C1: Alice's hello is accepted")
  check(Comm.IsPeerKey(rt, key) == true, "C1: Alice is a pack peer after her hello (the (Uses MP) badge)")
  check(#api.sent == 1 and api.sent[1].text == "1|H|31", "C1: we answer her hello once")
  check(Comm.PresenceRemaining(rt, key) > 0 and Comm.PresenceRemaining(rt, key) <= Comm.PRESENCE_TTL,
    "C1: presence is inside the TTL")
  -- A repeated hello inside HELLO_INTERVAL does not ping-pong.
  api.sent = {}
  check(Comm.Hello(rt, key) == false, "C1: no hello to a live peer")
  check(deliver(rt, "1|H|31", "Alice") == true, "C1: a repeated hello is still accepted")
  check(#api.sent == 0, "C1: a repeated hello inside the interval gets no second answer")

  -- Silence: the TTL expires and the contact stops counting as a pack user.
  clock.now = clock.now + Comm.PRESENCE_TTL + 1
  check(Comm.IsPeerKey(rt, key) == false, "C1: presence expires after PRESENCE_TTL of silence")
  check(Comm.PresenceRemaining(rt, key) == 0, "C1: an expired presence has no time remaining")
  -- Any well-formed payload from her refreshes it.
  check(deliver(rt, Comm.EncodeTyping(true), "Alice") == true, "C1: a payload after expiry is accepted")
  check(Comm.IsPeerKey(rt, key) == true, "C1: any well-formed payload proves the peer again")

  -- The plain-text fallback: a contact who does NOT run the pack gets the
  -- plain whisper and nothing else. A stranger sends no identity / manifest /
  -- typing / receipt payload — only the one hello probe.
  local rt2, _, api2 = seedRig()
  local bobKey = incoming(rt2, "hi", "Bob", 2)
  api2.sent = {}
  local okPlain = W.Send.Handle(rt2, {
    conversationKey = bobKey, channel = "WOW", target = "Bob", displayName = "Bob",
    guid = "Player-1-2", text = "plain whisper",
  })
  check(okPlain == true and #api2.whispers == 1 and api2.whispers[1].text == "plain whisper",
    "C1: the whisper to a non-pack contact goes out as the plain chat whisper")
  check(countText(api2, "1|H|31") == 1, "C1: the non-pack contact gets the one hello probe")
  local identitySent = false
  for _, entry in ipairs(api2.sent) do
    if string.sub(entry.text, 1, 4) == "1|I|" then identitySent = true end
  end
  check(identitySent == false, "C1: no identity payload to a non-pack contact")
  api2.sent = {}
  check(Comm.OnComposerText(rt2, bobKey, "typing to bob") == false and #api2.sent == 0,
    "C1: no typing payload to a non-pack contact")
  check(Comm.OnConversationRead(rt2, bobKey) == false and #api2.sent == 0,
    "C1: no Seen receipt to a non-pack contact")
end

-- ── C2: true Seen receipts ──────────────────────────────────────────────────
do
  -- Receiver side: a peer's identity names the incoming line; reading it
  -- sends ONE receipt back for that wire id.
  local rt, clock, api = seedRig()
  local key = incoming(rt, "first", "Alice", 1)
  deliver(rt, "1|H|31", "Alice")
  api.sent = {}
  check(deliver(rt, Comm.EncodeIdentity("alice-1", "read me"), "Alice") == true,
    "C2: Alice's identity payload is accepted")
  local _, info = W.Ingest.HandleEvent(rt, "CHAT_MSG_WHISPER", whisperArgs("read me", "Alice", 2, "Player-1-1"))
  local conversation = W.Store.Find(rt.store, key)
  local line = conversation.messages[#conversation.messages]
  check(line.text == "read me" and line.wireId == "alice-1",
    "C2: the identity payload stamps the incoming line with its wire id")

  check(Comm.OnConversationRead(rt, key) == true, "C2: reading the thread sends a receipt")
  check(#api.sent == 1 and api.sent[1].text == "1|S|alice-1" and api.sent[1].target == "Alice",
    "C2: the receipt is 1|S|alice-1 to Alice")
  check(line.receiptSentAt ~= nil, "C2: the acknowledged line records receiptSentAt")
  check(Comm.OnConversationRead(rt, key) == false and #api.sent == 1,
    "C2: a second read sends nothing (best effort, no storm)")

  -- A second peer line (identity then whisper) is acknowledged next.
  check(deliver(rt, Comm.EncodeIdentity("alice-2", "and this"), "Alice") == true,
    "C2: a second identity is accepted")
  W.Ingest.HandleEvent(rt, "CHAT_MSG_WHISPER", whisperArgs("and this", "Alice", 3, "Player-1-1"))
  check(Comm.OnConversationRead(rt, key) == true and #api.sent == 2 and api.sent[2].text == "1|S|alice-2",
    "C2: the newest un-receipted line is acknowledged next")

  -- An identity for a DIFFERENT text than the next whisper never mis-stamps it.
  check(deliver(rt, Comm.EncodeIdentity("alice-stale", "never sent"), "Alice") == true,
    "C2: an identity for a text that never arrives is queued")
  W.Ingest.HandleEvent(rt, "CHAT_MSG_WHISPER", whisperArgs("unrelated line", "Alice", 4, "Player-1-1"))
  local unpaired = W.Store.Find(rt.store, key).messages
  unpaired = unpaired[#unpaired]
  check(unpaired.wireId == nil, "C2: the fingerprint stops an identity pairing with the wrong whisper")

  -- With the toggle off: nothing is sent on the channel for receipts.
  rt.accountState.settings.trueSeenReceipts = false
  check(deliver(rt, Comm.EncodeIdentity("alice-3", "third"), "Alice") == true,
    "C2: identity still accepted with receipts off")
  W.Ingest.HandleEvent(rt, "CHAT_MSG_WHISPER", whisperArgs("third", "Alice", 5, "Player-1-1"))
  local sentBefore = #api.sent
  check(Comm.OnConversationRead(rt, key) == false and #api.sent == sentBefore,
    "C2: trueSeenReceipts off sends zero receipts")
  rt.accountState.settings.trueSeenReceipts = true

  -- Sender side: the peer's ack marks our outgoing line seen — and with no ack
  -- there is no true receipt at all (today's local inference is the window's
  -- own fallback for contacts without the pack; see C9).
  local rt3, clock3, api3 = seedRig()
  local akey = incoming(rt3, "hello", "Alice", 1)
  deliver(rt3, "1|H|31", "Alice")
  api3.sent = {}
  local okSend = W.Send.Handle(rt3, {
    conversationKey = akey, channel = "WOW", target = "Alice", displayName = "Alice",
    guid = "Player-1-1", text = "did you see this?",
  })
  local outConversation = W.Store.Find(rt3.store, akey)
  check(okSend == true, "C2: the whisper to the peer sends")
  check(countText(api3, "1|H|31") == 0, "C2: no hello to a live peer")
  -- The sender announces the wire id first (the identity payload is sent
  -- before the whisper's echo arrives: the Send path mints it).
  local announced
  for _, entry in ipairs(api3.sent) do
    local decoded = Comm.Decode(entry.text)
    if decoded ~= nil and decoded.type == "identity" then announced = decoded end
  end
  check(announced ~= nil and announced.fingerprint == Comm.Fingerprint("did you see this?"),
    "C2: the sender announced the outgoing wire id with the text's fingerprint")
  local pending = rt3.pendingOutgoing and rt3.pendingOutgoing[akey] and rt3.pendingOutgoing[akey][1]
  check(announced ~= nil and pending ~= nil and pending.wireId == announced.wireId,
    "C2: the announced wire id is the send's own (the pending entry's)")

  -- Append the outgoing line as the echo would (the chat path is unchanged).
  local out = {
    id = "out-1", direction = "out", kind = "user", text = "did you see this?",
    sentAt = clock3.now, channel = "WOW", wireId = "wire-out-1",
  }
  W.Store.AppendOutgoing(rt3.store, akey, out)
  check(out.seenAt == nil, "C2: no ack yet, no true receipt")
  clock3.now = clock3.now + 5
  local ackTime = clock3.now
  check(deliver(rt3, "1|S|wire-out-1", "Alice") == true, "C2: Alice's Seen ack is accepted")
  check(out.seenAt == ackTime, "C2: the ack stamps seenAt on the outgoing line")
  -- A later ack for an unknown wire id changes nothing.
  check(deliver(rt3, "1|S|nope-9", "Alice") == true and out.seenAt == ackTime,
    "C2: an ack for an unknown wire id is a no-op")

  -- The toggle both ways, end to end on the wire. OFF = nothing sent on the
  -- channel for receipts: no 1|I per whisper, and a peer's 1|S is ignored (does
  -- not move Seen). ON = the identity frame and the ack work as before.
  local rtOff, clockOff, apiOff = seedRig({ settings = { trueSeenReceipts = false } })
  local offKey = incoming(rtOff, "hello", "Alice", 1)
  deliver(rtOff, "1|H|31", "Alice")
  apiOff.sent = {}
  local okOff = W.Send.Handle(rtOff, {
    conversationKey = offKey, channel = "WOW", target = "Alice", displayName = "Alice",
    guid = "Player-1-1", text = "with receipts off",
  })
  check(okOff == true and #apiOff.whispers == 1, "C2: with receipts off the whisper still goes out as plain chat")
  local offIdentity = 0
  for _, entry in ipairs(apiOff.sent) do
    if string.sub(entry.text, 1, 4) == "1|I|" then offIdentity = offIdentity + 1 end
  end
  check(offIdentity == 0, "C2: trueSeenReceipts off sends zero 1|I identity frames (off = nothing sent for receipts)")
  check(#apiOff.sent == 0, "C2: trueSeenReceipts off sends nothing at all on the channel to a live peer")
  local offOut = {
    id = "off-out-1", direction = "out", kind = "user", text = "with receipts off",
    sentAt = clockOff.now, channel = "WOW", wireId = "wire-off-1",
  }
  check(offOut.seenAt == nil, "C2: (precondition) the outgoing line starts unseen")
  W.Store.AppendOutgoing(rtOff.store, offKey, offOut)
  check(deliver(rtOff, "1|S|wire-off-1", "Alice") == true,
    "C2: a peer's ack is still accepted (and ignored) with receipts off")
  check(offOut.seenAt == nil, "C2: trueSeenReceipts off — a peer's 1|S does not move Seen")
  check(Comm.MarkSeen(rtOff, offKey, "wire-off-1", clockOff.now) == 0,
    "C2: Comm.MarkSeen itself refuses to stamp Seen while the toggle is off")
  clockOff.now = clockOff.now + 5
  local onTime = clockOff.now
  rtOff.accountState.settings.trueSeenReceipts = true
  apiOff.sent = {}
  local okOn = W.Send.Handle(rtOff, {
    conversationKey = offKey, channel = "WOW", target = "Alice", displayName = "Alice",
    guid = "Player-1-1", text = "with receipts back on",
  })
  local onIdentity = 0
  for _, entry in ipairs(apiOff.sent) do
    local decoded = Comm.Decode(entry.text)
    if decoded ~= nil and decoded.type == "identity"
      and decoded.fingerprint == Comm.Fingerprint("with receipts back on") then
      onIdentity = onIdentity + 1
    end
  end
  check(okOn == true and onIdentity == 1, "C2: toggle on sends the 1|I identity frame again (unchanged)")
  check(deliver(rtOff, "1|S|wire-off-1", "Alice") == true and offOut.seenAt == onTime,
    "C2: toggle on, the peer's 1|S stamps Seen again (unchanged)")
end

-- ── C3: typing indicators ───────────────────────────────────────────────────
do
  local rt, clock, api = seedRig()
  local key = incoming(rt, "hey", "Alice", 1)
  deliver(rt, "1|H|31", "Alice")
  api.sent = {}

  -- Throttled emit: one "typing" per TYPING_RESEND_INTERVAL while typing.
  check(Comm.OnComposerText(rt, key, "h") == true, "C3: the first keystroke emits typing")
  check(#api.sent == 1 and api.sent[1].text == "1|T|1", "C3: the signal is 1|T|1")
  check(Comm.OnComposerText(rt, key, "he") == false and #api.sent == 1,
    "C3: a second keystroke inside 3 s is throttled")
  clock.now = clock.now + Comm.TYPING_RESEND_INTERVAL + 0.5
  check(Comm.OnComposerText(rt, key, "hello") == true and #api.sent == 2 and api.sent[2].text == "1|T|1",
    "C3: after the resend interval it emits again")
  -- Ending the text sends the stop.
  check(Comm.OnComposerText(rt, key, "") == true and #api.sent == 3 and api.sent[3].text == "1|T|0",
    "C3: emptying the box sends 1|T|0")
  check(Comm.OnComposerText(rt, key, "") == false and #api.sent == 3,
    "C3: an already-stopped box sends nothing more")

  -- Ends on send (StopTyping).
  clock.now = clock.now + 10
  check(Comm.OnComposerText(rt, key, "almost done") == true and #api.sent == 4,
    "C3: typing starts again")
  check(Comm.StopTyping(rt) == true and #api.sent == 5 and api.sent[5].text == "1|T|0",
    "C3: StopTyping (send / focus loss) sends one 1|T|0")
  check(Comm.StopTyping(rt) == false and #api.sent == 5, "C3: a second StopTyping sends nothing")

  -- A slash command is not typing.
  clock.now = clock.now + 10
  check(Comm.OnComposerText(rt, key, "/wm hide") == false and #api.sent == 5,
    "C3: a slash command does not emit typing")

  -- Receiver side: the signal shows for TYPING_TTL and expires on its own.
  check(deliver(rt, "1|T|1", "Alice") == true, "C3: Alice's typing signal is accepted")
  check(Comm.IsTyping(rt, key) == true, "C3: IsTyping is true inside the TTL")
  clock.now = clock.now + Comm.TYPING_TTL - 1
  check(Comm.IsTyping(rt, key) == true, "C3: still typing one second before the TTL")
  clock.now = clock.now + 2
  check(Comm.IsTyping(rt, key) == false, "C3: the typing signal expires after TYPING_TTL")
  check(deliver(rt, "1|T|1", "Alice") == true and Comm.IsTyping(rt, key) == true,
    "C3: typing again is accepted")
  check(deliver(rt, "1|T|0", "Alice") == true and Comm.IsTyping(rt, key) == false,
    "C3: the stopped payload ends it at once")

  -- Toggle off: zero sends on the channel for typing.
  local rtOff, _, apiOff = seedRig({ settings = { typingIndicators = false } })
  local offKey = incoming(rtOff, "hi", "Alice", 1)
  deliver(rtOff, "1|H|31", "Alice")
  apiOff.sent = {}
  for index = 1, 6 do
    Comm.OnComposerText(rtOff, offKey, "typing with the toggle off " .. index)
  end
  check(#apiOff.sent == 0, "C3: typingIndicators off = zero sends on the channel")

  -- Toggled off WHILE a typing signal is open: the closing 1|T|0 is not sent
  -- either (off = nothing sent; the receiver's 6 s TTL ends the word), and
  -- StopTyping stays silent too. The local state still clears.
  local rtMid, _, apiMid = seedRig()
  local midKey = incoming(rtMid, "hi", "Alice", 1)
  deliver(rtMid, "1|H|31", "Alice")
  apiMid.sent = {}
  check(Comm.OnComposerText(rtMid, midKey, "typing") == true and #apiMid.sent == 1,
    "C3: typing starts while the toggle is on")
  rtMid.accountState.settings.typingIndicators = false
  check(Comm.OnComposerText(rtMid, midKey, "") == false and #apiMid.sent == 1,
    "C3: toggled off mid-typing, emptying the box sends no 1|T|0")
  check(rtMid.commTypingOut.active == false, "C3: the local typing state still clears")
  rtMid.accountState.settings.typingIndicators = true
  clock.now = clock.now + 10
  check(Comm.OnComposerText(rtMid, midKey, "again") == true and #apiMid.sent == 2,
    "C3: typing starts again with the toggle back on")
  rtMid.accountState.settings.typingIndicators = false
  check(Comm.StopTyping(rtMid) == false and #apiMid.sent == 2,
    "C3: toggled off mid-typing, StopTyping sends no 1|T|0")
  check(rtMid.commTypingOut.active == false, "C3: StopTyping still clears the local typing state")
end

-- ── C4: reactions — payload round trip + stored against the message id ──────
do
  local rt, _, api = seedRig()
  local key = incoming(rt, "react to this", "Alice", 1)
  deliver(rt, "1|H|31", "Alice")
  local conversation = W.Store.Find(rt.store, key)
  local message = conversation.messages[#conversation.messages]
  message.wireId = "msg-wire-1"
  api.sent = {}

  -- Ours: payload out, stored locally under our own sender token.
  check(Comm.SendReaction(rt, key, "msg-wire-1", "heart", "set") == true, "C4: SendReaction sends")
  check(#api.sent == 1 and api.sent[1].text == "1|R|S|msg-wire-1|heart|Tester",
    "C4: the payload is 1|R|S|<id>|<key>|<sender> (got " .. tostring(api.sent[1] and api.sent[1].text) .. ")")
  check(type(message.reactions) == "table" and message.reactions["Tester"] == "heart",
    "C4: the reaction is stored on the message under its sender")

  -- Theirs: an incoming reaction lands on the same message.
  check(deliver(rt, "1|R|S|msg-wire-1|joy|Alice", "Alice") == true, "C4: Alice's reaction is accepted")
  check(message.reactions["Alice"] == "joy", "C4: Alice's reaction is stored beside ours")
  check(deliver(rt, "1|R|D|msg-wire-1|joy|Alice", "Alice") == true, "C4: her remove is accepted")
  check(message.reactions["Alice"] == nil and message.reactions["Tester"] == "heart",
    "C4: remove clears only that sender's reaction")

  -- A reaction for a message we do not hold changes nothing.
  check(deliver(rt, "1|R|S|missing-id|joy|Alice", "Alice") == true, "C4: an unknown message id is accepted")
  check(message.reactions["Alice"] == nil, "C4: an unknown message id stores nothing")

  -- Malformed payloads: no state change, never an error. (A spaced
  -- sender is NOT malformed any more — B-04: "Al ice" is a
  -- "First Surname" token; see whispers_names_spec N1/N1b.)
  local sentBefore = #api.sent
  for _, garbage in ipairs({ "1|R|S|msg-wire-1||Alice", "1|R|S|msg-wire-1|joy", "1|R|Q|msg-wire-1|joy|Alice",
    "1|R|S|msg-wire-1|joy|Al|ice", "9|R|S|msg-wire-1|joy|Alice", "1|R|S|msg-wire-1|joy|Alice|x" }) do
    local ok, result = pcall(deliver, rt, garbage, "Alice")
    check(ok and result == false, "C4: malformed reaction ignored: " .. garbage)
  end
  check(message.reactions["Alice"] == nil and #api.sent == sentBefore,
    "C4: malformed reactions leave the store and the channel untouched")
end

-- ── C5: long whisper reassembly ─────────────────────────────────────────────
do
  -- Sender: a long whisper to a KNOWN PEER announces a manifest AND still
  -- sends the plain whisper parts.
  local rt, _, api = seedRig()
  local key = incoming(rt, "hi", "Alice", 1)
  deliver(rt, "1|H|31", "Alice")
  api.sent = {}
  api.whispers = {}
  local longText = "first part " .. string.rep("x", 240) .. " second part " .. string.rep("y", 80)
  local okLong = W.Send.Handle(rt, {
    conversationKey = key, channel = "WOW", target = "Alice", displayName = "Alice",
    guid = "Player-1-1", text = longText,
  })
  check(okLong == true and #api.whispers >= 2, "C5: the long whisper still goes out as plain whispers")
  local manifestText
  for _, entry in ipairs(api.sent) do
    if string.sub(entry.text, 1, 4) == "1|M|" then manifestText = entry.text end
  end
  check(manifestText ~= nil, "C5: the pack peer receives the long-whisper manifest")
  local decoded = Comm.Decode(manifestText)
  check(decoded ~= nil and decoded.partCount == #api.whispers,
    "C5: the manifest's part count equals the whispers sent (" .. tostring(decoded and decoded.partCount) .. ")")
  check(decoded ~= nil and #decoded.joins == decoded.partCount - 1, "C5: one join char per part after the first")

  -- Receipts off: the manifest still goes to the known peer (the merge is its
  -- own feature and carries its own wire id) — 1|I is the only payload the
  -- trueSeenReceipts toggle gates, and it never rides a long whisper anyway.
  local rtLongOff, _, apiLongOff = seedRig({ settings = { trueSeenReceipts = false } })
  local longOffKey = incoming(rtLongOff, "hi", "Alice", 1)
  deliver(rtLongOff, "1|H|31", "Alice")
  apiLongOff.sent = {}
  apiLongOff.whispers = {}
  local okLongOff = W.Send.Handle(rtLongOff, {
    conversationKey = longOffKey, channel = "WOW", target = "Alice", displayName = "Alice",
    guid = "Player-1-1", text = longText,
  })
  local longOffManifests, longOffIdentities = 0, 0
  for _, entry in ipairs(apiLongOff.sent) do
    if string.sub(entry.text, 1, 4) == "1|M|" then longOffManifests = longOffManifests + 1 end
    if string.sub(entry.text, 1, 4) == "1|I|" then longOffIdentities = longOffIdentities + 1 end
  end
  check(okLongOff == true and longOffManifests == 1 and #apiLongOff.whispers >= 2,
    "C5: with receipts off the long-whisper manifest still goes to the pack peer")
  check(longOffIdentities == 0, "C5: with receipts off the long whisper carries no 1|I")

  -- Non-pack recipient: the plain parts only, no manifest.
  local rtPlain, _, apiPlain = seedRig()
  local pkey = incoming(rtPlain, "hi", "Bob", 1)
  apiPlain.sent = {}
  local okPlainLong = W.Send.Handle(rtPlain, {
    conversationKey = pkey, channel = "WOW", target = "Bob", displayName = "Bob",
    guid = "Player-1-2", text = longText,
  })
  check(okPlainLong == true and #apiPlain.whispers >= 2, "C5: the non-pack recipient gets the plain parts")
  for _, entry in ipairs(apiPlain.sent) do
    check(string.sub(entry.text, 1, 4) ~= "1|M|", "C5: no manifest to a non-pack recipient")
  end

  -- Receiver, manifest FIRST: three whispers merge into ONE stored line.
  local rtIn, _, apiIn = seedRig()
  local inKey = incoming(rtIn, "warm up", "Alice", 1)
  deliver(rtIn, "1|H|31", "Alice")
  local before = #W.Store.Find(rtIn.store, inKey).messages
  check(deliver(rtIn, Comm.EncodeManifest("peer-long-1", { "AAA", "BBB", "CCC" }, "sn"), "Alice") == true,
    "C5: the manifest is accepted")
  W.Ingest.HandleEvent(rtIn, "CHAT_MSG_WHISPER", whisperArgs("AAA", "Alice", 10, "Player-1-1"))
  W.Ingest.HandleEvent(rtIn, "CHAT_MSG_WHISPER", whisperArgs("BBB", "Alice", 11, "Player-1-1"))
  local conv = W.Store.Find(rtIn.store, inKey)
  check(#conv.messages == before + 2, "C5: two parts stored so far, not merged yet")
  W.Ingest.HandleEvent(rtIn, "CHAT_MSG_WHISPER", whisperArgs("CCC", "Alice", 12, "Player-1-1"))
  conv = W.Store.Find(rtIn.store, inKey)
  check(#conv.messages == before + 1, "C5: the third part merges the three into ONE stored line")
  local merged = conv.messages[#conv.messages]
  check(merged.text == "AAA BBBCCC", "C5: the merged text re-applies the joins (got " .. tostring(merged.text) .. ")")
  check(merged.partCount == 3 and merged.wireId == "peer-long-1" and merged.partIndex == 1,
    "C5: the merged line keeps the wire id and part count")
  check(conv.lastPreview == "AAA BBBCCC", "C5: the conversation preview follows the merged text")
  check(apiIn.sent ~= nil, "C5: (sanity) the receiver holds its own channel state")

  -- Receiver, manifest LAST: the whispers land first, the manifest pairs back.
  local rtBack, _, _ = seedRig()
  local backKey = incoming(rtBack, "warm up", "Alice", 1)
  deliver(rtBack, "1|H|31", "Alice")
  local backBefore = #W.Store.Find(rtBack.store, backKey).messages
  W.Ingest.HandleEvent(rtBack, "CHAT_MSG_WHISPER", whisperArgs("one", "Alice", 20, "Player-1-1"))
  W.Ingest.HandleEvent(rtBack, "CHAT_MSG_WHISPER", whisperArgs("two", "Alice", 21, "Player-1-1"))
  check(#W.Store.Find(rtBack.store, backKey).messages == backBefore + 2,
    "C5: the parts are stored separately before the manifest")
  check(deliver(rtBack, Comm.EncodeManifest("peer-long-2", { "one", "two" }, "s"), "Alice") == true,
    "C5: a late manifest is accepted")
  local backConv = W.Store.Find(rtBack.store, backKey)
  check(#backConv.messages == backBefore + 1, "C5: the late manifest merges the two lines back into ONE")
  check(backConv.messages[#backConv.messages].text == "one two",
    "C5: the late merge joins with a space (got " .. tostring(backConv.messages[#backConv.messages].text) .. ")")

  -- A manifest with no matching parts is a pending expectation only: the first
  -- whisper that matches it is stamped, and nothing merges until all are in.
  local rtMiss, _, _ = seedRig()
  local missKey = incoming(rtMiss, "hi", "Alice", 1)
  deliver(rtMiss, "1|H|31", "Alice")
  deliver(rtMiss, Comm.EncodeManifest("peer-long-3", { "lonely", "part-b", "part-c" }, "ss"), "Alice")
  W.Ingest.HandleEvent(rtMiss, "CHAT_MSG_WHISPER", whisperArgs("lonely", "Alice", 30, "Player-1-1"))
  local missConv = W.Store.Find(rtMiss.store, missKey)
  local lonely = missConv.messages[#missConv.messages]
  check(lonely.partIndex == 1 and lonely.partCount == 3, "C5: an incomplete manifest only stamps the first part")
  check(#missConv.messages >= 2, "C5: nothing merges until every part is in")
end

-- ── C6: unknown prefix / wrong version / garbage — silent, no state change ──
do
  local rt, _, api = seedRig()
  local key = incoming(rt, "hi", "Alice", 1)
  api.sent = {}
  local statsBefore = {}
  for name, value in pairs(rt.commStats) do statsBefore[name] = value end

  local function unchanged(label)
    check(Comm.IsPeerKey(rt, key) == false, "C6: no presence change from " .. label)
    check(Comm.IsTyping(rt, key) == false, "C6: no typing change from " .. label)
    local conv = W.Store.Find(rt.store, key)
    local last = conv.messages[#conv.messages]
    check(last.seenAt == nil and last.wireId == nil, "C6: no Seen or pairing change from " .. label)
  end

  local cases = {
    { "unknown prefix", "XXXX", "1|H|31", "WHISPER" },
    { "wrong version", Comm.PREFIX, "2|H|31", "WHISPER" },
    { "garbage payload", Comm.PREFIX, "%%%%", "WHISPER" },
    { "empty payload", Comm.PREFIX, "", "WHISPER" },
    { "oversize payload", Comm.PREFIX, string.rep("1|H|", 80), "WHISPER" },
    { "wrong channel", Comm.PREFIX, "1|H|31", "PARTY" },
    { "hello as a number", Comm.PREFIX, 12345, "WHISPER" },
  }
  for _, case in ipairs(cases) do
    local ok, result = pcall(Comm.HandleEvent, rt, "CHAT_MSG_ADDON", case[2], case[3], case[4], "Alice")
    check(ok and result == false, "C6: " .. case[1] .. " returns false and never throws")
    unchanged(case[1])
  end
  -- A payload from an unknown sender: no conversation key resolves → ignored.
  local okUnknown, unknownResult = pcall(Comm.HandleEvent, rt, "CHAT_MSG_ADDON", Comm.PREFIX, "1|H|31", "WHISPER", "")
  check(okUnknown and unknownResult == false, "C6: an empty sender is ignored")
  -- A secret payload (restricted content) is dropped unmeasured, never inspected.
  local secret = {}
  _G.issecretvalue = function(value) return value == secret end
  local okSecret, secretResult = pcall(Comm.HandleEvent, rt, "CHAT_MSG_ADDON", Comm.PREFIX, secret, "WHISPER", "Alice")
  _G.issecretvalue = nil
  check(okSecret and secretResult == false, "C6: a secret payload is dropped without being measured")
  unchanged("a secret payload")
  -- The counters recorded the drops without raising.
  check((rt.commStats.unknownPrefix or 0) >= 1, "C6: unknown prefix counted")
  check((rt.commStats.malformed or 0) >= 2, "C6: malformed payloads counted")
  check((rt.commStats.ignoredChannel or 0) >= 1, "C6: wrong channel counted")
  check(#api.sent == 0, "C6: nothing was sent back to a garbage payload")
end

-- ── C7: restricted state — step aside, then resume ──────────────────────────
do
  local filterAdds, filterRemoves = 0, 0
  _G.ChatFrameUtil = {
    AddMessageEventFilter = function() filterAdds = filterAdds + 1 end,
    RemoveMessageEventFilter = function() filterRemoves = filterRemoves + 1 end,
  }
  local rt, _, api = seedRig({ settings = { hideFromDefaultChat = true } })
  local key = incoming(rt, "hi", "Alice", 1)
  deliver(rt, "1|H|31", "Alice")
  W.Filters.Sync(rt)
  check(W.Filters.AreRegistered() == true, "C7: precondition — hiding on, filters registered, not restricted")
  check(rt.isRestricted() == false, "C7: rt.isRestricted reads false on an unrestricted client")

  -- The event arrives: Chat restriction Active (Enum state 2). The seam
  -- answers, the filters step aside (whispers fall through to default chat).
  check(Comm.HandleEvent(rt, "ADDON_RESTRICTION_STATE_CHANGED", 5, 2) == true,
    "C7: ADDON_RESTRICTION_STATE_CHANGED is handled")
  check(rt.isRestricted() == true, "C7: rt.isRestricted reads true while the Chat restriction is Active")
  check(W.Filters.AreRegistered() == false, "C7: restricted — the filters unregister (whispers fall through to default chat)")
  check(rt.isHidingWhispers() == false, "C7: rt.isHidingWhispers follows")

  -- While restricted: nothing on the channel.
  api.sent = {}
  check(Comm.Hello(rt, key) == false, "C7: no hello while restricted")
  check(Comm.OnComposerText(rt, key, "typing while restricted") == false and #api.sent == 0,
    "C7: no typing payload while restricted")
  check(Comm.SendReaction(rt, key, "any-id", "heart", "set") == false and #api.sent == 0,
    "C7: no reaction payload while restricted")

  -- A typing signal already open ends when the channel goes restricted.
  local rt2, _, api2 = seedRig()
  local key2 = incoming(rt2, "hi", "Alice", 1)
  deliver(rt2, "1|H|31", "Alice")
  api2.sent = {}
  check(Comm.OnComposerText(rt2, key2, "before") == true and #api2.sent == 1, "C7: typing starts while unrestricted")
  Comm.HandleEvent(rt2, "ADDON_RESTRICTION_STATE_CHANGED", 1, 2)
  check(rt2.isRestricted() == true, "C7: an Encounter restriction restricts too")
  check(rt2.commTypingOut.active == false, "C7: an open typing signal is dropped when restricted")

  -- Resume: Inactive (0) — filters re-register, the channel speaks again.
  check(Comm.HandleEvent(rt, "ADDON_RESTRICTION_STATE_CHANGED", 5, 0) == true, "C7: the Inactive transition is handled")
  check(rt.isRestricted() == false, "C7: rt.isRestricted reads false again")
  check(W.Filters.AreRegistered() == true, "C7: the filters re-register (resumed)")
  api.sent = {}
  check(Comm.OnComposerText(rt, key, "after") == true and #api.sent == 1 and api.sent[1].text == "1|T|1",
    "C7: the channel resumes after the restriction clears")

  -- The client's own chat-lockdown predicate.
  local rt3, _, api3 = seedRig()
  local key3 = incoming(rt3, "hi", "Alice", 1)
  local lockApi = api3
  lockApi.lockdown = true
  check(rt3.isRestricted() == true, "C7: InChatMessagingLockdown true reads restricted")
  lockApi.lockdown = false
  check(rt3.isRestricted() == false, "C7: InChatMessagingLockdown false reads not restricted")

  -- C_RestrictedActions when the client exposes it (a 12.0-style predicate).
  _G.C_RestrictedActions = { IsAddOnRestrictionActive = function(restrictionType) return restrictionType == 3 end }
  check(rt3.isRestricted() == true, "C7: C_RestrictedActions.IsAddOnRestrictionActive reads restricted")
  _G.C_RestrictedActions = { IsAddOnRestrictionActive = function() error("boom") end }
  check(rt3.isRestricted() == false, "C7: a throwing restriction predicate fails OPEN (not restricted)")
  _G.C_RestrictedActions = nil

  -- A throwing InChatMessagingLockdown fails open too.
  local rt4, _, api4 = seedRig()
  api4.InChatMessagingLockdown = function() error("no such api") end
  check(rt4.isRestricted() == false, "C7: a throwing InChatMessagingLockdown fails OPEN")

  -- A client refusing a send with a restriction-shaped error is a real
  -- restricted signal — held for RESTRICTED_HOLD_SECONDS, then it clears.
  local rt5, clock5, api5 = seedRig()
  local key5 = incoming(rt5, "hi", "Alice", 1)
  api5.SendAddonMessage = function() error("Addon messages are restricted in this content") end
  api5.RegisterAddonMessagePrefix = function() return true end
  check(Comm.SendPayload(rt5, "Alice", "1|H|31") == false, "C7: the refused send fails")
  check(rt5.isRestricted() == true, "C7: a restriction-shaped refusal holds the restricted state")
  clock5.now = clock5.now + Comm.RESTRICTED_HOLD_SECONDS + 1
  check(rt5.isRestricted() == false, "C7: the hold expires and the channel may try again")

  -- A non-restriction send error changes nothing (still fail-open).
  local rt6, _, api6 = seedRig()
  api6.SendAddonMessage = function() error("some other client error") end
  api6.RegisterAddonMessagePrefix = function() return true end
  check(Comm.SendPayload(rt6, "Alice", "1|H|31") == false, "C7: the failing send returns false")
  check(rt6.isRestricted() == false, "C7: a plain send error does not read as restricted")

  _G.ChatFrameUtil = nil
end

-- ── C8: combat — no protected call, nothing throws ──────────────────────────
do
  local rt, clock, api = seedRig()
  local key = incoming(rt, "hi", "Alice", 1)
  deliver(rt, "1|H|31", "Alice")
  local protectedCalls = 0
  _G.InCombatLockdown = function() return true end
  _G.SetPropagateKeyboardInput = function() protectedCalls = protectedCalls + 1 end
  _G.C_ChatInfo = api
  local okAll, errAll = pcall(function()
    Comm.Hello(rt, key)
    Comm.OnComposerText(rt, key, "typing in combat")
    Comm.StopTyping(rt)
    Comm.OnConversationRead(rt, key)
    Comm.SendReaction(rt, key, "x-1", "heart", "set")
    deliver(rt, "1|T|1", "Alice")
    deliver(rt, "1|H|31", "Alice")
    deliver(rt, "1|S|some-id", "Alice")
    deliver(rt, "1|R|S|m|joy|Alice", "Alice")
    deliver(rt, "garbage", "Alice")
    Comm.HandleEvent(rt, "ADDON_RESTRICTION_STATE_CHANGED", 5, 2)
    Comm.HandleEvent(rt, "ADDON_RESTRICTION_STATE_CHANGED", 5, 0)
    Comm.StatusLines(rt)
  end)
  check(okAll, "C8: the whole comm surface runs under InCombatLockdown without a throw: " .. tostring(errAll))
  check(protectedCalls == 0, "C8: no protected setter was called in combat")
  _G.InCombatLockdown = nil
  _G.SetPropagateKeyboardInput = nil
  _G.C_ChatInfo = nil
  check(type(Comm.StatusLines(rt)) == "table", "C8: StatusLines answers a table")
  local printed = false
  pkg.printed = {}
  W.runtime = rt
  _G.SLASH_MPW1 = nil
  _G.SLASH_WM1 = nil
  W.RegisterSlash()
  W.Slash("comm")
  for _, line in ipairs(pkg.printed) do
    if line:find("comm channel: MPWH v1", 1, true) then printed = true end
  end
  check(printed, "C8: /mpw comm prints the comm status line")
  W.runtime = nil
end

-- ── C10: the Battle.net branch — send, receive, any client channel ──────────
-- Ruth's N5: this branch had zero pins and required channel == "WHISPER" on
-- BN_CHAT_MSG_ADDON. The BN event is its own event (game data, not a chat
-- channel), so the client's reported channel is not a filter there — the
-- prefix is the gate; a CHAT_MSG_ADDON still needs channel WHISPER (C6).
do
  local rt, clock, api = seedRig()
  rt.bnetApi = {
    GetAccountInfoByID = function(id)
      if id == 14 then
        return {
          bnetAccountID = 14, battleTag = "Bob#1234", isOnline = true,
          gameAccountInfo = { gameAccountID = 4242, characterName = "Bobby", realmName = "Realm" },
        }
      end
      return nil
    end,
  }
  local bnKey = "bnet::BN::bob#1234"
  rt.store.conversations[bnKey] = W.Store.NewRecord.New(bnKey, {
    channel = "BN", displayName = "Bob#1234", battleTag = "Bob#1234", bnetAccountID = 14,
  })
  local bnSent = {}
  _G.C_BattleNet = {
    SendGameData = function(gameAccountID, prefix, text)
      bnSent[#bnSent + 1] = { id = gameAccountID, prefix = prefix, text = text }
      return true
    end,
  }
  local conversation = W.Store.Find(rt.store, bnKey)
  check(Comm.ResolveGameAccountID(rt, conversation) == 4242,
    "C10: the Battle.net conversation resolves its live gameAccountID (4242)")
  check(Comm.Send(rt, bnKey, "1|H|31") == true, "C10: Comm.Send on a BN conversation sends")
  check(#bnSent == 1 and bnSent[1].id == 4242 and bnSent[1].prefix == "MPWH" and bnSent[1].text == "1|H|31",
    "C10: the hello rides C_BattleNet.SendGameData(4242, MPWH, payload)")
  check(Comm.Send(rt, bnKey, string.rep("x", 300)) == false,
    "C10: an oversize BN payload is refused before the wire")
  check(#bnSent == 1, "C10: the refused oversize BN payload sent nothing")
  -- KI-2: SendGameData answering false is a refusal, not a send.
  clock.now = clock.now + 10
  _G.C_BattleNet.SendGameData = function() return false end
  local sentBefore, refusedBefore = rt.commStats.sent or 0, rt.commStats.sendRefused or 0
  check(Comm.SendBattleNetPayload(rt, 4242, "1|H|31") == false,
    "KI-2. SendGameData returning false makes SendBattleNetPayload return false")
  check((rt.commStats.sent or 0) == sentBefore, "KI-2. a refused SendGameData does not bump sent")
  check((rt.commStats.sendRefused or 0) == refusedBefore + 1, "KI-2. a refused SendGameData bumps sendRefused")
  _G.C_BattleNet.SendGameData = function(gameAccountID, prefix, text)
    bnSent[#bnSent + 1] = { id = gameAccountID, prefix = prefix, text = text }
    return true
  end
  -- KI-2b: on Interface 16001 the send APIs answer a NUMBER (0 = ok, 3 =
  -- throttled, 9 = error), never false — a nonzero number is a refusal too,
  -- and the false-only stub above hid it (Hark note on d6cc266).
  clock.now = clock.now + 10
  _G.C_BattleNet.SendGameData = function() return 3 end
  local sent3, refused3 = rt.commStats.sent or 0, rt.commStats.sendRefused or 0
  check(Comm.SendBattleNetPayload(rt, 4242, "1|H|31") == false,
    "KI-2b. SendGameData returning 3 (throttled) makes SendBattleNetPayload return false")
  check((rt.commStats.sent or 0) == sent3, "KI-2b. a throttled SendGameData does not bump sent")
  check((rt.commStats.sendRefused or 0) == refused3 + 1, "KI-2b. a throttled SendGameData bumps sendRefused")
  _G.C_BattleNet.SendGameData = function(gameAccountID, prefix, text)
    bnSent[#bnSent + 1] = { id = gameAccountID, prefix = prefix, text = text }
    return true
  end
  local rtW, _, apiW = seedRig()
  apiW.SendAddonMessage = function() return 3 end
  check(Comm.SendPayload(rtW, "Carol", "1|H|31") == false,
    "KI-2b. SendAddonMessage returning 3 (throttled) makes SendPayload return false")
  check((rtW.commStats.sent or 0) == 0 and (rtW.commStats.sendRefused or 0) == 1,
    "KI-2b. a throttled SendAddonMessage bumps sendRefused, not sent")

  -- Receive: BN_CHAT_MSG_ADDON names the sender by gameAccountID. On the
  -- client's WHISPER channel it is accepted, proves presence and is answered
  -- once; any other channel the client reports is accepted the same way.
  clock.now = clock.now + 5
  bnSent = {}
  check(Comm.HandleEvent(rt, "BN_CHAT_MSG_ADDON", "MPWH", "1|H|31", "WHISPER", 4242) == true,
    "C10: a BN_CHAT_MSG_ADDON hello on WHISPER is accepted")
  check(Comm.IsPeerKey(rt, bnKey) == true, "C10: the BN hello proves presence on the BN thread")
  check(#bnSent == 1 and bnSent[1].id == 4242 and bnSent[1].text == "1|H|31",
    "C10: we answer the BN hello once on SendGameData")
  for _, channelName in ipairs({ "BN", "BATTLE_NET", "PARTY" }) do
    clock.now = clock.now + 5
    bnSent = {}
    check(Comm.HandleEvent(rt, "BN_CHAT_MSG_ADDON", "MPWH", "1|H|31", channelName, 4242) == true,
      "C10: the BN event is not filtered on the client's reported channel: " .. channelName)
    check(Comm.IsPeerKey(rt, bnKey) == true,
      "C10: presence refreshed on channel " .. channelName)
    check(#bnSent == 0, "C10: the hello answer stays throttled within HELLO_INTERVAL (" .. channelName .. ")")
  end
  -- Wrong prefix / unknown account / malformed are refused on the BN event too.
  local sentBefore = #bnSent
  check(Comm.HandleEvent(rt, "BN_CHAT_MSG_ADDON", "XXXX", "1|H|31", "BN", 4242) == false,
    "C10: a BN addon message with another prefix is refused")
  check(Comm.HandleEvent(rt, "BN_CHAT_MSG_ADDON", "MPWH", "1|H|31", "BN", 9999) == false,
    "C10: a BN addon message from an unknown game account is unresolved and ignored")
  check(Comm.HandleEvent(rt, "BN_CHAT_MSG_ADDON", "MPWH", "garbage", "BN", 4242) == false,
    "C10: a malformed BN addon payload is dropped")
  check(#bnSent == sentBefore, "C10: no BN addon message was answered after the refusals")
  -- The receipts toggle scopes 1|I on the Battle.net branch too.
  rt.accountState.settings.trueSeenReceipts = false
  bnSent = {}
  check(Comm.AnnounceIdentity(rt, bnKey, "bn-wire-1", "hi bob") == false and #bnSent == 0,
    "C10: trueSeenReceipts off — no 1|I to a Battle.net peer")
  rt.accountState.settings.trueSeenReceipts = true
  clock.now = clock.now + 5
  check(Comm.AnnounceIdentity(rt, bnKey, "bn-wire-1", "hi bob") == true and #bnSent == 1
    and string.sub(bnSent[1].text, 1, 4) == "1|I|",
    "C10: trueSeenReceipts on — the Battle.net peer gets its 1|I")
  _G.C_BattleNet = nil
  check(api ~= nil, "C10: (sanity) the character channel was unused")
end

-- ── C9: the window + the Pack Settings surface (real TOC, real client) ─────
do
  local C = dofile(root .. "/tests/support/wowclient.lua")
  C.Install({ width = 1920, height = 1080 })
  GetAddOnMetadata = function(name, what)
    if name ~= "MightiePack" then return nil end
    if what == "Version" then return "9.9.9" end
    if what == "Interface" then return "16001" end
    return nil
  end
  tinsert, tremove, tsort = table.insert, table.remove, table.sort
  format = string.format
  wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
  local filterAdds, filterRemoves = 0, 0
  _G.ChatFrameUtil = {
    AddMessageEventFilter = function() filterAdds = filterAdds + 1 end,
    RemoveMessageEventFilter = function() filterRemoves = filterRemoves + 1 end,
  }
  _G.GetNumAddOns = function() return 1 end
  _G.GetAddOnName = function() return "MightiePack" end
  local clock = 1700000000
  _G.time = function() return clock end
  _G.PlaySound = function() end
  _G.FlashClientIcon = function() end

  local pkg2 = {}
  local function loadFile(path)
    if not path:match("%.lua$") then return end
    local chunk, err = loadfile(root .. "/MightiePack/" .. path)
    check(chunk ~= nil, "C9: loadfile " .. path .. ": " .. tostring(err))
    if not chunk then return end
    local ok, e = pcall(chunk, "MightiePack", pkg2)
    check(ok, "C9: load " .. path .. ": " .. tostring(e))
  end
  MightiePackDB = { modules = {}, seen = { firstRun = true }, bugCount = 0 }
  local toc = assert(io.open(root .. "/MightiePack/MightiePack.toc", "r"))
  local tocText = toc:read("*a")
  toc:close()
  for line in tocText:gmatch("[^\r\n]+") do
    local t = line:gsub("^%s+", ""):gsub("%s+$", "")
    if t ~= "" and not t:match("^##") then loadFile(t) end
  end
  check(pcall(pkg2.EnableModules), "C9: EnableModules runs")
  local W2 = pkg2.Whispers
  local rt = type(W2) == "table" and W2.runtime or nil
  check(type(W2) == "table" and type(rt) == "table", "C9: the Whispers engine is running")
  local Win = W2.Window
  local settings = MightiePackWhisperDB.settings
  check(settings.trueSeenReceipts == true and settings.typingIndicators == true,
    "C9: both comm toggles default on")
  check(C.addon.registered["MPWH"] == true, "C9: Enable registered the MPWH prefix on the client")

  -- A conversation with Alice, seeded through the real ingest path.
  local _, info = W2.Ingest.HandleEvent(rt, "CHAT_MSG_WHISPER",
    "are you there", "Alice", "Common", nil, nil, nil, 0, 0, "", 0, 1, "Player-1-1")
  local key = info and info.conversationKey
  check(key ~= nil, "C9: a whisper from Alice seeds a conversation")

  -- Open the window on the thread: the hello goes out.
  Win.Show()
  Win.Select(key)
  local hellos = 0
  for _, entry in ipairs(C.AddonSent("MPWH", "Alice")) do
    if entry.text == "1|H|31" then hellos = hellos + 1 end
  end
  check(hellos >= 1, "C9: opening the thread sends the MPWH hello to Alice")

  -- Standalone refactor: (Uses MP) and bare (Invite) text badges are excluded
  -- from the contact header; Invite is now a compact dark button and comm
  -- presence stays tracked silently on rt.commPresence.
  Win.Refresh()
  check(W2.headerBadge == nil, "C9: header omits (Uses MP)/(Invite) text badges")
  check(type(W2.inviteBtn) == "table" and W2.inviteBtn:IsShown() == true,
    "C9: the header renders the compact Invite button for a whisper contact")

  -- Alice's client answers the hello on the comm frame: presence is tracked.
  local commFrame = _G.MightiePackWhispersComm
  check(type(commFrame) == "table", "C9: the comm event frame is named and published")
  C.FireScript(commFrame, "OnEvent", "CHAT_MSG_ADDON", "MPWH", "1|H|31", "WHISPER", "Alice")
  check(rt.commPresence[key] ~= nil, "C9: the frame's OnEvent routed the addon message to Comm")
  Win.Refresh()
  check(W2.Comm.IsPeerKey(rt, key) == true, "C9: peer presence is live after hello reply")

  -- Presence TTL: silent past PRESENCE_TTL, the presence drops on the window's
  -- OWN OnUpdate tick — no unrelated event, no manual Refresh.
  clock = clock + W2.Comm.PRESENCE_TTL + 1
  local onUpdate = type(W2.frame) == "table" and W2.frame:GetScript("OnUpdate") or nil
  check(type(onUpdate) == "function", "C9: the window frame carries a registered OnUpdate handler")
  if type(onUpdate) == "function" then
    onUpdate(W2.frame, W2.Comm.PRESENCE_TTL + 1)
  end
  check(rt.commPresence[key] == nil, "C9: the expired presence entry is dropped by the OnUpdate tick")
  if type(onUpdate) == "function" then
    onUpdate(W2.frame, 0.016)
  end
  check(W2.Comm.IsPeerKey(rt, key) == false,
    "C9: after the presence TTL peer presence expires without another event")
  if type(onUpdate) == "function" then
    onUpdate(W2.frame, 0.016)
  end
  check(rt.commPresence[key] == nil and W2.Comm.IsPeerKey(rt, key) == false,
    "C9: a second OnUpdate tick leaves the dropped presence alone")
  -- Answer again for the typing block.
  C.FireScript(commFrame, "OnEvent", "CHAT_MSG_ADDON", "MPWH", "1|H|31", "WHISPER", "Alice")
  Win.Refresh()
  check(W2.Comm.IsPeerKey(rt, key) == true, "C9: a fresh answer restores peer presence")

  -- Typing: the header's subline shows typing… and the rail's preview reads typing….
  C.FireScript(commFrame, "OnEvent", "CHAT_MSG_ADDON", "MPWH", "1|T|1", "WHISPER", "Alice")
  Win.Refresh()
  check(type(W2.headerTyping) == "table" and W2.headerTyping:GetText() == "typing…",
    "C9: the header typing word is typing… (got " .. tostring(W2.headerTyping and W2.headerTyping:GetText()) .. ")")
  check(type(W2.headerSub) == "table" and W2.headerSub:IsShown() == true
    and W2.headerSub:GetText():find("typing…", 1, true) ~= nil,
    "C9: the header subline shows typing… while Alice types")
  local railTyping = false
  for _, row in ipairs(W2.railRows or {}) do
    if type(row) == "table" and row._key == key and type(row._preview) == "table"
      and row._preview:GetText() == "typing…" then
      railTyping = true
    end
  end
  check(railTyping, "C9: the rail row's preview reads typing… while Alice types")
  -- It ends on the stopped payload.
  C.FireScript(commFrame, "OnEvent", "CHAT_MSG_ADDON", "MPWH", "1|T|0", "WHISPER", "Alice")
  Win.Refresh()
  check(W2.headerTyping:IsShown() == false, "C9: the typing line hides when the stop payload lands")
  -- ... and on the TTL: a fresh typing signal expires and the window's own
  -- OnUpdate prunes it once.
  C.FireScript(commFrame, "OnEvent", "CHAT_MSG_ADDON", "MPWH", "1|T|1", "WHISPER", "Alice")
  Win.Refresh()
  clock = clock + W2.Comm.TYPING_TTL + 1
  check(Win.UpdateTypingExpiry() == true, "C9: the expired typing signal is pruned by the window's OnUpdate tick")
  Win.Flush()
  check(W2.headerTyping:IsShown() == false, "C9: the typing line is gone after the TTL")

  -- True Seen receipt vs the local inference:
  --   1. Alice is a live peer: her ack is the Seen line; no ack → no Seen.
  --   2. A contact without the pack keeps today's local-inference Seen.
  local conversation = W2.Store.Find(rt.store, key)
  conversation.messages[#conversation.messages].wireId = "w-alice-1"
  local outMessage = {
    id = "out-9", direction = "out", kind = "user", text = "my question",
    sentAt = clock - 20, channel = "WOW", wireId = "w-out-9",
  }
  W2.Store.AppendOutgoing(rt.store, key, outMessage)
  -- Alice replies (local inference would fire: lastIncomingAt is newer).
  W2.Ingest.HandleEvent(rt, "CHAT_MSG_WHISPER",
    "yes, here", "Alice", "Common", nil, nil, nil, 0, 0, "", 0, 2, "Player-1-1")
  conversation = W2.Store.Find(rt.store, key)
  conversation.lastIncomingAt = clock
  local inferredSeenAt = conversation.lastIncomingAt
  local rows = Win.TranscriptRows(conversation, {})
  local outRow
  for _, row in ipairs(rows) do
    if row.id == "out-9" then outRow = row end
  end
  check(outRow ~= nil, "C9: the outgoing line has a transcript row")
  check(outRow.seenAt == nil and outRow.seenReceipt == false,
    "C9: for a pack peer, the local inference is suppressed — no ack means no Seen line")
  -- Her ack lands: the Seen line is the true receipt time.
  local ackAt = clock + 3
  clock = ackAt
  C.FireScript(commFrame, "OnEvent", "CHAT_MSG_ADDON", "MPWH", "1|S|w-out-9", "WHISPER", "Alice")
  rows = Win.TranscriptRows(W2.Store.Find(rt.store, key), {})
  for _, row in ipairs(rows) do
    if row.id == "out-9" then outRow = row end
  end
  check(outRow.seenAt == ackAt and outRow.seenReceipt == true,
    "C9: the peer's ack becomes the Seen line at the receipt's own time")
  check(inferredSeenAt ~= ackAt, "C9: (precondition) the inferred time differs from the receipt time")

  -- The trueSeenReceipts toggle OFF: the ack is ignored and the peer's line
  -- falls back to today's local-inference Seen — the same line a non-pack
  -- contact shows. Driven through the real Settings checkbox.
  pkg2.Window.Open("settings")
  local seenBox = pkg2.optionsBoxes.WhispersTrueSeen
  check(type(seenBox) == "table", "C9: Settings carries the true Seen receipts checkbox")
  seenBox:SetChecked(false)
  C.FireScript(seenBox, "OnClick")
  check(settings.trueSeenReceipts == false, "C9: unticking writes trueSeenReceipts = false")
  rows = Win.TranscriptRows(W2.Store.Find(rt.store, key), {})
  for _, row in ipairs(rows) do
    if row.id == "out-9" then outRow = row end
  end
  check(outRow.seenAt == inferredSeenAt and outRow.seenReceipt == false,
    "C9: toggle off — the peer's ack is not shown; the local-inference Seen is back (got seenAt "
      .. tostring(outRow.seenAt) .. ", want " .. tostring(inferredSeenAt) .. ")")
  -- ... and the identity announcement is refused while the box is unticked.
  local sentBeforeSeen = #C.addon.sent
  check(W2.Comm.AnnounceIdentity(rt, key, "wire-off-c9", "off means silent on the wire") == false,
    "C9: toggle off — Comm.AnnounceIdentity refuses to send 1|I")
  local offIdentities = 0
  for index = sentBeforeSeen + 1, #C.addon.sent do
    local entry = C.addon.sent[index]
    if entry.prefix == "MPWH" and string.sub(entry.text, 1, 4) == "1|I|" then
      offIdentities = offIdentities + 1
    end
  end
  check(offIdentities == 0 and #C.addon.sent == sentBeforeSeen,
    "C9: toggle off — zero 1|I identity frames on the channel")
  -- Re-ticked: the true receipt is the Seen line again.
  seenBox:SetChecked(true)
  C.FireScript(seenBox, "OnClick")
  check(settings.trueSeenReceipts == true, "C9: re-ticking writes trueSeenReceipts = true")
  rows = Win.TranscriptRows(W2.Store.Find(rt.store, key), {})
  for _, row in ipairs(rows) do
    if row.id == "out-9" then outRow = row end
  end
  check(outRow.seenAt == ackAt and outRow.seenReceipt == true,
    "C9: re-ticked — the true receipt is the Seen line again")

  -- A non-pack contact: the plain-text local inference is unchanged.
  local _, infoBob = W2.Ingest.HandleEvent(rt, "CHAT_MSG_WHISPER",
    "hi from bob", "Bob", "Common", nil, nil, nil, 0, 0, "", 0, 5, "Player-1-9")
  local bobKey = infoBob and infoBob.conversationKey
  local bobConv = W2.Store.Find(rt.store, bobKey)
  W2.Store.AppendOutgoing(rt.store, bobKey, {
    id = "bob-out-1", direction = "out", kind = "user", text = "hello bob",
    sentAt = clock - 30, channel = "WOW", wireId = "b-ob-1",
  })
  W2.Ingest.HandleEvent(rt, "CHAT_MSG_WHISPER",
    "hey back", "Bob", "Common", nil, nil, nil, 0, 0, "", 0, 6, "Player-1-9")
  bobConv = W2.Store.Find(rt.store, bobKey)
  bobConv.lastIncomingAt = clock
  local bobRows = Win.TranscriptRows(bobConv, {})
  local bobOutRow
  for _, row in ipairs(bobRows) do
    if row.id == "bob-out-1" then bobOutRow = row end
  end
  check(bobOutRow ~= nil and bobOutRow.seenAt == clock,
    "C9: a contact without the pack keeps today's local-inference Seen (unchanged)")
  check(W2.Comm.IsPeerKey(rt, bobKey) == false, "C9: Bob is not a pack peer")

  -- The Settings page carries both toggles, and the toggle OFF silences typing.
  pkg2.Window.Open("settings")
  local boxes = pkg2.optionsBoxes
  check(type(boxes.WhispersTrueSeen) == "table", "C9: Settings carries the true Seen receipts toggle")
  check(type(boxes.WhispersTyping) == "table", "C9: Settings carries the typing indicators toggle")
  check(boxes.WhispersTrueSeen:GetChecked() == true and boxes.WhispersTyping:GetChecked() == true,
    "C9: both toggles paint the saved default (on)")
  boxes.WhispersTyping:SetChecked(false)
  C.FireScript(boxes.WhispersTyping, "OnClick")
  check(settings.typingIndicators == false, "C9: unticking writes typingIndicators = false into the engine's settings")
  local sentBefore = #C.addon.sent
  W2.Comm.OnComposerText(rt, key, "typing with the box unticked")
  check(#C.addon.sent == sentBefore, "C9: with the box unticked nothing is sent on the channel")
  boxes.WhispersTyping:SetChecked(true)
  C.FireScript(boxes.WhispersTyping, "OnClick")
  check(settings.typingIndicators == true, "C9: re-ticking writes typingIndicators = true")

  -- /mpw comm diagnostic prints the channel status.
  C.ClearChat()
  pkg2.Whispers.Slash("comm")
  check(C.ChatHas("comm channel: MPWH v1"), "C9: /mpw comm prints the channel status line")
  check(C.ChatHas("comm peers:"), "C9: /mpw comm prints the peer status line")
end

-- ── C11 (N1): incoming peer wire ids register in Send's used-wireId set ─────
-- M-04c's session set (Send.lua) is fed by local mints and outgoing echoes.
-- A peer's wireId stamped onto an INCOMING line must be registered too, or
-- the next local mint can reissue it — two stored lines then share a wireId
-- and a reaction can land on the wrong one (Ruth N1, PR #486 audit). Each pin
-- warms the set, then delivers the peer wireId through ONE of Comm's pairing
-- write paths and checks the next Send.NewWireId does not repeat it.
do
  local Send = W.Send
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
  -- The id the next local mint would produce if the peer id were NOT in the set.
  local function nextLocalPreview(rt, clock)
    local seq = (tonumber(rt.messageReactionWireSequence) or 0) + 1
    return base36(clock.now) .. "-" .. base36(seq)
  end

  -- (1) identity announcement FIRST, whisper second (Comm.NoteIncoming pairing).
  local rt, clock = seedRig()
  local key = incoming(rt, "warm-up one", "Alice", 1)
  check(type(Send.NewWireId(rt)) == "string", "N1: a local mint warms the used-wireId set")
  local peerId = nextLocalPreview(rt, clock)
  check(deliver(rt, Comm.EncodeIdentity(peerId, "identity first line"), "Alice") == true,
    "N1: the peer's identity announcement is accepted")
  W.Ingest.HandleEvent(rt, "CHAT_MSG_WHISPER", whisperArgs("identity first line", "Alice", 2, "Player-1-1"))
  local conv = W.Store.Find(rt.store, key)
  local line = conv.messages[#conv.messages]
  check(line.text == "identity first line" and line.wireId == peerId,
    "N1: the queued identity stamps the stored line with the peer wireId")
  local minted = Send.NewWireId(rt)
  check(minted ~= peerId, "N1: a peer wireId stored by the queued identity is never reissued (minted "
    .. tostring(minted) .. ", peer " .. peerId .. ")")

  -- (2) manifest FIRST, parts second (Comm.NoteIncoming manifest pairing).
  rt, clock = seedRig()
  key = incoming(rt, "warm-up two", "Alice", 1)
  Send.NewWireId(rt)
  peerId = nextLocalPreview(rt, clock)
  check(deliver(rt, Comm.EncodeManifest(peerId, { "part one", "part two" }, "s"), "Alice") == true,
    "N1: the peer's manifest is accepted")
  W.Ingest.HandleEvent(rt, "CHAT_MSG_WHISPER", whisperArgs("part one", "Alice", 2, "Player-1-1"))
  W.Ingest.HandleEvent(rt, "CHAT_MSG_WHISPER", whisperArgs("part two", "Alice", 3, "Player-1-1"))
  conv = W.Store.Find(rt.store, key)
  line = conv.messages[#conv.messages]
  check(line.wireId == peerId and line.partCount == 2 and line.text == "part one part two",
    "N1: the queued manifest stamps and merges the parts under the peer wireId")
  minted = Send.NewWireId(rt)
  check(minted ~= peerId, "N1: a peer wireId stored by the queued manifest is never reissued (minted "
    .. tostring(minted) .. ", peer " .. peerId .. ")")

  -- (3) whisper FIRST, identity second (attachIdentity pairing).
  rt, clock = seedRig()
  key = incoming(rt, "late identity line", "Alice", 1)
  Send.NewWireId(rt)
  peerId = nextLocalPreview(rt, clock)
  check(deliver(rt, Comm.EncodeIdentity(peerId, "late identity line"), "Alice") == true,
    "N1: the late identity announcement is accepted")
  conv = W.Store.Find(rt.store, key)
  line = conv.messages[#conv.messages]
  check(line.text == "late identity line" and line.wireId == peerId,
    "N1: the late identity attaches to the already-stored line")
  minted = Send.NewWireId(rt)
  check(minted ~= peerId, "N1: a peer wireId attached by a late identity is never reissued (minted "
    .. tostring(minted) .. ", peer " .. peerId .. ")")

  -- (4) parts FIRST, manifest second (attachManifest pairing).
  rt, clock = seedRig()
  key = incoming(rt, "part alpha", "Alice", 1)
  W.Ingest.HandleEvent(rt, "CHAT_MSG_WHISPER", whisperArgs("part beta", "Alice", 2, "Player-1-1"))
  Send.NewWireId(rt)
  peerId = nextLocalPreview(rt, clock)
  check(deliver(rt, Comm.EncodeManifest(peerId, { "part alpha", "part beta" }, "s"), "Alice") == true,
    "N1: the late manifest is accepted")
  conv = W.Store.Find(rt.store, key)
  line = conv.messages[#conv.messages]
  check(line.wireId == peerId and line.partCount == 2 and line.text == "part alpha part beta",
    "N1: the late manifest stamps and merges the stored parts under the peer wireId")
  minted = Send.NewWireId(rt)
  check(minted ~= peerId, "N1: a peer wireId attached by a late manifest is never reissued (minted "
    .. tostring(minted) .. ", peer " .. peerId .. ")")
end

-- ── C11b (N1, the cold window): announce first, mint BEFORE the whisper ────
-- #486 note 3, first window: the four paths above all stamp the line before
-- the mint, so the id reaches the used set through the store or a warm
-- write-through. The uncovered window is an announcement queued as an
-- expectation while the used set is still COLD, with the local mint coming
-- before the peer's whisper ever lands: the announced id is in no stored
-- line, so a store-built set cannot see it. The expectation push must
-- reserve the id.
do
  local Send = W.Send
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
  local rt, clock = seedRig()
  -- A conversation exists (announcements resolve to it) but there is NO
  -- warm-up mint: the used set is cold, the sequence is at zero, so the
  -- first local mint would be base36(now).."-1" if nothing reserved it.
  incoming(rt, "some earlier line", "Alice", 1)
  local peerId = base36(clock.now) .. "-1"
  check(deliver(rt, Comm.EncodeIdentity(peerId, "announced but not arrived"), "Alice") == true,
    "N1b: the peer's identity announcement is accepted with no stored line")
  check(type(rt.commExpect) == "table", "N1b: the announcement is queued as an expectation")
  local minted = Send.NewWireId(rt)
  check(minted ~= peerId, "N1b: a wireId reserved by a queued announcement is never reissued "
    .. "(minted " .. tostring(minted) .. ", peer " .. peerId .. ")")
end

-- ── N31-W2: resolveBattleNetKey prefers exact gameAccountID over fallback ────
do
  local rt = seedRig()
  local exactKey = "bn::exact"
  local fallbackKey = "bn::fallback"
  -- Seed both threads; fallback carries bnetAccountID = 777 but no matching
  -- gameAccountID, exact carries gameAccountID = 777.
  rt.store.conversations[fallbackKey] = {
    channel = "BN",
    displayName = "Bob",
    bnetAccountID = 777,
    messages = {},
  }
  rt.store.conversations[exactKey] = {
    channel = "BN",
    displayName = "Carol",
    bnetAccountID = 888,
    gameAccountID = 777,
    messages = {},
  }
  local origResolve = Comm.ResolveGameAccountID
  Comm.ResolveGameAccountID = function(_, conv)
    if type(conv) == "table" and conv.gameAccountID ~= nil then
      return conv.gameAccountID
    end
    return nil
  end
  local origForEach = W.Store.ForEachConversation
  -- Force fallback to be visited FIRST to verify exact still wins.
  W.Store.ForEachConversation = function(_, cb)
    cb(fallbackKey, rt.store.conversations[fallbackKey])
    cb(exactKey, rt.store.conversations[exactKey])
  end
  Comm.HandleMessage(rt, exactKey, { type = "hello", caps = 1 }, 100)
  Comm.HandleMessage(rt, fallbackKey, { type = "hello", caps = 1 }, 100)
  local okEv = Comm.HandleAddonEvent(rt, "BN_CHAT_MSG_ADDON", W.Comm.PREFIX, Comm.EncodeTyping(true), "WHISPER", 777)
  check(okEv == true, "N31-W2: BN addon event resolves when exact and fallback both exist")
  check(Comm.IsTyping(rt, exactKey) == true, "N31-W2: exact gameAccountID thread wins over earlier fallback")
  check(Comm.IsTyping(rt, fallbackKey) == false, "N31-W2: fallback thread does not steal exact match")

  -- Legacy single unresolved BN thread still matches via bnetAccountID fallback.
  local legacyKey = "bn::legacy"
  rt.store.conversations[legacyKey] = {
    channel = "BN",
    displayName = "Dan",
    bnetAccountID = 555,
    messages = {},
  }
  W.Store.ForEachConversation = function(_, cb)
    cb(legacyKey, rt.store.conversations[legacyKey])
  end
  Comm.HandleMessage(rt, legacyKey, { type = "hello", caps = 1 }, 100)
  local okLegacy = Comm.HandleAddonEvent(rt, "BN_CHAT_MSG_ADDON", W.Comm.PREFIX, Comm.EncodeTyping(true), "WHISPER", 555)
  check(okLegacy == true and Comm.IsTyping(rt, legacyKey) == true,
    "N31-W2: legacy unresolved BN thread still resolves via bnetAccountID fallback")

  W.Store.ForEachConversation = origForEach
  Comm.ResolveGameAccountID = origResolve
end

-- ── N31-W3: HandleMessage pairs stored lines even with pending expectations ──
do
  local rt, clock = seedRig()
  -- Store a line that is already here and unpaired.
  local key = incoming(rt, "already arrived", "Alice", 1)
  local conv = W.Store.Find(rt.store, key)
  -- Queue an unrelated pending identity expectation (simulating an earlier
  -- announcement whose whisper never arrived).
  deliver(rt, Comm.EncodeIdentity("pending-1", "never arrived"), "Alice")
  check(type(rt.commExpect) == "table" and rt.commExpect[key] ~= nil and #rt.commExpect[key] == 1,
    "N31-W3 setup: pending expectation is queued")

  local beforeLate = (rt.commStats and rt.commStats.identitiesPairedLate) or 0
  deliver(rt, Comm.EncodeIdentity("late-2", "already arrived"), "Alice")
  local line = conv.messages[#conv.messages]
  check(line.wireId == "late-2",
    "N31-W3: identity pairs already-stored line even when an expectation is queued (got "
      .. tostring(line.wireId) .. ")")
  check(((rt.commStats and rt.commStats.identitiesPairedLate) or 0) == beforeLate + 1,
    "N31-W3: identitiesPairedLate increments when late identity pairs behind pending expectation")

  -- Same for manifest: two stored parts are paired and merged immediately
  -- even while pending-1 is still queued.
  clock.now = clock.now + 2
  incoming(rt, "first piece", "Alice", 2)
  W.Ingest.HandleEvent(rt, "CHAT_MSG_WHISPER", whisperArgs("second piece", "Alice", 3, "Player-1-1"))
  deliver(rt, Comm.EncodeManifest("m-late", { "first piece", "second piece" }, "s"), "Alice")
  local merged = conv.messages[#conv.messages]
  check(merged.wireId == "m-late" and merged.partCount == 2 and merged.text == "first piece second piece",
    "N31-W3: manifest pairs and merges stored parts even when an expectation is queued (got "
      .. tostring(merged.wireId) .. " / " .. tostring(merged.text) .. ")")
end

-- ── B4-61 (legs 1, 2, 3) + B4-64 (RegisterAddonMessagePrefix = 0) ───────────
do
  -- Leg 1: Comm.Decode trims reaction sender field (fields[6]).
  local decodedR = Comm.Decode("1|R|S|m1|thumbs|  Mira  ")
  check(decodedR ~= nil and decodedR.type == "reaction" and decodedR.sender == "Mira",
    "B4-61 leg 1: Comm.Decode trims sender field (got " .. tostring(decodedR and decodedR.sender) .. ")")

  -- B4-64: RegisterAddonMessagePrefix returning numeric 0 counts as success.
  local rtReg = {
    chatApi = { RegisterAddonMessagePrefix = function() return 0 end },
  }
  check(Comm.RegisterPrefix(rtReg) == true and rtReg.commPrefixRegistered == true,
    "B4-64: RegisterPrefix accepts numeric 0 success")

  -- Leg 2: SendBattleNetPayload prefers rt.bnetApi over global C_BattleNet.
  local rtBn, _ = seedRig()
  local savedGlobalBn = _G.C_BattleNet
  local rtCalls, globalCalls = 0, 0
  _G.C_BattleNet = {
    SendGameData = function() globalCalls = globalCalls + 1; return true end,
  }
  rtBn.bnetApi = {
    SendGameData = function() rtCalls = rtCalls + 1; return 0 end,
  }
  check(Comm.SendBattleNetPayload(rtBn, 777, "1|T|1") == true,
    "B4-61 leg 2: SendBattleNetPayload succeeds via rt.bnetApi")
  check(rtCalls == 1 and globalCalls == 0,
    "B4-61 leg 2: SendBattleNetPayload used rt.bnetApi instead of global C_BattleNet")
  _G.C_BattleNet = savedGlobalBn

  -- Leg 3: MergeReceivedParts only decrements unreadCount by counted merged parts.
  local rtU, clockU = seedRig()
  local keyU = "wow::WOW::mira"
  -- Part 1 active (not counted), Part 2 inactive (counted), Part 3 active (not counted).
  local p1 = { id = "u1", direction = "in", kind = "user", text = "one", sentAt = clockU.now, channel = "WOW", playerName = "Mira" }
  local p2 = { id = "u2", direction = "in", kind = "user", text = "two", sentAt = clockU.now, channel = "WOW", playerName = "Mira" }
  local p3 = { id = "u3", direction = "in", kind = "user", text = "three", sentAt = clockU.now, channel = "WOW", playerName = "Mira" }
  W.Store.AppendIncoming(rtU.store, keyU, p1, true)
  W.Store.AppendIncoming(rtU.store, keyU, p2, false)
  W.Store.AppendIncoming(rtU.store, keyU, p3, true)
  local convU = W.Store.Find(rtU.store, keyU)
  check(convU.unreadCount == 1, "B4-61 leg 3 setup: only part 2 counted as unread (got " .. tostring(convU.unreadCount) .. ")")
  check(p1.unreadCounted == nil and p2.unreadCounted == true and p3.unreadCounted == nil,
    "B4-61 leg 3 setup: unreadCounted flag matches Store.AppendIncoming")
  check(deliver(rtU, Comm.EncodeManifest("u-merge-1", { "one", "two", "three" }, "ss"), "Mira") == true,
    "B4-61 leg 3: manifest merges 3 mixed-unread parts")
  check(convU.unreadCount == 1,
    "B4-61 leg 3: merging active+unread+active keeps unreadCount == 1 (got " .. tostring(convU.unreadCount) .. ")")

  -- All 3 parts unread -> collapses to 1 unread merged message.
  local rtU2, clockU2 = seedRig()
  local keyU2 = "wow::WOW::orin"
  local q1 = { id = "v1", direction = "in", kind = "user", text = "aa", sentAt = clockU2.now, channel = "WOW", playerName = "Orin" }
  local q2 = { id = "v2", direction = "in", kind = "user", text = "bb", sentAt = clockU2.now, channel = "WOW", playerName = "Orin" }
  local q3 = { id = "v3", direction = "in", kind = "user", text = "cc", sentAt = clockU2.now, channel = "WOW", playerName = "Orin" }
  W.Store.AppendIncoming(rtU2.store, keyU2, q1, false)
  W.Store.AppendIncoming(rtU2.store, keyU2, q2, false)
  W.Store.AppendIncoming(rtU2.store, keyU2, q3, false)
  local convU2 = W.Store.Find(rtU2.store, keyU2)
  check(convU2.unreadCount == 3, "B4-61 leg 3 setup: 3 unread parts counted")
  deliver(rtU2, Comm.EncodeManifest("u-merge-2", { "aa", "bb", "cc" }, "ss"), "Orin")
  check(convU2.unreadCount == 1,
    "B4-61 leg 3: merging 3 unread parts reduces unreadCount to 1 (got " .. tostring(convU2.unreadCount) .. ")")
end

-- ── B5-36: rt.reservedWireIds pruning and collision protection ──────────────
do
  local Send = W.Send
  local function countKeys(t)
    local n = 0
    if type(t) == "table" then
      for _ in pairs(t) do n = n + 1 end
    end
    return n
  end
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

  local rt, clock = seedRig()
  local key = incoming(rt, "hello there", "Alice", 1)
  -- Repeated paired identity announcements leave reservedWireIds empty.
  for i = 1, 5 do
    local wid = "pair-" .. i
    local txt = "paired msg " .. i
    check(deliver(rt, Comm.EncodeIdentity(wid, txt), "Alice") == true,
      "B5-36: identity " .. wid .. " accepted")
    check(countKeys(rt.reservedWireIds) == 1,
      "B5-36: pending identity " .. wid .. " is reserved (got " .. countKeys(rt.reservedWireIds) .. ")")
    clock.now = clock.now + 1
    W.Ingest.HandleEvent(rt, "CHAT_MSG_WHISPER", whisperArgs(txt, "Alice", 10 + i, "Player-1-1"))
    check(countKeys(rt.reservedWireIds) == 0,
      "B5-36: paired identity " .. wid .. " releases its reservation (got " .. countKeys(rt.reservedWireIds) .. ")")
  end

  -- TTL-expired expectation releases its reservation on prune.
  check(deliver(rt, Comm.EncodeIdentity("exp-1", "never arrives"), "Alice") == true,
    "B5-36: expiring identity accepted")
  check(countKeys(rt.reservedWireIds) == 1, "B5-36: expiring identity is reserved while pending")
  clock.now = clock.now + Comm.PART_TTL + 5
  deliver(rt, Comm.EncodeIdentity("after-exp", "fresh line"), "Alice")
  check(rt.reservedWireIds["exp-1"] == nil and rt.reservedWireIds["after-exp"] == true,
    "B5-36: TTL expiry releases exp-1 while keeping active after-exp")

  -- Paired manifest releases its reservation once the final part lands.
  check(deliver(rt, Comm.EncodeManifest("m-rel", { "part one", "part two" }, "s"), "Alice") == true,
    "B5-36: manifest accepted")
  check(rt.reservedWireIds["m-rel"] == true, "B5-36: manifest wireId reserved while pending")
  W.Ingest.HandleEvent(rt, "CHAT_MSG_WHISPER", whisperArgs("part one", "Alice", 30, "Player-1-1"))
  check(rt.reservedWireIds["m-rel"] == true, "B5-36: manifest stays reserved after part 1 of 2")
  W.Ingest.HandleEvent(rt, "CHAT_MSG_WHISPER", whisperArgs("part two", "Alice", 31, "Player-1-1"))
  check(rt.reservedWireIds["m-rel"] == nil, "B5-36: manifest releases reservation after final part")

  -- Warm RememberWireId without reserve flag does not grow reservedWireIds.
  local beforeRes = countKeys(rt.reservedWireIds)
  Send.NewWireId(rt) -- warm up usedWireIds
  Send.RememberWireId(rt, "warm-only-1")
  check(countKeys(rt.reservedWireIds) == beforeRes,
    "B5-36: warm RememberWireId without reserve does not grow reservedWireIds")

  -- Store swap keeps active commExpect reservations while pruning persisted ids.
  local swapRt, swapClock = seedRig()
  incoming(swapRt, "seed", "Alice", 1)
  Send.RememberWireId(swapRt, "persisted-id")
  Send.NewWireId(swapRt) -- warm on store A first (sets usedWireIdsStore = store A, seq = 1)
  local activeId = base36(swapClock.now) .. "-" .. base36((swapRt.messageReactionWireSequence or 0) + 1)
  check(deliver(swapRt, Comm.EncodeIdentity(activeId, "still pending"), "Alice") == true,
    "B5-36 swap: active identity queued after warm")
  local newStore = {
    conversations = {
      ["wow::WOW::alice"] = {
        channel = "WOW",
        displayName = "Alice",
        messages = {
          { id = "s1", direction = "in", kind = "user", text = "old", sentAt = swapClock.now, wireId = "persisted-id" },
        },
      },
    },
    threads = {},
  }
  swapRt.store = newStore
  local minted = Send.NewWireId(swapRt)
  check(swapRt.reservedWireIds["persisted-id"] == nil,
    "B5-36 swap: already-persisted id is pruned from reservedWireIds")
  check(swapRt.reservedWireIds[activeId] == true and minted ~= activeId,
    "B5-36 swap: active expectation reservation survives store swap and blocks collision (minted "
      .. tostring(minted) .. ", active " .. tostring(activeId) .. ")")
end

-- ── B5-44: isSenderToken ASCII controls + case-insensitive reaction keys ────
do
  -- UTF-8 accented and 0x80-0x9F continuation bytes pass; ASCII controls and pipe fail.
  check(Comm.EncodeReaction("set", "m-1", "heart", "Zo\195\171") ~= nil,
    "B5-44: EncodeReaction admits accented UTF-8 sender")
  check(Comm.EncodeReaction("set", "m-1", "heart", "A\128b\159c") ~= nil,
    "B5-44: EncodeReaction admits 0x80-0x9F UTF-8 continuation bytes")
  check(Comm.EncodeReaction("set", "m-1", "heart", "a|b") == nil,
    "B5-44: EncodeReaction rejects pipe delimiter in sender")
  check(Comm.EncodeReaction("set", "m-1", "heart", "a\000b") == nil,
    "B5-44: EncodeReaction rejects NUL in sender")
  check(Comm.EncodeReaction("set", "m-1", "heart", "a\nb") == nil,
    "B5-44: EncodeReaction rejects LF control in sender")
  check(Comm.EncodeReaction("set", "m-1", "heart", "a\127b") == nil,
    "B5-44: EncodeReaction rejects DEL control in sender")

  -- Case-insensitive reaction matching on set and remove.
  local rt = seedRig()
  local key = incoming(rt, "react target", "Alice", 1)
  local msg = W.Store.Find(rt.store, key).messages[1]
  msg.wireId = "rx-ci-1"
  check(Comm.ApplyReaction(rt, key, "rx-ci-1", "set", "heart", "Alice") == true,
    "B5-44: initial reaction set")
  check(Comm.ApplyReaction(rt, key, "rx-ci-1", "set", "heart", "alice") == false,
    "B5-44: same emoji with different casing is a no-op")
  check(Comm.ApplyReaction(rt, key, "rx-ci-1", "set", "joy", "ALICE") == true,
    "B5-44: changed emoji with different casing replaces existing entry")
  local reactionCount = 0
  for _ in pairs(msg.reactions) do reactionCount = reactionCount + 1 end
  check(reactionCount == 1 and msg.reactions["ALICE"] == "joy" and msg.reactions["Alice"] == nil,
    "B5-44: case-insensitive set keeps a single entry without duplicates")
  check(Comm.ApplyReaction(rt, key, "rx-ci-1", "remove", "joy", "alice") == true,
    "B5-44: remove matches existing reaction case-insensitively")
  check(msg.reactions == nil, "B5-44: removing the sole reaction clears message.reactions")
end

if failed == 0 then
  print("whispers_comm_spec: ok (" .. checks .. " checks)")
else
  print(("whispers_comm_spec: %d failure(s) of %d checks"):format(failed, checks))
  os.exit(1)
end
