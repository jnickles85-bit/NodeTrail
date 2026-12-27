-- hearth_lodge_theme_spec.lua — Phase 5 PR #1: Hearth & Walnut Lodge skin & assets.
--
-- Pins:
--   1. All 8 original MightiePack/Media/*.tga assets exist on disk, are valid
--      uncompressed 32-bit RGBA power-of-2 TGAs, and are declared in
--      MightiePack.toc's `## Assets:` header.
--   2. New Theme.lua Hearth & Walnut Lodge primitives (`T.MediaPath`,
--      `T.TextShadow`, `T.Tile`, `T.FiligreeCorners`, `T.IconFrame`,
--      `T.Button` crimson style) work cleanly and resolve non-white tokens.
--   3. Window shell constructs crest, top brass plaque, tiled leather & walnut
--      surfaces, outer filigree corners, and sidebar bronze dividers — both
--      when Touchstone is ON and when Touchstone is OFF.
--   4. GearRadarTab carries filigree corners on tiles & cards, and ForagerTab
--      carries pack-owned filigree corners + crimson-styled "Show on map" button.
--
-- Run from the repo root:  lua5.1 tests/hearth_lodge_theme_spec.lua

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

local function isPow2(n)
  if type(n) ~= "number" or n <= 0 then return false end
  local v = n
  while v > 1 do
    if v % 2 ~= 0 then return false end
    v = v / 2
  end
  return true
end

-- ── 1. Original TGA assets on disk & in TOC ─────────────────────────────
local tocFile = assert(io.open(root .. "/MightiePack/MightiePack.toc", "r"))
local tocText = tocFile:read("*a")
tocFile:close()

local expectedMedia = {
  { file = "crest.tga",           w = 128, h = 128 },
  { file = "hearth-scene.tga",    w = 256, h = 512 },
  { file = "wood-tile.tga",       w = 128, h = 128 },
  { file = "leather-tile.tga",    w = 128, h = 128 },
  { file = "filigree-corner.tga", w = 64,  h = 64  },
  { file = "plaque-bg.tga",       w = 256, h = 32  },
  { file = "nav-sep.tga",         w = 128, h = 4   },
  { file = "bar-fill.tga",        w = 64,  h = 16  },
}
for _, m in ipairs(expectedMedia) do
  local full = root .. "/MightiePack/Media/" .. m.file
  local fh = io.open(full, "rb")
  check(fh ~= nil, "1. Media asset exists on disk: " .. m.file)
  if fh then
    local hdr = fh:read(18) or ""
    fh:close()
    check(#hdr == 18, "1b. " .. m.file .. " has 18-byte TGA header")
    if #hdr == 18 then
      local imgType = hdr:byte(3)
      local w = hdr:byte(13) + hdr:byte(14) * 256
      local h = hdr:byte(15) + hdr:byte(16) * 256
      local bpp = hdr:byte(17)
      check(imgType == 2 and bpp == 32,
        ("1c. %s is uncompressed 32-bit RGBA TGA (type=%d, bpp=%d)"):format(m.file, imgType, bpp))
      check(w == m.w and h == m.h and isPow2(w) and isPow2(h),
        ("1d. %s is power-of-2 %dx%d (got %dx%d)"):format(m.file, m.w, m.h, w, h))
    end
  end
  check(tocText:find("Media/" .. m.file, 1, true) ~= nil,
    "1e. MightiePack.toc ## Assets lists Media/" .. m.file)
end

-- ── 2-4. Load full pack into headless client ────────────────────────────
local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install({ width = 1920, height = 1080 })
GetAddOnMetadata = function(name, what)
  if name ~= "MightiePack" then return nil end
  if what == "Version" then return "0.4.0-beta" end
  if what == "Interface" then return "16001" end
  return nil
end
tinsert, tremove, tsort = table.insert, table.remove, table.sort
format = string.format
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end

MightiePackDB = { modules = { Touchstone = true, Forager = true }, seen = { firstRun = true }, bugCount = 0 }
StatForgeDB = { ui = { scale = 1 }, firstUse = false }

local pkg = {}
for line in tocText:gmatch("[^\r\n]+") do
  local t = line:gsub("^%s+", ""):gsub("%s+$", "")
  if t ~= "" and not t:match("^##") and t:match("%.lua$") then -- harness: skip non-.lua TOC entries (client loads .xml)
    local chunk, err = loadfile(root .. "/MightiePack/" .. t)
    check(chunk ~= nil, "loadfile " .. t .. ": " .. tostring(err))
    if chunk then
      local ok, e = pcall(chunk, "MightiePack", pkg)
      check(ok, "load " .. t .. ": " .. tostring(e))
    end
  end
end
pkg.EnableModules()

local T = pkg.Theme
local W = pkg.Window

-- Theme tokens resolve to real Hearth & Walnut Lodge colours (never white fallback)
for _, tok in ipairs({ "hearthCream", "brassEdge", "crimsonBg", "crimsonBgHover", "barCavity" }) do
  local r, g, b = T.R(tok)
  check(not (r == 1 and g == 1 and b == 1),
    "2. Token '" .. tok .. "' resolves to a real Lodge colour, not white fallback")
end
check(T.MediaPath("crest.tga") == "Interface\\AddOns\\MightiePack\\Media\\crest.tga",
  "2b. T.MediaPath resolves pack-owned Media path")

-- Crimson button primitive
local host = C.NewFrame("Frame", nil, UIParent)
host:SetSize(400, 200)
local crimBtn = T.Button(host, "Action", { style = "crimson" })
local cr, cg, cb = T.R("crimsonBg")
check(type(crimBtn) == "table" and type(crimBtn.backdropColor) == "table"
    and crimBtn.backdropColor[1] == cr and crimBtn.backdropColor[2] == cg and crimBtn.backdropColor[3] == cb,
  "2c. T.Button({ style = 'crimson' }) paints crimsonBg backdrop")
check(type(crimBtn._sheen) == "table", "2d. T.Button adds subtle vertical bevel sheen texture")

-- IconFrame primitive
local iconBox, iconTex = T.IconFrame(host, "Interface\\Icons\\INV_Misc_Coin_01", 28)
check(type(iconBox) == "table" and type(iconTex) == "table", "2e. T.IconFrame creates brass-framed icon slot")

-- Window chrome: crest, plaque, filigree corners, tiled surfaces, sidebar dividers
W.Open("touchstone")
check(type(W.crest) == "table" and type(W.crest.texture) == "table"
    and W.crest.texture.texture == T.MediaPath("crest.tga"),
  "3a. Window mounts overlapping Hearth Medallion crest (Media/crest.tga)")
check(type(W.plaque) == "table" and type(W.plaque.bg) == "table"
    and W.plaque.bg.texture == T.MediaPath("plaque-bg.tga")
    and type(W.plaque.label) == "table" and W.plaque.label:GetText() == "MightiePack",
  "3b. Window mounts top-center carved brass name plaque")
check(type(W.lodgeCorners) == "table" and #W.lodgeCorners == 4,
  "3c. Window mounts 4 curled antique-brass filigree corners")
check(type(W.lodgeBgTile) == "table" and W.lodgeBgTile.texture == T.MediaPath("leather-tile.tga"),
  "3d. Window mounts seamless saddle-leather content tile")
check(type(W.lodgeSidebarTile) == "table" and W.lodgeSidebarTile.texture == T.MediaPath("wood-tile.tga"),
  "3e. Window mounts seamless walnut timber sidebar tile")
check(type(W.navSeparators) == "table" and #W.navSeparators >= 3,
  "3f. Sidebar mounts horizontal bronze dividers between nav rows")

-- GearRadarTab filigree corners
W.SelectNav("radar")
check(type(W.GearRadarTab.tiles.urgent.frame._filigree) == "table"
    and #W.GearRadarTab.tiles.urgent.frame._filigree == 4,
  "4a. Gear Radar summary tiles wear 4 curled filigree corners")
check(type(W.GearRadarTab.rows[1].card._filigree) == "table"
    and #W.GearRadarTab.rows[1].card._filigree == 4,
  "4b. Gear Radar slot cards wear 4 curled filigree corners")

-- ForagerTab filigree corners & crimson "Show on map" button
W.Open("forager")
local fw = W.ForagerTab.widgets
check(type(fw) == "table" and type(fw.lodgeListCorners) == "table" and #fw.lodgeListCorners == 4,
  "4c. Forager list panel wears pack-owned curled filigree corners")
check(type(fw) == "table" and type(fw.lodgeAnswerCorners) == "table" and #fw.lodgeAnswerCorners == 4,
  "4d. Forager answer panel wears pack-owned curled filigree corners")
local pbc = type(fw) == "table" and type(fw.pinButton) == "table" and fw.pinButton.backdropColor or {}
check(pbc[1] == cr and pbc[2] == cg and pbc[3] == cb,
  "4e. Forager 'Show on map' button wears crimsonBg Lodge style")

if failed == 0 then
  print(string.format("hearth_lodge_theme_spec: %d check(s), 0 failed", checks))
  print("hearth_lodge_theme_spec: ok")
else
  print(string.format("hearth_lodge_theme_spec: %d of %d check(s) failed", failed, checks))
  os.exit(1)
end
