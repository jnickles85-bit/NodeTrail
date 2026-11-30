-- touchstone_hover_arbitration_spec.lua — Wonder audit A-1 (HIGH)
--
-- THE HOVER DATA TABLES MUST CARRY THE ARBITRATION.
--
-- The item tooltip, the Ledger and GearAPI all read the scan ROW, which carries
-- `row.arbitration` — so an arbitrated pair says "Sidegrade" there. The bag-mark
-- and quest-mark hovers read a LOCALLY BUILT data table written at anchor time
-- (`button.__chestAdvisorBagData` / `button.__chestAdvisorQuestData`), and that
-- table dropped the arbitration field — so `TOOLTIP_UI.wordFor(data)` could
-- never take its SIDEGRADE branch and the chip hover described an ANSWERED pair
-- as "Trade-off (better on some stats, worse on others — your call)".
--
-- This spec drives the REAL path (the K6 rule): a real scan of a healer
-- trade-off pair the model arbitrates to SIDEGRADE, a real bag button the scan
-- anchors its chip to, and a real quest-reward refresh over a real reward
-- button. It then asks the two questions a player asks with the mouse:
-- what word does the hover's own data table produce, and is the arbitration
-- it carries the SAME table the row carries (not a copy, not a re-derivation).
--
-- Run from the repo root:  lua5.1 tests/touchstone_hover_arbitration_spec.lua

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
-- The world: a Holy paladin, one worn chest, one candidate chest in bag 0
-- slot 1. The pair is a trade-off (Intellect up, Spirit down, Healing equal)
-- that the healer model arbitrates to SIDEGRADE once a totals reading is in
-- hand — the same pair the decline-clause spec measures, driven here through
-- the mark path. (Nov 30 re-base: Healing is equal because a Healing gain is
-- decided by the top-stat rule at the strict layer since the rollout.)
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
local CAND_LINK = "|cnIQ3:|Hitem:9001::::::::70:1::::::|h[Parity Chest of the Trade]|h|r"
local LINES = {
  [CAND_LINK] = { "Parity Chest of the Trade", "Chest", "16 Armor", "+12 Intellect", "+8 Healing" },
  [WORN_LINK] = { "Worn Chest of the Parish", "Chest", "14 Armor", "+9 Intellect", "+8 Healing", "+5 Spirit" },
}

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
  GetContainerNumSlots = function(bag) if bag == 0 then return 1 end return 0 end,
  GetContainerItemInfo = function(bag, slot)
    if bag == 0 and slot == 1 then return { hyperlink = CAND_LINK, itemID = 9001 } end
    return nil
  end,
}
C_TooltipInfo = {
  GetHyperlink = function(link)
    local lines = LINES[link]
    if lines == nil then return nil end
    return { lines = lines }
  end,
}
-- The quest surface reads its reward link through the dialog-context API.
function GetQuestItemLink(qtype, idx)
  if idx == 1 then return CAND_LINK end
  return nil
end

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
  "ChestAdvisor/Arbitration.lua", "ChestAdvisor/ChestAdvisor.lua",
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

-- The totals reading the decline-clause spec measured: with it in hand the
-- model ANSWERS this pair (SIDEGRADE) instead of declining.
local SPELL = { id = 19939, name = "Holy Light", rank = 5, cost = 190, castTimeMs = 2500 }
local MID = {
  pool = 2060, regenCasting = 5.5885, crit = 6.38, bonusHealing = 36, level = 34,
  regenMeasured = true, spell = SPELL,
  stats = { Intellect = 101, Spirit = 80 },
}
CA._totals = function() local t = {} for k, v in pairs(MID) do t[k] = v end return t end

local UI = CA._tooltipUI
check(type(UI) == "table" and type(UI.wordFor) == "function"
  and type(UI.tradeOffTail) == "function",
  "the hover renderer is reachable (TOOLTIP_UI.wordFor / tradeOffTail)")

-- ═══════════════════════════════════════════════════════════════════════════════
-- A. THE BAG SURFACE: scan, anchor, hover data
-- ═══════════════════════════════════════════════════════════════════════════════
local bagButton = CreateFrame("Button", "Bag0Slot1")
_G["Bag0Slot1"] = bagButton

CA._invalidateJudgements("hover arbitration spec: fresh scan")
local rows = CA.scan()
local row = type(rows) == "table" and rows[CAND_LINK] or nil
check(type(row) == "table", "the scan judged the candidate chest")
if type(row) == "table" then
  print(("A. row.verdict %q   arbitration.state %s"):format(tostring(row.verdict),
    type(row.arbitration) == "table" and tostring(row.arbitration.state) or tostring(row.arbitration)))
  check(row.verdict == "TRADE_OFF",
    "PRECONDITION: the pair is an ordinal TRADE_OFF (got " .. tostring(row.verdict) .. ")")
  check(type(row.arbitration) == "table" and row.arbitration.state == "SIDEGRADE",
    "PRECONDITION: the model answered the pair — row.arbitration.state is SIDEGRADE (got "
      .. (type(row.arbitration) == "table" and tostring(row.arbitration.state)
        or tostring(row.arbitration)) .. ")")
  check(UI.wordFor(row) == "Sidegrade",
    "the ROW says Sidegrade (the tooltip's answer, for contrast)")
end

local bagData = bagButton.__chestAdvisorBagData
check(type(bagData) == "table",
  "the scan anchored the chip and wrote the button's hover data table")
if type(bagData) == "table" and type(row) == "table" then
  print(("A. bagData.arbitration %s   wordFor(bagData) %q"):format(
    type(bagData.arbitration) == "table" and tostring(bagData.arbitration.state)
      or tostring(bagData.arbitration),
    tostring(UI.wordFor(bagData))))
  check(bagData.arbitration == row.arbitration,
    "A-1 BAG: the hover data carries the row's OWN arbitration table (same reference)")
  check(UI.wordFor(bagData) == "Sidegrade",
    "A-1 BAG: the chip hover says Sidegrade, not Trade-off (got "
      .. tostring(UI.wordFor(bagData)) .. ")")
  check(UI.tradeOffTail(bagData) == " (inside the band either way — your call)",
    "A-1 BAG: the hover tail is the Sidegrade tail, not the ordinal trade-off tail (got "
      .. tostring(UI.tradeOffTail(bagData)) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- B. THE QUEST SURFACE: refresh, anchor, hover data
-- ═══════════════════════════════════════════════════════════════════════════════
local rewardButton = CreateFrame("Button", "QuestRewardButton1")
rewardButton.type = "choice"
local rewardsFrame = CreateFrame("Frame", "QuestInfoRewardsFrame")
rewardsFrame.RewardButtons = { [1] = rewardButton }
_G["QuestInfoRewardsFrame"] = rewardsFrame

CA.refreshQuestMarkers()
local questData = rewardButton.__chestAdvisorQuestData
check(type(questData) == "table",
  "the quest refresh anchored the chip and wrote the button's hover data table")
if type(questData) == "table" then
  print(("B. questData.arbitration %s   wordFor(questData) %q"):format(
    type(questData.arbitration) == "table" and tostring(questData.arbitration.state)
      or tostring(questData.arbitration),
    tostring(UI.wordFor(questData))))
  check(type(questData.arbitration) == "table"
    and questData.arbitration.state == "SIDEGRADE",
    "A-1 QUEST: the hover data carries an arbitration whose state is SIDEGRADE (got "
      .. (type(questData.arbitration) == "table" and tostring(questData.arbitration.state)
        or tostring(questData.arbitration)) .. ")")
  check(UI.wordFor(questData) == "Sidegrade",
    "A-1 QUEST: the chip hover says Sidegrade, not Trade-off (got "
      .. tostring(UI.wordFor(questData)) .. ")")
  check(UI.tradeOffTail(questData) == " (inside the band either way — your call)",
    "A-1 QUEST: the hover tail is the Sidegrade tail (got "
      .. tostring(UI.tradeOffTail(questData)) .. ")")
end

print("")
if failed > 0 then
  print(("%d of %d check(s) failed"):format(failed, checks))
  os.exit(1)
end
print(("%d check(s) passed: both chip hovers carry the arbitration and say Sidegrade")
  :format(checks))
