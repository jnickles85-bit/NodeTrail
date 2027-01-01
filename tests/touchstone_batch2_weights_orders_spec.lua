-- touchstone_batch2_weights_orders_spec.lua — focused regression tests for Batch 2 PR 2
-- (F-17 per-spec weightsKey routing, R-09, HUN-06, M-10, D-07, W-07, P-14,
-- SHM-12 both halves with SHAMAN.melee untouched, SHM-13, D-02 4-key ORDERS.DRUID
-- + ChestAdvisor GEAR_SPECS/orderWordAgreesWithRecorded, PRI-05 Shadow half only
-- with PRIEST.healer untouched, and Warlock 3-way split).
--
-- Fictional names only (Alice Smith).
-- Run from the repo root:  lua5.1 tests/touchstone_batch2_weights_orders_spec.lua

local here = (arg and arg[0] or "tests/touchstone_batch2_weights_orders_spec.lua"):match("^(.*)[/\\][^/\\]*$") or "."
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
local function eq(a, b, msg)
  check(a == b, ("%s (got %s, want %s)"):format(msg, tostring(a), tostring(b)))
end
local function near(a, b, msg)
  check(type(a) == "number" and math.abs(a - b) < 1e-9,
    ("%s (got %s, want %s)"):format(msg, tostring(a), tostring(b)))
end

_G.UnitLevel = function() return 60 end
_G.StatForge = {}
local SF_W = assert(loadfile(TOUCH .. "Weights.lua"))()
local V = assert(loadfile(TOUCH .. "ChestAdvisor/Verdict.lua"))()
_G.Verdict = V
check(type(SF_W) == "table" and type(V) == "table", "Weights.lua and Verdict.lua load")

-- 1. 28-key schema lock + provenance on every new/modified table
local KEYS = V.WEIGHT_KEYS
check(type(KEYS) == "table" and #KEYS == 28, "28-key WEIGHT_KEYS schema lock preserved")
local function checkTableSchema(label, t)
  check(type(t) == "table", label .. " exists")
  if type(t) ~= "table" then return end
  for _, k in ipairs(KEYS) do
    check(type(t[k]) == "number", label .. " carries numeric key " .. k)
  end
  check(t.BARM == t.ARMOR, label .. " preserves BARM == ARMOR")
  check(t.BLC == t.BLOCK, label .. " preserves BLC == BLOCK")
  check(type(t.source) == "string" and t.source ~= "", label .. " carries non-empty source")
  check(type(t.directional) == "table", label .. " carries directional table")
end
for _, pair in ipairs({
  { "ROGUE.melee", SF_W.ROGUE.melee },
  { "HUNTER.melee", SF_W.HUNTER.melee },
  { "HUNTER.survival", SF_W.HUNTER.survival },
  { "MAGE.spell", SF_W.MAGE.spell },
  { "MAGE.arcane", SF_W.MAGE.arcane },
  { "MAGE.fire", SF_W.MAGE.fire },
  { "MAGE.frost", SF_W.MAGE.frost },
  { "WARLOCK.affliction", SF_W.WARLOCK.affliction },
  { "WARLOCK.demonology", SF_W.WARLOCK.demonology },
  { "WARLOCK.destruction", SF_W.WARLOCK.destruction },
  { "DRUID.damager", SF_W.DRUID.damager },
  { "DRUID.tank", SF_W.DRUID.tank },
  { "WARRIOR.tank", SF_W.WARRIOR.tank },
  { "PALADIN.melee", SF_W.PALADIN.melee },
  { "PALADIN.spell", SF_W.PALADIN.spell },
  { "SHAMAN.spell", SF_W.SHAMAN.spell },
  { "SHAMAN.healer", SF_W.SHAMAN.healer },
  { "PRIEST.spell", SF_W.PRIEST.spell },
  { "PRIEST.damager", SF_W.PRIEST.damager },
}) do checkTableSchema(pair[1], pair[2]) end

-- 2. F-17 weightsFor optional weightsKey routing
do
  eq(V.weightsFor("WARLOCK", "spell", "DAMAGER", "affliction"), SF_W.WARLOCK.affliction,
    "F-17: Warlock affliction routes to WARLOCK.affliction")
  eq(V.weightsFor("WARLOCK", "spell", "DAMAGER", "demonology"), SF_W.WARLOCK.demonology,
    "F-17: Warlock demonology routes to WARLOCK.demonology")
  eq(V.weightsFor("WARLOCK", "spell", "DAMAGER", "destruction"), SF_W.WARLOCK.destruction,
    "F-17: Warlock destruction routes to WARLOCK.destruction")
  eq(V.weightsFor("WARLOCK", "spell", "DAMAGER"), SF_W.WARLOCK.spell,
    "F-17: Warlock with no weightsKey falls back to WARLOCK.spell")
  eq(V.weightsFor("MAGE", "spell", "DAMAGER", "arcane"), SF_W.MAGE.arcane, "F-17: Mage arcane routes")
  eq(V.weightsFor("MAGE", "spell", "DAMAGER", "fire"), SF_W.MAGE.fire, "F-17: Mage fire routes")
  eq(V.weightsFor("MAGE", "spell", "DAMAGER", "frost"), SF_W.MAGE.frost, "F-17: Mage frost routes")
  eq(V.weightsFor("HUNTER", "melee", "DAMAGER", "survival"), SF_W.HUNTER.survival,
    "F-17: Hunter survival routes to HUNTER.survival")
  eq(V.weightsFor("HUNTER", "melee", "DAMAGER", "marksmanship"), SF_W.HUNTER.melee,
    "F-17: Hunter marksmanship falls back to HUNTER.melee")
end

-- 3. Approved Batch 2 weight numbers
do
  -- R-09
  near(SF_W.ROGUE.melee.STR, 0.4, "R-09: ROGUE.melee STR = 0.4")
  near(SF_W.ROGUE.melee.AP, 0.4, "R-09: ROGUE.melee AP = 0.4")
  near(SF_W.ROGUE.melee.HIT, 1.0, "R-09: ROGUE.melee HIT = 1.0")
  check(SF_W.ROGUE.melee.HIT > SF_W.ROGUE.melee.CRIT, "R-09: HIT > CRIT")
  -- HUN-06
  near(SF_W.HUNTER.melee.AP, 0.45, "HUN-06: HUNTER.melee AP = 0.45")
  near(SF_W.HUNTER.melee.MP5, 0.2, "HUN-06: HUNTER.melee MP5 = 0.2")
  near(SF_W.HUNTER.survival.STR, 0.45, "HUN-06: HUNTER.survival STR = 0.45")
  -- M-10
  near(SF_W.MAGE.spell.SPARCANE, 1.0, "M-10: MAGE.spell SPARCANE = 1.0")
  near(SF_W.MAGE.arcane.SPARCANE, 1.0, "M-10: MAGE.arcane SPARCANE = 1.0")
  near(SF_W.MAGE.arcane.SPFIRE, 0.25, "M-10: MAGE.arcane SPFIRE = 0.25")
  near(SF_W.MAGE.arcane.SPFROST, 0, "M-10: MAGE.arcane SPFROST = 0")
  near(SF_W.MAGE.fire.SPFIRE, 1.0, "M-10: MAGE.fire SPFIRE = 1.0")
  near(SF_W.MAGE.fire.SPARCANE, 0.15, "M-10: MAGE.fire SPARCANE = 0.15")
  near(SF_W.MAGE.fire.INT, 0.6, "M-10: MAGE.fire INT = 0.6")
  near(SF_W.MAGE.frost.SPFROST, 1.0, "M-10: MAGE.frost SPFROST = 1.0")
  near(SF_W.MAGE.frost.SPFIRE, 0, "M-10: MAGE.frost SPFIRE = 0")
  near(SF_W.MAGE.frost.SPARCANE, 0, "M-10: MAGE.frost SPARCANE = 0")
  -- Warlock split: Destruction SPFIRE > SPSHADOW; Affliction/Demonology keep Shadow on top
  near(SF_W.WARLOCK.affliction.SPSHADOW, 1.0, "Warlock aff SPSHADOW = 1.0")
  near(SF_W.WARLOCK.affliction.SPFIRE, 0, "Warlock aff SPFIRE = 0")
  near(SF_W.WARLOCK.demonology.SPSHADOW, 1.0, "Warlock demo SPSHADOW = 1.0")
  near(SF_W.WARLOCK.demonology.SPFIRE, 0.5, "Warlock demo SPFIRE = 0.5")
  near(SF_W.WARLOCK.destruction.SPFIRE, 1.0, "Warlock dest SPFIRE = 1.0")
  near(SF_W.WARLOCK.destruction.SPSHADOW, 0.6, "Warlock dest SPSHADOW = 0.6")
  check(SF_W.WARLOCK.destruction.SPFIRE > SF_W.WARLOCK.destruction.SPSHADOW,
    "Warlock destruction inverts SPFIRE > SPSHADOW")
  -- D-07
  near(SF_W.DRUID.damager.SPARCANE, 0.8, "D-07: DRUID.damager SPARCANE = 0.8")
  near(SF_W.DRUID.damager.SPNATURE, 0.5, "D-07: DRUID.damager SPNATURE = 0.5")
  near(SF_W.DRUID.tank.HIT, 0.5, "D-07: DRUID.tank HIT = 0.5")
  near(SF_W.DRUID.tank.AP, 0.2, "D-07: DRUID.tank AP = 0.2")
  near(SF_W.DRUID.tank.FAP, 0, "B4-67 / D-10: DRUID.tank FAP = 0 (stripped; key kept for 28-key schema)")
  near(SF_W.DRUID.tank.CRIT, 0.3, "D-07: DRUID.tank CRIT = 0.3")
  -- W-07
  near(SF_W.WARRIOR.tank.HP5, 0, "W-07: WARRIOR.tank HP5 = 0")
  near(SF_W.WARRIOR.tank.CRIT, 0.3, "W-07: WARRIOR.tank CRIT = 0.3")
  -- P-14
  near(SF_W.PALADIN.melee.INT, 0.18, "P-14: PALADIN.melee INT = 0.18")
  near(SF_W.PALADIN.melee.SPHOLY, 0.3, "P-14: PALADIN.melee SPHOLY = 0.3")
  near(SF_W.PALADIN.spell.CRIT, 1.0, "P-14: PALADIN.spell CRIT = 1.0")
  near(SF_W.PALADIN.spell.INT, 0.9, "P-14: PALADIN.spell INT = 0.9")
  near(SF_W.PALADIN.spell.MP5, 0.7, "P-14: PALADIN.spell MP5 = 0.7")
  near(SF_W.PALADIN.spell.SPI, 0.5, "P-14: PALADIN.spell SPI = 0.5")
  near(SF_W.PALADIN.spell.HEAL, 1.2, "P-14: PALADIN.spell keeps HEAL = 1.2")
  near(SF_W.PALADIN.spell.SPOW, 0, "P-14: PALADIN.spell keeps SPOW = 0")
  -- SHM-12 (SHAMAN.melee untouched)
  near(SF_W.SHAMAN.spell.HIT, 1.0, "SHM-12: SHAMAN.spell HIT = 1.0")
  near(SF_W.SHAMAN.spell.CRIT, 0.9, "SHM-12: SHAMAN.spell CRIT = 0.9")
  near(SF_W.SHAMAN.spell.SPFIRE, 0.4, "SHM-12: SHAMAN.spell SPFIRE = 0.4")
  near(SF_W.SHAMAN.spell.INT, 0.7, "SHM-12: SHAMAN.spell INT = 0.7")
  near(SF_W.SHAMAN.spell.SPI, 0.3, "SHM-12: SHAMAN.spell SPI = 0.3")
  near(SF_W.SHAMAN.spell.MP5, 0.3, "SHM-12: SHAMAN.spell MP5 = 0.3")
  near(SF_W.SHAMAN.healer.CRIT, 0.9, "SHM-12: SHAMAN.healer CRIT = 0.9")
  near(SF_W.SHAMAN.healer.INT, 0.7, "SHM-12: SHAMAN.healer INT = 0.7")
  near(SF_W.SHAMAN.healer.SPI, 0.5, "SHM-12: SHAMAN.healer SPI = 0.5")
  near(SF_W.SHAMAN.healer.MP5, 0.4, "SHM-12: SHAMAN.healer MP5 = 0.4")
  near(SF_W.SHAMAN.healer.HEAL, 1.0, "SHM-12: SHAMAN.healer keeps HEAL = 1.0")
  near(SF_W.SHAMAN.healer.SPOW, 0, "SHM-12: SHAMAN.healer keeps SPOW = 0")
  near(SF_W.SHAMAN.melee.STR, 1.0, "SHM-12: SHAMAN.melee untouched (STR = 1.0)")
  -- PRI-05 Shadow half on PRIEST.damager only; PRIEST.spell keeps pre-override copy; PRIEST.healer HELD untouched
  near(SF_W.PRIEST.damager.SPSHADOW, 1.2, "PRI-05: PRIEST.damager SPSHADOW = 1.2")
  near(SF_W.PRIEST.damager.HIT, 1.0, "PRI-05: PRIEST.damager HIT = 1.0")
  near(SF_W.PRIEST.damager.CRIT, 0.9, "PRI-05: PRIEST.damager CRIT = 0.9")
  near(SF_W.PRIEST.damager.INT, 0.8, "PRI-05: PRIEST.damager INT = 0.8")
  near(SF_W.PRIEST.damager.SPI, 0.4, "PRI-05: PRIEST.damager SPI = 0.4")
  near(SF_W.PRIEST.damager.MP5, 0.4, "PRI-05: PRIEST.damager MP5 = 0.4")
  check(SF_W.PRIEST.spell ~= SF_W.PRIEST.damager,
    "Note 1: PRIEST.spell is its own table, separate from PRIEST.damager")
  near(SF_W.PRIEST.spell.SPSHADOW, 1.0, "Note 1: PRIEST.spell keeps pre-override SPSHADOW = 1.0")
  near(SF_W.PRIEST.spell.HIT, 0.4, "Note 1: PRIEST.spell keeps pre-override HIT = 0.4")
  near(SF_W.PRIEST.spell.CRIT, 0.5, "Note 1: PRIEST.spell keeps pre-override CRIT = 0.5")
  near(SF_W.PRIEST.spell.SPI, 0.6, "Note 1: PRIEST.spell keeps pre-override SPI = 0.6")
  near(SF_W.PRIEST.spell.MP5, 0.6, "Note 1: PRIEST.spell keeps pre-override MP5 = 0.6")
  check(SF_W.PRIEST.healer.source:find("PRI-05", 1, true) == nil,
    "PRI-05: PRIEST.healer is HELD untouched")
end

-- 4. ORDERS + SHM-13
do
  local function ord(t) return table.concat(t or {}, ",") end
  eq(ord(V.ORDERS.HUNTER.melee), "Agility,Intellect,Stamina",
    "HUN-06: ORDERS.HUNTER.melee updated")
  eq(ord(V.ORDERS.SHAMAN.spell), "Intellect,Spirit,Stamina",
    "SHM-12: ORDERS.SHAMAN.spell updated")
  eq(ord(V.ORDERS.DRUID.melee), "Strength,Agility,Stamina", "D-02: ORDERS.DRUID.melee")
  eq(ord(V.ORDERS.DRUID.tank), "Stamina,Agility,Strength", "D-02: ORDERS.DRUID.tank")
  eq(ord(V.ORDERS.DRUID.spell), "Intellect,Spirit,Stamina", "D-02: ORDERS.DRUID.spell")
  eq(ord(V.ORDERS.DRUID.healer), "Spirit,Intellect,Stamina", "D-02: ORDERS.DRUID.healer")
  check(V.OFF_HAND_BUCKETS.SHAMAN.contested == nil,
    "SHM-13: OFF_HAND_BUCKETS.SHAMAN.contested removed")
  -- D-02 runtime: Restoration Druid with role = "healer" passes healingContext.
  check(V.healingContext({ class = "DRUID", weightsKey = "resto", role = "healer",
      clientRole = "HEALER", context = "dungeon", level = 60 }) == true,
    "D-02: Verdict.healingContext accepts DRUID role = 'healer' in dungeon")
  check(V.healerRoleHint({ class = "DRUID", weightsKey = "resto", role = "healer",
      clientRole = "HEALER", context = "leveling", level = 30 }) == true,
    "D-02: Verdict.healerRoleHint fires for DRUID role = 'healer' in leveling")
end

print(("touchstone_batch2_weights_orders_spec: %d check(s), %d failed"):format(checks, failed))
if failed == 0 then print("touchstone_batch2_weights_orders_spec: ok") end
os.exit(failed == 0 and 0 or 1)
