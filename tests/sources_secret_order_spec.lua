-- sources_secret_order_spec.lua — a secret is screened BEFORE anything
-- compares it (H8, Jeremy, Dec 14 2026).
--
-- WHY THIS SPEC LOOKS ODD. On Forever/Midnight (16001) a secret value still
-- reports `type(v) == "number"` (or "string"), while ANY relational comparison
-- on it throws. So `type(v) ~= "number" or v <= 0` is not a guard — it is the
-- error it was meant to prevent. A spec that passes plain numbers cannot see
-- that; this one passes a table proxy whose `type` is reported as a number and
-- whose comparison therefore THROWS (`attempt to compare table with number`).
-- If a site reaches the comparison, the call raises and the check fails; if the
-- secret screen runs first, the call returns cleanly. That is the whole test.
--
-- Run from the repo root:  lua5.1 tests/sources_secret_order_spec.lua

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
UnitClass = function() return "WARRIOR", "WARRIOR" end
UnitLevel = function() return 60 end
GetAddOnMetadata = function(name, what)
  if name ~= "MightiePack" then return nil end
  if what == "Version" then return "0.4.13-dev" end
  if what == "Interface" then return "16001" end
  return nil
end
tinsert, tremove, tsort = table.insert, table.remove, table.sort
format = string.format
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
MightiePackDB = { modules = { Sources = true }, seen = { firstRun = true }, bugCount = 0 }
StatForgeDB = { ui = { scale = 1 }, firstUse = false }
ChestAdvisorDB = { role = {} }
Enum = { TooltipDataType = { Item = 0 } }
TooltipDataProcessor = { AddTooltipPostCall = function() end }

-- ── The proxies, installed BEFORE the module loads ──────────────────────
-- A proxy is a table. `type` reports it as a number (or string), and
-- `issecretvalue` says yes, exactly as the client does — but any comparison
-- against a real number raises, because a table has no order.
local proxies = {}
local realType = rawget(_G, "type")
local function proxy(kind, label)
  local v = setmetatable({}, { __tostring = function() return label end })
  proxies[v] = kind
  return v
end
local SECRET_NUM = proxy("number", "secret-number")
local SECRET_STR = proxy("string", "secret-string")
_G.issecretvalue = function(v) return proxies[v] ~= nil end
_G.type = function(v)
  local k = proxies[v]
  if k ~= nil then return k end
  return realType(v)
end

local pkg = {}
local function loadFile(path)
  if not path:match("%.lua$") then return end -- harness: skip non-.lua TOC entries (client loads .xml)
  local chunk, err = loadfile(root .. "/MightiePack/" .. path)
  assert(chunk, "loadfile " .. path .. ": " .. tostring(err))
  local ok, e = pcall(chunk, "MightiePack", pkg)
  assert(ok, "load " .. path .. ": " .. tostring(e))
end
local toc = assert(io.open(root .. "/MightiePack/MightiePack.toc", "r"))
local tocText = toc:read("*a")
toc:close()
for line in tocText:gmatch("[^\r\n]+") do
  local t = line:gsub("^%s+", ""):gsub("%s+$", "")
  if t ~= "" and not t:match("^##") then loadFile(t) end
end
check(pcall(pkg.EnableModules), "setup: enabled modules start cleanly")
local SRC = pkg.Sources
check(type(SRC) == "table", "setup: pkg.Sources exists")
if type(SRC) ~= "table" then _G.type = realType; os.exit(1) end
pkg.InCombat = function() return false end

-- Drives one call through pcall and reports whether it raised.
local function noThrow(label, fn, want)
  local ok, res = pcall(fn)
  check(ok, label .. ": must not raise (got " .. tostring(res) .. ")")
  if want ~= nil then
    check(ok and res == want, label .. ": returns " .. tostring(want)
      .. " (got " .. tostring(res) .. ")")
  end
  return ok, res
end

-- ════════════════════════════════════════════════════════════════════
-- A. THE FIVE INVERTED GUARDS.
-- ════════════════════════════════════════════════════════════════════
noThrow("A1 SRC.Item(secret)", function() return SRC.Item(SECRET_NUM) end, nil)
noThrow("A2 SRC.RequestItemData(secret)",
  function() return SRC.RequestItemData(SECRET_NUM) end, false)
noThrow("A3 SRC.Record(secret)",
  function() return SRC.Record(SECRET_NUM, "Wolf", "drop", "Elwynn") end, false)

-- A4/A5. CollectItemIDs: worn ids, bag slots and bag ids all secret.
do
  local savedWorn = rawget(_G, "GetInventoryItemID")
  local savedSlots = rawget(_G, "GetContainerNumSlots")
  local savedItem = rawget(_G, "GetContainerItemID")
  local savedNum = rawget(_G, "NUM_BAG_SLOTS")
  _G.GetInventoryItemID = function() return SECRET_NUM end
  _G.GetContainerNumSlots = function() return SECRET_NUM end
  _G.GetContainerItemID = function() return SECRET_NUM end
  _G.NUM_BAG_SLOTS = 4
  _G.C_Container = nil
  local ok, ids = noThrow("A4 SRC.CollectItemIDs(secret ids)",
    function() return SRC.CollectItemIDs() end)
  check(ok and type(ids) == "table" and #ids == 0,
    "A5. every secret id is skipped (got " .. tostring(ok and ids and #ids) .. ")")
  _G.GetInventoryItemID = savedWorn
  _G.GetContainerNumSlots = savedSlots
  _G.GetContainerItemID = savedItem
  _G.NUM_BAG_SLOTS = savedNum
end

-- ════════════════════════════════════════════════════════════════════
-- B. THE UNScreened NUMERIC RETURNS IN SRC.Item.
-- ════════════════════════════════════════════════════════════════════
do
  local savedItem = rawget(_G, "C_Item")
  _G.C_Item = {
    GetItemInfoInstant = function()
      -- after pcall's ok: 1 id, 2 itemType, 3 subtype, 4 equipLoc, 5 icon,
      -- 6 classID, 7 subclassID
      return 1234, "Armor", "Plate", "INVTYPE_CHEST", "icon", SECRET_NUM, SECRET_NUM
    end,
    GetItemInfo = function()
      -- after pcall's ok: 1 name, 2 link, 3 quality, 4 itemLevel, 5 reqLevel,
      -- 6 itemType, 7 subtype, 8 stackCount, 9 equipLoc, 10 icon, 11 sellPrice,
      -- 12 classID, 13 subclassID
      return SECRET_STR, SECRET_STR, SECRET_NUM, SECRET_NUM, SECRET_NUM,
        "Armor", "Plate", nil, "INVTYPE_CHEST", nil, SECRET_NUM, SECRET_NUM, SECRET_NUM
    end,
  }
  local ok, facts = noThrow("B1 SRC.Item(1234) with secret fields",
    function() return SRC.Item(1234) end)
  check(ok and type(facts) == "table", "B2. a facts table comes back")
  if ok and type(facts) == "table" then
    check(facts.quality == nil, "B3. a secret quality is not stored (got "
      .. tostring(facts.quality) .. ")")
    check(facts.itemLevel == nil, "B4. a secret itemLevel is not stored")
    check(facts.reqLevel == nil, "B5. a secret reqLevel is not stored")
    check(facts.sellPrice == nil, "B6. a secret sellPrice is not stored")
    check(facts.classID == nil, "B7. a secret classID is not stored")
    check(facts.subclassID == nil, "B8. a secret subclassID is not stored")
    check(facts.name == nil and facts.link == nil,
      "B9. secret name/link strings are not stored")
    check(facts.equipLoc == "INVTYPE_CHEST",
      "B10. the readable fields still come through (got "
      .. tostring(facts.equipLoc) .. ")")
  end
  _G.C_Item = savedItem
end

-- ════════════════════════════════════════════════════════════════════
-- C. SRC.LootSourceReport — the probe that /mp source calls without pcall.
-- ════════════════════════════════════════════════════════════════════
do
  local savedNum = rawget(_G, "GetNumLootItems")
  local savedLink = rawget(_G, "GetLootSlotLink")
  local savedSlot = rawget(_G, "GetLootSlotInfo")
  local savedName = rawget(_G, "GetLootSourceName")

  _G.GetNumLootItems = function() return SECRET_NUM end
  _G.GetLootSlotLink = function() return nil end
  _G.GetLootSlotInfo = function() return nil end
  local ok, rep = noThrow("C1 LootSourceReport(secret slot count)",
    function() return SRC.LootSourceReport() end)
  check(ok and type(rep) == "table" and rep.window == false,
    "C2. a secret slot count reads as no window (window="
    .. tostring(ok and rep and rep.window) .. ")")

  _G.GetNumLootItems = function() return 1 end
  _G.GetLootSourceName = function() return SECRET_STR, SECRET_STR end
  local ok2, rep2 = noThrow("C3 LootSourceReport(secret source name)",
    function() return SRC.LootSourceReport() end)
  check(ok2 and type(rep2) == "table" and rep2.window == true,
    "C4. the window is still reported")
  check(ok2 and type(rep2) == "table" and rep2.noArg == "empty",
    "C5. a secret source name reads as empty (got "
    .. tostring(ok2 and rep2 and rep2.noArg) .. ")")

  _G.GetNumLootItems = savedNum
  _G.GetLootSlotLink = savedLink
  _G.GetLootSlotInfo = savedSlot
  _G.GetLootSourceName = savedName
end

-- ── Restore the world ───────────────────────────────────────────────────
_G.type = realType
_G.issecretvalue = nil

if failed > 0 then
  io.stderr:write(tostring(failed) .. " of " .. tostring(checks) .. " check(s) failed\n")
  os.exit(1)
end
print("sources_secret_order_spec: ok (" .. tostring(checks) .. " checks)")
