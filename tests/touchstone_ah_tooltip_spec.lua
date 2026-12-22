-- touchstone_ah_tooltip_spec.lua — the auction surface (owner ask, Dec 21, 2026)
--
-- "I wish touchstone could judge items from the AH before i buy them" —
-- verdict only, never a price. The AH browse list is pooled and virtualised,
-- so this surface draws nothing: it judges ON THE HOVER. tooltipRowFor asks
-- ChestAdvisor._ahRowFor for a link no other surface has answered, the judge
-- is the quest judge unchanged, and the row lands in ahTooltipRows under the
-- judge epoch, dropped when the house closes.
--
-- This spec drives the REAL path (the K6 rule) in the quest-ghost world: a
-- Holy paladin, one worn chest, a strictly better candidate and a strictly
-- worse one. Legs:
--   A. house open: the pre-call puts the verdict line on the candidate's own
--      tooltip block, judged once and cached (judged stays 1 on re-hover).
--   B. the downgrade is judged and answered NOT_UPGRADE, not silence.
--   C. house closed: no judgement is built at all.
--   D. a non-equip item (a potion) is never judged — no row, no line.
--   E. an epoch move (gear/spec change) refuses the cached row and re-judges.
--   F. the house closing drops every row (the OnHide hook).
--
-- Run from the repo root:  lua5.1 tests/touchstone_ah_tooltip_spec.lua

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
-- The world (the quest-ghost world, plus the auction house): a Holy paladin
-- and one worn chest. The candidate is strictly better, the downgrade
-- strictly worse, the potion is not gear at all.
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

-- The shipping tooltip surface: capture the PRE-call the module registers.
local preCall
TooltipDataProcessor = {
  AddTooltipPreCall = function(kind, fn) preCall = fn end,
}
if not Enum then Enum = { TooltipDataType = { Item = 0 } } end
if not CreateColor then
  CreateColor = function(r, g, b)
    return { GetRGB = function() return r, g, b end }
  end
end

local WORN_LINK = "|cnIQ3:|Hitem:9100::::::::70:1::::::|h[Worn Chest of the Parish]|h|r"
local CAND_LINK = "|cnIQ3:|Hitem:9001::::::::70:1::::::|h[Parity Chest of the Trade]|h|r"
local DOWN_LINK = "|cnIQ3:|Hitem:9002::::::::70:1::::::|h[Meagre Chest of Regret]|h|r"
local POTION_LINK = "|cnIQ1:|Hitem:9200::::::::70:1::::::|h[Major Healing Potion]|h|r"
local LINES = {
  [WORN_LINK] = { "Worn Chest of the Parish", "Chest", "14 Armor", "+9 Intellect", "+8 Healing", "+5 Spirit" },
  [CAND_LINK] = { "Parity Chest of the Trade", "Chest", "16 Armor", "+12 Intellect", "+8 Healing", "+6 Spirit" },
  [DOWN_LINK] = { "Meagre Chest of Regret", "Chest", "10 Armor", "+5 Intellect", "+2 Healing" },
  [POTION_LINK] = { "Major Healing Potion", "Restores 1000 health." },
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
    if id == 9200 then return id, "Item " .. tostring(id), nil, "", 0, 0, 1 end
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
  GetContainerNumSlots = function(bag) return 0 end,
  GetContainerItemInfo = function(bag, slot) return nil end,
}
C_TooltipInfo = {
  GetHyperlink = function(link)
    local lines = LINES[link]
    if lines == nil then return nil end
    return { lines = lines }
  end,
}

-- The auction house frame. wowclient frames are born shown (the house starts
-- OPEN); the legs close it by hiding the frame. Its HookScript registrations
-- are captured so the spec can fire OnHide exactly as the client would.
local ahFrame = CreateFrame("Frame", "AuctionHouseFrame")
local ahHooks = {}
ahFrame.HookScript = function(self, name, fn) ahHooks[name] = fn end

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

local SPELL = { id = 19939, name = "Holy Light", rank = 5, cost = 190, castTimeMs = 2500 }
local MID = {
  pool = 2060, regenCasting = 5.5885, crit = 6.38, bonusHealing = 36, level = 34,
  regenMeasured = true, spell = SPELL,
  stats = { Intellect = 101, Spirit = 80 },
}
CA._totals = function() local t = {} for k, v in pairs(MID) do t[k] = v end return t end

check(type(preCall) == "function",
  "the item-tooltip PRE-call was registered through TooltipDataProcessor")
check(type(CA._ahRowFor) == "function", "the auction row builder is published")
CA._installAuctionHooks()
check(type(ahHooks.OnHide) == "function",
  "the installer hung the row-clearing hook on the house's OnHide")

CA._invalidateJudgements("ah spec: fresh scan")
CA.scan()

-- Drive the shipping surface the way the client does: a fresh info table
-- whose lines are the item's own block, and count what the pre-call adds.
local function hover(link, ownLineCount)
  local data = { hyperlink = link, lines = {} }
  for i = 1, ownLineCount or 3 do
    data.lines[i] = { leftText = "own line " .. i }
  end
  local before = #data.lines
  local ok, err = pcall(preCall, {}, data)
  check(ok, "the pre-call runs on an auction hover: " .. tostring(err))
  return data, #data.lines - before
end

local function addedText(data, ownLineCount)
  local l = data.lines[(ownLineCount or 3) + 1]
  return type(l) == "table" and l.leftText or nil
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- A. HOUSE OPEN: the candidate earns its line, judged once, then cached
-- ═══════════════════════════════════════════════════════════════════════════════
check(CA.ahState().visible == true, "A. PRECONDITION: the house reads as open")
local dataA, addedA = hover(CAND_LINK)
-- Full detail (the default) renders the headline plus its read line: two
-- lines for a judged pair, the headline first.
check(addedA == 2, "A. the pre-call added the headline and its detail line (got " .. addedA .. ")")
local textA = addedText(dataA)
check(type(textA) == "string" and textA:find("Upgrade", 1, true) ~= nil,
  "A. the added line is the upgrade verdict (got " .. tostring(textA) .. ")")
local rowA = CA._ahRowFor(CAND_LINK)
check(type(rowA) == "table" and rowA.verdict == "UPGRADE",
  "A. the built row's verdict is UPGRADE (got "
    .. tostring(type(rowA) == "table" and rowA.verdict or rowA) .. ")")
check(type(rowA) == "table" and rowA.__epoch == CA._judgeEpoch,
  "A. the row carries the current judge epoch stamp")
check(CA.ahState().rows == 1 and CA.ahState().judged == 1,
  "A. one row stored, one judgement made (rows=" .. CA.ahState().rows
    .. ", judged=" .. CA.ahState().judged .. ")")
local dataA2, addedA2 = hover(CAND_LINK)
check(addedA2 == addedA and CA.ahState().judged == 1,
  "A. a second hover serves the cached row — no second judgement")

-- ═══════════════════════════════════════════════════════════════════════════════
-- B. THE DOWNGRADE: judged, answered, and cached like any decided row
-- ═══════════════════════════════════════════════════════════════════════════════
local rowB = CA._ahRowFor(DOWN_LINK)
check(type(rowB) == "table" and rowB.verdict == "NOT_UPGRADE",
  "B. the downgrade's verdict is NOT_UPGRADE (got "
    .. tostring(type(rowB) == "table" and rowB.verdict or rowB) .. ")")
check(CA.ahState().rows == 2 and CA.ahState().judged == 2,
  "B. the decided downgrade row is stored too")

-- ═══════════════════════════════════════════════════════════════════════════════
-- D. NOT GEAR: a potion on the AH is never judged
-- ═══════════════════════════════════════════════════════════════════════════════
check(CA._ahRowFor(POTION_LINK) == nil,
  "D. a non-equip item earns no row")
local dataD, addedD = hover(POTION_LINK)
check(addedD == 0, "D. and no line lands on its tooltip (got " .. addedD .. ")")
check(CA.ahState().judged == 2, "D. no judgement was spent on it")

-- ═══════════════════════════════════════════════════════════════════════════════
-- E. THE EPOCH MOVES: the cached row is refused and the pair is re-judged
-- ═══════════════════════════════════════════════════════════════════════════════
CA._invalidateJudgements("ah spec: gear changed")
local rowE = CA._ahRowFor(CAND_LINK)
check(type(rowE) == "table" and rowE ~= rowA and rowE.verdict == "UPGRADE",
  "E. after the epoch move the candidate is re-judged, not served stale")
check(CA.ahState().judged == 3,
  "E. the re-judgement is counted (judged=" .. CA.ahState().judged .. ")")

-- ═══════════════════════════════════════════════════════════════════════════════
-- C + F. THE HOUSE CLOSES: the hook drops the rows, and a closed house
-- judges nothing — not through the builder, not through the tooltip.
-- ═══════════════════════════════════════════════════════════════════════════════
ahFrame:Hide()
check(CA.ahState().visible == false, "C. PRECONDITION: the house reads as closed")
ahHooks.OnHide(ahFrame)
check(CA.ahState().rows == 0,
  "F. closing the house dropped every judged row (rows=" .. CA.ahState().rows .. ")")
check(CA._ahRowFor(CAND_LINK) == nil,
  "C. with the house closed the builder answers nil")
local dataC, addedC = hover(CAND_LINK)
check(addedC == 0, "C. and the tooltip stays clean (got " .. addedC .. " added)")
check(CA.ahState().judged == 3, "C. no judgement was spent while closed")

print("")
if failed > 0 then
  print(("%d of %d check(s) failed"):format(failed, checks))
  os.exit(1)
end
print(("%d check(s) passed: the auction surface judges on the hover — "
  .. "the quest judge's own row, epoch-stamped, cached for the visit, "
  .. "and gone when the house closes"):format(checks))
