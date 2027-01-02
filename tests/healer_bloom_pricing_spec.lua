-- healer_bloom_pricing_spec.lua — Bloom pricing for DRUID resto in Healer v2
-- (MightiePack/Modules/Models/Healer.lua), owner rulings Dec 22, 2026.
--
-- Facts behind the rulings (measured live on the owner's L25 resto druid):
--   * Bloom 1/1: when Rejuvenation or Regrowth expires by duration, the
--     target is healed for 100% of the druid's Spirit (50% if dispelled —
--     the dispel case is NOT priced).
--   * Combat log proof: Bloom healed 92 at Spirit 92 — exactly 100%.
--   * Reflection 0/3 on that build: its measured casting Spirit slope is a
--     real 0.0000, so the regen leg honestly prices Spirit at 0 there.
--
-- Rulings pinned here:
--   A. Bloom is an EVENT heal: scaled by fight length (fightLen / 12.0),
--      at 1.0 x Spirit per expiration, added to the fight's total healing.
--      NOT per cast and NOT through spPerSpirit.
--   B. Fight-length-scaled cadence (C1-10): leveling 12s -> 1.0x (40 for +40
--      Spirit), dungeon 30s -> 2.5x (100), raid 300s -> 25.0x (1000), plus
--      the Bloom expiration rate perturbation band (+/-50%).
--   C. Bloom needs no measured regen slope: a DRUID resto Spirit pair with
--      an unmeasured slope is judged on the Bloom leg (regen leg 0), never
--      refused as spirit_slope_unmeasured; under the authority's unmeasured
--      mode Spirit is not zeroed and not named as ignored for the druid.
--   D. No other healer profile prices Bloom: their Spirit behaviour is
--      byte-for-byte the pre-Bloom behaviour (slope 0 => margin 0 for
--      paladin/shaman/disc; unmeasured slope => refusal for all four).
--   E. A non-Spirit druid pair is unmoved BY BLOOM: its healing delta is
--      identical whatever the equipped Spirit total is (Bloom lands on
--      both sides of the pair equally).
--   F. prepareScorer parity: the scorer prices the same Bloom leg
--      (scoreDelta numerator exactly dSpirit), Spirit is in pricedWords
--      for the druid without a slope, and spiritUnmeasured stays false.
--
-- Run from the repo root:  lua5.1 tests/healer_bloom_pricing_spec.lua

local here = (arg and arg[0] or "tests/healer_bloom_pricing_spec.lua"):match("^(.*)[/\\][^/\\]*$") or "."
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
local function near(a, b, eps)
  return type(a) == "number" and type(b) == "number" and math.abs(a - b) <= (eps or 1e-9)
end

_G.UnitLevel = function() return 60 end
assert(loadfile(TOUCH .. "Constants.lua"))()
assert(loadfile(TOUCH .. "Weights.lua"))()
assert(loadfile(TOUCH .. "ChestAdvisor/StatOrders.lua"))()
local V = assert(loadfile(TOUCH .. "ChestAdvisor/Verdict.lua"))()
_G.Verdict = V
local A = assert(loadfile(TOUCH .. "ChestAdvisor/Arbitration.lua"))()
_G.Arbitration = A

local pkg = {}
assert(loadfile(root .. "/MightiePack/Modules/Models/Physical.lua"))("MightiePack", pkg)
assert(loadfile(root .. "/MightiePack/Modules/Models/Tank.lua"))("MightiePack", pkg)
assert(loadfile(root .. "/MightiePack/Modules/Models/Caster.lua"))("MightiePack", pkg)
local H = assert(loadfile(root .. "/MightiePack/Modules/Models/Healer.lua"))("MightiePack", pkg)
check(type(H) == "table" and pkg.Models.Healer == H, "setup: Healer v2 loads")

-- Totals in the arbitration shape (pool-style + stats table carrying the
-- equipped Spirit total of 240, the same fixture shape as
-- healer_v2_arbitration_spec). `slope == nil` leaves the slope unmeasured.
local function makeTotals(slope)
  local t = {
    level = 60,
    pool = 6200,
    bonusHealing = 450,
    bonusDamage = 0,
    crit = 14.0,
    haste = 0,
    regenCasting = 35,
    stats = {
      Strength = 50, Agility = 50, Stamina = 280,
      Intellect = 340, Spirit = 240, Armor = 1200,
    },
  }
  if slope ~= nil then t.spiritSlope = slope end
  return t
end

local DRUID_RAID = { class = "DRUID", weightsKey = "resto", context = "raid",    level = 60 }
local DRUID_DUNG = { class = "DRUID", weightsKey = "resto", context = "dungeon", level = 60 }
local DRUID_LVL  = { class = "DRUID", weightsKey = "resto", context = "leveling", level = 60 }

-- ═══════════════════════════════════════════════════════════════════════════════
-- A/B. SPIRIT-ONLY DRUID PAIR, MEASURED SLOPE 0: margin is exactly the Bloom
-- amount, both directions, and the numerator is dSpirit in every context.
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local tot0 = makeTotals(0)
  local up = H.judge({ Spirit = 40 }, {}, DRUID_RAID, tot0)
  local dn = H.judge({}, { Spirit = 40 }, DRUID_RAID, tot0)
  check(type(up) == "table" and type(dn) == "table",
    "A. druid Spirit pair at slope 0 is judged, not refused")
  if type(up) == "table" and type(dn) == "table" then
    check(up.margin > 0 and dn.margin < 0,
      "A. +Spirit margin positive, -Spirit margin negative (up=" .. tostring(up.margin)
        .. ", dn=" .. tostring(dn.margin) .. ")")
    check(near(up.margin, -dn.margin, 1e-12),
      "A. margins are exactly antisymmetric (Bloom is a flat per-fight amount)")
    -- The denominator is the equipped fight total INCLUDING its own Bloom
    -- (240 Spirit * 25.0 expirations in 300s raid = 6000): margin = 1000 / baseM.
    local scorer = H.prepareScorer(DRUID_RAID, tot0, nil)
    check(type(scorer) == "table", "A. prepareScorer succeeds for druid raid totals")
    if type(scorer) == "table" then
      local wantRaid = 40 * (300 / 12)
      check(near(up.margin, wantRaid / scorer.baseM, 1e-12),
        "A. margin == dSpirit * (300/12) / baseM with baseM carrying the equipped Bloom (margin="
          .. tostring(up.margin) .. ", baseM=" .. tostring(scorer.baseM) .. ")")
      check(near(scorer.scoreDelta({ Spirit = 40 }) - scorer.baseM, wantRaid, 1e-9),
        "A/F. scorer numerator for +40 Spirit in raid (300s) is 1000 (25.0 expirations)")
      check(near(scorer.scoreDelta({ Spirit = -40 }) - scorer.baseM, -wantRaid, 1e-9),
        "A/F. scorer numerator for -40 Spirit in raid (300s) is -1000")
      local ev = scorer.evaluateDelta({ Spirit = 40 })
      check(type(ev) == "table" and ev.band > 0
          and (ev.bandSource == "Bloom expiration rate low" or ev.bandSource == "Bloom expiration rate high"),
        "A/C1-10. Bloom expiration rate perturbation band engaged (band="
          .. tostring(ev and ev.band) .. ", src=" .. tostring(ev and ev.bandSource) .. ")")
    end
  end

  -- B. Fight-length-scaled cadence (C1-10): leveling 12s = 40, dungeon 30s = 100, raid 300s = 1000.
  local expectedByCtx = { dungeon = 100, leveling = 40 }
  for _, spec in ipairs({ DRUID_DUNG, DRUID_LVL }) do
    local want = expectedByCtx[spec.context]
    local scorer = H.prepareScorer(spec, tot0, nil)
    check(type(scorer) == "table", "B. prepareScorer succeeds for druid " .. spec.context)
    if type(scorer) == "table" then
      check(near(scorer.scoreDelta({ Spirit = 40 }) - scorer.baseM, want, 1e-9),
        "B. " .. spec.context .. ": +40 Spirit numerator is exactly " .. want .. " (C1-10 scaled Bloom)")
    end
    local j = H.judge({ Spirit = 40 }, {}, spec, tot0)
    check(type(j) == "table" and j.margin > 0
        and (j.bandSource == "Bloom expiration rate low" or j.bandSource == "Bloom expiration rate high"),
      "B. " .. spec.context .. ": +40 Spirit judged positive with Bloom expiration band (src="
        .. tostring(j and j.bandSource) .. ")")
  end
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- C. UNMEASURED SLOPE: druid judged on Bloom alone (same margin as slope 0);
-- under the authority's unmeasured mode Spirit is preserved, not ignored.
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local totNil = makeTotals(nil)
  local jNil = H.judge({ Spirit = 40 }, {}, DRUID_RAID, totNil)
  local jZero = H.judge({ Spirit = 40 }, {}, DRUID_RAID, makeTotals(0))
  check(type(jNil) == "table",
    "C. druid Spirit pair with UNMEASURED slope is judged, not refused spirit_slope_unmeasured")
  if type(jNil) == "table" and type(jZero) == "table" then
    check(near(jNil.margin, jZero.margin, 1e-12),
      "C. unmeasured-slope margin equals the slope-0 margin (Bloom leg only, regen leg 0)")
  end

  local ju = H.judge({ Spirit = 40 }, {}, DRUID_RAID, totNil, { unmeasured = true })
  check(type(ju) == "table" and type(ju.ignored) == "table",
    "C. authority-mode druid Spirit pair is judged")
  if type(ju) == "table" and type(ju.ignored) == "table" then
    local namesSpirit = false
    for _, w in ipairs(ju.ignored) do if w == "Spirit" then namesSpirit = true end end
    check(not namesSpirit,
      "C. authority mode does NOT name Spirit as ignored for the druid (it was priced via Bloom)")
    check(near(ju.margin, jZero.margin, 1e-12),
      "C. authority-mode margin matches the plain-call margin (dSpirit preserved, not zeroed)")
  end

  -- With a measured slope BOTH legs price: the margin must exceed Bloom-only.
  local jSlope = H.judge({ Spirit = 40 }, {}, DRUID_RAID, makeTotals(0.0375))
  check(type(jSlope) == "table" and type(jZero) == "table" and jSlope.margin > jZero.margin,
    "C. measured slope adds the regen leg on top of Bloom (slope=" .. tostring(jSlope and jSlope.margin)
      .. " > bloom-only=" .. tostring(jZero and jZero.margin) .. ")")

  -- Scorer flags for the unmeasured-slope druid.
  local scorer = H.prepareScorer(DRUID_RAID, totNil, nil)
  check(type(scorer) == "table", "F. prepareScorer succeeds with unmeasured slope")
  if type(scorer) == "table" then
    check(scorer.pricedWords.Spirit == true,
      "F. pricedWords.Spirit == true for resto druid without a slope (Bloom prices it)")
    check(scorer.spiritUnmeasured == false,
      "F. spiritUnmeasured == false for resto druid (Spirit carries a price)")
    local m, _, cause = scorer.scoreDelta({ Spirit = 40 })
    check(type(m) == "number" and near(m - scorer.baseM, 40 * (300 / 12), 1e-9),
      "F. scorer judges the unmeasured-slope Spirit delta on scaled Bloom (cause=" .. tostring(cause) .. ")")
  end
  local scorerU = H.prepareScorer(DRUID_RAID, totNil, { unmeasured = true })
  check(type(scorerU) == "table" and scorerU.spiritUnmeasured == false,
    "F. authority-mode scorer also keeps spiritUnmeasured == false for the druid")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- D. NO OTHER PROFILE PRICES BLOOM.
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local others = {
    { "PALADIN", "holy" }, { "SHAMAN", "resto" },
    { "PRIEST", "holy" }, { "PRIEST", "disc" },
  }
  for _, s in ipairs(others) do
    local spec = { class = s[1], weightsKey = s[2], context = "raid", level = 60 }
    -- Unmeasured slope: paladin/shaman/disc still refuse, exactly as before
    -- Bloom. PRIEST.holy now prices spPerSpirit throughput per PRI-01.
    local r, _, cause = H.judge({ Spirit = 40 }, {}, spec, makeTotals(nil))
    if s[1] == "PRIEST" and s[2] == "holy" then
      check(type(r) == "table" and r.margin > 0,
        "D. PRIEST.holy Spirit with no measured slope prices throughput via spPerSpirit (PRI-01)")
    else
      check(r == nil and cause == "spirit_slope_unmeasured",
        "D. " .. s[1] .. "." .. s[2] .. " Spirit with no measured slope still refuses (got "
          .. tostring(cause) .. ")")
    end
    -- Slope 0: paladin/shaman/disc gain nothing from Spirit (margin exactly
    -- 0). Holy priest is excluded from this leg: its margin comes from
    -- Spiritual Guidance (spPerSpirit), a separate pre-existing conversion.
    if not (s[1] == "PRIEST" and s[2] == "holy") then
      local r0 = H.judge({ Spirit = 40 }, {}, spec, makeTotals(0))
      check(type(r0) == "table" and near(r0.margin, 0, 1e-12),
        "D. " .. s[1] .. "." .. s[2] .. " +40 Spirit at slope 0 has margin 0 (no Bloom priced)")
    end
  end
  -- And the profile sheet itself: only DRUID resto carries the field.
  check(H.SPEC_PROFILES.DRUID.resto.bloomPerSpirit == 1.0,
    "D. DRUID.resto.bloomPerSpirit == 1.0 (100% of Spirit, tooltip + combat log)")
  check(H.SPEC_PROFILES.PALADIN.holy.bloomPerSpirit == nil
    and H.SPEC_PROFILES.SHAMAN.resto.bloomPerSpirit == nil
    and H.SPEC_PROFILES.PRIEST.holy.bloomPerSpirit == nil
    and H.SPEC_PROFILES.PRIEST.disc.bloomPerSpirit == nil,
    "D. no other profile carries bloomPerSpirit")
  check(H.SPEC_PROFILES.DRUID.resto.spPerSpirit == 0,
    "D. DRUID.resto.spPerSpirit stays 0 (Bloom does not ride the per-cast knob)")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- E. NON-SPIRIT DRUID PAIR: Bloom contributes nothing to the pair's delta.
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local totA = makeTotals(0)                    -- equipped Spirit 240
  local totB = makeTotals(0); totB.stats.Spirit = 500
  local scA = H.prepareScorer(DRUID_RAID, totA, nil)
  local scB = H.prepareScorer(DRUID_RAID, totB, nil)
  check(type(scA) == "table" and type(scB) == "table", "E. scorers build for both Spirit totals")
  if type(scA) == "table" and type(scB) == "table" then
    check(near(scB.baseM - scA.baseM, 260 * (300 / 12), 1e-9),
      "E. baseline itself carries its own scaled Bloom (baseM rises by Spirit diff * 25.0 in raid)")
    local dA = scA.scoreDelta({ Healing = 40 }) - scA.baseM
    local dB = scB.scoreDelta({ Healing = 40 }) - scB.baseM
    check(near(dA, dB, 1e-9),
      "E. +40 Healing delta is identical at equipped Spirit 240 and 500 (Bloom cancels across the pair)")
  end
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- G. PRI-01 TOOLTIP HONESTY: Holy Priest discloses unmeasured Spirit regen leg
-- while keeping spPerSpirit throughput priced; Druid Resto stays untouched.
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local HA = assert(loadfile(root .. "/MightiePack/Modules/Models/HealerAuthority.lua"))("MightiePack", pkg)
  local HOLY_RAID = { class = "PRIEST", weightsKey = "holy", context = "raid", level = 60, role = "spell", clientRole = "HEALER" }
  local DRUID_AUTH = { class = "DRUID", weightsKey = "resto", context = "raid", level = 60, role = "spell", clientRole = "HEALER" }
  local totNil = makeTotals(nil)
  local totSlope = makeTotals(0.0375)

  -- 1. Holy Priest without measured slope: throughput priced, regen disclosed.
  local jH = H.judge({ Spirit = 40 }, {}, HOLY_RAID, totNil, { unmeasured = true })
  check(type(jH) == "table" and jH.margin > 0,
    "G1. Holy Priest without slope still prices throughput (margin > 0)")
  check(type(jH) == "table" and jH.spiritRegenUnmeasured == true,
    "G1. Holy Priest without slope sets j.spiritRegenUnmeasured == true")
  local _, clauseH, detH = HA.decide({ Spirit = 40 }, {}, HOLY_RAID, totNil, "Shoulder")
  local aH = type(detH) == "table" and detH.healerAuthority or nil
  check(type(clauseH) == "string" and clauseH:find("(Spirit regen not measured for healers)", 1, true) ~= nil,
    "G1. Holy Priest without slope emits '(Spirit regen not measured for healers)' in clause (got "
      .. tostring(clauseH) .. ")")
  check(type(aH) == "table" and aH.ignoredNote == "Spirit regen not measured for healers"
    and #aH.ignored == 0 and aH.spiritRegenUnmeasured == true,
    "G1. Holy Priest without slope sets ignoredNote, keeps ignored empty, and marks spiritRegenUnmeasured")

  -- 2. Holy Priest WITH measured slope: no regen disclosure.
  local jHS = H.judge({ Spirit = 40 }, {}, HOLY_RAID, totSlope, { unmeasured = true })
  check(type(jHS) == "table" and jHS.spiritRegenUnmeasured == nil,
    "G2. Holy Priest with measured slope has spiritRegenUnmeasured == nil")
  local _, clauseHS, detHS = HA.decide({ Spirit = 40 }, {}, HOLY_RAID, totSlope, "Shoulder")
  local aHS = type(detHS) == "table" and detHS.healerAuthority or nil
  check(type(clauseHS) == "string" and clauseHS:find("Spirit regen", 1, true) == nil,
    "G2. Holy Priest with measured slope emits no 'Spirit regen' in clause")
  check(type(aHS) == "table" and aHS.ignoredNote == nil and aHS.spiritRegenUnmeasured == nil,
    "G2. Holy Priest with measured slope has nil ignoredNote and nil spiritRegenUnmeasured")

  -- 3. Holy Priest on a non-Spirit pair: no regen disclosure.
  local jHN = H.judge({ Healing = 40 }, {}, HOLY_RAID, totNil, { unmeasured = true })
  check(type(jHN) == "table" and jHN.spiritRegenUnmeasured == nil,
    "G3. Holy Priest on non-Spirit pair has spiritRegenUnmeasured == nil")
  local _, clauseHN, detHN = HA.decide({ Healing = 40 }, {}, HOLY_RAID, totNil, "Shoulder")
  local aHN = type(detHN) == "table" and detHN.healerAuthority or nil
  check(type(clauseHN) == "string" and clauseHN:find("Spirit regen", 1, true) == nil,
    "G3. Holy Priest on non-Spirit pair emits no 'Spirit regen' in clause")
  check(type(aHN) == "table" and aHN.ignoredNote == nil and aHN.spiritRegenUnmeasured == nil,
    "G3. Holy Priest on non-Spirit pair has nil ignoredNote and nil spiritRegenUnmeasured")

  -- 4. Druid Resto without measured slope: Bloom prices throughput, regen leg disclosed.
  local jD = H.judge({ Spirit = 40 }, {}, DRUID_AUTH, totNil, { unmeasured = true })
  check(type(jD) == "table" and jD.spiritRegenUnmeasured == true,
    "G4. Druid Resto without slope sets spiritRegenUnmeasured == true")
  local _, clauseD, detD = HA.decide({ Spirit = 40 }, {}, DRUID_AUTH, totNil, "Shoulder")
  local aD = type(detD) == "table" and detD.healerAuthority or nil
  check(type(clauseD) == "string" and clauseD:find("Spirit regen", 1, true) ~= nil,
    "G4. Druid Resto without slope emits 'Spirit regen' in clause")
  check(type(aD) == "table" and aD.spiritRegenUnmeasured == true,
    "G4. Druid Resto without slope sets detail.spiritRegenUnmeasured == true")

  -- 5. prepareScorer for Holy Priest without slope.
  local scH = H.prepareScorer(HOLY_RAID, totNil, { unmeasured = true })
  check(type(scH) == "table" and scH.spiritUnmeasured == false and scH.spiritRegenUnmeasured == true,
    "G5. Holy Priest prepareScorer without slope keeps spiritUnmeasured == false and sets spiritRegenUnmeasured == true")
  local scHS = H.prepareScorer(HOLY_RAID, totSlope, { unmeasured = true })
  check(type(scHS) == "table" and scHS.spiritUnmeasured == false and scHS.spiritRegenUnmeasured == false,
    "G5. Holy Priest prepareScorer with slope keeps spiritRegenUnmeasured == false")
  local scD = H.prepareScorer(DRUID_RAID, totNil, { unmeasured = true })
  check(type(scD) == "table" and scD.spiritUnmeasured == false and scD.spiritRegenUnmeasured == true,
    "G5. Druid Resto prepareScorer without slope keeps spiritUnmeasured == false and sets spiritRegenUnmeasured == true")
end

if failed == 0 then
  print(string.format("healer_bloom_pricing_spec: %d check(s), 0 failed", checks))
  print("healer_bloom_pricing_spec: ok")
else
  print(string.format("healer_bloom_pricing_spec: %d of %d check(s) failed", failed, checks))
  os.exit(1)
end
