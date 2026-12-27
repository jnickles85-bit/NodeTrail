-- window_phase1_structure_spec.lua — Phase 1 of the visual pass (structure).
--
-- What Phase 1 settles, pinned here:
--   S1 THE SIDEBAR. Two groups in order — TOUCHSTONE over FORAGER — with
--      the entries Upgrades / Log / Settings under the first and Lookup
--      under the second; Pack Settings pinned to the foot with Report a
--      bug directly above it; the brand at the head. The old furniture is
--      gone: no sidebar status line, no summary strip.
--   S2 THE FREED WIDTH. Hosted, the body has no inner rail, the header
--      starts at the body's own left edge, and an Upgrades row spans the
--      derived width the railed layout could never reach at this window
--      size.
--   S3 PAGE SWITCHING RIDES THE SIDEBAR. Firing a TOUCHSTONE entry's
--      click lands the window on the Touchstone tab AND the body on that
--      entry's page, with the accent on the clicked entry alone; the
--      body's own page switches (SF.SelectTab, the /ts route) move the
--      accent too, through the nav hook.
--
-- Harness: tests/support/wowclient.lua, the real pack loaded from its TOC,
-- and a stubbed verdict list in the advisor's own keyed shape.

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
local SF = rawget(_G, "StatForge")
local CA = rawget(_G, "ChestAdvisor")
check(type(W) == "table" and type(SF) == "table" and type(CA) == "table",
  "the window, the vendored body and the advisor exist")

C_Item = {
  GetItemInfo = function() return nil end,
  GetItemIconByID = function(id) return "Interface\\Icons\\INV_Test_" .. tostring(id) end,
}
CA.getVerdicts = function()
  return {
    ["[Zweihander of Testing]"] = { verdict = "UPGRADE", id = 9001,
      slotWord = "two-hand", reason = "decided by Healing Power",
      bag = 0, slot = 1 },
    ["[Dented Buckler]"] = { verdict = "NOT_UPGRADE", id = 9002,
      slotWord = "off hand", reason = "not an upgrade", bag = 0, slot = 2 },
  }
end

local function fireClick(btn)
  local fn = type(btn) == "table" and btn.GetScript and btn:GetScript("OnClick")
  if fn then fn(btn) end
end
local function labelOf(btn)
  if type(btn) ~= "table" or type(btn.label) ~= "table" then return nil end
  local ok, t = pcall(btn.label.GetText, btn.label)
  return ok and t or nil
end
local function accentShown(btn)
  return type(btn) == "table" and type(btn.accent) == "table"
    and btn.accent:IsShown() == true
end
local function findNamed(frame, name)
  if type(frame) ~= "table" then return nil end
  if type(frame.GetName) == "function" and frame:GetName() == name then
    return frame
  end
  if type(frame.GetChildren) == "function" then
    for _, child in ipairs(frame:GetChildren()) do
      local hit = findNamed(child, name)
      if hit then return hit end
    end
  end
  return nil
end

W.Open("touchstone")
local side = W.sidebar
check(type(side) == "table", "the sidebar exists")

-- ── S1: the sidebar's groups, entries and foot ─────────────────────────────
local nav = W.navButtons or {}
check(type(W.groupLabels) == "table"
  and type(W.groupLabels.TOUCHSTONE) == "table"
  and type(W.groupLabels.FORAGER) == "table",
  "S1: the sidebar carries the TOUCHSTONE and FORAGER group labels")
if type(W.groupLabels) == "table" and W.groupLabels.TOUCHSTONE then
  check(W.groupLabels.TOUCHSTONE:GetText() == "TOUCHSTONE",
    "S1: the first group is TOUCHSTONE")
  check(W.groupLabels.FORAGER:GetText() == "FORAGER",
    "S1: the second group is FORAGER")
  local gT, gF = C.Rect(W.groupLabels.TOUCHSTONE), C.Rect(W.groupLabels.FORAGER)
  check(gT.top > gF.top, "S1: TOUCHSTONE sits above FORAGER")
end
check(labelOf(nav.upgrades) == "Upgrades", "S1: the TOUCHSTONE group offers Upgrades")
check(labelOf(nav.log) == "Log", "S1: the TOUCHSTONE group offers Log")
check(labelOf(nav.options) == "Settings", "S1: the TOUCHSTONE group offers Settings")
check(labelOf(nav.forager) == "Lookup", "S1: the FORAGER group offers Lookup")
check(labelOf(nav.settings) == "Pack Settings", "S1: Pack Settings is its own entry")
if nav.upgrades and nav.log and nav.options and nav.forager then
  local u, l, o, f =
    C.Rect(nav.upgrades), C.Rect(nav.log), C.Rect(nav.options), C.Rect(nav.forager)
  check(u.top > l.top and l.top > o.top and o.top > f.top,
    "S1: the entries stack Upgrades, Log, Settings, then Lookup")
  if W.groupLabels and W.groupLabels.TOUCHSTONE and W.groupLabels.FORAGER then
    check(C.Rect(W.groupLabels.TOUCHSTONE).top > u.top
      and C.Rect(W.groupLabels.FORAGER).top > f.top
      and C.Rect(W.groupLabels.FORAGER).top < o.top,
      "S1: each group label heads its own entries")
  end
  -- Every entry is a child of the sidebar (the input spec's premise).
  for _, key in ipairs({ "upgrades", "log", "options", "forager", "settings" }) do
    check(nav[key]:GetParent() == side,
      "S1: the " .. key .. " entry is a child of the sidebar")
  end
end
-- The foot: Pack Settings on the sidebar's bottom edge, Report a bug
-- directly above it.
local sideR = C.Rect(side)
if nav.settings then
  local s = C.Rect(nav.settings)
  check(math.abs(s.bottom - (sideR.bottom + T.space.sm)) < 0.5,
    "S1: Pack Settings is pinned to the sidebar's foot")
end
check(type(W.bugButton) == "table", "S1: the sidebar carries a Report a bug button")
if type(W.bugButton) == "table" then
  check(labelOf(W.bugButton) == "Report a bug", "S1: the foot button says Report a bug")
  check(W.bugButton:GetParent() == side, "S1: the bug button is a child of the sidebar")
  if nav.settings then
    local b, s = C.Rect(W.bugButton), C.Rect(nav.settings)
    check(math.abs(b.bottom - (s.top + T.space.sm)) < 0.5,
      "S1: Report a bug sits directly above Pack Settings")
  end
  local r, g, b = W.bugButton.label:GetTextColor()
  local dr, dg, db = T.R("danger")
  check(math.abs(r - dr) < 0.01 and math.abs(g - dg) < 0.01 and math.abs(b - db) < 0.01,
    "S1: the bug label wears the danger token")
  local opened = 0
  pkg.OpenBugReport = function() opened = opened + 1 end
  fireClick(W.bugButton)
  check(opened == 1, "S1: the bug button opens the bug report form")
end
-- The retired furniture is gone, by reference.
check(W.statusText == nil and W.statusDot == nil,
  "S1: the sidebar status line is gone (no dot, no text)")
check(W.summaryFrame == nil, "S1: the summary strip is gone")
check(W.tabButtons.touchstone == nav.upgrades
  and W.tabButtons.forager == nav.forager
  and W.tabButtons.settings == nav.settings,
  "S1: the tab-id view maps onto the same entries")

-- ── S2: the freed width ────────────────────────────────────────────────────
local body = rawget(_G, "StatForgeMainFrame")
local chrome = SF.Chrome()
check(type(body) == "table" and type(chrome) == "table", "S2: the body exists")
check(chrome.strip == nil, "S2: hosted, the body has NO inner rail")
if type(chrome.chip) == "table" and type(body) == "table" then
  check(math.abs(C.Rect(chrome.chip).left - (C.Rect(body).left + 12)) < 0.5,
    "S2: the header starts at the body's own left edge (+12)")
end
local content = SF.ContentFrame()
local row1 = findNamed(UIParent, "TouchstoneUpgradeRow1")
check(type(row1) == "table" and type(content) == "table",
  "S2: the Upgrades list drew its rows")
if type(row1) == "table" and type(content) == "table" then
  local rw, cw = C.Rect(row1).width, C.Rect(content).width
  check(math.abs(rw - (cw - 40)) < 0.5,
    "S2: the row spans the derived width (content − 40 = "
      .. string.format("%.1f", cw - 40) .. ", got " .. string.format("%.1f", rw) .. ")")
  check(rw > 600,
    "S2: the row is wider than the railed layout allowed at this window "
      .. "size (468) — the freed width is real (got " .. string.format("%.1f", rw) .. ")")
end

-- ── S3: page switching rides the sidebar ───────────────────────────────────
check(W.Current() == "touchstone" and SF.ActiveTab() == "upgrades",
  "S3: the window opens on Touchstone / Upgrades")
check(accentShown(nav.upgrades) and not accentShown(nav.log)
  and not accentShown(nav.options),
  "S3: the accent sits on Upgrades alone")
fireClick(nav.log)
check(W.Current() == "touchstone", "S3: the Log entry keeps the window on Touchstone")
check(SF.ActiveTab() == "log", "S3: the Log entry switches the body to the Log page")
check(accentShown(nav.log) and not accentShown(nav.upgrades)
  and not accentShown(nav.options),
  "S3: the accent moved to Log alone")
fireClick(nav.options)
check(SF.ActiveTab() == "options",
  "S3: the Settings entry switches the body to its Settings page")
check(accentShown(nav.options) and not accentShown(nav.log),
  "S3: the accent moved to the body's Settings entry")
fireClick(nav.upgrades)
check(SF.ActiveTab() == "upgrades", "S3: the Upgrades entry switches back")
-- The other direction: the body's own page switch (the /ts route) moves
-- the sidebar's accent through the nav hook.
SF.SelectTab("log")
check(accentShown(nav.log) and not accentShown(nav.upgrades),
  "S3: a page switch from the body moves the sidebar's accent too")
SF.SelectTab("upgrades")
-- The plain tabs still switch the window.
fireClick(nav.forager)
check(W.Current() == "forager", "S3: Lookup switches the window to Forager")
check(accentShown(nav.forager) and not accentShown(nav.upgrades),
  "S3: the accent sits on Lookup while Forager is up")
fireClick(nav.settings)
check(W.Current() == "settings", "S3: Pack Settings switches the window to settings")
check(accentShown(nav.settings), "S3: the accent sits on Pack Settings")

if failed == 0 then
  print("window_phase1_structure_spec: ok")
else
  print(("window_phase1_structure_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
