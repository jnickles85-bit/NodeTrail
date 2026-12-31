-- batch3_engine_gates_spec.lua — Targeted tests for Batch 3 PR 1:
--   B3-01: Per-class intPerCrit60 constants + Threat.INT_PER_CRIT60
--   B3-02: Shadowform (< L40 / >= L40 / explicit rank) and Spiritual Guidance
--          (< L35 / >= L35 / explicit rank 0..5 across all 4 sites + HealerAuthority
--          "Spirit" vs "Spirit regen" disclosure)
--   B3-03: Furious Precision OH-only hit guard (headline hit untouched, yellow/MH
--          untouched, OH improved for DW Warrior, zero effect for rank 0 or non-DW)
--   Purity: Physical.lua contains no C_Traits / GetNodeInfo / GetTalentInfo calls
--
-- Run from the repo root: lua5.1 tests/batch3_engine_gates_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)[/\\]tests[/\\][^/\\]+$") or "."
local MODELS = root .. "/MightiePack/Modules/Models/"

local failed, checks = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end
local function near(a, b, eps)
  return type(a) == "number" and type(b) == "number" and math.abs(a - b) <= (eps or 1e-6)
end

local pkg = { Models = {} }
_G.MightiePack = pkg
local P = assert(loadfile(MODELS .. "Physical.lua"))("MightiePack", pkg)
local C = assert(loadfile(MODELS .. "Caster.lua"))("MightiePack", pkg)
local H = assert(loadfile(MODELS .. "Healer.lua"))("MightiePack", pkg)
local HA = assert(loadfile(MODELS .. "HealerAuthority.lua"))("MightiePack", pkg)
assert(loadfile(MODELS .. "Tank.lua"))("MightiePack", pkg)
local T = assert(loadfile(MODELS .. "Threat.lua"))("MightiePack", pkg)

-- ═══════════════════════════════════════════════════════════════════════════
-- 1. B3-01: Per-class intPerCrit60 constants + Threat.INT_PER_CRIT60
-- ═══════════════════════════════════════════════════════════════════════════
check(C.SPEC_PROFILES.SHAMAN.elemental.intPerCrit60 == 59.2, "B3-01 Caster SHAMAN elemental intPerCrit60 == 59.2")
check(C.SPEC_PROFILES.DRUID.balance.intPerCrit60 == 59.9, "B3-01 Caster DRUID balance intPerCrit60 == 59.9")
check(C.SPEC_PROFILES.MAGE.arcane.intPerCrit60 == 59.5, "B3-01 Caster MAGE arcane intPerCrit60 == 59.5")
check(C.SPEC_PROFILES.MAGE.fire.intPerCrit60 == 59.5, "B3-01 Caster MAGE fire intPerCrit60 == 59.5")
check(C.SPEC_PROFILES.MAGE.frost.intPerCrit60 == 59.5, "B3-01 Caster MAGE frost intPerCrit60 == 59.5")
check(C.SPEC_PROFILES.WARLOCK.affliction.intPerCrit60 == 60.6, "B3-01 Caster WARLOCK affliction intPerCrit60 == 60.6")
check(C.SPEC_PROFILES.WARLOCK.demonology.intPerCrit60 == 60.6, "B3-01 Caster WARLOCK demonology intPerCrit60 == 60.6")
check(C.SPEC_PROFILES.WARLOCK.destruction.intPerCrit60 == 60.6, "B3-01 Caster WARLOCK destruction intPerCrit60 == 60.6")
check(C.SPEC_PROFILES.PRIEST.shadow.intPerCrit60 == 59.5, "B3-01 Caster PRIEST shadow intPerCrit60 == 59.5")

check(H.SPEC_PROFILES.PALADIN.holy.intPerCrit60 == 59.9, "B3-01 Healer PALADIN holy intPerCrit60 == 59.9")
check(H.SPEC_PROFILES.SHAMAN.resto.intPerCrit60 == 59.2, "B3-01 Healer SHAMAN resto intPerCrit60 == 59.2")
check(H.SPEC_PROFILES.DRUID.resto.intPerCrit60 == 59.9, "B3-01 Healer DRUID resto intPerCrit60 == 59.9")
check(H.SPEC_PROFILES.PRIEST.holy.intPerCrit60 == 59.5, "B3-01 Healer PRIEST holy intPerCrit60 == 59.5")
check(H.SPEC_PROFILES.PRIEST.disc.intPerCrit60 == 59.5, "B3-01 Healer PRIEST disc intPerCrit60 == 59.5")
check(T.INT_PER_CRIT60 == 59.9, "B3-01 Threat.INT_PER_CRIT60 == 59.9")

-- ═══════════════════════════════════════════════════════════════════════════
-- 2. B3-02: Shadowform level gate (Caster.lua)
-- ═══════════════════════════════════════════════════════════════════════════
do
  check(C.SPEC_PROFILES.PRIEST.shadow.critMult == 2.00, "Shadowform profile keeps critMult == 2.00")
  local function shadowCrit(level, rank)
    local spec = { class = "PRIEST", weightsKey = "shadow", level = level, context = "leveling", shadowformRank = rank }
    local tot = { level = level, caster = { spellPower = 100, crit = 10, hit = 0, haste = 0, level = level } }
    local j = C.judge({ Crit = 140 }, {}, spec, tot) -- +10% crit
    return j
  end
  local pre = shadowCrit(39, nil)
  local at40 = shadowCrit(40, nil)
  local rank0At60 = shadowCrit(60, 0)
  local rank1At30 = shadowCrit(30, 1)
  -- Expected: with base crit=10% and +10% crit:
  --   critMult=1.50 -> (1 + 0.2*0.5) / (1 + 0.1*0.5) - 1 = 1.10/1.05 - 1 = +4.7619%
  --   critMult=2.00 -> (1 + 0.2*1.0) / (1 + 0.1*1.0) - 1 = 1.20/1.10 - 1 = +9.0909%
  check(near(pre.margin, 0.05 / 1.05, 1e-6), "Shadowform L39 default uses 1.50 critMult (got " .. tostring(pre.margin) .. ")")
  check(near(at40.margin, 0.10 / 1.10, 1e-6), "Shadowform L40 default uses 2.00 critMult (got " .. tostring(at40.margin) .. ")")
  check(near(rank0At60.margin, 0.05 / 1.05, 1e-6), "Shadowform L60 explicit rank 0 uses 1.50 critMult")
  check(near(rank1At30.margin, 0.10 / 1.10, 1e-6), "Shadowform L30 explicit rank 1 uses 2.00 critMult")
  -- Non-shadow spec unaffected by level < 40 (fire critMult = 2.10, B3-19)
  local fire = C.judge({ Crit = 140 }, {},
    { class = "MAGE", weightsKey = "fire", level = 30, context = "leveling" },
    { level = 30, caster = { spellPower = 100, crit = 10, hit = 0, haste = 0, level = 30 } })
  check(near(fire.margin, 0.11 / 1.11, 1e-6), "Non-shadow fire mage unaffected by Shadowform gate")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- 3. B3-02: Spiritual Guidance level gate (Healer.lua + HealerAuthority.lua)
-- ═══════════════════════════════════════════════════════════════════════════
do
  check(H.SPEC_PROFILES.PRIEST.holy.spPerSpirit == 0.25, "Spiritual Guidance profile keeps spPerSpirit == 0.25")
  local savedV = _G.Verdict
  _G.Verdict = { healingContext = function() return true end, LEGACY_ORDER_DECIDES = false }
  local function holySpec(level, rank)
    return { class = "PRIEST", weightsKey = "holy", level = level, context = "leveling",
      role = "spell", clientRole = "HEALER", spiritualGuidanceRank = rank }
  end
  local function holyTot(level)
    return { level = level, pool = 2500, bonusHealing = 150, crit = 15, haste = 0,
      regenCasting = 0, stats = { Intellect = 120, Spirit = 100 } }
  end

  -- L34 without explicit rank: gated to 0 -> 4-arg refuses spirit_slope_unmeasured,
  -- 5-arg unmeasured zeroes Spirit and discloses "Spirit" (NOT "Spirit regen").
  local j4Pre, _, c4Pre = H.judge({ Spirit = 20 }, {}, holySpec(34, nil), holyTot(34))
  check(j4Pre == nil and c4Pre == "spirit_slope_unmeasured",
    "SG L34 4-arg judge refuses spirit_slope_unmeasured (got " .. tostring(c4Pre) .. ")")
  local j5Pre = H.judge({ Spirit = 20 }, {}, holySpec(34, nil), holyTot(34), { unmeasured = true })
  check(type(j5Pre) == "table" and j5Pre.margin == 0 and not j5Pre.spiritRegenUnmeasured,
    "SG L34 5-arg judge zeroes Spirit with spiritRegenUnmeasured false/nil")
  local scPre = H.prepareScorer(holySpec(34, nil), holyTot(34), { unmeasured = true })
  check(scPre.spiritUnmeasured == true and scPre.spiritRegenUnmeasured == false
      and scPre.pricedWords.Spirit == nil,
    "SG L34 prepareScorer marks Spirit unmeasured, spiritRegenUnmeasured=false")
  local _, clPre, detPre = HA.decide({ Spirit = 20 }, {}, holySpec(34, nil), holyTot(34), "Shoulder")
  check(clPre:find("(Spirit not measured for healers)", 1, true) ~= nil
      and clPre:find("Spirit regen", 1, true) == nil
      and detPre.healerAuthority.spiritRegenUnmeasured ~= true,
    "SG L34 HealerAuthority discloses 'Spirit' (got " .. tostring(clPre) .. ")")

  -- L35 without explicit rank: active at 0.25 -> Spirit priced, "Spirit regen" disclosed.
  local j5At35 = H.judge({ Spirit = 20 }, {}, holySpec(35, nil), holyTot(35), { unmeasured = true })
  check(type(j5At35) == "table" and j5At35.margin > 0 and j5At35.spiritRegenUnmeasured == true,
    "SG L35 5-arg judge prices Spirit with spiritRegenUnmeasured=true")
  local scAt35 = H.prepareScorer(holySpec(35, nil), holyTot(35), { unmeasured = true })
  check(scAt35.spiritUnmeasured == false and scAt35.spiritRegenUnmeasured == true
      and scAt35.pricedWords.Spirit == true,
    "SG L35 prepareScorer prices Spirit with spiritRegenUnmeasured=true")
  local _, clAt35, detAt35 = HA.decide({ Spirit = 20 }, {}, holySpec(35, nil), holyTot(35), "Shoulder")
  check(clAt35:find("(Spirit regen not measured for healers)", 1, true) ~= nil
      and detAt35.healerAuthority.spiritRegenUnmeasured == true,
    "SG L35 HealerAuthority discloses 'Spirit regen' (got " .. tostring(clAt35) .. ")")

  -- Explicit rank scaling: 0..5 -> 0, 5%, 10%, 15%, 20%, 25%.
  local prevM = -1
  for r = 0, 5 do
    local j = H.judge({ Spirit = 20 }, {}, holySpec(60, r), holyTot(60), { unmeasured = true })
    if r == 0 then
      check(j.margin == 0 and not j.spiritRegenUnmeasured, "SG explicit rank 0 gives margin 0")
    else
      check(j.margin > prevM and j.spiritRegenUnmeasured == true,
        "SG explicit rank " .. r .. " strictly increases Spirit margin")
    end
    prevM = j.margin
  end
  local jR2L20 = H.judge({ Spirit = 20 }, {}, holySpec(20, 2), holyTot(20), { unmeasured = true })
  check(type(jR2L20) == "table" and jR2L20.margin > 0 and jR2L20.spiritRegenUnmeasured == true,
    "SG explicit rank 2 at L20 overrides level gate")

  _G.Verdict = savedV
end

-- ═══════════════════════════════════════════════════════════════════════════
-- 4. B3-03: Furious Precision OH-only hit guard (Physical.lua)
-- ═══════════════════════════════════════════════════════════════════════════
do
  check(type(P.FURIOUS_PRECISION_OH_HIT) == "table"
      and P.FURIOUS_PRECISION_OH_HIT[0] == 0
      and P.FURIOUS_PRECISION_OH_HIT[1] == 4
      and P.FURIOUS_PRECISION_OH_HIT[2] == 7
      and P.FURIOUS_PRECISION_OH_HIT[3] == 10,
    "B3-03 P.FURIOUS_PRECISION_OH_HIT == {0,4,7,10}")

  local tot60 = { level = 60, physical = {
    attackPower = 800, weaponDps = 50, weaponSpeed = 2.6,
    crit = 20, hit = 6, expertise = 0, haste = 0, level = 60,
    ohWeaponDps = 35, ohWeaponSpeed = 1.8,
  } }
  local function furySpec(fpRank, ctx)
    return { class = "WARRIOR", weightsKey = "fury", level = 60, context = ctx or "raid",
      playerHitPercent = 6, furiousPrecisionRank = fpRank }
  end
  local function armsSpec(fpRank)
    return { class = "WARRIOR", weightsKey = "arms", level = 60, context = "raid",
      playerHitPercent = 6, furiousPrecisionRank = fpRank }
  end

  -- Normal DW Warrior (armor pair): rank 0 / nil are identical (zero drift);
  -- rank 3 increases baseM strictly while leaving yellowMiss and whiteCritCap
  -- (derived from MH whiteMiss) untouched!
  local scNil = P.prepareScorer(furySpec(nil), tot60)
  local scR0 = P.prepareScorer(furySpec(0), tot60)
  local scR1 = P.prepareScorer(furySpec(1), tot60)
  local scR3 = P.prepareScorer(furySpec(3), tot60)
  local scR9 = P.prepareScorer(furySpec(9), tot60) -- clamps to 3
  check(scNil.baseM == scR0.baseM, "B3-03 DW rank 0 == nil (zero drift)")
  check(scR1.baseM > scR0.baseM and scR3.baseM > scR1.baseM,
    "B3-03 DW rank 3 > rank 1 > rank 0")
  check(scR9.baseM == scR3.baseM, "B3-03 DW rank 9 clamps to 3")
  check(scR3.baseMeta.yellowMiss == scR0.baseMeta.yellowMiss,
    "B3-03 yellowMiss untouched by Furious Precision")
  check(scR3.baseMeta.whiteCritCap == scR0.baseMeta.whiteCritCap,
    "B3-03 MH whiteCritCap untouched by Furious Precision")
  check(furySpec(3).playerHitPercent == 6 and tot60.physical.hit == 6,
    "B3-03 headline hit / playerHitPercent never mutated or deducted")

  -- Cross-config DW vs 2H: FP helps DW config, has zero effect on 2H config.
  local dwCfg = { mhDps = 50, mhSpeed = 2.6, is2H = false, isDagger = false, hasOH = true, ohDps = 35, ohSpeed = 1.8, activeDW = true }
  local twoHCfg = { mhDps = 70, mhSpeed = 3.4, is2H = true, isDagger = false, hasOH = false, activeDW = false }
  local scCross0 = P.prepareScorer(furySpec(0), tot60, { crossConfig = true, baseWeaponCfg = twoHCfg })
  local scCross3 = P.prepareScorer(furySpec(3), tot60, { crossConfig = true, baseWeaponCfg = twoHCfg })
  check(scCross0.baseM == scCross3.baseM, "B3-03 cross-config 2H base untouched by FP")
  local ev0 = scCross0.evaluateDelta({ _weaponCfg = dwCfg })
  local ev3 = scCross3.evaluateDelta({ _weaponCfg = dwCfg })
  check(ev3.margin > ev0.margin, "B3-03 cross-config DW candidate benefits from FP")

  -- Non-DW Arms Warrior: zero effect.
  local scArms0 = P.prepareScorer(armsSpec(0), tot60)
  local scArms3 = P.prepareScorer(armsSpec(3), tot60)
  check(scArms0.baseM == scArms3.baseM, "B3-03 non-DW Arms Warrior unaffected by FP")

  -- Non-Warrior Rogue: zero effect even if furiousPrecisionRank passed.
  local scRog0 = P.prepareScorer({ class = "ROGUE", weightsKey = "combat", level = 60, context = "raid", furiousPrecisionRank = 0 }, tot60)
  local scRog3 = P.prepareScorer({ class = "ROGUE", weightsKey = "combat", level = 60, context = "raid", furiousPrecisionRank = 3 }, tot60)
  check(scRog0.baseM == scRog3.baseM, "B3-03 non-Warrior Rogue unaffected by FP")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- 5. Physical.lua purity check
-- ═══════════════════════════════════════════════════════════════════════════
do
  local pSrc = assert(io.open(MODELS .. "Physical.lua", "rb")):read("*a")
  check(pSrc:find('rawget(_G, "C_Traits")', 1, true) == nil
      and pSrc:find("GetNodeInfo", 1, true) == nil
      and pSrc:find("GetTalentInfo", 1, true) == nil
      and pSrc:find("GetNumTalentTabs", 1, true) == nil,
    "Purity: Physical.lua contains no C_Traits / GetNodeInfo / GetTalentInfo / GetNumTalentTabs")
end

print(string.format("batch3_engine_gates_spec: %d check(s), %d failed — %s",
  checks, failed, failed == 0 and "ok" or "FAIL"))
os.exit(failed == 0 and 0 or 1)
