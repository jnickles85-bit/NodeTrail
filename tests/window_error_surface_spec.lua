-- window_error_surface_spec.lua — Jia's audit B2 (Dec 2026).
--
-- The window is built lazily, behind a guard: when the client refuses
-- it, W._Ensure records W._error and every open quietly returns nil —
-- the pack runs, the slash answers, and nothing anywhere said the
-- house was never built. Two surfaces close that hole, and this spec
-- drives the real code for both:
--
--   1. THE ONE-SHOT LINE. The failure prints ONE chat line when it
--      happens. _Ensure is retried by every open, so without the
--      latch the line would repeat all session.
--   2. THE STATUS READ. /mp status prints the standing state —
--      "window error: <text>" when the build failed, "window error:
--      none" when it has not — read from the real W._error.
--
-- Client shapes: CreateFrame absent at build time, CreateFrame
-- refusing, and the clean state (no build attempted). Core.lua
-- registers its own frames at load, so the absent shape is modelled
-- the way the client presents it: the API is withdrawn AFTER load,
-- BEFORE the window build is attempted — _Ensure reads CreateFrame
-- at call time, which is the seam under test.
--
-- RED on 4626f614: status printed no window line at all, and a failed
-- build printed nothing.

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."

local failed = 0
local function check(cond, msg)
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

-- ── chat capture ────────────────────────────────────────────────────
local chat = {}
DEFAULT_CHAT_FRAME = {
  AddMessage = function(_, m) chat[#chat + 1] = tostring(m) end,
}
local function clearChat()
  for i = #chat, 1, -1 do chat[i] = nil end
end
local function chatHas(needle)
  for _, m in ipairs(chat) do
    if m:find(needle, 1, true) then return true end
  end
  return false
end
local function chatCount(needle)
  local n = 0
  for _, m in ipairs(chat) do
    if m:find(needle, 1, true) then n = n + 1 end
  end
  return n
end

-- ── the load-time frame stub (Core.lua registers frames at load) ────
local function stubFrame()
  local f = { scripts = {}, events = {} }
  f.RegisterEvent = function(self, e) self.events[e] = true end
  f.UnregisterEvent = function(self, e) self.events[e] = nil end
  f.SetScript = function(self, n, fn) self.scripts[n] = fn end
  return f
end
local workingCreateFrame = function() return stubFrame() end

SlashCmdList = {}
MightiePackDB = nil
NodeTrailDB = nil

local function loadInto(pkg, path)
  local chunk, err = loadfile(root .. "/MightiePack/" .. path)
  check(chunk ~= nil, "loadfile " .. path .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. path .. ": " .. tostring(e))
end

local function loadPack(pkg)
  loadInto(pkg, "Core.lua")
  loadInto(pkg, "Modules.lua")
  loadInto(pkg, "Modules/Touchstone/Constants.lua")
  loadInto(pkg, "Theme.lua")
  loadInto(pkg, "Window.lua")
end

local function runStatus()
  clearChat()
  local ok, err = pcall(SlashCmdList.MIGHTIEPACK, "status")
  check(ok, "status runs: " .. tostring(err))
end

-- ── Leg A: CreateFrame absent when the build is attempted ───────────
do
  CreateFrame = workingCreateFrame
  local pkg = {}
  loadPack(pkg)
  check(type(pkg.Window) == "table", "A: the window module loaded")
  CreateFrame = nil
  clearChat()
  local f = pkg.Window.Frame()
  check(f == nil, "A: no window is built without CreateFrame")
  check(pkg.Window._error == "CreateFrame is not available on this client",
    "A: W._error records the refusal (got " .. tostring(pkg.Window._error) .. ")")
  check(chatCount("the pack window could not be built") == 1,
    "A: the failure prints exactly one chat line")
  pkg.Window.Frame()
  pkg.Window.Frame()
  check(chatCount("the pack window could not be built") == 1,
    "A: retries do not repeat the line (one-shot)")
  runStatus()
  check(chatHas("window error: CreateFrame is not available on this client"),
    "A: /mp status prints the recorded window error")
  CreateFrame = workingCreateFrame
end

-- ── Leg B: CreateFrame refuses the window frame ─────────────────────
do
  CreateFrame = workingCreateFrame
  local pkg = {}
  loadPack(pkg)
  CreateFrame = function() return nil end
  clearChat()
  local f = pkg.Window.Frame()
  check(f == nil, "B: a refused frame builds no window")
  check(pkg.Window._error == "CreateFrame refused the window frame",
    "B: W._error records the refusal (got " .. tostring(pkg.Window._error) .. ")")
  check(chatCount("the pack window could not be built") == 1,
    "B: the refusal prints exactly one chat line")
  runStatus()
  check(chatHas("window error: CreateFrame refused the window frame"),
    "B: /mp status prints the recorded window error")
  CreateFrame = workingCreateFrame
end

-- ── Leg C: the clean state — no build attempted, no error ───────────
do
  CreateFrame = workingCreateFrame
  local pkg = {}
  loadPack(pkg)
  check(pkg.Window._error == nil, "C: no build attempted, no error recorded")
  runStatus()
  check(chatHas("window error: none"), "C: /mp status reports the clean state")
end

-- ── Legs D+E (round-2 audit B6): the window's OTHER two error stores ──
-- W._renderError (a tab renderer threw) and W._settingsBuildError (the
-- Pack Settings build threw) were written and never read: a blank tab,
-- no trace. B6 surfaces both in /mp status beside the window error,
-- and the settings build announces its own failure once per spell.
-- These legs drive the real SelectTab / AttachSettings on the full
-- wowclient harness (the stub legs above cannot build a window).
--
-- RED on the pre-B6 #218 head: status printed neither line, a throwing
-- renderer left its store unread, and a throwing settings build was
-- silent and never announced.
do
  local C = dofile(root .. "/tests/support/wowclient.lua")
  C.Install({ width = 1920, height = 1080 })
  local function cCount(needle)
    local n = 0
    for _, m in ipairs(C.chat) do
      if m:find(needle, 1, true) then n = n + 1 end
    end
    return n
  end
  local function cStatus()
    C.ClearChat()
    local ok, err = pcall(SlashCmdList.MIGHTIEPACK, "status")
    check(ok, "D/E: status runs: " .. tostring(err))
  end

  MightiePackDB = { modules = { Touchstone = true }, seen = { firstRun = true }, bugCount = 0 }
  StatForgeDB = { ui = { scale = 1 } }
  local pkg = {}
  loadInto(pkg, "Core.lua")
  loadInto(pkg, "Modules.lua")
  loadInto(pkg, "Theme.lua")
  loadInto(pkg, "BugReport.lua")
  loadInto(pkg, "Options.lua")
  loadInto(pkg, "Window.lua")
  StatForge = {
    ShowMain = function() end, HideMain = function() end, ToggleMain = function() end,
    IsMainShown = function() return false end, RefreshActiveTab = function() end,
    SelectTab = function() end,
  }
  loadInto(pkg, "Window/TouchstoneTab.lua")
  check(pcall(pkg.EnableModules), "D/E: the enabled modules start")

  local W = pkg.Window
  check(type(W) == "table" and type(W.Frame()) == "table", "D/E: the window builds")

  -- ── Leg D: a throwing renderer surfaces, then clears ──────────────
  W.OnSelect("forager", function() error("spec render boom") end)
  W.SelectTab("forager")
  check(type(W._renderError) == "string"
    and W._renderError:find("spec render boom", 1, true) ~= nil,
    "D: a throwing renderer records W._renderError (got " .. tostring(W._renderError) .. ")")
  cStatus()
  check(C.ChatHas("render error:") and C.ChatHas("spec render boom"),
    "D: /mp status prints the standing render error")
  check(C.ChatHas("settings error: none"),
    "D: /mp status prints the settings state beside it (none yet)")

  W.OnSelect("forager", function() end)
  W.SelectTab("forager")
  check(W._renderError == nil, "D: the next clean render clears the store")
  cStatus()
  check(C.ChatHas("render error: none"),
    "D: /mp status reports the recovered render state")

  -- ── Leg E: a throwing settings build announces once, surfaces, clears ──
  local realSync = pkg.SyncOptionsRows
  pkg.SyncOptionsRows = function() error("spec settings boom") end
  C.ClearChat()
  W.AttachSettings()
  check(type(W._settingsBuildError) == "string"
    and W._settingsBuildError:find("spec settings boom", 1, true) ~= nil,
    "E: a throwing settings build records W._settingsBuildError (got "
    .. tostring(W._settingsBuildError) .. ")")
  check(cCount("the pack settings could not be built") == 1,
    "E: the failure prints exactly one chat line")
  W.AttachSettings()
  check(cCount("the pack settings could not be built") == 1,
    "E: a repeat activation does not repeat the line (latched)")
  cStatus()
  check(C.ChatHas("settings error:") and C.ChatHas("spec settings boom"),
    "E: /mp status prints the standing settings error")

  pkg.SyncOptionsRows = realSync
  W.AttachSettings()
  check(W._settingsBuildError == nil, "E: a clean build clears the store")
  cStatus()
  check(C.ChatHas("settings error: none"),
    "E: /mp status reports the recovered settings state")

  pkg.SyncOptionsRows = function() error("spec settings boom again") end
  W.AttachSettings()
  check(cCount("the pack settings could not be built") == 1,
    "E: a NEW failure after recovery announces again (the latch reset on success)")
  pkg.SyncOptionsRows = realSync
end

if failed == 0 then
  print("window_error_surface_spec: ok")
else
  print(("window_error_surface_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
