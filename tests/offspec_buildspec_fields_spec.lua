-- offspec_buildspec_fields_spec.lua — the off-spec is judged as ITSELF (H5,
-- Jeremy, Dec 14 2026).
--
-- THE DEFECT. `OS.BuildSpec` cloned the main spec and swapped only
-- weightsKey / role / clientRole / specName. Every other spec-identity
-- field stayed the MAIN spec's, so an off-spec was partly judged as the
-- character's active spec:
--
--   talentTree    — Verdict.specNamesHealer reads it, so a Prot main spec's
--                   tree made ANY off-spec answer "the talents named this",
--                   and a nil-tree main spec made a healer off-spec fall
--                   through Verdict.healingContext's leveling gate.
--   recordedRole  — /up role melee on the main spec blocked healer
--                   arbitration for a deliberately chosen Healer off-spec;
--                   "spell" on the main spec leaked the other way.
--   name          — Verdict.substantiated and the rogue dagger policy read
--                   `spec.name`, so an Assassination off-spec was measured
--                   under "Combat".
--   profileLabel  — the rendered line labelled the off-spec with the main
--                   spec's name.
--   order         — a failed classRoleOrder lookup left the main spec's
--                   order in place (a spell off-spec judged on a melee order).
--
-- Run from the repo root:  lua5.1 tests/offspec_buildspec_fields_spec.lua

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

local currentClass = "PALADIN"
UnitClass = function() return currentClass, currentClass end
UnitLevel = function() return 47 end

GetAddOnMetadata = function(name, what)
  if name ~= "MightiePack" then return nil end
  if what == "Version" then return "0.4.13-dev" end
  if what == "Interface" then return "16001" end
  return nil
end
tinsert, tremove, tsort = table.insert, table.remove, table.sort
format = string.format
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end

MightiePackDB = { modules = { Touchstone = true }, seen = { firstRun = true }, bugCount = 0 }
StatForgeDB = { ui = { scale = 1 }, firstUse = false }
ChestAdvisorDB = { role = {} }

Enum = { TooltipDataType = { Item = 0 } }
TooltipDataProcessor = { AddTooltipPostCall = function() end }

local pkg = {}
local function loadFile(path)
  if not path:match("%.lua$") then return end -- harness: skip non-.lua TOC entries (client loads .xml)
  local chunk, err = loadfile(root .. "/MightiePack/" .. path)
  check(chunk ~= nil, "loadfile " .. path .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. path .. ": " .. tostring(e))
end

local toc = assert(io.open(root .. "/MightiePack/MightiePack.toc", "r"))
local tocText = toc:read("*a")
toc:close()
for line in tocText:gmatch("[^\r\n]+") do
  local t = line:gsub("^%s+", ""):gsub("%s+$", "")
  if t ~= "" and not t:match("^##") then loadFile(t) end
end
check(pcall(pkg.EnableModules), "0. enabled modules start cleanly")

local OS = pkg.OffSpec
local V = _G.Verdict
check(type(OS) == "table" and type(OS.BuildSpec) == "function",
  "0. pkg.OffSpec.BuildSpec exists")
check(type(V) == "table" and type(V.healingContext) == "function",
  "0. Verdict.healingContext exists")

-- ── A. HEALER OFF-SPEC OVER A MELEE-RECORDED MAIN SPEC ─────────────────
-- Ret main spec with /up role melee recorded, Holy chosen as the off-spec.
-- Before the fix: talentTree leaked "Retribution", recordedRole leaked
-- "melee", name/profileLabel stayed "Retribution", and healingContext
-- answered false — silently blocking healer arbitration.
local retMain = {
  class = "PALADIN", classDisplay = "Paladin", level = 47, context = "leveling",
  weightsKey = "ret", role = "melee", clientRole = "DAMAGER",
  name = "Retribution", specName = "Retribution",
  profileLabel = "Retribution", profileSource = "talents",
  talentTree = "Retribution", recordedRole = "melee",
  order = { "Strength", "Intellect", "Stamina" },
}
local holyEntry = { key = "holy", name = "Holy", weightsKey = "holy",
  orderWord = "spell", role = "HEALER" }

do
  local off = OS.BuildSpec(retMain, holyEntry)
  check(type(off) == "table", "A1. BuildSpec returns a table")
  check(off and off.name == "Holy",
    "A2. the off-spec carries its OWN name (got " .. tostring(off and off.name) .. ")")
  check(off and off.profileLabel == "Holy",
    "A3. the label is the off-spec's (got " .. tostring(off and off.profileLabel) .. ")")
  check(off and off.profileSource == "offspec",
    "A4. profileSource says offspec (got " .. tostring(off and off.profileSource) .. ")")
  check(off and off.specSource == "offspec" and off.specName == "Holy",
    "A5. the legacy specSource/specName agree")
  check(off and off.talentTree == nil,
    "A6. the main spec's talent tree does not leak (got "
    .. tostring(off and off.talentTree) .. ")")
  check(off and off.recordedRole == "spell",
    "A7. a chosen Healer off-spec records spell (got "
    .. tostring(off and off.recordedRole) .. ")")
  check(off and off.clientRole == "HEALER" and off.role == "spell",
    "A8. clientRole/role come from the entry")
  check(off and off.weightsKey == "holy", "A9. weightsKey comes from the entry")
  -- Shared character/environment fields still come from the main spec.
  check(off and off.class == "PALADIN" and off.level == 47
      and off.context == "leveling",
    "A10. class, level and context are still the character's")

  -- The real consumers.
  check(V.healingContext(off) == true,
    "A11. Verdict.healingContext is true for a Healer off-spec over a "
    .. "melee-recorded main spec (got " .. tostring(V.healingContext(off)) .. ")")
  check(V.healerRoleHint(off) == false,
    "A12. no /up role spell hint is emitted (got "
    .. tostring(V.healerRoleHint(off)) .. ")")
  local H = rawget(_G, "Healer")
  if type(H) == "table" and type(H.applies) == "function" then
    check(H.applies(off) == true, "A13. Healer.applies accepts the off-spec")
  end
end

-- ── B. HEALER OFF-SPEC OVER A MAIN SPEC WITH NOTHING RECORDED ──────────
-- A chosen Gear-for main spec: no recordedRole, no talent tree. The healer
-- off-spec must still reach healing evaluation.
do
  local bare = {
    class = "PALADIN", classDisplay = "Paladin", level = 47,
    context = "leveling", weightsKey = "ret", role = "melee",
    clientRole = "DAMAGER", name = "Retribution", specName = "Retribution",
    profileLabel = "Retribution", profileSource = "chosen",
    talentTree = nil, recordedRole = nil,
  }
  local off = OS.BuildSpec(bare, holyEntry)
  check(off and off.recordedRole == "spell",
    "B1. the Healer off-spec records spell even with nothing on the main spec")
  check(off and off.talentTree == nil, "B2. no talent tree is inherited")
  check(V.healingContext(off) == true,
    "B3. healingContext is true (got " .. tostring(V.healingContext(off)) .. ")")
end

-- ── C. NON-HEALER OFF-SPEC OVER A HEALER MAIN SPEC ─────────────────────
-- Holy main spec with the talents named and spell recorded; Retribution
-- off-spec. Before the fix the tree and the recorded role leaked the other
-- way, and the off-spec answered as a healer.
do
  local holyMain = {
    class = "PALADIN", classDisplay = "Paladin", level = 47, context = "raid",
    weightsKey = "holy", role = "spell", clientRole = "HEALER",
    name = "Holy", specName = "Holy", profileLabel = "Holy",
    profileSource = "talents", talentTree = "Holy", recordedRole = "spell",
    order = { "Intellect", "Spirit", "Stamina" },
  }
  local retEntry = { key = "ret", name = "Retribution", weightsKey = "ret",
    orderWord = "melee", role = "DAMAGER" }
  local off = OS.BuildSpec(holyMain, retEntry)
  check(off and off.talentTree == nil,
    "C1. the Holy talent tree does not leak into the Ret off-spec (got "
    .. tostring(off and off.talentTree) .. ")")
  check(off and off.recordedRole == nil,
    "C2. a non-healer off-spec records nothing (got "
    .. tostring(off and off.recordedRole) .. ")")
  check(off and off.name == "Retribution" and off.profileLabel == "Retribution",
    "C3. the off-spec carries its own name and label")
  check(V.healingContext(off) == false,
    "C4. the Ret off-spec is not a healing context (got "
    .. tostring(V.healingContext(off)) .. ")")
end

-- ── D. ROGUE SPEC-NAME IDENTITY ────────────────────────────────────────
-- Verdict.substantiated and the dagger weapon policy read `spec.name`.
do
  local combatMain = {
    class = "ROGUE", classDisplay = "Rogue", level = 60, context = "raid",
    weightsKey = "combat", role = "melee", clientRole = "DAMAGER",
    name = "Combat", specName = "Combat", profileLabel = "Combat",
    profileSource = "talents", talentTree = "Combat", recordedRole = "melee",
  }
  local assaEntry = { key = "assassination", name = "Assassination",
    weightsKey = "assassination", orderWord = "melee", role = "DAMAGER" }
  local off = OS.BuildSpec(combatMain, assaEntry)
  check(off and off.name == "Assassination",
    "D1. the off-spec's name is Assassination (got "
    .. tostring(off and off.name) .. ")")
  check(off and off.profileLabel == "Assassination",
    "D2. and so is its label (got " .. tostring(off and off.profileLabel) .. ")")
  check(off and off.class == "ROGUE" and off.classDisplay == "Rogue",
    "D3. the class fields are still the character's")
end

-- ── E. THE ORDER FALLBACK GUARD ─────────────────────────────────────────
-- A failed or nil classRoleOrder lookup must CLEAR the order, not keep the
-- main spec's (a spell off-spec judged on a melee order).
do
  local orig = V.classRoleOrder
  V.classRoleOrder = function() return nil end
  local off = OS.BuildSpec(retMain, holyEntry)
  check(off and off.order == nil,
    "E1. a nil order lookup clears the order (got " .. tostring(off and off.order) .. ")")
  V.classRoleOrder = function() error("spec: lookup failed") end
  local off2 = OS.BuildSpec(retMain, holyEntry)
  check(off2 and off2.order == nil, "E2. a throwing lookup clears the order")
  V.classRoleOrder = orig
  local off3 = OS.BuildSpec(retMain, holyEntry)
  check(off3 and type(off3.order) == "table",
    "E3. with Verdict intact the off-spec gets its own order")
end

if failed > 0 then
  io.stderr:write(tostring(failed) .. " of " .. tostring(checks) .. " check(s) failed\n")
  os.exit(1)
end
print("offspec_buildspec_fields_spec: ok (" .. tostring(checks) .. " checks)")
