-- whispers_transport_spec.lua — B4-57 (W7) + B4-64 (W15) transport checks.
--
-- Pins:
--   T1  ScanFriendList uses Transport.ResolvedBattleTag (skips secret, empty,
--       non-string, and throwing-index battleTag entries);
--   T2  ResolveFriendByBattleTag uses Transport.ResolvedBattleTag on both the
--       friend-list scan and the GetAccountInfoByGUID fallback;
--   T3  numFriends(nil) returns nil cleanly even when global BNGetNumFriends
--       is installed (never indexes nil bnetApi);
--   T4  SendBattleNetWhisper treats numeric 0 / nil / true as success and
--       false / nonzero numeric refusal as failure.
--
-- Fictional names only. Run from the repo root:
--   lua tests/whispers_transport_spec.lua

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
local _, W = H.Load(root)
local Transport = W.Transport

-- ── T1: ScanFriendList uses ResolvedBattleTag ───────────────────────────────
do
  local savedSecret = _G.issecretvalue
  local secretTag = { __secret = true }
  _G.issecretvalue = function(v) return v == secretTag end

  local throwingInfo = setmetatable({ bnetAccountID = 105 }, {
    __index = function(_, key)
      if key == "battleTag" then error("protected battleTag") end
      return nil
    end,
  })
  local entries = {
    { bnetAccountID = 101, battleTag = "Mira#1234" },
    { bnetAccountID = 102, battleTag = secretTag },
    { bnetAccountID = 103, battleTag = "" },
    { bnetAccountID = 104, battleTag = 42 },
    throwingInfo,
    { bnetAccountID = 106, battleTag = "Orin#5678" },
  }
  local bnetApi = {
    GetNumFriends = function() return #entries end,
    GetFriendAccountInfo = function(index) return entries[index] end,
  }
  local map = Transport.ScanFriendList(bnetApi)
  check(map["Mira#1234"] ~= nil and map["Mira#1234"].bnetAccountID == 101,
    "T1: ScanFriendList keys valid battleTag")
  check(map["Orin#5678"] ~= nil and map["Orin#5678"].bnetAccountID == 106,
    "T1: ScanFriendList keeps subsequent valid entries after throwing/invalid rows")
  local count = 0
  for _ in pairs(map) do count = count + 1 end
  check(count == 2, "T1: ScanFriendList skips secret/empty/non-string/throwing tags (got " .. count .. ")")

  _G.issecretvalue = savedSecret
end

-- ── T2: ResolveFriendByBattleTag uses ResolvedBattleTag ─────────────────────
do
  local savedSecret = _G.issecretvalue
  local secretTag = { __secret = true }
  _G.issecretvalue = function(v) return v == secretTag end

  local entries = {
    { bnetAccountID = 201, battleTag = secretTag, isOnline = true },
    { bnetAccountID = 202, battleTag = "", isOnline = true },
    { bnetAccountID = 203, battleTag = "Vera#2468", isOnline = true },
  }
  local api1 = {
    GetNumFriends = function() return #entries end,
    GetFriendAccountInfo = function(index) return entries[index] end,
  }
  local found1 = Transport.ResolveFriendByBattleTag(api1, "Vera#2468")
  check(found1 ~= nil and found1.bnetAccountID == 203,
    "T2: ResolveFriendByBattleTag skips secret/empty tags and matches valid tag")

  local api2 = {
    GetNumFriends = function() return 0 end,
    GetFriendAccountInfo = function() return nil end,
    GetAccountInfoByGUID = function()
      return {
        bnetAccountID = 204,
        battleTag = secretTag,
        gameAccountInfo = { characterName = "Taro", isOnline = true },
      }
    end,
  }
  local okGuid, found2 = pcall(Transport.ResolveFriendByBattleTag, api2, "Taro#1357", "Player-1-999")
  check(okGuid == true and found2 == nil,
    "T2: ResolveFriendByBattleTag GUID fallback rejects secret battleTag without throwing")

  local api3 = {
    GetNumFriends = function() return 0 end,
    GetFriendAccountInfo = function() return nil end,
    GetAccountInfoByGUID = function()
      return {
        bnetAccountID = 205,
        battleTag = "Taro#1357",
        gameAccountInfo = { characterName = "Taro", isOnline = true },
      }
    end,
  }
  local found3 = Transport.ResolveFriendByBattleTag(api3, "Taro#1357", "Player-1-999")
  check(found3 ~= nil and found3.bnetAccountID == 205,
    "T2: ResolveFriendByBattleTag GUID fallback resolves valid battleTag")

  _G.issecretvalue = savedSecret
end

-- ── T3: numFriends(nil) with global BNGetNumFriends ─────────────────────────
do
  local savedBNGetNumFriends = _G.BNGetNumFriends
  local called = 0
  _G.BNGetNumFriends = function()
    called = called + 1
    return 3
  end
  local okScan, map = pcall(Transport.ScanFriendList, nil)
  check(okScan == true and type(map) == "table" and next(map) == nil,
    "T3: ScanFriendList(nil) returns empty table without throwing when BNGetNumFriends exists")
  check(called == 0, "T3: numFriends(nil) bails before calling BNGetNumFriends")

  local okRes, res = pcall(Transport.ResolveFriendByBattleTag, nil, "Mira#1234")
  check(okRes == true and res == nil,
    "T3: ResolveFriendByBattleTag(nil) returns nil cleanly")
  _G.BNGetNumFriends = savedBNGetNumFriends
end

-- ── T4: SendBattleNetWhisper numeric return codes (B4-64) ───────────────────
do
  local function apiAnswering(answer)
    return { SendWhisper = function() return answer end }
  end
  check(Transport.SendBattleNetWhisper(apiAnswering(nil), 1, "hi") == true,
    "T4: SendBattleNetWhisper accepts nil (no error)")
  check(Transport.SendBattleNetWhisper(apiAnswering(true), 1, "hi") == true,
    "T4: SendBattleNetWhisper accepts true")
  check(Transport.SendBattleNetWhisper(apiAnswering(0), 1, "hi") == true,
    "T4: SendBattleNetWhisper accepts numeric 0 (success)")
  check(Transport.SendBattleNetWhisper(apiAnswering(false), 1, "hi") == false,
    "T4: SendBattleNetWhisper rejects false")
  check(Transport.SendBattleNetWhisper(apiAnswering(3), 1, "hi") == false,
    "T4: SendBattleNetWhisper rejects nonzero numeric refusal (3 = throttled)")
  check(Transport.SendBattleNetWhisper(apiAnswering(9), 1, "hi") == false,
    "T4: SendBattleNetWhisper rejects nonzero numeric refusal (9 = error)")
end

if failed == 0 then
  print(("whispers_transport_spec: ok (%d checks)"):format(checks))
else
  print(("whispers_transport_spec: %d failure(s) of %d checks"):format(failed, checks))
  os.exit(1)
end
