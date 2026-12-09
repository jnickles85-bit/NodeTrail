-- dev_error_surfacing_spec.lua — Jeremy's ruling (Dec 5, 2026): in dev
-- builds, the pack's protected wrappers must not swallow errors
-- silently. Print them to chat, or the bug log, so a failure shows up
-- the first time.
--
-- The blank-window bug is why: the vendored window's creator threw
-- inside createMainFrame, every route to it was pcall-wrapped, and the
-- owner got silent empty pages — no popup (a pcall-caught error never
-- reaches the error handler), nothing in chat, nothing captured.
--
-- What this pins:
--   * pkg.ReportCaughtError (ErrorHandler.lua) is the one reporter the
--     wrappers call. In a dev build it feeds the bug-log capture
--     (pkg.ObserveLuaError — what Report-a-bug reads) and prints one
--     chat line per distinct error. In a release build it is a no-op:
--     nothing printed, nothing recorded, the wrappers' protected
--     behaviour byte-for-byte what it was.
--   * "Dev build" is pkg.PackVersion() == "dev" — the same source the
--     window header's dev tag reads, resolved at call time.
--   * The seam's wrapped paths really call it: the page route
--     (W.SelectPage) and the tab refresh (TAB.Render — the renderer moved
--     from T.Render on the theme to the tab's own table, audit round 2
--     B23) are driven here
--     with vendored functions that throw, in both build flavours.

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."

local failed = 0
local function check(cond, msg)
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

local function readFile(path)
  local f = io.open(path, "r")
  if not f then return nil end
  local text = f:read("*a")
  f:close()
  return text
end

local function loadfile_into(path, addon, pkg)
  local chunk = assert(loadfile(path), "loadfile " .. path)
  local ok, err = pcall(chunk, addon, pkg)
  check(ok, "load " .. path .. ": " .. tostring(err))
end

-- ── Client stubs ─────────────────────────────────────────────────────────
local chat = {}
DEFAULT_CHAT_FRAME = {
  AddMessage = function(_, m) chat[#chat + 1] = tostring(m) end,
}
local currentHandler = function() end
function geterrorhandler() return currentHandler end
function seterrorhandler(fn) currentHandler = fn return fn end
function CreateFrame()
  return { RegisterEvent = function() end, SetScript = function() end }
end
UnitName = function() return "Specrunner" end
GetRealmName = function() return "SpecRealm" end

local BOOM = "Interface\\AddOns\\MightiePack\\Modules\\Touchstone\\UI.lua:1184: "
  .. "'OnClick' script is not available on a Frame"

local function chatHas(needle)
  for _, line in ipairs(chat) do
    if line:find(needle, 1, true) then return true end
  end
  return false
end

-- ── The reporter: a dev build surfaces, once per distinct error ─────────
local pkgDev = { PackVersion = function() return "dev" end }
loadfile_into(root .. "/MightiePack/ErrorHandler.lua", "MightiePack", pkgDev)
check(type(pkgDev.ReportCaughtError) == "function",
  "ErrorHandler.lua exports the caught-error reporter")
check(type(pkgDev.IsDevBuild) == "function" and pkgDev.IsDevBuild() == true,
  "a build whose PackVersion is \"dev\" is a dev build")
if type(pkgDev.ReportCaughtError) == "function" then
  chat = {}
  pkgDev.ReportCaughtError("the window attach", BOOM)
  check(#chat == 1, "a dev build prints the caught error to chat (got "
    .. #chat .. " line(s))")
  check(chatHas("MightiePack dev") and chatHas("the window attach")
    and chatHas("OnClick"),
    "the chat line names the build, the site and the error: "
    .. tostring(chat[1]))
  check(type(pkgDev.GetCapturedLuaError()) == "string"
    and pkgDev.GetCapturedLuaError():find("OnClick", 1, true) ~= nil,
    "the caught error reached the bug-log capture the bug report reads")
  pkgDev.ReportCaughtError("the window attach", BOOM)
  check(#chat == 1, "the same error does not print twice (no chat flood)")
  pkgDev.ReportCaughtError("the page route",
    "Interface\\AddOns\\MightiePack\\Window.lua:1: a different failure")
  check(#chat == 2, "a distinct error prints its own line")
end

-- ── The reporter: a release build stays silent ──────────────────────────
local pkgRel = { PackVersion = function() return "0.3.50" end }
loadfile_into(root .. "/MightiePack/ErrorHandler.lua", "MightiePack", pkgRel)
check(type(pkgRel.IsDevBuild) == "function" and pkgRel.IsDevBuild() == false,
  "a build with a real version is not a dev build")
if type(pkgRel.ReportCaughtError) == "function" then
  chat = {}
  pkgRel.ReportCaughtError("the window attach", BOOM)
  check(#chat == 0, "a release build prints nothing")
  check(pkgRel.GetCapturedLuaError() == nil,
    "a release build records nothing — the wrappers behave as they always have")
end

-- ── No version provider at all: the safe side is silence ────────────────
local pkgBare = {}
loadfile_into(root .. "/MightiePack/ErrorHandler.lua", "MightiePack", pkgBare)
check(type(pkgBare.IsDevBuild) == "function" and pkgBare.IsDevBuild() == false,
  "with no PackVersion the build is not treated as dev")
if type(pkgBare.ReportCaughtError) == "function" then
  chat = {}
  pkgBare.ReportCaughtError("the window attach", BOOM)
  check(#chat == 0, "with no PackVersion nothing is printed")
end

-- ── The wrapped paths themselves, driven with a throwing vendored seam ──
local function loadSeam(packVersion)
  local W = {
    hosts = { touchstone = {} },
    TouchstoneState = function() return "ready" end,
    AttachTouchstone = function() return true end,
    OnSelect = function() end,
    SummaryProvider = function() end,
    PaintNavAll = function() end,
    PaintStatus = function() end,
    Open = function() end,
    Close = function() end,
    Toggle = function() end,
    IsOn = function() return false end,
  }
  local pkgT = {
    Window = W,
    Theme = { R = function() return 0, 0, 0, 0 end, space = { md = 8 } },
    PackVersion = function() return packVersion end,
  }
  loadfile_into(root .. "/MightiePack/ErrorHandler.lua", "MightiePack", pkgT)
  _G.StatForge = {
    ShowMain = function() end,
    HideMain = function() end,
    ToggleMain = function() end,
    IsMainShown = function() return false end,
    RefreshActiveTab = function() error(BOOM) end,
    SelectTab = function() error(BOOM) end,
    SetHostNav = function() end,
    SetSummaryProvider = function() end,
  }
  loadfile_into(root .. "/MightiePack/Window/TouchstoneTab.lua", "MightiePack", pkgT)
  return pkgT, W
end

do
  local pkgT, W = loadSeam("dev")
  chat = {}
  local ok = W.SelectPage("upgrades")
  check(ok == false, "the page route still answers false when the vendored call throws")
  check(chatHas("the page route") and chatHas("OnClick"),
    "dev: the page route's caught error reaches chat")
  check(type(pkgT.GetCapturedLuaError()) == "string"
    and pkgT.GetCapturedLuaError():find("OnClick", 1, true) ~= nil,
    "dev: the page route's caught error reaches the bug log")
  chat = {}
  check(type(W.TouchstoneTab) == "table"
    and type(W.TouchstoneTab.Render) == "function",
    "the renderer lives on the tab's own table (TAB.Render), not the theme")
  check(pkgT.Theme.Render == nil, "the theme carries no renderer any more")
  local rendered = W.TouchstoneTab.Render()
  check(rendered == true, "the refresh still completes when the vendored refresh throws")
  check(chatHas("the Touchstone refresh") and chatHas("OnClick"),
    "dev: the refresh's caught error reaches chat")
end

do
  local pkgT, W = loadSeam("0.3.50")
  chat = {}
  local ok = W.SelectPage("upgrades")
  check(ok == false, "release: the page route still answers false when the vendored call throws")
  local rendered = W.TouchstoneTab.Render()
  check(rendered == true, "release: the refresh still completes")
  check(#chat == 0, "release: neither wrapped path prints")
  check(pkgT.GetCapturedLuaError() == nil,
    "release: neither wrapped path records — silent, as shipped")
end
_G.StatForge = nil

-- ── The attach site, pinned at the source (Window.lua's full stack is ──
-- driven by the window specs; this is the wiring leg they cannot see) ──
local win = readFile(root .. "/MightiePack/Window.lua") or ""
check(win:find('pkg.ReportCaughtError("the window attach"', 1, true) ~= nil,
  "the window attach reports a caught ShowMain error in dev builds")

if failed == 0 then
  print("dev_error_surfacing_spec: ok")
else
  print(("dev_error_surfacing_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
