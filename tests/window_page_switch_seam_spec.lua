-- window_page_switch_seam_spec.lua — audit Qwen-V13 review legs.
--
-- The page-switch seam (one hide helper for TAB.Render, the SF.ShowMain
-- seam and W.SelectPage) must be behaviour-identical to the three
-- hand-written hide lists it replaced. The lists were NOT identical:
-- the home/radar branches hid the state label and the vendored main
-- frame; the fall-through paths (Upgrades / Log / Settings, and the
-- ShowMain seam) hid only the two pack pages. A helper that hides
-- everything everywhere blanks the Touchstone-off/inert sentence on
-- inner-page clicks and fires the main frame's OnHide on every switch.
--
-- Legs:
--   A. Touchstone off: Upgrades then Log clicks leave the state label
--      shown with the off sentence. Same for inert with its sentence.
--   B. Re-selecting Home (or Gear Radar) never hides the page already
--      on screen (a hide would cut a model drag-spin short).
--   C. Ready: inner-page switches and SF.ShowMain never fire the
--      vendored main frame's OnHide.
--   D. Switches still land: home -> radar -> home shows the target
--      page each time (Show calls counted on both tabs).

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
C.trackUIParent = true

local pkg = {}
local function loadFile(path)
  local chunk, err = loadfile(root .. "/MightiePack/" .. path)
  check(chunk ~= nil, "loadfile " .. path .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. path .. ": " .. tostring(e))
end

MightiePackDB = { modules = { NodeTrail = true, Touchstone = true }, seen = { firstRun = true }, bugCount = 0 }
NodeTrailDB = {
  schema = 2,
  herbs = {
    schema = 2, total = 0, maps = {}, mapTotals = {},
    stats = { gathers = {}, co = {}, names = {} }, hotspots = {}, folded = {},
  },
  skinning = { enabled = true, schema = 2, chars = {} },
  route = {},
}
StatForgeDB = { ui = { scale = 1 } }

loadFile("Core.lua")
loadFile("Modules.lua")
loadFile("Theme.lua")
loadFile("BugReport.lua")
loadFile("Options.lua")
loadFile("Window.lua")

StatForge = {
  ShowMain = function() end, HideMain = function() end, ToggleMain = function() end,
  IsMainShown = function() return false end, RefreshActiveTab = function() end,
  SelectTab = function() end,
}
loadFile("Window/TouchstoneTab.lua")
loadFile("Window/GearRadarTab.lua")
loadFile("Window/HearthTab.lua")
loadFile("Window/ForagerTab.lua")

local okEnable = pcall(pkg.EnableModules)
check(okEnable, "the enabled modules start")

local W = pkg.Window
check(type(W) == "table", "pkg.Window exists")
check(type(W.Frame()) == "table", "the window frame is created")

-- Spies on the two pack pages' Show/Hide.
local counts = { hearthShow = 0, hearthHide = 0, radarShow = 0, radarHide = 0 }
local function spy(tab, name, key)
  local orig = tab[name]
  tab[name] = function(...)
    counts[key] = counts[key] + 1
    if type(orig) == "function" then return orig(...) end
    return true
  end
end
spy(W.HearthTab, "Show", "hearthShow")
spy(W.HearthTab, "Hide", "hearthHide")
spy(W.GearRadarTab, "Show", "radarShow")
spy(W.GearRadarTab, "Hide", "radarHide")

local function labelShown()
  local fs = W.TouchstoneTab and W.TouchstoneTab.body
  return type(fs) == "table" and type(fs.IsShown) == "function" and fs:IsShown()
end
local function labelText()
  local fs = W.TouchstoneTab and W.TouchstoneTab.body
  if type(fs) == "table" and type(fs.GetText) == "function" then return fs:GetText() end
  return nil
end

W.Open("touchstone")

-- ── A: off state survives inner-page clicks ─────────────────────────────
-- The module def's inert flag is harness state (a StatForge global is
-- present in this harness); the off scenario needs it clear, the inert
-- scenario below sets it on purpose.
if type(pkg.modules) == "table" and type(pkg.modules.Touchstone) == "table" then
  pkg.modules.Touchstone.inert = false
end
MightiePackDB.modules.Touchstone = false
W.SelectNav("upgrades")
check(labelShown(), "A: off state label still shown after Upgrades click")
check(labelText() == W.TOUCHSTONE_STATE_TEXT.off,
  "A: label carries the off sentence (got " .. tostring(labelText()) .. ")")
W.SelectNav("log")
check(labelShown(), "A: off state label still shown after Log click")
check(labelText() == W.TOUCHSTONE_STATE_TEXT.off,
  "A: label still carries the off sentence after Log")

-- ── A2: inert state survives inner-page clicks ──────────────────────────
if type(pkg.modules) == "table" and type(pkg.modules.Touchstone) == "table" then
  pkg.modules.Touchstone.inert = true
  W.SelectNav("upgrades")
  check(labelShown(), "A2: inert label still shown after Upgrades click")
  check(labelText() == W.TOUCHSTONE_STATE_TEXT.inert,
    "A2: label carries the inert sentence (got " .. tostring(labelText()) .. ")")
  W.SelectNav("log")
  check(labelShown(), "A2: inert label still shown after Log click")
  pkg.modules.Touchstone.inert = false
end
MightiePackDB.modules.Touchstone = true

-- ── B: re-selecting the page on screen never hides it ───────────────────
W.SelectNav("home")
counts.hearthHide, counts.radarHide = 0, 0
W.SelectNav("home")
check(counts.hearthHide == 0,
  "B: re-selecting Home does not hide Home (hid " .. counts.hearthHide .. ")")
W.SelectNav("radar")
counts.hearthHide, counts.radarHide = 0, 0
W.SelectNav("radar")
check(counts.radarHide == 0,
  "B: re-selecting Gear Radar does not hide it (hid " .. counts.radarHide .. ")")

-- ── D: switches land on the target page ─────────────────────────────────
counts.hearthShow, counts.radarShow = 0, 0
W.SelectNav("home")
check(counts.hearthShow >= 1, "D: Home shows on switch to home")
counts.hearthShow, counts.radarShow = 0, 0
W.SelectNav("radar")
check(counts.radarShow >= 1, "D: Gear Radar shows on switch to radar")

-- ── C: ready state — the main frame's OnHide stays quiet ────────────────
local mainFrame = CreateFrame("Frame", "StatForgeMainFrame", nil)
local mainOnHide = 0
mainFrame:SetScript("OnHide", function() mainOnHide = mainOnHide + 1 end)
StatForgeMainFrame = mainFrame
W.SelectNav("upgrades") -- warm-up: the first ready render attaches the frame
mainOnHide = 0
W.SelectNav("upgrades")
W.SelectNav("log")
if type(StatForge.ShowMain) == "function" then StatForge.ShowMain() end
check(mainOnHide == 0,
  "C: StatForgeMainFrame OnHide never fired across inner switches + ShowMain (fired "
  .. mainOnHide .. ")")

-- ── E (B4-28 / A6): SelectPage switches _packPage BEFORE SelectTab runs ──
do
  local order = {}
  local packPageAtSelectTab = nil
  local origSelectPage = W.SelectPage
  local origSelectTab = W.SelectTab
  W.SelectPage = function(page)
    order[#order + 1] = "page:" .. tostring(page)
    return origSelectPage(page)
  end
  W.SelectTab = function(tab)
    order[#order + 1] = "tab:" .. tostring(tab)
    packPageAtSelectTab = W._packPage
    return origSelectTab(tab)
  end
  W.SelectNav("radar")
  W.SelectPage = origSelectPage
  W.SelectTab = origSelectTab
  check(order[1] == "page:radar" and order[2] == "tab:touchstone",
    "E: W.SelectNav calls W.SelectPage before W.SelectTab (got "
      .. table.concat(order, ", ") .. ")")
  check(packPageAtSelectTab == "radar",
    "E: W._packPage is already 'radar' when W.SelectTab runs (got "
      .. tostring(packPageAtSelectTab) .. ")")
end

if failed > 0 then
  io.stderr:write("window_page_switch_seam_spec: " .. failed .. " failure(s)\n")
  os.exit(1)
end
print("window_page_switch_seam_spec: all checks passed")
