-- forager_list_wheel_clamp_spec.lua — outside audit MP-5 (Dec 2026).
--
-- The material list's wheel handler clamped at 0 below and nowhere
-- above: the guide could be wheeled far past its last row into
-- blank space. The answer column's wheel has always clamped to
-- w.answerScrollMax, stated in Render as the stacked column minus
-- the viewport. The list now works the same way:
--
--   1. Render states w.listScrollMax = max(0, content height -
--      scroll height), the content being the list's scroll child
--      (the full row pool, MAX_ROWS * ROW_H tall).
--   2. The wheel clamps to [0, w.listScrollMax]: hard wheeling
--      down stops exactly at the last row's range, hard wheeling
--      up returns to 0.
--   3. A stale position beyond the range is pulled back by Render,
--      as the answer's is.
--
-- Fails on the unclamped code: the downward wheel run sails past
-- the range (100 steps * 54 with no ceiling).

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
FG.SelectMaterial("Linen Cloth")

check(TAB.Render() == true, "the tab renders")
local w = TAB.widgets
check(type(w) == "table" and type(w.scroll) == "table",
  "the material list has a scroll frame")
check(type(w) == "table" and type(w.listContent) == "table",
  "the material list has a scroll child")

-- ── Leg 1: Render states the range as content minus viewport ────────
local contentH = type(w.listContent) == "table"
  and w.listContent:GetHeight() or 0
check(contentH > 0, "the list content has a height (got "
  .. tostring(contentH) .. ")")
check(type(w.listScrollMax) == "number" and w.listScrollMax > 0,
  "the list overflows its viewport, so there is somewhere to scroll to")
check(w.listScrollMax == math.max(0, contentH - w.scroll:GetHeight()),
  "the scroll range is the content minus the viewport (max "
  .. tostring(w.listScrollMax) .. ", content " .. tostring(contentH)
  .. ", viewport " .. tostring(w.scroll:GetHeight()) .. ")")

-- ── Leg 2: the wheel clamps at both ends of the range ───────────────
local scroll = w.scroll
check(C.FireScript(scroll, "OnMouseWheel", -1), "the wheel handler runs")
check(scroll:GetVerticalScroll() == 54,
  "one wheel step moves three rows (got "
  .. tostring(scroll:GetVerticalScroll()) .. ")")
for _ = 1, 100 do C.FireScript(scroll, "OnMouseWheel", -1) end
check(scroll:GetVerticalScroll() == w.listScrollMax,
  "hard wheeling down stops at the last row's range (got "
  .. tostring(scroll:GetVerticalScroll()) .. ", max "
  .. tostring(w.listScrollMax) .. ")")
for _ = 1, 100 do C.FireScript(scroll, "OnMouseWheel", 1) end
check(scroll:GetVerticalScroll() == 0, "hard wheeling up returns to the top")

-- ── Leg 3: a stale position is pulled back into range by Render ─────
scroll:SetVerticalScroll(w.listScrollMax + 500)
check(TAB.Render() == true, "the tab renders again")
check(scroll:GetVerticalScroll() == w.listScrollMax,
  "Render pulls a stale scroll position back to the range (got "
  .. tostring(scroll:GetVerticalScroll()) .. ")")

if failed == 0 then
  print("forager_list_wheel_clamp_spec: ok")
else
  print(("forager_list_wheel_clamp_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
