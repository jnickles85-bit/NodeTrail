-- audit_batch_d_on_the_grind_spec.lua — Behavioural tests for Batch D
-- (OnTheGrind: G-01 secret guards, G-02 denomination currency parsing,
-- G-03 cold cache / live qualityFilter / coin-only sessions,
-- G-04 SetResizeBounds probe, G-05 hygiene).
--
-- Run from the repo root:  lua5.1 tests/audit_batch_d_on_the_grind_spec.lua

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

-- Secret-value simulator: values registered in `secretValues` cause
-- issecretvalue(v) == true while keeping their Lua type ("string"/"table"/etc.).
local secretValues = {}
issecretvalue = function(v)
  return secretValues[v] == true
end

local LINK = {
  [1001] = "|cffffffff|Hitem:1001:0:0:0:0:0:0:0|h[Linen Cloth]|h|r",
  [1002] = "|cff1eff00|Hitem:1002:0:0:0:0:0:0:0|h[Wool Cloth]|h|r",
  [1003] = "|cff9d9d9d|Hitem:1003:0:0:0:0:0:0:0|h[Grey Junk]|h|r",
  [1005] = "|cff0070dd|Hitem:1005:0:0:0:0:0:0:0|h[Bear Cloak]|h|r",
  -- Cold-cache items (not in ITEMS table unless explicitly added)
  [2000] = "|cff9d9d9d|Hitem:2000:0:0:0:0:0:0:0|h[Cold Poor]|h|r",
  [2001] = "|cffffffff|Hitem:2001:0:0:0:0:0:0:0|h[Cold Common]|h|r",
  [2002] = "|cff1eff00|Hitem:2002:0:0:0:0:0:0:0|h[Cold Uncommon]|h|r",
  [2003] = "|cff0070dd|Hitem:2003:0:0:0:0:0:0:0|h[Cold Rare]|h|r",
  [2004] = "|cffa335ee|Hitem:2004:0:0:0:0:0:0:0|h[Cold Epic]|h|r",
  [2005] = "|cffff8000|Hitem:2005:0:0:0:0:0:0:0|h[Cold Legendary]|h|r",
  [2006] = "|cffe6cc80|Hitem:2006:0:0:0:0:0:0:0|h[Cold Artifact]|h|r",
  [2007] = "|Hitem:2007:0:0:0:0:0:0:0|h[No Color Item]|h|r",
}

local ITEMS = {
  [1001] = { name = "Linen Cloth", quality = 1, ilvl = 5, sell = 10 },
  [1002] = { name = "Wool Cloth", quality = 2, ilvl = 15, sell = 25 },
  [1003] = { name = "Grey Junk", quality = 0, ilvl = 1, sell = 1 },
  [1005] = { name = "Bear Cloak", quality = 3, ilvl = 20, sell = 100 },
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
  [1001] = { Auctionator = 150 },
  [1002] = { Auctionator = 500 },
  [1003] = { Auctionator = 1 },
  [1005] = { Auctionator = 4000 },
  [2000] = { Auctionator = 50 },
  [2001] = { Auctionator = 100 },
  [2002] = { Auctionator = 250 },
  [2003] = { Auctionator = 5000 },
  [2004] = { Auctionator = 12000 },
  [2005] = { Auctionator = 50000 },
  [2006] = { Auctionator = 80000 },
  [2007] = { Auctionator = 3000 },
}

Auctionator = {
  API = {
    v1 = {
      GetAuctionPriceByItemID = function(_, itemID)
        local pr = PRICES[itemID]
        return pr and pr.Auctionator or nil
      end,
    },
  },
}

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
O.Enable()

-- ── G-01: Secret-string guards ───────────────────────────────────────────
O.Start()
local s1 = O.GetSession()
local secretLoot = "You loot: " .. LINK[1001] .. "."
secretValues[secretLoot] = true
local okSL, resSL = pcall(O.HandleLootMessage, secretLoot)
check(okSL == true and resSL == false,
  "G-01: HandleLootMessage returns false cleanly on secret string")
check(#s1.loot == 0, "G-01: secret loot message adds no entry")

local secretMoney = "You loot 5 Gold."
secretValues[secretMoney] = true
local okSM, resSM = pcall(O.HandleMoneyMessage, secretMoney)
check(okSM == true and resSM == false,
  "G-01: HandleMoneyMessage returns false cleanly on secret string")
check(s1.currencyLooted == 0, "G-01: secret money message adds no currency")

check(O.HandleLootMessage(12345) == false, "G-01: non-string loot message returns false")
check(O.HandleMoneyMessage(12345) == false, "G-01: non-string money message returns false")

O.Settings().trackCrafts = true
local evOnEvent = O._events.scripts.OnEvent
local secretCraftTable = { hyperlink = LINK[1001], quantity = 2 }
secretValues[secretCraftTable] = true
local okCT = pcall(evOnEvent, O._events, "TRADE_SKILL_ITEM_CRAFTED_RESULT", secretCraftTable)
check(okCT == true and #s1.loot == 0,
  "G-01: secret TRADE_SKILL_ITEM_CRAFTED_RESULT arg1 is ignored without error")

local secretLink = "|cffffffff|Hitem:1001:0:0:0:0:0:0:0|h[Secret Cloth]|h|r"
secretValues[secretLink] = true
local okCL = pcall(evOnEvent, O._events, "TRADE_SKILL_ITEM_CRAFTED_RESULT",
  { hyperlink = secretLink, quantity = 1 })
check(okCL == true and #s1.loot == 0,
  "G-01: secret crafted hyperlink is ignored without error")

local secretQty = "3"
secretValues[secretQty] = true
local okCQ = pcall(evOnEvent, O._events, "TRADE_SKILL_ITEM_CRAFTED_RESULT",
  { hyperlink = LINK[1001], quantity = secretQty })
check(okCQ == true and #s1.loot == 0,
  "G-01: secret crafted quantity is ignored without error")
O.Settings().trackCrafts = false
secretValues = {}

-- ── G-02: 2-part currency parsing by denomination word ───────────────────
check(O.StringToMoney("1 Gold, 50 Copper") == 10050,
  "G-02: '1 Gold, 50 Copper' -> 10050 (got " .. tostring(O.StringToMoney("1 Gold, 50 Copper")) .. ")")
check(O.StringToMoney("You loot 1 Gold, 50 Copper.") == 10050,
  "G-02: 'You loot 1 Gold, 50 Copper.' -> 10050")
check(O.StringToMoney("2 Gold, 30 Silver") == 23000,
  "G-02: '2 Gold, 30 Silver' -> 23000 (got " .. tostring(O.StringToMoney("2 Gold, 30 Silver")) .. ")")
check(O.StringToMoney("1 Gold, 2 Silver, 3 Copper") == 10203,
  "G-02: '1 Gold, 2 Silver, 3 Copper' -> 10203")
check(O.StringToMoney("45 Silver, 12 Copper") == 4512,
  "G-02: '45 Silver, 12 Copper' -> 4512")
check(O.StringToMoney("99 Copper") == 99,
  "G-02: '99 Copper' -> 99")
check(O.StringToMoney("1 gold, 50 copper") == 10050,
  "G-02: case-insensitive '1 gold, 50 copper' -> 10050")
check(O.StringToMoney("You loot 3 Gold.") == 30000,
  "G-02: single denomination '3 Gold' -> 30000")
check(O.StringToMoney("You loot 7 Silver.") == 700,
  "G-02: single denomination '7 Silver' -> 700")

-- Localized GOLD_AMOUNT / SILVER_AMOUNT / COPPER_AMOUNT support
GOLD_AMOUNT = "%d Or"
SILVER_AMOUNT = "%d Argent"
COPPER_AMOUNT = "%d Cuivre"
check(O.StringToMoney("Vous recevez 2 Or, 15 Cuivre.") == 20015,
  "G-02: localized Gold+Copper -> 20015 (got "
  .. tostring(O.StringToMoney("Vous recevez 2 Or, 15 Cuivre.")) .. ")")
check(O.StringToMoney("Vous recevez 1 Or, 20 Argent.") == 12000,
  "G-02: localized Gold+Silver -> 12000 (got "
  .. tostring(O.StringToMoney("Vous recevez 1 Or, 20 Argent.")) .. ")")
GOLD_AMOUNT, SILVER_AMOUNT, COPPER_AMOUNT = nil, nil, nil

-- Zandalari raceID 31 preserved
UnitRace = function() return "Zandalari Troll", "ZandalariTroll", 31 end
check(O.StringToMoney("You loot 1 Gold, 2 Silver, 3 Copper, 4 Copper.") == 406,
  "G-02: Zandalari raceID 31 branch preserved")
UnitRace = nil

-- ── G-03a: Cold item cache drops ─────────────────────────────────────────
local function lastLoot()
  local s = O.GetSession()
  if not s or not s.loot or #s.loot == 0 then return nil end
  return s.loot[#s.loot]
end

O.New()
O.Settings().qualityFilter = 2 -- Uncommon+
check(O.HandleLootMessage("You loot: " .. LINK[2003] .. ".") == true,
  "G-03a: uncached Rare item is NOT dropped at Uncommon filter")
local coldRare = lastLoot()
check(coldRare ~= nil and coldRare.quality == 3 and coldRare.value == 5000,
  "G-03a: uncached Rare infers quality 3 from |cff0070dd")

check(O.HandleLootMessage("You loot: " .. LINK[2004] .. ".") == true,
  "G-03a: uncached Epic item is accepted")
check(lastLoot() ~= nil and lastLoot().quality == 4,
  "G-03a: uncached Epic infers quality 4 from |cffa335ee")

check(O.HandleLootMessage("You loot: " .. LINK[2005] .. ".") == true
  and lastLoot() ~= nil and lastLoot().quality == 5,
  "G-03a: uncached Legendary infers quality 5 from |cffff8000")

check(O.HandleLootMessage("You loot: " .. LINK[2006] .. ".") == true
  and lastLoot() ~= nil and lastLoot().quality == 6,
  "G-03a: uncached Artifact infers quality 6 from |cffe6cc80")

check(O.HandleLootMessage("You loot: " .. LINK[2002] .. ".") == true
  and lastLoot() ~= nil and lastLoot().quality == 2,
  "G-03a: uncached Uncommon infers quality 2 from |cff1eff00")

check(O.HandleLootMessage("You loot: " .. LINK[2001] .. ".") == false,
  "G-03a: uncached Common (|cffffffff -> 1) is filtered at Uncommon filter")

O.Settings().qualityFilter = 1
check(O.HandleLootMessage("You loot: " .. LINK[2000] .. ".") == false,
  "G-03a: uncached Poor (|cff9d9d9d -> 0) is filtered at Common filter")

-- C_Item.GetItemQualityByID fallback when link has no color code
C_Item.GetItemQualityByID = function(id)
  if id == 2007 then return 4 end
  return nil
end
O.Settings().qualityFilter = 3
check(O.HandleLootMessage("You loot: " .. LINK[2007] .. ".") == true,
  "G-03a: C_Item.GetItemQualityByID infers quality when link has no color")
check(lastLoot() ~= nil and lastLoot().quality == 4,
  "G-03a: inferred quality from GetItemQualityByID stored on entry")
C_Item.GetItemQualityByID = nil

-- ── G-03b: Mid-session quality filter change ─────────────────────────────
O.New()
O.Settings().qualityFilter = 3 -- Rare
check(O.HandleLootMessage("You loot: " .. LINK[1002] .. ".") == false,
  "G-03b: Uncommon item blocked when session starts at Rare filter")

-- Lower filter mid-session via O.Settings()
O.Settings().qualityFilter = 2 -- Uncommon
check(O.HandleLootMessage("You loot: " .. LINK[1002] .. ".") == true,
  "G-03b: lowering qualityFilter mid-session admits Uncommon immediately")

-- Raise filter mid-session via Options dropdown
W.Open()
W.ToggleOptions(true)
local qdd = W.qualityDD
qdd.button.scripts.OnClick(qdd.button)
local pickedRare = false
for _, row in ipairs(qdd.rows or {}) do
  if type(row._entry) == "table" and row._entry.value == 3 then
    row.scripts.OnClick(row)
    pickedRare = true
    break
  end
end
check(pickedRare == true, "G-03b: Options quality dropdown has Rare option")
check(O.HandleLootMessage("You loot: " .. LINK[1002] .. ".") == false,
  "G-03b: raising qualityFilter via Options dropdown takes effect immediately")
check(O.GetSession().settings.qualityFilter == 3,
  "G-03b: session settings qualityFilter stays synced when changed in Options")
W.ToggleOptions(false)

-- ── G-03c: Coin-only sessions ────────────────────────────────────────────
O.Settings().qualityFilter = 1
clock = clock + 100
O.New()
local beforeHist = #O.History().sessions
check(O.HandleMoneyMessage("You loot 2 Gold, 50 Copper.") == true,
  "G-03c: coin-only money loot handled")
check(O.GetSession().currencyLooted == 20050 and #O.GetSession().loot == 0,
  "G-03c: session has 0 items and 20050 currencyLooted")
check(O.CheckpointSession() == true,
  "G-03c: CheckpointSession preserves coin-only session")
local cpSlots = O.History().checkpoints
local cp = cpSlots and cpSlots["Testchar-Testrealm"]
check(type(cp) == "table" and cp.currencyLooted == 20050,
  "G-03c: checkpoint stores coin-only currencyLooted")

local savedCoin = O.SaveSession()
check(type(savedCoin) == "table" and savedCoin.currencyLooted == 20050,
  "G-03c: SaveSession saves coin-only session instead of discarding")
check(#O.History().sessions == beforeHist + 1,
  "G-03c: history count increased for coin-only session")

-- ── G-04: Safe SetResizeBounds probe ─────────────────────────────────────
-- Test modern client frame with SetResizeBounds (and no SetMinResize/SetMaxResize)
local realCreateFrame = CreateFrame
local resizeBoundsCalledWith = nil
local minResizeCalled = false
W.frame = nil
CreateFrame = function(kind, name, parent, template)
  local f = realCreateFrame(kind, name, parent, template)
  if name == "MightiePackOnTheGrind" then
    f.SetMinResize = nil
    f.SetMaxResize = nil
    f.SetResizeBounds = function(self, minW, minH, maxW, maxH)
      resizeBoundsCalledWith = { minW, minH, maxW, maxH }
    end
  end
  return f
end
local okModern = pcall(W._Ensure)
check(okModern == true and type(W.frame) == "table",
  "G-04: W._Ensure succeeds with modern SetResizeBounds-only frame")
check(type(resizeBoundsCalledWith) == "table"
  and resizeBoundsCalledWith[1] == 340 and resizeBoundsCalledWith[3] == 560
  and resizeBoundsCalledWith[2] < resizeBoundsCalledWith[4],
  "G-04: SetResizeBounds called with (minW, minH, maxW, maxH)")

-- Test legacy client frame without SetResizeBounds
W.frame = nil
CreateFrame = function(kind, name, parent, template)
  local f = realCreateFrame(kind, name, parent, template)
  if name == "MightiePackOnTheGrind" then
    f.SetResizeBounds = nil
    f.SetMinResize = function() minResizeCalled = true end
  end
  return f
end
local okLegacy = pcall(W._Ensure)
check(okLegacy == true and minResizeCalled == true,
  "G-04: W._Ensure falls back to SetMinResize/SetMaxResize on legacy frame")
CreateFrame = realCreateFrame
-- Rebuild clean window frame for G-05
W.frame = nil
W.Open()

-- ── G-05: Hygiene ────────────────────────────────────────────────────────
-- 1. Escape Lua pattern magic characters in LOOT_ITEM_SELF*
local savedSingle, savedMulti = LOOT_ITEM_SELF, LOOT_ITEM_SELF_MULTIPLE
LOOT_ITEM_SELF = "Loot (self): %s - [ok]."
LOOT_ITEM_SELF_MULTIPLE = "Loot (self): %s (x%d) - [ok]."
clock = clock + 100
O.New()
local okMagic1 = pcall(O.HandleLootMessage, "Loot (self): " .. LINK[1001] .. " - [ok].")
check(okMagic1 == true and #O.GetSession().loot == 1,
  "G-05: LOOT_ITEM_SELF with pattern magic chars ()-.[] matches cleanly")
local okMagic2 = pcall(O.HandleLootMessage, "Loot (self): " .. LINK[1002] .. " (x4) - [ok].")
check(okMagic2 == true and #O.GetSession().loot == 2
  and O.GetSession().loot[2].quantity == 4,
  "G-05: LOOT_ITEM_SELF_MULTIPLE with pattern magic chars matches cleanly")
LOOT_ITEM_SELF, LOOT_ITEM_SELF_MULTIPLE = savedSingle, savedMulti

-- 2. Window onUpdate: skips Refresh when idle or options open; clears _sizing on OnHide
local origRefresh = W.Refresh
local refreshCalls = 0
W.Refresh = function(...)
  refreshCalls = refreshCalls + 1
  return origRefresh(...)
end

local onUpdateFn = W.frame.scripts.OnUpdate
check(type(onUpdateFn) == "function", "G-05: frame has OnUpdate script")

-- Idle (no session) -> onUpdate skips Refresh
O.current = nil
W._optionsOpen = false
W._elapsed = 0
refreshCalls = 0
onUpdateFn(W.frame, 0.6)
check(refreshCalls == 0,
  "G-05: onUpdate skips W.Refresh when no session is running or paused")

-- Running with options open -> onUpdate skips Refresh
O.Start()
W.ToggleOptions(true)
W._elapsed = 0
refreshCalls = 0
onUpdateFn(W.frame, 0.6)
check(refreshCalls == 0,
  "G-05: onUpdate skips W.Refresh while options panel is open")

-- Running with options closed -> onUpdate runs Refresh
W.ToggleOptions(false)
W._elapsed = 0
refreshCalls = 0
onUpdateFn(W.frame, 0.6)
check(refreshCalls == 1,
  "G-05: onUpdate calls W.Refresh while running and options closed")
W.Refresh = origRefresh

-- OnHide clears W._sizing
local onHideFn = W.frame.scripts.OnHide
check(type(onHideFn) == "function", "G-05: frame has OnHide script")
W._sizing = true
W.Close()
check(W._sizing == nil, "G-05: OnHide clears W._sizing to nil")

-- 3. Summary mode hover tooltips
W.Open()
O.HandleLootMessage("You loot: " .. LINK[1001] .. ".")
O.HandleLootMessage("You loot: " .. LINK[1001] .. ".")
O.Settings().summaryMode = true
W.Refresh()
check(W.rows[1]._link == LINK[1001],
  "G-05: summary mode row binds _link to itemLink for hover tooltip (got "
  .. tostring(W.rows[1]._link) .. ", loot=" .. tostring(#O.GetSession().loot)
  .. ", summary=" .. tostring(O.Settings().summaryMode) .. ")")
local tipSetLink = nil
GameTooltip = {
  SetOwner = function() end,
  SetHyperlink = function(_, link) tipSetLink = link end,
  Show = function() end,
  Hide = function() end,
}
local rowOnEnter = W.rows[1].scripts.OnEnter
if type(rowOnEnter) == "function" then rowOnEnter(W.rows[1]) end
check(tipSetLink == LINK[1001],
  "G-05: summary row OnEnter shows tooltip for itemLink")
O.Settings().summaryMode = false

-- 4. Corrupt OnTheGrindDB recovery notice routed via say()
printed = {}
OnTheGrindDB = "not-a-table"
local recoveredHist = O.History()
check(type(recoveredHist) == "table" and recoveredHist._corrupt == "not-a-table",
  "G-05: corrupt OnTheGrindDB recovered and stashed in _corrupt")
local histNote = table.concat(printed, "\n")
check(histNote:find("OnTheGrindDB", 1, true) ~= nil,
  "G-05: corrupt OnTheGrindDB recovery emits notice via say()")

if failed == 0 then
  print(("audit_batch_d_on_the_grind_spec: ok (%d checks)"):format(checks))
else
  print(("audit_batch_d_on_the_grind_spec: %d failure(s) of %d checks"):format(failed, checks))
  os.exit(1)
end
