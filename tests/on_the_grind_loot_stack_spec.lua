-- on_the_grind_loot_stack_spec.lua — On the Grind: the loot list STACKS
-- identical items (owner request, Dec 26, 2026: "we need to have similar
-- items stack in the list" — the Hillsbrad session showed Medium Leather as
-- four 81c rows and Light Leather twice at 29c).
--
-- Pins:
--   1. A session that loots the same item in several events renders ONE row
--      carrying the summed count and the summed value.
--   2. Distinct items stay distinct rows.
--   3. Row order is most-recent-activity-first: when an already-listed item
--      is looted again, its stack grows and the row moves back to the top.
--   4. The header math is untouched: itemCount / liv / g/h are the raw
--      session totals before and after the grouping, and the stacked rows
--      still add up to them (sum of row quantities == itemCount, sum of row
--      values == liv). ViewRows' second return stays the raw entry count.
--   5. The window paints the stacked row in the existing format — the count
--      suffix "Name xN" and the summed value.
--   6. Summary mode still stacks and sorts by total value (desc).
--
-- Run from the repo root:  lua5.1 tests/on_the_grind_loot_stack_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)[/\\]tests[/\\][^/\\]+$") or "."

local failed, checks = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install({ width = 1920, height = 1080 })
tinsert, tremove, tsort = table.insert, table.remove, table.sort
format = string.format
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end

local LINK = {
  [1001] = "|cffffffff|Hitem:1001:0:0:0:0:0:0:0|h[Linen Cloth]|h|r",
  [1002] = "|cff1eff00|Hitem:1002:0:0:0:0:0:0:0|h[Wool Cloth]|h|r",
  [1004] = "|cff1eff00|Hitem:1004:0:0:0:0:0:0:0|h[Vendor Trash]|h|r",
}
local ITEMS = {
  [1001] = { name = "Linen Cloth", quality = 1, ilvl = 5, sell = 10 },
  [1002] = { name = "Wool Cloth", quality = 2, ilvl = 15, sell = 25 },
  [1004] = { name = "Vendor Trash", quality = 2, ilvl = 10, sell = 25 },
}
local function itemInfo(id)
  local it = ITEMS[id]
  if not it then return nil end
  return it.name, LINK[id], it.quality, it.ilvl, 1, "Trade Goods", "Cloth",
    20, "", 134, it.sell
end
GetItemInfo = itemInfo
C_Item = { GetItemInfo = itemInfo }

C_Map.GetMapInfo = function() return { name = "Hillsbrad Foothills" } end
GetRealZoneText = function() return "Hillsbrad Foothills" end

-- No auction source: every item prices at its vendor sell price, so the
-- numbers below are exact (Linen Cloth 10c, Wool Cloth 25c).
Auctionator = nil
TSM_API = nil

LOOT_ITEM_SELF = "You loot: %s."
LOOT_ITEM_SELF_MULTIPLE = "You loot: %sx%d."

local clock = 1700000000
time = function() return clock end

local printed = {}
local pkg = {}
pkg.Print = function(msg) printed[#printed + 1] = tostring(msg) end

local function loadFile(path)
  local chunk, err = loadfile(root .. "/MightiePack/" .. path)
  check(chunk ~= nil, "loadfile " .. path .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. path .. ": " .. tostring(e))
end

MightiePackDB = { modules = { OnTheGrind = true } }
OnTheGrindDB = nil

loadFile("Theme.lua")
loadFile("Modules/OnTheGrind/PriceSources.lua")
loadFile("Modules/OnTheGrind/Core.lua")
loadFile("Modules/OnTheGrind/Window.lua")

local O = pkg.OnTheGrind
local W = pkg.OnTheGrindWindow

check(type(O) == "table", "OnTheGrind module loaded")
check(type(W) == "table", "OnTheGrindWindow loaded")

-- ── Session: the same items looted across several events ──────────────────
O.Settings().summaryMode = false
check(O.Start() == true, "session started")

check(O.HandleLootMessage("You loot: " .. LINK[1001] .. ".") == true, "loot 1: Linen Cloth x1")
check(O.HandleLootMessage("You loot: " .. LINK[1002] .. ".") == true, "loot 2: Wool Cloth x1")
check(O.HandleLootMessage("You loot: " .. LINK[1001] .. "x2.") == true, "loot 3: Linen Cloth x2")
check(O.HandleLootMessage("You loot: " .. LINK[1001] .. ".") == true, "loot 4: Linen Cloth x1")
check(O.HandleLootMessage("You loot: " .. LINK[1002] .. ".") == true, "loot 5: Wool Cloth x1")
check(O.HandleLootMessage("You loot: " .. LINK[1004] .. ".") == true, "loot 6: Vendor Trash x1")

local sess = O.GetSession()
check(#sess.loot == 6, "six loot events recorded (got " .. tostring(#sess.loot) .. ")")

-- Raw session totals (the header math): 4x10 + 2x25 + 1x25 = 115
check(sess.itemCount == 7, "raw itemCount is 7 (got " .. tostring(sess.itemCount) .. ")")
check(sess.liv == 115, "raw liv is 115 (got " .. tostring(sess.liv) .. ")")

-- ── 1 + 2 + 3: one row per item, summed, most recent activity first ───────
local rows, total = O.ViewRows(10)
check(total == 6, "ViewRows second return stays the raw entry count (got " .. tostring(total) .. ")")
check(#rows == 3, "three distinct items render as three rows (got " .. tostring(#rows) .. ")")

-- Order: last loot index — Linen Cloth last at event 4, Wool Cloth at 5,
-- Vendor Trash at 6. Most recent activity first.
check(rows[1].itemID == 1004, "row 1 is the most recently looted item (got " .. tostring(rows[1].itemID) .. ")")
check(rows[2].itemID == 1002, "row 2 is the next most recent (got " .. tostring(rows[2].itemID) .. ")")
check(rows[3].itemID == 1001, "row 3 is Linen Cloth — re-looted at event 4 (got " .. tostring(rows[3].itemID) .. ")")

check(rows[3].quantity == 4 and rows[3].value == 40,
  "Linen Cloth stacked to x4 / 40c (got x" .. tostring(rows[3].quantity) .. " / "
    .. tostring(rows[3].value) .. ")")
check(rows[2].quantity == 2 and rows[2].value == 50,
  "Wool Cloth stacked to x2 / 50c (got x" .. tostring(rows[2].quantity) .. " / "
    .. tostring(rows[2].value) .. ")")
check(rows[1].quantity == 1 and rows[1].value == 25,
  "Vendor Trash stays a single 25c row (got x" .. tostring(rows[1].quantity) .. " / "
    .. tostring(rows[1].value) .. ")")
check(rows[3].itemName == "Linen Cloth", "the stacked row keeps the item's name")

-- ── 4: header totals unchanged; rows add up to them ───────────────────────
local sumQ, sumV = 0, 0
for _, r in ipairs(rows) do
  sumQ = sumQ + (r.quantity or 0)
  sumV = sumV + (r.value or 0)
end
check(sumQ == sess.itemCount, "stacked quantities sum to itemCount (" .. tostring(sumQ) .. ")")
check(sumV == sess.liv, "stacked values sum to liv (" .. tostring(sumV) .. ")")

local st = O.State()
check(st.itemCount == 7, "State().itemCount is the raw total (got " .. tostring(st.itemCount) .. ")")
check(st.value == 115, "State().value is the raw total (got " .. tostring(st.value) .. ")")
check(st.gph == O.GoldPerHour(), "g/h is untouched by the grouping")

-- 3 (second half): re-looting a listed item moves its stack back to the top.
clock = clock + 60
check(O.HandleLootMessage("You loot: " .. LINK[1001] .. ".") == true, "loot 7: Linen Cloth again")
rows = O.ViewRows(10)
check(#rows == 3, "still three rows after the re-loot (got " .. tostring(#rows) .. ")")
check(rows[1].itemID == 1001, "the re-looted Linen Cloth stack moved to the top (got "
  .. tostring(rows[1].itemID) .. ")")
check(rows[1].quantity == 5 and rows[1].value == 50,
  "the stack grew to x5 / 50c (got x" .. tostring(rows[1].quantity) .. " / "
    .. tostring(rows[1].value) .. ")")

-- limit applies AFTER grouping: one row means the top stack only.
local one = O.ViewRows(1)
check(#one == 1 and one[1].itemID == 1001 and one[1].quantity == 5,
  "limit keeps the top stack whole (got " .. tostring(#one) .. ")")

-- ── 5: the window paints the stacked row in the existing format ───────────
W.Open()
W.Refresh()
local topRow = W.rows and W.rows[1]
check(type(topRow) == "table", "window built at least one loot row")
check(type(topRow) == "table" and tostring(topRow._name.text):find("Linen Cloth x5", 1, true) ~= nil,
  "the stacked row renders the count suffix (got " .. tostring(topRow and topRow._name.text) .. ")")
check(type(topRow) == "table" and tostring(topRow._value.text) == O.FormatMoney(50),
  "the stacked row renders the summed value (got " .. tostring(topRow and topRow._value.text) .. ")")
check(type(W.rows[2]) == "table"
  and tostring(W.rows[2]._name.text):find("Vendor Trash", 1, true) ~= nil
  and tostring(W.rows[2]._name.text):find(" x", 1, true) == nil,
  "a single-count row keeps its plain name (got " .. tostring(W.rows[2] and W.rows[2]._name.text) .. ")")
check(type(W.itemsValue) == "table" and tostring(W.itemsValue.text) == "8",
  "header items label is the raw count (got " .. tostring(W.itemsValue and W.itemsValue.text) .. ")")

-- ── 6: summary mode still stacks, sorted by total value (desc) ────────────
local beforeSummary = O.Settings().summaryMode
O.Settings().summaryMode = true
local srows = O.ViewRows(10)
check(#srows == 3, "summary mode renders the same three stacked rows (got " .. tostring(#srows) .. ")")
check(srows[1].itemID == 1001 and srows[1].value == 50
  and srows[2].itemID == 1002 and srows[2].value == 50
  and srows[3].itemID == 1004 and srows[3].value == 25,
  "summary mode sorts by total value desc, name tiebreak (got "
    .. tostring(srows[1] and srows[1].itemID) .. "," .. tostring(srows[2] and srows[2].itemID)
    .. "," .. tostring(srows[3] and srows[3].itemID) .. ")")
O.Settings().summaryMode = beforeSummary

if failed > 0 then
  io.stderr:write("on_the_grind_loot_stack_spec: " .. tostring(failed) .. " failure(s) of "
    .. tostring(checks) .. " checks\n")
  os.exit(1)
end
print("on_the_grind_loot_stack_spec: ok (" .. tostring(checks) .. " checks)")
