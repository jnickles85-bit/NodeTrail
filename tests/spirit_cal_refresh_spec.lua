local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)[/\\]tests[/\\][^/\\]+$") or "."

local failures = 0
local function check(name, cond, extra)
  if cond then return true end
  failures = failures + 1
  print("FAIL: " .. tostring(name) .. (extra ~= nil and (" -- " .. tostring(extra)) or ""))
  return false
end

local function approx(a, b, eps)
  return type(a) == "number" and type(b) == "number" and math.abs(a - b) <= (eps or 1e-5)
end

-- ---------------------------------------------------------------------------
-- Mock WoW client environment (Lua 5.1) with controllable C_Timer, auras,
-- UnitStat (Int=4, Spi=5), UnitClass, gearComplete, and combat lockdown.
-- ---------------------------------------------------------------------------

local state = {
  classToken = "PRIEST",
  level = 23,
  intellect = 40,
  spirit = 50,
  base = 17.625,
  casting = 5.2875,
  mp5 = 0,
  gearComplete = true,
  talents = { 0, 14, 0 },
  auras = {},
  inCombat = false,
  secretInt = false,
  unitStatCalls = 0,
  manaRegenCalls = 0,
}

rawset(_G, "UnitClass", function()
  return "Priest", state.classToken
end)

rawset(_G, "UnitStat", function(_, idx)
  state.unitStatCalls = state.unitStatCalls + 1
  if idx == 4 then
    return state.intellect, state.intellect, 0, 0
  end
  if idx == 5 then
    return state.spirit, state.spirit, 0, 0
  end
  return 10, 10, 0, 0
end)

rawset(_G, "GetManaRegen", function()
  state.manaRegenCalls = state.manaRegenCalls + 1
  return state.base, state.casting
end)

rawset(_G, "UnitLevel", function() return state.level end)
rawset(_G, "InCombatLockdown", function() return state.inCombat end)
rawset(_G, "issecretvalue", function(v)
  return state.secretInt == true and type(v) == "number" and v == state.intellect
end)

local pendingTimers = {}
rawset(_G, "C_Timer", {
  After = function(delay, fn)
    pendingTimers[#pendingTimers + 1] = { delay = delay, fn = fn }
  end,
})

local function flushTimers()
  local ran = 0
  while #pendingTimers > 0 do
    local batch = pendingTimers
    pendingTimers = {}
    for _, t in ipairs(batch) do
      ran = ran + 1
      t.fn()
    end
  end
  return ran
end

local function clearTimers()
  pendingTimers = {}
end

local function makeFrame()
  local f = {}
  function f:SetScript(_, handler) self._handler = handler end
  function f:RegisterEvent(ev) self._events = self._events or {}; self._events[ev] = true end
  function f:UnregisterEvent(ev) if self._events then self._events[ev] = nil end end
  function f:Fire(event, ...) if self._handler then self._handler(self, event, ...) end end
  return f
end
rawset(_G, "CreateFrame", function() return makeFrame() end)

rawset(_G, "GetNumTalentTabs", function() return 3 end)
rawset(_G, "GetTalentTabInfo", function(i)
  return "Tab" .. tostring(i), nil, state.talents[i] or 0
end)

rawset(_G, "C_UnitAuras", {
  GetAuraDataByIndex = function(_, index, _)
    local name = state.auras[index]
    if not name then return nil end
    return { name = name, spellId = index }
  end,
})

local totalsCalls = 0
local ca = { _judgeEpoch = 0 }
function ca._totals()
  totalsCalls = totalsCalls + 1
  return {
    pool = 1200,
    bonusHealing = 40,
    crit = 8.0,
    haste = 0,
    regenCasting = state.casting,
    level = state.level,
    stats = { Intellect = state.intellect, Spirit = state.spirit },
    gearStats = { MP5 = state.mp5 },
    gearComplete = state.gearComplete,
  }
end
rawset(_G, "ChestAdvisor", ca)

local messages = {}
local function resetMessages()
  for i = #messages, 1, -1 do messages[i] = nil end
end
local pkg = {
  Print = function(msg) messages[#messages + 1] = tostring(msg) end,
}

local function loadModule(path)
  local chunk = assert(loadfile(root .. "/MightiePack/" .. path), "missing module: " .. path)
  local ok, mod = pcall(chunk, "MightiePack", pkg)
  if not ok then error(tostring(mod), 0) end
  return mod
end

local SC = loadModule("Modules/Models/SpiritCal.lua")
-- Boot the module so eventFrame is armed.
SC._bootFrame:Fire("ADDON_LOADED", "MightiePack")
clearTimers()

local function resetState()
  state.classToken = "PRIEST"
  state.level = 23
  state.intellect = 40
  state.spirit = 50
  state.base = 17.625
  state.casting = 5.2875
  state.mp5 = 0
  state.gearComplete = true
  state.talents = { 0, 14, 0 }
  state.auras = {}
  state.inCombat = false
  state.secretInt = false
  SC.Clear()
  SC.InvalidateTalentCache()
  clearTimers()
  resetMessages()
end

local function sawMessage(substr)
  for _, m in ipairs(messages) do
    if m:find(substr, 1, true) then return true end
  end
  return false
end

-- ---------------------------------------------------------------------------
-- 1. MP5 reopen: a record measured under a different MP5 is stale. The swap
--    that changes MP5 clears it (announced), baselines under the new MP5,
--    and the next Spirit swap refills the slot under current conditions.
-- ---------------------------------------------------------------------------
do
  resetState()
  check("1a. store mp5=2 record", SC.Store(0.0, { level = 23, talents = "0/14/0",
    source = "passive", mp5 = 2, spirit = 91, base = 20.03, casting = 2.40,
    baseSlope = 0.125, castingRatio = 0.120, class = "DRUID", intellect = 60,
    dInt = 0, dSpirit = 5 }) == true)
  check("1b. slope readable before the swap", SC.GetSlope(23, "0/14/0") == 0.0)
  state.mp5 = 4
  check("1c. MP5-changing swap does not itself store", SC.OnEquipmentChanged() == false)
  check("1d. record reopened: slope gone", SC.GetSlope(23, "0/14/0") == nil)
  check("1e. reopen is announced", sawMessage("Spirit calibration reopened: MP5 changed (2 -> 4)"))
  check("1f. the swap point became the new baseline",
    type(SC._lastPassive) == "table" and SC._lastPassive.mp5 == 4)
  state.spirit = 56
  state.base = 18.375
  state.casting = 5.4675
  check("1g. refill calibrates under the new MP5", SC.OnEquipmentChanged() == true)
  check("1h. refilled slope stored", approx(SC.GetSlope(23, "0/14/0"), 0.03, 1e-6))
  check("1i. refill announced with the calibration line", sawMessage("calibrated automatically: 0.0300"))
  local rec = SC.GetRecord(23, "0/14/0")
  check("1j. refilled record carries mp5 4", rec ~= nil and rec.mp5 == 4)
end

-- ---------------------------------------------------------------------------
-- 2. Drift replacement: baselines keep collecting while a record stands, and
--    a fresh pair that materially disagrees replaces the record (announced).
-- ---------------------------------------------------------------------------
do
  resetState()
  check("2a. store zero-slope record at mp5 0",
    SC.Store(0.0, { level = 23, talents = "0/14/0", source = "passive", mp5 = 0 }) == true)
  state.casting = 2.40
  state.base = 19.20
  check("2b. baseline seeds while a record stands", SC.SeedPassive() == true)
  state.spirit = 56
  state.casting = 2.85
  state.base = 19.95
  check("2c. drift swap replaces the record", SC.OnEquipmentChanged() == true)
  check("2d. stored slope is the fresh measurement", approx(SC.GetSlope(23, "0/14/0"), 0.075, 1e-6))
  check("2e. replacement announced", sawMessage("calibrated automatically: 0.0750"))
end

-- ---------------------------------------------------------------------------
-- 3. Within tolerance: a fresh pair that roughly agrees leaves the record
--    untouched and silent — but still re-baselines for the next swap.
-- ---------------------------------------------------------------------------
do
  resetState()
  check("3a. store 0.0375 record",
    SC.Store(0.0375, { level = 23, talents = "0/14/0", source = "manual", mp5 = 0 }) == true)
  check("3b. baseline seeds while a record stands", SC.SeedPassive() == true)
  state.spirit = 56
  state.casting = 5.5275
  state.base = 18.375
  check("3c. near-agreeing swap does not replace", SC.OnEquipmentChanged() == false)
  check("3d. stored slope untouched", approx(SC.GetSlope(23, "0/14/0"), 0.0375, 1e-9))
  check("3e. no calibration line printed", not sawMessage("calibrated automatically"))
  check("3f. fresh point still baselined for the next swap",
    type(SC._lastPassive) == "table" and SC._lastPassive.spirit == 56)
end

-- ---------------------------------------------------------------------------
-- 4. No pair available: with a record standing and no baseline to pair
--    against, the swap changes nothing but arms the baseline.
-- ---------------------------------------------------------------------------
do
  resetState()
  check("4a. store record",
    SC.Store(0.02, { level = 23, talents = "0/14/0", source = "passive", mp5 = 0 }) == true)
  SC._baselines = {}
  SC._baselineOrder = {}
  SC._baselineLevel = nil
  SC._baselineTalents = nil
  SC._lastPassive = nil
  state.spirit = 58
  check("4b. swap with no baseline leaves the record", SC.OnEquipmentChanged() == false)
  check("4c. slope intact", approx(SC.GetSlope(23, "0/14/0"), 0.02, 1e-9))
  check("4d. the swap armed a baseline",
    type(SC._lastPassive) == "table" and SC._lastPassive.spirit == 58)
end

-- ---------------------------------------------------------------------------
-- 5. Legacy record with no MP5 stored reopens once, announced as unknown.
-- ---------------------------------------------------------------------------
do
  resetState()
  check("5a. store legacy record without mp5",
    SC.Store(0.03, { level = 23, talents = "0/14/0", source = "manual" }) == true)
  check("5b. slope readable", approx(SC.GetSlope(23, "0/14/0"), 0.03, 1e-9))
  check("5c. first swap reopens it", SC.OnEquipmentChanged() == false)
  check("5d. slope gone after reopen", SC.GetSlope(23, "0/14/0") == nil)
  check("5e. reopen announced with unknown stored MP5", sawMessage("MP5 changed (unknown -> 0)"))
end

-- ---------------------------------------------------------------------------
-- 6. First fill is unchanged: no record, seed, swap, calibrate, announce.
-- ---------------------------------------------------------------------------
do
  resetState()
  check("6a. seed", SC.SeedPassive() == true)
  state.spirit = 55
  state.base = 18.25
  state.casting = 5.475
  check("6b. first fill still calibrates", SC.OnEquipmentChanged() == true)
  check("6c. slope stored", approx(SC.GetSlope(23, "0/14/0"), 0.0375, 1e-6))
  check("6d. line printed", sawMessage("calibrated automatically: 0.0375"))
end

if failures == 0 then
  print("spirit_cal_refresh_spec: ok")
else
  print(string.format("spirit_cal_refresh_spec: FAILED (%d)", failures))
  os.exit(1)
end
