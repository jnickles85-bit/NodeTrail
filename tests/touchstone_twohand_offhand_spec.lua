-- touchstone_twohand_offhand_spec.lua — the Fishing Pole verdict
-- (reported Dec 1, 2026 by a friend of the owner, on the shipped build:
-- a 1.0-dps Fishing Pole read "Upgrade — decided by Weapon DPS" over a
-- dual-wielded 12.7-dps axe + 16.9-dps dagger).
--
-- THE DEFECT. A two-hand candidate against a dual-wielder takes the W0
-- path: ChestAdvisor._twoHandCombinedWorn builds the combined worn side.
-- Its off-hand classification recognised INVTYPE_WEAPONOFFHAND as a
-- weapon half and the OFF_HAND_TOKENS as proven non-weapons — and
-- anything else was "not classified", offClear = false. A generic
-- one-hander worn in slot 17 carries the token INVTYPE_WEAPON, so it
-- landed in that bucket: the pair-DPS injection (which needs both halves
-- cleared) never happened, the combined side reached the tier walk with
-- NO WeaponDps, and Verdict.orderVerdict's signedDelta read the absent
-- worn word as 0 — pole 1.0 − worn 0 = "+1 WeaponDps", a gain on the
-- profile's FIRST tier, after which dominance forgave the stat losses.
-- (The trace reproduced the friend's row verbatim on the shipped tree;
-- the same side with the pair DPS injected answers NOT_UPGRADE.) The
-- "(partial read: 'Dagger of Deals' ignored)" disclosure on the row was
-- a cosmetic passenger: a combined side has two name lines and the
-- reader exempts only position 1, so the off half's name fell into the
-- ignored bucket while its stats were counted all along.
--
-- THE FIX, three parts.
--   A. twoHandCombinedWorn treats INVTYPE_WEAPON worn in the off hand
--      as a weapon half, exactly like INVTYPE_WEAPONOFFHAND — the code
--      already rules this (offHandGate's G6: a one-hander worn in the
--      off hand is a WEAPON; INVTYPE_WEAPON is positional, resolved by
--      the slot it is worn in). It reads a DPS, contributes at
--      OFFHAND_DPS_FACTOR, and the 50% factor note names the fact.
--   B. Defence in depth in Verdict.compareWeapon's order branch: a
--      FILLED worn slot whose side yielded no DPS, against a candidate
--      that carries one, fails closed — UNKNOWN, "cannot read the worn
--      weapon's damage-per-second" (compareDPS's own sentence) — instead
--      of folding a one-sided WeaponDps into the tier walk.
--   C. The combined line list drops the off half's name line: the
--      comparator never needs a second name, and the misleading
--      partial-read disclosure on W0 rows goes away.
--
-- LEVELS. S1 and S3 are full scans in the pair-slot spec's mold (a real
-- scan over a real bag; the Gear-for chosen pick names the same
-- Marksmanship registry entry the friend's talents named, so the same
-- order profile and branch decide). S2, S4 and S5 drive the published
-- seam (ChestAdvisor._twoHandCombinedWorn) and the comparator directly:
-- the seam is the unit the W0 contract lives on, and S5's unreadable
-- half is a shape the scan's item reads cannot be made to produce
-- through the stubbed client. S1 is the falsifier — it FAILS on the
-- tree without the fix (UPGRADE / "+1 WeaponDps"); S2's INVTYPE_WEAPON
-- arm and S5 fail there too.
--
-- Run from the repo root:  lua5.1 tests/touchstone_twohand_offhand_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."

local failed, checks = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

local TOUCH = root .. "/MightiePack/Modules/Touchstone/"

-- ═══════════════════════════════════════════════════════════════════════════════
-- The world: a level-24 Marksmanship hunter dual-wielding the friend's
-- exact pair, with the friend's exact candidate in the bag. A second
-- two-hander (30.0 dps, no stats) is the honest-upgrade control. The
-- worn world is mutable so each scenario re-deals and rescans.
-- ═══════════════════════════════════════════════════════════════════════════════
local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install({ width = 1920, height = 1080 })

tinsert = table.insert
tremove = table.remove
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
MightiePackDB = { modules = {} }
StatForgeDB = { ui = { scale = 1 }, firstUse = false }
ChestAdvisorDB = { gearFor = "auto", context = "leveling" }

local pkg = { PackVersion = function() return "0.5.0" end }
_G.MightiePack = pkg

local COMBAT = false
InCombatLockdown = function() return COMBAT end
UnitAffectingCombat = function() return COMBAT end

local postCall = nil
TooltipDataProcessor = {
  AddTooltipPostCall = function(kind, fn) postCall = fn end,
}
Enum = { TooltipDataType = { Item = 0 } }
CreateColor = function(r, g, b)
  return { GetRGB = function() return r, g, b end }
end

local function link(id, name)
  return ("|cnIQ3:|Hitem:%d::::::::70:1::::::|h[%s]|h|r"):format(id, name)
end

local CLEAVER = link(9301, "Ridge Cleaver of the Falcon")
local DAGGER  = link(9302, "Dagger of Deals")
local POLE    = link(9303, "Fishing Pole")
local BLADE   = link(9304, "Warlord's Greatblade")

local CLEAVER_LINES = { "Ridge Cleaver of the Falcon", "Main Hand  Axe",
  "19 - 37 Damage  Speed 2.20", "(12.7 damage per second)",
  "+3 Agility", "+3 Intellect", "Durability 65 / 65", "Requires Level 20" }
local DAGGER_LINES = { "Dagger of Deals", "One-Hand  Dagger",
  "21 - 40 Damage  Speed 1.80", "(16.9 damage per second)",
  "+4 Agility", "+3 Stamina", "Durability 55 / 55" }
local POLE_LINES = { "Fishing Pole", "Two-Hand  Fishing Pole",
  "2 - 4 Damage  Speed 3.00", "(1.0 damage per second)",
  "Durability 16 / 16" }
-- The same dagger with its damage arithmetic unreadable: filled, worn,
-- and carrying no DPS the reader can take.
local BROKEN_DAGGER_LINES = { "Dagger of Deals", "One-Hand  Dagger",
  "+4 Agility", "+3 Stamina", "Durability 55 / 55" }
local SHIELD_LINES = { "Aegis of the Falcon", "Off Hand  Shield",
  "210 Armor", "12 Block", "Durability 60 / 60" }

local LINES = {
  [CLEAVER] = CLEAVER_LINES,
  [DAGGER]  = DAGGER_LINES,
  [POLE]    = POLE_LINES,
  [BLADE]   = { "Warlord's Greatblade", "Two-Hand  Sword",
    "45 - 75 Damage  Speed 2.00", "(30.0 damage per second)",
    "Durability 40 / 40" },
}
local TOKEN = {
  [9301] = "INVTYPE_WEAPONMAINHAND", [9302] = "INVTYPE_WEAPON",
  [9303] = "INVTYPE_2HWEAPON",       [9304] = "INVTYPE_2HWEAPON",
}

local WORN, WORN_IDS = {}, {}
function GetInventoryItemLink(unit, slot)
  if unit == "player" then return WORN[slot] end
  return nil
end
function GetInventoryItemID(unit, slot)
  if unit == "player" then return WORN_IDS[slot] end
  return nil
end
function UnitClass(unit) if unit == "player" then return "Hunter", "HUNTER", 3 end end
function UnitLevel(unit) if unit == "player" then return 24 end end
function UnitName(unit) if unit == "player" then return "Friend" end end
C_Item = {
  GetItemInfoInstant = function(id)
    return id, "Item " .. tostring(id), nil, TOKEN[id] or "INVTYPE_2HWEAPON", 0, 14, 4
  end,
  GetItemInfo = function(l)
    local lines = LINES[l]
    local id = l and tonumber(l:match("item:(%d+)")) or nil
    return lines and lines[1] or nil, l, 3, 70, 1, "Weapon", "Misc",
      1, (id and TOKEN[id]) or "INVTYPE_2HWEAPON", nil, 500
  end,
}
C_PlayerInfo = { CanUseItem = function() return true end }

local BAG_ITEM = nil
C_Container = {
  GetContainerNumSlots = function(bag) if bag == 0 then return 1 end return 0 end,
  GetContainerItemInfo = function(bag, slot)
    if bag == 0 and slot == 1 then return BAG_ITEM end
    return nil
  end,
}
C_TooltipInfo = {
  GetHyperlink = function(l)
    local lines = LINES[l]
    if lines == nil then return nil end
    return { lines = lines }
  end,
}

local function loadFile(name)
  local chunk, err = loadfile(TOUCH .. name)
  check(chunk ~= nil, "loadfile " .. name .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. name .. ": " .. tostring(e))
end

for _, name in ipairs({
  "Bootstrap.lua", "Constants.lua", "Weights.lua", "UI.lua",
  "UpgradesTab.lua", "LogTab.lua",
  "ChestAdvisor/Marks.lua", "ChestAdvisor/Verdict.lua", "ChestAdvisor/StatOrders.lua",
  "ChestAdvisor/Arbitration.lua", "ChestAdvisor/ChestAdvisor.lua", "GearAPI.lua",
}) do
  loadFile(name)
end

local CA = _G.ChestAdvisor
local V = _G.Verdict
check(type(CA) == "table", "the vendored tree loads (ChestAdvisor)")
check(type(V) == "table", "the vendored tree loads (Verdict)")
if type(CA) ~= "table" or type(V) ~= "table" then
  io.stderr:write("cannot continue without the vendored tree\n")
  os.exit(1)
end
local okEnable, enableErr = pcall(CA.Enable)
check(okEnable, "ChestAdvisor.Enable: " .. tostring(enableErr))
local okSet, setErr = CA.setGearFor("marksmanship")
check(okSet == true, "Gear for Marksmanship is set: " .. tostring(setErr))
ChestAdvisorDB.context = "leveling"

local TOTALS = { level = 24, stats = { Agility = 90, Intellect = 55, Stamina = 70 } }
CA._totals = function()
  local t = {}
  for k, v in pairs(TOTALS) do t[k] = v end
  return t
end

local bagButton = CreateFrame("Button", "Bag0Slot1")
_G["Bag0Slot1"] = bagButton

local function judge(candLink, candID)
  BAG_ITEM = { hyperlink = candLink, itemID = candID }
  CA._invalidateJudgements("twohand offhand spec")
  local rows = CA.scan()
  return type(rows) == "table" and rows[candLink] or nil
end

local function near(a, b) return type(a) == "number" and math.abs(a - b) < 0.001 end

-- ═══════════════════════════════════════════════════════════════════════════════
-- S6. READER INNOCENCE. Every weapon in the friend's pair parses exactly
-- as printed — the defect was never in the reader.
-- ═══════════════════════════════════════════════════════════════════════════════
check(near(V.weaponDPS(V.weaponNumbers(POLE_LINES)), 1.0),
  "S6: the pole reads exactly 1.0 dps")
check(near(V.weaponDPS(V.weaponNumbers(CLEAVER_LINES)), 12.7),
  "S6: the cleaver reads exactly 12.7 dps")
check(near(V.weaponDPS(V.weaponNumbers(DAGGER_LINES)), 16.9),
  "S6: the dagger reads exactly 16.9 dps")

-- ═══════════════════════════════════════════════════════════════════════════════
-- S2. THE SEAM. A generic one-hander (INVTYPE_WEAPON) worn in the off
-- hand is a weapon half: the combined side carries the pair's DPS at
-- the code's own convention, 12.7 + 0.5 × 16.9 = 21.15, and the factor
-- note says so. The INVTYPE_WEAPONOFFHAND twin is the control — it
-- already read this way before the fix.
-- ═══════════════════════════════════════════════════════════════════════════════
local sideW, failW, _, notesW = CA._twoHandCombinedWorn(
  true, CLEAVER_LINES, true, DAGGER_LINES, "INVTYPE_WEAPON")
check(failW == nil and type(sideW) == "table",
  "S2: the seam builds a combined side for an INVTYPE_WEAPON off hand")
check(near(V.weaponDPS(V.weaponNumbers(sideW)), 21.15),
  "S2: the combined side carries the pair DPS 21.15 (got "
    .. tostring(V.weaponDPS(V.weaponNumbers(sideW))) .. ")")
local noteJoined = type(notesW) == "table" and table.concat(notesW, " | ") or ""
check(noteJoined:find("counted at 50%", 1, true) ~= nil,
  "S2: the factor note names the off-hand 50% for the INVTYPE_WEAPON half (got "
    .. noteJoined .. ")")
local sideO = CA._twoHandCombinedWorn(
  true, CLEAVER_LINES, true, DAGGER_LINES, "INVTYPE_WEAPONOFFHAND")
check(near(V.weaponDPS(V.weaponNumbers(sideO)), 21.15),
  "S2 control: the INVTYPE_WEAPONOFFHAND twin reads the same 21.15")

-- ═══════════════════════════════════════════════════════════════════════════════
-- S4. SHIELD CONTROL. A proven non-weapon off hand contributes its
-- legitimate zero: the pair DPS is the main hand's alone.
-- ═══════════════════════════════════════════════════════════════════════════════
local sideS = CA._twoHandCombinedWorn(
  true, CLEAVER_LINES, true, SHIELD_LINES, "INVTYPE_SHIELD")
check(near(V.weaponDPS(V.weaponNumbers(sideS)), 12.7),
  "S4: a shield off hand leaves the pair DPS at the main hand's 12.7 (got "
    .. tostring(V.weaponDPS(V.weaponNumbers(sideS))) .. ")")

-- ═══════════════════════════════════════════════════════════════════════════════
-- S5. THE UNREADABLE OFF HALF. The off-hand weapon is filled and
-- classified (INVTYPE_WEAPONOFFHAND, so Fix A's arm is not what saves
-- this), but its lines carry no readable DPS: no pair sum may be
-- injected, and the comparator must fail closed — UNKNOWN with
-- compareDPS's own sentence — never a one-sided tier walk. (On the
-- unfixed tree this is the same +1 WeaponDps UPGRADE as S1.)
-- ═══════════════════════════════════════════════════════════════════════════════
local sideB = CA._twoHandCombinedWorn(
  true, CLEAVER_LINES, true, BROKEN_DAGGER_LINES, "INVTYPE_WEAPONOFFHAND")
check(type(sideB) == "table" and V.weaponDPS(V.weaponNumbers(sideB)) == nil,
  "S5: an unreadable off half leaves the combined side with no DPS")
local SPEC = { class = "HUNTER", role = "melee", clientRole = "DAMAGER",
  weightsKey = "marksmanship", context = "leveling", profileSource = "talents",
  level = 24, order = V.classRoleOrder("HUNTER", "melee") }
local vB, rB = V.compareWeapon(POLE_LINES, sideB, true, SPEC, true, nil, nil, TOTALS)
check(vB == "UNKNOWN",
  "S5: a filled worn side with no readable DPS fails closed as UNKNOWN (got "
    .. tostring(vB) .. ")")
check(rB == "cannot read the worn weapon's damage-per-second",
  "S5: the reason is compareDPS's own fail-close sentence (got "
    .. tostring(rB) .. ")")

-- ═══════════════════════════════════════════════════════════════════════════════
-- S1. THE FALSIFIER (scan). The friend's exact pair: pole in the bag,
-- cleaver + INVTYPE_WEAPON dagger worn. The verdict must be
-- NOT_UPGRADE decided by Weapon DPS, against the cleaver's link — and
-- the off half's name must no longer be disclosed as an ignored line.
-- (On the unfixed tree: UPGRADE, "+1 WeaponDps", and "Dagger of Deals"
-- in the row's ignored list.)
-- ═══════════════════════════════════════════════════════════════════════════════
WORN = { [16] = CLEAVER, [17] = DAGGER }
WORN_IDS = { [16] = 9301, [17] = 9302 }
local row = judge(POLE, 9303)
check(type(row) == "table" and row.verdict == "NOT_UPGRADE",
  "S1: the pole is NOT_UPGRADE against the dual-wield pair (got "
    .. tostring(type(row) == "table" and row.verdict or row) .. ")")
check(type(row) == "table" and type(row.reason) == "string"
    and row.reason:find("decided by Weapon DPS", 1, true) ~= nil,
  "S1: the verdict is decided by Weapon DPS (got "
    .. tostring(type(row) == "table" and row.reason or row) .. ")")
check(type(row) == "table" and row.wornLink == CLEAVER,
  "S1: the row's opponent is the worn main hand")
local ignoredJoined = type(row) == "table" and type(row.ignored) == "table"
  and table.concat(row.ignored, " | ") or ""
check(not ignoredJoined:find("Dagger of Deals", 1, true),
  "S1: the off half's name is not disclosed as an ignored line (got "
    .. ignoredJoined .. ")")

-- ═══════════════════════════════════════════════════════════════════════════════
-- S3. HONEST UPGRADE (scan). A 30.0-dps two-hander against the same
-- pair (21.15) still upgrades, decided by Weapon DPS — the fix must not
-- make two-handers un-winnable against dual-wielders.
-- ═══════════════════════════════════════════════════════════════════════════════
row = judge(BLADE, 9304)
check(type(row) == "table" and row.verdict == "UPGRADE",
  "S3: a 30-dps two-hander still upgrades over the pair (got "
    .. tostring(type(row) == "table" and row.verdict or row) .. ")")
check(type(row) == "table" and type(row.reason) == "string"
    and row.reason:find("decided by Weapon DPS", 1, true) ~= nil,
  "S3: the verdict is decided by Weapon DPS (got "
    .. tostring(type(row) == "table" and row.reason or row) .. ")")

print("")
if failed > 0 then
  print(("%d of %d check(s) failed"):format(failed, checks))
  os.exit(1)
end
print(("%d check(s) passed: a generic one-hander worn in the off hand "
  .. "counts as a weapon half at the 50%% factor, a filled worn side "
  .. "with no readable DPS fails closed instead of reading as zero, "
  .. "and the off half's name no longer poses as an ignored line"):format(checks))
