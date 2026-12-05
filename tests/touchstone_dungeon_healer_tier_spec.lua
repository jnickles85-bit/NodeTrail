-- touchstone_dungeon_healer_tier_spec.lua — the mirror tier's
-- DUNGEON HEALER ARM (Jeremy, Dec 5, 2026, from live play on the
-- shipped v0.3.51 build).
--
-- THE DEFECT. The upgrade tier (the mirror fence's conversion to
-- Upgrade) asked 3-to-1 in Dungeon and Raid alike. On the owner's
-- Holy Paladin his Windchaser Cuffs (+9 Intellect against −2 Healing)
-- and Silkstream Cuffs (+5 Intellect against the same −2) both
-- converted in Leveling under the Dec 4 1-to-1 and both stopped at
-- Trade-off in Dungeon — though Intellect is worth MORE to a healer
-- in a dungeon than on the road: mana for long pulls, and no
-- drinking between packs.
--
-- THE RULING. In the Dungeon context, a HEALER list — one whose
-- profile ranks Healing, the profile arm of Verdict.healerModelFor
-- (PALADIN.holy, PRIEST.disc, PRIEST.holy, DRUID.resto,
-- SHAMAN.resto) — takes the same 1-to-1 strictly-greater tier as
-- Leveling below 60. Raid keeps 3-to-1 for every list, healers
-- included, until the totals-aware model lands; a Dungeon list that
-- does not rank Healing keeps 3-to-1; Leveling is untouched.
--
-- THE GRID RECEIPT. Against the shipped engine, the 82,656-case
-- corpus moves in exactly the prototype's change-1 set: 47 kind
-- flips with the SpellDamage pool, 60 without — every one
-- Trade-off -> Upgrade, every one a Dungeon healer, zero others.
--
-- WHAT THIS PINS (Verdict.orderVerdict, the seam the gain-fence spec
-- uses):
--   A/B. The owner's two cuff pairs, Dungeon, his measured pools:
--        Trade-off on the shipped engine, Upgrade here.
--   C.   The same pairs in Raid stay Trade-off (the arm is
--        Dungeon-only, healers included).
--   D.   Windchaser in Leveling stays Upgrade (the Dec 4 rule; the
--        arm must not disturb it).
--   E.   The corpus shape (a dominant loss against a dominated gain
--        sized to convert at 1-to-1 and fail at 3-to-1) converts in
--        Dungeon for all five healer profiles, and stays Trade-off
--        for each in Raid.
--   F.   The same shape stays Trade-off in Dungeon for eight
--        non-healer profiles — the arm does not leak.
--
-- Fails-first: on the shipped Verdict.lua, A, B and E fail in the
-- reported shape (Dungeon healers stop at Trade-off); C, D and F
-- pass on both engines, as they must — they pin what the arm may
-- not change. TS_VERDICT_SRC points the spec at another copy.
--
-- Run from the repo root:  lua5.1 tests/touchstone_dungeon_healer_tier_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."
local TOUCH = root .. "/MightiePack/Modules/Touchstone/"
local VERDICT_SRC = os.getenv("TS_VERDICT_SRC") or (TOUCH .. "ChestAdvisor/Verdict.lua")

local failed, checks = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

_G.UnitLevel = function() return 60 end
local V = assert(loadfile(VERDICT_SRC))()
_G.Verdict = V
check(type(V) == "table", "Verdict loads")

local function verdictP(cand, eq, class, key, ctx, level, pool)
  local s = { class = class, weightsKey = key, level = level, context = ctx }
  return V.orderVerdict(cand, eq, s, nil, V.profileFor(s), nil, pool)
end

-- The owner's measured snapshot (the spec corpus's TOTALS, through
-- the engine's own poolFromTotals): Intellect 123, Spirit 105,
-- Stamina 117, Healing 62, SpellDamage 54.
local TOTALS = {
  pool = 2500, crit = 6.38, bonusHealing = 62, bonusDamage = 54, level = 39,
  regenCasting = 5.5885, regenMeasured = false,
  spell = { id = 19939, name = "Holy Light", rank = 5, cost = 190, castTimeMs = 2500 },
  stats = { Intellect = 123, Spirit = 105, Stamina = 117 },
}
local POOL = V.poolFromTotals(TOTALS)
check(POOL.Healing == 62 and POOL.Intellect == 123 and POOL.Spirit == 105,
  "the measured snapshot reads through poolFromTotals")

local ELDERS = { Armor = 19, Stamina = 4, Spirit = 2, SpellPower = 2 }
local WINDCHASER = { Armor = 25, Agility = 2, Intellect = 9 }
local SILKSTREAM = { Armor = 22, Stamina = 4, Intellect = 5, Spirit = 4 }

-- ════════════════════════════════════════════════════════════════════
-- A/B. THE OWNER'S PAIRS IN DUNGEON
-- ════════════════════════════════════════════════════════════════════
local av = verdictP(WINDCHASER, ELDERS, "PALADIN", "holy", "dungeon", 39, POOL)
print("A. Windchaser, Dungeon: " .. tostring(av))
check(av == "UPGRADE",
  "A: Windchaser converts in Dungeon at the healer 1-to-1 (+9 Intellect, "
    .. "7.32% of 123, against −2 Healing, 3.23% of 62; got " .. tostring(av) .. ")")
local bv = verdictP(SILKSTREAM, ELDERS, "PALADIN", "holy", "dungeon", 39, POOL)
print("B. Silkstream, Dungeon: " .. tostring(bv))
check(bv == "UPGRADE",
  "B: Silkstream converts in Dungeon at the healer 1-to-1 (+5 Intellect, "
    .. "4.07%, against the same −2 Healing; got " .. tostring(bv) .. ")")

-- ════════════════════════════════════════════════════════════════════
-- C/D. THE CONTROLS: RAID STAYS 3-TO-1, LEVELING UNTOUCHED
-- ════════════════════════════════════════════════════════════════════
check(verdictP(WINDCHASER, ELDERS, "PALADIN", "holy", "raid", 39, POOL) == "TRADE_OFF",
  "C: Windchaser in Raid stays Trade-off — healers keep 3-to-1 there")
check(verdictP(SILKSTREAM, ELDERS, "PALADIN", "holy", "raid", 39, POOL) == "TRADE_OFF",
  "C: Silkstream in Raid stays Trade-off")
check(verdictP(WINDCHASER, ELDERS, "PALADIN", "holy", "leveling", 39, POOL) == "UPGRADE",
  "D: Windchaser in Leveling stays Upgrade (the Dec 4 rule)")

-- ════════════════════════════════════════════════════════════════════
-- E/F. THE CORPUS SHAPE, EVERY PROFILE FAMILY
-- ════════════════════════════════════════════════════════════════════
-- A dominant loss (−10 on a 100 pool) against a dominated gain (+30
-- on a 140 pool): the gain's share beats the loss's at 1-to-1 and
-- fails it at 3-to-1, with no other priced losses — the prototype's
-- change-1 sample construction, derived from each profile's own
-- dominance map so no profile is hand-shaped.
local BASEPOOL = { Strength = 150, Agility = 120, Stamina = 130,
  Intellect = 114, Spirit = 105, Armor = 2000,
  Healing = 100, SpellDamage = 30, Defense = 350,
  Crit = 140, MP5 = 40, Hit = 100, Haste = 100, ExpertiseRating = 100,
  AttackPower = 400, Block = 100, Dodge = 100, Parry = 100 }

local function shapeVerdict(class, key, ctx)
  local s = { class = class, weightsKey = key, level = 60, context = ctx }
  local prof = V.profileFor(s)
  if prof == nil then return nil end
  local dom = V.profileDominance(prof, 60)
  if type(dom) ~= "table" then return nil end
  local keys = {}
  for w in pairs(dom) do keys[#keys + 1] = w end
  table.sort(keys)
  local D = keys[1]
  local L = D and dom[D] and dom[D][1] or nil
  if L == nil then return nil end
  local pool = {}
  for k, v in pairs(BASEPOOL) do pool[k] = v end
  pool[D], pool[L] = 100, 140
  return V.orderVerdict({ [D] = 50, [L] = 70 }, { [D] = 60, [L] = 40 },
    s, nil, prof, nil, pool)
end

local HEALERS = {
  { "PALADIN", "holy" }, { "PRIEST", "disc" }, { "PRIEST", "holy" },
  { "DRUID", "resto" }, { "SHAMAN", "resto" },
}
for _, ck in ipairs(HEALERS) do
  local dv = shapeVerdict(ck[1], ck[2], "dungeon")
  check(dv == "UPGRADE",
    "E: " .. ck[1] .. "/" .. ck[2] .. " converts in Dungeon (got " .. tostring(dv) .. ")")
  local rv = shapeVerdict(ck[1], ck[2], "raid")
  check(rv == "TRADE_OFF",
    "E: " .. ck[1] .. "/" .. ck[2] .. " stays Trade-off in Raid (got " .. tostring(rv) .. ")")
end

local NON_HEALERS = {
  { "WARRIOR", "fury" }, { "MAGE", "frost" }, { "PRIEST", "shadow" },
  { "DRUID", "balance" }, { "SHAMAN", "elemental" }, { "ROGUE", "combat" },
  { "HUNTER", "marksmanship" }, { "WARLOCK", "affliction" },
}
for _, ck in ipairs(NON_HEALERS) do
  local dv = shapeVerdict(ck[1], ck[2], "dungeon")
  check(dv == "TRADE_OFF",
    "F: " .. ck[1] .. "/" .. ck[2] .. " keeps the 3-to-1 in Dungeon — "
      .. "the arm is healers only (got " .. tostring(dv) .. ")")
end

print(("touchstone_dungeon_healer_tier_spec: %d check(s), %d failed"):format(checks, failed))
os.exit(failed == 0 and 0 or 1)
