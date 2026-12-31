-- healer_batch3_depth_spec.lua — Batch 3 PR 4 (`feat/batch3-healer-depth`)
-- Tests B3-09 (Divine Aegis), B3-26 (Water Shield D-10), B3-28 (Tidal Focus),
-- B3-31 / C1-10 (Resto Druid HoT crit 150%, Haste-inert HoTs, scaled Bloom),
-- and C1-13 (Holy Paladin cast-mix perturbation, 2.5s nominal retained).
--
-- Run from the repo root:  lua5.1 tests/healer_batch3_depth_spec.lua

local here = (arg and arg[0] or "tests/healer_batch3_depth_spec.lua"):match("^(.*)[/\\][^/\\]*$") or "."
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
_G.Verdict = assert(loadfile(TOUCH .. "ChestAdvisor/Verdict.lua"))()
_G.Arbitration = assert(loadfile(TOUCH .. "ChestAdvisor/Arbitration.lua"))()

local pkg = {}
local H = assert(loadfile(root .. "/MightiePack/Modules/Models/Healer.lua"))("MightiePack", pkg)
check(type(H) == "table", "setup: Healer.lua loads")

local function baseTotals(over)
  local t = {
    level = 60,
    pool = 6200,
    bonusHealing = 450,
    crit = 14.0,
    haste = 0,
    regenCasting = 35,
    stats = { Intellect = 340, Spirit = 240 },
  }
  if type(over) == "table" then
    for k, v in pairs(over) do t[k] = v end
  end
  return t
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- 1. B3-09 — Divine Aegis (Disc Priest, D-7)
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local disc = H.SPEC_PROFILES.PRIEST.disc
  check(disc.aegisPct == 0.15, "B3-09: PRIEST.disc.aegisPct == 0.15 (3/3 template)")
  check(disc.critMult == 1.50 and H.PERTURB.critMultHigh == 1.65,
    "B3-09: critMult (1.50) and critMultHigh (1.65) kept clean")

  local tot = baseTotals({ level = 60, pool = 6200, bonusHealing = 450, crit = 20.0 })
  local scDefault = H.prepareScorer({ class = "PRIEST", weightsKey = "disc", context = "leveling", level = 60 }, tot)
  local scR3 = H.prepareScorer({ class = "PRIEST", weightsKey = "disc", context = "leveling", level = 60, divineAegisRank = 3 }, tot)
  local scR1 = H.prepareScorer({ class = "PRIEST", weightsKey = "disc", context = "leveling", level = 60, divineAegisRank = 1 }, tot)
  local scR0 = H.prepareScorer({ class = "PRIEST", weightsKey = "disc", context = "leveling", level = 60, divineAegisRank = 0 }, tot)
  local scR9 = H.prepareScorer({ class = "PRIEST", weightsKey = "disc", context = "leveling", level = 60, divineAegisRank = 9 }, tot)
  local scNeg = H.prepareScorer({ class = "PRIEST", weightsKey = "disc", context = "leveling", level = 60, divineAegisRank = -2 }, tot)

  check(near(scDefault.baseM, scR3.baseM, 1e-9), "B3-09: default nil rank matches divineAegisRank = 3")
  check(near(scR9.baseM, scR3.baseM, 1e-9), "B3-09: rank clamped at upper bound 3")
  check(near(scNeg.baseM, scR0.baseM, 1e-9), "B3-09: rank clamped at lower bound 0")
  check(scR3.baseM > scR1.baseM and scR1.baseM > scR0.baseM,
    "B3-09: output monotonic in divineAegisRank (0 < 1 < 3)")

  -- Exact uncapped math check at L60: perCast = 1400 + 450 * 0.857 = 1785.65
  -- aegisPerCrit = min(1785.65 * 1.5 * 0.15, 1200) = 401.77125
  -- effPerCast = perCast * 1.10 + 0.20 * 401.77125
  local perCast = 1400 + 450 * 0.857
  local casts = 12 / 2.5
  local wantR0 = perCast * (1 + 0.20 * 0.50) * casts
  local wantR3 = (perCast * (1 + 0.20 * 0.50) + 0.20 * math.min(perCast * 1.50 * 0.15, 1200)) * casts
  check(near(scR0.baseM, wantR0, 1e-6), "B3-09: rank 0 matches plain critFactor * casts")
  check(near(scR3.baseM, wantR3, 1e-6), "B3-09: rank 3 matches exact uncapped absorb formula")

  -- Cap check: huge bonusHealing forces perCast * 1.5 * 0.15 > level * 20
  local capTot = baseTotals({ level = 60, pool = 50000, bonusHealing = 9000, crit = 25.0 })
  local scCap0 = H.prepareScorer({ class = "PRIEST", weightsKey = "disc", context = "leveling", level = 60, divineAegisRank = 0 }, capTot)
  local scCap3 = H.prepareScorer({ class = "PRIEST", weightsKey = "disc", context = "leveling", level = 60, divineAegisRank = 3 }, capTot)
  local capPerCast = 1400 + 9000 * 0.857
  check(capPerCast * 1.50 * 0.15 > 1200, "B3-09 setup: raw Aegis exceeds level * 20 cap (1200)")
  check(near(scCap3.baseM - scCap0.baseM, 0.25 * 1200 * casts, 1e-6),
    "B3-09: absorb term is capped at level * 20 per crit")

  -- Other specs unaffected by aegisPct
  check(H.SPEC_PROFILES.PRIEST.holy.aegisPct == nil and H.SPEC_PROFILES.PALADIN.holy.aegisPct == nil,
    "B3-09: aegisPct lives only on PRIEST.disc")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- 2. B3-26 — Water Shield crit-refund (Resto Shaman, D-10)
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local sham = H.SPEC_PROFILES.SHAMAN.resto
  local pal  = H.SPEC_PROFILES.PALADIN.holy
  check(sham.wsManaPoolRefund == 0.02 and sham.critRefund == 0.0,
    "B3-26: SHAMAN.resto.wsManaPoolRefund == 0.02 and isolated from critRefund (0.0)")
  check(pal.wsManaPoolRefund == nil and pal.critRefund == 0.70,
    "B3-26: PALADIN.holy keeps critRefund == 0.70 and nil wsManaPoolRefund")
  check(H.PERTURB.wsLockoutSec == 4.0 and H.PERTURB.wsLockoutLow == 2.5 and H.PERTURB.wsLockoutHigh == 6.0,
    "B3-26: exported D-10 lockout band (4.0 / 2.5 / 6.0)")

  local hasWsStamp = false
  for _, name in ipairs(H.STAMP.declaredCells or {}) do
    if name:find("Water Shield", 1, true) then hasWsStamp = true end
  end
  check(hasWsStamp, "B3-26: Water Shield (D-10) recorded in H.STAMP.declaredCells")

  local tot60 = baseTotals({ level = 60, pool = 6200, crit = 20.0, regenCasting = 20 })
  local scWs1 = H.prepareScorer({ class = "SHAMAN", weightsKey = "resto", context = "raid", level = 60, waterShieldRank = 1, tidalFocusRank = 0 }, tot60)
  local scWs0 = H.prepareScorer({ class = "SHAMAN", weightsKey = "resto", context = "raid", level = 60, waterShieldRank = 0, tidalFocusRank = 0 }, tot60)
  local scWsNil = H.prepareScorer({ class = "SHAMAN", weightsKey = "resto", context = "raid", level = 60, tidalFocusRank = 0 }, tot60)
  check(near(scWsNil.baseM, scWs1.baseM, 1e-9), "B3-26: level 60 nil waterShieldRank defaults active")
  check(scWs1.baseM > scWs0.baseM, "B3-26: Water Shield raises mana-bound raid output")

  -- Exact math check for raid Water Shield mana regen
  local critRate = 0.20 / 2.5
  local wsProcs = critRate / (1.0 + critRate * 4.0)
  local wsMana = wsProcs * (6200 * 0.02)
  local wantBMana = 6200 + (20 + wsMana) * 300
  check(near(scWs1.baseMeta.cMana, wantBMana / 420, 1e-6),
    "B3-26: cMana matches exact Water Shield proc-rate formula")

  -- Level gating: below L20 is 0 even with nil (and per spec even with rank 1); L20 nil is active.
  local tot19 = baseTotals({ level = 19, pool = 1500, crit = 15.0, regenCasting = 5 })
  local sc19Nil = H.prepareScorer({ class = "SHAMAN", weightsKey = "resto", context = "raid", level = 19, tidalFocusRank = 0 }, tot19)
  local sc19R0  = H.prepareScorer({ class = "SHAMAN", weightsKey = "resto", context = "raid", level = 19, waterShieldRank = 0, tidalFocusRank = 0 }, tot19)
  local sc19R1  = H.prepareScorer({ class = "SHAMAN", weightsKey = "resto", context = "raid", level = 19, waterShieldRank = 1, tidalFocusRank = 0 }, tot19)
  check(near(sc19Nil.baseM, sc19R0.baseM, 1e-9), "B3-26: L19 nil waterShieldRank gated to 0")
  check(near(sc19R1.baseM, sc19R0.baseM, 1e-9), "B3-26: L19 explicit rank 1 also gated to 0 (< 20)")

  local tot20 = baseTotals({ level = 20, pool = 1500, crit = 15.0, regenCasting = 5 })
  local sc20Nil = H.prepareScorer({ class = "SHAMAN", weightsKey = "resto", context = "raid", level = 20, tidalFocusRank = 0 }, tot20)
  local sc20R0  = H.prepareScorer({ class = "SHAMAN", weightsKey = "resto", context = "raid", level = 20, waterShieldRank = 0, tidalFocusRank = 0 }, tot20)
  check(sc20Nil.baseM > sc20R0.baseM, "B3-26: L20 nil waterShieldRank activates Water Shield")

  -- Perturbation band emits D-10 lockout names on Shaman Crit/Int, NOT on Paladin
  local totWsBand = baseTotals({ level = 60, pool = 6200, crit = 21.9, regenCasting = 0 })
  local jSham = H.judge({ Crit = 14 }, {}, { class = "SHAMAN", weightsKey = "resto", context = "raid", level = 60 }, totWsBand)
  check(type(jSham) == "table" and jSham.bandSource ~= nil
      and (jSham.bandSource == "Water Shield lockout short (D-10)" or jSham.bandSource == "Water Shield lockout long (D-10)"),
    "B3-26: Shaman Crit raid band driven by D-10 Water Shield lockout (got " .. tostring(jSham and jSham.bandSource) .. ")")
  local jShamOff = H.judge({ Crit = 14 }, {}, { class = "SHAMAN", weightsKey = "resto", context = "raid", level = 60, waterShieldRank = 0 }, totWsBand)
  check(type(jShamOff) == "table" and tostring(jShamOff.bandSource):find("Water Shield", 1, true) == nil,
    "B3-26: waterShieldRank = 0 suppresses D-10 Water Shield perturbation")
  local jPal = H.judge({ Crit = 14 }, {}, { class = "PALADIN", weightsKey = "holy", context = "raid", level = 60 }, totWsBand)
  check(type(jPal) == "table" and tostring(jPal.bandSource):find("Water Shield", 1, true) == nil,
    "B3-26: Paladin never emits Water Shield perturbation")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- 3. B3-28 — Tidal Focus mana discount (Resto Shaman)
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local tot60 = baseTotals({ level = 60, pool = 6200, crit = 10.0, regenCasting = 20 })
  local sc0 = H.prepareScorer({ class = "SHAMAN", weightsKey = "resto", context = "raid", level = 60, tidalFocusRank = 0, waterShieldRank = 0 }, tot60)
  for r = 1, 5 do
    local scR = H.prepareScorer({ class = "SHAMAN", weightsKey = "resto", context = "raid", level = 60, tidalFocusRank = r, waterShieldRank = 0 }, tot60)
    local wantCost = 420 * (1.0 - 0.02 * r)
    check(near(scR.baseMeta.cMana, (6200 + 20 * 300) / wantCost, 1e-6),
      "B3-28: tidalFocusRank " .. r .. " discounts cost by " .. (r * 2) .. "%")
  end
  local scNil60 = H.prepareScorer({ class = "SHAMAN", weightsKey = "resto", context = "raid", level = 60, waterShieldRank = 0 }, tot60)
  local sc5 = H.prepareScorer({ class = "SHAMAN", weightsKey = "resto", context = "raid", level = 60, tidalFocusRank = 5, waterShieldRank = 0 }, tot60)
  check(near(scNil60.baseMeta.cMana, sc5.baseMeta.cMana, 1e-9), "B3-28: L60 nil falls back to rank 5 (10%)")

  -- Sub-15 fallback curve: 0 below L10, level-9 for 10..14, 5 at >= 15
  for _, row in ipairs({ { 9, 0 }, { 10, 1 }, { 12, 3 }, { 14, 5 }, { 15, 5 } }) do
    local lv, wantR = row[1], row[2]
    local t = baseTotals({ level = lv, pool = 1000, crit = 10.0, regenCasting = 2 })
    local scDef = H.prepareScorer({ class = "SHAMAN", weightsKey = "resto", context = "raid", level = lv, waterShieldRank = 0 }, t)
    local scExp = H.prepareScorer({ class = "SHAMAN", weightsKey = "resto", context = "raid", level = lv, waterShieldRank = 0, tidalFocusRank = wantR }, t)
    check(near(scDef.baseMeta.cMana, scExp.baseMeta.cMana, 1e-9),
      "B3-28: L" .. lv .. " fallback matches tidalFocusRank = " .. wantR)
  end
  check(sc5.baseM > sc0.baseM, "B3-28: Tidal Focus raises mana-bound output")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- 4. B3-31 & C1-10 — Resto Druid HoT crit 150%, Haste-inert HoTs, scaled Bloom
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local dr = H.SPEC_PROFILES.DRUID.resto
  check(dr.hotShare == 0.55 and dr.hotShareDelta == 0.15
      and dr.bloomPeriodSec == 12.0 and dr.bloomScaleDelta == 0.50
      and dr.bloomPerSpirit == 1.0 and dr.spPerSpirit == 0.0 and dr.critMult == 1.50,
    "B3-31/C1-10: DRUID.resto profile fields match spec")

  local totLvl = baseTotals({ level = 60, pool = 6200, bonusHealing = 450, crit = 14.0, haste = 0 })
  local totFast = baseTotals({ level = 60, pool = 6200, bonusHealing = 450, crit = 14.0, haste = 25 })
  local scSlow = H.prepareScorer({ class = "DRUID", weightsKey = "resto", context = "leveling", level = 60 }, totLvl)
  local scFast = H.prepareScorer({ class = "DRUID", weightsKey = "resto", context = "leveling", level = 60 }, totFast)
  -- Compare against non-HoT time-bound gain ratio: direct scales 1 + 0.25*0.9 = 1.225x;
  -- with hotShare = 0.55, blended casts scale 0.45*1.225 + 0.55*1.0 = 1.10125x!
  local bloomLvl = 240 * 1.0 * (12 / 12)
  local ratio = (scFast.baseM - bloomLvl) / (scSlow.baseM - bloomLvl)
  check(near(ratio, 0.45 * (1 + 0.25 * 0.90) + 0.55 * 1.0, 1e-6),
    "B3-31: HoT share (55%) is Haste-inert while direct share (45%) scales with Haste (ratio=" .. tostring(ratio) .. ")")

  -- Crit still uses 150% across both channels
  local jCrit = H.judge({ Crit = 14 }, {}, { class = "DRUID", weightsKey = "resto", context = "leveling", level = 60 }, totLvl)
  local jShamNoWs = H.judge({ Crit = 14 }, {}, { class = "SHAMAN", weightsKey = "resto", context = "leveling", level = 60, waterShieldRank = 0 }, totLvl)
  check(type(jCrit) == "table" and type(jShamNoWs) == "table"
      and jCrit.margin > 0.004 and jCrit.margin < jShamNoWs.margin,
    "B3-31: Druid crit applies 150% across both channels (slightly below Shaman due to Bloom denominator)")

  -- HoT share perturbation fires on Haste
  local jHaste = H.judge({ Haste = 10 }, {}, { class = "DRUID", weightsKey = "resto", context = "leveling", level = 60 }, totLvl)
  check(type(jHaste) == "table"
      and (jHaste.bandSource == "HoT share high" or jHaste.bandSource == "HoT share low"),
    "B3-31: Druid Haste band driven by HoT share perturbation (got " .. tostring(jHaste and jHaste.bandSource) .. ")")

  -- C1-10: Bloom scales with fight length (12s=1x, 30s=2.5x, 300s=25x) + expiration band
  for _, row in ipairs({ { "leveling", 40 }, { "dungeon", 100 }, { "raid", 1000 } }) do
    local ctxKey, wantBloom = row[1], row[2]
    local sc = H.prepareScorer({ class = "DRUID", weightsKey = "resto", context = ctxKey, level = 60 }, totLvl)
    check(near(sc.scoreDelta({ Spirit = 40 }) - sc.baseM, wantBloom, 1e-6),
      "C1-10: " .. ctxKey .. " +40 Spirit adds exactly " .. wantBloom .. " Bloom healing")
  end
  local jSpi = H.judge({ Spirit = 40 }, {}, { class = "DRUID", weightsKey = "resto", context = "raid", level = 60 }, totLvl)
  check(type(jSpi) == "table"
      and (jSpi.bandSource == "Bloom expiration rate high" or jSpi.bandSource == "Bloom expiration rate low"),
    "C1-10: Druid Spirit raid band driven by Bloom expiration rate (got " .. tostring(jSpi and jSpi.bandSource) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- 5. C1-13 — Holy Paladin cast-mix perturbation (nominal 2.5s retained)
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local pal = H.SPEC_PROFILES.PALADIN.holy
  check(pal.castTime == 2.5, "C1-13: PALADIN.holy keeps nominal castTime == 2.5")
  check(type(pal.castMixFast) == "table"
      and pal.castMixFast.castTime == 1.5
      and pal.castMixFast.baseScale == 0.60
      and pal.castMixFast.coefScale == 0.60
      and pal.castMixFast.costScale == 0.50,
    "C1-13: PALADIN.holy.castMixFast fields match spec")

  local tot = baseTotals({ level = 49, pool = 2735, bonusHealing = 205, crit = 21.9, haste = 15.0, regenCasting = 0 })
  local sc = H.prepareScorer({ class = "PALADIN", weightsKey = "holy", context = "dungeon", level = 49 }, tot)
  local wantCastSec = 2.5 / (1.0 + 0.15 * 0.90)
  check(near(sc.baseMeta.cTime, 30 / wantCastSec, 1e-6),
    "C1-13: nominal Holy Paladin still uses 2.5s castTime")

  local j = H.judge({ Haste = 10 }, {}, { class = "PALADIN", weightsKey = "holy", context = "dungeon", level = 49 }, tot)
  check(type(j) == "table" and j.bandSource == "Paladin cast-mix fast (FoL/Holy Shock)",
    "C1-13: Paladin cast-mix fast perturbation emitted and visible in band (got " .. tostring(j and j.bandSource) .. ")")
end

if failed == 0 then
  print(string.format("healer_batch3_depth_spec: %d check(s), 0 failed", checks))
  print("healer_batch3_depth_spec: ok")
else
  print(string.format("healer_batch3_depth_spec: %d of %d check(s) failed", failed, checks))
  os.exit(1)
end
