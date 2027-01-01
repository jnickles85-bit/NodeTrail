-- whispers_moderation_spec.lua — Whispers moderation: the block list (a day /
-- a week / forever) and the channel keyword filter rules.
-- (WhisperMessenger-parity "Moderation" card, Dec 29 2026; the optional
-- Requests tab was removed — a stranger's whisper takes the normal path.)
--
-- Pins:
--   N1  the Requests feature is gone: no requestsTab setting (defaults / fill
--       key / user setting), no Options box, no requests bucket on the account
--       or the store, no Requests tab or entry anywhere in the tab bar
--       (TAB_ORDER / TAB_LABELS / tab width / SelectTab("requests") refused /
--       three tab buttons built), no Accept/Delete request actions or notice
--       text, and no Requests token left in the shipped Whispers sources;
--   N2  a stranger's whisper with the default settings takes the normal path
--       (a normal thread, unread counted, alert fired) as on main;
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
--   B7  old saves are nil-safe (blocks / settings seeded; corrupt values kept
--       under _corrupt; no requests key is written);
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

-- ── N1 / B7 / K1: settings + nil-safe stores ────────────────────────────────
-- N1: the Requests setting never existed on this head — no default, no fill
-- key, no user setting, no engine surface.
eq(W.SETTINGS_DEFAULTS.requestsTab, nil, "N1. no requestsTab default in SETTINGS_DEFAULTS")
local fillSeen, userSeen = false, false
for _, key in ipairs(W.SETTINGS_FILL_KEYS) do if key == "requestsTab" then fillSeen = true end end
for _, key in ipairs(W.USER_SETTINGS) do if key == "requestsTab" then userSeen = true end end
check(not fillSeen, "N1. requestsTab is not a settings fill key")
check(not userSeen, "N1. requestsTab is not a user setting")
check(Moderation.RequestsEnabled == nil and Moderation.Requests == nil and Moderation.FindRequest == nil
  and Moderation.RequestCount == nil and Moderation.ShouldHoldRequest == nil and Moderation.HoldRequest == nil
  and Moderation.TrimRequests == nil and Moderation.ExpireRequests == nil
  and Moderation.AcceptRequest == nil and Moderation.DeleteRequest == nil,
  "N1. the Moderation engine exposes no Requests surface")
check(W.SETTINGS_DEFAULTS.keywordFilters == nil, "K1. keywordFilters has no fill default (nil = no rules)")

local fresh = { schemaVersion = 1, conversations = {}, settings = {} }
W.SeedAccountStore(fresh)
check(type(fresh.blocks) == "table" and next(fresh.blocks) == nil, "B7. SeedAccountStore seeds an empty blocks table")
check(fresh.requests == nil, "N1. SeedAccountStore seeds no requests bucket")
local corrupt = { schemaVersion = 1, conversations = {}, settings = {}, blocks = "garbage" }
W.SeedAccountStore(corrupt)
check(type(corrupt.blocks) == "table" and corrupt._corrupt.blocks == "garbage",
  "B7. a non-table blocks value is kept under _corrupt and reset")
local oldSave = { schemaVersion = 1, conversations = {}, settings = {} }
W.FillSettingsDefaults(oldSave.settings)
eq(oldSave.settings.requestsTab, nil, "N1. an old save fills no requestsTab")
eq(#Moderation.Keywords({ accountState = oldSave }), 0, "K1. an old save reads no keyword rules")

-- N1: no Requests token in the shipped Whispers sources or the Options page.
do
  local files = {
    "MightiePack/Options.lua",
    "MightiePack/Modules/Whispers/Moderation.lua",
    "MightiePack/Modules/Whispers/Core.lua",
    "MightiePack/Modules/Whispers/Ingest.lua",
    "MightiePack/Modules/Whispers/Window.lua",
    "MightiePack/Modules/Whispers/Store.lua",
    "MightiePack/Modules/Whispers/Send.lua",
    "MightiePack/Modules/Whispers/Actions.lua",
  }
  local tokens = {
    "requestsTab", "WhispersRequestsTab", "RequestsEnabled", "RequestCount",
    "FindRequest", "HoldRequest", "ShouldHoldRequest", "ExpireRequests",
    "AcceptRequest", "DeleteRequest", "TrimRequests", "RequestRecord",
    "ActiveRequestRecord", "RequestName", "ConfirmDeleteRequest",
    "REQUEST_NOTICE", "REQUEST_ACCEPT", "REQUEST_DELETE", "REQUEST_BUTTON",
    "REQUESTS_TAB", "ALL_TABS", "TabOrder", "TabEnabled", "isDraftTarget",
    "requestAcceptBtn", "requestDeleteBtn", "REQUEST_METADATA_FIELDS",
    "No message requests",
  }
  local leftovers = {}
  for _, rel in ipairs(files) do
    local handle = io.open(root .. "/" .. rel, "r")
    check(handle ~= nil, "N1. source readable: " .. rel)
    if handle ~= nil then
      local text = handle:read("*a")
      handle:close()
      for _, token in ipairs(tokens) do
        if text:find(token, 1, true) ~= nil then
          leftovers[#leftovers + 1] = rel .. ": " .. token
        end
      end
    end
  end
  eq(#leftovers, 0, "N1. no Requests token remains in the shipped sources — got "
    .. table.concat(leftovers, ", "))
end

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

-- ── N2: default settings — a stranger's whisper takes the normal path ───────
local rtDef, clockDef = makeRt()
trackAlerts(rtDef)
eq(rtDef.store.requests, nil, "N1. the store carries no requests bucket")
local sconv, sres = Ingest.Dispatch(rtDef, "CHAT_MSG_WHISPER", whisperArgs("hello", "Stranger", "S1"))
check(sres ~= nil and sres.stored == true and sres.held ~= true and sres.blocked ~= true,
  "N2. with the default settings a stranger whisper is stored as usual (no hold, no block)")
check(sconv ~= nil and Store.Find(rtDef.store, "wow::WOW::stranger") == sconv,
  "N2. a stranger whisper with the default settings opens a normal thread")
eq(sconv and sconv.unreadCount, 1, "N2. the stranger thread counts unread as on main")
eq(#alerts, 1, "N2. the stranger whisper alerts (sound / flash / toast) as on main")
eq(rtDef.accountState.requests, nil, "N1. no requests bucket is written on ingest")
-- A second whisper lands on the same thread.
clockDef.now = clockDef.now + 5
Ingest.Dispatch(rtDef, "CHAT_MSG_WHISPER", whisperArgs("second line", "Stranger", "S2"))
eq(#Store.Find(rtDef.store, "wow::WOW::stranger").messages, 2, "N2. a second whisper appends to the thread")
eq(#alerts, 2, "N2. the second whisper alerts too")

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

-- ── B3: a lapsed Battle.net block stops answering at once ───────────────────
-- Hark's HOLD of d6cc266: the speaker gate's characterName loop and Blocks()
-- never checked expiresAt, and PruneBlocks only sweeps on a 30 s bucket, so
-- an expired BN block kept dropping the account's lines for up to 30 s past
-- its expiry. His sequence, in one prune bucket so the sweep cannot rescue
-- the read: block for a day at t=3000007, read 2 s before expiry (blocked),
-- then 5 s after (gone). FAILS at d6cc266.
local rtL, clockL = makeRt({ clock = { now = 3000007 } })
local lapseRec = Moderation.BlockContact(rtL,
  { channel = "BN", battleTag = "Bob#1234", gameAccountName = "Bob" }, "day")
check(lapseRec ~= nil and type(lapseRec.characterName) == "string"
  and lapseRec.characterName ~= "",
  "B3. precondition: the BN block carries the account's character name")
eq(lapseRec and lapseRec.expiresAt, 3000007 + 86400,
  "B3. the day block expires at start + 86400")
clockL.now = lapseRec.expiresAt - 2
check(Moderation.IsSpeakerBlocked(rtL, "Bob") ~= nil,
  "B3. two seconds before expiry the speaker is still blocked")
eq(#Moderation.Blocks(rtL), 1, "B3. two seconds before expiry Blocks() lists the block")
clockL.now = lapseRec.expiresAt + 5
check(Moderation.IsSpeakerBlocked(rtL, "Bob") == nil,
  "B3. five seconds after expiry the speaker is no longer blocked")
eq(#Moderation.Blocks(rtL), 0, "B3. five seconds after expiry Blocks() is empty")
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
local nobodyThread, freshRes = Ingest.Dispatch(rtDrop, "CHAT_MSG_WHISPER", whisperArgs("hi", "Nobody", "B2"))
check(freshRes ~= nil and freshRes.blocked ~= true, "B3. an unblocked stranger still lands normally")
check(nobodyThread ~= nil and Store.Find(rtDrop.store, "wow::WOW::nobody") == nobodyThread,
  "B3. the unblocked stranger's whisper opens a normal thread")
eq(nobodyThread and nobodyThread.unreadCount, 1, "B3. the unblocked stranger counts unread")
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
local rtK = makeRt()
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
local rtF = makeRt({ track = true, settings = { keywordFilters = { "gold" } },
  clock = { now = 5000 } })
rtF.isFightOrPvP = function() return false end
trackAlerts(rtF)
-- Whisper — never filtered.
local wconv = Ingest.Dispatch(rtF, "CHAT_MSG_WHISPER", whisperArgs("selling gold cheap", "Seller", "W1"))
check(wconv ~= nil and wconv.messages ~= nil, "K4. a whisper with the keyword is stored (never filtered)")
eq(wconv and wconv.unreadCount, 1, "K4. the whisper threads normally (unread counted)")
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
local rtFight = makeRt({ track = true, settings = { keywordFilters = { "gold" } } })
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
-- Client reads when no seam is injected: IsEncounterInProgress / combat /
-- IsInInstance. PvP is an INSTANCE property now: a PvP realm outside any
-- instance (UnitIsPVP true, instanceType "none") does not suspend.
local rtClient = makeRt({ track = true, settings = { keywordFilters = { "gold" } } })
local origEncounter, origLockdown, origCombat, origInstance = _G.IsEncounterInProgress,
  _G.InCombatLockdown, _G.UnitAffectingCombat, _G.IsInInstance
_G.IsEncounterInProgress = function() return false end
_G.InCombatLockdown = function() return false end
_G.UnitAffectingCombat = function() return false end
_G.UnitIsPVP = function() return false end
_G.IsInInstance = function() return false, "none" end
check(Moderation.FightSuspended(rtClient) == false, "K5. calm client reads: filter active")
_G.IsEncounterInProgress = function() return true end
check(Moderation.FightSuspended(rtClient) == true, "K5. IsEncounterInProgress true suspends the filter")
_G.IsEncounterInProgress = function() return false end
-- PvP realm, no instance: UnitIsPVP alone must NOT suspend.
_G.UnitIsPVP = function() return true end
check(Moderation.FightSuspended(rtClient) == false,
  "K5. a PvP realm outside any instance (UnitIsPVP true, type \"none\") does NOT suspend")
_G.IsInInstance = function() return true, "pvp" end
check(Moderation.FightSuspended(rtClient) == true, "K5. inside a \"pvp\" instance suspends the filter")
_G.IsInInstance = function() return true, "arena" end
check(Moderation.FightSuspended(rtClient) == true, "K5. inside an \"arena\" instance suspends the filter")
for _, instanceType in ipairs({ "party", "raid", "scenario" }) do
  _G.IsInInstance = function() return true, instanceType end
  check(Moderation.FightSuspended(rtClient) == false,
    "K5. inside instance type " .. tostring(instanceType) .. " (not PvP) does NOT suspend")
end
_G.IsInInstance = function() return true end -- inside, type unreadable
check(Moderation.FightSuspended(rtClient) == false,
  "K5. inside an instance with no readable type does NOT suspend")
_G.IsInInstance = function() return false, "none" end
_G.UnitIsPVP = function() return false end
_G.UnitAffectingCombat = function() return true end
check(Moderation.FightSuspended(rtClient) == true, "K5. UnitAffectingCombat true suspends the filter")
_G.UnitAffectingCombat = function() return false end
_G.InCombatLockdown = function() return true end
check(Moderation.FightSuspended(rtClient) == true, "K5. InCombatLockdown true suspends the filter")
_G.IsEncounterInProgress, _G.InCombatLockdown, _G.UnitAffectingCombat, _G.IsInInstance =
  origEncounter, origLockdown, origCombat, origInstance
_G.UnitIsPVP = nil
-- No API at all: unknown => fail open (suspended, the line is kept).
check(Moderation.FightSuspended(rtClient) == true, "K5. with no client API at all the filter stands down (fail open)")

-- ── m-03 (audit): Block / Unblock notify; PruneBlocks throttle; keyword cache ─
-- Block and Unblock refresh the Pack Settings blocked list via notifyChanged.
do
  local rtN = makeRt()
  local notes = 0
  local origNotify = W.NotifySettingsChanged
  W.NotifySettingsChanged = function() notes = notes + 1 end
  check(Moderation.Block(rtN, "WOW::notify-me", "forever") ~= nil, "m-03. precondition: block written")
  check(notes == 1, "m-03. Block calls notifyChanged (got " .. notes .. ")")
  check(Moderation.Unblock(rtN, "WOW::notify-me") == true, "m-03. precondition: unblock written")
  check(notes == 2, "m-03. Unblock calls notifyChanged (got " .. notes .. ")")
  W.NotifySettingsChanged = origNotify
end
-- PruneBlocks scans at most once per 30 s bucket; IsBlocked still answers
-- nil for a lapsed record on the first read after expiry, inside the window.
do
  local rtP, clockP = makeRt()
  clockP.now = 2000000 -- bucket boundary (2000000 / 30 = 66666.67 -> 66666)
  rtP.accountState.blocks = {}
  Moderation.Block(rtP, "WOW::scan-me", "forever")
  rtP.accountState.blocks["WOW::stale1"] = "malformed"
  check(Moderation.IsBlocked(rtP, "WOW::scan-me") ~= nil, "m-03. precondition: block live")
  check(rtP.accountState.blocks["WOW::stale1"] == nil,
    "m-03. first read in a new bucket scans: malformed entry pruned")
  rtP.accountState.blocks["WOW::stale2"] = "malformed"
  rtP.accountState.blocks["WOW::lapsed"] = { key = "WOW::lapsed", expiresAt = clockP.now - 1 }
  check(Moderation.IsBlocked(rtP, "WOW::lapsed") == nil,
    "m-03. an expired block stops blocking on the first read after it lapses")
  check(rtP.accountState.blocks["WOW::stale2"] ~= nil,
    "m-03. second read in the same bucket does not rescan (malformed entry survives)")
  clockP.now = clockP.now + (Moderation.PRUNE_BUCKET_SECONDS or 30)
  check(Moderation.IsBlocked(rtP, "WOW::scan-me") ~= nil, "m-03. live block still stands next bucket")
  check(rtP.accountState.blocks["WOW::stale2"] == nil,
    "m-03. next bucket scans again: malformed entry pruned")
end
-- Keywords: Sanitize runs once per settings write, not per read; a keyword
-- added through SetKeywords blocks immediately.
do
  local rtK2 = makeRt({ settings = {} })
  local calls = 0
  local origSanitize = Moderation.SanitizeKeywords
  Moderation.SanitizeKeywords = function(list)
    calls = calls + 1
    return origSanitize(list)
  end
  Moderation.SetKeywords({ "gold" }, rtK2)
  calls = 0
  Moderation.Keywords(rtK2)
  Moderation.Keywords(rtK2)
  check(calls == 0, "m-03. repeated Keywords reads do not re-sanitise (got " .. calls .. ")")
  Moderation.SetKeywords({ "gold", "newrule" }, rtK2)
  check(calls == 1, "m-03. SetKeywords sanitises once, reads stay cached (got " .. calls .. ")")
  check(Moderation.MatchKeyword("selling newrule now", Moderation.Keywords(rtK2)) == "newrule",
    "m-03. a keyword added via SetKeywords blocks immediately")
  Moderation.SanitizeKeywords = origSanitize

  -- B4-63: pre-lowered cache avoids per-match string.lower on cached keywords,
  -- while raw arrays passed directly still match case-insensitively.
  local origLower = string.lower
  local lowerCalls = 0
  string.lower = function(s)
    lowerCalls = lowerCalls + 1
    return origLower(s)
  end
  local cached = Moderation.Keywords(rtK2)
  lowerCalls = 0
  local hit = Moderation.MatchKeyword("NEWRULE offer", cached)
  string.lower = origLower
  check(hit == "newrule", "B4-63. cached keyword matches case-insensitively")
  check(lowerCalls == 1, "B4-63. MatchKeyword only lowered the message text, not cached keywords (calls = " .. lowerCalls .. ")")
  check(Moderation.MatchKeyword("hello WORLD", { "World" }) == "World",
    "B4-63. MatchKeyword still handles raw uncached keyword arrays")

  -- B4-60c: pruneBucket is per-rt so one runtime pruning does not suppress another.
  local rtP1 = makeRt({ clock = 1000 })
  local rtP2 = makeRt({ clock = 1000 })
  rtP1.accountState.blocks = { ["WOW::mira"] = { expiresAt = 900 } }
  rtP2.accountState.blocks = { ["WOW::orin"] = { expiresAt = 900 } }
  check(Moderation.PruneBlocks(rtP1) == true, "B4-60c. first runtime prunes expired block")
  check(Moderation.PruneBlocks(rtP2) == true, "B4-60c. second runtime in same bucket still prunes its own expired block")
  check(Moderation.PruneBlocks(rtP1) == false, "B4-60c. same runtime stays throttled inside bucket")
end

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

-- ── N1 / N2 / B4: the Window surface ─────────────────────────────────────────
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

-- N1: the tab bar is exactly Whispers | Groups | Channels — no Requests tab.
eq(#M.TAB_ORDER, 3, "N1. TAB_ORDER carries the pinned three tabs")
eq(M.TAB_ORDER[1] .. "|" .. M.TAB_ORDER[2] .. "|" .. M.TAB_ORDER[3], "whispers|groups|channels",
  "N1. the tab bar is exactly Whispers | Groups | Channels")
eq(M.TAB_LABELS.requests, nil, "N1. no Requests tab label")
eq(M.RAIL_CAPTIONS.requests, nil, "N1. no Requests rail caption")
eq(M.TAB_COUNT, 3, "N1. TAB_COUNT is 3")
eq(Win.TabWidth(420), 122, "N1. the three-tab width at the 420 column is 122 as on main")
check(Win.TabOrder == nil and Win.TabCount == nil and Win.TabEnabled == nil,
  "N1. the Requests-era tab helpers are gone (TabOrder / TabCount / TabEnabled)")
Win.Show()
local tabButtons = 0
for _ in pairs(Ww.tabs) do tabButtons = tabButtons + 1 end
eq(tabButtons, 3, "N1. the frame builds exactly three tab buttons")
eq(Ww.tabs.requests, nil, "N1. no Requests tab button exists")
eq(Win.SelectTab("requests"), false, "N1. SelectTab refuses 'requests'")
eq(Win.ActiveTab(), "whispers", "N1. ActiveTab stays whispers")
world.character.activeTab = "requests"
eq(Win.ActiveTab(), "whispers", "N1. a stale saved activeTab = requests falls back to whispers")
world.character.activeTab = "whispers"
eq(Win.REQUEST_NOTICE, nil, "N1. no request notice text")
eq(Ww.requestAcceptBtn, nil, "N1. no request Accept footer button")
eq(Ww.requestDeleteBtn, nil, "N1. no request Delete footer button")
check(Win.AcceptRequest == nil and Win.DeleteRequest == nil and Win.ConfirmDeleteRequest == nil
  and Win.RequestRecord == nil and Win.ActiveRequestRecord == nil and Win.RequestName == nil,
  "N1. no Accept/Delete request actions exist")
world.account.requests = { ["wow::WOW::ghost"] = { messages = {}, request = true } }
world.character.activeTab = "requests"
eq(Win.ActiveTab(), "whispers", "N1. a stale requests bucket earns no tab")
world.character.activeTab = "whispers"
world.account.requests = nil

-- N2: a stranger's whisper through the real runtime with default settings.
local alertsW = {}
rtW.alertIncoming = function(key, message, isActive)
  alertsW[#alertsW + 1] = { key = key, message = message, isActive = isActive }
  return true
end
local strangerConv, strangerRes = Ww.Ingest.Dispatch(rtW, "CHAT_MSG_WHISPER",
  "hello there", "Stranger", "", "", "", "", "", "", "WL1", nil)
check(strangerRes ~= nil and strangerRes.stored == true and strangerRes.held ~= true,
  "N2. a stranger whisper on the live runtime is stored as a normal line")
check(strangerConv ~= nil and StoreW.Find(rtW.store, "wow::WOW::stranger") == strangerConv,
  "N2. the stranger whisper opens a normal thread (no Requests bucket)")
eq(strangerConv and strangerConv.unreadCount, 1, "N2. the stranger thread counts unread")
eq(#alertsW, 1, "N2. the stranger whisper alerts as on main")
eq(rtW.store.requests, nil, "N1. the live store has no requests bucket")

-- B4: the Window's blocked-thread notice (and its composer hiding).
ModW.BlockContact(rtW, { channel = "WOW", displayName = "Stranger" }, "day")
Win.Select("wow::WOW::stranger")
eq(Win.ReadOnlyNotice("wow::WOW::stranger"), Win.BLOCKED_NOTICE, "B4. a blocked contact's thread is read-only (notice text)")
Win.Refresh()
check(Ww.composer:IsShown() == false, "B4. the composer is hidden on a blocked thread")
ModW.UnblockContact(rtW, { channel = "WOW", displayName = "Stranger" })
eq(Win.ReadOnlyNotice("wow::WOW::stranger"), nil, "B4. unblocking clears the read-only notice")
Win.Refresh()
check(Ww.composer:IsShown() == true, "B4. the composer returns after unblocking")

print(("-- whispers_moderation_spec: %d checks, %d failed"):format(checks, failed))
io.stdout:flush()
if failed > 0 then
  os.exit(1)
end
