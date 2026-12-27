-- window_heading_font_spec.lua — audit R-11.
--
-- The window's own name (the sidebar brand title) and the top plaque label
-- called only the VENDORED SF.ApplyHeadingFont. When Touchstone is skipped —
-- inert, or absent — that global does not exist, so the two surfaces fell back
-- to the client's plain face while every page title kept the serif through the
-- pack's own T.HeadingFont (Theme.lua, used by T.PageHeader).
--
-- The fix: T.HeadingFont first at both sites, with the vendored applier kept
-- only as the fallback for a build with no pack theme. This spec drives the
-- real window build three ways — heading font answers, declines, and absent —
-- and reads which applier each surface actually asked.
--
-- Run from the repo root:  lua5.1 tests/window_heading_font_spec.lua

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
tinsert, tremove, tsort = table.insert, table.remove, table.sort
format = string.format
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end

C_AddOns = {
  GetAddOnMetadata = function(_, field)
    if field == "Version" then return "v0.4.36" end
    return nil
  end,
}
GetAddOnMetadata = nil
MightiePackDB = { modules = { Touchstone = true }, seen = { firstRun = true }, bugCount = 0 }
StatForgeDB = { ui = { scale = 1 }, firstUse = false }

-- Load the client's own list, in order, exactly as the client runs it.
local toc = assert(io.open(root .. "/MightiePack/MightiePack.toc", "r"))
local tocText = toc:read("*a")
toc:close()
local pkg = {}
_G.MightiePack = pkg
for line in tocText:gmatch("[^\r\n]+") do
  local t = line:gsub("^%s+", ""):gsub("%s+$", "")
  if t ~= "" and not t:match("^##") and t:match("%.lua$") then -- harness: skip non-.lua TOC entries (client loads .xml)
    local chunk, err = loadfile(root .. "/MightiePack/" .. t)
    check(chunk ~= nil, "loadfile " .. t .. ": " .. tostring(err))
    if chunk then
      local ok, e = pcall(chunk, "MightiePack", pkg)
      check(ok, "load " .. t .. ": " .. tostring(e))
    end
  end
end

local W = pkg.Window
local T = pkg.Theme
check(type(W) == "table" and type(T) == "table", "the window and the theme loaded")
check(type(W.Frame) == "function", "W.Frame exists")

-- Rebuild the window from scratch so each leg drives a fresh build: the build
-- caches its frame on W, and it caches nothing when it throws.
local function rebuild()
  W.frame = nil
  W.plaque = nil
  W.title = nil
  W._inProgress = nil
  W._building = false
  local ok, f = pcall(W.Frame)
  check(ok, "the window builds (" .. tostring(f) .. ")")
  return ok and type(f) == "table"
end

local realHeading = T.HeadingFont
local realSF = rawget(_G, "StatForge")
local realApply = type(realSF) == "table" and realSF.ApplyHeadingFont or nil

check(type(realHeading) == "function", "the theme publishes T.HeadingFont")
check(type(realApply) == "function", "the vendored body publishes SF.ApplyHeadingFont")

-- The two surfaces this finding is about, read off the built window.
local function surfaces()
  local out = {}
  if type(W.title) == "table" then out[#out + 1] = { name = "the sidebar title", fs = W.title } end
  if type(W.plaque) == "table" and type(W.plaque.label) == "table" then
    out[#out + 1] = { name = "the plaque label", fs = W.plaque.label }
  end
  return out
end

local function record()
  local askedByTheme, askedBySF = {}, {}
  T.HeadingFont = function(fs)
    askedByTheme[#askedByTheme + 1] = fs
    return true
  end
  if type(realSF) == "table" then
    realSF.ApplyHeadingFont = function(fs)
      askedBySF[#askedBySF + 1] = fs
      return true
    end
  end
  local found = function(list, fs)
    for _, v in ipairs(list) do if v == fs then return true end end
    return false
  end
  return askedByTheme, askedBySF, found
end

-- ── A. T.HeadingFont answers → the pack's own face, and the vendored applier
--       is not asked at all ────────────────────────────────────────────────
do
  local askedByTheme, askedBySF, found = record()
  local built = rebuild()
  local list = surfaces()
  check(built and #list == 2,
    "A. the build produced both surfaces (got " .. tostring(#list) .. ")")
  for _, s in ipairs(list) do
    check(found(askedByTheme, s.fs), "A. " .. s.name .. " asks T.HeadingFont")
    check(not found(askedBySF, s.fs),
      "A. " .. s.name .. " does not fall through to the vendored applier when T.HeadingFont answered")
  end
end

-- ── B. T.HeadingFont declines (false) → the vendored applier is the fallback ─
do
  local askedBySF = {}
  T.HeadingFont = function() return false end
  if type(realSF) == "table" then
    realSF.ApplyHeadingFont = function(fs)
      askedBySF[#askedBySF + 1] = fs
      return true
    end
  end
  local listed = function(fs)
    for _, v in ipairs(askedBySF) do if v == fs then return true end end
    return false
  end
  local built = rebuild()
  local list = surfaces()
  check(built and #list == 2, "B. the build produced both surfaces")
  for _, s in ipairs(list) do
    check(listed(s.fs),
      "B. " .. s.name .. " falls back to the vendored applier when T.HeadingFont declines")
  end
end

-- ── C. No T.HeadingFont at all → the fallback still holds the serif ─────────
do
  local askedBySF = {}
  T.HeadingFont = nil
  if type(realSF) == "table" then
    realSF.ApplyHeadingFont = function(fs)
      askedBySF[#askedBySF + 1] = fs
      return true
    end
  end
  local listed = function(fs)
    for _, v in ipairs(askedBySF) do if v == fs then return true end end
    return false
  end
  local built = rebuild()
  local list = surfaces()
  check(built and #list == 2, "C. the build produced both surfaces")
  for _, s in ipairs(list) do
    check(listed(s.fs),
      "C. " .. s.name .. " still reaches the vendored applier when the theme has no HeadingFont")
  end
  T.HeadingFont = realHeading
end

-- ── D. The whole point: the pack theme alone, with the body's applier gone ──
-- This is the build the finding describes — Touchstone skipped, so there is no
-- SF.ApplyHeadingFont on the client at all. Both surfaces must still get a
-- face from T.HeadingFont (the recorded call is what proves it here; the file
-- it sets is Theme's own shipped serif).
do
  local askedByTheme = {}
  T.HeadingFont = function(fs)
    askedByTheme[#askedByTheme + 1] = fs
    return true
  end
  local savedSF = _G.StatForge
  _G.StatForge = nil
  local built = rebuild()
  local list = surfaces()
  local found = function(fs)
    for _, v in ipairs(askedByTheme) do if v == fs then return true end end
    return false
  end
  check(built and #list == 2, "D. the window builds with StatForge absent")
  for _, s in ipairs(list) do
    check(found(s.fs), "D. " .. s.name .. " still takes the heading serif with the body absent")
  end
  _G.StatForge = savedSF
  T.HeadingFont = realHeading
end

if type(realSF) == "table" then rawset(realSF, "ApplyHeadingFont", realApply) end

print(("window_heading_font_spec: %d checks, %d failures"):format(checks, failed))
if failed > 0 then os.exit(1) end
