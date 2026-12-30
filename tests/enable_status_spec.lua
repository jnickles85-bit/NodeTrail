-- enable_status_spec.lua — M-03 (Dec 29 2026): a failed or refused Enable must
-- be VISIBLE.
--
-- Before: EnableModules wrapped Enable in pcall and only set def.loaded on
-- success — a throw left no record and a false return was ignored, so
-- `/mp status` printed the saved state as "on" with no suffix: a dead module
-- read as loaded, and the inert word was a hardcoded Touchstone sentence.
--
-- Pins:
--   E1  Enable throws: def.loadError carries the error text, ReportCaughtError
--       is called for the module, and /mp status prints "(failed: <text>)";
--   E2  Enable returns false: def.refused is set and /mp status prints
--       "(not loaded)";
--   E3  Enable returns true: def.loaded is set and /mp status prints "(loaded)";
--   E4  a module that sets def.inert + inertWord: /mp status prints that word
--       in parentheses (never the saved "on" alone).
--
-- Fails on e0aa7ea: no suffix is printed for E1/E2, and the inert line is the
-- hardcoded Touchstone sentence instead of def.inertWord.
--
-- Run from the repo root:  lua5.1 tests/enable_status_spec.lua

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

local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install({ width = 1920, height = 1080 })

MightiePackDB = {
  modules = { AliceMod = true, BobMod = true, CarolMod = true, DaveMod = true },
  seen = { firstRun = true },
  bugCount = 0,
}

local pkg = {}
local function loadFile(rel)
  local chunk, err = loadfile(root .. "/MightiePack/" .. rel)
  check(chunk ~= nil, "loadfile " .. rel .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. rel .. ": " .. tostring(e))
end
loadFile("ErrorHandler.lua")
loadFile("Core.lua")
loadFile("Modules.lua")

check(type(pkg.RegisterModule) == "function" and type(pkg.EnableModules) == "function",
  "the pack's module registry loaded")

-- Four probe modules, one per state.
pkg.RegisterModule("AliceMod", {
  title = "AliceMod",
  Enable = function() error("boom-enable-alice") end,
})
pkg.RegisterModule("BobMod", {
  title = "BobMod",
  Enable = function() return false end,
})
pkg.RegisterModule("CarolMod", {
  title = "CarolMod",
  Enable = function() return true end,
})
pkg.RegisterModule("DaveMod", {
  title = "DaveMod",
  inertWord = "standalone Fixturechar installed",
  Enable = function(def)
    def.inert = true
    return false
  end,
})

local reported = {}
local realReport = pkg.ReportCaughtError
pkg.ReportCaughtError = function(site, err)
  reported[#reported + 1] = { site = tostring(site), err = tostring(err) }
  return realReport and realReport(site, err)
end

check(pcall(pkg.EnableModules), "EnableModules runs")

local alice = pkg.modules.AliceMod
local bob = pkg.modules.BobMod
local carol = pkg.modules.CarolMod
local dave = pkg.modules.DaveMod

-- ── E1: throw ───────────────────────────────────────────────────────────────
check(type(alice.loadError) == "string" and alice.loadError:find("boom-enable-alice", 1, true) ~= nil,
  "E1. a throwing Enable records def.loadError with the error text (got "
    .. tostring(alice.loadError) .. ")")
check(alice.loaded ~= true, "E1. a throwing Enable is not marked loaded")
check(#reported >= 1 and reported[1].site:find("AliceMod", 1, true) ~= nil
  and reported[1].err:find("boom-enable-alice", 1, true) ~= nil,
  "E1. ReportCaughtError is called for the module with the error text")

-- ── E2: refused ─────────────────────────────────────────────────────────────
check(bob.refused == true, "E2. a false-returning Enable records def.refused")
check(bob.loaded ~= true, "E2. a refused Enable is not marked loaded")
check(bob.loadError == nil, "E2. a clean refusal is not recorded as a crash")

-- ── E3: loaded ──────────────────────────────────────────────────────────────
check(carol.loaded == true and carol.loadError == nil and carol.refused == nil,
  "E3. a successful Enable records def.loaded only")

-- ── E4: inert word ──────────────────────────────────────────────────────────
check(dave.inert == true and dave.refused == true,
  "E4. an inert refusal carries def.inert and def.refused")

-- ── /mp status ──────────────────────────────────────────────────────────────
C.ClearChat()
SlashCmdList.MIGHTIEPACK("status")

local function statusLine(title)
  local prefix = "MightiePack: " .. title .. ": "
  for _, line in ipairs(C.chat) do
    if tostring(line):sub(1, #prefix) == prefix then return tostring(line) end
  end
  return ""
end

local aliceLine = statusLine("AliceMod")
check(aliceLine:find("(failed: ", 1, true) ~= nil
  and aliceLine:find("boom-enable-alice", 1, true) ~= nil,
  "E1. /mp status shows (failed: …) with the error text (got: " .. aliceLine .. ")")

local bobLine = statusLine("BobMod")
check(bobLine:find("(not loaded)", 1, true) ~= nil,
  "E2. /mp status shows (not loaded) for a refused module (got: " .. bobLine .. ")")

local carolLine = statusLine("CarolMod")
check(carolLine:find("(loaded)", 1, true) ~= nil,
  "E3. /mp status shows (loaded) for a started module (got: " .. carolLine .. ")")

local daveLine = statusLine("DaveMod")
check(daveLine:find("(standalone Fixturechar installed)", 1, true) ~= nil,
  "E4. /mp status shows the module's inertWord (got: " .. daveLine .. ")")

pkg.ReportCaughtError = realReport
if failed == 0 then
  print("enable_status_spec: ok (" .. checks .. " checks)")
else
  print("enable_status_spec: " .. failed .. " FAIL / " .. checks)
  os.exit(1)
end
