-- physical_careful_aim_spec.lua — Careful Aim: Intellect is ranged attack
-- power for a Marksmanship hunter, so the Physical model must PRICE it for
-- that profile instead of naming it unmeasured (owner-raised Dec 20, 2026:
-- a +2 Agi / -3 Int bracer pair read "physical DPS +0.7%" with Intellect
-- listed as not measured, counting the Agi gain and none of the Int loss).
--
-- The conversion is baked at 5/5 (apPerInt = 1.0), the same assumption
-- Weights.lua's INT 0.65 carries, because the comparator sees no talents.
-- Scope is marksmanship ONLY: beast_mastery and survival keep Intellect
-- unmeasured (Survival x Careful Aim ruled NO CHANGE), and every other
-- class is untouched.
--
-- Run from the repo root:  lua5.1 tests/physical_careful_aim_spec.lua

local here = (arg and arg[0] or "tests/physical_careful_aim_spec.lua")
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

local MM = { class = "HUNTER", weightsKey = "marksmanship", context = "leveling", level = 60,
  playerHitPercent = 9 }
local BM = { class = "HUNTER", weightsKey = "beast_mastery", context = "leveling", level = 60,
  playerHitPercent = 9 }
local SV = { class = "HUNTER", weightsKey = "survival", context = "leveling", level = 60,
  playerHitPercent = 9 }
local SV_CA = { class = "HUNTER", weightsKey = "survival", context = "leveling", level = 60,
  playerHitPercent = 9, carefulAimRank = 5 }

local function hunterTotals()
  return {
    level = 60, pool = 0, regenCasting = 0, crit = 5.0, bonusHealing = 0, bonusDamage = 0,
    haste = 0,
    stats = { Strength = 60, Agility = 360, Stamina = 280, Intellect = 140,
      Spirit = 80, Armor = 3200 },
    physical = { attackPower = 1050, weaponDps = 45, crit = 22, hit = 9,
      expertise = 0, haste = 0, level = 60 },
  }
end

local profMM = P.SPEC_PROFILES.HUNTER.marksmanship
local profBM = P.SPEC_PROFILES.HUNTER.beast_mastery
local profSV = P.SPEC_PROFILES.HUNTER.survival
local profArms = P.SPEC_PROFILES.WARRIOR.arms
local UNMEAS = { unmeasured = true }

-- ── A. Profile shape ────────────────────────────────────────────────────
check(profMM.apPerInt == 1.0, "A1. marksmanship carries apPerInt = 1.0 (5/5 Careful Aim)")
check(profBM.apPerInt == 1.0, "A2. beast_mastery carries apPerInt = 1.0 (B3-12: 5/5 Careful Aim)")
check(profSV.apPerInt == nil, "A3. survival carries no default apPerInt (unmeasured unless carefulAimRank > 0)")

-- ── B. Word classification ──────────────────────────────────────────────
check(P.wordClass("Intellect", profMM, UNMEAS) == "priced",
  "B1. Intellect is priced for marksmanship")
check(P.wordClass("Intellect", profBM, UNMEAS) == "priced",
  "B2. Intellect is priced for beast_mastery (B3-12)")
check(P.wordClass("Intellect", profSV, UNMEAS) == "unmeasured",
  "B3. Intellect stays unmeasured for survival without carefulAimRank")
check(P.wordClass("Intellect", profArms, UNMEAS) == "unmeasured",
  "B4. Intellect stays unmeasured for a melee profile")

-- ── C. Judging: Intellect moves the MM margin 1:1 with Ranged AP ────────
do
  local th = hunterTotals()
  local okI, resI = pcall(P.judge, { Intellect = 30 }, {}, MM, th)
  check(okI and resI ~= nil and resI.margin > 0,
    "C1. MM: +30 Intellect alone is judged and positive (got "
    .. tostring(okI and resI and resI.margin) .. ")")
  local okR, resR = pcall(P.judge, { RangedAttackPower = 30 }, {}, MM, th)
  check(okR and resR ~= nil, "C2. MM: +30 RangedAttackPower is judged")
  check(okI and okR and resI ~= nil and resR ~= nil
    and math.abs(resI.margin - resR.margin) < 1e-9,
    "C3. MM: +30 Intellect margins exactly +30 RangedAttackPower (1 Int = 1 RAP at 5/5)")
  local okL, resL = pcall(P.judge, {}, { Intellect = 30 }, MM, th)
  check(okL and resL ~= nil and resL.margin < 0,
    "C4. MM: losing 30 Intellect is judged and negative")
end

-- ── D. Beast Mastery prices Intellect; Survival stays unmeasured unless carefulAimRank > 0 ──
do
  local th = hunterTotals()
  local okB, resB = pcall(P.judge, { Intellect = 30 }, {}, BM, th)
  check(okB and resB ~= nil and resB.margin > 0,
    "D1. beast_mastery prices Intellect (+30 Int positive, got "
    .. tostring(okB and resB and resB.margin) .. ")")
  local okBR, resBR = pcall(P.judge, { RangedAttackPower = 30 }, {}, BM, th)
  check(okB and okBR and resB ~= nil and resBR ~= nil
    and math.abs(resB.margin - resBR.margin) < 1e-9,
    "D1b. beast_mastery: +30 Int margins exactly +30 RangedAttackPower")
  local okS, resS, _, causeS = pcall(P.judge, { Intellect = 30 }, {}, SV, th)
  check(okS and resS == nil and causeS == "moves_unpriced",
    "D2. survival still refuses an Intellect-only pair without carefulAimRank (got "
    .. tostring(okS and causeS) .. ")")
  local okSC, resSC = pcall(P.judge, { Intellect = 30 }, {}, SV_CA, th)
  check(okSC and resSC ~= nil and resSC.margin > 0,
    "D3. survival with carefulAimRank = 5 prices Intellect positive")
end

-- ── E. The owner's pair (S3 authority mode) ─────────────────────────────
-- Forest Leather Bracers (37 Armor, +5 Agi) vs Superior Bracers of the
-- Falcon (38 Armor, +3 Agi, +3 Int): the Int loss must be priced for MM and BM
-- (only Armor stays on the ignored tail) while SV (no carefulAimRank) keeps
-- Intellect on the ignored tail.
do
  local th = hunterTotals()
  local cand = { Agility = 5, Armor = 37 }
  local eq = { Agility = 3, Intellect = 3, Armor = 38 }
  local okM, resM = pcall(P.judge, cand, eq, MM, th, UNMEAS)
  check(okM and resM ~= nil, "E1. MM: the bracer pair is judged under authority mode")
  local ignM = {}
  if okM and resM and type(resM.ignored) == "table" then
    for _, w in ipairs(resM.ignored) do ignM[w] = true end
  end
  check(ignM.Armor == true, "E2. MM: Armor is still named unmeasured")
  check(ignM.Intellect == nil, "E3. MM: Intellect is NO LONGER named unmeasured")
  local okB, resB = pcall(P.judge, cand, eq, BM, th, UNMEAS)
  local ignB = {}
  if okB and resB and type(resB.ignored) == "table" then
    for _, w in ipairs(resB.ignored) do ignB[w] = true end
  end
  check(okB and resB ~= nil and ignB.Intellect == nil,
    "E4. BM: Intellect is now priced (not named unmeasured)")
  local okS, resS = pcall(P.judge, cand, eq, SV, th, UNMEAS)
  local ignS = {}
  if okS and resS and type(resS.ignored) == "table" then
    for _, w in ipairs(resS.ignored) do ignS[w] = true end
  end
  check(okS and resS ~= nil and ignS.Intellect == true,
    "E4b. SV: the same pair still names Intellect unmeasured without carefulAimRank")
  local okN, resN = pcall(P.judge, { Agility = 5 }, { Agility = 3 }, MM, th, UNMEAS)
  check(okM and okN and resM ~= nil and resN ~= nil and resM.margin < resN.margin,
    "E6. MM: the pair margins below the same pair with no Intellect move")
end

io.stdout:write(string.format("physical_careful_aim_spec: %d checks, %d failed\n", checks, failed))
os.exit(failed == 0 and 0 or 1)
