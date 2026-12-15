-- touchstone_window_refresh_spec.lua — card t_67fccbc5 (audit K5).
--
-- THE OPEN WINDOW FOLLOWS THE SCAN.
--
-- `ChestAdvisor.scan()` re-judges the bags and rebuilds the verdict store that
-- every surface reads. The bag arrows, the quest arrows and the vendor marks
-- are all re-drawn by that scan. The WINDOW was not: nothing inside the addon
-- listened for a re-judgement, so an already-open Upgrades or Log tab kept the
-- rows and the "N judged" head of the PREVIOUS scan until the player switched
-- tabs or reopened the window — the ledger disagreeing with the arrows drawn on
-- the very same items.
--
-- This spec drives the whole path a player drives, in the order they drive it:
--
--   1. the pack's own loader (MightiePack.toc, the same list the client loads),
--   2. the real window, opened on Upgrades (`/ts` → SF.ShowMain("upgrades")),
--   3. the real client events (`BAG_UPDATE_DELAYED` on the advisor's own frame),
--      which run the real `ChestAdvisor.scan()`,
--   4. the real renderers, read back off the live frame tree.
--
-- Nothing here calls SelectTab, RefreshActiveTab or a renderer: a tab switch or
-- a manual refresh would be the bug's own workaround, and would make the spec
-- pass on a build where the window does not follow the scan at all.
--
-- Both directions are measured, because they are different code paths inside
-- the fix:
--   leg B — an item ENTERS the bags (the new link is judged: the engine runs);
--   leg C — an item LEAVES the bags (every remaining link answers from the
--           judgement memo, so the engine does not run at all — yet a row that
--           was on screen is gone). A fix that only follows "the engine ran"
--           leaves leg C red, and that is the case a player hits by selling.
--
-- Run from the repo root:  lua5.1 tests/touchstone_window_refresh_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."

local failed = 0
local function check(cond, msg)
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install({ width = 1920, height = 1080 })

-- B11 (Wonder audit Part B): the bag/equip scan is debounced through
-- C_Timer.After (0.10 s), and the client stub's After never fires. Give
-- the spec the client's clock — a virtual one, advanced by hand — so the
-- debounced scan lands exactly when the real client's would. Installed
-- before the pack loads; every event helper below flushes it.
local clock, pending = 0, {}
local function schedule(delay, fn)
  pending[#pending + 1] = { at = clock + (delay or 0), fn = fn }
end
local function advanceTimers(dt)
  local target = clock + dt
  while true do
    local bi, best = nil, nil
    for i, t in ipairs(pending) do
      if t.at <= target and (best == nil or t.at < best.at) then bi, best = i, t end
    end
    if not bi then break end
    table.remove(pending, bi)
    clock = best.at
    best.fn()
  end
  clock = target
end
_G.C_Timer = {
  After = function(d, fn) schedule(d, fn) end,
  NewTimer = function(d, fn)
    local obj = { cancelled = false }
    schedule(d, function() if not obj.cancelled then fn() end end)
    obj.Cancel = function() obj.cancelled = true end
    return obj
  end,
  NewTicker = function() return { Cancel = function() end } end,
}
tinsert, tremove, tsort = table.insert, table.remove, table.sort
format = string.format
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end

-- ── The client's own reads, stubbed ─────────────────────────────────────────
-- The harness has no game client. Everything below is an INPUT (what the worn
-- slot holds, what the bags hold, what an item's tooltip says); everything
-- between those inputs and the window — the bag walk, the comparator, the
-- verdict store, the renderers — is the pack's real code.
local WORN_LINK = "|cnIQ3:|Hitem:9100::::::::70:1::::::|h[Worn Chest of the Parish]|h|r"
local CAND_LINK = "|cnIQ3:|Hitem:9001::::::::70:1::::::|h[Parity Chest of the Trade]|h|r"
local CAND_NAME = "Parity Chest of the Trade"

-- A pair the shipped engine does not call an Upgrade (it reads Not an
-- upgrade: the Intellect loss outranks the Crit gain). It is the fixture
-- only for its VERDICT row; the legs below never assume which verdict it gets.
-- Healing (Holy's top stat) is EQUAL on both sides, so the top-stat
-- rollout (Nov 30, 2026) does not decide the pair; the Intellect loss
-- against the Crit gain is the trade. (The original lines carried +20
-- Healing against the worn +8 — a top-stat gain that read Trade-off
-- before the rollout and Upgrade since. Re-tuned again when Illumination was
-- set to the raw 0.70 (crit worth more per point, +6 Intellect against +28
-- Crit read Upgrade and the Intellect loss was widened to 5 to restore the
-- trade the legs need). Illumination is now the expected 0.20 x 0.70 = 0.14
-- per crit (audit 2026-12-15, F-B1): the fixture still reads Trade-off and
-- the legs never assume the verdict.)
local LINES = {
  [CAND_LINK] = { CAND_NAME, "Chest", "16 Armor", "+4 Intellect", "+8 Healing", "+28 Crit Rating" },
  [WORN_LINK] = { "Worn Chest of the Parish", "Chest", "14 Armor", "+9 Intellect", "+8 Healing" },
}

-- WHAT IS IN THE BAGS, right now. The legs mutate this table; the client read
-- below is the same read the bag walk makes.
local BAG = {}
-- What the player is WEARING in the chest slot. Leg E changes it (the player
-- equips the item), which is what the disagreement log records.
local wornSlot5 = WORN_LINK

function GetInventoryItemLink(unit, slot)
  if unit == "player" and slot == 5 then return wornSlot5 end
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
  GetContainerNumSlots = function(bag) if bag == 0 then return 4 end return 0 end,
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

-- ── The pack, loaded the way the client loads it ────────────────────────────
MightiePackDB = { modules = { Touchstone = true }, seen = { firstRun = true }, bugCount = 0 }
StatForgeDB = { ui = { scale = 1 }, firstUse = false }

local pkg = {}
local function loadFile(path)
  local chunk, err = loadfile(root .. "/MightiePack/" .. path)
  check(chunk ~= nil, "loadfile " .. path .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. path .. ": " .. tostring(e))
end

local toc = assert(io.open(root .. "/MightiePack/MightiePack.toc", "r"))
local tocText = toc:read("*a")
toc:close()
for line in tocText:gmatch("[^\r\n]+") do
  local t = line:gsub("^%s+", ""):gsub("%s+$", "")
  if t ~= "" and not t:match("^##") then loadFile(t) end
end
check(pcall(pkg.EnableModules), "the enabled modules start (as they do at login)")

local W = pkg.Window
local SF = rawget(_G, "StatForge")
local CA = rawget(_G, "ChestAdvisor")
check(type(W) == "table", "the pack's window module loads")
check(type(SF) == "table", "the vendored module loads")
check(type(CA) == "table", "the advisor loads")
if type(W) ~= "table" or type(SF) ~= "table" or type(CA) ~= "table" then
  io.stderr:write("cannot continue without the pack\n")
  os.exit(1)
end

-- The saved per-character store, written after the files load: the module's
-- first-run default replaces the global at load time, as in the client.
ChestAdvisorDB = { gearFor = "holy", context = "raid" }
-- The character's own measurements (a Spellcraft/paper-doll read the harness
-- cannot invent). Same fixture as the shipped-seam spec.
CA._totals = function()
  return {
    pool = 2060, regenCasting = 5.5885, crit = 6.38, bonusHealing = 36, level = 34,
    regenMeasured = true,
    spell = { id = 19939, name = "Holy Light", rank = 5, cost = 190, castTimeMs = 2500 },
    stats = { Intellect = 101, Spirit = 80 },
  }
end

-- ── Reading the live window ────────────────────────────────────────────────
-- Every FontString under the window, drawn or not: a row that is on screen has
-- its text, a row that is not has none.
local function allTexts(onlyVisible)
  local out, seen, stack = {}, {}, { W.Frame() }
  while #stack > 0 do
    local f = table.remove(stack)
    if type(f) == "table" and not seen[f] then
      seen[f] = true
      local drawn = (not onlyVisible) or C.Visible(f)
      if drawn and type(f.GetText) == "function" then
        local ok, t = pcall(f.GetText, f)
        if ok and type(t) == "string" and t ~= "" then out[#out + 1] = t end
      end
      for _, child in ipairs(f:GetChildren() or {}) do stack[#stack + 1] = child end
    end
  end
  return out
end

-- The Upgrades head: "<judged> judged · <worth> worth taking", counted by the
-- renderer from the list on every render. Read from the frame tree, never from
-- a variable, so a window that never re-rendered cannot answer it.
local function upgradesCount()
  for _, t in ipairs(allTexts()) do
    local judged = t:match("^(%d+) judged")
    local worth = t:match("(%d+) worth taking")
    if judged and worth then
      return tonumber(judged), tonumber(worth), t
    end
  end
  return nil, nil, nil
end

-- The Log tab's head: "<n> recorded disagreement(s)", counted by that renderer.
local function logCount()
  for _, t in ipairs(allTexts()) do
    local n = t:match("^(%d+) recorded disagreement")
    if n then return tonumber(n), t end
  end
  return nil, nil
end

--- Is this exact text on screen — i.e. in the tab that is showing, not in a
--- hidden tab's retained frame tree? (A hidden tab keeps its last render; only
--- the VISIBLE tree is what the player sees.)
local function hasVisibleText(needle)
  for _, t in ipairs(allTexts(true)) do
    if t == needle then return true end
  end
  return false
end

-- The unified window's own summary strip ("N of M are worth taking"). It is the
-- second readout of the same store, painted by the window rather than by the
-- vendored tab, so it has to follow the scan as well.
local function stripSummary()
  local s = W.summary
  if type(s) ~= "table" then return nil, nil end
  return tonumber(s.total), tonumber(s.worth)
end

-- The row the ledger drew for a link, by the row's own fields (the tab binds
-- `row.__link` on every layout). Returns the row frame, its name and its
-- verdict word, or nil when no row exists for that link.
local function ledgerRow(link)
  local seen, stack = {}, { W.Frame() }
  while #stack > 0 do
    local f = table.remove(stack)
    if type(f) == "table" and not seen[f] then
      seen[f] = true
      if f.__link == link and type(f.itemName) == "table" then
        return f, f.itemName:GetText(), (type(f.verdictWord) == "table" and f.verdictWord:GetText() or nil)
      end
      for _, child in ipairs(f:GetChildren() or {}) do stack[#stack + 1] = child end
    end
  end
  return nil
end

-- Count the tab switches the PLAYER would have made. The fix must not depend on
-- one: the window is left on the tab it was opened on and never re-selected.
local realSelectTab = SF.SelectTab
local tabSwitches = 0
SF.SelectTab = function(id)
  tabSwitches = tabSwitches + 1
  if type(realSelectTab) == "function" then return realSelectTab(id) end
end

-- The advisor's own event frame: this is the surface the client fires
-- BAG_UPDATE_DELAYED on, so the scan below is the scan the client runs.
local eventFrame = rawget(_G, "ChestAdvisor_Frame")
check(type(eventFrame) == "table", "the advisor's event frame exists (ChestAdvisor_Frame)")
local function bagChanged()
  if type(eventFrame) == "table" and C.FireScript(eventFrame, "OnEvent", "BAG_UPDATE_DELAYED") then
    advanceTimers(0.2) -- B11: the debounced scan lands
    return true
  end
  -- No event script: fall back to the entry point the event calls. Still the
  -- real scan; the spec says which one ran.
  print("bagChanged: the event handler did not run, calling ChestAdvisor.scan() directly")
  return pcall(CA.scan) and true or false
end

-- ── The window, opened the way /ts opens it ────────────────────────────────
check(type(SF.ShowMain) == "function", "SF.ShowMain exists (the /ts entry point)")
local okShow, showErr = pcall(SF.ShowMain, "upgrades")
check(okShow, 'SF.ShowMain("upgrades"): ' .. tostring(showErr))
check(SF.IsMainShown() == true, "the window is open")
local switchesAfterOpen = tabSwitches

-- ── A. NOTHING IN THE BAGS: the window says so ──────────────────────────────
BAG = {}
check(bagChanged(), "the first scan runs (empty bags)")
local judged, worth, head = upgradesCount()
print(("A. empty bags:      head=%q  switches=%d"):format(tostring(head), tabSwitches - switchesAfterOpen))
check(judged == 0, "A. the head counts zero judged rows after the first scan (got "
  .. tostring(judged) .. ")")
check(ledgerRow(CAND_LINK) == nil, "A. no ledger row exists for an item that is not in the bags")
local stripTotal, stripWorth = stripSummary()
print(("   window strip: %s of %s"):format(tostring(stripWorth), tostring(stripTotal)))
check(stripTotal == nil or stripTotal == 0,
  "A. the window's own strip counts zero rows too (got " .. tostring(stripTotal) .. ")")
local switchesAfterA = tabSwitches

-- ── B. THE ITEM ARRIVES: the open window must show it ───────────────────────
BAG = { [1] = CAND_LINK }
check(bagChanged(), "the second scan runs (the candidate looted)")
do
  local n = 0
  for _ in pairs(CA.getVerdicts() or {}) do n = n + 1 end
  print(("   scan #%s: %d row(s) judged, %s engine call(s)"):format(
    tostring(CA._scanRuns), n, tostring(CA._engineCallsThisScan)))
end
local storedRow = CA.getVerdicts() and CA.getVerdicts()[CAND_LINK]
check(type(storedRow) == "table",
  "B. the scan judged the new item (no verdict row stored for " .. CAND_LINK .. ")")
local row, rowName, rowWord = ledgerRow(CAND_LINK)
judged, worth, head = upgradesCount()
print(("B. item looted:     head=%q  row=%q word=%q"):format(
  tostring(head), tostring(rowName), tostring(rowWord)))
check(judged == 1,
  "B. THE OPEN WINDOW FOLLOWS THE SCAN: the head counts the newly judged row (got "
    .. tostring(judged) .. " judged, expected 1) — the window was not refreshed")
check(row ~= nil and rowName == CAND_NAME,
  "B. the ledger drew the new row (got " .. tostring(rowName) .. ", expected " .. CAND_NAME .. ")")
if type(storedRow) == "table" and type(CA.tooltipUI) == "table"
    and type(CA.tooltipUI.wordFor) == "function" then
  local ok, expected = pcall(CA.tooltipUI.wordFor, storedRow)
  if ok and type(expected) == "string" then
    check(rowWord == expected,
      "B. the row's verdict word is the advisor's own word for it (got "
        .. tostring(rowWord) .. ", expected " .. expected .. ")")
  end
end
check(tabSwitches == switchesAfterA,
  "B. the window was NOT re-selected to do it (the player switched tabs "
    .. (tabSwitches - switchesAfterA) .. " time(s))")
stripTotal, stripWorth = stripSummary()
print(("   window strip: %s of %s"):format(tostring(stripWorth), tostring(stripTotal)))
check(stripTotal == nil or stripTotal == 1,
  "B. the window's own strip counts the newly judged row (got " .. tostring(stripTotal) .. ")")

-- ── C. THE ITEM LEAVES: the open window must drop the row ──────────────────
-- Sold, mailed, banked or equipped: the item is out of the bag walk, and every
-- link still in the bags answers from the judgement memo, so the engine does
-- not run. The row that was on screen is gone all the same.
BAG = {}
check(bagChanged(), "the third scan runs (the item gone from the bags)")
local stillStored = CA.getVerdicts() and CA.getVerdicts()[CAND_LINK]
judged, worth, head = upgradesCount()
local goneRow, goneName = ledgerRow(CAND_LINK)
print(("C. item sold:       head=%q  row=%q  stored=%s"):format(
  tostring(head), tostring(goneName), type(stillStored)))
check(stillStored == nil, "C. the scan dropped the item from the verdict store")
check(judged == 0,
  "C. THE OPEN WINDOW FOLLOWS THE SCAN when the engine did NOT run: the head counts zero "
    .. "rows again (got " .. tostring(judged) .. " judged, expected 0) — a fire condition "
    .. "that only watches the engine leaves a sold item's row on screen")
check(goneRow == nil or goneName == nil or goneName == "",
  "C. the ledger row for the item is gone (still reads " .. tostring(goneName) .. ")")
check(tabSwitches == switchesAfterA,
  "C. the window was NOT re-selected to do it either (the player switched tabs "
    .. (tabSwitches - switchesAfterA) .. " time(s))")
stripTotal, stripWorth = stripSummary()
print(("   window strip: %s of %s"):format(tostring(stripWorth), tostring(stripTotal)))
check(stripTotal == nil or stripTotal == 0,
  "C. the window's own strip drops back to zero rows (got " .. tostring(stripTotal) .. ")")

-- ── E. THE LOG TAB: the same refresh, through a different renderer ─────────
-- The audit named the Log tab as well. Its rows come from the disagreement log
-- rather than from the verdict store, and the event that fills it — the player
-- equipping an item the advisor did not call an upgrade — runs a scan in the
-- same beat. So it is a second renderer over the same refresh path, and the
-- same question: does the open tab follow the scan without a tab switch?
BAG = { [1] = CAND_LINK }
check(bagChanged(), "E. the item is back in the bags and judged")
check(type(CA.getVerdicts() and CA.getVerdicts()[CAND_LINK]) == "table",
  "E. the advisor holds a verdict for the item again")
check(pcall(SF.SelectTab, "log"), "E. the Log tab opens")
local switchesOnLog = tabSwitches
local logTotal, logHead = logCount()
print(("E. Log tab open:    head=%q  switches=%d"):format(
  tostring(logHead), switchesOnLog - switchesAfterA))
check(logTotal == 0, "E. the log starts empty (got " .. tostring(logTotal) .. ")")

-- The player equips the item he was told is a trade-off. The event handler
-- records the disagreement and then runs the scan — the real path, in order.
wornSlot5 = CAND_LINK
BAG = {}
check(C.FireScript(eventFrame, "OnEvent", "PLAYER_EQUIPMENT_CHANGED", 5),
  "E. the equip event runs")
advanceTimers(0.2) -- B11: the equip's scan is debounced; let it land
local entries = type(CA.getLog) == "function" and CA.getLog() or nil
local recorded = type(entries) == "table" and #entries or 0
logTotal, logHead = logCount()
print(("E. item equipped:   head=%q  recorded=%d  switches=%d"):format(
  tostring(logHead), recorded, tabSwitches - switchesOnLog))
check(recorded == 1, "E. the disagreement was recorded (got " .. tostring(recorded) .. " entry(s))")
check(logTotal == 1,
  "E. THE OPEN LOG TAB FOLLOWS THE SCAN: the head counts the new entry (got "
    .. tostring(logTotal) .. ", expected 1) — the window was not refreshed")
check(hasVisibleText(CAND_NAME),
  "E. the log draws the entry for the item on the tab that is showing (no visible row "
    .. "carrying " .. CAND_NAME .. ")")
check(tabSwitches == switchesOnLog,
  "E. the log was NOT re-selected to do it (the player switched tabs "
    .. (tabSwitches - switchesOnLog) .. " time(s))")

-- ── D. NON-VACUITY: the listener is the mechanism, and it is registered ────
-- Legs A-C would also pass if the window repainted itself every frame by some
-- other route. This leg names the route the fix uses: the advisor's public
-- OnChanged surface, with an internal listener registered on it.
local listeners = type(CA._changeListeners) == "table" and #CA._changeListeners or 0
print(("D. OnChanged listeners: %d"):format(listeners))
check(listeners >= 1,
  "D. the addon listens for its own re-judgements (GearAPI.OnChanged, "
    .. listeners .. " listener(s)) — the window has no way to know otherwise")
check(type(rawget(_G, "GearAPI")) == "table"
  and type(rawget(_G, "GearAPI").OnChanged) == "function",
  "D. the public surface that carries the listener is the shipped GearAPI")

if failed == 0 then
  print("touchstone_window_refresh_spec: ok")
else
  print(("touchstone_window_refresh_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
