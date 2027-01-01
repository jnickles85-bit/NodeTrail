-- whispers_friendlist_calls_spec.lua — B-01 + IMP-02 (Dec 29 2026).
--
-- Jeremy's in-client probe on main (Dec 29 2026):
--   C_FriendList.IsIgnored("Xyz")     works
--   C_FriendList.IsIgnored(f,"Xyz") -> bad argument #1 (Usage: C_FriendList.IsIgnored(token))
--
-- The Whispers module passed its own C_FriendList table as argument #1 at
-- every friend-list call site (`pcall(fl.GetFriendInfo, fl, name)`, the
-- IsIgnored loop, AddFriend, AddIgnore/DelIgnore, and Who.lua's two
-- GetFriendInfo reads). Every one of those calls raised on the client, pcall
-- swallowed it, and the read silently answered nil/false.
--
-- Pins (all use the STRICT C_FriendList mock from tests/support/strictmocks.lua,
-- which throws on a table first argument exactly as the client does):
--   F0  the strict mock itself bites: a table-first call raises;
--   F1  Actions.CharacterOnline — true / false / unknown from GetFriendInfo(name);
--   F2  Actions.FriendState — GetFriendInfo(name) then IsFriend(guid);
--   F3  Actions.IgnoreState — IsIgnored(name), then IsIgnoredOrMuted(name);
--   F4  Actions.AddFriend / SetIgnored — AddFriend(name), AddIgnore(name),
--       DelIgnore(name) receive the bare name;
--   F5  Who.ReadCharacterOnline — GetFriendInfo(short) and the base-name
--       fallback GetFriendInfo("Alice") for "Alice-TestRealm"; presence moves
--       on FRIENDLIST_UPDATE;
--   F6  source scan: no table-first friend-list call remains anywhere in
--       MightiePack/Modules/Whispers/.
--
-- Fails on e0aa7ea (the strict mock throws, pcall answers nil/false).
--
-- Run from the repo root:  lua5.1 tests/whispers_friendlist_calls_spec.lua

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
local Strict = dofile(root .. "/tests/support/strictmocks.lua")

local pkg, W = H.Load(root)
local Actions, Who, Store = W.Actions, W.Who, W.Store
local rt = H.NewRuntime(W, { localPlayerName = "Tester" })
local function addConversation(key, fields)
  local conversation = Store.NewRecord.New(key, fields or {})
  for k, v in pairs(fields or {}) do conversation[k] = v end
  conversation.messages = conversation.messages or {}
  rt.store.conversations[key] = conversation
  return conversation
end
local alice = addConversation("wow::WOW::alice", {
  channel = "WOW", displayName = "Alice", contactDisplayName = "Alice",
})
local bob = addConversation("wow::WOW::bob", {
  channel = "WOW", displayName = "Bob", contactDisplayName = "Bob",
})
local dave = addConversation("wow::WOW::dave", {
  channel = "WOW", displayName = "Dave", contactDisplayName = "Dave",
})
addConversation("wow::WOW::carol", {
  channel = "WOW", displayName = "Carol Crusher", contactDisplayName = "Carol Crusher",
})

-- ── F0: the strict mock cannot bless a table-first call ─────────────────────
local state = {
  friends = { Alice = { connected = true }, Bob = { connected = false } },
  ignored = { Alice = true },
  isFriend = { guidAlice = true },
}
local h = Strict.install(state)
check(type(h.fl) == "table", "F0. strict C_FriendList installed")
local okTable, errTable = pcall(function() return h.fl.IsIgnored(h.fl, "Alice") end)
check(okTable == false and tostring(errTable):find("bad argument #1", 1, true) ~= nil,
  "F0. the strict mock raises on a table first argument — got: " .. tostring(errTable))
check(h.fl.IsIgnored("Alice") == true, "F0. the strict mock answers the real convention")
check(type(h.getWhoInfo) == "function" and _G.GetWhoInfo ~= nil,
  "F0. the strict GetWhoInfo global is installed")

-- ── F1: Actions.CharacterOnline ─────────────────────────────────────────────
check(Actions.CharacterOnline("Alice") == true,
  "F1. CharacterOnline reads GetFriendInfo(name).connected == true")
check(Actions.CharacterOnline("Bob") == false,
  "F1. CharacterOnline reads GetFriendInfo(name).connected == false")
check(Actions.CharacterOnline("Nobody") == nil,
  "F1. CharacterOnline answers nil (unknown) for a name the list does not hold")

-- ── F2: Actions.FriendState ─────────────────────────────────────────────────
local aliceContact = Actions.ContactOf(rt, "wow::WOW::alice")
local bobContact = Actions.ContactOf(rt, "wow::WOW::bob")
local daveContact = Actions.ContactOf(rt, "wow::WOW::dave")
check(Actions.FriendState(aliceContact) == true,
  "F2. FriendState true for a listed friend (GetFriendInfo(name))")
check(Actions.FriendState(daveContact) == false,
  "F2. FriendState false when the list answers nothing for the name")
-- IsFriend(guid) path: no GetFriendInfo at all
local savedGetFriendInfo = h.fl.GetFriendInfo
h.fl.GetFriendInfo = nil
dave.guid = "guidDave"
state.isFriend.guidDave = true
daveContact = Actions.ContactOf(rt, "wow::WOW::dave")
check(Actions.FriendState(daveContact) == true,
  "F2. FriendState falls back to IsFriend(guid) — no table first argument")
h.fl.GetFriendInfo = savedGetFriendInfo

-- ── F3: Actions.IgnoreState ─────────────────────────────────────────────────
check(Actions.IgnoreState(aliceContact) == true,
  "F3. IgnoreState true from IsIgnored(name)")
check(Actions.IgnoreState(bobContact) == false,
  "F3. IgnoreState false from IsIgnored(name)")
local savedIsIgnored = h.fl.IsIgnored
h.fl.IsIgnored = nil
state.ignoredOrMuted = { Bob = true }
check(Actions.IgnoreState(bobContact) == true,
  "F3. IgnoreState falls back to IsIgnoredOrMuted(name) — no table first argument")
h.fl.IsIgnored = savedIsIgnored

-- ── F4: Actions.AddFriend / SetIgnored ──────────────────────────────────────
check(Actions.AddFriend(rt, daveContact) == true,
  "F4. AddFriend succeeds through AddFriend(name)")
check(#state.addedFriends == 1 and state.addedFriends[1] == "Dave",
  "F4. AddFriend receives the bare name (got " .. tostring(state.addedFriends[1]) .. ")")
check(Actions.SetIgnored(rt, bobContact, true) == true,
  "F4. SetIgnored(true) succeeds through AddIgnore(name)")
check(#state.addedIgnores == 1 and state.addedIgnores[1] == "Bob",
  "F4. AddIgnore receives the bare name (got " .. tostring(state.addedIgnores[1]) .. ")")
check(Actions.SetIgnored(rt, aliceContact, false) == true,
  "F4. SetIgnored(false) succeeds through DelIgnore(name)")
check(#state.removedIgnores == 1 and state.removedIgnores[1] == "Alice",
  "F4. DelIgnore receives the bare name (got " .. tostring(state.removedIgnores[1]) .. ")")

-- ── F5: Who.ReadCharacterOnline + the base-name fallback ────────────────────
check(Who.ReadCharacterOnline(rt, "Alice") == true,
  "F5. Who.ReadCharacterOnline reads GetFriendInfo(short).connected")
check(Who.ReadCharacterOnline(rt, "Bob") == false,
  "F5. Who.ReadCharacterOnline answers false for an offline friend")
-- "Alice-TestRealm": the list holds "Alice"; the base-name fallback is the
-- second GetFriendInfo site in Who.lua.
check(Who.ReadCharacterOnline(rt, "Alice-TestRealm") == true,
  "F5. Who.ReadCharacterOnline falls back to the base name (GetFriendInfo(\"Alice\"))")
check(Who.HandleFriendListUpdate(rt) == true,
  "F5. FRIENDLIST_UPDATE moves presence from the friend list")
local presenceAlice = rt.presence and rt.presence["wow::WOW::alice"]
check(type(presenceAlice) == "table" and presenceAlice.online == true,
  "F5. Alice's presence observes online")

-- ── F6: source scan — no table-first friend-list call left behind ───────────
local function readAll(path)
  local f = io.open(path, "r")
  if not f then return "" end
  local text = f:read("*a")
  f:close()
  return text
end
for _, name in ipairs({ "Actions.lua", "Who.lua", "Core.lua", "Window.lua" }) do
  local text = readAll(root .. "/MightiePack/Modules/Whispers/" .. name)
  check(text ~= "", "F6. read " .. name)
  check(text:find("pcall(fl.GetFriendInfo, fl", 1, true) == nil,
    "F6. " .. name .. " never passes the table to GetFriendInfo")
  check(text:find("pcall(fl.IsFriend, fl", 1, true) == nil,
    "F6. " .. name .. " never passes the table to IsFriend")
  check(text:find("pcall(fl.AddFriend, fl", 1, true) == nil,
    "F6. " .. name .. " never passes the table to AddFriend")
  check(text:find("pcall(fn, fl,", 1, true) == nil,
    "F6. " .. name .. " never passes the table to a friend-list method")
end

-- ── B4-64: combat lockdown fail-closed guards on Actions ────────────────────
do
  local savedCombat = _G.InCombatLockdown
  local savedInviteUnit = _G.InviteUnit
  local savedGuildInvite = _G.GuildInvite
  local calls = 0
  _G.InviteUnit = function() calls = calls + 1; return true end
  _G.GuildInvite = function() calls = calls + 1; return true end

  _G.InCombatLockdown = function() return true end
  check(Actions.InviteToParty(rt, daveContact) == false, "B4-64. InviteToParty refuses in combat")
  check(Actions.InviteToGuild(rt, daveContact) == false, "B4-64. InviteToGuild refuses in combat")
  check(Actions.AddFriend(rt, daveContact) == false, "B4-64. AddFriend refuses in combat")
  check(Actions.SetIgnored(rt, bobContact, true) == false, "B4-64. SetIgnored refuses in combat")
  check(calls == 0, "B4-64. no protected client action fired in combat")

  _G.InCombatLockdown = function() error("lockdown boom") end
  check(Actions.InviteToParty(rt, daveContact) == false, "B4-64. InviteToParty fails closed when InCombatLockdown throws")
  check(Actions.InviteToGuild(rt, daveContact) == false, "B4-64. InviteToGuild fails closed when InCombatLockdown throws")
  check(Actions.AddFriend(rt, daveContact) == false, "B4-64. AddFriend fails closed when InCombatLockdown throws")
  check(Actions.SetIgnored(rt, bobContact, true) == false, "B4-64. SetIgnored fails closed when InCombatLockdown throws")

  _G.InCombatLockdown = savedCombat
  _G.InviteUnit = savedInviteUnit
  _G.GuildInvite = savedGuildInvite
end

h.restore()
if failed == 0 then
  print("whispers_friendlist_calls_spec: ok (" .. checks .. " checks)")
else
  print("whispers_friendlist_calls_spec: " .. failed .. " FAIL / " .. checks)
  os.exit(1)
end
