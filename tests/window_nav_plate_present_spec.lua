-- window_nav_plate_present_spec.lua — the plate present from build
-- (Dec 6, 2026): the self-heal's other side. When the plate's first
-- build succeeds — the normal session — the self-heal and the fallback
-- change NOTHING: the current entry's word is navActiveText at its
-- resolved panelDeep value, the plate is the tabGlow gold at 0.88,
-- inactive entries are exactly as they were, no plate is ever rebuilt
-- or marked lazy, and /mp texcheck's tabHi line is the line it has
-- always printed.
--
-- The plate's draw layer is pinned too (Dec 7, 2026): the live
-- platediag walks (.79c failing, .84f working — identical values)
-- showed the client's backdrop fill for the row is a BACKGROUND,0
-- texture, the plate's own creation layer and sublevel. The plate
-- must record BACKGROUND at a sublevel strictly above that 0, or the
-- fill can draw over it and the gold never shows.
--
-- Harness: tests/support/wowclient.lua, the real pack loaded from its
-- TOC, as in window_phase1_structure_spec. No sabotage: this client
-- cooperates.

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
tinsert, tremove, tsort = table.insert, table.remove, table.sort
format = string.format
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end

local pkg = {}
local function loadFile(path)
  if not path:match("%.lua$") then return end -- harness: skip non-.lua TOC entries (client loads .xml)
  local chunk, err = loadfile(root .. "/MightiePack/" .. path)
  check(chunk ~= nil, "loadfile " .. path .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. path .. ": " .. tostring(e))
end

MightiePackDB = { modules = { Touchstone = true }, seen = { firstRun = true }, bugCount = 0 }
StatForgeDB = { ui = { scale = 1 }, firstUse = false }

local toc = assert(io.open(root .. "/MightiePack/MightiePack.toc", "r"))
local tocText = toc:read("*a")
toc:close()
for line in tocText:gmatch("[^\r\n]+") do
  local t = line:gsub("^%s+", ""):gsub("%s+$", "")
  if t ~= "" and not t:match("^##") then loadFile(t) end
end
check(pcall(pkg.EnableModules), "the enabled modules start (as they do at login)")

local W, T = pkg.Window, pkg.Theme
local CA = rawget(_G, "ChestAdvisor")
check(type(W) == "table" and type(T) == "table" and type(CA) == "table",
  "the window, the theme and the advisor exist")

C_Item = {
  GetItemInfo = function() return nil end,
  GetItemIconByID = function(id) return "Interface\\Icons\\INV_Test_" .. tostring(id) end,
}
CA.getVerdicts = function() return {} end

local function colourOf(btn)
  if type(btn) ~= "table" or type(btn.label) ~= "table" then return nil end
  local ok, r, g, b, a = pcall(btn.label.GetTextColor, btn.label)
  if not ok then return nil end
  return { r, g, b, a }
end
local function sameColour(got, want, msg)
  check(type(got) == "table" and type(want) == "table"
    and math.abs((got[1] or -1) - want[1]) < 0.001
    and math.abs((got[2] or -1) - want[2]) < 0.001
    and math.abs((got[3] or -1) - want[3]) < 0.001
    and math.abs((got[4] or -1) - (want[4] or 1)) < 0.001, msg)
end

W.Open("touchstone")
local nav = W.navButtons or {}

-- Every entry's plate was built at build, and none is marked lazy.
for _, key in ipairs({ "upgrades", "log", "options", "forager", "settings" }) do
  local btn = nav[key]
  check(type(btn) == "table" and type(btn.artHi) == "table",
    key .. ": the plate exists from the build")
  check(type(btn) == "table" and btn.artHiLazy ~= true,
    key .. ": the plate is not marked lazy")
  local pLayer, pSub
  if type(btn) == "table" and type(btn.artHi) == "table"
    and type(btn.artHi.GetDrawLayer) == "function" then
    pLayer, pSub = btn.artHi:GetDrawLayer()
  end
  check(pLayer == "BACKGROUND" and type(pSub) == "number" and pSub > 0,
    key .. ": the plate's draw layer is BACKGROUND at a sublevel above "
      .. "the backdrop fill's 0 — got "
      .. tostring(pLayer) .. "," .. tostring(pSub))
end
check(T.navPlateLazyBuilt == false,
  "no lazy build is recorded on a clean build")

local up = nav.upgrades
if type(up) == "table" then
  -- The current entry, pinned to Hearth & Walnut Lodge tokens.
  local r, g, b, a = T.R("navActiveText")
  check(math.abs(r - 0.973) < 0.001 and math.abs(g - 0.906) < 0.001
    and math.abs(b - 0.749) < 0.001 and math.abs(a - 1) < 0.001,
    "navActiveText resolves to hearthCream (0.973, 0.906, 0.749, 1)")
  sameColour(colourOf(up), { r, g, b, a },
    "the current entry's word wears navActiveText")
  check(up.artHi:IsShown() == true, "the current entry's plate is shown")
  local ct = up.artHi.colorTexture
  check(type(ct) == "table"
    and math.abs(ct[1] - 0.855) < 0.001 and math.abs(ct[2] - 0.690) < 0.001
    and math.abs(ct[3] - 0.365) < 0.001 and math.abs(ct[4] - 0.24) < 0.001,
    "the plate is the tabGlow gold (0.855, 0.690, 0.365) at 0.24")
  -- A repaint with the plate present rebuilds nothing.
  local plate = up.artHi
  check(pcall(W.PaintNav, "upgrades"), "a repaint runs clean")
  check(up.artHi == plate,
    "the repaint keeps the very same plate — the heal never fires")
  check(T.navPlateLazyBuilt == false,
    "the repaint records no lazy build")
  sameColour(colourOf(up), { r, g, b, a },
    "the word is unchanged after the repaint")
end
if type(nav.log) == "table" then
  local r, g, b, a = T.R("navIdleText")
  check(math.abs(r - 0.929) < 0.001 and math.abs(g - 0.890) < 0.001
    and math.abs(b - 0.796) < 0.001,
    "navIdleText resolves to warm parchment (0.929, 0.890, 0.796)")
  sameColour(colourOf(nav.log), { r, g, b, a },
    "the inactive entry's word wears navIdleText")
  check(nav.log.artHi:IsShown() == false,
    "the inactive entry's plate stays hidden")
end

-- texcheck's tabHi line is byte-for-byte the line it has always printed.
local tabLine
for _, l in ipairs(T.ArtReport()) do
  if l:find("Active tab glow", 1, true) then tabLine = l end
end
check(tabLine == "Active tab glow: using the flat gold plate, by choice",
  "the tabHi line is unchanged on a clean build: " .. tostring(tabLine))

if failed == 0 then
  print("window_nav_plate_present_spec: ok")
else
  print(("window_nav_plate_present_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
