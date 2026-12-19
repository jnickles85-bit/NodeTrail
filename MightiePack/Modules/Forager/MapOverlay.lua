-- MightiePack / Forager — the world-map overlay: the player's recorded
-- spots for the selected herb or ore, drawn as pins on the world map, and
-- one loose guided route through them (owner design, 2026-12-18).
--
-- The design the owner ruled:
--   * Pins for the recorded spots of the zone the world map is showing,
--     for the material selected on the Forager tab.
--   * One loose guided route — a nearest-neighbour circuit through the
--     recorded spots, straight segments, closed loop, drawn as-is.
--   * Herbing and mining only (a KIND check, not a name list): leather,
--     cloth and fish draw nothing.
--   * One on/off toggle on the Forager tab; off = pins and route gone.
--   * World map only in v1 — no minimap.
--
-- Nothing here invents a coordinate. The spots are the player's own
-- finds (ForagerDB.finds by way of FG.FindsFor), the uiMapID comes from
-- the sourced D.ZoneMapIDs table (FG.MapIDFor) — a zone with no row
-- draws nothing — and the material list never feeds a shipped node
-- database into this file.
--
-- ── THE CLIENT TRAP THIS FILE IS BUILT AROUND ──────────────────────────
-- WorldMapFrame:GetCanvas() is NOT composited on this client: children
-- parented to the canvas do not render however healthy the frame reports
-- (a parent ladder of identical squares on the live client proved it
-- during the NodeTrail route work). So the overlay host is parented to
-- WorldMapFrame itself, and the map fractions are PROJECTED onto the map
-- rect measured in WorldMapFrame's own pixel space:
--
--   ground  = the canvas (the frame the fractions are pixels in) or, on
--             a client without one, the ScrollContainer
--   rect    = ProjectRect(WorldMapFrame, ground)      -- the whole map
--   visible = ProjectRect(WorldMapFrame, ScrollContainer) -- the window
--   window  = IntersectRect(rect, visible)            -- what is on screen
--
-- Every box is measured on screen at draw time, so a zoomed map is a
-- wider rect and a scrolled map a shifted one, and the overlay re-measures
-- on every hook (map show, size, zoom, scroll, WORLD_MAP_UPDATE).
-- Projecting once and keeping the pixels IS the drift this avoids.
--
-- Every client surface is probed and guarded: a missing map API, an
-- unmeasurable frame or a zone with no uiMapID degrades to nothing drawn,
-- never an error (the module's fail-quiet rule).

local _, pkg = ...

local FG = pkg.Forager
if type(FG) ~= "table" then return end
local D = pkg.ForagerData

local MO = {}
FG.MapOverlay = MO

-- ── Sizes and colours ───────────────────────────────────────────────────
MO.PIN_SIZE = 12       -- px, the recorded spot's pin (look B, Jeremy's pick Dec 18, 2026)
MO.PIN_EDGE = 2        -- px of dark outline around a pin
MO.DOT_SIZE = 5        -- px, one dash of the guided route
MO.DOT_EDGE = 1        -- px of dark outline around a route dot
MO.DOT_SPACING = 18    -- px along the route between dashes
MO.SOLID = "Interface\\Buttons\\WHITE8X8"

-- The window has to be a real, substantial subset of the map rect to crop
-- at all: a window that covers (nearly) everything is no clipping, and a
-- sliver is more likely a measurement accident than a real viewport.
MO.CLIP_MIN_FRACTION = 0.05
MO.CLIP_MAX_FRACTION = 0.999

local function colour(token, alpha, fr, fg, fb)
  local T = pkg.Theme
  if type(T) == "table" and type(T.R) == "function" then
    local ok, r, g, b, a = pcall(T.R, token, alpha)
    if ok and type(r) == "number" and type(g) == "number" and type(b) == "number" then
      return r, g, b, (a or alpha or 1)
    end
  end
  return fr, fg, fb, alpha or 1
end

local function pinColour() return colour("accent", 1, 0.855, 0.690, 0.365) end
local function routeColour() return colour("accentDim", 1, 0.480, 0.385, 0.200) end
local function edgeColour() return 0.10, 0.08, 0.05, 1 end

-- ── Guarded client calls ────────────────────────────────────────────────
local function call(obj, name, ...)
  local f = type(obj) == "table" and obj[name]
  if type(f) ~= "function" then return nil end
  local ok, a = pcall(f, obj, ...)
  if not ok then return nil end
  return a
end

local function callGlobal(name, ...)
  local f = rawget(_G, name)
  if type(f) ~= "function" then return nil end
  local ok, a = pcall(f, ...)
  if not ok then return nil end
  return a
end

-- ── Settings: the one on/off toggle ─────────────────────────────────────
-- The toggle lives in the module settings (MightiePackDB.forager), beside
-- the pack's other module settings — never in ForagerDB, whose finds store
-- stays presence-only (R5). Default ON: the feature is the card's own
-- deliverable, and a player who never opens the tab still sees their
-- recorded spots on the map once there are any.
FG.MAP_ROUTE_DEFAULT = true

local function settingsRoot()
  local root
  if type(pkg.GetSettings) == "function" then
    local ok, r = pcall(pkg.GetSettings)
    if ok and type(r) == "table" then root = r end
  end
  if type(root) ~= "table" then
    if type(MightiePackDB) ~= "table" then MightiePackDB = {} end
    root = MightiePackDB
  end
  return root
end

local function foragerSettings()
  local root = settingsRoot()
  local s = root.forager
  if s ~= nil and type(s) ~= "table" then
    local bad = s
    s = {}
    root.forager = s
    if type(root._corrupt) == "table" then
      root._corrupt.forager = bad
    elseif root._corrupt == nil then
      root._corrupt = { forager = bad }
    else
      root._corrupt = { kept = root._corrupt, forager = bad }
    end
    if type(pkg.Print) == "function" then
      pkg.Print("MightiePackDB.forager was not a table; the old value was kept under "
        .. "MightiePackDB._corrupt.forager and the Forager settings were reset.")
    end
  end
  if type(s) ~= "table" then
    s = {}
    root.forager = s
  end
  return s
end

--- Is the map route (pins + guided line) switched on? Absent = the default
--- (on); any stored non-true value reads as off — a saved garbage value
--- never draws anything.
function FG.MapRouteEnabled()
  local s = foragerSettings()
  local v = s.mapRoute
  if v == nil then return FG.MAP_ROUTE_DEFAULT == true end
  return v == true
end

--- The toggle's one writer (the tab's checkbox). Redraws the overlay at
--- once, so off = gone and on = back without waiting for the next map event.
function FG.SetMapRouteEnabled(on)
  local s = foragerSettings()
  s.mapRoute = on and true or false
  if type(MO.Refresh) == "function" then pcall(MO.Refresh) end
  return s.mapRoute
end

function FG.ToggleMapRoute()
  return FG.SetMapRouteEnabled(not FG.MapRouteEnabled())
end

-- ── The route order: a nearest-neighbour closed loop ────────────────────
local function dist2(ax, ay, bx, by)
  local dx, dy = ax - bx, ay - by
  return dx * dx + dy * dy
end

--- The route through a material's recorded spots in one zone: a
--- nearest-neighbour circuit, closed back to its first spot.
---
--- Deterministic by construction:
---   * the walk starts at the FIRST recorded spot (index 1 — the store's
---     own order, which is the order the spots were recorded in);
---   * from the current spot it steps to the nearest unvisited spot, and a
---     TIE always goes to the LOWER original index (the scan runs in index
---     order and only a strictly closer spot can displace the incumbent).
--- Returns { order = {index...}, points = { {x,y}, ... }, count = n,
--- closed = true } — `points` repeats the first point at the end, so the
--- polyline is the closed loop drawn as-is (straight segments, no
--- smoothing, no hull). Spots without numeric x/y cannot be placed and are
--- skipped. One spot keeps a single point (a pin, no line); no spots → nil.
function FG.BuildRoute(spots)
  local pts = {}
  if type(spots) == "table" then
    for _, spot in ipairs(spots) do
      if type(spot) == "table" and type(spot.x) == "number"
        and type(spot.y) == "number" then
        pts[#pts + 1] = { x = spot.x, y = spot.y }
      end
    end
  end
  if #pts == 0 then return nil end
  local order = { 1 }
  if #pts > 1 then
    local used = { [1] = true }
    local cur = 1
    for _ = 2, #pts do
      local best, bestD = nil, nil
      for i = 1, #pts do
        if not used[i] then
          local d = dist2(pts[cur].x, pts[cur].y, pts[i].x, pts[i].y)
          if bestD == nil or d < bestD then
            best, bestD = i, d
          end
        end
      end
      used[best] = true
      order[#order + 1] = best
      cur = best
    end
  end
  local points = {}
  for i = 1, #order do
    local p = pts[order[i]]
    points[i] = { x = p.x, y = p.y }
  end
  -- Closed loop: back to the first spot, drawn as-is. A single spot has no
  -- loop to close — it is a pin and nothing more.
  if #points > 1 then
    points[#points + 1] = { x = points[1].x, y = points[1].y }
  end
  return { order = order, points = points, count = #order, closed = #points > 1 }
end

-- ── The gates: may this material, in this zone, draw at all? ───────────
-- Herbing and mining only. A KIND check: leather (skinning), cloth and
-- fish draw nothing under this feature.
FG.MAP_ROUTE_KINDS = { herb = true, ore = true }

--- The plan for one material in one zone, or nil plus the reason it draws
--- nothing. The gates, in order:
---   "unknown material" — not one of the floor's materials;
---   "kind"             — leather, cloth or fish (or any non-gathering kind);
---   "no zone"          — no zone name;
---   "no map id"        — the zone has no sourced uiMapID (D.ZoneMapIDs):
---                        draw nothing there, never guess an ID;
---   "no finds"         — the player has no recorded spot in that zone.
--- The plan carries the spots (recorded order) and the route through them.
function FG.MapPlan(itemName, zone)
  if type(itemName) ~= "string" or itemName == "" then
    return nil, "no material"
  end
  local mat = D and D.ByName and D.ByName[itemName]
  if type(mat) ~= "table" then return nil, "unknown material" end
  if not FG.MAP_ROUTE_KINDS[mat.kind] then return nil, "kind" end
  if type(zone) ~= "string" or zone == "" then return nil, "no zone" end
  local mapID = FG.MapIDFor(zone)
  if type(mapID) ~= "number" then return nil, "no map id" end
  local byZone = FG.FindsFor(itemName)
  local spots = type(byZone) == "table" and byZone[zone] or nil
  local valid = {}
  if type(spots) == "table" then
    for _, spot in ipairs(spots) do
      if type(spot) == "table" and type(spot.x) == "number"
        and type(spot.y) == "number" then
        valid[#valid + 1] = spot
      end
    end
  end
  if #valid == 0 then return nil, "no finds" end
  local route = FG.BuildRoute(valid)
  if not route then return nil, "no finds" end
  return {
    material = itemName,
    kind = mat.kind,
    zone = zone,
    mapID = mapID,
    spots = valid,
    route = route,
  }
end

-- ── Zone lookup by uiMapID ──────────────────────────────────────────────
-- The reverse of the sourced D.ZoneMapIDs table: which zone is the world
-- map showing? Built once; every ID in the shipped table is unique, and if
-- two ever shared one the alphabetically first zone wins (deterministic).
local zoneByMapID = nil

function FG.ZoneForMapID(mapID)
  if type(mapID) ~= "number" then return nil end
  if type(zoneByMapID) ~= "table" then
    zoneByMapID = {}
    local map = D and D.ZoneMapIDs
    if type(map) == "table" then
      local names = {}
      for zone in pairs(map) do
        if type(zone) == "string" then names[#names + 1] = zone end
      end
      table.sort(names)
      for _, zone in ipairs(names) do
        local id = map[zone]
        if type(id) == "number" and zoneByMapID[id] == nil then
          zoneByMapID[id] = zone
        end
      end
    end
  end
  return zoneByMapID[mapID]
end

-- ── Pure projection geometry ────────────────────────────────────────────
-- The arithmetic behind the compositing-trap workaround, with no WoW calls
-- in it, so it can be checked on known fixtures:
--   ProjectRect(host, map) — the map rect expressed in the host frame's
--     own pixel space, +y down from the host's TOP;
--   IntersectRect(a, b)    — the part of a that b covers (the visible
--     window of a zoomed map);
--   FractionToPixel(fx,fy,rect) — map fraction → host pixels.
-- A "box" is { left, top, width, height, scale } in the numbers the client
-- itself answers (GetLeft/GetTop are in the frame's own scaled units, so
-- screen px = value * scale).

local function finite(v)
  return type(v) == "number" and v == v and v > -1e9 and v < 1e9
end

local function boxOk(box)
  if type(box) ~= "table" then return false end
  if not finite(box.left) or not finite(box.top) then return false end
  if not finite(box.scale) or box.scale <= 0 then return false end
  return true
end

--- The rect of `map` — the frame whose pixel space the map fractions are
--- measured in — in `host`'s own pixel space, +y down from the host's TOP.
--- That is the space a child of `host` is anchored in, so a point at
--- (rect.left + fx * rect.width, rect.top + fy * rect.height) lands exactly
--- on the map feature the fraction names. Both boxes are measured on screen
--- at draw time, so zoom and scroll are already inside them. Returns the
--- rect or nil plus a reason.
function FG.ProjectRect(host, map)
  if not boxOk(host) then
    return nil, "the host frame has no measurable screen rect"
  end
  if not boxOk(map) then
    return nil, "the map frame has no measurable screen rect"
  end
  if not finite(map.width) or not finite(map.height)
    or map.width <= 0 or map.height <= 0 then
    return nil, "the map frame has no measurable size"
  end
  local hs, ms = host.scale, map.scale
  local rect = {
    left = (map.left * ms - host.left * hs) / hs,
    top = (host.top * hs - map.top * ms) / hs,
    width = map.width * ms / hs,
    height = map.height * ms / hs,
  }
  if not finite(rect.width) or not finite(rect.height)
    or rect.width <= 0 or rect.height <= 0 then
    return nil, "the projected map rect is empty"
  end
  return rect
end

--- The part of `a` that `b` covers; nil when they do not overlap.
function FG.IntersectRect(a, b)
  if type(a) ~= "table" or type(b) ~= "table" then return nil end
  if not finite(a.left) or not finite(a.top)
    or not finite(a.width) or not finite(a.height) then return nil end
  if not finite(b.left) or not finite(b.top)
    or not finite(b.width) or not finite(b.height) then return nil end
  if a.width <= 0 or a.height <= 0 or b.width <= 0 or b.height <= 0 then
    return nil
  end
  local left = math.max(a.left, b.left)
  local top = math.max(a.top, b.top)
  local right = math.min(a.left + a.width, b.left + b.width)
  local bottom = math.min(a.top + a.height, b.top + b.height)
  if right <= left or bottom <= top then return nil end
  return { left = left, top = top, width = right - left, height = bottom - top }
end

--- Map fraction (0..1) → pixels from the rectangle's left/top, +y down.
--- Returns nil when the point or the rectangle is unusable.
function FG.FractionToPixel(fx, fy, rect)
  if type(rect) ~= "table" then return nil end
  local width, height = rect.width, rect.height
  if not finite(width) or not finite(height) or width <= 0 or height <= 0 then
    return nil
  end
  if not finite(fx) or not finite(fy) then return nil end
  return (rect.left or 0) + fx * width, (rect.top or 0) + fy * height
end

-- ── Measuring the live client's map frames ──────────────────────────────
local function measureBox(frame)
  if type(frame) ~= "table" then return nil end
  local left = call(frame, "GetLeft")
  local top = call(frame, "GetTop")
  local w = call(frame, "GetWidth")
  local h = call(frame, "GetHeight")
  if type(left) ~= "number" or type(top) ~= "number"
    or type(w) ~= "number" or type(h) ~= "number" then
    return nil
  end
  if left ~= left or top ~= top or w ~= w or h ~= h or w <= 0 or h <= 0 then
    return nil
  end
  local scale = call(frame, "GetEffectiveScale")
  if type(scale) ~= "number" or scale ~= scale or scale <= 0 then
    scale = call(frame, "GetScale")
  end
  if type(scale) ~= "number" or scale ~= scale or scale <= 0 then
    scale = 1
  end
  return { left = left, top = top, width = w, height = h, scale = scale }
end

local function getCanvas(mapFrame)
  if type(mapFrame) ~= "table" or type(mapFrame.GetCanvas) ~= "function" then
    return nil
  end
  local ok, canvas = pcall(mapFrame.GetCanvas, mapFrame)
  if ok and type(canvas) == "table" then return canvas end
  return nil
end

local function displayedMapID(mapFrame)
  local id = call(mapFrame, "GetMapID")
  if type(id) == "number" and id > 0 then return id end
  id = callGlobal("GetCurrentMapAreaID")
  if type(id) == "number" and id > 0 then return id end
  local ok, field = pcall(function() return mapFrame.mapID end)
  if ok and type(field) == "number" and field > 0 then return field end
  return nil
end

--- Measure the map's projection in WorldMapFrame's own pixel space.
--- Returns { wmf, scroll, canvas, rect, visible, window, mode, reason }:
---   rect    the whole map, projected onto WorldMapFrame;
---   visible the ScrollContainer projected onto WorldMapFrame — the window
---           the player actually sees the map through;
---   window  the intersection of the two, only when it is a real subset
---           (5%..99.9% of the map's area) — otherwise the whole rect is
---           the visible map and nothing is clipped.
--- nil + reason when the client cannot be measured (nothing is drawn).
function MO.Mapping(mapFrame)
  local wmf = measureBox(mapFrame)
  if not wmf then
    return nil, "WorldMapFrame has no measurable GetLeft/GetTop/GetWidth/GetHeight"
  end
  local scrollFrame = mapFrame.ScrollContainer
  local scroll = measureBox(scrollFrame)
  local canvasFrame = getCanvas(mapFrame)
  local canvas = measureBox(canvasFrame)
  -- The ground: the frame the fractions are pixels in. The canvas is that
  -- frame; the ScrollContainer is the honest second choice when the client
  -- exposes no measurable canvas.
  local ground, groundLabel = canvas, "canvas"
  if not ground then
    ground, groundLabel = scroll, "ScrollContainer"
  end
  if not ground then
    return nil, "no measurable map ground (no canvas, no ScrollContainer)"
  end
  local rect, why = FG.ProjectRect(wmf, ground)
  if not rect then
    return nil, "the map rect could not be projected (" .. tostring(why) .. ")"
  end
  local m = {
    wmf = wmf,
    scroll = scroll,
    canvas = canvas,
    ground = groundLabel,
    rect = rect,
    mode = "frame",
  }
  if scroll then
    local visible = FG.ProjectRect(wmf, scroll)
    if visible then
      m.visible = visible
      local inside = FG.IntersectRect(rect, visible)
      if inside then
        local area = inside.width * inside.height
        local total = rect.width * rect.height
        if area >= total * MO.CLIP_MIN_FRACTION
          and area < total * MO.CLIP_MAX_FRACTION then
          m.window = inside
        end
      end
    end
  end
  return m
end

-- ── The overlay host and its pooled textures ────────────────────────────
-- The host is a child of WorldMapFrame (the frame this client composites),
-- covering it; every texture is anchored in the host's pixel space.

local function raiseHost(host, mapFrame)
  local level = call(mapFrame, "GetFrameLevel")
  local top = type(level) == "number" and level or 0
  local kids = call(mapFrame, "GetChildren")
  if type(kids) == "table" then
    local mw, mh = call(mapFrame, "GetWidth"), call(mapFrame, "GetHeight")
    for _, kid in ipairs(kids) do
      if type(kid) == "table" and kid ~= host then
        local shown = call(kid, "IsShown")
        local w, h = call(kid, "GetWidth"), call(kid, "GetHeight")
        if shown ~= false and type(w) == "number" and type(h) == "number"
          and (type(mw) ~= "number" or w >= mw * 0.5)
          and (type(mh) ~= "number" or h >= mh * 0.5) then
          local l = call(kid, "GetFrameLevel")
          if type(l) == "number" and l > top then top = l end
        end
      end
    end
  end
  local cur = call(host, "GetFrameLevel")
  local wanted = top + 5
  if type(cur) ~= "number" or cur < wanted then
    call(host, "SetFrameLevel", wanted)
  end
end

local function ensureHost(mapFrame)
  if type(MO.host) == "table" and MO._hostParent == mapFrame then
    return MO.host
  end
  if type(MO.host) == "table" then
    -- A different map frame replaced the one the host was built on: hide the
    -- old host (its pooled textures are its children) before building anew.
    call(MO.host, "Hide")
    MO.host = nil
  end
  if type(CreateFrame) ~= "function" then return nil end
  local ok, host = pcall(CreateFrame, "Frame", nil, mapFrame)
  if not ok or type(host) ~= "table" then return nil end
  call(host, "SetAllPoints", mapFrame)
  local strata = call(mapFrame, "GetFrameStrata")
  if type(strata) == "string" then call(host, "SetFrameStrata", strata) end
  local level = call(mapFrame, "GetFrameLevel")
  if type(level) == "number" then call(host, "SetFrameLevel", level + 10) end
  MO.host = host
  MO._hostParent = mapFrame
  MO.pinPool = {}
  MO.dotPool = {}
  MO.pinEdgePool = {}
  MO.dotEdgePool = {}
  return host
end

local function applyColour(tex, r, g, b, a)
  if type(tex) ~= "table" then return end
  if type(tex.SetColorTexture) == "function" then
    local ok = pcall(tex.SetColorTexture, tex, r, g, b, a)
    if ok then return end
  end
  call(tex, "SetTexture", MO.SOLID)
  call(tex, "SetVertexColor", r, g, b, a)
end

local function acquire(pool, index, host, size, colourFn)
  local tex = pool[index]
  if type(tex) == "table" then return tex end
  if type(host.CreateTexture) ~= "function" then return nil end
  local ok, t = pcall(host.CreateTexture, host, nil, "OVERLAY")
  if not ok or type(t) ~= "table" then return nil end
  call(t, "SetSize", size, size)
  applyColour(t, colourFn())
  pool[index] = t
  return t
end

local function retire(pool, used)
  for i = used + 1, #pool do
    call(pool[i], "Hide")
  end
end

local function paintAt(tex, host, x, y, size)
  if type(tex) ~= "table" then return false end
  call(tex, "SetSize", size, size)
  call(tex, "ClearAllPoints")
  call(tex, "SetPoint", "CENTER", host, "TOPLEFT", x, -y)
  call(tex, "Show")
  return true
end

local function inWindow(x, y, window)
  if type(window) ~= "table" then return true end
  return x >= window.left and x <= window.left + window.width
    and y >= window.top and y <= window.top + window.height
end

-- Dots along one straight segment, evenly spaced, sampled at the middle of
-- each band so no dot lands on a pin. Deterministic: the count is the
-- segment's length over the spacing, floored, at least 1.
local function eachDot(x1, y1, x2, y2, spacing, fn)
  local dx, dy = x2 - x1, y2 - y1
  local len = math.sqrt(dx * dx + dy * dy)
  if len < 1e-6 or type(spacing) ~= "number" or spacing <= 0 then return end
  local n = math.floor(len / spacing)
  if n < 1 then n = 1 end
  for i = 0, n - 1 do
    local t = (i + 0.5) / n
    fn(x1 + dx * t, y1 + dy * t)
  end
end

-- ── Hide / redraw ───────────────────────────────────────────────────────
--- Hide everything the overlay drew and say why (the last attempt's reason
--- is kept on the module for the diag: a hide must clear what it reports).
function MO.Hide(why)
  retire(type(MO.pinPool) == "table" and MO.pinPool or {}, 0)
  retire(type(MO.dotPool) == "table" and MO.dotPool or {}, 0)
  retire(type(MO.pinEdgePool) == "table" and MO.pinEdgePool or {}, 0)
  retire(type(MO.dotEdgePool) == "table" and MO.dotEdgePool or {}, 0)
  MO._pins = {}
  MO._dots = {}
  MO._pinsDrawn = 0
  MO._dotsDrawn = 0
  MO._plan = nil
  MO._mapping = nil
  MO._why = why
  return 0
end

--- The whole draw: gates, measurement, projection, pins, route.
--- Returns the number of pins drawn (0 = nothing drawn, MO._why says why).
function MO.Redraw()
  local mapFrame = rawget(_G, "WorldMapFrame")
  if type(mapFrame) ~= "table" then return MO.Hide("no WorldMapFrame") end
  if not FG.MapRouteEnabled() then return MO.Hide("the map route is switched off") end
  local shown = call(mapFrame, "IsShown")
  if shown == false then return MO.Hide("the world map is closed") end
  local mapID = displayedMapID(mapFrame)
  if not mapID then return MO.Hide("the world map reports no uiMapID") end
  local zone = FG.ZoneForMapID(mapID)
  if not zone then return MO.Hide("no zone names map " .. tostring(mapID)) end
  local plan, why = FG.MapPlan(FG.SelectedMaterial(), zone)
  if not plan then return MO.Hide(why or "nothing to draw") end
  local mapping, mwhy = MO.Mapping(mapFrame)
  if not mapping then return MO.Hide(mwhy or "the map rect cannot be measured") end
  local host = ensureHost(mapFrame)
  if not host then return MO.Hide("no overlay host (CreateFrame failed)") end
  raiseHost(host, mapFrame)

  MO._mapping = mapping
  MO._plan = plan
  local rect = mapping.rect
  local window = mapping.window

  local pinCol = pinColour
  local routeCol = routeColour
  local edgeCol = edgeColour

  -- 1. Pins for the recorded spots, in recorded order.
  local pins = 0
  local pinPts = {}
  for _, spot in ipairs(plan.spots) do
    local x, y = FG.FractionToPixel(spot.x, spot.y, rect)
    if x and inWindow(x, y, window) then
      local etex = acquire(MO.pinEdgePool, pins + 1, host, MO.PIN_SIZE + 2 * MO.PIN_EDGE, edgeCol)
      local tex = acquire(MO.pinPool, pins + 1, host, MO.PIN_SIZE, pinCol)
      if tex and paintAt(tex, host, x, y, MO.PIN_SIZE) then
        if etex then paintAt(etex, host, x, y, MO.PIN_SIZE + 2 * MO.PIN_EDGE) end
        pins = pins + 1
        pinPts[pins] = { x = x, y = y }
      elseif etex then
        call(etex, "Hide")
      end
    end
  end
  retire(MO.pinPool, pins)
  retire(MO.pinEdgePool, pins)

  -- 2. The guided route: straight segments of the closed loop, as dots.
  local dots = 0
  local dotPts = {}
  local route = plan.route
  local points = type(route) == "table" and route.points or {}
  for i = 1, #points - 1 do
    local a, b = points[i], points[i + 1]
    local x1, y1 = FG.FractionToPixel(a.x, a.y, rect)
    local x2, y2 = FG.FractionToPixel(b.x, b.y, rect)
    if x1 and x2 then
      eachDot(x1, y1, x2, y2, MO.DOT_SPACING, function(cx, cy)
        if not inWindow(cx, cy, window) then return end
        local etex = acquire(MO.dotEdgePool, dots + 1, host, MO.DOT_SIZE + 2 * MO.DOT_EDGE, edgeCol)
        local tex = acquire(MO.dotPool, dots + 1, host, MO.DOT_SIZE, routeCol)
        if tex and paintAt(tex, host, cx, cy, MO.DOT_SIZE) then
          if etex then paintAt(etex, host, cx, cy, MO.DOT_SIZE + 2 * MO.DOT_EDGE) end
          dots = dots + 1
          dotPts[dots] = { x = cx, y = cy }
        elseif etex then
          call(etex, "Hide")
        end
      end)
    end
  end
  retire(MO.dotPool, dots)
  retire(MO.dotEdgePool, dots)

  MO._pins = pinPts
  MO._dots = dotPts
  MO._pinsDrawn = pins
  MO._dotsDrawn = dots
  MO._why = nil
  return pins
end

-- ── Hooks: re-measure on every map change ───────────────────────────────
local function hookFrame(frame, event, fn)
  if type(frame) ~= "table" or type(frame.HookScript) ~= "function" then
    return false
  end
  local ok = pcall(frame.HookScript, frame, event, fn)
  return ok == true or ok == nil
end

--- Hook the map's surfaces that change the projection: show, size, zoom
--- (OnMapChanged / OnCanvasScaleChanged / SetZoom / SetMapZoom), scroll
--- (ScrollContainer's own scripts) and the WORLD_MAP_UPDATE event. Every
--- hook is best-effort; a client that fires none of them still redraws on
--- the event frame and on every tab render.
function MO.EnsureMapHooks()
  if MO._mapHooked then return true end
  local mapFrame = rawget(_G, "WorldMapFrame")
  if type(mapFrame) ~= "table" then
    -- A load-on-demand world map: hook its arrival when the client offers
    -- the seam, instead of polling for it.
    if not MO._waitingForMap then
      local eu = rawget(_G, "EventUtil")
      if type(eu) == "table" and type(eu.ContinueOnAddOnLoaded) == "function" then
        local ok = pcall(eu.ContinueOnAddOnLoaded, "Blizzard_WorldMap", function()
          MO.EnsureMapHooks()
          MO.Redraw()
        end)
        if ok then MO._waitingForMap = true end
      end
    end
    return false
  end
  MO._mapHooked = true
  local function redraw() pcall(MO.Redraw) end
  hookFrame(mapFrame, "OnShow", redraw)
  hookFrame(mapFrame, "OnSizeChanged", redraw)
  if type(hooksecurefunc) == "function" then
    local methods = { "OnMapChanged", "OnCanvasScaleChanged", "SetZoom", "SetMapZoom" }
    for _, method in ipairs(methods) do
      pcall(hooksecurefunc, mapFrame, method, redraw)
    end
  end
  local scroll = mapFrame.ScrollContainer
  if type(scroll) == "table" then
    local events = { "OnSizeChanged", "OnScrollRangeChanged", "OnVerticalScroll" }
    for _, ev in ipairs(events) do
      hookFrame(scroll, ev, redraw)
    end
  end
  local canvas = getCanvas(mapFrame)
  if type(canvas) == "table" then
    hookFrame(canvas, "OnSizeChanged", redraw)
  end
  return true
end

--- The module's one init point (called from FG.EnableRuntime): an event
--- frame for the map updates and login, the map hooks if the map exists,
--- and one draw. A pack with Forager off never runs any of this.
function MO.Enable()
  if type(MO._events) ~= "table" and type(CreateFrame) == "function" then
    local ok, f = pcall(CreateFrame, "Frame")
    if ok and type(f) == "table" then
      MO._events = f
      if type(f.SetScript) == "function" then
        pcall(f.SetScript, f, "OnEvent", function(_, event)
          if event == "WORLD_MAP_UPDATE" or event == "PLAYER_LOGIN"
            or event == "PLAYER_ENTERING_WORLD" then
            MO.EnsureMapHooks()
            pcall(MO.Redraw)
          end
        end)
      end
      if type(f.RegisterEvent) == "function" then
        pcall(f.RegisterEvent, f, "WORLD_MAP_UPDATE")
        pcall(f.RegisterEvent, f, "PLAYER_LOGIN")
        pcall(f.RegisterEvent, f, "PLAYER_ENTERING_WORLD")
      end
    end
  end
  MO.EnsureMapHooks()
  pcall(MO.Redraw)
  return true
end

--- Re-run the draw (and make sure the hooks exist): the tab's selection and
--- the toggle both come through here.
function MO.Refresh()
  MO.EnsureMapHooks()
  return MO.Redraw()
end
