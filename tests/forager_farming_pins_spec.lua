-- forager_farming_pins_spec.lua — the Dec 2 farming-pin sourcing pass:
-- floor pins for farmed drops (design §7.3 / R6, Fork 6).
--
-- What this pins, and why each is a fact rather than a restatement:
--
--   1. A CLOTH ZONE WITH A SOURCED FLOOR PIN MARKS. Wool Cloth's
--      Redridge row, clicked with no recorded find, drops the waypoint
--      on the Blackrock camp's sourced coordinates (0.682, 0.549) —
--      the click Jeremy found empty-handed in game.
--   2. A RECORDED FIND STILL WINS. With a Wool find recorded in
--      Redridge, the same click drops the waypoint on the player's
--      own spot, never the floor pin.
--   3. HERBS ARE UNCHANGED. An herb zone with a recorded find drops
--      the waypoint on the find (today's behaviour); an herb zone
--      without one opens the map with NO waypoint — herbs never gain
--      a floor pin (Fork 6: nodes are findable in game).
--   4. AN UNSOURCED CLOTH ZONE MARKS NOTHING. Runecloth's Blasted
--      Lands row (Dreadmaul Hold is named, but no source states its
--      coordinates) opens the map with no waypoint.
--   5. THE PANEL SAYS WHICH KIND OF MARK. A pinned area answers as
--      "Farming area: <label>"; an unpinned one keeps "Farm:".
--   6. FORK 6 IN THE DATA. No herb or ore material carries a pinned
--      area, and every pinned coordinate sits inside the zone map.
--
-- Fails on unmodified main: no floor pin exists there (FG.FloorPin is
-- absent, no area carries coordinates, and the Westfall/Redridge
-- clicks drop nothing).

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

-- ── The client surfaces the click path touches ─────────────────────────
local mapCalls = { shown = 0, mapID = nil, waypoints = {} }
WorldMapFrame = {
  Show = function() mapCalls.shown = mapCalls.shown + 1 end,
  SetMapID = function(_, id) mapCalls.mapID = id end,
}
UiMapPoint = {
  CreateFromCoordinates = function(id, x, y)
    return { uiMapID = id, position = { x = x, y = y } }
  end,
}
C_Map.GetPlayerMapPosition = function() return { GetXY = function() return 0.40, 0.60 end } end
C_Map.SetUserWaypoint = function(p) mapCalls.waypoints[#mapCalls.waypoints + 1] = p end
GetRealZoneText = function() return "Elwynn Forest" end
GetSubZoneText = function() return "" end

local pkg = {}
local function loadFile(path)
  local chunk, err = loadfile(root .. "/MightiePack/" .. path)
  check(chunk ~= nil, "loadfile " .. path .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. path .. ": " .. tostring(e))
end

loadFile("Theme.lua")
loadFile("Modules/Forager/Data.lua")
loadFile("Modules/Forager/Core.lua")

local T = pkg.Theme
local FG = pkg.Forager
local D = pkg.ForagerData
check(type(FG) == "table" and type(D) == "table", "the Forager module loaded")

local host = C.NewFrame("Frame", nil, UIParent)
host:SetSize(928, 576)
pkg.Window = {
  UI = T,
  hosts = { forager = host },
  MODULE_OFF_TEXT = { forager = "Forager is off." },
  OnSelect = function() end,
}
pkg.IsModuleEnabled = function() return true end
loadFile("Window/ForagerTab.lua")
local TAB = pkg.Window.ForagerTab
check(type(TAB) == "table", "the Forager tab registered")

ForagerDB = nil
FG._profs = { Herbalism = 100, ["First Aid"] = 100, Skinning = 100 }

-- ── FG.FloorPin, the unit ──────────────────────────────────────────────
check(type(FG.FloorPin) == "function", "FG.FloorPin exists")
if type(FG.FloorPin) == "function" then
  local pin = FG.FloorPin("Wool Cloth", "Redridge Mountains")
  check(type(pin) == "table" and pin.x == 0.682 and pin.y == 0.549
    and pin.label == "Blackrock orc camps",
    "Wool's Redridge floor pin is the Blackrock camp at its sourced coordinates")
  check(FG.FloorPin("Peacebloom", "Westfall") == nil,
    "an herb has no floor pin, ever (Fork 6)")
  check(FG.FloorPin("Copper Ore", "Elwynn Forest") == nil,
    "an ore has no floor pin, ever (Fork 6)")
  check(FG.FloorPin("Runecloth", "Blasted Lands") == nil,
    "a named camp without stated coordinates yields no floor pin")
  check(FG.FloorPin("Medium Leather", "Thousand Needles") ~= nil,
    "a pinned second area wins over an unpinned first one for the same zone")
  local tn = FG.FloorPin("Medium Leather", "Thousand Needles")
  check(type(tn) == "table" and tn.x == 0.31 and tn.y == 0.36,
    "the Thousand Needles pin is the hyena camp's, not the tortoises'")
end

-- ── The click path ─────────────────────────────────────────────────────
local w = nil
local function render(material)
  FG.SelectMaterial(material)
  check(TAB.Render() == true, "the tab renders for " .. material)
  w = TAB.widgets
end
local function zoneButton(needle)
  if type(w) ~= "table" or type(w.zoneRows) ~= "table" then return nil end
  for _, btn in ipairs(w.zoneRows) do
    if type(btn) == "table" and btn:IsShown() and type(btn.label) == "table"
      and type(btn.label.GetText) == "function"
      and (btn.label:GetText() or ""):find(needle, 1, true) then
      return btn
    end
  end
  return nil
end
local function click(btn)
  local fn = type(btn) == "table" and type(btn.GetScript) == "function"
    and btn:GetScript("OnClick") or nil
  check(type(fn) == "function", "the zone row carries an OnClick")
  if type(fn) == "function" then pcall(fn, btn) end
end
local function lastWaypoint()
  return mapCalls.waypoints[#mapCalls.waypoints]
end

-- 1. Cloth + floor pin, no recorded find: the waypoint lands on the pin.
render("Wool Cloth")
local redridge = zoneButton("Redridge Mountains")
check(redridge ~= nil, "the Redridge row renders as a button")
if redridge then
  local before = #mapCalls.waypoints
  click(redridge)
  check(mapCalls.mapID == 1433, "the map opens at Redridge Mountains (1433)")
  check(#mapCalls.waypoints == before + 1,
    "with no recorded find, the floor pin drops exactly one waypoint")
  local wp = lastWaypoint()
  check(type(wp) == "table" and wp.uiMapID == 1433
    and type(wp.position) == "table"
    and wp.position.x == 0.682 and wp.position.y == 0.549,
    "the waypoint sits on the farming area (0.682, 0.549), not nowhere")
end

-- 2. A recorded find overrides the floor pin.
FG.RecordFind("Wool Cloth", { zone = "Redridge Mountains", sub = "Lakeshire", x = 0.30, y = 0.30 })
render("Wool Cloth")
redridge = zoneButton("Redridge Mountains")
check(redridge ~= nil, "the Redridge row still renders as a button")
if redridge then
  local before = #mapCalls.waypoints
  click(redridge)
  check(#mapCalls.waypoints == before + 1, "the click still drops one waypoint")
  local wp = lastWaypoint()
  check(type(wp) == "table" and type(wp.position) == "table"
    and wp.position.x == 0.30 and wp.position.y == 0.30,
    "the waypoint sits on the player's own find (0.30, 0.30), not the floor pin")
end

-- 3. Herbs: a find behaves as today; no find, no waypoint, no pin.
FG.RecordFind("Peacebloom", { zone = "Elwynn Forest", x = 0.42, y = 0.65 })
render("Peacebloom")
local elwynn = zoneButton("Elwynn Forest")
check(elwynn ~= nil, "the herb's Elwynn row renders as a button")
if elwynn then
  local before = #mapCalls.waypoints
  click(elwynn)
  check(mapCalls.mapID == 1429, "the map opens at Elwynn Forest (1429)")
  check(#mapCalls.waypoints == before + 1, "the recorded herb find drops its waypoint, as today")
  local wp = lastWaypoint()
  check(type(wp) == "table" and type(wp.position) == "table"
    and wp.position.x == 0.42 and wp.position.y == 0.65,
    "the herb waypoint sits on the recorded spot (0.42, 0.65)")
end
local ptirisfal = zoneButton("Tirisfal Glades")
check(ptirisfal ~= nil, "the herb's Tirisfal row renders as a button")
if ptirisfal then
  local before = #mapCalls.waypoints
  click(ptirisfal)
  check(mapCalls.mapID == 1420, "the map opens at Tirisfal Glades (1420)")
  check(#mapCalls.waypoints == before,
    "an herb zone with no find places NO waypoint — herbs get no floor pin")
end

-- 4. Cloth without a sourced pin: the map opens, nothing is marked.
render("Runecloth")
local blasted = zoneButton("Blasted Lands")
check(blasted ~= nil, "the Blasted Lands row renders as a button")
if blasted then
  local before = #mapCalls.waypoints
  click(blasted)
  check(mapCalls.mapID == 1419, "the map opens at the Blasted Lands (1419)")
  check(#mapCalls.waypoints == before,
    "Dreadmaul Hold is named but unsourced for coordinates: no waypoint")
end

-- 5. The panel distinguishes the two kinds of area line.
local function areaLine(material, needle)
  local lines = TAB.AnswerLines(material, FG._profs)
  for _, line in ipairs(lines or {}) do
    if type(line.text) == "string" and line.text:find(needle, 1, true) then
      return line.text
    end
  end
  return nil
end
local woolLine = areaLine("Wool Cloth", "Blackrock orc camps")
check(type(woolLine) == "string" and woolLine:find("Farming area:", 1, true) ~= nil,
  "a pinned area answers as a farming area: " .. tostring(woolLine))
local runeLine = areaLine("Runecloth", "Dreadmaul Hold")
check(type(runeLine) == "string" and runeLine:find("Farming area:", 1, true) == nil
  and runeLine:find("Farm:", 1, true) ~= nil,
  "an unpinned area keeps the plain Farm: label: " .. tostring(runeLine))

-- 6. Fork 6 in the shipped data: no herb/ore pin; pins inside the map.
if type(D) == "table" and type(D.Materials) == "table" then
  for _, mat in ipairs(D.Materials) do
    for _, area in ipairs(mat.areas or {}) do
      if area.x ~= nil or area.y ~= nil then
        check(mat.kind == "cloth" or mat.kind == "leather",
          mat.name .. " is a drop material — only drops carry pins")
        check(type(area.x) == "number" and type(area.y) == "number"
          and area.x > 0 and area.x < 1 and area.y > 0 and area.y < 1,
          mat.name .. "'s " .. tostring(area.zone) .. " pin sits inside the zone map")
      end
    end
  end
end

if failed == 0 then
  print("forager_farming_pins_spec: ok")
else
  print(("forager_farming_pins_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
