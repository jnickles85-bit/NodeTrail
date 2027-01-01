-- physical_role_priced_words_spec.lua — a stat the model cannot price for
-- THIS profile must refuse the pair, not price it at 0 (M9, Dec 14 2026).
--
-- RangedAttackPower, RangedDps and Expertise sat unconditionally in
-- PRICED_WORDS. But judge() ignores the ranged stats for a melee profile and
-- computeOutput() skips dExpPct for a ranged one (ranged attacks cannot be
-- dodged or parried), so in those profiles the pair passed checkPair, was
-- priced at 0, and returned a bogus SIDEGRADE at a 0% margin instead of
-- failing closed with moves_unpriced.
--
-- Strength deliberately STAYS priced for every profile including hunters:
-- real mail and leather drops carry incidental +Strength beside
-- +Agility/+Stamina, and apPerStr = 0 prices that honestly. C5 pins it so a
-- later pass cannot "fix" it into refusing real hunter upgrades.
--
-- Run from the repo root:  lua5.1 tests/physical_role_priced_words_spec.lua

local here = (arg and arg[0] or "tests/physical_role_priced_words_spec.lua")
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

_G.UnitLevel = function() return 60 end
assert(loadfile(TOUCH .. "Constants.lua"))()
assert(loadfile(TOUCH .. "Weights.lua"))()
assert(loadfile(TOUCH .. "ChestAdvisor/StatOrders.lua"))()
local V = assert(loadfile(TOUCH .. "ChestAdvisor/Verdict.lua"))()
_G.Verdict = V
_G.Arbitration = assert(loadfile(TOUCH .. "ChestAdvisor/Arbitration.lua"))()

local pkg = {}
local P = assert(loadfile(root .. "/MightiePack/Modules/Models/Physical.lua"))("MightiePack", pkg)
check(type(P) == "table" and type(P.judge) == "function", "setup: Physical model loads")

local function makeTotals(ap, wdps, crit, hit, exp, stats)
  return {
    level = 60, pool = 0, regenCasting = 0, crit = 5.0, bonusHealing = 0, bonusDamage = 0,
    haste = 0,
    stats = stats or { Strength = 320, Agility = 180, Stamina = 350, Intellect = 40,
      Spirit = 60, Armor = 4500 },
    physical = { attackPower = ap, weaponDps = wdps, crit = crit, hit = hit or 8,
      expertise = exp or 6.5, haste = 0, level = 60 },
  }
end

local WARRIOR = { class = "WARRIOR", weightsKey = "fury", context = "raid", level = 60,
  playerHitPercent = 9, playerWeaponSkill = 305 }
local ROGUE = { class = "ROGUE", weightsKey = "combat", context = "raid", level = 60,
  playerHitPercent = 9 }
local HUNTER = { class = "HUNTER", weightsKey = "beast_mastery", context = "raid", level = 60,
  playerHitPercent = 9 }
local FERAL = { class = "DRUID", weightsKey = "feral_cat", context = "raid", level = 60,
  playerHitPercent = 8, playerExpertisePercent = 6.5 }

local tw = makeTotals(1200, 60, 25, 9, 6.5)
local tr = makeTotals(1100, 58, 24, 9, 6.5)
local th = makeTotals(1050, 45, 22, 9, 0,
  { Strength = 60, Agility = 360, Stamina = 280, Intellect = 140, Spirit = 80, Armor = 3200 })
local tf = makeTotals(850, 48, 24, 8, 6.5)

-- ── A. Melee refuses the ranged stats ──────────────────────────────────
do
  local ok, res, why, cause = pcall(P.judge, { RangedAttackPower = 24 }, {}, WARRIOR, tw)
  check(ok, "A1. a melee RangedAttackPower pair does not raise")
  check(ok and res == nil, "A2. melee RangedAttackPower is refused, not judged (got "
    .. tostring(ok and res) .. ")")
  check(ok and cause == "moves_unpriced",
    "A3. the cause is moves_unpriced (got " .. tostring(ok and cause) .. ")")
  check(ok and type(why) == "string" and why:find("RangedAttackPower", 1, true) ~= nil,
    "A4. the reason names the word (got " .. tostring(ok and why) .. ")")

  local okD, resD, _, causeD = pcall(P.judge, { RangedDps = 10 }, {}, ROGUE, tr)
  check(okD and resD == nil and causeD == "moves_unpriced",
    "A5. melee RangedDps is refused (got " .. tostring(okD and resD) .. ", "
    .. tostring(okD and causeD) .. ")")

  local okM, resM, _, causeM = pcall(P.judge,
    { Strength = 10, RangedAttackPower = 24 }, {}, WARRIOR, tw)
  check(okM and resM == nil and causeM == "moves_unpriced",
    "A6. an unpriced word refuses a pair that also moves Strength (got "
    .. tostring(okM and resM) .. ")")
end

-- ── B. A hunter prices the ranged stats and refuses Expertise ──────────
do
  local ok, res, _, cause = pcall(P.judge, { RangedAttackPower = 24 }, { Agility = 10 }, HUNTER, th)
  check(ok and res ~= nil and cause ~= "moves_unpriced",
    "B1. a hunter's RangedAttackPower pair is judged (got " .. tostring(ok and res)
    .. ", " .. tostring(ok and cause) .. ")")

  local okD, resD, _, causeD = pcall(P.judge,
    { RangedDps = 10 }, { RangedAttackPower = 24 }, HUNTER, th)
  check(okD and resD ~= nil and causeD ~= "moves_unpriced",
    "B2. a hunter's RangedDps pair is judged (got " .. tostring(okD and resD) .. ")")

  local okE, resE, whyE, causeE = pcall(P.judge, { Expertise = 5 }, { Agility = 10 }, HUNTER, th)
  check(okE and resE == nil, "B3. a hunter's Expertise pair is refused (got "
    .. tostring(okE and resE) .. ")")
  check(okE and causeE == "moves_unpriced",
    "B4. the cause is moves_unpriced (got " .. tostring(okE and causeE) .. ")")
  check(okE and type(whyE) == "string" and whyE:find("Expertise", 1, true) ~= nil,
    "B5. the reason names Expertise (got " .. tostring(okE and whyE) .. ")")

  -- C5: incidental Strength on hunter gear must NOT refuse the pair. What the
  -- band then says (+15 Agi vs +10 Agi is +10 AP, which lands INSIDE the band
  -- and is correctly a SIDEGRADE) is the model's business — the pinned
  -- property here is that Strength does not make it unpriceable.
  local okS, resS, whyS, causeS = pcall(P.judge,
    { Agility = 15, Strength = 4 }, { Agility = 10 }, HUNTER, th)
  check(okS and causeS ~= "moves_unpriced",
    "B6. incidental +Strength still prices for a hunter (got " .. tostring(okS and causeS)
    .. ", " .. tostring(okS and whyS) .. ")")
  check(okS and type(resS) == "table", "B7. and the pair is judged, not refused (got "
    .. tostring(okS and resS) .. ")")

  -- A decisive gap: +30 Agi / +4 Str vs +10 Agi is +40 AP, clear of the band.
  local okU, resU, _, causeU = pcall(P.judge,
    { Agility = 30, Strength = 4 }, { Agility = 10 }, HUNTER, th)
  check(okU and causeU ~= "moves_unpriced", "B8. a decisive Strength-bearing pair is judged")
  check(okU and type(resU) == "table" and resU.state == "UPGRADE",
    "B9. +30 Agi / +4 Str vs +10 Agi resolves UPGRADE (got "
    .. tostring(okU and type(resU) == "table" and resU.state) .. ")")
end

-- ── C. The gates are role-shaped, not blanket refusals ─────────────────
do
  -- Feral Cat still prices its own FeralAttackPower …
  local okF, resF, _, causeF = pcall(P.judge,
    { FeralAttackPower = 40 }, { Agility = 10 }, FERAL, tf)
  check(okF and causeF ~= "moves_unpriced",
    "C1. a feral cat still prices FeralAttackPower (got " .. tostring(okF and causeF) .. ")")
  check(okF and resF ~= nil, "C2. and the pair is judged")

  -- … and refuses the ranged stats.
  local okR, resR, _, causeR = pcall(P.judge, { RangedAttackPower = 24 }, {}, FERAL, tf)
  check(okR and resR == nil and causeR == "moves_unpriced",
    "C3. a feral cat refuses RangedAttackPower")
  local okRp, resRp, _, causeRp = pcall(P.judge, { RangedDps = 10 }, {}, FERAL, tf)
  check(okRp and resRp == nil and causeRp == "moves_unpriced",
    "C4. a feral cat refuses RangedDps")

  -- A warrior keeps Expertise priced (melee can be dodged/parried) …
  local okE, resE, _, causeE = pcall(P.judge, { Expertise = 15 }, { Crit = 14 }, WARRIOR, tw)
  check(okE and causeE ~= "moves_unpriced",
    "C5. a warrior still prices Expertise (got " .. tostring(okE and causeE) .. ")")
  check(okE and resE ~= nil, "C6. and the pair is judged")

  -- … and refuses FeralAttackPower (the cat's own stat).
  local okFe, resFe, _, causeFe = pcall(P.judge,
    { FeralAttackPower = 40 }, {}, WARRIOR, tw)
  check(okFe and resFe == nil and causeFe == "moves_unpriced",
    "C7. a warrior refuses FeralAttackPower")

  -- B4-14: unified wordPricedForMode covers crossConfig and modeledWeapon consistently.
  local RET = { class = "PALADIN", weightsKey = "ret", level = 60, context = "raid" }
  local retProf = P.profileFor(RET)
  check(P.wordClass("WeaponDps", retProf, { crossConfig = true }) == "priced",
    "D1. crossConfig prices WeaponDps")
  check(P.wordClass("WeaponSpeed", retProf, { crossConfig = true }) == "priced",
    "D2. crossConfig prices WeaponSpeed")
  check(P.wordClass("SpellPower", retProf, { crossConfig = true }) == "priced",
    "D3. crossConfig prices Ret SpellPower")
  check(P.wordClass("HolyPower", retProf, { crossConfig = true }) == "priced",
    "D4. crossConfig prices Ret HolyPower")
  check(P.wordClass("WeaponDps", retProf, { modeledWeapon = true }) == "priced",
    "D5. modeledWeapon prices Ret WeaponDps even without unmeasured flag")
  check(P.wordClass("WeaponSpeed", retProf, { modeledWeapon = true }) == "priced",
    "D6. modeledWeapon prices Ret WeaponSpeed even without unmeasured flag")
  check(P.wordClass("SpellPower", retProf, { modeledWeapon = true, statStick = true }) == "priced",
    "D7. Ret SpellPower remains priced via wordPricedFor even on statStick")
  check(P.wordClass("WeaponDps", P.profileFor(WARRIOR), { modeledWeapon = true, statStick = true }) == "refused",
    "D8. Warrior statStick does not price WeaponDps")
end

if failed > 0 then
  io.stderr:write(tostring(failed) .. " of " .. tostring(checks) .. " check(s) failed\n")
  os.exit(1)
end
print("physical_role_priced_words_spec: ok (" .. tostring(checks) .. " checks)")
