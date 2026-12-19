-- audit_batch_c_accuracy_spec.lua — Audit Batch C (accuracy + wording):
--   T-10: Tank.lua armorMitigation threads attackerLevel into dungeon (+2) /
--         raid (+3) instead of calling 1-arg ChestAdvisor totals.mitigation
--         bound to player level; uses C_PaperDollInfo.GetArmorEffectiveness(armor, attackerLevel)
--         when available (secret/number screened), falling back to Classic
--         formula armor / (armor + 400 + 85 * attackerLevel) clamped to [0, 0.75].
--   T-08: Caster.lua moves DoT share low/high perturbations (prof.dotFrac > 0)
--         out of Crit/Int and into Haste (d.dHastePct ~= 0), matching PR #340.
--   T-06: Threat.lua postureReason wording fix ONLY: when not upgrade and tNeg
--         (with sState == "neu"), print "Not an upgrade — net loss (...)"
--         instead of "Not an upgrade — about even (...)"; posture gate rules
--         unchanged (balanced + sNeu + tPos remains upgrade == false).
--   T-07: Tank.lua WatchEvents registers "UPDATE_SHAPESHIFT_FORM" so shifting
--         into/out of Bear Form invalidates Tank._cachedTank out of combat.
--
-- Run from the repo root:  lua5.1 tests/audit_batch_c_accuracy_spec.lua

local here = (arg and arg[0] or "tests/audit_batch_c_accuracy_spec.lua"):match("^(.*)[/\\][^/\\]*$") or "."
local root = here:gsub("[/\\]tests$", "")
if root == "tests" then root = "." end
local TOUCH = root .. "/MightiePack/Modules/Touchstone/"

local failed, checks = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

-- Frame recorder for Core.lua + Tank.lua WatchEvents (T-07)
local frames = {}
local function newFrame(kind)
  local f = { _kind = kind, _scripts = {}, _registered = {}, _unit = {} }
  function f:SetScript(k, fn) self._scripts[k] = fn end
  function f:GetScript(k) return self._scripts[k] end
  function f:RegisterEvent(ev) self._registered[ev] = true end
  function f:RegisterUnitEvent(ev, unit) self._unit[ev] = unit end
  function f:UnregisterEvent(ev) self._registered[ev] = nil end
  frames[#frames + 1] = f
  return f
end

local combatFlag = false
_G.CreateFrame = function(kind) return newFrame(kind) end
_G.InCombatLockdown = function() return combatFlag end
_G.UnitAffectingCombat = function() return combatFlag end
_G.UnitLevel = function() return 60 end
_G.SlashCmdList = {}
_G.MightiePackDB = { modules = {}, seen = {}, bugCount = 0 }

assert(loadfile(TOUCH .. "Constants.lua"))()
assert(loadfile(TOUCH .. "Weights.lua"))()
assert(loadfile(TOUCH .. "ChestAdvisor/StatOrders.lua"))()
local V = assert(loadfile(TOUCH .. "ChestAdvisor/Verdict.lua"))()
_G.Verdict = V
local A = assert(loadfile(TOUCH .. "ChestAdvisor/Arbitration.lua"))()
_G.Arbitration = A

local pkg = { addonName = "MightiePack" }
assert(loadfile(root .. "/MightiePack/Core.lua"))("MightiePack", pkg)
local T = assert(loadfile(root .. "/MightiePack/Modules/Models/Tank.lua"))("MightiePack", pkg)
local C = assert(loadfile(root .. "/MightiePack/Modules/Models/Caster.lua"))("MightiePack", pkg)
local TH = assert(loadfile(root .. "/MightiePack/Modules/Models/Threat.lua"))("MightiePack", pkg)

-- Arm WatchEvents watchers by firing ADDON_LOADED on all boot frames.
local frameCountBeforeLoad = #frames
for i = 1, frameCountBeforeLoad do
  local f = frames[i]
  if f._registered["ADDON_LOADED"] and type(f._scripts.OnEvent) == "function" then
    f._scripts.OnEvent(f, "ADDON_LOADED", "MightiePack")
  end
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- T-10: Tank.lua attacker-level armor mitigation in dungeon (+2) and raid (+3)
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local protSpecLev = { class = "WARRIOR", weightsKey = "prot", level = 60, context = "leveling" }
  local mitFnCalls = 0
  local pdiCalls = {}

  local function level60Mit(armor)
    mitFnCalls = mitFnCalls + 1
    return armor / (armor + 400 + 85 * 60)
  end

  local function makeTotals(withMitFn)
    return {
      level = 60, hpPerStamina = 15,
      mitigation = withMitFn and level60Mit or nil,
      tank = {
        hpMax = 6500, armor = 6000, defense = 440,
        dodge = 12, parry = 10, blockChance = 15, blockValue = 120,
        hpPerStamina = 15, level = 60,
      },
    }
  end

  -- 1) With C_PaperDollInfo.GetArmorEffectiveness mocked AND 1-arg totals.mitigation
  --    bound to level 60:
  --    - Leveling (+0) MUST still use 1-arg totals.mitigation(armor).
  --    - Dungeon (+2 -> attackerLevel 62) and Raid (+3 -> attackerLevel 63) MUST
  --      call C_PaperDollInfo.GetArmorEffectiveness(armor, 62/63) directly instead
  --      of 1-arg totals.mitigation(armor), yielding smaller armor margins as
  --      attackerLevel rises.
  _G.C_PaperDollInfo = {
    GetArmorEffectiveness = function(armor, attackerLevel)
      pdiCalls[#pdiCalls + 1] = attackerLevel
      return armor / (armor + 400 + 85 * attackerLevel)
    end,
  }

  local totWithMit = makeTotals(true)
  local rPdi = T.judge({ Armor = 1000 }, {}, protSpecLev, totWithMit)
  check(type(rPdi) == "table" and type(rPdi.byContext) == "table",
    "T-10 (PDI): T.judge returns verdict with byContext")

  local seen62, seen63, seen60 = false, false, false
  for _, lv in ipairs(pdiCalls) do
    if lv == 62 then seen62 = true
    elseif lv == 63 then seen63 = true
    elseif lv == 60 then seen60 = true
    end
  end
  check(mitFnCalls > 0, "T-10 (PDI): Leveling (+0) still calls 1-arg totals.mitigation(armor)")
  check(not seen60, "T-10 (PDI): Leveling (+0) prefers totals.mitigation over C_PaperDollInfo")
  check(seen62 and seen63,
    "T-10 (PDI): Dungeon (+2 -> 62) and Raid (+3 -> 63) call C_PaperDollInfo.GetArmorEffectiveness(armor, attackerLevel)")

  local mLev = rPdi.byContext.leveling.margin
  local mDun = rPdi.byContext.dungeon.margin
  local mRai = rPdi.byContext.raid.margin
  check(mLev > mDun and mDun > mRai,
    string.format("T-10 (PDI): +1000 Armor margin strictly decreases from Leveling (%.5f) -> Dungeon (%.5f) -> Raid (%.5f)",
      mLev, mDun, mRai))

  -- 2) Secret-value screening on C_PaperDollInfo.GetArmorEffectiveness:
  --    when GetArmorEffectiveness returns a secret value for attackerLevel ~= 60,
  --    fall back cleanly to Classic formula armor / (armor + 400 + 85 * attackerLevel)
  --    (not nil/error and not using the secret value!).
  local savedSecret = rawget(_G, "issecretvalue")
  local SECRET_SENTINEL = 0.01
  _G.issecretvalue = function(v) return v == SECRET_SENTINEL end
  _G.C_PaperDollInfo = {
    GetArmorEffectiveness = function() return SECRET_SENTINEL end,
  }
  local rSecret = T.judge({ Armor = 1000 }, {}, protSpecLev, totWithMit)
  check(type(rSecret) == "table" and type(rSecret.byContext) == "table"
      and math.abs(rSecret.byContext.dungeon.margin - mDun) < 1e-9
      and math.abs(rSecret.byContext.raid.margin - mRai) < 1e-9,
    "T-10 (secret): secret GetArmorEffectiveness falls back to Classic formula at attackerLevel 62/63")
  _G.issecretvalue = savedSecret

  -- 3) Without C_PaperDollInfo, with 1-arg totals.mitigation bound to L60:
  --    Dungeon (+2) and Raid (+3) MUST NOT use L60 totals.mitigation; they fall
  --    back to Classic formula at attackerLevel 62 and 63!
  _G.C_PaperDollInfo = nil
  mitFnCalls = 0
  local rNoPdi = T.judge({ Armor = 1000 }, {}, protSpecLev, totWithMit)
  check(type(rNoPdi) == "table" and type(rNoPdi.byContext) == "table",
    "T-10 (fallback): T.judge succeeds without C_PaperDollInfo")
  check(mitFnCalls > 0, "T-10 (fallback): Leveling (+0) still calls 1-arg totals.mitigation")
  check(rNoPdi.byContext.leveling.margin > rNoPdi.byContext.dungeon.margin
      and rNoPdi.byContext.dungeon.margin > rNoPdi.byContext.raid.margin,
    string.format("T-10 (fallback): margins decrease Leveling (%.5f) -> Dungeon (%.5f) -> Raid (%.5f)",
      rNoPdi.byContext.leveling.margin, rNoPdi.byContext.dungeon.margin, rNoPdi.byContext.raid.margin))
  check(math.abs(rNoPdi.byContext.dungeon.margin - mDun) < 1e-9
      and math.abs(rNoPdi.byContext.raid.margin - mRai) < 1e-9,
    "T-10 (fallback): Dungeon/Raid fallback matches Classic formula at attackerLevel 62/63")

  -- 4) Throwing C_PaperDollInfo.GetArmorEffectiveness also falls back cleanly
  --    and armor mitigation clamps to [0, 0.75].
  _G.C_PaperDollInfo = {
    GetArmorEffectiveness = function() error("client error") end,
  }
  local rErr = T.judge({ Armor = 1000 }, {}, protSpecLev, totWithMit)
  check(type(rErr) == "table" and math.abs(rErr.byContext.raid.margin - mRai) < 1e-9,
    "T-10 (error): throwing GetArmorEffectiveness falls back to Classic formula")

  _G.C_PaperDollInfo = nil
  -- Massive armor where both cand and eq exceed 75% cap -> 0 armor margin
  local totHuge = makeTotals(false)
  totHuge.tank.armor = 50000
  local rClamp = T.judge({ Armor = 5000 }, {}, protSpecLev, totHuge)
  check(type(rClamp) == "table" and math.abs(rClamp.byContext.raid.margin) < 1e-9,
    "T-10 (clamp): Classic fallback clamps mitigation at 0.75")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- T-08: Caster.lua DoT share perturbations live under Haste, not Crit/Int
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local totCaster = {
    level = 60,
    caster = { spellPower = 400, crit = 15.0, hit = 3.0, haste = 4.0, level = 60 },
    bonusDamage = 400, crit = 15.0, haste = 4.0,
    stats = { Intellect = 360 },
  }
  local affSpec = { class = "WARLOCK", weightsKey = "affliction", level = 60, context = "raid" }
  local spSpec  = { class = "PRIEST",  weightsKey = "shadow",     level = 60, context = "raid" }

  -- Haste-only pair on DoT-bearing profiles (dotFrac > 0) MUST include DoT share perturbations.
  local rAffHaste = C.judge({ Haste = 10 }, {}, affSpec, totCaster)
  check(type(rAffHaste) == "table", "T-08: Affliction Haste-only returns verdict")
  check(rAffHaste.bandSource == "DoT share low" or rAffHaste.bandSource == "DoT share high",
    "T-08: Affliction Haste-only bandSource is DoT share (got " .. tostring(rAffHaste.bandSource) .. ")")
  check(rAffHaste.band > 0.0012,
    "T-08: Affliction Haste-only band reflects DoT share spread (> 0.0012; got " .. tostring(rAffHaste.band) .. ")")

  local rSpHaste = C.judge({ Haste = 10 }, {}, spSpec, totCaster)
  check(type(rSpHaste) == "table", "T-08: Shadow Priest Haste-only returns verdict")
  check(rSpHaste.bandSource == "DoT share low" or rSpHaste.bandSource == "DoT share high",
    "T-08: Shadow Priest Haste-only bandSource is DoT share (got " .. tostring(rSpHaste.bandSource) .. ")")

  -- Crit-only pair on DoT-bearing profile does NOT use DoT share perturbations.
  local rAffCrit = C.judge({ Crit = 14 }, {}, affSpec, totCaster)
  check(type(rAffCrit) == "table", "T-08: Affliction Crit-only returns verdict")
  check(rAffCrit.bandSource == "crit multiplier low" or rAffCrit.bandSource == "crit multiplier high",
    "T-08: Affliction Crit-only bandSource is crit multiplier, not DoT share (got "
      .. tostring(rAffCrit.bandSource) .. ")")

  -- Also verify structurally in Caster.lua perturbations() that DoT share sits under dHastePct, not dCritPct.
  local casterSrcF = assert(io.open(root .. "/MightiePack/Modules/Models/Caster.lua", "r"))
  local casterSrc = casterSrcF:read("*a")
  casterSrcF:close()
  local critBlock = casterSrc:match("if d%.dCritPct ~= 0 or d%.dInt ~= 0 then(.-)\n  end")
  local hasteBlock = casterSrc:match("if d%.dHastePct ~= 0 then(.-)\n  end")
  check(type(critBlock) == "string" and critBlock:find("DoT share", 1, true) == nil,
    "T-08: Caster.lua dCritPct/dInt perturbation block no longer emits DoT share")
  check(type(hasteBlock) == "string" and hasteBlock:find("DoT share", 1, true) ~= nil,
    "T-08: Caster.lua dHastePct perturbation block emits DoT share")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- T-06: Threat.lua postureReason wording fix ONLY (sNeu + tNeg -> net loss)
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local sNeu = { margin = 0.001, band = 0.010 }
  local tNeg = { margin = -0.007, band = 0.001 }
  local tPos = { margin = 0.025, band = 0.005 }
  local tNeu = { margin = 0.001, band = 0.010 }

  -- Wording fix: sNeu + tNeg across all three postures in raid & leveling.
  for _, posture in ipairs({ "survival-first", "balanced", "threat-first" }) do
    local rRaid = TH.postureVerdict(posture, sNeu, tNeg, "raid")
    check(type(rRaid) == "table" and rRaid.upgrade == false and rRaid.verdict == "Not an upgrade",
      "T-06: " .. posture .. " sNeu + tNeg stays Not an upgrade")
    check(rRaid.reason:find("Not an upgrade — net loss", 1, true) ~= nil
        and rRaid.reason:find("about even", 1, true) == nil,
      "T-06: " .. posture .. " sNeu + tNeg (raid) says 'net loss', not 'about even' (got: "
        .. tostring(rRaid.reason) .. ")")

    local rLev = TH.postureVerdict(posture, sNeu, tNeg, "leveling")
    check(type(rLev) == "table" and rLev.upgrade == false,
      "T-06: " .. posture .. " sNeu + tNeg (leveling) stays Not an upgrade")
    check(rLev.reason:find("Not an upgrade — net loss", 1, true) ~= nil
        and rLev.reason:find("damage/threat", 1, true) ~= nil
        and rLev.reason:find("about even", 1, true) == nil,
      "T-06: " .. posture .. " sNeu + tNeg (leveling) says 'net loss' + 'damage/threat' (got: "
        .. tostring(rLev.reason) .. ")")
  end

  -- Guardrail: posture gate rule MUST NOT change!
  -- balanced + sNeu + tPos MUST stay upgrade == false.
  local rBalPos = TH.postureVerdict("balanced", sNeu, tPos, "raid")
  check(rBalPos.upgrade == false and rBalPos.verdict == "Not an upgrade"
      and rBalPos.reason:find("Not an upgrade — about even", 1, true) ~= nil,
    "T-06 guardrail: balanced + sNeu + tPos stays upgrade == false / about even (got: "
      .. tostring(rBalPos.reason) .. ")")
  local rSfPos = TH.postureVerdict("survival-first", sNeu, tPos, "raid")
  check(rSfPos.upgrade == false,
    "T-06 guardrail: survival-first + sNeu + tPos stays upgrade == false")
  local rTfPos = TH.postureVerdict("threat-first", sNeu, tPos, "raid")
  check(rTfPos.upgrade == true,
    "T-06 guardrail: threat-first + sNeu + tPos stays upgrade == true")

  -- sNeu + tNeu still prints "about even".
  local rBothNeu = TH.postureVerdict("balanced", sNeu, tNeu, "raid")
  check(rBothNeu.upgrade == false and rBothNeu.reason:find("Not an upgrade — about even", 1, true) ~= nil,
    "T-06: sNeu + tNeu still says 'about even' (got: " .. tostring(rBothNeu.reason) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- T-07: Tank.lua WatchEvents invalidates Tank._cachedTank on UPDATE_SHAPESHIFT_FORM
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local tankEvFrame = nil
  for i = frameCountBeforeLoad + 1, #frames do
    local f = frames[i]
    if f._unit["UNIT_MAXHEALTH"] == "player" and f._registered["PLAYER_EQUIPMENT_CHANGED"] then
      tankEvFrame = f
    end
  end
  check(type(tankEvFrame) == "table", "T-07: Tank.lua WatchEvents event frame was armed on ADDON_LOADED")
  if type(tankEvFrame) == "table" then
    check(tankEvFrame._registered["UPDATE_SHAPESHIFT_FORM"] == true,
      "T-07: Tank.lua WatchEvents registers UPDATE_SHAPESHIFT_FORM")

    combatFlag = false
    T._cachedTank = { hpMax = 5500, armor = 8000, defense = 300 }
    tankEvFrame._scripts.OnEvent(tankEvFrame, "UPDATE_SHAPESHIFT_FORM")
    check(T._cachedTank == nil,
      "T-07: UPDATE_SHAPESHIFT_FORM out of combat clears Tank._cachedTank")

    combatFlag = true
    local sentinel = { hpMax = 5500, armor = 8000, defense = 300 }
    T._cachedTank = sentinel
    tankEvFrame._scripts.OnEvent(tankEvFrame, "UPDATE_SHAPESHIFT_FORM")
    check(T._cachedTank == sentinel,
      "T-07: UPDATE_SHAPESHIFT_FORM in combat preserves Tank._cachedTank")
    combatFlag = false
  end
end

if failed > 0 then
  io.stderr:write(string.format("audit_batch_c_accuracy_spec: %d/%d check(s) FAILED\n", failed, checks))
  os.exit(1)
end
print(string.format("audit_batch_c_accuracy_spec: all %d checks passed", checks))
