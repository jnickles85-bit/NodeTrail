-- forager_map_route_spec.lua — the Forager world-map overlay: recorded
-- spots as pins, and one loose guided route through them (owner design,
-- 2026-12-18).
--
-- What this pins, and why each is a fact rather than a restatement:
--
--   1. THE ROUTE ORDER. FG.BuildRoute walks a nearest-neighbour circuit
--      through the recorded spots, closed back to the first, starting at
--      the first recorded spot. The fixture's FIRST step is a deliberate
--      tie (two spots the same distance away) and the spec pins that the
--      LOWER recorded index wins it — so the whole order is determinate:
--      1,2,4,3,5 and back to 1.
--   2. THE GATES. FG.MapPlan refuses: an unknown material; a leather,
--      cloth or fish material (a KIND check — they draw nothing); a zone
--      with no sourced uiMapID (Zephras Isle is deliberately absent from
--      D.ZoneMapIDs); and a material with no recorded spot in the zone.
--   3. THE PROJECTION. FG.ProjectRect / IntersectRect / FractionToPixel
--      are pinned on a zoomed and a scrolled fixture, and then the REAL
--      overlay is driven: MO.Redraw() on a client stub whose map frame,
--      canvas and ScrollContainer have real screen rects. The pins land
--      on the ground the fractions name, a zoom moves them by the zoom's
--      own arithmetic, and a scroll moves them by the scroll's — through
--      the hooks the module installed, not a seam.
--   4. THE COMPOSITING TRAP. The overlay host is parented to
--      WorldMapFrame, never to WorldMapFrame:GetCanvas() — the canvas is
--      not composited on this client. The spec reads the host's parent
--      and the pins' anchor host back.
--   5. THE TOGGLE. Off → nothing drawn and every drawn texture hidden;
--      on → drawn again. The Forager tab's own checkbox is the control,
--      and ticking/unticking it drives the same setting.
--
-- Run from the repo root:  lua5.1 tests/forager_map_route_spec.lua
--
-- Fails on the parent commit (141000f) behaviourally, not by traceback:
-- FG.BuildRoute, FG.MapPlan, FG.MapOverlay, the projection functions and
-- the tab's map-route checkbox do not exist there, and every section
-- guards its call before making it.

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

local function near(a, b, msg)
  checks = checks + 1
  if type(a) ~= "number" or math.abs(a - b) > 0.01 then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. " got " .. tostring(a)
      .. " expected " .. tostring(b) .. "\n")
  end
end

local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install({ width = 1920, height = 1080 })
tinsert, tremove, tsort = table.insert, table.remove, table.sort
format = string.format
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end

-- ── Client surfaces the module and the tab touch ────────────────────────
GetRealZoneText = function() return "Elwynn Forest" end
GetSubZoneText = function() return "" end
C_Map.GetPlayerMapPosition = function()
  return { GetXY = function() return 0.50, 0.50 end }
end
C_Map.GetMapInfo = function() return { name = "Elwynn Forest" } end
C_Map.GetBestMapForUnit = function() return 1429 end
C_Map.SetUserWaypoint = function() end

-- ── The world map, as a client stub with REAL screen rects ──────────────
-- WorldMapFrame is a 1000x700 frame at (100, -100) on a 1920x1080 screen.
-- The canvas (the frame the map fractions are pixels in) covers it; the
-- ScrollContainer is the window the player sees the map through: a 900x600
-- inset at (50, -50) from the frame's top-left.
local wmf = C.NewFrame("Frame", "WorldMapFrame", UIParent)
wmf:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 100, -100)
wmf:SetSize(1000, 700)

local function withHooks(f)
  f.hooks = {}
  function f:HookScript(event, fn)
    self.hooks[event] = fn
    return true
  end
  return f
end
withHooks(wmf)

local canvas = withHooks(C.NewFrame("Frame", nil, wmf))
canvas:SetPoint("TOPLEFT", wmf, "TOPLEFT", 0, 0)
canvas:SetSize(1000, 700)

local scroll = withHooks(C.NewFrame("ScrollFrame", nil, wmf))
scroll:SetPoint("TOPLEFT", wmf, "TOPLEFT", 50, -50)
scroll:SetSize(900, 600)

wmf.ScrollContainer = scroll
wmf.GetCanvas = function() return canvas end
local shownMapID = 1429
wmf.GetMapID = function() return shownMapID end

-- ── Load the stack ──────────────────────────────────────────────────────
local pkg = {}
pkg.Print = function() end

local function loadFile(path)
  local chunk, err = loadfile(root .. "/MightiePack/" .. path)
  check(chunk ~= nil, "loadfile " .. path .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. path .. ": " .. tostring(e))
end

ForagerDB = nil
MightiePackDB = {}

loadFile("Theme.lua")
loadFile("Modules/Forager/Data.lua")
loadFile("Modules/Forager/Core.lua")
loadFile("Modules/Forager/MapOverlay.lua")

local T = pkg.Theme
local FG = pkg.Forager
local D = pkg.ForagerData
check(type(FG) == "table" and type(D) == "table", "the Forager module loaded")
local MO = FG.MapOverlay or {}
check(type(MO) == "table" and type(MO.Redraw) == "function",
  "Modules/Forager/MapOverlay.lua loaded and published FG.MapOverlay")

local host = C.NewFrame("Frame", nil, UIParent)
host:SetSize(928, 576)
pkg.Window = {
  UI = T,
  hosts = { forager = host },
  MODULE_OFF_TEXT = { forager = "Forager is off." },
  OnSelect = function() end,
}
pkg.IsModuleEnabled = function(name) return name == "Forager" end
loadFile("Window/ForagerTab.lua")
local TAB = pkg.Window.ForagerTab
check(type(TAB) == "table", "the Forager tab registered")
FG._profs = { Herbalism = 100, Mining = 100 }

-- ── 1. The route order: nearest-neighbour closed loop ───────────────────
-- Fixture (recorded order):
--   1 (0.50, 0.50)
--   2 (0.60, 0.50)   d(1,2) = 0.10
--   3 (0.50, 0.40)   d(1,3) = 0.10  ← TIE with 2; lower index (2) wins
--   4 (0.60, 0.40)
--   5 (0.90, 0.90)
-- Walk from 1: →2 (tie won) →4 (0.10) →3 (0.10) →5 (only left) → close at 1.
local ROUTE_FIXTURE = {
  { x = 0.50, y = 0.50 }, { x = 0.60, y = 0.50 }, { x = 0.50, y = 0.40 },
  { x = 0.60, y = 0.40 }, { x = 0.90, y = 0.90 },
}
if type(FG.BuildRoute) == "function" then
  local r = FG.BuildRoute(ROUTE_FIXTURE)
  check(type(r) == "table" and type(r.order) == "table", "BuildRoute returns an order")
  if type(r) == "table" and type(r.order) == "table" then
    check(table.concat(r.order, ",") == "1,2,4,3,5",
      "nearest-neighbour order 1,2,4,3,5 with the first-step tie going to the lower index (got "
        .. table.concat(r.order, ",") .. ")")
    check(r.count == 5, "the walk visits every recorded spot once")
    check(#r.points == 6, "the loop is closed: 5 spots + the repeated start = 6 points")
    check(r.closed == true, "the route reports itself closed")
    near(r.points[1].x, 0.50, "the loop starts at the first recorded spot (x)")
    near(r.points[1].y, 0.50, "the loop starts at the first recorded spot (y)")
    near(r.points[6].x, 0.50, "the closing point is the start spot again (x)")
    near(r.points[6].y, 0.50, "the closing point is the start spot again (y)")
    -- Deterministic: the same input answers the same order every time.
    local r2 = FG.BuildRoute(ROUTE_FIXTURE)
    check(table.concat(r2.order, ",") == table.concat(r.order, ","),
      "the order is deterministic across calls")
  end
  -- One spot: a pin, no loop to close.
  local one = FG.BuildRoute({ { x = 0.2, y = 0.3 } })
  check(type(one) == "table" and one.count == 1 and #one.points == 1 and one.closed == false,
    "one recorded spot is one point and no loop")
  -- Nothing to walk.
  check(FG.BuildRoute({}) == nil, "no spots → no route")
  check(FG.BuildRoute(nil) == nil, "nil spots → no route")
  -- A stored entry without coordinates cannot be placed: skipped, not measured.
  local mixed = FG.BuildRoute({
    { x = 0.1, y = 0.1 }, { sub = "somewhere" }, { x = 0.2, y = 0.2 },
  })
  check(table.concat(mixed.order, ",") == "1,2"
    and #mixed.points == 3,
    "a coord-less stored spot is skipped, the coord'd ones walk in order")
else
  check(false, "FG.BuildRoute exists")
end

-- ── 2. The gates: FG.MapPlan ────────────────────────────────────────────
FG.RecordFind("Peacebloom", { zone = "Elwynn Forest", sub = "", x = 0.45, y = 0.55 })
FG.RecordFind("Peacebloom", { zone = "Elwynn Forest", sub = "", x = 0.50, y = 0.55 })
FG.RecordFind("Peacebloom", { zone = "Elwynn Forest", sub = "", x = 0.55, y = 0.50 })
FG.RecordFind("Peacebloom", { zone = "Elwynn Forest", sub = "", x = 0.50, y = 0.45 })
FG.RecordFind("Peacebloom", { zone = "Zephras Isle", sub = "", x = 0.30, y = 0.30 })
FG.RecordFind("Copper Ore", { zone = "Elwynn Forest", sub = "", x = 0.40, y = 0.40 })
FG.RecordFind("Light Leather", { zone = "Elwynn Forest", sub = "", x = 0.41, y = 0.41 })
FG.RecordFind("Linen Cloth", { zone = "Elwynn Forest", sub = "", x = 0.42, y = 0.42 })
FG.RecordFind("Deviate Fish", { zone = "Elwynn Forest", sub = "", x = 0.43, y = 0.43 })
FG.RecordFind("Silverleaf", { zone = "Elwynn Forest", sub = "", x = 0.45, y = 0.55 })
FG.RecordFind("Silverleaf", { zone = "Elwynn Forest", sub = "", x = 0.99, y = 0.99 })

if type(FG.MapPlan) == "function" then
  local plan, why = FG.MapPlan("Peacebloom", "Elwynn Forest")
  check(type(plan) == "table", "an herb with recorded finds in a mapped zone plans a draw")
  if type(plan) == "table" then
    check(plan.mapID == 1429, "the plan carries the zone's sourced uiMapID (Elwynn Forest = 1429)")
    check(plan.material == "Peacebloom" and plan.zone == "Elwynn Forest",
      "the plan names its material and zone")
    check(#plan.spots == 4, "the plan carries all four recorded spots")
    check(type(plan.route) == "table" and plan.route.count == 4,
      "the plan carries the route through them")
  end
  local ore = FG.MapPlan("Copper Ore", "Elwynn Forest")
  check(type(ore) == "table" and ore.kind == "ore",
    "an ore with recorded finds plans a draw too")
  check(FG.MapPlan("Peacebloom", "Zephras Isle") == nil,
    "a zone with no sourced uiMapID draws nothing (Zephras Isle)")
  local _, zwhy = FG.MapPlan("Peacebloom", "Zephras Isle")
  check(zwhy == "no map id", "and says why (no map id), never guessing an ID")
  local _, kwhy = FG.MapPlan("Light Leather", "Elwynn Forest")
  check(FG.MapPlan("Light Leather", "Elwynn Forest") == nil and kwhy == "kind",
    "leather draws nothing under this feature, even with recorded finds")
  local _, cwhy = FG.MapPlan("Linen Cloth", "Elwynn Forest")
  check(FG.MapPlan("Linen Cloth", "Elwynn Forest") == nil and cwhy == "kind",
    "cloth draws nothing under this feature")
  local _, fwhy = FG.MapPlan("Deviate Fish", "Elwynn Forest")
  check(FG.MapPlan("Deviate Fish", "Elwynn Forest") == nil and fwhy == "kind",
    "fish draws nothing under this feature")
  local _, nwhy = FG.MapPlan("Peacebloom", "Durotar")
  check(FG.MapPlan("Peacebloom", "Durotar") == nil and nwhy == "no finds",
    "a zone with no recorded spots for the material draws nothing")
  check(FG.MapPlan("Not A Real Material", "Elwynn Forest") == nil,
    "an unknown material draws nothing")
else
  check(false, "FG.MapPlan exists")
end

-- ── 3. The pure projection arithmetic ───────────────────────────────────
if type(FG.ProjectRect) == "function" and type(FG.IntersectRect) == "function"
  and type(FG.FractionToPixel) == "function" then
  -- Host: a 1000x700 frame whose top-left is the origin of its children.
  local h = { left = 100, top = -100, width = 1000, height = 700, scale = 1 }
  -- Unzoomed map: covers the host exactly.
  local rect = FG.ProjectRect(h, { left = 100, top = -100, width = 1000, height = 700, scale = 1 })
  check(type(rect) == "table", "ProjectRect answers a rect")
  if rect then
    near(rect.left, 0, "unzoomed map left in host space")
    near(rect.top, 0, "unzoomed map top in host space")
    near(rect.width, 1000, "unzoomed map width in host space")
    near(rect.height, 700, "unzoomed map height in host space")
    local px, py = FG.FractionToPixel(0.45, 0.55, rect)
    near(px, 450, "fraction 0.45 → 450 px")
    near(py, 385, "fraction 0.55 → 385 px (top-origin)")
  end
  -- Zoomed 2x and centred: the map is 2000x1400 with its centre on the host's.
  local zrect = FG.ProjectRect(h, { left = -400, top = 250, width = 2000, height = 1400, scale = 1 })
  check(type(zrect) == "table", "ProjectRect answers the zoomed rect")
  if zrect then
    near(zrect.left, -500, "zoomed map left in host space")
    near(zrect.top, -350, "zoomed map top in host space")
    near(zrect.width, 2000, "zoomed map width in host space")
    near(zrect.height, 1400, "zoomed map height in host space")
    local px, py = FG.FractionToPixel(0.5, 0.5, zrect)
    near(px, 500, "the zoomed map's centre stays on the host's centre (x)")
    near(py, 350, "the zoomed map's centre stays on the host's centre (y)")
  end
  -- A scale mismatch is folded in, not assumed away: the map's GetLeft is in
  -- its own units (100 * 0.5 = 50 screen px) while the host's is 100 px, so
  -- the map starts 50 px LEFT of the host's left edge and is 500 px wide.
  local srect = FG.ProjectRect(
    { left = 100, top = -100, width = 1000, height = 700, scale = 1 },
    { left = 100, top = -100, width = 1000, height = 700, scale = 0.5 })
  check(type(srect) == "table", "ProjectRect folds a scale mismatch in")
  if srect then
    near(srect.width, 500, "the map at scale 0.5 is 500 host px wide")
    near(srect.left, -50, "and starts 50 host px left of the host's left edge")
  end
  -- The visible window: the ScrollContainer's rect inside the map rect.
  local window = FG.IntersectRect(rect, { left = 50, top = 50, width = 900, height = 600 })
  check(type(window) == "table" and window.left == 50 and window.top == 50
    and window.width == 900 and window.height == 600,
    "IntersectRect answers the visible window")
  check(FG.IntersectRect(rect, { left = 2000, top = 0, width = 10, height = 10 }) == nil,
    "a window that misses the map is no window at all")
  -- A client that cannot be measured answers nil, never a zero rect.
  check(FG.ProjectRect(h, { left = 0, top = 0, width = 0, height = 0, scale = 1 }) == nil,
    "a zero-sized map is unmeasurable (nil), not a point")
else
  check(false, "FG.ProjectRect / FG.IntersectRect / FG.FractionToPixel exist")
end

-- ── 4. The live draw, through MO.Redraw() ───────────────────────────────
local function redraw()
  if type(MO.Redraw) ~= "function" then
    check(false, "FG.MapOverlay.Redraw exists")
    return 0
  end
  return MO.Redraw()
end

local function anchorOf(tex)
  if type(tex) ~= "table" or type(tex.GetPoint) ~= "function" then return nil end
  local point, rel, relPoint, x, y = tex:GetPoint(1)
  return point, rel, relPoint, x, y
end

local function pinAt(i)
  local pins = MO._pins
  if type(pins) ~= "table" then return nil end
  return pins[i]
end

FG.SelectMaterial("Peacebloom")
local drawn = redraw()
check(drawn == 4, "the draw puts a pin on each of the four recorded spots (got "
  .. tostring(drawn) .. ")")
if type(MO.host) == "table" then
  -- 4a. THE COMPOSITING TRAP: the host lives on WorldMapFrame, not the canvas.
  check(MO.host:GetParent() == wmf,
    "the overlay host is parented to WorldMapFrame")
  check(MO.host:GetParent() ~= canvas,
    "the overlay host is NOT parented to WorldMapFrame:GetCanvas()")
  local hr, wr = C.Rect(MO.host), C.Rect(wmf)
  near(hr.width, wr.width, "the host covers the map frame (width)")
  near(hr.height, wr.height, "the host covers the map frame (height)")
  near(hr.left, wr.left, "the host sits on the map frame (left)")
  near(hr.top, wr.top, "the host sits on the map frame (top)")
else
  check(false, "the overlay created its host frame")
end

-- 4b. The pins land on the ground the fractions name.
local want = { { 450, 385 }, { 500, 385 }, { 550, 350 }, { 500, 315 } }
for i = 1, 4 do
  local p = pinAt(i)
  check(type(p) == "table", "pin " .. i .. " drawn")
  if type(p) == "table" then
    near(p.x, want[i][1], "pin " .. i .. " x on the map")
    near(p.y, want[i][2], "pin " .. i .. " y on the map")
  end
end
if type(MO._mapping) == "table" then
  near(MO._mapping.rect.left, 0, "the unzoomed map rect starts at the host's left")
  near(MO._mapping.rect.width, 1000, "the unzoomed map rect is the canvas' width")
  check(type(MO._mapping.window) == "table"
    and MO._mapping.window.left == 50 and MO._mapping.window.width == 900,
    "the visible window is the ScrollContainer's rect inside the map rect")
  near(MO._mapping.window.top, 50, "the visible window's top is the scroller's top")
  near(MO._mapping.window.height, 600, "the visible window's height is the scroller's")
else
  check(false, "the draw recorded its measured mapping")
end

-- 4c. The anchors the client is actually given (the real texture objects).
if type(MO.pinPool) == "table" and type(MO.host) == "table" then
  local point, rel, relPoint, x, y = anchorOf(MO.pinPool[1])
  check(point == "CENTER" and rel == MO.host and relPoint == "TOPLEFT",
    "pin 1 is anchored to the overlay host's TOPLEFT (CENTER / host / TOPLEFT)")
  near(x, 450, "pin 1's anchor x is its projected x")
  near(y, -385, "pin 1's anchor y is its projected y (y-up offsets, -385)")
  check(C.Drawn(MO.pinPool[1]) == true, "pin 1 would actually be painted by the client")
else
  check(false, "the pins are real textures on the host")
end

-- 4d. The guided route: 12 dashes along the closed 4-spot loop.
local dots = MO._dots
check(type(dots) == "table" and #dots == 12, "the guided route draws 12 dashes (got "
  .. tostring(type(dots) == "table" and #dots or "none") .. ")")
if type(dots) == "table" and #dots == 12 then
  near(dots[1].x, 462.5, "the first dash sits a quarter along the first segment (x)")
  near(dots[1].y, 385, "the first dash sits on the straight first segment (y)")
  near(dots[2].x, 487.5, "the second dash follows it on the same straight segment (x)")
  near(dots[2].y, 385, "…and the same y — straight segments, no smoothing (y)")
  near(dots[12].x, 456.25, "the last dash is on the closing segment back to the start (x)")
  near(dots[12].y, 376.25, "…and the closing segment's own y (y)")
  -- Every dash is on one of the loop's straight segments (the loop is the
  -- polygon 1-2-3-4-1 projected; a smoothed or hulled route would leave it).
  local A, B, Cc, Dd = want[1], want[2], want[3], want[4]
  local function onSeg(x, y, a, b)
    local dx, dy = b[1] - a[1], b[2] - a[2]
    local len = math.sqrt(dx * dx + dy * dy)
    if len < 1e-6 then return false end
    local cross = math.abs((x - a[1]) * dy - (y - a[2]) * dx) / len
    local t = ((x - a[1]) * dx + (y - a[2]) * dy) / (len * len)
    return cross < 0.01 and t >= -0.001 and t <= 1.001
  end
  local offSegment = 0
  for _, d in ipairs(dots) do
    if not (onSeg(d.x, d.y, A, B) or onSeg(d.x, d.y, B, Cc)
      or onSeg(d.x, d.y, Cc, Dd) or onSeg(d.x, d.y, Dd, A)) then
      offSegment = offSegment + 1
    end
  end
  check(offSegment == 0, "every dash lies on the loop's straight segments (off: "
    .. offSegment .. ")")
  check(type(MO.dotPool) == "table" and C.Drawn(MO.dotPool[1]) == true,
    "a route dash would actually be painted by the client")
end
check(type(MO.host) == "table" and C.Drawn(MO.host) == true,
  "the overlay host itself is drawn (a real, non-zero rect under a shown parent)")

-- ── 5. Zoom and scroll: the hooks re-measure, the pins follow the ground ─
if type(MO.Redraw) == "function" then
  check(type(canvas.hooks) == "table" and type(canvas.hooks.OnSizeChanged) == "function",
    "a canvas size change is hooked to a redraw")
  check(type(scroll.hooks) == "table" and type(scroll.hooks.OnVerticalScroll) == "function",
    "a scroll is hooked to a redraw")
  check(type(wmf.hooks) == "table" and type(wmf.hooks.OnShow) == "function"
    and type(wmf.hooks.OnSizeChanged) == "function",
    "the map frame's show and size changes are hooked to a redraw")

  -- Zoom 2x around the map's centre: the canvas doubles and is re-centred.
  canvas:ClearAllPoints()
  canvas:SetPoint("TOPLEFT", wmf, "TOPLEFT", -500, 350)
  canvas:SetSize(2000, 1400)
  if type(canvas.hooks.OnSizeChanged) == "function" then canvas.hooks.OnSizeChanged() end
  check(type(MO._mapping) == "table", "the zoom hook re-measured the map")
  if type(MO._mapping) == "table" then
    near(MO._mapping.rect.left, -500, "zoomed: the map rect's left in host space")
    near(MO._mapping.rect.top, -350, "zoomed: the map rect's top in host space")
    near(MO._mapping.rect.width, 2000, "zoomed: the map rect's width")
    near(MO._mapping.rect.height, 1400, "zoomed: the map rect's height")
  end
  local p1 = pinAt(1)
  check(type(p1) == "table", "the zoomed draw still drew pin 1")
  if type(p1) == "table" then
    near(p1.x, 400, "zoomed: pin 1 moved with the ground (x: 450 → 400)")
    near(p1.y, 420, "zoomed: pin 1 moved with the ground (y: 385 → 420)")
  end
  for i = 1, 4 do
    local p = pinAt(i)
    check(type(p) == "table", "zoomed: pin " .. i .. " drawn")
  end
  check(type(MO._pins) == "table" and #MO._pins == 4, "zoomed: four pins")

  -- Scroll: the zoomed canvas is dragged 200 px right and 100 px down.
  canvas:ClearAllPoints()
  canvas:SetPoint("TOPLEFT", wmf, "TOPLEFT", -700, 250)
  if type(scroll.hooks.OnVerticalScroll) == "function" then scroll.hooks.OnVerticalScroll() end
  if type(MO._mapping) == "table" then
    near(MO._mapping.rect.left, -700, "scrolled: the map rect's left in host space")
    near(MO._mapping.rect.top, -250, "scrolled: the map rect's top in host space")
  else
    check(false, "the scroll hook re-measured the map")
  end
  local s1 = pinAt(1)
  check(type(s1) == "table", "the scrolled draw still drew pin 1")
  if type(s1) == "table" then
    near(s1.x, 200, "scrolled: pin 1 followed the ground (x: 400 → 200)")
    near(s1.y, 520, "scrolled: pin 1 followed the ground (y: 420 → 520)")
  end
  -- The route follows too — the same ground under a new offset.
  check(type(MO._dots) == "table" and #MO._dots > 0,
    "scrolled: the guided route is still drawn")
else
  check(false, "zoom/scroll re-measure needs MO.Redraw")
end

-- ── 6. Clipping at the visible window ───────────────────────────────────
-- Silverleaf has one spot near the middle and one in the far corner:
-- (0.99, 0.99) is at (990, 693) unzoomed — outside the 900x600 window
-- inset at (50, -50) — while (0.45, 0.55) sits well inside.
FG.SelectMaterial("Silverleaf")
check(type(MO._plan) == "table" and MO._plan.material == "Silverleaf",
  "switching the selected material redraws the map without another call")
-- 6a. A window that IS the whole map clips nothing.
scroll:ClearAllPoints()
scroll:SetPoint("TOPLEFT", wmf, "TOPLEFT", 0, 0)
scroll:SetSize(1000, 700)
canvas:ClearAllPoints()
canvas:SetPoint("TOPLEFT", wmf, "TOPLEFT", 0, 0)
canvas:SetSize(1000, 700)
local whole = redraw()
check(type(MO._mapping) == "table" and MO._mapping.window == nil,
  "a window covering the whole map rect clips nothing")
check(whole == 2, "with the whole map visible both Silverleaf pins draw (got "
  .. tostring(whole) .. ")")
-- 6b. The inset window crops the corner spot.
scroll:ClearAllPoints()
scroll:SetPoint("TOPLEFT", wmf, "TOPLEFT", 50, -50)
scroll:SetSize(900, 600)
local cropped = redraw()
check(cropped == 1, "the inset window crops the spot outside it (got "
  .. tostring(cropped) .. ")")
local vis = pinAt(1)
check(type(vis) == "table", "the visible spot still draws")
if type(vis) == "table" then
  near(vis.x, 450, "the visible spot's x is unchanged by the crop")
  near(vis.y, 385, "the visible spot's y is unchanged by the crop")
end

-- ── 7. The gates on the draw itself ─────────────────────────────────────
local function allHidden(pool)
  if type(pool) ~= "table" then return true end
  for _, tex in ipairs(pool) do
    if C.SelfShown(tex) then return false end
  end
  return true
end

FG.SelectMaterial("Peacebloom")
check(redraw() == 4, "back to Peacebloom: four pins")
local beforePins, beforeDots = MO.pinPool, MO.dotPool

-- 7a. The map is showing a zone with no recorded spots for the material.
shownMapID = 1411 -- Durotar
local inDurotar = redraw()
check(inDurotar == 0, "the map on a zone with no recorded spots draws nothing")
check(MO._pinsDrawn == 0 and MO._dotsDrawn == 0,
  "…no pins and no route, and the counts say so")
check(allHidden(beforePins) and allHidden(beforeDots),
  "…and the previous draw's textures are hidden, not left on the map")
check(type(MO._why) == "string" and MO._why == "no finds",
  "…and the module says why (no finds)")
shownMapID = 1429
check(redraw() == 4, "back on Elwynn Forest: the four pins are back")

-- 7b. A leather, cloth or fish material draws nothing, even with finds.
for _, name in ipairs({ "Light Leather", "Linen Cloth", "Deviate Fish" }) do
  FG.SelectMaterial(name)
  local n = redraw()
  check(n == 0, name .. " draws nothing on the map")
  check(MO._why == "kind", name .. " is refused by the kind gate")
  check(allHidden(MO.pinPool) and allHidden(MO.dotPool),
    name .. ": nothing is left drawn")
end

-- 7c. A world map reporting a uiMapID no zone names draws nothing.
FG.SelectMaterial("Peacebloom")
shownMapID = 9999
check(redraw() == 0, "an unmapped uiMapID draws nothing, never a guessed zone")
check(type(MO._why) == "string" and MO._why:find("no zone", 1, true) ~= nil,
  "…and says the zone is unknown")
shownMapID = 1429
check(redraw() == 4, "back on Elwynn Forest: four pins again")

-- 7d. A missing map frame degrades to nothing drawn, never an error.
local keptWMF = WorldMapFrame
WorldMapFrame = nil
local okNoMap, nNoMap = pcall(redraw)
check(okNoMap == true and nNoMap == 0, "no WorldMapFrame: nothing drawn, no error")
WorldMapFrame = keptWMF
check(redraw() == 4, "the map frame back: four pins again")
-- …and a closed map draws nothing either.
wmf:Hide()
check(redraw() == 0, "a closed world map draws nothing")
check(allHidden(MO.pinPool) and allHidden(MO.dotPool), "…and hides what it drew")
wmf:Show()
check(redraw() == 4, "an open world map draws again")

-- 7e. Fail-quiet on the rest of the map API: no readable uiMapID, and a
-- frame with no measurable rect, both degrade to nothing drawn.
local savedGetMapID = wmf.GetMapID
wmf.GetMapID = nil
local okNoID, nNoID = pcall(redraw)
check(okNoID == true and nNoID == 0,
  "a world map that reports no uiMapID draws nothing, no error")
check(type(MO._why) == "string" and MO._why:find("uiMapID", 1, true) ~= nil,
  "…and says the map reported no uiMapID")
wmf.GetMapID = savedGetMapID
check(redraw() == 4, "the map ID back: four pins again")
local keptFrame = WorldMapFrame
WorldMapFrame = {
  IsShown = function() return true end,
  GetMapID = function() return 1429 end,
}
local okNoRect, nNoRect = pcall(redraw)
check(okNoRect == true and nNoRect == 0,
  "a world map with no measurable rect draws nothing, no error")
check(type(MO._why) == "string" and MO._why:find("measurable", 1, true) ~= nil,
  "…and names the unmeasurable frame")
WorldMapFrame = keptFrame
check(redraw() == 4, "the real map frame back: four pins again")

-- ── 8. The toggle ───────────────────────────────────────────────────────
check(type(FG.MapRouteEnabled) == "function" and type(FG.SetMapRouteEnabled) == "function",
  "the toggle API exists (FG.MapRouteEnabled / FG.SetMapRouteEnabled)")
if type(FG.MapRouteEnabled) == "function" and type(FG.SetMapRouteEnabled) == "function" then
  check(FG.MapRouteEnabled() == true, "the map route is on by default")
  FG.SetMapRouteEnabled(false)
  check(FG.MapRouteEnabled() == false, "SetMapRouteEnabled(false) stores off")
  check(MO._pinsDrawn == 0 and MO._dotsDrawn == 0,
    "toggle off: pins and route are gone")
  check(allHidden(MO.pinPool) and allHidden(MO.dotPool),
    "toggle off: every drawn texture is hidden")
  check(redraw() == 0, "toggle off: a redraw draws nothing")
  check(MightiePackDB.forager ~= nil and MightiePackDB.forager.mapRoute == false,
    "the setting is stored in MightiePackDB.forager.mapRoute, not ForagerDB")
  FG.SetMapRouteEnabled(true)
  check(FG.MapRouteEnabled() == true, "SetMapRouteEnabled(true) stores on")
  check(MO._pinsDrawn == 4 and MO._dotsDrawn == 12,
    "toggle on: pins and route are back without another call (the toggle redraws)")

  -- The tab's own checkbox is the control.
  check(TAB.Render() == true, "the Forager tab renders")
  local w = TAB.widgets
  check(type(w) == "table" and type(w.mapRouteCheck) == "table",
    "the Forager tab builds a map-route checkbox")
  if type(w.mapRouteCheck) == "table" then
    check(type(w.mapRouteCheckLabel) == "table"
      and w.mapRouteCheckLabel.text == "Map route",
      "the checkbox is labelled 'Map route'")
    check(C.SelfShown(w.mapRouteCheck) == true, "the checkbox is shown on the tab")
    check(w.mapRouteCheck:GetChecked() == true, "the box reads the stored setting (on)")
    if type(w.otgCheck) == "table" then
      local overlap = C.Overlaps(w.mapRouteCheck, w.otgCheck)
      check(not overlap, "the map-route box does not overlap the On the Grind box")
    end
    local function clickMapRoute(checked)
      w.mapRouteCheck:SetChecked(checked)
      local fn = w.mapRouteCheck:GetScript("OnClick")
      check(type(fn) == "function", "the map-route checkbox has an OnClick handler")
      if type(fn) == "function" then fn(w.mapRouteCheck) end
    end
    clickMapRoute(false)
    check(FG.MapRouteEnabled() == false, "unticking the box switches the map route off")
    check(MO._pinsDrawn == 0 and allHidden(MO.pinPool) and allHidden(MO.dotPool),
      "unticking the box leaves nothing drawn on the map")
    check(w.mapRouteCheck:GetChecked() == false, "the box stays unticked")
    clickMapRoute(true)
    check(FG.MapRouteEnabled() == true, "ticking the box switches the map route back on")
    check(MO._pinsDrawn == 4, "ticking the box draws the pins again")
    check(w.mapRouteCheck:GetChecked() == true, "the box stays ticked")
    -- The box reads the setting on every render, wherever it was written.
    FG.SetMapRouteEnabled(false)
    TAB.Render()
    check(w.mapRouteCheck:GetChecked() == false,
      "Render unticks the box for a setting changed elsewhere")
    FG.SetMapRouteEnabled(true)
    TAB.Render()
    check(w.mapRouteCheck:GetChecked() == true,
      "Render ticks the box for a setting changed elsewhere")
  end
end

if failed == 0 then
  print(string.format("forager_map_route_spec: %d check(s), 0 failed", checks))
  print("forager_map_route_spec: ok")
else
  print(string.format("forager_map_route_spec: %d of %d check(s) failed",
    failed, checks))
  os.exit(1)
end
