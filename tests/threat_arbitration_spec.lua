-- threat_arbitration_spec.lua — A7(b): the tank threat opinion
-- (MightiePack/Modules/Models/Threat.lua; card t_75525ccc).
--
-- What this spec pins:
--   A. The model loads on pkg.Models.Threat, applies to Prot Paladin only,
--      and is NOT registered on Verdict.models (S2 is gated: T.ENABLED=false,
--      no shipped path can call it). Loading it leaves Verdict.models and a
--      real V.evaluate answer identical.
--   B. The declared sheet (AC5): every bracket carries the three-state stamp
--      (formula-derived from a declared sheet, verified=false), the unit
--      "% of the reference character's TPS per +1 tooltip point", the AM3
--      per-bracket talent profile, and the §4.2 reference character.
--      The weight table linearises at the reference point: HEAL = SPOW/3,
--      SpellDamage/HolyPower = SPOW, DEF = 0.04/5 x BlockChance, BlockChance
--      is visible from the Reckoning bracket (15-19) and jumps at 40-44
--      (Holy Shield).
--   C. The L48 pairs (AC1): pure-tank Mantle/Cape return a margin, band and
--      state; the real tooltips (Intellect/Spell Power/Healing) are priced,
--      not refused (design §3), and read tNeg in every context.
--   D. Refused vs declared-zero (design §3): weapons / schema-less words /
--      low-bracket Spirit+MP5 / unknown words refuse `moves_unpriced`;
--      declared-zero words return a zero threat margin and do not fall back.
--   E. Band refusal (AC3): an undeclared or empty sheet refuses `no_band` —
--      the model never defaults to a fixed band; the produced band is not
--      0.5% and differs by bracket.
--   F. postureVerdict (AC2): the full §5 3x3 decision table x 3 postures, the
--      §5 reason lines, A2's asymmetric floors (gain floor max(band, 0.5%),
--      loss -band only), aliases, fail-closed unknown posture.
--   G. The §4.3 formula consequence recorded honestly: hit-rolled abilities
--      are multiplied by hit_a(hit%, ctx), so the per-context columns are not
--      flat at a sub-cap reference (contradicting §4.4's expectation, not the
--      formula).
--
-- Run from the repo root:  lua5.1 tests/threat_arbitration_spec.lua
--
-- Interpreter note: the suite targets Lua 5.1.5 (the CI interpreter). This is
-- one large chunk (>255 constants), which is the trigger for Lua 5.1.1's code
-- generation bug #6 (lua.org/bugs.html 5.1.1-6, fixed in 5.1.2): in
-- `constant * table.field` the table read can reuse the register that holds
-- the constant, so the product is silently wrong. The §7.3 weight-table check
-- reads its two weights into locals first for that reason; it passes on Lua
-- 5.1.1 and 5.1.5 alike.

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

local pkg = { Models = {} }
assert(loadfile(MODELS .. "Physical.lua"))("MightiePack", pkg)
assert(loadfile(MODELS .. "Tank.lua"))("MightiePack", pkg)

-- ── A. Wiring: not on Verdict.models, no shipped evaluate change ───────────
local function modelNames()
  local names = {}
  for i, m in ipairs(V.models or {}) do
    names[i] = type(m) == "table" and tostring(m.name) or tostring(m)
  end
  return table.concat(names, ",")
end
local function hasThreatModel()
  for _, m in ipairs(V.models or {}) do
    if type(m) == "table" and (m.name == "threat" or m.name == "Threat") then return true end
  end
  return false
end

local protSpec = {
  class = "PALADIN", weightsKey = "prot", level = 48, context = "dungeon",
  role = "spell", clientRole = "TANK", profileSource = "talents",
  talentTree = "Protection", order = V.classRoleOrder("PALADIN", "spell"),
}
local function liveTotals()
  return {
    level = 48, pool = 0, regenCasting = 0, crit = 5, haste = 0,
    hpPerStamina = 15, bonusHealing = 200, bonusDamage = 159,
    stats = {
      Strength = 170, Agility = 75, Stamina = 190, Intellect = 130,
      Spirit = 95, Armor = 3100,
    },
  }
end
local candLines = {
  "Khan's Mantle", "Soulbound", "Shoulder", "420 Armor",
  "+12 Agility", "+5 Stamina",
  "Equip: Increases damage and healing done by magical spells and effects by up to 7.",
}
local eqLines = {
  "Berylline Pads", "Soulbound", "Shoulder", "265 Armor",
  "+10 Stamina", "+10 Intellect", "Requires Level 45",
}
local beforeModels = modelNames()
local beforeCount = #(V.models or {})
local beforeVerdict, beforeReason = V.evaluate(candLines, eqLines, protSpec, nil, "Shoulder", liveTotals())

local T = assert(loadfile(MODELS .. "Threat.lua"))("MightiePack", pkg)
local afterModels = modelNames()
local afterCount = #(V.models or {})
local afterVerdict, afterReason = V.evaluate(candLines, eqLines, protSpec, nil, "Shoulder", liveTotals())

check(type(T) == "table" and pkg.Models.Threat == T, "A. Threat loads and attaches to pkg.Models")
check(T.name == "threat", "A. model name is threat")
check(T.ENABLED == false, "A. T.ENABLED is false (S2 gated)")
check(T.REGISTERED_WITH_VERDICT == false, "A. T.REGISTERED_WITH_VERDICT is false")
check(beforeCount == afterCount and beforeModels == afterModels,
  "A. loading Threat leaves Verdict.models unchanged (" .. beforeModels .. " vs " .. afterModels .. ")")
check(not hasThreatModel(), "A. no threat model is registered on Verdict.models")
check(beforeVerdict == afterVerdict and beforeReason == afterReason,
  "A. a real V.evaluate answer is identical before/after loading Threat (" .. tostring(beforeVerdict) .. ")")

for _, k in ipairs({ "prot", "prot_defensive", "prot_offensive" }) do
  check(T.applies({ class = "PALADIN", weightsKey = k }) == true,
    "A. applies to PALADIN." .. k)
end
-- A7(b) WARRIOR sheet (t_1ea9c8f2): the three Protection warrior keys are in
-- scope for the kit `prot_warrior`; every other spec stays excluded.
for _, k in ipairs({ "prot", "prot_defensive", "prot_offensive" }) do
  check(T.applies({ class = "WARRIOR", weightsKey = k }) == true,
    "A. applies to WARRIOR." .. k)
end
-- A7(b) DRUID BEAR sheet (t_9c5ebc90): the two bear tank keys are in scope
-- for the kit `prot_bear`; feral_cat (and every other spec) stays excluded.
for _, k in ipairs({ "feral_bear", "feral_bear_offensive" }) do
  check(T.applies({ class = "DRUID", weightsKey = k }) == true,
    "A. applies to DRUID." .. k)
end
for _, pair in ipairs({
  { "PALADIN", "holy" }, { "PALADIN", "ret" },
  { "DRUID", "feral_cat" },
  { "MAGE", "fire" }, { "PRIEST", "holy" },
}) do
  check(T.applies({ class = pair[1], weightsKey = pair[2] }) == false,
    "A. excludes " .. pair[1] .. "." .. pair[2])
end

-- ── B. The declared sheet and the stamp (AC5) ──────────────────────────────
check(#T.BRACKET_ORDER == 13, "B. 13 brackets (A4 grid)")
check(T.bracketFor(1) == "1-4" and T.bracketFor(4) == "1-4"
  and T.bracketFor(5) == "5-9" and T.bracketFor(19) == "15-19"
  and T.bracketFor(20) == "20-24" and T.bracketFor(44) == "40-44"
  and T.bracketFor(45) == "45-49" and T.bracketFor(59) == "55-59"
  and T.bracketFor(60) == "60" and T.bracketFor(61) == "60",
  "B. bracket edges (1-4 / 5-9 / 15-19 / 20-24 / 40-44 / 45-49 / 55-59 / 60)")

local STAMP_STATES = {
  ["measured on live characters"] = true,
  ["formula-derived from a declared sheet"] = true,
  ["unverified"] = true,
}
check(T.STAMP.state == "formula-derived from a declared sheet",
  "B. stamp state is formula-derived from a declared sheet")
check(T.STAMP.verified == false, "B. stamp verified = false")
check(T.STAMP.unverified == true, "B. stamp carries the unverified state")
check(type(T.STAMP.states) == "table" and #T.STAMP.states == 3,
  "B. stamp lists A5's three states")
local allStates = true
for _, s in ipairs(T.STAMP.states or {}) do if not STAMP_STATES[s] then allStates = false end end
check(allStates, "B. the three stamp states are A5's exact words")
check(T.UNIT == "% of the reference character's TPS per +1 tooltip point",
  "B. unit is '% of the reference character's TPS per +1 tooltip point'")

for _, bk in ipairs(T.BRACKET_ORDER) do
  local sh = T.SHEETS[bk]
  check(type(sh) == "table" and sh.declared == true, "B. sheet " .. bk .. " is declared")
  check(sh.stamp == T.STAMP, "B. sheet " .. bk .. " carries the stamp table")
  check(sh.unit == T.UNIT, "B. sheet " .. bk .. " carries the unit")
  local tal = sh.talentProfile
  -- Phase 1B: hammerOfTheRighteous removed (Dec 19 owner live check).
  check(type(tal) == "table" and type(tal.precision) == "number"
    and type(tal.ironCreed) == "number" and type(tal.reckoning) == "number"
    and type(tal.shieldSpecialization) == "number"
    and type(tal.righteousFury) == "boolean" and type(tal.holyShield) == "boolean"
    and tal.hammerOfTheRighteous == nil,
    "B. AM3 talent profile present for " .. bk)
  check(tal.improvedRighteousFuryThreatBonus == 0,
    "B. AM3 " .. bk .. ": Improved Righteous Fury contributes no threat bonus")
  check(type(sh.abilities) == "table" and #sh.abilities > 0,
    "B. sheet " .. bk .. " declares abilities")
end

-- AM3: the profile actually changes across the brackets it is there to explain.
check(T.SHEETS["1-4"].talentProfile.righteousFury == false
  and T.SHEETS["1-4"].talentProfile.holyShield == false,
  "B. 1-4: no Righteous Fury, no Holy Shield")
check(T.SHEETS["15-19"].talentProfile.righteousFury == true,
  "B. 15-19: Righteous Fury trained at 16")
check(T.SHEETS["15-19"].talentProfile.reckoning == 2
  and T.SHEETS["20-24"].talentProfile.reckoning == 5,
  "B. AM3: Reckoning declared per bracket (2 at 15-19, 5 at 20-24)")
-- Phase 1B: Hammer of the Righteous removed; Holy Shield unlocks at 40-44.
check(T.SHEETS["35-39"].talentProfile.holyShield == false
  and T.SHEETS["40-44"].talentProfile.holyShield == true
  and T.SHEETS["40-44"].talentProfile.hammerOfTheRighteous == nil,
  "B. Holy Shield unlocks at 40-44 (Hammer removed in Phase 1B)")

-- §4.2 reference character: the L47 live read scaled by level/47.
local r4549 = T.SHEETS["45-49"].reference
local s49 = 49 / 47
check(near(r4549.intellect, 130 * s49, 1e-6)
  and near(r4549.bonusHealing, 200 * s49, 1e-6)
  and near(r4549.spellPower, 159 * s49, 1e-6)
  and near(r4549.strength, 170 * s49, 1e-6)
  and near(r4549.agility, 75 * s49, 1e-6),
  "B. 45-49 reference pools are the L47 read scaled x49/47")
check(r4549.crit == 5 and r4549.hit == 0, "B. reference crit 5% base, hit 0%")
check(T.SHEETS["45-49"].reference.blockChance == 5
  and T.SHEETS["60"].reference.blockChance == 16,
  "B. reference block chance 5% sub-60 / 16% at 60")
check(T.SHEETS["60"].unverifiedReason:find("L60", 1, true) ~= nil,
  "B. §7.6: the 60 row declares itself unverified (no measured L60 threat anchor)")

-- The weight table's unit/stamp and the formula's own relationships.
local tbl = T.weightTable("45-49")
check(tbl ~= nil and tbl.unit == T.UNIT and tbl.stamp == T.STAMP,
  "B. weightTable 45-49 carries the unit and stamp")
for _, bk in ipairs(T.BRACKET_ORDER) do
  local t = T.weightTable(bk)
  check(type(t) == "table", "B. weightTable returns a table for " .. bk)
  if type(t) == "table" then
    for _, ctx in ipairs(T.CONTEXT_ORDER) do
      local row = t.contexts[ctx]
      local allNum = true
      for _, w in ipairs(T.PRICED_ORDER) do
        if type(row[w]) ~= "number" or row[w] ~= row[w] then allNum = false end
      end
      check(allNum, "B. " .. bk .. "/" .. ctx .. ": every priced word has a finite weight")
      check(row.Healing == 0 and t.zero.Healing == 0,
        "B. " .. bk .. "/" .. ctx .. ": Healing is declared zero (T-01)")
      check(near(row.SpellDamage, row.SpellPower, 1e-12)
        and near(row.HolyPower, row.SpellPower, 1e-12),
        "B. " .. bk .. "/" .. ctx .. ": SpellDamage and HolyPower price like SPOW")
      check(row.Stamina == 0 and row.Armor == 0 and row.Dodge == 0 and row.Block == 0,
        "B. " .. bk .. "/" .. ctx .. ": declared-zero words price 0")
    end
  end
end
check(tbl.contexts.dungeon.BlockChance > 0.001 and tbl.contexts.dungeon.Defense > 0
  and near(tbl.contexts.dungeon.Defense, tbl.contexts.dungeon.BlockChance * 0.2, 1e-9),
  "B. 45-49: BlockChance priced, Defense tiny via its 0.04%/pt block term")
local t1014 = T.weightTable("10-14")
local t1519 = T.weightTable("15-19")
local t4044 = T.weightTable("40-44")
check(t1014.contexts.dungeon.BlockChance == 0,
  "B. AM3: no Reckoning at 10-14 -> BlockChance weight 0")
check(t1519.contexts.dungeon.BlockChance > 0,
  "B. AM3: Reckoning at 15-19 gives BlockChance a sub-40 threat value")
check(t4044.contexts.dungeon.BlockChance > t1519.contexts.dungeon.BlockChance,
  "B. Holy Shield at 40-44 raises BlockChance above the Reckoning-only value")
check(t1014.refused.Spirit == true and t1014.refused.MP5 == true,
  "B. Spirit/MP5 refused below 20-24")
check(T.weightTable("20-24").zero.Spirit == 0 and T.weightTable("20-24").zero.MP5 == 0,
  "B. Spirit/MP5 declared zero from 20-24 up")

-- ── C. The L48 pairs (AC1) ──────────────────────────────────────────────────
local l48Totals = {
  level = 48, pool = 0, regenCasting = 0, crit = 5, haste = 0,
  hpPerStamina = 15, bonusHealing = 200 * 48 / 47, bonusDamage = 159 * 48 / 47,
  stats = {
    Strength = 170 * 48 / 47, Agility = 75 * 48 / 47, Stamina = 190 * 48 / 47,
    Intellect = 130 * 48 / 47, Spirit = 95 * 48 / 47, Armor = 3100 * 48 / 47,
  },
}
local l48Spec = {
  class = "PALADIN", weightsKey = "prot", level = 48, context = "dungeon",
  role = "spell", clientRole = "TANK",
}

local mantlePure = { Armor = 155, Agility = 12, Stamina = -5 }
local capePure = { Armor = -5, Agility = 6, Stamina = -2 }
local mantleReal = { Armor = 155, Agility = 12, Stamina = -5, Intellect = -10, SpellPower = -7 }
local capeReal = { Armor = -5, Agility = 6, Stamina = -2, Intellect = -5, Healing = -8, SpellDamage = -3 }

do
  local mp, mwhy, mcause = T.judge(mantlePure, {}, l48Spec, l48Totals)
  check(type(mp) == "table", "C. pure-tank Mantle returns a verdict (not refused: "
    .. tostring(mwhy) .. " " .. tostring(mcause) .. ")")
  if type(mp) == "table" then
    check(type(mp.margin) == "number" and type(mp.band) == "number"
      and mp.margin == mp.margin and mp.band == mp.band,
      "C. pure-tank Mantle has a numeric margin and band")
    check(mp.state == "pos" or mp.state == "neg" or mp.state == "neu",
      "C. pure-tank Mantle has a per-axis state (got " .. tostring(mp.state) .. ")")
    check(mp.band > 0 and mp.bandSource ~= nil, "C. pure-tank Mantle has a produced band")
    check(mp.margin > 0, "C. pure-tank Mantle: +12 Agi (crit) is a small threat gain")
    check(mp.state == "neu", "C. pure-tank Mantle is inside the 0.5% floor (about even)")
    check(mp.bracket == "45-49" and mp.unit == T.UNIT and mp.stamp == T.STAMP,
      "C. verdict carries bracket, unit and stamp")
    check(mp.byContext.leveling ~= nil and mp.byContext.dungeon ~= nil
      and mp.byContext.raid ~= nil, "C. byContext covers all three contexts")
  end

  local cp = T.judge(capePure, {}, l48Spec, l48Totals)
  check(type(cp) == "table", "C. pure-tank Cape returns a verdict")
  if type(cp) == "table" then
    check(cp.margin > 0 and cp.band > 0 and cp.state == "neu",
      "C. pure-tank Cape: +6 Agi is a small threat gain, about even")
  end

  local mr, mrWhy, mrCause = T.judge(mantleReal, {}, l48Spec, l48Totals)
  check(type(mr) == "table", "C. real-tooltip Mantle is priced, not refused ("
    .. tostring(mrWhy) .. " " .. tostring(mrCause) .. ")")
  if type(mr) == "table" then
    check(mr.margin < 0, "C. real-tooltip Mantle is a threat loss (margin " .. tostring(mr.margin) .. ")")
    check(mr.state == "neg", "C. real-tooltip Mantle is tNeg (band " .. tostring(mr.band) .. ")")
    check(mr.band > 0 and mr.band < math.abs(mr.margin), "C. Mantle band is smaller than the loss")
    check(mr.reason:find("less threat", 1, true) ~= nil, "C. Mantle reason says less threat")
    for _, ctx in ipairs(T.CONTEXT_ORDER) do
      check(mr.byContext[ctx] ~= nil and mr.byContext[ctx].state == "neg",
        "C. Mantle is tNeg in " .. ctx)
    end
  end

  local cr, crWhy, crCause = T.judge(capeReal, {}, l48Spec, l48Totals)
  check(type(cr) == "table", "C. real-tooltip Cape is priced, not refused ("
    .. tostring(crWhy) .. " " .. tostring(crCause) .. ")")
  if type(cr) == "table" then
    check(cr.margin < 0 and cr.state == "neg",
      "C. real-tooltip Cape is tNeg (margin " .. tostring(cr.margin) .. ", state " .. tostring(cr.state) .. ")")
    check(cr.band > 0 and cr.band < math.abs(cr.margin), "C. Cape band is smaller than the loss")
    for _, ctx in ipairs(T.CONTEXT_ORDER) do
      check(cr.byContext[ctx] ~= nil and cr.byContext[ctx].state == "neg",
        "C. Cape is tNeg in " .. ctx)
    end
  end

  -- Design §3: Intellect and Spell Power are PRICED, not refused.
  local spOnly, spWhy, spCause = T.judge({ SpellPower = 7 }, {}, l48Spec, l48Totals)
  check(type(spOnly) == "table", "C. SpellPower-only pair is priced (design §3), not refused ("
    .. tostring(spWhy) .. " " .. tostring(spCause) .. ")")
  local intOnly, intWhy, intCause = T.judge({ Intellect = 10 }, {}, l48Spec, l48Totals)
  check(type(intOnly) == "table", "C. Intellect-only pair is priced (design §3), not refused ("
    .. tostring(intWhy) .. " " .. tostring(intCause) .. ")")
  if type(spOnly) == "table" and type(intOnly) == "table" then
    check(spOnly.margin > 0 and intOnly.margin > 0,
      "C. +SP and +Int both raise threat")
    check(spOnly.margin > intOnly.margin, "C. SP is the primary threat stat, above Int")
    local spUp = T.judge({ SpellPower = -7 }, {}, l48Spec, l48Totals)
    check(type(spUp) == "table" and spUp.margin < 0 and spUp.state == "neg",
      "C. -7 SP is a threat loss")
  end
end

-- ── C2. The L48 pairs through all three postures (design §6) ────────────────
-- S0 §7's survival axis for the same L48 sheet (unchanged by this model):
--   Mantle sNet +0.0938%, sBand 0.1330% -> sNeu (inside band and under 0.5%)
--   Cape   sNet -0.7244%, sBand 0.0656% -> sNeg (decisive loss; no loss floor)
do
  local sMantle = { margin = 0.000938, band = 0.001330 }
  local sCape = { margin = -0.007244, band = 0.000656 }
  local pairs = {
    { name = "Mantle pure", cand = mantlePure, s = sMantle, expect = "about even" },
    { name = "Cape pure", cand = capePure, s = sCape, expect = "net loss" },
    { name = "Mantle real", cand = mantleReal, s = sMantle, expect = "net loss" },
    { name = "Cape real", cand = capeReal, s = sCape, expect = "net loss" },
  }
  for _, p in ipairs(pairs) do
    local tv = T.judge(p.cand, {}, l48Spec, l48Totals)
    check(type(tv) == "table", "C2. " .. p.name .. ": threat opinion returned (no fallback)")
    if type(tv) == "table" then
      for _, posture in ipairs({ "survival-first", "balanced", "threat-first" }) do
        local pv = T.postureVerdict(posture, p.s, tv)
        check(type(pv) == "table" and pv.verdict == "Not an upgrade",
          "C2. " .. p.name .. " " .. posture .. " => Not an upgrade (got "
            .. tostring(pv and pv.verdict) .. ")")
        if type(pv) == "table" then
          check(pv.reason:find(p.expect, 1, true) ~= nil,
            "C2. " .. p.name .. " " .. posture .. " reason says " .. p.expect
              .. " (got: " .. tostring(pv.reason) .. ")")
        end
      end
    end
  end
  -- The real pairs are threat losses (tNeg), so Balanced/T-first veto-in-waiting
  -- and no posture promotes them; the pure pairs are inside the threat floor.
  local mReal = T.judge(mantleReal, {}, l48Spec, l48Totals)
  local cReal = T.judge(capeReal, {}, l48Spec, l48Totals)
  check(type(mReal) == "table" and mReal.state == "neg"
    and type(cReal) == "table" and cReal.state == "neg",
    "C2. both real L48 tooltips are tNeg")
  local mp = T.judge(mantlePure, {}, l48Spec, l48Totals)
  local cp = T.judge(capePure, {}, l48Spec, l48Totals)
  check(type(mp) == "table" and mp.state == "neu"
    and type(cp) == "table" and cp.state == "neu",
    "C2. both pure-tank L48 pairs are tNeu (threat inside floor/band)")
end

-- ── D. Refused vs declared-zero (design §3) ─────────────────────────────────
do
  local function expectRefused(words, spec, totals, label)
    for _, w in ipairs(words) do
      local v, why, cause = T.judge({ [w] = 5 }, {}, spec, totals)
      check(v == nil and cause == "moves_unpriced",
        label .. " refuses " .. w .. " (got " .. tostring(v) .. " / "
          .. tostring(cause) .. " / " .. tostring(why) .. ")")
    end
  end
  -- Expertise is PRICED from card t_0acffaae (Dec 27 2026) — the paladin kit
  -- now carries the target-avoidance channel; ExpertiseRating stays refused.
  expectRefused({ "WeaponDps", "WeaponSpeed", "WeaponSkill",
    "ExpertiseRating", "Haste", "SpellPenetration", "Bananas" }, l48Spec, l48Totals,
    "D. 45-49")

  local lowSpec = { class = "PALADIN", weightsKey = "prot", level = 15, context = "dungeon" }
  local lowTotals = { level = 15, crit = 5, bonusDamage = 40, bonusHealing = 50,
    stats = { Strength = 50, Agility = 25, Intellect = 40 } }
  expectRefused({ "Spirit", "MP5" }, lowSpec, lowTotals, "D. 15-19")

  local midSpec = { class = "PALADIN", weightsKey = "prot", level = 22, context = "dungeon" }
  local midTotals = { level = 22, crit = 5, bonusDamage = 70, bonusHealing = 90,
    stats = { Strength = 80, Agility = 35, Intellect = 60 } }
  for _, w in ipairs({ "Spirit", "MP5" }) do
    local v, why, cause = T.judge({ [w] = 5 }, {}, midSpec, midTotals)
    check(type(v) == "table", "D. 20-24: " .. w .. " is declared zero, not refused ("
      .. tostring(why) .. " " .. tostring(cause) .. ")")
    if type(v) == "table" then
      check(v.margin == 0 and v.state == "neu",
        "D. 20-24: " .. w .. " has zero threat margin")
    end
  end

  local zeros = { "Stamina", "Armor", "BonusArmor", "Block", "Dodge", "Parry",
    "RangedAttackPower", "FeralAttackPower", "HP5", "FirePower", "FrostPower",
    "ShadowPower", "NaturePower", "ArcanePower", "WandDps", "Spirit", "MP5" }
  for _, w in ipairs(zeros) do
    local v, why, cause = T.judge({ [w] = 5 }, {}, l48Spec, l48Totals)
    check(type(v) == "table", "D. declared zero " .. w .. " does not fall back ("
      .. tostring(why) .. " " .. tostring(cause) .. ")")
    if type(v) == "table" then
      check(v.margin == 0 and v.state == "neu" and v.pricedMove == false,
        "D. declared zero " .. w .. ": margin 0, neu, no priced move")
    end
  end

  -- D2. The parser's 12 profession + 6 resistance KNOWN words are PRICED
  -- ZERO (design §3: declared, no fallback), not refused moves_unpriced.
  local parserKnownZero = {
    "Herbalism", "Mining", "Skinning", "Fishing", "Cooking", "FirstAid",
    "Enchanting", "Alchemy", "Blacksmithing", "Leatherworking", "Tailoring",
    "Engineering",
    "HolyResistance", "FireResistance", "NatureResistance", "FrostResistance",
    "ShadowResistance", "ArcaneResistance",
  }
  for _, w in ipairs(parserKnownZero) do
    local v, why, cause = T.judge({ [w] = 15 }, {}, l48Spec, l48Totals)
    check(type(v) == "table", "D2. parser known word " .. w
      .. " is declared zero, not refused (" .. tostring(why) .. " "
      .. tostring(cause) .. ")")
    if type(v) == "table" then
      check(v.margin == 0 and v.state == "neu" and v.pricedMove == false,
        "D2. parser known word " .. w .. ": margin 0, neu, no priced move")
    end
  end

  -- D3. A resistance/profession word on an otherwise priced pair does not
  -- change its margin: the zero is additive-free, not a fallback.
  local d3Base = { Intellect = 10, SpellPower = 7 }
  local d3BaseV = T.judge(d3Base, {}, l48Spec, l48Totals)
  check(type(d3BaseV) == "table" and d3BaseV.pricedMove == true,
    "D3. priced base pair returns a table with pricedMove true")
  local d3Extras = {
    { "FireResistance", 15 },
    { "Herbalism", 2 },
    { "ShadowResistance", 15, "FirstAid", 2 },
  }
  for i, ex in ipairs(d3Extras) do
    local stats = { Intellect = 10, SpellPower = 7 }
    for j = 1, #ex, 2 do stats[ex[j]] = ex[j + 1] end
    local v, why, cause = T.judge(stats, {}, l48Spec, l48Totals)
    check(type(v) == "table", "D3." .. i .. " zero-bearing pair is priced, not refused ("
      .. tostring(why) .. " " .. tostring(cause) .. ")")
    if type(v) == "table" and type(d3BaseV) == "table" then
      check(v.margin == d3BaseV.margin and v.state == d3BaseV.state
        and v.band == d3BaseV.band,
        "D3." .. i .. " declared zero does not change the margin ("
          .. tostring(d3BaseV.margin) .. " vs " .. tostring(v.margin) .. ")")
      check(v.pricedMove == true, "D3." .. i .. " pricedMove still true")
    end
  end

  local nothing, nwhy, ncause = T.judge({}, {}, l48Spec, l48Totals)
  check(nothing == nil and ncause == "moves_nothing",
    "D. a pair that moves nothing refuses moves_nothing (got " .. tostring(ncause) .. " " .. tostring(nwhy) .. ")")

  local nonTank, ntWhy, ntCause = T.judge({ SpellPower = 5 }, {}, { class = "PALADIN", weightsKey = "holy" }, l48Totals)
  check(nonTank == nil and ntCause == "not_threat_spec",
    "D. a Holy paladin is not a threat spec (got " .. tostring(ntCause) .. " " .. tostring(ntWhy) .. ")")

  local noTot, noWhy, noCause = T.judge({ SpellPower = 5 }, {}, l48Spec, nil)
  check(noTot == nil and noCause == "no_totals", "D. nil totals refuse no_totals")
  local secTot, secWhy, secCause = T.judge({ SpellPower = 5 }, {}, l48Spec, { secret = true })
  check(secTot == nil and secCause == "secret_totals", "D. secret totals refuse secret_totals")
  local incTot, incWhy, incCause = T.judge({ SpellPower = 5 }, {}, l48Spec, { level = 48 })
  check(incTot == nil and incCause == "incomplete_totals", "D. incomplete totals refuse incomplete_totals")
  local secField = { level = 48, crit = 5, threat = { spellPower = 100, crit = 5 } }
  local secretVal = 123
  _G.issecretvalue = function(v) return v == secretVal end
  secField.threat.attackPower = secretVal
  local sfv, sfWhy, sfCause = T.judge({ SpellPower = 5 }, {}, l48Spec, secField)
  _G.issecretvalue = nil
  check(sfv == nil and sfCause == "secret_totals",
    "D. a secret pool inside totals.threat refuses secret_totals (got " .. tostring(sfCause) .. " " .. tostring(sfWhy) .. ")")

  -- A totals.threat sheet is accepted directly and behaves like the live shape.
  local explicit = {
    level = 48, crit = 5, bonusDamage = 50,
    threat = { spellPower = 159 * 48 / 47, holyPower = 0, spellDamage = 0,
      bonusHealing = 200 * 48 / 47, intellect = 130 * 48 / 47, strength = 170 * 48 / 47,
      agility = 75 * 48 / 47, crit = 5, hit = 0, blockChance = 5,
      weaponDps = 50 * 48 / 60, weaponSpeed = 2.0 },
  }
  local exV = T.judge({ SpellPower = 10 }, {}, l48Spec, explicit)
  check(type(exV) == "table" and exV.margin > 0 and exV.band > 0,
    "D. an explicit totals.threat snapshot is accepted")
end

-- ── E. Band refusal path (AC3) ──────────────────────────────────────────────
do
  local normal = T.judge({ Armor = 155, Agility = 12, Stamina = -5, Intellect = -10, SpellPower = -7 },
    {}, l48Spec, l48Totals)
  check(type(normal) == "table" and normal.band > 0, "E. baseline band is produced")
  if type(normal) == "table" then
    check(not near(normal.band, T.FLOOR, 1e-9),
      "E. band is not the fixed 0.5% floor (" .. tostring(normal.band) .. ")")
  end

  -- The same pair in another bracket produces a different band: not a constant.
  local l60Totals = {
    level = 60, crit = 5, bonusDamage = 159 * 60 / 47, bonusHealing = 200 * 60 / 47,
    stats = { Strength = 170 * 60 / 47, Agility = 75 * 60 / 47, Intellect = 130 * 60 / 47 },
  }
  local l60Spec = { class = "PALADIN", weightsKey = "prot", level = 60, context = "dungeon" }
  local high = T.judge({ Armor = 155, Agility = 12, Stamina = -5, Intellect = -10, SpellPower = -7 },
    {}, l60Spec, l60Totals)
  check(type(high) == "table" and high.band > 0,
    "E. the 60 bracket produces a band")
  if type(normal) == "table" and type(high) == "table" then
    check(not near(normal.band, high.band, 1e-9),
      "E. bands differ by bracket (not a fixed default)")
  end

  local real = T.SHEETS["45-49"]
  -- Undeclared sheet -> refuse no_band (never a fixed default).
  T.SHEETS["45-49"] = { declared = false }
  local v1, why1, cause1 = T.judge({ SpellPower = 10 }, {}, l48Spec, l48Totals)
  T.SHEETS["45-49"] = { declared = true, stamp = T.STAMP, talentProfile = real.talentProfile,
    abilities = {}, reference = real.reference }
  local v2, why2, cause2 = T.judge({ SpellPower = 10 }, {}, l48Spec, l48Totals)
  T.SHEETS["45-49"] = { declared = true, talentProfile = real.talentProfile,
    abilities = real.abilities, reference = real.reference } -- no stamp
  local v3, why3, cause3 = T.judge({ SpellPower = 10 }, {}, l48Spec, l48Totals)
  local wtV, wtWhy, wtCause = T.weightTable("45-49")
  T.SHEETS["45-49"] = real
  check(v1 == nil and cause1 == "no_band",
    "E. an undeclared sheet refuses no_band (got " .. tostring(cause1) .. " " .. tostring(why1) .. ")")
  check(v2 == nil and cause2 == "no_band",
    "E. an empty ability sheet refuses no_band (got " .. tostring(cause2) .. " " .. tostring(why2) .. ")")
  check(v3 == nil and cause3 == "no_band",
    "E. a sheet with no stamp refuses no_band (got " .. tostring(cause3) .. " " .. tostring(why3) .. ")")
  check(wtV == nil and wtCause == "no_band", "E. weightTable refuses an undeclared sheet")
  local vRestored = T.judge({ SpellPower = 10 }, {}, l48Spec, l48Totals)
  check(type(vRestored) == "table", "E. the real sheet is restored and judges again")
end

-- ── F. postureVerdict: the §5 table x 3 postures (AC2) ──────────────────────
do
  local sPos = { margin = 0.023, band = 0.01 }
  local sNeu = { margin = 0.001, band = 0.01 }
  local sNeg = { margin = -0.023, band = 0.01 }
  local tPos = { margin = 0.041, band = 0.01 }
  local tNeu = { margin = -0.004, band = 0.01 }
  local tNeg = { margin = -0.065, band = 0.01 }

  -- Design §5 full decision table (row = survival state, col = threat state).
  local EXPECT = {
    ["sPos/tPos"] = { ["survival-first"] = true,  balanced = true,  ["threat-first"] = true  },
    ["sPos/tNeu"] = { ["survival-first"] = true,  balanced = true,  ["threat-first"] = true  },
    ["sPos/tNeg"] = { ["survival-first"] = true,  balanced = false, ["threat-first"] = false },
    ["sNeu/tPos"] = { ["survival-first"] = false, balanced = false, ["threat-first"] = true  },
    ["sNeu/tNeu"] = { ["survival-first"] = false, balanced = false, ["threat-first"] = false },
    ["sNeu/tNeg"] = { ["survival-first"] = false, balanced = false, ["threat-first"] = false },
    ["sNeg/tPos"] = { ["survival-first"] = false, balanced = false, ["threat-first"] = false },
    ["sNeg/tNeu"] = { ["survival-first"] = false, balanced = false, ["threat-first"] = false },
    ["sNeg/tNeg"] = { ["survival-first"] = false, balanced = false, ["threat-first"] = false },
  }
  local sAx = { sPos = sPos, sNeu = sNeu, sNeg = sNeg }
  local tAx = { tPos = tPos, tNeu = tNeu, tNeg = tNeg }
  for _, sName in ipairs({ "sPos", "sNeu", "sNeg" }) do
    for _, tName in ipairs({ "tPos", "tNeu", "tNeg" }) do
      for _, posture in ipairs({ "survival-first", "balanced", "threat-first" }) do
        local r = T.postureVerdict(posture, sAx[sName], tAx[tName])
        local key = sName .. "/" .. tName
        check(type(r) == "table", "F. " .. key .. " " .. posture .. " returns a table")
        if type(r) == "table" then
          check(r.upgrade == EXPECT[key][posture],
            "F. §5 table " .. key .. " " .. posture .. " => upgrade " .. tostring(EXPECT[key][posture])
              .. " (got " .. tostring(r.upgrade) .. ")")
          check(r.verdict == (EXPECT[key][posture] and "Upgrade" or "Not an upgrade"),
            "F. verdict word is two-word (Upgrade / Not an upgrade) for " .. key .. " " .. posture)
          check(r.posture == posture, "F. posture echoed for " .. posture)
          check(type(r.reason) == "string" and #r.reason > 0, "F. reason line present")
        end
      end
    end
  end

  -- Design §5's reason lines.
  local function reasonOf(posture, s, t, ctx)
    local r = T.postureVerdict(posture, s, t, ctx)
    return r and r.reason or ""
  end
  check(reasonOf("balanced", sPos, tNeu):find("Upgrade — survival +2.3%", 1, true) ~= nil
    and reasonOf("balanced", sPos, tNeu):find("(about even)", 1, true) ~= nil,
    "F. reason: Upgrade, survival-led with about-even threat")
  check(reasonOf("threat-first", sNeu, tPos):find("Upgrade — threat +4.1%", 1, true) ~= nil
    and reasonOf("threat-first", sNeu, tPos):find("survival about even", 1, true) ~= nil,
    "F. reason: Upgrade, threat-promoted (T-first only)")
  check(reasonOf("balanced", sPos, tNeg):find("Not an upgrade — better on survival (+2.3%), costs threat (-6.5%)", 1, true) ~= nil,
    "F. reason: Balanced / T-first threat veto")
  check(reasonOf("threat-first", sPos, tNeg):find("costs threat", 1, true) ~= nil,
    "F. reason: T-first threat veto")
  check(reasonOf("threat-first", sNeg, tPos):find("Not an upgrade — better on threat (+4.1%), costs survival (-2.3%)", 1, true) ~= nil,
    "F. reason: T-first survival veto")
  check(reasonOf("survival-first", sPos, tNeg):find("Upgrade — survival +2.3% · costs threat (-6.5%)", 1, true) ~= nil,
    "F. reason: Survival-first upgrade with threat loss")
  check(reasonOf("balanced", sNeu, tNeu):find("Not an upgrade — about even", 1, true) ~= nil,
    "F. reason: about even")
  check(reasonOf("balanced", sNeg, tNeg):find("Not an upgrade — net loss", 1, true) ~= nil,
    "F. reason: net loss")
  check(reasonOf("survival-first", sNeg, tPos):find("net loss", 1, true) ~= nil
    and reasonOf("balanced", sNeg, tPos):find("net loss", 1, true) ~= nil,
    "F. reason: S-first/Balanced sNeg/tPos is a net loss, not a threat veto")
  check(reasonOf("balanced", sPos, tNeu, "leveling"):find("damage/threat", 1, true) ~= nil,
    "F. Q6 wording: leveling context says damage/threat")

  -- A2 asymmetric floors: gain floor max(band, 0.5%); loss -band only.
  local sGainSmall = { margin = 0.004, band = 0.001 } -- above band, below 0.5%
  local sLossSmall = { margin = -0.004, band = 0.001 } -- below -band
  local g = T.postureVerdict("balanced", sGainSmall, tNeu)
  local l = T.postureVerdict("balanced", sLossSmall, tNeu)
  check(g.sPos == false and g.sState == "neu", "F. A2: +0.4% gain is under the 0.5% gain floor")
  check(l.sNeg == true and l.sState == "neg", "F. A2: -0.4% loss clears a 0.1% band (no loss floor)")
  check(T.postureVerdict("balanced", { margin = 0.006, band = 0.001 }, tNeu).sPos == true,
    "F. A2: +0.6% gain clears the floor")
  check(T.postureVerdict("balanced", { margin = 0.004, band = 0.006 }, tNeu).sState == "neu",
    "F. A2: a gain inside its band is neutral")
  check(T.postureVerdict("balanced", { margin = -0.004, band = 0.006 }, tNeu).sState == "neu",
    "F. A2: a loss inside its band is neutral")

  -- Aliases and fail-closed bad input.
  check(T.postureVerdict("Survival-first", sPos, tPos).upgrade == true, "F. alias Survial-first accepted")
  check(T.postureVerdict("survival_first", sPos, tPos).upgrade == true, "F. alias survival_first accepted")
  check(T.postureVerdict("Threat-first", sNeu, tPos).upgrade == true, "F. alias Threat-first accepted")
  local bad, bwhy, bcause = T.postureVerdict("reckless", sPos, tPos)
  check(bad == nil and bcause == "bad_posture", "F. unknown posture fails closed ("
    .. tostring(bcause) .. " " .. tostring(bwhy) .. ")")
  local badAxis, aWhy, aCause = T.postureVerdict("balanced", { band = 0.01 }, tPos)
  check(badAxis == nil and aCause == "bad_axis", "F. malformed axis fails closed ("
    .. tostring(aCause) .. " " .. tostring(aWhy) .. ")")
  -- Number shorthands: margin with band 0.
  check(T.postureVerdict("balanced", 0.02, 0.01).upgrade == true,
    "F. numeric axis shorthand accepted")
end

-- ── G. Formula consequence: per-context columns are not flat at a sub-cap reference
do
  local t = T.weightTable("45-49")
  check(t.contexts.raid.SpellPower ~= t.contexts.dungeon.SpellPower
    or t.contexts.dungeon.SpellPower ~= t.contexts.leveling.SpellPower,
    "G. SP weight is context-dependent (hit_a multiplies the whole ability term)")
  check(t.contexts.raid.Hit > t.contexts.dungeon.Hit
    and t.contexts.dungeon.Hit > t.contexts.leveling.Hit,
    "G. Hit weight rises with the context cap (more room before the cap)")
end

-- ── H. The owner's 2026-12-15 sitting folded into the sheet (t_f43fe3d7) ────
-- Record: 2026-12-15-a7b-measurement-record.md. Still shadow-only: no shipped
-- verdict moves (Section A re-asserts that on load).
do
  local function ability(sheet, id)
    for _, a in ipairs(sheet.abilities or {}) do
      if a.id == id then return a end
    end
  end
  local s4549 = T.SHEETS["45-49"]

  -- Dec 18-19 measured SP slopes (three-state + empty-vs-Rune-Sword reads, T-01).
  local MEASURED_K = {
    -- Consecration: main number 64 static, first-4-enemies rider moves
    -- 188 / 197 / 203 across 0 / +27 / +43 SP -> 0.35 per 8 s cast, so
    -- per-tick k = 0.35 / 8 = 0.04375.
    consecration = 0.04375,    -- per cast 0.35 / 8 ticks
    holy_strike_holy = 0.19,   -- 38-45 -> 46-53 (+8/43)
    holy_shield = 0.07,        -- per block 130 -> 133 (+3/43)
    seal_of_fury = 0.10,       -- swing 32 / 35 / 36
    judgement = 0.35,          -- Seal of Fury unleash 126-135 / 136-145 / 141-150
  }
  for id, k in pairs(MEASURED_K) do
    local a = ability(s4549, id)
    check(a ~= nil, "H. 45-49 has ability " .. id)
    if a then
      check(near(a.k, k, 1e-12), "H. §7.1 " .. id .. " k = " .. tostring(k)
        .. " (got " .. tostring(a.k) .. ")")
      check(a.kState == "measured on live characters",
        "H. " .. id .. " k carries A5's measured state (got " .. tostring(a.kState) .. ")")
      check(a.kMeasuredByOwner == true,
        "H. " .. id .. " k carries the measured-by-owner marker")
      check(type(a.kTag) == "string" and a.kTag:find("2026-12-18..19", 1, true) ~= nil,
        "H. " .. id .. " k tag states the Dec 18-19 measurement sittings")
      check(a.baseState == "formula-derived from a declared sheet",
        "H. " .. id .. " base stays formula-derived (declared)")
    end
  end
  -- Rank bases stay declared (not promoted from the read's tooltip values).
  check(ability(s4549, "consecration").base60 == 30
    and ability(s4549, "holy_strike_holy").base60 == 93
    and ability(s4549, "holy_shield").base60 == 136
    and ability(s4549, "seal_of_fury").base60 == 35
    and ability(s4549, "judgement").base60 == 60,
    "H. rank bases (base60) remain the declared values")
  -- Every bracket's sheet carries the same measured coefficients where the
  -- ability exists.
  for _, bk in ipairs(T.BRACKET_ORDER) do
    for id, k in pairs(MEASURED_K) do
      local a = ability(T.SHEETS[bk], id)
      if a then
        check(near(a.k, k, 1e-12), "H. " .. bk .. " " .. id .. " carries measured k " .. k)
        check(a.kState == "measured on live characters",
          "H. " .. bk .. " " .. id .. " k is stamped measured")
      end
    end
  end
  -- Unmeasured cells stay formula-derived (Phase 1B: Hammer of the Righteous removed).
  for _, id in ipairs({ "white", "retribution_aura", "holy_strike_weapon",
    "reckoning" }) do
    local a = ability(s4549, id)
    check(a ~= nil and a.kState == "formula-derived from a declared sheet"
      and a.baseState == "formula-derived from a declared sheet",
      "H. unmeasured ability " .. id .. " cells stay formula-derived")
  end
  check(ability(s4549, "hammer") == nil,
    "H. Phase 1B: Hammer of the Righteous removed from ability sheet")

  -- Sheet stamp: not upgraded to measured; measured cells carry the measured
  -- state plus the measured-by-owner marker.
  check(T.STAMP.state == "formula-derived from a declared sheet",
    "H. stamp overall state stays formula-derived (never upgraded to measured)")
  check(T.STAMP.measuredByOwner == true,
    "H. stamp carries the measured-by-owner marker")
  check(type(T.STAMP.measuredTag) == "string"
    and T.STAMP.measuredTag:find("owner", 1, true) ~= nil
    and T.STAMP.measuredTag:find("2026-12-18..19", 1, true) ~= nil,
    "H. stamp measuredTag names the owner and the Dec 18-19 sittings")
  local cellSet = {}
  for _, c in ipairs(T.STAMP.measuredCells or {}) do cellSet[c] = true end
  for id in pairs(MEASURED_K) do
    check(cellSet[id .. ".k"] == true, "H. stamp measuredCells lists " .. id .. ".k")
  end
  check(#(T.STAMP.measuredCells or {}) == 5,
    "H. stamp lists exactly the five measured coefficient cells")

  -- T-01 (Dec 18-19): Healing retired to ZERO in Threat.lua (0/SP).
  local t4549 = T.weightTable("45-49")
  check(t4549.contexts.dungeon.Healing == 0 and T.wordClass("Healing", 49) == "zero",
    "H. T-01: Healing is declared zero (no Healing/3 SP fold)")

  -- Consecration per-tick conversion (T-01): 0.35 per 8 s cast / 8 = 0.04375.
  local consecPin = ability(s4549, "consecration")
  check(type(consecPin) == "table" and consecPin.rate == 1.0,
    "H. Consecration rate is 1 tick/s")
  check(near(consecPin.k, 0.04375, 1e-12),
    "H. Consecration k is per tick 0.04375 (got " .. tostring(consecPin.k) .. ")")
  check(near(consecPin.k * 8, 0.35, 1e-12),
    "H. Consecration k x 8 ticks = the measured 0.35 per cast (got "
      .. tostring(consecPin.k * 8) .. ")")
  local refProbe = T.judge({ SpellPower = 1 }, {}, l48Spec, l48Totals)
  check(type(refProbe) == "table" and type(refProbe.terms) == "table",
    "H. 45-49 reference verdict exposes per-ability threat terms")
  if type(refProbe) == "table" and type(refProbe.terms) == "table" then
    local tot = 0
    for _, v in pairs(refProbe.terms) do tot = tot + v end
    local share = (refProbe.terms.consecration or 0) / tot
    -- Phase 1B re-pin (Hammer removal + Holy Strike 2.4x norm / holy = true): Consecration ~20.04% of TPS.
    -- t_0acffaae re-pin: the paladin melee terms now roll target dodge/parry
    -- (the shared declared target-avoidance table), so the melee share of
    -- reference TPS is smaller and the spell side is a larger share. Was
    -- 0.2004 before the avoidance channel.
    check(tot > 0 and near(share, 0.2199, 0.0005),
      "H. 45-49 Consecration is ~22.0% of TPS (got "
        .. string.format("%.2f%%", share * 100) .. ")")
  end
  -- t_0acffaae re-pin: dungeon SP weight after the target-avoidance channel
  -- (was 0.0010037; the smaller melee-threat denominator raises it).
  check(near(t4549.contexts.dungeon.SpellPower, 0.0010148, 5e-7),
    "H. 45-49 dungeon SP weight is ~0.0010148 (got "
      .. tostring(t4549.contexts.dungeon.SpellPower) .. ")")

  -- §7.2 Consecration ticks can crit — owner-reported / community source, NOT
  -- client-measured: tagged unverified, crit active in the formula, and the
  -- no-crit alternative perturbed into the band.
  local consec = ability(s4549, "consecration")
  check(consec.crit == true, "H. §7.2 Consecration crit is enabled")
  check(consec.critType == "spell", "H. §7.2 Consecration is spell-tagged")
  check(consec.critState == "unverified",
    "H. §7.2 Consecration crit is tagged unverified (got "
      .. tostring(consec.critState) .. ")")
  check(type(consec.critTag) == "string"
    and consec.critTag:find("owner-reported", 1, true) ~= nil
    and consec.critTag:find("community source", 1, true) ~= nil
    and consec.critTag:find("not client-measured", 1, true) ~= nil,
    "H. §7.2 Consecration crit tag is owner-reported / community source, not client-measured")
  check(consec.kState == "measured on live characters",
    "H. the Consecration coefficient is measured while its crit stays unverified")

  local pairCrit = { Crit = 14 }
  local withCrit = T.judge(pairCrit, {}, l48Spec, l48Totals)
  local savedCrit = consec.crit
  consec.crit = false
  local withoutCrit = T.judge(pairCrit, {}, l48Spec, l48Totals)
  consec.crit = savedCrit
  check(type(withCrit) == "table" and type(withoutCrit) == "table"
    and withCrit.margin > withoutCrit.margin,
    "H. §7.2 Consecration takes the crit factor in the formula ("
      .. tostring(withCrit and withCrit.margin) .. " vs "
      .. tostring(withoutCrit and withoutCrit.margin) .. ")")
  check(type(withCrit) == "table" and type(withoutCrit) == "table"
    and math.abs(withCrit.margin - withoutCrit.margin) <= withCrit.band + 1e-12,
    "H. §7.2 the no-crit alternative is carried inside the produced band")
  local pNames = T.perturbationNames("45-49", "dungeon")
  local hasConsecNoCrit = false
  for _, n in ipairs(pNames or {}) do
    if n:find("Consecration crit excluded", 1, true) ~= nil then hasConsecNoCrit = true end
  end
  check(hasConsecNoCrit,
    "H. §7.2 band sheet includes the Consecration-crit-excluded perturbation")
  local lowNames = T.perturbationNames("10-14", "dungeon")
  local lowHas = false
  for _, n in ipairs(lowNames or {}) do
    if n:find("Consecration crit excluded", 1, true) ~= nil then lowHas = true end
  end
  check(type(lowNames) == "table" and lowHas == false,
    "H. §7.2 no Consecration before 20 -> no Consecration-crit perturbation")

  -- §7.3 Agility does NOT feed spell crit: AGI is a melee-crit channel only.
  for _, a in ipairs(s4549.abilities) do
    if a.crit then
      check(a.critType == "melee" or a.critType == "spell",
        "H. §7.3 crit-able ability " .. a.id .. " declares a crit channel")
    end
  end
  check(ability(s4549, "judgement").critType == "spell"
    and ability(s4549, "consecration").critType == "spell",
    "H. §7.3 Judgement and Consecration are the spell-tagged crit abilities")
  -- Phase 1B: Hammer of the Righteous removed.
  for _, id in ipairs({ "white", "holy_strike_weapon", "holy_strike_holy",
    "seal_of_fury", "reckoning" }) do
    check(ability(s4549, id).critType == "melee",
      "H. §7.3 " .. id .. " is melee-tagged")
  end
  -- Behaviour: +20 Agi (1% melee crit) must be worth less threat than +14
  -- Crit rating (1% merged crit, which also raises spell crit). If AGI fed
  -- spell crit the two margins would be identical.
  local agi20 = T.judge({ Agility = 20 }, {}, l48Spec, l48Totals)
  local crit14 = T.judge({ Crit = 14 }, {}, l48Spec, l48Totals)
  check(type(agi20) == "table" and type(crit14) == "table",
    "H. §7.3 Agi and Crit pairs both judge")
  if type(agi20) == "table" and type(crit14) == "table" then
    check(agi20.margin > 0, "H. §7.3 AGI still has a melee-crit threat channel")
    check(agi20.margin < crit14.margin,
      "H. §7.3 +20 Agi (melee crit only) is worth less than +14 Crit rating (merged) ("
        .. tostring(agi20.margin) .. " vs " .. tostring(crit14.margin) .. ")")
    check(not near(agi20.margin, crit14.margin, 1e-9),
      "H. §7.3 AGI does not feed spell crit: the Agi and Crit margins differ")
  end
  local row = t4549.contexts.dungeon
  -- Hoist the weights into locals before multiplying: the inline form
  -- `20 * row.Agility < 14 * row.Crit` hits Lua 5.1.1 codegen bug #6 (see the
  -- header) and evaluates as `(20 * Agi) < (Crit * Crit)` there.
  local wAgi, wCrit = row.Agility, row.Crit
  local agiProd, critProd = 20 * wAgi, 14 * wCrit
  check(wAgi > 0 and wCrit > 0 and agiProd < critProd,
    "H. §7.3 weight table: 20 Agi < 14 Crit rating (spell crit excludes AGI)")

  -- §7.10 Shieldsworn / BLOCK (block value) stays threat-zero, confirmed.
  local zv = T.judge({ Block = 20 }, {}, l48Spec, l48Totals)
  check(type(zv) == "table" and zv.margin == 0 and zv.state == "neu",
    "H. §7.10 BLOCK (block value) stays threat-zero with Shieldsworn")
  local hs = ability(s4549, "holy_shield")
  check(hs ~= nil and hs.threatMult == 1.20 and near(hs.k, 0.07, 1e-12),
    "H. §7.10 Holy Shield stays a flat-damage +20% threat term (k=0.07, no block value)")
  -- P-02: Righteous Fury is active from 10-14
  check(T.TALENT_BY_BRACKET["10-14"].righteousFury == true,
    "P-02. TALENT_BY_BRACKET['10-14'].righteousFury == true")
end

if failed == 0 then
  print(string.format("threat_arbitration_spec: %d check(s), 0 failed", checks))
  print("threat_arbitration_spec: ok")
else
  print(string.format("threat_arbitration_spec: %d of %d check(s) failed", failed, checks))
  os.exit(1)
end
