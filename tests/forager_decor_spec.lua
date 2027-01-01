-- forager_decor_spec.lua — the Forager decoration pass: brass corners
-- on both panels, an ornamented header band on the answer panel, and
-- the matching diamond on the list's category headers.
--
-- What this pins, and why each is a fact rather than a restatement:
--
--   1. CORNERS. Each panel carries four corner accents sliced from the
--      shipped panel-edge art (the same art the window's ring is drawn
--      from), tinted with the theme's cardLine token, one at each of
--      the panel's corners. Before this change the panels were flat
--      fills with a hairline border and no drawn art at all.
--   2. THE BAND. When a material's answer is on the panel, its name
--      leaves the answer column and sits on a header band: a leather
--      plaque (the panelBand token) wearing the shipped header-strip
--      silhouette (panel-band.tga), a brass rule along its foot, and a
--      diamond centred on the rule. The column hangs below the band —
--      since the answer-scroll change (audit B1) the hang is the
--      scroll viewport's: the viewport clears the band, and the
--      column starts at the viewport's own top. The EFFECTIVE first
--      line position the checks below compute (viewport offset +
--      line offset) is the position this pass originally pinned.
--   3. NO BAND, NO SHIFT. With no answer to head (the no-profession
--      line), the band hides and the column starts at the panel's top,
--      exactly where it started before the pass.
--   4. THE SET. A category header row in the list wears the band's
--      diamond before its name, its label moved past the ornament;
--      material rows wear neither.
--
-- The art path is the vendored body's published surface (SF.AssetPath);
-- the spec stubs it with the body's own root shape, the way the panels
-- spec stubs the map surfaces. Where the art cannot be resolved the
-- code draws no corners and no band art — that fallback is the panels
-- spec's environment (no StatForge global) and stays green there.
--
-- Fails on unmodified main: no T.Corners / T.BandFill / T.Diamond, no
-- corner textures, no band, no row ornaments exist there.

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

-- The body's art surface, aligned with the claimed pack root.
local CLAIMED_ROOT = "Interface\\AddOns\\MightiePack\\Modules\\Touchstone\\ChestAdvisor\\"
StatForge = {
  AssetPath = function(name)
    return CLAIMED_ROOT .. tostring(name)
  end,
}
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

local function buildTab(profs)
  local pkg = { assetRoot = CLAIMED_ROOT }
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
  pkg.Forager._profs = profs
  return pkg, pkg.Window.ForagerTab
end

local function colourEq(got, r, g, b, a)
  return type(got) == "table" and got[1] == r and got[2] == g
    and got[3] == b and got[4] == a
end

-- ── Act 1: an answer on the panel ─────────────────────────────────────
local pkg, TAB = buildTab({ Herbalism = 100, ["First Aid"] = 50 })
local T, FG = pkg.Theme, pkg.Forager
check(type(TAB) == "table", "the Forager tab registered")
FG.RecordFind("Linen Cloth", { zone = "Elwynn Forest", sub = "Goldshire", x = 0.42, y = 0.65 })
FG.SelectMaterial("Linen Cloth")
check(TAB.Render() == true, "the tab renders")

local w = TAB.widgets
check(type(w) == "table", "the tab built its widgets")
local listPanel = type(w) == "table" and w.listPanel or nil
local answerPanel = type(w) == "table" and w.answerPanel or nil

-- ── 1. Corners ────────────────────────────────────────────────────────
local cr, cg, cb, ca = T.R("cardLine")
local function checkCorners(pieces, panel, name)
  check(type(pieces) == "table" and #pieces == 4,
    name .. ": four corner accents (got " .. tostring(type(pieces) == "table" and #pieces or pieces) .. ")")
  if type(pieces) ~= "table" then return end
  local seen = {}
  for _, t in ipairs(pieces) do
    check(type(t) == "table" and type(t.texture) == "string"
      and t.texture:sub(-#"panel-edge.tga") == "panel-edge.tga",
      name .. ": a corner is sliced from the shipped panel-edge art")
    check(type(t) == "table" and t:GetParent() == panel,
      name .. ": a corner hangs on its own panel")
    check(type(t) == "table" and colourEq(t.vertexColor, cr, cg, cb, ca),
      name .. ": a corner is tinted with the theme's cardLine token")
    check(type(t) == "table" and t.width == 24 and t.height == 24,
      name .. ": a corner is drawn at the art's corner size")
    local p = type(t) == "table" and t.points and t.points[1] or nil
    check(type(p) == "table" and p[2] == panel and p[3] == p[1],
      name .. ": a corner anchors to the panel corner it names")
    if type(p) == "table" then seen[p[1]] = true end
  end
  for _, corner in ipairs({ "TOPLEFT", "TOPRIGHT", "BOTTOMLEFT", "BOTTOMRIGHT" }) do
    check(seen[corner] == true, name .. ": the " .. corner .. " corner is accented")
  end
end
checkCorners(type(w) == "table" and w.listCorners or nil, listPanel, "the list panel")
checkCorners(type(w) == "table" and w.answerCorners or nil, answerPanel, "the answer panel")

-- ── 2. The band ───────────────────────────────────────────────────────
local band = type(w) == "table" and w.band or nil
check(type(band) == "table", "the answer panel has a header band")
if type(band) == "table" then
  check(band:GetParent() == answerPanel, "the band lives on the answer panel")
  check(band:IsShown(), "the band shows while an answer heads the panel")
  check(band.height == TAB.HEADER_BAND_H, "the band is the stated height")
  local bd = type(band.GetBackdropColor) == "function" and { band:GetBackdropColor() } or nil
  local br, bg2, bb, ba = T.R("panelBand")
  check(colourEq(bd, br, bg2, bb, ba), "the band's fill is the theme's panelBand token")
end
local bandArt = type(w) == "table" and w.bandArt or nil
check(type(bandArt) == "table" and type(bandArt.texture) == "string"
  and bandArt.texture:sub(-#"panel-band.tga") == "panel-band.tga",
  "the band wears the shipped header-strip silhouette (panel-band.tga)")
if type(bandArt) == "table" then
  local br, bg2, bb, ba = T.R("panelBand")
  check(colourEq(bandArt.vertexColor, br, bg2, bb, ba),
    "the band's art is tinted with the panelBand token")
  check(bandArt:GetParent() == band, "the band's art hangs on the band")
end
check(type(w) == "table" and type(w.bandName) == "table"
  and w.bandName:GetText() == "Linen Cloth",
  "the selected material's name sits on the band")
local rule = type(w) == "table" and w.bandRule or nil
check(type(rule) == "table" and colourEq(rule.colorTexture, cr, cg, cb, ca),
  "a brass rule (the cardLine token) runs along the band's foot")
local orn = type(w) == "table" and w.bandDiamond or nil
if type(T) == "table" and type(T.R) == "function" then
  local tr, tg, tb, ta = T.R("tabUnder")
  check(type(orn) == "table" and colourEq(orn.colorTexture, tr, tg, tb, ta),
    "a diamond in the accent gold centres the band's rule")
end
check(type(orn) == "table" and orn.width == T.space.sm and orn.height == T.space.sm,
  "the band's diamond is the stated size")
if type(orn) == "table" then
  local p = orn.points and orn.points[1] or nil
  check(type(p) == "table" and p[1] == "CENTER" and p[2] == band and p[3] == "BOTTOM",
    "the diamond is centred on the band's bottom edge, where the rule runs")
end

-- The name is on the band ONLY: the column no longer repeats it, and the
-- column's first line hangs below the band.
local nameInColumn, firstLine = false, nil
if type(w) == "table" and type(w.panel) == "table" then
  for _, fs in ipairs(w.panel) do
    if type(fs) == "table" and fs:IsShown() and type(fs.GetText) == "function" then
      if fs:GetText() == "Linen Cloth" then nameInColumn = true end
      if (fs:GetText() or ""):find("Drops from level", 1, true) then firstLine = fs end
    end
  end
end
check(not nameInColumn, "the material's name is not repeated in the answer column")
check(firstLine ~= nil, "the answer's own first line still draws under the band")
if firstLine then
  local p = firstLine.points and firstLine.points[1] or nil
  local sp = type(w) == "table" and type(w.answerScroll) == "table"
    and w.answerScroll.points and w.answerScroll.points[1] or nil
  local want = -(T.space.sm + TAB.HEADER_BAND_H + T.space.sm)
  local effective = (type(sp) == "table" and sp[5] or 0)
    + (type(p) == "table" and p[5] or 0)
  check(type(p) == "table" and p[1] == "TOPLEFT" and effective == want,
    "the column hangs below the band (first line at " .. tostring(want)
    .. ", got viewport " .. tostring(type(sp) == "table" and sp[5] or nil)
    .. " + line " .. tostring(type(p) == "table" and p[5] or nil) .. ")")
end
-- The clickable zone row moved down with the column.
local zoneBtn = nil
if type(w) == "table" and type(w.zoneRows) == "table" then
  for _, btn in ipairs(w.zoneRows) do
    if type(btn) == "table" and btn:IsShown() and type(btn.label) == "table"
      and (btn.label:GetText() or ""):find("Elwynn Forest", 1, true) then
      zoneBtn = btn
    end
  end
end
check(zoneBtn ~= nil, "the sourced zone row still renders as a button under the band")

-- ── 4. The set: list header diamonds ──────────────────────────────────
local function rowByLabel(needle)
  if type(w) ~= "table" or type(w.rows) ~= "table" then return nil end
  for _, btn in ipairs(w.rows) do
    if type(btn) == "table" and type(btn.label) == "table"
      and btn.label:GetText() == needle then
      return btn
    end
  end
  return nil
end
local headerRow = rowByLabel("Cloth")
check(headerRow ~= nil, "the Cloth category header is in the list")
if headerRow then
  check(type(headerRow.ornament) == "table" and headerRow.ornament:IsShown(),
    "the category header wears the diamond")
  if type(T) == "table" and type(T.R) == "function" then
    local tr, tg, tb, ta = T.R("tabUnder")
    check(type(headerRow.ornament) == "table"
      and colourEq(headerRow.ornament.colorTexture, tr, tg, tb, ta),
      "the header's diamond is the band diamond's gold")
  end
  local p = headerRow.label.points and headerRow.label.points[1] or nil
  check(type(p) == "table" and p[4] == T.space.xs + T.space.sm + T.space.xs,
    "the header's label sits past its diamond")
end
local matRow = rowByLabel("Linen Cloth")
check(matRow ~= nil, "the Linen Cloth row is in the list")
if matRow then
  check(not (type(matRow.ornament) == "table" and matRow.ornament:IsShown()),
    "a material row wears no ornament")
  local p = matRow.label.points and matRow.label.points[1] or nil
  check(type(p) == "table" and p[4] == T.space.xs,
    "a material row's label keeps the plain left")
end

-- ── Act 2 / 3. Cloth open with no professions, and no-band fallback ───
local pkgCloth, TABCloth = buildTab({})
check(type(TABCloth) == "table" and TABCloth.Render() == true,
  "a character with no professions renders with cloth open")
check(pkgCloth.Forager.SelectedMaterial() == "Linen Cloth",
  "a professionless character opens on Linen Cloth by default")
check(type(TABCloth.widgets) == "table" and type(TABCloth.widgets.band) == "table"
  and TABCloth.widgets.band:IsShown(),
  "the band shows when Linen Cloth is auto-selected")

local pkg2, TAB2 = buildTab({})
-- Simulate an empty relevant list with no selected material to still pin the
-- no-band, no-shift column layout contract.
pkg2.Forager.OrderedMaterials = function() return {}, {} end
pkg2.Forager.SelectMaterial(nil)
check(type(TAB2) == "table", "the second tab registered")
check(TAB2.Render() == true, "the second tab renders")
local w2 = TAB2.widgets
check(type(w2) == "table" and type(w2.band) == "table" and not w2.band:IsShown(),
  "with no answer to head, the band hides")
local noProf = nil
if type(w2) == "table" and type(w2.panel) == "table" then
  for _, fs in ipairs(w2.panel) do
    if type(fs) == "table" and fs:IsShown() and type(fs.GetText) == "function"
      and fs:GetText() == TAB2.NO_PROF_LINE then
      noProf = fs
    end
  end
end
check(noProf ~= nil, "the no-profession line still answers when nothing is selected")
if noProf then
  local p = noProf.points and noProf.points[1] or nil
  local sp = type(w2) == "table" and type(w2.answerScroll) == "table"
    and w2.answerScroll.points and w2.answerScroll.points[1] or nil
  local effective = (type(sp) == "table" and sp[5] or 0)
    + (type(p) == "table" and p[5] or 0)
  check(type(p) == "table" and effective == -pkg2.Theme.space.sm,
    "without the band the column starts at the panel's top, as before")
end

if failed == 0 then
  print("forager_decor_spec: ok")
else
  print(("forager_decor_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
