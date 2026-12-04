-- touchstone_leveling_veto_spec.lua — the leveling veto (Mightie,
-- Dec 3, 2026, late evening: "lets finish what we can" — Bruce's
-- proposal from the Pair A ruling, built on his word).
--
-- THE HOLE IT CLOSES. The gain fence counts spell damage and weapon
-- DPS as losses in its sum, Leveling only, for a profile that prices
-- neither — but it only runs when the top-stat gain is SMALL. A big
-- gain rides free: the proof pair with a +30 Healing gain instead
-- of +4 read a clean Upgrade while giving up the same −19 spell
-- damage and −6.7 weapon DPS, because no fence ever looks at an
-- unpriced loss once the gain is large. Hark spotted the shape
-- first: Holy prices damage at zero, and for a leveling healer who
-- kills things with it, zero is the wrong price for a loss that big.
--
-- THE RULE. In the Leveling context only, and only for a profile
-- that prices neither spell damage nor spell power, a spell-damage
-- or weapon-DPS loss of more than a tenth of its pool VETOES an
-- Upgrade the candidate earned by gaining the profile's dominant
-- stat: the pair reads Trade-off instead. The veto is the pool
-- fence's own test (loss * DEN > pool * NUM, exact) pointed at the
-- two damage words the profile cannot see. It never wins a verdict
-- and never decides one — it only refuses a forgiveness — and it
-- never fires outside Leveling, at 60, on a profile that prices
-- damage, or on a pair the candidate did not win on the dominant
-- stat. The converted line names the veto: the tripping loss with
-- the larger share of its pool, with that share.
--
-- This spec drives Verdict.orderVerdict directly, the seam the gain
-- fence spec uses.
--
-- Run from the repo root:  lua5.1 tests/touchstone_leveling_veto_spec.lua

local here = (arg and arg[0] or "tests/touchstone_leveling_veto_spec.lua"):match("^(.*)[/\\][^/\\]*$") or "."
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
local V = assert(loadfile(TOUCH .. "ChestAdvisor/Verdict.lua"))()
_G.Verdict = V
check(type(V) == "table", "Verdict loads")
check(type(V.LEVELING_VETO_NUM) == "number" and type(V.LEVELING_VETO_DEN) == "number",
  "Verdict.LEVELING_VETO_NUM/DEN exist (the leveling veto's fraction)")

local function spec(class, key, ctx, level)
  return { class = class, weightsKey = key, level = level, context = ctx }
end
local function verdictP(cand, eq, class, key, ctx, level, pool)
  local s = spec(class, key, ctx, level)
  return V.orderVerdict(cand, eq, s, nil, V.profileFor(s), nil, pool)
end

-- The proof pair's two items (Mightie, Dec 3, 2026). Equipped: Stone
-- Hammer of the Elder (+11 Intellect, +8 Spirit, +30 damage-and-
-- healing — SpellPower 30, folding to Healing — 19.8 dps). The
-- candidate below is the Polished Zweihander of Healing with its
-- Healing raised to +60, so the gain over the hammer is +30 — NOT
-- small on a 100 pool, which is the whole point: the gain fence
-- cannot engage, and on the unvetoed engine this pair is the gain
-- fence spec's §D Upgrade.
local HAMMER = { Intellect = 11, Spirit = 8, SpellPower = 30, WeaponDps = 19.8 }
local BIG = { Intellect = 9, Healing = 60, SpellDamage = 11, WeaponDps = 13.1 }
local POOL = { Intellect = 114, Spirit = 105, Healing = 100, SpellDamage = 30 }

-- ═══════════════════════════════════════════════════════════════════════════════
-- A. THE BIG-GAIN PAIR, LEVELING: both damage arms trip — spell
--    damage −19 on a 30 pool (63%) and weapon DPS −6.7 on the
--    equipped 19.8 (34%) — and the veto names the larger share.
-- ═══════════════════════════════════════════════════════════════════════════════
local av, ar, ad = verdictP(BIG, HAMMER, "PALADIN", "holy", "leveling", 39, POOL)
print(("A. big-gain pair, Leveling: %s — %s"):format(tostring(av), tostring(ar)))
check(av == "TRADE_OFF", "A. Leveling: a big Healing gain does not forgive "
  .. "a 63% spell-damage loss while leveling (got " .. tostring(av) .. ")")
check(type(ad) == "table" and type(ad.levelingVetoed) == "table"
    and ad.levelingVetoed.word == "SpellDamage"
    and ad.levelingVetoed.loss == 19 and ad.levelingVetoed.pool == 30,
  "A. Leveling: the detail records the veto (the spell damage, 19 of 30)")
check(type(ad) == "table" and not ad.gainFenced,
  "A. Leveling: the gain fence did not fire — the gain was not small; "
  .. "the veto, not the fence, converted this pair")
check(type(ar) == "string" and ar:find("Spell Damage", 1, true) ~= nil
    and ar:find("63%", 1, true) ~= nil
    and ar:find("more than a tenth", 1, true) ~= nil,
  "A. Leveling: the reason names the veto with its pool share (got "
  .. tostring(ar) .. ")")

-- A2. The production shape: no spell-damage pool read, so the spell-
-- damage arm is silent and the weapon DPS arm carries the veto —
-- 6.7 of the equipped 19.8, 34%.
local bv, br, bd = verdictP(BIG, HAMMER, "PALADIN", "holy", "leveling", 39,
  { Intellect = 114, Spirit = 105, Healing = 100 })
print(("A2. big-gain pair, no spell-damage pool: %s — %s")
  :format(tostring(bv), tostring(br)))
check(bv == "TRADE_OFF", "A2. no spell-damage pool: the weapon DPS arm "
  .. "vetoes on its own (got " .. tostring(bv) .. ")")
check(type(bd) == "table" and type(bd.levelingVetoed) == "table"
    and bd.levelingVetoed.word == "WeaponDps",
  "A2. the detail names the weapon DPS as the veto")
check(type(br) == "string" and br:find("Weapon DPS", 1, true) ~= nil
    and br:find("34%", 1, true) ~= nil,
  "A2. the reason names the veto — the weapon DPS at 34% (got "
  .. tostring(br) .. ")")

-- ═══════════════════════════════════════════════════════════════════════════════
-- B. THE SAME PAIR IN DUNGEON: the veto is a Leveling rule. Dungeon
--    keeps the pure role pricing — the big gain is an Upgrade.
-- ═══════════════════════════════════════════════════════════════════════════════
local dv, _, dd = verdictP(BIG, HAMMER, "PALADIN", "holy", "dungeon", 39, POOL)
print(("B. big-gain pair, Dungeon: %s"):format(tostring(dv)))
check(dv == "UPGRADE", "B. Dungeon: no veto — the role pricing stands "
  .. "(got " .. tostring(dv) .. ")")
check(type(dd) == "table" and not dd.levelingVetoed,
  "B. Dungeon: no veto recorded")

-- ═══════════════════════════════════════════════════════════════════════════════
-- C. BIG GAIN, SMALL DAMAGE LOSSES: −2 spell damage on a 30 pool
--    and −0.8 weapon DPS on 19.8 are each under a tenth — nothing
--    trips, and the Upgrade stands.
-- ═══════════════════════════════════════════════════════════════════════════════
local cv, _, cd = verdictP(
  { Healing = 60, SpellDamage = 28, WeaponDps = 19.0 },
  { SpellPower = 30, WeaponDps = 19.8 },
  "PALADIN", "holy", "leveling", 39, POOL)
check(cv == "UPGRADE", "C. damage losses under a tenth of their pools "
  .. "do not veto (got " .. tostring(cv) .. ")")
check(type(cd) == "table" and not cd.levelingVetoed,
  "C. no veto recorded under the line")

-- ═══════════════════════════════════════════════════════════════════════════════
-- D. THE SPELL-DAMAGE ARM ALONE, ON ARMOR: no WeaponDps on either
--    side, so the DPS arm has nothing to read; the −20 spell damage
--    on a 30 pool vetoes the +30 Healing gain by itself.
-- ═══════════════════════════════════════════════════════════════════════════════
local ev, er, ed = verdictP({ Healing = 60, SpellDamage = 5 },
  { Healing = 30, SpellDamage = 25 }, "PALADIN", "holy", "leveling", 39, POOL)
print(("D. armor pair, Leveling: %s — %s"):format(tostring(ev), tostring(er)))
check(ev == "TRADE_OFF", "D. armor: the spell-damage arm vetoes without "
  .. "any weapon in the pair (got " .. tostring(ev) .. ")")
check(type(ed) == "table" and type(ed.levelingVetoed) == "table"
    and ed.levelingVetoed.word == "SpellDamage"
    and ed.levelingVetoed.loss == 20 and ed.levelingVetoed.pool == 30,
  "D. the detail records the spell-damage veto (20 of 30)")

-- ═══════════════════════════════════════════════════════════════════════════════
-- E. A PROFILE THAT PRICES SPELL DAMAGE never needs the veto: its
--    own tiers weigh the loss. Frost's deciding tier ranks spell
--    power AND spell damage, so +30 spell power against −20 spell
--    damage is the tier's own Trade-off — unchanged, unvetoed.
-- ═══════════════════════════════════════════════════════════════════════════════
local fv, _, fd = verdictP({ SpellPower = 60, SpellDamage = 5 },
  { SpellPower = 30, SpellDamage = 25 }, "MAGE", "frost", "leveling", 39,
  { SpellPower = 100, SpellDamage = 30 })
check(fv == "TRADE_OFF", "E. Frost: the pricing profile's own tier walk "
  .. "answers Trade-off (got " .. tostring(fv) .. ")")
check(type(fd) == "table" and not fd.levelingVetoed,
  "E. Frost: no veto on a profile that prices spell damage")

-- ═══════════════════════════════════════════════════════════════════════════════
-- F. LEVEL 60 IN THE LEVELING CONTEXT: leveling-only rules are out
--    of the list at 60 — the big-gain pair is an Upgrade again.
-- ═══════════════════════════════════════════════════════════════════════════════
local gv, _, gd = verdictP(BIG, HAMMER, "PALADIN", "holy", "leveling", 60, POOL)
check(gv == "UPGRADE", "F. at 60 the veto does not bind (got "
  .. tostring(gv) .. ")")
check(type(gd) == "table" and not gd.levelingVetoed,
  "F. at 60: no veto recorded")

-- ═══════════════════════════════════════════════════════════════════════════════
-- G. THE ORIGINAL PROOF PAIR (small +4 gain): the gain fence still
--    converts it first, and the veto — computed but never applied —
--    leaves no mark on the detail.
-- ═══════════════════════════════════════════════════════════════════════════════
local ZWEI = { Intellect = 9, Healing = 34, SpellDamage = 11, WeaponDps = 13.1 }
local hv, _, hd = verdictP(ZWEI, HAMMER, "PALADIN", "holy", "leveling", 39, POOL)
check(hv == "TRADE_OFF", "G. the proof pair still reads Trade-off (got "
  .. tostring(hv) .. ")")
check(type(hd) == "table" and type(hd.gainFenced) == "table"
    and not hd.levelingVetoed,
  "G. the detail credits the gain fence, not the veto")

print("")
if failed > 0 then
  print(("%d of %d check(s) failed"):format(failed, checks))
  os.exit(1)
end
print(("%d check(s) passed: a big leveling gain no longer forgives a big unpriced damage loss"):format(checks))
