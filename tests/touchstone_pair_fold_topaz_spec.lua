-- touchstone_pair_fold_topaz_spec.lua — THE BEFORE/AFTER FIXTURE FOR THE
-- STRENGTH -> ATTACK POWER FOLD. This file is re-run when the fold lands.
--
-- The friend's rings (a screenshot from an Enhancement shaman, Dec 5,
-- 2026):
--
--     candidate  Topaz Ring of the Gorilla   +8 Strength, +8 Intellect
--     worn       Bloodsport Band             +6 Stamina, +22 Attack Power,
--                                            +5 HP5
--     worn       Archaeic Stone of the Bandit
--                                            +4 Agility, +8 Stamina,
--                                            50 Armor, +9 Attack Power
--
-- THE DEFECT IT PINS. The shipped pair pick judged the candidate ONCE,
-- against the worn member a head-to-head between the two rings named as
-- "the weaker". Bloodsport vs Archaeic is a textbook indecisive pair
-- (a Trade-off), so the pick silently defaulted to Finger 1 — in the
-- friend's arrangement, the Bloodsport Band — and the Topaz Ring was
-- refused against the one ring it does NOT trade near-evenly with,
-- without the other judgement ever being made.
--
-- THE RULING (Jeremy, Dec 5, 2026). Judge against BOTH members; keep the
-- better verdict (UPGRADE > TRADE_OFF > NOT_UPGRADE > UNKNOWN). On a
-- kind tie: (1) the smaller loss in the DECIDING stat — the priced loss
-- the verdict names (here Attack Power: -9 against the Archaeic Stone
-- beats -22 against the Bloodsport Band); (2) the smaller total
-- pool-share loss; (3) the lower slot.
--
-- PRE-FOLD BEHAVIOUR PINNED HERE (the fold is NOT built yet): the
-- candidate prices its +8 Strength as Strength only. Both judgements
-- are TRADE_OFF, and the fold names the ARCHAEIC STONE as the opponent
-- in BOTH finger arrangements, with the Bloodsport judgement riding the
-- row as pairAlt.
--
-- POST-FOLD EXPECTATION — A COMMENT, NOT AN ASSERTION. When the
-- Strength -> AP fold lands (2 AP per Strength for a shaman), the
-- candidate's +8 Strength also counts as +16 Attack Power: against the
-- Archaeic Stone it then nets about +7 Attack Power, so that pair may
-- stop being a trade-off and read UPGRADE. Whoever lands the fold
-- re-runs this file and updates the pinned verdicts above deliberately,
-- in the open — the fixture exists so that change is a decision, not a
-- drift.
--
-- THE HP5 LINE. The Bloodsport Band's "+5 HP5" is omitted from the
-- harness lines: the text parser cannot read an HP5 line in any era
-- shape (the client's API read supplies that word in game). It is
-- verdict-inert here, proven at the engine level both ways before this
-- fixture was written: the Enhancement profile does not price HP5 and
-- the pool carries no HP5, so with the word in the stat block and
-- without it the two judgements, their deciding losses (Attack Power
-- 22 and 9) and their pool shares (0.101154 / 0.142372) are identical.
--
-- FALSIFIER: arrangement A fails on the pre-fold tree — the shipped
-- pick names the Bloodsport Band (Finger 1, the indecisive default)
-- and pairAlt does not exist.
--
-- Run from the repo root:  lua5.1 tests/touchstone_pair_fold_topaz_spec.lua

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
-- The world: an Enhancement shaman, level 45, leveling context. The
-- totals are the grid corpus pool, so the scan's judgements are the
-- very numbers the design was measured on.
-- ═══════════════════════════════════════════════════════════════════════════════
local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install({ width = 1920, height = 1080 })

tinsert = table.insert
tremove = table.remove
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
MightiePackDB = { modules = {} }
StatForgeDB = { ui = { scale = 1 }, firstUse = false }
ChestAdvisorDB = { gearFor = "enhancement", context = "leveling" }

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

local TOPAZ = link(9401, "Topaz Ring of the Gorilla")
local BLOOD = link(9402, "Bloodsport Band")
local ARCH  = link(9403, "Archaeic Stone of the Bandit")

local LINES = {
  [TOPAZ] = { "Topaz Ring of the Gorilla", "Finger",
    "+8 Strength", "+8 Intellect" },
  [BLOOD] = { "Bloodsport Band", "Finger",
    "+6 Stamina", "+22 Attack Power" },
  [ARCH]  = { "Archaeic Stone of the Bandit", "Finger",
    "+4 Agility", "+8 Stamina", "50 Armor", "+9 Attack Power" },
}
local TOKEN = {
  [9401] = "INVTYPE_FINGER", [9402] = "INVTYPE_FINGER", [9403] = "INVTYPE_FINGER",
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
function UnitClass(unit) if unit == "player" then return "Shaman", "SHAMAN", 7 end end
function UnitLevel(unit) if unit == "player" then return 45 end end
function UnitName(unit) if unit == "player" then return "Testshaman" end end
C_Item = {
  GetItemInfoInstant = function(id)
    return id, "Item " .. tostring(id), nil, TOKEN[id] or "INVTYPE_FINGER", 0, 14, 4
  end,
  GetItemInfo = function(l)
    local lines = LINES[l]
    local id = l and tonumber(l:match("item:(%d+)")) or nil
    return lines and lines[1] or nil, l, 3, 70, 1, "Miscellaneous", "Jewelry",
      1, (id and TOKEN[id]) or "INVTYPE_FINGER", nil, 500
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
ChestAdvisorDB.gearFor = "enhancement"
ChestAdvisorDB.context = "leveling"

-- The grid corpus pool, as the character's totals.
local TOTALS = {
  stats = { Strength = 150, Agility = 120, Stamina = 130,
    Intellect = 114, Spirit = 105, Armor = 2000,
    Healing = 100, SpellDamage = 30, Defense = 350,
    Crit = 140, MP5 = 40, Hit = 100, Haste = 100, ExpertiseRating = 100,
    AttackPower = 400, Block = 100, Dodge = 100, Parry = 100 },
}
CA._totals = function() local t = {} for k, v in pairs(TOTALS) do t[k] = v end return t end

local bagButton = CreateFrame("Button", "Bag0Slot1")
_G["Bag0Slot1"] = bagButton

local function judge(candLink, candID)
  BAG_ITEM = { hyperlink = candLink, itemID = candID }
  CA._invalidateJudgements("pair fold topaz spec")
  local rows = CA.scan()
  return type(rows) == "table" and rows[candLink] or nil
end

local function expectTopazFold(row, arrangement)
  check(type(row) == "table" and row.verdict == "TRADE_OFF",
    arrangement .. ": the Topaz Ring reads TRADE_OFF (got "
      .. tostring(type(row) == "table" and row.verdict or row) .. ")")
  check(type(row) == "table" and row.wornLink == ARCH,
    arrangement .. ": the named opponent is the Archaeic Stone — the "
      .. "deciding-stat tie-break (Attack Power -9 beats -22) (got "
      .. tostring(type(row) == "table" and row.wornLink or row) .. ")")
  check(type(row) == "table" and type(row.pairAlt) == "table"
      and row.pairAlt.verdict == "TRADE_OFF",
    arrangement .. ": the losing judgement (vs Bloodsport) is also a "
      .. "TRADE_OFF and rides the row as pairAlt (got "
      .. tostring(type(row) == "table" and type(row.pairAlt) == "table"
        and row.pairAlt.verdict or row) .. ")")
  check(type(row) == "table" and type(row.pairAlt) == "table"
      and row.pairAlt.wornLink == BLOOD,
    arrangement .. ": pairAlt names the Bloodsport Band as its opponent")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- T1. THE FRIEND'S ARRANGEMENT: Bloodsport in Finger 1, Archaeic in
-- Finger 2. The shipped pick defaulted to Finger 1 on the indecisive
-- head-to-head and named Bloodsport; the fold names Archaeic.
-- ═══════════════════════════════════════════════════════════════════════════════
WORN = { [11] = BLOOD, [12] = ARCH }
WORN_IDS = { [11] = 9402, [12] = 9403 }
expectTopazFold(judge(TOPAZ, 9401), "T1 (Bloodsport 1, Archaeic 2)")

-- ═══════════════════════════════════════════════════════════════════════════════
-- T2. THE SWAPPED ARRANGEMENT: Archaeic in Finger 1, Bloodsport in
-- Finger 2. The answer must not move with the slots — the tie-break is
-- about the loss, not the chair the ring sits in.
-- ═══════════════════════════════════════════════════════════════════════════════
WORN = { [11] = ARCH, [12] = BLOOD }
WORN_IDS = { [11] = 9403, [12] = 9402 }
expectTopazFold(judge(TOPAZ, 9401), "T2 (Archaeic 1, Bloodsport 2)")

print("")
if failed > 0 then
  print(("%d of %d check(s) failed"):format(failed, checks))
  os.exit(1)
end
print(("%d check(s) passed: the Topaz Ring is judged against BOTH worn "
  .. "rings, and the deciding-stat tie-break (Attack Power -9 vs -22) "
  .. "names the Archaeic Stone in both finger arrangements — pre-fold "
  .. "behaviour, pinned for the Strength fold's before/after"):format(checks))
