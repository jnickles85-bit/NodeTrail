-- forager_panels_spec.lua — the Forager polish batch, PR A: the lookup
-- page's two panels and its clickable zones.
--
-- What this pins, and why each is a fact rather than a restatement:
--
--   1. TWO PANELS. The material list and the answer view are separate
--      framed surfaces — each has its own backdrop fill and border,
--      the two fills differ from each other, and both differ from the
--      window field's fill (windowBg). Before this change the page was
--      bare text on the host: no panel frames existed at all.
--   2. SOURCED ZONES ARE CLICKABLE. A zone row whose uiMapID is sourced
--      (Data.lua's ZoneMapIDs, [WMAP]) renders as a mouse-enabled
--      button; clicking it shows the world map and sets it to the
--      zone's map ID.
--   3. A RECORDED FIND RIDES THE CLICK. When the player has a recorded
--      spot for the material in that zone, the same click also drops
--      the user waypoint on the spot nearest where they stand.
--   4. UNSOURCED ZONES STAY INERT. A zone the sources do not name (the
--      spec records a find in Zephras Isle — two maps share the name,
--      so no ID is transcribed for it) renders as a plain line: no
--      button, no click, no invented ID.
--   5. THE TABLE COVERS THE FLOOR. Every zone the shipped floor names
--      (materials' zones and farming areas alike) has a sourced ID, so
--      no floor row is left inert by an omission.
--
-- Fails on unmodified main: no panel frames, no zone buttons, no
-- ZoneMapIDs table and no FG.MapIDFor exist there.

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

-- A bare window shell: the tab registers on pkg.Window and renders into
-- W.hosts.forager. The real window is window_tabs_spec's business; this
-- spec drives the tab itself.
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

-- ── The sourced table ──────────────────────────────────────────────────
check(type(FG.MapIDFor) == "function", "FG.MapIDFor exists")
if type(FG.MapIDFor) == "function" then
  check(FG.MapIDFor("Elwynn Forest") == 1429, "Elwynn Forest opens map 1429 (both sources agree)")
  check(FG.MapIDFor("The Barrens") == 1413, "The Barrens opens map 1413")
  check(FG.MapIDFor("Tirisfal Glades") == 1420, "Tirisfal Glades opens map 1420 (Wowpedia's Classic rows)")
  check(FG.MapIDFor("Silverpine Forest") == 1421, "Silverpine Forest opens map 1421")
  check(FG.MapIDFor("Riverglades") == 2548, "Riverglades opens map 2548 (AzerDex's Forever atlas)")
  check(FG.MapIDFor("Zephras Isle") == nil,
    "Zephras Isle has no transcribed ID: two maps share the name, so none is guessed")
  check(FG.MapIDFor("Nagrand") == nil, "a zone outside the sources has no ID")
  check(FG.MapIDFor(nil) == nil, "no zone, no ID")
end
if type(D) == "table" and type(D.Materials) == "table" and type(FG.MapIDFor) == "function" then
  local missing = {}
  for _, mat in ipairs(D.Materials) do
    for _, zone in ipairs(mat.zones or {}) do
      if FG.MapIDFor(zone) == nil then missing[#missing + 1] = zone end
    end
    for _, area in ipairs(mat.areas or {}) do
      if FG.MapIDFor(area.zone) == nil then missing[#missing + 1] = area.zone end
    end
  end
  check(#missing == 0, "every zone the floor names has a sourced map ID (missing: "
    .. table.concat(missing, ", ") .. ")")
end

-- Fail-quiet: no world map frame on the client, no error, no open.
local realWMF = WorldMapFrame
WorldMapFrame = nil
check(type(FG.OpenZoneMap) == "function" and FG.OpenZoneMap("Elwynn Forest") == false,
  "without a world map frame the open attempt quietly does nothing")
WorldMapFrame = realWMF

-- ── Memory: a find in a sourced zone, a find in an unsourced one ──────
ForagerDB = nil
FG._profs = { Herbalism = 100, ["First Aid"] = 50 }
FG.RecordFind("Linen Cloth", { zone = "Elwynn Forest", sub = "Goldshire", x = 0.42, y = 0.65 })
FG.RecordFind("Linen Cloth", { zone = "Zephras Isle", x = 0.50, y = 0.50 })
FG.SelectMaterial("Linen Cloth")
check(TAB.Render() == true, "the tab renders")

local w = TAB.widgets
check(type(w) == "table", "the tab built its widgets")

-- ── 1. Two panels, each its own surface ────────────────────────────────
local function fillOf(frame)
  if type(frame) ~= "table" or type(frame.GetBackdropColor) ~= "function" then
    return nil
  end
  local r, g, b, a = frame:GetBackdropColor()
  if r == nil then return nil end
  return { r, g, b, a }
end
local function sameFill(x, y)
  if not x or not y then return false end
  return x[1] == y[1] and x[2] == y[2] and x[3] == y[3] and x[4] == y[4]
end
local listPanel = type(w) == "table" and w.listPanel or nil
local answerPanel = type(w) == "table" and w.answerPanel or nil
check(type(listPanel) == "table", "the material list has its own panel frame")
check(type(answerPanel) == "table", "the answer view has its own panel frame")
check(listPanel ~= answerPanel, "the two panels are two frames, not one")
if type(T) == "table" and type(T.R) == "function" then
  local winFill = { T.R("windowBg") }
  local listFill, answerFill = fillOf(listPanel), fillOf(answerPanel)
  check(listFill ~= nil, "the list panel is filled")
  check(answerFill ~= nil, "the answer panel is filled")
  check(not sameFill(listFill, winFill), "the list panel's fill is not the window field")
  check(not sameFill(answerFill, winFill), "the answer panel's fill is not the window field")
  check(not sameFill(listFill, answerFill), "the two panels' fills differ from each other")
  local pr, pg, pb, pa = T.R("panelBorder")
  for _, panel in ipairs({ listPanel, answerPanel }) do
    if type(panel) == "table" then
      local bd = type(panel.GetBackdrop) == "function" and panel:GetBackdrop() or nil
      check(type(bd) == "table" and bd.edgeFile ~= nil, "the panel carries a border")
      local bc = panel.backdropBorderColor
      check(type(bc) == "table" and bc[1] == pr and bc[2] == pg and bc[3] == pb and bc[4] == pa,
        "the panel's border is the theme's panelBorder token")
    end
  end
end
check(type(listPanel) == "table" and listPanel:IsShown(), "the list panel is shown")
check(type(answerPanel) == "table" and answerPanel:IsShown(), "the answer panel is shown")
check(type(w) == "table" and type(w.scroll) == "table" and w.scroll:GetParent() == listPanel,
  "the material list lives inside the list panel")
check(type(w) == "table" and type(w.pinButton) == "table" and w.pinButton:GetParent() == answerPanel,
  "the pin button lives inside the answer panel")

-- ── 2–4. The zone rows ─────────────────────────────────────────────────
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
local function plainLine(needle)
  if type(w) ~= "table" or type(w.panel) ~= "table" then return nil end
  for _, fs in ipairs(w.panel) do
    if type(fs) == "table" and fs:IsShown() and type(fs.GetText) == "function"
      and (fs:GetText() or ""):find(needle, 1, true) then
      return fs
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

local elwynn = zoneButton("Elwynn Forest")
check(elwynn ~= nil, "the Elwynn Forest row renders as a button (its map ID is sourced)")
check(elwynn ~= nil and elwynn:IsMouseEnabled(), "the Elwynn Forest row is mouse-enabled")
check(plainLine("Elwynn Forest") == nil, "the Elwynn Forest row is not also a plain line")
if elwynn then
  click(elwynn)
  check(mapCalls.shown >= 1, "clicking the row shows the world map")
  check(mapCalls.mapID == 1429, "the map opens at Elwynn Forest (1429)")
  check(#mapCalls.waypoints == 1, "the recorded find drops exactly one waypoint")
  local wp = mapCalls.waypoints[1]
  check(type(wp) == "table" and wp.uiMapID == 1429, "the waypoint is on Elwynn's map")
  check(type(wp) == "table" and type(wp.position) == "table"
    and wp.position.x == 0.42 and wp.position.y == 0.65,
    "the waypoint sits on the recorded spot (0.42, 0.65)")
end

local westfall = zoneButton("Westfall")
check(westfall ~= nil, "the Westfall row renders as a button (sourced, unfound)")
if westfall then
  local before = #mapCalls.waypoints
  click(westfall)
  check(mapCalls.mapID == 1436, "the map opens at Westfall (1436)")
  check(#mapCalls.waypoints == before + 1,
    "no recorded find in Westfall: the floor's farming pin drops the waypoint")
  local wp = mapCalls.waypoints[#mapCalls.waypoints]
  check(type(wp) == "table" and wp.uiMapID == 1436
    and type(wp.position) == "table"
    and wp.position.x == 0.47 and wp.position.y == 0.19,
    "the waypoint sits on the Jangolode Mine farming area (0.47, 0.19)")
end

check(zoneButton("Zephras Isle") == nil,
  "the Zephras Isle row is not a button (no sourced ID)")
check(plainLine("Zephras Isle") ~= nil,
  "the Zephras Isle find still answers as a plain line")

if failed == 0 then
  print("forager_panels_spec: ok")
else
  print(("forager_panels_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
