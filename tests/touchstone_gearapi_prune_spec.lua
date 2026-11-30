-- touchstone_gearapi_prune_spec.lua — Wonder audit A-2 (HIGH)
--
-- THE JUDGEMENT STORE MUST FOLLOW THE SCAN THAT OWNS IT.
--
-- `ChestAdvisor._judgements` is the store GearAPI reads (`_judgement` →
-- `GearAPI.IsUpgrade` / `GearAPI.GetGain`). The scan writes one entry per
-- judged link — and, before this fix, never deleted any. The scan's own
-- verdict table (`__verdicts`) is rebuilt every scan, so the tooltip and the
-- Ledger drop an item the moment it leaves the bags; the GearAPI store kept
-- answering for it indefinitely within the epoch: sell an upgrade, rescan,
-- and `GearAPI.IsUpgrade(link)` still returned true and `GetGain` still
-- handed out the old verdict and reason for an item the player no longer
-- has. One entry per distinct link ever judged also leaked for the session.
--
-- This spec drives the REAL path (the K6 rule): a real scan over a mutable
-- bag, the real GearAPI surface other addons call, and a removal rescan
-- WITHOUT any invalidation — a bag change does not bump the epoch, by the
-- store's own design, so the epoch gate cannot save it. What retires the
-- answer has to be the scan itself reconciling its store.
--
-- Run from the repo root:  lua5.1 tests/touchstone_gearapi_prune_spec.lua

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
-- The world: a Holy paladin, one worn chest, two candidate chests in the bag.
-- Both candidates beat the worn chest on every ranked stat (a plain UPGRADE,
-- no arbitration involved). One will leave the bag; one will stay.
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

local WORN_LINK = "|cnIQ3:|Hitem:9100::::::::70:1::::::|h[Worn Chest of the Parish]|h|r"
local GONE_LINK = "|cnIQ3:|Hitem:9001::::::::70:1::::::|h[Chest of the Departing]|h|r"
local KEEP_LINK = "|cnIQ3:|Hitem:9002::::::::70:1::::::|h[Chest of the Remaining]|h|r"
local LINES = {
  [WORN_LINK] = { "Worn Chest of the Parish", "Chest", "14 Armor", "+9 Intellect", "+8 Healing" },
  [GONE_LINK] = { "Chest of the Departing", "Chest", "16 Armor", "+10 Intellect", "+20 Healing" },
  [KEEP_LINK] = { "Chest of the Remaining", "Chest", "15 Armor", "+10 Intellect", "+9 Healing" },
}

-- WHAT IS IN THE BAGS, right now. The legs mutate this table; the client
-- read below is the same read the bag walk makes.
local BAG = { [1] = GONE_LINK, [2] = KEEP_LINK }

function GetInventoryItemLink(unit, slot)
  if unit == "player" and slot == 5 then return WORN_LINK end
  return nil
end
function UnitClass(unit) if unit == "player" then return "Paladin", "PALADIN", 2 end end
function UnitLevel(unit) if unit == "player" then return 70 end end
function UnitName(unit) if unit == "player" then return "Testpally" end end
C_Item = {
  GetItemInfoInstant = function(id)
    return id, "Item " .. tostring(id), nil, "INVTYPE_CHEST", 0, 4, 1
  end,
  GetItemInfo = function(link)
    local lines = LINES[link]
    return lines and lines[1] or nil, link, 3, 70, 1, "Armor", "Mail",
      1, "INVTYPE_CHEST", nil, 500
  end,
}
C_PlayerInfo = { CanUseItem = function() return true end }
C_Container = {
  GetContainerNumSlots = function(bag) if bag == 0 then return 2 end return 0 end,
  GetContainerItemInfo = function(bag, slot)
    local link = (bag == 0) and BAG[slot] or nil
    if link == nil then return nil end
    return { hyperlink = link, itemID = tonumber(link:match("item:(%d+)")) }
  end,
}
C_TooltipInfo = {
  GetHyperlink = function(link)
    local lines = LINES[link]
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
local GearAPI = rawget(_G, "GearAPI")
check(type(CA) == "table", "the vendored tree loads (ChestAdvisor)")
check(type(GearAPI) == "table" and type(GearAPI.IsUpgrade) == "function"
  and type(GearAPI.GetGain) == "function" and type(GearAPI.OnChanged) == "function",
  "the public GearAPI surface loads (IsUpgrade / GetGain / OnChanged)")
if type(CA) ~= "table" or type(GearAPI) ~= "table" then
  io.stderr:write("cannot continue without the vendored tree\n")
  os.exit(1)
end
local okEnable, enableErr = pcall(CA.Enable)
check(okEnable, "ChestAdvisor.Enable: " .. tostring(enableErr))
ChestAdvisorDB.gearFor = "holy"
ChestAdvisorDB.context = "raid"

-- A totals reading, so nothing in the scan path is starved of one. The pairs
-- here are strict-layer upgrades; the model is not what this spec measures.
local SPELL = { id = 19939, name = "Holy Light", rank = 5, cost = 190, castTimeMs = 2500 }
local MID = {
  pool = 2060, regenCasting = 5.5885, crit = 6.38, bonusHealing = 36, level = 34,
  regenMeasured = true, spell = SPELL,
  stats = { Intellect = 101, Spirit = 80 },
}
CA._totals = function() local t = {} for k, v in pairs(MID) do t[k] = v end return t end

local function storeCount()
  local n = 0
  for _ in pairs(CA._judgements or {}) do n = n + 1 end
  return n
end

-- The public change surface: a removal-only rescan must still notify, or a
-- consumer holding an arrow on the departed item never learns to drop it.
local changes = 0
GearAPI.OnChanged(function() changes = changes + 1 end)

-- ═══════════════════════════════════════════════════════════════════════════════
-- A. BOTH ITEMS IN THE BAG: GearAPI answers for both
-- ═══════════════════════════════════════════════════════════════════════════════
CA._invalidateJudgements("gearapi prune spec: fresh scan")
local rows = CA.scan()
local goneRow = type(rows) == "table" and rows[GONE_LINK] or nil
local keepRow = type(rows) == "table" and rows[KEEP_LINK] or nil
check(type(goneRow) == "table" and goneRow.verdict == "UPGRADE",
  "PRECONDITION: the departing chest is judged UPGRADE (got "
    .. tostring(type(goneRow) == "table" and goneRow.verdict or goneRow) .. ")")
check(type(keepRow) == "table" and keepRow.verdict == "UPGRADE",
  "PRECONDITION: the remaining chest is judged UPGRADE (got "
    .. tostring(type(keepRow) == "table" and keepRow.verdict or keepRow) .. ")")
check(CA._judgement(GONE_LINK) ~= nil, "A. the store holds the departing item's row")
check(GearAPI.IsUpgrade(GONE_LINK) == true,
  "A. GearAPI.IsUpgrade(departing) is true while it is in the bag (got "
    .. tostring(GearAPI.IsUpgrade(GONE_LINK)) .. ")")
local gain = GearAPI.GetGain(GONE_LINK)
check(type(gain) == "table" and gain.verdict == "UPGRADE",
  "A. GearAPI.GetGain(departing) hands out the UPGRADE judgement")
check(storeCount() == 2,
  "A. the store holds exactly the two judged links (got " .. storeCount() .. ")")
print(("A. both in bag:      IsUpgrade(gone)=%s  store=%d  changes=%d"):format(
  tostring(GearAPI.IsUpgrade(GONE_LINK)), storeCount(), changes))

-- ═══════════════════════════════════════════════════════════════════════════════
-- B. THE ITEM LEAVES: a plain rescan — NO invalidation — must retire it
-- ═══════════════════════════════════════════════════════════════════════════════
local changesBefore = changes
BAG[1] = nil
local rows2 = CA.scan()
check(type(rows2) == "table" and rows2[GONE_LINK] == nil,
  "PRECONDITION: the rescan's own verdict table no longer holds the departed item")
print(("B. item sold:        verdicts(gone)=%s  _judgement(gone)=%s  IsUpgrade(gone)=%s  store=%d"):format(
  tostring(type(rows2) == "table" and rows2[GONE_LINK] or nil),
  tostring(CA._judgement(GONE_LINK)),
  tostring(GearAPI.IsUpgrade(GONE_LINK)), storeCount()))
check(CA._judgements[GONE_LINK] == nil,
  "A-2: the departed link is OUT of the judgement store after the rescan")
check(CA._judgement(GONE_LINK) == nil,
  "A-2: _judgement(departed) answers nil after the rescan — the store no longer serves it")
check(GearAPI.IsUpgrade(GONE_LINK) == nil,
  "A-2: GearAPI.IsUpgrade(departed) is nil (no opinion), not the stale true (got "
    .. tostring(GearAPI.IsUpgrade(GONE_LINK)) .. ")")
check(GearAPI.GetGain(GONE_LINK) == nil,
  "A-2: GearAPI.GetGain(departed) is nil — the old verdict and reason are not handed out")
check(storeCount() == 1,
  "A-2: the store holds only the item still in the bag (got " .. storeCount() .. ")")
check(changes > changesBefore,
  "B. the removal-only rescan still fires OnChanged, so consumers can drop the item")

-- ═══════════════════════════════════════════════════════════════════════════════
-- C. THE ITEM THAT STAYED: untouched by the prune
-- ═══════════════════════════════════════════════════════════════════════════════
check(CA._judgement(KEEP_LINK) ~= nil, "C. the store still holds the remaining item's row")
check(GearAPI.IsUpgrade(KEEP_LINK) == true,
  "C. GearAPI.IsUpgrade(remaining) is still true (got "
    .. tostring(GearAPI.IsUpgrade(KEEP_LINK)) .. ")")
local keepGain = GearAPI.GetGain(KEEP_LINK)
check(type(keepGain) == "table" and keepGain.verdict == "UPGRADE",
  "C. GearAPI.GetGain(remaining) still hands out its judgement")

-- ═══════════════════════════════════════════════════════════════════════════════
-- D. THE ITEM COMES BACK: the store repopulates on the next scan
-- ═══════════════════════════════════════════════════════════════════════════════
BAG[1] = GONE_LINK
CA.scan()
check(GearAPI.IsUpgrade(GONE_LINK) == true,
  "D. GearAPI.IsUpgrade(returned) is true again after a rescan (got "
    .. tostring(GearAPI.IsUpgrade(GONE_LINK)) .. ")")
check(storeCount() == 2,
  "D. the store holds both judged links again (got " .. storeCount() .. ")")

print("")
if failed > 0 then
  print(("%d of %d check(s) failed"):format(failed, checks))
  os.exit(1)
end
print(("%d check(s) passed: the judgement store follows the scan — departed items "
  .. "stop answering, remaining items keep answering"):format(checks))
