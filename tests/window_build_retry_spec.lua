-- window_build_retry_spec.lua — the half-built window left standing
-- (H-3, PR #226, review of #224).
--
-- THE DEFECT: a WoW frame is BORN shown, and the pack's window frame
-- was no exception. The build runs under W._Ensure's pcall (B4), so a
-- throw mid-build caches nothing and the next open retries — but the
-- frame the failed build had already created stayed SHOWN on screen,
-- a visible half-built window, and the retry then created a second
-- frame under the same global name ("MightiePackWindow").
--
-- THE FIX this spec pins (the B5 popup precedent, applied to the
-- window):
--   * the frame is hidden at birth, the moment the build creates it,
--     so it is never shown at any point during the build;
--   * on a failed build, W._Ensure hides the in-progress frame before
--     clearing the marker, so a throw anywhere in the build leaves
--     nothing shown;
--   * the retry then builds fresh and succeeds, and exactly one frame
--     of the name is ever shown.
--
-- The throw is driven through the theme's label factory: the build's
-- first label is the brand title, created after the frame, the fill,
-- the ring and the sidebar all exist — a genuine mid-build failure.
-- The stub also records the window frame's shown state at the moment
-- of the throw, which is what separates "hidden at birth" from "hidden
-- only after the failure".
--
-- Harness: tests/support/wowclient.lua, whole TOC loaded, exactly as
-- the client loads it.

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
local files = {}
for line in tocText:gmatch("[^\r\n]+") do
  local t = line:gsub("^%s+", ""):gsub("%s+$", "")
  if t ~= "" and not t:match("^##") then files[#files + 1] = t end
end
check(#files > 0, "the TOC lists files")
for _, path in ipairs(files) do loadFile(path) end

local okEnable, errEnable = pcall(pkg.EnableModules)
check(okEnable, "the enabled modules start (as they do at login): "
  .. tostring(errEnable))

local W = pkg.Window
local T = pkg.Theme
check(type(W) == "table" and type(T) == "table", "the window and the theme exist")

local function windowFrames()
  local out = {}
  for _, f in ipairs(C.allFrames) do
    if f.Name == "MightiePackWindow" then out[#out + 1] = f end
  end
  return out
end

-- ── The poisoned build ────────────────────────────────────────────────
local shownAtThrow = nil
local realLabel = T.Label
T.Label = function()
  for _, f in ipairs(windowFrames()) do shownAtThrow = C.SelfShown(f) end
  error("label factory refused", 0)
end
local first = W.Frame()
T.Label = realLabel

check(first == nil,
  "a build that throws answers nil (got " .. tostring(first) .. ")")
check(W.frame == nil, "the failed build caches no frame")
check(W._inProgress == nil, "the in-progress marker is cleared")
check(type(W._error) == "string" and W._error ~= "",
  "the failure is recorded on W._error (got " .. tostring(W._error) .. ")")
check(shownAtThrow == false,
  "the frame is hidden AT BIRTH: at the mid-build throw it was not shown "
    .. "(got " .. tostring(shownAtThrow) .. ")")
local orphans = windowFrames()
check(#orphans == 1,
  "the failed build created exactly one window frame (got "
    .. #orphans .. ")")
check(#orphans == 1 and not C.SelfShown(orphans[1]),
  "the failed build leaves NOTHING shown — no half-built window stands")

-- ── The retry ─────────────────────────────────────────────────────────
local second = W.Frame()
check(type(second) == "table" and W.frame == second,
  "the retry succeeds and caches its frame")
check(#orphans == 1 and second ~= orphans[1],
  "the retry built a fresh frame, not the orphan")
check(#orphans == 1 and not C.SelfShown(orphans[1]),
  "the orphan stays hidden after the retry")
check(W.Open("touchstone") == true, "the window opens after the retry")
local shown = 0
for _, f in ipairs(windowFrames()) do
  if C.SelfShown(f) then shown = shown + 1 end
end
check(shown == 1,
  "exactly one frame of the window's name is shown (got " .. shown .. ")")

if failed == 0 then
  print("window_build_retry_spec: ok")
else
  print(("window_build_retry_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
