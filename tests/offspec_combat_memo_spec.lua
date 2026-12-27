-- offspec_combat_memo_spec.lua — an in-combat off-spec verdict is never
-- memoised, and the LootRoll re-judge paths evict the memo (H6, Dec 14 2026).
--
-- THE DEFECT. `OS.EvaluateLink` memoises per link, keyed on the judgement
-- epoch. Two things never move that epoch: combat ending (the ChestAdvisor
-- arm only bumps when this epoch cached a refusal) and item-data arrival
-- (it rescans). So a verdict judged while a secret field was withheld from
-- the structured read — PR #307's scenario, where a worn line drops whole
-- and a TRADE_OFF can read as a false UPGRADE — stayed in the memo and was
-- replayed by every later render, including LootRoll's re-judge.
--
-- WHAT THIS PINS.
--   A. An in-combat evaluation is returned but NOT stored; once combat ends
--      the same link re-judges without any epoch change.
--   B. A clean out-of-combat answer still hits the memo (A-25 unchanged).
--   C. OS.ClearCache() evicts, so the next render re-judges at the same epoch.
--   D. LootRoll evicts before it refreshes, on both PLAYER_REGEN_ENABLED and
--      the debounced item-data path, so a stale in-combat verdict cannot be
--      replayed. (Driven through LR's real onEvent; the pixel-level badge is
--      covered by loot_roll_rejudge_spec.)
--
-- Run from the repo root:  lua5.1 tests/offspec_combat_memo_spec.lua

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

local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install({ width = 1920, height = 1080 })

local currentClass = "PALADIN"
UnitClass = function() return currentClass, currentClass end
UnitLevel = function() return 60 end
GetAddOnMetadata = function(name, what)
  if name ~= "MightiePack" then return nil end
  if what == "Version" then return "0.4.13-dev" end
  if what == "Interface" then return "16001" end
  return nil
end
tinsert, tremove, tsort = table.insert, table.remove, table.sort
format = string.format
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end

MightiePackDB = { modules = { Touchstone = true }, seen = { firstRun = true }, bugCount = 0 }
StatForgeDB = { ui = { scale = 1 }, firstUse = false }
ChestAdvisorDB = { role = {} }
Enum = { TooltipDataType = { Item = 0 } }
TooltipDataProcessor = { AddTooltipPostCall = function() end }

local pkg = {}
local function loadFile(path)
  if not path:match("%.lua$") then return end -- harness: skip non-.lua TOC entries (client loads .xml)
  local chunk, err = loadfile(root .. "/MightiePack/" .. path)
  check(chunk ~= nil, "loadfile " .. path .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. path .. ": " .. tostring(e))
end
local toc = assert(io.open(root .. "/MightiePack/MightiePack.toc", "r"))
local tocText = toc:read("*a")
toc:close()
for line in tocText:gmatch("[^\r\n]+") do
  local t = line:gsub("^%s+", ""):gsub("%s+$", "")
  if t ~= "" and not t:match("^##") then loadFile(t) end
end
check(pcall(pkg.EnableModules), "0. enabled modules start cleanly")

local OS = pkg.OffSpec
local LR = pkg.LootRoll
local CA = rawget(_G, "ChestAdvisor")
check(type(OS) == "table" and type(OS.EvaluateLink) == "function",
  "0. pkg.OffSpec.EvaluateLink exists")
check(type(OS.ClearCache) == "function", "0. OS.ClearCache exists")
check(type(LR) == "table", "0. pkg.LootRoll exists")

-- ── The link and the mutable world ──────────────────────────────────────
local LINK = "|cff0070dd|Hitem:3001::::::::60:::::|h[Plate of Split Faith]|h|r"
C_Item = {
  GetItemInfoInstant = function(id)
    if id == 3001 then return id, "Armor", "Plate", "INVTYPE_CHEST" end
    return id, "Trade Goods", "Cloth", ""
  end,
}
ChestAdvisor.buildSpec = function()
  return { class = "PALADIN", weightsKey = "ret", role = "melee",
    clientRole = "DAMAGER", context = "dungeon", level = 60 }
end
ChestAdvisor._readWornLinks = function() return {} end

local COMBAT = false
pkg.InCombat = function() return COMBAT end

-- The world's answer for the off-spec. `judgeVerdict` is what the next
-- judgement will say; `judgeCalls` counts how often it ran. S4: EvaluateLink
-- only returns a table for an off-spec UPGRADE, so the re-judge legs vary the
-- reason (`judgeTag`) rather than the token.
local judgeVerdict = "UPGRADE"
local judgeTag = "first"
local judgeCalls = 0
ChestAdvisor._judgeQuestReward = function(link, loc, id, spec)
  judgeCalls = judgeCalls + 1
  if spec and spec.weightsKey == "holy" then
    return judgeVerdict, "spec judge: " .. tostring(judgeTag)
  end
  return "NOT_UPGRADE", "main spec says no"
end

-- The off-spec must be selected for EvaluateLink to do anything.
OS.Set("holy")
check(OS.Get() ~= nil and OS.Get().key == "holy", "0. the Holy off-spec is selected")

-- ════════════════════════════════════════════════════════════════════
-- A. IN COMBAT: RETURNED, NOT STORED.
-- ════════════════════════════════════════════════════════════════════
CA._judgeEpoch = 7
OS._evalCache = {}
COMBAT = true
judgeVerdict = "UPGRADE"
local rA = OS.EvaluateLink(LINK)
check(type(rA) == "table" and rA.verdict == "UPGRADE",
  "A1. in combat the evaluation is still computed and returned (got "
  .. tostring(type(rA) == "table" and rA.verdict or rA) .. ")")
check(OS._evalCache[LINK] == nil,
  "A2. the in-combat result is NOT memoised (cache entry: "
  .. tostring(OS._evalCache[LINK]) .. ")")

-- Combat ends. The epoch does NOT move (this is the bug's premise).
COMBAT = false
judgeTag = "out-of-combat"
local callsBefore = judgeCalls
local rA2 = OS.EvaluateLink(LINK)
check(type(rA2) == "table" and rA2.verdict == "UPGRADE"
    and rA2.reason == "spec judge: out-of-combat",
  "A3. out of combat the same link re-judges (got "
  .. tostring(type(rA2) == "table" and rA2.reason or rA2) .. ")")
check(judgeCalls > callsBefore, "A4. the re-judge really called the judge")
check(type(OS._evalCache[LINK]) == "table",
  "A5. the clean out-of-combat answer IS memoised")

-- ════════════════════════════════════════════════════════════════════
-- B. THE CLEAN CACHE STILL HITS (audit A-25 unchanged).
-- ════════════════════════════════════════════════════════════════════
local callsB = judgeCalls
local rB1 = OS.EvaluateLink(LINK)
local rB2 = OS.EvaluateLink(LINK)
check(rB1 == rB2 and rB1.verdict == "UPGRADE" and rB1.reason == "spec judge: out-of-combat",
  "B1. the cached answer replays")
check(judgeCalls == callsB, "B2. two out-of-combat renders cost no judge call (got "
  .. tostring(judgeCalls - callsB) .. ")")

-- ════════════════════════════════════════════════════════════════════
-- C. OS.ClearCache() EVICTS AT THE SAME EPOCH.
-- ════════════════════════════════════════════════════════════════════
local callsC = judgeCalls
OS.ClearCache()
check(next(OS._evalCache) == nil, "C1. the cache is empty after ClearCache")
judgeTag = "after-clear"
local rC = OS.EvaluateLink(LINK)
check(type(rC) == "table" and rC.verdict == "UPGRADE"
    and rC.reason == "spec judge: after-clear",
  "C2. the next render re-judges and sees the new answer")
check(judgeCalls > callsC, "C3. ClearCache forced a fresh judgement")

-- ════════════════════════════════════════════════════════════════════
-- D. LOOTROLL EVICTS BEFORE IT REFRESHES.
--    Seed the memo with a stale in-combat verdict, then drive LR's real
--    onEvent, and show the stale answer can no longer be replayed.
-- ════════════════════════════════════════════════════════════════════
check(LR.EnableRuntime() == true, "D0. LootRoll runtime starts")
local timerQueue = {}
C_Timer = {
  After = function(_, fn)
    if type(fn) == "function" then timerQueue[#timerQueue + 1] = fn end
  end,
}
local function drainTimers()
  local guard = 0
  while #timerQueue > 0 and guard < 100 do
    guard = guard + 1
    local fn = table.remove(timerQueue, 1)
    pcall(fn)
  end
end
local function fireEvent(ev, ...)
  local onEv = type(LR.events) == "table" and LR.events:GetScript("OnEvent") or nil
  if type(onEv) ~= "function" then return false end
  onEv(LR.events, ev, ...)
  return true
end

-- A stale UPGRADE in the memo, exactly as the combat window would leave it.
local function seedStale()
  OS._evalCache = {}
  OS._evalCache[LINK] = { epoch = CA._judgeEpoch, offKey = "holy",
    mainKey = "ret", result = { verdict = "UPGRADE", reason = "stale",
      specName = "Holy", specKey = "holy", line = "Off-spec upgrade (Holy)" } }
end
local function staleReplays()
  local r = OS.EvaluateLink(LINK)
  return type(r) == "table" and r.verdict == "UPGRADE"
end

-- D1. PLAYER_REGEN_ENABLED evicts, so the stale read cannot be replayed.
seedStale()
check(staleReplays(), "D1. the seeded stale entry replays before the regen (control)")
seedStale()
judgeTag = "D5"
COMBAT = false
LR._refreshDeferred = true   -- force the regen arm to refresh
local refreshed = 0
local origRefresh = LR.Refresh
LR.Refresh = function(...) refreshed = refreshed + 1; return origRefresh(...) end
check(fireEvent("PLAYER_REGEN_ENABLED"), "D2. the regen event is registered and delivered")
LR.Refresh = origRefresh
check(refreshed >= 1, "D3. LootRoll refreshed on regen")
check(next(OS._evalCache) == nil,
  "D4. the regen arm evicted the off-spec memo")
local rD = OS.EvaluateLink(LINK)
check(type(rD) == "table" and rD.verdict == "UPGRADE"
    and rD.reason == "spec judge: D5",
  "D5. after the regen the link re-judges (got "
  .. tostring(type(rD) == "table" and rD.reason or rD) .. ")")

-- D5n. The item-data arm is gated on a roll being on screen: item data
-- arriving for an auction, a tooltip or a world drop is not a roll's
-- business, and must schedule nothing and evict nothing.
seedStale()
judgeTag = "D5n"
timerQueue = {}
_G.GroupLootFrame1 = nil
check(fireEvent("GET_ITEM_INFO_RECEIVED", 3001, true),
  "D5n-a. GET_ITEM_INFO_RECEIVED is still registered")
check(#timerQueue == 0,
  "D5n-b. with NO roll frame shown, no refresh is scheduled (got "
  .. tostring(#timerQueue) .. ")")
check(next(OS._evalCache) ~= nil,
  "D5n-c. and the off-spec memo is left untouched")

-- The real-gameplay shape for D6-D9: a roll frame IS on screen.
_G.GroupLootFrame1 = { IsShown = function() return true end }

-- D6. Item-data arrival evicts too, through the debounced path.
seedStale()
check(staleReplays(), "D6. the seeded stale entry replays before item data (control)")
seedStale()
judgeTag = "D9"
timerQueue = {}
check(fireEvent("GET_ITEM_INFO_RECEIVED", 3001, true),
  "D7. GET_ITEM_INFO_RECEIVED is registered (a feature-on read)")
drainTimers()
check(next(OS._evalCache) == nil,
  "D8. the item-data refresh evicted the off-spec memo")
local rD2 = OS.EvaluateLink(LINK)
check(type(rD2) == "table" and rD2.verdict == "UPGRADE"
    and rD2.reason == "spec judge: D9",
  "D9. and the link re-judges (got "
  .. tostring(type(rD2) == "table" and rD2.reason or rD2) .. ")")

if failed > 0 then
  io.stderr:write(tostring(failed) .. " of " .. tostring(checks) .. " check(s) failed\n")
  os.exit(1)
end
print("offspec_combat_memo_spec: ok (" .. tostring(checks) .. " checks)")
