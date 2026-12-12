-- touchstone_epoch_gate_spec.lua — Wonder audit A-3 (MEDIUM)
--
-- THE SURFACES MUST OBEY THE SAME EPOCH GATE.
--
-- The store's contract (ChestAdvisor.lua's own header): a row judged in a
-- superseded epoch "is never served as a current answer". `_judgement`
-- enforces it, so GearAPI goes silent the moment judgements are invalidated.
-- But the item tooltip (`tooltipRowFor`), the Ledger and the pack window
-- (`getVerdicts()`) read the raw `__verdicts` table with no epoch check —
-- so in the window between an invalidation and the repopulating scan, the
-- surfaces split: GearAPI answers nil while the tooltip prints the old word
-- and the Ledger still lists the old rows. The long window is combat: an
-- equip change invalidates immediately but the scan defers for the whole
-- fight, and the deferred return also skipped `clearMarkers()`, so the old
-- bag arrows (and their hover data) stayed up too.
--
-- This spec drives the REAL path (the K6 rule): a real scan over a real bag
-- button, the real tooltip post-call the client fires, the real getVerdicts
-- feed, and the real GearAPI surface. It invalidates WITHOUT rescanning —
-- exactly the state the client sits in after an equip or a buff change —
-- and asks every surface the same question.
--
-- Run from the repo root:  lua5.1 tests/touchstone_epoch_gate_spec.lua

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
-- The world: a Holy paladin, one worn chest, one candidate chest in the bag
-- that beats it on every ranked stat (a plain UPGRADE, no arbitration — the
-- epoch gate is what this spec measures, not the model).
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

-- Combat, switchable: the scan's deferral reads these globals at call time.
local COMBAT = false
InCombatLockdown = function() return COMBAT end
UnitAffectingCombat = function() return COMBAT end

-- The tooltip hook surface: a processor with ONLY a post-call, so the
-- installer registers the post-call (the fallback shape — it exercises the
-- same tooltipRowFor reader as the pre-call).
local postCall = nil
TooltipDataProcessor = {
  AddTooltipPostCall = function(kind, fn) postCall = fn end,
}
Enum = { TooltipDataType = { Item = 0 } }
CreateColor = function(r, g, b)
  return { GetRGB = function() return r, g, b end }
end

local WORN_LINK = "|cnIQ3:|Hitem:9100::::::::70:1::::::|h[Worn Chest of the Parish]|h|r"
local CAND_LINK = "|cnIQ3:|Hitem:9001::::::::70:1::::::|h[Chest of the Departing]|h|r"
local LINES = {
  [WORN_LINK] = { "Worn Chest of the Parish", "Chest", "14 Armor", "+9 Intellect", "+8 Healing" },
  [CAND_LINK] = { "Chest of the Departing", "Chest", "16 Armor", "+10 Intellect", "+20 Healing" },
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
check(type(GearAPI) == "table" and type(GearAPI.IsUpgrade) == "function",
  "the public GearAPI surface loads")
if type(CA) ~= "table" or type(GearAPI) ~= "table" then
  io.stderr:write("cannot continue without the vendored tree\n")
  os.exit(1)
end
local okEnable, enableErr = pcall(CA.Enable)
check(okEnable, "ChestAdvisor.Enable: " .. tostring(enableErr))
check(type(postCall) == "function",
  "the item-tooltip post-call was registered through TooltipDataProcessor")
if type(postCall) ~= "function" then
  io.stderr:write("cannot continue without the tooltip hook\n")
  os.exit(1)
end
ChestAdvisorDB.gearFor = "holy"
ChestAdvisorDB.context = "raid"

local SPELL = { id = 19939, name = "Holy Light", rank = 5, cost = 190, castTimeMs = 2500 }
local MID = {
  pool = 2060, regenCasting = 5.5885, crit = 6.38, bonusHealing = 36, level = 34,
  regenMeasured = true, spell = SPELL,
  stats = { Intellect = 101, Spirit = 80 },
}
CA._totals = function() local t = {} for k, v in pairs(MID) do t[k] = v end return t end

-- A client tooltip, modelled on the real one (the tooltip_line spec's shape):
-- the client renders each line into <name>TextLeft<i>, which is what the
-- duplicate guard reads back.
local function syncTip(tip)
  for i = 1, #tip.texts do
    local txt = tip.texts[i]
    _G["GameTooltipTextLeft" .. i] = { GetText = function() return txt end }
  end
  for i = #tip.texts + 1, #tip.texts + 8 do
    _G["GameTooltipTextLeft" .. i] = { GetText = function() return nil end }
  end
end
local function makeTip()
  local tip = { added = {}, texts = { "Chest of the Departing", "Chest" } }
  tip.GetName = function() return "GameTooltip" end
  tip.NumLines = function(self) return #self.texts end
  tip.AddLine = function(self, text)
    self.added[#self.added + 1] = text
    self.texts[#self.texts + 1] = text
    syncTip(self)
  end
  tip.SetText = function(self, text) self.added[#self.added + 1] = text end
  syncTip(tip)
  return tip
end
local function tooltipLinesFor(link)
  local tip = makeTip()
  local ok, err = pcall(postCall, tip, { hyperlink = link })
  check(ok, "the tooltip post-call runs: " .. tostring(err))
  return tip.added
end

local bagButton = CreateFrame("Button", "Bag0Slot1")
_G["Bag0Slot1"] = bagButton

-- ═══════════════════════════════════════════════════════════════════════════════
-- A. AFTER A SCAN: every surface serves the verdict
-- ═══════════════════════════════════════════════════════════════════════════════
CA._invalidateJudgements("epoch gate spec: fresh scan")
local rows = CA.scan()
local row = type(rows) == "table" and rows[CAND_LINK] or nil
check(type(row) == "table" and row.verdict == "UPGRADE",
  "PRECONDITION: the candidate is judged UPGRADE (got "
    .. tostring(type(row) == "table" and row.verdict or row) .. ")")
check(CA.getVerdicts()[CAND_LINK] == row,
  "A. getVerdicts serves the row after a scan")
local served = tooltipLinesFor(CAND_LINK)
check(#served >= 1, "A. the item tooltip prints a verdict line after a scan (got "
  .. #served .. ")")
check(GearAPI.IsUpgrade(CAND_LINK) == true,
  "A. GearAPI.IsUpgrade is true after a scan (control)")
check(type(bagButton.__chestAdvisorBagData) == "table",
  "A. the scan anchored the bag mark and wrote its hover data")

-- ═══════════════════════════════════════════════════════════════════════════════
-- B. INVALIDATED, NO RESCAN: no surface may serve the stale row
-- ═══════════════════════════════════════════════════════════════════════════════
CA._invalidateJudgements("epoch gate spec: stale window")
check(CA._judgement(CAND_LINK) == nil,
  "B. _judgement answers nil in the stale window (control — the gate itself)")
check(GearAPI.IsUpgrade(CAND_LINK) == nil,
  "B. GearAPI.IsUpgrade is nil in the stale window (control)")
print(("B. stale window:     getVerdicts=%s  tooltipLines=%d  IsUpgrade=%s"):format(
  tostring(CA.getVerdicts()[CAND_LINK]),
  #tooltipLinesFor(CAND_LINK),
  tostring(GearAPI.IsUpgrade(CAND_LINK))))
check(CA.getVerdicts()[CAND_LINK] == nil,
  "A-3: getVerdicts does NOT serve the stale row — the Ledger and the window "
    .. "go quiet with GearAPI instead of listing the old verdict")
check(#tooltipLinesFor(CAND_LINK) == 0,
  "A-3: the item tooltip prints NO verdict line for a stale row")
check(type(CA.__verdicts) == "table" and CA.__verdicts[CAND_LINK] == row,
  "B. the stored table still HOLDS the row — the disagreement log and the "
    .. "diagnostics read the previous scan's rows on purpose; the gate is on "
    .. "the serving readers, not on the store")

-- ═══════════════════════════════════════════════════════════════════════════════
-- C. A RESCAN: every surface serves again
-- ═══════════════════════════════════════════════════════════════════════════════
CA.scan()
check(CA.getVerdicts()[CAND_LINK] ~= nil,
  "C. getVerdicts serves again after the repopulating scan")
check(#tooltipLinesFor(CAND_LINK) >= 1,
  "C. the item tooltip prints the verdict again after the scan")
check(GearAPI.IsUpgrade(CAND_LINK) == true,
  "C. GearAPI.IsUpgrade is true again after the scan")

-- ═══════════════════════════════════════════════════════════════════════════════
-- D. COMBAT: the deferred scan must not leave the old marks standing
-- ═══════════════════════════════════════════════════════════════════════════════
check(type(bagButton.__chestAdvisorBagData) == "table",
  "D. PRECONDITION: the bag mark's hover data is up before combat")
COMBAT = true
CA._invalidateJudgements("epoch gate spec: equip change in combat")
CA.scan()
check(CA._scanDeferred == true,
  "D. the scan defers in combat (precondition for this leg)")
print(("D. combat defer:     _scanDeferred=%s  bagData=%s"):format(
  tostring(CA._scanDeferred), tostring(bagButton.__chestAdvisorBagData)))
check(bagButton.__chestAdvisorBagData == nil,
  "A-3: the deferred scan clears the bag marks — the old arrow and its hover "
    .. "data do not stay up for the whole fight while every reader says nil")
COMBAT = false
CA.scan()
check(CA._scanDeferred == nil or CA._scanDeferred == false,
  "D. the post-combat scan runs (the deferral clears)")
check(type(bagButton.__chestAdvisorBagData) == "table",
  "D. the post-combat scan re-anchors the bag mark and its hover data")

-- ═══════════════════════════════════════════════════════════════════════
-- E. P2: THE DEBOUNCED TOTALS PASS IN COMBAT (audit Bruce-P2)
-- ═══════════════════════════════════════════════════════════════════════
-- The totals pass is the path gear and buff changes actually take. In
-- combat it must still invalidate — the epoch gate above is the
-- contract — and defer ONLY the scan, through scan()'s own flag. (The
-- first batch-3 shape deferred the whole pass; Hark's review caught
-- that it left stale verdicts served for the whole fight. These legs
-- fail on that shape and pass on this one — and on the pre-P2 base,
-- whose invalidation was never the problem.)
COMBAT = true
local epochE = CA._judgeEpoch
local runsE = CA._scanRuns or 0
local passFn = nil
local savedAfter = C_Timer.After
C_Timer.After = function(d, fn) passFn = fn end
CA._invalidateTotals("UNIT_STATS")
C_Timer.After = savedAfter
check(type(passFn) == "function",
  "P2. the totals pass debounces through C_Timer.After")
if type(passFn) == "function" then passFn() end
check(CA._judgeEpoch > epochE,
  "P2. in combat the totals pass still invalidates judgements — the epoch "
    .. "moves and stale rows stop being served")
check(CA._scanDeferred == true,
  "P2. in combat only the scan defers, on the same flag a direct scan sets")
check((CA._scanRuns or 0) == runsE,
  "P2. no scan ran during combat")
COMBAT = false
CA.scan()
check(CA._scanDeferred == nil or CA._scanDeferred == false,
  "P2. the post-combat scan runs (the deferral clears)")

print("")
if failed > 0 then
  print(("%d of %d check(s) failed"):format(failed, checks))
  os.exit(1)
end
print(("%d check(s) passed: every serving surface obeys the epoch gate — "
  .. "stale verdicts go quiet everywhere at once, and the store itself is "
  .. "left intact for the readers that use it on purpose"):format(checks))
