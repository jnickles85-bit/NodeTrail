-- whispers_names_spec.lua — two-word ("First Surname") names (Neon B-04 +
-- Tessa's six name bugs, card t_454d6e21, base 3ea9e7e).
--
-- WoW Forever names are "First Surname": UnitName("player") /
-- rt.localPlayerName is the FIRST name only, conversation keys and /who
-- use the full name with a space (wow::WOW::<first surname>). Pins:
--
--   N1  B-04: isSenderToken admits multi-word senders (trimmed, no `|`,
--       no control chars, 1..48 bytes) on encode / decode / apply;
--       other isToken validators stay strict.
--   N2  (b) same-first-name peers do not collide: reactions from
--       "Alice Smith" and "Alice Jones" (wire sender first name only,
--       as an old client sends it) land under the thread's display
--       name, and one peer's remove clears only its own reaction.
--   N3  (a) the local player's own reaction renders as "You"; a peer
--       reaction keeps the sender name. Local reactions go out under
--       the full display name when the client provides one
--       (rt.localPlayerFullName), else the first name.
--   N4  (d) resolveConversationKey fails closed: a CHAT_MSG_ADDON
--       sender arg that resolves to no stored thread is dropped,
--       counted as unresolvedSender, and creates no phantom presence
--       or typing entry; the full-name sender arg still resolves.
--   N5  (e) Ingest.isOwnSpeaker: a group/channel line whose
--       playerName is the full "First Surname" of the local player
--       classifies outgoing; a peer sharing the first name classifies
--       incoming; nil/empty stays fail-closed.
--   N6  (f) Mention: "@First Last" / "First Last" is a mention and
--       HighlightText wraps the FULL span; a plain first name still
--       matches; near-names (Alicia / Smythe) do not.
--
-- Run from the repo root:  lua5.1 tests/whispers_names_spec.lua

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
local function eq(got, want, msg)
  check(got == want, tostring(msg) .. " (got " .. tostring(got) .. ", want " .. tostring(want) .. ")")
end

local H = dofile(root .. "/tests/support/whispers.lua")
local pkg, W = H.Load(root)
local Comm = W.Comm
local Ingest = W.Ingest
local Mention = W.Mention
local Store = W.Store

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
  api.InChatMessagingLockdown = function() return api.lockdown == true end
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
  local rt, clock = H.NewRuntime(W, {
    chatApi = api,
    settings = opts.settings or {},
    localPlayerName = opts.localPlayerName or "Tester",
    localPlayerFullName = opts.localPlayerFullName,
    clock = opts.clock,
  })
  if opts.localPlayerFullName ~= nil then
    rt.localPlayerFullName = opts.localPlayerFullName
  end
  Comm.Enable(rt)
  return rt, clock, api
end

local function incoming(rt, text, name, lineID)
  local _, info = Ingest.HandleEvent(rt, "CHAT_MSG_WHISPER",
    whisperArgs(text, name, lineID, "Player-1-" .. tostring(lineID)))
  return info and info.conversationKey
end

local function deliver(rt, payload, sender)
  return Comm.HandleEvent(rt, "CHAT_MSG_ADDON", Comm.PREFIX, payload, "WHISPER", sender)
end

-- ── N1: B-04 — multi-word sender tokens ─────────────────────────────────────
do
  local encoded = Comm.EncodeReaction("set", "msg-1", "heart", "Alice Smith")
  check(encoded ~= nil, "N1: EncodeReaction admits a two-word sender (got nil)")
  local decoded = encoded ~= nil and Comm.Decode(encoded) or nil
  check(decoded ~= nil and decoded.type == "reaction" and decoded.sender == "Alice Smith",
    "N1: a spaced sender round-trips through Decode")
  local padded = Comm.Decode(Comm.EncodeReaction("set", "msg-1", "heart", "  Alice Smith  "))
  check(padded ~= nil and padded.sender == "Alice Smith", "N1: a padded sender is trimmed on the wire")
  check(Comm.EncodeReaction("set", "msg-1", "heart", "Alice") ~= nil,
    "N1: a one-word sender token stays valid")
  check(Comm.EncodeReaction("set", "msg-1", "heart", "Bad|Name") == nil,
    "N1: a sender carrying the `|` delimiter is refused")
  check(Comm.EncodeReaction("set", "msg-1", "heart", "Bad\nName") == nil,
    "N1: a sender carrying a control character is refused")
  check(Comm.EncodeReaction("set", "msg-1", "heart", "") == nil
    and Comm.EncodeReaction("set", "msg-1", "heart", "   ") == nil,
    "N1: an empty / whitespace-only sender is refused")
  check(Comm.EncodeReaction("set", "msg-1", "heart", string.rep("A", 49)) == nil
    and Comm.EncodeReaction("set", "msg-1", "heart", string.rep("A", 48)) ~= nil,
    "N1: the sender token stays capped at 48 bytes")
  check(Comm.Decode("1|R|S|msg-1|heart|Alice Smith") ~= nil,
    "N1: a spaced sender inside a 1|R| frame decodes instead of being dropped")
  check(Comm.Decode("1|I|bad id|00000000") == nil,
    "N1: the wire-id validator is NOT widened (space still refused)")
end

-- ── N1b: ApplyReaction with a spaced sender ──────────────────────────────────
do
  local rt, _, api = seedRig({ localPlayerName = "Tester" })
  local key = incoming(rt, "react to this", "Alice Smith", 1)
  deliver(rt, "1|H|31", "Alice Smith")
  local conversation = Store.Find(rt.store, key)
  local message = conversation.messages[#conversation.messages]
  message.wireId = "w-1"
  api.sent = {}
  check(Comm.ApplyReaction(rt, key, "w-1", "set", "heart", "Alice Smith") == true,
    "N1b: ApplyReaction accepts a spaced sender instead of refusing on token shape")
  check(type(message.reactions) == "table" and message.reactions["Alice Smith"] == "heart",
    "N1b: the spaced-sender reaction is stored")
end

-- ── N2: same-first-name peers do not collide ────────────────────────────────
do
  local rt, _, api = seedRig({ localPlayerName = "Tester" })
  local keySmith = incoming(rt, "hi from smith", "Alice Smith", 1)
  local keyJones = incoming(rt, "hi from jones", "Alice Jones", 2)
  check(keySmith ~= nil and keyJones ~= nil and keySmith ~= keyJones,
    "N2: Alice Smith and Alice Jones get distinct conversation keys")
  local convSmith, convJones = Store.Find(rt.store, keySmith), Store.Find(rt.store, keyJones)
  local msgSmith = convSmith.messages[#convSmith.messages]
  local msgJones = convJones.messages[#convJones.messages]
  msgSmith.wireId, msgJones.wireId = "w-smith", "w-jones"
  api.sent = {}
  -- An old-style peer sends only its first name in the frame; the thread
  -- (sender argument) decides whose reaction it is.
  check(deliver(rt, "1|R|S|w-smith|heart|Alice", "Alice Smith") == true,
    "N2: Smith's reaction (first-name wire sender) is accepted")
  check(msgSmith.reactions ~= nil and msgSmith.reactions["Alice Smith"] == "heart",
    "N2: Smith's reaction is stored under her full name")
  check(msgJones.reactions == nil, "N2: Smith's reaction does not land on Jones's thread")
  check(deliver(rt, "1|R|S|w-jones|joy|Alice", "Alice Jones") == true,
    "N2: Jones's reaction (same first name) is accepted")
  check(msgJones.reactions ~= nil and msgJones.reactions["Alice Jones"] == "joy",
    "N2: Jones's reaction is stored under her full name, not overwriting Smith's")
  check(msgSmith.reactions["Alice Smith"] == "heart", "N2: Smith's reaction survives Jones's set")
  check(deliver(rt, "1|R|D|w-jones|joy|Alice", "Alice Jones") == true,
    "N2: Jones's remove is accepted")
  check(msgJones.reactions == nil, "N2: Jones's remove clears her own reaction")
  check(msgSmith.reactions ~= nil and msgSmith.reactions["Alice Smith"] == "heart",
    "N2: Jones's remove does not clear Smith's reaction")
end

-- ── N3: wire sender is the first name; local storage keeps the full name ────
do
  local rt, _, api = seedRig({ localPlayerName = "Alice", localPlayerFullName = "Alice Carter" })
  local key = incoming(rt, "react to this", "Bob Carter", 1)
  deliver(rt, "1|H|31", "Bob Carter")
  local conversation = Store.Find(rt.store, key)
  local message = conversation.messages[#conversation.messages]
  message.wireId = "w-1"
  api.sent = {}
  check(Comm.SendReaction(rt, key, "w-1", "heart", "set") == true, "N3: SendReaction sends")
  check(#api.sent == 1 and api.sent[1].text == "1|R|S|w-1|heart|Alice",
    "N3: the wire sender is the first name only — a peer on main rejects a sender with a space (got " .. tostring(api.sent[1] and api.sent[1].text) .. ")")
  check(message.reactions ~= nil and message.reactions["Alice Carter"] == "heart",
    "N3: the local reaction is stored under the full name")
  check(message.reactions == nil or message.reactions["Alice"] == nil,
    "N3: the local reaction is not stored under the bare first name")

  -- Local-only apply (Window fallback path) uses the same identity.
  check(type(Comm.ApplyLocalReaction) == "function", "N3: Comm.ApplyLocalReaction exists")
  if type(Comm.ApplyLocalReaction) == "function" then
    local rt2 = seedRig({ localPlayerName = "Alice", localPlayerFullName = "Alice Carter" })
    local key2 = incoming(rt2, "second", "Bob Carter", 1)
    local msg2 = Store.Find(rt2.store, key2).messages[1]
    msg2.wireId = "w-2"
    check(Comm.ApplyLocalReaction(rt2, key2, "w-2", "set", "joy") == true
      and msg2.reactions ~= nil and msg2.reactions["Alice Carter"] == "joy",
      "N3: ApplyLocalReaction stores under the full name")
  end

  -- First-name-only fallback: keep the first name, still sendable.
  local rt3, _, api3 = seedRig({ localPlayerName = "Alice" })
  local key3 = incoming(rt3, "third", "Bob Carter", 1)
  deliver(rt3, "1|H|31", "Bob Carter")
  local msg3 = Store.Find(rt3.store, key3).messages[1]
  msg3.wireId = "w-3"
  api3.sent = {}
  check(Comm.SendReaction(rt3, key3, "w-3", "heart", "set") == true
    and api3.sent[1] ~= nil and api3.sent[1].text == "1|R|S|w-3|heart|Alice",
    "N3: without a full name the sender falls back to the first name")
end

-- ── N4: resolveConversationKey fails closed ─────────────────────────────────
do
  local rt, _, _ = seedRig({ localPlayerName = "Tester" })
  local key = incoming(rt, "hi", "Alice Smith", 1)
  check(deliver(rt, "1|H|31", "Alice Smith") == true and Comm.IsPeerKey(rt, key) == true,
    "N4: the full-name sender argument resolves to the stored thread (regression guard)")
  check(deliver(rt, "1|T|1", "Alice Smith") == true and Comm.IsTyping(rt, key) == true,
    "N4: typing from the full-name sender argument lands on the thread (regression guard)")

  local before = (rt.commStats and rt.commStats.unresolvedSender) or 0
  check(deliver(rt, "1|T|1", "Alice") == false,
    "N4: a first-name-only sender argument is dropped, not routed to a phantom thread")
  check(((rt.commStats and rt.commStats.unresolvedSender) or 0) == before + 1,
    "N4: the first-name-only sender bumps unresolvedSender")
  check(rt.commTyping["wow::WOW::alice"] == nil,
    "N4: first-name-only typing creates no typing state under a phantom key")
  check(rt.commPresence["wow::WOW::alice"] == nil,
    "N4: first-name-only hello/typing creates no phantom presence entry")
  check(deliver(rt, "1|H|31", "Nobody Here") == false
    and ((rt.commStats and rt.commStats.unresolvedSender) or 0) == before + 2,
    "N4: an unknown two-word sender is dropped and counted too")

  -- B5-43: Ambiguate("Name-Realm", "none") strips -Realm before lookup.
  local savedAmbiguate = _G.Ambiguate
  _G.Ambiguate = function(name, kind)
    if kind == "none" and type(name) == "string" then
      return (string.gsub(name, "%-.*$", ""))
    end
    return name
  end
  local okAmb = deliver(rt, "1|T|1", "Alice Smith-TestRealm")
  _G.Ambiguate = savedAmbiguate
  check(okAmb == true and key == "wow::WOW::alice smith" and Comm.IsTyping(rt, "wow::WOW::alice smith") == true,
    "N4/B5-43: Alice Smith-TestRealm resolves to wow::WOW::alice smith via Ambiguate")
end

-- ── N5: isOwnSpeaker — full "First Surname" event name ──────────────────────
do
  local function makeRt(track)
    local rt, clock = H.NewRuntime(W, {
      localPlayerName = "Alice",
      localPlayerFullName = "Alice Carter",
      now = function() return 2000000 end,
      sessionStamp = "stamp-names",
      getGuildInfo = function() return "Sunset Knights" end,
      getChannelName = function() return 1, "Trade - City", "Trade - City" end,
      getChannelList = function() return 1, "Trade - City", 2, "General" end,
      unitExists = function(u) return u == "player" end,
      unitGUID = function(u) return u == "player" and "Player-00000001" or nil end,
      unitIsGroupLeader = function(u) return u == "player" end,
      playerInfoByGUID = {},
    })
    rt.localPlayerFullName = "Alice Carter"
    if track then rt.characterState.trackedChannels = { ["trade - city"] = true } end
    return rt
  end
  local function feed(rt, eventName, text, playerName, lineID)
    return Ingest.Dispatch(rt, eventName, text, playerName, "", "", "", "", "", 0, "", "", lineID or "L1", nil)
  end

  local rt = makeRt(false)
  local _, rOwn = feed(rt, "CHAT_MSG_GUILD", "my line", "Alice Carter", "G1")
  local own = rOwn and rt.store.threads["group::guild::sunset knights"]
    and rt.store.threads["group::guild::sunset knights"].messages[1]
  check(own ~= nil and own.direction == "out",
    "N5: a guild line from the full name classifies outgoing (got " .. tostring(own and own.direction) .. ")")
  local _, rPeer = feed(rt, "CHAT_MSG_GUILD", "peer line", "Alice Jones", "G2")
  local peer = rt.store.threads["group::guild::sunset knights"].messages[2]
  check(peer ~= nil and peer.direction == "in",
    "N5: a guild line from a peer sharing the first name classifies incoming")
  local _, rNil = feed(rt, "CHAT_MSG_GUILD", "no speaker", nil, "G3")
  check(rNil ~= nil and rt.store.threads["group::guild::sunset knights"].messages[3].direction == "in",
    "N5: a nil speaker fails closed to incoming")

  local rtc = makeRt(true)
  local _, rcOwn = Ingest.Dispatch(rtc, "CHAT_MSG_CHANNEL", "my trade line", "Alice Carter", "",
    "Trade - City", "", "", "", 1, "Trade - City", "", "C1", nil)
  local chanConv = rtc.store.threads["channel::trade - city"]
  check(chanConv ~= nil and chanConv.messages[1] ~= nil and chanConv.messages[1].direction == "out",
    "N5: a channel line from the full name classifies outgoing")
  local _, rcPeer = Ingest.Dispatch(rtc, "CHAT_MSG_CHANNEL", "peer line", "Alice Jones", "",
    "Trade - City", "", "", "", 1, "Trade - City", "", "C2", nil)
  check(chanConv.messages[2] ~= nil and chanConv.messages[2].direction == "in",
    "N5: a channel line from a peer sharing the first name classifies incoming")

  -- First-name-only local identity (no full name): exact first-name lines
  -- still classify outgoing; a full-name peer line must NOT be claimed.
  local rtShort, _ = H.NewRuntime(W, {
    localPlayerName = "Alice", now = function() return 2000000 end,
    sessionStamp = "stamp-short", getGuildInfo = function() return "Sunset Knights" end,
    unitExists = function(u) return u == "player" end,
    unitGUID = function(u) return u == "player" and "Player-00000001" or nil end,
    unitIsGroupLeader = function(u) return u == "player" end,
    playerInfoByGUID = {},
  })
  feed(rtShort, "CHAT_MSG_GUILD", "bare first name", "Alice", "S1")
  check(rtShort.store.threads["group::guild::sunset knights"].messages[1].direction == "out",
    "N5: with no full name, an exact first-name line still classifies outgoing")
  feed(rtShort, "CHAT_MSG_GUILD", "peer full name", "Alice Carter", "S2")
  check(rtShort.store.threads["group::guild::sunset knights"].messages[2].direction == "in",
    "N5: with no full name, a full-name peer line is not claimed as own")
end

-- ── N6: @First Last mentions ─────────────────────────────────────────────────
do
  check(Mention.Matches("hi @Alice Carter, ready?", "Alice", "Alice Carter") == true,
    "N6: @First Last is a mention")
  check(Mention.Matches("hi Alice Carter", "Alice", "Alice Carter") == true,
    "N6: bare First Last is a mention")
  check(Mention.Matches("hi Alice", "Alice", "Alice Carter") == true,
    "N6: a plain first name still matches")
  check(Mention.Matches("alice you up?", "Alice", "Alice Carter") == true,
    "N6: a first name followed by a lowercase word is still a mention")
  check(Mention.Matches("@Alice you there?", "Alice", "Alice Carter") == true,
    "N6: @First followed by a lowercase word is still a mention")
  check(Mention.Matches("Alice I need a heal", "Alice", "Alice Carter") == true,
    "N6: a first name followed by the pronoun I is still a mention")
  check(Mention.Matches("alice I'm here", "Alice", "Alice Carter") == true,
    "N6: a first name followed by I'm is still a mention")
  check(Mention.Matches("Alice OMW", "Alice", "Alice Carter") == true,
    "N6: a first name followed by an all-caps word is still a mention")
  check(Mention.Matches("hi Alicia Carter", "Alice", "Alice Carter") == false,
    "N6: Alicia Carter is not Alice Carter")
  check(Mention.Matches("hi Alice Smythe", "Alice", "Alice Carter") == false,
    "N6: Alice Smythe is not Alice Carter (full-name miss, no first-token leak)")
  check(Mention.Matches("hi Alicia", "Alice", "Alice Carter") == false,
    "N6: Alicia is not Alice")
  check(Mention.Matches(nil, "Alice", "Alice Carter") == false
    and Mention.Matches("hi", nil, "Alice Carter") == false,
    "N6: nil inputs fail closed")

  -- N6b (#488 nit 7): detection searches PLAIN segments only, the same
  -- tokenisation HighlightText paints with. A name inside an escape —
  -- a link payload, a link's display text, a colour span, a texture
  -- path — is not a mention: the visible line never named the player,
  -- and the highlight could never paint it there.
  check(Mention.Matches("|Hplayer:Alice|h[Bob]|h says hi", "Alice", "Alice Carter") == false,
    "N6b: a name inside a hyperlink payload is not a mention")
  check(Mention.Matches("nice staff: |Hitem:12345|h[Alice's Staff]|h", "Alice", "Alice Carter") == false,
    "N6b: a name inside a link's display text is not a mention")
  check(Mention.Matches("|cff00ff00Alice|r says hi", "Alice", "Alice Carter") == false,
    "N6b: a name inside a colour span is not a mention")
  check(Mention.Matches([[|TInterface\Icons\Alice:0|t loot is here]], "Alice", "Alice Carter") == false,
    "N6b: a name inside a texture path is not a mention")
  check(Mention.Matches("Alice, look: |Hitem:12345|h[Staff]|h", "Alice", "Alice Carter") == true,
    "N6b: a name in plain text beside a link still matches")
  eq(Mention.HighlightText("|Hplayer:Alice|h[Bob]|h says hi", "Alice", "abcdef", "Alice Carter"),
    "|Hplayer:Alice|h[Bob]|h says hi", "N6b: HighlightText agrees — nothing to paint in a payload")

  eq(Mention.HighlightText("hi @Alice Carter!", "Alice", "abcdef", "Alice Carter"),
    "hi |cffabcdef@Alice Carter|r!", "N6: HighlightText wraps the full @First Last span")
  eq(Mention.HighlightText("hi Alice Carter and Alice", "Alice", "abcdef", "Alice Carter"),
    "hi |cffabcdefAlice Carter|r and |cffabcdefAlice|r",
    "N6: HighlightText wraps the full span and a bare first name separately")
  eq(Mention.HighlightText("hi Alice Smythe", "Alice", "abcdef", "Alice Carter"),
    "hi Alice Smythe", "N6: HighlightText leaves a near-name untouched")
  eq(Mention.HighlightText("hi Alice", "Alice", "abcdef", "Alice Carter"),
    "hi |cffabcdefAlice|r", "N6: HighlightText still wraps a plain first name")
  eq(Mention.HighlightText("Alice can you help", "Alice", "abcdef", "Alice Carter"),
    "|cffabcdefAlice|r can you help", "N6: HighlightText wraps a first name mid-sentence")

  local marked = { kind = "user", direction = "in", text = "hey @Alice Carter" }
  check(Mention.Mark(marked, "Alice", "Alice Carter") == true and marked.mention == true,
    "N6: Mark flags a First Last line")
  local near = { kind = "user", direction = "in", text = "hey @Alice Smythe" }
  check(Mention.Mark(near, "Alice", "Alice Carter") == false and near.mention == nil,
    "N6: Mark does not flag a near-name line")

  -- B5-42 / B9-01: accented and ASCII names respect UTF-8 punctuation boundaries under Lua 5.1.
  check(Mention.Matches("hey Zo\195\171!", "Zo\195\171") == true,
    "B5-42: accented mention matches 'hey Zoë!'")
  check(Mention.Matches("@Zo\195\171,", "Zo\195\171") == true,
    "B5-42: accented mention matches '@Zoë,'")
  check(Mention.Matches("Zo\195\171", "Zo\195\171") == true,
    "B5-42: accented mention matches standalone 'Zoë'")
  check(Mention.Matches("\226\128\156Zo\195\171\226\128\157", "Zo\195\171") == true,
    "B9-01: accented mention matches curly-quoted '“Zoë”'")
  check(Mention.Matches("Zo\195\171\226\128\153s", "Zo\195\171") == true,
    "B9-01: accented mention matches possessive 'Zoë’s'")
  check(Mention.Matches("Zo\195\171\240\159\152\128", "Zo\195\171") == true,
    "B9-01: accented mention matches emoji boundary 'Zoë😀'")
  check(Mention.Matches("Alice\226\128\153s", "Alice") == true,
    "B9-01: ASCII mention matches curly apostrophe 'Alice’s'")
  check(Mention.Matches("\226\128\156Alice\226\128\157", "Alice") == true,
    "B9-01: ASCII mention matches curly quotes '“Alice”'")
  check(Mention.Matches("Alice\226\128\148ok", "Alice") == true,
    "B9-01: ASCII mention matches em-dash 'Alice—ok'")
  check(Mention.Matches("Alice\226\128\166", "Alice") == true,
    "B9-01: ASCII mention matches ellipsis 'Alice…'")
  check(Mention.Matches("Alice\194\160hi", "Alice") == true,
    "B9-01: ASCII mention matches NBSP 'Alice\\194\\160hi'")
  check(Mention.Matches("Alice\240\159\152\128", "Alice") == true,
    "B9-01: ASCII mention matches emoji 'Alice😀'")
  check(Mention.Matches("Zo\195\171s", "Zo\195\171") == false,
    "B5-42: accented mention rejects trailing letter 'Zoës'")
  check(Mention.Matches("xZo\195\171", "Zo\195\171") == false,
    "B5-42: accented mention rejects leading letter 'xZoë'")
  check(Mention.Matches("AliceSmith", "Alice") == false,
    "B9-01: ASCII mention rejects trailing letter 'AliceSmith'")
  check(Mention.Matches("Alice1", "Alice") == false,
    "B9-01: ASCII mention rejects trailing digit 'Alice1'")
  check(Mention.Matches("xAlice", "Alice") == false,
    "B9-01: ASCII mention rejects leading letter 'xAlice'")
  check(Mention.Matches("Jos\195\169\195\169", "Jos\195\169") == false,
    "B9-01: accented mention rejects trailing accented letter 'Joséé'")

  -- B15-02: CJK punctuation and fullwidth ASCII boundaries (boundary-only; no name widening).
  check(Mention.Matches("Alice\227\128\130", "Alice") == true,
    "B15-02: ASCII mention matches ideographic full stop 'Alice。'")
  check(Mention.Matches("\227\128\130Alice", "Alice") == true,
    "B15-02: ASCII mention matches leading ideographic full stop '。Alice'")
  check(Mention.Matches("Zo\195\171\227\128\130", "Zo\195\171") == true,
    "B15-02: accented mention matches ideographic full stop 'Zoë。'")
  check(Mention.Matches("Alice\227\128\129", "Alice") == true,
    "B15-02: ASCII mention matches ideographic comma 'Alice、'")
  check(Mention.Matches("\227\128\129Alice", "Alice") == true,
    "B15-02: ASCII mention matches leading ideographic comma '、Alice'")
  check(Mention.Matches("Alice\239\188\140", "Alice") == true,
    "B15-02: ASCII mention matches fullwidth comma 'Alice，'")
  check(Mention.Matches("\239\188\140Alice", "Alice") == true,
    "B15-02: ASCII mention matches leading fullwidth comma '，Alice'")
  check(Mention.Matches("Alice\239\188\154", "Alice") == true,
    "B15-02: ASCII mention matches fullwidth colon 'Alice：'")
  check(Mention.Matches("\239\188\154Alice", "Alice") == true,
    "B15-02: ASCII mention matches leading fullwidth colon '：Alice'")
  check(Mention.Matches("Alice\239\188\129", "Alice") == true,
    "B15-02: ASCII mention matches fullwidth exclamation 'Alice！'")
  check(Mention.Matches("Alice\239\188\159", "Alice") == true,
    "B15-02: ASCII mention matches fullwidth question mark 'Alice？'")
  check(Mention.Matches("\227\128\140Alice\227\128\141", "Alice") == true,
    "B15-02: ASCII mention matches CJK corner brackets '「Alice」'")
  check(Mention.Matches("Zo\195\171\227\128\141", "Zo\195\171") == true,
    "B15-02: accented mention matches CJK closing bracket 'Zoë」'")
  check(Mention.Matches("\227\128\128Alice\227\128\128", "Alice") == true,
    "B15-02: ASCII mention matches ideographic space '　Alice　'")
  check(Mention.Matches("Alice\239\188\161", "Alice") == true,
    "B15-02: ASCII mention matches trailing fullwidth 'Ａ'")
  check(Mention.Matches("\239\189\129Alice", "Alice") == true,
    "B15-02: ASCII mention matches leading fullwidth 'ａ'")
  check(Mention.HighlightText("Alice\227\128\130", "Alice", "ffd100") == "|cffffd100Alice|r\227\128\130",
    "B15-02: HighlightText wraps mention cleanly before CJK full stop '。'")
  check(Mention.Matches("Alice\228\184\173", "Alice") == false,
    "B15-02: CJK ideograph U+4E2D stays a word character ('Alice中' rejected)")
end

-- ── N3-render: own reaction renders as "You" ────────────────────────────────
do
  -- Window.lua needs Theme + Emoji loaded first; build a fresh pack copy.
  local pkg2 = { addonName = "MightiePack" }
  pkg2.printed = {}
  pkg2.Print = function(msg) pkg2.printed[#pkg2.printed + 1] = tostring(msg) end
  _G.time = function() return 1700000000 end
  _G.GetNumAddOns = function() return 1 end
  _G.GetAddOnName = function() return "MightiePack" end
  local files = { "Theme.lua" }
  for _, name in ipairs({
    "Identity.lua", "Mention.lua", "TextLimits.lua", "MessageSplit.lua", "Emoji.lua",
    "Retention.lua", "Moderation.lua", "Store.lua", "Transport.lua", "Comm.lua",
    "Who.lua", "Pending.lua", "Ingest.lua", "Send.lua", "Filters.lua", "Core.lua",
  }) do
    files[#files + 1] = "Modules/Whispers/" .. name
  end
  files[#files + 1] = "Modules/Whispers/Window.lua"
  for _, rel in ipairs(files) do
    local chunk, err = loadfile(root .. "/MightiePack/" .. rel)
    check(chunk ~= nil, "N3-render: loadfile " .. rel .. ": " .. tostring(err))
    if chunk then
      local ok, e = pcall(chunk, "MightiePack", pkg2)
      check(ok, "N3-render: load " .. rel .. ": " .. tostring(e))
    end
  end
  local W2, Win = pkg2.Whispers, pkg2.Whispers.Window
  check(type(Win) == "table" and type(Win.ReactionsText) == "function",
    "N3-render: Win.ReactionsText is exposed for the reaction line")
  if type(Win) == "table" and type(Win.ReactionsText) == "function" then
    local account = { schemaVersion = 1, conversations = {}, settings = {} }
    local character = {}
    W2.FillCharacterDefaults(character)
    W2.FillSettingsDefaults(account.settings)
    local rt = W2.BuildRuntime({
      accountState = account, characterState = character,
      localProfileId = "tester-realm", localPlayerName = "Alice",
      localPlayerFullName = "Alice Carter", localPlayerClassTag = "MAGE",
      now = function() return 1700000000 end, chatApi = {}, bnetApi = {},
    })
    rt.localPlayerFullName = "Alice Carter"
    W2.rt = rt
    local heartTex = W2.Emoji.InlineMarkup(W2.Emoji.ByKey("heart"), 14)
    eq(Win.ReactionsText({
      { sender = "Alice Smith", key = "custom_star", text = "★" },
      { sender = "Alice Carter", key = "heart", text = "<3" },
    }), "★ Alice Smith  " .. heartTex .. " You",
      "N3-render: the own reaction renders as You, the peer keeps its name")
    local rtFirst = W2.BuildRuntime({
      accountState = account, characterState = character,
      localProfileId = "tester-realm", localPlayerName = "Alice",
      localPlayerClassTag = "MAGE",
      now = function() return 1700000000 end, chatApi = {}, bnetApi = {},
    })
    W2.rt = rtFirst
    eq(Win.ReactionsText({
      { sender = "Alice", key = "heart", text = "<3" },
      { sender = "Alice Jones", key = "custom_star", text = "★" },
    }), heartTex .. " You  ★ Alice Jones",
      "N3-render: first-name-only identity still renders You for its own key")
  end
end

io.stdout:write(("whispers_names_spec: %d checks, %d failed\n"):format(checks, failed))
os.exit(failed == 0 and 0 or 1)
