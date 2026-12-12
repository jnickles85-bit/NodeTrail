-- touchstone_patch_lane_spec.lua — the Dec 11 batch-3 patch-lane fixes.
--
-- What this file pins, and why each is a fact rather than a restatement:
--
--   V2. The Settings dropdown menus (vendored OptionsTab.lua) painted
--       their ground with a literal blue-grey (0.06, 0.06, 0.07) — the
--       one off-palette colour in the UI layer. All three sites (the
--       opaque-background helper and the two menu backdrops) now read
--       the palette's C.bg, and the PATCH carries the change, so a
--       re-sync cannot resurrect the literal.
--   V3. The upgrade toast (vendored ChestAdvisor.lua) wore the legacy
--       UI-Tooltip nine-slice backdrop — the last DialogBox-family art
--       on a pack surface. It wears the flat WHITE8x8 kit now.
--   P2. ChestAdvisor's debounced totals pass re-checks combat at its
--       own layer (fail-closed, scan()'s rule) and defers whole to a
--       PLAYER_REGEN_ENABLED re-run, instead of resting entirely on
--       scan()'s deferral.
--
-- These are source pins: the vendored files' behaviour in the live
-- client is covered by the toast/combat specs that drive them, and the
-- vendoring gate (sync_touchstone --verify-shipped, run in CI) proves
-- the shipped files are still the pin plus these patches.

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."

local checks, failed = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

local function readFile(path)
  local f = io.open(path, "r")
  if not f then return "" end
  local text = f:read("*a")
  f:close()
  return text or ""
end

local function count(text, needle)
  local n, i = 0, 1
  while true do
    local j = text:find(needle, i, true)
    if not j then return n end
    n = n + 1
    i = j + 1
  end
end

local optSrc = readFile(root .. "/MightiePack/Modules/Touchstone/OptionsTab.lua")
check(optSrc ~= "", "0. the vendored OptionsTab source is readable")
check(optSrc:find("0.06, 0.06, 0.07", 1, true) == nil,
  "V2. the blue-grey literal is gone from the menus (audit Bruce-V2)")
check(count(optSrc, "C.bg[1]") >= 3,
  "V2. all three menu grounds read the palette bg (audit Bruce-V2)")

local caSrc = readFile(root .. "/MightiePack/Modules/Touchstone/ChestAdvisor/ChestAdvisor.lua")
check(caSrc ~= "", "0. the vendored ChestAdvisor source is readable")
check(caSrc:find('bgFile = "Interface\\\\Tooltips\\\\UI-Tooltip-Background"', 1, true) == nil
  and caSrc:find('edgeFile = "Interface\\\\Tooltips\\\\UI-Tooltip-Border"', 1, true) == nil,
  "V3. the toast's legacy tooltip art is retired (audit Bruce-V3)")
check(caSrc:find("Audit Bruce-V3", 1, true) ~= nil,
  "V3. the toast backdrop change is audit-marked in place (audit Bruce-V3)")
check(count(caSrc, "totalsCombatNow") >= 2,
  "P2. the totals pass has its own fail-closed combat read (audit Bruce-P2)")
check(caSrc:find("_totalsPassDeferred", 1, true) == nil
  and caSrc:find("only the SCAN defers", 1, true) ~= nil,
  "P2. in combat the invalidation runs and only the scan defers — the whole-pass deferral Hark's review rejected stays gone (audit Bruce-P2)")
check(caSrc:find("TooltipBackdropTemplate", 1, true) == nil,
  "V3. the toast is built on a plain BackdropTemplate (audit Bruce-V3)")

local optPatch = readFile(root .. "/tools/touchstone-patches/OptionsTab.lua.patch")
check(optPatch:find("C.bg[1]", 1, true) ~= nil,
  "V2. the OptionsTab PATCH carries the palette read (audit Bruce-V2)")
local caPatch = readFile(root .. "/tools/touchstone-patches/ChestAdvisor__ChestAdvisor.lua.patch")
local removedArt, addedKit = false, false
for line in (caPatch .. "\n"):gmatch("(.-)\n") do
  if line:sub(1, 1) == "-" and line:find("UI-Tooltip-Background", 1, true) then removedArt = true end
  if line:sub(1, 1) == "+" and line:find("WHITE8x8", 1, true) then addedKit = true end
end
check(caPatch:find("totalsCombatNow", 1, true) ~= nil and removedArt and addedKit,
  "P2+V3. the ChestAdvisor PATCH carries both changes — the tooltip art on a removed line, the flat kit on an added one (audits Bruce-P2, Bruce-V3)")

if failed == 0 then
  print(string.format("touchstone_patch_lane_spec: ok (%d checks)", checks))
else
  print(string.format("touchstone_patch_lane_spec: %d of %d check(s) failed", failed, checks))
  os.exit(1)
end
