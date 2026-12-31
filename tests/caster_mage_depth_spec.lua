-- caster_mage_depth_spec.lua — Targeted tests for Batch 3 PR 3:
--   B3-16: Arcane school split (ArcanePower 0.72, FirePower 0.28) + ±0.15 schoolShift
--   B3-17: Fire school split (FirePower 0.82, ArcanePower 0.18) + ±0.15 schoolShift
--   B3-18: Frost school purity (FrostPower 1.00; ArcanePower unmeasured)
--   B3-19: Mage critMult (arcane 2.00, fire 2.10, frost 2.00)
--   B3-20: Arcane Blast spPerInt + arcane intMult 1.10 + intCritSlope no-double-apply
--          + perturbation band ("Arcane Blast SP/Int low/high") + calibrated truth.spPerInt
--   C1-5:  Mage Precision (29438) offset + clamp [0,3] + hitIncludesPrecision guard
--          + sheet cs.hit never mutated/subtracted + non-Mage ignored
--   C1-11: Mage fail-closed sustain assertion (Spirit & MP5 refused in 4-arg judge,
--          unmeasured-named in CasterAuthority)
--
-- Run from the repo root: lua5.1 tests/caster_mage_depth_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."
local TOUCH = root .. "/MightiePack/Modules/Touchstone/"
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

_G.UnitLevel = function() return 60 end
assert(loadfile(TOUCH .. "Constants.lua"))()
assert(loadfile(TOUCH .. "Weights.lua"))()
assert(loadfile(TOUCH .. "ChestAdvisor/StatOrders.lua"))()
local V = assert(loadfile(TOUCH .. "ChestAdvisor/Verdict.lua"))()
_G.Verdict = V
_G.Arbitration = assert(loadfile(TOUCH .. "ChestAdvisor/Arbitration.lua"))()

local pkg = { Models = {} }
_G.MightiePack = pkg
local C = assert(loadfile(MODELS .. "Caster.lua"))("MightiePack", pkg)
local CA = assert(loadfile(MODELS .. "CasterAuthority.lua"))("MightiePack", pkg)
local PT = assert(loadfile(MODELS .. "PlayerTraits.lua"))("MightiePack", pkg)

local function tot60(opts)
  opts = opts or {}
  return {
    level = opts.level or 60,
    truth = opts.truth,
    caster = {
      spellPower = opts.spellPower or 400,
      crit = opts.crit or 15.0,
      hit = opts.hit or 0.0,
      haste = opts.haste or 0.0,
      level = opts.level or 60,
      intCritSlope = opts.intCritSlope,
      spPerInt = opts.spPerInt,
      hitIncludesPrecision = opts.hitIncludesPrecision,
    },
  }
end

local function mageSpec(key, opts)
  opts = opts or {}
  return {
    class = "MAGE",
    weightsKey = key,
    context = opts.context or "raid",
    level = opts.level or 60,
    role = "spell",
    clientRole = "DAMAGER",
    magePrecisionRank = opts.magePrecisionRank,
    _traitsSnapshot = opts._traitsSnapshot,
  }
end

-- ═══════════════════════════════════════════════════════════════════════════
-- 1. B3-16 / B3-17 / B3-18: School splits & schoolShift perturbation
-- ═══════════════════════════════════════════════════════════════════════════
do
  local arcane = C.SPEC_PROFILES.MAGE.arcane
  local fire   = C.SPEC_PROFILES.MAGE.fire
  local frost  = C.SPEC_PROFILES.MAGE.frost

  check(arcane.schools.ArcanePower == 0.72 and arcane.schools.FirePower == 0.28,
    "B3-16: MAGE.arcane schools == { ArcanePower = 0.72, FirePower = 0.28 }")
  check(fire.schools.FirePower == 0.82 and fire.schools.ArcanePower == 0.18,
    "B3-17: MAGE.fire schools == { FirePower = 0.82, ArcanePower = 0.18 }")
  check(frost.schools.FrostPower == 1.00 and frost.schools.ArcanePower == nil,
    "B3-18: MAGE.frost schools == { FrostPower = 1.00 }")

  local MODE = { unmeasured = true }
  check(C.wordClass("FirePower", arcane, MODE) == "priced", "B3-16: arcane prices FirePower")
  check(C.wordClass("FrostPower", arcane, MODE) == "unmeasured", "B3-16: arcane leaves FrostPower unmeasured")
  check(C.wordClass("ArcanePower", fire, MODE) == "priced", "B3-17: fire prices ArcanePower")
  check(C.wordClass("FrostPower", fire, MODE) == "unmeasured", "B3-17: fire leaves FrostPower unmeasured")
  check(C.wordClass("ArcanePower", frost, MODE) == "unmeasured", "B3-18: frost leaves ArcanePower unmeasured")
  check(C.wordClass("FirePower", frost, MODE) == "unmeasured", "B3-18: frost leaves FirePower unmeasured")

  -- Exact partial-school margin + schoolShift perturbation activation:
  -- For Arcane L60 (baseDmg=480, coeff=0.85, sp=400 => hitDmg0=820):
  --   +100 FirePower adds 100*0.28*0.85 = 23.8 => margin = 23.8/820.
  --   +100 ArcanePower adds 100*0.72*0.85 = 61.2 => margin = 61.2/820.
  --   schoolShift ±0.15 moves FirePower share 0.28 -> 0.43/0.13 (delta ±12.75/820 ≈ 1.55% >> baseDmg band).
  local tot = tot60({ spellPower = 400, hit = 17 })
  local jArcFire = C.judge({ FirePower = 100 }, {}, mageSpec("arcane"), tot)
  check(near(jArcFire.margin, 23.8 / 820, 1e-6),
    "B3-16: arcane +100 FirePower margin == 23.8/820 (got " .. tostring(jArcFire.margin) .. ")")
  check(jArcFire.bandSource == "school share low" or jArcFire.bandSource == "school share high",
    "B3-16: arcane FirePower triggers schoolShift perturbation (got " .. tostring(jArcFire.bandSource) .. ")")

  local jFireArc = C.judge({ ArcanePower = 100 }, {}, mageSpec("fire"), tot)
  -- Fire L60: baseDmg=680, coeff=1.00, sp=400 => hitDmg0=1080; +100 ArcanePower = +18 => 18/1080.
  check(near(jFireArc.margin, 18.0 / 1080, 1e-6),
    "B3-17: fire +100 ArcanePower margin == 18/1080 (got " .. tostring(jFireArc.margin) .. ")")
  check(jFireArc.bandSource == "school share low" or jFireArc.bandSource == "school share high",
    "B3-17: fire ArcanePower triggers schoolShift perturbation (got " .. tostring(jFireArc.bandSource) .. ")")

  -- Frost refuses ArcanePower on 4-arg path (pure Frost).
  local jFrostArc, _, cFrostArc = C.judge({ ArcanePower = 40 }, {}, mageSpec("frost"), tot)
  check(jFrostArc == nil and cFrostArc == "moves_unpriced",
    "B3-18: frost 4-arg judge refuses ArcanePower as moves_unpriced")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- 2. B3-19: Mage critMult (D-7 template defaults)
-- ═══════════════════════════════════════════════════════════════════════════
do
  check(C.SPEC_PROFILES.MAGE.arcane.critMult == 2.00, "B3-19: MAGE.arcane critMult == 2.00")
  check(C.SPEC_PROFILES.MAGE.fire.critMult == 2.10, "B3-19: MAGE.fire critMult == 2.10")
  check(C.SPEC_PROFILES.MAGE.frost.critMult == 2.00, "B3-19: MAGE.frost critMult == 2.00")

  local tot = tot60({ spellPower = 400, crit = 15, hit = 17 })
  local jArc = C.judge({ Crit = 140 }, {}, mageSpec("arcane"), tot) -- +10% crit
  local jFir = C.judge({ Crit = 140 }, {}, mageSpec("fire"), tot)
  local jFro = C.judge({ Crit = 140 }, {}, mageSpec("frost"), tot)
  check(near(jArc.margin, 0.10 / 1.15, 1e-6), "B3-19: arcane +10% crit uses critMult 2.00")
  check(near(jFir.margin, 0.11 / 1.165, 1e-6), "B3-19: fire +10% crit uses critMult 2.10")
  check(near(jFro.margin, 0.10 / 1.15, 1e-6), "B3-19: frost +10% crit uses critMult 2.00")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- 3. B3-20: Arcane Blast spPerInt, intMult = 1.10, intCritSlope guard, band
-- ═══════════════════════════════════════════════════════════════════════════
do
  local arcane = C.SPEC_PROFILES.MAGE.arcane
  local fire   = C.SPEC_PROFILES.MAGE.fire
  local frost  = C.SPEC_PROFILES.MAGE.frost

  check(arcane.spPerInt == 0.36 and arcane.spPerIntLow == 0.24 and arcane.spPerIntHigh == 0.48
      and arcane.intMult == 1.10,
    "B3-20: arcane spPerInt 0.36 [0.24, 0.48], intMult 1.10")
  check(fire.spPerInt == 0.12 and fire.spPerIntLow == 0.00 and fire.spPerIntHigh == 0.18
      and fire.intMult == nil,
    "B3-20: fire spPerInt 0.12 [0.00, 0.18], no intMult")
  check(frost.spPerInt == nil and frost.intMult == nil,
    "B3-20: frost has no spPerInt or intMult")

  -- Arcane L60, sp=400, crit=15, hit=17, dInt=59.5:
  --   dIntSp = 59.5 * 1.10 = 65.45
  --   dSP    = 65.45 * 0.36 = 23.562 -> hitDmg: 820 -> 820 + 23.562*0.85 = 840.0277
  --   uncalibrated dIntCrit = 65.45 / 59.5 = 1.10% -> critFactor: 1.15 -> 1.1610
  local totUncal = tot60({ spellPower = 400, crit = 15, hit = 17 })
  local scArc = C.prepareScorer(mageSpec("arcane"), totUncal)
  local evArc = scArc.evaluateDelta({ Intellect = 59.5 })
  local spRatio = (820 + 59.5 * 1.10 * 0.36 * 0.85) / 820
  local critRatioUncal = 1.1610 / 1.15
  check(near(evArc.margin, spRatio * critRatioUncal - 1, 1e-6),
    "B3-20: arcane uncalibrated +59.5 Int applies intMult=1.10 to both SP and Int->Crit (got "
      .. tostring(evArc.margin) .. ")")
  check(evArc.bandSource == "Arcane Blast SP/Int low" or evArc.bandSource == "Arcane Blast SP/Int high",
    "B3-20: arcane Intellect emits Arcane Blast SP/Int band (got " .. tostring(evArc.bandSource) .. ")")
  -- Verify band bounds match spPerIntLow=0.24 and spPerIntHigh=0.48
  local spRatioLow  = (820 + 59.5 * 1.10 * 0.24 * 0.85) / 820
  local spRatioHigh = (820 + 59.5 * 1.10 * 0.48 * 0.85) / 820
  check(near(evArc.minMargin, spRatioLow * critRatioUncal - 1, 1e-6),
    "B3-20: arcane minMargin uses spPerIntLow=0.24 (got " .. tostring(evArc.minMargin) .. ")")
  check(near(evArc.maxMargin, spRatioHigh * critRatioUncal - 1, 1e-6),
    "B3-20: arcane maxMargin uses spPerIntHigh=0.48 (got " .. tostring(evArc.maxMargin) .. ")")

  -- CRITICAL: With TruthLayer's measured intCritSlope, intMult MUST NOT double-apply to dIntCrit!
  -- intCritSlope = 0.02 (% crit per Int, already includes Arcane Mind in client measurement):
  --   dIntCrit = 59.5 * 0.02 = 1.19% (NOT 1.19% * 1.10!)
  --   dIntSp   = 59.5 * 1.10 * 0.36 = 23.562 (SP still uses intMult!)
  local slope = 0.02
  local totCal = tot60({ spellPower = 400, crit = 15, hit = 17, intCritSlope = slope })
  local scCal = C.prepareScorer(mageSpec("arcane"), totCal)
  local evCal = scCal.evaluateDelta({ Intellect = 59.5 })
  local critRatioCal = (1 + (15 + 59.5 * slope) / 100) / 1.15
  check(near(evCal.margin, spRatio * critRatioCal - 1, 1e-6),
    "B3-20: intCritSlope path does NOT double-apply intMult=1.10 (got " .. tostring(evCal.margin) .. ")")

  -- Calibrated truth.spPerInt pass-through (overrides profile default, ignores <= 0 / secret).
  local totTruth = tot60({ spellPower = 400, crit = 15, hit = 17, truth = { spPerInt = 0.48 } })
  local jTruth = C.judge({ Intellect = 59.5 }, {}, mageSpec("arcane"), totTruth)
  check(near(jTruth.margin, spRatioHigh * critRatioUncal - 1, 1e-6),
    "B3-20: totals.truth.spPerInt = 0.48 passes through (got " .. tostring(jTruth.margin) .. ")")

  -- Secret truth.spPerInt ignored (falls back to profile default 0.36).
  _G.issecretvalue = function(v) return v == 0.99 end
  local totSecret = tot60({ spellPower = 400, crit = 15, hit = 17, truth = { spPerInt = 0.99 } })
  local jSecret = C.judge({ Intellect = 59.5 }, {}, mageSpec("arcane"), totSecret)
  _G.issecretvalue = nil
  check(near(jSecret.margin, spRatio * critRatioUncal - 1, 1e-6),
    "B3-20: secret totals.truth.spPerInt ignored, falls back to 0.36")

  -- Fire spPerIntLow = 0.00 must be honored (falsy/zero check uses ~= nil).
  local scFire = C.prepareScorer(mageSpec("fire"), totUncal)
  local evFire = scFire.evaluateDelta({ Intellect = 59.5 })
  local fireCritRatio = (1 + 0.16 * 1.10) / (1 + 0.15 * 1.10)
  check(near(evFire.minMargin, fireCritRatio - 1, 1e-6),
    "B3-20: fire spPerIntLow=0.00 yields pure crit margin (got " .. tostring(evFire.minMargin) .. ")")
  local fireSpRatio = (1080 + 59.5 * 0.12) / 1080
  check(near(evFire.margin, fireSpRatio * fireCritRatio - 1, 1e-6),
    "B3-20: fire nominal spPerInt=0.12 adds SP from Int (got " .. tostring(evFire.margin) .. ")")
  check(evFire.maxSource == "Arcane Blast SP/Int high" and evFire.minSource == "Arcane Blast SP/Int low",
    "B3-20: fire Intellect emits Arcane Blast SP/Int low/high band")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- 4. C1-5: Mage Precision (spell 29438) consumer & D-5 hitIncludesPrecision guard
-- ═══════════════════════════════════════════════════════════════════════════
do
  -- Raid miss is 17%. With sheet hit=11%:
  --   rank 0 / nil -> effective hit = 11%, +10 Hit (+1%) adds 1/94.
  --   rank 3       -> effective hit = 11% + 6% = 17% (CAPPED), +10 Hit (+1%) adds 0!
  --   rank 2       -> effective hit = 11% + 4% = 15%, +10 Hit (+1%) adds 1/98.
  --   rank 5       -> clamped to 3 -> 17% (CAPPED), +10 Hit adds 0!
  --   rank -2      -> clamped to 0 -> 11%, +10 Hit adds 1/94.
  --   rank 2.9     -> floored to 2 -> 15%, +10 Hit adds 1/98.
  local tot11 = tot60({ hit = 11 })
  local jNil = C.judge({ Hit = 10 }, {}, mageSpec("frost", { magePrecisionRank = nil }), tot11)
  local jR0  = C.judge({ Hit = 10 }, {}, mageSpec("frost", { magePrecisionRank = 0 }), tot11)
  local jR2  = C.judge({ Hit = 10 }, {}, mageSpec("frost", { magePrecisionRank = 2 }), tot11)
  local jR3  = C.judge({ Hit = 10 }, {}, mageSpec("frost", { magePrecisionRank = 3 }), tot11)
  local jR5  = C.judge({ Hit = 10 }, {}, mageSpec("frost", { magePrecisionRank = 5 }), tot11)
  local jNeg = C.judge({ Hit = 10 }, {}, mageSpec("frost", { magePrecisionRank = -2 }), tot11)
  local jFlt = C.judge({ Hit = 10 }, {}, mageSpec("frost", { magePrecisionRank = 2.9 }), tot11)

  check(near(jNil.margin, 1 / 94, 1e-6) and near(jR0.margin, 1 / 94, 1e-6),
    "C1-5: Precision nil/0 adds 0% hit offset")
  check(near(jR2.margin, 1 / 98, 1e-6),
    "C1-5: Precision rank 2 adds +4% hit offset (got " .. tostring(jR2.margin) .. ")")
  check(near(jR3.margin, 0, 1e-9),
    "C1-5: Precision rank 3 adds +6% hit offset -> 17% cap (got " .. tostring(jR3.margin) .. ")")
  check(near(jR5.margin, 0, 1e-9), "C1-5: Precision rank > 3 clamps to 3")
  check(near(jNeg.margin, 1 / 94, 1e-6), "C1-5: Precision rank < 0 clamps to 0")
  check(near(jFlt.margin, 1 / 98, 1e-6), "C1-5: Precision rank floors to integer")
  check(tot11.caster.hit == 11, "C1-5: sheet cs.hit is never mutated or subtracted")

  -- D-5 guard: when cs.hitIncludesPrecision == true, offset stays 0 even at rank 3.
  local totIncl = tot60({ hit = 11, hitIncludesPrecision = true })
  local jIncl = C.judge({ Hit = 10 }, {}, mageSpec("frost", { magePrecisionRank = 3 }), totIncl)
  check(near(jIncl.margin, 1 / 94, 1e-6),
    "C1-5 (D-5): hitIncludesPrecision=true prevents double-counting Precision")

  -- Non-Mage profile ignores magePrecisionRank.
  local jLock = C.judge({ Hit = 10 }, {},
    { class = "WARLOCK", weightsKey = "affliction", context = "raid", level = 60, magePrecisionRank = 3 },
    tot11)
  check(near(jLock.margin, 1 / 94, 1e-6),
    "C1-5: non-Mage spec ignores magePrecisionRank")

  -- PlayerTraits registry has spellID 29438 wired for MAGE.magePrecisionRank.
  local found = false
  for _, def in ipairs(PT.TRAIT_DEFS.MAGE or {}) do
    if def.field == "magePrecisionRank" and def.maxRank == 3
      and def.spellIDs and def.spellIDs[1] == 29438 then
      found = true
    end
  end
  check(found, "C1-5: PlayerTraits.TRAIT_DEFS.MAGE registers magePrecisionRank (29438, max 3)")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- 5. C1-11: Mage fail-closed sustain assertion (Spirit & MP5)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local hasSpirit, hasMP5 = false, false
  for _, w in ipairs(C.UNMEASURED_ORDER) do
    if w == "Spirit" then hasSpirit = true end
    if w == "MP5" then hasMP5 = true end
  end
  check(hasSpirit and hasMP5, "C1-11: Spirit and MP5 remain in Caster.UNMEASURED_ORDER")
  check(C.UNMEASURED.Spirit == true and C.UNMEASURED.MP5 == true,
    "C1-11: Spirit and MP5 remain in Caster.UNMEASURED")

  local tot = tot60({ spellPower = 400, crit = 15, hit = 10 })
  for _, key in ipairs({ "arcane", "fire", "frost" }) do
    local spec = mageSpec(key, { _traitsSnapshot = true })
    local prof = C.SPEC_PROFILES.MAGE[key]
    check(C.wordClass("Spirit", prof) == "refused" and C.wordClass("MP5", prof) == "refused",
      "C1-11: " .. key .. " refuses Spirit/MP5 without unmeasured mode")
    check(C.wordClass("Spirit", prof, { unmeasured = true }) == "unmeasured"
        and C.wordClass("MP5", prof, { unmeasured = true }) == "unmeasured",
      "C1-11: " .. key .. " marks Spirit/MP5 unmeasured under authority mode")

    -- 4-arg Caster.judge refuses Spirit and MP5.
    local jSpi, _, cSpi = C.judge({ Spirit = 20 }, {}, spec, tot)
    check(jSpi == nil and cSpi == "moves_unpriced",
      "C1-11: " .. key .. " 4-arg judge refuses Spirit as moves_unpriced")
    local jMP5, _, cMP5 = C.judge({ MP5 = 10 }, {}, spec, tot)
    check(jMP5 == nil and cMP5 == "moves_unpriced",
      "C1-11: " .. key .. " 4-arg judge refuses MP5 as moves_unpriced")

    -- CasterAuthority names Spirit and MP5 as unmeasured and gives 0% margin.
    local tok, clause, det = CA.decide({ Spirit = 20, MP5 = 10 }, {}, spec, tot, "Shoulder")
    check(tok == "NOT_UPGRADE" and type(det) == "table" and type(det.casterAuthority) == "table",
      "C1-11: " .. key .. " CasterAuthority answers Spirit+MP5 pair with NOT_UPGRADE")
    check(near(det.casterAuthority.margin, 0, 1e-12),
      "C1-11: " .. key .. " CasterAuthority gives 0% margin for Spirit+MP5")
    check(clause:find("(Spirit, MP5 not measured for casters)", 1, true) ~= nil,
      "C1-11: " .. key .. " CasterAuthority names Spirit, MP5 in tail (got " .. tostring(clause) .. ")")
  end
end

print(string.format("caster_mage_depth_spec: %d check(s), %d failed — %s",
  checks, failed, failed == 0 and "ok" or "FAIL"))
os.exit(failed == 0 and 0 or 1)
