-- touchstone_pair_fold_surfaces_spec.lua — the two-opponent fold on
-- the surfaces beyond the bag walk (Jeremy's ruling, Dec 5, 2026).
--
-- Q1. QUEST-REWARD PARITY. The same Topaz pair offered as a quest
--     reward folds the same way: judged against BOTH worn rings, the
--     Archaeic Stone named, the Bloodsport judgement on the row as
--     pairAlt. (The fold lives in judgeQuestReward's armour branch,
--     fed by questWornLink's third return; this leg proves the seam
--     is actually wired, not merely present.)
-- Q2. THE TOOLTIP. In Full detail the rendered lines show BOTH
--     judgements — the winner's headline and detail, and one muted
--     line for the losing judgement naming its opponent. In Compact
--     (no Shift) the tooltip stays the winning judgement only: no
--     line names the Bloodsport Band.
--
-- Run from the repo root:  lua5.1 tests/touchstone_pair_fold_surfaces_spec.lua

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

-- The Topaz world again (Enhancement shaman, 45, leveling, corpus pool).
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

WORN = { [11] = BLOOD, [12] = ARCH }
WORN_IDS = { [11] = 9402, [12] = 9403 }

-- ═══════════════════════════════════════════════════════════════════════════════
-- Q1. QUEST-REWARD PARITY: the Topaz Ring as a quest choice, judged by
-- the quest surface's own entry point with the scan's own spec.
-- ═══════════════════════════════════════════════════════════════════════════════
check(type(CA._judgeQuestReward) == "function", "Q1: the quest judge is published")
if type(CA._judgeQuestReward) == "function" then
  -- The full judging spec, built the way the scan builds it (the
  -- published CA._spec() is only the GearAPI identity subset — class,
  -- role, level — with no order or weights key, so it cannot judge).
  local V = assert(loadfile(TOUCH .. "ChestAdvisor/Verdict.lua"))()
  local spec = {
    class = "SHAMAN", role = "melee", clientRole = "DAMAGER",
    order = V.classRoleOrder("SHAMAN", "melee"), level = 45,
    weightsKey = "enhancement", context = "leveling", name = "Enhancement",
  }
  local wornLinks = { [11] = BLOOD, [12] = ARCH }
  local v, reason, qrow = CA._judgeQuestReward(
    TOPAZ, "INVTYPE_FINGER", 9401, spec, wornLinks, spec, nil, nil)
  check(v == "TRADE_OFF",
    "Q1: the quest reward reads TRADE_OFF (got " .. tostring(v) .. ")")
  check(type(qrow) == "table" and qrow.wornLink == ARCH,
    "Q1: the quest row names the Archaeic Stone (got "
      .. tostring(type(qrow) == "table" and qrow.wornLink or qrow) .. ")")
  check(type(qrow) == "table" and type(qrow.pairAlt) == "table"
      and qrow.pairAlt.verdict == "TRADE_OFF"
      and qrow.pairAlt.wornLink == BLOOD,
    "Q1: the Bloodsport judgement rides the quest row as pairAlt")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- Q2. THE TOOLTIP: Full shows both judgements; Compact shows the
-- winner only.
-- ═══════════════════════════════════════════════════════════════════════════════
BAG_ITEM = { hyperlink = TOPAZ, itemID = 9401 }
CA._invalidateJudgements("pair fold surfaces spec")
local rows = CA.scan()
local row = type(rows) == "table" and rows[TOPAZ] or nil
check(type(row) == "table", "Q2: the bag scan produced the Topaz row")
check(type(CA.tooltipLines) == "function", "Q2: the tooltip renderer is published")

local function anyLine(lines, needle)
  if type(lines) ~= "table" then return false end
  for _, l in ipairs(lines) do
    if type(l) == "table" and type(l.text) == "string"
      and l.text:find(needle, 1, true) then
      return true
    end
  end
  return false
end

if type(row) == "table" and type(CA.tooltipLines) == "function" then
  ChestAdvisorDB.tooltip = { detail = "full" }
  local full = CA.tooltipLines(row)
  check(anyLine(full, "Archaeic Stone of the Bandit"),
    "Q2/full: the winning judgement names the Archaeic Stone")
  check(anyLine(full, "Bloodsport Band"),
    "Q2/full: the losing judgement's line names the Bloodsport Band — "
      .. "both judgements are shown")
  ChestAdvisorDB.tooltip = { detail = "compact" }
  local compact = CA.tooltipLines(row)
  check(anyLine(compact, "Archaeic Stone of the Bandit"),
    "Q2/compact: the winning judgement still names the Archaeic Stone")
  check(not anyLine(compact, "Bloodsport Band"),
    "Q2/compact: no line names the Bloodsport Band — the compact "
      .. "tooltip stays the winning judgement only")
  ChestAdvisorDB.tooltip = nil
end

print("")
if failed > 0 then
  print(("%d of %d check(s) failed"):format(failed, checks))
  os.exit(1)
end
print(("%d check(s) passed: the quest-reward surface folds like the "
  .. "bag walk, and the Full tooltip shows both judgements while "
  .. "Compact keeps the winner only"):format(checks))
