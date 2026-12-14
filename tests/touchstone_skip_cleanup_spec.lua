-- TouchstoneSkip cleanup: the pack clears the pin's opt-out after the vendored
-- block has loaded, so the STANDALONE Touchstone addon is not bricked (audit C1).
--
-- Run from the repo root:  lua5.1 tests/touchstone_skip_cleanup_spec.lua
--
-- The bug this pins, in load order: `MightiePack` sorts before `Touchstone`
-- (M < T), so the client loads this pack first. With the standalone folder
-- installed, Bootstrap.lua sets `TouchstoneSkip = true` and all sixteen vendored
-- files return on their first statement -- correct, that is the duplicate-load
-- guard. Nothing cleared the flag, so it was still true a moment later when the
-- client loaded the standalone Touchstone, whose own files open with the same
-- `if TouchstoneSkip then return end`. Both copies returned early: the pack's
-- (wanted) and the standalone's (the bug -- two installs, both dead).
-- Modules/Touchstone/BootstrapEnd.lua clears the pin's flag right after Core.lua,
-- the last vendored file, and before anything else in the pack loads.
--
-- Two things must not move, and both are checked here: the flag is cleared, and
-- the pack's own record of the same answer (`MightiePackTouchstoneSkip`, the
-- detection table) is not. `Modules.lua` reads that record to keep the vendored
-- copy inert and to say why; a BootstrapEnd that cleared it too would run the
-- module the guard exists to hold back.
--
-- The guard is simulated rather than read from a vendored file: the fold spec
-- already proves every vendored file's line 4 IS the guard, and loading sixteen
-- real files here would need the whole client stub for no extra proof. The last
-- section checks that precondition (Core.lua's guard) so this spec cannot go on
-- passing against a tree where the simulation no longer mirrors the real files.

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."

local failed = 0
local function check(cond, msg)
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

local TOUCH = root .. "/MightiePack/Modules/Touchstone/"
local END_FILE = TOUCH .. "BootstrapEnd.lua"
local OPTOUT = "if TouchstoneSkip then return end"

local function fileExists(path)
  local f = io.open(path, "r")
  if f then f:close() return true end
  return false
end

-- ---- 1. load order: BootstrapEnd runs immediately after the last vendored file
-- The toc is read as the client reads it: comment lines dropped, order kept.
local entries, indexOf = {}, {}
do
  local f = io.open(root .. "/MightiePack/MightiePack.toc", "r")
  check(f ~= nil, "MightiePack.toc is readable")
  if f then
    for line in f:lines() do
      local t = line:match("^%s*(.-)%s*$")
      if t ~= "" and not t:match("^#") then
        entries[#entries + 1] = t
        indexOf[t] = indexOf[t] or #entries
      end
    end
    f:close()
  end
end

local CORE = "Modules/Touchstone/Core.lua"
local END_ENTRY = "Modules/Touchstone/BootstrapEnd.lua"
check(indexOf[CORE] ~= nil, "the toc lists " .. CORE)
check(indexOf[END_ENTRY] ~= nil, "the toc lists " .. END_ENTRY)
check(indexOf[END_ENTRY] == (indexOf[CORE] or -2) + 1,
  ("BootstrapEnd.lua is the entry immediately after Core.lua (got %s, Core.lua at %s): "
    .. "the clear must land before the next file the pack loads")
    :format(tostring(indexOf[END_ENTRY]), tostring(indexOf[CORE])))

-- …and after EVERY guard-reading file, not just Core.lua. This is the invariant the
-- adjacency above only samples: a vendored file that loaded after the clear would
-- run its body with the module supposed to be inert.
local VENDORED = {
  "Constants.lua", "Weights.lua", "UI.lua", "OptionsTab.lua", "UpgradesTab.lua",
  "LogTab.lua", "Diagnostics.lua", "Probe.lua",
  "ChestAdvisor/Marks.lua", "ChestAdvisor/Verdict.lua", "ChestAdvisor/StatOrders.lua",
  "ChestAdvisor/Arbitration.lua", "ChestAdvisor/ChestAdvisor.lua",
  "GearAPI.lua", "Integration.lua", "Core.lua",
}
for _, name in ipairs(VENDORED) do
  local i = indexOf["Modules/Touchstone/" .. name]
  local after = indexOf[END_ENTRY]
  check(i ~= nil, "the toc lists Modules/Touchstone/" .. name)
  check(i ~= nil and after ~= nil and i < after,
    name .. " loads before BootstrapEnd.lua (a guard-reading file must never load after the clear)")
end

-- ---- 2. the file itself is pack-owned and does one thing --------------------
check(fileExists(END_FILE), "Modules/Touchstone/BootstrapEnd.lua exists")
do
  local f = io.open(END_FILE, "r")
  local source = f and f:read("*a") or ""
  if f then f:close() end
  check(source:find("TouchstoneSkip = nil", 1, true) ~= nil,
    "BootstrapEnd.lua clears TouchstoneSkip")
  check(source:find("MightiePackTouchstoneSkip", 1, true) ~= nil,
    "BootstrapEnd.lua names the flag it must NOT clear (so a later edit sees the rule)")
end

-- ---- 3. the guard, as a chunk: the first statement is the only thing that decides
-- A file of the standalone Touchstone in miniature. It returns the word it took,
-- so "skipped" (returned early) is distinguishable from "ran" (body executed).
local guard = assert(loadstring(
  "if TouchstoneSkip then return 'skipped' end return 'ran'"),
  "the guard chunk compiles")

local function load(path, ...)
  local chunk, err = loadfile(path)
  check(chunk ~= nil, "loadfile " .. path .. ": " .. tostring(err))
  if not chunk then return false end
  local ok, runErr = pcall(chunk, ...)
  check(ok, "load " .. path .. ": " .. tostring(runErr))
  return ok
end

local function resetGlobals()
  TouchstoneSkip = nil
  MightiePackTouchstoneSkip = nil
  C_AddOns, GetAddOnInfo, IsAddOnLoaded = nil, nil, nil
end

-- ---- 4. standalone Touchstone installed: the flag is set, then cleared -----
resetGlobals()
C_AddOns = { DoesAddOnExist = function(name) return name == "Touchstone" end }
local pkg = {}
load(TOUCH .. "Bootstrap.lua", "MightiePack", pkg)
check(TouchstoneSkip == true,
  "Bootstrap sets the pin's flag while the standalone is installed (got " .. tostring(TouchstoneSkip) .. ")")
check(MightiePackTouchstoneSkip == true, "Bootstrap records the pack's own skip")
check(type(pkg.TouchstoneDetection) == "table" and pkg.TouchstoneDetection.skip == true,
  "the detection record says skip")
check(guard() == "skipped",
  "with the flag set, a guard-first file (the vendored block, and the standalone before the fix) returns early")

load(END_FILE, "MightiePack", pkg)
check(TouchstoneSkip == nil,
  "BootstrapEnd clears the pin's flag (got " .. tostring(TouchstoneSkip) .. ")")
check(MightiePackTouchstoneSkip == true,
  "BootstrapEnd leaves MightiePackTouchstoneSkip alone — Modules.lua still reads it")
check(type(pkg.TouchstoneDetection) == "table" and pkg.TouchstoneDetection.skip == true,
  "BootstrapEnd leaves the detection record alone")
check(pkg.TouchstoneDetection.present == true,
  "BootstrapEnd does not rewrite the detection answer")
check(guard() == "ran",
  "after the clear the standalone Touchstone's own files run instead of returning early")

-- ---- 5. standalone absent: false is set, nil is left, nothing is disturbed --
resetGlobals()
C_AddOns = { DoesAddOnExist = function() return false end }
local pkg2 = {}
load(TOUCH .. "Bootstrap.lua", "MightiePack", pkg2)
check(TouchstoneSkip == false,
  "standalone absent: the flag is false, not nil (got " .. tostring(TouchstoneSkip) .. ")")
check(MightiePackTouchstoneSkip == false, "standalone absent: the pack's skip is false")
check(pkg2.TouchstoneDetection.present == false, "standalone absent: detection records present=false")

load(END_FILE, "MightiePack", pkg2)
check(TouchstoneSkip == nil,
  "standalone absent: BootstrapEnd leaves the flag nil (got " .. tostring(TouchstoneSkip) .. ")")
check(MightiePackTouchstoneSkip == false, "standalone absent: the pack's skip is untouched")
check(guard() == "ran", "standalone absent: a guard-first file ran before and runs after")

resetGlobals()

-- ---- 6. the simulation mirrors the real file it stands in for ---------------
do
  local f = io.open(TOUCH .. "Core.lua", "r")
  check(f ~= nil, "Core.lua is readable")
  if f then
    local head = {}
    for i = 1, 4 do head[i] = f:read("*l") or "" end
    f:close()
    check(head[4] == OPTOUT,
      "Core.lua (the file BootstrapEnd follows) opens with the pin's guard, got " .. tostring(head[4]))
  end
end

if failed == 0 then
  print("touchstone_skip_cleanup_spec: ok")
else
  io.stderr:write(("touchstone_skip_cleanup_spec: %d failure(s)\n"):format(failed))
  os.exit(1)
end
