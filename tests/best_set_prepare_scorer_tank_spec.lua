-- best_set_prepare_scorer_tank_spec.lua — Best in Bags v2 §3 & §6:
-- Tank.prepareScorer and Threat.prepareScorer parity, behavior, and fail-closed refusals.
--
-- Run from the repo root:  lua5.1 tests/best_set_prepare_scorer_tank_spec.lua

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
local Tank = assert(loadfile(MODELS .. "Tank.lua"))("MightiePack", pkg)
local Threat = assert(loadfile(MODELS .. "Threat.lua"))("MightiePack", pkg)

check(type(Tank.prepareScorer) == "function", "setup: Tank.prepareScorer exists")
check(type(Threat.prepareScorer) == "function", "setup: Threat.prepareScorer exists")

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

local function tankTotals(lv, opts)
  opts = opts or {}
  local rr = lv / 47
  return {
    level = lv,
    hpPerStamina = 15,
    tank = {
      hpMax = opts.hpMax or (15 * 190 * rr),
      armor = opts.armor or (3100 * rr),
      defense = opts.defense or (5 * lv),
      dodge = opts.dodge or ((75 * rr) / (20 * lv / 60)),
      parry = opts.parry or 5.0,
      blockChance = opts.blockChance or 5.0,
      blockValue = opts.blockValue or (0.9 * lv),
      hpPerStamina = 15,
      level = lv,
      spellPower = opts.spellPower,
      bonusHealing = opts.bonusHealing,
    },
  }
end

local function palThreatTotals(lv)
  local rr = lv / 47
  return {
    level = lv,
    bonusDamage = 159 * rr,
    bonusHealing = 200 * rr,
    crit = 5 + (130 * rr) / (59.9 * (lv / 60)),
    meleeCrit = 5 + (75 * rr) / 20,
    hit = 0,
    stats = {
      Strength = 170 * rr,
      Agility = 75 * rr,
      Stamina = 190 * rr,
      Intellect = 130 * rr,
      Spirit = 95 * rr,
      Armor = 3100 * rr,
    },
    tank = {
      blockChance = (lv >= 60) and 16 or 5,
    },
  }
end

local function warThreatTotals(lv)
  local rr = lv / 47
  return {
    level = lv,
    threat = {
      attackPower = 2 * 170 * rr,
      weaponDps = 50 * (lv / 60),
      weaponSpeed = 2.0,
      crit = 5 + (75 * rr) / (20 * (lv / 60)),
      hit = 2,
      expertise = 1,
      blockValue = 25 * (lv / 60),
      strength = 170 * rr,
      agility = 75 * rr,
      level = lv,
    },
  }
end

local function bearThreatTotals(lv)
  local rr = lv / 47
  return {
    level = lv,
    threat = {
      attackPower = 2 * 170 * rr + 3 * lv + 0.5 * lv * 3,
      weaponDps = 50 * (lv / 60),
      crit = 5 + (75 * rr) / (20 * (lv / 60)) + 6 + 3,
      hit = 2,
      expertise = 1,
      strength = 170 * rr,
      agility = 75 * rr,
      level = lv,
    },
  }
end

-- ── 1. Tank parity & behaviour across Paladin AM1, Warrior, Bear ───────────
do
  local cases = {
    {
      name = "Paladin AM1 dungeon",
      spec = { class = "PALADIN", weightsKey = "prot", level = 48, context = "dungeon" },
      totals = tankTotals(48, { spellPower = 140, bonusHealing = 180 }),
      mode = { am1 = true },
      cand = { Stamina = 22, Armor = 420, BonusArmor = 40, Defense = 12, Dodge = 12, Parry = 15, Block = 18, BlockChance = 10, Strength = 10, SpellPower = 25, HolyPower = 5, SpellDamage = 10 },
      eq   = { Stamina = 15, Armor = 310, Defense = 6, Agility = 10, Block = 10, SpellPower = 12 },
      expectSof = true,
      expectShield = true,
    },
    {
      name = "Paladin AM1 sub-10 (no SoF)",
      spec = { class = "PALADIN", weightsKey = "prot", level = 8, context = "leveling" },
      totals = tankTotals(8),
      mode = { am1 = true },
      cand = { Stamina = 6, Armor = 110, Strength = 4 },
      eq   = { Stamina = 3, Armor = 80 },
      expectSof = false,
      expectShield = true,
    },
    {
      name = "Warrior raid",
      spec = { class = "WARRIOR", weightsKey = "prot_defensive", level = 60, context = "raid" },
      totals = tankTotals(60, { defense = 425 }),
      mode = { am1 = true },
      cand = { Stamina = 30, Armor = 600, Defense = 15, Dodge = 24, Parry = 15, Block = 25, BlockChance = 10, Agility = 12, Strength = 15 },
      eq   = { Stamina = 22, Armor = 500, Defense = 8, Block = 15, Agility = 18 },
      expectSof = false,
      expectShield = true,
    },
    {
      name = "Bear leveling (default context)",
      spec = { class = "DRUID", weightsKey = "feral_bear", level = 60 },
      totals = tankTotals(60),
      mode = nil,
      cand = { Stamina = 28, Armor = 950, BonusArmor = 120, Defense = 10, Dodge = 24, Agility = 18 },
      eq   = { Stamina = 20, Armor = 700, Defense = 5, Agility = 12 },
      expectSof = false,
      expectShield = false,
    },
    {
      name = "Paladin AM1 negative net delta (loss trade)",
      spec = { class = "PALADIN", weightsKey = "prot_offensive", level = 60, context = "dungeon" },
      totals = tankTotals(60, { spellPower = 180 }),
      mode = { am1 = true },
      cand = { Stamina = 10, Armor = 250, SpellPower = 10 },
      eq   = { Stamina = 28, Armor = 500, Defense = 10, Block = 20, SpellPower = 25 },
      expectSof = true,
      expectShield = true,
    },
  }

  for _, tc in ipairs(cases) do
    local scorer, err, cause = Tank.prepareScorer(tc.spec, tc.totals, tc.mode)
    check(type(scorer) == "table", "Tank.prepareScorer succeeded for " .. tc.name .. " (err=" .. tostring(err) .. ", cause=" .. tostring(cause) .. ")")
    if type(scorer) == "table" then
      local zeroM, zeroMeta = scorer.scoreDelta({})
      check(near(zeroM, scorer.baseM, 1e-12), tc.name .. ": scoreDelta({}) == baseM")
      check(type(zeroMeta) == "table" and type(zeroMeta.eh) == "number" and type(zeroMeta.ttd) == "number" and type(zeroMeta.critTakenPct) == "number",
        tc.name .. ": scoreDelta returns meta with eh/ttd/critTakenPct")

      check(type(scorer.pricedWords) == "table", tc.name .. ": pricedWords present")
      check(scorer.pricedWords.Stamina == true and scorer.pricedWords.Armor == true and scorer.pricedWords.BonusArmor == true,
        tc.name .. ": pricedWords has base tank stats")
      check((scorer.pricedWords.Block == true) == tc.expectShield,
        tc.name .. ": pricedWords Block matches shield profile")
      check((scorer.pricedWords.Parry == true) == tc.expectShield,
        tc.name .. ": pricedWords Parry matches shield profile")
      check((scorer.pricedWords.SpellPower == true) == tc.expectSof,
        tc.name .. ": pricedWords SpellPower matches SoF active")
      check((scorer.pricedWords.HolyPower == true) == tc.expectSof,
        tc.name .. ": pricedWords HolyPower matches SoF active")
      check((scorer.pricedWords.SpellDamage == true) == tc.expectSof,
        tc.name .. ": pricedWords SpellDamage matches SoF active")

      local net = netDiff(tc.cand, tc.eq)
      local scoreM = scorer.scoreDelta(net)
      local j = Tank.judge(tc.cand, tc.eq, tc.spec, tc.totals, tc.mode)
      check(type(j) == "table", tc.name .. ": Tank.judge succeeded")
      if type(j) == "table" then
        local marginFromScore = (scoreM - scorer.baseM) / scorer.baseM
        check(near(marginFromScore, j.margin, 1e-12),
          tc.name .. ": scoreDelta margin matches judge.margin (" .. tostring(marginFromScore) .. " vs " .. tostring(j.margin) .. ")")

        local ev = scorer.evaluateDelta(net)
        check(type(ev) == "table", tc.name .. ": evaluateDelta returns table")
        if type(ev) == "table" then
          check(ev.context == j.context, tc.name .. ": evaluateDelta context matches")
          check(near(ev.margin, j.margin, 1e-12),
            tc.name .. ": evaluateDelta margin matches judge.margin")
          check(near(ev.band, j.band, 1e-12),
            tc.name .. ": evaluateDelta band matches judge.band (" .. tostring(ev.band) .. " vs " .. tostring(j.band) .. ")")
          check(ev.bandSource == j.bandSource, tc.name .. ": evaluateDelta bandSource matches")
          check(type(ev.minMargin) == "number" and type(ev.maxMargin) == "number",
            tc.name .. ": minMargin/maxMargin are numbers")
          check(ev.minMargin <= ev.margin + 1e-15 and ev.maxMargin >= ev.margin - 1e-15,
            tc.name .. ": minMargin <= margin <= maxMargin")
          check(type(ev.minSource) == "string" and type(ev.maxSource) == "string",
            tc.name .. ": minSource/maxSource present")
          check(type(ev.cp) == "table" and type(ev.ep) == "table",
            tc.name .. ": cp/ep present")
        end
      end
    end
  end
end

-- ── 2. Tank crit-cliff upside asymmetry ────────────────────────────────────
do
  -- Baseline below L63 440 defense cap (defense = 340 -> 4.0% crit taken).
  -- Trade +100 Defense (reaches 440 cap!) at a Stamina/Armor cost so nominal
  -- margin is modest (> 0.5%) while critSpikeHigh = 2.25 creates a huge
  -- upside spread (maxMargin >> margin, band > margin) yet minMargin > 0.005.
  local spec = { class = "WARRIOR", weightsKey = "prot", level = 60, context = "raid" }
  local totals = tankTotals(60, { defense = 340, hpMax = 5000, armor = 6000 })
  local scorer = Tank.prepareScorer(spec, totals)
  check(type(scorer) == "table", "crit-cliff: prepareScorer succeeds")
  if type(scorer) == "table" then
    local ev = scorer.evaluateDelta({ Defense = 100, Stamina = -20, Armor = -500 })
    check(type(ev) == "table", "crit-cliff: evaluateDelta succeeds")
    if type(ev) == "table" then
      check(ev.margin > 0.005, "crit-cliff: nominal margin > 0.005 (got " .. tostring(ev.margin) .. ")")
      check(ev.minMargin > 0.005, "crit-cliff: minMargin > 0.005 (got " .. tostring(ev.minMargin) .. ")")
      check(ev.maxMargin > ev.margin + 0.015, "crit-cliff: maxMargin >> margin (" .. tostring(ev.maxMargin) .. " vs " .. tostring(ev.margin) .. ")")
      check(ev.maxSource == "crit spike risk high", "crit-cliff: maxSource is crit spike risk high (got " .. tostring(ev.maxSource) .. ")")
    end
  end
end

-- ── 3. Threat parity & behaviour across Paladin, Warrior, Bear ─────────────
do
  local cases = {
    {
      name = "Threat Paladin dungeon",
      kit = "prot_paladin",
      bracket = "45-49",
      spec = { class = "PALADIN", weightsKey = "prot", level = 48, context = "dungeon" },
      totals = palThreatTotals(48),
      cand = { SpellPower = 24, HolyPower = 6, SpellDamage = 10, Intellect = 14, Crit = 14, Hit = 10, Strength = 12, AttackPower = 20, Agility = 10, BlockChance = 5, Defense = 10 },
      eq   = { SpellPower = 12, Intellect = 10, Strength = 18, Agility = 15, BlockChance = 10 },
      expectWords = { "SpellPower", "HolyPower", "SpellDamage", "Intellect", "Crit", "Hit", "Strength", "AttackPower", "Agility", "BlockChance", "Defense" },
    },
    {
      name = "Threat Paladin negative delta (leveling)",
      kit = "prot_paladin",
      bracket = "60",
      spec = { class = "PALADIN", weightsKey = "prot_offensive", level = 60, context = "leveling" },
      totals = palThreatTotals(60),
      cand = { SpellPower = 10, Strength = 8 },
      eq   = { SpellPower = 35, Strength = 20, Crit = 14, Hit = 10 },
      expectWords = { "SpellPower", "Hit" },
    },
    {
      name = "Threat Warrior raid",
      kit = "prot_warrior",
      bracket = "60",
      spec = { class = "WARRIOR", weightsKey = "prot", level = 60, context = "raid" },
      totals = warThreatTotals(60),
      cand = { Strength = 24, Agility = 16, AttackPower = 32, Hit = 10, Crit = 14, Expertise = 2, Block = 25 },
      eq   = { Strength = 15, Agility = 20, AttackPower = 10, Crit = 28, Block = 10 },
      expectWords = { "Strength", "Agility", "AttackPower", "Hit", "Crit", "Expertise", "Block" },
    },
    {
      name = "Threat Warrior negative delta (default context)",
      kit = "prot_warrior",
      bracket = "45-49",
      spec = { class = "WARRIOR", weightsKey = "prot_defensive", level = 48 },
      totals = warThreatTotals(48),
      cand = { Strength = 8, Block = 10 },
      eq   = { Strength = 20, AttackPower = 24, Hit = 10, Expertise = 2 },
      expectWords = { "Strength", "Expertise", "Block" },
    },
    {
      name = "Threat Bear dungeon",
      kit = "prot_bear",
      bracket = "60",
      spec = { class = "DRUID", weightsKey = "feral_bear", level = 60, context = "dungeon" },
      totals = bearThreatTotals(60),
      cand = { Strength = 26, Agility = 22, AttackPower = 30, FeralAttackPower = 45, Hit = 10, Crit = 14, Expertise = 2 },
      eq   = { Strength = 18, Agility = 14, AttackPower = 18, FeralAttackPower = 20, Crit = 28 },
      expectWords = { "Strength", "Agility", "AttackPower", "FeralAttackPower", "Hit", "Crit", "Expertise" },
    },
    {
      name = "Threat Bear negative delta (raid)",
      kit = "prot_bear",
      bracket = "45-49",
      spec = { class = "DRUID", weightsKey = "feral_bear_offensive", level = 48, context = "raid" },
      totals = bearThreatTotals(48),
      cand = { Agility = 10, FeralAttackPower = 15 },
      eq   = { Strength = 24, Agility = 20, FeralAttackPower = 40, Hit = 10, Expertise = 2 },
      expectWords = { "Strength", "FeralAttackPower", "Expertise" },
    },
  }

  for _, tc in ipairs(cases) do
    local scorer, err, cause = Threat.prepareScorer(tc.spec, tc.totals)
    check(type(scorer) == "table", "Threat.prepareScorer succeeded for " .. tc.name .. " (err=" .. tostring(err) .. ", cause=" .. tostring(cause) .. ")")
    if type(scorer) == "table" then
      check(scorer.kit == tc.kit, tc.name .. ": kit matches " .. tc.kit)
      check(scorer.bracket == tc.bracket, tc.name .. ": bracket matches " .. tc.bracket)
      check(type(scorer.stamp) == "table", tc.name .. ": stamp is table")

      local zeroM, zeroMeta = scorer.scoreDelta({})
      check(near(zeroM, scorer.baseM, 1e-12), tc.name .. ": scoreDelta({}) == baseM")
      check(type(zeroMeta) == "table", tc.name .. ": scoreDelta returns terms meta")

      check(type(scorer.pricedWords) == "table", tc.name .. ": pricedWords present")
      for _, w in ipairs(tc.expectWords) do
        check(scorer.pricedWords[w] == true, tc.name .. ": pricedWords[" .. w .. "] == true")
      end

      local net = netDiff(tc.cand, tc.eq)
      local scoreM = scorer.scoreDelta(net)
      local j = Threat.judge(tc.cand, tc.eq, tc.spec, tc.totals)
      check(type(j) == "table", tc.name .. ": Threat.judge succeeded")
      if type(j) == "table" then
        local marginFromScore = (scoreM - scorer.baseM) / scorer.baseM
        check(near(marginFromScore, j.margin, 1e-12),
          tc.name .. ": scoreDelta margin matches judge.margin (" .. tostring(marginFromScore) .. " vs " .. tostring(j.margin) .. ")")

        local ev = scorer.evaluateDelta(net)
        check(type(ev) == "table", tc.name .. ": evaluateDelta returns table")
        if type(ev) == "table" then
          check(ev.context == j.context, tc.name .. ": evaluateDelta context matches (" .. tostring(ev.context) .. " vs " .. tostring(j.context) .. ")")
          check(ev.kit == tc.kit, tc.name .. ": evaluateDelta kit matches")
          check(ev.bracket == tc.bracket, tc.name .. ": evaluateDelta bracket matches")
          check(near(ev.margin, j.margin, 1e-12),
            tc.name .. ": evaluateDelta margin matches judge.margin")
          check(near(ev.band, j.band, 1e-12),
            tc.name .. ": evaluateDelta band matches judge.band (" .. tostring(ev.band) .. " vs " .. tostring(j.band) .. ")")
          check(ev.bandSource == j.bandSource, tc.name .. ": evaluateDelta bandSource matches")
          check(type(ev.minMargin) == "number" and type(ev.maxMargin) == "number",
            tc.name .. ": minMargin/maxMargin are numbers")
          check(ev.minMargin <= ev.margin + 1e-15 and ev.maxMargin >= ev.margin - 1e-15,
            tc.name .. ": minMargin <= margin <= maxMargin")
          check(type(ev.minSource) == "string" and type(ev.maxSource) == "string",
            tc.name .. ": minSource/maxSource present")
          check(type(ev.cp) == "table" and type(ev.ep) == "table",
            tc.name .. ": cp/ep present")
        end
      end
    end
  end
end

-- ── 4. Refusal paths fail closed ───────────────────────────────────────────
do
  -- Tank refusals
  local s, why, cause = Tank.prepareScorer({ class = "PALADIN", weightsKey = "holy", level = 60 }, tankTotals(60))
  check(s == nil and cause == "not_tank_spec" and type(why) == "string", "Tank.prepareScorer refuses non-tank spec (not_tank_spec)")

  s, why, cause = Tank.prepareScorer({ class = "PALADIN", weightsKey = "prot", level = 60 }, nil)
  check(s == nil and cause == "no_totals", "Tank.prepareScorer refuses nil totals (no_totals)")

  s, why, cause = Tank.prepareScorer({ class = "PALADIN", weightsKey = "prot", level = 60 }, { secret = true })
  check(s == nil and cause == "secret_totals", "Tank.prepareScorer refuses secret totals (secret_totals)")

  s, why, cause = Tank.prepareScorer({ class = "PALADIN", weightsKey = "prot", level = 60 }, { tank = { hpMax = 5000, armor = 3000 } })
  check(s == nil and cause == "incomplete_totals", "Tank.prepareScorer refuses incomplete tank totals (incomplete_totals)")

  -- Threat refusals (all 3 kits covered on totals checks)
  local ts, twhy, tcause = Threat.prepareScorer({ class = "MAGE", weightsKey = "frost", level = 60 }, palThreatTotals(60))
  check(ts == nil and tcause == "not_threat_spec" and type(twhy) == "string", "Threat.prepareScorer refuses non-threat spec (not_threat_spec)")

  ts, twhy, tcause = Threat.prepareScorer({ class = "PALADIN", weightsKey = "prot", level = 60 }, nil)
  check(ts == nil and tcause == "no_totals", "Threat.prepareScorer Paladin refuses nil totals (no_totals)")

  ts, twhy, tcause = Threat.prepareScorer({ class = "WARRIOR", weightsKey = "prot", level = 60 }, { secret = true })
  check(ts == nil and tcause == "secret_totals", "Threat.prepareScorer Warrior refuses secret totals (secret_totals)")

  ts, twhy, tcause = Threat.prepareScorer({ class = "DRUID", weightsKey = "feral_bear", level = 60 }, { threat = { crit = 10 } })
  check(ts == nil and tcause == "incomplete_totals", "Threat.prepareScorer Bear refuses incomplete totals (incomplete_totals)")

  ts, twhy, tcause = Threat.prepareScorer({ class = "PALADIN", weightsKey = "prot", level = 60 }, { crit = 5 })
  check(ts == nil and tcause == "incomplete_totals", "Threat.prepareScorer Paladin refuses incomplete totals (incomplete_totals)")

  -- Threat no_band refusal when sheet is invalid/undeclared
  local savedSheet = Threat.SHEETS["60"]
  Threat.SHEETS["60"] = nil
  ts, twhy, tcause = Threat.prepareScorer({ class = "PALADIN", weightsKey = "prot", level = 60 }, palThreatTotals(60))
  Threat.SHEETS["60"] = savedSheet
  check(ts == nil and tcause == "no_band", "Threat.prepareScorer refuses undeclared sheet (no_band)")
end

-- ── 5. Shield-gated ohIsShield support (Task 1) ────────────────────────────
do
  local function isFinite(v)
    return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
  end

  local function palThreatTotalsWithBC(lv, bc)
    local t = palThreatTotals(lv)
    t.tank.blockChance = bc
    return t
  end

  local function warThreatTotals2H(lv, speed, dps, bv)
    local t = warThreatTotals(lv)
    t.threat.weaponSpeed = speed
    t.threat.weaponDps = dps
    t.threat.blockValue = bv
    return t
  end

  -- 5a. Snapshot default scorer baselines before any baseOhIsShield=false calls
  --     to verify ZERO_DELTA / ZERO_WARRIOR_DELTA are never mutated.
  local palTankSpec60 = { class = "PALADIN", weightsKey = "prot", level = 60, context = "dungeon" }
  local palTankTotals60 = tankTotals(60, { blockChance = 16, blockValue = 85, spellPower = 180, weaponSpeed = 3.6 })
  local palTankDefaultBefore = Tank.prepareScorer(palTankSpec60, palTankTotals60, { am1 = true, modeledWeapon = true, wornWeapon = { dps = 67, speed = 3.6 } })
  check(type(palTankDefaultBefore) == "table", "ohIsShield: Paladin Tank default baseline created")

  local palThreatDefaultBefore = Threat.prepareScorer(palTankSpec60, palThreatTotalsWithBC(60, 16), { modeledWeapon = true, wornWeapon = { dps = 67, speed = 3.6 } })
  check(type(palThreatDefaultBefore) == "table", "ohIsShield: Paladin Threat default baseline created")

  local warSpec60 = { class = "WARRIOR", weightsKey = "prot", level = 60, context = "dungeon" }
  local warThreatDefaultBefore = Threat.prepareScorer(warSpec60, warThreatTotals2H(60, 3.6, 67, 55), { modeledWeapon = true, wornWeapon = { dps = 67, speed = 3.6 } })
  check(type(warThreatDefaultBefore) == "table", "ohIsShield: Warrior Threat default baseline created")

  -- 5b. Paladin Tank.prepareScorer with baseOhIsShield = false
  local palTank2H = Tank.prepareScorer(palTankSpec60, palTankTotals60, {
    am1 = true,
    modeledWeapon = true,
    wornWeapon = { dps = 67, speed = 3.6 },
    baseOhIsShield = false,
  })
  check(type(palTank2H) == "table", "ohIsShield: Paladin Tank baseOhIsShield=false prepared")
  if type(palTank2H) == "table" then
    local baseM, baseMeta = palTank2H.scoreDelta({})
    check(near(baseM, palTank2H.baseM, 1e-12), "ohIsShield pal tank: scoreDelta({}) == baseM")
    check(near(palTank2H.baseMeta.blockTerm, 1.0, 1e-12),
      "ohIsShield pal tank: baseMeta.blockTerm == 1.0 even with blockChance=16/bv=85 (got " .. tostring(palTank2H.baseMeta.blockTerm) .. ")")
    check(near(palTank2H.baseMeta.absorbTerm, 1.0, 1e-12),
      "ohIsShield pal tank: baseMeta.absorbTerm == 1.0 even with blockChance=16/bv=85 (got " .. tostring(palTank2H.baseMeta.absorbTerm) .. ")")
    check(near(baseMeta.blockTerm, 1.0, 1e-12) and near(baseMeta.absorbTerm, 1.0, 1e-12),
      "ohIsShield pal tank: scoreDelta({}) meta blockTerm/absorbTerm == 1.0")

    local shieldEv = palTank2H.evaluateDelta({
      Armor = 2000, Block = 55, WeaponDps = -17, WeaponSpeed = -1.6,
      _weaponCfg = { ohIsShield = true },
    })
    check(type(shieldEv) == "table", "ohIsShield pal tank: shield evaluateDelta returns table")
    if type(shieldEv) == "table" then
      check(shieldEv.cp.blockTerm > 1.0,
        "ohIsShield pal tank: shield cp.blockTerm > 1.0 (got " .. tostring(shieldEv.cp.blockTerm) .. ")")
      check(shieldEv.cp.absorbTerm > 1.0,
        "ohIsShield pal tank: shield cp.absorbTerm > 1.0 (got " .. tostring(shieldEv.cp.absorbTerm) .. ")")
      check(isFinite(shieldEv.margin) and isFinite(shieldEv.minMargin) and shieldEv.minMargin > 0.10,
        "ohIsShield pal tank: shield minMargin > 0.10 (got " .. tostring(shieldEv.minMargin) .. ")")
      check(isFinite(shieldEv.band) and shieldEv.band > 0,
        "ohIsShield pal tank: shield band > 0 (got " .. tostring(shieldEv.band) .. ")")
      local sawSwingOrSof = (shieldEv.bandSource and (shieldEv.bandSource:find("boss swing") or shieldEv.bandSource:find("SoF")))
        or (shieldEv.minSource and (shieldEv.minSource:find("boss swing") or shieldEv.minSource:find("SoF")))
        or (shieldEv.maxSource and (shieldEv.maxSource:find("boss swing") or shieldEv.maxSource:find("SoF")))
      check(sawSwingOrSof ~= nil,
        "ohIsShield pal tank: shield perturbations include boss swing or SoF (band=" .. tostring(shieldEv.bandSource)
          .. ", min=" .. tostring(shieldEv.minSource) .. ", max=" .. tostring(shieldEv.maxSource) .. ")")
    end

    local noShieldEv = palTank2H.evaluateDelta({
      Armor = 200, Intellect = 10,
      _weaponCfg = { ohIsShield = false },
    })
    check(type(noShieldEv) == "table", "ohIsShield pal tank: holdable evaluateDelta returns table")
    if type(noShieldEv) == "table" then
      check(near(noShieldEv.cp.blockTerm, 1.0, 1e-12),
        "ohIsShield pal tank: holdable cp.blockTerm == 1.0 (got " .. tostring(noShieldEv.cp.blockTerm) .. ")")
      check(near(noShieldEv.cp.absorbTerm, 1.0, 1e-12),
        "ohIsShield pal tank: holdable cp.absorbTerm == 1.0 (got " .. tostring(noShieldEv.cp.absorbTerm) .. ")")
    end
  end

  -- Live 2H totals with blockChance=0, blockValue=0
  local palTankLive0 = Tank.prepareScorer(palTankSpec60, tankTotals(60, {
    blockChance = 0, blockValue = 0, spellPower = 180, weaponSpeed = 3.6,
  }), {
    am1 = true,
    modeledWeapon = true,
    wornWeapon = { dps = 67, speed = 3.6 },
    baseOhIsShield = false,
  })
  check(type(palTankLive0) == "table", "ohIsShield pal tank live0: prepareScorer succeeded")
  if type(palTankLive0) == "table" then
    local ev0 = palTankLive0.evaluateDelta({
      Armor = 1600, Block = 32,
      _weaponCfg = { ohIsShield = true },
    })
    check(type(ev0) == "table" and ev0.cp.blockTerm > 1.0,
      "ohIsShield pal tank live0: shield restores Classic base block chance (blockTerm=" .. tostring(ev0 and ev0.cp and ev0.cp.blockTerm) .. ")")
  end

  -- Guard: default scorer (baseOhIsShield=true) honors explicit _weaponCfg.ohIsShield=false
  if type(palTankDefaultBefore) == "table" then
    local dropShieldM, dropShieldMeta = palTankDefaultBefore.scoreDelta({ _weaponCfg = { ohIsShield = false } })
    check(near(dropShieldMeta.blockTerm, 1.0, 1e-12) and near(dropShieldMeta.absorbTerm, 1.0, 1e-12),
      "ohIsShield pal tank default->false: explicit ohIsShield=false drops block/absorb (block="
        .. tostring(dropShieldMeta.blockTerm) .. ", absorb=" .. tostring(dropShieldMeta.absorbTerm) .. ")")
    check(dropShieldM < palTankDefaultBefore.baseM,
      "ohIsShield pal tank default->false: dropping shield lowers M")
  end

  -- 5c. Paladin Threat.prepareScorer with baseOhIsShield = false
  local palThreat2H = Threat.prepareScorer(palTankSpec60, palThreatTotalsWithBC(60, 16), {
    modeledWeapon = true,
    wornWeapon = { dps = 67, speed = 3.6 },
    baseOhIsShield = false,
  })
  check(type(palThreat2H) == "table", "ohIsShield pal threat: prepareScorer succeeded (bc=16)")
  if type(palThreat2H) == "table" then
    check(palThreat2H.baseMeta.holy_shield == 0,
      "ohIsShield pal threat: baseMeta.holy_shield == 0 with bc=16 (got " .. tostring(palThreat2H.baseMeta.holy_shield) .. ")")
    check(palThreat2H.baseMeta.reckoning == 0,
      "ohIsShield pal threat: baseMeta.reckoning == 0 with bc=16 (got " .. tostring(palThreat2H.baseMeta.reckoning) .. ")")

    local shEv = palThreat2H.evaluateDelta({
      WeaponDps = -17, WeaponSpeed = -1.6,
      _weaponCfg = { ohIsShield = true },
    })
    check(type(shEv) == "table" and shEv.cp.holy_shield > 0 and shEv.cp.reckoning > 0,
      "ohIsShield pal threat bc=16: shield enables holy_shield & reckoning (hs="
        .. tostring(shEv and shEv.cp and shEv.cp.holy_shield) .. ", rk=" .. tostring(shEv and shEv.cp and shEv.cp.reckoning) .. ")")

    local holdEv = palThreat2H.evaluateDelta({
      WeaponDps = -17, WeaponSpeed = -1.6,
      _weaponCfg = { ohIsShield = false },
    })
    check(type(holdEv) == "table" and holdEv.cp.holy_shield == 0 and holdEv.cp.reckoning == 0,
      "ohIsShield pal threat bc=16: holdable keeps holy_shield & reckoning == 0")
  end

  local palThreatLive0 = Threat.prepareScorer(palTankSpec60, palThreatTotalsWithBC(60, 0), {
    modeledWeapon = true,
    wornWeapon = { dps = 67, speed = 3.6 },
    baseOhIsShield = false,
  })
  check(type(palThreatLive0) == "table", "ohIsShield pal threat live0: prepareScorer succeeded")
  if type(palThreatLive0) == "table" then
    check(palThreatLive0.baseMeta.holy_shield == 0 and palThreatLive0.baseMeta.reckoning == 0,
      "ohIsShield pal threat live0: baseMeta holy_shield/reckoning == 0")
    local shEv0 = palThreatLive0.evaluateDelta({
      WeaponDps = -17, WeaponSpeed = -1.6,
      _weaponCfg = { ohIsShield = true },
    })
    check(type(shEv0) == "table" and shEv0.cp.holy_shield > 0 and shEv0.cp.reckoning > 0,
      "ohIsShield pal threat live0: shield restores holy_shield & reckoning (hs="
        .. tostring(shEv0 and shEv0.cp and shEv0.cp.holy_shield) .. ", rk=" .. tostring(shEv0 and shEv0.cp and shEv0.cp.reckoning) .. ")")
  end

  -- Guard: default Paladin Threat scorer honors explicit _weaponCfg.ohIsShield=false
  if type(palThreatDefaultBefore) == "table" then
    local _, dropMeta = palThreatDefaultBefore.scoreDelta({ _weaponCfg = { ohIsShield = false } })
    check(dropMeta.holy_shield == 0 and dropMeta.reckoning == 0,
      "ohIsShield pal threat default->false: explicit ohIsShield=false zeroes holy_shield/reckoning")
  end

  -- Balanced-gate probe: Jeremy's Prot Paladin L60 & L48 Dungeon cases
  -- (2H 3.6s vs 1H 2.0s + shield with live blockChance=0, blockValue=0)
  for _, case in ipairs({
    { lv = 60, dps2h = 67, dps1h = 50, armor = 2000, block = 55 },
    { lv = 48, dps2h = 54, dps1h = 40, armor = 1600, block = 32 },
  }) do
    local sp = { class = "PALADIN", weightsKey = "prot", level = case.lv, context = "dungeon" }
    local tkTot = tankTotals(case.lv, { blockChance = 0, blockValue = 0, spellPower = 159 * (case.lv / 47), weaponSpeed = 3.6 })
    local thTot = palThreatTotalsWithBC(case.lv, 0)
    local sScorer = Tank.prepareScorer(sp, tkTot, {
      am1 = true, modeledWeapon = true, wornWeapon = { dps = case.dps2h, speed = 3.6 }, baseOhIsShield = false,
    })
    local tScorer = Threat.prepareScorer(sp, thTot, {
      modeledWeapon = true, wornWeapon = { dps = case.dps2h, speed = 3.6 }, baseOhIsShield = false,
    })
    local bundle = {
      Armor = case.armor, Block = case.block,
      WeaponDps = case.dps1h - case.dps2h, WeaponSpeed = 2.0 - 3.6,
      _weaponCfg = { ohIsShield = true },
    }
    local sEv = sScorer and sScorer.evaluateDelta(bundle)
    local tEv = tScorer and tScorer.evaluateDelta(bundle)
    check(type(sEv) == "table" and sEv.minMargin > 0.005,
      "ohIsShield balanced L" .. case.lv .. ": sEv.minMargin > 0.005 (got " .. tostring(sEv and sEv.minMargin) .. ")")
    local passesThreat = type(tEv) == "table" and not (tEv.maxMargin < 0 or tEv.margin < -tEv.band)
    check(passesThreat,
      "ohIsShield balanced L" .. case.lv .. ": threat gate passes (margin=" .. tostring(tEv and tEv.margin)
        .. ", band=" .. tostring(tEv and tEv.band) .. ", maxMargin=" .. tostring(tEv and tEv.maxMargin) .. ")")
  end

  -- 5d. Warrior Threat.prepareScorer with baseOhIsShield = false
  local warThreat2H = Threat.prepareScorer(warSpec60, warThreatTotals2H(60, 3.6, 67, 0), {
    modeledWeapon = true,
    wornWeapon = { dps = 67, speed = 3.6 },
    baseOhIsShield = false,
  })
  check(type(warThreat2H) == "table", "ohIsShield war threat: prepareScorer succeeded")
  if type(warThreat2H) == "table" and type(warThreatDefaultBefore) == "table" then
    check(warThreat2H.baseMeta.shield_slam == 0,
      "ohIsShield war threat: baseMeta.shield_slam == 0 (got " .. tostring(warThreat2H.baseMeta.shield_slam) .. ")")
    check(warThreat2H.baseMeta.revenge < warThreatDefaultBefore.baseMeta.revenge,
      "ohIsShield war threat: baseMeta.revenge strictly lower without shield ("
        .. tostring(warThreat2H.baseMeta.revenge) .. " vs " .. tostring(warThreatDefaultBefore.baseMeta.revenge) .. ")")

    local wShEv = warThreat2H.evaluateDelta({
      Block = 55, WeaponDps = -17, WeaponSpeed = -1.6,
      _weaponCfg = { ohIsShield = true },
    })
    check(type(wShEv) == "table" and wShEv.cp.shield_slam > 0,
      "ohIsShield war threat: shield enables shield_slam (got " .. tostring(wShEv and wShEv.cp and wShEv.cp.shield_slam) .. ")")
    check(type(wShEv) == "table" and wShEv.cp.revenge > warThreat2H.baseMeta.revenge,
      "ohIsShield war threat: shield raises revenge ("
        .. tostring(wShEv and wShEv.cp and wShEv.cp.revenge) .. " vs " .. tostring(warThreat2H.baseMeta.revenge) .. ")")
    check(type(wShEv) == "table" and wShEv.minMargin > 0,
      "ohIsShield war threat: shield yields decisive positive threat margin vs 3.6s 2H (margin="
        .. tostring(wShEv and wShEv.margin) .. ", minMargin=" .. tostring(wShEv and wShEv.minMargin) .. ")")

    local wNoShEv = warThreat2H.evaluateDelta({
      Block = 55, WeaponDps = -17, WeaponSpeed = -1.6,
      _weaponCfg = { ohIsShield = false },
    })
    check(type(wNoShEv) == "table" and wNoShEv.cp.shield_slam == 0,
      "ohIsShield war threat: holdable keeps shield_slam == 0")
  end

  -- Guard: default Warrior Threat scorer honors explicit _weaponCfg.ohIsShield=false
  if type(warThreatDefaultBefore) == "table" then
    local _, wDropMeta = warThreatDefaultBefore.scoreDelta({ _weaponCfg = { ohIsShield = false } })
    check(wDropMeta.shield_slam == 0 and wDropMeta.revenge < warThreatDefaultBefore.baseMeta.revenge,
      "ohIsShield war threat default->false: explicit ohIsShield=false zeroes shield_slam and lowers revenge")
  end

  -- 5e. 3.4-3.8s 2H speed audit + non-mutation guard
  for _, spd in ipairs({ 3.4, 3.6, 3.8 }) do
    local pTk = Tank.prepareScorer(palTankSpec60, tankTotals(60, { blockChance = 0, blockValue = 0, spellPower = 180, weaponSpeed = spd }), {
      am1 = true, modeledWeapon = true, wornWeapon = { dps = 67, speed = spd }, baseOhIsShield = false,
    })
    local pTh = Threat.prepareScorer(palTankSpec60, palThreatTotalsWithBC(60, 0), {
      modeledWeapon = true, wornWeapon = { dps = 67, speed = spd }, baseOhIsShield = false,
    })
    local wTk = Tank.prepareScorer(warSpec60, tankTotals(60, { blockChance = 0, blockValue = 0, weaponSpeed = spd }), {
      am1 = true, modeledWeapon = true, wornWeapon = { dps = 67, speed = spd }, baseOhIsShield = false,
    })
    local wTh = Threat.prepareScorer(warSpec60, warThreatTotals2H(60, spd, 67, 0), {
      modeledWeapon = true, wornWeapon = { dps = 67, speed = spd }, baseOhIsShield = false,
    })
    for _, pair in ipairs({
      { name = "palTank@" .. spd, sc = pTk, d = { Armor = 1800, Block = 45, WeaponDps = -17, WeaponSpeed = 2.0 - spd, _weaponCfg = { ohIsShield = true } } },
      { name = "palThreat@" .. spd, sc = pTh, d = { WeaponDps = -17, WeaponSpeed = 2.0 - spd, _weaponCfg = { ohIsShield = true } } },
      { name = "warTank@" .. spd, sc = wTk, d = { Armor = 1800, Block = 45, WeaponDps = -17, WeaponSpeed = 2.0 - spd, _weaponCfg = { ohIsShield = true } } },
      { name = "warThreat@" .. spd, sc = wTh, d = { Block = 45, WeaponDps = -17, WeaponSpeed = 2.0 - spd, _weaponCfg = { ohIsShield = true } } },
    }) do
      check(type(pair.sc) == "table" and isFinite(pair.sc.baseM) and pair.sc.baseM > 0,
        "speed audit " .. pair.name .. ": finite positive baseM")
      local ev = pair.sc and pair.sc.evaluateDelta(pair.d)
      check(type(ev) == "table" and isFinite(ev.margin) and isFinite(ev.band) and ev.band >= 0
        and isFinite(ev.minMargin) and isFinite(ev.maxMargin) and ev.minMargin <= ev.maxMargin,
        "speed audit " .. pair.name .. ": valid finite margin and band")
    end
  end

  -- Non-mutation guard: default scorers after all baseOhIsShield=false calls match pre-existing baselines
  local palTankDefaultAfter = Tank.prepareScorer(palTankSpec60, palTankTotals60, { am1 = true, modeledWeapon = true, wornWeapon = { dps = 67, speed = 3.6 } })
  local palThreatDefaultAfter = Threat.prepareScorer(palTankSpec60, palThreatTotalsWithBC(60, 16), { modeledWeapon = true, wornWeapon = { dps = 67, speed = 3.6 } })
  local warThreatDefaultAfter = Threat.prepareScorer(warSpec60, warThreatTotals2H(60, 3.6, 67, 55), { modeledWeapon = true, wornWeapon = { dps = 67, speed = 3.6 } })
  check(near(palTankDefaultAfter.baseM, palTankDefaultBefore.baseM, 1e-12)
    and near(palTankDefaultAfter.baseMeta.blockTerm, palTankDefaultBefore.baseMeta.blockTerm, 1e-12)
    and near(palTankDefaultAfter.baseMeta.absorbTerm, palTankDefaultBefore.baseMeta.absorbTerm, 1e-12),
    "non-mutation guard: Paladin Tank default scorer unchanged")
  check(near(palThreatDefaultAfter.baseM, palThreatDefaultBefore.baseM, 1e-12)
    and near(palThreatDefaultAfter.baseMeta.holy_shield, palThreatDefaultBefore.baseMeta.holy_shield, 1e-12)
    and near(palThreatDefaultAfter.baseMeta.reckoning, palThreatDefaultBefore.baseMeta.reckoning, 1e-12),
    "non-mutation guard: Paladin Threat default scorer unchanged")
  check(near(warThreatDefaultAfter.baseM, warThreatDefaultBefore.baseM, 1e-12)
    and near(warThreatDefaultAfter.baseMeta.shield_slam, warThreatDefaultBefore.baseMeta.shield_slam, 1e-12)
    and near(warThreatDefaultAfter.baseMeta.revenge, warThreatDefaultBefore.baseMeta.revenge, 1e-12),
    "non-mutation guard: Warrior Threat default scorer unchanged")
end

print(string.format("best_set_prepare_scorer_tank_spec: %d/%d checks passed", checks - failed, checks))
os.exit(failed == 0 and 0 or 1)
