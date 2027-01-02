-- batch5_talent_wiring_spec.lua — Targeted tests for Batch 5 PR 1 (Part A):
--   PlayerTraits: 12 new TRAIT_DEFS (total 45 with Living Spirit; B5-07 Shadow Focus held) + EnrichSpec live rank 0 vs max vs nil
--   B5-05 Naturalist (17069): Threat C1-6 override, clamp 0..5, non-mutating
--   B5-06 Genesis (1223081): Threat periodic override ONLY (Caster half is no-op)
--   B5-08 Rogue DW Spec (13715): rogueDwSpecRank 0/1/2 -> 0.50/0.625/0.75, no Warrior collision
--   B5-09 Lethality (14128): builderShare decomposition, r=2 matches baked
--   B5-10/11 Mental Dexterity + Mental Quickness (415140/30812): MD owns apPerInt, MQ owns spPerInt (decoupled), truth wins, B12-03 order
--   B5-12/13 Elemental Fury + Ice Shards (16089/11207): Caster effectiveCritMult
--   B5-14 Arcane Mind (11232): critMult 1.50..2.00 + intMult 1.00..1.10 via effCs, intCritSlope applies intMult (B12-02)
--   B5-15 Ignite (11119): 1.50 * (1 + 0.08 * r) — 1.50..2.10 over 0..5
--   B5-16/17 Ancestral Knowledge + Lightning Reflexes (17485/19168): B5-C1/B12-01 single delta scaling on every path
--
-- Run from the repo root: lua tests/batch5_talent_wiring_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)[/\\]tests[/\\][^/\\]+$") or "."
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
local P = assert(loadfile(MODELS .. "Physical.lua"))("MightiePack", pkg)
local C = assert(loadfile(MODELS .. "Caster.lua"))("MightiePack", pkg)
local T = assert(loadfile(MODELS .. "Threat.lua"))("MightiePack", pkg)
local PT = assert(loadfile(MODELS .. "PlayerTraits.lua"))("MightiePack", pkg)

-- ── 1. PlayerTraits defs (12 Batch 5 defs + Living Spirit = 45) & EnrichSpec ──
do
  local expected = {
    DRUID  = { naturalistRank = { 17069, 5 }, genesisRank = { 1223081, 5 } },
    ROGUE  = { rogueDwSpecRank = { 13715, 2 }, lethalityRank = { 14128, 2 } },
    SHAMAN = {
      mentalDexterityRank = { 415140, 3 },
      mentalQuicknessRank = { 30812, 2 },
      elementalFuryRank   = { 16089, 5 },
      ancestralKnowledgeRank = { 17485, 5 },
    },
    MAGE   = {
      iceShardsRank  = { 11207, 5 },
      arcaneMindRank = { 11232, 5 },
      igniteRank     = { 11119, 5 },
    },
    HUNTER = { lightningReflexesRank = { 19168, 5 } },
  }
  local found = 0
  for cls, map in pairs(expected) do
    local defs = PT.TRAIT_DEFS[cls] or {}
    local byField = {}
    for _, d in ipairs(defs) do byField[d.field] = d end
    for field, spec in pairs(map) do
      local d = byField[field]
      check(d ~= nil and d.maxRank == spec[2] and d.spellIDs[1] == spec[1],
        "PT: " .. cls .. "." .. field .. " keyed spellID=" .. spec[1] .. " maxRank=" .. spec[2])
      found = found + 1
    end
  end
  check(found == 12, "PT: verified all 12 new TRAIT_DEFS")

  -- Ensure no-op, held, and parked talents have NO defs.
  local omitted = {
    [15260] = true,
    [417051] = true, [17106] = true, [408248] = true,
    [16819] = true, [14186] = true, [11170] = true, [19290] = true,
  }
  for cls, defs in pairs(PT.TRAIT_DEFS) do
    for _, d in ipairs(defs) do
      for _, sid in ipairs(d.spellIDs) do
        check(not omitted[sid], "PT: omitted/parked spellID " .. sid .. " absent from " .. cls)
      end
    end
  end

  -- EnrichSpec live read: rank 0, max rank, and missing (nil).
  local nodeRanks = {
    [1] = { spell = 13715, rank = 0 }, -- rogueDwSpecRank = 0 (real read)
    [2] = { spell = 14128, rank = 2 }, -- lethalityRank = 2
  }
  local savedCT, savedT = _G.C_ClassTalents, _G.C_Traits
  _G.C_ClassTalents = { GetActiveConfigID = function() return 701 end }
  _G.C_Traits = {
    GetConfigInfo = function() return { treeIDs = { 10 } } end,
    GetTreeNodes = function() return { 1, 2 } end,
    GetNodeInfo = function(_, id)
      local n = nodeRanks[id]
      return { currentRank = n.rank, activeEntry = { entryID = id * 10 }, entryIDs = { id * 10 } }
    end,
    GetEntryInfo = function(_, eid) return { definitionID = eid * 10 } end,
    GetDefinitionInfo = function(did) return { spellID = nodeRanks[did / 100].spell } end,
  }
  PT.InvalidateCache()
  local enr = PT.EnrichSpec({ class = "ROGUE", weightsKey = "combat" })
  check(enr.rogueDwSpecRank == 0 and enr.lethalityRank == 2 and enr.efficientStrikesRank == nil,
    "PT: EnrichSpec distinguishes live rank 0, rank 2, and unmatched nil")
  _G.C_ClassTalents, _G.C_Traits = savedCT, savedT
  PT.InvalidateCache()
end

-- ── 2. B5-05 Naturalist + B5-06 Genesis (Threat Bear overrides) ────────────
do
  local snap60 = {
    strength = 170 * 60 / 47, agility = 75 * 60 / 47,
    attackPower = 2 * 170 * 60 / 47 + 180 + 90, weaponDps = 50,
    crit = 5 + (75 * 60 / 47) / 20 + 6 + 3, hit = 0, expertise = 0, level = 60,
  }
  local function bearJudge(opts)
    local spec = {
      class = "DRUID", weightsKey = "feral_bear", level = 60, context = "dungeon",
      naturalistRank = opts.nat, genesisRank = opts.gen,
    }
    return T.judge({ Strength = 1 }, {}, spec, { level = 60, threat = snap60 })
  end
  local j00 = bearJudge({ nat = 0, gen = 0 })
  local j30 = bearJudge({ nat = 3, gen = 0 })
  local j50 = bearJudge({ nat = 5, gen = 0 })
  local j05 = bearJudge({ nat = 0, gen = 5 })
  local j99 = bearJudge({ nat = 9, gen = -3 })
  local jDef = bearJudge({})

  check(near(j30.zeroTerms.white / j00.zeroTerms.white, 1.06, 1e-9),
    "B5-05: naturalistRank=3 scales white dmg by 1.06x")
  check(near(j50.zeroTerms.white / j00.zeroTerms.white, 1.10, 1e-9),
    "B5-05: naturalistRank=5 scales white dmg by 1.10x")
  check(near(j05.zeroTerms.white / j00.zeroTerms.white, 1.00, 1e-9),
    "B5-06: genesisRank=5 does NOT scale direct white dmg")
  check(near(j05.zeroTerms.lacerate_bleed / j00.zeroTerms.lacerate_bleed, 1.10, 1e-9),
    "B5-06: genesisRank=5 scales periodic lacerate_bleed by 1.10x")
  check(j99.talentProfile.naturalist == 5 and j99.talentProfile.genesis == 0,
    "B5-05/06: out-of-range ranks clamped to [0, 5]")
  check(jDef.talentProfile.naturalist == 5 and jDef.talentProfile.genesis == 5
    and T.BEAR_TALENT_BY_BRACKET["60"].naturalist == 5
    and T.BEAR_TALENT_BY_BRACKET["60"].genesis == 5,
    "B5-05/06: nil falls back to bracket default without mutating template")
end

-- ── 3. B5-12/13/14/15 Caster rank-awareness ────────────────────────────────
do
  local function cTot(opts)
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
        hitIncludesPrecision = opts.hitIncludesPrecision,
      },
    }
  end

  -- B5-12 Elemental Fury (0..5 -> 1.50 + 0.10 * r; Forever 5 ranks, 20..100%)
  local efNil = C.judge({ Crit = 14 }, {}, { class = "SHAMAN", weightsKey = "elemental", context = "raid", level = 60 }, cTot())
  local ef0   = C.judge({ Crit = 14 }, {}, { class = "SHAMAN", weightsKey = "elemental", context = "raid", level = 60, elementalFuryRank = 0 }, cTot())
  local ef1   = C.judge({ Crit = 14 }, {}, { class = "SHAMAN", weightsKey = "elemental", context = "raid", level = 60, elementalFuryRank = 1 }, cTot())
  local ef2   = C.judge({ Crit = 14 }, {}, { class = "SHAMAN", weightsKey = "elemental", context = "raid", level = 60, elementalFuryRank = 2 }, cTot())
  local ef3   = C.judge({ Crit = 14 }, {}, { class = "SHAMAN", weightsKey = "elemental", context = "raid", level = 60, elementalFuryRank = 3 }, cTot())
  local ef5   = C.judge({ Crit = 14 }, {}, { class = "SHAMAN", weightsKey = "elemental", context = "raid", level = 60, elementalFuryRank = 5 }, cTot())
  check(near(efNil.margin, ef5.margin, 1e-9) and ef5.margin > ef3.margin and ef3.margin > ef2.margin
    and ef2.margin > ef1.margin and ef1.margin > ef0.margin,
    "B5-12: Elemental Fury scales 1.50 + 0.10 * r over 0..5, rank 5 == baked 2.00")
  check(near(ef2.margin, (0.01 * 0.70) / (1 + 0.15 * 0.70), 1e-6),
    "B5-12: Elemental Fury rank 2 reads critMult=1.70 (got " .. tostring(ef2.margin) .. ")")

  -- B5-13 Ice Shards (0 -> 1.50, 5 -> 2.00)
  local isNil = C.judge({ Crit = 14 }, {}, { class = "MAGE", weightsKey = "frost", context = "raid", level = 60 }, cTot())
  local is0   = C.judge({ Crit = 14 }, {}, { class = "MAGE", weightsKey = "frost", context = "raid", level = 60, iceShardsRank = 0 }, cTot())
  local is3   = C.judge({ Crit = 14 }, {}, { class = "MAGE", weightsKey = "frost", context = "raid", level = 60, iceShardsRank = 3 }, cTot())
  local is5   = C.judge({ Crit = 14 }, {}, { class = "MAGE", weightsKey = "frost", context = "raid", level = 60, iceShardsRank = 5 }, cTot())
  check(near(isNil.margin, is5.margin, 1e-9) and is5.margin > is3.margin and is3.margin > is0.margin,
    "B5-13: Ice Shards scales monotonically 0..5 with rank 5 == baked 2.00")

  -- B5-14 Arcane Mind (critMult 1.50..2.00 AND intMult 1.00..1.10 via effCs)
  local amNil = C.judge({ Intellect = 100 }, {}, { class = "MAGE", weightsKey = "arcane", context = "raid", level = 60 }, cTot())
  local am0   = C.judge({ Intellect = 100 }, {}, { class = "MAGE", weightsKey = "arcane", context = "raid", level = 60, arcaneMindRank = 0 }, cTot())
  local am5   = C.judge({ Intellect = 100 }, {}, { class = "MAGE", weightsKey = "arcane", context = "raid", level = 60, arcaneMindRank = 5 }, cTot())
  check(near(amNil.margin, am5.margin, 1e-9) and am5.margin > am0.margin,
    "B5-14: Arcane Mind rank 5 matches baked (critMult=2.00, intMult=1.10) and exceeds rank 0")
  local amCrit0 = C.judge({ Crit = 14 }, {}, { class = "MAGE", weightsKey = "arcane", context = "raid", level = 60, arcaneMindRank = 0 }, cTot())
  local amCrit5 = C.judge({ Crit = 14 }, {}, { class = "MAGE", weightsKey = "arcane", context = "raid", level = 60, arcaneMindRank = 5 }, cTot())
  check(amCrit5.margin > amCrit0.margin,
    "B5-14: Arcane Mind rank scales critMult (pure +1% Crit)")
  -- B12-02: TruthLayer measured intCritSlope is per sheet stat, so intMult IS
  -- applied to the crit leg (100 * 1.10 * 0.02 = 2.20pp at r=5, 2.00pp at r=0).
  local amSlope0 = C.judge({ Intellect = 100 }, {}, { class = "MAGE", weightsKey = "arcane", context = "raid", level = 60, arcaneMindRank = 0 }, cTot({ intCritSlope = 0.02 }))
  local amSlope5 = C.judge({ Intellect = 100 }, {}, { class = "MAGE", weightsKey = "arcane", context = "raid", level = 60, arcaneMindRank = 5 }, cTot({ intCritSlope = 0.02 }))
  local baseHitDmg = 480 + 400 * 0.85
  local wantR0 = ((baseHitDmg + 100 * 1.00 * 0.36 * 0.85) * (1 + 0.17 * 0.50)) / (baseHitDmg * (1 + 0.15 * 0.50)) - 1
  local wantR5 = ((baseHitDmg + 100 * 1.10 * 0.36 * 0.85) * (1 + 0.172 * 1.00)) / (baseHitDmg * (1 + 0.15 * 1.00)) - 1
  check(near(amSlope0.margin, wantR0, 1e-6) and near(amSlope5.margin, wantR5, 1e-6),
    "B5-14/B12-02: measured intCritSlope applies intMult (got "
      .. tostring(amSlope0.margin) .. "/" .. tostring(amSlope5.margin) .. ")")

  -- B5-15 Ignite (1.50 * (1 + 0.08 * r); Forever 8..40% per rank, rank 0 = 1.50)
  local igNil = C.judge({ Crit = 14 }, {}, { class = "MAGE", weightsKey = "fire", context = "raid", level = 60 }, cTot())
  local ig0   = C.judge({ Crit = 14 }, {}, { class = "MAGE", weightsKey = "fire", context = "raid", level = 60, igniteRank = 0 }, cTot())
  local ig1   = C.judge({ Crit = 14 }, {}, { class = "MAGE", weightsKey = "fire", context = "raid", level = 60, igniteRank = 1 }, cTot())
  local ig5   = C.judge({ Crit = 14 }, {}, { class = "MAGE", weightsKey = "fire", context = "raid", level = 60, igniteRank = 5 }, cTot())
  check(near(igNil.margin, ig5.margin, 1e-9), "B5-15: Ignite rank 5 matches baked 2.10")
  -- Exact checks: margin = 0.01 * (critMult - 1) / (1 + 0.15 * (critMult - 1))
  check(near(ig0.margin, (0.01 * 0.50) / (1 + 0.15 * 0.50), 1e-6),
    "B5-15: Ignite rank 0 reads critMult=1.50 spell base (got " .. tostring(ig0.margin) .. ")")
  check(near(ig1.margin, (0.01 * 0.62) / (1 + 0.15 * 0.62), 1e-6),
    "B5-15: Ignite rank 1 reads critMult=1.62 (got " .. tostring(ig1.margin) .. ")")
end

-- ── 4. B5-08 Rogue DW Spec + B5-09 Lethality ───────────────────────────────
do
  local function rTot()
    return {
      level = 60,
      physical = {
        attackPower = 800, weaponDps = 60, weaponSpeed = 2.6,
        ohWeaponDps = 40, ohWeaponSpeed = 1.8, crit = 25, hit = 5, expertise = 0, level = 60,
      },
    }
  end
  -- B5-08: Rogue DW Spec (0 -> 0.50, 1 -> 0.625, 2 -> 0.75) on OH DPS delta.
  local wMode = { modeledWeapon = true, weaponSlot = "oh" }
  local wCtx = { slot = "oh", mhDps = 60, mhSpeed = 2.6, ohDps = 40, ohSpeed = 1.8 }
  local function rJudgeOh(spec)
    return P.prepareScorer(spec, rTot(), wMode, wCtx).evaluateDelta({ WeaponDps = 10 })
  end
  local r0 = rJudgeOh({ class = "ROGUE", weightsKey = "combat", context = "raid", level = 60, rogueDwSpecRank = 0 })
  local r1 = rJudgeOh({ class = "ROGUE", weightsKey = "combat", context = "raid", level = 60, rogueDwSpecRank = 1 })
  local r2 = rJudgeOh({ class = "ROGUE", weightsKey = "combat", context = "raid", level = 60, rogueDwSpecRank = 2 })
  local rNil = rJudgeOh({ class = "ROGUE", weightsKey = "combat", context = "raid", level = 60 })
  check(near(rNil.margin, r2.margin, 1e-9), "B5-08: Combat nil rogueDwSpecRank matches rank 2 (0.75)")
  check(r2.margin > r1.margin and r1.margin > r0.margin and r0.margin > 0,
    "B5-08: rogueDwSpecRank scales OH DPS 0 (0.50) < 1 (0.625) < 2 (0.75)")
  -- Warrior dwSpecRank does NOT move Rogue.
  local rWarField = rJudgeOh({ class = "ROGUE", weightsKey = "combat", context = "raid", level = 60, dwSpecRank = 0 })
  check(near(rWarField.margin, r2.margin, 1e-9), "B5-08: Rogue ignores Warrior dwSpecRank")

  -- Assassination/Subtlety: rank 0 == baked 0.50, rank 1 == 0.625, rank 2 == 0.75.
  local aNil = rJudgeOh({ class = "ROGUE", weightsKey = "assassination", context = "raid", level = 60 })
  local a0   = rJudgeOh({ class = "ROGUE", weightsKey = "assassination", context = "raid", level = 60, rogueDwSpecRank = 0 })
  local a2   = rJudgeOh({ class = "ROGUE", weightsKey = "assassination", context = "raid", level = 60, rogueDwSpecRank = 2 })
  check(near(aNil.margin, a0.margin, 1e-9) and a2.margin > a0.margin and a0.margin > 0,
    "B5-08: Assassination nil matches baked 0.50 and rank 2 raises OH DPS")

  -- B5-09: Lethality decomposition (r=2 == baked; r=0 drops by builderShare * 0.20).
  for _, info in ipairs({
    { key = "assassination", builderShare = 0.30 },
    { key = "combat",        builderShare = 0.32 },
    { key = "subtlety",      builderShare = 0.48 },
  }) do
    local lNil = P.judge({ Crit = 14 }, {}, { class = "ROGUE", weightsKey = info.key, context = "raid", level = 60 }, rTot())
    local l0   = P.judge({ Crit = 14 }, {}, { class = "ROGUE", weightsKey = info.key, context = "raid", level = 60, lethalityRank = 0 }, rTot())
    local l1   = P.judge({ Crit = 14 }, {}, { class = "ROGUE", weightsKey = info.key, context = "raid", level = 60, lethalityRank = 1 }, rTot())
    local l2   = P.judge({ Crit = 14 }, {}, { class = "ROGUE", weightsKey = info.key, context = "raid", level = 60, lethalityRank = 2 }, rTot())
    check(near(lNil.margin, l2.margin, 1e-9), "B5-09: " .. info.key .. " lethalityRank=2 matches baked critMult")
    check(l2.margin > l1.margin and l1.margin > l0.margin,
      "B5-09: " .. info.key .. " lethalityRank scales 0 < 1 < 2")
  end
  -- Check exact profile fields match 0.30 / 0.32 / 0.48.
  check(near(1 - P.SPEC_PROFILES.ROGUE.assassination.whiteShare - P.SPEC_PROFILES.ROGUE.assassination.poisonShare, 0.30, 1e-9),
    "B5-09: Assassination builderShare == 0.30")
  check(near(1 - P.SPEC_PROFILES.ROGUE.combat.whiteShare - P.SPEC_PROFILES.ROGUE.combat.poisonShare, 0.32, 1e-9),
    "B5-09: Combat builderShare == 0.32")
  check(near(1 - P.SPEC_PROFILES.ROGUE.subtlety.whiteShare - P.SPEC_PROFILES.ROGUE.subtlety.poisonShare, 0.48, 1e-9),
    "B5-09: Subtlety builderShare == 0.48")
end

-- ── 5. B5-10/11 Mental Dexterity + Mental Quickness (coupled) & B5-16 AK ───
do
  local function eTot(truth)
    return {
      level = 60,
      truth = truth,
      physical = {
        attackPower = 900, weaponDps = 65, weaponSpeed = 2.6,
        spellPower = 270, crit = 20, hit = 4, expertise = 0, level = 60,
      },
    }
  end
  local function enhScorer(opts, truth)
    return P.prepareScorer({
      class = "SHAMAN", weightsKey = "enhancement", context = "raid", level = 60,
      mentalDexterityRank = opts.md,
      mentalQuicknessRank = opts.mq,
      ancestralKnowledgeRank = opts.ak,
    }, eTot(truth))
  end

  local scNil  = enhScorer({})
  local sc32   = enhScorer({ md = 3, mq = 2 })
  local sc00   = enhScorer({ md = 0, mq = 0 })
  local sc02   = enhScorer({ md = 0, mq = 2 })
  local sc21   = enhScorer({ md = 2, mq = 1 })
  local sc22   = enhScorer({ md = 2, mq = 2 })
  local sc20   = enhScorer({ md = 2, mq = 0 })
  local sc30   = enhScorer({ md = 3, mq = 0 })

  check(near(scNil.evaluateDelta({ Intellect = 10 }).margin, sc32.evaluateDelta({ Intellect = 10 }).margin, 1e-9),
    "B5-10/11: Enhancement nil matches MD 3/3 + MQ 2/2")
  -- Mental Quickness stands alone: spPerInt = 0.15 * mqRank, independent of MD.
  check(near(sc02.evaluateDelta({ Intellect = 10 }).margin,
    sc00.evaluateDelta({ Intellect = 10, SpellPower = 3.0 }).margin, 1e-9),
    "B5-10/11: MD 0/3 + MQ 2/2 -> spPerInt 0.30 (independent of MD)")
  check(near(sc22.evaluateDelta({ Intellect = 10 }).margin,
    sc00.evaluateDelta({ Intellect = 10, AttackPower = 6.6, SpellPower = 3.0 }).margin, 1e-9),
    "B5-10/11: MD 2/3 + MQ 2/2 -> apPerInt 0.66, spPerInt 0.30")
  check(near(sc20.evaluateDelta({ Intellect = 10 }).margin,
    sc00.evaluateDelta({ Intellect = 10, AttackPower = 6.6 }).margin, 1e-9),
    "B5-10/11: MD 2/3 + MQ 0/2 -> apPerInt 0.66, spPerInt 0.0")
  check(sc30.evaluateDelta({ Intellect = 10 }).margin > sc00.evaluateDelta({ Intellect = 10 }).margin
      and sc32.evaluateDelta({ Intellect = 10 }).margin > sc30.evaluateDelta({ Intellect = 10 }).margin,
    "B5-10/11: MD 3/3 + MQ 0/2 has AP-only Int gain < MD 3/3 + MQ 2/2")
  -- Decoupled numeric check: MD 2/3 + MQ 1/2 -> AP=6.6, SP=1.5 per 10 Int
  -- (Intellect = 10 on sc00 contributes the identical intPerCrit60 leg).
  local m21 = sc21.evaluateDelta({ Intellect = 10 }).margin
  local m21Equiv = sc00.evaluateDelta({ Intellect = 10, AttackPower = 6.6, SpellPower = 1.5 }).margin
  check(near(m21, m21Equiv, 1e-9),
    "B5-10/11: MD 2/3 + MQ 1/2 -> apPerInt 0.66/Int, spPerInt 0.15/Int (decoupled)")
  -- Measured truth slopes still win.
  local scTruth = enhScorer({ md = 0, mq = 0 }, { apPerInt = 0.88, apPerIntChannel = "melee", spPerInt = 0.22 })
  local mTruth = scTruth.evaluateDelta({ Intellect = 10 }).margin
  local mTruthEquiv = sc00.evaluateDelta({ Intellect = 10, AttackPower = 8.8, SpellPower = 2.2 }).margin
  check(near(mTruth, mTruthEquiv, 1e-9),
    "B5-10/11: TruthLayer measured slopes still win over MD/MQ ranks")

  -- B5-16 Ancestral Knowledge (+2%/rank Int delta, applied once in buildCandDelta)
  local scAK0 = enhScorer({ md = 3, mq = 2, ak = 0 })
  local scAK5 = enhScorer({ md = 3, mq = 2, ak = 5 })
  local d0 = scAK0.scoreDelta({ Intellect = 10 })
  local d5 = scAK5.scoreDelta({ Intellect = 10 })
  local d11 = scAK0.scoreDelta({ Intellect = 11 })
  check(near(d5, d11, 1e-9) and d5 > d0,
    "B5-16: AK 5/5 (+10%) makes +10 Int equal +11 Int at AK 0/5 (single application)")
  local jAK5 = P.judge({ Intellect = 10 }, {}, {
    class = "SHAMAN", weightsKey = "enhancement", context = "raid", level = 60,
    mentalDexterityRank = 3, mentalQuicknessRank = 2, ancestralKnowledgeRank = 5,
  }, eTot())
  local jAK0_11 = P.judge({ Intellect = 11 }, {}, {
    class = "SHAMAN", weightsKey = "enhancement", context = "raid", level = 60,
    mentalDexterityRank = 3, mentalQuicknessRank = 2, ancestralKnowledgeRank = 0,
  }, eTot())
  check(near(jAK5.margin, jAK0_11.margin, 1e-9),
    "B5-16: judge path matches prepareScorer path (single delta builder)")

  -- B12-01: TruthLayer slopes are per sheet stat, so AK intMult (+10% at 5/5)
  -- applies identically under measured apPerInt and measured spPerInt.
  local truthAp = { apPerInt = 0.80, apPerIntChannel = "melee" }
  local mAp5 = enhScorer({ md = 3, mq = 2, ak = 5 }, truthAp).evaluateDelta({ Intellect = 10 }).margin
  local mAp0_11 = enhScorer({ md = 3, mq = 2, ak = 0 }, truthAp).evaluateDelta({ Intellect = 11 }).margin
  check(near(mAp5, mAp0_11, 1e-9),
    "B12-01: measured apPerInt applies AK intMult (+10 Int at 5/5 == +11 Int at 0/5)")

  local truthSp = { spPerInt = 0.25 }
  local mSp5 = enhScorer({ md = 3, mq = 2, ak = 5 }, truthSp).evaluateDelta({ Intellect = 10 }).margin
  local mSp0_11 = enhScorer({ md = 3, mq = 2, ak = 0 }, truthSp).evaluateDelta({ Intellect = 11 }).margin
  check(near(mSp5, mSp0_11, 1e-9),
    "B12-01: measured spPerInt applies AK intMult (+10 Int at 5/5 == +11 Int at 0/5)")

  -- B12-03 (decoupled): Measured apPerInt (0.80, no measured spPerInt) with
  -- MQ rank 1 gives spPerInt = 0.15 directly, NOT 0.80 * 0.15 = 0.12.
  local scB1203 = enhScorer({ mq = 1 }, { apPerInt = 0.80, apPerIntChannel = "melee" })
  local mB1203 = scB1203.evaluateDelta({ Intellect = 10 }).margin
  local mB1203Equiv = sc00.evaluateDelta({ Intellect = 10, AttackPower = 8.0, SpellPower = 1.5 }).margin
  check(near(mB1203, mB1203Equiv, 1e-9),
    "B12-03: MQ=1 gives spPerInt 0.15 directly, independent of measured apPerInt=0.80")
end

-- ── 6. B5-17 Hunter Lightning Reflexes (+3%/rank Agi delta, single site) ──
do
  local function hTot(truth)
    return {
      level = 60,
      truth = truth,
      physical = {
        attackPower = 1000, weaponDps = 65, weaponSpeed = 2.8,
        crit = 20, hit = 4, expertise = 0, level = 60,
      },
    }
  end
  local tot = hTot()
  local sc0 = P.prepareScorer({ class = "HUNTER", weightsKey = "marksmanship", context = "raid", level = 60, lightningReflexesRank = 0 }, tot)
  local sc5 = P.prepareScorer({ class = "HUNTER", weightsKey = "marksmanship", context = "raid", level = 60, lightningReflexesRank = 5 }, tot)
  local scNil = P.prepareScorer({ class = "HUNTER", weightsKey = "marksmanship", context = "raid", level = 60 }, tot)
  check(near(scNil.scoreDelta({ Agility = 100 }), sc0.scoreDelta({ Agility = 100 }), 1e-9),
    "B5-17: nil lightningReflexesRank matches rank 0 (1.00)")
  local d5 = sc5.scoreDelta({ Agility = 100 })
  local d0_115 = sc0.scoreDelta({ Agility = 115 })
  check(near(d5, d0_115, 1e-9) and d5 > sc0.scoreDelta({ Agility = 100 }),
    "B5-17: LR 5/5 (+15%) makes +100 Agi equal +115 Agi at LR 0/5 (single application)")
  local j5 = P.judge({ Agility = 100 }, {}, { class = "HUNTER", weightsKey = "marksmanship", context = "raid", level = 60, lightningReflexesRank = 5 }, tot)
  check(near(j5.margin, sc5.evaluateDelta({ Agility = 100 }).margin, 1e-9),
    "B5-17: judge path matches prepareScorer path")
  check(tot.physical.attackPower == 1000 and tot.physical.crit == 20,
    "B5-17: totals/sheet untouched")

  -- B12-01: Measured agiCritSlope is per sheet stat, so agiMult applies once
  -- to both AP and crit legs (+100 Agi at LR 5/5 == +115 Agi at LR 0/5).
  local totM = hTot({ agiCritSlope = 0.02, agiCritChannel = "ranged" })
  local jM5 = P.judge({ Agility = 100 }, {}, { class = "HUNTER", weightsKey = "marksmanship", context = "raid", level = 60, lightningReflexesRank = 5 }, totM)
  local jM0_115 = P.judge({ Agility = 115 }, {}, { class = "HUNTER", weightsKey = "marksmanship", context = "raid", level = 60, lightningReflexesRank = 0 }, totM)
  check(near(jM5.margin, jM0_115.margin, 1e-9),
    "B5-17/B12-01: measured agiCritSlope applies agiMult once (+100 Agi at 5/5 == +115 Agi at 0/5)")
end

if failed == 0 then
  print(string.format("batch5_talent_wiring_spec: %d check(s), 0 failed", checks))
  print("batch5_talent_wiring_spec: ok")
else
  print(string.format("batch5_talent_wiring_spec: %d of %d check(s) failed", failed, checks))
  os.exit(1)
end
