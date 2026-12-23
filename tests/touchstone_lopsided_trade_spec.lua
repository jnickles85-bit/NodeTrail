-- A LOPSIDED TRADE IS A DOWNGRADE (fk/healer-spellpower-fold, Mightie, Nov 29).
--
-- His level-14 Restoration druid hovered Spiked Club of the Owl (Two-Hand Mace,
-- 9.0 DPS, +2 Intellect, +2 Spirit, req 8) while wearing Staff of Orgrimmar
-- (11.8 DPS, +6 Agility, +6 Intellect, "Increases damage and healing done by
-- magical spells and effects by up to 18"). It read "Trade-off: +2 Spirit vs
-- -4 Intellect". His words: "this shouldnt be a trade off in my opinion, way to
-- much is lost overall for the gain of the spirit. should be a downgrade", and
-- "with any role something like this shouldnt be considered. Way to many stat
-- losses".
--
-- Two causes, two fixes:
--   1. The staff's 18 reads as Spell Power, and the Wowhead Resto list names
--      only Healing Power, so the 18 counted for nothing. Spell Power heals:
--      a profile that ranks Healing Power but not Spell Power now counts it
--      as Healing Power (Verdict.foldSpellPowerIntoHealing), in the tier walk
--      and in the healer model.
--   2. For every role: when the first changed ranked tier is a gain but the
--      ranked losses are at least Verdict.LOPSIDED_LOSS_RATIO (2) times the
--      ranked gains, in the minor-loss rule's points, the answer is Downgrade.
--
-- Run from the repo root:  lua5.1 tests/touchstone_lopsided_trade_spec.lua

local here = (arg and arg[0] or "tests/touchstone_lopsided_trade_spec.lua"):match("^(.*)[/\\][^/\\]*$") or "."
local root = here:gsub("[/\\]tests$", "")
if root == "tests" then root = "." end
local TOUCH = root .. "/MightiePack/Modules/Touchstone/"

local failed = 0
local function check(cond, msg)
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

_G.UnitLevel = function() return 14 end
local V = assert(loadfile(TOUCH .. "ChestAdvisor/Verdict.lua"))()
_G.Verdict = V
_G.Arbitration = assert(loadfile(TOUCH .. "ChestAdvisor/Arbitration.lua"))()
check(type(V) == "table" and type(_G.Arbitration) == "table", "Verdict and Arbitration load")

local STAFF = { "Staff of Orgrimmar", "Soulbound", "Two-Hand  Staff", "31 - 47 Damage  Speed 3.30",
  "(11.8 damage per second)", "+6 Agility", "+6 Intellect",
  "Equip: Increases damage and healing done by magical spells and effects by up to 18." }
local CLUB = { "Spiked Club of the Owl", "Binds when equipped", "Two-Hand  Mace", "22 - 34 Damage  Speed 3.10",
  "(9.0 damage per second)", "+2 Intellect", "+2 Spirit", "Requires Level 8" }
-- The druid's measured numbers, so the healer model can be asked.
local TOTALS = { pool = 600, regenCasting = 2, crit = 3, bonusHealing = 18, level = 14, regenMeasured = true,
  spell = { id = 5185, name = "Healing Touch", rank = 2, cost = 55, castTimeMs = 2000 },
  stats = { Intellect = 40, Spirit = 45, Armor = 100 } }

local function spec(class, key, ctx, extra)
  local s = { class = class, weightsKey = key, level = 14, context = ctx }
  for k, v in pairs(extra or {}) do s[k] = v end
  return s
end
local RESTO_EXTRA = { role = "spell", clientRole = "HEALER", profileSource = "talents",
  talentTree = "Restoration", order = V.classRoleOrder("DRUID", "spell") }

-- RE-PINNED (combined spell-line fix, Dec 2026): the staff's combined
-- sentence lands split -- Healing 18 with SpellDamage 18 -- where it used
-- to land whole as 18 Spell Power. The fold legs below still feed genuine
-- SpellPower tables by hand: that word still exists (the client read
-- mints it); it just no longer arrives from this sentence.
local staffStats = V.statTable(STAFF, "worn")
check(staffStats.Healing == 18 and staffStats.SpellDamage == 18
  and staffStats.SpellPower == nil,
  "the staff's heals-too line reads split: 18 Healing, 18 Spell Damage")

-- ---- 1. The exact pair, Restoration, both contexts, with and without totals --
for _, ctx in ipairs({ "leveling", "dungeon" }) do
  for _, tot in ipairs({ false, true }) do
    local v, r = V.compareWeapon(CLUB, STAFF, true, spec("DRUID", "resto", ctx, RESTO_EXTRA), true, nil, nil,
      tot and TOTALS or nil)
    local tag = "Resto " .. ctx .. (tot and " with totals" or " without totals")
    check(v == "NOT_UPGRADE", tag .. ": the club is a Downgrade (got " .. tostring(v) .. ": " .. tostring(r) .. ")")
    check(type(r) == "string" and r:find("Trade-off", 1, true) == nil and r:find("not asked", 1, true) == nil,
      tag .. ": no Trade-off and no 'not asked' text (got " .. tostring(r) .. ")")
  end
end
local _, rDung = V.compareWeapon(CLUB, STAFF, true, spec("DRUID", "resto", "dungeon", RESTO_EXTRA), true)
check(rDung == "decided by Healing Power [Restoration (talents)]",
  "Resto dungeon: the staff's Spell Power counts as Healing Power (got " .. tostring(rDung) .. ")")

-- ---- 2. The exact pair under a caster, a melee and a tank -------------------
local ROLES = {
  { "caster (Frost Mage)", "MAGE", "frost" },
  { "caster (Balance Druid)", "DRUID", "balance" },
  { "melee (Retribution Paladin)", "PALADIN", "ret" },
  { "melee (Arms Warrior)", "WARRIOR", "arms" },
  { "tank (Protection Warrior)", "WARRIOR", "prot" },
  { "tank (Feral Bear)", "DRUID", "feral_bear" },
}
for _, row in ipairs(ROLES) do
  for _, ctx in ipairs({ "leveling", "dungeon" }) do
    local v, r = V.compareWeapon(CLUB, STAFF, true, spec(row[2], row[3], ctx), true)
    check(v == "NOT_UPGRADE", row[1] .. " " .. ctx .. ": the club is a Downgrade (got "
      .. tostring(v) .. ": " .. tostring(r) .. ")")
  end
end

-- ---- 3. The rule itself: the pair's stats without the Spell Power line -----
-- The rule is arithmetic on tier weights. RE-PINNED (Jeremy, Dec 13, 2026): the
-- owner healer order puts Spirit at tier 2 and Intellect at tier 6 of 7 (it used
-- to be 4 and 5), so the gap widened from one position to four and the old
-- 2-points-gained-against-4-lost pair now falls under 1.5x and reads a plain
-- Trade-off. The pair below keeps the rule's shape — a small gain against losses
-- past 1.5x — at the size the new gap needs. The retired pair is pinned as the
-- Trade-off it now is, so the coverage change is on the record, not glossed.
local RESTO_END = spec("DRUID", "resto", "dungeon", RESTO_EXTRA)
local pEnd = V.profileFor(RESTO_END)
local v, r, d = V.orderVerdict({ Spirit = 2 }, { Intellect = 12 }, RESTO_END, nil, pEnd)
check(v == "NOT_UPGRADE", "Resto: +2 Spirit vs -12 Intellect is a Downgrade (got " .. tostring(v) .. ")")
check(r == "decided by Intellect [Restoration (talents)] — loses much more than it gains (+Spirit vs −Intellect)",
  "Resto: the reason names the biggest loss and both sides (got " .. tostring(r) .. ")")
-- Tier-weighted (7 tiers): Spirit tier 2 (6/7), Intellect tier 6 (2/7).
check(type(d) == "table" and type(d.lopsided) == "table"
    and math.abs(d.lopsided.gained - 12 / 7) < 1e-9 and math.abs(d.lopsided.lost - 24 / 7) < 1e-9,
  "the detail carries the tier-weighted points (12/7 vs 24/7)")
v = V.orderVerdict({ Spirit = 3 }, { Intellect = 1 }, RESTO_END, nil, pEnd)
check(v == "TRADE_OFF", "Resto: +3 Spirit vs -1 Intellect stays a Trade-off (got " .. tostring(v) .. ")")
v = V.orderVerdict({ Spirit = 2 }, { Intellect = 3 }, RESTO_END, nil, pEnd)
check(v == "TRADE_OFF", "Resto: +2 Spirit vs -3 Intellect (under 1.5x) stays a Trade-off (got " .. tostring(v) .. ")")
v = V.orderVerdict({ Intellect = 2, Spirit = 2 }, { Intellect = 6, Agility = 6 }, RESTO_END, nil, pEnd)
check(v == "TRADE_OFF",
  "Resto: the pre-reorder pair (+2 Spirit vs -4 Intellect) now falls under 1.5x on the owner "
    .. "healer order and reads a Trade-off (got " .. tostring(v) .. ")")

-- ---- 4. The rule under a caster, a melee and a tank -------------------------
local CASES = {
  -- label, spec, lopsided pair (cand, worn), close pair (cand, worn)
  { "caster (Frost Mage)", spec("MAGE", "frost", "dungeon"),
    { Intellect = 2 }, { Spirit = 6, Stamina = 6 }, { Intellect = 3 }, { Spirit = 2 } },
  { "melee (Retribution Paladin)", spec("PALADIN", "ret", "dungeon"),
    { Strength = 1 }, { Agility = 3, Intellect = 2 }, { Strength = 2 }, { Agility = 3 } },
  -- The tank leg trades Agility, not Stamina: Stamina is Protection's
  -- top stat, so a Stamina pair is decided by the top-stat rollout
  -- (Nov 30, 2026) before the ratio is ever consulted. (Crit would not
  -- do either: rating stats are not point words.) Agility (position 6,
  -- 8/13) against Strength (8, 6/13) and Block (7, 7/13).
  { "tank (Protection Warrior)", spec("WARRIOR", "prot", "dungeon"),
    { Agility = 1 }, { Strength = 4, Block = 4 }, { Agility = 3 }, { Strength = 4 } },
}
for _, c in ipairs(CASES) do
  local prof = V.profileFor(c[2])
  local lv, lr = V.orderVerdict(c[3], c[4], c[2], nil, prof)
  check(lv == "NOT_UPGRADE" and type(lr) == "string" and lr:find("loses much more than it gains", 1, true),
    c[1] .. ": a small gain for many losses is a Downgrade (got " .. tostring(lv) .. ": " .. tostring(lr) .. ")")
  local cv, cr = V.orderVerdict(c[5], c[6], c[2], nil, prof)
  check(cv == "TRADE_OFF", c[1] .. ": a close trade stays a Trade-off (got " .. tostring(cv) .. ": " .. tostring(cr) .. ")")
  -- Off switch: without the ratio the lopsided pair is the old Trade-off.
  local saved = V.LOPSIDED_LOSS_RATIO
  V.LOPSIDED_LOSS_RATIO = nil
  local ov = V.orderVerdict(c[3], c[4], c[2], nil, prof)
  V.LOPSIDED_LOSS_RATIO = saved
  check(ov == "TRADE_OFF", c[1] .. ": the rule is what changes it (got " .. tostring(ov) .. " with it off)")
end

-- ---- 5. Units the points cannot compare stay out ----------------------------
local RET = spec("PALADIN", "ret", "dungeon")
local pRet = V.profileFor(RET)
v = V.orderVerdict({ Hit = 10 }, { Strength = 20 }, RET, nil, pRet)
check(v == "TRADE_OFF", "a Hit rating gain is not called small against Strength (got " .. tostring(v) .. ")")
v = V.orderVerdict({ WeaponDps = 5 }, { Strength = 18 }, RET, nil, pRet)
check(v == "UPGRADE", "a Weapon DPS gain now DECIDES: the owner-adopted placement (Jeremy, "
  .. "Dec 13, 2026) ranks Weapon DPS at tier 3, above Strength, so the lopsided rule never "
  .. "reaches it (got " .. tostring(v) .. ")")
-- Armor is not counted as points. This runs on a fixture: on Protection's
-- own list the only flat gain above the Armor tier is Stamina, and a
-- Stamina pair is the top-stat rollout's case now. Fixture positions:
-- Strength 3/4, Agility 2/4 — 9/4 gained, 8/4 lost; the 300 Armor would
-- swamp the count if it were scored.
local ARMOR_T = { name = "Armor points", kind = "order", tiers = {
  { name = "Spirit", stats = { "Spirit" } },
  { name = "Strength", stats = { "Strength" } },
  { name = "Agility", stats = { "Agility" } },
  { name = "Armor", stats = { "Armor" } },
} }
v = V.orderVerdict({ Strength = 3 }, { Agility = 4, Armor = 300 }, nil, nil, ARMOR_T)
check(v == "TRADE_OFF", "Armor is not counted as points, so +3 Strength vs -4 Agility -300 Armor stays a Trade-off (got "
  .. tostring(v) .. ")")

-- ---- 6. It never touches a forgiven minor loss (#69) -------------------------
v = V.orderVerdict({ Spirit = 3 }, { Stamina = 3 }, RESTO_END, nil, pEnd)
check(v == "UPGRADE", "+3 Spirit vs -3 Stamina is still the minor-loss Upgrade (got " .. tostring(v) .. ")")

-- ---- 7. The fold helpers ----------------------------------------------------
check(V.healingAbsorbsSpellPower(pEnd) == true, "Resto endgame ranks Healing Power only, so it folds")
-- Since FIN-11 Resto's leveling list is the doc's Restoration line, which
-- ranks Healing Power and no Spell Damage, so it folds like the endgame list.
-- A list ranking both is the BOTH fixture below.
check(V.healingAbsorbsSpellPower(V.profileFor(spec("DRUID", "resto", "leveling", RESTO_EXTRA))) == true,
  "Resto leveling ranks Healing Power only, so it folds")
check(V.healingAbsorbsSpellPower(pRet) == false, "Retribution does not fold")
-- A list that ranks BOTH Healing and Spell Power keeps them apart: no fold, and
-- outside a healing evaluation Spell Power is not healing (Review on f06cb08).
do
  local BOTH = { name = "Both", kind = "order", tiers = {
    { name = "Spell Power", stats = { "SpellPower" } }, { name = "Healing Power", stats = { "Healing" } },
    { name = "Intellect", stats = { "Intellect" } } } }
  check(V.healingAbsorbsSpellPower(BOTH) == false, "a list ranking Healing and Spell Power does not fold")
  local savedPF = V.profileFor
  V.profileFor = function() return BOTH end
  local nonHealer = spec("MAGE", "frost", "dungeon")
  local okNo = V.spellPowerHealsFor(nonHealer) == false
  V.profileFor = savedPF
  check(okNo, "spellPowerHealsFor is false for a list ranking both, outside a healing evaluation")
  -- The true cases: a list ranking Healing only, and a healing evaluation.
  -- A Resto spec with no healer role recorded: only the list makes it true.
  local restoEnd = spec("DRUID", "resto", "dungeon", { recordedRole = "melee" })
  restoEnd.level = 60
  check(V.healingContext(restoEnd) == false and V.spellPowerHealsFor(restoEnd) == true,
    "spellPowerHealsFor is true on Resto's Healing-only list, outside a healing evaluation")
  local savedHC = V.healingContext
  V.profileFor = function() return BOTH end
  V.healingContext = function() return true end
  local okYes = V.spellPowerHealsFor(nonHealer) == true
  V.healingContext = savedHC
  V.profileFor = savedPF
  check(okYes, "spellPowerHealsFor is true in a healing evaluation even on a list ranking both")
  local bv, _, bd = V.orderVerdict({ SpellPower = 4 }, { Healing = 4 }, nil, nil, BOTH)
  -- Folded, +4 Spell Power vs -4 Healing would cancel to no change; kept
  -- apart, Spell Power stays at its own tier, and since the top-stat
  -- rollout (Nov 30, 2026) the Healing loss below it is set aside: an
  -- Upgrade decided by Spell Power. (Before the rollout this read
  -- Trade-off, decided by Spell Power — the decider is the fold proof.)
  check(bv == "UPGRADE" and type(bd) == "table" and bd.decidedBy == "Spell Power",
    "with both ranked, Spell Power stays at its own tier (got " .. tostring(bv) .. ", "
      .. tostring(type(bd) == "table" and bd.decidedBy) .. ")")
end
local f = V.foldSpellPowerIntoHealing({ SpellPower = 18, Intellect = 6 })
check(f.SpellPower == nil and f.Healing == 18 and f.Intellect == 6, "the fold moves Spell Power into Healing Power")

-- ---- 8. Review on 16cc41e: Spell Power is healing only for a healer ---------
-- A caster's armor Trade-off with totals must not reach the healer model, and
-- the model must not price a caster's Spell Power as healing.
-- Measured totals the model can price (a Holy Light record), so a caster that
-- reached the model would get a healing answer: Review saw "UPGRADE: Leveling
-- healing" for exactly this pair on 16cc41e.
local CASTER_TOTALS = { pool = 2060, regenCasting = 5.5885, crit = 6.38, bonusHealing = 36, level = 34,
  regenMeasured = true, spell = { id = 19939, name = "Holy Light", rank = 5, cost = 190, castTimeMs = 2500 },
  stats = { Intellect = 101, Spirit = 80 } }
local arbCalls = 0
local realJudge = _G.Arbitration.judge
_G.Arbitration.judge = function(...) arbCalls = arbCalls + 1; return realJudge(...) end
-- The expected strict verdict differs by spec since the top-stat
-- rollout (Nov 30, 2026). Since FIN-11 every caster's leveling list is its
-- doc line (Hit > Spell Power > ...) and Hit carries the 4% cap, so Spell
-- Power is the top uncapped tier: +12 Spell Power vs -5 Intellect is an
-- Upgrade at the strict layer for Frost and Destruction alike. The Trade-off
-- leg keeps a caster Trade-off with totals in the test: +1% spell hit vs -12
-- Spell Power on Frost (Hit first, Spell Power lost). None reaches the
-- healer model, which is this section's point, and no reason talks about
-- healing.
local SP12 = "Equip: Increases damage and healing done by magical spells and effects by up to 12."
local SP_PAIR = { { "Cand", "Chest Cloth", "40 Armor", SP12 }, { "Worn", "Chest Cloth", "40 Armor", "+5 Intellect" },
  "+12 Spell Power vs -5 Intellect" }
local HIT_PAIR = { { "Cand", "Chest Cloth", "40 Armor", "Equip: Improves your chance to hit with spells by 1%." },
  { "Worn", "Chest Cloth", "40 Armor", SP12 }, "+1% spell hit vs -12 Spell Power" }
for _, row in ipairs({
  { "Frost Mage", "MAGE", "frost", "UPGRADE", SP_PAIR },
  { "Destruction Warlock", "WARLOCK", "destruction", "UPGRADE", SP_PAIR },
  { "Frost Mage", "MAGE", "frost", "TRADE_OFF", HIT_PAIR },
}) do
  local cs = spec(row[2], row[3], "leveling", { role = "spell", clientRole = "DAMAGER" })
  cs.level = 34
  check(V.spellPowerHealsFor(cs) == false, row[1] .. ": Spell Power is not healing")
  check(V.healerModelFor(cs) == false, row[1] .. ": not a healer-model spec")
  arbCalls = 0
  local pair = row[5]
  local av, ar, ad = V.evaluate({ canUse = true, line = pair[1] }, { line = pair[2] }, cs, nil, nil, CASTER_TOTALS)
  check(av == row[4], row[1] .. ": " .. pair[3] .. " with totals reads " .. row[4] .. " (got "
    .. tostring(av) .. ": " .. tostring(ar) .. ")")
  check(arbCalls == 0 and not (type(ad) == "table" and ad.arbitration),
    row[1] .. ": the healer model is never asked (asked " .. arbCalls .. ")")
  check(type(ar) == "string" and ar:lower():find("heal", 1, true) == nil,
    row[1] .. ": nothing about healing in the reason (got " .. tostring(ar) .. ")")
end
-- Verdict.arbitrate called directly for a caster keeps the model's refusal.
do
  local cs = spec("MAGE", "frost", "leveling", { role = "spell", clientRole = "DAMAGER" })
  local fv, _, fd = V.arbitrate({ SpellPower = 12 }, { Intellect = 5 }, cs, CASTER_TOTALS)
  check(fv == nil and type(fd) == "table" and fd.declined == true,
    "a caster's Spell Power pair is still declined by the model, not priced as healing")
end
_G.Arbitration.judge = realJudge

-- ---- 9. Only when the first changed ranked tier is a gain -------------------
local FROST = spec("MAGE", "frost", "dungeon")
local pFrost = V.profileFor(FROST)
v, r = V.orderVerdict({ SpellPower = 1 }, { FrostPower = 3 }, FROST, nil, pFrost)
check(v == "TRADE_OFF" and type(r) == "string" and r:find("loses much more", 1, true) == nil,
  "an intra-tier conflict (+1 Spell Power vs -3 Frost Damage) is not a lopsided Downgrade (got "
    .. tostring(v) .. ": " .. tostring(r) .. ")")

-- ---- 10. A caster Spell Power lopsided case --------------------------------
-- RE-PINNED (Jeremy, Dec 13, 2026): the owner caster order ranks the spell line
-- second on every caster, so a Spell Power gain is a top-tier gain and the
-- top-stat rule forgives the losses before the ratio is consulted — no lopsided
-- pair is constructible on a caster board any more. The leg moves to Shadow
-- Priest, where the walk still defers the pair and the ratio decides it.
local SHADOW_T = spec("PRIEST", "shadow", "dungeon")
local pShadow = V.profileFor(SHADOW_T)
v, r, d = V.orderVerdict({ SpellPower = 2 }, { Intellect = 5, Spirit = 3 }, SHADOW_T, nil, pShadow)
check(v == "NOT_UPGRADE" and type(r) == "string" and r:find("loses much more than it gains", 1, true),
  "Shadow: +2 Spell Power vs -5 Intellect -3 Spirit is a lopsided Downgrade (got " .. tostring(v) .. ": " .. tostring(r) .. ")")
-- Shadow Dungeon, 7 positions since Dec 22, 2026 (Priest PR 2 retired the
-- Spell Penetration tier): spell power tier 3 (5/7), Intellect 5 (3/7),
-- Spirit 6 (2/7). The weights are the same numerators over the smaller N —
-- the tier-renumbering mechanism, measured on the new board.
check(type(d) == "table" and type(d.lopsided) == "table"
    and math.abs(d.lopsided.gained - 10 / 7) < 1e-9 and math.abs(d.lopsided.lost - 21 / 7) < 1e-9,
  "Shadow: 10/7 gained, 21/7 lost")
v = V.orderVerdict({ SpellPower = 3 }, { Intellect = 5 }, SHADOW_T, nil, pShadow)
check(v == "TRADE_OFF", "Shadow: +3 Spell Power vs -5 Intellect stays a Trade-off (got " .. tostring(v) .. ")")

-- ---- 11. A stat in two windows on the loss side -----------------------------
-- A word named by two tiers is counted once. The gain is Agility, not
-- the fixture's top tier: a Stamina pair would be decided by the
-- top-stat rollout (Nov 30, 2026) before the count is ever consulted.
local TWO = { name = "Two windows", kind = "order", tiers = {
  { name = "Stamina", stats = { "Stamina" } },
  { name = "Agility", stats = { "Agility" } },
  { name = "Strength", stats = { "Strength" } },
  { name = "Strength again", stats = { "Strength" } },
} }
-- 3 distinct positions (Strength again adds none): Agility weighs 2/3, Strength 1/3.
-- +2 Agility = 4/3. -4 Strength = 4/3 (1.0x) if counted once, 8/3 if counted twice.
v = V.orderVerdict({ Agility = 2 }, { Strength = 4 }, nil, nil, TWO)
check(v == "TRADE_OFF", "a Strength loss on two tiers counts once: 4/3 vs 4/3 stays a Trade-off (got " .. tostring(v) .. ")")
v = V.orderVerdict({ Agility = 2 }, { Strength = 7 }, nil, nil, TWO)
check(v == "NOT_UPGRADE", "7 Strength vs 2 Agility (7/3 vs 4/3) is past 1.5x: a Downgrade (got " .. tostring(v) .. ")")
-- Protection Paladin's Hit sits in two capped windows; Hit is not a point word,
-- so losing it in both never feeds the count. The gain is Spell Power
-- (tier 2), not Stamina (the top stat, equal here), so the rollout does
-- not decide the pair first.
local PP = spec("PALADIN", "prot", "dungeon")
local pPP = V.profileFor(PP)
v, r = V.orderVerdict({ SpellPower = 1 }, { Hit = 60 }, PP, nil, pPP)
check(v == "TRADE_OFF" and type(r) == "string" and r:find("loses much more", 1, true) == nil,
  "Prot Paladin: a Hit loss across both windows is not counted (got " .. tostring(v) .. ": " .. tostring(r) .. ")")

-- ---- 12. The knobs ---------------------------------------------------------
do
  local savedW = V.LOPSIDED_WEAPONS
  V.LOPSIDED_WEAPONS = false
  local wv = V.orderVerdict({ Spirit = 2 }, { Intellect = 12 }, RESTO_END, nil, pEnd, true)
  V.LOPSIDED_WEAPONS = savedW
  check(wv == "TRADE_OFF", "with LOPSIDED_WEAPONS off a strict comparison keeps the Trade-off (got " .. tostring(wv) .. ")")
  local wv2 = V.orderVerdict({ Spirit = 2 }, { Intellect = 12 }, RESTO_END, nil, pEnd, true)
  check(wv2 == "NOT_UPGRADE", "with LOPSIDED_WEAPONS on (today) a strict comparison uses the rule")
  local savedP = V.lopsidedUnits
  local tiersSeen = {}
  V.lopsidedUnits = function(word, units, tierIdx, prof)
    tiersSeen[word] = tierIdx
    return savedP(word, units, tierIdx, prof)
  end
  V.orderVerdict({ Spirit = 2 }, { Intellect = 12 }, RESTO_END, nil, pEnd)
  V.lopsidedUnits = savedP
  check(tiersSeen.Spirit == 2 and tiersSeen.Intellect == 6,
    "Verdict.lopsidedUnits gets each word's tier (got Spirit " .. tostring(tiersSeen.Spirit)
      .. ", Intellect " .. tostring(tiersSeen.Intellect) .. ")")
end

-- ---- 13. Tier weight (Mightie, Nov 29 1:39 PM) ------------------------------
-- "I think the damage gain would outweigh the life loss for a dps class".
do
  local function ov(class, key, c, e)
    local s = spec(class, key, "dungeon")
    s.level = 60
    return V.orderVerdict(c, e, s, nil, V.profileFor(s))
  end
  -- RE-PINNED (Jeremy, Dec 13, 2026): measured on Shadow, since a Spell Power gain
  -- is a top-tier gain on Frost now.
  local fv, fr = ov("PRIEST", "shadow", { SpellPower = 10 }, { Stamina = 20 })
  check(fv == "TRADE_OFF", "Shadow: +10 Spell Power vs -20 Stamina is a Trade-off, not lopsided (got "
    .. tostring(fv) .. ": " .. tostring(fr) .. ")")
  -- The Stamina pair itself is decided by the top-stat rollout now
  -- (Stamina is Protection's top stat); asserted so the change is on
  -- record. The tier-weight point runs on Agility (position 6) instead:
  -- 80/13 gained vs 96/13 lost is 1.2x, a Trade-off, not lopsided.
  local pv0 = ov("WARRIOR", "prot", { Stamina = 10 }, { Strength = 20 })
  check(pv0 == "UPGRADE", "Prot Warrior: +10 Stamina vs -20 Strength is an Upgrade since the top-stat rollout (got "
    .. tostring(pv0) .. ")")
  local pv, pr = ov("WARRIOR", "prot", { Agility = 10 }, { Strength = 16 })
  check(pv == "TRADE_OFF", "Prot Warrior: +10 Agility (position 6) vs -16 Strength (position 8) is a Trade-off (got "
    .. tostring(pv) .. ": " .. tostring(pr) .. ")")
  -- Arms Dungeon names Hit twice (capped at 8%, then again last), so it has 6
  -- distinct positions: Strength 3/6, Agility 2/6. 30 vs 40 is 1.33x.
  -- Arms: Strength decides before Agility (section 17), so this is an Upgrade.
  local av, ar = ov("WARRIOR", "arms", { Strength = 10 }, { Agility = 20 })
  check(av == "UPGRADE",
    "Arms: +10 Strength vs -20 Agility is an Upgrade (got " .. tostring(av) .. ": " .. tostring(ar) .. ")")
  -- The weights themselves: Arms Dungeon names Hit twice, so 9 distinct
  -- positions on a 10-row board; the owner-adopted Weapon DPS tier (Jeremy,
  -- Dec 13, 2026) sits at 3, so Strength is 5/9 and Agility 4/9 (measured).
  local pArms = V.profileFor((function() local x = spec("WARRIOR", "arms", "dungeon"); x.level = 60; return x end)())
  check(math.abs(V.lopsidedTierWeight(5, pArms) - 5 / 9) < 1e-9 and math.abs(V.lopsidedTierWeight(6, pArms) - 4 / 9) < 1e-9,
    "Arms: Strength weighs 5/9 and Agility 4/9")
  check(V.lopsidedTierWeight(1, pEnd) == 1 and math.abs(V.lopsidedTierWeight(7, pEnd) - 1 / 7) < 1e-9
    and V.lopsidedTierWeight(nil, pEnd) == 1, "the weight runs from 1 at the top to 1/N at the bottom")
  -- Distinct positions: a repeated or cap tier adds no position.
  local s60 = spec("WARRIOR", "prot", "dungeon")
  s60.level = 60
  local pProt = V.profileFor(s60)
  local strTier
  for i, tier in ipairs(pProt.tiers) do
    for _, w in ipairs(tier.stats) do if w == "Strength" and strTier == nil then strTier = i end end
  end
  local w, n = V.lopsidedTierRank(strTier, pProt)
  check(#pProt.tiers == 15 and n == 13 and w == 6,
    "Prot Warrior: 15 rows, 13 distinct positions, Strength weighs 6/13 (got " .. tostring(w) .. "/" .. tostring(n) .. ")")
  local DUP = { name = "Dup", kind = "order", tiers = {
    { name = "Hit (cap)", stats = { "Hit" } }, { name = "Strength", stats = { "Strength" } },
    { name = "Hit", stats = { "Hit" } }, { name = "Stamina", stats = { "Stamina" } } } }
  local w3, n3 = V.lopsidedTierRank(3, DUP)
  local w4, n4 = V.lopsidedTierRank(4, DUP)
  check(n3 == 3 and w3 == 2 and n4 == 3 and w4 == 1,
    "a repeated tier sits at the position above it and adds none (got " .. w3 .. "/" .. n3 .. ", " .. w4 .. "/" .. n4 .. ")")
  local savedT = V.LOPSIDED_TIER_WEIGHT
  V.LOPSIDED_TIER_WEIGHT = false
  local fv2 = ov("PRIEST", "shadow", { SpellPower = 10 }, { Stamina = 20 })
  V.LOPSIDED_TIER_WEIGHT = savedT
  check(fv2 == "NOT_UPGRADE", "with the weight off, Frost +10 SP vs -20 Sta is the flat-points Downgrade")
end

-- ---- 14. The 1.5x boundary --------------------------------------------------
-- Three tiers; the gain sits on the MIDDLE tier (Strength, weight 2/3),
-- because a gain on the top tier is the top-stat rollout's case, not the
-- ratio's. +2 Strength = 4/3 points; the bottom tier (Agility) counts 1/3.
do
  local TWO_T = { name = "Boundary", kind = "order", tiers = {
    { name = "Stamina", stats = { "Stamina" } },
    { name = "Strength", stats = { "Strength" } },
    { name = "Agility", stats = { "Agility" } },
  } }
  check(V.LOPSIDED_LOSS_RATIO == 1.5, "the ratio is 1.5")
  local p, q = V.lopsidedRatioParts(1.5)
  check(p == 3 and q == 2, "1.5 is compared as 3/2")
  local bv = V.orderVerdict({ Strength = 2 }, { Agility = 6 }, nil, nil, TWO_T)
  check(bv == "NOT_UPGRADE", "exactly 1.5x (2 lost vs 4/3 gained) is a Downgrade (got " .. tostring(bv) .. ")")
  local uv = V.orderVerdict({ Strength = 2 }, { Agility = 5 }, nil, nil, TWO_T)
  check(uv == "TRADE_OFF", "just under (5/3 lost vs 4/3 gained) stays a Trade-off (got " .. tostring(uv) .. ")")
end

-- Review on f06cb08 (M1): exactly 1.5x must fire on a real list, where the
-- float weights used to round under it. Survival Hunter Dungeon, 11 positions
-- since the Dec 13 owner order added Expertise and Stamina: Spirit position 10
-- (2/11), Stamina position 11 (1/11). +5 Spirit = 10/11 and -15 Stamina =
-- 15/11, exactly 1.5x (measured).
do
  local SV = spec("HUNTER", "survival", "dungeon")
  SV.level = 60
  local sv, sr, sd = V.orderVerdict({ Spirit = 5 }, { Stamina = 15 }, SV, nil, V.profileFor(SV))
  check(sv == "NOT_UPGRADE" and type(sr) == "string" and sr:find("loses much more", 1, true),
    "Survival: +5 Spirit vs -15 Stamina is exactly 1.5x, a Downgrade (got " .. tostring(sv) .. ": " .. tostring(sr) .. ")")
  check(type(sd) == "table" and type(sd.lopsided) == "table"
      and math.abs(sd.lopsided.gained - 10 / 11) < 1e-9 and math.abs(sd.lopsided.lost - 15 / 11) < 1e-9,
    "Survival: 10/11 gained, 15/11 lost")
  local sv2 = V.orderVerdict({ Spirit = 5 }, { Stamina = 14 }, SV, nil, V.profileFor(SV))
  check(sv2 == "TRADE_OFF", "Survival: +5 Spirit vs -14 Stamina (1.4x) stays a Trade-off (got " .. tostring(sv2) .. ")")
end

-- Review on f06cb08: a pair the lower-armor material rule already made Not an
-- upgrade keeps the material reason; the lopsided wording is only for a pair
-- this rule actually changed.
do
  local SV = spec("HUNTER", "survival", "dungeon")
  SV.level = 60
  _G.UnitLevel = function() return 60 end
  local mv, mr = V.evaluate({ canUse = true, line = { "C", "Chest Leather", "40 Armor", "+5 Spirit" } },
    { line = { "W", "Chest Mail", "40 Armor", "+20 Stamina" } }, SV)
  check(mv == "NOT_UPGRADE" and type(mr) == "string" and mr:find("wearing mail", 1, true)
      and mr:find("loses much more", 1, true) == nil,
    "worse material: the material reason stays (got " .. tostring(mv) .. ": " .. tostring(mr) .. ")")
  local lv, lr = V.evaluate({ canUse = true, line = { "C", "Chest Leather", "40 Armor", "+5 Spirit" } },
    { line = { "W", "Chest Leather", "40 Armor", "+20 Stamina" } }, SV)
  check(lv == "NOT_UPGRADE" and type(lr) == "string" and lr:find("loses much more", 1, true),
    "same material: the lopsided reason (got " .. tostring(lv) .. ": " .. tostring(lr) .. ")")
  _G.UnitLevel = function() return 14 end
end

-- ---- 15. Weapons use the rule ------------------------------------------------
local W_SPI = { "Club", "Two-Hand  Mace", "22 - 34 Damage  Speed 3.10", "(9.0 damage per second)", "+2 Spirit" }
-- RE-PINNED (Jeremy, Dec 13, 2026): the owner healer order widened Resto's
-- Spirit/Intellect gap from one tier to four (Spirit 2/7, Intellect 6/7), so the
-- old +4 Intellect side no longer clears 1.5x. The fixture keeps the shape — a
-- weapon giving Intellect for Spirit must read the rule — at +10.
local W_INT = { "Staff", "Two-Hand  Mace", "22 - 34 Damage  Speed 3.10", "(9.0 damage per second)", "+10 Intellect" }
local RESTO60 = spec("DRUID", "resto", "dungeon", RESTO_EXTRA)
RESTO60.level = 60
do
  local wv, wr = V.compareWeapon(W_SPI, W_INT, true, RESTO60, true)
  check(V.LOPSIDED_WEAPONS == true and wv == "NOT_UPGRADE" and type(wr) == "string"
      and wr:find("loses much more than it gains", 1, true),
    "a weapon giving 10 Intellect for 2 Spirit is a lopsided Downgrade (got " .. tostring(wv) .. ": " .. tostring(wr) .. ")")
end

-- ---- 16. Healer math wins ----------------------------------------------------
-- Where the healer model is asked and answers, its answer stands.
--
-- RE-PINNED (Jeremy, Dec 13, 2026) AND A COVERAGE LOSS, STATED. This section
-- used to show the lopsided rule's Downgrade standing where the model was not
-- asked or declined. On the owner healer order no healer pair reaches that rule
-- any more: the words a healer board ranks below the gain are Intellect and
-- Stamina, which sit in the bottom-slot forgiveness window, and the walk or the
-- model answers first everywhere else. The pair below is measured, not
-- predicted: without totals it is a Downgrade the WALK returns (no lopsided
-- clause), with totals the model's Upgrade, with the model off a plain Trade-off,
-- and with LOPSIDED_HEALER_MATH_WINS off the answer does not change — there is
-- nothing for the switch to put in front of the model. That last leg is the
-- regression pin for the coverage loss: if a future order re-arms the rule on a
-- healer board, it fails.
--
-- RE-PINNED (owner's ruling, Dec 22, 2026; Priest PR 2) — THE RULE IS
-- RE-ARMED ON THIS BOARD, and the Dec 13 coverage loss above is reversed
-- for this pair. Holy's ruled order stands Intellect SECOND, outside the
-- bottom-slot forgiveness window, so the +3 Intellect / -8 Spirit pair now
-- reaches the lopsided rule: without totals it is a Downgrade the walk
-- returns WITH the lopsided clause, with totals the model's Upgrade still
-- wins, with the model off the lopsided Downgrade stands (no longer a
-- plain Trade-off), and with LOPSIDED_HEALER_MATH_WINS off the walk's
-- Downgrade stands in front of the model — the switch has something to
-- switch again. Every leg below is measured on the new board.
do
  local HOLY = spec("PRIEST", "holy", "dungeon", { role = "spell", clientRole = "HEALER",
    talentTree = "Holy", profileSource = "talents" })
  HOLY.level = 60
  local C = { canUse = true, line = { "C", "Chest Cloth", "40 Armor", "+3 Intellect" } }
  local W = { line = { "W", "Chest Cloth", "40 Armor", "+8 Spirit" } }
  local nv, nr = V.evaluate(C, W, HOLY, nil, nil, nil)
  check(nv == "NOT_UPGRADE" and type(nr) == "string"
      and nr:find("decided by Spirit [Holy (talents)]", 1, true) ~= nil
      and nr:find("loses much more than it gains", 1, true) ~= nil,
    "Holy, no totals: +3 Intellect vs -8 Spirit is the walk's lopsided Downgrade "
      .. "(got " .. tostring(nv) .. ": " .. tostring(nr) .. ")")
  local hv, hr, hd = V.evaluate(C, W, HOLY, nil, nil, CASTER_TOTALS)
  check(hv == "UPGRADE" and type(hr) == "string" and hr:find("healing: an upgrade", 1, true)
      and type(hd) == "table" and type(hd.arbitration) == "table",
    "Holy, with totals: the healer model's Upgrade wins (got " .. tostring(hv) .. ": " .. tostring(hr) .. ")")
  -- Weapon seam: the model answers the deferred Trade-off.
  local wv, wr, wd = V.compareWeapon(W_SPI, W_INT, true, RESTO60, true, nil, nil, CASTER_TOTALS)
  check(type(wr) == "string" and wr:find("healing:", 1, true) and wr:find("loses much more", 1, true) == nil
      and type(wd) == "table" and type(wd.arbitration) == "table",
    "Resto weapon, with totals: the healer model answers (got " .. tostring(wv) .. ": " .. tostring(wr) .. ")")
  -- Model off: nobody answers, so the Downgrade stands on both paths.
  local A = _G.Arbitration
  local savedOn = A.ENABLED
  A.ENABLED = false
  local ov1 = V.evaluate(C, W, HOLY, nil, nil, CASTER_TOTALS)
  local ov2, or2 = V.compareWeapon(W_SPI, W_INT, true, RESTO60, true, nil, nil, CASTER_TOTALS)
  A.ENABLED = savedOn
  check(ov1 == "NOT_UPGRADE", "Holy armor, model off: the walk's lopsided Downgrade stands (got " .. tostring(ov1) .. ")")
  check(ov2 == "NOT_UPGRADE" and type(or2) == "string" and or2:find("loses much more", 1, true),
    "Resto weapon, model off: the lopsided Downgrade stands (got " .. tostring(ov2) .. ": " .. tostring(or2) .. ")")
  -- The switch puts the rule back in front of the model.
  local savedH = V.LOPSIDED_HEALER_MATH_WINS
  V.LOPSIDED_HEALER_MATH_WINS = false
  local sv = V.evaluate(C, W, HOLY, nil, nil, CASTER_TOTALS)
  V.LOPSIDED_HEALER_MATH_WINS = savedH
  check(sv == "NOT_UPGRADE", "with LOPSIDED_HEALER_MATH_WINS off the walk's lopsided Downgrade "
    .. "stands in front of the model — the Dec 22 order re-armed the rule on this board, so the "
    .. "switch changes the answer again (got " .. tostring(sv) .. ")")
end

-- ---- 17. Strength decides before Agility for DPS warriors -----------------
-- Mightie, Nov 29 2:14 PM: "For a dps warrior gaining 10 str and losing
-- agility is always an upgrade".
do
  _G.UnitLevel = function() return 60 end
  for _, key in ipairs({ "arms", "fury" }) do
    for _, ctx in ipairs({ "leveling", "dungeon", "raid" }) do
      local s = spec("WARRIOR", key, ctx)
      s.level = ctx == "leveling" and 30 or 60
      local p = V.profileFor(s)
      local tag = key .. " " .. ctx
      local uv, ur, ud = V.orderVerdict({ Strength = 10 }, { Agility = 20 }, s, nil, p)
      -- No reason text after the tier label, and no mention of Agility.
      check(uv == "UPGRADE" and type(ur) == "string" and ur:find("outranks", 1, true) == nil
          and ur:find("\226\128\148", 1, true) == nil
          and ur:find("Agility", 1, true) == nil
          and type(ud) == "table" and type(ud.dominated) == "table",
        tag .. ": +10 Strength vs -20 Agility is an Upgrade (got " .. tostring(uv) .. ": " .. tostring(ur) .. ")")
      local bv = V.orderVerdict({ Strength = 1 }, { Agility = 60 }, s, nil, p)
      check(bv == "UPGRADE", tag .. ": no ratio limit, +1 Strength vs -60 Agility is an Upgrade (got " .. tostring(bv) .. ")")
      local sv = V.orderVerdict({ Strength = 10 }, { Agility = 20, Stamina = 10 }, s, nil, p)
      check(sv == "UPGRADE", tag .. ": +10 Strength vs -20 Agility -10 Stamina is an Upgrade (got " .. tostring(sv) .. ")")
      local rv, rr = V.orderVerdict({ Agility = 20 }, { Strength = 10 }, s, nil, p)
      check(rv == "NOT_UPGRADE" and type(rr) == "string" and rr:find("outranks", 1, true) == nil,
        tag .. ": +20 Agility vs -10 Strength is a Downgrade (got " .. tostring(rv) .. ": " .. tostring(rr) .. ")")
      local bothv, _, bothd = V.orderVerdict({ Strength = 5, Agility = 5 }, { Stamina = 4 }, s, nil, p)
      check(type(bothd) == "table" and bothd.dominated == nil and bothv ~= "NOT_UPGRADE",
        tag .. ": an item ahead on Strength and Agility keeps both gains (got " .. tostring(bothv) .. ")")
      local ev = V.orderVerdict({ Agility = 5, Strength = 3 }, { Strength = 3 }, s, nil, p)
      check(ev == "UPGRADE", tag .. ": with Strength equal, Agility still counts (got " .. tostring(ev) .. ")")
      local cv = V.orderVerdict({ Strength = 10 }, { Agility = 20, Crit = 70 }, s, nil, p)
      check(cv ~= "UPGRADE", tag .. ": a Crit loss beside the Agility loss is judged as usual (got " .. tostring(cv) .. ")")
    end
  end
  -- Arms Leveling takes its order from Mightie's WoW Forever level 60 stat
  -- priority doc (Nov 29, 2026), one stat per tier: Weapon DPS > Hit >
  -- Expertise > Crit > Strength > Haste > Agility > Attack Power > Stamina.
  -- The Icy Veins page stays the list's original source. Since FIN-11 Hit
  -- and Expertise carry the doc's caps (Mightie, 2026-11-30): Hit at the
  -- same-level 5% weapon cap, Expertise at the line's 6.5%. No other tier
  -- is capped.
  local AL = spec("WARRIOR", "arms", "leveling")
  AL.level = 30
  local pAL = V.profileFor(AL)
  local want = { "WeaponDps", "Hit", "Expertise", "Crit", "Strength", "Haste", "Agility", "AttackPower", "Stamina" }
  local wantCap = { Hit = 5, Expertise = 6.5 }
  local shapeOk = #pAL.tiers == #want
  for i, w in ipairs(want) do
    local t = pAL.tiers[i]
    if not (t and #t.stats == 1 and t.stats[1] == w and t.capPercent == wantCap[w]
        and t.capValue == nil and t.afterPercent == nil and t.afterValue == nil) then shapeOk = false end
  end
  check(shapeOk and pAL.tiers[2].hitKind == "melee",
    "Arms Leveling: one stat per tier in the doc's order, Hit 5% (melee) and Expertise 6.5% capped")
  local lv = V.WEIGHTS.WARRIOR.arms.leveling
  check(lv.listSource == "Icy Veins" and lv.url:find("icy-veins.com/wow-forever/arms-warrior-leveling", 1, true)
      and lv.source:find("Order from Mightie's WoW Forever level 60", 1, true)
      and lv.source:find("Weapon DPS > Hit 8% > Expertise 6.5% > Crit > Strength > Haste > Agility > Attack Power > Stamina", 1, true),
    "Arms Leveling: the source keeps the Icy Veins page and cites the doc's Arms line")
  local l1 = V.orderVerdict({ Strength = 1 }, { Agility = 20 }, AL, nil, pAL)
  check(l1 == "UPGRADE", "Arms Leveling: +1 Strength vs -20 Agility is an Upgrade (got " .. tostring(l1) .. ")")
  local l2 = V.orderVerdict({ Agility = 20 }, { Strength = 1 }, AL, nil, pAL)
  check(l2 == "NOT_UPGRADE", "Arms Leveling: +20 Agility vs -1 Strength is a Downgrade (got " .. tostring(l2) .. ")")
  -- Crit sits above Strength, as on the page and in the doc.
  local c1, c1r = V.orderVerdict({ Crit = 2 }, { Strength = 10 }, AL, nil, pAL)
  check(c1 == "TRADE_OFF" and type(c1r) == "string" and c1r:find("decided by Crit", 1, true),
    "Arms Leveling: +2 Crit vs -10 Strength is a Trade-off decided by Crit (got " .. tostring(c1) .. ": " .. tostring(c1r) .. ")")
  local c2, c2r = V.orderVerdict({ Strength = 10 }, { Crit = 2 }, AL, nil, pAL)
  check(c2 == "NOT_UPGRADE" and type(c2r) == "string" and c2r:find("small loss", 1, true) == nil,
    "Arms Leveling: +10 Strength vs -2 Crit is a Downgrade, not a forgiven loss (got " .. tostring(c2) .. ": " .. tostring(c2r) .. ")")
  -- Former ties on the page are now ordered: Hit over Expertise, Strength
  -- over Attack Power, Crit over Agility, and Agility over Attack Power.
  for _, row in ipairs({ { "Hit", "Expertise" }, { "Strength", "AttackPower" }, { "Crit", "Agility" }, { "Agility", "AttackPower" } }) do
    local up = V.orderVerdict({ [row[2]] = 1 }, { [row[1]] = 1 }, AL, nil, pAL)
    check(up == "NOT_UPGRADE", "Arms Leveling: +1 " .. row[2] .. " vs -1 " .. row[1] .. " is a Downgrade (got " .. tostring(up) .. ")")
  end
  -- Haste and Stamina are ranked now. Stamina is last, so a small Stamina
  -- loss gets the #69 relief; a much bigger one is the lopsided Downgrade.
  local hv = V.orderVerdict({ Haste = 3 }, {}, AL, nil, pAL)
  check(hv == "UPGRADE", "Arms Leveling: +3 Haste is an Upgrade (got " .. tostring(hv) .. ")")
  local s1, s1r = V.orderVerdict({ Strength = 10 }, { Stamina = 5 }, AL, nil, pAL)
  check(s1 == "UPGRADE" and type(s1r) == "string" and s1r:find("small loss", 1, true),
    "Arms Leveling: +10 Strength vs -5 Stamina is a forgiven small loss (got " .. tostring(s1) .. ": " .. tostring(s1r) .. ")")
  local s2, s2r = V.orderVerdict({ Strength = 1 }, { Stamina = 10 }, AL, nil, pAL)
  check(s2 == "NOT_UPGRADE" and type(s2r) == "string" and s2r:find("loses much more", 1, true),
    "Arms Leveling: +1 Strength vs -10 Stamina is the lopsided Downgrade (got " .. tostring(s2) .. ": " .. tostring(s2r) .. ")")
  -- Strength is no longer last, so a Strength loss next to a Hit gain is a
  -- Trade-off, not a forgiven small loss.
  local h1, h1r = V.orderVerdict({ Hit = 1 }, { Strength = 1 }, AL, nil, pAL)
  check(h1 == "TRADE_OFF" and type(h1r) == "string" and h1r:find("small loss", 1, true) == nil,
    "Arms Leveling: +1 Hit vs -1 Strength is a Trade-off (got " .. tostring(h1) .. ": " .. tostring(h1r) .. ")")
  local l3, l3r = V.orderVerdict({ Expertise = 1, Agility = 4 }, { Strength = 5 }, AL, nil, pAL)
  check(l3 == "TRADE_OFF" and type(l3r) == "string" and l3r:find("small loss", 1, true) == nil,
    "Arms Leveling: +1 Expertise +4 Agility vs +5 Strength is a Trade-off, not a forgiven loss (got "
      .. tostring(l3) .. ": " .. tostring(l3r) .. ")")
  -- With the rule off, the list alone: Strength outranks Agility, but amounts
  -- count, so +1 Strength vs -20 Agility is the lopsided Downgrade. The rule
  -- (amounts do not matter) makes it an Upgrade, so it is not redundant here.
  local savedDom = V.STAT_DOMINANCE
  V.STAT_DOMINANCE = {}
  local o1, o1r = V.orderVerdict({ Strength = 1 }, { Agility = 20 }, AL, nil, pAL)
  local o2 = V.orderVerdict({ Agility = 20 }, { Strength = 1 }, AL, nil, pAL)
  V.STAT_DOMINANCE = savedDom
  check(o1 == "NOT_UPGRADE" and type(o1r) == "string" and o1r:find("loses much more", 1, true),
    "rule off, Arms Leveling: +1 Strength vs -20 Agility is the lopsided Downgrade (got " .. tostring(o1) .. ")")
  check(o2 == "NOT_UPGRADE", "rule off, Arms Leveling: +20 Agility vs -1 Strength is a Downgrade (got " .. tostring(o2) .. ")")
  -- Mightie: "Still list the lost Agility in the tooltip, it just doesn't
  -- count". The set-aside Agility shows in the Trade-off text like any other
  -- stat, and the verdict is the one it had without it. No reason text.
  do
    local AD = spec("WARRIOR", "arms", "dungeon")
    AD.level = 60
    local pAD = V.profileFor(AD)
    local tv, tr, td = V.orderVerdict({ Strength = 1 }, { Agility = 50, Haste = 1 }, AD, nil, pAD)
    check(tv == "TRADE_OFF" and type(tr) == "string"
        and tr:find("+Strength vs " .. "\226\136\146" .. "Agility, " .. "\226\136\146" .. "Haste", 1, true)
        and tr:find("outranks", 1, true) == nil,
      "Arms: +1 Strength vs -50 Agility -1 Haste lists the Agility and stays a Trade-off (got "
        .. tostring(tv) .. ": " .. tostring(tr) .. ")")
    check(type(td) == "table" and type(td.tradeOffText) == "string" and td.tradeOffText:find("Agility", 1, true),
      "Arms: the detail's Trade-off text lists the Agility too")
    -- Same verdict and decider as the pair without any Agility.
    local nv, nr = V.orderVerdict({ Strength = 1 }, { Haste = 1 }, AD, nil, pAD)
    check(nv == tv and type(nr) == "string" and nr:find("decided by Strength", 1, true) and tr:find("decided by Strength", 1, true),
      "Arms: the Agility does not count (same verdict as +1 Strength vs -1 Haste, got " .. tostring(nv) .. ")")
    -- The reverse: a set-aside Agility gain is listed with the gains.
    local rv, rr = V.orderVerdict({ Agility = 50, Hit = 10 }, { Strength = 1 }, AD, nil, pAD)
    check(rv == "TRADE_OFF" and type(rr) == "string" and rr:find("+Agility vs", 1, true),
      "Arms: +Hit +50 Agility vs -1 Strength lists the Agility gain (got " .. tostring(rv) .. ": " .. tostring(rr) .. ")")
    -- A pure Strength-for-Agility Upgrade names no stats, like any Upgrade.
    local uv, ur = V.orderVerdict({ Strength = 1 }, { Agility = 50 }, AD, nil, pAD)
    check(uv == "UPGRADE" and ur == "decided by Strength [Arms]",
      "Arms: +1 Strength vs -50 Agility is a plain Upgrade (got " .. tostring(uv) .. ": " .. tostring(ur) .. ")")
    -- The lopsided note lists only the stats that counted: the set-aside
    -- Agility would read as part of the "much more". Fury Dungeon, +1
    -- Strength vs -50 Agility -30 Stamina.
    local FD = spec("WARRIOR", "fury", "dungeon")
    FD.level = 60
    local lv, lr, ld = V.orderVerdict({ Strength = 1 }, { Agility = 50, Stamina = 30 }, FD, nil, V.profileFor(FD))
    check(lv == "NOT_UPGRADE" and type(ld) == "table" and ld.lopsidedNote
        == "loses much more than it gains (+Strength vs " .. "\226\136\146" .. "Stamina)"
        and type(lr) == "string" and lr:find("Agility", 1, true) == nil,
      "Fury: the lopsided note leaves out the set-aside Agility (got " .. tostring(lv) .. ": " .. tostring(lr) .. ")")
    check(type(ld) == "table" and type(ld.lopsidedTradeOff) == "table" and type(ld.lopsidedTradeOff[2]) == "string"
        and ld.lopsidedTradeOff[2]:find("Agility", 1, true),
      "Fury: the Trade-off it would have read still lists the Agility")
    -- Armor path, same text.
    local ev, er = V.evaluate({ canUse = true, line = { "C", "Chest Plate", "400 Armor", "+1 Strength" } },
      { line = { "W", "Chest Plate", "400 Armor", "+50 Agility", "Equip: Improves your haste rating by 1." } }, AD)
    check(ev == "TRADE_OFF" and type(er) == "string" and er:find("Agility", 1, true),
      "Arms armor: the Trade-off lists the Agility (got " .. tostring(ev) .. ": " .. tostring(er) .. ")")
  end
  -- Other specs are not touched.
  for _, row in ipairs({ { "WARRIOR", "prot" }, { "PALADIN", "ret" }, { "SHAMAN", "enhancement" }, { "DRUID", "feral_cat" } }) do
    check(V.dominanceFor(spec(row[1], row[2], "dungeon")) == nil, row[1] .. " " .. row[2] .. ": no dominance")
  end
  local PW = spec("WARRIOR", "prot", "dungeon")
  PW.level = 60
  local pv = V.orderVerdict({ Strength = 10 }, { Agility = 20 }, PW, nil, V.profileFor(PW))
  check(pv == "NOT_UPGRADE", "Prot Warrior: +10 Strength vs -20 Agility keeps its own reading (got " .. tostring(pv) .. ")")
  -- Armor and weapon paths.
  local ARMS = spec("WARRIOR", "arms", "dungeon")
  ARMS.level = 60
  local av = V.evaluate({ canUse = true, line = { "C", "Chest Plate", "400 Armor", "+10 Strength" } },
    { line = { "W", "Chest Plate", "400 Armor", "+20 Agility" } }, ARMS)
  check(av == "UPGRADE", "Arms armor: +10 Strength vs -20 Agility is an Upgrade (got " .. tostring(av) .. ")")
  -- Worse material does not soften an Upgrade (#71), so mail +1 Strength
  -- against plate +20 Agility reads Upgrade for a plate-wearing Arms.
  local mv = V.evaluate({ canUse = true, line = { "C", "Chest Mail", "300 Armor", "+1 Strength" } },
    { line = { "W", "Chest Plate", "500 Armor", "+20 Agility" } }, ARMS)
  check(mv == "UPGRADE", "Arms: mail +1 Strength vs plate +20 Agility is an Upgrade (got " .. tostring(mv) .. ")")
  local wv = V.compareWeapon({ "C", "Two-Hand  Sword", "22 - 34 Damage  Speed 3.10", "(9.0 damage per second)", "+10 Strength" },
    { "W", "Two-Hand  Sword", "22 - 34 Damage  Speed 3.10", "(9.0 damage per second)", "+20 Agility" }, true, ARMS, true)
  check(wv == "UPGRADE", "Arms weapon: +10 Strength vs -20 Agility is an Upgrade (got " .. tostring(wv) .. ")")
  _G.UnitLevel = function() return 14 end
end

if failed > 0 then
  io.stderr:write(("%d check(s) failed\n"):format(failed))
  os.exit(1)
end
print("ok")
