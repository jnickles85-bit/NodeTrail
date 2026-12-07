-- touchstone_round2_scroll_idle_spec.lua — Jia round-2 audit VB-5.
--
-- A WHEEL TICK THAT MOVES NOTHING MUST NOT RELAYOUT.
--
-- Both scroll surfaces clamped their position and then relaid out
-- UNCONDITIONALLY: LogTab's scrollBy ran state.layout() even when the
-- clamped offset was the offset already on screen, and the Settings tab's
-- wheel handler ran relayout() even when the clamped scroll was the
-- scroll already applied. At either end of either list, every further
-- wheel tick re-measured and re-stacked the whole tab for a picture that
-- cannot change. The fix compares before it lays out: a tick that moves
-- nothing returns early; a tick that moves still relayouts exactly once.
--
-- Layouts are counted on the very calls each layout makes first:
-- LogTab's layout opens with rowParent:SetWidth; the Settings relayout
-- re-anchors its content (ClearAllPoints). The counters wrap those
-- methods AFTER the opening render, so only wheel-driven passes count.
--   L1 Log, wheel up at the top: no layout. FAILS pre-fix.
--   L2 Log, wheel down: offset moves, exactly one layout.
--   L3 Log, wheel down at the last row: no layout. FAILS pre-fix.
--   O1 Settings, wheel up at the top: no relayout. FAILS pre-fix.
--   O2 Settings, wheel down: scroll moves, exactly one relayout.
--   O3 Settings, wheel down at the bottom: no relayout. FAILS pre-fix.
--
-- Run from the repo root:  lua5.1 tests/touchstone_round2_scroll_idle_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."

local failed, checks = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install({ width = 1920, height = 1080 })

tinsert = table.insert
tremove = table.remove
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
StatForgeDB = { ui = { scale = 1 }, firstUse = false }

local pkg = { PackVersion = function() return "0.5.0" end }
_G.MightiePack = pkg

local LOG_ENTRIES = {}
for i = 1, 20 do
  LOG_ENTRIES[i] = {
    at = 1700000000 + i * 60,
    slotName = "Slot " .. i,
    link = "[Logged Item " .. i .. "]",
    verdict = "UPGRADE",
    reason = "A short reason.",
  }
end

ChestAdvisor = {
  getVerdicts = function() return {} end,
  getLog = function() return LOG_ENTRIES end,
  tooltipUI = { detail = function() return "full" end, enabled = function() return true end },
  toastState = function() return { enabled = true } end,
}

local TOUCH = root .. "/MightiePack/Modules/Touchstone/"
local function loadFile(name)
  local chunk, err = loadfile(TOUCH .. name)
  check(chunk ~= nil, "loadfile " .. name .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. name .. ": " .. tostring(e))
end

loadFile("Constants.lua")
loadFile("UI.lua")
loadFile("LogTab.lua")
loadFile("OptionsTab.lua")

local SF = _G.StatForge
check(type(SF) == "table", "the module loads")
check(type(SF.LogTabState) == "function", "the Log tab exposes its state")
check(type(SF.OptionsTabLayout) == "function", "the Settings tab exposes its layout")

local function findNamed(frame, name, seen)
  if type(frame) ~= "table" then return nil end
  if frame.Name == name then return frame end
  seen = seen or {}
  if seen[frame] then return nil end
  seen[frame] = true
  for _, child in ipairs(frame:GetChildren()) do
    local hit = findNamed(child, name, seen)
    if hit then return hit end
  end
  return nil
end

SF.ShowMain("log")
local content = SF.GetContentFrame()
check(type(content) == "table", "the window built its content frame")
local main = content and content:GetParent()
if type(main) ~= "table" then os.exit(1) end
main:SetSize(936, 505)
local rail = SF.Chrome() and SF.Chrome().strip
if type(rail) == "table" then
  rail:ClearAllPoints()
  rail:SetPoint("TOPLEFT", main, "TOPLEFT", 12, -8)
  rail:SetPoint("BOTTOMLEFT", main, "BOTTOMLEFT", 12, 16)
  rail:SetWidth(176)
end

-- ── The Log tab ─────────────────────────────────────────────────────────────
SF.SelectTab("log")
check(SF.LogTabState().total == #LOG_ENTRIES, "the log fixture reaches the tab")
check(SF.LogTabState().offset == 0, "the log opens at the top")

local logViewport = findNamed(main, "TouchstoneLogViewport")
check(type(logViewport) == "table", "the log viewport exists")
if type(logViewport) ~= "table" then os.exit(1) end
local rowParent = logViewport:GetChildren()[1]
check(type(rowParent) == "table", "the log row parent exists")

local logLayouts = 0
local rawSetWidth = rowParent.SetWidth
rowParent.SetWidth = function(self, w)
  logLayouts = logLayouts + 1
  return rawSetWidth(self, w)
end

-- L1: wheel UP at the top (the handler scrolls by -(delta): +1 is up).
logLayouts = 0
C.FireScript(logViewport, "OnMouseWheel", 1)
check(SF.LogTabState().offset == 0, "L1 the offset stays at the top")
check(logLayouts == 0,
  "L1 a wheel tick that moves nothing runs no layout (got " .. tostring(logLayouts) .. ")")

-- L2: wheel DOWN moves one row and lays out exactly once.
logLayouts = 0
C.FireScript(logViewport, "OnMouseWheel", -1)
check(SF.LogTabState().offset == 1, "L2 the offset moved one row")
check(logLayouts == 1,
  "L2 a moving tick lays out exactly once (got " .. tostring(logLayouts) .. ")")

-- L3: run to the last row, then one more tick down moves nothing.
for _ = 1, 40 do C.FireScript(logViewport, "OnMouseWheel", -1) end
check(SF.LogTabState().offset == #LOG_ENTRIES - 1,
  "L3 the offset reached the last row (" .. tostring(SF.LogTabState().offset) .. ")")
logLayouts = 0
C.FireScript(logViewport, "OnMouseWheel", -1)
check(SF.LogTabState().offset == #LOG_ENTRIES - 1, "L3 the offset stays at the last row")
check(logLayouts == 0,
  "L3 a wheel tick at the end runs no layout (got " .. tostring(logLayouts) .. ")")

-- ── The Settings tab ────────────────────────────────────────────────────────
SF.SelectTab("options")
local L = SF.OptionsTabLayout()
check(type(L) == "table" and type(L.viewport) == "table", "the Settings layout snapshot exists")
if type(L) ~= "table" or type(L.viewport) ~= "table" then os.exit(1) end
check(L.scroll == 0, "the Settings tab opens at the top")
check(L.scrollMax > 0, "precondition: the Settings stack overflows, so it can scroll")

local optLayouts = 0
local optContent = L.content
local rawClear = optContent.ClearAllPoints
optContent.ClearAllPoints = function(self, ...)
  optLayouts = optLayouts + 1
  return rawClear(self, ...)
end

-- O1: wheel up at the top.
optLayouts = 0
C.FireScript(L.viewport, "OnMouseWheel", 1)
check(SF.OptionsTabLayout().scroll == 0, "O1 the scroll stays at the top")
check(optLayouts == 0,
  "O1 a wheel tick that moves nothing runs no relayout (got " .. tostring(optLayouts) .. ")")

-- O2: wheel down moves and relayouts exactly once.
optLayouts = 0
C.FireScript(L.viewport, "OnMouseWheel", -1)
check(SF.OptionsTabLayout().scroll > 0, "O2 the scroll moved")
check(optLayouts == 1,
  "O2 a moving tick relayouts exactly once (got " .. tostring(optLayouts) .. ")")

-- O3: run to the bottom, then one more tick down moves nothing.
for _ = 1, 60 do C.FireScript(L.viewport, "OnMouseWheel", -1) end
local atEnd = SF.OptionsTabLayout()
check(math.abs(atEnd.scroll - atEnd.scrollMax) < 0.05,
  "O3 the scroll reached the bottom (" .. tostring(atEnd.scroll)
    .. " of " .. tostring(atEnd.scrollMax) .. ")")
optLayouts = 0
C.FireScript(L.viewport, "OnMouseWheel", -1)
check(math.abs(SF.OptionsTabLayout().scroll - atEnd.scrollMax) < 0.05,
  "O3 the scroll stays at the bottom")
check(optLayouts == 0,
  "O3 a wheel tick at the bottom runs no relayout (got " .. tostring(optLayouts) .. ")")

if failed > 0 then
  io.stderr:write(tostring(failed) .. " of " .. tostring(checks) .. " check(s) failed\n")
  os.exit(1)
end
print("touchstone_round2_scroll_idle_spec: ok (" .. tostring(checks) .. " checks)")
