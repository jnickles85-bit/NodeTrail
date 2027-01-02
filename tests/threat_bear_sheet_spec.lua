-- threat_bear_sheet_spec.lua — A7(b) DRUID (Feral Bear) tank threat sheet
-- (kit `prot_bear`) in MightiePack/Modules/Models/Threat.lua; card
-- t_9c5ebc90, design `2026-12-17-a7b-bear-threat-sheet-design.md` (Lena,
-- t_74232ed1; design-review comment 154) with the director rulings F1-F10
-- (Mira, 2026-12-17).
--
-- The design note is the spec (D1-D16, §2-§13). What this spec pins
-- (AC1-AC11, sections A-K, plus L mutations):
--   A.  AC1  T.applies: the two DRUID bear keys true; feral_cat, HUNTER,
--            PALADIN holy/ret false; the paladin and warrior tank keys still
--            true.
--   B.  AC2  The paladin and warrior paths are unchanged: T.SHEETS (13),
--            T.STAMP (measured cells intact), the paladin L48 anchors, the
--            2-arg wordClass counts, the 2-arg weightTable pins, the warrior
--            sheet + stamp and the warrior A1 anchor.
--   C.  AC3  The bear sheet: 13 brackets, kit prot_bear, declared, stamp,
--            talentProfile, numeric reference, unlockTop + talent gating,
--            base/flat = base60/flat60 x top/60; the bracket ability sets
--            (8 at 45-49, 7 at 25-29, 3 at 10-14, 1 at 1-4; Swipe stays rate 0).
--   D.  AC4  Word classes over Verdict's 54 KNOWN words: 7 priced / 41 zero /
--            6 refused with the §8.1 ordered lists; unknown refused; 2-arg
--            paladin counts 12/35/7; order-array lengths 7/41/6.
--   E.  AC5  The judge on the §11 anchors (margin/band pinned from the
--            declared sheet, states, driving, byContext, bracket edges).
--            ERRATUM 1: the design's critMult prose says "2.2 at 2/2" while
--            its formula is 2.0 x (1 + 0.10*ni) = 2.4 at 2/2; the prototype
--            and every table in §4.3/§8.2/§11 were computed with the formula
--            (2.4). The build follows the formula; TPS, weights and every
--            margin/band reproduce the tables. ERRATUM 2: the design aid's
--            "Lacerate bleed ticks can crit" band item was inert (it gated
--            the crit of lacerate_hit, which already crits); the build makes
--            the declared alternative live (D6/§5.2: "band: ticks crit at
--            the melee rate"), so the A5 band is 0.089/0.090/0.091 (driver
--            that item) instead of the table's ±0.08 (driver crit multiplier)
--            — the same state (pos), +0.010/0.011 pp above the printed cell.
--            Every other anchor matches to 0.005 pp.
--   F.  AC6  Refusals: no_totals, secret_totals, incomplete_totals,
--            moves_nothing, moves_unpriced (WeaponDps, WeaponSpeed,
--            WeaponSkill, Haste, ExpertiseRating, SpellPenetration),
--            not_threat_spec (feral_cat, warrior arms), no_band; TankAuthority's
--            two wordClass call sites pass spec.
--   G.  AC7  Perturbation names and counts (69 at 45-49 dungeon, 68 leveling,
--            69 raid; 67 at 60 dungeon; 24 at 1-4 dungeon); the §7 pending
--            names; raid-only 9% hit cap absent from leveling/dungeon; the
--            dungeon-only 6% spell cap; sub-60 Agi->crit absent at 60; band 0
--            with nil bandSource on a zero-margin pair; produced == 0 ->
--            no_band.
--   H.  AC8  T.BEAR_STAMP (declared, verified false, measuredByOwner false,
--            measuredCells empty, the 12 pendingMeasurement names); every
--            sheet carries it; T.STAMP and T.WARRIOR_STAMP untouched.
--   I.  AC9  T.ReadTotals(spec) bear branch on a stubbed client: weaponDps =
--            (min+max)/2/speed - ap/14; combat -> cache/nil; secret -> nil;
--            GetCritChance (not GetSpellCritChance); no weaponSpeed and no
--            totals.tank; missing weapon -> reference weapon, never
--            paper-doll DPS; paladin TankAuthority.decide parity.
--   J.  AC10 No shipped verdict moves: T.ENABLED false, not on Verdict.models,
--            V.evaluate unchanged; TA.owns(DRUID/*) is TRUE since the tank
--            authority took the five keys (t_48df0c04) — class first, so
--            PALADIN.feral_bear stays false and WARRIOR.prot is true too.
--   K.  AC11 The P1 handshake: T.wordClass(w, 49, bearSpec) lines up with
--            P1's survival table (6/29/16/3): the 16-word unmeasured list
--            drops Hit/Crit/Expertise leaving the §8.3 13-word tail; Tank.lua
--            untouched.
--
-- Run from the repo root:  lua5.1 tests/threat_bear_sheet_spec.lua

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
    and math.abs(a - b) <= (eps or 1e-9)
end
local function join(list) return table.concat(list or {}, ",") end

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

-- ── The parser's 54-word KNOWN vocabulary, read out of Verdict.lua ─────────
local function readKnownWords()
  local f = assert(io.open(TOUCH .. "ChestAdvisor/Verdict.lua", "r"))
  local text = f:read("*a")
  f:close()
  local block = text:match("local KNOWN = {(.-)\n}")
  assert(type(block) == "string", "Verdict.KNOWN table not found")
  local out = {}
  for w in block:gmatch('%["([%w]+)"%]%s*=%s*true') do
    if not out[w] then out[w] = true end
  end
  return out
end
local KNOWN = readKnownWords()
local knownList = {}
for w in pairs(KNOWN) do knownList[#knownList + 1] = w end
table.sort(knownList)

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

-- A paladin pair + totals for the AC2 / AC10 before-after evaluation.
local palTotals = {
  level = 48, pool = 0, regenCasting = 0, crit = 5, haste = 0,
  hpPerStamina = 15, bonusHealing = 200, bonusDamage = 159,
  stats = {
    Strength = 170, Agility = 75, Stamina = 190,
    Intellect = 130, Spirit = 95, Armor = 3100,
  },
}
local palSpec = {
  class = "PALADIN", weightsKey = "prot", level = 48, context = "dungeon",
  role = "spell", clientRole = "TANK", profileSource = "talents",
  talentTree = "Protection", order = V.classRoleOrder("PALADIN", "spell"),
}
local palCandLines = {
  "Khan's Mantle", "Soulbound", "Shoulder", "420 Armor",
  "+12 Agility", "+5 Stamina",
  "Equip: Increases damage and healing done by magical spells and effects by up to 7.",
}
local palEqLines = {
  "Berylline Pads", "Soulbound", "Shoulder", "265 Armor",
  "+10 Stamina", "+10 Intellect", "Requires Level 45",
}
local beforeModels = modelNames()
local beforeCount = #(V.models or {})
local beforeVerdict, beforeReason = V.evaluate(palCandLines, palEqLines, palSpec, nil, "Shoulder", palTotals)

local T = assert(loadfile(MODELS .. "Threat.lua"))("MightiePack", pkg)
local afterModels = modelNames()
local afterCount = #(V.models or {})
local afterVerdict, afterReason = V.evaluate(palCandLines, palEqLines, palSpec, nil, "Shoulder", palTotals)

local TA = assert(loadfile(MODELS .. "TankAuthority.lua"))("MightiePack", pkg)
check(type(TA) == "table" and type(TA.decide) == "function" and V.tankAuthority == TA,
  "the TankAuthority loads on top of the stack (published on Verdict.tankAuthority)")

local bearSpec = { class = "DRUID", weightsKey = "feral_bear", level = 49, context = "dungeon" }
local function bspec(key, ctx, lv)
  return { class = "DRUID", weightsKey = key or "feral_bear", context = ctx or "dungeon", level = lv or 48 }
end
local wspec = { class = "WARRIOR", weightsKey = "prot", level = 49, context = "dungeon" }
local function ability(sheet, id)
  for _, a in ipairs(sheet.abilities or {}) do
    if a.id == id then return a end
  end
  return nil
end
local function idsOf(bk)
  local out = {}
  for _, a in ipairs(T.BEAR_SHEETS[bk].abilities) do out[#out + 1] = a.id end
  return out
end

-- ═══════════════════════════════════════════════════════════════════════════
-- A. AC1 — T.applies
-- ═══════════════════════════════════════════════════════════════════════════
for _, k in ipairs({ "feral_bear", "feral_bear_offensive" }) do
  check(T.applies({ class = "DRUID", weightsKey = k }) == true,
    "A. applies to DRUID." .. k)
end
for _, k in ipairs({ "prot", "prot_defensive", "prot_offensive" }) do
  check(T.applies({ class = "PALADIN", weightsKey = k }) == true,
    "A. paladin " .. k .. " still applies")
  check(T.applies({ class = "WARRIOR", weightsKey = k }) == true,
    "A. warrior " .. k .. " still applies")
end
for _, pair in ipairs({
  { "DRUID", "feral_cat" }, { "DRUID", "balance" }, { "DRUID", "resto" },
  { "HUNTER", "beast_mastery" }, { "HUNTER", "marksmanship" },
  { "PALADIN", "holy" }, { "PALADIN", "ret" },
  { "WARRIOR", "arms" }, { "WARRIOR", "fury" },
  { "MAGE", "fire" }, { "PRIEST", "holy" },
}) do
  check(T.applies({ class = pair[1], weightsKey = pair[2] }) == false,
    "A. excludes " .. pair[1] .. "." .. pair[2])
end
check(T.applies(nil) == false and T.applies({}) == false, "A. nil/empty spec does not apply")
check(T.SPEC_PROFILES.DRUID.feral_bear.kit == "prot_bear"
  and T.SPEC_PROFILES.DRUID.feral_bear_offensive.kit == "prot_bear",
  "A. DRUID's two tank keys map to kit prot_bear")

-- ═══════════════════════════════════════════════════════════════════════════
-- B. AC2 — the paladin (and warrior) paths are unchanged
-- ═══════════════════════════════════════════════════════════════════════════
local palSheetCount = 0
for _ in pairs(T.SHEETS) do palSheetCount = palSheetCount + 1 end
check(palSheetCount == 13 and #T.BRACKET_ORDER == 13,
  "B. T.SHEETS still has the 13 paladin bracket sheets (got " .. palSheetCount .. ")")
check(T.SHEETS["45-49"] ~= nil and T.SHEETS["45-49"].kit == nil,
  "B. the paladin sheet table is untouched (no kit field added)")
check(T.SHEETS["45-49"].declared == true and T.SHEETS["45-49"].stamp == T.STAMP,
  "B. paladin sheet 45-49 carries T.STAMP")
-- Phase 1B: Hammer of the Righteous removed -> 9 abilities in 45-49.
check(#T.SHEETS["45-49"].abilities == 9,
  "B. paladin 45-49 has its 9 abilities (Hammer removed in Phase 1B)")
check(near(T.SHEETS["45-49"].reference.spellPower, 159 * 49 / 47, 1e-9),
  "B. paladin 45-49 reference spellPower is still 159 x 49/47")

check(T.STAMP.state == "formula-derived from a declared sheet"
  and T.STAMP.measuredByOwner == true
  and #(T.STAMP.measuredCells or {}) == 5,
  "B. T.STAMP unchanged (declared state, measuredByOwner true, 5 measured cells)")

-- 2-arg wordClass counts on the paladin sheet: 11 priced / 36 zero / 7 refused (Batch A T-01: Healing -> zero).
do
  local c = { priced = 0, zero = 0, refused = 0 }
  for _, w in ipairs(knownList) do
    local cls = T.wordClass(w, 49)
    if c[cls] then c[cls] = c[cls] + 1 end
  end
  -- t_0acffaae re-pin: Expertise is PRICED for the paladin kit (was refused),
  -- so the 2-arg paladin counts move 11/36/7 -> 12/36/6.
  check(c.priced == 12 and c.zero == 36 and c.refused == 6,
    "B. 2-arg wordClass counts 12/36/6 (got " .. c.priced .. "/" .. c.zero .. "/" .. c.refused .. ")")
  check(T.wordClass("Intellect", 49) == "priced" and T.wordClass("Spirit", 15) == "refused",
    "B. 2-arg wordClass keeps the paladin answers")
  -- a paladin spec as third arg keeps the paladin answer; a warrior spec the
  -- warrior answer.
  check(T.wordClass("Intellect", 49, { class = "PALADIN", weightsKey = "prot" }) == "priced"
    and T.wordClass("Block", 49, { class = "WARRIOR", weightsKey = "prot" }) == "priced"
    and T.wordClass("FeralAttackPower", 49, { class = "WARRIOR", weightsKey = "prot" }) == "zero",
    "B. the non-bear spec branches of wordClass are unchanged")
end

-- Paladin L48 anchors: the captured base values (margin, band, state, driving).
do
  local l48Totals = {
    level = 48, pool = 0, regenCasting = 0, crit = 5, haste = 0,
    hpPerStamina = 15, bonusHealing = 200 * 48 / 47, bonusDamage = 159 * 48 / 47,
    stats = {
      Strength = 170 * 48 / 47, Agility = 75 * 48 / 47, Stamina = 190 * 48 / 47,
      Intellect = 130 * 48 / 47, Spirit = 95 * 48 / 47, Armor = 3100 * 48 / 47,
    },
  }
  local l48Spec = { class = "PALADIN", weightsKey = "prot", level = 48, context = "dungeon",
    role = "spell", clientRole = "TANK" }
  local mantlePure = { Armor = 155, Agility = 12, Stamina = -5 }
  local mantleReal = { Armor = 155, Agility = 12, Stamina = -5, Intellect = -10, SpellPower = -7 }
  local capeReal = { Armor = -5, Agility = 6, Stamina = -2, Intellect = -5, Healing = -8, SpellDamage = -3 }
  local mp = T.judge(mantlePure, {}, l48Spec, l48Totals)
  local mr = T.judge(mantleReal, {}, l48Spec, l48Totals)
  local cr = T.judge(capeReal, {}, l48Spec, l48Totals)
  -- B3-08 + C1-9 re-pin (RF 1.80x all threat + Shieldsworn 6s HS + free HS proc).
  check(type(mp) == "table" and near(mp.margin, 0.002976281456, 1e-9)
    and near(mp.band, 0.000578734637, 1e-9) and mp.state == "neu"
    and mp.driving == "white swings" and mp.kit == "prot_paladin",
    "B. paladin mantlePure anchor matches B3-08+C1-9 (margin/band/state/driving)")
  check(type(mr) == "table" and near(mr.margin, -0.003330515603, 1e-9)
    and near(mr.band, 0.000660563926, 1e-9) and mr.state == "neg"
    and mr.driving == "Consecration",
    "B. paladin mantleReal anchor matches B3-08+C1-9")
  check(type(cr) == "table" and near(cr.margin, -0.001240893648, 1e-9)
    and near(cr.band, 0.000299289613, 1e-9) and cr.state == "neg"
    and cr.driving == "white swings",
    "B. paladin capeReal anchor matches B3-08+C1-9")
end

-- 2-arg weightTable pins (re-pinned for B3-08 + C1-9).
do
  local t = T.weightTable("45-49")
  check(type(t) == "table" and t.stamp == T.STAMP and t.unit == T.UNIT,
    "B. 2-arg weightTable still returns the paladin table")
  local r = t.contexts.dungeon
  check(near(r.SpellPower, 0.000841499121, 5e-12)
    and near(r.Hit, 0.000874085563, 5e-12)
    and near(r.Strength, 0.000748533675, 5e-12)
    and near(r.BlockChance, 0.001843928303, 5e-12),
    "B. paladin 45-49 dungeon weight pins match B3-08+C1-9")
  local r60 = T.weightTable("60").contexts.dungeon
  check(near(r60.SpellPower, 0.000651008317, 5e-12),
    "B. paladin 60 dungeon SpellPower pin matches B3-08+C1-9")
end

-- The warrior sheet (built in t_1ea9c8f2) is untouched by this build.
do
  local wCount = 0
  for _ in pairs(T.WARRIOR_SHEETS) do wCount = wCount + 1 end
  check(wCount == 13 and T.WARRIOR_STAMP ~= nil
    and T.WARRIOR_STAMP.measuredByOwner == false
    and #(T.WARRIOR_STAMP.pendingMeasurement or {}) == 9,
    "B. T.WARRIOR_SHEETS (13) and T.WARRIOR_STAMP carry B3-05 pendingMeasurement (9)")
  local wsnap48 = {
    strength = 170.0, agility = 75.0, attackPower = 340.0,
    weaponDps = 50.0 * (48 / 60.0), weaponSpeed = 2.0,
    crit = 5.0, hit = 0.0, expertise = 0.0, blockValue = 0.9 * 48, level = 48,
  }
  local wv = T.judge({ Strength = 15 }, { Stamina = 15 },
    { class = "WARRIOR", weightsKey = "prot", context = "dungeon", level = 48 },
    { level = 48, threat = wsnap48 })
  -- Batch A (T-03 + T-04) + W-10 (0.05*dStr on block value) re-pin.
  check(type(wv) == "table" and near(wv.margin, 0.0140226937, 1e-9)
    and near(wv.band, 0.0023718831, 1e-9) and wv.kit == "prot_warrior"
    and wv.stamp == T.WARRIOR_STAMP,
    "B. the warrior A1 anchor matches W-10 (kit prot_warrior, margin/band pinned)")
  local t = T.weightTable("45-49", wspec)
  check(type(t) == "table" and t.kit == "prot_warrior"
    and type(t.contexts.dungeon.Block) == "number",
    "B. warrior weightTable branch unchanged")
  check(#T.perturbationNames("45-49", "dungeon", wspec) == 56,
    "B. warrior perturbationNames branch updated (56 names, B3-05/C1-8)")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- C. AC3 — the bear sheet
-- ═══════════════════════════════════════════════════════════════════════════
local bSheetCount = 0
for _ in pairs(T.BEAR_SHEETS) do bSheetCount = bSheetCount + 1 end
check(bSheetCount == 13, "C. T.BEAR_SHEETS has 13 bracket sheets (got " .. bSheetCount .. ")")
check(type(T.BEAR_ABILITIES) == "table" and #T.BEAR_ABILITIES == 8,
  "C. T.BEAR_ABILITIES declares 8 ability defs")
check(type(T.BEAR_REFERENCE) == "table", "C. T.BEAR_REFERENCE exists")
check(type(T.BEAR_TALENT_BY_BRACKET) == "table", "C. T.BEAR_TALENT_BY_BRACKET exists")
check(type(T.BEAR_CONTEXTS) == "table"
  and T.BEAR_CONTEXTS.leveling.miss == 5 and T.BEAR_CONTEXTS.leveling.dodge == 5.0
  and T.BEAR_CONTEXTS.leveling.parry == 5.0 and T.BEAR_CONTEXTS.leveling.block == 5.0
  and T.BEAR_CONTEXTS.leveling.glancing == 10 and near(T.BEAR_CONTEXTS.leveling.glancePenalty, 0.05, 1e-12)
  and T.BEAR_CONTEXTS.dungeon.miss == 6 and T.BEAR_CONTEXTS.dungeon.dodge == 5.5
  and T.BEAR_CONTEXTS.dungeon.parry == 11.0 and T.BEAR_CONTEXTS.dungeon.glancing == 30
  and near(T.BEAR_CONTEXTS.dungeon.glancePenalty, 0.15, 1e-12)
  and T.BEAR_CONTEXTS.raid.miss == 8 and T.BEAR_CONTEXTS.raid.dodge == 6.5
  and T.BEAR_CONTEXTS.raid.parry == 14.0 and T.BEAR_CONTEXTS.raid.glancing == 40
  and near(T.BEAR_CONTEXTS.raid.glancePenalty, 0.35, 1e-12),
  "C. T.BEAR_CONTEXTS is the §12.1 attack table (dodge/parry/block/glancing/penalty per context)")

local BREf_FIELDS = { "strength", "agility", "crit", "hit", "expertise",
  "weaponDps", "formSpeed", "agiPerCrit" }
for _, b in ipairs(T.BRACKETS) do
  local sh = T.BEAR_SHEETS[b.key]
  check(type(sh) == "table", "C. bear sheet " .. b.key .. " exists")
  if type(sh) == "table" then
    check(sh.kit == "prot_bear", "C. " .. b.key .. " kit prot_bear")
    check(sh.declared == true, "C. " .. b.key .. " declared")
    check(sh.stamp == T.BEAR_STAMP, "C. " .. b.key .. " carries T.BEAR_STAMP")
    check(sh.unit == T.UNIT, "C. " .. b.key .. " carries the unit")
    check(near(sh.formMult, 2.15, 1e-12) and near(sh.formSpeed, 2.5, 1e-12),
      "C. " .. b.key .. " formMult 2.15, formSpeed 2.5")
    check(join(T.BEAR_FORM_ALTERNATIVES or {}) == "1.5,1.3",
      "C. T.BEAR_FORM_ALTERNATIVES is 1.50 (Oct 8) / 1.30 (Classic)")
    local tal = sh.talentProfile
    check(type(tal) == "table" and type(tal.sharpenedClaws) == "number"
      and type(tal.feralInstinct) == "number" and type(tal.savageFury) == "number"
      and type(tal.predatoryStrikes) == "number" and type(tal.lacerate) == "number"
      and type(tal.leaderOfThePack) == "number" and type(tal.primalBite) == "number"
      and type(tal.naturalInstinct) == "number" and type(tal.rendAndTear) == "number",
      "C. " .. b.key .. " talentProfile is the §4.2 row")
    if b.key == "60" then
      check(tal.naturalist == 5 and tal.genesis == 5,
        "C. 60 naturalist 5, genesis 5 (Archon 9/32/10, C1-6)")
    else
      check(tal.naturalist == 0 and tal.genesis == 0,
        "C. " .. b.key .. " naturalist 0, genesis 0 (sub-60)")
    end
    local ref = sh.reference
    local allNum = type(ref) == "table"
    if allNum then
      for _, f in ipairs(BREf_FIELDS) do
        if type(ref[f]) ~= "number" then allNum = false end
      end
    end
    check(allNum, "C. " .. b.key .. " reference is numeric in every field")
    check(type(sh.abilities) == "table" and #sh.abilities > 0, "C. " .. b.key .. " declares abilities")
    check(sh.agiPerCrit ~= nil and near(sh.agiPerCrit, 20 * b.top / 60, 1e-9),
      "C. " .. b.key .. " agiPerCrit = 20 x top/60")
    check(near(sh.critMult, 2.0 * (1 + 0.10 * tal.naturalInstinct), 1e-12),
      "C. " .. b.key .. " critMult = 2.0 x (1 + 0.10 x naturalInstinct) (2.4 at 2/2)")
    check(near(sh.maulRate, 0.20, 1e-12) and near(sh.lacerateStacks, 2.0, 1e-12),
      "C. " .. b.key .. " maulRate 0.20, lacerateStacks 2.0")
    for _, a in ipairs(sh.abilities or {}) do
      check(a.unlockTop <= b.top, "C. " .. b.key .. " ability " .. a.id .. " unlocked by top")
      if a.talent ~= nil then
        check((tal[a.talent] or 0) > 0, "C. " .. b.key .. " " .. a.id .. " talent flag set")
      end
      check(near(a.base, (a.base60 or 0) * b.top / 60, 1e-9),
        "C. " .. b.key .. " " .. a.id .. " base = base60 x top/60")
      check(near(a.flat, (a.flat60 or 0) * b.top / 60, 1e-9),
        "C. " .. b.key .. " " .. a.id .. " flat = flat60 x top/60")
      check(a.baseState == "formula-derived from a declared sheet"
        and a.flatState == "formula-derived from a declared sheet"
        and a.rateState == "formula-derived from a declared sheet"
        and a.critState == "formula-derived from a declared sheet"
        and a.multState == "formula-derived from a declared sheet",
        "C. " .. b.key .. " " .. a.id .. " cells are declared")
      check(a.kMeasuredByOwner == nil and a.flatMeasuredByOwner == nil
        and a.baseMeasuredByOwner == nil,
        "C. " .. b.key .. " " .. a.id .. " carries no measured-by-owner tag")
    end
  end
end

-- The bracket ability sets (AC3: 8 at 45-49, 7 at 25-29, 3 at 10-14, 1 at 1-4).
do
  local s4549 = idsOf("45-49")
  check(#s4549 == 8 and join(s4549)
    == "white,maul,demoralizing_roar,swipe,faerie_fire,lacerate_hit,lacerate_bleed,primal_bite",
    "C. 45-49 has the 8 rows (got " .. join(s4549) .. ")")
  check(#idsOf("60") == 8 and join(idsOf("60")) == join(s4549), "C. 60 has the same 8 rows")
  check(#idsOf("40-44") == 8, "C. 40-44 adds Primal Bite (8 rows)")
  check(#idsOf("35-39") == 7 and join(idsOf("35-39"))
    == "white,maul,demoralizing_roar,swipe,faerie_fire,lacerate_hit,lacerate_bleed",
    "C. 35-39 has 7 rows (Primal Bite talent 1/1 but its row stores level 40)")
  check(#idsOf("25-29") == 7 and join(idsOf("25-29")) == join(idsOf("35-39")),
    "C. 25-29 has 7 rows (Lacerate gated by the talent; no Primal Bite)")
  check(#idsOf("20-24") == 5 and join(idsOf("20-24"))
    == "white,maul,demoralizing_roar,swipe,faerie_fire",
    "C. 20-24 has 5 rows (no Lacerate before the row-4 talent)")
  check(#idsOf("15-19") == 5, "C. 15-19 adds Swipe (5 rows)")
  check(#idsOf("10-14") == 3 and join(idsOf("10-14"))
    == "white,maul,demoralizing_roar",
    "C. 10-14 has 3 rows: white, Maul, Demoralizing Roar (got " .. join(idsOf("10-14")) .. ")")
  check(#idsOf("5-9") == 1 and #idsOf("1-4") == 1 and join(idsOf("1-4")) == "white",
    "C. 1-4 and 5-9 have white only")
  local sw = ability(T.BEAR_SHEETS["45-49"], "swipe")
  check(sw ~= nil and sw.rate == 0 and sw.kAP == 0.03 and sw.threatMult == nil
    and sw.mult == 1.75, "C. Swipe stays in the sheet at rate 0 (AoE only), kAP 0.03, mult 1.75")
end

-- The declared values of the 8 rows at 45-49.
do
  local sh = T.BEAR_SHEETS["45-49"]
  local w = ability(sh, "white")
  check(w.base60 == 0 and w.kAP == 0 and w.weaponM == 1.0 and w.flat60 == 0
    and w.mult == 1.0 and w.hitType == "melee" and w.crit == true and w.rateKind == "white",
    "C. white: weaponM 1, mult 1, melee hit + crit")
  local ml = ability(sh, "maul")
  check(ml.base60 == 128 and near(ml.base, 128 * 49 / 60, 1e-9) and ml.kAP == 0
    and ml.weaponM == 1.0 and ml.flat60 == 0 and ml.mult == 1.2 and ml.crit == true
    and ml.multPending == true and ml.rateKind == "maul",
    "C. Maul: base 128 x49/60, weaponM 1, mult 1.2 pending, on-next-swing rate")
  local dr = ability(sh, "demoralizing_roar")
  check(dr.flat60 == 90 and near(dr.flat, 90 * 49 / 60, 1e-9) and dr.hitType == "none"
    and dr.crit == false and near(dr.rate, 1 / 30, 1e-12) and dr.flatPending == true,
    "C. Demoralizing Roar: flat 90 x49/60, no hit roll, no crit, rate 1/30")
  local ff = ability(sh, "faerie_fire")
  check(ff.flat60 == 108 and near(ff.flat, 108 * 49 / 60, 1e-9) and ff.hitType == "spell"
    and ff.crit == false and near(ff.rate, 1 / 40, 1e-12) and ff.flatPending == true,
    "C. Faerie Fire: flat 108 x49/60, spell hit, no crit, rate 1/40")
  local lh = ability(sh, "lacerate_hit")
  check(lh.base60 == 0 and lh.weaponM == 0.40 and lh.flat60 == 0 and lh.mult == 1.5
    and lh.hitType == "melee" and lh.crit == true and near(lh.rate, 1 / 3, 1e-12)
    and lh.talent == "lacerate", "C. Lacerate hit: weaponM 0.40, mult 1.5, melee crit, rate 1/3")
  local lb = ability(sh, "lacerate_bleed")
  check(lb.base60 == 75 and near(lb.base, 75 * 49 / 60, 1e-9) and lb.weaponM == 0
    and lb.mult == 2.3 and lb.crit == false and near(lb.rate, 1 / 3, 1e-12),
    "C. Lacerate bleed: base 75 x49/60, mult 2.3, no crit, rate 1/3")
  local pb = ability(sh, "primal_bite")
  check(pb.base60 == 77 and near(pb.base, 77 * 49 / 60, 1e-9) and pb.weaponM == 1.0
    and pb.mult == 2.1 and pb.crit == true and near(pb.rate, 1 / 6, 1e-12)
    and pb.talent == "primalBite", "C. Primal Bite: base 77 x49/60, weaponM 1, mult 2.1, rate 1/6")
  check(join(ml.pendingMeasurement or {}) == "maul.threatMult"
    and join(lh.pendingMeasurement or {}) == "lacerate.hitMult,lacerate.directHitWeaponShare"
    and join(lb.pendingMeasurement or {}) == "lacerate.bleedMult"
    and join(pb.pendingMeasurement or {}) == "primal_bite.threatMult"
    and join(dr.pendingMeasurement or {}) == "demoralizing_roar.rankLadder"
    and join(ff.pendingMeasurement or {}) == "faerie_fire.flat",
    "C. pending cells flagged on the ability rows")
  local sw = ability(sh, "swipe")
  check(join(sw.pendingMeasurement or {}) == "swipe.threatMult,swipe.apCoef",
    "C. Swipe pendingMeasurement is swipe.threatMult + swipe.apCoef")
end

-- Reference character scaling (design §4.1) and the §4.3 table.
do
  local r = T.BEAR_SHEETS["45-49"].reference
  check(near(r.strength, 170 * 49 / 47, 1e-9) and near(r.agility, 75 * 49 / 47, 1e-9)
    and near(r.stamina, 190 * 49 / 47, 1e-9) and near(r.armor, 3100 * 49 / 47, 1e-9),
    "C. 45-49 reference pools scaled x49/47")
  check(near(r.formAp, 3 * 49, 1e-9) and near(r.predatoryStrikesAp, 1.5 * 49, 1e-9)
    and near(r.attackPower, 2 * 170 * 49 / 47 + 3 * 49 + 1.5 * 49, 1e-9),
    "C. 45-49 reference AP = 2 Str + 3 x top + 1.5 x top x PS/3")
  check(near(r.weaponDps, 50 * 49 / 60, 1e-9) and near(r.formSpeed, 2.5, 1e-12)
    and near(r.agiPerCrit, 20 * 49 / 60, 1e-9) and r.hit == 0 and r.expertise == 0,
    "C. 45-49 reference weapon 50 x49/60, formSpeed 2.5, agiPerCrit 20 x49/60, hit/exp 0")
  check(near(r.crit, 5 + (75 * 49 / 47) / (20 * 49 / 60) + 3 * 2 + 3 * 1, 1e-9),
    "C. 45-49 all-in crit = 5 + Agi/agiPerCrit + 3 x Sharpened Claws + 3 x Leader of the Pack")
  local r60 = T.BEAR_SHEETS["60"].reference
  check(near(r60.attackPower, 2 * 170 * 60 / 47 + 180 + 90, 1e-9)
    and near(r60.weaponDps, 50, 1e-9) and near(r60.agiPerCrit, 20, 1e-9)
    and near(r60.crit, 5 + (75 * 60 / 47) / 20 + 6 + 3, 1e-9),
    "C. 60 reference AP 704.04, weapon 50, agiPerCrit 20, crit 18.787")
  local r14 = T.BEAR_SHEETS["10-14"].reference
  check(near(r14.attackPower, 2 * 170 * 14 / 47 + 42, 1e-9)
    and near(r14.crit, 5 + (75 * 14 / 47) / (20 * 14 / 60), 1e-9),
    "C. 10-14 reference: no Predatory Strikes, no Sharpened Claws, no Leader of the Pack")
end

-- Talent rows (§4.2).
check(T.BEAR_SHEETS["1-4"].talentProfile.sharpenedClaws == 0
  and T.BEAR_SHEETS["10-14"].talentProfile.feralInstinct == 3
  and T.BEAR_SHEETS["15-19"].talentProfile.sharpenedClaws == 2
  and T.BEAR_SHEETS["20-24"].talentProfile.predatoryStrikes == 3
  and T.BEAR_SHEETS["25-29"].talentProfile.lacerate == 1
  and T.BEAR_SHEETS["30-34"].talentProfile.leaderOfThePack == 1
  and T.BEAR_SHEETS["35-39"].talentProfile.primalBite == 1
  and T.BEAR_SHEETS["45-49"].talentProfile.rendAndTear == 5
  and T.BEAR_SHEETS["60"].talentProfile.naturalInstinct == 2,
  "C. per-bracket talent rows follow §4.2")

-- Reference TPS per bracket (§4.3; the design table's one-decimal column).
do
  local TPS = {
    { "1-4", 5.9, 5.0, 3.9 }, { "5-9", 13.2, 11.3, 8.7 }, { "10-14", 60.4, 53.8, 47.0 },
    { "15-19", 93.6, 83.6, 73.2 }, { "20-24", 124.2, 110.8, 96.9 },
    { "25-29", 256.6, 230.3, 205.3 }, { "30-34", 320.1, 287.4, 256.3 },
    { "35-39", 373.5, 335.4, 299.3 }, { "40-44", 645.9, 581.8, 524.3 },
    { "45-49", 719.3, 648.0, 583.9 }, { "50-54", 792.7, 714.1, 643.4 },
    { "55-59", 866.1, 780.2, 703.0 }, { "60", 978.5, 881.5, 794.3 },
  }
  local ZD = { dStr = 0, dAgi = 0, dAP = 0, dHitRating = 0, dCritRating = 0, dExp = 0 }
  for _, row in ipairs(TPS) do
    local sh = T.BEAR_SHEETS[row[1]]
    local snap = {
      strength = sh.reference.strength, agility = sh.reference.agility,
      attackPower = sh.reference.attackPower, weaponDps = sh.reference.weaponDps,
      crit = sh.reference.crit, hit = 0, expertise = 0, level = sh.top,
    }
    for i, ck in ipairs({ "leveling", "dungeon", "raid" }) do
      local v = T.evaluateBearContext(snap, sh, T.BEAR_CONTEXTS[ck], ZD)
      check(type(v) == "table" and math.abs(v.threatEq - row[2 + i - 1]) <= 0.06,
        string.format("C. %s/%s reference TPS agrees with §4.3 (%.1f vs %.1f)",
          row[1], ck, v and v.threatEq or -1, row[2 + i - 1]))
    end
  end
end

-- ═══════════════════════════════════════════════════════════════════════════
-- D. AC4 — word classes over the 54 KNOWN words
-- ═══════════════════════════════════════════════════════════════════════════
local PRICED_W = { "Strength", "Agility", "AttackPower", "FeralAttackPower", "Hit", "Crit", "Expertise" }
local REFUSED_W = { "WeaponDps", "WeaponSpeed", "WeaponSkill", "ExpertiseRating", "Haste", "SpellPenetration" }
local ZERO_W = {
  "Stamina", "Armor", "BonusArmor",
  "Intellect", "Spirit", "MP5", "HP5",
  "SpellPower", "HolyPower", "SpellDamage", "Healing",
  "Dodge", "Parry", "Block", "BlockChance", "Defense",
  "RangedAttackPower",
  "FirePower", "FrostPower", "ShadowPower", "NaturePower", "ArcanePower", "WandDps",
  "Herbalism", "Mining", "Skinning", "Fishing", "Cooking", "FirstAid",
  "Enchanting", "Alchemy", "Blacksmithing", "Leatherworking", "Tailoring", "Engineering",
  "HolyResistance", "FireResistance", "NatureResistance", "FrostResistance",
  "ShadowResistance", "ArcaneResistance",
}
check(#knownList == 54, "D. the parser vocabulary is 54 words (got " .. #knownList .. ")")
check(join(T.BEAR_PRICED_ORDER or {}) == join(PRICED_W),
  "D. T.BEAR_PRICED_ORDER is the §8.1 list (got " .. join(T.BEAR_PRICED_ORDER) .. ")")
check(join(T.BEAR_ZERO_ORDER or {}) == join(ZERO_W),
  "D. T.BEAR_ZERO_ORDER is the §8.1 list")
check(join(T.BEAR_REFUSED_ORDER or {}) == join(REFUSED_W),
  "D. T.BEAR_REFUSED_ORDER is the §8.1 list")
check(#T.BEAR_PRICED_ORDER == 7 and #T.BEAR_ZERO_ORDER == 41
  and #T.BEAR_REFUSED_ORDER == 6,
  "D. order array lengths 7 / 41 / 6")
do
  local c = { priced = 0, zero = 0, refused = 0 }
  for _, w in ipairs(knownList) do
    local cls = T.wordClass(w, 49, bearSpec)
    if c[cls] then c[cls] = c[cls] + 1 end
  end
  check(c.priced == 7 and c.zero == 41 and c.refused == 6,
    "D. bear wordClass over KNOWN: 7/41/6 (got " .. c.priced .. "/" .. c.zero .. "/" .. c.refused .. ")")
  for _, w in ipairs(PRICED_W) do
    check(T.wordClass(w, 49, bearSpec) == "priced", "D. " .. w .. " is priced for a bear")
  end
  for _, w in ipairs(ZERO_W) do
    check(T.wordClass(w, 49, bearSpec) == "zero", "D. " .. w .. " is declared zero for a bear")
  end
  for _, w in ipairs(REFUSED_W) do
    check(T.wordClass(w, 49, bearSpec) == "refused", "D. " .. w .. " is refused for a bear")
  end
  check(T.wordClass("Bananas", 49, bearSpec) == "refused",
    "D. an unknown word is refused (fail closed)")
  check(T.wordClass(nil, 49, bearSpec) == nil, "D. a non-string word is nil")
  -- bear classification is level-independent.
  check(T.wordClass("Spirit", 1, bearSpec) == "zero"
    and T.wordClass("MP5", 1, bearSpec) == "zero"
    and T.wordClass("Intellect", 60, bearSpec) == "zero",
    "D. bear classification does not depend on level")
  -- the two swapped words vs the warrior sheet.
  check(T.wordClass("Block", 49, bearSpec) == "zero"
    and T.wordClass("Block", 49, { class = "WARRIOR", weightsKey = "prot" }) == "priced",
    "D. Block is zero for a bear (no shield) and priced for a warrior")
  check(T.wordClass("FeralAttackPower", 49, bearSpec) == "priced"
    and T.wordClass("FeralAttackPower", 49, { class = "WARRIOR", weightsKey = "prot" }) == "zero",
    "D. FeralAttackPower is priced for a bear and zero for a warrior")
  check(T.wordClass("Agility", 49, bearSpec) == "priced"
    and T.wordClass("Expertise", 49, bearSpec) == "priced"
    and T.wordClass("ExpertiseRating", 49, bearSpec) == "refused",
    "D. Expertise is priced and ExpertiseRating refused for a bear")
  -- the second bear key classifies the same way.
  check(T.wordClass("FeralAttackPower", 49, { class = "DRUID", weightsKey = "feral_bear_offensive" }) == "priced"
    and T.wordClass("Block", 49, { class = "DRUID", weightsKey = "feral_bear" }) == "zero",
    "D. both bear keys classify against the bear sheet")
  -- the §8.2 weight table shape: weights are positive for the 7 priced words,
  -- zero for the 41 declared zeros, absent for the 6 refused; Agility is the
  -- crit channel only (≈ half an AP point, not an AP point + crit).
  local w = T.weightTable("45-49", bearSpec)
  check(type(w) == "table" and w.kit == "prot_bear" and w.stamp == T.BEAR_STAMP
    and w.bracket == "45-49" and w.level == 49,
    "D. weightTable('45-49', bearSpec) is the bear table")
  for _, ck in ipairs({ "leveling", "dungeon", "raid" }) do
    for _, word in ipairs(PRICED_W) do
      check(type(w.contexts[ck][word]) == "number" and w.contexts[ck][word] > 0,
        "D. " .. ck .. " weight for " .. word .. " is positive")
    end
    for _, word in ipairs(ZERO_W) do
      check(w.contexts[ck][word] == 0, "D. " .. ck .. " weight for zero word " .. word .. " is 0")
    end
    for _, word in ipairs(REFUSED_W) do
      check(w.contexts[ck][word] == nil, "D. " .. ck .. " has no weight column for " .. word)
      check(w.refused[word] == true, "D. " .. ck .. " records " .. word .. " refused")
    end
  end
  check(near(w.contexts.dungeon.Agility,
    14 * w.contexts.dungeon.Crit / (20 * 49 / 60), 1e-12),
    "D. Agility weighs exactly the crit channel (1/agiPerCrit % crit) — no AP channel")
  check(w.contexts.dungeon.Agility < 0.55 * w.contexts.dungeon.Strength,
    "D. Agility is worth about half a Strength point (crit channel only: 0.0592% vs 0.1219%)")
  check(near(w.contexts.dungeon.AttackPower, w.contexts.dungeon.FeralAttackPower, 1e-15),
    "D. AttackPower and FeralAttackPower fold into the same /14 channel")
end

-- The §8.2 weight table agreement (per +1 tooltip point, %).
do
  local TABLE = {
    { "Strength", 0.1224, 0.1219, 0.1208, 0.0990, 0.0986, 0.0977 },
    { "Agility", 0.0593, 0.0592, 0.0590, 0.0480, 0.0479, 0.0477 },
    { "AttackPower", 0.0612, 0.0610, 0.0604, 0.0495, 0.0493, 0.0489 },
    { "FeralAttackPower", 0.0612, 0.0610, 0.0604, 0.0495, 0.0493, 0.0489 },
    { "Hit", 0.1240, 0.1377, 0.1528, 0.1240, 0.1377, 0.1528 },
    { "Crit", 0.0692, 0.0691, 0.0688, 0.0685, 0.0684, 0.0681 },
    { "Expertise", 2.4678, 2.7395, 3.0403, 2.4712, 2.7434, 3.0443 },
  }
  local w48 = T.weightTable("45-49", bearSpec)
  local w60 = T.weightTable("60", bearSpec)
  local cols = { w48.contexts.leveling, w48.contexts.dungeon, w48.contexts.raid,
    w60.contexts.leveling, w60.contexts.dungeon, w60.contexts.raid }
  for _, row in ipairs(TABLE) do
    for i = 1, 6 do
      local got = cols[i][row[1]] * 100
      check(math.abs(got - row[2 + i - 1]) <= 0.0006,
        string.format("D. §8.2 %s col %d: %.4f vs %.4f", row[1], i, got, row[2 + i - 1]))
    end
  end
  -- spot pins to 1e-12.
  check(near(w48.contexts.leveling.Strength, 0.001224062254, 5e-12)
    and near(w48.contexts.dungeon.Hit, 0.001377084606, 5e-12)
    and near(w48.contexts.raid.Expertise, 0.030403110773, 5e-12)
    and near(w60.contexts.dungeon.Agility, 0.000478733970, 5e-12)
    and near(w60.contexts.raid.Crit, 0.000681370198, 5e-12),
    "D. §8.2 weight pins (45-49 leveling Strength, dungeon Hit, raid Expertise, 60 dungeon Agility, 60 raid Crit)")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- E. AC5 — the judge on the §11 anchors
-- ═══════════════════════════════════════════════════════════════════════════
-- The bracket reference at 45-49 (top 49) and at 60, as totals.threat.
local snap48 = {
  strength = 170 * 49 / 47, agility = 75 * 49 / 47,
  attackPower = 2 * 170 * 49 / 47 + 3 * 49 + 1.5 * 49,
  weaponDps = 50 * 49 / 60,
  crit = 5 + (75 * 49 / 47) / (20 * 49 / 60) + 6 + 3,
  hit = 0, expertise = 0, level = 48,
}
local snap60 = {
  strength = 170 * 60 / 47, agility = 75 * 60 / 47,
  attackPower = 2 * 170 * 60 / 47 + 180 + 90,
  weaponDps = 50,
  crit = 5 + (75 * 60 / 47) / 20 + 6 + 3,
  hit = 0, expertise = 0, level = 60,
}
check(near(snap48.attackPower, 574.9681, 1e-3) and near(snap48.crit, 18.7872, 1e-4)
  and near(snap60.attackPower, 704.0426, 1e-3),
  "E. the injected L48/L60 reference snapshots are the §4.3 reference characters")

-- id, name, cand, eq, state, driving, §11 printed columns:
--   L48 leveling/D/dungeon/raid (margin, band), L60 (margin, band), raid L60 for A4
local ANCHORS = {
  { id = "A1", name = "+15 Strength vs +15 Stamina", cand = { Strength = 15 }, eq = { Stamina = 15 },
    state = "pos", driving = "Primal Bite", erratumBand = false,
    pins = {
      { "L48", "leveling", 0.0183609338, 0.0013719365, 1.84, 0.14 },
      { "L48", "dungeon",  0.0182900631, 0.0013912783, 1.83, 0.14 },
      { "L48", "raid",     0.0181263336, 0.0014411268, 1.81, 0.14 },
      { "L60", "dungeon",  0.0147895019, 0.0011527959, 1.48, 0.12 },
    } },
  { id = "A2", name = "+12 Str, +10 Sta vs +8 Agi, +10 Sta",
    cand = { Strength = 12, Stamina = 10 }, eq = { Agility = 8, Stamina = 10 },
    state = "pos", driving = "Primal Bite", erratumBand = false,
    pins = {
      -- Re-pinned B4-09: agiCritScale now divides agiPerCrit (matches Warrior/Paladin).
      { "L48", "leveling", 0.0098635670, 0.0014475540, 0.99, 0.14 },
      { "L48", "dungeon",  0.0098162379, 0.0014447438, 0.98, 0.14 },
      { "L48", "raid",     0.0097030534, 0.0014394040, 0.97, 0.14 },
      { "L60", "dungeon",  0.0079492707, 0.0009165724, 0.79, 0.09 },
    } },
  { id = "A3", name = "+25 Attack Power vs +12 Sta, +4 Agi",
    cand = { AttackPower = 25 }, eq = { Stamina = 12, Agility = 4 },
    state = "pos", driving = "Primal Bite", erratumBand = false,
    pins = {
      { "L48", "leveling", 0.0128865267, 0.0010800668, 1.29, 0.11 },
      { "L48", "dungeon",  0.0128321580, 0.0010950420, 1.28, 0.11 },
      { "L48", "raid",     0.0127046310, 0.0011340361, 1.27, 0.11 },
      { "L60", "dungeon",  0.0103823266, 0.0009056081, 1.04, 0.09 },
    } },
  { id = "A4", name = "+10 Hit Rating vs +8 Agility", cand = { Hit = 10 }, eq = { Agility = 8 },
    state = "pos", driving = "Primal Bite", erratumBand = false,
    pins = {
      -- Re-pinned B4-09: agiCritScale now divides agiPerCrit (matches Warrior/Paladin).
      { "L48", "leveling", 0.0076001406, 0.0014414409, 0.76, 0.14 },
      { "L48", "dungeon",  0.0089685655, 0.0014406842, 0.90, 0.14 },
      { "L48", "raid",     0.0104903235, 0.0016703523, 1.05, 0.17 },
      { "L60", "dungeon",  0.0098994922, 0.0010972155, 0.99, 0.11 },
      { "L60", "raid",     0.0114195207, 0.0016447022, 1.14, 0.16 },
    } },
  { id = "A5", name = "+10 Crit Rating vs +8 Stamina", cand = { Crit = 10 }, eq = { Stamina = 8 },
    state = "pos", driving = "Primal Bite", erratumBand = true,
    pins = {
      { "L48", "leveling", 0.0069204225, 0.0008921262, 0.69, 0.08 },
      { "L48", "dungeon",  0.0069072105, 0.0008977376, 0.69, 0.08 },
      { "L48", "raid",     0.0068822905, 0.0009141066, 0.69, 0.08 },
      { "L60", "dungeon",  0.0068390567, 0.0009773952, 0.68, 0.10 },
    } },
  { id = "A6", name = "+12 Agility vs +8 Stamina", cand = { Agility = 12 }, eq = { Stamina = 8 },
    state = "pos", driving = "Primal Bite", erratumBand = false,
    pins = {
      -- Re-pinned B4-09: agiCritScale now divides agiPerCrit (matches Warrior/Paladin).
      { "L48", "leveling", 0.0071181488, 0.0021354446, 0.71, 0.21 },
      { "L48", "dungeon",  0.0071045594, 0.0021313678, 0.71, 0.21 },
      { "L48", "raid",     0.0070789273, 0.0021236782, 0.71, 0.21 },
      { "L60", "dungeon",  0.0057448076, 0.0008210120, 0.57, 0.08 },
    } },
  { id = "A7", name = "+8 Defense vs +10 Stamina", cand = { Defense = 8 }, eq = { Stamina = 10 },
    state = "neu", driving = "none", erratumBand = false,
    pins = {
      { "L48", "leveling", 0, 0, 0.00, 0.00 },
      { "L48", "dungeon",  0, 0, 0.00, 0.00 },
      { "L48", "raid",     0, 0, 0.00, 0.00 },
      { "L60", "dungeon",  0, 0, 0.00, 0.00 },
    } },
  { id = "A8", name = "+8 Parry vs +8 Agility", cand = { Parry = 8 }, eq = { Agility = 8 },
    state = "neg", driving = "Primal Bite", erratumBand = false,
    pins = {
      { "L48", "leveling", -0.0047454325, 0.0014236298, -0.47, 0.14 },
      { "L48", "dungeon",  -0.0047363729, 0.0014209119, -0.47, 0.14 },
      { "L48", "raid",     -0.0047192849, 0.0014157855, -0.47, 0.14 },
      { "L60", "dungeon",  -0.0038298718, 0.0005473413, -0.38, 0.05 },
    } },
  { id = "A9", name = "+5 Block vs +5 Stamina", cand = { Block = 5 }, eq = { Stamina = 5 },
    state = "neu", driving = "none", erratumBand = false,
    pins = {
      { "L48", "leveling", 0, 0, 0.00, 0.00 },
      { "L48", "dungeon",  0, 0, 0.00, 0.00 },
      { "L48", "raid",     0, 0, 0.00, 0.00 },
      { "L60", "dungeon",  0, 0, 0.00, 0.00 },
    } },
  { id = "A10", name = "+6 Intellect vs +5 Stamina", cand = { Intellect = 6 }, eq = { Stamina = 5 },
    state = "neu", driving = "none", erratumBand = false,
    pins = {
      { "L48", "leveling", 0, 0, 0.00, 0.00 },
      { "L48", "dungeon",  0, 0, 0.00, 0.00 },
      { "L48", "raid",     0, 0, 0.00, 0.00 },
      { "L60", "dungeon",  0, 0, 0.00, 0.00 },
    } },
  { id = "A11", name = "+150 Bonus Armor vs +8 Agility",
    cand = { BonusArmor = 150 }, eq = { Agility = 8 },
    state = "neg", driving = "Primal Bite", erratumBand = false,
    pins = {
      { "L48", "leveling", -0.0047454325, 0.0014236298, -0.47, 0.14 },
      { "L48", "dungeon",  -0.0047363729, 0.0014209119, -0.47, 0.14 },
      { "L48", "raid",     -0.0047192849, 0.0014157855, -0.47, 0.14 },
      { "L60", "dungeon",  -0.0038298718, 0.0005473413, -0.38, 0.05 },
    } },
  { id = "A12", name = "+20 Dodge vs +12 Stamina", cand = { Dodge = 20 }, eq = { Stamina = 12 },
    state = "neu", driving = "none", erratumBand = false,
    pins = {
      { "L48", "leveling", 0, 0, 0.00, 0.00 },
      { "L48", "dungeon",  0, 0, 0.00, 0.00 },
      { "L48", "raid",     0, 0, 0.00, 0.00 },
      { "L60", "dungeon",  0, 0, 0.00, 0.00 },
    } },
}
for _, anchor in ipairs(ANCHORS) do
  for _, pin in ipairs(anchor.pins) do
    local nm, ck, mPin, bPin, dMargin, dBand = pin[1], pin[2], pin[3], pin[4], pin[5], pin[6]
    local lv = (nm == "L48") and 48 or 60
    local snap = (nm == "L48") and snap48 or snap60
    local v, why, cause = T.judge(anchor.cand, anchor.eq, bspec("feral_bear", ck, lv),
      { level = lv, threat = snap })
    check(type(v) == "table", "E. " .. anchor.id .. " " .. nm .. "/" .. ck
      .. " returns a verdict (" .. tostring(why) .. " " .. tostring(cause) .. ")")
    if type(v) == "table" then
      check(near(v.margin, mPin, 1e-9),
        string.format("E. %s %s/%s margin pinned %.10f (got %.10f)", anchor.id, nm, ck, mPin, v.margin))
      check(near(v.band, bPin, 1e-9),
        string.format("E. %s %s/%s band pinned %.10f (got %.10f)", anchor.id, nm, ck, bPin, v.band))
      check(v.state == anchor.state and v.driving == anchor.driving
        and v.kit == "prot_bear" and v.stamp == T.BEAR_STAMP,
        "E. " .. anchor.id .. " " .. nm .. "/" .. ck .. " state/driving/kit/stamp")
      check(v.pricedMove == (anchor.state ~= "neu"),
        "E. " .. anchor.id .. " " .. nm .. "/" .. ck .. " pricedMove")
      for _, k2 in ipairs({ "leveling", "dungeon", "raid" }) do
        local bc = v.byContext[k2]
        check(type(bc) == "table" and bc.state == anchor.state
          and type(bc.margin) == "number" and type(bc.band) == "number",
          "E. " .. anchor.id .. " " .. nm .. " byContext." .. k2 .. " present with state "
            .. anchor.state)
      end
      if v.byContext[ck] then
        check(v.byContext[ck].margin == v.margin and v.byContext[ck].band == v.band,
          "E. " .. anchor.id .. " " .. nm .. " byContext echoes the selected context")
      end
      -- Design §11 table agreement (0.01 pp). The A5 band carries erratum 2
      -- (the live "Lacerate bleed ticks can crit" alternative, +0.010/0.011 pp
      -- over the printed cell); every other cell agrees to 0.005 pp.
      local dm = math.abs(v.margin * 100 - dMargin)
      local db = math.abs(v.band * 100 - dBand)
      check(dm <= 0.0101,
        string.format("E. %s %s/%s margin agrees with §11 to 0.01pp (%.4f vs %.2f)",
          anchor.id, nm, ck, v.margin * 100, dMargin))
      if anchor.erratumBand then
        check(db <= 0.0121,
          string.format("E. %s %s/%s band within the documented A5 bleed-crit erratum (%.4f vs %.2f)",
            anchor.id, nm, ck, v.band * 100, dBand))
      else
        check(db <= 0.0101,
          string.format("E. %s %s/%s band agrees with §11 to 0.01pp (%.4f vs %.2f)",
            anchor.id, nm, ck, v.band * 100, dBand))
      end
    end
  end
end

-- The margin pins in full precision (the A1/A5/A7 anchors; the others are
-- pinned to 1e-6 above — the full-precision values are the reference for the
-- mutation section).
do
  local a1 = T.judge({ Strength = 15 }, { Stamina = 15 }, bspec("feral_bear", "dungeon", 48),
    { level = 48, threat = snap48 })
  check(type(a1) == "table" and near(a1.margin, 0.0182900631, 1e-9)
    and near(a1.band, 0.0013912783, 1e-9)
    and near(a1.threatEq, 647.9629978663, 1e-9)
    and a1.bandSource == "Lacerate direct hit = 100% form swing (no stack share)"
    and a1.reason == "Dungeon tank threat: more threat (+1.8%, driven by Primal Bite).",
    "E. A1 45-49/dungeon: margin/band/TPS pinned to 1e-9, band driver item 15, reason line")
  local a5 = T.judge({ Crit = 10 }, { Stamina = 8 }, bspec("feral_bear", "dungeon", 48),
    { level = 48, threat = snap48 })
  check(type(a5) == "table" and near(a5.margin, 0.006912, 1e-5)
    and near(a5.band, 0.000899, 1e-5) and a5.bandSource == "Lacerate bleed ticks can crit",
    "E. A5 45-49/dungeon: +0.69% (above the 0.5% floor, flag F5), band driven by the live bleed-crit item")
  local a7 = T.judge({ Defense = 8 }, { Stamina = 10 }, bspec("feral_bear", "dungeon", 48),
    { level = 48, threat = snap48 })
  check(type(a7) == "table" and a7.margin == 0 and a7.band == 0 and a7.bandSource == nil
    and a7.state == "neu" and a7.pricedMove == false and a7.driving == "none",
    "E. A7: both words threat-zero -> margin 0, band 0, bandSource nil, neu, pricedMove false")
end

-- Bracket-edge pins: the judge picks the right sheet for every bracket.
do
  local EDGES = {
    { 1, "1-4", 4 }, { 4, "1-4", 4 }, { 5, "5-9", 9 }, { 9, "5-9", 9 },
    { 10, "10-14", 14 }, { 14, "10-14", 14 }, { 15, "15-19", 19 }, { 19, "15-19", 19 },
    { 20, "20-24", 24 }, { 24, "20-24", 24 }, { 25, "25-29", 29 }, { 29, "25-29", 29 },
    { 30, "30-34", 34 }, { 34, "30-34", 34 }, { 35, "35-39", 39 }, { 39, "35-39", 39 },
    { 40, "40-44", 44 }, { 44, "40-44", 44 }, { 45, "45-49", 49 }, { 49, "45-49", 49 },
    { 50, "50-54", 54 }, { 54, "50-54", 54 }, { 55, "55-59", 59 }, { 59, "55-59", 59 },
    { 60, "60", 60 }, { 61, "60", 60 },
  }
  for _, e in ipairs(EDGES) do
    local lv, bk, top = e[1], e[2], e[3]
    local v, why, cause = T.judge({ Strength = 15 }, { Stamina = 15 }, bspec("feral_bear", "dungeon", lv),
      { level = lv, threat = { strength = 170, agility = 75, attackPower = 340,
        weaponDps = 40, crit = 18, hit = 0, expertise = 0, level = lv } })
    check(type(v) == "table" and v.bracket == bk and v.level == top
      and v.talentProfile == T.BEAR_SHEETS[bk].talentProfile,
      "E. level " .. lv .. " -> bracket " .. bk .. " (top " .. top .. "; got "
        .. tostring(v and v.bracket) .. " " .. tostring(why) .. " " .. tostring(cause) .. ")")
  end
end

-- ═══════════════════════════════════════════════════════════════════════════
-- F. AC6 — refusals
-- ═══════════════════════════════════════════════════════════════════════════
do
  local spec48 = bspec("feral_bear", "dungeon", 48)
  local goodTotals = { level = 48, threat = snap48 }
  local v, why, cause = T.judge({ Strength = 5 }, {}, spec48, nil)
  check(v == nil and cause == "no_totals", "F. nil totals refuse no_totals")
  v, why, cause = T.judge({ Strength = 5 }, {}, spec48, { secret = true })
  check(v == nil and cause == "secret_totals", "F. { secret = true } refuses secret_totals")
  local SECRET = 987654
  _G.issecretvalue = function(x) return x == SECRET end
  local secSnap = { attackPower = SECRET, weaponDps = 10, crit = 5 }
  v, why, cause = T.judge({ Strength = 5 }, {}, spec48, { level = 48, threat = secSnap })
  _G.issecretvalue = nil
  check(v == nil and cause == "secret_totals",
    "F. a secret field inside totals.threat refuses secret_totals (got "
      .. tostring(cause) .. " " .. tostring(why) .. ")")

  v, why, cause = T.judge({ Strength = 5 }, {}, spec48,
    { level = 48, threat = { weaponDps = 1, crit = 5 } })
  check(v == nil and cause == "incomplete_totals", "F. missing attackPower -> incomplete_totals")
  v, why, cause = T.judge({ Strength = 5 }, {}, spec48,
    { level = 48, threat = { attackPower = 100, weaponDps = 0, crit = 5 } })
  check(v == nil and cause == "incomplete_totals", "F. weaponDps 0 -> incomplete_totals")
  v, why, cause = T.judge({ Strength = 5 }, {}, spec48,
    { level = 48, threat = { attackPower = 100, weaponDps = 10 } })
  check(v == nil and cause == "incomplete_totals", "F. nil crit -> incomplete_totals")
  v, why, cause = T.judge({ Strength = 5 }, {}, spec48,
    { level = 48, threat = { attackPower = -5, weaponDps = 10, crit = 5 } })
  check(v == nil and cause == "incomplete_totals", "F. negative attackPower -> incomplete_totals")

  v, why, cause = T.judge({}, {}, spec48, goodTotals)
  check(v == nil and cause == "moves_nothing", "F. an empty pair refuses moves_nothing")

  for _, w in ipairs({ "WeaponDps", "WeaponSpeed", "WeaponSkill", "ExpertiseRating",
    "Haste", "SpellPenetration", "Bananas" }) do
    v, why, cause = T.judge({ [w] = 5 }, {}, spec48, goodTotals)
    check(v == nil and cause == "moves_unpriced",
      "F. moves_unpriced for " .. w .. " (got " .. tostring(cause) .. " " .. tostring(why) .. ")")
    check(T.wordClass(w, 49, bearSpec) == "refused",
      "F. " .. w .. " is refused by the bear classifier (so refusedWord names it)")
    check(type(why) == "string" and why:find(w, 1, true) ~= nil,
      "F. the refusal reason names " .. w)
  end

  v, why, cause = T.judge({ Strength = 5 }, {}, { class = "DRUID", weightsKey = "feral_cat", level = 48 }, goodTotals)
  check(v == nil and cause == "not_threat_spec", "F. druid feral_cat refuses not_threat_spec")
  v, why, cause = T.judge({ Strength = 5 }, {}, { class = "WARRIOR", weightsKey = "arms", level = 48 }, goodTotals)
  check(v == nil and cause == "not_threat_spec", "F. warrior arms refuses not_threat_spec")

  -- no_band: a bracket removed / undeclared.
  local saved = T.BEAR_SHEETS["45-49"]
  T.BEAR_SHEETS["45-49"] = nil
  v, why, cause = T.judge({ Strength = 5 }, {}, spec48, goodTotals)
  check(v == nil and cause == "no_band",
    "F. a missing bear bracket refuses no_band (got " .. tostring(cause) .. " " .. tostring(why) .. ")")
  local bt, btWhy, btCause = T.weightTable("45-49", bearSpec)
  check(bt == nil and btCause == "no_band", "F. weightTable refuses an undeclared bear bracket")
  check(T.perturbationNames("45-49", "dungeon", bearSpec) == nil,
    "F. perturbationNames refuses an undeclared bear bracket")
  T.BEAR_SHEETS["45-49"] = { declared = false }
  v, why, cause = T.judge({ Strength = 5 }, {}, spec48, goodTotals)
  check(v == nil and cause == "no_band", "F. an undeclared bear sheet refuses no_band")
  T.BEAR_SHEETS["45-49"] = saved
  v, why, cause = T.judge({ Strength = 5 }, {}, spec48, goodTotals)
  check(type(v) == "table", "F. the real bear sheet is restored and judges again")

  -- TankAuthority's two Threat.wordClass call sites pass spec and threatMode (source pins).
  local f = assert(io.open(MODELS .. "TankAuthority.lua", "r"))
  local taSrc = f:read("*a")
  f:close()
  local _, specCalls = taSrc:gsub("pcall%(Threat%.wordClass, word, level, spec, threatMode%)", "")
  check(specCalls == 2, "F. TankAuthority passes spec and threatMode at both Threat.wordClass call sites (got "
    .. specCalls .. ")")
  check(taSrc:find("dropThreatPriced(Threat, list, level, spec, threatMode)", 1, true) ~= nil,
    "F. dropThreatPriced signature gains spec and threatMode")
  check(taSrc:find("dropThreatPriced(Threat, s.ignored, level, spec, threatMode)", 1, true) ~= nil,
    "F. dropThreatPriced call site passes spec and threatMode")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- G. AC7 — perturbation list and band
-- ═══════════════════════════════════════════════════════════════════════════
do
  local function count(bk, ck)
    local ns = T.perturbationNames(bk, ck, bearSpec)
    return ns and #ns or -1, ns
  end
  local function setName(list)
    local s = {}
    for _, n in ipairs(list or {}) do s[n] = true end
    return s
  end
  -- Design §7 counts: 68/69/69 at 45-49, 66/67/67 at 60, 59/60/60 at 25-29
  -- and 35-39, 35/36/36 at 10-14, 23/24/24 at 1-4.
  local COUNTS = {
    { "1-4", 23, 24, 24 }, { "5-9", 23, 24, 24 }, { "10-14", 35, 36, 36 },
    { "15-19", 45, 46, 46 }, { "20-24", 45, 46, 46 }, { "25-29", 59, 60, 60 },
    { "30-34", 59, 60, 60 }, { "35-39", 59, 60, 60 }, { "40-44", 68, 69, 69 },
    { "45-49", 68, 69, 69 }, { "50-54", 68, 69, 69 }, { "55-59", 68, 69, 69 },
    { "60", 66, 67, 67 },
  }
  for _, row in ipairs(COUNTS) do
    for i, ck in ipairs({ "leveling", "dungeon", "raid" }) do
      local n = count(row[1], ck)
      check(n == row[1 + i], "G. " .. row[1] .. "/" .. ck .. " perturbation count "
        .. row[1 + i] .. " (got " .. tostring(n) .. ")")
    end
  end

  local _, names = count("45-49", "dungeon")
  local set = setName(names)
  local EXPECT = {
    -- per-ability items
    "weapon term white +25%", "weapon term white -25%",
    "rotation rate white +25%", "rotation rate white -25%",
    "damage maul +15%", "damage maul -15%",
    "weapon term maul +25%", "weapon term maul -25%",
    "threat multiplier maul +25%", "threat multiplier maul -25%",
    "rotation rate maul +25%", "rotation rate maul -25%",
    "flat threat demoralizing_roar +15%", "flat threat demoralizing_roar -15%",
    "rotation rate demoralizing_roar +25%", "rotation rate demoralizing_roar -25%",
    "damage swipe +15%", "damage swipe -15%",
    "AP damage coefficient swipe +25%", "AP damage coefficient swipe -25%",
    "threat multiplier swipe +25%", "threat multiplier swipe -25%",
    "flat threat faerie_fire +15%", "flat threat faerie_fire -15%",
    "rotation rate faerie_fire +25%", "rotation rate faerie_fire -25%",
    "weapon term lacerate_hit +25%", "weapon term lacerate_hit -25%",
    "threat multiplier lacerate_hit +25%", "threat multiplier lacerate_hit -25%",
    "damage lacerate_bleed +15%", "damage lacerate_bleed -15%",
    "threat multiplier lacerate_bleed +25%", "threat multiplier lacerate_bleed -25%",
    "rotation rate lacerate +25%", "rotation rate lacerate -25%",
    "damage primal_bite +15%", "damage primal_bite -15%",
    "weapon term primal_bite +25%", "weapon term primal_bite -25%",
    "threat multiplier primal_bite +25%", "threat multiplier primal_bite -25%",
    "rotation rate primal_bite +25%", "rotation rate primal_bite -25%",
    -- the fixed block
    "AP->DPS conversion +10% (14 AP = 1 DPS)", "AP->DPS conversion -10% (14 AP = 1 DPS)",
    "crit multiplier +0.2", "crit multiplier -0.2",
    "bear form threat multiplier +15%", "bear form threat multiplier -15%",
    "bear form threat multiplier 1.50 (Oct 8 value)",
    "bear form threat multiplier 1.30 (Classic value)",
    "target avoidance +25%", "target avoidance -25%",
    "glancing penalty +25%", "glancing penalty -25%",
    -- pending-measurement alternatives (§7 items 13-20)
    "Maul threat multiplier 1.75 (pre-Dec 4)",
    "Lacerate hit threat multiplier 3.33 (pre-Dec 4)",
    "Lacerate bleed threat multiplier 3.33 (pre-Dec 4)",
    "Lacerate direct hit = 100% form swing (no stack share)",
    "Lacerate direct hit = 0 weapon damage",
    "Primal Bite threat multiplier 3.0 (pre-Dec 4)",
    "Faerie Fire flat = 2 x level (120 at 60)",
    "Demoralizing Roar flat on the client rank ladder",
    "expertise reduces dodge only",
    "Lacerate bleed ticks can crit",
    -- context / level gated
    "dungeon spell-hit cap 6%",
    "Agi->crit level scaling +30%", "Agi->crit level scaling -30%",
  }
  for _, n in ipairs(EXPECT) do
    check(set[n] == true, "G. 45-49 dungeon perturbation name present: " .. n)
  end
  check(#EXPECT == 69, "G. the expected-name inventory is the 69 dungeon names (got " .. #EXPECT .. ")")

  -- The raid-only 9% hit cap is absent from leveling/dungeon and present in raid.
  for _, ck in ipairs({ "leveling", "dungeon" }) do
    local ns = setName(select(2, count("45-49", ck)))
    check(ns["melee hit cap 9% (1% suppression)"] == nil,
      "G. " .. ck .. ": no raid-only 9% hit-cap item")
  end
  local raidSet = setName(select(2, count("45-49", "raid")))
  check(raidSet["melee hit cap 9% (1% suppression)"] == true,
    "G. raid list carries the 9% hit-cap alternative")
  -- The dungeon-only spell-hit segment is only in the dungeon list.
  check(setName(select(2, count("45-49", "leveling")))["dungeon spell-hit cap 6%"] == nil
    and raidSet["dungeon spell-hit cap 6%"] == nil
    and set["dungeon spell-hit cap 6%"] == true,
    "G. dungeon spell-hit cap 6% is dungeon-only")
  -- Sub-60 Agi->crit items leave at 60; the Lacerate/Primal blocks stay.
  local n60set = setName(select(2, count("60", "dungeon")))
  check(n60set["Agi->crit level scaling +30%"] == nil
    and n60set["Agi->crit level scaling -30%"] == nil,
    "G. 60 dungeon: sub-60 Agi->crit items absent")
  check(n60set["Primal Bite threat multiplier 3.0 (pre-Dec 4)"] == true
    and n60set["Lacerate direct hit = 0 weapon damage"] == true,
    "G. 60 dungeon: the Primal Bite and Lacerate pending alternatives stay")
  -- 25-29 has Lacerate (talent) but no Primal Bite row; 20-24 has no Lacerate.
  local n2529 = setName(select(2, count("25-29", "dungeon")))
  check(n2529["Lacerate hit threat multiplier 3.33 (pre-Dec 4)"] == true
    and n2529["Primal Bite threat multiplier 3.0 (pre-Dec 4)"] == nil,
    "G. 25-29: the Lacerate alternatives are present, the Primal Bite one is not")
  local n2024 = setName(select(2, count("20-24", "dungeon")))
  check(n2024["Lacerate hit threat multiplier 3.33 (pre-Dec 4)"] == nil
    and n2024["Lacerate bleed ticks can crit"] == true,
    "G. 20-24: no Lacerate rows (the static bleed-crit item stays in the list)")
  -- The 2-arg / paladin / warrior perturbationNames are unchanged.
  local pal = T.perturbationNames("45-49", "dungeon")
  check(type(pal) == "table" and pal[1] == "rotation uptime white +25%",
    "G. 2-arg perturbationNames stays the paladin list")
  check(select(1, count("45-49", "dungeon")) == 69
    and T.perturbationNames("45-49", "dungeon", wspec)[1] ~= nil,
    "G. the bear / warrior lists are separate")

  -- Band behaviour through the judge.
  local spec48 = bspec("feral_bear", "dungeon", 48)
  local a1 = T.judge({ Strength = 15 }, { Stamina = 15 }, spec48, { level = 48, threat = snap48 })
  local a7 = T.judge({ Defense = 8 }, { Stamina = 10 }, spec48, { level = 48, threat = snap48 })
  check(type(a1) == "table" and a1.band > 0 and a1.bandSource ~= nil,
    "G. A1 has a produced band > 0 with a bandSource")
  check(type(a7) == "table" and a7.band == 0 and a7.bandSource == nil
    and a7.margin == 0 and a7.state == "neu",
    "G. A7: margin 0, band 0, bandSource nil")
  -- A1's band driver is the Lacerate direct-hit share (design §7 item 15).
  check(a1.bandSource == "Lacerate direct hit = 100% form swing (no stack share)",
    "G. A1 band driver is the Lacerate direct-hit share item")

  -- produced == 0 -> refuse no_band (the exported evaluator's optional list).
  local sheet = T.BEAR_SHEETS["45-49"]
  local ctx = T.BEAR_CONTEXTS.dungeon
  local ZD = { dStr = 0, dAgi = 0, dAP = 0, dHitRating = 0, dCritRating = 0, dExp = 0 }
  local v, why, cause = T.evaluateBearContext(snap48, sheet, ctx,
    { dStr = 15, dAgi = 0, dAP = 30, dHitRating = 0, dCritRating = 0, dExp = 0 }, {})
  check(v == nil and why == "no_band", "G. produced == 0 refuses no_band (got "
    .. tostring(v) .. " " .. tostring(why) .. " " .. tostring(cause) .. ")")
  local v2 = T.evaluateBearContext(snap48, sheet, ctx,
    { dStr = 15, dAgi = 0, dAP = 30, dHitRating = 0, dCritRating = 0, dExp = 0 }, nil)
  check(type(v2) == "table" and v2.band > 0, "G. the declared perturbation list produces a band")
  -- A zero-margin pair still runs the perturbations (produced > 0) and
  -- produces a zero spread.
  local z = T.evaluateBearContext(snap48, sheet, ctx, ZD, nil)
  check(type(z) == "table" and z.band == 0 and z.bandSource == nil,
    "G. a zero-margin pair: band 0, bandSource nil, never refused")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- H. AC8 — the bear stamp
-- ═══════════════════════════════════════════════════════════════════════════
do
  local S = T.BEAR_STAMP
  check(type(S) == "table", "H. T.BEAR_STAMP exists")
  check(S.state == "formula-derived from a declared sheet", "H. stamp state is declared")
  check(S.verified == false, "H. stamp verified false")
  check(S.unverified == true, "H. stamp unverified true")
  check(S.measuredByOwner == true, "H. stamp measuredByOwner true (B3-30)")
  check(join(S.measuredCells or {}) == table.concat({
    "bear_form.threatMult", "maul.threatMult", "lacerate.hitMult", "lacerate.bleedMult",
    "primal_bite.threatMult",
  }, ","), "H. stamp measuredCells is the 5 verified patch-note multipliers (B3-30)")
  check(join(S.pendingMeasurement or {}) == table.concat({
    "faerie_fire.flat", "lacerate.directHitWeaponShare",
    "swipe.threatMult", "swipe.apCoef", "demoralizing_roar.rankLadder", "target avoidance",
    "expertise-rating conversion",
  }, ","), "H. stamp pendingMeasurement is the 7 remaining names (B3-30)")
  check(#(S.pendingMeasurement or {}) == 7, "H. 7 pendingMeasurement names (B3-30)")
  check(type(S.declaredCells) == "table" and #S.declaredCells > 0,
    "H. stamp declaredCells non-empty")
  check(type(S.source) == "string" and S.source:find("no bear live read", 1, true) ~= nil
    and S.source:find("Nov 2 2026", 1, true) ~= nil,
    "H. stamp source records the Nov 2 notes and no bear live read")
  for _, b in ipairs(T.BRACKETS) do
    check(T.BEAR_SHEETS[b.key].stamp == T.BEAR_STAMP,
      "H. bear sheet " .. b.key .. " carries T.BEAR_STAMP")
  end
  check(T.STAMP ~= T.BEAR_STAMP and T.STAMP.measuredByOwner == true
    and #T.STAMP.measuredCells == 5,
    "H. T.STAMP (paladin) is unchanged and distinct")
  check(T.WARRIOR_STAMP ~= T.BEAR_STAMP and T.WARRIOR_STAMP.measuredByOwner == false
    and #T.WARRIOR_STAMP.pendingMeasurement == 9,
    "H. T.WARRIOR_STAMP is distinct and carries 9 pendingMeasurement names (B3-05)")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- I. AC9 — the totals contract (T.ReadTotals, stubbed client)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local saved = {}
  local function saveGlobal(name)
    saved[name] = rawget(_G, name)
  end
  for _, n in ipairs({ "UnitAttackPower", "UnitDamage", "UnitAttackSpeed", "GetCritChance",
    "GetSpellCritChance", "UnitLevel", "InCombatLockdown", "issecretvalue" }) do
    saveGlobal(n)
  end
  local origHit, origExp = V.playerHitPercent, V.playerExpertisePercent
  local origInCombat = pkg.InCombat
  local combat = false
  pkg.InCombat = function() return combat end

  local spellCritCalled = false
  _G.UnitAttackPower = function() return 200, 50, -10 end -- 240
  _G.UnitDamage = function() return 60, 100 end          -- mean 80
  _G.UnitAttackSpeed = function() return 2.0 end
  _G.GetCritChance = function() return 12.5 end
  _G.GetSpellCritChance = function() spellCritCalled = true; return 99 end
  _G.UnitLevel = function() return 48 end
  _G.InCombatLockdown = function() return false end
  V.playerHitPercent = function(kind) return kind == "melee" and 3 or 0 end
  V.playerExpertisePercent = function() return 1 end

  T._cachedThreat = nil
  combat = false
  local snap = T.ReadTotals(bspec("feral_bear", "dungeon", 48))
  check(type(snap) == "table", "I. ReadTotals returns a snapshot on a stubbed client")
  if type(snap) == "table" then
    check(snap.attackPower == 240, "I. attackPower = base+pos+neg = 240 (got "
      .. tostring(snap.attackPower) .. ")")
    check(near(snap.weaponDps, 80 / 2 - 240 / 14, 1e-9),
      "I. weaponDps = (min+max)/2/speed - AP/14 = 22.857143 (got " .. tostring(snap.weaponDps) .. ")")
    check(snap.weaponSpeed == nil,
      "I. the bear snapshot carries no weaponSpeed (the 2.5 s form constant; got "
        .. tostring(snap.weaponSpeed) .. ")")
    check(snap.crit == 12.5 and not spellCritCalled,
      "I. crit comes from GetCritChance, not GetSpellCritChance")
    check(snap.hit == 3 and snap.expertise == 1, "I. hit = 3, expertise = 1 from the Verdict readers")
    check(snap.level == 48, "I. level = 48")
  end
  -- The warrior branch still reads weaponSpeed.
  T._cachedThreat = nil
  local wsnap = T.ReadTotals(wspec)
  check(type(wsnap) == "table" and wsnap.weaponSpeed == 2.0,
    "I. the warrior ReadTotals branch still returns weaponSpeed")

  -- In combat: the cache, or nil when there is none.
  combat = true
  local cached = T.ReadTotals(bspec("feral_bear", "dungeon", 48))
  check(cached == T._cachedThreat and type(cached) == "table",
    "I. in combat ReadTotals returns the cached snapshot")
  T._cachedThreat = nil
  check(T.ReadTotals(bspec("feral_bear", "dungeon", 48)) == nil,
    "I. in combat with no cache ReadTotals returns nil")
  combat = false

  -- A secret value in any field -> nil (and not cached).
  local SECRET = 1357911
  _G.issecretvalue = function(x) return x == SECRET end
  T._cachedThreat = nil
  _G.UnitAttackPower = function() return SECRET, 0, 0 end
  check(T.ReadTotals(bspec("feral_bear", "dungeon", 48)) == nil and T._cachedThreat == nil,
    "I. a secret attack power makes ReadTotals return nil (not cached)")
  _G.UnitAttackPower = function() return 240, 0, 0 end
  _G.UnitDamage = function() return 60, SECRET end
  check(T.ReadTotals(bspec("feral_bear", "dungeon", 48)) == nil and T._cachedThreat == nil,
    "I. a secret weapon value makes ReadTotals return nil (not cached)")
  _G.issecretvalue = nil

  -- Missing weapon: ReadTotals leaves weaponDps nil (no paper-doll DPS); the
  -- judge falls back to the declared reference weapon.
  T._cachedThreat = nil
  _G.UnitDamage = function() return nil end
  _G.UnitAttackSpeed = function() return nil end
  local snapNoWeapon = T.ReadTotals(bspec("feral_bear", "dungeon", 48))
  check(type(snapNoWeapon) == "table" and snapNoWeapon.weaponDps == nil,
    "I. no weapon read -> weaponDps nil (never the paper-doll DPS)")
  -- No totals.tank at all (a bear has none): the live-shape judge works.
  local liveTotals = { level = 48, stats = { Strength = 170, Agility = 75 } }
  local liveV, liveWhy, liveCause = T.judge({ Strength = 15 }, { Stamina = 15 },
    bspec("feral_bear", "dungeon", 48), liveTotals)
  check(type(liveV) == "table", "I. live-shape judge works without totals.tank ("
    .. tostring(liveWhy) .. " " .. tostring(liveCause) .. ")")
  -- A totals.tank table is not read: an absurd block value changes nothing.
  _G.UnitDamage = function() return 60, 100 end
  _G.UnitAttackSpeed = function() return 2.0 end
  T._cachedThreat = nil
  local tankTotals = { level = 48, stats = { Strength = 170, Agility = 75 },
    tank = { blockValue = 9999, blockChance = 99, parry = 99, armor = 1 } }
  T._cachedThreat = nil
  local vNoTank = T.judge({ Strength = 15 }, { Stamina = 15 }, bspec("feral_bear", "dungeon", 48),
    { level = 48, stats = { Strength = 170, Agility = 75 } })
  T._cachedThreat = nil
  local vTank = T.judge({ Strength = 15 }, { Stamina = 15 }, bspec("feral_bear", "dungeon", 48),
    tankTotals)
  check(type(vNoTank) == "table" and type(vTank) == "table"
    and vTank.margin == vNoTank.margin and vTank.threatEq == vNoTank.threatEq,
    "I. totals.tank is not read by the bear threat axis (identical answer with/without tank)")

  -- Explicit reference weapon gives the same answer as a missing weapon; a
  -- paper-doll dps (AP counted twice) does not.
  _G.UnitDamage = function() return 100, 140 end -- mean 120 -> paper-doll dps 60
  _G.UnitAttackSpeed = function() return 2.0 end
  T._cachedThreat = nil
  local snapWeapon = T.ReadTotals(bspec("feral_bear", "dungeon", 48))
  check(type(snapWeapon) == "table" and near(snapWeapon.weaponDps, 60 - 240 / 14, 1e-9),
    "I. weaponDps subtracts AP/14 from the paper-doll range (no double-count)")
  local refW = 50 * 49 / 60 -- the 45-49 sheet's declared reference weapon
  local explicitRef = { level = 48, threat = { strength = 170, agility = 75, attackPower = 240,
    weaponDps = refW, crit = 12.5, hit = 3, expertise = 1 } }
  local explicitPaper = { level = 48, threat = { strength = 170, agility = 75, attackPower = 240,
    weaponDps = 60, crit = 12.5, hit = 3, expertise = 1 } }
  T._cachedThreat = nil
  _G.UnitDamage = function() return nil end
  _G.UnitAttackSpeed = function() return nil end
  local vLive = T.judge({ Strength = 15 }, { Stamina = 15 }, bspec("feral_bear", "dungeon", 48),
    { level = 48, stats = { Strength = 170, Agility = 75 } })
  local vRef = T.judge({ Strength = 15 }, { Stamina = 15 }, bspec("feral_bear", "dungeon", 48), explicitRef)
  local vPaper = T.judge({ Strength = 15 }, { Stamina = 15 }, bspec("feral_bear", "dungeon", 48), explicitPaper)
  check(type(vLive) == "table" and type(vRef) == "table" and type(vPaper) == "table"
    and near(vLive.margin, vRef.margin, 1e-12) and near(vLive.threatEq, vRef.threatEq, 1e-9)
    and not near(vLive.margin, vPaper.margin, 1e-9),
    "I. missing weapon falls back to the reference weapon, not the paper-doll DPS")

  -- No totals.threat and no ReadTotals snapshot -> incomplete_totals.
  _G.UnitAttackPower = function() return nil end
  T._cachedThreat = nil
  local vInc, whyInc, causeInc = T.judge({ Strength = 15 }, { Stamina = 15 },
    bspec("feral_bear", "dungeon", 48), { level = 48, stats = { Strength = 170, Agility = 75 } })
  check(vInc == nil and causeInc == "incomplete_totals",
    "I. an unreadable live read refuses incomplete_totals (got "
      .. tostring(causeInc) .. " " .. tostring(whyInc) .. ")")

  -- Restore the stubs.
  for n, v in pairs(saved) do rawset(_G, n, v) end
  V.playerHitPercent, V.playerExpertisePercent = origHit, origExp
  pkg.InCombat = origInCombat
  T._cachedThreat = nil
end

-- Paladin TankAuthority.decide parity (the S2 anchor grid's shape is pinned in
-- the S2/S3 specs; here one direct pair + one refused-word pair are pinned).
do
  local rr = 48 / 47
  local totals = {
    level = 48, pool = 0, regenCasting = 0, crit = 5, haste = 0,
    hpPerStamina = 15, bonusHealing = 200, bonusDamage = 159,
    stats = { Strength = 170, Agility = 75, Stamina = 190, Intellect = 130, Spirit = 95, Armor = 3100 },
    tank = { hpMax = 15 * 190 * rr, armor = 3100 * rr, defense = 5 * 48,
      dodge = 75 * rr / (20 * 48 / 60), parry = 5, blockChance = 5,
      blockValue = 0.9 * 48, hpPerStamina = 15, level = 48 },
  }
  local spec = { class = "PALADIN", weightsKey = "prot", level = 48, context = "dungeon",
    role = "spell", clientRole = "TANK", tankPosture = "balanced" }
  local tok, clause, det, fb = TA.decide({ Stamina = 15 }, {}, spec, totals, "Chest")
  check(tok == "UPGRADE" and clause == "survival +7.7% · threat +0.0% (about even)"
    and fb == nil and type(det) == "table" and det.tankAuthority.weightsKey == "prot"
    and det.tankAuthority.ignoredNote == nil and det.tankAuthority.threat.stamp == T.STAMP,
    "I. paladin decide parity: Sta15 -> UPGRADE / 'survival +7.7% · threat +0.0% (about even)'"
      .. " (got " .. tostring(tok) .. " | " .. tostring(clause) .. ")")
  local tok2, clause2, det2, fb2 = TA.decide({ ExpertiseRating = 5 }, {}, spec, totals, "Chest")
  check(tok2 == nil and det2 == nil and type(fb2) == "table"
    and fb2.axis == "threat" and fb2.cause == "moves_unpriced" and fb2.word == "ExpertiseRating",
    "I. paladin decide refused word still named by refusedWord (got "
      .. tostring(fb2 and fb2.word) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- J. AC10 — no shipped verdict moves
-- ═══════════════════════════════════════════════════════════════════════════
check(T.ENABLED == false, "J. T.ENABLED is still false")
check(T.REGISTERED_WITH_VERDICT == false, "J. T.REGISTERED_WITH_VERDICT is still false")
check(not hasThreatModel(), "J. no Threat model is registered on Verdict.models")
check(#(V.models or {}) == beforeCount and afterModels == beforeModels,
  "J. loading Threat left Verdict.models unchanged")
check(beforeVerdict == afterVerdict and beforeReason == afterReason,
  "J. a real V.evaluate answer is identical before/after loading Threat ("
    .. tostring(beforeVerdict) .. ")")
for _, k in ipairs({ "feral_bear", "feral_bear_offensive" }) do
  check(TA.owns({ class = "DRUID", weightsKey = k, level = 48 }, "Chest") == true,
    "J. TA.owns(DRUID." .. k .. ") is true — the sheet exists, the Tank authority owns the key (t_48df0c04)")
  check(TA.owns({ class = "DRUID", weightsKey = k, level = 48 }, "Shoulder") == true,
    "J. TA.owns(DRUID." .. k .. ", Shoulder) is true")
end
check(TA.owns({ class = "PALADIN", weightsKey = "prot", level = 48 }, "Chest") == true,
  "J. TA.owns(PALADIN.prot) is still true")
check(TA.owns({ class = "WARRIOR", weightsKey = "prot", level = 48 }, "Chest") == true,
  "J. TA.owns(WARRIOR.prot) is true — the warrior sheet landed (t_48df0c04)")
check(TA.owns({ class = "PALADIN", weightsKey = "feral_bear", level = 48 }, "Chest") == false,
  "J. TA.owns(PALADIN.feral_bear) is false — class first, the bear key is not a paladin key")

-- ═══════════════════════════════════════════════════════════════════════════
-- K. AC11 — the P1 handshake (Tank.lua untouched)
-- ═══════════════════════════════════════════════════════════════════════════
do
  -- §8.3 / §6.3: P1's bear survival axis is 6 priced / 29 zero / 16 unmeasured
  -- / 3 refused. The 16-word unmeasured list is the one the authority's S5
  -- tail walks; dropThreatPriced (Threat.wordClass with the bear spec) must
  -- leave the §8.3 13-word tail.
  local P1_PRICED = { "Stamina", "Armor", "BonusArmor", "Defense", "Dodge", "Agility", "HP5" }
  local P1_ZERO = {
    -- the shared 21: the three attack powers, the five school powers, WandDps
    -- and the 12 profession words
    "AttackPower", "RangedAttackPower", "FeralAttackPower",
    "FirePower", "FrostPower", "ShadowPower", "NaturePower", "ArcanePower", "WandDps",
    "Herbalism", "Mining", "Skinning", "Fishing", "Cooking", "FirstAid",
    "Enchanting", "Alchemy", "Blacksmithing", "Leatherworking", "Tailoring", "Engineering",
    -- the 4 spell-power words
    "SpellPower", "HolyPower", "SpellDamage", "Healing",
    -- Strength, Parry, Block, BlockChance
    "Strength", "Parry", "Block", "BlockChance",
  }
  local P1_UNMEASURED = {
    "Intellect", "Spirit", "MP5", "Hit", "Crit", "Haste", "Expertise",
    "ExpertiseRating", "SpellPenetration",
    "HolyResistance", "FireResistance", "NatureResistance", "FrostResistance",
    "ShadowResistance", "ArcaneResistance",
  }
  local P1_REFUSED = { "WeaponDps", "WeaponSpeed", "WeaponSkill" }
  check(#P1_PRICED == 7 and #P1_ZERO == 29 and #P1_UNMEASURED == 15 and #P1_REFUSED == 3,
    "K. P1's bear survival table is 7 priced / 29 zero / 15 unmeasured / 3 refused")
  local dropped, tail = {}, {}
  for _, w in ipairs(P1_UNMEASURED) do
    if T.wordClass(w, 49, bearSpec) == "priced" then
      dropped[#dropped + 1] = w
    else
      tail[#tail + 1] = w
    end
  end
  check(join(dropped) == "Hit,Crit,Expertise",
    "K. the threat axis drops exactly Hit/Crit/Expertise from P1's unmeasured list (got "
      .. join(dropped) .. ")")
  check(join(tail) == "Intellect,Spirit,MP5,Haste,ExpertiseRating,SpellPenetration,"
    .. "HolyResistance,FireResistance,NatureResistance,FrostResistance,"
    .. "ShadowResistance,ArcaneResistance" and #tail == 12,
    "K. the surviving tail is the 12-word list after HP5 pricing (got " .. join(tail) .. ")")
  -- Every word the survival axis prices or zeroes (35) is priced or zero on
  -- the threat axis — no word is priced by neither axis (§8.3 item 3).
  for _, w in ipairs(P1_PRICED) do
    local cls = T.wordClass(w, 49, bearSpec)
    check(cls == "priced" or cls == "zero",
      "K. P1 survival-priced word " .. w .. " is priced-or-zero on the threat axis (got "
        .. tostring(cls) .. ")")
  end
  for _, w in ipairs(P1_ZERO) do
    local cls = T.wordClass(w, 49, bearSpec)
    check(cls == "priced" or cls == "zero",
      "K. P1 survival-zero word " .. w .. " is priced-or-zero on the threat axis (got "
        .. tostring(cls) .. ")")
  end
  for _, w in ipairs(P1_REFUSED) do
    check(T.wordClass(w, 49, bearSpec) == "refused",
      "K. P1 survival-refused weapon word " .. w .. " is refused on the threat axis too")
  end
  -- The three §8.3 claims pinned by name.
  check(T.wordClass("AttackPower", 49, bearSpec) == "priced"
    and T.wordClass("FeralAttackPower", 49, bearSpec) == "priced"
    and T.wordClass("Strength", 49, bearSpec) == "priced",
    "K. AttackPower / FeralAttackPower / Strength are survival-zero here and threat-priced")
  check(T.wordClass("Dodge", 49, bearSpec) == "zero"
    and T.wordClass("Defense", 49, bearSpec) == "zero"
    and T.wordClass("Stamina", 49, bearSpec) == "zero",
    "K. threat-zero Dodge / Defense / Stamina are honest: the survival axis prices them")
  -- Every KNOWN word is classified (no nil) for a bear.
  for _, w in ipairs(knownList) do
    local cls = T.wordClass(w, 49, bearSpec)
    check(cls == "priced" or cls == "zero" or cls == "refused",
      "K. KNOWN word " .. w .. " has a bear class")
  end
  -- Tank.lua has no bear THREAT-sheet code. P1 owns the survival zero columns,
  -- so Tank.lua's T.ZERO_BEAR is EXPECTED here (pinned by am1_tank_survival_spec
  -- section J); asserting it away was only true before #369 landed.
  local f = assert(io.open(MODELS .. "Tank.lua", "r"))
  local tankSrc = f:read("*a")
  f:close()
  check(tankSrc:find("BEAR_SHEETS", 1, true) == nil
    and tankSrc:find("prot_bear", 1, true) == nil
    and tankSrc:find("Threat.ReadTotals", 1, true) == nil,
    "K. Tank.lua carries no bear threat-sheet code (P1 owns the zero columns)")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- L. Mutation checks (design §13 test plan): pins redden, restore is exact
-- ═══════════════════════════════════════════════════════════════════════════
do
  local spec48 = bspec("feral_bear", "dungeon", 48)
  local totals = { level = 48, threat = snap48 }
  local base = T.judge({ Strength = 15 }, { Stamina = 15 }, spec48, totals)
  check(type(base) == "table" and near(base.margin, 0.0182900631, 1e-9),
    "L. baseline A1 margin before mutations")

  -- L1: formMult 1.30 (the Classic value) in the point estimate. Measured
  -- fact (ERRATUM, as the warrior stance): the form multiplier is a common
  -- factor of every ability, so the ABSOLUTE TPS moves by 1.30/2.15 while the
  -- RATIO margin is scale-invariant. The design's suggested mutation therefore
  -- reddens the TPS pin, not the margin pin.
  local sheet = T.BEAR_SHEETS["45-49"]
  sheet.formMult = 1.30
  local m1 = T.judge({ Strength = 15 }, { Stamina = 15 }, spec48, totals)
  sheet.formMult = 2.15
  local restored = T.judge({ Strength = 15 }, { Stamina = 15 }, spec48, totals)
  check(type(m1) == "table" and near(m1.threatEq, base.threatEq * 1.30 / 2.15, 1e-6),
    "L1. formMult 1.30 scales the reference TPS by 1.30/2.15 (got "
      .. tostring(m1 and m1.threatEq) .. " vs " .. tostring(base.threatEq) .. ")")
  check(type(m1) == "table" and near(m1.margin, base.margin, 1e-12),
    "L1. the form multiplier is a common factor: the ratio margin is scale-invariant")
  check(type(restored) == "table" and restored.margin == base.margin
    and restored.band == base.band and restored.state == base.state
    and restored.threatEq == base.threatEq,
    "L1. restoring formMult 2.15 restores the anchor exactly")

  -- L2: critMult 2.4 -> 2.0 (Natural Instinct removed from the point
  -- estimate) moves the +crit-rating anchor A5.
  local a5base = T.judge({ Crit = 10 }, { Stamina = 8 }, spec48, totals)
  local savedCM = sheet.critMult
  sheet.critMult = 2.0
  local a5mut = T.judge({ Crit = 10 }, { Stamina = 8 }, spec48, totals)
  sheet.critMult = savedCM
  local a5rest = T.judge({ Crit = 10 }, { Stamina = 8 }, spec48, totals)
  check(type(a5mut) == "table" and not near(a5mut.margin, a5base.margin, 1e-4),
    "L2. critMult 2.0 moves the A5 margin (got " .. tostring(a5mut.margin)
      .. " vs " .. tostring(a5base.margin) .. ")")
  check(type(a5rest) == "table" and a5rest.margin == a5base.margin
    and a5rest.band == a5base.band, "L2. restoring critMult 2.4 restores A5 exactly")

  -- L3: a paper-doll weaponDps (AP counted twice in the attack term) moves
  -- the AP anchors A1 and A3.
  local paper = {
    strength = snap48.strength, agility = snap48.agility,
    attackPower = snap48.attackPower,
    weaponDps = snap48.weaponDps + snap48.attackPower / 14,
    crit = snap48.crit, hit = 0, expertise = 0, level = 48,
  }
  local a1paper = T.judge({ Strength = 15 }, { Stamina = 15 }, spec48, { level = 48, threat = paper })
  local a3base = T.judge({ AttackPower = 25 }, { Stamina = 12, Agility = 4 }, spec48, totals)
  local a3paper = T.judge({ AttackPower = 25 }, { Stamina = 12, Agility = 4 }, spec48,
    { level = 48, threat = paper })
  check(type(a1paper) == "table" and not near(a1paper.margin, base.margin, 1e-4)
    and type(a3paper) == "table" and not near(a3paper.margin, a3base.margin, 1e-4)
    and a3paper.margin < a3base.margin,
    "L3. an AP-inclusive weaponDps moves the AP anchors A1/A3 (A3 margin shrinks; got "
      .. tostring(a3paper and a3paper.margin) .. " vs " .. tostring(a3base.margin) .. ")")

  -- L4: an Agility AP channel would roughly double the Agility weight column
  -- (the weight pin above: Agility weighs the crit channel exactly). Mutate
  -- the maul weapon coefficient (a priced channel) to prove a sheet mutation
  -- moves the margin and restores exactly.
  local ml = ability(sheet, "maul")
  local savedWM = ml.weaponM
  ml.weaponM = 1.25
  local m4 = T.judge({ Strength = 15 }, { Stamina = 15 }, spec48, totals)
  ml.weaponM = savedWM
  local restored4 = T.judge({ Strength = 15 }, { Stamina = 15 }, spec48, totals)
  check(type(m4) == "table" and not near(m4.margin, base.margin, 1e-5),
    "L4. a Maul weapon-coefficient mutation moves the A1 margin")
  check(type(restored4) == "table" and restored4.margin == base.margin
    and restored4.band == base.band, "L4. restoring weaponM 1.0 restores the anchor exactly")

  -- L5: the priced order array drives the weight table (dropping a priced
  -- word removes its weight column and reddens the 7-word count pin).
  local wBefore = T.weightTable("45-49", bearSpec)
  check(type(wBefore) == "table"
    and type(wBefore.contexts.dungeon.FeralAttackPower) == "number"
    and wBefore.contexts.dungeon.FeralAttackPower > 0,
    "L5. FeralAttackPower has a weight column before the mutation")
  local dropped = table.remove(T.BEAR_PRICED_ORDER, 4)
  local wMut = T.weightTable("45-49", bearSpec)
  local shortCount = #T.BEAR_PRICED_ORDER
  table.insert(T.BEAR_PRICED_ORDER, 4, dropped)
  local wAfter = T.weightTable("45-49", bearSpec)
  check(dropped == "FeralAttackPower" and shortCount == 6 and type(wMut) == "table"
    and wMut.contexts.dungeon.FeralAttackPower == nil,
    "L5. dropping the priced word FeralAttackPower removes its weight column and reddens the 7-word count")
  check(#T.BEAR_PRICED_ORDER == 7 and join(T.BEAR_PRICED_ORDER) == join(PRICED_W)
    and type(wAfter) == "table"
    and wAfter.contexts.dungeon.FeralAttackPower == wBefore.contexts.dungeon.FeralAttackPower,
    "L5. restoring the order array restores the 7-word list and the FeralAttackPower weight exactly")

  -- B4-09: Expertise soft-cap halving past T.EXPERTISE_SOFT_CAP (6.5 pp).
  local bRef = T.BEAR_SHEETS["60"].reference
  local bSpec60 = { class = "DRUID", weightsKey = "feral_bear", context = "raid", level = 60, role = "melee" }
  local function bSnap(exp)
    return { strength = bRef.strength, agility = bRef.agility, attackPower = bRef.attackPower,
      weaponDps = bRef.weaponDps, crit = bRef.crit, hit = 0, expertise = exp, level = 60 }
  end
  local bBelow = T.judge({ Expertise = 1 }, {}, bSpec60, { level = 60, threat = bSnap(5.5) })
  local bAbove = T.judge({ Expertise = 2 }, {}, bSpec60, { level = 60, threat = bSnap(6.5) })
  check(type(bBelow) == "table" and type(bAbove) == "table"
    and bAbove.margin > 0 and bAbove.margin < bBelow.margin * 0.75,
    "L6/B4-09. Bear +2 pp Expertise above 6.5 soft cap counts as ~1 pp effective")
end

if failed == 0 then
  print(string.format("threat_bear_sheet_spec: %d check(s), 0 failed", checks))
  print("threat_bear_sheet_spec: ok")
else
  print(string.format("threat_bear_sheet_spec: %d of %d check(s) failed", failed, checks))
  os.exit(1)
end
