-- combat_delegation_guard_spec.lua — Ara's review of PR #300, fix 2.
--
-- Run from the repo root:  lua5.1 tests/combat_delegation_guard_spec.lua
--
-- PR #300 gave every pack-owned combat read one fail-closed helper,
-- pkg.InCombat (Core.lua), with a harness-only fallback body per site.
-- The behavioural spec (combat_fail_closed_spec) drives the helper and
-- two consumers; Ara's mutation runs showed the other eleven sites
-- could silently regress to the old fail-open body with the suite
-- still green. This guard is the source-level net for those eleven,
-- following the S1 pattern of combat_bag_open_guard_spec: it reads the
-- SHIPPED sources and pins the wiring, not a re-implementation.
--
-- WHAT THIS FILE PINS:
--   A   each of the 13 known consumer files delegates to pkg.InCombat,
--       and its fallback body carries the fail-closed truthy shape
--       (`if not ok or <res> then return true end`) — never the old
--       fail-open tails (`return ok and res == true`,
--       `return res == true`, `select(2, pcall(InCombatLockdown))`).
--   B   a sweep of every .lua file the TOC loads (the shipped
--       pack-owned set): outside Core.lua, no function's lockdown read
--       ends in a `return ... == true` line, and the
--       select(2, pcall(InCombatLockdown)) shape appears nowhere.
--
-- OUT OF SCOPE, DELIBERATELY: Modules/Touchstone/ is patched-vendored.
-- UpgradesTab.lua:288-292 carries its own lockdown read, already
-- fail-closed since v0.3.75, and combat_bag_open_guard_spec pins its
-- current shape. Converting it is a patch-lane change, not this PR's;
-- the sweep below skips the whole vendored tree so it cannot
-- false-positive there.

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."

local failed = 0
local function check(cond, msg)
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

local function readLines(path)
  local fh = io.open(path, "rb")
  if not fh then return nil end
  local lines = {}
  for line in fh:lines() do lines[#lines + 1] = line end
  fh:close()
  return lines
end

-- The window of the function a read line lives in: back to the nearest
-- `function` line (at most 8 up), forward to the first bare `end` at or
-- below the function's own indent (at most 16 down). Returns a string.
local function functionWindow(lines, idx)
  local start = idx
  for i = idx, math.max(1, idx - 8), -1 do
    if lines[i]:find("function", 1, true) then start = i break end
  end
  local stop = idx
  for i = idx, math.min(#lines, idx + 16) do
    if lines[i]:match("^%s*end%s*$") then stop = i break end
  end
  local out = {}
  for i = start, stop do out[#out + 1] = lines[i] end
  return table.concat(out, "\n")
end

local READ_PATTERNS = {
  'rawget(_G, "InCombatLockdown")',
  "pcall(InCombatLockdown)",
  "type(InCombatLockdown)",
}

local function isReadLine(line)
  for _, p in ipairs(READ_PATTERNS) do
    if line:find(p, 1, true) then return true end
  end
  return false
end

local function checkWindow(path, lines, idx)
  local w = functionWindow(lines, idx)
  check(w:match("return[^%\n]*==%s*true") == nil,
    path .. ": a lockdown read still ends in `return ... == true` (line "
      .. idx .. ") — truthy-but-not-true would read as not in combat")
  check(w:find("ok%s+and%s+res%s*==") == nil,
    path .. ": fail-open `ok and res == true` shape survives (line "
      .. idx .. ")")
end

-- ═══ A: the 14 known consumers delegate, with fail-closed fallbacks ═══
local CONSUMERS = {
  "Window/HearthTab.lua",
  "Modules/GearRadar/Core.lua",
  "Modules/Hearth/Core.lua",
  "Modules/LootRoll/Core.lua",
  "Modules/QuestRewards/Core.lua",
  "Modules/Sources/Core.lua",
  "Modules/XpOverlay/Core.lua",
  "Modules/Models/Tank.lua",
  "Modules/Models/Physical.lua",
  "Modules/Models/Caster.lua",
  "Modules/Models/Healer.lua",
  "Modules/Models/SpiritCal.lua",
  "Modules/Models/StatFocus.lua",
  "Modules/Window/BestSetView.lua",
}
local DELEGATE = 'if type(pkg.InCombat) == "function" then return pkg.InCombat() end'

for _, rel in ipairs(CONSUMERS) do
  local path = root .. "/MightiePack/" .. rel
  local lines = readLines(path)
  check(lines ~= nil, "A: cannot read " .. rel)
  if lines then
    local dIdx = nil
    for i, line in ipairs(lines) do
      if line:find(DELEGATE, 1, true) then dIdx = i break end
    end
    check(dIdx ~= nil, "A: " .. rel .. " no longer delegates to pkg.InCombat")
    if dIdx then
      local w = functionWindow(lines, dIdx)
      check(w:match("if not ok or %w+ then return true end") ~= nil,
        "A: " .. rel .. " fallback lost the fail-closed truthy shape")
      check(w:match("return[^%\n]*==%s*true") == nil,
        "A: " .. rel .. " fallback still ends in `return ... == true`")
      check(w:find("select(2, pcall(InCombatLockdown))", 1, true) == nil,
        "A: " .. rel .. " fallback uses select(2, pcall(...)) — ok flag dropped")
    end
  end
end

-- ═══ B: sweep of every file the TOC loads ═════════════════════════════
local toc = readLines(root .. "/MightiePack/MightiePack.toc")
check(toc ~= nil, "B: cannot read MightiePack.toc")
if toc then
  for _, entry in ipairs(toc) do
    local rel = entry:match("^%s*(.-%.lua)%s*$")
    if rel and not rel:find("^Modules/Touchstone/") and rel ~= "Core.lua" then
      local path = root .. "/MightiePack/" .. rel
      local lines = readLines(path)
      check(lines ~= nil, "B: TOC lists a file that does not exist: " .. rel)
      if lines then
        local text = table.concat(lines, "\n")
        check(text:find("select(2, pcall(InCombatLockdown))", 1, true) == nil,
          "B: " .. rel .. " uses select(2, pcall(InCombatLockdown)) — ok flag dropped")
        for i, line in ipairs(lines) do
          if isReadLine(line) then checkWindow(rel, lines, i) end
        end
      end
    end
  end
end

if failed > 0 then
  io.stderr:write(tostring(failed) .. " check(s) failed\n")
  os.exit(1)
end
io.write("PASS: all 14 pack-owned combat reads delegate to pkg.InCombat "
  .. "with fail-closed fallbacks, and no shipped pack-owned file outside "
  .. "Core.lua carries a fail-open lockdown read.\n")
