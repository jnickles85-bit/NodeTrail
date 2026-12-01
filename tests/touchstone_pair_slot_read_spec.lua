-- touchstone_pair_slot_read_spec.lua — the pair-slot sighting bug
-- (confirmed in game Dec 1, 2026: Snake Hoop judged "no finger equipped"
-- while BOTH finger slots were worn).
--
-- THE DEFECT. The bag walk pre-reads worn items into a link table that only
-- holds slots the link API answered for. The pair pick then read:
--
--     local l1, l2 = wornLinks[s1], wornLinks[s2]
--     if not l1 or not l2 then wornLink = nil end
--
-- One member whose LINK read came back nil collapsed the WHOLE pair to
-- "empty" — even when the other member was worn and read fine — so the row
-- fell into Verdict gate 6 ("no finger equipped", UPGRADE) for a slot pair
-- that was demonstrably not empty. Verdict's own contract says a nil side
-- means "empty OR read failed — the caller knows which"; the caller did
-- not know, and guessed "empty".
--
-- THE FIX. When a pair member's link is nil, the caller probes that slot a
-- second way — GetInventoryItemID. An answering ID means the slot is
-- FILLED but unread: the row fails closed as UNKNOWN with the one
-- unreadable-pair word the pair pickers already share (card t_379344b6),
-- never gate 6. An ID that is also nil means the slot is genuinely empty,
-- and the Tier A AC-C free upgrade stands byte-for-byte.
--
-- This spec drives the REAL path (the K6 rule): a real scan over a real
-- bag, with the worn world mutated between scans — the same shape the
-- epoch-gate spec uses. P2 is the falsifier: it FAILS on the tree without
-- the fix (the row reads UPGRADE / "no finger equipped").
--
-- Run from the repo root:  lua5.1 tests/touchstone_pair_slot_read_spec.lua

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
-- The world: a Holy paladin. Two rings (strong +10 Int, weak +4 Int), a
-- candidate ring (+6 Int — beats the weak ring, loses to the strong one,
-- so an UPGRADE verdict can only have come from the weaker pick), a worn
-- trinket (+4 Int) and a candidate trinket (+6 Int). The worn world is a
-- pair of mutable tables the client stubs read at call time, so each
-- scenario re-deals the equipment and rescans.
-- ═══════════════════════════════════════════════════════════════════════════════
local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install({ width = 1920, height = 1080 })

tinsert = table.insert
tremove = table.remove
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
MightiePackDB = { modules = {} }
StatForgeDB = { ui = { scale = 1 }, firstUse = false }
ChestAdvisorDB = { gearFor = "holy", context = "raid" }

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

local STRONG_RING = link(9201, "Strong Ring of the Owl")
local WEAK_RING   = link(9202, "Weak Ring of the Owl")
local CAND_RING   = link(9203, "Candidate Ring of the Owl")
local WORN_TRINK  = link(9211, "Worn Trinket of the Owl")
local CAND_TRINK  = link(9213, "Candidate Trinket of the Owl")

local LINES = {
  [STRONG_RING] = { "Strong Ring of the Owl", "Finger", "+10 Intellect" },
  [WEAK_RING]   = { "Weak Ring of the Owl", "Finger", "+4 Intellect" },
  [CAND_RING]   = { "Candidate Ring of the Owl", "Finger", "+6 Intellect" },
  [WORN_TRINK]  = { "Worn Trinket of the Owl", "Trinket", "+4 Intellect" },
  [CAND_TRINK]  = { "Candidate Trinket of the Owl", "Trinket", "+6 Intellect" },
}
local TOKEN = {
  [9201] = "INVTYPE_FINGER", [9202] = "INVTYPE_FINGER", [9203] = "INVTYPE_FINGER",
  [9211] = "INVTYPE_TRINKET", [9213] = "INVTYPE_TRINKET",
}

-- The worn world. WORN answers the link read; WORN_IDS answers the ID
-- probe. A slot filled-but-unread is exactly: no WORN entry, a WORN_IDS
-- entry. A genuinely empty slot has neither.
local WORN, WORN_IDS = {}, {}
function GetInventoryItemLink(unit, slot)
  if unit == "player" then return WORN[slot] end
  return nil
end
function GetInventoryItemID(unit, slot)
  if unit == "player" then return WORN_IDS[slot] end
  return nil
end
function UnitClass(unit) if unit == "player" then return "Paladin", "PALADIN", 2 end end
function UnitLevel(unit) if unit == "player" then return 70 end end
function UnitName(unit) if unit == "player" then return "Testpally" end end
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

-- One bag cell, re-dealt per scenario.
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
ChestAdvisorDB.gearFor = "holy"
ChestAdvisorDB.context = "raid"

local SPELL = { id = 19939, name = "Holy Light", rank = 5, cost = 190, castTimeMs = 2500 }
local MID = {
  pool = 2060, regenCasting = 5.5885, crit = 6.38, bonusHealing = 36, level = 34,
  regenMeasured = true, spell = SPELL,
  stats = { Intellect = 101, Spirit = 80 },
}
CA._totals = function() local t = {} for k, v in pairs(MID) do t[k] = v end return t end

local bagButton = CreateFrame("Button", "Bag0Slot1")
_G["Bag0Slot1"] = bagButton

local UNREADABLE = "a fixed pick is not a verdict — the stats of neither item could be read"

local function judge(candLink, candID)
  BAG_ITEM = { hyperlink = candLink, itemID = candID }
  CA._invalidateJudgements("pair slot read spec")
  local rows = CA.scan()
  return type(rows) == "table" and rows[candLink] or nil
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- P1. BOTH finger slots worn and readable: a real comparison against the
-- WEAKER ring. The candidate (+6 Int) loses to the strong ring (+10) and
-- beats the weak one (+4), so UPGRADE + wornLink == the weak ring is the
-- only honest outcome — and the reason must never claim the slot is empty.
-- ═══════════════════════════════════════════════════════════════════════════════
WORN = { [11] = STRONG_RING, [12] = WEAK_RING }
WORN_IDS = { [11] = 9201, [12] = 9202 }
local row = judge(CAND_RING, 9203)
check(type(row) == "table" and row.verdict == "UPGRADE",
  "P1: the candidate is judged UPGRADE against the weaker ring (got "
    .. tostring(type(row) == "table" and row.verdict or row) .. ")")
check(type(row) == "table" and row.wornLink == WEAK_RING,
  "P1: the row's opponent is the WEAKER worn ring")
check(type(row) == "table" and type(row.reason) == "string"
    and not row.reason:find("no finger equipped", 1, true),
  "P1: the reason never claims no finger is equipped (got "
    .. tostring(type(row) == "table" and row.reason or row) .. ")")

-- ═══════════════════════════════════════════════════════════════════════════════
-- P2. THE FALSIFIER. One ring worn and readable; the other slot's link
-- read answers nil BUT the slot is filled — the ID probe answers. The
-- pair is NOT empty, so gate 6 is a lie: the row must fail closed as
-- UNKNOWN with the shared unreadable-pair word. (On the unfixed tree this
-- reads UPGRADE / "no finger equipped" — the Snake Hoop bug itself.)
-- ═══════════════════════════════════════════════════════════════════════════════
WORN = { [11] = STRONG_RING }
WORN_IDS = { [11] = 9201, [12] = 9204 }
row = judge(CAND_RING, 9203)
check(type(row) == "table" and row.verdict == "UNKNOWN",
  "P2: a filled-but-unread pair member fails the row closed as UNKNOWN (got "
    .. tostring(type(row) == "table" and row.verdict or row) .. ")")
check(type(row) == "table" and row.reason == UNREADABLE,
  "P2: the reason is the shared unreadable-pair word (got "
    .. tostring(type(row) == "table" and row.reason or row) .. ")")
check(type(row) == "table" and type(row.reason) == "string"
    and not row.reason:find("no finger equipped", 1, true),
  "P2: the reason never claims no finger is equipped")

-- ═══════════════════════════════════════════════════════════════════════════════
-- P3. AC-C PRESERVED. One ring worn; the other slot is empty on BOTH
-- probes (no link, no ID). The candidate fills a genuinely empty slot:
-- UPGRADE with the gate-6 sentence, exactly as today.
-- ═══════════════════════════════════════════════════════════════════════════════
WORN = { [11] = STRONG_RING }
WORN_IDS = { [11] = 9201 }
row = judge(CAND_RING, 9203)
check(type(row) == "table" and row.verdict == "UPGRADE",
  "P3: a genuinely empty pair member still reads UPGRADE (got "
    .. tostring(type(row) == "table" and row.verdict or row) .. ")")
check(type(row) == "table" and type(row.reason) == "string"
    and row.reason:find("no finger equipped", 1, true) ~= nil,
  "P3: the reason is the gate-6 fill sentence (got "
    .. tostring(type(row) == "table" and row.reason or row) .. ")")

-- ═══════════════════════════════════════════════════════════════════════════════
-- P4. TRINKET MIRROR OF P2. One trinket worn and readable; the other
-- slot's link nil, its ID answering. Same fail-closed UNKNOWN, same word —
-- the pair branch is generic over PAIR_SLOTS, and the trinket pair must
-- not keep the hole the finger pair closed.
-- ═══════════════════════════════════════════════════════════════════════════════
WORN = { [13] = WORN_TRINK }
WORN_IDS = { [13] = 9211, [14] = 9214 }
row = judge(CAND_TRINK, 9213)
check(type(row) == "table" and row.verdict == "UNKNOWN",
  "P4: a filled-but-unread trinket member fails the row closed as UNKNOWN (got "
    .. tostring(type(row) == "table" and row.verdict or row) .. ")")
check(type(row) == "table" and row.reason == UNREADABLE,
  "P4: the reason is the shared unreadable-pair word (got "
    .. tostring(type(row) == "table" and row.reason or row) .. ")")
check(type(row) == "table" and type(row.reason) == "string"
    and not row.reason:find("no trinket equipped", 1, true),
  "P4: the reason never claims no trinket is equipped")

print("")
if failed > 0 then
  print(("%d of %d check(s) failed"):format(failed, checks))
  os.exit(1)
end
print(("%d check(s) passed: a pair member whose link read fails but whose "
  .. "slot is filled fails the row closed as UNKNOWN — gate 6's \"no X "
  .. "equipped\" is reserved for slots empty on both probes, and the "
  .. "weaker-member comparison is untouched"):format(checks))
