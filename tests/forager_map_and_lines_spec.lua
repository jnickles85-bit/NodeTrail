-- forager_map_and_lines_spec.lua — the Forager map-and-lines fixes.
--
-- What this pins, and why each is a fact rather than a restatement:
--
--   1. THE PIN NEVER SCANS THE MAP TABLE. TAB.ShowPin used to loop
--      mapID 1..2000 through C_Map.GetMapInfo, matching the localized
--      zone name — a hitch on every pin click, and silently wrong on a
--      client whose zone names differ. It now resolves through
--      FG.MapIDFor, the sourced table the zone rows already use. The
--      stub below counts every GetMapInfo call and would happily answer
--      with a matching name, so the old code would pass its waypoint
--      checks here while failing the count; the new code never calls.
--   2. THE MAP OPENS THROUGH C_Map.OpenWorldMap when the client offers
--      it (Forever's documented route), and falls back to showing the
--      WorldMapFrame directly when it does not — or when the call
--      itself refuses. With neither surface, the open quietly does
--      nothing and returns false.
--   3. ANSWER LINES STACK BY MEASURED HEIGHT. A line that word-wraps
--      used to be allotted the same fixed 18px pitch as any other, so
--      its second line printed over the next line. The column now
--      advances by each shown line's measured height (never less than
--      the pitch), which the fake client's GetStringHeight models the
--      way the client lays text out. The wrap is forced with a long
--      recorded subzone name, and the spec asserts the successor line
--      moved by the wrapped height — not by the pitch.
--   4. THE STACKED COLUMN FITS THE PANEL. For every material in the
--      shipped floor, with a find recorded in every zone it names (the
--      longest answers the panel can be asked to draw), the stacked
--      column's bottom stays inside the answer panel.
--
-- Fails on unmodified main: ShowPin scans GetMapInfo (check 1),
-- OpenZoneMap never touches C_Map.OpenWorldMap (check 2), and the
-- answer column places every line at the fixed pitch (check 3).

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

-- ── The client surfaces, instrumented ─────────────────────────────────
local mapInfoCalls = 0
local waypoints = {}
local openWorldMapCalls = {}
C_Map.GetMapInfo = function(id)
  mapInfoCalls = mapInfoCalls + 1
  -- The name the old loop hunted for: had it run, it would have found
  -- Loch Modan here and dropped the same waypoint — the count is the tell.
  if id == 1432 then return { name = "Loch Modan" } end
  return nil
end
C_Map.SetUserWaypoint = function(p) waypoints[#waypoints + 1] = p end
C_Map.GetPlayerMapPosition = function() return { GetXY = function() return 0.50, 0.50 end } end
UiMapPoint = {
  CreateFromCoordinates = function(id, x, y)
    return { uiMapID = id, position = { x = x, y = y } }
  end,
}
GetRealZoneText = function() return "Elwynn Forest" end
GetSubZoneText = function() return "" end

local wmfCalls = { shown = 0, mapID = nil }
WorldMapFrame = {
  Show = function() wmfCalls.shown = wmfCalls.shown + 1 end,
  SetMapID = function(_, id) wmfCalls.mapID = id end,
}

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
pkg.Print = function() end
loadFile("Window/ForagerTab.lua")
local TAB = pkg.Window.ForagerTab
check(type(TAB) == "table", "the Forager tab registered")

ForagerDB = nil

-- ── 2. The map opens through C_Map.OpenWorldMap, with fallbacks ───────
C_Map.OpenWorldMap = function(id) openWorldMapCalls[#openWorldMapCalls + 1] = id end
check(FG.OpenZoneMap("Elwynn Forest") == true, "the open reports success")
check(#openWorldMapCalls == 1 and openWorldMapCalls[1] == 1429,
  "C_Map.OpenWorldMap carried the open, at Elwynn Forest (1429)")
check(wmfCalls.shown == 0 and wmfCalls.mapID == nil,
  "the world map frame was not shown directly when the API route exists")

C_Map.OpenWorldMap = nil
check(FG.OpenZoneMap("The Barrens") == true, "the fallback open reports success")
check(wmfCalls.shown == 1 and wmfCalls.mapID == 1413,
  "without OpenWorldMap the frame is shown and set to The Barrens (1413)")

C_Map.OpenWorldMap = function() error("the client refuses") end
wmfCalls.shown, wmfCalls.mapID = 0, nil
check(FG.OpenZoneMap("Westfall") == true, "a refusing OpenWorldMap still opens")
check(wmfCalls.shown == 1 and wmfCalls.mapID == 1436,
  "a refusing OpenWorldMap falls back to the frame, at Westfall (1436)")

C_Map.OpenWorldMap = nil
local realWMF = WorldMapFrame
WorldMapFrame = nil
check(FG.OpenZoneMap("Elwynn Forest") == false,
  "with neither surface the open quietly does nothing")
WorldMapFrame = realWMF

-- ── 1. The pin resolves through MapIDFor, never the scan ──────────────
FG._profs = { ["First Aid"] = 50 }
FG.SelectMaterial("Linen Cloth")
check(TAB.ShowPin() == true, "the pin attempt succeeds")
check(mapInfoCalls == 0,
  "C_Map.GetMapInfo was never called (calls: " .. mapInfoCalls .. ")")
check(#waypoints == 1, "exactly one waypoint was dropped")
local wp = waypoints[1]
check(type(wp) == "table" and wp.uiMapID == 1432,
  "the waypoint is on Loch Modan's sourced map ID (1432)")
check(type(wp) == "table" and type(wp.position) == "table"
  and wp.position.x == 0.33 and wp.position.y == 0.79,
  "the waypoint sits on the Stonesplinter Valley farming area (0.33, 0.79)")
check(type(FG.Pin()) == "table" and FG.Pin().zone == "Loch Modan",
  "the live pin names Loch Modan, as before")

-- ── 3. A wrapped answer line pushes the next line down ────────────────
-- Zephras Isle has no sourced map ID, so its find answers as a PLAIN
-- line; a long subzone name makes that line wrap at the panel's width.
local LONG_SUB = "the flooded second tunnel past the drowned mine shaft, "
  .. "where the path forks under the hill"
FG.RecordFind("Linen Cloth", { zone = "Zephras Isle", sub = LONG_SUB, x = 0.50, y = 0.50 })
FG.SelectMaterial("Linen Cloth")
check(TAB.Render() == true, "the tab renders the wrapped answer")
local w = TAB.widgets
check(type(w) == "table" and type(w.panel) == "table", "the tab built its answer lines")

local function yOffOf(frame)
  if type(frame) ~= "table" or type(frame.GetPoint) ~= "function" then return nil end
  local _, _, _, _, y = frame:GetPoint(1)
  return type(y) == "number" and -y or nil
end

-- The shown slots, in order, with the height each one occupies.
local slots = {}
if type(w) == "table" then
  for i = 1, #w.panel do
    local fs, btn = w.panel[i], type(w.zoneRows) == "table" and w.zoneRows[i] or nil
    if type(fs) == "table" and fs:IsShown() then
      local h = type(fs.GetStringHeight) == "function" and fs:GetStringHeight() or 0
      slots[#slots + 1] = { y = yOffOf(fs), h = math.max(18, h), text = fs:GetText() }
    elseif type(btn) == "table" and btn:IsShown() then
      slots[#slots + 1] = { y = yOffOf(btn), h = 18, text = btn.label and btn.label:GetText() }
    end
  end
end
check(#slots >= 4, "the answer drew its lines (" .. #slots .. " shown)")
local wrappedAt = nil
for i, s in ipairs(slots) do
  if s.h > 18 then wrappedAt = i; break end
end
check(wrappedAt ~= nil, "the long Zephras Isle line actually wrapped (non-vacuity)")
if wrappedAt then
  check((slots[wrappedAt].text or ""):find("Zephras Isle", 1, true) ~= nil,
    "the wrapped line is the Zephras Isle find line")
end
for i = 2, #slots do
  local prev, cur = slots[i - 1], slots[i]
  check(type(cur.y) == "number" and type(prev.y) == "number"
    and math.abs(cur.y - (prev.y + prev.h)) < 0.001,
    "slot " .. i .. " starts where slot " .. (i - 1) .. " ended (stacked, not pitched)")
end
if wrappedAt and slots[wrappedAt + 1] then
  check(math.abs(slots[wrappedAt + 1].y - slots[wrappedAt].y - slots[wrappedAt].h) < 0.001,
    "the line after the wrapped line moved by the wrapped height, not the 18px pitch")
end

-- ── 4. The stacked column fits the panel for every material ───────────
FG._profs = {
  Herbalism = 300, Mining = 300, Skinning = 300, ["First Aid"] = 300,
  Tailoring = 300, Leatherworking = 300, Alchemy = 300,
  Blacksmithing = 300, Enchanting = 300, Engineering = 300, Cooking = 300,
}
local panelH = type(w) == "table" and type(w.answerPanel) == "table"
  and w.answerPanel:GetHeight() or 0
check(panelH > 0, "the answer panel has a height to fit into")
if type(D) == "table" and type(D.Materials) == "table" then
  for _, mat in ipairs(D.Materials) do
    for _, zone in ipairs(mat.zones or {}) do
      FG.RecordFind(mat.name, { zone = zone, sub = LONG_SUB, x = 0.50, y = 0.50 })
    end
    FG.SelectMaterial(mat.name)
    TAB.Render()
    local bottom = 0
    for i = 1, #w.panel do
      local fs, btn = w.panel[i], type(w.zoneRows) == "table" and w.zoneRows[i] or nil
      if type(fs) == "table" and fs:IsShown() then
        local h = type(fs.GetStringHeight) == "function" and fs:GetStringHeight() or 0
        local y = yOffOf(fs)
        if y then bottom = math.max(bottom, y + math.max(18, h)) end
      elseif type(btn) == "table" and btn:IsShown() then
        local y = yOffOf(btn)
        if y then bottom = math.max(bottom, y + 18) end
      end
    end
    check(bottom <= panelH,
      mat.name .. ": the stacked answer ends at " .. tostring(bottom)
        .. " inside the panel's " .. tostring(panelH))
  end
end

if failed == 0 then
  print("forager_map_and_lines_spec: ok")
else
  print(("forager_map_and_lines_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
