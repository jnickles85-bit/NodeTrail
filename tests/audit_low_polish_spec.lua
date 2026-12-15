-- audit_low_polish_spec.lua — PR #335's six pack-owned polish fixes (Dec 15 2026).
--
--   1. BugReport's popup title prefers T.HeadingFont (survives Touchstone
--      being disabled/inert) and falls back to StatForge's applier.
--   2. Healer.drivingTerm on a REGIME CROSSING (boundBy changes): a mana-bound
--      -> time-bound crossing with zero haste is driven by MANA, not "haste".
--   3. LootRoll's item-data arm only runs while a roll frame is on screen.
--   4. GearRadar recognises "disc" as a healer spec key.
--   5. Sources' itemIDFromArg refuses a non-positive id ("0", "item:0",
--      "|Hitem:0:0|h[x]|h").
--   6. TooltipPhrasing classifies "<ctx> tank survivability: ..." as "tank".
--
-- Legs 3's negative case lives in offspec_combat_memo_spec Section D
-- (D5n-a/b/c) beside the timer harness it needs.
--
-- Run from the repo root:  lua5.1 tests/audit_low_polish_spec.lua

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
GetAddOnMetadata = function(name, what)
  if name ~= "MightiePack" then return nil end
  if what == "Version" then return "0.4.13-dev" end
  if what == "Interface" then return "16001" end
  return nil
end
tinsert, tremove, tsort = table.insert, table.remove, table.sort
format = string.format
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
RAID_CLASS_COLORS = { PALADIN = { r = 0.96, g = 0.55, b = 0.73 } }
MightiePackDB = { modules = { Touchstone = true }, seen = { firstRun = true }, bugCount = 0 }
StatForgeDB = { ui = { scale = 1 }, firstUse = false }
ChestAdvisorDB = { role = {} }
Enum = { TooltipDataType = { Item = 0 } }
TooltipDataProcessor = { AddTooltipPostCall = function() end }
UnitClass = function() return "PALADIN", "PALADIN" end
UnitLevel = function() return 60 end

local pkg = {}
local toc = assert(io.open(root .. "/MightiePack/MightiePack.toc", "r"))
local tocText = toc:read("*a")
toc:close()
for line in tocText:gmatch("[^\r\n]+") do
  local t = line:gsub("^%s+", ""):gsub("%s+$", "")
  if t ~= "" and not t:match("^##") then
    local chunk = loadfile(root .. "/MightiePack/" .. t)
    if chunk then pcall(chunk, "MightiePack", pkg) end
  end
end
if type(pkg.EnableModules) == "function" then pcall(pkg.EnableModules) end
check(type(pkg) == "table", "setup: the pack loads")

-- ── 1. BugReport popup title prefers T.HeadingFont ─────────────────────
-- With StatForge absent (or inert) the popup must still get the pack's
-- heading serif: T.HeadingFont is asked FIRST, and StatForge's own applier is
-- only the fallback when T.HeadingFont is missing or declines (false).
do
  check(type(pkg.OpenBugReport) == "function",
    "1a. pkg.OpenBugReport exists")
  local T = pkg.Theme
  check(type(T) == "table" and type(T.HeadingFont) == "function",
    "1b. pkg.Theme.HeadingFont exists")

  local realHeading = T.HeadingFont
  local realSFg = rawget(_G, "StatForge")

  -- (i) StatForge ABSENT, T.HeadingFont present -> T.HeadingFont is used.
  local calls, lastTarget = 0, nil
  T.HeadingFont = function(fs)
    calls = calls + 1
    lastTarget = fs
    return true
  end
  _G.StatForge = nil
  local ok1, err1 = pcall(pkg.OpenBugReport)
  check(ok1, "1c. OpenBugReport runs with StatForge absent (" .. tostring(err1) .. ")")
  check(calls >= 1,
    "1d. the popup title asks T.HeadingFont (calls=" .. tostring(calls) .. ")")
  check(lastTarget ~= nil and type(lastTarget) == "table",
    "1e. and it was handed the title font string")

  -- (ii) T.HeadingFont DECLINES (returns false) -> StatForge's applier runs.
  local sfCalls = 0
  _G.StatForge = {
    ApplyHeadingFont = function() sfCalls = sfCalls + 1 return true end,
  }
  T.HeadingFont = function() return false end
  local ok2, err2 = pcall(pkg.OpenIdeaReport, "General")
  check(ok2, "1f. OpenIdeaReport runs (" .. tostring(err2) .. ")")
  check(sfCalls >= 1,
    "1g. T.HeadingFont returning false falls back to StatForge's applier "
    .. "(sfCalls=" .. tostring(sfCalls) .. ")")

  -- (A third control leg would be a no-op here: copyPopups caches a popup per
  -- key, so only the FIRST build of each key calls the heading applier. The
  -- fallback path is pinned by 1g above.)

  T.HeadingFont = realHeading
  _G.StatForge = realSFg
end

-- ── 4. GearRadar: "disc" is a healer spec key ──────────────────────────
do
  local GR = pkg.GearRadar
  check(type(GR) == "table" and type(GR.IsHealerSpec) == "function",
    "4a. pkg.GearRadar.IsHealerSpec exists")
  if type(GR) == "table" and type(GR.IsHealerSpec) == "function" then
    check(GR.IsHealerSpec("disc") == true,
      "4b. IsHealerSpec('disc') is true (got " .. tostring(GR.IsHealerSpec("disc")) .. ")")
    check(GR.IsHealerSpec({ weightsKey = "disc" }) == true,
      "4c. IsHealerSpec{ weightsKey = 'disc' } is true")
    check(GR.IsHealerSpec("discipline") == true,
      "4d. the long form still answers (control)")
    check(GR.IsHealerSpec("fury") == false,
      "4e. a DPS spec is still not a healer (control)")
  end
end

-- ── 6. TooltipPhrasing: "tank survivability" classifies as tank ────────
do
  local TP = pkg.Models and pkg.Models.TooltipPhrasing
  if type(TP) ~= "table" then
    local chunk = loadfile(root .. "/MightiePack/Modules/Models/TooltipPhrasing.lua")
    if chunk then
      local ok, res = pcall(chunk, "MightiePack", pkg)
      if ok and type(res) == "table" then TP = res end
    end
  end
  check(type(TP) == "table" and type(TP.ResolveModel) == "function",
    "6a. TooltipPhrasing.ResolveModel is reachable")
  if type(TP) == "table" and type(TP.ResolveModel) == "function" then
    local got = TP.ResolveModel({ reason = "Raid tank survivability: stamina decides it" })
    check(got == "tank", "6b. a 'tank survivability' reason reads as tank (got "
      .. tostring(got) .. ")")
    check(TP.ResolveModel({ reason = "Raid tanking: defense decides it" }) == "tank",
      "6c. the older 'tanking' wording still reads as tank (control)")
  end
end

-- ── 2. Healer.drivingTerm across a regime crossing ─────────────────────
-- Driven through the model's own judge on a constructed pair is heavy; the
-- pure question is whether a mana-bound -> time-bound crossing at ZERO haste
-- reports "mana". The model exposes the decision on its verdict row's
-- decisive/driving text, so the leg asserts the word in the reason.
do
  local H = pkg.Models and pkg.Models.Healer
  check(type(H) == "table" and type(H.judge) == "function", "2a. Healer model exists")
  if type(H) == "table" and type(H.judge) == "function" then
    -- A healer spec at raid 60. The pair gains Intellect/MP5 (a mana-regime
    -- move) with ZERO haste, which is exactly the crossing that used to be
    -- labelled "haste".
    local sp = { class = "PALADIN", weightsKey = "holy", context = "raid", level = 60 }
    local totals = {
      level = 60, pool = 6400, regenCasting = 105, crit = 16.5, bonusHealing = 510,
      bonusDamage = 0, haste = 0,
      stats = { Strength = 60, Agility = 70, Stamina = 300, Intellect = 350,
        Spirit = 160, Armor = 3200 },
    }
    -- +160 Intellect at pool 6400 / regen 105 crosses the regime (mana-bound
    -- -> time-bound) with ZERO haste. Measured: the OLD drivingTerm reported
    -- "driven by haste" on this exact pair, the fixed one reports "driven by
    -- mana" — the only discriminating cell in a 5x4x4 grid sweep.
    local ok, res, why = pcall(H.judge, { Intellect = 160 }, {}, sp, totals)
    check(ok, "2b. Healer.judge does not raise")
    if ok and type(res) == "table" then
      local text = tostring(res.reason or "")
      check(text:find("mana", 1, true) ~= nil,
        "2c. a zero-haste mana crossing is driven by mana (got: " .. text .. ")")
      check(text:find("haste", 1, true) == nil,
        "2d. and never says 'haste' (got: " .. text .. ")")
    end
  end
end

-- ── 5. Sources: a non-positive id is refused ───────────────────────────
do
  local SRC = pkg.Sources
  check(type(SRC) == "table", "5a. pkg.Sources exists")
  if type(SRC) == "table" and type(SRC.Item) == "function" then
    check(SRC.Item(0) == nil, "5b. Items.Item(0) is nil (a 0 is not an item id)")
    check(SRC.Item(-5) == nil, "5c. a negative id is nil too")
  end
  -- The argv path the brief names, driven through the slash handler.
  local cmd = type(SlashCmdList) == "table" and SlashCmdList.MIGHTIEPACK
  check(type(cmd) == "function", "5d. the /mp handler is installed")
  if type(cmd) == "function" then
    -- TEETH (not just "does not raise"): capture pkg.Print and watch
    -- SRC.Item — a non-positive id must be REFUSED with the documented
    -- message and must never reach an item lookup.
    local printed, itemLookups = {}, {}
    local realPrint = pkg.Print
    pkg.Print = function(line) printed[#printed + 1] = tostring(line) end
    local realItem = SRC and SRC.Item
    if type(SRC) == "table" and type(realItem) == "function" then
      SRC.Item = function(id, ...)
        itemLookups[#itemLookups + 1] = id
        return realItem(id, ...)
      end
    end

    local ARGS = { "source 0", "source item:0", "source |Hitem:0:0|h[x]|h" }
    local LABELS = { "5e", "5f", "5g" }
    for i, arg in ipairs(ARGS) do
      printed, itemLookups = {}, {}
      local ok = pcall(cmd, arg)
      check(ok, LABELS[i] .. "a. '/mp " .. arg .. "' is handled without raising")
      local sawRefusal = false
      for _, line in ipairs(printed) do
        if line:find("give an item link or an item id", 1, true) then
          sawRefusal = true
        end
      end
      check(sawRefusal, LABELS[i] .. "b. '/mp " .. arg
        .. "' prints the refusal (printed: " .. tostring(table.concat(printed, " | ")) .. ")")
      local lookedUpZero = false
      for _, id in ipairs(itemLookups) do
        if id == 0 then lookedUpZero = true end
      end
      check(not lookedUpZero, LABELS[i] .. "c. '/mp " .. arg
        .. "' never looks up item 0 (lookups: " .. tostring(#itemLookups) .. ")")
    end

    pkg.Print = realPrint
    if type(SRC) == "table" and type(realItem) == "function" then
      SRC.Item = realItem
    end
  end
end

if failed > 0 then
  io.stderr:write(tostring(failed) .. " of " .. tostring(checks) .. " check(s) failed\n")
  os.exit(1)
end
print("audit_low_polish_spec: ok (" .. tostring(checks) .. " checks)")
