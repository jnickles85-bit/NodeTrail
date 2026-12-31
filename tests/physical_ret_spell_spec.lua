-- physical_ret_spell_spec.lua — the Retribution spell channel on armour pairs
-- (Jeremy's Dec 24, 2026 defect card: "Def. needs a fix").
--
-- THE DEFECT. On Fixturechar (L51 Ret) Deep Woodlands Cloak (+37 Armor,
-- +6 Sta, +9 Int, +12 SP) strictly dominated the worn Engraved Cape of the
-- Sorcerer (+36 Armor, +5 Sta, +9 Int, +5 SP) and Touchstone printed
-- "Not an upgrade — about even (physical DPS +0.0% · band ±0.0%)", naming
-- Spell Damage unmeasured. Mechanism: SpellPower/SpellDamage were priced only
-- for a profile carrying spellK (enhancement), and the ret SoR/JoR terms lived
-- only inside the modeled-weapon branches, so on an armour pair any spell-power
-- delta was invisible.
--
-- THE FIX. Ret carries its own spell component (retSpell = true; SoR + JoR +
-- Holy Strike, FULL base + totals SP x measured coefficient) on EVERY branch
-- — armour pairs included — plus spPerInt = 0.60 (Champion of the Light 5/5,
-- baked max rank like enhancement's Mental Quickness, declared caveat). The
-- margin breakdown (Physical.judge `breakdown` / authority `marginBreakdown`)
-- exposes the spell term. BestSet's old "ret armour SpellPower is ignored"
-- fence is retired with it.
--
-- Other profiles must not move: section E pins arms / fury / enhancement /
-- combat / feral_cat / marksmanship against numbers captured on fa1c043.
--
-- Run from the repo root:  lua5.1 tests/physical_ret_spell_spec.lua

local here = (arg and arg[0] or "tests/physical_ret_spell_spec.lua")
  :match("^(.*)[/\\][^/\\]*$") or "."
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
  return type(a) == "number" and type(b) == "number"
    and math.abs(a - b) <= (eps or 1e-6)
end

_G.UnitLevel = function() return 51 end
assert(loadfile(TOUCH .. "Constants.lua"))()
assert(loadfile(TOUCH .. "Weights.lua"))()
assert(loadfile(TOUCH .. "ChestAdvisor/StatOrders.lua"))()
local V = assert(loadfile(TOUCH .. "ChestAdvisor/Verdict.lua"))()
_G.Verdict = V
_G.Arbitration = assert(loadfile(TOUCH .. "ChestAdvisor/Arbitration.lua"))()
local pkg = { Models = {} }
local P = assert(loadfile(root .. "/MightiePack/Modules/Models/Physical.lua"))("MightiePack", pkg)
pkg.Models.Physical = P
local PA = assert(loadfile(root .. "/MightiePack/Modules/Models/PhysicalAuthority.lua"))("MightiePack", pkg)

local UNMEAS = { unmeasured = true }
local function bt(j) return (type(j) == "table" and type(j.breakdown) == "table" and j.breakdown.terms) or {} end

local function retSpec(level, ctx)
  return { class = "PALADIN", weightsKey = "ret", context = ctx or "dungeon",
    level = level or 60, role = "melee", clientRole = "DAMAGER" }
end
local function totals(level, ap, wdps, speed, crit, hit, sp, noSpeed)
  local phys = { attackPower = ap, weaponDps = wdps, crit = crit, hit = hit,
    expertise = 0, haste = 0, level = level, spellPower = sp }
  if not noSpeed then phys.weaponSpeed = speed end
  return { level = level, physical = phys }
end

-- ── A. Constants and profile shape ──────────────────────────────────────────
do
  local prof = P.SPEC_PROFILES.PALADIN.ret
  check(prof.spPerInt == 0.60, "A1. ret spPerInt = 0.60 (Champion of the Light 5/5)")
  check(prof.retSpell == true, "A2. ret carries retSpell = true")
  check(prof.apPerInt == nil and prof.spellK == nil,
    "A3. ret carries no apPerInt and no ench-style spellK")
  check(P.RET_HS_SP_COEF == 0.19 and P.RET_HS_SP_LOW == 0.19 and P.RET_HS_SP_HIGH == 0.23,
    "A4. Holy Strike Holy k = 0.19, honest range 0.19-0.23")
  check(near(P.RET_HS_RATE, 1 / 12, 1e-12), "A5. Holy Strike cadence sketch = 1/12 per s (declared)")
  check(P.RET_HS_BASE60 == 93, "A6. Holy Strike declared rank base 93 at L60")
  check(P.RET_COTL_SP_PER_INT == 0.60, "A7. Champion of the Light 5/5 = 0.60")
  check(P.RET_ARMOR_SWING_SPEED == 3.3, "A8. armour swing-speed fallback 3.3 s (declared)")
  local hsFn = type(P.holyStrikeBase) == "function" and P.holyStrikeBase or function() return nil end
  check(hsFn(5) == 0 and near(hsFn(6), 9.3, 1e-9) and hsFn(60) == 93,
    "A9. Holy Strike base unlocks at L6 (declared base60 x level/60)")
  check(P.jorBase(9) == 0 and near(P.jorBase(10), 28.0, 1e-9),
    "A10. Judgement of Righteousness still unlocks at L10")

  -- Other profiles carry none of it.
  local enh = P.SPEC_PROFILES.SHAMAN.enhancement
  check(enh.spellK == 0.10 and enh.spPerInt == 0.30 and enh.retSpell == nil,
    "A11. enhancement profile untouched (spellK 0.10, spPerInt 0.30)")
  for _, c in ipairs({
    { "WARRIOR", "arms" }, { "WARRIOR", "fury" }, { "DRUID", "feral_cat" },
    { "ROGUE", "combat" }, { "HUNTER", "beast_mastery" }, { "HUNTER", "marksmanship" },
  }) do
    local p = P.SPEC_PROFILES[c[1]][c[2]]
    check(p.retSpell == nil and p.spPerInt == nil,
      "A12. " .. c[2] .. " carries no retSpell / spPerInt")
  end
end

-- ── B. The Dec 24 cloak pair (the owner's defect) ──────────────────────────
-- Deep Woodlands Cloak vs Engraved Cape of the Sorcerer on L51 Ret, at a
-- declared L51 baseline (AP 400, weaponDps 36, 3.4 s, 12% crit, 3% hit, 40 SP).
local CLOAK_CAND = { Armor = 37, Stamina = 6, Intellect = 9, SpellPower = 12 }
local CLOAK_EQ   = { Armor = 36, Stamina = 5, Intellect = 9, SpellPower = 5 }
local T51 = totals(51, 400, 36, 3.4, 12, 3, 40)
do
  local tok, clause, det = PA.decide(CLOAK_CAND, CLOAK_EQ, retSpec(51, "dungeon"), T51, "Back")
  check(tok == "UPGRADE", "B1. cloak pair judges UPGRADE (got " .. tostring(tok) .. ": " .. tostring(clause) .. ")")
  check(clause == "physical DPS +0.6% (Stamina, Armor not measured for physical DPS)",
    "B2. cloak clause: +0.6%, tail no longer names Intellect or Spell Damage (got " .. tostring(clause) .. ")")
  local a = type(det) == "table" and det.physicalAuthority or nil
  check(type(a) == "table" and near(a.margin, 0.005815373, 1e-6) and near(a.band, 0.001417306, 1e-6),
    "B3. cloak margin +0.582%, band 0.142% (got " .. tostring(a and a.margin) .. "/" .. tostring(a and a.band) .. ")")
  check(type(a) == "table" and a.ignored ~= nil and #a.ignored == 2
      and a.ignored[1] == "Stamina" and a.ignored[2] == "Armor",
    "B4. ignored tail is Stamina, Armor only")
  local mb = type(a) == "table" and a.marginBreakdown or nil
  local t = type(mb) == "table" and mb.terms or {}
  check(type(mb) == "table", "B5. the authority detail carries marginBreakdown")
  check(near(t.spell, a and a.margin, 1e-9) and near(t.melee or 1, 0, 1e-12),
    "B6. breakdown: the spell term IS the margin, melee moves nothing (spell="
      .. tostring(t.spell) .. ", melee=" .. tostring(t.melee) .. ")")
  check(near(t.seal, 0.001937581, 1e-6) and near(t.judgement, 0.002816149, 1e-6)
      and near(t.holystrike, 0.001061643, 1e-6),
    "B7. breakdown parts: seal +0.194%, judgement +0.282%, holy strike +0.106% (got "
      .. tostring(t.seal) .. "/" .. tostring(t.judgement) .. "/" .. tostring(t.holystrike) .. ")")
  check(near((t.seal or 0) + (t.judgement or 0) + (t.holystrike or 0), t.spell or 0, 1e-9),
    "B8. spell term = seal + judgement + holystrike")

  -- Reverse swap is a decisive loss, same size.
  local rtok, rclause = PA.decide(CLOAK_EQ, CLOAK_CAND, retSpec(51, "dungeon"), T51, "Back")
  check(rtok == "NOT_UPGRADE" and near(tonumber(rclause:match("physical DPS ([%+%-%d%.]+)%%")), -0.6, 1e-9),
    "B9. reverse pair judges NOT_UPGRADE -0.6% (got " .. tostring(rtok) .. " " .. tostring(rclause) .. ")")

  -- Same answer with the SpellDamage word (tooltips map either way).
  local tok2, clause2 = PA.decide(
    { Armor = 37, Stamina = 6, Intellect = 9, SpellDamage = 12 },
    { Armor = 36, Stamina = 5, Intellect = 9, SpellDamage = 5 },
    retSpec(51, "dungeon"), T51, "Back")
  check(tok2 == "UPGRADE" and clause2 == clause,
    "B10. SpellDamage word pair gives the same verdict and clause (got " .. tostring(clause2) .. ")")

  -- Word classes on the armour path.
  local prof = P.profileFor(retSpec(51))
  for _, w in ipairs({ "SpellPower", "SpellDamage", "Intellect" }) do
    check(P.wordClass(w, prof, UNMEAS) == "priced", "B11. " .. w .. " is priced for ret on armour")
    check(P.wordClass(w, prof) == "priced", "B12. " .. w .. " is priced for ret on the 4-arg path too")
  end
  check(P.wordClass("Healing", prof, UNMEAS) == "unmeasured",
    "B13. Healing stays unmeasured for ret")
end

-- ── C. Intellect through Champion of the Light ─────────────────────────────
local T60 = totals(60, 700, 50, 3.3, 15, 4, 60)
do
  local s = retSpec(60, "dungeon")
  local jSP = P.judge({ SpellPower = 10 }, {}, s, T60, UNMEAS)
  local jInt = P.judge({ Intellect = 10 }, {}, s, T60, UNMEAS)
  check(type(jSP) == "table" and type(jInt) == "table", "C1. SP and Int pairs judge")
  check(near(jSP.margin, 0.005632521, 1e-6), "C2. +10 SP margin +0.563% (got " .. tostring(jSP.margin) .. ")")
  -- C3: +10 Int = 0.60 x +10 SP (CotL) + Int->spell crit (10 / 59.9 * 0.50 on spell channel).
  check(near(jInt.margin, 0.003609008, 1e-6) and jInt.margin > 0.6 * jSP.margin,
    "C3. +10 Int is 0.60 x +10 SP + Int->spell crit (got " .. tostring(jInt.margin) .. ")")
  check(jInt.bandSource == "Champion of the Light 5/5 -> 0/5",
    "C4. Int moves carry the 0/5 talent leg in the band (got " .. tostring(jInt.bandSource) .. ")")
  check(jSP.bandSource == "Ret spell SP coefficient -25%",
    "C5. pure SP moves do NOT carry the CotL leg (got " .. tostring(jSP.bandSource) .. ")")
  local t = jSP.breakdown and jSP.breakdown.terms or {}
  check(near(t.spell, jSP.margin, 1e-9) and near(t.melee or 1, 0, 1e-12),
    "C6. +10 SP breakdown is all spell term")
  check(near(bt(jSP).seal, 0.001914200, 1e-6)
      and near(bt(jSP).judgement, 0.002700337, 1e-6)
      and near(bt(jSP).holystrike, 0.001017984, 1e-6),
    "C7. +10 SP parts: seal 0.191%, judgement 0.270%, holy strike 0.102%")
  -- Unlock gates: below 10 no judgement, below 6 no Holy Strike (HS unlocks L6).
  local j9 = P.judge({ SpellPower = 10 }, {}, retSpec(9), totals(9, 200, 18, 3.0, 8, 2, 10), UNMEAS)
  check(type(j9) == "table" and near((bt(j9).judgement or 1), 0, 1e-12)
      and (bt(j9).holystrike or 0) > 0,
    "C8. at L9 the judgement part is zero and the holy-strike part is live")
  local j5 = P.judge({ SpellPower = 10 }, {}, retSpec(5), totals(5, 100, 12, 3.0, 6, 1, 10), UNMEAS)
  check(type(j5) == "table" and near((bt(j5).judgement or 1), 0, 1e-12)
      and near((bt(j5).holystrike or 1), 0, 1e-12)
      and (bt(j5).seal or 0) > 0,
    "C8b. at L5 only the Seal of Righteousness part is live")
  local j12 = P.judge({ SpellPower = 10 }, {}, retSpec(12), totals(12, 200, 18, 3.0, 8, 2, 10), UNMEAS)
  check(type(j12) == "table" and (bt(j12).judgement or 0) > 0
      and (bt(j12).holystrike or 0) > 0,
    "C9. from L12 both the judgement and the holy-strike parts are live")
end

-- ── D. The weapon path still prices spell power (seal terms) ───────────────
do
  local s = retSpec(60, "dungeon")
  local prof = P.profileFor(s)
  local WEAP = { unmeasured = true, modeledWeapon = true, is2H = true }
  check(P.wordClass("SpellPower", prof, WEAP) == "priced",
    "D1. SpellPower stays priced on modeled Ret weapons")
  check(P.wordClass("HolyPower", prof, WEAP) == "priced",
    "D2. HolyPower stays priced on modeled Ret weapons")
  check(P.wordClass("HolyPower", prof, UNMEAS) == "priced",
    "D3. HolyPower is priced on Ret armour (P-04)")
  local jw = P.judge({ WeaponDps = 50, WeaponSpeed = 3.3, SpellPower = 40 },
    { WeaponDps = 50, WeaponSpeed = 3.3, SpellPower = 0 }, s, T60, WEAP)
  check(type(jw) == "table" and jw.margin > 0.015 and jw.state == "UPGRADE",
    "D4. +40 SP 2H weapon swap is a decisive UPGRADE (got " .. tostring(jw and jw.margin) .. ")")
  local t = jw and jw.breakdown and jw.breakdown.terms or {}
  check(near(t.spell, jw and jw.margin, 1e-9) and near(t.melee or 1, 0, 1e-12),
    "D5. weapon +SP breakdown is the spell term too (no double count)")
end

-- ── E. Other profiles are byte-identical (captured on fa1c043) ──────────────
-- (state, margin, band, bandSource, ignored) for 5 pairs x 6 profiles; every
-- value was measured on the unfixed tree and must not move.
-- Re-pinned Batch 3 PR 5a: profile-relative critMultDelta=0.15 ("crit multiplier low"),
-- Warrior critMult=2.20 (Impale 2/2), and Enhancement split hybrid spell channel.
local OTHER = {
  { "arms",   "WARRIOR", "arms",           totals(60, 900, 60, 3.3, 20, 6, 0),
    { Str10 = { "UPGRADE", 0.011494253, 0.001237843, "AP share -20%", "" },
      Crit14 = { "SIDEGRADE", 0.009677419, 0.000999733, "crit multiplier low", "" },
      SP10 = { "SIDEGRADE", 0, 0, nil, "SpellPower" },
      Int10 = { "SIDEGRADE", 0, 0, nil, "Intellect" },
      Str5_SP5 = { "SIDEGRADE", 0.005747126, 0.000618921, "AP share -20%", "SpellPower" } } },
  { "fury",   "WARRIOR", "fury",           totals(60, 900, 55, 2.4, 20, 6, 0),
    { Str10 = { "UPGRADE", 0.011976048, 0.001237793, "AP share -20%", "" },
      Crit14 = { "SIDEGRADE", 0.009677419, 0.000999733, "crit multiplier low", "" },
      SP10 = { "SIDEGRADE", 0, 0, nil, "SpellPower" },
      Int10 = { "SIDEGRADE", 0, 0, nil, "Intellect" },
      Str5_SP5 = { "SIDEGRADE", 0.005988024, 0.000618896, "AP share -20%", "SpellPower" } } },
  { "enhancement", "SHAMAN", "enhancement", totals(60, 800, 40, 2.4, 20, 6, 100),
    { Str10 = { "SIDEGRADE", 0.009520451, 0.001276177, "AP share -20%", "" },
      Crit14 = { "SIDEGRADE", 0.007157969, 0.000704795, "crit multiplier low", "" },
      SP10 = { "SIDEGRADE", 0.005876822, 0.001119448, "enhancement spell K -20%", "" },
      Int10 = { "SIDEGRADE", 0.006822573, 0.000468063, "AP share -20%", "" },
      Str5_SP5 = { "SIDEGRADE", 0.007698637, 0.000503109, "enhancement spell K -20%", "" } } },
  { "combat", "ROGUE", "combat",           totals(60, 800, 45, 1.8, 25, 8, 0),
    { Str10 = { "SIDEGRADE", 0.006993007, 0.000693794, "AP share -20%", "" },
      Crit14 = { "SIDEGRADE", 0.0083172039033757, 0.00079811712689069, "crit multiplier low", "" },
      SP10 = { "SIDEGRADE", 0, 0, nil, "SpellPower" },
      Int10 = { "SIDEGRADE", 0, 0, nil, "Intellect" },
      Str5_SP5 = { "SIDEGRADE", 0.003496503, 0.000346897, "AP share -20%", "SpellPower" } } },
  { "feral_cat", "DRUID", "feral_cat",     totals(60, 900, 55, 2.5, 25, 5, 0),
    { Str10 = { "UPGRADE", 0.011976048, 0.001237793, "AP share -20%", "" },
      Crit14 = { "SIDEGRADE", 0.008, 0.000989691, "crit multiplier low", "" },
      SP10 = { "SIDEGRADE", 0, 0, nil, "SpellPower" },
      Int10 = { "SIDEGRADE", 0, 0, nil, "Intellect" },
      Str5_SP5 = { "SIDEGRADE", 0.005988024, 0.000618896, "AP share -20%", "SpellPower" } } },
  { "marksmanship", "HUNTER", "marksmanship", totals(60, 1000, 50, 2.8, 20, 6, 0),
    { Str10 = { "SIDEGRADE", 0, 0, nil, "" },
      Crit14 = { "UPGRADE", 0.01031746031746, 0.00096786682152531, "crit multiplier low", "" },
      SP10 = { "SIDEGRADE", 0, 0, nil, "SpellPower" },
      Int10 = { "SIDEGRADE", 0.005882353, 0.000549020, "AP share -20%", "" },
      Str5_SP5 = { "SIDEGRADE", 0, 0, nil, "SpellPower" } } },
}
local PAIRS = {
  { "Str10", { Strength = 10 } },
  { "Crit14", { Crit = 14 } },
  { "SP10", { SpellPower = 10 } },
  { "Int10", { Intellect = 10 } },
  { "Str5_SP5", { Strength = 5, SpellPower = 5 } },
}
for _, o in ipairs(OTHER) do
  local s = { class = o[2], weightsKey = o[3], context = "dungeon", level = 60,
    role = "melee", clientRole = "DAMAGER" }
  for _, pl in ipairs(PAIRS) do
    local want = o[5][pl[1]]
    local j = P.judge(pl[2], {}, s, o[4], UNMEAS)
    if type(j) ~= "table" then
      check(false, "E. " .. o[1] .. " " .. pl[1] .. " refused on the fixed tree")
    else
      local ign = table.concat(j.ignored or {}, ",")
      check(j.state == want[1] and near(j.margin, want[2], 1e-9) and near(j.band, want[3], 1e-9)
          and j.bandSource == want[4] and ign == want[5],
        "E. " .. o[1] .. " " .. pl[1] .. " unchanged (got " .. tostring(j.state) .. " " .. tostring(j.margin)
          .. " " .. tostring(j.band) .. " " .. tostring(j.bandSource) .. " [" .. ign .. "])")
    end
  end
end

-- ── F. Driving term labels (N-07) ───────────────────────────────────────────
do
  -- 1. L51 Deep Woodlands Cloak pair: spell power drives the upgrade.
  local jc = P.judge(CLOAK_CAND, CLOAK_EQ, retSpec(51, "dungeon"), T51, UNMEAS)
  check(type(jc) == "table" and jc.driving == "spell power",
    "F1a. cloak pair driving is 'spell power' (got " .. tostring(jc and jc.driving) .. ")")
  check(type(jc) == "table" and type(jc.reason) == "string"
      and jc.reason:find("driven by attack power", 1, true) == nil,
    "F1b. cloak pair reason does not misstate 'driven by attack power' (got " .. tostring(jc and jc.reason) .. ")")

  -- Decisive Ret SpellPower pair (+20 SP > 1% judge floor) carries 'driven by spell power' in reason.
  local jr20 = P.judge({ SpellPower = 20 }, {}, retSpec(51, "dungeon"), T51, UNMEAS)
  check(type(jr20) == "table" and jr20.driving == "spell power",
    "F1c. Ret L51 +20 SpellPower driving is 'spell power' (got " .. tostring(jr20 and jr20.driving) .. ")")
  check(type(jr20) == "table" and type(jr20.reason) == "string"
      and jr20.reason:find("driven by spell power", 1, true) ~= nil
      and jr20.reason:find("driven by attack power", 1, true) == nil,
    "F1d. Ret L51 +20 SpellPower reason names 'driven by spell power', not attack power (got " .. tostring(jr20 and jr20.reason) .. ")")

  local _, _, det = PA.decide(CLOAK_CAND, CLOAK_EQ, retSpec(51, "dungeon"), T51, "Back")
  local pa = type(det) == "table" and det.physicalAuthority or nil
  check(type(pa) == "table" and pa.driving == "spell power",
    "F1e. PA.decide cloak pair det.physicalAuthority.driving == 'spell power' (got " .. tostring(pa and pa.driving) .. ")")

  -- 2. Pure Enhancement SpellPower move.
  local enhSpec = { class = "SHAMAN", weightsKey = "enhancement", context = "dungeon",
    level = 60, role = "melee", clientRole = "DAMAGER" }
  local enhTotals = totals(60, 800, 40, 2.4, 20, 6, 100)
  local je = P.judge({ SpellPower = 20 }, {}, enhSpec, enhTotals, UNMEAS)
  check(type(je) == "table" and je.driving == "spell power",
    "F2a. Enhancement +20 SpellPower driving == 'spell power' (got " .. tostring(je and je.driving) .. ")")
  check(type(je) == "table" and type(je.reason) == "string"
      and je.reason:find("driven by spell power", 1, true) ~= nil
      and je.reason:find("driven by attack power", 1, true) == nil,
    "F2b. Enhancement +20 SpellPower reason names 'driven by spell power' (got " .. tostring(je and je.reason) .. ")")

  -- 3. Pure Attack Power / Strength pair on Ret L60 and Arms L60.
  local jr = P.judge({ Strength = 10 }, {}, retSpec(60, "dungeon"), T60, UNMEAS)
  check(type(jr) == "table" and jr.driving == "attack power",
    "F3a. Ret L60 +10 Strength driving == 'attack power' (got " .. tostring(jr and jr.driving) .. ")")
  check(type(jr) == "table" and type(jr.reason) == "string"
      and jr.reason:find("driven by attack power", 1, true) ~= nil,
    "F3b. Ret L60 +10 Strength reason contains 'driven by attack power' (got " .. tostring(jr and jr.reason) .. ")")

  local armsSpec = { class = "WARRIOR", weightsKey = "arms", context = "dungeon",
    level = 60, role = "melee", clientRole = "DAMAGER" }
  local armsTotals = totals(60, 900, 60, 3.3, 20, 6, 0)
  local ja = P.judge({ Strength = 10 }, {}, armsSpec, armsTotals, UNMEAS)
  check(type(ja) == "table" and ja.driving == "attack power",
    "F3c. Arms L60 +10 Strength driving == 'attack power' (got " .. tostring(ja and ja.driving) .. ")")
  check(type(ja) == "table" and type(ja.reason) == "string"
      and ja.reason:find("driven by attack power", 1, true) ~= nil,
    "F3d. Arms L60 +10 Strength reason contains 'driven by attack power' (got " .. tostring(ja and ja.reason) .. ")")

  -- 4. TooltipPhrasing maps "spell power" -> "the spell power it adds".
  local TP = assert(loadfile(root .. "/MightiePack/Modules/Models/TooltipPhrasing.lua"))("MightiePack", pkg)
  check(type(TP) == "table" and TP.DrivingPhrase("spell power") == "the spell power it adds",
    "F4. TooltipPhrasing.DrivingPhrase('spell power') == 'the spell power it adds' (got "
      .. tostring(type(TP) == "table" and TP.DrivingPhrase("spell power")) .. ")")

  -- G. F-03: Ret dIntRaw ~= 0 with net dSpellEff == 0 and spellPower == 0 still emits CoTL perturbation
  -- (use negative dIntRaw so dropping CoTL raises spEff from 0 to +6 rather than clamping at 0)
  local tZeroSP = totals(60, 900, 60, 3.3, 20, 6, 0)
  local jCotl = P.judge({ SpellPower = 6 }, { Intellect = 10 }, retSpec(60, "dungeon"), tZeroSP, UNMEAS)
  check(type(jCotl) == "table" and jCotl.band > 0 and jCotl.bandSource == "Champion of the Light 5/5 -> 0/5",
    "G/F-03. CoTL perturbation fires when dIntRaw ~= 0 even if dSpellEff == 0 and spellPower == 0 (got "
      .. tostring(jCotl and jCotl.bandSource) .. ")")

  -- H. P-04: HolyPower on Ret armor is priced and actually moves margin
  local jHP = P.judge({ HolyPower = 40 }, {}, retSpec(60, "dungeon"), T60, UNMEAS)
  check(type(jHP) == "table" and jHP.margin > 0.01 and jHP.state == "UPGRADE"
      and #(jHP.ignored or {}) == 0,
    "H/P-04. +40 HolyPower on Ret armour prices positively with empty ignored list (got "
      .. tostring(jHP and jHP.margin) .. ")")
end

io.stdout:write(string.format("physical_ret_spell_spec: %d checks, %d failed\n", checks, failed))
os.exit(failed == 0 and 0 or 1)
