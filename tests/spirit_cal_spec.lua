local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)[/\\]tests[/\\][^/\\]+$") or "."

local failures = 0
local function check(name, cond, extra)
  if cond then return true end
  failures = failures + 1
  print("FAIL: " .. tostring(name) .. (extra ~= nil and (" -- " .. tostring(extra)) or ""))
  return false
end

-- ---------------------------------------------------------------------------
-- WoW global mocks (plain Lua 5.1). Installed before the module loads so
-- load-time behaviour (boot frame, _totals wrap) is exercised too.
-- ---------------------------------------------------------------------------

local state = {
  spirit = 101,
  casting = 5.6634993553162,
  level = 44,
  inCombat = false,
  secretCasting = false,
}

rawset(_G, "UnitStat", function() return state.spirit, state.spirit, 0, 0 end)
rawset(_G, "GetManaRegen", function() return 100, state.casting end)
rawset(_G, "UnitLevel", function() return state.level end)
rawset(_G, "InCombatLockdown", function() return state.inCombat end)
rawset(_G, "issecretvalue", function(v)
  return state.secretCasting == true and type(v) == "number" and v == state.casting
end)

local function makeFrame()
  local f = {}
  function f:SetScript(_, handler) self._handler = handler end
  function f:RegisterEvent(ev) self._events = self._events or {}; self._events[ev] = true end
  function f:UnregisterEvent(ev) if self._events then self._events[ev] = nil end end
  function f:Fire(event, ...) if self._handler then self._handler(self, event, ...) end end
  return f
end
rawset(_G, "CreateFrame", function() return makeFrame() end)

-- Forever-16001 system traits: unsorted orderIndex 2, 0, 1 -> fingerprint "35/0/0"
rawset(_G, "C_ClassTalents", { GetActiveConfigID = function() return 1234 end })
rawset(_G, "C_Traits", {
  GetConfigInfo = function() return { treeIDs = { 7 } } end,
  GetGroupDisplayInfoByTreeID = function()
    return {
      { orderIndex = 2, groupID = 101 },
      { orderIndex = 0, groupID = 100 },
      { orderIndex = 1, groupID = 102 },
    }
  end,
  GetGroupCurrencyInfo = function(_, groupIDs)
    local out = {}
    for i, gid in ipairs(groupIDs) do
      out[i] = { traitNodeGroupID = gid, currencyInfos = { { spent = (gid == 100) and 35 or 0 } } }
    end
    return out
  end,
})

local auraUnitOK = false
rawset(_G, "C_UnitAuras", {
  GetAuraDataByIndex = function(unit, index, _)
    if unit == "player" then auraUnitOK = true end
    if index == 1 then return { name = "Blessing of Wisdom", spellId = 61 } end
    if index == 2 then return { name = "Arcane Intellect", spellId = 1 } end
    return nil
  end,
})

local ca = { _judgeEpoch = 0 }
function ca._totals()
  return {
    pool = 2780, bonusHealing = 222, crit = 16.5, haste = 15, regenCasting = 5.66,
    level = 44, gearStats = { MP5 = 0 }, gearComplete = true,
  }
end
rawset(_G, "ChestAdvisor", ca)

local messages = {}
local pkg = { Print = function(msg) messages[#messages + 1] = tostring(msg) end }

local function loadModule(path)
  local chunk = assert(loadfile(root .. "/MightiePack/" .. path), "missing module: " .. path)
  local ok, mod = pcall(chunk, "MightiePack", pkg)
  if not ok then error(tostring(mod), 0) end
  return mod
end

local SC = loadModule("Modules/Models/SpiritCal.lua")
local Healer = loadModule("Modules/Models/Healer.lua")
if type(Healer) ~= "table" or type(Healer.judge) ~= "function" then
  Healer = (type(pkg.Models) == "table") and pkg.Models.Healer or Healer
end
check("Healer.judge available", type(Healer) == "table" and type(Healer.judge) == "function")

-- ---------------------------------------------------------------------------
-- 1. Pure SC.ComputeSlope
-- ---------------------------------------------------------------------------

local function sample(spirit, casting)
  return { spirit = spirit, casting = casting, level = 44, talents = "35/0/0",
           auraHash = "", mp5 = 0, gearComplete = true }
end

local function mutate(p, k, v) p[k] = v; return p end

local slope, why = SC.ComputeSlope(
  { spirit = 101, casting = 5.6634993553162, level = 44, talents = "35/0/0", auraHash = "", mp5 = 0, gearComplete = true },
  { spirit = 88, casting = 5.1759996414185, level = 44, talents = "35/0/0", auraHash = "", mp5 = 0, gearComplete = true })
check("exact L44 Holy Paladin probe -> 0.0375", slope ~= nil and math.abs(slope - 0.0375) < 1e-5, why)

slope, why = SC.ComputeSlope(sample(100, 5.0), sample(90, 5.0))
check("legitimate zero slope", slope == 0 and why == nil, why)

slope, why = SC.ComputeSlope(sample(90, 5.0), sample(100, 5.0 - 1e-6))
check("tiny negative noise clamps to 0", slope == 0 and why == nil, why)

local function refused(name, p1, p2)
  local s, w = SC.ComputeSlope(p1, p2)
  check(name, s == nil and type(w) == "string", w)
end

refused("MP5 changed refused", sample(100, 5.0), mutate(sample(90, 5.0), "mp5", 5))
refused("buffs changed refused", sample(100, 5.0), mutate(sample(90, 5.0), "auraHash", "x"))
refused("level changed refused", sample(100, 5.0), mutate(sample(90, 5.0), "level", 45))
refused("talents changed refused", sample(100, 5.0), mutate(sample(90, 5.0), "talents", "0/35/0"))
refused("incomplete gear refused", sample(100, 5.0), mutate(sample(90, 5.0), "gearComplete", false))
refused("Spirit delta too small refused", sample(100, 5.0), sample(96, 5.0))
refused("slope above MAX_SLOPE refused", sample(100, 5.0), sample(90, 5.0 - 25))
refused("negative slope refused", sample(100, 5.0), sample(90, 5.5))

-- ---------------------------------------------------------------------------
-- 2. Persistence + (level, talents) gating
-- ---------------------------------------------------------------------------

check("Store accepts measured slope",
  SC.Store(0.0375, { level = 44, talents = "35/0/0", dSpirit = 13, source = "manual" }) == true)
local saved = rawget(_G, "ChestAdvisorDB")
check("ChestAdvisorDB.spiritCal written",
  type(saved) == "table" and type(saved.spiritCal) == "table" and saved.spiritCal.slope == 0.0375)
check("NodeTrailDB never touched", rawget(_G, "NodeTrailDB") == nil)
check("GetSlope(44, 35/0/0) hits", SC.GetSlope(44, "35/0/0") == 0.0375)
check("level change expires record", SC.GetSlope(45, "35/0/0") == nil)
check("talent change expires record", SC.GetSlope(44, "0/35/0") == nil)
local epoch = ca._judgeEpoch or 0
SC.Clear()
check("Clear wipes spiritCal", rawget(_G, "ChestAdvisorDB").spiritCal == nil)
check("Clear bumps judge epoch", (ca._judgeEpoch or 0) > epoch)

-- ---------------------------------------------------------------------------
-- 2b. A corrupt store (audit O7 follow-up). SpiritCal is reachable while
--     Touchstone is inert, so it cannot lean on Modules.lua's guard: meeting
--     a string where the store should be, it must repair rather than write
--     into the string and lose the value silently.
-- ---------------------------------------------------------------------------
do
  local good = rawget(_G, "ChestAdvisorDB")
  for i = #messages, 1, -1 do messages[i] = nil end
  rawset(_G, "ChestAdvisorDB", "junk-value")
  check("SpiritCal repairs a corrupt store",
    SC.Store(0.0375, { level = 44, talents = "35/0/0" }) == true)
  local repaired = rawget(_G, "ChestAdvisorDB")
  check("corrupt value kept under _corrupt",
    type(repaired) == "table" and repaired._corrupt == "junk-value")
  check("spiritCal written into the repaired store",
    type(repaired) == "table" and type(repaired.spiritCal) == "table"
      and repaired.spiritCal.slope == 0.0375)
  check("one line says the store was reset", #messages == 1)
  rawset(_G, "ChestAdvisorDB", good)
end

-- ---------------------------------------------------------------------------
-- 3. Fingerprint / aura / combat / secret readers
-- ---------------------------------------------------------------------------

check("system-trait fingerprint sorts to 35/0/0", SC.ReadTalentFingerprint() == "35/0/0")
check("aura hash sorted", SC.ReadAuraHash() == "Arcane Intellect|Blessing of Wisdom")
check("aura reader dot-called with player", auraUnitOK == true)
state.inCombat = true
local p, w = SC.ReadPoint()
check("combat lockdown refusal", p == nil and w == "in combat")
state.inCombat = false
state.secretCasting = true
p = SC.ReadPoint()
check("secret casting refusal", p == nil)
state.secretCasting = false

-- ---------------------------------------------------------------------------
-- 4. _totals injection + Healer end-to-end
-- ---------------------------------------------------------------------------

check("Install wraps ChestAdvisor._totals", SC.Install(ca) == true and ca._mpSpiritCalInstalled == true)

local t = ca._totals()
check("no slope before calibration", t.spiritSlopeCasting == nil and t.spiritSlope == nil)
check("ProbeLine unmeasured", SC.ProbeLine() == "spirit cal: unmeasured (type /mp cal to measure)")

-- ProbeLine names the alias the pack actually owns (audit T-R17): on a clean
-- client that is `/mp` (pkg.SlashShort), and once /mp has been withdrawn the
-- prompt has to move with it instead of naming a dead command.
pkg.SlashShort = "/mightiepack"
check("ProbeLine follows the surviving alias",
  SC.ProbeLine() == "spirit cal: unmeasured (type /mightiepack cal to measure)",
  SC.ProbeLine())
pkg.SlashShort = nil

local palSpec = { class = "PALADIN", weightsKey = "holy", role = "healer",
                  context = "dungeon", level = 44 }

local function containsReason(v, reason, depth)
  depth = depth or 0
  if depth > 3 then return false end
  if type(v) == "string" then return v:find(reason, 1, true) ~= nil end
  if type(v) ~= "table" then return false end
  for _, val in pairs(v) do
    if containsReason(val, reason, depth + 1) then return true end
  end
  return false
end

local v = Healer and Healer.judge({ Spirit = 20 }, {}, palSpec, ca._totals())
check("judge refuses spirit_slope_unmeasured", v == nil or containsReason(v, "spirit_slope_unmeasured"))

state.spirit = 101
state.casting = 5.6634993553162
SC.HandleSlash("")
check("guided cal point 1 pending", type(SC._pendingManual) == "table" and SC._pendingManual.spirit == 101)
state.spirit = 88
state.casting = 5.1759996414185
check("equipment swap completes calibration", SC.OnEquipmentChanged() == true)
local rec = SC.GetRecord(nil, nil)
check("manual record saved at 0.0375",
  rec ~= nil and rec.source == "manual" and math.abs(rec.slope - 0.0375) < 1e-5)

t = ca._totals()
check("injected spiritSlopeCasting",
  type(t.spiritSlopeCasting) == "number" and math.abs(t.spiritSlopeCasting - 0.0375) < 1e-5)
check("injected spiritSlope",
  type(t.spiritSlope) == "number" and math.abs(t.spiritSlope - 0.0375) < 1e-5)
v = Healer and Healer.judge({ Spirit = 20 }, {}, palSpec, ca._totals())
check("judge prices Spirit with measured slope",
  type(v) == "table" and not containsReason(v, "spirit_slope_unmeasured"))
local probeMeasured = SC.ProbeLine()
check("ProbeLine measured carries slope and compact telemetry",
  probeMeasured:sub(1, 51) == "spirit cal: 0.0375 mana/s per Spirit (L44, manual) "
  and probeMeasured:find("Spi 88", 1, true) ~= nil
  and probeMeasured:find("dSpi 13", 1, true) ~= nil
  and probeMeasured:find("mp5 0", 1, true) ~= nil,
  probeMeasured)

check("Store accepts zero slope", SC.Store(0, { level = 44, talents = "35/0/0", source = "manual" }) == true)
check("ProbeLine legacy record without telemetry",
  SC.ProbeLine() == "spirit cal: 0.0000 mana/s per Spirit (L44, manual)",
  SC.ProbeLine())
v = Healer and Healer.judge({ Spirit = 20 }, {}, palSpec, ca._totals())
check("zero slope is not spirit_slope_unmeasured",
  type(v) == "table" and not containsReason(v, "spirit_slope_unmeasured"))

SC.Clear()
state.spirit = 101
state.casting = 5.6634993553162
check("SeedPassive captures clean point", SC.SeedPassive() == true)
state.spirit = 88
state.casting = 5.1759996414185
check("passive swap auto-calibrates", SC.OnEquipmentChanged() == true)
rec = SC.GetRecord(nil, nil)
check("passive source recorded", rec ~= nil and rec.source == "passive")

check("boot frame anchored", type(SC._bootFrame) == "table")
check("boot frame listens ADDON_LOADED",
  type(SC._bootFrame) == "table" and type(SC._bootFrame._events) == "table"
  and SC._bootFrame._events["ADDON_LOADED"] == true)
if type(SC._bootFrame) == "table" and type(SC._bootFrame._handler) == "function" then
  SC._bootFrame:Fire("ADDON_LOADED", "MightiePack")
end
check("event frame armed", type(SC._eventFrame) == "table")
check("event frame listens equipment changes",
  type(SC._eventFrame) == "table" and type(SC._eventFrame._events) == "table"
  and SC._eventFrame._events["PLAYER_EQUIPMENT_CHANGED"] == true)

-- F-07: Multi-tree ReadTalentFingerprint collects groups across all treeIDs
-- (skipping secret treeIDs) while preserving per-tree orderIndex sorting.
do
  local origTraits = rawget(_G, "C_Traits")
  local SECRET_TREE = { __secret = true }
  local origIsSecret = rawget(_G, "issecretvalue")
  rawset(_G, "issecretvalue", function(v)
    if v == SECRET_TREE then return true end
    return origIsSecret and origIsSecret(v) or false
  end)
  rawset(_G, "C_Traits", {
    GetConfigInfo = function() return { treeIDs = { 10, SECRET_TREE, 20 } } end,
    GetGroupDisplayInfoByTreeID = function(treeID)
      if treeID == 10 then
        return {
          { orderIndex = 1, groupID = 101 },
          { orderIndex = 0, groupID = 100 },
        }
      elseif treeID == 20 then
        return {
          { orderIndex = 1, groupID = 201 },
          { orderIndex = 0, groupID = 200 },
        }
      end
      return {}
    end,
    GetGroupCurrencyInfo = function(_, groupIDs)
      local spent = { [100] = 20, [101] = 5, [200] = 10, [201] = 3 }
      local out = {}
      for i, gid in ipairs(groupIDs) do
        out[i] = { traitNodeGroupID = gid, currencyInfos = { { spent = spent[gid] or 0 } } }
      end
      return out
    end,
  })
  SC.InvalidateTalentCache()
  local multiFp = SC.ReadTalentFingerprint(true)
  check("multi-tree fingerprint includes tree 10 and tree 20", multiFp == "20/5/10/3", multiFp)
  -- Verify single-tree config stays identical
  rawset(_G, "C_Traits", origTraits)
  rawset(_G, "issecretvalue", origIsSecret)
  SC.InvalidateTalentCache()
  check("single-tree fingerprint remains 35/0/0", SC.ReadTalentFingerprint(true) == "35/0/0")
end

-- B4-03 / B4-04 / B4-25 regressions
do
  local SEC = setmetatable({ __secret = true }, {
    __eq = function() error("compared secret sentinel", 2) end,
    __lt = function() error("compared secret sentinel", 2) end,
    __le = function() error("compared secret sentinel", 2) end,
  })
  local origIsSec = rawget(_G, "issecretvalue")
  local origTraits = rawget(_G, "C_Traits")
  local origCT = rawget(_G, "C_ClassTalents")
  rawset(_G, "issecretvalue", function(v) return rawequal(v, SEC) end)
  rawset(_G, "C_ClassTalents", { GetActiveConfigID = function() return 777 end })
  rawset(_G, "C_Traits", {
    GetConfigInfo = function() return { treeIDs = { 10 } } end,
    GetGroupDisplayInfoByTreeID = function()
      return { { orderIndex = 0, groupID = 100 }, { orderIndex = 1, groupID = 101 } }
    end,
    GetGroupCurrencyInfo = function()
      return {
        { traitNodeGroupID = 100, currencyInfos = { { spent = 20 } } },
        { traitNodeGroupID = 101, currencyInfos = { { spent = SEC } } },
      }
    end,
  })
  SC.InvalidateTalentCache()
  local fp = SC.ReadTalentFingerprint(true)
  check("B4-04: secret c.spent fails closed to 'none'", fp == "none", fp)
  check("B4-04: secret c.spent does not cache _cachedTalents", SC._cachedTalents == nil)
  rawset(_G, "C_Traits", origTraits)
  rawset(_G, "C_ClassTalents", origCT)
  rawset(_G, "issecretvalue", origIsSec)
  SC.InvalidateTalentCache()

  -- B4-25: SC.ApplySlope is pure and registered onto ca._freshTotalsDecorators.
  local mockCA = { _totals = function() return { level = 23, gearComplete = true } end }
  check("B4-25: SC.Install succeeds on mockCA", SC.Install(mockCA) == true)
  check("B4-25: SC.Install registers SC.ApplySlope on _freshTotalsDecorators",
    type(mockCA._freshTotalsDecorators) == "table" and mockCA._freshTotalsDecorators[1] == SC.ApplySlope)
end

-- B4-H-02: SC.Store forwards MP5 guard with TruthLayer's uppercase MP5 key.
do
  local savedTL = pkg.Models and pkg.Models.TruthLayer
  local savedCharDB = rawget(_G, "MightiePackCharDB")
  local savedCA = rawget(_G, "ChestAdvisorDB")
  rawset(_G, "MightiePackCharDB", {})
  rawset(_G, "ChestAdvisorDB", {})
  local TL = loadModule("Modules/Models/TruthLayer.lua")
  check("B4-H-02: TruthLayer loaded and wired on pkg.Models",
    type(TL) == "table" and pkg.Models.TruthLayer == TL and type(TL.StoreMetric) == "function")
  check("B4-H-02: SC.Store accepts slope with mp5 = 12",
    SC.Store(0.0375, { level = 44, talents = "35/0/0", dSpirit = 13, mp5 = 12, source = "manual" }) == true)
  local tlRec = TL.GetRecord("spiritSlope", 44, "35/0/0")
  check("B4-H-02: forwarded TL record stores guards.MP5 == 12",
    type(tlRec) == "table" and type(tlRec.guards) == "table" and tlRec.guards.MP5 == 12,
    type(tlRec) == "table" and type(tlRec.guards) == "table" and tostring(tlRec.guards.MP5) or "missing record/guards")
  check("B4-H-02: forwarded TL record does not set lowercase guards.mp5",
    type(tlRec) == "table" and type(tlRec.guards) == "table" and tlRec.guards.mp5 == nil,
    type(tlRec) == "table" and type(tlRec.guards) == "table" and tostring(tlRec.guards.mp5) or "missing record/guards")
  pkg.Models.TruthLayer = savedTL
  rawset(_G, "MightiePackCharDB", savedCharDB)
  rawset(_G, "ChestAdvisorDB", savedCA)
end

-- B5-28 (B4-H-04): SC.Store refuses talents = "none" and writes nothing.
do
  local savedCA = rawget(_G, "ChestAdvisorDB")
  rawset(_G, "ChestAdvisorDB", {})
  local okNone = SC.Store(0.04, { level = 44, talents = "none", dSpirit = 13, source = "manual" })
  check("B4-H-04: SC.Store refuses talents == 'none'", okNone == false)
  check("B4-H-04: SC.Store writes nothing on talents == 'none'", ChestAdvisorDB.spiritCal == nil)

  local SEC = setmetatable({ __secret = true }, {
    __eq = function() error("compared secret sentinel", 2) end,
  })
  local origIsSec = rawget(_G, "issecretvalue")
  rawset(_G, "issecretvalue", function(v) return rawequal(v, SEC) end)
  local okSec = SC.Store(0.04, { level = 44, talents = SEC, dSpirit = 13, source = "manual" })
  check("B4-H-04: SC.Store refuses secret talents", okSec == false)
  check("B4-H-04: SC.Store writes nothing on secret talents", ChestAdvisorDB.spiritCal == nil)
  rawset(_G, "issecretvalue", origIsSec)
  rawset(_G, "ChestAdvisorDB", savedCA)
end

if failures == 0 then
  print("spirit_cal_spec: ok")
else
  print(string.format("spirit_cal_spec: FAILED (%d)", failures))
  os.exit(1)
end