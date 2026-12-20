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

-- ---------------------------------------------------------------------------
-- 1. Cold-cache guard: never store gearComplete == false baselines
-- ---------------------------------------------------------------------------
do
  resetState()
  state.gearComplete = false
  check("1a. SeedPassive refuses incomplete gear", SC.SeedPassive() == false)
  check("1b. _lastPassive stays nil after incomplete seed", SC._lastPassive == nil)

  -- Seed a clean baseline, then encounter an incomplete read: clean baseline must survive.
  state.gearComplete = true
  check("1c. SeedPassive accepts clean gear", SC.SeedPassive() == true)
  state.gearComplete = false
  check("1d. subsequent incomplete SeedPassive returns false", SC.SeedPassive() == false)
  check("1e. existing clean baseline preserved across incomplete SeedPassive",
    type(SC._lastPassive) == "table" and SC._lastPassive.spirit == 50 and SC._lastPassive.gearComplete == true)

  -- Incomplete OnEquipmentChanged also must not overwrite the clean baseline.
  state.spirit = 55
  state.base = 18.25
  state.casting = 5.475
  check("1f. incomplete OnEquipmentChanged refuses without clobbering baseline",
    SC.OnEquipmentChanged() == false)
  check("1g. clean baseline still intact after incomplete equip event",
    type(SC._lastPassive) == "table" and SC._lastPassive.spirit == 50)

  -- Once gearComplete flips back to true, the swap completes cleanly.
  state.gearComplete = true
  check("1h. clean swap completes against preserved baseline", SC.OnEquipmentChanged() == true)
end

-- ---------------------------------------------------------------------------
-- 2. Post-level-up and post-talent re-seed (first swap after ding calibrates)
-- ---------------------------------------------------------------------------
do
  resetState()
  -- Simulate a L22 calibration, then ding L23.
  state.level = 22
  check("2a. store L22 record", SC.Store(0.0375, { level = 22, talents = "0/13/0", source = "passive" }) == true)

  state.level = 23
  state.talents = { 0, 13, 0 }
  state.spirit = 50
  state.base = 17.625
  state.casting = 5.2875
  clearTimers()
  SC._eventFrame:Fire("PLAYER_LEVEL_UP")
  check("2b. PLAYER_LEVEL_UP schedules debounced re-seed", #pendingTimers == 1)
  flushTimers()
  check("2c. debounced re-seed armed L23 baseline",
    type(SC._lastPassive) == "table" and SC._lastPassive.level == 23 and SC._lastPassive.spirit == 50)

  -- First swap at L23 calibrates immediately (no wasted baseline swap!).
  state.spirit = 55
  state.base = 18.25
  state.casting = 5.475
  SC._eventFrame:Fire("PLAYER_EQUIPMENT_CHANGED")
  local rec = SC.GetRecord(23, "0/13/0")
  check("2d. first swap after ding calibrates automatically",
    rec ~= nil and rec.source == "passive" and approx(rec.slope, 0.0375))

  -- Spend a talent point at L23 -> clears old baselines and schedules re-seed.
  state.talents = { 0, 14, 0 }
  state.spirit = 55
  state.base = 18.25
  state.casting = 5.475
  clearTimers()
  SC._eventFrame:Fire("PLAYER_TALENT_UPDATE")
  check("2e. PLAYER_TALENT_UPDATE schedules debounced re-seed", #pendingTimers == 1)
  flushTimers()
  state.spirit = 60
  state.base = 18.875
  state.casting = 5.6625
  SC._eventFrame:Fire("PLAYER_EQUIPMENT_CHANGED")
  rec = SC.GetRecord(23, "0/14/0")
  check("2f. first swap after talent update calibrates automatically",
    rec ~= nil and rec.source == "passive" and approx(rec.slope, 0.0375))

  -- TRAIT_CONFIG_UPDATED and ACTIVE_COMBAT_CONFIG_CHANGED also clear & re-seed.
  state.talents = { 0, 15, 0 }
  clearTimers()
  SC._eventFrame:Fire("TRAIT_CONFIG_UPDATED")
  check("2g. TRAIT_CONFIG_UPDATED clears baselines and schedules re-seed",
    SC._lastPassive == nil and #pendingTimers == 1)
  flushTimers()
  check("2h. TRAIT_CONFIG_UPDATED re-seed armed new baseline",
    type(SC._lastPassive) == "table" and SC._lastPassive.talents == "0/15/0")

  state.talents = { 1, 14, 0 }
  clearTimers()
  SC._eventFrame:Fire("ACTIVE_COMBAT_CONFIG_CHANGED")
  check("2i. ACTIVE_COMBAT_CONFIG_CHANGED clears baselines and schedules re-seed",
    SC._lastPassive == nil and #pendingTimers == 1)
  flushTimers()
  check("2j. ACTIVE_COMBAT_CONFIG_CHANGED re-seed armed new baseline",
    type(SC._lastPassive) == "table" and SC._lastPassive.talents == "1/14/0")
end

-- ---------------------------------------------------------------------------
-- 3. Aura-hash keyed baseline map + debounce + player-only UNIT_AURA + cap
-- ---------------------------------------------------------------------------
do
  resetState()
  check("3a. event frame listens UNIT_AURA and PLAYER_REGEN_ENABLED",
    SC._eventFrame._events["UNIT_AURA"] == true
    and SC._eventFrame._events["PLAYER_REGEN_ENABLED"] == true)

  -- Seed unbuffed baseline.
  state.auras = {}
  check("3b. seed unbuffed baseline", SC.SeedPassive() == true)

  -- Non-player UNIT_AURA must be ignored.
  clearTimers()
  SC._eventFrame:Fire("UNIT_AURA", "party1")
  check("3c. non-player UNIT_AURA does not schedule re-seed", #pendingTimers == 0)

  -- Burst of player UNIT_AURA events coalesces via debounce generation counter.
  state.auras = { "Power Word: Fortitude" }
  SC._eventFrame:Fire("UNIT_AURA", "player")
  SC._eventFrame:Fire("UNIT_AURA", "player")
  SC._eventFrame:Fire("UNIT_AURA", "player")
  check("3d. three UNIT_AURA events queued timers", #pendingTimers == 3)
  local beforeCalls = state.unitStatCalls
  flushTimers()
  -- Only the final timer should actually call ReadPoint (2 UnitStat reads: Int + Spi).
  check("3e. debounced burst executed only the latest timer",
    (state.unitStatCalls - beforeCalls) == 2,
    "unitStatCalls delta=" .. tostring(state.unitStatCalls - beforeCalls))

  -- Swap while buffed calibrates against the buffed baseline on the first swap!
  state.spirit = 55
  state.base = 18.25
  state.casting = 5.475
  check("3f. swap while buffed calibrates against buffed baseline", SC.OnEquipmentChanged() == true)

  -- Also verify unbuffed baseline survived a transient buff if buff drops before swap!
  resetState()
  state.auras = {}
  SC.SeedPassive()
  state.auras = { "Spirit Tap" }
  SC._eventFrame:Fire("UNIT_AURA", "player")
  flushTimers()
  check("3g0. both unbuffed and buffed baselines coexist in _baselines",
    type(SC._baselines) == "table"
    and type(SC._baselines[""]) == "table"
    and type(SC._baselines["Spirit Tap"]) == "table")
  -- Buff expires before swap; swap still matches preserved "" baseline.
  state.auras = {}
  state.spirit = 55
  state.base = 18.25
  state.casting = 5.475
  check("3g. swap after transient buff drops matches preserved unbuffed baseline",
    SC.OnEquipmentChanged() == true)

  -- Baseline map cap (MAX_BASELINES = 4).
  resetState()
  for i = 1, 6 do
    state.auras = { "Buff" .. tostring(i) }
    SC.SeedPassive()
  end
  local count = 0
  if type(SC._baselines) == "table" then
    for _ in pairs(SC._baselines) do count = count + 1 end
  end
  check("3h. baseline map capped at MAX_BASELINES (4)",
    count == (SC.MAX_BASELINES or 4), "count=" .. tostring(count))
  check("3i. oldest aura evicted, newest kept",
    type(SC._baselines) == "table"
    and SC._baselines["Buff1"] == nil
    and SC._baselines["Buff2"] == nil
    and SC._baselines["Buff6"] ~= nil)
end

-- ---------------------------------------------------------------------------
-- 4. Combat-exit & _totals cold-cache recovery (no recursion, no-op calibrated)
-- ---------------------------------------------------------------------------
do
  resetState()
  -- Cold login: gearComplete false, so SeedPassive fails.
  state.gearComplete = false
  check("4a. cold login seed fails", SC.SeedPassive() == false)
  clearTimers()

  -- Later ChestAdvisor._totals() returns a clean snapshot -> schedules re-seed.
  state.gearComplete = true
  local beforeTotals = totalsCalls
  local t = ca._totals()
  check("4b. _totals returns valid table without recursion",
    type(t) == "table" and (totalsCalls - beforeTotals) == 1)
  check("4c. clean _totals with empty baselines schedules re-seed", #pendingTimers == 1)
  flushTimers()
  check("4d. re-seed from _totals armed baseline",
    type(SC._lastPassive) == "table" and SC._lastPassive.spirit == 50)

  -- Subsequent _totals call with baseline already armed schedules nothing.
  clearTimers()
  ca._totals()
  check("4e. _totals does not re-schedule when baselines already armed", #pendingTimers == 0)

  -- PLAYER_REGEN_ENABLED schedules re-seed when uncalibrated.
  resetState()
  clearTimers()
  SC._eventFrame:Fire("PLAYER_REGEN_ENABLED")
  check("4f. PLAYER_REGEN_ENABLED schedules re-seed when uncalibrated", #pendingTimers == 1)
  flushTimers()

  -- Once calibrated, UNIT_AURA / PLAYER_REGEN_ENABLED / _totals schedule nothing.
  state.spirit = 55
  state.base = 18.25
  state.casting = 5.475
  SC.OnEquipmentChanged()
  clearTimers()
  SC._eventFrame:Fire("UNIT_AURA", "player")
  SC._eventFrame:Fire("PLAYER_REGEN_ENABLED")
  ca._totals()
  check("4g. calibrated character schedules zero re-seeds", #pendingTimers == 0)
end

-- ---------------------------------------------------------------------------
-- 5. Full validation telemetry on ReadPoint() and ChestAdvisorDB.spiritCal
-- ---------------------------------------------------------------------------
do
  resetState()
  local p = SC.ReadPoint()
  check("5a. ReadPoint includes class token", type(p) == "table" and p.class == "PRIEST")
  check("5b. ReadPoint includes intellect", type(p) == "table" and p.intellect == 40)

  -- Fail-closed on secret intellect.
  state.secretInt = true
  local pSec = SC.ReadPoint()
  check("5c. ReadPoint fails closed on secret intellect", pSec == nil)
  state.secretInt = false

  -- Passive swap that also moves Intellect by +2 (40 -> 42) and Spirit by +5 (50 -> 55).
  SC.SeedPassive()
  state.intellect = 42
  state.spirit = 55
  state.base = 18.25
  state.casting = 5.475
  state.mp5 = 0
  check("5d. passive swap saves full validation row", SC.OnEquipmentChanged() == true)
  local rec = SC.GetRecord(23, "0/14/0")
  check("5e. record has class=PRIEST", rec ~= nil and rec.class == "PRIEST")
  check("5f. record has intellect=42", rec ~= nil and rec.intellect == 42)
  check("5g. record has dInt=2", rec ~= nil and rec.dInt == 2)
  check("5h. record has dSpirit=5", rec ~= nil and rec.dSpirit == 5)
  check("5i. record has baseSlope=0.125", rec ~= nil and approx(rec.baseSlope, 0.125))
  check("5j. record has castingRatio=0.300", rec ~= nil and approx(rec.castingRatio, 0.30))
  check("5k. record has p2 raw values (spirit, base, casting, mp5)",
    rec ~= nil and rec.spirit == 55 and approx(rec.base, 18.25)
    and approx(rec.casting, 5.475) and rec.mp5 == 0)

  -- Guided manual swap also saves the full validation row.
  resetState()
  SC.StartManual()
  state.intellect = 38
  state.spirit = 45
  state.base = 17.0
  state.casting = 5.1
  check("5l. manual swap completes", SC.OnEquipmentChanged() == true)
  local mrec = SC.GetRecord(23, "0/14/0")
  check("5m. manual record carries full telemetry",
    mrec ~= nil and mrec.source == "manual" and mrec.class == "PRIEST"
    and mrec.intellect == 38 and mrec.dInt == -2 and mrec.dSpirit == 5
    and approx(mrec.baseSlope, 0.125) and approx(mrec.castingRatio, 0.30)
    and mrec.spirit == 45 and approx(mrec.base, 17.0) and approx(mrec.casting, 5.1) and mrec.mp5 == 0)
end

-- ---------------------------------------------------------------------------
-- 6. /mp cal status live line (including combat) & compact ProbeLine
-- ---------------------------------------------------------------------------
do
  resetState()
  -- Uncalibrated /mp cal status prints unmeasured ProbeLine + live ReadPoint line.
  SC.HandleSlash("status")
  check("6a. /mp cal status prints 2 lines (probe + live)", #messages == 2,
    "got " .. tostring(#messages))
  check("6b. first line is unmeasured probe",
    type(messages[1]) == "string" and messages[1]:find("spirit cal: unmeasured", 1, true) ~= nil,
    messages[1])
  check("6c. second line is live ReadPoint row",
    type(messages[2]) == "string"
    and messages[2]:find("spirit live:", 1, true) ~= nil
    and messages[2]:find("PRIEST", 1, true) ~= nil
    and messages[2]:find("L23", 1, true) ~= nil
    and messages[2]:find("Int 40", 1, true) ~= nil
    and messages[2]:find("Spi 50", 1, true) ~= nil
    and messages[2]:find("base 17.6250", 1, true) ~= nil
    and messages[2]:find("cast 5.2875", 1, true) ~= nil
    and messages[2]:find("ratio 0.300", 1, true) ~= nil
    and messages[2]:find("mp5 0", 1, true) ~= nil,
    messages[2])

  -- Graceful in combat: no error, no UnitStat/GetManaRegen calls.
  resetMessages()
  state.inCombat = true
  local beforeStat = state.unitStatCalls
  local beforeRegen = state.manaRegenCalls
  SC.HandleSlash("status")
  check("6d. /mp cal status in combat prints 2 lines without error", #messages == 2)
  check("6e. live line reports combat gracefully",
    type(messages[2]) == "string" and messages[2]:find("in combat", 1, true) ~= nil,
    messages[2])
  check("6f. live line in combat does not call UnitStat or GetManaRegen",
    state.unitStatCalls == beforeStat and state.manaRegenCalls == beforeRegen)
  state.inCombat = false

  -- Compact validation row in ProbeLine once measured.
  SC.SeedPassive()
  state.intellect = 42
  state.spirit = 55
  state.base = 18.25
  state.casting = 5.475
  SC.OnEquipmentChanged()
  local probe = SC.ProbeLine()
  check("6g. ProbeLine carries compact validation row",
    probe:find("0.0375 mana/s per Spirit (L23, passive)", 1, true) ~= nil
    and probe:find("PRIEST", 1, true) ~= nil
    and probe:find("Int 42", 1, true) ~= nil
    and probe:find("dInt +2", 1, true) ~= nil
    and probe:find("bSlope 0.1250", 1, true) ~= nil
    and probe:find("ratio 0.300", 1, true) ~= nil
    and probe:find("Spi 55", 1, true) ~= nil
    and probe:find("mp5 0", 1, true) ~= nil,
    probe)

  -- Legacy record (no telemetry fields) still renders cleanly without empty brackets.
  SC.Store(0.0375, { level = 23, talents = "0/14/0", source = "manual" })
  local legacyProbe = SC.ProbeLine()
  check("6h. legacy record without telemetry keeps clean ProbeLine",
    legacyProbe == "spirit cal: 0.0375 mana/s per Spirit (L23, manual)",
    legacyProbe)
end

if failures == 0 then
  print("spirit_cal_step1_spec: ok")
else
  print(string.format("spirit_cal_step1_spec: FAILED (%d)", failures))
  os.exit(1)
end
