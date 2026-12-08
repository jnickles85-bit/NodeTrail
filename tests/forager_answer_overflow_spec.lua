-- forager_answer_overflow_spec.lua — Jia's audit B1 (Dec 2026).
--
-- The answer panel's slot pool stopped at 26 while TAB.AnswerLines
-- is unbounded: floor zones, recorded finds and farming areas all
-- add lines, so a long answer lost its tail with no sign anything
-- was missing. The fix, and what this spec pins:
--
--   1. THE COLUMN SCROLLS. The lines live on a scroll child (the
--      material list's own shape): every line of an over-viewport
--      answer is painted, the child is sized to the stacked column,
--      and the wheel steps three rows and clamps at both ends,
--      like the list's wheel beside it.
--   2. THE POOL IS A TOKEN. T.size.foragerAnswerRows sizes the slot
--      pool — 56, the list's own pool size — not a bare 26.
--   3. BEYOND THE POOL, THE TAIL IS STATED. An answer longer than
--      the pool keeps its first slots, and its last slot reads
--      "...and N more" with the exact count. No answer of any
--      length loses a line silently.
--
-- The answers are REAL: the spec records finds for Linen Cloth in
-- invented zones (each recorded zone is one answer line) until the
-- answer outgrows first the old 26 slots, then the pool itself.
--
-- RED on 4626f614: the pool is 26, there is no scroll child, and
-- lines past 26 are simply absent — every leg below fails there.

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

-- ── The client surfaces the render path touches ─────────────────────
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
check(type(T) == "table" and type(T.size) == "table"
  and T.size.foragerAnswerRows == 56,
  "the pool is the theme's token: T.size.foragerAnswerRows = 56 (got "
  .. tostring(type(T) == "table" and type(T.size) == "table"
    and T.size.foragerAnswerRows) .. ")")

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

FG._profs = { Herbalism = 100 }

local function recordZones(n, from)
  for i = from, from + n - 1 do
    local zone = ("Overflow Flats %02d"):format(i)
    check(FG.RecordFind("Linen Cloth", { zone = zone, x = 0.10 + i * 0.001, y = 0.50 }) == true,
      "recorded a find in " .. zone)
  end
end

local function columnLines()
  local lines = TAB.AnswerLines("Linen Cloth", FG.Professions())
  local draw = {}
  for i = 2, #lines do draw[#draw + 1] = lines[i] end -- the band takes the name
  return draw
end

local function paintedTexts(w)
  local out = {}
  for i = 1, #w.panel do
    local fs = w.panel[i]
    local btn = type(w.zoneRows) == "table" and w.zoneRows[i] or nil
    if type(fs) == "table" and fs:IsShown() then
      out[#out + 1] = fs:GetText()
    elseif type(btn) == "table" and btn:IsShown() then
      out[#out + 1] = btn.label and btn.label:GetText() or nil
    end
  end
  return out
end

-- ── Leg 1: over the old 26, inside the pool — all lines, scrolling ──
recordZones(30, 1)
FG.SelectMaterial("Linen Cloth")
local draw = columnLines()
check(#draw > 26, "the answer outgrows the old pool (column lines: " .. #draw .. ")")
check(#draw <= 56, "and stays inside the new pool (column lines: " .. #draw .. ")")
check(TAB.Render() == true, "the tab renders the long answer")
local w = TAB.widgets
check(type(w) == "table" and type(w.answerScroll) == "table",
  "the answer column has a scroll frame")
check(type(w) == "table" and type(w.answerContent) == "table",
  "the answer column has a scroll child")
check(type(w) == "table" and type(w.panel) == "table" and #w.panel == 56,
  "the slot pool is the token's 56 (got "
  .. tostring(type(w) == "table" and type(w.panel) == "table" and #w.panel) .. ")")
check(type(w) == "table" and type(w.answerScroll) == "table"
  and w.answerScroll.scrollChild == w.answerContent,
  "the lines' host is the scroll child")

local painted = paintedTexts(w)
check(#painted == #draw,
  "every column line is painted (" .. #painted .. " of " .. #draw .. ")")
local allMatch = #painted == #draw
if allMatch then
  for i = 1, #draw do
    if painted[i] ~= draw[i].text then allMatch = false end
  end
end
check(allMatch, "the painted lines are the answer's lines, in order")

local contentH = type(w.answerContent) == "table"
  and w.answerContent:GetHeight() or 0
check(contentH >= #draw * 18,
  "the scroll child is sized to the stacked column (" .. tostring(contentH)
  .. " for " .. #draw .. " lines)")
check(type(w.answerScrollMax) == "number" and w.answerScrollMax > 0,
  "the answer overflows the viewport, so there is somewhere to scroll to")
check(w.answerScrollMax == contentH - w.answerScroll:GetHeight(),
  "the scroll range is the column minus the viewport")

local scroll = w.answerScroll
check(C.FireScript(scroll, "OnMouseWheel", -1), "the wheel handler runs")
check(scroll:GetVerticalScroll() == 54,
  "one wheel step moves three rows (got " .. tostring(scroll:GetVerticalScroll()) .. ")")
for _ = 1, 100 do C.FireScript(scroll, "OnMouseWheel", -1) end
check(scroll:GetVerticalScroll() == w.answerScrollMax,
  "the wheel clamps at the bottom of the column")
for _ = 1, 100 do C.FireScript(scroll, "OnMouseWheel", 1) end
check(scroll:GetVerticalScroll() == 0, "the wheel clamps back at the top")

-- ── Leg 2: beyond the pool — the tail is stated, exactly ────────────
recordZones(40, 31)
local draw2 = columnLines()
check(#draw2 > 56, "the answer now outgrows the pool (column lines: " .. #draw2 .. ")")
check(TAB.Render() == true, "the tab renders the over-pool answer")
local painted2 = paintedTexts(w)
check(#painted2 == 56, "the pool paints full (got " .. #painted2 .. ")")
local headMatch = #painted2 == 56
if headMatch then
  for i = 1, 55 do
    if painted2[i] ~= draw2[i].text then headMatch = false end
  end
end
check(headMatch, "the first 55 lines are the answer's own, in order")
local wantTail = "...and " .. (#draw2 - 55) .. " more"
check(painted2[56] == wantTail,
  "the last slot states the tail (want \"" .. wantTail .. "\", got \""
  .. tostring(painted2[56]) .. "\")")

if failed == 0 then
  print("forager_answer_overflow_spec: ok")
else
  print(("forager_answer_overflow_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
