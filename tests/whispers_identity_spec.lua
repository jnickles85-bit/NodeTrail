-- whispers_identity_spec.lua — Whispers Identity (spec §7, §17, amendments
-- A1 / A2 / A9).
--
-- Pins:
--   I1  conversation key building: shared `wow::` / `bnet::` prefixes, the
--       unknown-shape fallback `<profileId>::<contactKey>`;
--   I2  ShortName: a pcall failure (Ambiguate throws) returns the input; a
--       missing Ambiguate returns the input;
--   I3  A1 — ambiguous name resolution lands in the quarantine thread; never
--       nil, never dropped; quarantined threads never match resolution;
--   I4  A2 — a BN contact with no BattleTag resolves to an in-memory
--       ephemeral key and migrates onto the BattleTag key when it lands; a
--       BN key is never persisted as `bnet::<number>`;
--   I5  A9 — string.lower leaves accented capitals alone;
--   I6  contacts: faction inference from raceTag, profile ids, BN contact
--       shape.
--
-- Run from the repo root:  lua5.1 tests/whispers_identity_spec.lua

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
local Identity = W.Identity
local Store = W.Store

-- ── I1: key building ────────────────────────────────────────────────────────
check(Identity.BuildConversationKey("tester-realm", "WOW::bob") == "wow::WOW::bob",
  "WOW contact key builds the shared wow:: prefix")
check(Identity.BuildConversationKey("tester-realm", "BN::bob#1234") == "bnet::BN::bob#1234",
  "BN contact key builds the shared bnet:: prefix")
check(Identity.BuildConversationKey("tester-realm", "PARTY::x") == "tester-realm::PARTY::x",
  "an unknown contactKey shape falls back to <profileId>::<contactKey>")
check(Identity.BuildConversationKey("tester-realm", nil) == "tester-realm::nil",
  "a nil contactKey falls back without throwing")
check(not Identity.BuildConversationKey("tester-realm", "WOW::bob"):find("tester-realm", 1, true),
  "a WOW whisper key carries no local profile id (history is shared across characters)")

-- ── I2: ShortName under a failing Ambiguate ─────────────────────────────────
local realAmbiguate = _G.Ambiguate
_G.Ambiguate = function(name, kind)
  return name, kind
end
check(Identity.ShortName("Bob-Realm") == "Bob-Realm", "ShortName passes the name through Ambiguate")
_G.Ambiguate = function()
  error("secret value in Ambiguate")
end
local okShort, short = pcall(Identity.ShortName, "Bob-Realm")
check(okShort and short == "Bob-Realm", "ShortName catches an Ambiguate failure and returns the input")
check(Identity.NormalizeName("Bob-Realm") == "bob-realm", "NormalizeName survives the same failure via pcall")
_G.Ambiguate = nil
check(Identity.ShortName("Bob") == "Bob", "ShortName returns the input without Ambiguate")
check(Identity.ShortName(nil) == nil, "ShortName of nil is nil")
check(Identity.NormalizeName(nil) == "", "NormalizeName of nil is the empty canonical name")
_G.Ambiguate = realAmbiguate

-- ── I5: A9 lowercase limit ──────────────────────────────────────────────────
check(Identity.NormalizeName("Bob") == "bob", "plain ASCII names lowercase")
check(string.lower("Élandra") == "Élandra", "Lua 5.1 string.lower does not fold É (the A9 limit)")
check(Identity.NormalizeName("Élandra") == "Élandra",
  "A9: an accented capital keys on the raw accented name — documented edge, not a surprise")
check(Identity.NormalizeName("Ändvari") == "Ändvari", "A9: Ä is left alone too")
check(Identity.NormalizeName("Ørvar") == "Ørvar", "A9: Ø is left alone too")

-- ── I6: contacts, faction, profile ids ──────────────────────────────────────
local contact = Identity.FromWhisper("Bob", nil, { className = "Mage", classTag = "MAGE", raceName = "Human", raceTag = "Human" })
check(contact.channel == "WOW", "FromWhisper channel WOW")
check(contact.canonicalName == "bob", "FromWhisper canonical name is lowercased short name")
check(contact.contactKey == "WOW::bob", "FromWhisper contact key is WOW::<canonical>")
check(contact.displayName == "Bob", "FromWhisper display name is the shortened name")
check(contact.factionName == "Alliance", "Alliance inferred from raceTag Human")
check(Identity.InferFaction("Scourge") == "Horde", "Horde inferred from Scourge")
check(Identity.InferFaction("Pandaren") == nil, "an unknown race infers no faction")
check(Identity.InferFaction({}) == nil, "a table raceTag never throws (pcall)")
check(Identity.InferFaction(Identity.FromWhisper("X", nil, { raceTag = "Tauren" }).raceTag) == "Horde",
  "FromWhisper infers faction when playerInfo omitted it")

check(Identity.BuildLocalProfileId("Bob", "Realm") == "bob-realm", "profile id is lowercased name-realm")
check(Identity.BuildLocalProfileId("Bob") == "bob", "profile id is the name alone without a realm")
check(Identity.BuildLocalProfileId("", "Realm") == nil, "profile id is nil for an empty name")

check(Identity.ResolveLocalProfileId({}) == "current",
  "no identity API at all (test harness) => 'current'")
check(Identity.ResolveLocalProfileId({ unitFullName = function() return "Bob", "Realm" end }) == "bob-realm",
  "UnitFullName drives the profile id in game")
check(Identity.ResolveLocalProfileId({ unitName = function() return "Bob" end, getRealmName = function() return "Realm" end }) == "bob-realm",
  "UnitName + GetRealmName fallback drives the profile id")

local bn = Identity.FromBattleNet(14, {
  battleTag = "Bob#1234",
  accountName = "Bob",
  gameAccountInfo = { characterName = "Bobby", realmName = "Realm", playerGuid = "Player-1-9" },
}, { classTag = "WARRIOR", raceTag = "Orc" })
check(bn.channel == "BN", "FromBattleNet channel BN")
check(bn.contactKey == "BN::bob#1234", "BN contact key uses the BattleTag only (A2)")
check(bn.canonicalName == "bob#1234", "BN canonical name is the lowercased BattleTag")
check(bn.displayName == "Bob#1234", "BN display name is the BattleTag")
check(bn.battleTag == "Bob#1234", "battleTag carried on the contact")
check(bn.gameAccountName == "Bobby-Realm", "gameAccountName is character-realm")
check(bn.guid == "Player-1-9", "guid from the resolved game account")
check(bn.factionName == "Horde", "faction inferred from the race tag")

local bnNoTag = Identity.FromBattleNet(14, { accountName = "Mystery" }, {})
check(bnNoTag.contactKey == nil, "A2: a BN contact with no BattleTag has NO numeric contactKey")
check(bnNoTag.unresolved == true, "A2: the tagless BN contact is flagged unresolved")
check(not tostring(bnNoTag.contactKey):find("BN::14", 1, true), "no BN::<number> key shape exists")
check(bnNoTag.displayName == "Mystery", "a tagless contact still has a display name")

-- ── I3: A1 — ambiguity lands in quarantine, never dropped ───────────────────
local rt = H.NewRuntime(W)
local conversations = rt.store.conversations
conversations["wow::WOW::bob-elwynn"] = Store.NewRecord.New("wow::WOW::bob-elwynn", { channel = "WOW", displayName = "Bob-Elwynn" })
conversations["wow::WOW::bob-stormwind"] = Store.NewRecord.New("wow::WOW::bob-stormwind", { channel = "WOW", displayName = "Bob-Stormwind" })

local key, count = Identity.ResolveWhisperConversation(rt, "Bob", "WOW")
check(key == nil, "two threads share the short name 'Bob' => not unique")
check(count == 2, "the match count is reported (2)")
local orKey, quarantined = Identity.ResolveOrQuarantine(rt, "Bob", "WOW")
check(orKey == "quarantine::bob", "A1: ambiguous resolution files under quarantine::<normalized name>")
check(quarantined == true, "A1: ResolveOrQuarantine says the key is a quarantine thread")
check(orKey ~= nil, "A1: the resolution is never nil — never dropped")

key, count = Identity.ResolveWhisperConversation(rt, "Bob-Elwynn", "WOW")
check(key == "wow::WOW::bob-elwynn" and count == 1, "a realm-qualified target matches its exact thread")

key, count = Identity.ResolveWhisperConversation(rt, "carl", "WOW")
check(key == nil and count == 0, "zero matches reports no unique conversation")

-- A quarantined thread is not a real contact: it never takes part in
-- resolution (or it would match itself forever).
conversations["quarantine::bob"] = Store.NewRecord.New("quarantine::bob", { channel = "WOW", displayName = "Bob" })
conversations["quarantine::bob"].needsResolution = true
key, count = Identity.ResolveWhisperConversation(rt, "Bob-Elwynn", "WOW")
check(key == "wow::WOW::bob-elwynn", "a quarantined thread is excluded from resolution")
check(Identity.IsQuarantineKey("quarantine::bob"), "IsQuarantineKey names the quarantine prefix")
check(not Identity.IsQuarantineKey("wow::WOW::bob"), "a wow key is not a quarantine key")
conversations["quarantine::bob"] = nil

check(Identity.QuarantineKey("  Some Body  ") == "quarantine::some body",
  "QuarantineKey normalizes the display name")
check(Identity.QuarantineKey("") == "quarantine::unknown", "an empty name still gets a quarantine key")

-- Unique base-name match: one stored thread, the target has no realm.
conversations["wow::WOW::bob-stormwind"] = nil
key, count = Identity.ResolveWhisperConversation(rt, "Bob", "WOW")
check(key == "wow::WOW::bob-elwynn" and count == 1, "one base-name match resolves uniquely")

-- BN resolution: by account id first, then battleTag / gameAccountName / displayName.
local bnKey = "bnet::BN::bob#1234"
local bnConv = Store.NewRecord.New(bnKey, { channel = "BN", displayName = "Bob#1234", battleTag = "Bob#1234", bnetAccountID = 14 })
conversations[bnKey] = bnConv
key, count = Identity.ResolveWhisperConversation(rt, 14, "BN")
check(key == bnKey and count == 1, "BN resolves by bnetAccountID")
key, count = Identity.ResolveWhisperConversation(rt, "Bob#1234", "BN")
check(key == bnKey and count == 1, "BN resolves by battleTag")

-- ── I4: A2 — unresolved BN conversation is in memory and migrates ───────────
local bnrt = H.NewRuntime(W)
local bnetApi = {
  GetAccountInfoByID = function() return nil end,
}
bnrt.bnetApi = bnetApi

local payload1 = W.Ingest.BuildPayload(bnrt, "CHAT_MSG_BN_WHISPER", "secret hello", "Mystery#1", 0, 0, 0, 0, 0, 0, 0, 0, 501, "Player-1-9", 14)
local stored1, info1 = W.Ingest.HandlePayload(bnrt, "CHAT_MSG_BN_WHISPER", payload1)
check(info1 ~= nil and info1.conversationKey == "unresolved::bn:14",
  "A2: a BN whisper with no BattleTag lands on the session-ephemeral key, got " .. tostring(info1 and info1.conversationKey))
check(bnrt.store.transient["unresolved::bn:14"] ~= nil, "A2: the unresolved conversation lives in memory")
check(bnrt.store.conversations["unresolved::bn:14"] == nil,
  "A2: the unresolved conversation is never written to the saved table")
check(Identity.IsEphemeralKey("unresolved::bn:14"), "the unresolved key is ephemeral")
check(not Identity.IsEphemeralKey("bnet::BN::bob#1234"), "a BattleTag key is not ephemeral")

-- The BattleTag lands: the same account now resolves.
bnetApi.GetAccountInfoByID = function(id)
  if id == 14 then
    return {
      bnetAccountID = 14,
      battleTag = "Mystery#1234",
      gameAccountInfo = { characterName = "Myst", realmName = "Realm", playerGuid = "Player-1-9" },
    }
  end
  return nil
end
local payload2 = W.Ingest.BuildPayload(bnrt, "CHAT_MSG_BN_WHISPER", "second line", "Myst-Realm", 0, 0, 0, 0, 0, 0, 0, 0, 502, "Player-1-9", 14)
local stored2, info2 = W.Ingest.HandlePayload(bnrt, "CHAT_MSG_BN_WHISPER", payload2)
local targetKey = "bnet::BN::mystery#1234"
check(info2 ~= nil and info2.conversationKey == targetKey,
  "A2: the resolved BattleTag key is bnet::BN::<lowercased tag>, got " .. tostring(info2 and info2.conversationKey))
check(bnrt.store.transient["unresolved::bn:14"] == nil,
  "A2: the unresolved conversation migrated away")
local migrated = bnrt.store.conversations[targetKey]
check(migrated ~= nil and #migrated.messages == 2,
  "A2: both lines live on the BattleTag conversation after migration")
check(migrated ~= nil and migrated.messages[1].text == "secret hello",
  "A2: the earlier unresolved line moved over intact")
check(migrated ~= nil and migrated.messages[2].text == "second line",
  "A2: the new line appended after it")

-- A2: a BN key is never persisted as bnet::<number>.
local leaked = false
for key in pairs(bnrt.store.conversations) do
  if key == "bnet::14" or key == "bnet::BN::14" or key == "unresolved::bn:14" then
    leaked = true
  end
end
check(not leaked, "A2: no bnet::<number> key exists in the saved table")

-- The session map BattleTag -> live bnetIDAccount is kept for BNSendWhisper.
check(W.Transport.LookupBnetID(bnrt.bnetIDByBattleTag, "Mystery#1234") == 14,
  "A2: Transport remembered BattleTag -> bnetAccountID for the session")

if failed == 0 then
  print(("whispers_identity_spec: ok (%d checks)"):format(checks))
else
  print(("whispers_identity_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
