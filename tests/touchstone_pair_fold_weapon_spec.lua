-- touchstone_pair_fold_weapon_spec.lua — the two-opponent fold's
-- weapon arm (Jeremy's ruling, Dec 5, 2026): a generic one-hander can
-- go in EITHER hand, so on a character who can dual-wield it is judged
-- against the off-hand weapon as well as the main hand, and the better
-- verdict stands.
--
-- W1. THE FOLD. A rogue wears a 24.0-DPS main hand and a 6.0-DPS
--     off-hand weapon. The 14.0-DPS candidate loses the main-hand
--     judgement (even counting the promotion of the worn main hand
--     into the off hand, the pair gets worse) and beats the off-hand
--     weapon outright. The shipped advisor judged the main hand only
--     and answered NOT_UPGRADE; the fold answers UPGRADE against the
--     off-hand weapon, with the main-hand judgement as pairAlt.
--     (Falsifier: the pre-fold tree answers NOT_UPGRADE here.)
-- W2. THE CONTROL. The same rogue with a SHIELD in the off hand: the
--     worn off hand is not a weapon, so there is no second judgement —
--     the row is the main-hand judgement alone and pairAlt is absent.
--
-- WHAT THE HARNESS CANNOT REACH, stated plainly: the fold's judgement
-- against the off hand runs through compareWeapon's off-hand channel
-- inside the real scan, which is what W1 drives. What no spec here can
-- prove is the live client's own equip-location read for a worn
-- one-hander (a real INVTYPE_WEAPON in slot 17) — the stub deals the
-- tokens; the in-game check is Jeremy's.
--
-- Run from the repo root:  lua5.1 tests/touchstone_pair_fold_weapon_spec.lua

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
-- The world: a Combat rogue, level 40, leveling context — a class
-- whose off hand holds a weapon (Verdict.offHandHoldsWeapon).
-- ═══════════════════════════════════════════════════════════════════════════════
local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install({ width = 1920, height = 1080 })

tinsert = table.insert
tremove = table.remove
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
MightiePackDB = { modules = {} }
StatForgeDB = { ui = { scale = 1 }, firstUse = false }
ChestAdvisorDB = { gearFor = "combat", context = "leveling" }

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

local CAND   = link(9601, "Candidate Kris")
local MH     = link(9602, "Warlord's Sword")
local OH     = link(9603, "Worn Shiv")
local SHIELD = link(9604, "Aegis of the Falcon")

local LINES = {
  [CAND]   = { "Candidate Kris", "One-Hand  Dagger",
    "24 - 32 Damage  Speed 2.00", "(14.0 damage per second)",
    "Durability 55 / 55" },
  [MH]     = { "Warlord's Sword", "Main Hand  Sword",
    "40 - 56 Damage  Speed 2.00", "(24.0 damage per second)",
    "Durability 65 / 65" },
  [OH]     = { "Worn Shiv", "Off Hand  Dagger",
    "10 - 14 Damage  Speed 2.00", "(6.0 damage per second)",
    "Durability 40 / 40" },
  [SHIELD] = { "Aegis of the Falcon", "Off Hand  Shield",
    "210 Armor", "12 Block", "Durability 60 / 60" },
}
local TOKEN = {
  [9601] = "INVTYPE_WEAPON",
  [9602] = "INVTYPE_WEAPONMAINHAND",
  [9603] = "INVTYPE_WEAPONOFFHAND",
  [9604] = "INVTYPE_SHIELD",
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
function UnitClass(unit) if unit == "player" then return "Rogue", "ROGUE", 4 end end
function UnitLevel(unit) if unit == "player" then return 40 end end
function UnitName(unit) if unit == "player" then return "Testrogue" end end
C_Item = {
  GetItemInfoInstant = function(id)
    return id, "Item " .. tostring(id), nil, TOKEN[id] or "INVTYPE_WEAPON", 0, 14, 4
  end,
  GetItemInfo = function(l)
    local lines = LINES[l]
    local id = l and tonumber(l:match("item:(%d+)")) or nil
    return lines and lines[1] or nil, l, 3, 70, 1, "Weapon", "Misc",
      1, (id and TOKEN[id]) or "INVTYPE_WEAPON", nil, 500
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
check(type(CA) == "table", "the vendored tree loads (ChestAdvisor)")
if type(CA) ~= "table" then
  io.stderr:write("cannot continue without the vendored tree\n")
  os.exit(1)
end
local okEnable, enableErr = pcall(CA.Enable)
check(okEnable, "ChestAdvisor.Enable: " .. tostring(enableErr))
ChestAdvisorDB.gearFor = "combat"
ChestAdvisorDB.context = "leveling"

local TOTALS = {
  stats = { Strength = 90, Agility = 130, Stamina = 95,
    Intellect = 40, Spirit = 45, Armor = 900, AttackPower = 220 },
}
CA._totals = function() local t = {} for k, v in pairs(TOTALS) do t[k] = v end return t end

local bagButton = CreateFrame("Button", "Bag0Slot1")
_G["Bag0Slot1"] = bagButton

local function judge(candLink, candID)
  BAG_ITEM = { hyperlink = candLink, itemID = candID }
  CA._invalidateJudgements("pair fold weapon spec")
  local rows = CA.scan()
  return type(rows) == "table" and rows[candLink] or nil
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- W1. THE FOLD: the candidate beats the off-hand weapon and loses the
-- main-hand judgement — the row is the UPGRADE, against the shiv.
-- ═══════════════════════════════════════════════════════════════════════════════
WORN = { [16] = MH, [17] = OH }
WORN_IDS = { [16] = 9602, [17] = 9603 }
local row = judge(CAND, 9601)
check(type(row) == "table" and row.verdict == "UPGRADE",
  "W1: the fold answers UPGRADE via the off-hand weapon (got "
    .. tostring(type(row) == "table" and row.verdict or row) .. " / "
    .. tostring(type(row) == "table" and row.reason or "") .. ")")
check(type(row) == "table" and row.wornLink == OH,
  "W1: the named opponent is the off-hand weapon")
check(type(row) == "table" and type(row.pairAlt) == "table"
    and row.pairAlt.verdict == "NOT_UPGRADE"
    and row.pairAlt.wornLink == MH,
  "W1: the main-hand NOT_UPGRADE rides as pairAlt (got "
    .. tostring(type(row) == "table" and type(row.pairAlt) == "table"
      and row.pairAlt.verdict or row) .. ")")

-- ═══════════════════════════════════════════════════════════════════════════════
-- W2. THE CONTROL: a shield in the off hand — no weapon to judge
-- against, so no fold. The row is the main-hand judgement alone.
-- ═══════════════════════════════════════════════════════════════════════════════
WORN = { [16] = MH, [17] = SHIELD }
WORN_IDS = { [16] = 9602, [17] = 9604 }
row = judge(CAND, 9601)
check(type(row) == "table" and row.verdict == "NOT_UPGRADE",
  "W2: with a shield off hand the row stays the main-hand judgement (got "
    .. tostring(type(row) == "table" and row.verdict or row) .. ")")
check(type(row) == "table" and row.wornLink == MH,
  "W2: the named opponent is the main-hand weapon")
check(type(row) == "table" and row.pairAlt == nil,
  "W2: no fold, no pairAlt")

print("")
if failed > 0 then
  print(("%d of %d check(s) failed"):format(failed, checks))
  os.exit(1)
end
print(("%d check(s) passed: a dual-wielder's one-hander is judged "
  .. "against both hands and the better verdict stands; a shield in "
  .. "the off hand means no second judgement"):format(checks))
