-- forager_answer_width_spec.lua — outside audit MP-1 (Dec 2026).
--
-- The answer scroll child's width was measured ONCE at build, from
-- the answer host — and before the window has been laid out the host
-- reads 0, so the child could be built at width 0 and stay there:
-- the column's lines then measure against nothing. The fix, and what
-- this spec pins:
--
--   1. RESTATED IN RENDER. TAB.Render, next to the SetHeight that
--      sizes the child to the stacked column, reads the answer
--      host's width and SetWidths the child whenever the host reads
--      > 0. A host still reading 0 leaves the built width alone.
--   2. THE #222 SEAM HOLDS. The child's height still equals the sum
--      of the measured row heights of the slots Render stacked —
--      each slot sits at the cumulative offset of the advances above
--      it, and the total is the child's height. Pinned over plain
--      lines and over zone buttons, whose labels are measured the
--      same way.
--
-- The build-before-layout state is reproduced by giving the tab's
-- host a width too small for the answer panel (its left edge sits at
-- the panel offset), so the panel — and the build's one measurement
-- of it — resolves to 0, then widening the host to a real window.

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

WorldMapFrame = {
  Show = function() end,
  SetMapID = function() end,
}
UiMapPoint = {
  CreateFromCoordinates = function(id, x, y)
    return { uiMapID = id, position = { x = x, y = y } }
  end,
}
C_Map.GetPlayerMapPosition = function() return { GetXY = function() return 0.40, 0.60 end } end
C_Map.SetUserWaypoint = function() end
GetRealZoneText = function() return "Elwynn Forest" end
GetSubZoneText = function() return "" end
ForagerDB = nil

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
check(type(FG) == "table", "the Forager module loaded")
local ROW_H = (type(T) == "table" and type(T.size) == "table"
  and T.size.foragerRowH) or 18

-- The host starts too narrow for the answer panel: the panel's left
-- edge is at the panel offset, so at this host width the panel — and
-- the build's single measurement of it — resolves to 0.
local host = C.NewFrame("Frame", nil, UIParent)
host:SetSize(200, 576)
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

FG._profs = { Herbalism = 100 }

-- Long zone names: at the real panel width their answer lines wrap,
-- so at least one slot's measured advance beats the row pitch — the
-- measured-stack seam is exercised, not just the pitch.
for i = 1, 6 do
  local zone = ("The Extremely Long And Winding Valley Of The Overflow "
    .. "Flats And Associated Territories, Reach %02d"):format(i)
  check(FG.RecordFind("Linen Cloth", { zone = zone, x = 0.10 + i * 0.001, y = 0.50 }) == true,
    "recorded a find in reach " .. i)
end
FG.SelectMaterial("Linen Cloth")

-- ── Leg 1: built before layout — the child is width 0 ────────────────
check(TAB.Render() == true, "the tab renders (build, pre-layout)")
local w = TAB.widgets
check(type(w) == "table" and type(w.answerContent) == "table",
  "the answer column has a scroll child")
check(type(w) == "table" and type(w.answerHost) == "table"
  and (w.answerHost:GetWidth() or 0) <= 0,
  "precondition: the answer host reads 0 before layout (got "
  .. tostring(type(w) == "table" and type(w.answerHost) == "table"
    and w.answerHost:GetWidth()) .. ")")
check(type(w) == "table" and type(w.answerContent) == "table"
  and w.answerContent:GetWidth() == 0,
  "the child was built at the measured width: 0 (got "
  .. tostring(type(w) == "table" and type(w.answerContent) == "table"
    and w.answerContent:GetWidth()) .. ")")

-- ── Leg 2: laid out — Render restates the width from the host ────────
host:SetSize(928, 576)
check(TAB.Render() == true, "the tab renders after layout")
local hostW = type(w.answerHost) == "table" and w.answerHost:GetWidth() or 0
check(hostW > 0, "the answer host has a real width after layout (got "
  .. tostring(hostW) .. ")")
check(w.answerContent:GetWidth() == hostW - (T.size.scrollCueGutter or -1),
  "the child's width is restated from the host, less the cue's gutter (child "
  .. tostring(w.answerContent:GetWidth()) .. ", host " .. tostring(hostW)
  .. ", gutter " .. tostring(T.size.scrollCueGutter) .. ")")

-- ── Leg 2b: the material rows keep the same gutter ───────────────────
-- The list's cue rides the same right edge: a material row ends one
-- gutter short of the list width, so its text never runs under the cue.
check(type(w.rows) == "table" and type(w.rows[1]) == "table",
  "the material rows exist to measure")
if type(w.rows) == "table" and type(w.rows[1]) == "table" then
  check(w.rows[1]:GetWidth() == T.size.foragerListW - (T.size.scrollCueGutter or -1),
    "a material row is the list width less the gutter (got "
    .. tostring(w.rows[1]:GetWidth()) .. ", expected "
    .. tostring(T.size.foragerListW - (T.size.scrollCueGutter or -1)) .. ")")
end

-- ── Leg 3: the seam — child height == sum of measured row heights ────
-- The width restatement lands beside SetHeight, after the stacking
-- pass, so the stack measured at the old width settles on the NEXT
-- render — the seam is pinned on that settled render, the state the
-- column is in from then on.
check(TAB.Render() == true, "the tab renders again (the measured stack settles)")

local function measuredAdvance(fs)
  if type(fs) ~= "table" then return ROW_H end
  local ok, h = pcall(fs.GetStringHeight, fs)
  if ok and type(h) == "number" and h > ROW_H then return h end
  return ROW_H
end

local function checkSeam(label)
  local running = 0
  local shown = 0
  local wrapped = 0
  for i = 1, #w.panel do
    local fs = w.panel[i]
    local zb = type(w.zoneRows) == "table" and w.zoneRows[i] or nil
    local node, adv
    if type(zb) == "table" and zb:IsShown() then
      node, adv = zb, measuredAdvance(zb.label)
    elseif type(fs) == "table" and fs:IsShown() then
      node, adv = fs, measuredAdvance(fs)
    end
    if node then
      shown = shown + 1
      if adv > ROW_H then wrapped = wrapped + 1 end
      local _, _, _, _, y = node:GetPoint(1)
      check(y == -running,
        label .. ": slot " .. i .. " hangs at the cumulative offset "
        .. tostring(running) .. " (got " .. tostring(y and -y) .. ")")
      running = running + adv
    end
  end
  check(shown > 0, label .. ": the answer painted slots")
  check(wrapped > 0, label .. ": at least one slot's measured height beats the pitch")
  check(w.answerContent:GetHeight() == running,
    label .. ": the child's height is the sum of the measured row heights ("
    .. tostring(w.answerContent:GetHeight()) .. " vs " .. tostring(running) .. ")")
end

checkSeam("lines")

-- The same seam over zone buttons: give the zones a map id so the
-- rows render as buttons, whose labels are measured the same way.
FG.MapIDFor = function() return 1234 end
check(TAB.Render() == true, "the tab renders the zone rows as buttons")
checkSeam("zone buttons")

-- ── Leg 4: a host back at 0 leaves the restated width alone ──────────
local goodW = w.answerContent:GetWidth()
host:SetSize(200, 576)
check(TAB.Render() == true, "the tab renders with the host narrow again")
check(w.answerContent:GetWidth() == goodW,
  "a host reading 0 does not clobber the child's width (got "
  .. tostring(w.answerContent:GetWidth()) .. ", kept " .. tostring(goodW) .. ")")

if failed == 0 then
  print("forager_answer_width_spec: ok")
else
  print(("forager_answer_width_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
