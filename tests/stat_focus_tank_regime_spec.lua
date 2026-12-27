-- stat_focus_tank_regime_spec.lua — a live tank can be reported crit-immune
-- (H7, Jeremy, Dec 14 2026).
--
-- THE DEFECT. `SF.ReadLive()` passes `ca._totals()`, and that table never
-- carries `totals.tank` — Tank.judge reads the tank stats itself. So on the
-- live client `regimeFor` fell through to its "Defense probe" fallback, and
-- that fallback was unfalsifiable: Defense still grants Miss, Dodge, Parry and
-- Block above the cap, so a positive Defense margin was guaranteed every time
-- and every live tank read "below 440 def" (or 435) forever, at any Defense.
-- The existing spec missed it because its fixture populated totals.tank
-- directly. Separately, the cap logic treated only "dungeon" as special and
-- defaulted everything else — leveling included — to the 440 raid cap, which
-- the Dec 13 Prot leveling ruling says tanks do not chase.
--
-- WHAT THIS PINS.
--   A. The live path: ReadLive attaches Tank.ReadTotals for a tank spec (on a
--      COPY — the advisor's cached totals object is never mutated), and the
--      regime follows the real Defense value in dungeon and raid.
--   B. Pure Evaluate: spec.playerDefense is honoured; with no live Defense
--      anywhere a positive Defense margin yields NO tag, never a false one.
--   C. Leveling: no raid-cap chase, so no cap tag at all.
--
-- Run from the repo root:  lua5.1 tests/stat_focus_tank_regime_spec.lua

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
UnitClass = function() return "WARRIOR", "WARRIOR" end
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
  assert(chunk, "loadfile " .. path .. ": " .. tostring(err))
  local ok, e = pcall(chunk, "MightiePack", pkg)
  assert(ok, "load " .. path .. ": " .. tostring(e))
end
local toc = assert(io.open(root .. "/MightiePack/MightiePack.toc", "r"))
local tocText = toc:read("*a")
toc:close()
for line in tocText:gmatch("[^\r\n]+") do
  local t = line:gsub("^%s+", ""):gsub("%s+$", "")
  if t ~= "" and not t:match("^##") then loadFile(t) end
end
check(pcall(pkg.EnableModules), "setup: enabled modules start cleanly")

local SF = pkg.Models and pkg.Models.StatFocus or nil
check(type(SF) == "table" and type(SF.ReadLive) == "function",
  "setup: StatFocus is loaded")
if type(SF) ~= "table" then os.exit(1) end

local CA = rawget(_G, "ChestAdvisor")
local Tank = pkg.Models and pkg.Models.Tank or nil
check(type(Tank) == "table" and type(Tank.ReadTotals) == "function",
  "setup: Models.Tank.ReadTotals exists")

-- ── Fixtures ────────────────────────────────────────────────────────────
local function protSpec(ctx, extra)
  local s = { class = "WARRIOR", classDisplay = "Warrior",
    profileLabel = "Protection", name = "Protection", weightsKey = "prot",
    role = "TANK", clientRole = "TANK", context = ctx or "dungeon", level = 60 }
  if type(extra) == "table" then
    for k, v in pairs(extra) do s[k] = v end
  end
  return s
end

-- Exactly the shape the advisor publishes: NO `tank` key.
local function advisorTotals()
  return {
    level = 60, pool = 0, regenCasting = 0, crit = 5, bonusHealing = 0,
    bonusDamage = 0, haste = 0,
    stats = { Strength = 200, Agility = 100, Stamina = 700, Intellect = 40,
      Spirit = 60, Armor = 9000 },
  }
end

local function tankTable(defense)
  return { hpMax = 9000, armor = 9000, defense = defense, dodge = 8, parry = 8,
    blockChance = 15, blockValue = 100, hpPerStamina = 10, level = 60 }
end

-- ── The live-client stubs ────────────────────────────────────────────────
local COMBAT = false
pkg.InCombat = function() return COMBAT end

local ctxNow, defNow = "dungeon", 440
local lastRawTotals = nil
CA.buildSpec = function() return protSpec(ctxNow) end
CA._totals = function()
  lastRawTotals = advisorTotals()   -- a fresh table each call, like the cache
  return lastRawTotals
end
local origReadTotals = Tank.ReadTotals
Tank.ReadTotals = function() return tankTable(defNow) end

-- ════════════════════════════════════════════════════════════════════
-- A. THE LIVE PATH (ReadLive) — the defect.
-- ════════════════════════════════════════════════════════════════════
do
  ctxNow, defNow = "dungeon", 440
  COMBAT = false
  local res = SF.ReadLive()
  check(type(res) == "table", "A1. ReadLive answers a table")
  check(type(res) == "table" and res.regime == "crit-immune",
    "A2. dungeon at 440 Defense reads crit-immune above the 435 cap (got "
    .. tostring(type(res) == "table" and res.regime) .. ")")
  check(lastRawTotals ~= nil and lastRawTotals.tank == nil,
    "A3. the advisor's totals table was NOT mutated (tank is "
    .. tostring(lastRawTotals and lastRawTotals.tank) .. ")")

  ctxNow, defNow = "raid", 438
  local res2 = SF.ReadLive()
  check(type(res2) == "table" and res2.regime == "below 440 def",
    "A4. raid at 438 reads below the 440 cap (got "
    .. tostring(type(res2) == "table" and res2.regime) .. ")")

  ctxNow, defNow = "raid", 445
  local res3 = SF.ReadLive()
  check(type(res3) == "table" and res3.regime == "crit-immune",
    "A5. raid at 445 reads crit-immune (got "
    .. tostring(type(res3) == "table" and res3.regime) .. ")")
end

-- ════════════════════════════════════════════════════════════════════
-- B. PURE EVALUATE — playerDefense, and the honest nil.
-- ════════════════════════════════════════════════════════════════════
do
  local res = SF.Evaluate(protSpec("raid", { playerDefense = 445 }), advisorTotals())
  check(type(res) == "table" and res.regime == "crit-immune",
    "B1. spec.playerDefense is honoured (got "
    .. tostring(type(res) == "table" and res.regime) .. ")")

  -- No live Defense anywhere, but the tank model still reports a POSITIVE
  -- Defense margin (Defense pays avoidance above the cap). The old fallback
  -- turned that into "below 440 def"; it must now be nil.
  local origJudge = Tank.judge
  -- The model's own `context` is what regimeFor reads (ctxRaw prefers the
  -- judge's live context over spec.context), so this stub reports "raid" the
  -- way the real Tank model does.
  Tank.judge = function(stats, _, spec, totals)
    if type(stats) == "table" and stats.Defense ~= nil then
      return { margin = 0.008, context = "raid" }
    end
    return { margin = 0, context = "raid" }
  end
  local res2 = SF.Evaluate(protSpec("raid"), advisorTotals())
  Tank.judge = origJudge
  check(type(res2) == "table", "B2. the evaluation still answers")
  check(type(res2) == "table" and res2.regime == nil,
    "B3. a positive Defense margin with no live Defense yields NO tag (got "
    .. tostring(type(res2) == "table" and res2.regime) .. ")")
end

-- ════════════════════════════════════════════════════════════════════
-- C. LEVELING: NO RAID-CAP CHASE.
-- ════════════════════════════════════════════════════════════════════
do
  local low = advisorTotals()
  low.tank = tankTable(250)
  local r1 = SF.Evaluate(protSpec("leveling"), low)
  check(type(r1) == "table" and r1.regime == nil,
    "C1. leveling at 250 Defense shows no cap tag (got "
    .. tostring(type(r1) == "table" and r1.regime) .. ")")

  local high = advisorTotals()
  high.tank = tankTable(450)
  local r2 = SF.Evaluate(protSpec("leveling"), high)
  check(type(r2) == "table" and r2.regime == nil,
    "C2. leveling at 450 Defense shows no cap tag either (got "
    .. tostring(type(r2) == "table" and r2.regime) .. ")")
end

Tank.ReadTotals = origReadTotals

if failed > 0 then
  io.stderr:write(tostring(failed) .. " of " .. tostring(checks) .. " check(s) failed\n")
  os.exit(1)
end
print("stat_focus_tank_regime_spec: ok (" .. tostring(checks) .. " checks)")
