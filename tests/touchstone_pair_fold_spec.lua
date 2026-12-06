-- touchstone_pair_fold_spec.lua — the two-opponent fold's mechanics
-- (Jeremy's ruling, Dec 5, 2026): a pair-slot candidate is judged
-- against BOTH worn members and the better verdict stands.
--
-- Rank: UPGRADE > TRADE_OFF > NOT_UPGRADE > UNKNOWN. On a kind tie:
-- (1) the smaller loss in the DECIDING stat (the priced loss the
-- verdict names — the friend's Topaz fixture, in
-- touchstone_pair_fold_topaz_spec.lua, pins that step end-to-end);
-- (2) the smaller total pool-share loss; (3) the lower slot.
--
-- This file pins, through the REAL scan:
--   F1  a kind upgrade by rank — a losing judgement against the
--       member the shipped pick would name, UPGRADE against the
--       other member; the row is the UPGRADE and the losing
--       judgement rides as pairAlt. (Falsifier: the shipped pick
--       answers with the losing judgement here.) The Scholar
--       judgement itself was NOT_UPGRADE until v0.3.62-beta: the
--       fence extension (Jeremy's ruling, Dec 5, 2026) converts it —
--       Intellect −4 is 4% of the 114 pool, the only priced loss,
--       with +30 Attack Power priced beside it — so it now rides
--       as a TRADE_OFF pairAlt; the fold's answer is unchanged.
--   F2  the tier-2 tie-break — both judgements TRADE_OFF naming the
--       SAME deciding loss (Attack Power 22 each), so the total
--       pool-share loss decides, in both finger arrangements.
--   F3  the tier-3 tie-break — two identically-statted rings: every
--       measure ties, so the LOWER SLOT (Finger 1) is the named
--       opponent in both arrangements.
--   F4  trinket parity — the Topaz shape on the trinket pair folds the
--       same way (the pair branch is generic over PAIR_SLOTS).
--
-- Run from the repo root:  lua5.1 tests/touchstone_pair_fold_spec.lua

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
-- The world: an Enhancement shaman, level 45, leveling context, the
-- grid corpus pool as totals — the same world as the Topaz fixture, so
-- every stat block below was verified against the raw engine first.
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

-- F1: the candidate loses on Intellect to the scholar's ring alone and
-- beats the brawler's ring outright.
local F1_CAND = link(9501, "Aspirant's Ring")
local F1_M1   = link(9502, "Scholar's Ring")
local F1_M2   = link(9503, "Brawler's Ring")
-- F2: both members cost the candidate the same deciding loss (22
-- Attack Power); their other stats differ in pool share.
local F2_CAND = link(9511, "Even Ring")
local F2_M1   = link(9512, "Heavy Band")
local F2_M2   = link(9513, "Quick Band")
-- F3: two rings with identical stats under different names.
local F3_CAND = link(9521, "Plain Copper Ring")
local F3_A    = link(9522, "Twin Ring A")
local F3_B    = link(9523, "Twin Ring B")
-- F4: the Topaz stat blocks, as trinkets.
local F4_CAND = link(9531, "Topaz Idol")
local F4_M1   = link(9532, "Bloodsport Charm")
local F4_M2   = link(9533, "Archaeic Charm")

local LINES = {
  [F1_CAND] = { "Aspirant's Ring", "Finger",
    "+12 Strength", "+8 Intellect", "+30 Attack Power" },
  [F1_M1]   = { "Scholar's Ring", "Finger",
    "+12 Strength", "+12 Intellect" },
  [F1_M2]   = { "Brawler's Ring", "Finger",
    "+12 Strength", "+30 Attack Power", "+8 Stamina" },
  [F2_CAND] = { "Even Ring", "Finger", "+8 Strength", "+8 Intellect" },
  [F2_M1]   = { "Heavy Band", "Finger", "+22 Attack Power", "+6 Stamina" },
  [F2_M2]   = { "Quick Band", "Finger", "+22 Attack Power", "+10 Agility" },
  [F3_CAND] = { "Plain Copper Ring", "Finger", "+8 Strength" },
  [F3_A]    = { "Twin Ring A", "Finger", "+10 Strength", "+5 Stamina" },
  [F3_B]    = { "Twin Ring B", "Finger", "+10 Strength", "+5 Stamina" },
  [F4_CAND] = { "Topaz Idol", "Trinket", "+8 Strength", "+8 Intellect" },
  [F4_M1]   = { "Bloodsport Charm", "Trinket",
    "+6 Stamina", "+22 Attack Power" },
  [F4_M2]   = { "Archaeic Charm", "Trinket",
    "+4 Agility", "+8 Stamina", "50 Armor", "+9 Attack Power" },
}
local TOKEN = {
  [9501] = "INVTYPE_FINGER", [9502] = "INVTYPE_FINGER", [9503] = "INVTYPE_FINGER",
  [9511] = "INVTYPE_FINGER", [9512] = "INVTYPE_FINGER", [9513] = "INVTYPE_FINGER",
  [9521] = "INVTYPE_FINGER", [9522] = "INVTYPE_FINGER", [9523] = "INVTYPE_FINGER",
  [9531] = "INVTYPE_TRINKET", [9532] = "INVTYPE_TRINKET", [9533] = "INVTYPE_TRINKET",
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

local function judge(candLink, candID)
  BAG_ITEM = { hyperlink = candLink, itemID = candID }
  CA._invalidateJudgements("pair fold spec")
  local rows = CA.scan()
  return type(rows) == "table" and rows[candLink] or nil
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- F1. KIND UPGRADE BY RANK. Scholar's Ring (Finger 1) beats the
-- candidate on Intellect — a losing judgement (NOT_UPGRADE until
-- v0.3.62-beta; the fence extension converts that member judgement
-- to TRADE_OFF — see the header). Brawler's Ring loses outright —
-- UPGRADE. The two worn rings trade off head-to-head, so the shipped
-- pick defaults to Finger 1 and answers with the losing judgement;
-- the fold answers UPGRADE against the Brawler's Ring, with the
-- Scholar's judgement as pairAlt.
-- ═══════════════════════════════════════════════════════════════════════════════
WORN = { [11] = F1_M1, [12] = F1_M2 }
WORN_IDS = { [11] = 9502, [12] = 9503 }
local row = judge(F1_CAND, 9501)
check(type(row) == "table" and row.verdict == "UPGRADE",
  "F1: the fold answers UPGRADE via the second member (got "
    .. tostring(type(row) == "table" and row.verdict or row) .. ")")
check(type(row) == "table" and row.wornLink == F1_M2,
  "F1: the named opponent is the Brawler's Ring")
check(type(row) == "table" and type(row.pairAlt) == "table"
    and row.pairAlt.verdict == "TRADE_OFF"
    and row.pairAlt.wornLink == F1_M1,
  "F1: the Scholar's judgement (Trade-off since the fence extension) "
    .. "rides as pairAlt")

-- ═══════════════════════════════════════════════════════════════════════════════
-- F2. TIER 2: THE POOL-SHARE TIE-BREAK. Both judgements are TRADE_OFF
-- and both name the same deciding loss — Attack Power 22 — so tier 1
-- cannot separate them. The Heavy Band's remaining loss is 6 Stamina
-- (share 0.101 in total); the Quick Band's is 10 Agility (0.138). The
-- smaller total share wins: the Heavy Band is the named opponent in
-- BOTH arrangements.
-- ═══════════════════════════════════════════════════════════════════════════════
WORN = { [11] = F2_M1, [12] = F2_M2 }
WORN_IDS = { [11] = 9512, [12] = 9513 }
row = judge(F2_CAND, 9511)
check(type(row) == "table" and row.verdict == "TRADE_OFF",
  "F2a: both judgements are TRADE_OFF (got "
    .. tostring(type(row) == "table" and row.verdict or row) .. ")")
check(type(row) == "table" and row.wornLink == F2_M1,
  "F2a: the smaller pool-share loss names the Heavy Band")
check(type(row) == "table" and type(row.pairAlt) == "table"
    and row.pairAlt.wornLink == F2_M2,
  "F2a: the Quick Band rides as pairAlt")
WORN = { [11] = F2_M2, [12] = F2_M1 }
WORN_IDS = { [11] = 9513, [12] = 9512 }
row = judge(F2_CAND, 9511)
check(type(row) == "table" and row.wornLink == F2_M1,
  "F2b: swapped slots, the Heavy Band is still the named opponent "
    .. "(the share decided, not the slot)")

-- ═══════════════════════════════════════════════════════════════════════════════
-- F3. TIER 3: THE LOWER SLOT. Twin rings with identical stats: the two
-- judgements are the same verdict with the same deciding loss and the
-- same pool share, so the fold's last resort names Finger 1's ring —
-- in both arrangements, the ring IN Finger 1, whichever twin that is.
-- ═══════════════════════════════════════════════════════════════════════════════
WORN = { [11] = F3_A, [12] = F3_B }
WORN_IDS = { [11] = 9522, [12] = 9523 }
row = judge(F3_CAND, 9521)
check(type(row) == "table" and row.verdict == "NOT_UPGRADE",
  "F3a: the candidate loses to both twins (got "
    .. tostring(type(row) == "table" and row.verdict or row) .. ")")
check(type(row) == "table" and row.wornLink == F3_A,
  "F3a: a perfect tie names Finger 1's ring (Twin A)")
WORN = { [11] = F3_B, [12] = F3_A }
WORN_IDS = { [11] = 9523, [12] = 9522 }
row = judge(F3_CAND, 9521)
check(type(row) == "table" and row.wornLink == F3_B,
  "F3b: swapped, a perfect tie still names Finger 1's ring (Twin B)")

-- ═══════════════════════════════════════════════════════════════════════════════
-- F4. TRINKET PARITY. The Topaz stat blocks worn as trinkets: the fold
-- is generic over PAIR_SLOTS, so the Archaeic Charm is the named
-- opponent by the same deciding-stat tie-break.
-- ═══════════════════════════════════════════════════════════════════════════════
WORN = { [13] = F4_M1, [14] = F4_M2 }
WORN_IDS = { [13] = 9532, [14] = 9533 }
row = judge(F4_CAND, 9531)
check(type(row) == "table" and row.verdict == "TRADE_OFF",
  "F4: the trinket candidate reads TRADE_OFF (got "
    .. tostring(type(row) == "table" and row.verdict or row) .. ")")
check(type(row) == "table" and row.wornLink == F4_M2,
  "F4: the named opponent is the Archaeic Charm")
check(type(row) == "table" and type(row.pairAlt) == "table"
    and row.pairAlt.wornLink == F4_M1
    and row.pairAlt.verdict == "TRADE_OFF",
  "F4: the Bloodsport Charm's judgement rides as pairAlt")
check(type(row) == "table" and row.invSlot == 13,
  "F4: the pair arrow's slot stays the pair's first slot (13)")

print("")
if failed > 0 then
  print(("%d of %d check(s) failed"):format(failed, checks))
  os.exit(1)
end
print(("%d check(s) passed: the two-opponent fold by rank, by "
  .. "pool-share on a deciding-loss tie, and by the lower slot on a "
  .. "perfect tie — on fingers and trinkets alike"):format(checks))
