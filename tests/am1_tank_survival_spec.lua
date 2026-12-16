-- am1_tank_survival_spec.lua — AM1 survival zero table + Seal of Fury absorb
-- (card t_ddd41415; design 2026-12-15-am1-survival-zero-table-and-sof-absorb.md;
--  spec 2026-12-15-verdict-core-spec-APPROVED.md §12.2).
--
-- Pins:
--   A. CLASSIFICATION — the 54-word parser vocabulary (Verdict KNOWN plus the
--      28 WEIGHT_KEYS words — A7(c), card t_448207fc, added BARM and BLC to
--      the 26) has a class for every word on the 3 PALADIN shield
--      profiles under { am1 = true }: PRICED 14 / DECLARED ZERO 21 / REFUSED 19;
--      no word falls through. WARRIOR and DRUID classify exactly as shipped
--      under both modes (no zero columns built for them, spec §12.2).
--   B. BOUNDARY — the 4 spell-power words are declared zero below level 10 and
--      priced from level 10.
--   C. NO SILENT ZERO — Intellect still returns moves_unpriced with the exact
--      existing reason text naming the word, under { am1 = true }.
--   D. ZERO IS NOT FALLBACK — { AttackPower = 5 } vs {} under { am1 = true }
--      returns a table, margin 0, state SIDEGRADE, decisive false, no refusal.
--   E. SP PRICE — Prot paladin L49 +1 SpellPower vs nothing is positive in all
--      three contexts in the loose order design §3.5 gives (leveling ~0.055%,
--      dungeon ~0.018%, raid ~0.005%); a level-9 paladin yields 0; Warrior and
--      Bear refuse the SpellPower pair as moves_unpriced.
--   F. ANCHOR — V(100,105) = 29 exactly at q = 1/3; V(92,97) = 27.67 at q = 1/3
--      and 28.00 at q = 0, both inside the tooltip's 0.5; V at SP 100 is NOT
--      41.5 (the literal 29 + 0.125 * SP is not used).
--   G. PERTURBATION — perturbing only the SoF constants moves the SP margin in
--      the expected direction; a zero-word pair stays non-refused under every
--      perturbation.
--   H. SHIPPED PATH + SHADOW — with `mode` omitted T.judge is today's model:
--      SpellPower and AttackPower pairs still refuse moves_unpriced, S0's ten
--      45-49 weights and the L48 pure-tank margins (Mantle +0.0938%, Cape
--      -0.7244% dungeon) are unchanged, VerdictShadow.coreVerdict prices an
--      SP-only pair and still falls back on the real L48 tooltip pairs (both
--      move Intellect, which remains refused — design §2.4).
--   I. READTOTALS — the snapshot gains optional spellPower / bonusHealing
--      reads; a secret value leaves the field nil without refusing the snapshot.
--
-- Run from the repo root:  lua5.1 tests/am1_tank_survival_spec.lua

local here = (arg and arg[0] or "tests/am1_tank_survival_spec.lua"):match("^(.*)[/\\][^/\\]*$") or "."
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

_G.UnitLevel = function() return 60 end
assert(loadfile(TOUCH .. "Constants.lua"))()
assert(loadfile(TOUCH .. "Weights.lua"))()
assert(loadfile(TOUCH .. "ChestAdvisor/StatOrders.lua"))()
local V = assert(loadfile(TOUCH .. "ChestAdvisor/Verdict.lua"))()
_G.Verdict = V

local pkg = { Models = {} }
local T = assert(loadfile(root .. "/MightiePack/Modules/Models/Tank.lua"))("MightiePack", pkg)
check(type(T) == "table" and pkg.Models.Tank == T, "setup: Tank model loads")
local S = assert(loadfile(root .. "/MightiePack/Modules/Models/VerdictShadow.lua"))("MightiePack", pkg)
check(type(S) == "table" and type(S.coreVerdict) == "function", "setup: VerdictShadow loads")

local AM1 = { am1 = true }

-- ── The S0 reference sheet (S0 note §2 / §9) ───────────────────────────────
local function refTotals(lv)
  local rr = lv / 47
  return {
    level = lv, hpPerStamina = 15,
    tank = {
      hpMax = 15 * 190 * rr, armor = 3100 * rr, defense = 5 * lv,
      dodge = (75 * rr) / (20 * lv / 60), parry = 5.0, blockChance = 5.0,
      blockValue = 0.9 * lv, hpPerStamina = 15, level = lv,
    },
  }
end
local function specFor(class, key, lv, ctx)
  return { class = class, weightsKey = key, level = lv, context = ctx or "dungeon" }
end

-- ── A. The 54-word vocabulary and the AM1 classes ──────────────────────────
-- Read the parser's KNOWN table straight out of Verdict.lua (it is a file-local
-- there, not exported) and union it with the public WEIGHT_KEYS words.
local function readKnownWords()
  local f = assert(io.open(TOUCH .. "ChestAdvisor/Verdict.lua", "r"))
  local src = f:read("*a")
  f:close()
  local block = src:match("local KNOWN = {(.-)\n}")
  assert(type(block) == "string", "Verdict.KNOWN table not found")
  local out = {}
  for w in block:gmatch('%["([%w]+)"%]%s*=%s*true') do
    if not out[w] then out[w] = true end
  end
  return out
end
local KEY_WORD = {
  STR = "Strength", AGI = "Agility", STA = "Stamina", INT = "Intellect",
  SPI = "Spirit", ARMOR = "Armor", BARM = "BonusArmor", BLOCK = "Block",
  BLC = "BlockChance", HIT = "Hit", CRIT = "Crit",
  AP = "AttackPower", RAP = "RangedAttackPower", MP5 = "MP5", HP5 = "HP5",
  DEF = "Defense", DODGE = "Dodge", PARRY = "Parry", WDN = "WeaponDps",
  FAP = "FeralAttackPower", HEAL = "Healing", SPHOLY = "HolyPower",
  SPFIRE = "FirePower", SPFROST = "FrostPower", SPSHADOW = "ShadowPower",
  SPNATURE = "NaturePower", SPARCANE = "ArcanePower", SPOW = "SpellPower",
}
local vocabSet = readKnownWords()
for _, k in ipairs(V.WEIGHT_KEYS) do
  local w = KEY_WORD[k]
  check(w ~= nil, "A. WEIGHT_KEYS key " .. tostring(k) .. " maps to a word")
  if w then vocabSet[w] = true end
end
local vocab = {}
for w in pairs(vocabSet) do vocab[#vocab + 1] = w end
table.sort(vocab)
check(#vocab == 54, "A. the parser vocabulary is 54 words (got " .. #vocab .. ")")

local BASE_PRICED = {
  "Stamina", "Armor", "BonusArmor", "Defense", "Dodge", "Parry", "Block",
  "BlockChance", "Agility", "Strength",
}
local SOF_PRICED = { "SpellPower", "HolyPower", "SpellDamage", "Healing" }
local ZERO_WORDS = {
  "AttackPower", "RangedAttackPower", "FeralAttackPower",
  "FirePower", "FrostPower", "ShadowPower", "NaturePower", "ArcanePower",
  "WandDps",
  "Herbalism", "Mining", "Skinning", "Fishing", "Cooking", "FirstAid",
  "Enchanting", "Alchemy", "Blacksmithing", "Leatherworking", "Tailoring",
  "Engineering",
}
local REFUSED_WORDS = {
  "Intellect", "Spirit", "Hit", "Crit", "MP5", "HP5", "WeaponDps", "Haste",
  "Expertise", "ExpertiseRating", "SpellPenetration", "WeaponSkill",
  "WeaponSpeed",
  "HolyResistance", "FireResistance", "NatureResistance", "FrostResistance",
  "ShadowResistance", "ArcaneResistance",
}
local classOf = {}
local function tag(words, cls)
  for _, w in ipairs(words) do
    check(classOf[w] == nil, "A. word listed twice: " .. w)
    classOf[w] = cls
  end
end
tag(BASE_PRICED, "priced")
tag(SOF_PRICED, "priced")
tag(ZERO_WORDS, "zero")
tag(REFUSED_WORDS, "refused")
check(#BASE_PRICED == 10 and #SOF_PRICED == 4 and #ZERO_WORDS == 21 and #REFUSED_WORDS == 19,
  "A. class counts 10 + 4 / 21 / 19")
check(10 + 4 + 21 + 19 == 54, "A. the classes add up to 54")
for _, w in ipairs(vocab) do
  check(classOf[w] ~= nil, "A. vocabulary word listed in a class: " .. w)
end

local PAL_PROFILES = { "prot", "prot_defensive", "prot_offensive" }
local WAR_PROFILES = { "prot", "prot_defensive", "prot_offensive" }
local BEAR_PROFILES = { "feral_bear", "feral_bear_offensive" }
local PAL_BASE = {}
for _, w in ipairs(BASE_PRICED) do PAL_BASE[w] = true end
for _, w in ipairs(SOF_PRICED) do PAL_BASE[w] = true end
local WAR_PRICED = {}
for _, w in ipairs(BASE_PRICED) do WAR_PRICED[w] = true end
local BEAR_PRICED = {}
for _, w in ipairs({ "Stamina", "Armor", "BonusArmor", "Defense", "Dodge", "Agility" }) do
  BEAR_PRICED[w] = true
end

local tot49 = refTotals(49)
for _, key in ipairs(PAL_PROFILES) do
  local spec = specFor("PALADIN", key, 49, "dungeon")
  for _, w in ipairs(vocab) do
    local want = classOf[w]
    local got = T.wordClass(w, spec, 49, AM1)
    if want == "refused" then
      check(got == nil, "A. PALADIN." .. key .. " under am1 refuses " .. w .. " (got " .. tostring(got) .. ")")
    else
      check(got == want, "A. PALADIN." .. key .. " under am1 classifies " .. w .. " as " .. want
        .. " (got " .. tostring(got) .. ")")
    end
    -- Shipped mode (mode omitted): only the base priced set is priced.
    local shippedGot = T.wordClass(w, spec, 49, nil)
    local isBasePriced = false
    for _, bw in ipairs(BASE_PRICED) do if bw == w then isBasePriced = true break end end
    if isBasePriced then
      check(shippedGot == "priced", "A. PALADIN." .. key .. " shipped mode still prices " .. w)
    else
      check(shippedGot == nil, "A. PALADIN." .. key .. " shipped mode refuses " .. w
        .. " (got " .. tostring(shippedGot) .. ")")
    end
    -- And the judge agrees: priced -> a table; zero -> margin 0; refused -> refusal.
    local r, why, cause = T.judge({ [w] = 5 }, {}, spec, tot49, AM1)
    if want == "refused" then
      check(r == nil and cause == "moves_unpriced"
        and type(why) == "string" and why:find(w, 1, true) ~= nil,
        "A. judge (" .. key .. ") refuses " .. w .. " as moves_unpriced naming it (got "
          .. tostring(r) .. " / " .. tostring(cause) .. " / " .. tostring(why) .. ")")
    elseif want == "zero" then
      check(type(r) == "table" and r.margin == 0 and r.state == "SIDEGRADE" and r.decisive == false,
        "A. judge (" .. key .. ") zero word " .. w .. " is not a fallback and carries margin 0 (got "
          .. tostring(r and r.margin) .. " / " .. tostring(r and r.state) .. ")")
    else
      check(type(r) == "table" and type(r.margin) == "number" and r.margin ~= 0,
        "A. judge (" .. key .. ") priced word " .. w .. " enters the margin (got "
          .. tostring(r and r.margin) .. " / " .. tostring(cause) .. ")")
    end
  end
end
-- WARRIOR / DRUID: exactly today's answers under both modes — no zero columns.
for _, key in ipairs(WAR_PROFILES) do
  local spec = specFor("WARRIOR", key, 49, "dungeon")
  for _, w in ipairs(vocab) do
    local want = WAR_PRICED[w] and "priced" or nil
    check(T.wordClass(w, spec, 49, AM1) == want,
      "A. WARRIOR." .. key .. " under am1: " .. w .. " stays " .. tostring(want))
    check(T.wordClass(w, spec, 49, nil) == want,
      "A. WARRIOR." .. key .. " shipped mode: " .. w .. " stays " .. tostring(want))
  end
  for _, w in ipairs({ "SpellPower", "Healing", "HolyPower", "SpellDamage",
    "AttackPower", "Intellect", "Herbalism" }) do
    local r, _, cause = T.judge({ [w] = 5 }, {}, spec, tot49, AM1)
    check(r == nil and cause == "moves_unpriced",
      "A. WARRIOR." .. key .. " refuses " .. w .. " under am1 (got " .. tostring(cause) .. ")")
    local r2, _, cause2 = T.judge({ [w] = 5 }, {}, spec, tot49)
    check(r2 == nil and cause2 == "moves_unpriced",
      "A. WARRIOR." .. key .. " refuses " .. w .. " shipped mode (got " .. tostring(cause2) .. ")")
  end
end
for _, key in ipairs(BEAR_PROFILES) do
  local spec = specFor("DRUID", key, 49, "dungeon")
  for _, w in ipairs(vocab) do
    local want = BEAR_PRICED[w] and "priced" or nil
    check(T.wordClass(w, spec, 49, AM1) == want,
      "A. DRUID." .. key .. " under am1: " .. w .. " stays " .. tostring(want))
    check(T.wordClass(w, spec, 49, nil) == want,
      "A. DRUID." .. key .. " shipped mode: " .. w .. " stays " .. tostring(want))
  end
  for _, w in ipairs({ "SpellPower", "Healing", "AttackPower", "Strength", "Parry", "Block", "Intellect" }) do
    local r, _, cause = T.judge({ [w] = 5 }, {}, spec, tot49, AM1)
    check(r == nil and cause == "moves_unpriced",
      "A. DRUID." .. key .. " refuses " .. w .. " under am1 (got " .. tostring(cause) .. ")")
    local r2, _, cause2 = T.judge({ [w] = 5 }, {}, spec, tot49)
    check(r2 == nil and cause2 == "moves_unpriced",
      "A. DRUID." .. key .. " refuses " .. w .. " shipped mode (got " .. tostring(cause2) .. ")")
  end
end

-- ── B. Level-10 boundary on the SoF words ───────────────────────────────────
do
  local spec9 = specFor("PALADIN", "prot", 9, "dungeon")
  local spec10 = specFor("PALADIN", "prot", 10, "dungeon")
  for _, w in ipairs(SOF_PRICED) do
    check(T.wordClass(w, spec9, 9, AM1) == "zero",
      "B. below level 10 the SoF word " .. w .. " is a declared zero")
    check(T.wordClass(w, spec10, 10, AM1) == "priced",
      "B. at level 10 the SoF word " .. w .. " is priced")
  end
  local r9 = T.judge({ SpellPower = 1 }, {}, spec9, {
    level = 9,
    tank = { hpMax = 500, armor = 200, defense = 45, dodge = 4.79, parry = 5,
             blockChance = 5, blockValue = 8.1, hpPerStamina = 15, level = 9 },
  }, AM1)
  check(type(r9) == "table" and r9.margin == 0 and r9.state == "SIDEGRADE" and r9.decisive == false,
    "B. a level-9 paladin prices +1 SpellPower at 0 (got " .. tostring(r9 and r9.margin) .. ")")
  local r10 = T.judge({ SpellPower = 1 }, {}, spec10, {
    level = 10,
    tank = { hpMax = 550, armor = 220, defense = 50, dodge = 4.79, parry = 5,
             blockChance = 5, blockValue = 9, hpPerStamina = 15, level = 10 },
  }, AM1)
  check(type(r10) == "table" and type(r10.margin) == "number" and r10.margin > 0,
    "B. a level-10 paladin prices +1 SpellPower positively (got "
      .. tostring(r10 and r10.margin) .. ")")
end

-- ── C. No silent zero: Intellect is still refused with the existing text ────
do
  local spec = specFor("PALADIN", "prot", 49, "dungeon")
  local r, why, cause = T.judge({ Intellect = 10 }, {}, spec, tot49, AM1)
  check(r == nil and cause == "moves_unpriced", "C. Intellect refused as moves_unpriced")
  check(why == "the pair moves Intellect, which the tank survivability model does not price",
    "C. the refusal reason keeps the existing text naming the word (got " .. tostring(why) .. ")")
  local rShipped, whyS, causeS = T.judge({ Intellect = 10 }, {}, spec, tot49)
  check(rShipped == nil and causeS == "moves_unpriced" and whyS == why,
    "C. Intellect refusal is identical in shipped mode")
end

-- ── D. Zero is not fallback ─────────────────────────────────────────────────
do
  local spec = specFor("PALADIN", "prot", 49, "dungeon")
  local r, why, cause = T.judge({ AttackPower = 5 }, {}, spec, tot49, AM1)
  check(type(r) == "table" and why == nil and cause == nil,
    "D. declared-zero AttackPower pair is not refused (got " .. tostring(why) .. " / "
      .. tostring(cause) .. ")")
  if type(r) == "table" then
    check(r.margin == 0, "D. margin == 0 (got " .. tostring(r.margin) .. ")")
    check(r.state == "SIDEGRADE", "D. state == SIDEGRADE (got " .. tostring(r.state) .. ")")
    check(r.decisive == false, "D. decisive == false (got " .. tostring(r.decisive) .. ")")
    for _, ctx in ipairs({ "leveling", "dungeon", "raid" }) do
      check(r.byContext[ctx] ~= nil and r.byContext[ctx].margin == 0
        and r.byContext[ctx].decisive == false,
        "D. " .. ctx .. " context is survival-neutral")
    end
  end
  -- The other declared-zero groups behave the same (off-school power, wand, profession).
  for _, w in ipairs({ "FirePower", "WandDps", "Herbalism", "FeralAttackPower" }) do
    local rz, wz, cz = T.judge({ [w] = 5 }, {}, spec, tot49, AM1)
    check(type(rz) == "table" and rz.margin == 0 and rz.state == "SIDEGRADE"
      and rz.decisive == false and wz == nil and cz == nil,
      "D. declared-zero " .. w .. " is survival-neutral, not a fallback")
  end
end

-- ── E. The SP price (sign and loose order) ──────────────────────────────────
local function spMargin(lv, ctx, mode)
  local spec = specFor("PALADIN", "prot", lv, ctx)
  local r = T.judge({ SpellPower = 1 }, {}, spec, refTotals(lv), mode)
  return r and r.byContext[ctx].margin, r
end
do
  local mLev = spMargin(49, "leveling", AM1)
  local mDun = spMargin(49, "dungeon", AM1)
  local mRaid = spMargin(49, "raid", AM1)
  check(type(mLev) == "number" and mLev > 0.0002 and mLev < 0.0012,
    "E. +1 SP leveling margin positive and of loose order (~0.055%): got "
      .. tostring(mLev and mLev * 100) .. "%")
  check(type(mDun) == "number" and mDun > 0.00005 and mDun < 0.0005,
    "E. +1 SP dungeon margin positive and of loose order (~0.018%): got "
      .. tostring(mDun and mDun * 100) .. "%")
  check(type(mRaid) == "number" and mRaid > 0.00001 and mRaid < 0.0002,
    "E. +1 SP raid margin positive and of loose order (~0.005%): got "
      .. tostring(mRaid and mRaid * 100) .. "%")
  check(mLev > mDun and mDun > mRaid, "E. SP is worth more while leveling than dungeon than raid")

  local m9 = spMargin(9, "dungeon", AM1)
  check(m9 == 0, "E. a level-9 paladin yields 0 for +1 SpellPower (got " .. tostring(m9) .. ")")

  for _, pair in ipairs({ { "WARRIOR", "prot" }, { "WARRIOR", "prot_defensive" },
    { "DRUID", "feral_bear" }, { "DRUID", "feral_bear_offensive" } }) do
    local spec = specFor(pair[1], pair[2], 49, "dungeon")
    local r, _, cause = T.judge({ SpellPower = 1 }, {}, spec, tot49, AM1)
    check(r == nil and cause == "moves_unpriced",
      "E. " .. pair[1] .. "." .. pair[2] .. " refuses SpellPower under am1 as moves_unpriced")
  end
end

-- ── F. Anchor points (and the literal is not used) ──────────────────────────
do
  local S = T.SOF
  check(S.minLevel == 10 and S.anchorSpellPower == 100 and S.anchorHealing == 105
    and S.anchorValue == 29 and S.slope == 0.125 and S.absorbRatio == 1.00
    and math.abs(S.healConversion - 1/3) < 1e-12 and S.swingsPerSec == 0.40
    and S.bossSwingInterval == 2.0 and S.uptime == 1.0 and S.absorbCap == 0.50
    and S.refSpellPowerAt47 == 159 and S.refHealingAt47 == 200,
    "F. T.SOF carries the design §5.2 constants exactly")
  check(T.FLOOR == 0.01, "F. T.FLOOR stays 0.01")
  check(T.SPEC_PROFILES.PALADIN.prot.ehWeight == 0.50
    and T.SPEC_PROFILES.PALADIN.prot_defensive.ehWeight == 0.55
    and T.SPEC_PROFILES.PALADIN.prot_offensive.ehWeight == 0.45,
    "F. ehWeight is untouched")

  local vAnchor = T.soFValue(100, 105, 1/3)
  check(vAnchor == 29, "F. V(SpellPower=100, Healing=105) is 29 exactly at q = 1/3 (got "
    .. tostring(vAnchor) .. ")")
  check(math.abs(vAnchor - 41.5) > 10, "F. the value at SP 100 is NOT 41.5")
  local vPostQ = T.soFValue(92, 97, 1/3)
  local vPostZero = T.soFValue(92, 97, 0)
  check(math.abs(vPostQ - 27.67) < 0.01 and math.abs(28 - vPostQ) < 0.5,
    "F. V(92, 97) at q = 1/3 is 27.67 and inside the tooltip's 0.5 (got " .. tostring(vPostQ) .. ")")
  check(vPostZero == 28, "F. V(92, 97) at q = 0 is 28.00 exactly (got " .. tostring(vPostZero) .. ")")
  check(math.abs(vPostZero - 28) <= 0.5, "F. the q = 0 point is inside the tooltip's 0.5")
  -- The literal 29 + 0.125*SP would be 41.5 at SP 100; the anchor-corrected line
  -- at (100, 0) with q = 1/3 is 24.625, not 41.5.
  local vLiteral = T.soFValue(100, 0, 1/3)
  check(vLiteral ~= 29 + 0.125 * 100, "F. the literal 29 + 0.125 * SP is not the formula")
  check(math.abs(vLiteral - (29 + 0.125 * (100 - 135))) < 1e-9,
    "F. anchor correction is 29 + 0.125 * (SP_eff - 135) at q = 1/3 (got " .. tostring(vLiteral) .. ")")
end

-- ── G. Perturbation direction and zero-pair stability ───────────────────────
do
  local spec = specFor("PALADIN", "prot", 49, "dungeon")
  local tot = refTotals(49)
  local function withSoF(mut, fn)
    local saved = {}
    for k, v in pairs(T.SOF) do saved[k] = v end
    mut()
    local ok, res = pcall(fn)
    for k in pairs(T.SOF) do T.SOF[k] = nil end
    for k, v in pairs(saved) do T.SOF[k] = v end
    assert(ok, res)
    return res
  end
  local function spM() return T.judge({ SpellPower = 1 }, {}, spec, tot, AM1).margin end
  local function healM() return T.judge({ Healing = 3 }, {}, spec, tot, AM1).margin end
  local function zeroPair()
    return T.judge({ AttackPower = 5 }, {}, spec, tot, AM1)
  end
  local baseSP = spM()
  local baseHeal = healM()
  check(baseSP > 0 and baseHeal > 0, "G. base SP and Healing margins positive")

  local up = {}
  up.slopeUp = withSoF(function() T.SOF.slope = T.SOF.slope * 1.5 end, spM)
  up.slopeDown = withSoF(function() T.SOF.slope = T.SOF.slope * 0.5 end, spM)
  up.rateUp = withSoF(function() T.SOF.swingsPerSec = T.SOF.swingsPerSec * 1.4 end, spM)
  up.rateDown = withSoF(function() T.SOF.swingsPerSec = T.SOF.swingsPerSec * 0.6 end, spM)
  up.bossUp = withSoF(function() T.SOF.bossSwingInterval = T.SOF.bossSwingInterval * 1.25 end, spM)
  up.bossDown = withSoF(function() T.SOF.bossSwingInterval = T.SOF.bossSwingInterval * 0.75 end, spM)
  up.uptimeDown = withSoF(function() T.SOF.uptime = 0.7 end, spM)
  up.refDown = withSoF(function()
    T.SOF.refSpellPowerAt47 = T.SOF.refSpellPowerAt47 * 0.7
    T.SOF.refHealingAt47 = T.SOF.refHealingAt47 * 0.7
  end, spM)
  up.refUp = withSoF(function()
    T.SOF.refSpellPowerAt47 = T.SOF.refSpellPowerAt47 * 1.3
    T.SOF.refHealingAt47 = T.SOF.refHealingAt47 * 1.3
  end, spM)

  check(up.slopeUp > baseSP, "G. steeper slope raises the SP margin")
  check(up.slopeDown < baseSP and up.slopeDown > 0, "G. flatter slope lowers the SP margin")
  check(up.rateUp > baseSP, "G. higher swing rate raises the SP margin")
  check(up.rateDown < baseSP and up.rateDown > 0, "G. lower swing rate lowers the SP margin")
  check(up.bossUp > baseSP, "G. slower boss cadence raises the SP margin")
  check(up.bossDown < baseSP and up.bossDown > 0, "G. faster boss cadence lowers the SP margin")
  check(up.uptimeDown < baseSP and up.uptimeDown > 0, "G. lower uptime lowers the SP margin")
  check(up.refUp > baseSP, "G. higher declared-reference baseline raises the SP margin")
  check(up.refDown < baseSP and up.refDown > 0, "G. lower declared-reference baseline lowers the SP margin")

  -- q = 0 when Healing is moved zeroes the Healing contribution.
  local healZero = withSoF(function() T.SOF.healConversion = 0 end, healM)
  check(healZero == 0, "G. q = 0 zeroes the Healing margin (got " .. tostring(healZero) .. ")")

  -- A zero-word pair stays non-refused under every perturbation.
  for label, res in pairs({ slopeUp = up.slopeUp, slopeDown = up.slopeDown,
    rateUp = up.rateUp, rateDown = up.rateDown, bossUp = up.bossUp,
    bossDown = up.bossDown, uptimeDown = up.uptimeDown }) do
    check(type(res) == "number", "G. perturbation " .. label .. " still produces a margin")
  end
  local mutations = {
    function() T.SOF.slope = T.SOF.slope * 0.5 end,
    function() T.SOF.slope = T.SOF.slope * 1.5 end,
    function() T.SOF.swingsPerSec = T.SOF.swingsPerSec * 0.6 end,
    function() T.SOF.swingsPerSec = T.SOF.swingsPerSec * 1.4 end,
    function() T.SOF.bossSwingInterval = T.SOF.bossSwingInterval * 0.75 end,
    function() T.SOF.bossSwingInterval = T.SOF.bossSwingInterval * 1.25 end,
    function() T.SOF.uptime = 0.7 end,
    function() T.SOF.healConversion = 0 end,
    function()
      T.SOF.refSpellPowerAt47 = T.SOF.refSpellPowerAt47 * 0.7
      T.SOF.refHealingAt47 = T.SOF.refHealingAt47 * 0.7
    end,
    function()
      T.SOF.refSpellPowerAt47 = T.SOF.refSpellPowerAt47 * 1.3
      T.SOF.refHealingAt47 = T.SOF.refHealingAt47 * 1.3
    end,
  }
  for i, mut in ipairs(mutations) do
    local r, why, cause = withSoF(mut, zeroPair)
    check(type(r) == "table" and r.margin == 0 and r.state == "SIDEGRADE"
      and r.decisive == false and why == nil and cause == nil,
      "G." .. i .. ". a zero-word pair stays non-refused under the perturbation (got "
        .. tostring(r) .. " / " .. tostring(cause) .. ")")
  end
  -- The judge's own band on an SP pair is driven by a SoF perturbation.
  local rSP = T.judge({ SpellPower = 1 }, {}, spec, tot, AM1)
  check(type(rSP.bandSource) == "string" and rSP.bandSource:find("SoF", 1, true) ~= nil,
    "G. the SP band source is a SoF perturbation (got " .. tostring(rSP.bandSource) .. ")")
end

-- ── H. Shipped path unchanged + shadow pricing ──────────────────────────────
do
  local spec = specFor("PALADIN", "prot", 49, "dungeon")
  local rSP, _, cSP = T.judge({ SpellPower = 5 }, {}, spec, tot49)
  check(rSP == nil and cSP == "moves_unpriced",
    "H. with mode omitted SpellPower is still refused moves_unpriced")
  local rAP, _, cAP = T.judge({ AttackPower = 5 }, {}, spec, tot49)
  check(rAP == nil and cAP == "moves_unpriced",
    "H. with mode omitted AttackPower is still refused moves_unpriced")
  local rPair, wPair, cPair = T.judge({ SpellPower = 24 }, { Defense = 10 }, spec, tot49)
  check(rPair == nil and cPair == "moves_unpriced" and type(wPair) == "string",
    "H. with mode omitted the SpellPower-vs-Defense pair still refuses (pinned corpus)")

  -- S0's ten 45-49 weights, shipped mode. Table values from S0 §3.1-3.3.
  local S0 = {
    leveling = { Stamina = 0.5048, Armor = 0.0128, BonusArmor = 0.0128, Defense = 0.1359,
      Dodge = 0.0489, Parry = 0.0391, BlockChance = 0.0305, Block = 0.0173,
      Agility = 0.0616, Strength = 0.0009 },
    dungeon = { Stamina = 0.5048, Armor = 0.0126, BonusArmor = 0.0126, Defense = 0.1316,
      Dodge = 0.0487, Parry = 0.0390, BlockChance = 0.0121, Block = 0.0068,
      Agility = 0.0609, Strength = 0.0003 },
    raid = { Stamina = 0.5048, Armor = 0.0124, BonusArmor = 0.0124, Defense = 0.1296,
      Dodge = 0.0486, Parry = 0.0389, BlockChance = 0.0039, Block = 0.0022,
      Agility = 0.0605, Strength = 0.0001 },
  }
  for _, ctx in ipairs({ "leveling", "dungeon", "raid" }) do
    for _, w in ipairs(BASE_PRICED) do
      local r = T.judge({ [w] = 1 }, {}, specFor("PALADIN", "prot", 49, "leveling"), refTotals(49))
      local got = r.byContext[ctx].margin * 100
      check(math.abs(got - S0[ctx][w]) < 0.00005,
        "H. shipped S0 " .. ctx .. " " .. w .. " == " .. S0[ctx][w]
          .. " (got " .. string.format("%.4f", got) .. ")")
    end
  end
  -- L48 pure-tank margins, shipped mode.
  local spec48 = specFor("PALADIN", "prot", 48, "dungeon")
  local rMantle = T.judge({ Armor = 194, Agility = 12 }, { Armor = 39, Stamina = 5 },
    spec48, refTotals(48))
  local rCape = T.judge({ Armor = 28, Agility = 6, Stamina = 7 }, { Armor = 33, Stamina = 9 },
    spec48, refTotals(48))
  check(math.abs(rMantle.byContext.dungeon.margin * 100 - 0.0938) < 0.0001,
    "H. L48 Mantle pure-tank dungeon margin shipped == +0.0938% (got "
      .. string.format("%.4f", rMantle.byContext.dungeon.margin * 100) .. ")")
  check(math.abs(rCape.byContext.dungeon.margin * 100 + 0.7244) < 0.0001,
    "H. L48 Cape pure-tank dungeon margin shipped == -0.7244% (got "
      .. string.format("%.4f", rCape.byContext.dungeon.margin * 100) .. ")")

  -- Shadow: the new pricing is reachable through coreVerdict (it passes { am1 = true }).
  local function shadowTotals48()
    local lv, rr = 48, 48 / 47
    return { level = lv, hpPerStamina = 15, tank = {
      hpMax = 15 * 190 * rr, armor = 3100 * rr, defense = 5 * lv,
      dodge = (75 * rr) / (20 * lv / 60), parry = 5, blockChance = 5,
      blockValue = 0.9 * lv, hpPerStamina = 15, level = lv } }
  end
  local spec48d = specFor("PALADIN", "prot", 48, "dungeon")
  local spOnly = S.coreVerdict({ SpellPower = 7 }, {}, spec48d, shadowTotals48(), "TRADE_OFF")
  check(type(spOnly) == "table" and spOnly.fallback == false and type(spOnly.margin) == "number"
    and spOnly.margin > 0,
    "H. shadow coreVerdict prices an SP-only pair under AM1 (got "
      .. tostring(spOnly and spOnly.core) .. " / fallback " .. tostring(spOnly and spOnly.fallback) .. ")")
  local spHeal = S.coreVerdict({ SpellPower = 7, Healing = 8, SpellDamage = 3 }, {},
    spec48d, shadowTotals48(), "TRADE_OFF")
  check(type(spHeal) == "table" and spHeal.fallback == false and type(spHeal.margin) == "number"
    and spHeal.margin > 0,
    "H. shadow coreVerdict prices the SP + Healing + SpellDamage pair under AM1")

  -- The real L48 tooltip pairs still move Intellect, which stays refused
  -- (design §2.4; spec §12.2): the shadow still falls back on them.
  local KHAN = { "Khan's Mantle", "Soulbound", "Shoulder", "Leather", "194 Armor",
    "+12 Agility", "Durability 50 / 50" }
  local PADS = { "Berylline Pads", "Soulbound", "Shoulder", "Cloth", "39 Armor",
    "+5 Stamina", "+10 Intellect",
    "Equip: Increases damage and healing done by magical spells and effects by up to 7.",
    "Durability 48 / 50" }
  local CAPE = { "Darktide Cape", "Soulbound", "Back", "28 Armor", "+6 Agility", "+7 Stamina" }
  local CLOAK = { "Wild Leather Cloak of the Physician", "Soulbound", "Back", "33 Armor",
    "+9 Stamina", "+5 Intellect",
    "Equip: Increases healing done by up to 8 and damage done by up to 3 for all magical spells and effects.",
    "Requires Level 45" }
  local candM = V.statTable(KHAN, "candidate")
  local eqM = V.statTable(PADS, "worn")
  local candC = V.statTable(CAPE, "candidate")
  local eqC = V.statTable(CLOAK, "worn")
  local coreM = S.coreVerdict(candM, eqM, spec48d, shadowTotals48(), "TRADE_OFF")
  local coreC = S.coreVerdict(candC, eqC, spec48d, shadowTotals48(), "TRADE_OFF")
  check(coreM.fallback == true and coreM.why == "moves_unpriced",
    "H. real-tooltip Mantle still falls back (Intellect refused), got "
      .. tostring(coreM.core) .. " / " .. tostring(coreM.why))
  check(coreC.fallback == true and coreC.why == "moves_unpriced",
    "H. real-tooltip Cape still falls back (Intellect refused), got "
      .. tostring(coreC.core) .. " / " .. tostring(coreC.why))
end

-- ── I. ReadTotals optional spell-power reads ────────────────────────────────
do
  local old = {}
  local names = { "InCombatLockdown", "UnitHealthMax", "UnitArmor", "UnitDefense",
    "UnitLevel", "GetDodgeChance", "GetParryChance", "GetBlockChance",
    "GetShieldBlock", "UnitHPPerStamina", "issecretvalue",
    "GetSpellBonusDamage", "GetSpellBonusHealing" }
  for _, n in ipairs(names) do old[n] = rawget(_G, n) end
  local seenSchool = nil
  _G.InCombatLockdown = function() return false end
  _G.UnitHealthMax = function() return 7000 end
  _G.UnitArmor = function() return 500, 7200 end
  _G.UnitDefense = function() return 300, 110 end
  _G.UnitLevel = function() return 49 end
  _G.GetDodgeChance = function() return 4.79 end
  _G.GetParryChance = function() return 5.0 end
  _G.GetBlockChance = function() return 5.0 end
  _G.GetShieldBlock = function() return 44.1 end
  _G.UnitHPPerStamina = function() return 15 end
  _G.issecretvalue = function() return false end
  _G.GetSpellBonusDamage = function(school) seenSchool = school; return 123 end
  _G.GetSpellBonusHealing = function() return 456 end
  T._cachedTank = nil
  local snap = T.ReadTotals(specFor("PALADIN", "prot", 49))
  check(type(snap) == "table" and snap.spellPower == 123 and snap.bonusHealing == 456,
    "I. ReadTotals captures the optional spellPower and bonusHealing reads")
  check(seenSchool == 2, "I. the spell-power read asks for the Holy school (2)")

  -- A secret optional value leaves the field nil, NOT the secretField refusal.
  _G.issecretvalue = function(v) return v == 9999 end
  _G.GetSpellBonusDamage = function() return 9999 end
  _G.GetSpellBonusHealing = function() return 9999 end
  T._cachedTank = nil
  local snapSec = T.ReadTotals(specFor("PALADIN", "prot", 49))
  check(type(snapSec) == "table" and snapSec.spellPower == nil and snapSec.bonusHealing == nil
    and snapSec.hpMax == 7000,
    "I. a secret spellPower/bonusHealing read yields nil without failing the snapshot")
  check(T._lastReason == nil, "I. a secret optional read is not recorded as a secret failure")

  -- Live pools drive the baseline: a higher live SP pool lifts the SP margin.
  _G.issecretvalue = function() return false end
  _G.GetSpellBonusDamage = nil
  _G.GetSpellBonusHealing = nil
  local function liveTank(sp)
    return { level = 49, tank = {
      hpMax = 15 * 190 * 49 / 47, armor = 3100 * 49 / 47, defense = 245,
      dodge = (75 * 49 / 47) / (20 * 49 / 60), parry = 5, blockChance = 5,
      blockValue = 0.9 * 49, hpPerStamina = 15, level = 49,
      spellPower = sp, bonusHealing = 208.5 } }
  end
  local spec = specFor("PALADIN", "prot", 49, "dungeon")
  local lo = T.judge({ SpellPower = 1 }, {}, spec, liveTank(100), AM1)
  local hi = T.judge({ SpellPower = 1 }, {}, spec, liveTank(320), AM1)
  check(type(lo) == "table" and type(hi) == "table" and hi.margin > lo.margin,
    "I. a higher live SpellPower baseline lifts the SP margin ("
      .. tostring(lo and lo.margin) .. " vs " .. tostring(hi and hi.margin) .. ")")

  for _, n in ipairs(names) do _G[n] = old[n] end
  T._cachedTank = nil
end

if failed == 0 then
  print(string.format("am1_tank_survival_spec: %d check(s), 0 failed", checks))
  print("am1_tank_survival_spec: ok")
else
  print(string.format("am1_tank_survival_spec: %d of %d check(s) failed", failed, checks))
  os.exit(1)
end
