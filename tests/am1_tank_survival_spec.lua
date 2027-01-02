-- am1_tank_survival_spec.lua — AM1 survival zero table + Seal of Fury absorb
-- (card t_ddd41415; design 2026-12-15-am1-survival-zero-table-and-sof-absorb.md;
--  spec 2026-12-15-verdict-core-spec-APPROVED.md §12.2).
-- P1 follow-up (card t_37ba809b; tank-rest design 2026-12-17 §6.3 / §8.2 /
-- §16 F2): the WARRIOR shield keys and DRUID bear keys gain their own declared
-- zero columns — ZERO_WARRIOR (28) and ZERO_BEAR (29) — plus the S5 unmeasured
-- list and NO `sof`. Counts over the 54-word vocabulary under
-- { am1 = true, unmeasured = true }: warrior 10 priced / 28 zero / 13
-- unmeasured / 3 refused; bear 6 / 29 / 16 / 3. Under { am1 = true } alone the
-- unmeasured words stay refused (10/28/16 and 6/29/19); the 4-arg call is
-- byte-identical for every profile (section J control grid).
--
-- Pins:
--   A. CLASSIFICATION — the 54-word parser vocabulary (Verdict KNOWN plus the
--      28 WEIGHT_KEYS words — A7(c), card t_448207fc, added BARM and BLC to
--      the 26) has a class for every word on the 3 PALADIN shield
--      profiles under { am1 = true }: PRICED 14 / DECLARED ZERO 21 / REFUSED 19;
--      no word falls through. WARRIOR and DRUID classify under { am1, unmeasured }
--      as 10/28/13/3 and 6/29/16/3 (P1), with the shipped (4-arg) answers unchanged.
--   B. BOUNDARY — the 4 spell-power words are declared zero below level 10 and
--      priced from level 10.
--   C. NO SILENT ZERO — Intellect still returns moves_unpriced with the exact
--      existing reason text naming the word, under { am1 = true }.
--   D. ZERO IS NOT FALLBACK — { AttackPower = 5 } vs {} under { am1 = true }
--      returns a table, margin 0, state SIDEGRADE, decisive false, no refusal.
--   E. SP PRICE — Prot paladin L49 +1 SpellPower vs nothing is positive in all
--      three contexts in the loose order design §3.5 gives (leveling ~0.055%,
--      dungeon ~0.018%, raid ~0.005%); a level-9 paladin yields 0; Warrior and
--      Bear carry no SoF: SpellPower is a declared zero (margin 0, not refused)
--      under am1 and still refused on the 4-arg path (P1).
--   F. ANCHOR — V(100,105) = 29 exactly at q = 1/3; V(92,97) = 27.67 at q = 1/3
--      and 28.00 at q = 0, both inside the tooltip's 0.5; V at SP 100 is NOT
--      41.5 (the literal 29 + 0.125 * SP is not used).
--   G. PERTURBATION — perturbing only the SoF constants moves the SP margin in
--      the expected direction; a zero-word pair stays non-refused under every
--      perturbation.
--   H. SHIPPED PATH + AM1 — with `mode` omitted T.judge is today's model:
--      SpellPower and AttackPower pairs still refuse moves_unpriced, S0's ten
--      45-49 weights and the L48 pure-tank margins (Mantle +0.0938%, Cape
--      -0.7244% dungeon) are unchanged; with { am1 = true } the judge prices
--      an SP-only / SP+Healing+SpellDamage pair and still refuses the real L48
--      tooltip pairs (both move Intellect — design §2.4). (S2, card t_794d4051,
--      retired the S1 shadow report these legs used to read; the authority's
--      own legs live in touchstone_s2_tank_authority_spec.)
--   I. READTOTALS — the snapshot gains optional spellPower / bonusHealing
--      reads; a secret value leaves the field nil without refusing the snapshot.
--   J. WARRIOR / BEAR ZERO COLUMNS (P1, card t_37ba809b) — ZERO_WARRIOR 28 and
--      ZERO_BEAR 29, each zero word's class and premise, priced / refused sets,
--      no `sof` for either class, the 4-arg control grid hashed against the
--      base tree for all 8 profiles (and the paladin MODE grid), and
--      representative { am1 = true } / { am1, unmeasured } margins per class.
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
  "BlockChance", "Agility", "Strength", "HP5",
}
-- Batch A (T-01): Healing moved from PRICED_PALADIN_SOF to ZERO_SHIELD -> 3 SoF priced, 22 paladin zero.
local SOF_PRICED = { "SpellPower", "HolyPower", "SpellDamage" }
local ZERO_WORDS = {
  "AttackPower", "RangedAttackPower", "FeralAttackPower",
  "FirePower", "FrostPower", "ShadowPower", "NaturePower", "ArcanePower",
  "WandDps",
  "Herbalism", "Mining", "Skinning", "Fishing", "Cooking", "FirstAid",
  "Enchanting", "Alchemy", "Blacksmithing", "Leatherworking", "Tailoring",
  "Engineering",
}
local PAL_ZERO_WORDS = {}
for _, w in ipairs(ZERO_WORDS) do PAL_ZERO_WORDS[#PAL_ZERO_WORDS + 1] = w end
PAL_ZERO_WORDS[#PAL_ZERO_WORDS + 1] = "Healing"
local REFUSED_WORDS = {
  "Intellect", "Spirit", "Hit", "Crit", "MP5", "WeaponDps", "Haste",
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
tag(PAL_ZERO_WORDS, "zero")
tag(REFUSED_WORDS, "refused")
check(#BASE_PRICED == 11 and #SOF_PRICED == 3 and #PAL_ZERO_WORDS == 22 and #REFUSED_WORDS == 18,
  "A. class counts 11 + 3 / 22 / 18")
check(11 + 3 + 22 + 18 == 54, "A. the classes add up to 54")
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
for _, w in ipairs({ "Stamina", "Armor", "BonusArmor", "Defense", "Dodge", "Agility", "HP5" }) do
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
-- ── WARRIOR / DRUID bear — P1 declared-zero columns (card t_37ba809b) ───────
-- AM1 §2.3 as restated by the S3 tank-rest design (§6.3 / §8.2): the shared 21
-- plus the class-kit additions (warrior: the 4 spell-power words + Intellect,
-- Spirit, MP5; bear: the 4 spell-power words + Strength, Parry, Block,
-- BlockChance), the S5 unmeasured list, and NO `sof` for either class.
-- Precedence PRICED > ZERO > UNMEASURED > REFUSED makes a zero win over the
-- S5 list where both apply (warrior Intellect/Spirit/MP5).
local AM1U = { am1 = true, unmeasured = true }
local WAR_ZERO_WORDS = {}
for _, w in ipairs(ZERO_WORDS) do WAR_ZERO_WORDS[#WAR_ZERO_WORDS + 1] = w end
for _, w in ipairs({ "SpellPower", "HolyPower", "SpellDamage", "Healing",
  "Intellect", "Spirit", "MP5" }) do WAR_ZERO_WORDS[#WAR_ZERO_WORDS + 1] = w end
local WAR_UNMEASURED_WORDS = {
  "Hit", "Crit", "Haste", "Expertise", "ExpertiseRating",
  "SpellPenetration",
  "HolyResistance", "FireResistance", "NatureResistance", "FrostResistance",
  "ShadowResistance", "ArcaneResistance",
}
local WAR_REFUSED_P1 = { "WeaponDps", "WeaponSkill", "WeaponSpeed" }
local BEAR_ZERO_WORDS = {}
for _, w in ipairs(ZERO_WORDS) do BEAR_ZERO_WORDS[#BEAR_ZERO_WORDS + 1] = w end
for _, w in ipairs({ "SpellPower", "HolyPower", "SpellDamage", "Healing",
  "Strength", "Parry", "Block", "BlockChance" }) do BEAR_ZERO_WORDS[#BEAR_ZERO_WORDS + 1] = w end
local BEAR_UNMEASURED_WORDS = {
  "Intellect", "Spirit", "MP5", "Hit", "Crit", "Haste", "Expertise",
  "ExpertiseRating", "SpellPenetration",
  "HolyResistance", "FireResistance", "NatureResistance", "FrostResistance",
  "ShadowResistance", "ArcaneResistance",
}
local BEAR_REFUSED_P1 = { "WeaponDps", "WeaponSkill", "WeaponSpeed" }
check(#WAR_ZERO_WORDS == 28 and #WAR_UNMEASURED_WORDS == 12 and #WAR_REFUSED_P1 == 3,
  "A. P1 warrior zero/unmeasured/refused lists are 28 / 12 / 3")
check(#BEAR_ZERO_WORDS == 29 and #BEAR_UNMEASURED_WORDS == 15 and #BEAR_REFUSED_P1 == 3,
  "A. P1 bear zero/unmeasured/refused lists are 29 / 15 / 3")
local function setOf(words, cls, errPrefix)
  local out = {}
  for _, w in ipairs(words) do
    check(out[w] == nil, errPrefix .. " word listed twice: " .. w)
    out[w] = cls
  end
  return out
end
local WAR_KIT = setOf(WAR_ZERO_WORDS, "zero", "A. P1 warrior")
local WAR_UNM = setOf(WAR_UNMEASURED_WORDS, "unmeasured", "A. P1 warrior")
local WAR_REF = setOf(WAR_REFUSED_P1, "refused", "A. P1 warrior")
local BEAR_KIT = setOf(BEAR_ZERO_WORDS, "zero", "A. P1 bear")
local BEAR_UNM = setOf(BEAR_UNMEASURED_WORDS, "unmeasured", "A. P1 bear")
local BEAR_REF = setOf(BEAR_REFUSED_P1, "refused", "A. P1 bear")
local function p1Class(w, priced, kit, unm, ref)
  if priced[w] then return "priced" end
  if kit[w] then return "zero" end
  if unm[w] then return "unmeasured" end
  if ref[w] then return "refused" end
  return nil
end
local function checkP1Profile(cls, key, priced, kit, unm, ref, wantZero)
  local spec = specFor(cls, key, 49, "dungeon")
  local prof = T.SPEC_PROFILES[cls][key]
  check(type(prof) == "table" and prof.zero == wantZero,
    "A. " .. cls .. "." .. key .. ": prof.zero is the " .. cls .. " zero table")
  check(type(prof) == "table" and prof.unmeasured == T.UNMEASURED_SHIELD,
    "A. " .. cls .. "." .. key .. ": prof.unmeasured is UNMEASURED_SHIELD")
  check(type(prof) == "table" and prof.sof == nil,
    "A. " .. cls .. "." .. key .. ": no Seal of Fury (prof.sof nil)")
  local tally = { priced = 0, zero = 0, unmeasured = 0, refused = 0 }
  for _, w in ipairs(vocab) do
    local want = p1Class(w, priced, kit, unm, ref)      -- "refused" for the 3 weapons
    local wantGot = want
    if wantGot == "refused" then wantGot = nil end
    local got = T.wordClass(w, spec, 49, AM1U)
    check(got == wantGot, "A. P1 " .. cls .. "." .. key .. " under { am1, unmeasured } classifies "
      .. w .. " as " .. tostring(wantGot) .. " (got " .. tostring(got) .. ")")
    tally[want or "refused"] = tally[want or "refused"] + 1
    -- judge agrees in { am1, unmeasured }
    local r, why, cause = T.judge({ [w] = 5 }, {}, spec, tot49, AM1U)
    if want == "priced" then
      check(type(r) == "table" and type(r.margin) == "number" and r.margin ~= 0,
        "A. P1 judge (" .. cls .. "." .. key .. ") priced word " .. w .. " enters the margin (got "
          .. tostring(r and r.margin) .. " / " .. tostring(cause) .. ")")
      check(type(r) == "table" and type(r.ignored) == "table" and #r.ignored == 0,
        "A. P1 judge (" .. cls .. "." .. key .. ") priced word " .. w .. " names nothing as unmeasured (got "
          .. tostring(r and type(r.ignored)) .. ")")
    elseif want == "zero" then
      check(type(r) == "table" and r.margin == 0 and r.state == "SIDEGRADE" and r.decisive == false,
        "A. P1 judge (" .. cls .. "." .. key .. ") zero word " .. w
          .. " is not a fallback and carries margin 0 (got "
          .. tostring(r and r.margin) .. " / " .. tostring(r and r.state) .. ")")
      check(type(r) == "table" and type(r.ignored) == "table" and #r.ignored == 0,
        "A. P1 judge (" .. cls .. "." .. key .. ") zero word " .. w .. " names nothing as unmeasured")
    elseif want == "unmeasured" then
      check(type(r) == "table" and r.margin == 0 and r.state == "SIDEGRADE" and r.decisive == false,
        "A. P1 judge (" .. cls .. "." .. key .. ") unmeasured word " .. w
          .. " is ignored and carries margin 0 (got "
          .. tostring(r and r.margin) .. " / " .. tostring(r and r.state) .. ")")
      check(type(r) == "table" and type(r.ignored) == "table" and #r.ignored == 1
          and r.ignored[1] == w,
        "A. P1 judge (" .. cls .. "." .. key .. ") unmeasured word " .. w .. " is named in ignored (got "
          .. tostring(r and type(r.ignored) == "table" and r.ignored[1]) .. ")")
    else
      check(r == nil and cause == "moves_unpriced"
          and type(why) == "string" and why:find(w, 1, true) ~= nil,
        "A. P1 judge (" .. cls .. "." .. key .. ") refuses " .. w .. " as moves_unpriced naming it (got "
          .. tostring(r) .. " / " .. tostring(cause) .. " / " .. tostring(why) .. ")")
    end
    -- { am1 = true } alone: the unmeasured words stay refused; zero words stay zero.
    local gotAm1 = T.wordClass(w, spec, 49, AM1)
    local wantAm1 = want
    if wantAm1 == "unmeasured" or wantAm1 == "refused" then wantAm1 = nil end
    check(gotAm1 == wantAm1, "A. P1 " .. cls .. "." .. key .. " under { am1 } alone classifies "
      .. w .. " as " .. tostring(wantAm1) .. " (got " .. tostring(gotAm1) .. ")")
    if want == "unmeasured" then
      local ra, _, ca = T.judge({ [w] = 5 }, {}, spec, tot49, AM1)
      check(ra == nil and ca == "moves_unpriced",
        "A. P1 " .. cls .. "." .. key .. " refuses " .. w .. " under { am1 } alone (got "
          .. tostring(ca) .. ")")
    end
    -- 4-arg (no mode): only the priced set speaks; no ignored key ever.
    local want4 = priced[w] and "priced" or nil
    check(T.wordClass(w, spec, 49, nil) == want4,
      "A. P1 " .. cls .. "." .. key .. " 4-arg: " .. w .. " stays " .. tostring(want4))
    local r4, _, c4 = T.judge({ [w] = 5 }, {}, spec, tot49)
    if priced[w] then
      check(type(r4) == "table" and type(r4.margin) == "number" and r4.margin ~= 0
          and r4.ignored == nil,
        "A. P1 " .. cls .. "." .. key .. " 4-arg prices " .. w .. " and has no ignored key (got "
          .. tostring(type(r4) == "table" and r4.margin) .. ")")
    else
      check(r4 == nil and c4 == "moves_unpriced",
        "A. P1 " .. cls .. "." .. key .. " 4-arg refuses " .. w .. " (got " .. tostring(c4) .. ")")
    end
  end
  check(tally.priced == (cls == "WARRIOR" and 11 or 7)
      and tally.zero == (cls == "WARRIOR" and 28 or 29)
      and tally.unmeasured == (cls == "WARRIOR" and 12 or 15)
      and tally.refused == 3,
    "A. P1 " .. cls .. "." .. key .. " counts over the 54 words: "
      .. tally.priced .. "/" .. tally.zero .. "/" .. tally.unmeasured .. "/" .. tally.refused)
end
for _, key in ipairs(WAR_PROFILES) do
  checkP1Profile("WARRIOR", key, WAR_PRICED, WAR_KIT, WAR_UNM, WAR_REF, T.ZERO_WARRIOR)
end
for _, key in ipairs(BEAR_PROFILES) do
  checkP1Profile("DRUID", key, BEAR_PRICED, BEAR_KIT, BEAR_UNM, BEAR_REF, T.ZERO_BEAR)
end
-- { am1 } alone tallies: warrior 11/28/0/15, bear 7/29/0/18.
do
  local function tallyAm1(cls, key)
    local spec = specFor(cls, key, 49, "dungeon")
    local t = { priced = 0, zero = 0, unmeasured = 0, refused = 0 }
    for _, w in ipairs(vocab) do
      local c = T.wordClass(w, spec, 49, AM1) or "refused"
      t[c] = t[c] + 1
    end
    return t
  end
  for _, key in ipairs(WAR_PROFILES) do
    local t = tallyAm1("WARRIOR", key)
    check(t.priced == 11 and t.zero == 28 and t.unmeasured == 0 and t.refused == 15,
      "A. P1 WARRIOR." .. key .. " under { am1 } alone: 11/28/0/15 (got "
        .. t.priced .. "/" .. t.zero .. "/" .. t.unmeasured .. "/" .. t.refused .. ")")
  end
  for _, key in ipairs(BEAR_PROFILES) do
    local t = tallyAm1("DRUID", key)
    check(t.priced == 7 and t.zero == 29 and t.unmeasured == 0 and t.refused == 18,
      "A. P1 DRUID." .. key .. " under { am1 } alone: 7/29/0/18 (got "
        .. t.priced .. "/" .. t.zero .. "/" .. t.unmeasured .. "/" .. t.refused .. ")")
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
  check(T.wordClass("Healing", spec9, 9, AM1) == "zero"
    and T.wordClass("Healing", spec10, 10, AM1) == "zero",
    "B. Healing is a declared zero at all levels (T-01)")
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
    -- P1 (card t_37ba809b): neither class has a Seal of Fury, so SpellPower is
    -- a declared zero under am1 (margin 0, not a fallback, no `ignored` key
    -- without the unmeasured flag) and still refused on the 4-arg path.
    local r, why, cause = T.judge({ SpellPower = 1 }, {}, spec, tot49, AM1)
    check(type(r) == "table" and why == nil and cause == nil and r.margin == 0
        and r.state == "SIDEGRADE" and r.decisive == false and r.ignored == nil,
      "E. " .. pair[1] .. "." .. pair[2]
        .. " declares SpellPower zero under am1 (no SoF): margin 0, no refusal (got "
        .. tostring(r and r.margin) .. " / " .. tostring(cause) .. ")")
    if type(r) == "table" then
      for _, ctx in ipairs({ "leveling", "dungeon", "raid" }) do
        check(r.byContext[ctx] ~= nil and r.byContext[ctx].margin == 0
            and r.byContext[ctx].decisive == false,
          "E. " .. pair[1] .. "." .. pair[2] .. " " .. ctx .. " SpellPower is survival-neutral")
      end
    end
    local r4, _, c4 = T.judge({ SpellPower = 1 }, {}, spec, tot49)
    check(r4 == nil and c4 == "moves_unpriced",
      "E. " .. pair[1] .. "." .. pair[2] .. " refuses SpellPower on the 4-arg path (got "
        .. tostring(c4) .. ")")
  end
end

-- ── F. Anchor points (re-based Dec 19, T-01) ──────────────────────────────────
do
  local S = T.SOF
  check(S.minLevel == 10 and S.anchorSpellPower == 84 and S.anchorHealing == 0
    and S.anchorValue == 32 and math.abs(S.slope - 0.10) < 1e-12 and S.absorbRatio == 1.00
    and S.healConversion == 0 and S.swingsPerSec == 0.40
    and S.bossSwingInterval == 2.0 and S.uptime == 1.0 and S.absorbCap == 0.50
    and S.refSpellPowerAt47 == 159 and S.refHealingAt47 == 200,
    "F. T.SOF carries the Dec 19 re-based constants exactly")
  check(T.FLOOR == 0.01, "F. T.FLOOR stays 0.01")
  check(T.SPEC_PROFILES.PALADIN.prot.ehWeight == 0.50
    and T.SPEC_PROFILES.PALADIN.prot_defensive.ehWeight == 0.55
    and T.SPEC_PROFILES.PALADIN.prot_offensive.ehWeight == 0.45,
    "F. ehWeight is untouched")

  local vAnchor = T.soFValue(84, 0)
  check(math.abs(vAnchor - 32) < 1e-12, "F. V(SpellPower=84, Healing=0) is 32 exactly (got "
    .. tostring(vAnchor) .. ")")
  check(math.abs(vAnchor - 40.4) > 5, "F. the value at SP 84 is NOT literal 32 + 0.10 * 84 = 40.4")
  local vHealIgnored = T.soFValue(84, 500)
  check(math.abs(vHealIgnored - 32) < 1e-12, "F. Healing adds 0 at default healConversion = 0 (got "
    .. tostring(vHealIgnored) .. ")")
  local vPlus43 = T.soFValue(127, 43)
  check(math.abs(vPlus43 - 36.3) < 1e-12, "F. V(127, 43) is 36.3 (0.10/SP from anchor 84, got "
    .. tostring(vPlus43) .. ")")
  local vWithQ = T.soFValue(100, 105, 1/3)
  check(math.abs(vWithQ - (32 + 0.10 * (100 + 35 - 84))) < 1e-9,
    "F. explicit q=1/3 override uses anchor 84: 32 + 0.10 * (SP_eff - 84) (got " .. tostring(vWithQ) .. ")")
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
  check(baseSP > 0 and baseHeal == 0, "G. base SP margin positive and Healing margin 0 (T-01)")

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
  local S0_WORDS = {
    "Stamina", "Armor", "BonusArmor", "Defense", "Dodge", "Parry", "Block",
    "BlockChance", "Agility", "Strength",
  }
  for _, ctx in ipairs({ "leveling", "dungeon", "raid" }) do
    for _, w in ipairs(S0_WORDS) do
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

  -- AM1 pricing is reachable through the judge's fifth argument. (The S1
  -- shadow report that used to stand here was retired by S2 — card t_794d4051;
  -- the authority's own legs live in touchstone_s2_tank_authority_spec.)
  local function am1Totals48()
    local lv, rr = 48, 48 / 47
    return { level = lv, hpPerStamina = 15, tank = {
      hpMax = 15 * 190 * rr, armor = 3100 * rr, defense = 5 * lv,
      dodge = (75 * rr) / (20 * lv / 60), parry = 5, blockChance = 5,
      blockValue = 0.9 * lv, hpPerStamina = 15, level = lv } }
  end
  local spec48d = specFor("PALADIN", "prot", 48, "dungeon")
  local spOnly = T.judge({ SpellPower = 7 }, {}, spec48d, am1Totals48(), AM1)
  check(type(spOnly) == "table" and type(spOnly.margin) == "number"
    and spOnly.margin > 0,
    "H. T.judge under AM1 prices an SP-only pair (got "
      .. tostring(spOnly and spOnly.margin) .. ")")
  local spHeal = T.judge({ SpellPower = 7, Healing = 8, SpellDamage = 3 }, {},
    spec48d, am1Totals48(), AM1)
  check(type(spHeal) == "table" and type(spHeal.margin) == "number"
    and spHeal.margin > 0,
    "H. T.judge under AM1 prices the SP + Healing + SpellDamage pair")

  -- The real L48 tooltip pairs still move Intellect, which stays refused
  -- (design §2.4; spec §12.2).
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
  local resM, whyM, causeM = T.judge(candM, eqM, spec48d, am1Totals48(), AM1)
  local resC, whyC, causeC = T.judge(candC, eqC, spec48d, am1Totals48(), AM1)
  check(resM == nil and causeM == "moves_unpriced" and type(whyM) == "string",
    "H. real-tooltip Mantle still refuses under AM1 (Intellect), got "
      .. tostring(causeM) .. " / " .. tostring(whyM))
  check(resC == nil and causeC == "moves_unpriced" and type(whyC) == "string",
    "H. real-tooltip Cape still refuses under AM1 (Intellect), got "
      .. tostring(causeC) .. " / " .. tostring(whyC))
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

-- ── J. WARRIOR / BEAR zero columns (P1, card t_37ba809b) ─────────────────────
do
  -- J.1 Model review of the class-kit premises (AM1 §2.3; tank-rest §8.2).
  -- Every zero word is a claim with a premise in the client record; the shared
  -- 21 is restated for a bear where the paladin wording does not hold
  -- (FeralAttackPower for a bear is "melee damage only", not "feral forms only").
  local SHARED_PREMISE = {
    AttackPower = "no survival channel: damage dealt only [T] kit",
    RangedAttackPower = "no survival channel: ranged damage dealt only [T] kit",
    FeralAttackPower = "feral forms only (client tooltip wording) [T]",
    FirePower = "no Fire-school ability in the tank kit [T] kit",
    FrostPower = "no Frost-school ability in the tank kit [T] kit",
    ShadowPower = "no Shadow-school ability in the tank kit [T] kit",
    NaturePower = "no Nature-school ability in the tank kit [T] kit",
    ArcanePower = "no Arcane-school ability in the tank kit [T] kit",
    WandDps = "wand ranged damage only; no survival term [T]",
    Herbalism = "non-combat skill line [T]",
    Mining = "non-combat skill line [T]",
    Skinning = "non-combat skill line [T]",
    Fishing = "non-combat skill line [T]",
    Cooking = "non-combat skill line [T]",
    FirstAid = "non-combat skill line [T]",
    Enchanting = "non-combat skill line [T]",
    Alchemy = "non-combat skill line [T]",
    Blacksmithing = "non-combat skill line [T]",
    Leatherworking = "non-combat skill line [T]",
    Tailoring = "non-combat skill line [T]",
    Engineering = "non-combat skill line [T]",
  }
  local WAR_PREMISE = {}
  for w, p in pairs(SHARED_PREMISE) do WAR_PREMISE[w] = p end
  -- warrior restatements of the shared 21
  WAR_PREMISE.AttackPower = "melee swing/ability damage only; no damage-taken term [T] kit"
  WAR_PREMISE.RangedAttackPower = "ranged-weapon damage dealt only (bow/gun is not a survival channel) [T] kit"
  -- class-kit additions (AM1 §2.3)
  for _, w in ipairs({ "SpellPower", "HolyPower", "SpellDamage", "Healing" }) do
    WAR_PREMISE[w] = "no spell-damage ability in the Warrior tank kit; no SoF [T] kit"
  end
  for _, w in ipairs({ "Intellect", "Spirit", "MP5" }) do
    WAR_PREMISE[w] = "no mana pool: the warrior's resource is rage [T]"
  end
  local BEAR_PREMISE = {}
  for w, p in pairs(SHARED_PREMISE) do BEAR_PREMISE[w] = p end
  -- bear restatements of the shared 21
  BEAR_PREMISE.AttackPower = "attack power feeds melee damage only; no survival term (the threat stat) [T] kit"
  BEAR_PREMISE.RangedAttackPower = "no ranged weapon attack in the bear-form kit; damage dealt only [T] kit"
  BEAR_PREMISE.FeralAttackPower = "feral attack power feeds melee damage in feral forms only; no survival term (the threat stat) [T]"
  for _, w in ipairs({ "FirePower", "FrostPower", "ShadowPower", "NaturePower", "ArcanePower" }) do
    BEAR_PREMISE[w] = "no spell-damage ability in the bear-form kit; Faerie Fire deals no damage [T] kit"
  end
  -- class-kit additions (AM1 §2.3)
  for _, w in ipairs({ "SpellPower", "HolyPower", "SpellDamage", "Healing" }) do
    BEAR_PREMISE[w] = "no spell damage in form; no SoF [T] kit"
  end
  BEAR_PREMISE.Strength = "strPerBV = 0, canBlock = false: buys no block value; attack power is damage only [T]"
  BEAR_PREMISE.Parry = "canParry = false: a bear cannot parry [T] profile flag"
  BEAR_PREMISE.Block = "canBlock = false: a bear carries no shield and cannot block [T] profile flag"
  BEAR_PREMISE.BlockChance = "canBlock = false: a bear carries no shield and cannot block [T] profile flag"

  local function checkPremises(label, kitWords, premiseMap)
    local kitSet = {}
    for _, w in ipairs(kitWords) do kitSet[w] = true end
    local nKit, nPrem = 0, 0
    for _, w in ipairs(kitWords) do
      nKit = nKit + 1
      check(type(premiseMap[w]) == "string" and #premiseMap[w] > 8,
        "J. " .. label .. " zero word " .. w .. " carries a premise")
    end
    for w in pairs(premiseMap) do
      nPrem = nPrem + 1
      check(kitSet[w] == true, "J. " .. label .. " premise " .. w .. " belongs to a zero word")
    end
    return nKit, nPrem
  end
  local wk, wp = checkPremises("warrior", WAR_ZERO_WORDS, WAR_PREMISE)
  check(wk == 28 and wp == 28, "J. warrior zero list and premise table both 28 (got " .. wk .. "/" .. wp .. ")")
  local bk, bp = checkPremises("bear", BEAR_ZERO_WORDS, BEAR_PREMISE)
  check(bk == 29 and bp == 29, "J. bear zero list and premise table both 29 (got " .. bk .. "/" .. bp .. ")")

  -- The shipped Tank.lua comment block carries the class-kit premises.
  local tankPath = root .. "/MightiePack/Modules/Models/Tank.lua"
  local tf = assert(io.open(tankPath, "r"))
  local tankSrc = tf:read("*a")
  tf:close()
  for _, phrase in ipairs({
    "no mana pool: the warrior's resource is rage",
    "the Warrior tank kit [T] kit (no Seal of Fury term)",
    "ranged-weapon damage dealt only (a warrior may carry a",
    "no spell damage in form",
    "canParry = false",
    "canBlock = false",
    "strPerBV = 0 and canBlock = false",
    "attack power feeds melee damage only",
    "feral attack power feeds melee damage in feral forms",
    "Faerie Fire) deals no damage",
    "wand ranged damage only",
    "non-combat skill lines",
  }) do
    check(tankSrc:find(phrase, 1, true) ~= nil,
      "J. Tank.lua premises carry the phrase: " .. phrase)
  end

  -- J.2 The zero sets as the module exposes them (mutation: dropping one word
  -- reddens the key count and the per-word class pins in section A).
  local function countKeys(tbl)
    local n = 0
    for _ in pairs(tbl) do n = n + 1 end
    return n
  end
  check(type(T.ZERO_WARRIOR) == "table" and countKeys(T.ZERO_WARRIOR) == 28,
    "J. Tank.ZERO_WARRIOR has 28 keys (got " .. countKeys(T.ZERO_WARRIOR or {}) .. ")")
  check(type(T.ZERO_BEAR) == "table" and countKeys(T.ZERO_BEAR) == 29,
    "J. Tank.ZERO_BEAR has 29 keys (got " .. countKeys(T.ZERO_BEAR or {}) .. ")")
  for _, w in ipairs(WAR_ZERO_WORDS) do
    check(type(T.ZERO_WARRIOR) == "table" and T.ZERO_WARRIOR[w] == true,
      "J. ZERO_WARRIOR[" .. w .. "] is true")
  end
  for _, w in ipairs(BEAR_ZERO_WORDS) do
    check(type(T.ZERO_BEAR) == "table" and T.ZERO_BEAR[w] == true,
      "J. ZERO_BEAR[" .. w .. "] is true")
  end
  -- no `sof` for either class; the paladin sof set is untouched
  for _, key in ipairs(WAR_PROFILES) do
    check(T.SPEC_PROFILES.WARRIOR[key].sof == nil, "J. WARRIOR." .. key .. ".sof is nil")
    check(T.SPEC_PROFILES.WARRIOR[key].zero == T.ZERO_WARRIOR, "J. WARRIOR." .. key .. ".zero wired")
  end
  for _, key in ipairs(BEAR_PROFILES) do
    check(T.SPEC_PROFILES.DRUID[key].sof == nil, "J. DRUID." .. key .. ".sof is nil")
    check(T.SPEC_PROFILES.DRUID[key].zero == T.ZERO_BEAR, "J. DRUID." .. key .. ".zero wired")
  end
  for _, key in ipairs(PAL_PROFILES) do
    check(type(T.SPEC_PROFILES.PALADIN[key].sof) == "table", "J. PALADIN." .. key .. ".sof untouched")
    check(T.SPEC_PROFILES.PALADIN[key].zero ~= T.ZERO_WARRIOR
        and T.SPEC_PROFILES.PALADIN[key].zero ~= T.ZERO_BEAR,
      "J. PALADIN." .. key .. ".zero is the paladin table")
  end

  -- J.3 The 4-arg control grid: all 8 tank profiles x the 54-word vocabulary at
  -- L49 dungeon, mode omitted. Pinned to the base tree (origin/main 60f5f29;
  -- Tank.lua is byte-identical at 4827cc4): the P1 wiring changes nothing on
  -- the shipped call. The paladin { am1, unmeasured } grid is pinned to the
  -- base too: the paladin tables and the SoF path are untouched.
  local PROFILES8 = {
    { "PALADIN", "prot" }, { "PALADIN", "prot_defensive" }, { "PALADIN", "prot_offensive" },
    { "WARRIOR", "prot" }, { "WARRIOR", "prot_defensive" }, { "WARRIOR", "prot_offensive" },
    { "DRUID", "feral_bear" }, { "DRUID", "feral_bear_offensive" },
  }
  local function hashOf(s)
    local h = 7
    for i = 1, #s do h = (h * 31 + s:byte(i)) % 2147483647 end
    return h
  end
  local function gridLine(spec, i, w, mode)
    local r, why, cause = T.judge({ [w] = 5 }, {}, spec, tot49, mode)
    if type(r) == "table" then
      return ("TG\t%s\t%s\t%d\t%s\t%s\t%.9f\t%.9f\t%s\t%s\t%s"):format(
        spec.class, spec.weightsKey, i, w, tostring(r.state), r.margin, r.band,
        tostring(r.driving), tostring(r.bandSource), tostring(r.reason))
    end
    return ("TG\t%s\t%s\t%d\t%s\tnil\t%s\t%s"):format(
      spec.class, spec.weightsKey, i, w, tostring(cause), tostring(why))
  end
  local function buildGrid(mode, filterClass)
    local lines, cells = {}, 0
    for _, p in ipairs(PROFILES8) do
      if filterClass == nil or filterClass == p[1] then
        local spec = specFor(p[1], p[2], 49, "dungeon")
        for i, w in ipairs(vocab) do
          cells = cells + 1
          lines[#lines + 1] = gridLine(spec, i, w, mode)
        end
      end
    end
    return table.concat(lines, "\n"), cells
  end
  -- Re-pin (audit m-01 / Challenge #1): the 1e-12 epsilon floor on the two
  -- `spread > band` compares drops dust bandSources on the pure-EH words
  -- (Armor/BonusArmor/Stamina, indices 5/10/48). J4: 24 lines change, only
  -- bandSource -> nil (61448/436009303 -> 60630/880373388). PALMODE: 9 lines,
  -- only bandSource -> nil (26916/389392529 -> 26590/2073372270; the Windows
  -- base already read 26909/439226430). State, margin, band and driving are
  -- identical on every changed line.
  -- B3-29 re-pin: Bear delta multipliers (Dire Bear 4.6x armor, HotW +20% Stam at L49)
  -- move only the 2 DRUID bear rows in the 8x54 grid (len 60590, hash 607462785).
  -- Jan 2, 2027 owner ruling: HP5 moved to PRICED_SHIELD / PRICED_BEAR (8/3 HP5 rows).
  local J4_LEN, J4_HASH = 61230, 347129155
  -- Batch A (T-01): Healing -> ZERO and Tank.SOF re-based (84 / 32 / 0.10 / healConversion=0).
  -- Jan 2, 2027 owner ruling: HP5 moved from UNMEASURED_SHIELD to PRICED_SHIELD.
  local PALMODE_LEN, PALMODE_HASH = 26719, 1549980791
  local blob4, cells4 = buildGrid(nil)
  check(cells4 == 8 * 54,
    "J. the 4-arg control grid is 8 profiles x 54 words = 432 cells (got " .. cells4 .. ")")
  check(#blob4 == J4_LEN and hashOf(blob4) == J4_HASH,
    "J. the 4-arg control grid is the base snapshot (len " .. #blob4 .. " hash " .. hashOf(blob4)
      .. " vs " .. J4_LEN .. "/" .. J4_HASH .. ")")
  check(buildGrid({}) == blob4, "J. a {} fifth argument changes nothing on the control grid")
  check(buildGrid({ am1 = false }) == blob4, "J. { am1 = false } changes nothing on the control grid")
  check(buildGrid({ unmeasured = true }) == blob4,
    "J. { unmeasured = true } alone changes nothing on the control grid")
  local blobPalMode, cellsPal = buildGrid(AM1U, "PALADIN")
  check(cellsPal == 3 * 54, "J. the paladin { am1, unmeasured } grid is 3 x 54 = 162 cells")
  check(#blobPalMode == PALMODE_LEN and hashOf(blobPalMode) == PALMODE_HASH,
    "J. the paladin { am1, unmeasured } grid is the base snapshot (len " .. #blobPalMode
      .. " hash " .. hashOf(blobPalMode) .. " vs " .. PALMODE_LEN .. "/" .. PALMODE_HASH .. ")")

  -- J.4 Representative pairs per class (declared baseline, L49 dungeon, the S0
  -- reference sheet tot49): the zero table changes nothing a priced pair
  -- computes, makes a zero-only pair survival-neutral (margin 0), and never
  -- refuses a zero; the 4-arg path is unchanged.
  local function near(a, b, eps)
    return type(a) == "number" and type(b) == "number" and math.abs(a - b) <= eps
  end
  local function marginOf(cand, eq, spec, mode)
    local r = T.judge(cand, eq, spec, tot49, mode)
    return type(r) == "table" and r.margin or nil
  end
  local W = specFor("WARRIOR", "prot", 49, "dungeon")
  local B = specFor("DRUID", "feral_bear", 49, "dungeon")
  local P = specFor("PALADIN", "prot", 49, "dungeon")

  -- Warrior priced baseline: +15 Sta vs +5 Sta is +5.048% in dungeon on both
  -- paths; +100 Armor vs nothing is +1.255% on both paths.
  local wSta4 = marginOf({ Stamina = 15 }, { Stamina = 5 }, W, nil)
  local wStaA = marginOf({ Stamina = 15 }, { Stamina = 5 }, W, AM1)
  check(wSta4 ~= nil and near(wSta4 * 100, 5.0483, 0.002),
    "J. WARRIOR 4-arg +15 Sta vs +5 Sta +5.048% (got "
      .. string.format("%.4f", (wSta4 or 0) * 100) .. ")")
  check(wStaA ~= nil and wStaA == wSta4,
    "J. WARRIOR { am1 } leaves the priced Stamina margin byte-identical")
  local wArm4 = marginOf({ Armor = 100 }, {}, W, nil)
  local wArmA = marginOf({ Armor = 100 }, {}, W, AM1)
  check(wArm4 ~= nil and near(wArm4 * 100, 1.2552, 0.002),
    "J. WARRIOR 4-arg +100 Armor +1.255% (got "
      .. string.format("%.4f", (wArm4 or 0) * 100) .. ")")
  check(wArmA ~= nil and wArmA == wArm4,
    "J. WARRIOR { am1 } leaves the priced Armor margin byte-identical")

  local wAPr, wAPw, wAPc = T.judge({ AttackPower = 25 }, {}, W, tot49, AM1)
  check(type(wAPr) == "table" and wAPr.margin == 0 and wAPr.state == "SIDEGRADE"
      and wAPr.decisive == false and wAPr.ignored == nil and wAPr.bandSource == nil,
    "J. WARRIOR { am1 } +25 AttackPower is a declared zero: margin 0, SIDEGRADE, not refused (got "
      .. tostring(type(wAPr)) .. " why=" .. tostring(wAPw) .. " cause=" .. tostring(wAPc) .. ")")
  local wAP4r, _, wAP4c = T.judge({ AttackPower = 25 }, {}, W, tot49, nil)
  check(wAP4r == nil and wAP4c == "moves_unpriced",
    "J. WARRIOR 4-arg +25 AttackPower still refuses")
  local wSP = T.judge({ SpellPower = 10 }, {}, W, tot49, AM1)
  check(type(wSP) == "table" and wSP.margin == 0 and wSP.state == "SIDEGRADE"
      and wSP.decisive == false,
    "J. WARRIOR { am1 } +10 SpellPower is a zero (no SoF), not priced")
  check(type(wSP) == "table"
      and (type(wSP.bandSource) ~= "string" or not wSP.bandSource:find("SoF", 1, true)),
    "J. WARRIOR +10 SpellPower bandSource is not a SoF perturbation (got "
      .. tostring(wSP and wSP.bandSource) .. ")")
  local wSP4, _, wSP4c = T.judge({ SpellPower = 10 }, {}, W, tot49, nil)
  check(wSP4 == nil and wSP4c == "moves_unpriced",
    "J. WARRIOR 4-arg +10 SpellPower still refuses")
  local wMix = marginOf({ Armor = 100, AttackPower = 25 }, {}, W, AM1)
  check(wMix ~= nil and wMix == wArmA,
    "J. WARRIOR { am1 } Armor+AP == Armor alone (zero contributes 0)")
  local wIntA = marginOf({ Stamina = 15, Intellect = 10 }, { Stamina = 5 }, W, AM1)
  check(wIntA ~= nil and wIntA == wStaA,
    "J. WARRIOR { am1 } Sta+Int == Sta alone (Intellect declared zero)")
  local wIntM = T.judge({ Stamina = 15, Intellect = 10 }, { Stamina = 5 }, W, tot49, AM1U)
  check(type(wIntM) == "table" and type(wIntM.ignored) == "table" and #wIntM.ignored == 0,
    "J. WARRIOR { am1, unmeasured } Sta+Int names nothing (Intellect is zero, not unmeasured)")
  local wHitM = T.judge({ Hit = 10 }, {}, W, tot49, AM1U)
  check(type(wHitM) == "table" and wHitM.margin == 0 and wHitM.state == "SIDEGRADE"
      and type(wHitM.ignored) == "table" and wHitM.ignored[1] == "Hit",
    "J. WARRIOR { am1, unmeasured } +10 Hit is ignored and named (margin 0)")
  local wHitA, wHitAw, wHitAc = T.judge({ Hit = 10 }, {}, W, tot49, AM1)
  check(wHitA == nil and wHitAc == "moves_unpriced" and type(wHitAw) == "string"
      and wHitAw:find("Hit", 1, true) ~= nil,
    "J. WARRIOR { am1 } alone +10 Hit is refused naming Hit")

  -- Bear: B3-29 Dire Bear 4.6x armor & HotW 5/5 (+20% Stam) at L49;
  -- Strength / Parry / SpellPower remain declared zeros.
  local bStaA = marginOf({ Stamina = 15 }, { Stamina = 5 }, B, AM1)
  check(bStaA ~= nil and near(bStaA * 100, 6.0580, 0.002),
    "J. DRUID bear { am1 } +15 Sta vs +5 Sta +6.058% (got "
      .. string.format("%.4f", (bStaA or 0) * 100) .. ")")
  local bArmA = marginOf({ Armor = 100 }, {}, B, AM1)
  local bArm4 = marginOf({ Armor = 100 }, {}, B, nil)
  check(bArmA ~= nil and near(bArmA * 100, 5.7739, 0.002),
    "J. DRUID bear { am1 } +100 Armor +5.774% (got "
      .. string.format("%.4f", (bArmA or 0) * 100) .. ")")
  check(bArm4 ~= nil and bArmA == bArm4,
    "J. DRUID bear { am1 } leaves the priced Armor margin byte-identical")
  local bStrA = T.judge({ Strength = 15 }, {}, B, tot49, AM1)
  check(type(bStrA) == "table" and bStrA.margin == 0 and bStrA.state == "SIDEGRADE"
      and bStrA.decisive == false and bStrA.ignored == nil,
    "J. DRUID bear { am1 } +15 Strength is a declared zero (margin 0, not refused)")
  local bStr4, _, bStr4c = T.judge({ Strength = 15 }, {}, B, tot49, nil)
  check(bStr4 == nil and bStr4c == "moves_unpriced",
    "J. DRUID bear 4-arg +15 Strength still refuses (tank-rest §6.1 probe pair)")
  local bParA = T.judge({ Parry = 10 }, {}, B, tot49, AM1)
  check(type(bParA) == "table" and bParA.margin == 0 and bParA.state == "SIDEGRADE"
      and bParA.decisive == false,
    "J. DRUID bear { am1 } +10 Parry is a zero (canParry = false)")
  local bSP = T.judge({ SpellPower = 10 }, {}, B, tot49, AM1)
  check(type(bSP) == "table" and bSP.margin == 0 and bSP.state == "SIDEGRADE"
      and bSP.decisive == false,
    "J. DRUID bear { am1 } +10 SpellPower is a zero (no SoF)")
  local bSP4, _, bSP4c = T.judge({ SpellPower = 10 }, {}, B, tot49, nil)
  check(bSP4 == nil and bSP4c == "moves_unpriced",
    "J. DRUID bear 4-arg +10 SpellPower still refuses")
  local bMix = marginOf({ Armor = 100, Strength = 15 }, {}, B, AM1)
  check(bMix ~= nil and bMix == bArmA,
    "J. DRUID bear { am1 } Armor+Strength == Armor alone")
  local bSpiM = T.judge({ Armor = 100, Spirit = 5 }, {}, B, tot49, AM1U)
  check(type(bSpiM) == "table" and bSpiM.margin == bArmA and type(bSpiM.ignored) == "table"
      and #bSpiM.ignored == 1 and bSpiM.ignored[1] == "Spirit",
    "J. DRUID bear { am1, unmeasured } Armor+Spirit == Armor margin, Spirit named")
  local bIntM = T.judge({ Intellect = 10 }, {}, B, tot49, AM1U)
  check(type(bIntM) == "table" and bIntM.margin == 0 and bIntM.state == "SIDEGRADE"
      and type(bIntM.ignored) == "table" and bIntM.ignored[1] == "Intellect",
    "J. DRUID bear { am1, unmeasured } +10 Intellect is unmeasured (margin 0, named)")
  local bIntA, bIntAw, bIntAc = T.judge({ Intellect = 10 }, {}, B, tot49, AM1)
  check(bIntA == nil and bIntAc == "moves_unpriced" and type(bIntAw) == "string"
      and bIntAw:find("Intellect", 1, true) ~= nil,
    "J. DRUID bear { am1 } alone +10 Intellect is refused naming Intellect")
  local bHitM = T.judge({ Hit = 10 }, {}, B, tot49, AM1U)
  check(type(bHitM) == "table" and type(bHitM.ignored) == "table" and bHitM.ignored[1] == "Hit",
    "J. DRUID bear { am1, unmeasured } +10 Hit is unmeasured and named")
  -- Paladin contrast: the same SpellPower pair is priced through the SoF absorb.
  local pSP = T.judge({ SpellPower = 10 }, {}, P, tot49, AM1)
  check(type(pSP) == "table" and pSP.margin > 0 and pSP.driving == "absorb"
      and type(pSP.bandSource) == "string" and pSP.bandSource:find("SoF", 1, true) ~= nil,
    "J. PALADIN.prot { am1 } +10 SpellPower still prices through the SoF absorb")
  -- B4-01: absorbTerm uses the same ^ surviveWeight exponent as avoidTerm/blockTerm.
  -- Pure SpellPower changes only absorbTerm, so log(1 + margin) scales strictly
  -- with surviveWeight = 1 - ehWeight across profiles.
  local pDef = specFor("PALADIN", "prot_defensive", 49, "dungeon")
  local rDef = T.judge({ SpellPower = 20 }, {}, pDef, tot49, AM1)
  local rProt = T.judge({ SpellPower = 20 }, {}, P, tot49, AM1)
  check(type(rDef) == "table" and type(rProt) == "table" and rDef.margin > 0 and rProt.margin > 0,
    "B4-01: prot_defensive and prot AM1 judges return positive SpellPower margins")
  if type(rDef) == "table" and type(rProt) == "table" then
    local wRatio = (1 - T.SPEC_PROFILES.PALADIN.prot_defensive.ehWeight) / (1 - T.SPEC_PROFILES.PALADIN.prot.ehWeight)
    local mRatio = math.log(1 + rDef.margin) / math.log(1 + rProt.margin)
    check(math.abs(mRatio - wRatio) < 1e-6,
      "B4-01: absorb log-ratio scales exactly with surviveWeight = 1 - ehWeight (got "
        .. tostring(mRatio) .. " vs " .. tostring(wRatio) .. ")")
  end
end

if failed == 0 then
  print(string.format("am1_tank_survival_spec: %d check(s), 0 failed", checks))
  print("am1_tank_survival_spec: ok")
else
  print(string.format("am1_tank_survival_spec: %d of %d check(s) failed", failed, checks))
  os.exit(1)
end
