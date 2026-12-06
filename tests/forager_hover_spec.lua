-- forager_hover_spec.lua — ONE hover language for both Forager lists.
--
-- What this pins, and why each is a fact rather than a restatement:
--
--   1. THE ZONE ROWS HOVER LIKE THE MATERIAL ROWS. The material list
--      took the card hover in 0.3.67 (QW9): at rest the row is
--      unpainted (the surfaceHover fill and the warm border edge both
--      at alpha 0); on the mouse it takes the fill and the edge at
--      full strength; on leave it goes back to rest. The answer
--      panel's zone rows kept their older hover — the word itself
--      turned accent gold — so the two lists answered the mouse in
--      two different languages. The owner saw both live and ruled
--      for one: the zone rows adopt the card hover, and the
--      gold-word tint comes off.
--   2. HOVER NEVER RECOLOURS A WORD. Not on the zone rows (the tint
--      is gone: the label keeps its line colour through enter and
--      leave) and not on the material rows — where the selected
--      material's accent word is a SELECTED state, not a hover, and
--      survives a hover untouched.
--   3. THE SURFACE IS THE SAME SHAPE. A zone row carries the same
--      backdrop (solid fill, shipped edge art) the material rows
--      carry; without it there is nothing for the painter to paint.
--
-- Fails on 0.3.68: the zone rows have no backdrop at all, and their
-- OnEnter sets the label's colour to the accent token.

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

C_Map.GetPlayerMapPosition = function() return { GetXY = function() return 0.40, 0.60 end } end
GetRealZoneText = function() return "Elwynn Forest" end
GetSubZoneText = function() return "" end

local function loadInto(pkg, path)
  local chunk, err = loadfile(root .. "/MightiePack/" .. path)
  check(chunk ~= nil, "loadfile " .. path .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. path .. ": " .. tostring(e))
end

local pkg = {}
loadInto(pkg, "Theme.lua")
loadInto(pkg, "Modules/Forager/Data.lua")
loadInto(pkg, "Modules/Forager/Core.lua")
local host = C.NewFrame("Frame", nil, UIParent)
host:SetSize(928, 576)
pkg.Window = {
  UI = pkg.Theme,
  hosts = { forager = host },
  MODULE_OFF_TEXT = { forager = "Forager is off." },
  OnSelect = function() end,
}
pkg.IsModuleEnabled = function() return true end
loadInto(pkg, "Window/ForagerTab.lua")
local TAB, T, FG = pkg.Window.ForagerTab, pkg.Theme, pkg.Forager
check(type(TAB) == "table", "the Forager tab registered")

FG._profs = { Herbalism = 100, ["First Aid"] = 50 }
FG.RecordFind("Linen Cloth", { zone = "Elwynn Forest", sub = "Goldshire", x = 0.42, y = 0.65 })
FG.SelectMaterial("Linen Cloth")
check(TAB.Render() == true, "the tab renders")
local w = TAB.widgets
check(type(w) == "table", "the tab built its widgets")

local function colourEq(got, r, g, b, a)
  return type(got) == "table" and got[1] == r and got[2] == g
    and got[3] == b and got[4] == a
end
local function fillOf(btn)
  if type(btn) ~= "table" or type(btn.GetBackdropColor) ~= "function" then return nil end
  local r, g, b, a = btn:GetBackdropColor()
  if r == nil then return nil end
  return { r, g, b, a }
end
local function edgeOf(btn)
  return type(btn) == "table" and btn.backdropBorderColor or nil
end
local function labelColour(btn)
  if type(btn) ~= "table" or type(btn.label) ~= "table"
    or type(btn.label.GetTextColor) ~= "function" then return nil end
  local r, g, b, a = btn.label:GetTextColor()
  if r == nil then return nil end
  return { r, g, b, a }
end

local restFill = { T.R("surfaceHover", 0) }
local hoverFill = { T.R("surfaceHover", 1) }
local restEdge = { T.R("border", 0) }
local hoverEdge = { T.R("border", 1) }

local function rowByLabel(rows, needle, substring)
  if type(rows) ~= "table" then return nil end
  for _, btn in ipairs(rows) do
    if type(btn) == "table" and btn:IsShown() and type(btn.label) == "table"
      and type(btn.label.GetText) == "function" then
      local text = btn.label:GetText() or ""
      if (substring and text:find(needle, 1, true)) or text == needle then
        return btn
      end
    end
  end
  return nil
end

local matRow = rowByLabel(type(w) == "table" and w.rows or nil, "Linen Cloth")
local zoneBtn = rowByLabel(type(w) == "table" and w.zoneRows or nil, "Elwynn Forest", true)
check(matRow ~= nil, "the Linen Cloth material row is in the list")
check(zoneBtn ~= nil, "the Elwynn Forest zone row renders as a button")

-- ── 3. The shared surface ─────────────────────────────────────────────
for _, pair in ipairs({ { matRow, "material" }, { zoneBtn, "zone" } }) do
  local btn, name = pair[1], pair[2]
  if btn then
    local bd = type(btn.GetBackdrop) == "function" and btn:GetBackdrop() or nil
    check(type(bd) == "table" and bd.bgFile == T.tex.solid and bd.edgeFile == T.tex.edge,
      "the " .. name .. " row carries the shared hover surface (solid fill, shipped edge)")
  end
end

-- ── 1 + 2. The hover itself, both lists ───────────────────────────────
local function exerciseHover(btn, name)
  if not btn then return end
  check(colourEq(fillOf(btn), restFill[1], restFill[2], restFill[3], restFill[4]),
    name .. ": at rest the fill is the surfaceHover token at alpha 0")
  check(colourEq(edgeOf(btn), restEdge[1], restEdge[2], restEdge[3], restEdge[4]),
    name .. ": at rest the edge is the border token at alpha 0")
  local before = labelColour(btn)
  check(before ~= nil, name .. ": the label has a colour at rest")
  C.FireScript(btn, "OnEnter")
  check(colourEq(fillOf(btn), hoverFill[1], hoverFill[2], hoverFill[3], hoverFill[4]),
    name .. ": on hover the fill is the surfaceHover token at full strength")
  check(colourEq(edgeOf(btn), hoverEdge[1], hoverEdge[2], hoverEdge[3], hoverEdge[4]),
    name .. ": on hover the edge is the border token at full strength")
  check(colourEq(labelColour(btn),
      before and before[1], before and before[2], before and before[3], before and before[4]),
    name .. ": hover does not recolour the word")
  C.FireScript(btn, "OnLeave")
  check(colourEq(fillOf(btn), restFill[1], restFill[2], restFill[3], restFill[4]),
    name .. ": on leave the fill returns to rest")
  check(colourEq(edgeOf(btn), restEdge[1], restEdge[2], restEdge[3], restEdge[4]),
    name .. ": on leave the edge returns to rest")
  check(colourEq(labelColour(btn),
      before and before[1], before and before[2], before and before[3], before and before[4]),
    name .. ": leave does not recolour the word")
end
exerciseHover(matRow, "the material row")
exerciseHover(zoneBtn, "the zone row")

-- ── The zone word's own colour: its line colour, never the accent ────
if zoneBtn then
  local tr, tg, tb, ta = T.R("text")
  check(colourEq(labelColour(zoneBtn), tr, tg, tb, ta),
    "the zone word keeps its line colour (text), not the accent gold")
end
-- ── The selected material's word: accent before, during, after ───────
if matRow then
  local ar, ag, ab, aa = T.R("accent")
  check(colourEq(labelColour(matRow), ar, ag, ab, aa),
    "the selected material's word is the accent (a selected state)")
  C.FireScript(matRow, "OnEnter")
  check(colourEq(labelColour(matRow), ar, ag, ab, aa),
    "the selected material's word stays the accent under the mouse")
  C.FireScript(matRow, "OnLeave")
end

if failed == 0 then
  print("forager_hover_spec: ok")
else
  print(("forager_hover_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
