-- forager_dedupe_shape_spec.lua — audit C09 (Tinker) / R-04: the
-- pin dedupe matches like against like.
--
-- FG.RecordFind dedupes a new find against the spots already stored
-- for the material+zone. Two shapes of record exist:
--
--   * a find WITH coordinates dedupes by distance (DEDUPE_RADIUS);
--   * a find WITHOUT coordinates (the client could not position the
--     player) dedupes by subzone — there is nothing else to go on.
--
-- The unmodified loop mixes the two rules in one test: the subzone
-- branch fires whenever EITHER side lacks coordinates, so a
-- coord-less find blocks every later coord'd find in the same
-- subzone, and a coord'd find blocks every later coord-less one.
-- Whichever shape lands first wins the subzone forever and the other
-- shape's pins can never be learned there.
--
-- The rule this spec pins: a find is a duplicate only of a find of
-- the SAME shape. Coord'd finds dedupe against coord'd finds by
-- distance; coord-less finds dedupe against coord-less finds by
-- subzone; neither shape blocks the other.
--
-- Legs (a) and (b) fail on unmodified main; legs (c) and (d) pin
-- the same-shape behaviour that must not change.

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."

local failed = 0
local function check(cond, msg)
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

-- ── The minimal client the module files touch at load ─────────────────
GetNumSkillLines = function() return 0 end
GetSkillLineInfo = function() return nil end
CreateFrame = function()
  local f = { events = {}, scripts = {} }
  function f:RegisterEvent(e) self.events[e] = true end
  function f:SetScript(n, fn) self.scripts[n] = fn end
  return f
end

local pkg = {}
pkg.Print = function() end
local function loadFile(path)
  local chunk, err = loadfile(root .. "/MightiePack/" .. path)
  check(chunk ~= nil, "loadfile " .. path .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. path .. ": " .. tostring(e))
end

loadFile("Modules/Forager/Data.lua")
loadFile("Modules/Forager/Core.lua")
local FG = pkg.Forager
check(type(FG) == "table", "pkg.Forager exists")

local MAT, ZONE = "Peacebloom", "Westfall"
local function freshStore() ForagerDB = nil end
local function spotCount()
  local finds = FG.FindsFor(MAT)
  if type(finds) ~= "table" or type(finds[ZONE]) ~= "table" then return 0 end
  return #finds[ZONE]
end
local function coordless(sub) return { zone = ZONE, sub = sub } end
local function coordd(x, y, sub) return { zone = ZONE, sub = sub, x = x, y = y } end

-- ── (a) Coord-less first must not block a coord'd find ─────────────────
freshStore()
check(FG.RecordFind(MAT, coordless("Moonbrook")) == true,
  "(a) the coord-less find itself records")
check(FG.RecordFind(MAT, coordd(0.42, 0.61, "Moonbrook")) == true,
  "(a) a coord'd find in the same subzone still records after a coord-less one")
check(spotCount() == 2, "(a) the store holds both shapes (got " .. spotCount() .. ")")
-- With both shapes present, same-shape dedupe still applies to each:
check(FG.RecordFind(MAT, coordless("Moonbrook")) == false,
  "(a) a second coord-less find in the subzone still dedupes against the first")
check(FG.RecordFind(MAT, coordd(0.43, 0.615, "Moonbrook")) == false,
  "(a) a coord'd find inside the radius still dedupes against the coord'd spot")

-- ── (b) A coord'd find first must not block a coord-less find ──────────
freshStore()
check(FG.RecordFind(MAT, coordd(0.42, 0.61, "Moonbrook")) == true,
  "(b) the coord'd find itself records")
check(FG.RecordFind(MAT, coordless("Moonbrook")) == true,
  "(b) a coord-less find in the same subzone still records after a coord'd one")
check(spotCount() == 2, "(b) the store holds both shapes (got " .. spotCount() .. ")")
check(FG.RecordFind(MAT, coordd(0.42, 0.61, "Moonbrook")) == false,
  "(b) the same coord'd spot still dedupes with a coord-less spot present")
check(FG.RecordFind(MAT, coordless("Moonbrook")) == false,
  "(b) a second coord-less find still dedupes with a coord'd spot present")

-- ── (c) Coord'd vs coord'd: the distance rule is unchanged ─────────────
freshStore()
check(FG.RecordFind(MAT, coordd(0.42, 0.61, "Moonbrook")) == true,
  "(c) the first coord'd find records")
check(FG.RecordFind(MAT, coordd(0.43, 0.615, "Moonbrook")) == false,
  "(c) a coord'd find inside DEDUPE_RADIUS dedupes")
check(FG.RecordFind(MAT, coordd(0.90, 0.15, "Moonbrook")) == true,
  "(c) a coord'd find beyond the radius records")
check(spotCount() == 2, "(c) the store holds the two distinct spots")

-- ── (d) Coord-less vs coord-less: the subzone rule is unchanged ────────
freshStore()
check(FG.RecordFind(MAT, coordless("Moonbrook")) == true,
  "(d) the first coord-less find records")
check(FG.RecordFind(MAT, coordless("Moonbrook")) == false,
  "(d) a second coord-less find in the same subzone dedupes")
check(FG.RecordFind(MAT, coordless("Jangolode Mine")) == true,
  "(d) a coord-less find in a different subzone records")
check(spotCount() == 2, "(d) the store holds one spot per subzone")

if failed == 0 then
  print("forager_dedupe_shape_spec: ok")
else
  print(("forager_dedupe_shape_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
