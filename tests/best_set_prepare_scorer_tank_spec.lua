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
    crit = 5 + (130 * rr) / (59.5 * (lv / 60)),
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

print(string.format("best_set_prepare_scorer_tank_spec: %d/%d checks passed", checks - failed, checks))
os.exit(failed == 0 and 0 or 1)
