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

if failed == 0 then
  print("window_error_surface_spec: ok")
else
  print(("window_error_surface_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
