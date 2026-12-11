-- offspec_store_repair_spec.lua — audit O7 follow-up.
--
-- Modules.lua repairs a corrupt ChestAdvisorDB, but only while it is running:
-- the OffSpec module keeps its setting in that same store and can be reached
-- with Touchstone inert, so it once replaced a corrupt value with a bare {}
-- and said nothing — the bad value gone, the reset silent.
--
-- This spec loads the real Modules/OffSpec/Core.lua against a string where
-- the store should be, sets an off-spec, and checks all three: the value is
-- kept under `_corrupt`, the setting lands in the repaired table, and one line
-- says so. The nil case is pinned too — a store created from nothing must
-- already carry the vendored seed's `role` key, because a bare {} is a shape
-- the vendored body never hands to its own readers.
--
-- Run from the repo root:  lua5.1 tests/offspec_store_repair_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."

local failed = 0
local function check(cond, msg)
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

local messages = {}
local pkg = {
  Print = function(msg) messages[#messages + 1] = tostring(msg) end,
}

ChestAdvisor = {
  parseSpecArg = function(_, arg)
    if tostring(arg):lower() == "holy" then return "holy" end
    return nil
  end,
  lookupSpec = function(_, key)
    if key == "holy" then
      return { key = "holy", name = "Holy", role = "HEALER", weightsKey = "holy" }
    end
    return nil
  end,
  specsFor = function() return {} end,
}
UnitClass = function() return "Paladin", "PALADIN" end

local chunk, err = loadfile(root .. "/MightiePack/Modules/OffSpec/Core.lua")
check(chunk ~= nil, "loadfile OffSpec/Core.lua: " .. tostring(err))

-- ════════════════════════════════════════════════════════════════════
-- (a) A corrupt store: repaired, kept, announced.
-- ════════════════════════════════════════════════════════════════════
ChestAdvisorDB = "junk-value"
local okLoad, loadErr = pcall(chunk, "MightiePack", pkg)
check(okLoad, "(a) OffSpec loads: " .. tostring(loadErr))
local OS = rawget(pkg, "OffSpec")
check(type(OS) == "table" and type(OS.Set) == "function", "(a) pkg.OffSpec.Set exists")
if type(OS) == "table" and type(OS.Set) == "function" then
  local okSet, entry, errMsg = OS.Set("holy")
  check(okSet and type(entry) == "table",
    "(a) OS.Set succeeds against a corrupt store: " .. tostring(errMsg))
  local db = rawget(_G, "ChestAdvisorDB")
  check(type(db) == "table", "(a) the store is a table again (got " .. type(db) .. ")")
  check(type(db) == "table" and db._corrupt == "junk-value",
    "(a) the corrupt value is kept under _corrupt")
  check(type(db) == "table" and db.offSpec == "holy",
    "(a) the setting lands in the repaired store")
  check(#messages == 1, "(a) exactly one line is said (got " .. #messages .. ")")
  check(#messages == 1 and messages[1]:find("_corrupt", 1, true) ~= nil,
    "(a) the line names _corrupt")
end

-- ════════════════════════════════════════════════════════════════════
-- (b) No store at all: created in the vendored seed's shape, silently.
-- ════════════════════════════════════════════════════════════════════
ChestAdvisorDB = nil
for i = #messages, 1, -1 do messages[i] = nil end
if type(OS) == "table" and type(OS.Set) == "function" then
  OS.Set("holy")
  local db = rawget(_G, "ChestAdvisorDB")
  check(type(db) == "table" and type(db.role) == "table",
    "(b) a store created from nothing carries the seed's role key")
  check(type(db) == "table" and db._corrupt == nil,
    "(b) nothing is kept under _corrupt when there was nothing corrupt")
  check(#messages == 0, "(b) a first-run store says nothing (got " .. #messages .. ")")
end

if failed > 0 then
  io.stderr:write(("offspec_store_repair_spec: %d failure(s)\n"):format(failed))
  os.exit(1)
end
print("offspec_store_repair_spec: ok")
