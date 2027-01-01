-- on_the_grind_spec.lua — On the Grind v1: the Loot Appraiser Reloaded-style
-- farming ledger module (Modules/OnTheGrind/).
--
-- Pins:
--   1. module settings defaults, /otg slash registration, idempotent Enable;
--   2. money formatting and money-message parsing (incl. Zandalari digits);
--   3. price adapters: discovery, Auctionator, all four TSM keys, vendor,
--      junk/negative/secret answers clamped to 0, effective-source fallback;
--   4. loot pipeline: single/multi chat lines, quality filter, blacklist,
--      enchant normalisation, vendor fallback, integer-copper ledger;
--   5. session lifecycle: start / pause / resume, g/h, snapshot settings,
--      New saves history, empty sessions not saved, logout save, dedupe;
--   6. the floating window: builds, opens/closes, collapses to the strip,
--      paints the live value and loot rows, summary mode aggregates;
--   7. the event frame is wired to CHAT_MSG_LOOT, CHAT_MSG_MONEY, crafted
--      results and PLAYER_LOGOUT.
--
-- Run from the repo root:  lua5.1 tests/on_the_grind_spec.lua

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

-- ── Stubbed client: items, money, map, prices ─────────────────────────────
local LINK = {
  [1001] = "|cffffffff|Hitem:1001:0:0:0:0:0:0:0|h[Linen Cloth]|h|r",
  [1002] = "|cff1eff00|Hitem:1002:0:0:0:0:0:0:0|h[Wool Cloth]|h|r",
  [1003] = "|cff9d9d9d|Hitem:1003:0:0:0:0:0:0:0|h[Grey Junk]|h|r",
  [1004] = "|cff1eff00|Hitem:1004:0:0:0:0:0:0:0|h[Vendor Trash]|h|r",
  [1005] = "|cff0070dd|Hitem:1005:0:0:0:0:0:0:0|h[Bear Cloak]|h|r",
  [1006] = "|cff1eff00|Hitem:1006:0:0:0:0:0:0:0|h[TSM Priced]|h|r",
  [1007] = "|cffffffff|Hitem:1007:0:0:0:0:0:0:0|h[Southsea Pirate Hat]|h|r",
  [1008] = "|cff1eff00|Hitem:1008:0:0:0:0:0:0:0|h[Recruit's Cloak]|h|r",
  [20858] = "|cff0070dd|Hitem:20858:0:0:0:0:0:0:0|h[Idol of the Sage]|h|r",
}

local ITEMS = {
  [1001] = { name = "Linen Cloth", quality = 1, ilvl = 5, sell = 10 },
  [1002] = { name = "Wool Cloth", quality = 2, ilvl = 15, sell = 25 },
  [1003] = { name = "Grey Junk", quality = 0, ilvl = 1, sell = 1 },
  [1004] = { name = "Vendor Trash", quality = 2, ilvl = 10, sell = 25 },
  [1005] = { name = "Bear Cloak", quality = 3, ilvl = 20, sell = 100 },
  [1006] = { name = "TSM Priced", quality = 2, ilvl = 12, sell = 5 },
  [1007] = { name = "Southsea Pirate Hat", quality = 1, ilvl = 10, sell = 0 },
  [1008] = { name = "Recruit's Cloak", quality = 2, ilvl = 10, sell = 0 },
  [20858] = { name = "Idol of the Sage", quality = 3, ilvl = 30, sell = 500 },
}

local function itemInfo(id)
  local it = ITEMS[id]
  if not it then return nil end
  return it.name, LINK[id], it.quality, it.ilvl, 1, "Trade Goods", "Cloth",
    20, "", 134, it.sell
end
GetItemInfo = itemInfo
C_Item = { GetItemInfo = itemInfo }

C_Map.GetMapInfo = function() return { name = "Westfall" } end
GetRealZoneText = function() return "Westfall" end

local PRICES = {
  [1001] = { Auctionator = 150, DBRecent = 180, DBMarket = 200, DBMinBuyout = 160, DBRegionSaleAvg = 250 },
  [1002] = { Auctionator = 5000, DBRecent = 5200 },
  [1004] = { Auctionator = 0, DBRecent = 0 },
  [1005] = { Auctionator = 4000 },
  [1006] = { Auctionator = 0, DBRecent = 180, DBMarket = 200, DBMinBuyout = 160, DBRegionSaleAvg = 250 },
  [1008] = { Auctionator = 500 },
  [20858] = { Auctionator = 9999 },
}

Auctionator = {
  API = {
    v1 = {
      GetAuctionPriceByItemID = function(callerID, itemID)
        local pr = PRICES[itemID]
        return pr and pr.Auctionator or nil
      end,
    },
  },
}
TSM_API = {
  GetCustomPriceValue = function(key, itemString)
    local id = tonumber(tostring(itemString):match("^i:(%d+)$"))
    local pr = id and PRICES[id]
    if not pr then return nil end
    return pr[key]
  end,
}

-- Chat patterns as the client exposes them.
LOOT_ITEM_SELF = "You loot: %s."
LOOT_ITEM_SELF_MULTIPLE = "You loot: %sx%d."

-- Clock
local clock = 1700000000
time = function() return clock end

-- ── Load the module ───────────────────────────────────────────────────────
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

local T = pkg.Theme
local O = pkg.OnTheGrind
local PS = pkg.OnTheGrindPriceSources
local W = pkg.OnTheGrindWindow

check(type(T) == "table", "Theme loaded")
check(type(O) == "table", "pkg.OnTheGrind exists")
check(type(PS) == "table", "pkg.OnTheGrindPriceSources exists")
check(type(W) == "table", "pkg.OnTheGrindWindow exists")

-- ── 1. Enable, defaults, slash ────────────────────────────────────────────
local s0 = O.Settings()
check(s0.priceSource == "Auctionator", "default price source is Auctionator")
check(s0.qualityFilter == 1, "default quality filter is Common (1)")
check(s0.ignoreRandomEnchants == true, "ignoreRandomEnchants defaults on")
check(s0.trackCrafts == false, "trackCrafts defaults off")
check(s0.listRows == 8, "listRows defaults to 8")

check(O.Enable() == true, "Enable returns true")
check(SlashCmdList.ONTHEGRIND == O.Slash, "SlashCmdList.ONTHEGRIND is registered")
check(SLASH_ONTHEGRIND1 == "/otg", "SLASH_ONTHEGRIND1 is /otg")
local evFrame = O._events
check(type(evFrame) == "table", "the event frame exists")
for _, ev in ipairs({ "CHAT_MSG_LOOT", "CHAT_MSG_MONEY",
  "TRADE_SKILL_ITEM_CRAFTED_RESULT", "PLAYER_LOGOUT" }) do
  check(evFrame._registered and evFrame._registered[ev] == true,
    "event frame registers " .. ev)
end
check(O.Enable() == true and O._events == evFrame, "Enable is idempotent")

-- ── 2. Money formatting / parsing ─────────────────────────────────────────
check(O.FormatMoney(0) == "0c", "FormatMoney(0)")
check(O.FormatMoney(123) == "1s 23c", "FormatMoney(123)")
check(O.FormatMoney(12345) == "1g 23s 45c", "FormatMoney(12345)")
check(O.FormatMoney(-10000) == "-1g 0s 0c", "FormatMoney negative")
check(O.FormatMoney(nil) == "0c", "FormatMoney(nil)")

check(O.StringToMoney("You loot 2 Gold, 30 Silver, 5 Copper.") == 23005,
  "money message g/s/c parses to copper")
check(O.StringToMoney("You loot 15 Silver, 7 Copper.") == 1507,
  "money message s/c parses")
check(O.StringToMoney("You loot 42 Copper.") == 42, "money message c parses")
check(O.StringToMoney("nothing here") == 0, "money message with no digits is 0")
check(O.StringToMoney(nil) == 0, "nil money message is 0")

UnitRace = function() return "Zandalari Troll", "ZandalariTroll", 31 end
check(O.StringToMoney("You loot 1 Gold, 2 Silver, 3 Copper, 4 Copper.") == 406,
  "Zandalari digits branch (4 digits)")
UnitRace = nil

-- ── 3. Price adapters ─────────────────────────────────────────────────────
local avail = {}
for _, def in ipairs(PS.Available()) do avail[#avail + 1] = def.key end
check(#avail == 6, "all six sources available with both addons (got " .. #avail .. ")")
check(avail[1] == "Auctionator" and avail[#avail] == "VendorValue",
  "display order is Auctionator .. VendorValue")

check(PS.GetValue(1001, "Auctionator") == 150, "Auctionator value")
check(PS.GetValue(1001, "TSM_DBRecent") == 180, "TSM DBRecent value")
check(PS.GetValue(1001, "TSM_DBMarket") == 200, "TSM DBMarket value")
check(PS.GetValue(1001, "TSM_DBMinBuyout") == 160, "TSM DBMinBuyout value")
check(PS.GetValue(1001, "TSM_DBRegionSaleAvg") == 250, "TSM DBRegionSaleAvg value")
check(PS.GetValue(1001, "VendorValue") == 10, "VendorValue is the sell price")
check(PS.GetValue(9999, "Auctionator") == 0, "unknown item answers 0")
check(PS.GetValue(1001, "nonsense") == 0, "unknown source answers 0")

PRICES[1001].DBRecent = -50
check(PS.GetValue(1001, "TSM_DBRecent") == 0, "negative TSM price clamps to 0")
PRICES[1001].DBRecent = 180
PRICES[1001].DBRecent = "180"
check(PS.GetValue(1001, "TSM_DBRecent") == 180, "string price coerced to copper")
PRICES[1001].DBRecent = 180

local savedAuctionator = Auctionator
Auctionator = nil
local availNoAuc = {}
for _, def in ipairs(PS.Available()) do availNoAuc[#availNoAuc + 1] = def.key end
check(#availNoAuc == 5, "Auctionator drops out when absent (got " .. #availNoAuc .. ")")
local savedTSM = TSM_API
TSM_API = nil
local availVendor = {}
for _, def in ipairs(PS.Available()) do availVendor[#availVendor + 1] = def.key end
check(#availVendor == 1 and availVendor[1] == "VendorValue",
  "vendor is always available (got " .. #availVendor .. ")")
Auctionator = savedAuctionator
TSM_API = savedTSM

check(O.EffectiveSourceKey("Auctionator") == "Auctionator",
  "effective source keeps an available key")
check(O.EffectiveSourceKey("TSM_DBRecent") == "TSM_DBRecent",
  "effective source accepts a TSM key")
Auctionator = nil
check(O.EffectiveSourceKey("Auctionator") == "TSM_DBRecent",
  "unavailable key falls to the first available source")
Auctionator = savedAuctionator

-- ── 4. Window: builds, not-tracking state, toggle ─────────────────────────
check(W.Open() == true, "W.Open builds and shows the window")
check(W.IsShown() == true, "W.IsShown is true")
check(W.frame ~= nil, "the frame exists")
check(W.content ~= nil and W.strip ~= nil, "content and collapsed strip exist")
check(W.zone and W.zone.text == "Not tracking — press Start",
  "before a session the header says Not tracking")
W.Close()
check(W.IsShown() == false, "W.Close hides the window")
O.Slash("")
check(W.IsShown() == true, "/otg opens the window")

-- ── 5. Loot pipeline + ledger ─────────────────────────────────────────────
-- No open session: a reprice is a no-op and leaves the setting alone.
check(O.RepriceSession("TSM_DBRecent") == false,
  "reprice with no running session returns false")
check(O.GetSession() == nil and O.Settings().priceSource == "Auctionator",
  "no-session reprice leaves the setting unchanged")
clock = 1700000000
check(O.Start() == true, "Start begins a session")
check(O.IsRunning() == true, "session is running")
check(O.Start() == false, "Start is a no-op while running")
check(O.GetSession().zoneName == "Westfall", "session snapshots the zone")
check(O.GetSession().player == "Testchar-Testrealm", "session snapshots the player")
check(O.GetSession().settings.priceSource == "Auctionator", "session snapshots priceSource")

-- Single loot: Linen Cloth, Auctionator 150
local ok1 = O.HandleLootMessage("You loot: " .. LINK[1001] .. ".")
check(ok1 == true, "single loot message handled")
local sess = O.GetSession()
check(sess.liv == 150, "Linen Cloth adds 150 copper (got " .. tostring(sess.liv) .. ")")
check(sess.itemCount == 1, "item counter is 1")
check(#sess.loot == 1, "one loot entry stored")
local e1 = sess.loot[1]
check(e1.itemID == 1001, "entry itemID")
check(e1.itemName == "Linen Cloth", "entry itemName")
check(e1.unitValue == 150 and e1.value == 150, "entry unit/value in copper")
check(e1.quantity == 1, "entry quantity 1")
check(type(e1.bonusIds) == "table" and type(e1.modifiers) == "table",
  "entry carries bonusIds/modifiers arrays")
check(e1.itemLink == LINK[1001], "base link kept when no enchant")

-- Multi loot: Wool Cloth x3 at 5000 => 15000
local ok2 = O.HandleLootMessage("You loot: " .. LINK[1002] .. "x3.")
check(ok2 == true, "multi loot message handled")
sess = O.GetSession()
check(sess.liv == 15150, "multi loot adds unit*qty (got " .. tostring(sess.liv) .. ")")
check(sess.itemCount == 4, "item counter adds the quantity")
check(sess.loot[2].quantity == 3 and sess.loot[2].value == 15000,
  "multi entry qty/value")

-- Quality filter: Poor item is skipped at the default Common filter
local okPoor = O.HandleLootMessage("You loot: " .. LINK[1003] .. ".")
check(okPoor == false, "Poor item is filtered out at Common")
check(#O.GetSession().loot == 2, "filtered item adds no entry")

-- Blacklist: AQ20 idol is skipped even at Rare
local okBL = O.HandleLootMessage("You loot: " .. LINK[20858] .. ".")
check(okBL == false, "blacklisted item is skipped")

-- Vendor fallback: item with no Auctionator price uses the sell price
local okVendor = O.HandleLootMessage("You loot: " .. LINK[1004] .. ".")
check(okVendor == true, "zero-priced non-poor item falls back to vendor")
sess = O.GetSession()
local ev = sess.loot[#sess.loot]
check(ev.itemID == 1004 and ev.unitValue == 25 and ev.value == 25,
  "vendor fallback values at sell price 25 (got " .. tostring(ev.unitValue) .. ")")

-- Enchant normalisation: the looted link is replaced by the base item link
local enchanted = "|cff0070dd|Hitem:1005:0:0:0:0:0:0:0:12345|h[Bear Cloak of the Bear]|h|r"
local okEnc = O.HandleItemLooted(enchanted, 1005, 1)
check(okEnc == true, "enchanted item handled")
sess = O.GetSession()
local ee = sess.loot[#sess.loot]
check(ee.itemLink == LINK[1005], "random enchant link normalised to base link")
O.Settings().ignoreRandomEnchants = false
O.HandleItemLooted(enchanted, 1005, 1)
sess = O.GetSession()
check(sess.loot[#sess.loot].itemLink == enchanted,
  "with ignoreRandomEnchants off the looted link is kept")
O.Settings().ignoreRandomEnchants = true

-- Session snapshot keeps the price source chosen at Start
O.Settings().priceSource = "TSM_DBRecent"
O.HandleLootMessage("You loot: " .. LINK[1006] .. ".")
sess = O.GetSession()
local last = sess.loot[#sess.loot]
check(last.itemID == 1006 and last.unitValue == 5 and last.value == 5,
  "snapshot source still Auctionator; zero Auctionator price falls back to vendor 5 (got "
    .. tostring(last.unitValue) .. ")")
check(sess.settings.priceSource == "Auctionator",
  "session snapshot price source is unchanged")
O.Settings().priceSource = "Auctionator"

-- Money message adds to currencyLooted (separate from item value)
local okMoney = O.HandleMoneyMessage("You loot 1 Gold, 2 Silver, 3 Copper.")
check(okMoney == true, "money message handled")
check(O.GetSession().currencyLooted == 10203, "currencyLooted tracks the drop")
local livBefore = O.GetSession().liv

-- g/h: one hour elapsed yields gph == liv (rate >= 1)
clock = 1700000000 + 3600
check(O.Duration() == 3600, "duration is 3600 after an hour")
check(O.GoldPerHour() == livBefore, "g/h equals value for exactly one hour")

-- Pause freezes the clock and the pause is subtracted after resume
O.Pause()
check(O.IsPaused() == true, "Pause sets paused")
clock = clock + 1000
check(O.Duration() == 3600, "clock stands still while paused")
O.Resume()
check(O.IsPaused() == false, "Resume clears paused")
clock = clock + 10
check(O.Duration() == 3610, "paused time is excluded after resume (got "
  .. tostring(O.Duration()) .. ")")

-- ── 6. Window paints the live state ───────────────────────────────────────
W.Open()
W.Refresh()
check(W.zone.text:find("Westfall", 1, true) ~= nil, "zone label shows the zone")
check(W.zone.text:find(":", 1, true) ~= nil, "zone label shows the clock")
check(W.hero.text == O.FormatMoney(O.GetSession().liv),
  "hero label shows the formatted value")
check(W.gph.text == O.FormatMoney(O.GoldPerHour()) .. "/hr", "gph label")
check(W.itemsValue.text == tostring(O.GetSession().itemCount), "items label")
check(W.currencyValue.text == "1g 2s 3c", "currency label")
check(W.startBtn._label.text == "Pause", "button says Pause while running")
check(W.rows[1]._name.text:find("TSM Priced", 1, true) ~= nil,
  "newest drop is the first row (detail mode)")

-- Paused label
O.Pause()
W.Refresh()
check(W.startBtn._label.text == "Resume", "button says Resume while paused")
O.Resume()

-- Summary mode aggregates by itemID
local beforeSummary = O.Settings().summaryMode
O.Settings().summaryMode = true
local rows = O.ViewRows(10)
check(#rows < #O.GetSession().loot, "summary collapses repeated itemIDs")
check(W.modeBtn._label.text == "Detail", "mode button shows the OTHER view")
W.Refresh()
check(W.modeBtn._label.text == "Summary", "mode button names the active view")
O.Settings().summaryMode = beforeSummary
W.Refresh()

-- Collapse to the strip
O.Settings().collapsed = true
W.Refresh()
check(W.frame.height == 44, "collapsed frame height is 44 (got "
  .. tostring(W.frame.height) .. ")")
check(W.content.shown == false, "content hidden when collapsed")
check(W.strip.shown == true, "strip shown when collapsed")
check(W.stripValue.text == O.FormatMoney(O.GetSession().liv), "strip value label")
O.Settings().collapsed = false
W.Refresh()
check(W.content.shown == true, "content returns on expand")
check(W.frame.height > 44, "expanded height restored")

-- Options panel
W.ToggleOptions(true)
check(W.options ~= nil and W.options.shown == true, "options panel opens")
check(W.content.shown == false, "content hidden behind options")
check(type(W.priceDD) == "table" and type(W.qualityDD) == "table",
  "price and quality dropdowns built")
W.ToggleOptions(false)
check(W.content.shown == true, "content returns when options close")

-- ── 6b. Resize: the grip's release settles and persists the size ─────────
check(type(W.grip) == "table", "the resize grip is built")
check(W.grip.shown == true, "grip visible while expanded")
check(W.frame.width == 340, "window starts at the default width (got "
  .. tostring(W.frame.width) .. ")")
check(O.Settings().windowWidth == 340, "default width in settings")
local rowW0 = W.rows[1].width
-- A finished drag leaves the frame at the dragged size; the grip's
-- OnMouseUp calls _FinishResize to clamp, snap and persist.
W.frame:SetSize(460, W.frame.height + 23)
W._FinishResize()
check(O.Settings().windowWidth == 460, "dragged width persisted (got "
  .. tostring(O.Settings().windowWidth) .. ")")
check(W.frame.width == 460, "frame keeps the dragged width")
check(O.Settings().listRows == 9, "height snapped to whole rows, 8 -> 9 (got "
  .. tostring(O.Settings().listRows) .. ")")
check(W.rows[1].width == rowW0 + 120, "loot rows re-fit the new width")
-- Clamps: too narrow / too short and too wide / too tall both settle.
W.frame:SetSize(120, 40)
W._FinishResize()
check(O.Settings().windowWidth == 340, "width clamped at the 340 floor (got "
  .. tostring(O.Settings().windowWidth) .. ")")
check(O.Settings().listRows == 3, "rows clamped at the resize floor of 3")
W.frame:SetSize(900, 4000)
W._FinishResize()
check(O.Settings().windowWidth == 560, "width clamped at the 560 ceiling")
check(O.Settings().listRows == 10, "rows clamped at the 10 ceiling")
-- Collapsed: a width drag persists the width, the strip height and the
-- row count are untouched, and the grip hides.
O.Settings().collapsed = true
W.Refresh()
check(W.grip.shown == false, "grip hidden while collapsed")
W.frame:SetSize(500, 44)
W._FinishResize()
check(O.Settings().windowWidth == 500, "collapsed width drag persisted")
check(W.frame.height == 44, "collapsed height untouched by resize")
check(O.Settings().listRows == 10, "row count untouched while collapsed")
O.Settings().collapsed = false
O.Settings().windowWidth = 340
O.Settings().listRows = 8
W.frame:SetSize(340, W.frame.height)
W._FinishResize()
W.Refresh()
check(W.grip.shown == true, "grip back on expand")

-- Mid-drag: the periodic Refresh must not reset the height being dragged
-- (it fought the mouse twice a second in game). The grip's own scripts
-- drive the flag, exactly as the client's mouse events would.
local dragH = W.frame.height + 30
W.frame:SetSize(400, dragH)
local downFn = W.grip:GetScript("OnMouseDown")
check(type(downFn) == "function", "grip has an OnMouseDown script")
if type(downFn) == "function" then downFn(W.grip, "LeftButton") end
check(W._sizing == true, "grip press marks the sizing drag live")
W.Refresh()
check(W.frame.height == dragH,
  "Refresh leaves the dragged height alone mid-drag (got "
  .. tostring(W.frame.height) .. ", want " .. tostring(dragH) .. ")")
local upFn = W.grip:GetScript("OnMouseUp")
check(type(upFn) == "function", "grip has an OnMouseUp script")
if type(upFn) == "function" then upFn(W.grip) end
check(W._sizing == false, "grip release clears the sizing flag")
check(O.Settings().windowWidth == 400, "release persists the dragged width")
O.Settings().windowWidth = 340
O.Settings().listRows = 8
W.frame:SetSize(340, W.frame.height)
W._FinishResize()
W.Refresh()

-- ── 7. History ────────────────────────────────────────────────────────────
local hist = O.History()

-- The live checkpoint sits in the current character's slot (per-character
-- slots since the Dec 16, 2026 cross-character fix); cpNow() reads it.
local function cpNow()
  local slots = O.History().checkpoints
  if type(slots) ~= "table" then return nil end
  return slots["Testchar-Testrealm"]
end
check(type(hist.sessions) == "table" and #hist.sessions == 0, "history starts empty")
local priorLiv = O.GetSession().liv
local priorLootCount = #O.GetSession().loot
local priorQty = O.GetSession().itemCount
local priorStart = O.GetSession().start

local newSess = O.New()
check(newSess ~= nil and newSess.liv == 0, "New starts a fresh empty session")
check(#hist.sessions == 1, "New saved the previous session")
local rec = hist.sessions[1]
check(rec.id == 1 and rec.name == "Session 1", "record id/name")
check(rec.startTime == priorStart and rec.endTime == clock, "record start/end times")
check(rec.duration == 3610, "record duration excludes the pause (got "
  .. tostring(rec.duration) .. ")")
check(rec.totalValue == priorLiv, "record totalValue")
check(rec.itemCount == priorLootCount, "record itemCount = loot entries")
check(rec.totalQuantity == priorQty, "record totalQuantity = summed quantities")
check(rec.currencyLooted == 10203, "record currencyLooted")
check(rec.zoneName == "Westfall", "record zoneName")
check(rec.mapID == 1429, "record mapID")
check(rec.player == "Testchar-Testrealm", "record player")
check(rec.settings and rec.settings.priceSource == "Auctionator",
  "record settings.priceSource")
check(rec.priceSource == "Auctionator" and rec.qualityFilter == 1,
  "record flat priceSource/qualityFilter fields")
check(#rec.loot == priorLootCount, "record loot copied")
check(rec.loot[1].itemID == 1001, "record loot entry preserved")
check(hist.nextSessionID == 2, "nextSessionID advanced")

-- Empty session is NOT saved by New
O.New()
check(#hist.sessions == 1, "an empty session is not saved")

-- PLAYER_LOGOUT checkpoints the running non-empty session instead of archiving
-- it (a /reload mid-farm must not end the session).
clock = clock + 60
O.HandleLootMessage("You loot: " .. LINK[1001] .. ".")
local evOnEvent = evFrame.scripts.OnEvent
check(type(evOnEvent) == "function", "the event frame has an OnEvent script")
evOnEvent(evFrame, "CHAT_MSG_LOOT", "You loot: " .. LINK[1001] .. ".")
check(#O.GetSession().loot == 2, "CHAT_MSG_LOOT event runs the loot handler")
evOnEvent(evFrame, "CHAT_MSG_MONEY", "You loot 5 Silver.")
check(O.GetSession().currencyLooted == 500, "CHAT_MSG_MONEY event adds currency")
evOnEvent(evFrame, "PLAYER_LOGOUT")
check(#hist.sessions == 1, "PLAYER_LOGOUT does not archive the running session")
check(type(cpNow()) == "table", "PLAYER_LOGOUT writes a live checkpoint")
check(cpNow().liv == 300 and #cpNow().loot == 2,
  "checkpoint carries the running session's ledger")

-- Archiving the session saves it once and clears the live checkpoint.
local nextIdBefore = hist.nextSessionID
O.SaveSession()
check(#hist.sessions == 2, "save-to-history archives the session once")
check(hist.sessions[2].id == 2, "second session id is 2")
check(cpNow() == nil, "archive clears the live checkpoint")
local nextIdAfter = hist.nextSessionID
O.SaveSession()
check(#hist.sessions == 2, "re-save does not add a duplicate")
check(hist.sessions[2].id == 2 and hist.nextSessionID == nextIdAfter,
  "re-save keeps id and nextSessionID")

-- Crafted items only count when trackCrafts is on
local craftData = { hyperlink = LINK[1001], quantity = 2 }
O.Settings().trackCrafts = false
local beforeCraft = #O.GetSession().loot
evOnEvent(evFrame, "TRADE_SKILL_ITEM_CRAFTED_RESULT", craftData)
check(#O.GetSession().loot == beforeCraft, "crafts ignored when trackCrafts off")
O.Settings().trackCrafts = true
evOnEvent(evFrame, "TRADE_SKILL_ITEM_CRAFTED_RESULT", craftData)
local afterCraft = O.GetSession().loot
local craftEntry = afterCraft[#afterCraft]
check(#afterCraft == beforeCraft + 1 and craftEntry.source == "Profession"
  and craftEntry.quantity == 2, "crafts tracked when trackCrafts on")

-- Slash status prints a line; unknown subcommand prints usage
printed = {}
O.Slash("status")
check(#printed >= 1 and printed[#printed]:find("On the Grind:", 1, true) ~= nil,
  "/otg status prints the state line")
printed = {}
O.Slash("nonsense")
check(#printed >= 1 and printed[#printed]:find("/otg", 1, true) ~= nil,
  "unknown /otg subcommand prints usage")

-- ── 8. Live price-source switch (owner requirement: switch on the go) ─────
-- The owner's in-game test: changing Options > Price source mid-session did
-- nothing. Now the running session adopts the new source and its entries are
-- re-valued immediately; history is never rewritten.
O.Settings().priceSource = "Auctionator"
O.Settings().ignoreRandomEnchants = true
O.New() -- saves the working session, starts a fresh one
clock = clock + 100
O.HandleLootMessage("You loot: " .. LINK[1001] .. ".")
O.HandleLootMessage("You loot: " .. LINK[1002] .. "x3.")
O.HandleLootMessage("You loot: " .. LINK[1004] .. ".")
O.HandleLootMessage("You loot: " .. LINK[1006] .. ".")
O.HandleItemLooted(LINK[1001], 1001, 1, "Profession")
local sess = O.GetSession()
check(#sess.loot == 5 and sess.liv == 15330, "pre-switch session priced from Auctionator (got "
  .. tostring(sess.liv) .. ")")
check(sess.itemCount == 7, "pre-switch item count sums quantities")
local e1, e2, e3, e4, e5 = sess.loot[1], sess.loot[2], sess.loot[3], sess.loot[4], sess.loot[5]
local e2Time, e2Link, e2Name = e2.time, e2.itemLink, e2.itemName
local e5Time = e5.time

-- Freeze a history record of this session before any switching happens.
local frozen = O.SaveSession()
check(frozen ~= nil and frozen.totalValue == 15330, "history record saved before switch")
check(frozen.priceSource == "Auctionator" and frozen.loot[2].unitValue == 5000,
  "frozen record carries the Auctionator basis")

-- Drive the real Options dropdown (open the menu, click the TSM: DBRecent row).
local function pickSource(key)
  W.ToggleOptions(true)
  local dd = W.priceDD
  if type(dd) ~= "table" or type(dd.button) ~= "table" then return false end
  dd.button.scripts.OnClick(dd.button)
  for _, row in ipairs(dd.rows or {}) do
    if type(row._entry) == "table" and row._entry.value == key
      and type(row.scripts) == "table" and type(row.scripts.OnClick) == "function" then
      row.scripts.OnClick(row)
      return true
    end
  end
  return false
end
printed = {}
check(pickSource("TSM_DBRecent") == true, "Options dropdown offers TSM: DBRecent")
check(O.Settings().priceSource == "TSM_DBRecent", "dropdown writes the setting")
check(W.priceDD.button._label.text == "TSM: DBRecent", "dropdown face shows the new source")

sess = O.GetSession()
check(sess.settings.priceSource == "TSM_DBRecent",
  "running session adopts the new source")
check(e1.unitValue == 180 and e1.value == 180, "Linen Cloth repriced to DBRecent 180")
check(e2.unitValue == 5200 and e2.value == 15600,
  "Wool Cloth x3 repriced (5200 x 3 = 15600)")
check(e2.quantity == 3 and e2.time == e2Time and e2.itemLink == e2Link
  and e2.itemName == e2Name, "reprice keeps quantity, time, link and name")
check(e3.unitValue == 25 and e3.value == 25,
  "zero DBRecent price on a non-poor item falls back to vendor 25 on reprice")
check(e4.unitValue == 180 and e4.value == 180, "TSM Priced repriced to 180")
check(e5.source == "Profession" and e5.time == e5Time and e5.unitValue == 180,
  "provenance label kept while the value moves")
check(sess.liv == 16165, "liv rebuilt from the repriced entries (got "
  .. tostring(sess.liv) .. ")")
check(sess.itemCount == 7 and #sess.loot == 5,
  "reprice does not change quantities or entry count")

local note = table.concat(printed, "\n")
check(note:find("price source now TSM: DBRecent", 1, true) ~= nil,
  "chat note names the new price source")
check(note:find("session repriced", 1, true) ~= nil,
  "chat note says the session was repriced")
check(W.hero.text == O.FormatMoney(16165), "window hero repainted after reprice")

-- History is never repriced: the frozen record keeps the Auctionator numbers.
check(frozen.totalValue == 15330, "saved record totalValue unchanged by reprice")
check(frozen.loot[1].value == 150 and frozen.loot[2].unitValue == 5000
  and frozen.loot[2].value == 15000, "saved record entries unchanged by reprice")
check(frozen.priceSource == "Auctionator"
  and frozen.settings.priceSource == "Auctionator",
  "saved record keeps its price source")

-- /otg status reports the session's new source.
printed = {}
O.Slash("status")
check(#printed >= 1 and printed[#printed]:find("TSM: DBRecent", 1, true) ~= nil,
  "/otg status shows the new source")

-- Repricing while paused works and the clock stays frozen.
clock = clock + 100
O.Pause()
local pausedDuration = O.Duration()
clock = clock + 500
check(O.RepriceSession("TSM_DBMarket") == true, "reprice while paused returns true")
sess = O.GetSession()
check(sess.paused == true, "session is still paused after reprice")
check(O.Duration() == pausedDuration, "paused clock does not move during reprice")
check(sess.liv == 700, "DBMarket reprice: 200 + vendor 25x3 + vendor 25 + 200 = 700 (got "
  .. tostring(sess.liv) .. ")")
check(e2.unitValue == 25 and e2.value == 75,
  "missing DBMarket falls back to vendor per unit on reprice (25 x 3 = 75)")
O.Resume()

-- VendorValue reprice uses the sell price for every entry.
check(O.RepriceSession("VendorValue") == true, "vendor reprice returns true")
sess = O.GetSession()
check(e1.unitValue == 10 and e1.value == 10, "vendor reprice: Linen Cloth 10")
check(sess.liv == 125, "VendorValue reprice: 10+10+75+25+5 = 125 (got "
  .. tostring(sess.liv) .. ")")

-- Round-trip back to Auctionator restores the original numbers.
O.Settings().priceSource = "Auctionator"
check(O.RepriceSession("Auctionator") == true, "round-trip reprice returns true")
sess = O.GetSession()
check(sess.liv == 15330 and e2.unitValue == 5000 and e2.value == 15000,
  "round-trip restores the Auctionator ledger (got " .. tostring(sess.liv) .. ")")
check(e5.unitValue == 150 and e5.source == "Profession",
  "round-trip keeps the craft entry and its provenance")

-- RepriceSession with no argument follows O.Settings().priceSource.
O.Settings().priceSource = "TSM_DBRecent"
check(O.RepriceSession() == true, "no-arg reprice follows the setting")
check(O.GetSession().settings.priceSource == "TSM_DBRecent"
  and O.GetSession().liv == 16165, "no-arg reprice adopts the setting")
O.Settings().priceSource = "Auctionator"
O.RepriceSession("Auctionator")
check(O.GetSession().liv == 15330, "reset to Auctionator for the next test")

-- ── 9. Unsellable items (owner test: quest items counted at 0c) ───────────
-- A drop with no source price AND no vendor price is not ledger material:
-- no entry, no Items Looted, no value. A 0-vendor item that a source CAN
-- price is still recorded; a vendor-priced item is recorded as before.
O.Settings().priceSource = "Auctionator"
O.New()
clock = clock + 100
local s9 = O.GetSession()
local baseLoot, baseCount, baseLiv = #s9.loot, s9.itemCount, s9.liv
check(O.HandleLootMessage("You loot: " .. LINK[1007] .. ".") == false,
  "unsellable quest item is rejected")
s9 = O.GetSession()
check(#s9.loot == baseLoot and s9.itemCount == baseCount and s9.liv == baseLiv,
  "unsellable item adds no entry, no Items Looted, no value")

check(O.HandleLootMessage("You loot: " .. LINK[1008] .. ".") == true,
  "a 0-vendor item with a market price is still recorded")
s9 = O.GetSession()
check(#s9.loot == baseLoot + 1 and s9.loot[1].itemID == 1008
  and s9.loot[1].unitValue == 500 and s9.liv == 500, "0-vendor auctionable item recorded at its source price")
check(s9.itemCount == baseCount + 1, "0-vendor auctionable item counts in Items Looted")

check(O.HandleLootMessage("You loot: " .. LINK[1001] .. ".") == true,
  "vendor-priced item is still recorded")
s9 = O.GetSession()
check(s9.liv == 650 and s9.itemCount == baseCount + 2, "vendor-priced item keeps today's behaviour")

-- ── 10. Session survives /reload (owner test) ─────────────────────────────
W.ToggleOptions(false)
W.Open()
O.Settings().collapsed = false
O.Settings().priceSource = "Auctionator"
O.Settings().trackCrafts = false
hist = O.History()

-- An empty session writes no checkpoint, at loot or at logout.
local sessionsBefore = #hist.sessions
O.New()
check(#hist.sessions == sessionsBefore + 1, "New archives the previous session once")
check(cpNow() == nil, "a new empty session leaves no checkpoint")
check(O.CheckpointSession() == false, "checkpointing an empty session returns false")
check(cpNow() == nil, "empty session still writes no checkpoint")
evOnEvent(evFrame, "PLAYER_LOGOUT")
check(cpNow() == nil, "PLAYER_LOGOUT on an empty session leaves no checkpoint")
check(#hist.sessions == sessionsBefore + 1, "PLAYER_LOGOUT does not archive a session")

-- Build a session, switch its source, and checkpoint it.
clock = clock + 100
O.HandleLootMessage("You loot: " .. LINK[1001] .. ".")
O.HandleLootMessage("You loot: " .. LINK[1002] .. "x3.")
O.HandleLootMessage("You loot: " .. LINK[1004] .. ".")
O.HandleMoneyMessage("You loot 5 Silver.")
check(O.RepriceSession("TSM_DBRecent") == true, "switch to DBRecent before reload")
local live = O.GetSession()
check(live.liv == 15805 and live.itemCount == 5 and live.currencyLooted == 500,
  "pre-reload session totals (got " .. tostring(live.liv) .. ")")
check(live.settings.priceSource == "TSM_DBRecent", "pre-reload session source")
check(type(cpNow()) == "table" and cpNow().liv == 15805,
  "loot events checkpoint the live session")
local origStart = live.start
local origZone = live.zoneName

W.Open()
clock = clock + 60
local durBefore = O.Duration()
local gphBefore = O.GoldPerHour()
local sessionsAtLogout = #hist.sessions
evOnEvent(evFrame, "PLAYER_LOGOUT")
check(#hist.sessions == sessionsAtLogout, "PLAYER_LOGOUT checkpoints instead of archiving")
check(cpNow() ~= nil and cpNow().windowShown == true,
  "checkpoint records that the window was shown")

-- Simulate /reload: in-memory session and window gone, then a one-hour gap.
O.current = nil
W.Close()
clock = clock + 3600
check(O.Enable() == true, "Enable at load runs the restore path")
live = O.GetSession()
check(live ~= nil and O.IsRunning(), "checkpoint restored as the live session")
check(#live.loot == 3 and live.liv == 15805 and live.itemCount == 5
  and live.currencyLooted == 500, "restored loot/totals/count/currency exact")
check(live.settings.priceSource == "TSM_DBRecent", "restored price source exact")
check(live.start == origStart and live.zoneName == origZone, "restored start and zone exact")
check(live.loot[2].quantity == 3 and live.loot[2].unitValue == 5200
  and live.loot[2].value == 15600, "restored entry exact (qty, unit, value)")
check(live.loot[1].value == 180 and live.loot[3].value == 25,
  "restored entry values exact")
check(O.Duration() == durBefore, "offline gap does not advance session time (got "
  .. tostring(O.Duration()) .. " vs " .. tostring(durBefore) .. ")")
check(O.GoldPerHour() == gphBefore, "g/h unchanged by the offline gap")
check(W.IsShown() == true, "a shown window returns shown on load")
check(W.hero.text == O.FormatMoney(15805), "restored window paints the restored value")

-- The restored session runs on: the clock resumes from where it stopped.
clock = clock + 10
check(O.Duration() == durBefore + 10, "clock resumes after restore")
O.Pause()
local pausedDur = O.Duration()
clock = clock + 100
check(O.Duration() == pausedDur, "the restored session can pause")
O.Resume()
check(O.IsPaused() == false and O.Duration() == pausedDur,
  "the restored session resumes at the paused time")
clock = clock + 10
check(O.Duration() == pausedDur + 10, "time resumes ticking after resume")

-- The restored session can be repriced (handoff 1).
check(O.RepriceSession("Auctionator") == true, "the restored session reprices")
live = O.GetSession()
check(live.liv == 15175 and live.loot[2].unitValue == 5000
  and live.loot[2].value == 15000, "reprice after restore values correct (got "
  .. tostring(live.liv) .. ")")
check(cpNow() ~= nil and cpNow().liv == 15175,
  "reprice checkpoints the restored session")

-- Ending a restored session archives it once and clears the checkpoint.
local beforeEnd = #hist.sessions
local endNextId = hist.nextSessionID
O.New()
check(#hist.sessions == beforeEnd + 1, "restored session archives exactly once")
local recEnd = hist.sessions[#hist.sessions]
check(recEnd.totalValue == 15175 and recEnd.itemCount == 3
  and recEnd.totalQuantity == 5 and recEnd.currencyLooted == 500
  and recEnd.settings.priceSource == "Auctionator", "archived restored record complete")
check(recEnd.startTime == origStart, "archived restored session keeps its start time")
check(cpNow() == nil, "ending a restored session clears the checkpoint")
check(hist.nextSessionID == endNextId + 1, "archive advanced nextSessionID once")
O.current = nil
check(O.RestoreSession() == false and O.GetSession() == nil,
  "no ghost session is restored after a real end")

-- A hidden window and a paused session come back in that state too.
check(O.Start() == true, "start another session after the ghost check")
clock = clock + 100
O.HandleLootMessage("You loot: " .. LINK[1001] .. ".")
O.Pause()
clock = clock + 50
local hiddenPausedDur = O.Duration()
W.Close()
local beforeHidden = #hist.sessions
evOnEvent(evFrame, "PLAYER_LOGOUT")
check(#hist.sessions == beforeHidden, "logout of a paused session archives nothing")
check(cpNow() ~= nil and cpNow().windowShown == false
  and cpNow().paused == true, "checkpoint records hidden window and paused state")
O.current = nil
clock = clock + 7200
O.Enable()
check(O.IsRunning() == true and O.IsPaused() == true,
  "paused session restored as paused")
check(O.Duration() == hiddenPausedDur, "paused restored session stays frozen across the gap")
check(W.IsShown() == false, "a hidden window stays hidden on load")
O.Resume()
check(O.Duration() == hiddenPausedDur, "resume after reload excludes the offline gap")
clock = clock + 10
check(O.Duration() == hiddenPausedDur + 10, "clock runs again after resume")
O.New()
check(cpNow() == nil, "hidden-window session ended, checkpoint cleared")

-- ── 11. A checkpoint never crosses characters (owner find, Dec 16, 2026) ──
-- OnTheGrindDB is account-wide: the pre-fix single slot restored a
-- hunter's farming session on the paladin who logged in next. Slots are
-- keyed by the session's stamped player label.
O.HandleLootMessage("You loot: " .. LINK[1001] .. ".")
check(cpNow() ~= nil and cpNow().player == "Testchar-Testrealm",
  "checkpoint is stamped and slotted for its owner")
local ownerLiv = O.GetSession().liv

local realGetUnitName = GetUnitName
GetUnitName = function() return "Otherchar" end
O.current = nil
check(O.RestoreSession() == false,
  "another character does not inherit the session")
check(O.GetSession() == nil, "no live session appears on the other character")
check(cpNow() ~= nil, "the owner's checkpoint survives the other login")
check(O.CheckpointSession() == false,
  "an empty checkpoint attempt on the other character writes nothing")
check(cpNow() ~= nil,
  "the owner's checkpoint survives the other character's logout too")
GetUnitName = realGetUnitName

check(O.RestoreSession() == true, "the owner still gets their session back")
check(O.GetSession() ~= nil and O.GetSession().liv == ownerLiv,
  "the restored session is the owner's, exact")
O.New()
check(cpNow() == nil, "ending the session clears the owner's slot")

-- Legacy migration: a pre-fix single-slot checkpoint (hist.current) is
-- adopted into its stamped owner's slot — never restored for anyone else.
O.current = nil
hist.current = { start = 12345, loot = {}, liv = 100,
  player = "Testchar-Testrealm", settings = {}, checkpointAt = clock }
GetUnitName = function() return "Otherchar" end
check(O.RestoreSession() == false,
  "a legacy checkpoint is not restored for another character")
GetUnitName = realGetUnitName
check(hist.current == nil, "the legacy slot is consumed by migration")
check(cpNow() ~= nil and cpNow().liv == 100,
  "the legacy checkpoint is adopted into its owner's slot")
check(O.RestoreSession() == true,
  "the adopted legacy checkpoint restores for its owner")
O.New()
check(cpNow() == nil, "the adopted session ends and clears cleanly")

-- ── 12. B4-38 / B4-39 / B4-40: clock fallback, NaN nextSessionID, currencyWords, same-second SaveSession ──
do
  -- B4-39: NaN and +huge nextSessionID rebuild cleanly past surviving max id
  OnTheGrindDB = { dbVersion = 1, sessions = { { id = 42 } }, nextSessionID = 0 / 0 }
  local hNan = O.History()
  check(hNan.nextSessionID == 43, "B4-39: NaN nextSessionID rebuilds to max(id)+1 (got " .. tostring(hNan.nextSessionID) .. ")")
  OnTheGrindDB = { dbVersion = 1, sessions = { { id = 19 } }, nextSessionID = math.huge }
  local hHuge = O.History()
  check(hHuge.nextSessionID == 20, "B4-39: +huge nextSessionID rebuilds to max(id)+1 (got " .. tostring(hHuge.nextSessionID) .. ")")

  -- B4-40a: currencyWords preserves surrounding text outside |4sing:plur;
  local savedGoldFmt = rawget(_G, "GOLD_AMOUNT")
  rawset(_G, "GOLD_AMOUNT", "%d |4piece:pieces; of gold")
  local parsedGold = O.StringToMoney("You loot 3 pieces of gold.")
  rawset(_G, "GOLD_AMOUNT", savedGoldFmt)
  check(parsedGold == 30000, "B4-40: currencyWords expands |4sing:plur; in-place preserving outer text (got " .. tostring(parsedGold) .. ")")

  -- B4-40b: two distinct sessions started in the same second do not collide
  OnTheGrindDB = { dbVersion = 1, sessions = {}, nextSessionID = 1 }
  O.current = nil
  local sameTs = 555000
  clock = sameTs
  O.Start()
  O.HandleLootMessage("You loot: " .. LINK[1001] .. ".")
  local rec1 = O.SaveSession()
  O.New() -- starts session 2 at the exact same timestamp
  O.HandleLootMessage("You loot: " .. LINK[1001] .. ".")
  local rec2 = O.SaveSession()
  check(rec1 and rec2 and rec1.id ~= rec2.id and #O.History().sessions == 2,
    "B4-40: two distinct sessions started in the same second save as distinct records")
  -- Re-saving session 2 updates in place (no duplicate)
  O.SaveSession()
  check(#O.History().sessions == 2, "B4-40: re-saving same session still updates in place")

  -- B4-38: clock fallback returns 0 when time and os are absent
  local savedTime, savedOs = rawget(_G, "time"), rawget(_G, "os")
  rawset(_G, "time", nil)
  rawset(_G, "os", nil)
  O.current = nil
  O.Start()
  local zeroStart = O.GetSession() and O.GetSession().start
  rawset(_G, "time", savedTime)
  rawset(_G, "os", savedOs)
  check(zeroStart == 0, "B4-38: OnTheGrind clock fallback returns 0 without time/os (got " .. tostring(zeroStart) .. ")")
  O.current = nil
end

if failed == 0 then
  print(("on_the_grind_spec: ok (%d checks)"):format(checks))
else
  print(("on_the_grind_spec: %d failure(s) of %d checks"):format(failed, checks))
  os.exit(1)
end
