-- threat_warrior_sheet_spec.lua — A7(b) WARRIOR tank threat sheet (kit
-- `prot_warrior`) in MightiePack/Modules/Models/Threat.lua; card t_1ea9c8f2,
-- design `2026-12-17-a7b-warrior-threat-sheet-design.md` (Lena, t_6f846b3e)
-- with the director rulings F1-F10 (Mira, 2026-12-17).
--
-- The design note is the spec (D1-D16, §2-§13). What this spec pins
-- (AC1-AC11, sections A-K):
--   A.  AC1  T.applies: the three WARRIOR tank keys true; HUNTER/DRUID/PALADIN
--            holy+ret false; the three PALADIN tank keys still true.
--   B.  AC2  The paladin path is unchanged: T.SHEETS (13), T.STAMP (measured
--            cells intact), the paladin L48 anchors' margin/band/state, the
--            2-arg wordClass counts and the 2-arg weightTable pins.
--   C.  AC3  The warrior sheet: 13 brackets, kit prot_warrior, declared,
--            stamp, talentProfile, numeric reference, unlockTop gating,
--            base/flat = base60/flat60 x top/60; 7 abilities at 45-49 and 60,
--            6 at 10-14; the two rate-0 rows stay in T.WARRIOR_ABILITIES.
--   D.  AC4  Word classes over Verdict's 54 KNOWN words: 7 priced / 41 zero /
--            6 refused with the exact §8.1 ordered lists; unknown refused;
--            2-arg paladin counts 12/35/7; order-array lengths 7/41/6.
--   E.  AC5  The judge on the §11 anchors (margin/band pinned from the
--            declared sheet to 4 decimals, states, driving, byContext,
--            bracket edges). ERRATUM recorded: the design's §11 L48 columns
--            were produced by a top-48 prototype; the shippable "45-49"
--            sheet is top 49 (design §3/§4.3), so the judge's A1/A3 L48
--            margins sit 0.02-0.03 pp below the table while every band
--            agrees to ≤ 0.011 pp (the A3 L48 raid band is 0.01005 pp vs
--            0.47) and every L60 column to 0.01 pp. Both facts are pinned.
--   F.  AC6  Refusals: no_totals, secret_totals, incomplete_totals,
--            moves_nothing, moves_unpriced (WeaponDps, Haste, ExpertiseRating,
--            SpellPenetration, ...), not_threat_spec, no_band; refused words
--            named by the warrior classifier; TankAuthority's two wordClass
--            call sites pass spec.
--   G.  AC7  Perturbation names (54 at 45-49 dungeon; the §7 pending names
--            present; raid-only hit cap absent from leveling/dungeon; sub-60
--            Agi->crit absent at 60), band 0 with nil bandSource on a
--            zero-margin pair, band > 0 on A1, produced == 0 -> no_band.
--   H.  AC8  T.WARRIOR_STAMP (declared, verified false, measuredByOwner false,
--            measuredCells empty, 8 pendingMeasurement names); every sheet
--            carries it; T.STAMP untouched.
--   I.  AC9  T.ReadTotals(spec) on a stubbed client: weaponDps =
--            (min+max)/2/speed - ap/14; in combat -> cache/nil; secret -> nil;
--            GetCritChance (not GetSpellCritChance); totals.tank.blockValue
--            flows in; missing weapon -> reference weapon, never paper-doll;
--            paladin TankAuthority.decide parity.
--   J.  AC10 No shipped verdict moves: T.ENABLED false, not on Verdict.models,
--            V.evaluate unchanged; TA.owns(WARRIOR/*) is TRUE since the tank
--            authority took the five keys (t_48df0c04) — class first, so
--            DRUID.prot stays false.
--   K.  AC11 The P1 handshake: T.wordClass(w, 49, warriorSpec) drops exactly
--            Hit/Crit/Expertise from P1's 13-word shield unmeasured list,
--            leaving the §8.3 10-word tail; Tank.lua untouched.
--   M.  B1   Defiance rank ladder (rank 0/1/2/3 -> x1.00/x1.07/x1.13/x1.20,
--            T.WARRIOR_DEFIANCE_PCT indexed rank + 1) on a fixed anchor with
--            the absolute TPS pinned, plus the §4.3 reference-TPS pins
--            (L60 reference 1170.366/1055.923/956.382; L48 top-48 fixture
--            899.215/811.321/734.903). Vera's mutant (0-based index) reddens
--            both the ladder and the L60/ladder TPS pins.
--
-- Notes carried from the gate (non-blocking):
--   N2  T.wordClass(w, 49, { class = "WARRIOR", weightsKey = "arms" }) returns
--       the paladin answer by D10 (a non-tank warrior spec falls through to
--       the paladin sheet); T.judge refuses arms with not_threat_spec before
--       any word walk, so no verdict path is affected. Pinned in D below.
--   N3  An injected totals.threat with a nil weaponDps/weaponSpeed uses the
--       declared reference weapon (AC6/AC9); 0 / negative / non-number is
--       incomplete_totals. Design §9.3 is aligned to this wording, pinned in I.
--   N4  Cleave and Shield Bash stay in T.WARRIOR_ABILITIES only (9 defs) and
--       never enter any sheet.abilities (AC3's 7/6 counts); pinned in C.
--
-- Run from the repo root:  lua5.1 tests/threat_warrior_sheet_spec.lua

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

local warriorSpec = { class = "WARRIOR", weightsKey = "prot", level = 49, context = "dungeon" }
local function wspec(key, ctx, lv)
  return { class = "WARRIOR", weightsKey = key or "prot", context = ctx or "dungeon", level = lv or 48 }
end
local function ability(sheet, id)
  for _, a in ipairs(sheet.abilities or {}) do
    if a.id == id then return a end
  end
  return nil
end

-- ═══════════════════════════════════════════════════════════════════════════
-- A. AC1 — T.applies
-- ═══════════════════════════════════════════════════════════════════════════
for _, k in ipairs({ "prot", "prot_defensive", "prot_offensive" }) do
  check(T.applies({ class = "WARRIOR", weightsKey = k }) == true,
    "A. applies to WARRIOR." .. k)
  check(T.applies({ class = "PALADIN", weightsKey = k }) == true,
    "A. paladin " .. k .. " still applies")
end
-- The two DRUID bear keys moved INTO scope with the bear sheet (t_9c5ebc90,
-- kit prot_bear); feral_cat (not a tank key) stays excluded.
for _, pair in ipairs({
  { "HUNTER", "beast_mastery" }, { "HUNTER", "marksmanship" },
  { "DRUID", "feral_cat" },
  { "PALADIN", "holy" }, { "PALADIN", "ret" },
  { "WARRIOR", "arms" }, { "WARRIOR", "fury" },
  { "MAGE", "fire" }, { "PRIEST", "holy" },
}) do
  check(T.applies({ class = pair[1], weightsKey = pair[2] }) == false,
    "A. excludes " .. pair[1] .. "." .. pair[2])
end
check(T.applies(nil) == false and T.applies({}) == false, "A. nil/empty spec does not apply")

-- ═══════════════════════════════════════════════════════════════════════════
-- B. AC2 — the paladin path is unchanged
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

-- ═══════════════════════════════════════════════════════════════════════════
-- C. AC3 — the warrior sheet
-- ═══════════════════════════════════════════════════════════════════════════
local wSheetCount = 0
for _ in pairs(T.WARRIOR_SHEETS) do wSheetCount = wSheetCount + 1 end
check(wSheetCount == 13, "C. T.WARRIOR_SHEETS has 13 bracket sheets (got " .. wSheetCount .. ")")
check(type(T.WARRIOR_ABILITIES) == "table" and #T.WARRIOR_ABILITIES == 9,
  "C. T.WARRIOR_ABILITIES declares 9 ability defs")
check(type(T.WARRIOR_REFERENCE) == "table", "C. T.WARRIOR_REFERENCE exists")
check(type(T.WARRIOR_TALENT_BY_BRACKET) == "table", "C. T.WARRIOR_TALENT_BY_BRACKET exists")

local REF_FIELDS = { "strength", "agility", "crit", "hit", "expertise", "blockValue",
  "blockChance", "dodge", "parry", "weaponDps", "weaponSpeed", "agiPerCrit" }
for _, b in ipairs(T.BRACKETS) do
  local sh = T.WARRIOR_SHEETS[b.key]
  check(type(sh) == "table", "C. warrior sheet " .. b.key .. " exists")
  if type(sh) == "table" then
    check(sh.kit == "prot_warrior", "C. " .. b.key .. " kit prot_warrior")
    check(sh.declared == true, "C. " .. b.key .. " declared")
    check(sh.stamp == T.WARRIOR_STAMP, "C. " .. b.key .. " carries T.WARRIOR_STAMP")
    check(sh.unit == T.UNIT, "C. " .. b.key .. " carries the unit")
    local tal = sh.talentProfile
    check(type(tal) == "table" and type(tal.defiance) == "number"
      and type(tal.spec) == "string"
      and type(tal.shieldSpec) == "number" and type(tal.improvedRevenge) == "number"
      and type(tal.bastion) == "number",
      "C. " .. b.key .. " talentProfile is the §4.2 row")
    check(tal.defiance >= 0 and tal.defiance <= 3 and tal.shieldSpec >= 0 and tal.shieldSpec <= 5
      and tal.improvedRevenge >= 0 and tal.improvedRevenge <= 3
      and tal.bastion >= 0 and tal.bastion <= 5,
      "C. " .. b.key .. " talent ranks in range")
    local ref = sh.reference
    local allNum = type(ref) == "table"
    if allNum then
      for _, f in ipairs(REF_FIELDS) do
        if type(ref[f]) ~= "number" then allNum = false end
      end
    end
    check(allNum, "C. " .. b.key .. " reference is numeric in every field")
    check(type(sh.abilities) == "table" and #sh.abilities > 0, "C. " .. b.key .. " declares abilities")
    check(sh.abilities ~= nil and sh.agiPerCrit ~= nil
      and near(sh.agiPerCrit, 20 * b.top / 60, 1e-9),
      "C. " .. b.key .. " agiPerCrit = 20 x top/60")
    for _, a in ipairs(sh.abilities or {}) do
      check(a.unlockTop <= b.top, "C. " .. b.key .. " ability " .. a.id .. " unlocked by top")
      check(near(a.base, (a.base60 or 0) * b.top / 60, 1e-9),
        "C. " .. b.key .. " " .. a.id .. " base = base60 x top/60")
      check(near(a.flat, (a.flat60 or 0) * b.top / 60, 1e-9),
        "C. " .. b.key .. " " .. a.id .. " flat = flat60 x top/60")
      check(a.baseState == "formula-derived from a declared sheet"
        and a.flatState == "formula-derived from a declared sheet"
        and a.rateState == "formula-derived from a declared sheet"
        and a.critState == "formula-derived from a declared sheet",
        "C. " .. b.key .. " " .. a.id .. " cells are declared")
      check(a.kMeasuredByOwner == nil and a.flatMeasuredByOwner == nil
        and a.baseMeasuredByOwner == nil,
        "C. " .. b.key .. " " .. a.id .. " carries no measured-by-owner tag")
    end
  end
end

-- Reference character scaling (design §4.1/§4.3).
local r4549 = T.WARRIOR_SHEETS["45-49"].reference
check(near(r4549.strength, 170 * 49 / 47, 1e-9) and near(r4549.agility, 75 * 49 / 47, 1e-9)
  and near(r4549.attackPower, 2 * 170 * 49 / 47, 1e-9)
  and near(r4549.weaponDps, 50 * 49 / 60, 1e-9) and near(r4549.blockValue, 25 * 49 / 60, 1e-9)
  and near(r4549.agiPerCrit, 20 * 49 / 60, 1e-9),
  "C. 45-49 reference pools scaled x49/47, weapon/BV x49/60, agiPerCrit 20 x 49/60")
check(r4549.crit == 5 and r4549.hit == 0 and r4549.expertise == 0
  and r4549.blockChance == 5 and r4549.dodge == 4 and r4549.parry == 5
  and r4549.weaponSpeed == 2.0,
  "C. 45-49 reference declared fields (crit 5, hit 0, exp 0, block 5, dodge 4, parry 5, speed 2.0)")
local r60 = T.WARRIOR_SHEETS["60"].reference
check(r60.blockChance == 5 and r60.weaponDps == 50 and r60.blockValue == 25
  and r60.agiPerCrit == 20 and r60.crit == 5,
  "C. 60 reference blockChance 5 (W-11), weaponDps 50, BV 25, agiPerCrit 20")
check(T.WARRIOR_SHEETS["10-14"].reference.blockChance == 5,
  "C. 10-14 reference blockChance 5 (sub-60)")
-- Talent rows (§4.2).
check(T.WARRIOR_SHEETS["1-4"].talentProfile.defiance == 0
  and T.WARRIOR_SHEETS["10-14"].talentProfile.shieldSpec == 5
  and T.WARRIOR_SHEETS["15-19"].talentProfile.defiance == 2
  and T.WARRIOR_SHEETS["15-19"].talentProfile.improvedRevenge == 3
  and T.WARRIOR_SHEETS["45-49"].talentProfile.bastion == 3
  and T.WARRIOR_SHEETS["50-54"].talentProfile.bastion == 5
  and T.WARRIOR_SHEETS["60"].talentProfile.bastion == 5,
  "C. per-bracket talent rows follow §4.2")

-- Ability gating (AC3 counts): 7 at 45-49, 7 at 60, 6 at 10-14; 2 at 1-4.
do
  local function idsOf(bk)
    local out = {}
    for _, a in ipairs(T.WARRIOR_SHEETS[bk].abilities) do out[#out + 1] = a.id end
    return out
  end
  local s4549 = idsOf("45-49")
  check(#s4549 == 7
    and join(s4549) == "white,heroic_strike,thunder_clap,sunder_armor,revenge,demoralizing_shout,shield_slam",
    "C. 45-49 has the 7 rotation abilities (got " .. join(s4549) .. ")")
  local s60 = idsOf("60")
  check(#s60 == 7 and join(s60) == join(s4549), "C. 60 has the same 7 abilities")
  local s1014 = idsOf("10-14")
  check(#s1014 == 6
    and join(s1014) == "white,heroic_strike,thunder_clap,sunder_armor,revenge,demoralizing_shout",
    "C. 10-14 has 6 abilities: no Shield Slam, no Cleave (got " .. join(s1014) .. ")")
  local s14 = idsOf("1-4")
  check(#s14 == 2 and join(s14) == "white,heroic_strike", "C. 1-4 has white + Heroic Strike only")
  check(#idsOf("5-9") == 3, "C. 5-9 adds Thunder Clap (3 abilities)")
  check(#idsOf("40-44") == 7, "C. 40-44 adds Shield Slam (7 abilities)")
  check(ability(T.WARRIOR_SHEETS["45-49"], "cleave") == nil
    and ability(T.WARRIOR_SHEETS["45-49"], "shield_bash") == nil,
    "C. the two rate-0 rows (Cleave, Shield Bash) are not in the rotation sheet")
  -- N4: cleave/shield_bash stay in T.WARRIOR_ABILITIES only, on no bracket sheet.
  for _, br in ipairs(T.BRACKETS) do
    local sh = T.WARRIOR_SHEETS[br.key]
    check(ability(sh, "cleave") == nil and ability(sh, "shield_bash") == nil,
      "C. N4 " .. br.key .. " sheet.abilities carries no cleave/shield_bash row")
  end
  local defs = {}
  for _, d in ipairs(T.WARRIOR_ABILITIES) do defs[d.id] = d end
  check(defs.cleave ~= nil and defs.cleave.rate == 0 and defs.shield_bash ~= nil
    and defs.shield_bash.rate == 0 and #T.WARRIOR_ABILITIES == 9,
    "C. both rate-0 rows remain declared in T.WARRIOR_ABILITIES (9 defs)")
end

-- The declared values of the 7 rotation abilities at 45-49.
do
  local sh = T.WARRIOR_SHEETS["45-49"]
  local hs = ability(sh, "heroic_strike")
  check(hs.base60 == 157 and near(hs.base, 157 * 49 / 60, 1e-9)
    and hs.flat60 == 173 and near(hs.flat, 173 * 49 / 60, 1e-9),
    "C. Heroic Strike bonus 157 / flat 173 scaled x49/60")
  local w = ability(sh, "white")
  check(w.weaponM == 1.0 and w.threatMult == 1.0 and w.hit == true and w.crit == true,
    "C. white swings: weaponM 1, mult 1, hit+crit")
  local su = ability(sh, "sunder_armor")
  check(su.base60 == 0 and su.kAP == 0 and su.kAPPending == true
    and su.flat60 == 206 and near(su.flat, 206 * 49 / 60, 1e-9)
    and su.crit == false and near(su.rate, 0.40, 1e-12),
    "C. Sunder Armor: flat 206 x49/60, kAP declared 0 pending, rate 0.40, no crit")
  local rv = ability(sh, "revenge")
  check(rv.base60 == 153 and near(rv.base, 153 * 49 / 60, 1e-9)
    and rv.kAP == 0.225 and rv.flat60 == 270 and near(rv.flat, 270 * 49 / 60, 1e-9)
    and rv.threatMult == 2.25 and rv.flatPending == true and rv.multPending == true,
    "C. Revenge: base 153, kAP 0.225, flat 270, mult 2.25 (flat/mult pending)")
  local tc = ability(sh, "thunder_clap")
  check(tc.base60 == 103 and tc.threatMult == 2.5 and tc.multPending == true
    and near(tc.rate, 1 / 30, 1e-12), "C. Thunder Clap: base 103, mult 2.5 pending, rate 1/30")
  local ds = ability(sh, "demoralizing_shout")
  check(ds.flat60 == 91 and near(ds.flat, 91 * 49 / 60, 1e-9) and ds.hit == false
    and ds.crit == false and near(ds.rate, 1 / 45, 1e-12),
    "C. Demoralizing Shout: flat 91 x49/60, no hit roll, no crit, rate 1/45")
  local ss = ability(sh, "shield_slam")
  check(ss.base60 == 655 and near(ss.base, 655 * 49 / 60, 1e-9) and ss.bvCoef == 1.0
    and ss.flat60 == 254 and near(ss.flat, 254 * 49 / 60, 1e-9) and ss.flatPending == true
    and ss.bvPending == true and near(ss.rate, 1 / 6, 1e-12),
    "C. Shield Slam: base 655, bvCoef 1.0 pending, flat 254 pending, rate 1/6")
  -- pendingMeasurement arrays on the ability rows.
  check(join(su.pendingMeasurement or {}) == "sunder_armor.kAP"
    and join(rv.pendingMeasurement or {}) == "revenge.flat,revenge.mult"
    and join(tc.pendingMeasurement or {}) == "thunder_clap.mult,thunder_clap.kAP"
    and join(ss.pendingMeasurement or {}) == "shield_slam.flat,shield_slam.bvCoef",
    "C. pending cells flagged on the ability rows")
end

-- Revenge rate frozen from the reference's own avoidance (design §4.3/§6; W-11 base 5 + 5 Shield Spec = 19%).
check(near(T.WARRIOR_SHEETS["1-4"].revengeRate, 0.14, 1e-12)
  and near(T.WARRIOR_SHEETS["10-14"].revengeRate, 0.19, 1e-12)
  and near(T.WARRIOR_SHEETS["45-49"].revengeRate, 0.19, 1e-12)
  and near(T.WARRIOR_SHEETS["60"].revengeRate, 0.19, 1e-12),
  "C. revengeRate per bracket: 0.14 at 1-4, 0.19 at 10-14/45-49/60 (W-11)")
check(near(T.WARRIOR_SHEETS["60"].stanceMult, 1.80, 1e-12)
  and near(T.WARRIOR_SHEETS["60"].critMult, 2.0, 1e-12)
  and join(T.WARRIOR_SHEETS["60"].defiancePct) == "0,0.07,0.13,0.2",
  "C. stance 1.80, critMult 2.0, defiance table 0/0.07/0.13/0.20")

-- ═══════════════════════════════════════════════════════════════════════════
-- D. AC4 — word classes over the 54 KNOWN words
-- ═══════════════════════════════════════════════════════════════════════════
local PRICED_W = { "Strength", "Agility", "AttackPower", "Hit", "Crit", "Expertise", "Block" }
local REFUSED_W = { "WeaponDps", "WeaponSpeed", "WeaponSkill", "ExpertiseRating", "Haste", "SpellPenetration" }
local ZERO_W = {
  "Stamina", "Armor", "BonusArmor",
  "Intellect", "Spirit", "MP5", "HP5",
  "SpellPower", "HolyPower", "SpellDamage", "Healing",
  "Dodge", "Parry", "BlockChance", "Defense",
  "RangedAttackPower", "FeralAttackPower",
  "FirePower", "FrostPower", "ShadowPower", "NaturePower", "ArcanePower", "WandDps",
  "Herbalism", "Mining", "Skinning", "Fishing", "Cooking", "FirstAid",
  "Enchanting", "Alchemy", "Blacksmithing", "Leatherworking", "Tailoring", "Engineering",
  "HolyResistance", "FireResistance", "NatureResistance", "FrostResistance",
  "ShadowResistance", "ArcaneResistance",
}
check(#knownList == 54, "D. the parser vocabulary is 54 words (got " .. #knownList .. ")")
check(join(T.WARRIOR_PRICED_ORDER or {}) == join(PRICED_W),
  "D. T.WARRIOR_PRICED_ORDER is the §8.1 list (got " .. join(T.WARRIOR_PRICED_ORDER) .. ")")
check(join(T.WARRIOR_ZERO_ORDER or {}) == join(ZERO_W),
  "D. T.WARRIOR_ZERO_ORDER is the §8.1 list")
check(join(T.WARRIOR_REFUSED_ORDER or {}) == join(REFUSED_W),
  "D. T.WARRIOR_REFUSED_ORDER is the §8.1 list")
check(#T.WARRIOR_PRICED_ORDER == 7 and #T.WARRIOR_ZERO_ORDER == 41
  and #T.WARRIOR_REFUSED_ORDER == 6,
  "D. order array lengths 7 / 41 / 6")
do
  local c = { priced = 0, zero = 0, refused = 0 }
  for _, w in ipairs(knownList) do
    local cls = T.wordClass(w, 49, warriorSpec)
    if c[cls] then c[cls] = c[cls] + 1 end
  end
  check(c.priced == 7 and c.zero == 41 and c.refused == 6,
    "D. warrior wordClass over KNOWN: 7/41/6 (got " .. c.priced .. "/" .. c.zero .. "/" .. c.refused .. ")")
  for _, w in ipairs(PRICED_W) do
    check(T.wordClass(w, 49, warriorSpec) == "priced", "D. " .. w .. " is priced for a warrior")
  end
  for _, w in ipairs(ZERO_W) do
    check(T.wordClass(w, 49, warriorSpec) == "zero", "D. " .. w .. " is declared zero for a warrior")
  end
  for _, w in ipairs(REFUSED_W) do
    check(T.wordClass(w, 49, warriorSpec) == "refused", "D. " .. w .. " is refused for a warrior")
  end
  check(T.wordClass("Bananas", 49, warriorSpec) == "refused",
    "D. an unknown word is refused (fail closed)")
  check(T.wordClass(nil, 49, warriorSpec) == nil, "D. a non-string word is nil")
  -- warrior classification is level-independent (Spirit/MP5 are zero at every level).
  check(T.wordClass("Spirit", 1, warriorSpec) == "zero"
    and T.wordClass("MP5", 1, warriorSpec) == "zero"
    and T.wordClass("Intellect", 60, warriorSpec) == "zero",
    "D. warrior classification does not depend on level (Spirit/MP5/Intellect zero)")
  -- a 2-arg call (paladin) is unchanged: Block is zero for a paladin.
  check(T.wordClass("Block", 49) == "zero" and T.wordClass("Block", 49, warriorSpec) == "priced",
    "D. Block is zero on the paladin sheet and priced on the warrior sheet")
  -- a paladin spec passed as third arg keeps the paladin answer.
  check(T.wordClass("Intellect", 49, { class = "PALADIN", weightsKey = "prot" }) == "priced",
    "D. a paladin spec in the third arg keeps the paladin classification")
  -- N2 (D10 wording): a non-tank warrior spec falls through to the paladin
  -- answer (T.judge refuses arms with not_threat_spec before any word walk —
  -- pinned in F; no verdict path sees this). Pinned so the D10 corner is
  -- deliberate.
  check(T.wordClass("Strength", 49, { class = "WARRIOR", weightsKey = "arms" }) == "priced",
    "D. N2 WARRIOR.arms wordClass falls through to the paladin answer (D10)")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- E. AC5 — the judge on the §11 anchors
-- ═══════════════════════════════════════════════════════════════════════════
local snap48 = {
  strength = 170.0, agility = 75.0, attackPower = 340.0,
  weaponDps = 50.0 * (48 / 60.0), weaponSpeed = 2.0,
  crit = 5.0, hit = 0.0, expertise = 0.0, blockValue = 0.9 * 48, level = 48,
}
local snap60 = {
  strength = 170 * 60 / 47, agility = 75 * 60 / 47, attackPower = 2 * 170 * 60 / 47,
  weaponDps = 50, weaponSpeed = 2, crit = 5, hit = 0, expertise = 0, blockValue = 25, level = 60,
}
-- Batch A (T-03 + T-04) + W-10 (0.05*dStr on bv) + W-11 (blockChance60 = 5, revengeRate 0.19) re-pin.
-- Jan 2, 2027 owner ruling: L48/leveling re-pinned for declared 50% weapon+AP threat share
-- (sub-60 Warrior leveling only; L48 dungeon/raid and all L60 pins unchanged).
local ANCHORS = {
  { id = "A1", name = "+15 Strength vs +15 Stamina", cand = { Strength = 15 }, eq = { Stamina = 15 },
    state = "pos", driving = "Revenge",
    pins = {
      { "L48", "leveling", 0.0291785045, 0.0038036970, 2.92, 0.38, false },
      { "L48", "dungeon",  0.0140226937, 0.0023718831, 1.40, 0.24, false },
      { "L48", "raid",     0.0137868065, 0.0024060186, 1.38, 0.24, false },
      { "L60", "dungeon",  0.0115823678, 0.0018591429, 1.16, 0.19, false },
    } },
  { id = "A2", name = "+10 Hit Rating vs +8 Agility", cand = { Hit = 10 }, eq = { Agility = 8 },
    state = "pos", driving = "Revenge",
    pins = {
      { "L48", "leveling", 0.0087544996, 0.0011181575, 0.88, 0.11, false },
      { "L48", "dungeon",  0.0105996347, 0.0011042652, 1.06, 0.11, false },
      { "L48", "raid",     0.0120335093, 0.0016350234, 1.20, 0.16, false },
      { "L60", "dungeon",  0.0111595212, 0.0011052730, 1.12, 0.11, false },
    } },
  { id = "A3", name = "+50 Block, +5 Stamina vs +12 Stamina", cand = { Block = 50, Stamina = 5 }, eq = { Stamina = 12 },
    state = "pos", driving = "Shield Slam",
    pins = {
      { "L48", "leveling", 0.0112345668, 0.0027881451, 1.12, 0.28, false },
      { "L48", "dungeon",  0.0171719105, 0.0042450301, 1.72, 0.42, false },
      { "L48", "raid",     0.0173702630, 0.0042935020, 1.74, 0.43, false },
      { "L60", "dungeon",  0.0141835361, 0.0035269906, 1.42, 0.35, false },
    } },
  { id = "A4", name = "+10 Crit Rating vs +8 Stamina", cand = { Crit = 10 }, eq = { Stamina = 8 },
    state = "neu", driving = "Revenge",
    pins = {
      { "L48", "leveling", 0.0053682960, 0.0010411379, 0.54, 0.10, false, "pos" },
      { "L48", "dungeon",  0.0046075286, 0.0008975745, 0.46, 0.09, false },
      { "L48", "raid",     0.0045795535, 0.0008922701, 0.46, 0.09, false },
      { "L60", "dungeon",  0.0046632478, 0.0009081341, 0.47, 0.09, false },
    } },
  { id = "A5", name = "+8 Defense vs +10 Stamina", cand = { Defense = 8 }, eq = { Stamina = 10 },
    state = "neu", driving = "none",
    pins = {
      { "L48", "leveling", 0.0, 0.0, 0.00, 0.00, false },
      { "L48", "dungeon",  0.0, 0.0, 0.00, 0.00, false },
      { "L48", "raid",     0.0, 0.0, 0.00, 0.00, false },
      { "L60", "dungeon",  0.0, 0.0, 0.00, 0.00, false },
    } },
}
for _, anchor in ipairs(ANCHORS) do
  for _, pin in ipairs(anchor.pins) do
    local nm, ck, mPin, bPin, dMargin, dBand, erratum, pinState =
      pin[1], pin[2], pin[3], pin[4], pin[5], pin[6], pin[7], pin[8]
    local wantState = pinState or anchor.state
    local lv = (nm == "L48") and 48 or 60
    local snap = (nm == "L48") and snap48 or snap60
    local v, why, cause = T.judge(anchor.cand, anchor.eq,
      wspec("prot", ck, lv), { level = lv, threat = snap })
    check(type(v) == "table", "E. " .. anchor.id .. " " .. nm .. "/" .. ck
      .. " returns a verdict (" .. tostring(why) .. " " .. tostring(cause) .. ")")
    if type(v) == "table" then
      check(near(v.margin, mPin, 1e-9),
        string.format("E. %s %s/%s margin pinned %.10f (got %.10f)", anchor.id, nm, ck, mPin, v.margin))
      check(near(v.band, bPin, 1e-9),
        string.format("E. %s %s/%s band pinned %.10f (got %.10f)", anchor.id, nm, ck, bPin, v.band))
      check(v.state == wantState and v.driving == anchor.driving
        and v.kit == "prot_warrior" and v.stamp == T.WARRIOR_STAMP,
        "E. " .. anchor.id .. " " .. nm .. "/" .. ck .. " state/driving/kit/stamp")
      -- The judge honours spec.context and fills byContext for all 3.
      for _, k2 in ipairs({ "leveling", "dungeon", "raid" }) do
        local bc = v.byContext[k2]
        local ctxWantState = (anchor.id == "A4" and nm == "L48" and k2 == "leveling")
          and "pos" or anchor.state
        check(type(bc) == "table" and bc.state == ctxWantState
          and type(bc.margin) == "number" and type(bc.band) == "number",
          "E. " .. anchor.id .. " " .. nm .. " byContext." .. k2 .. " present with state "
            .. ctxWantState)
      end
      if v.byContext[ck] then
        check(v.byContext[ck].margin == v.margin and v.byContext[ck].band == v.band,
          "E. " .. anchor.id .. " " .. nm .. " byContext echoes the selected context")
      end
      -- Design §11 table agreement. The design's L48 columns were computed by
      -- a top-48 prototype; the shippable 45-49 sheet is top 49 (design §3 /
      -- §4.3), so the A1/A3 L48 margins and the A3 L60 rounding sit up to
      -- ~0.031 pp low. Bands agree to ≤ 0.011 pp (the widest is A3 L48 raid:
      -- 0.45995 vs 0.47 = 0.01005 pp, tolerance 0.0101).
      local dm = math.abs(v.margin * 100 - dMargin)
      local db = math.abs(v.band * 100 - dBand)
      check(db <= 0.0101,
        string.format("E. %s %s/%s band agrees with §11 to ≤0.011pp (%.4f vs %.2f)",
          anchor.id, nm, ck, v.band * 100, dBand))
      if erratum then
        check(dm <= 0.035,
          string.format("E. %s %s/%s margin within the documented top-49 erratum (%.4f vs %.2f)",
            anchor.id, nm, ck, v.margin * 100, dMargin))
      else
        check(dm <= 0.0101,
          string.format("E. %s %s/%s margin agrees with §11 to 0.01pp (%.4f vs %.2f)",
            anchor.id, nm, ck, v.margin * 100, dMargin))
      end
    end
  end
end

-- The "also computed" pairs of §11 (L48 dungeon).
do
  local extra = {
    { "AP25 vs Sta12+Str4", { AttackPower = 25 }, { Stamina = 12, Strength = 4 }, 0.0077315442, 0.0013509274, "pos" },
    { "BlockRating vs Str", { BlockChance = 25 }, { Strength = 6 }, -0.0056090775, 0.0009487532, "neg" },
    { "Dodge20 vs Sta12", { Dodge = 20 }, { Stamina = 12 }, 0.0, 0.0, "neu" },
    { "Parry8 vs Sta10", { Parry = 8 }, { Stamina = 10 }, 0.0, 0.0, "neu" },
    { "Agi12 vs Sta8", { Agility = 12 }, { Stamina = 8 }, 0.0047391723, 0.0014217517, "neu" },
  }
  for _, c in ipairs(extra) do
    local v = T.judge(c[2], c[3], wspec("prot", "dungeon", 48), { level = 48, threat = snap48 })
    check(type(v) == "table" and near(v.margin, c[4], 1e-9) and near(v.band, c[5], 1e-9)
      and v.state == c[6],
      "E. §11 also-computed " .. c[1] .. " pinned (" .. tostring(v and v.margin) .. ")")
  end
  local apv = T.judge({ AttackPower = 25 }, { Stamina = 12, Strength = 4 },
    wspec("prot", "dungeon", 48), { level = 48, threat = snap48 })
  check(type(apv) == "table" and math.abs(apv.margin * 100 - 0.78) <= 0.02
    and apv.state == "pos", "E. +25 AP vs +12 Sta, +4 Str: threat pos, ~+0.78%")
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
    local v, why, cause = T.judge({ Strength = 15 }, { Stamina = 15 },
      wspec("prot", "dungeon", lv),
      { level = lv, threat = { strength = 170, agility = 75, attackPower = 340,
        weaponDps = 40, weaponSpeed = 2, crit = 5, hit = 0, expertise = 0,
        blockValue = 43.2, level = lv } })
    check(type(v) == "table" and v.bracket == bk and v.level == top
      and v.talentProfile == T.WARRIOR_SHEETS[bk].talentProfile,
      "E. level " .. lv .. " -> bracket " .. bk .. " (top " .. top .. "; got "
        .. tostring(v and v.bracket) .. " " .. tostring(why) .. " " .. tostring(cause) .. ")")
  end
end

-- ═══════════════════════════════════════════════════════════════════════════
-- F. AC6 — refusals
-- ═══════════════════════════════════════════════════════════════════════════
do
  local spec48 = wspec("prot", "dungeon", 48)
  local goodTotals = { level = 48, threat = snap48 }
  local v, why, cause = T.judge({ Strength = 5 }, {}, spec48, nil)
  check(v == nil and cause == "no_totals", "F. nil totals refuse no_totals")
  v, why, cause = T.judge({ Strength = 5 }, {}, spec48, { secret = true })
  check(v == nil and cause == "secret_totals", "F. { secret = true } refuses secret_totals")
  local SECRET = 987654
  _G.issecretvalue = function(x) return x == SECRET end
  local secSnap = { attackPower = 100, weaponDps = 10, weaponSpeed = 2, crit = 5, attackPowerSecret = true }
  secSnap.attackPower = SECRET
  v, why, cause = T.judge({ Strength = 5 }, {}, spec48, { level = 48, threat = secSnap })
  _G.issecretvalue = nil
  check(v == nil and cause == "secret_totals",
    "F. a secret field inside totals.threat refuses secret_totals (got "
      .. tostring(cause) .. " " .. tostring(why) .. ")")

  v, why, cause = T.judge({ Strength = 5 }, {}, spec48,
    { level = 48, threat = { weaponDps = 1, weaponSpeed = 2, crit = 5 } })
  check(v == nil and cause == "incomplete_totals", "F. missing attackPower -> incomplete_totals")
  v, why, cause = T.judge({ Strength = 5 }, {}, spec48,
    { level = 48, threat = { attackPower = 100, weaponDps = 0, weaponSpeed = 2, crit = 5 } })
  check(v == nil and cause == "incomplete_totals", "F. weaponDps 0 -> incomplete_totals")
  v, why, cause = T.judge({ Strength = 5 }, {}, spec48,
    { level = 48, threat = { attackPower = 100, weaponDps = 10, weaponSpeed = 0, crit = 5 } })
  check(v == nil and cause == "incomplete_totals", "F. weaponSpeed 0 -> incomplete_totals")
  v, why, cause = T.judge({ Strength = 5 }, {}, spec48,
    { level = 48, threat = { attackPower = 100, weaponDps = 10, weaponSpeed = 2 } })
  check(v == nil and cause == "incomplete_totals", "F. nil crit -> incomplete_totals")
  v, why, cause = T.judge({ Strength = 5 }, {}, spec48,
    { level = 48, threat = { attackPower = -5, weaponDps = 10, weaponSpeed = 2, crit = 5 } })
  check(v == nil and cause == "incomplete_totals", "F. negative attackPower -> incomplete_totals")

  v, why, cause = T.judge({}, {}, spec48, goodTotals)
  check(v == nil and cause == "moves_nothing", "F. an empty pair refuses moves_nothing")

  for _, w in ipairs({ "WeaponDps", "WeaponSpeed", "WeaponSkill", "ExpertiseRating",
    "Haste", "SpellPenetration", "Bananas" }) do
    v, why, cause = T.judge({ [w] = 5 }, {}, spec48, goodTotals)
    check(v == nil and cause == "moves_unpriced",
      "F. moves_unpriced for " .. w .. " (got " .. tostring(cause) .. " " .. tostring(why) .. ")")
    check(T.wordClass(w, 49, warriorSpec) == "refused",
      "F. " .. w .. " is refused by the warrior classifier (so refusedWord names it)")
    check(type(why) == "string" and why:find(w, 1, true) ~= nil,
      "F. the refusal reason names " .. w)
  end

  v, why, cause = T.judge({ Strength = 5 }, {}, { class = "WARRIOR", weightsKey = "arms", level = 48 }, goodTotals)
  check(v == nil and cause == "not_threat_spec", "F. warrior arms refuses not_threat_spec")
  v, why, cause = T.judge({ Strength = 5 }, {}, { class = "DRUID", weightsKey = "feral_cat", level = 48 }, goodTotals)
  check(v == nil and cause == "not_threat_spec",
    "F. druid feral_cat refuses not_threat_spec (the bear keys have their own kit since t_9c5ebc90)")

  -- no_band: a bracket removed / undeclared.
  local saved = T.WARRIOR_SHEETS["45-49"]
  T.WARRIOR_SHEETS["45-49"] = nil
  v, why, cause = T.judge({ Strength = 5 }, {}, spec48, goodTotals)
  check(v == nil and cause == "no_band",
    "F. a missing warrior bracket refuses no_band (got " .. tostring(cause) .. " " .. tostring(why) .. ")")
  local wt, wtWhy, wtCause = T.weightTable("45-49", warriorSpec)
  check(wt == nil and wtCause == "no_band", "F. weightTable refuses an undeclared warrior bracket")
  T.WARRIOR_SHEETS["45-49"] = { declared = false }
  v, why, cause = T.judge({ Strength = 5 }, {}, spec48, goodTotals)
  check(v == nil and cause == "no_band", "F. an undeclared warrior sheet refuses no_band")
  T.WARRIOR_SHEETS["45-49"] = saved
  v, why, cause = T.judge({ Strength = 5 }, {}, spec48, goodTotals)
  check(type(v) == "table", "F. the real warrior sheet is restored and judges again")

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
  local names = T.perturbationNames("45-49", "dungeon", warriorSpec)
  check(type(names) == "table" and #names == 56,
    "G. 45-49 dungeon perturbation list has 56 names (got " .. tostring(names and #names) .. ")")
  local set = {}
  for _, n in ipairs(names or {}) do set[n] = true end
  local EXPECT = {
    "weapon term +25%", "weapon term -25%",
    "flat threat heroic_strike +15%", "flat threat heroic_strike -15%",
    "damage heroic_strike +15%", "damage heroic_strike -15%",
    "rotation rate heroic_strike +25%", "rotation rate heroic_strike -25%",
    "damage thunder_clap +15%", "damage thunder_clap -15%",
    "rotation rate thunder_clap +25%", "rotation rate thunder_clap -25%",
    "flat threat sunder_armor +15%", "flat threat sunder_armor -15%",
    "rotation rate sunder_armor +25%", "rotation rate sunder_armor -25%",
    "flat threat revenge +15%", "flat threat revenge -15%",
    "damage revenge +15%", "damage revenge -15%",
    "AP damage coefficient revenge +25%", "AP damage coefficient revenge -25%",
    "rotation rate revenge +25%", "rotation rate revenge -25%",
    "flat threat demoralizing_shout +15%", "flat threat demoralizing_shout -15%",
    "rotation rate demoralizing_shout +25%", "rotation rate demoralizing_shout -25%",
    "flat threat shield_slam +15%", "flat threat shield_slam -15%",
    "damage shield_slam +15%", "damage shield_slam -15%",
    "block value scaling +25%", "block value scaling -25%",
    "rotation rate shield_slam +25%", "rotation rate shield_slam -25%",
    "crit multiplier +0.2", "crit multiplier -0.2",
    "AP->DPS conversion +10% (14 AP = 1 DPS)", "AP->DPS conversion -10% (14 AP = 1 DPS)",
    "Defensive Stance +80% -> +65%", "Defensive Stance +80% -> +95%",
    "target avoidance +25%", "target avoidance -25%",
    "glancing penalty +25%", "glancing penalty -25%",
    "Sunder Armor AP term on (25% of flat at ref AP)",
    "Thunder Clap AP term center (3.1% AP, Foreverhead fit)",
    "Thunder Clap AP term high (9.0% AP, forum upper bound)",
    "Shield Slam flat threat x1.5 ('very high')",
    "Thunder Clap threat multiplier 1.0 (reduced)",
    "Revenge flat excluded (multiplier only)", "Revenge flat x2",
    "expertise reduces dodge only",
    "Agi->crit level scaling +30%", "Agi->crit level scaling -30%",
  }
  for _, n in ipairs(EXPECT) do
    check(set[n] == true, "G. perturbation name present: " .. n)
  end
  check(#EXPECT == 56, "G. the expected-name inventory is the 56 dungeon names")
  for _, ck in ipairs({ "leveling", "dungeon" }) do
    local ns = T.perturbationNames("45-49", ck, warriorSpec)
    local hasCap = false
    for _, n in ipairs(ns or {}) do
      if n:find("hit cap", 1, true) then hasCap = true end
    end
    check(#ns == 56 and not hasCap,
      "G. " .. ck .. ": no raid-only hit-cap item (56 names)")
  end
  local raidNames = T.perturbationNames("45-49", "raid", warriorSpec)
  local raidCap = false
  for _, n in ipairs(raidNames or {}) do
    if n == "melee hit cap 9% (1% suppression)" then raidCap = true end
  end
  check(#raidNames == 57 and raidCap,
    "G. raid list carries the 9% hit-cap alternative (57 names)")
  local n60 = T.perturbationNames("60", "dungeon", warriorSpec)
  local n60Agi = false
  for _, n in ipairs(n60 or {}) do
    if n:find("Agi->crit", 1, true) then n60Agi = true end
  end
  check(#n60 == 54 and not n60Agi,
    "G. 60 dungeon: sub-60 Agi->crit item absent (54 names, got " .. tostring(#n60) .. ")")
  check(T.perturbationNames("45-49", "dungeon") ~= nil
    and T.perturbationNames("45-49", "dungeon")[1] == "rotation uptime white +25%",
    "G. 2-arg perturbationNames stays the paladin list")

  -- Band behaviour through the judge.
  local spec48 = wspec("prot", "dungeon", 48)
  local a1 = T.judge({ Strength = 15 }, { Stamina = 15 }, spec48, { level = 48, threat = snap48 })
  local a5 = T.judge({ Defense = 8 }, { Stamina = 10 }, spec48, { level = 48, threat = snap48 })
  check(type(a1) == "table" and a1.band > 0 and a1.bandSource ~= nil,
    "G. A1 has a produced band > 0 with a bandSource")
  check(type(a5) == "table" and a5.band == 0 and a5.bandSource == nil
    and a5.margin == 0 and a5.state == "neu" and a5.pricedMove == false,
    "G. A5: margin 0, band 0, bandSource nil, neu, pricedMove false")

  -- produced == 0 -> refuse no_band (the exported evaluator's optional list).
  local sheet = T.WARRIOR_SHEETS["45-49"]
  local ctx = T.WARRIOR_CONTEXTS.dungeon
  local v, why, cause = T.evaluateWarriorContext(snap48, sheet, ctx,
    { dStr = 15, dAgi = 0, dAP = 0, dHitRating = 0, dCritRating = 0, dExp = 0, dBV = 0 }, {})
  check(v == nil and why == "no_band", "G. produced == 0 refuses no_band (got "
    .. tostring(v) .. " " .. tostring(why) .. ")")
  local v2 = T.evaluateWarriorContext(snap48, sheet, ctx,
    { dStr = 15, dAgi = 0, dAP = 0, dHitRating = 0, dCritRating = 0, dExp = 0, dBV = 0 }, nil)
  check(type(v2) == "table" and v2.band > 0, "G. the declared perturbation list produces a band")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- H. AC8 — the warrior stamp
-- ═══════════════════════════════════════════════════════════════════════════
do
  local S = T.WARRIOR_STAMP
  check(type(S) == "table", "H. T.WARRIOR_STAMP exists")
  check(S.state == "formula-derived from a declared sheet", "H. stamp state is declared")
  check(S.verified == false, "H. stamp verified false")
  check(S.unverified == true, "H. stamp unverified true")
  check(S.measuredByOwner == false, "H. stamp measuredByOwner false")
  check(type(S.measuredCells) == "table" and #S.measuredCells == 0,
    "H. stamp measuredCells is empty")
  check(join(S.pendingMeasurement or {}) == table.concat({
    "shield_slam.flat", "shield_slam.bvCoef", "revenge.flat", "revenge.mult",
    "thunder_clap.mult", "sunder_armor.kAP", "target avoidance", "expertise-rating conversion",
    "thunder_clap.kAP",
  }, ","), "H. stamp pendingMeasurement is the 9 declared names")
  check(type(S.declaredCells) == "table" and #S.declaredCells > 0,
    "H. stamp declaredCells non-empty")
  check(type(S.source) == "string" and S.source:find("no warrior live read", 1, true) ~= nil,
    "H. stamp source records no warrior live read")
  for _, b in ipairs(T.BRACKETS) do
    check(T.WARRIOR_SHEETS[b.key].stamp == T.WARRIOR_STAMP,
      "H. warrior sheet " .. b.key .. " carries T.WARRIOR_STAMP")
  end
  check(T.STAMP ~= T.WARRIOR_STAMP and T.STAMP.measuredByOwner == true
    and #T.STAMP.measuredCells == 5,
    "H. T.STAMP (paladin) is unchanged and distinct")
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
  local snap = T.ReadTotals(wspec("prot", "dungeon", 48))
  check(type(snap) == "table", "I. ReadTotals returns a snapshot on a stubbed client")
  if type(snap) == "table" then
    check(snap.attackPower == 240, "I. attackPower = base+pos+neg = 240 (got "
      .. tostring(snap.attackPower) .. ")")
    check(near(snap.weaponDps, 80 / 2 - 240 / 14, 1e-9),
      "I. weaponDps = (min+max)/2/speed - AP/14 = 22.857143 (got " .. tostring(snap.weaponDps) .. ")")
    check(snap.weaponSpeed == 2.0, "I. weaponSpeed = 2.0")
    check(snap.crit == 12.5 and not spellCritCalled,
      "I. crit comes from GetCritChance, not GetSpellCritChance")
    check(snap.hit == 3 and snap.expertise == 1, "I. hit = 3, expertise = 1 from the Verdict readers")
    check(snap.level == 48, "I. level = 48")
  end
  -- In combat: the cache, or nil when there is none.
  combat = true
  local cached = T.ReadTotals(wspec("prot", "dungeon", 48))
  check(cached == T._cachedThreat and type(cached) == "table",
    "I. in combat ReadTotals returns the cached snapshot")
  T._cachedThreat = nil
  check(T.ReadTotals(wspec("prot", "dungeon", 48)) == nil,
    "I. in combat with no cache ReadTotals returns nil")
  combat = false

  -- A secret value in any field -> nil (and not cached).
  local SECRET = 1357911
  _G.issecretvalue = function(x) return x == SECRET end
  T._cachedThreat = nil
  _G.UnitAttackPower = function() return SECRET, 0, 0 end
  check(T.ReadTotals(wspec("prot", "dungeon", 48)) == nil and T._cachedThreat == nil,
    "I. a secret attack power makes ReadTotals return nil (not cached)")
  _G.UnitAttackPower = function() return 240, 0, 0 end
  _G.UnitDamage = function() return 60, SECRET end
  check(T.ReadTotals(wspec("prot", "dungeon", 48)) == nil and T._cachedThreat == nil,
    "I. a secret weapon value makes ReadTotals return nil (not cached)")
  _G.issecretvalue = nil

  -- Missing weapon: ReadTotals leaves weaponDps/weaponSpeed nil (no paper-doll
  -- DPS); the judge falls back to the declared reference weapon. The same rule
  -- holds for an INJECTED totals.threat (N3): nil weapon fields -> the sheet's
  -- reference weapon; 0 / negative / non-number -> incomplete_totals (F above),
  -- which is what design §9.3 now says.
  T._cachedThreat = nil
  _G.UnitDamage = function() return nil end
  _G.UnitAttackSpeed = function() return nil end
  local snapNoWeapon = T.ReadTotals(wspec("prot", "dungeon", 48))
  check(type(snapNoWeapon) == "table" and snapNoWeapon.weaponDps == nil
    and snapNoWeapon.weaponSpeed == nil,
    "I. no weapon read -> weaponDps/weaponSpeed nil (never the paper-doll DPS)")
  local liveTotals = { level = 48, stats = { Strength = 170, Agility = 75 },
    tank = { blockValue = 43.2 } }
  local liveV, liveWhy, liveCause = T.judge({ Strength = 15 }, { Stamina = 15 },
    wspec("prot", "dungeon", 48), liveTotals)
  check(type(liveV) == "table", "I. live-shape judge works with the reference weapon fallback ("
    .. tostring(liveWhy) .. " " .. tostring(liveCause) .. ")")
  -- N3: injected totals.threat with nil weapon fields -> the reference weapon
  -- (45-49 sheet reference weaponDps 50 x 49/60, speed 2.0), identical answer.
  local injectedNilWeapon = { level = 48, threat = { strength = 170, agility = 75,
    attackPower = 340, weaponSpeed = 2.0, crit = 5, hit = 0, expertise = 0,
    blockValue = 43.2, level = 48 } }
  local injectedRefWeapon = { level = 48, threat = { strength = 170, agility = 75,
    attackPower = 340, weaponDps = 50 * 49 / 60, weaponSpeed = 2.0, crit = 5, hit = 0,
    expertise = 0, blockValue = 43.2, level = 48 } }
  local vNilW = T.judge({ Strength = 15 }, { Stamina = 15 }, wspec("prot", "dungeon", 48), injectedNilWeapon)
  local vRefW = T.judge({ Strength = 15 }, { Stamina = 15 }, wspec("prot", "dungeon", 48), injectedRefWeapon)
  check(type(vNilW) == "table" and type(vRefW) == "table"
    and near(vNilW.threatEq, vRefW.threatEq, 1e-9)
    and near(vNilW.margin, vRefW.margin, 1e-12),
    "I. N3 injected totals.threat with nil weaponDps/weaponSpeed uses the reference weapon (AC6/AC9)")
  -- Explicit reference weapon gives the same answer; a paper-doll dps does not.
  T._cachedThreat = nil
  _G.UnitDamage = function() return 100, 140 end -- mean 120 -> paper-doll dps 60
  _G.UnitAttackSpeed = function() return 2.0 end
  local snapWeapon = T.ReadTotals(wspec("prot", "dungeon", 48))
  check(type(snapWeapon) == "table" and near(snapWeapon.weaponDps, 60 - 240 / 14, 1e-9),
    "I. weaponDps subtracts AP/14 from the paper-doll range (no double-count)")
  local refW = 50 * 49 / 60 -- the 45-49 sheet's declared reference weapon
  local explicitRef = { level = 48, threat = { strength = 170, agility = 75, attackPower = 240,
    weaponDps = refW, weaponSpeed = 2.0, crit = 12.5, hit = 3, expertise = 1,
    blockValue = 43.2 } }
  local explicitPaper = { level = 48, threat = { strength = 170, agility = 75, attackPower = 240,
    weaponDps = 60, weaponSpeed = 2.0, crit = 12.5, hit = 3, expertise = 1,
    blockValue = 43.2 } }
  local vRef = T.judge({ Strength = 15 }, { Stamina = 15 }, wspec("prot", "dungeon", 48), explicitRef)
  local vPaper = T.judge({ Strength = 15 }, { Stamina = 15 }, wspec("prot", "dungeon", 48), explicitPaper)
  check(type(liveV) == "table" and type(vRef) == "table" and type(vPaper) == "table"
    and near(liveV.margin, vRef.margin, 1e-12) and near(liveV.threatEq, vRef.threatEq, 1e-9)
    and not near(liveV.margin, vPaper.margin, 1e-9),
    "I. missing weapon falls back to the reference weapon, not the paper-doll DPS")

  -- totals.tank.blockValue flows into the snapshot (Block Value is priced).
  T._cachedThreat = nil
  _G.UnitDamage = function() return 60, 100 end
  _G.UnitAttackSpeed = function() return 2.0 end
  local totalsBV0 = { level = 48, stats = { Strength = 170, Agility = 75 }, tank = { blockValue = 0 } }
  local totalsBV100 = { level = 48, stats = { Strength = 170, Agility = 75 }, tank = { blockValue = 100 } }
  local v0 = T.judge({ Block = 50 }, {}, wspec("prot", "dungeon", 48), totalsBV0)
  local v100 = T.judge({ Block = 50 }, {}, wspec("prot", "dungeon", 48), totalsBV100)
  check(type(v0) == "table" and type(v100) == "table" and v100.threatEq > v0.threatEq
    and v100.margin < v0.margin,
    "I. totals.tank.blockValue flows into the warrior snapshot (more BV -> more Shield Slam base)")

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
for _, k in ipairs({ "prot", "prot_defensive", "prot_offensive" }) do
  check(TA.owns({ class = "WARRIOR", weightsKey = k, level = 48 }, "Chest") == true,
    "J. TA.owns(WARRIOR." .. k .. ") is true — the sheet exists, the Tank authority owns the key (t_48df0c04)")
end
check(TA.owns({ class = "PALADIN", weightsKey = "prot", level = 48 }, "Chest") == true,
  "J. TA.owns(PALADIN.prot) is still true")
check(TA.owns({ class = "DRUID", weightsKey = "prot", level = 48 }, "Chest") == false,
  "J. TA.owns(DRUID.prot) is false — class first, the warrior key is not a druid key")

-- ═══════════════════════════════════════════════════════════════════════════
-- K. AC11 — the P1 handshake (Tank.lua untouched)
-- ═══════════════════════════════════════════════════════════════════════════
do
  -- §8.3: P1's warrior shield survival axis is 10 priced / 28 zero / 13
  -- unmeasured / 3 refused; the 13-word unmeasured list is the one the
  -- authority's S5 tail walks. dropThreatPriced (Threat.wordClass with the
  -- warrior spec) must leave the §8.3 10-word tail.
  local P1_UNMEASURED = {
    "Hit", "Crit", "Haste", "Expertise", "ExpertiseRating", "SpellPenetration",
    "HolyResistance", "FireResistance", "NatureResistance", "FrostResistance",
    "ShadowResistance", "ArcaneResistance",
  }
  local dropped, tail = {}, {}
  for _, w in ipairs(P1_UNMEASURED) do
    if T.wordClass(w, 49, warriorSpec) == "priced" then
      dropped[#dropped + 1] = w
    else
      tail[#tail + 1] = w
    end
  end
  check(join(dropped) == "Hit,Crit,Expertise",
    "K. the threat axis drops exactly Hit/Crit/Expertise from P1's unmeasured list (got "
      .. join(dropped) .. ")")
  check(join(tail) == "Haste,ExpertiseRating,SpellPenetration,"
    .. "HolyResistance,FireResistance,NatureResistance,FrostResistance,"
    .. "ShadowResistance,ArcaneResistance" and #tail == 9,
    "K. the surviving tail is the 9-word list after HP5 pricing (got " .. join(tail) .. ")")
  check(#P1_UNMEASURED == 12, "K. P1's warrior unmeasured list is 12 words after HP5 pricing")
  -- Every word the survival axis prices or zeroes (39) is priced or zero on
  -- the threat axis — no word is priced by neither axis (§8.3 item 3).
  local SURV_PRICED_ZERO = {
    "Agility", "Armor", "Block", "BlockChance", "BonusArmor", "Defense", "Dodge", "HP5", "Parry",
    "Stamina", "Strength",
    "AttackPower", "RangedAttackPower", "FeralAttackPower", "FirePower", "FrostPower",
    "ShadowPower", "NaturePower", "ArcanePower", "WandDps",
    "Herbalism", "Mining", "Skinning", "Fishing", "Cooking", "FirstAid", "Enchanting",
    "Alchemy", "Blacksmithing", "Leatherworking", "Tailoring", "Engineering",
    "SpellPower", "HolyPower", "SpellDamage", "Healing", "Intellect", "Spirit", "MP5",
  }
  for _, w in ipairs(SURV_PRICED_ZERO) do
    local cls = T.wordClass(w, 49, warriorSpec)
    check(cls == "priced" or cls == "zero",
      "K. survival word " .. w .. " is priced-or-zero on the threat axis (got " .. tostring(cls) .. ")")
  end
  -- Every KNOWN word is classified (no nil) for a warrior.
  for _, w in ipairs(knownList) do
    local cls = T.wordClass(w, 49, warriorSpec)
    check(cls == "priced" or cls == "zero" or cls == "refused",
      "K. KNOWN word " .. w .. " has a warrior class")
  end
  -- Tank.lua has no threat-sheet code (P1 owns the survival zero columns).
  local f = assert(io.open(MODELS .. "Tank.lua", "r"))
  local tankSrc = f:read("*a")
  f:close()
  check(tankSrc:find("WARRIOR_SHEETS", 1, true) == nil
    and tankSrc:find("prot_warrior", 1, true) == nil
    and tankSrc:find("Threat.ReadTotals", 1, true) == nil,
    "K. Tank.lua is untouched by the threat sheet (P1 owns it)")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- L. Mutation checks (design §13 test plan): pins redden, restore is exact
-- ═══════════════════════════════════════════════════════════════════════════
do
  local spec48 = wspec("prot", "dungeon", 48)
  local totals = { level = 48, threat = snap48 }
  local base = T.judge({ Strength = 15 }, { Stamina = 15 }, spec48, totals)
  check(type(base) == "table" and near(base.margin, 0.0140226937, 1e-9),
    "L. baseline A1 margin before mutations")

  -- L1: stanceMult 1.3 (the Classic value) moves the absolute TPS (threatEq)
  -- by exactly 1.3/1.8 — measured fact: stance is a common factor of every
  -- ability, so the RATIO margin is scale-invariant and does not move. The
  -- design's suggested stance mutation therefore reddens the TPS pin, not the
  -- margin pin (the sunderAP and critMult mutations move the margin).
  local sheet = T.WARRIOR_SHEETS["45-49"]
  sheet.stanceMult = 1.30
  local m1 = T.judge({ Strength = 15 }, { Stamina = 15 }, spec48, totals)
  sheet.stanceMult = 1.80
  local restored = T.judge({ Strength = 15 }, { Stamina = 15 }, spec48, totals)
  check(type(m1) == "table" and near(m1.threatEq, base.threatEq * 1.30 / 1.80, 1e-6),
    "L1. stanceMult 1.3 scales the reference TPS by 1.3/1.8 (got "
      .. tostring(m1 and m1.threatEq) .. " vs " .. tostring(base.threatEq) .. ")")
  check(type(m1) == "table" and near(m1.margin, base.margin, 1e-12),
    "L1. stance is a common factor: the ratio margin is scale-invariant")
  check(type(restored) == "table" and restored.margin == base.margin
    and restored.band == base.band and restored.state == base.state
    and restored.threatEq == base.threatEq,
    "L1. restoring stanceMult 1.80 restores the anchor exactly")

  -- L2: Sunder Armor's AP term switched on in the point estimate (the D16
  -- violation) moves the A1 margin and the band (the Sunder AP alternative
  -- loses its spread), and the declared-0 pin is what catches it.
  local su = ability(sheet, "sunder_armor")
  check(su ~= nil and su.kAP == 0, "L2. Sunder Armor kAP is declared 0 in the point estimate")
  local savedKAP = su.kAP
  su.kAP = 0.25 * su.flat / snap48.attackPower
  local m2 = T.judge({ Strength = 15 }, { Stamina = 15 }, spec48, totals)
  su.kAP = savedKAP
  local restored2 = T.judge({ Strength = 15 }, { Stamina = 15 }, spec48, totals)
  check(type(m2) == "table" and not near(m2.margin, base.margin, 1e-6)
    and not near(m2.band, base.band, 1e-6),
    "L2. sunderAP in the point estimate moves the A1 margin and band")
  check(type(restored2) == "table" and restored2.margin == base.margin
    and restored2.band == base.band, "L2. restoring kAP 0 restores the anchor exactly")

  -- L3: the priced order array drives the weight table (dropping a priced
  -- word removes its weight column).
  local wBefore = T.weightTable("45-49", warriorSpec)
  check(type(wBefore) == "table" and type(wBefore.contexts.dungeon.Block) == "number"
    and wBefore.contexts.dungeon.Block > 0, "L3. Block has a weight column before the mutation")
  local dropped = table.remove(T.WARRIOR_PRICED_ORDER, 7)
  local wMut = T.weightTable("45-49", warriorSpec)
  table.insert(T.WARRIOR_PRICED_ORDER, 7, dropped)
  local wAfter = T.weightTable("45-49", warriorSpec)
  check(dropped == "Block" and type(wMut) == "table" and wMut.contexts.dungeon.Block == nil,
    "L3. dropping the priced word Block removes its weight column")
  check(#T.WARRIOR_PRICED_ORDER == 7 and join(T.WARRIOR_PRICED_ORDER) == join(PRICED_W)
    and type(wAfter) == "table"
    and wAfter.contexts.dungeon.Block == wBefore.contexts.dungeon.Block,
    "L3. restoring the order array restores the 7-word list and the Block weight exactly")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- M. B1 — the Defiance rank ladder and the §4.3 reference-TPS pins
-- ═══════════════════════════════════════════════════════════════════════════
-- T.WARRIOR_DEFIANCE_PCT is a 1-based Lua sequence {0, 0.07, 0.13, 0.20}; the
-- talent rank is 0..3, so the sheet value is indexed with rank + 1. The
-- anchors in E cannot see an off-by-one index: stance x Defiance is a common
-- factor of every ability, so margin/band/state/driving are invariant. These
-- pins read the absolute reference TPS the verdict exposes (threatEq).
do
  local RANK_MULT = { 1.00, 1.07, 1.13, 1.20 }
  -- Batch A (T-03 + T-04) + W-11 (blockChance60 = 5, revengeRate = 0.19) re-pin.
  local RANK_TPS48 = { 704.8647861662, 754.2053211978, 796.4972083678, 845.8377433994 }
  local RANK_TPS60 = { 885.5778220287, 947.5682695707, 1000.7029388925, 1062.6933864345 }
  local sheet = T.WARRIOR_SHEETS["45-49"]
  local tal = sheet.talentProfile
  local savedDefiance = tal.defiance
  local base48, base60 = nil, nil
  for rank = 0, 3 do
    tal.defiance = rank
    local v = T.judge({ Strength = 15 }, { Stamina = 15 }, wspec("prot", "dungeon", 48),
      { level = 48, threat = snap48 })
    check(type(v) == "table", "M. Defiance rank " .. rank .. " judges on the L48 anchor ("
      .. "got " .. tostring(v) .. ")")
    if type(v) == "table" then
      if rank == 0 then base48 = v.threatEq end
      check(near(v.threatEq / base48, RANK_MULT[rank + 1], 1e-12),
        string.format("M. Defiance rank %d applies x%.2f (got x%.6f)",
          rank, RANK_MULT[rank + 1], v.threatEq / base48))
      check(near(v.threatEq, RANK_TPS48[rank + 1], 0.01),
        string.format("M. Defiance rank %d absolute L48 TPS %.3f (got %.6f)",
          rank, RANK_TPS48[rank + 1], v.threatEq))
      check(T.WARRIOR_DEFIANCE_PCT[0] == nil
        and near(T.WARRIOR_DEFIANCE_PCT[rank + 1], RANK_MULT[rank + 1] - 1, 1e-12),
        "M. T.WARRIOR_DEFIANCE_PCT is 1-based and [rank + 1] is the declared percentage for rank "
          .. rank)
      check(near(v.margin, 0.0140226937, 1e-9) and near(v.band, 0.0023718831, 1e-9)
        and v.state == "pos",
        "M. Defiance rank " .. rank .. ": margin/band/state stay invariant (common factor)")
    end
  end
  tal.defiance = savedDefiance

  local sheet60 = T.WARRIOR_SHEETS["60"]
  local tal60 = sheet60.talentProfile
  local saved60 = tal60.defiance
  for rank = 0, 3 do
    tal60.defiance = rank
    local v = T.judge({ Strength = 15 }, { Stamina = 15 }, wspec("prot", "dungeon", 60),
      { level = 60, threat = snap60 })
    check(type(v) == "table", "M. Defiance rank " .. rank .. " judges on the L60 reference ("
      .. "got " .. tostring(v) .. ")")
    if type(v) == "table" then
      if rank == 0 then base60 = v.threatEq end
      check(near(v.threatEq / base60, RANK_MULT[rank + 1], 1e-12),
        string.format("M. Defiance rank %d applies x%.2f on the L60 reference (got x%.6f)",
          rank, RANK_MULT[rank + 1], v.threatEq / base60))
      check(near(v.threatEq, RANK_TPS60[rank + 1], 0.01),
        string.format("M. Defiance rank %d absolute L60 TPS %.3f (got %.6f)",
          rank, RANK_TPS60[rank + 1], v.threatEq))
    end
  end
  tal60.defiance = saved60

  -- Batch A (T-03 + T-04) + W-11 (blockChance60 = 5, revengeRate = 0.19) re-pinned L60 reference TPS.
  local L60_REF = { leveling = 1177.5898443268, dungeon = 1062.6933864345, raid = 963.1373548440 }
  local L60_DESIGN = { leveling = 1177.6, dungeon = 1062.7, raid = 963.1 }
  for _, ck in ipairs({ "leveling", "dungeon", "raid" }) do
    local v = T.judge({ Strength = 15 }, { Stamina = 15 }, wspec("prot", ck, 60),
      { level = 60, threat = snap60 })
    check(type(v) == "table" and near(v.threatEq, L60_REF[ck], 0.01),
      string.format("M. §4.3 L60 reference TPS %s %.3f ±0.01 (got %s)",
        ck, L60_REF[ck], tostring(v and v.threatEq)))
    check(type(v) == "table" and math.abs(v.threatEq - L60_DESIGN[ck]) <= 0.05,
      string.format("M. §4.3 L60 reference TPS %s matches the design table %.1f (got %.6f)",
        ck, L60_DESIGN[ck], v and v.threatEq or -1))
  end

  -- Design §4.3: L48 top-48 fixture re-pinned for Batch A (T-03 + T-04):
  -- 922.8 / 832.9 / 755.1.
  local s49 = T.WARRIOR_SHEETS["45-49"]
  local s48 = {}
  for k, val in pairs(s49) do s48[k] = val end
  s48.top = 48
  s48.agiPerCrit = s49.agiPerCrit * 48 / 49
  s48.abilities = {}
  for _, a in ipairs(s49.abilities) do
    local b = {}
    for k, val in pairs(a) do b[k] = val end
    b.base = (a.base or 0) * 48 / 49
    b.flat = (a.flat or 0) * 48 / 49
    s48.abilities[#s48.abilities + 1] = b
  end
  T.WARRIOR_SHEETS["45-49"] = s48
  -- Jan 2, 2027 owner ruling: leveling re-pinned for declared 50% weapon+AP threat share
  -- (447.6229361280 / 447.6); dungeon and raid unchanged.
  local L48_FIXTURE = { leveling = 447.6229361280, dungeon = 832.8946429608, raid = 755.1000520123 }
  local L48_DESIGN = { leveling = 447.6, dungeon = 832.9, raid = 755.1 }
  for _, ck in ipairs({ "leveling", "dungeon", "raid" }) do
    local v = T.judge({ Strength = 15 }, { Stamina = 15 }, wspec("prot", ck, 48),
      { level = 48, threat = snap48 })
    check(type(v) == "table" and near(v.threatEq, L48_FIXTURE[ck], 0.01),
      string.format("M. §4.3 L48 top-48 fixture TPS %s %.3f ±0.01 (got %s)",
        ck, L48_FIXTURE[ck], tostring(v and v.threatEq)))
    check(type(v) == "table" and math.abs(v.threatEq - L48_DESIGN[ck]) <= 0.05,
      string.format("M. §4.3 L48 top-48 fixture TPS %s matches the design table %.1f (got %.6f)",
        ck, L48_DESIGN[ck], v and v.threatEq or -1))
  end
  T.WARRIOR_SHEETS["45-49"] = s49
  local restored = T.judge({ Strength = 15 }, { Stamina = 15 }, wspec("prot", "dungeon", 48),
    { level = 48, threat = snap48 })
  check(T.WARRIOR_SHEETS["45-49"] == s49 and type(restored) == "table"
    and near(restored.threatEq, 845.8377433994, 0.01),
    "M. the 45-49 sheet is restored and its reference TPS is the fixed rank-3 value")

  -- N. Batch 1 regressions (W-03, W-10 clamp, W-11 spec string)
  check(T.WARRIOR_TALENT_BY_BRACKET["60"].spec == "Prot 32 / Fury 15 / Arms 4",
    "N/W-11. L60 talent spec string updated to Prot 32 / Fury 15 / Arms 4")
  local scW = T.prepareScorer(wspec("prot", "dungeon", 60), { level = 60, threat = snap60 })
  check(type(scW) == "table", "N/W-03. warrior prepareScorer succeeds")
  if type(scW) == "table" then
    local mShield = scW.scoreDelta({})
    local mNoShield = scW.scoreDelta({ _weaponCfg = { mhDps = 50, mhSpeed = 2, ohIsShield = false } })
    check(mNoShield ~= nil and mNoShield < mShield * 0.85,
      "N/W-03. dropping shield (ohIsShield = false) removes Bastion and Defiance multipliers")
    -- W-10 clamp: huge negative Str/Block must not crash or yield negative bv
    local mNeg = scW.scoreDelta({ Strength = -500, Block = -500 })
    check(mNeg == nil or (mNeg == mNeg and mNeg >= 0),
      "N/W-10. negative dStr/dBV clamps block value cleanly >= 0")
    -- B3-04 pin: Bastion multiplies physical damage ONLY before + flat;
    -- flat-only sunder_armor (dmg == 0) is invariant to bastion rank.
    local tal60b = T.WARRIOR_SHEETS["60"].talentProfile
    local savedBast = tal60b.bastion
    tal60b.bastion = 0
    local jB0 = T.judge({ Strength = 15 }, {}, wspec("prot", "dungeon", 60), { level = 60, threat = snap60 })
    tal60b.bastion = 5
    local jB5 = T.judge({ Strength = 15 }, {}, wspec("prot", "dungeon", 60), { level = 60, threat = snap60 })
    tal60b.bastion = savedBast
    check(type(jB0) == "table" and type(jB5) == "table"
      and jB5.zeroTerms.white > jB0.zeroTerms.white
      and near(jB5.zeroTerms.white / jB0.zeroTerms.white, 1.10, 1e-9)
      and near(jB5.zeroTerms.sunder_armor, jB0.zeroTerms.sunder_armor, 1e-12),
      "N/B3-04. effBastion scales white dmg by 1.10x at 5/5 and leaves sunder_armor flat threat unchanged")

    -- B4-09: Expertise soft-cap halving past T.EXPERTISE_SOFT_CAP (6.5 pp).
    local s65 = { strength = snap60.strength, agility = snap60.agility, attackPower = snap60.attackPower,
      weaponDps = snap60.weaponDps, weaponSpeed = snap60.weaponSpeed, crit = snap60.crit,
      hit = snap60.hit, expertise = 6.5, blockValue = snap60.blockValue, level = 60 }
    local s85 = { strength = snap60.strength, agility = snap60.agility, attackPower = snap60.attackPower,
      weaponDps = snap60.weaponDps, weaponSpeed = snap60.weaponSpeed, crit = snap60.crit,
      hit = snap60.hit, expertise = 8.5, blockValue = snap60.blockValue, level = 60 }
    local s55 = { strength = snap60.strength, agility = snap60.agility, attackPower = snap60.attackPower,
      weaponDps = snap60.weaponDps, weaponSpeed = snap60.weaponSpeed, crit = snap60.crit,
      hit = snap60.hit, expertise = 5.5, blockValue = snap60.blockValue, level = 60 }
    local jBelow = T.judge({ Expertise = 1 }, {}, wspec("prot", "raid", 60), { level = 60, threat = s55 })
    local jAbove = T.judge({ Expertise = 2 }, {}, wspec("prot", "raid", 60), { level = 60, threat = s65 })
    local jMid   = T.judge({ Expertise = 1 }, {}, wspec("prot", "raid", 60), { level = 60, threat = s85 })
    check(type(jBelow) == "table" and type(jAbove) == "table" and type(jMid) == "table"
      and jAbove.margin > 0 and jAbove.margin < jBelow.margin * 0.75,
      "N/B4-09. Warrior +2 pp Expertise above 6.5 soft cap counts as ~1 pp effective")
  end
end

if failed == 0 then
  print(string.format("threat_warrior_sheet_spec: %d check(s), 0 failed", checks))
  print("threat_warrior_sheet_spec: ok")
else
  print(string.format("threat_warrior_sheet_spec: %d of %d check(s) failed", failed, checks))
  os.exit(1)
end
