-- best_set_prepare_scorer_dps_healer_spec.lua — Best in Bags v2 §3 & §6:
-- Physical.prepareScorer, Caster.prepareScorer, and Healer.prepareScorer
-- parity, behavior, and fail-closed refusals.
--
-- Run from the repo root:  lua5.1 tests/best_set_prepare_scorer_dps_healer_spec.lua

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
  return type(a) == "number" and type(b) == "number"
    and math.abs(a - b) <= (eps or 1e-12)
end

_G.UnitLevel = function() return 60 end
assert(loadfile(TOUCH .. "Constants.lua"))()
assert(loadfile(TOUCH .. "Weights.lua"))()
assert(loadfile(TOUCH .. "ChestAdvisor/StatOrders.lua"))()
local V = assert(loadfile(TOUCH .. "ChestAdvisor/Verdict.lua"))()
_G.Verdict = V
local A = assert(loadfile(TOUCH .. "ChestAdvisor/Arbitration.lua"))()
_G.Arbitration = A

local pkg = { Models = {} }
local Physical = assert(loadfile(MODELS .. "Physical.lua"))("MightiePack", pkg)
local Caster   = assert(loadfile(MODELS .. "Caster.lua"))("MightiePack", pkg)
local Healer   = assert(loadfile(MODELS .. "Healer.lua"))("MightiePack", pkg)

check(type(Physical.prepareScorer) == "function", "setup: Physical.prepareScorer exists")
check(type(Caster.prepareScorer) == "function", "setup: Caster.prepareScorer exists")
check(type(Healer.prepareScorer) == "function", "setup: Healer.prepareScorer exists")

local function netDiff(cand, eq)
  local net, seen = {}, {}
  for _, side in ipairs({ cand, eq }) do
    for k in pairs(side) do
      if type(k) == "string" and not seen[k] then
        seen[k] = true
        local d = (cand[k] or 0) - (eq[k] or 0)
        if d ~= 0 then net[k] = d end
      end
    end
  end
  return net
end

local function physTotals(lv, opts)
  opts = opts or {}
  return {
    level = lv,
    physical = {
      attackPower = opts.attackPower or 850,
      weaponDps = opts.weaponDps or 58,
      crit = opts.crit or 22,
      hit = opts.hit or 4,
      expertise = opts.expertise or 2,
      haste = opts.haste or 3,
      level = lv,
    },
  }
end

local function casterTotals(lv, opts)
  opts = opts or {}
  return {
    level = lv,
    caster = {
      spellPower = opts.spellPower or 380,
      crit = opts.crit or 16,
      hit = opts.hit or 5,
      haste = opts.haste or 2,
      level = lv,
    },
  }
end

local function healerTotals(lv, opts)
  opts = opts or {}
  return {
    level = lv,
    spiritSlope = opts.spiritSlope,
    healer = {
      manaPool = opts.manaPool or 5800,
      bonusHealing = opts.bonusHealing or 420,
      crit = opts.crit or 12,
      haste = opts.haste or 2,
      regenCasting = opts.regenCasting or 35,
      intellect = opts.intellect or 320,
      level = lv,
      spiritSlope = opts.healerSpiritSlope,
    },
  }
end

-- ── 1. Physical parity, pricedWords, meta fields, and negative delta ─────────
if type(Physical.prepareScorer) == "function" then
  local cases = {
    {
      name = "Physical Warrior Arms raid",
      spec = { class = "WARRIOR", weightsKey = "arms", level = 60, context = "raid", playerHitPercent = 5, playerExpertisePercent = 4 },
      totals = physTotals(60),
      mode = nil,
      dw = false,
      cand = { Strength = 24, Agility = 12, AttackPower = 28, Hit = 10, Crit = 14, Haste = 10, Expertise = 2, WeaponDps = 6 },
      eq   = { Strength = 18, Agility = 16, AttackPower = 10, Crit = 14, Expertise = 1, WeaponDps = 2 },
      expectPriced = { "Strength", "Agility", "AttackPower", "Hit", "Crit", "Haste", "Expertise", "WeaponDps" },
      expectNotPriced = { "RangedAttackPower", "FeralAttackPower", "Stamina" },
    },
    {
      name = "Physical Rogue Combat DW dungeon (unmeasured mode)",
      spec = { class = "ROGUE", weightsKey = "combat", level = 60, context = "dungeon" },
      totals = physTotals(60, { hit = 6, crit = 28, expertise = 3 }),
      mode = { unmeasured = true },
      dw = true,
      cand = { Agility = 26, Strength = 10, AttackPower = 30, Hit = 20, Crit = 28, Haste = 15, Expertise = 3 },
      eq   = { Agility = 18, AttackPower = 20, Hit = 10, Crit = 14 },
      expectPriced = { "Strength", "Agility", "AttackPower", "Hit", "Crit", "Haste", "Expertise" },
      expectNotPriced = { "WeaponDps", "RangedDps", "RangedAttackPower", "FeralAttackPower" },
    },
    {
      name = "Physical Feral Cat (unmeasured mode)",
      spec = { class = "DRUID", weightsKey = "feral_cat", level = 60, context = "raid" },
      totals = physTotals(60, { hit = 4, crit = 24 }),
      mode = { unmeasured = true },
      dw = false,
      cand = { Strength = 16, Agility = 24, FeralAttackPower = 48, Crit = 14, Hit = 10 },
      eq   = { Strength = 12, Agility = 16, FeralAttackPower = 20, Haste = 10 },
      expectPriced = { "Strength", "Agility", "AttackPower", "FeralAttackPower", "Expertise", "Hit", "Crit", "Haste" },
      expectNotPriced = { "WeaponDps", "RangedAttackPower" },
    },
    {
      name = "Physical Hunter MM leveling sub-60 (negative net delta)",
      spec = { class = "HUNTER", weightsKey = "marksmanship", level = 48 },
      totals = physTotals(48, { attackPower = 540, weaponDps = 40, crit = 18, hit = 2 }),
      mode = nil,
      dw = false,
      cand = { Agility = 12, RangedAttackPower = 18 },
      eq   = { Agility = 24, RangedAttackPower = 36, Crit = 14, Hit = 10, RangedDps = 4 },
      expectPriced = { "Strength", "Agility", "AttackPower", "RangedAttackPower", "RangedDps", "WeaponDps", "Hit", "Crit", "Haste" },
      expectNotPriced = { "Expertise", "FeralAttackPower" },
    },
  }

  for _, tc in ipairs(cases) do
    local scorer, err, cause = Physical.prepareScorer(tc.spec, tc.totals, tc.mode)
    check(type(scorer) == "table", "Physical.prepareScorer succeeded for " .. tc.name .. " (" .. tostring(err) .. "/" .. tostring(cause) .. ")")
    if type(scorer) == "table" then
      local zeroM, zeroMeta = scorer.scoreDelta({})
      check(near(zeroM, scorer.baseM, 1e-12), tc.name .. ": scoreDelta({}) == baseM")
      check(type(zeroMeta) == "table" and type(zeroMeta.yellowMiss) == "number" and type(zeroMeta.dodgePct) == "number",
        tc.name .. ": Physical meta exposes yellowMiss and dodgePct")
      if tc.dw then
        check(type(zeroMeta.whiteCritCap) == "number", tc.name .. ": DW meta exposes numeric whiteCritCap")
      else
        check(zeroMeta.whiteCritCap == nil, tc.name .. ": non-DW meta has whiteCritCap == nil")
      end

      for _, w in ipairs(tc.expectPriced) do
        check(scorer.pricedWords[w] == true, tc.name .. ": pricedWords[" .. w .. "] == true")
      end
      for _, w in ipairs(tc.expectNotPriced) do
        check(scorer.pricedWords[w] == nil, tc.name .. ": pricedWords[" .. w .. "] == nil")
      end

      local net = netDiff(tc.cand, tc.eq)
      local scoreM = scorer.scoreDelta(net)
      local j = Physical.judge(tc.cand, tc.eq, tc.spec, tc.totals, tc.mode)
      check(type(j) == "table", tc.name .. ": Physical.judge succeeded")
      if type(j) == "table" then
        local marginFromScore = (scoreM - scorer.baseM) / scorer.baseM
        check(near(marginFromScore, j.margin, 1e-12),
          tc.name .. ": scoreDelta margin matches judge.margin (" .. tostring(marginFromScore) .. " vs " .. tostring(j.margin) .. ")")

        local ev = scorer.evaluateDelta(net)
        check(type(ev) == "table", tc.name .. ": evaluateDelta returns table")
        if type(ev) == "table" then
          check(ev.context == j.context, tc.name .. ": evaluateDelta context matches")
          check(near(ev.margin, j.margin, 1e-12), tc.name .. ": evaluateDelta margin matches judge.margin")
          check(near(ev.band, j.band, 1e-12), tc.name .. ": evaluateDelta band matches judge.band")
          check(ev.bandSource == j.bandSource, tc.name .. ": evaluateDelta bandSource matches")
          check(ev.minMargin <= ev.margin + 1e-15 and ev.maxMargin >= ev.margin - 1e-15,
            tc.name .. ": minMargin <= margin <= maxMargin")
          check(type(ev.minSource) == "string" and type(ev.maxSource) == "string",
            tc.name .. ": minSource/maxSource present")
          check(type(ev.cp) == "table" and type(ev.ep) == "table", tc.name .. ": cp/ep present")
          check(type(ev.cp.yellowMiss) == "number" and type(ev.cp.dodgePct) == "number",
            tc.name .. ": ev.cp has yellowMiss/dodgePct")
        end
      end
    end
  end
end

-- ── 2. Caster parity, pricedWords, and negative delta ────────────────────────
if type(Caster.prepareScorer) == "function" then
  local cases = {
    {
      name = "Caster Fire Mage raid",
      spec = { class = "MAGE", weightsKey = "fire", level = 60, context = "raid", playerSpellHitPercent = 12 },
      totals = casterTotals(60),
      mode = { unmeasured = true },
      cand = { SpellPower = 35, FirePower = 24, Intellect = 20, Hit = 20, Crit = 14, Haste = 10 },
      eq   = { SpellDamage = 25, FirePower = 12, Intellect = 14, Hit = 10 },
      expectPriced = { "SpellPower", "SpellDamage", "Intellect", "Hit", "Crit", "Haste", "FirePower" },
      expectNotPriced = { "FrostPower", "ShadowPower", "Spirit", "WandDps" },
    },
    {
      name = "Caster Elemental Shaman dungeon (partial schools)",
      spec = { class = "SHAMAN", weightsKey = "elemental", level = 60, context = "dungeon", playerHit = 4 },
      totals = casterTotals(60, { spellPower = 320, crit = 14, hit = 4 }),
      mode = nil,
      cand = { SpellPower = 28, NaturePower = 20, FirePower = 15, Crit = 14, Haste = 10 },
      eq   = { SpellPower = 20, NaturePower = 10, Intellect = 18, Hit = 10 },
      expectPriced = { "SpellPower", "SpellDamage", "Intellect", "Hit", "Crit", "Haste", "NaturePower", "FirePower" },
      expectNotPriced = { "ArcanePower", "ShadowPower", "FrostPower" },
    },
    {
      name = "Caster Affliction Warlock leveling sub-60 (negative net delta)",
      spec = { class = "WARLOCK", weightsKey = "affliction", level = 48 },
      totals = casterTotals(48, { spellPower = 210, crit = 11, hit = 2 }),
      mode = { unmeasured = true },
      cand = { SpellDamage = 12, Intellect = 10 },
      eq   = { SpellPower = 30, ShadowPower = 22, Intellect = 18, Crit = 14, Haste = 10 },
      expectPriced = { "SpellPower", "SpellDamage", "Intellect", "Hit", "Crit", "Haste", "ShadowPower" },
      expectNotPriced = { "FirePower", "NaturePower" },
    },
  }

  for _, tc in ipairs(cases) do
    local scorer, err, cause = Caster.prepareScorer(tc.spec, tc.totals, tc.mode)
    check(type(scorer) == "table", "Caster.prepareScorer succeeded for " .. tc.name .. " (" .. tostring(err) .. "/" .. tostring(cause) .. ")")
    if type(scorer) == "table" then
      local zeroM, zeroMeta = scorer.scoreDelta({})
      check(near(zeroM, scorer.baseM, 1e-12), tc.name .. ": scoreDelta({}) == baseM")
      check(type(zeroMeta) == "table" and type(zeroMeta.spTerm) == "number", tc.name .. ": meta present")

      for _, w in ipairs(tc.expectPriced) do
        check(scorer.pricedWords[w] == true, tc.name .. ": pricedWords[" .. w .. "] == true")
      end
      for _, w in ipairs(tc.expectNotPriced) do
        check(scorer.pricedWords[w] == nil, tc.name .. ": pricedWords[" .. w .. "] == nil")
      end

      local net = netDiff(tc.cand, tc.eq)
      local scoreM = scorer.scoreDelta(net)
      local j = Caster.judge(tc.cand, tc.eq, tc.spec, tc.totals, tc.mode)
      check(type(j) == "table", tc.name .. ": Caster.judge succeeded")
      if type(j) == "table" then
        local marginFromScore = (scoreM - scorer.baseM) / scorer.baseM
        check(near(marginFromScore, j.margin, 1e-12),
          tc.name .. ": scoreDelta margin matches judge.margin (" .. tostring(marginFromScore) .. " vs " .. tostring(j.margin) .. ")")

        local ev = scorer.evaluateDelta(net)
        check(type(ev) == "table", tc.name .. ": evaluateDelta returns table")
        if type(ev) == "table" then
          check(ev.context == j.context, tc.name .. ": evaluateDelta context matches")
          check(near(ev.margin, j.margin, 1e-12), tc.name .. ": evaluateDelta margin matches judge.margin")
          check(near(ev.band, j.band, 1e-12), tc.name .. ": evaluateDelta band matches judge.band")
          check(ev.bandSource == j.bandSource, tc.name .. ": evaluateDelta bandSource matches")
          check(ev.minMargin <= ev.margin + 1e-15 and ev.maxMargin >= ev.margin - 1e-15,
            tc.name .. ": minMargin <= margin <= maxMargin")
          check(type(ev.minSource) == "string" and type(ev.maxSource) == "string",
            tc.name .. ": minSource/maxSource present")
          check(type(ev.cp) == "table" and type(ev.ep) == "table", tc.name .. ": cp/ep present")
        end
      end
    end
  end
end

-- ── 3. Healer parity, Spirit unmeasured handling, and upside asymmetry ───────
if type(Healer.prepareScorer) == "function" then
  local cases = {
    {
      name = "Healer Holy Paladin raid (measured Spirit)",
      spec = { class = "PALADIN", weightsKey = "holy", level = 60, context = "raid" },
      totals = healerTotals(60, { spiritSlope = 0.25 }),
      mode = nil,
      expectSpirit = true,
      cand = { Healing = 48, Intellect = 24, Crit = 28, MP5 = 12, Spirit = 14 },
      eq   = { SpellPower = 26, Intellect = 16, Haste = 10, Spirit = 6 },
    },
    {
      name = "Healer Holy Priest dungeon sub-60 (measured Spirit, negative delta)",
      spec = { class = "PRIEST", weightsKey = "holy", level = 48, context = "dungeon" },
      totals = healerTotals(48, { manaPool = 3600, bonusHealing = 220, spiritSlope = 0.30 }),
      mode = { unmeasured = true },
      expectSpirit = true,
      cand = { Healing = 14, Spirit = 6 },
      eq   = { Healing = 42, Intellect = 20, Spirit = 18, MP5 = 10, Crit = 14 },
    },
    {
      -- Bloom ruling (Dec 22, 2026): resto druid Spirit is priced by the
      -- Bloom leg even with no measured regen slope, so pricedWords.Spirit
      -- is true here (this case's pair itself moves no Spirit).
      name = "Healer Resto Druid leveling (no spiritSlope, Bloom-priced Spirit)",
      spec = { class = "DRUID", weightsKey = "resto", level = 60 },
      totals = healerTotals(60, { spiritSlope = nil }),
      mode = nil,
      expectSpirit = true,
      cand = { Healing = 36, MP5 = 10, Intellect = 16 },
      eq   = { Healing = 22, Haste = 10, Crit = 14 },
    },
  }

  for _, tc in ipairs(cases) do
    local scorer, err, cause = Healer.prepareScorer(tc.spec, tc.totals, tc.mode)
    check(type(scorer) == "table", "Healer.prepareScorer succeeded for " .. tc.name .. " (" .. tostring(err) .. "/" .. tostring(cause) .. ")")
    if type(scorer) == "table" then
      local zeroM, zeroMeta = scorer.scoreDelta({})
      check(near(zeroM, scorer.baseM, 1e-12), tc.name .. ": scoreDelta({}) == baseM")
      check(type(zeroMeta) == "table" and type(zeroMeta.healTerm) == "number", tc.name .. ": meta present")

      for _, w in ipairs({ "Healing", "SpellPower", "Intellect", "MP5", "Crit", "Haste" }) do
        check(scorer.pricedWords[w] == true, tc.name .. ": pricedWords[" .. w .. "] == true")
      end
      check((scorer.pricedWords.Spirit == true) == tc.expectSpirit,
        tc.name .. ": pricedWords.Spirit matches measured spiritSlope")

      local net = netDiff(tc.cand, tc.eq)
      local scoreM = scorer.scoreDelta(net)
      local j = Healer.judge(tc.cand, tc.eq, tc.spec, tc.totals, tc.mode)
      check(type(j) == "table", tc.name .. ": Healer.judge succeeded")
      if type(j) == "table" then
        local marginFromScore = (scoreM - scorer.baseM) / scorer.baseM
        check(near(marginFromScore, j.margin, 1e-12),
          tc.name .. ": scoreDelta margin matches judge.margin (" .. tostring(marginFromScore) .. " vs " .. tostring(j.margin) .. ")")

        local ev = scorer.evaluateDelta(net)
        check(type(ev) == "table", tc.name .. ": evaluateDelta returns table")
        if type(ev) == "table" then
          check(ev.context == j.context, tc.name .. ": evaluateDelta context matches")
          check(near(ev.margin, j.margin, 1e-12), tc.name .. ": evaluateDelta margin matches judge.margin")
          check(near(ev.band, j.band, 1e-12), tc.name .. ": evaluateDelta band matches judge.band")
          check(ev.bandSource == j.bandSource, tc.name .. ": evaluateDelta bandSource matches")
          check(ev.minMargin <= ev.margin + 1e-15 and ev.maxMargin >= ev.margin - 1e-15,
            tc.name .. ": minMargin <= margin <= maxMargin")
          check(type(ev.minSource) == "string" and type(ev.maxSource) == "string",
            tc.name .. ": minSource/maxSource present")
          check(type(ev.cp) == "table" and type(ev.ep) == "table", tc.name .. ": cp/ep present")
        end
      end
    end
  end

  -- Healer Spirit unmeasured with mode = { unmeasured = true } (PRIEST.disc;
  -- PRIEST.holy now prices spPerSpirit throughput per PRI-01)
  do
    local spec = { class = "PRIEST", weightsKey = "disc", level = 60, context = "raid" }
    local tot = healerTotals(60, { spiritSlope = nil })
    local scorer = Healer.prepareScorer(spec, tot, { unmeasured = true })
    check(type(scorer) == "table", "Healer unmeasured Spirit: prepareScorer succeeds")
    if type(scorer) == "table" then
      check(scorer.spiritUnmeasured == true, "Healer unmeasured Spirit: spiritUnmeasured == true")
      check(scorer.pricedWords.Spirit == nil, "Healer unmeasured Spirit: Spirit omitted from pricedWords")
      local mSpirit = scorer.scoreDelta({ Spirit = 20 })
      check(near(mSpirit, scorer.baseM, 1e-12), "Healer unmeasured Spirit: { Spirit = 20 } scores as baseM")
      local evSpirit = scorer.evaluateDelta({ Spirit = 20 })
      check(type(evSpirit) == "table" and near(evSpirit.margin, 0, 1e-12),
        "Healer unmeasured Spirit: evaluateDelta({ Spirit = 20 }) succeeds with margin 0")

      local j = Healer.judge({ Healing = 24, Spirit = 20 }, {}, spec, tot, { unmeasured = true })
      local ev = scorer.evaluateDelta({ Healing = 24, Spirit = 20 })
      check(type(j) == "table" and type(ev) == "table" and near(ev.margin, j.margin, 1e-12) and near(ev.band, j.band, 1e-12),
        "Healer unmeasured Spirit: combined Healing+Spirit matches H.judge")
    end

    -- Without unmeasured flag, Spirit move refuses with spirit_slope_unmeasured
    local strictScorer = Healer.prepareScorer(spec, tot)
    check(type(strictScorer) == "table", "Healer strict Spirit: prepareScorer succeeds")
    if type(strictScorer) == "table" then
      local ms, whyS, causeS = strictScorer.scoreDelta({ Spirit = 20 })
      check(ms == nil and causeS == "spirit_slope_unmeasured" and type(whyS) == "string",
        "Healer strict Spirit: scoreDelta refuses with spirit_slope_unmeasured")
      local evs, whyE, causeE = strictScorer.evaluateDelta({ Spirit = 20 })
      check(evs == nil and causeE == "spirit_slope_unmeasured" and type(whyE) == "string",
        "Healer strict Spirit: evaluateDelta refuses with spirit_slope_unmeasured")
    end
  end

  -- Healer upside asymmetry crossing cTime == cMana (fightScale upside!)
  do
    -- Resto Shaman dungeon: fightLength = 30, window = 30, castTime = 2.5, cost60 = 420.
    -- cTime = 12.0. manaPool = 3900, regenCasting = 38 => bMana = 5040 => cMana = 12.0 == cTime.
    -- (tidalFocusRank = 0, waterShieldRank = 0 to hold the exact synthetic ridge.)
    local spec = { class = "SHAMAN", weightsKey = "resto", level = 60, context = "dungeon", tidalFocusRank = 0, waterShieldRank = 0 }
    local tot = healerTotals(60, { manaPool = 3900, bonusHealing = 400, crit = 10, haste = 0, regenCasting = 38 })
    local scorer = Healer.prepareScorer(spec, tot)
    check(type(scorer) == "table", "Healer asymmetry: prepareScorer succeeds")
    if type(scorer) == "table" then
      check(near(scorer.baseMeta.cTime, scorer.baseMeta.cMana, 1e-12),
        "Healer asymmetry: baseline sits at cTime == cMana")
      local ev = scorer.evaluateDelta({ Healing = 20, MP5 = 150 })
      check(type(ev) == "table", "Healer asymmetry: evaluateDelta succeeds")
      if type(ev) == "table" then
        check(ev.margin > 0.005, "Healer asymmetry: nominal margin > 0.005 (got " .. tostring(ev.margin) .. ")")
        check(ev.minMargin > 0.005, "Healer asymmetry: minMargin > 0.005 (got " .. tostring(ev.minMargin) .. ")")
        check(ev.band > ev.margin, "Healer asymmetry: band > margin (" .. tostring(ev.band) .. " vs " .. tostring(ev.margin) .. ")")
        check(ev.maxMargin > ev.margin + 0.05 and ev.maxSource == "fight length long",
          "Healer asymmetry: maxSource is fight length long with large upside (" .. tostring(ev.maxSource) .. ")")
      end
    end
  end
end

-- ── 4. Refusal paths fail closed across all 3 models ─────────────────────────
do
  -- Physical refusals
  if type(Physical.prepareScorer) == "function" then
    local s, why, cause = Physical.prepareScorer({ class = "MAGE", weightsKey = "fire", level = 60 }, physTotals(60))
    check(s == nil and cause == "not_physical_spec" and type(why) == "string", "Physical refuses non-physical spec")

    s, why, cause = Physical.prepareScorer({ class = "WARRIOR", weightsKey = "arms", level = 60 }, nil)
    check(s == nil and cause == "no_totals", "Physical refuses nil totals")

    s, why, cause = Physical.prepareScorer({ class = "WARRIOR", weightsKey = "arms", level = 60 }, { secret = true })
    check(s == nil and cause == "secret_totals", "Physical refuses secret totals")

    s, why, cause = Physical.prepareScorer({ class = "WARRIOR", weightsKey = "arms", level = 60 }, { physical = { attackPower = 500 } })
    check(s == nil and cause == "incomplete_totals", "Physical refuses incomplete totals")

    local okScorer = Physical.prepareScorer({ class = "WARRIOR", weightsKey = "arms", level = 60 }, physTotals(60))
    local evBad, badWhy, badCause = okScorer.evaluateDelta({ WeaponDps = -9999 })
    check(evBad == nil and badCause == "no_output" and type(badWhy) == "string", "Physical evaluateDelta refuses non-positive output (no_output)")
  end

  -- Caster refusals
  if type(Caster.prepareScorer) == "function" then
    local s, why, cause = Caster.prepareScorer({ class = "WARRIOR", weightsKey = "arms", level = 60 }, casterTotals(60))
    check(s == nil and cause == "not_caster_spec" and type(why) == "string", "Caster refuses non-caster spec")

    s, why, cause = Caster.prepareScorer({ class = "MAGE", weightsKey = "fire", level = 60 }, nil)
    check(s == nil and cause == "no_totals", "Caster refuses nil totals")

    s, why, cause = Caster.prepareScorer({ class = "MAGE", weightsKey = "fire", level = 60 }, { secret = true })
    check(s == nil and cause == "secret_totals", "Caster refuses secret totals")

    s, why, cause = Caster.prepareScorer({ class = "MAGE", weightsKey = "fire", level = 60 }, { caster = { spellPower = 200 } })
    check(s == nil and cause == "incomplete_totals", "Caster refuses incomplete totals")
  end

  -- Healer refusals
  if type(Healer.prepareScorer) == "function" then
    local s, why, cause = Healer.prepareScorer({ class = "WARRIOR", weightsKey = "arms", level = 60 }, healerTotals(60))
    check(s == nil and cause == "not_healer_spec" and type(why) == "string", "Healer refuses non-healer spec")

    s, why, cause = Healer.prepareScorer({ class = "PALADIN", weightsKey = "holy", level = 60 }, nil)
    check(s == nil and cause == "no_totals", "Healer refuses nil totals")

    s, why, cause = Healer.prepareScorer({ class = "PALADIN", weightsKey = "holy", level = 60 }, { secret = true })
    check(s == nil and cause == "secret_totals", "Healer refuses secret totals")

    s, why, cause = Healer.prepareScorer({ class = "PALADIN", weightsKey = "holy", level = 60 }, { healer = { manaPool = 5000 } })
    check(s == nil and cause == "incomplete_totals", "Healer refuses incomplete totals")
  end
end

print(string.format("best_set_prepare_scorer_dps_healer_spec: %d/%d checks passed", checks - failed, checks))
os.exit(failed == 0 and 0 or 1)
