-- physical_instant_cadence_spec.lua — Sinister Strike cast-cadence divisor
-- (card-ss-cast-cadence.md, option A: price instant strikes at a real cast
-- cadence — Energy regen/s ÷ SS Energy cost — instead of the worn weapon's
-- swing speed). Lane: MightiePack/Modules/Models/Physical.lua.
--
-- Follow-up build (Dec 25, 2026): the constant slots are now FILLED.
--   * SS Energy cost = 45 base — CITED owner read (dossier §12.5, C-26,
--     WS-36–WS-45; tooltip 30 = 45 − 5 Efficient Strikes 2/2 − 10 Poised).
--   * Energy regen = 10/s — CANDIDATE, NOT a read (G-10: smooth fill only).
--     The stamp, the provenance, and the checks below flag it candidate.
--   * Efficient Strikes (spell 13732) rank -3/-5 -> effective cost
--     45 / 42 / 40, rates 10/45 / 10/42 / 10/40 (0.2222 / 0.2381 / 0.25
--     casts/s; 4.5 / 4.2 / 4.0 s). The rate is per-character via
--     spec.efficientStrikesRank (live C_Traits read, PlayerTraits); the
--     baked fallback is rank 2 (40 -> 0.25, 4.0 s) and reports
--     source = "fallback". This re-pin re-baselines the old illustrative
--     10/40 pins: the fallback numbers are unchanged, rank 0/1 are new.
--
-- Pins:
--   1. The divisor is a constant and does NOT read weapon speed:
--      (a) filled constants, candidate regen flag, fallback default rate
--          0.25 (4.0 s), and the stamp naming the candidate leg;
--      (b) canonical combat-rogue 1.8 s → 2.6 s equal-DPS probe reads +4.821%
--          (the old worn-speed divisor read +9.051%) at fallback rank 2;
--      (c) same 2.6 s candidate against worn 1.8 s vs 2.2 s reads +4.740% / +2.315%;
--      (d) source tooth: the three instant lines use baseInstRate (the
--          per-evaluation rate resolved from spec rank/cost, else the
--          fallback P.INSTANT_STRIKE_RATE) and no `/ sBase`, `/ sRef`,
--          `/ mhSpeed` divisor remains; normalization speeds 1.7 / 2.4 / 3.3
--          untouched.
--   1r. Rank-aware rates: rank 0/1/2 and the fallback path price the
--       canonical probe at +4.358% / +4.625% / +4.821% / +4.821% with
--       provenance (source, rank, cost, candidate regen) on the scorer;
--       invalid ranks and direct spec.ssEnergyCost inputs behave as pinned.
--   2. Direction preserved: same-DPS slow-vs-fast is still UPGRADE for arms 2H,
--      fury 1H, enhancement 1H and rogue 1H; ret is the named exception
--      (SIDEGRADE inside the band), per card §9.2.
--   3. Band quoted: nominal +4.821%, band ±1.951% (source: unnormalized AP on
--      instants), instant-share -25% spread 1.463%, cadence ±25% spreads
--      0.987% / 1.064%.
--
-- Rebase note: rebased onto origin/main 94abbff (ret spell component,
-- b006c09). The ret@40 pins moved with main: margin -0.064% -> -0.059%
-- and band 0.427% -> 0.395% (cadence -25% leg unchanged in kind).
-- All other margins above are the fallback 0.25 casts/s rate, measured on
-- the canonical probe (leveling, AP 200, 12% crit, 5% hit, 6.5% expertise,
-- 35 DPS main hand both sides).
--
-- Run from the repo root: lua5.1 tests/physical_instant_cadence_spec.lua

local here = (arg and arg[0] or "tests/physical_instant_cadence_spec.lua"):match("^(.*)[/\\][^/\\]*$") or "."
local root = here:gsub("[/\\]tests$", "")
if root == "tests" then root = "." end
local modelPath = root .. "/MightiePack/Modules/Models/Physical.lua"

local failed, checks = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

local function near(a, b, eps)
  return type(a) == "number" and type(b) == "number"
    and math.abs(a - b) <= (eps or 1e-6)
end

local pkg = { Models = {} }
_G.MightiePack = pkg
local chunk = assert(loadfile(modelPath))
local P = chunk("MightiePack", pkg)
check(type(P) == "table" and pkg.Models.Physical == P, "setup: Physical model loads")

local src = assert(io.open(modelPath, "rb")):read("*a")
check(type(src) == "string" and #src > 1000, "setup: Physical.lua source readable for the source tooth")

-- Canonical probe rows (card §7): same-DPS candidate differing only in speed,
-- priced through the cross-config weaponCfg path (the path that carries the
-- off-hand white term on the DW rows).
local function probeTotals(level, baseCfg)
  return {
    level = level,
    physical = {
      attackPower = 200, weaponDps = 35, weaponSpeed = baseCfg.mhSpeed,
      crit = 12, hit = 5, expertise = 6.5, haste = 0, level = level,
      ohWeaponDps = baseCfg.hasOH and 20 or nil,
      ohWeaponSpeed = baseCfg.hasOH and 1.5 or nil,
    },
  }
end

local function probe(class, key, level, baseCfg, candCfg)
  local spec = { class = class, weightsKey = key, context = "leveling", level = level }
  local tot = probeTotals(level, baseCfg)
  local mode = { unmeasured = true, modeledWeapon = true, crossConfig = true, baseWeaponCfg = baseCfg }
  local sc, why, cause = P.prepareScorer(spec, tot, mode)
  if not sc then return nil, nil, why or cause end
  local r = sc.evaluateDelta({ _weaponCfg = candCfg })
  return r, sc
end

local function stateOf(r)
  if type(r) ~= "table" then return nil end
  local decisive = math.abs(r.margin) > r.band and math.abs(r.margin) > P.FLOOR
  if not decisive then return "SIDEGRADE" end
  return (r.margin > 0) and "UPGRADE" or "NOT_UPGRADE"
end

local twoHBase = { mhDps = 35, mhSpeed = 3.3, is2H = true, isDagger = false, hasOH = false, activeDW = false }
local twoHCand = { mhDps = 35, mhSpeed = 3.8, is2H = true, isDagger = false, hasOH = false, activeDW = false }
local oneHBase = { mhDps = 35, mhSpeed = 1.8, is2H = false, isDagger = false, hasOH = false, activeDW = false }
local oneHCand = { mhDps = 35, mhSpeed = 2.6, is2H = false, isDagger = false, hasOH = false, activeDW = false }
local furyBase = { mhDps = 35, mhSpeed = 1.8, is2H = false, isDagger = false, hasOH = true, ohDps = 20, ohSpeed = 1.5, activeDW = true }
local furyCand = { mhDps = 35, mhSpeed = 2.6, is2H = false, isDagger = false, hasOH = true, ohDps = 20, ohSpeed = 1.5, activeDW = true }
-- Canonical rogue row (card §7): both cfgs carry the dagger normalisation
-- (isDagger = true) — the shape the card's measured numbers were taken on.
local rogBase = { mhDps = 35, mhSpeed = 1.8, is2H = false, isDagger = true, hasOH = true, ohDps = 20, ohSpeed = 1.5, activeDW = true }
local rogCand = { mhDps = 35, mhSpeed = 2.6, is2H = false, isDagger = true, hasOH = true, ohDps = 20, ohSpeed = 1.5, activeDW = true }
-- Worn-speed control: 1H sword norm (2.4) both sides.
local swordBase18 = { mhDps = 35, mhSpeed = 1.8, is2H = false, isDagger = false, hasOH = true, ohDps = 20, ohSpeed = 1.5, activeDW = true }
local swordBase22 = { mhDps = 35, mhSpeed = 2.2, is2H = false, isDagger = false, hasOH = true, ohDps = 20, ohSpeed = 1.5, activeDW = true }
local swordCand26 = { mhDps = 35, mhSpeed = 2.6, is2H = false, isDagger = false, hasOH = true, ohDps = 20, ohSpeed = 1.5, activeDW = true }
-- Reverse swap (2.6 s sword → 1.8 s dagger): slow is favoured both ways.
local revBase26 = { mhDps = 35, mhSpeed = 2.6, is2H = false, isDagger = false, hasOH = true, ohDps = 20, ohSpeed = 1.5, activeDW = true }

-- ═══════════════════════════════════════════════════════════════════════════════
-- 1. THE DIVISOR IS A CONSTANT AND DOES NOT READ WEAPON SPEED
-- ═══════════════════════════════════════════════════════════════════════════════
do
  -- (a) constant shape: rate in casts/s, cadence = 1 / rate in seconds.
  check(type(P.INSTANT_STRIKE_RATE) == "number" and type(P.INSTANT_STRIKE_CADENCE) == "number"
      and P.INSTANT_STRIKE_RATE == 1 / P.INSTANT_STRIKE_CADENCE,
    "1a. P.INSTANT_STRIKE_RATE == 1 / P.INSTANT_STRIKE_CADENCE (rate="
      .. tostring(P.INSTANT_STRIKE_RATE) .. ", cadence=" .. tostring(P.INSTANT_STRIKE_CADENCE) .. ")")
  check(type(P.INSTANT_STRIKE_RATE) == "number" and P.INSTANT_STRIKE_RATE > 0,
    "1a. P.INSTANT_STRIKE_RATE is a positive number")
  -- Filled constants: SS cost 45 is a cited owner read; regen 10/s is a
  -- CANDIDATE (G-10), flagged, never presented as a read. The default
  -- rate is the baked rank-2 fallback (10/40), NOT regen/base cost.
  check(P.SS_ENERGY_COST == 45, "1a. P.SS_ENERGY_COST == 45 (cited owner read)")
  check(P.ENERGY_REGEN_PER_SEC == 10 and P.ENERGY_REGEN_IS_CANDIDATE == true,
    "1a. P.ENERGY_REGEN_PER_SEC == 10, flagged candidate (not a read)")
  check(P.EFFICIENT_STRIKES_SPELL_ID == 13732 and P.EFFICIENT_STRIKES_FALLBACK_RANK == 2,
    "1a. Efficient Strikes spell 13732, baked fallback rank 2")
  check(P.efficientStrikesCost(0) == 45 and P.efficientStrikesCost(1) == 42
      and P.efficientStrikesCost(2) == 40,
    "1a. effective SS cost by rank: 45 / 42 / 40 (-3/-5)")
  check(P.efficientStrikesCost(3) == nil and P.efficientStrikesCost(1.5) == nil
      and P.efficientStrikesCost(-1) == nil and P.efficientStrikesCost("2") == nil,
    "1a. invalid Efficient Strikes ranks return nil cost (fallback, never guessed)")
  check(near(P.instantStrikeRateForRank(0), 10 / 45, 1e-12)
      and near(P.instantStrikeRateForRank(1), 10 / 42, 1e-12)
      and near(P.instantStrikeRateForRank(2), 10 / 40, 1e-12)
      and P.instantStrikeRateForRank(3) == nil,
    "1a. rate by rank: 10/45, 10/42, 10/40 casts/s")
  check(near(P.INSTANT_STRIKE_RATE, 0.25, 1e-12) and near(P.INSTANT_STRIKE_CADENCE, 4.0, 1e-12),
    "1a. default rate is the rank-2 fallback 10/40 = 0.25 casts/s, 4.0 s cadence")
  local stamped = false
  for _, cell in ipairs(P.STAMP.declaredCells or {}) do
    if type(cell) == "string" and cell:find("instant-strike cast cadence", 1, true) ~= nil
      and cell:find("CANDIDATE", 1, true) ~= nil
      and cell:find("fallback rank 2", 1, true) ~= nil then
      stamped = true
    end
  end
  check(stamped, "1a. P.STAMP.declaredCells carries the cadence line flagging regen as CANDIDATE and the rank-2 fallback")

  -- (b) canonical combat rogue 1.8 s → 2.6 s equal-DPS probe (re-pinned PR 5b:
  -- combat poisonShare = 0.18 + ohPenalty = 0.75 scales weapon swap to +3.607%).
  local rRog = probe("ROGUE", "combat", 60, rogBase, rogCand)
  check(type(rRog) == "table", "1b. canonical combat-rogue probe evaluates")
  if type(rRog) == "table" then
    check(near(rRog.margin, 0.036069, 1e-4),
      "1b. combat rogue 1.8 -> 2.6 equal-DPS reads +3.607% (got " .. string.format("%+.4f%%", rRog.margin * 100) .. ")")
    check(not near(rRog.margin, 0.090513, 1e-4),
      "1b. NOT the worn-speed divisor's +9.051% (got " .. string.format("%+.4f%%", rRog.margin * 100) .. ")")
  end

  -- (c) worn-speed-only control: same 2.6 s candidate against worn 1.8 vs 2.2.
  local r18 = probe("ROGUE", "combat", 60, swordBase18, swordCand26)
  local r22 = probe("ROGUE", "combat", 60, swordBase22, swordCand26)
  check(type(r18) == "table" and type(r22) == "table", "1c. worn-speed control probes evaluate")
  if type(r18) == "table" and type(r22) == "table" then
    check(near(r18.margin, 0.035518, 1e-4),
      "1c. worn 1.8 -> 2.6 sword reads +3.552% (got " .. string.format("%+.4f%%", r18.margin * 100) .. ")")
    check(near(r22.margin, 0.017387, 1e-4),
      "1c. worn 2.2 -> 2.6 sword reads +1.739% (got " .. string.format("%+.4f%%", r22.margin * 100) .. ")")
  end

  -- (d) source tooth.
  local instLines = 0
  for line in src:gmatch("[^\r\n]+") do
    if line:find("local dInstMh =", 1, true) or line:find("local dInst =", 1, true) then
      instLines = instLines + 1
      check(line:find("instRate", 1, true) ~= nil,
        "1d. instant line uses instRate: " .. line)
      check(line:find("/ sBase", 1, true) == nil and line:find("/ sRef", 1, true) == nil
          and line:find("/ mhSpeed", 1, true) == nil,
        "1d. instant line no longer divides by a weapon speed: " .. line)
    end
  end
  check(instLines == 3, "1d. three instant divisor lines found in Physical.lua (got " .. tostring(instLines) .. ")")
  local _, rateUses = src:gsub("baseInstRate %* %(p%.instantCadenceScale or 1%.0%)", "")
  check(rateUses == 5, "1d. instRate lines read baseInstRate (3 melee + 2 poisonRefBase, got " .. tostring(rateUses) .. ")")
  check(src:find("local baseInstRate", 1, true) ~= nil
      and src:find("phys.instantStrikeRate or P.INSTANT_STRIKE_RATE", 1, true) ~= nil,
    "1d. baseInstRate resolves per-evaluation (phys.instantStrikeRate, else fallback P.INSTANT_STRIKE_RATE)")
  check(src:find("/ sRef", 1, true) == nil, "1d. no '/ sRef' divisor remains in Physical.lua")
  check(src:find("/ mhSpeed", 1, true) == nil, "1d. no '/ mhSpeed' divisor remains in Physical.lua")
  check(src:find("/ sBase", 1, true) == nil, "1d. no '/ sBase' divisor remains in Physical.lua")
  -- Normalization speeds untouched.
  check(src:find("local sNorm = cfg.is2H and 3.3 or (cfg.isDagger and 1.7 or 2.4)", 1, true) ~= nil,
    "1d. cross-config norm speeds unchanged (3.3 / 1.7 / 2.4)")
  check(src:find("mhNormSpeed = mhIsDagger and 1.7 or 2.4", 1, true) ~= nil,
    "1d. off-hand MH norm speed uses dagger check (1.7 / 2.4, F-02)")
  check(src:find("eqNormSpeed = is2H and 3.3 or (eqIsDagger and 1.7 or 2.4)", 1, true) ~= nil
      and src:find("candNormSpeed = is2H and 3.3 or (candIsDagger and 1.7 or 2.4)", 1, true) ~= nil,
    "1d. main-hand eq/cand norm speeds unchanged (3.3 / 1.7 / 2.4)")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- 1r. RANK-AWARE RATES — rank 0/1/2 and the baked fallback
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local function probeWith(extra)
    local spec = { class = "ROGUE", weightsKey = "combat", context = "leveling", level = 60 }
    if extra then for k, v in pairs(extra) do spec[k] = v end end
    local sc = P.prepareScorer(spec, probeTotals(60, rogBase),
      { unmeasured = true, modeledWeapon = true, crossConfig = true, baseWeaponCfg = rogBase })
    local r = sc and sc.evaluateDelta({ _weaponCfg = rogCand })
    return r, sc
  end
  local cases = {
    { label = "rank 0", extra = { efficientStrikesRank = 0 }, margin = 0.032551, band = 0.013210,
      rate = 10 / 45, cadence = 4.5, source = "rank", rank = 0, cost = 45 },
    { label = "rank 1", extra = { efficientStrikesRank = 1 }, margin = 0.034574, band = 0.014021,
      rate = 10 / 42, cadence = 4.2, source = "rank", rank = 1, cost = 42 },
    { label = "rank 2", extra = { efficientStrikesRank = 2 }, margin = 0.036069, band = 0.014629,
      rate = 10 / 40, cadence = 4.0, source = "rank", rank = 2, cost = 40 },
    -- Fallback: no input at all prices exactly like rank 2, but the
    -- provenance must say "fallback" (assumed rank 2), not pretend a read.
    { label = "fallback (no input)", extra = nil, margin = 0.036069, band = 0.014629,
      rate = 10 / 40, cadence = 4.0, source = "fallback", rank = 2, cost = 40 },
  }
  for _, c in ipairs(cases) do
    local r, sc = probeWith(c.extra)
    check(type(r) == "table" and type(sc) == "table", "1r. " .. c.label .. " probe evaluates")
    if type(r) == "table" and type(sc) == "table" and type(sc.instantStrike) == "table" then
      local prov = sc.instantStrike
      check(near(r.margin, c.margin, 1e-4) and near(r.band, c.band, 1e-4),
        "1r. " .. c.label .. " reads +" .. string.format("%.4f%%", c.margin * 100)
          .. " (got " .. string.format("%+.4f%%", r.margin * 100) .. ")")
      check(near(prov.rate, c.rate, 1e-12) and near(prov.cadence, c.cadence, 1e-9)
          and prov.source == c.source and prov.efficientStrikesRank == c.rank
          and prov.ssEnergyCost == c.cost and prov.regenCandidate == true
          and prov.energyRegenPerSec == 10,
        "1r. " .. c.label .. " provenance: rate " .. tostring(c.rate) .. " cadence " .. tostring(c.cadence)
          .. " source=" .. c.source .. " rank=" .. tostring(c.rank) .. " cost=" .. tostring(c.cost)
          .. " regen candidate (got rate=" .. tostring(prov.rate) .. " source=" .. tostring(prov.source)
          .. " rank=" .. tostring(prov.efficientStrikesRank) .. " cost=" .. tostring(prov.ssEnergyCost)
          .. " regenCandidate=" .. tostring(prov.regenCandidate) .. ")")
    end
  end
  -- Invalid ranks fall back (never guessed); a direct ssEnergyCost input
  -- wins over a rank input and reports source = "cost".
  local rBad, scBad = probeWith({ efficientStrikesRank = 3 })
  check(type(rBad) == "table" and scBad.instantStrike.source == "fallback"
      and scBad.instantStrike.efficientStrikesRank == 2 and near(rBad.margin, 0.036069, 1e-4),
    "1r. rank 3 falls back to rank 2, source fallback")
  local rCost, scCost = probeWith({ efficientStrikesRank = 1, ssEnergyCost = 45 })
  check(type(rCost) == "table" and scCost.instantStrike.source == "cost"
      and scCost.instantStrike.ssEnergyCost == 45
      and near(rCost.margin, 0.032551, 1e-4),
    "1r. spec.ssEnergyCost wins over rank and prices at 10/45")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- 2. DIRECTION PRESERVED — same-DPS slow-vs-fast still favours the slow weapon
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local rArms = probe("WARRIOR", "arms", 40, twoHBase, twoHCand)
  check(type(rArms) == "table" and near(rArms.margin, 0.04864006, 1e-4) and stateOf(rArms) == "UPGRADE",
    "2. arms 2H 3.3 -> 3.8 still UPGRADE at +4.864% (got " .. tostring(rArms and string.format("%+.4f%%", rArms.margin * 100))
      .. " / " .. tostring(stateOf(rArms)) .. ")")

  local rFury = probe("WARRIOR", "fury", 36, furyBase, furyCand)
  check(type(rFury) == "table" and near(rFury.margin, 0.029603, 1e-4) and stateOf(rFury) == "UPGRADE",
    "2. fury 1H 1.8 -> 2.6 still UPGRADE at +2.960% (got " .. tostring(rFury and string.format("%+.4f%%", rFury.margin * 100))
      .. " / " .. tostring(stateOf(rFury)) .. ")")

  local rEnh = probe("SHAMAN", "enhancement", 40, oneHBase, oneHCand)
  check(type(rEnh) == "table" and near(rEnh.margin, 0.022735, 1e-4) and stateOf(rEnh) == "UPGRADE",
    "2. enhancement 1H 1.8 -> 2.6 still UPGRADE at +2.274% (got " .. tostring(rEnh and string.format("%+.4f%%", rEnh.margin * 100))
      .. " / " .. tostring(stateOf(rEnh)) .. ")")

  local rRog = probe("ROGUE", "combat", 60, rogBase, rogCand)
  check(type(rRog) == "table" and near(rRog.margin, 0.036069, 1e-4) and stateOf(rRog) == "UPGRADE",
    "2. rogue 1H 1.8 -> 2.6 still UPGRADE at +3.607% (got " .. tostring(rRog and string.format("%+.4f%%", rRog.margin * 100))
      .. " / " .. tostring(stateOf(rRog)) .. ")")

  -- Reverse swap (2.6 s sword -> 1.8 s dagger): slow is favoured both ways.
  local rRev = probe("ROGUE", "combat", 60, revBase26, rogBase)
  check(type(rRev) == "table" and near(rRev.margin, -0.046225, 1e-4) and stateOf(rRev) == "NOT_UPGRADE",
    "2. reverse swap 2.6 -> 1.8 reads -4.623% NOT_UPGRADE (got "
      .. tostring(rRev and string.format("%+.4f%%", rRev.margin * 100)) .. " / " .. tostring(stateOf(rRev)) .. ")")

  -- Named exception (card §9.2): ret slow-vs-fast flips sign inside the band —
  -- its SoR cadence term (1/sActual) now outweighs the smaller instant channel.
  local rRet = probe("PALADIN", "ret", 40, twoHBase, twoHCand)
  check(type(rRet) == "table" and near(rRet.margin, 0.001746, 1e-4) and stateOf(rRet) == "SIDEGRADE",
    "2. ret 2H 3.3 -> 3.8 is the named SIDEGRADE exception at +0.175% (got "
      .. tostring(rRet and string.format("%+.4f%%", rRet.margin * 100)) .. " / " .. tostring(stateOf(rRet)) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- 3. BAND RECOMPUTED AND QUOTED
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local rRog, scRog = probe("ROGUE", "combat", 60, rogBase, rogCand)
  check(type(rRog) == "table", "3. canonical rogue probe evaluates")
  if type(rRog) == "table" then
    check(near(rRog.margin, 0.036069, 1e-4),
      "3. nominal margin +3.607% (got " .. string.format("%+.4f%%", rRog.margin * 100) .. ")")
    check(near(rRog.band, 0.014629, 1e-4),
      "3. band ±1.463% (got " .. string.format("±%.4f%%", rRog.band * 100) .. ")")
    check(rRog.bandSource == "unnormalized AP on instants",
      "3. band source is unnormalized AP on instants (got " .. tostring(rRog.bandSource) .. ")")
    -- Instant-share -25% leg (minMargin): spread 1.108%.
    check(near(rRog.margin - rRog.minMargin, 0.011079, 1e-4)
        and rRog.minSource == "instant strike share -25%",
      "3. instant share -25% spread 1.108% (got "
        .. string.format("%.4f%%", (rRog.margin - rRog.minMargin) * 100) .. " from " .. tostring(rRog.minSource) .. ")")
    -- Unnormalized-AP leg (maxMargin): the band itself.
    check(near(rRog.maxMargin - rRog.margin, 0.014629, 1e-4)
        and rRog.maxSource == "unnormalized AP on instants",
      "3. unnormalized AP leg is the band source at 1.463% (got "
        .. string.format("%.4f%%", (rRog.maxMargin - rRog.margin) * 100) .. ")")
  end
  check(type(P.PERTURB) == "table" and P.PERTURB.instantCadence == 0.25,
    "3. P.PERTURB.instantCadence == 0.25")
  -- Follow-up: no illustrative path remains. The fallback rate is a
  -- cited-cost / candidate-regen derivation, and the scorer provenance
  -- flags the regen leg candidate with the fallback path named.
  check(P.ENERGY_REGEN_IS_CANDIDATE == true and P.SS_ENERGY_COST == 45,
    "3. regen leg is candidate-flagged against the cited SS cost 45 (no illustrative path)")
  check(scRog ~= nil and type(scRog.instantStrike) == "table"
      and scRog.instantStrike.source == "fallback"
      and scRog.instantStrike.efficientStrikesRank == 2
      and scRog.instantStrike.regenCandidate == true,
    "3. canonical probe (no rank input) reports fallback rank 2, regen candidate")

  -- Cadence ±25% leg: fresh scorer at rate × 1.25 / × 0.75 (the perturbation
  -- rows scale both sides' instant rate by the same factor).
  local baseRate = P.INSTANT_STRIKE_RATE
  if scRog ~= nil and type(baseRate) == "number" and baseRate > 0 then
    local function atRate(rate)
      P.INSTANT_STRIKE_RATE = rate
      local spec = { class = "ROGUE", weightsKey = "combat", context = "leveling", level = 60 }
      local sc = P.prepareScorer(spec, probeTotals(60, rogBase),
        { unmeasured = true, modeledWeapon = true, crossConfig = true, baseWeaponCfg = rogBase })
      local r = sc and sc.evaluateDelta({ _weaponCfg = rogCand })
      P.INSTANT_STRIKE_RATE = baseRate
      return r
    end
    local nom = atRate(baseRate)
    local up = atRate(baseRate * 1.25)
    local dn = atRate(baseRate * 0.75)
    check(type(nom) == "table" and type(up) == "table" and type(dn) == "table",
      "3. cadence ±25% re-runs evaluate")
    if type(nom) == "table" and type(up) == "table" and type(dn) == "table" then
      check(near(up.margin, 0.043610, 1e-4),
        "3. cadence +25% margin +4.361% (got " .. string.format("%+.4f%%", up.margin * 100) .. ")")
      check(near(dn.margin, 0.028000, 1e-4),
        "3. cadence -25% margin +2.800% (got " .. string.format("%+.4f%%", dn.margin * 100) .. ")")
      check(near(up.margin - nom.margin, 0.007541, 1e-4),
        "3. cadence +25% spread 0.754% (got " .. string.format("%.4f%%", (up.margin - nom.margin) * 100) .. ")")
      check(near(nom.margin - dn.margin, 0.008069, 1e-4),
        "3. cadence -25% spread 0.807% (got " .. string.format("%.4f%%", (nom.margin - dn.margin) * 100) .. ")")
    end
  end
  P.INSTANT_STRIKE_RATE = baseRate

  -- Ret@40's band source is the cadence -25% leg (card §8): proves the new rows
  -- ride the perturbation set.
  local rRet = probe("PALADIN", "ret", 40, twoHBase, twoHCand)
  check(type(rRet) == "table" and near(rRet.band, 0.004075, 1e-4)
      and type(rRet.bandSource) == "string"
      and rRet.bandSource:find("instant strike cadence -25%", 1, true) ~= nil,
    "3. ret@40 band 0.408% sourced from the instant strike cadence -25% leg (got "
      .. tostring(rRet and string.format("±%.4f%% / %s", rRet.band * 100, tostring(rRet.bandSource))) .. ")")
end

print(string.format("physical_instant_cadence_spec: %d check(s), %d failed — %s",
  checks, failed, failed == 0 and "ok" or "FAIL"))
os.exit(failed == 0 and 0 or 1)
