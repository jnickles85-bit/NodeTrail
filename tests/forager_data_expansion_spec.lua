-- forager_data_expansion_spec.lua — pins the expanded Classic herb ladder
-- (11 previously omitted mid/high herbs -> full 28-herb Classic set) and
-- the 11-entry sourced Fishing starter set.
--
-- Checks:
--   A. All 11 added mid/high herbs exist with verified skill thresholds,
--      non-empty clickable zones in D.ZoneMapIDs, ascending herb skill order,
--      and zero floor pins (Fork 6).
--   B. All 11 Fishing entries exist under kind = "fish", carry verified
--      skill thresholds, clickable zones in D.ZoneMapIDs, and helpful notes,
--      stay open to every character regardless of professions, render under
--      "Fishing" in ForagerTab.ListRows, display "Fishing skill " + note in
--      AnswerLines, and record player finds cleanly in ForagerDB.
--   C. Theme.size.foragerListRows covers the expanded worst-case ListRows
--      length with headroom.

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

local pkg = {}
local function loadFile(path)
  local chunk, err = loadfile(root .. "/MightiePack/" .. path)
  check(chunk ~= nil, "loadfile " .. path .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. path .. ": " .. tostring(e))
end

loadFile("Theme.lua")
loadFile("Modules/Forager/Data.lua")
loadFile("Modules/Forager/Core.lua")
pkg.Window = {}
loadFile("Window/ForagerTab.lua")

local T = pkg.Theme
local D = pkg.ForagerData
local FG = pkg.Forager
local TAB = pkg.Window.ForagerTab

ForagerDB = nil

-- ── A. 11 Added Classic Herbs ──────────────────────────────────────────────
do
  local expectedHerbs = {
    { name = "Stranglekelp",      skill = 85  },
    { name = "Wild Steelbloom",   skill = 115 },
    { name = "Kingsblood",        skill = 125 },
    { name = "Liferoot",          skill = 150 },
    { name = "Fadeleaf",          skill = 160 },
    { name = "Goldthorn",         skill = 170 },
    { name = "Khadgar's Whisker", skill = 185 },
    { name = "Sungrass",          skill = 230 },
    { name = "Ghost Mushroom",    skill = 245 },
    { name = "Golden Sansam",     skill = 260 },
    { name = "Dreamfoil",         skill = 270 },
  }

  for _, exp in ipairs(expectedHerbs) do
    local m = D.ByName[exp.name]
    check(type(m) == "table", "A1. herb exists: " .. exp.name)
    if type(m) == "table" then
      check(m.kind == "herb", "A2. " .. exp.name .. " has kind='herb'")
      check(m.skill == exp.skill,
        ("A3. %s skill is %d (got %s)"):format(exp.name, exp.skill, tostring(m.skill)))
      check(type(m.zones) == "table" and #m.zones >= 2,
        ("A4. %s has >=2 sourced zones (got %d)"):format(exp.name, m.zones and #m.zones or 0))
      check(m.areas == nil, "A5. " .. exp.name .. " has no floor pins (Fork 6)")
      for _, z in ipairs(m.zones or {}) do
        check(type(D.ZoneMapIDs[z]) == "number",
          ("A6. %s zone '%s' exists in D.ZoneMapIDs"):format(exp.name, tostring(z)))
      end
    end
  end

  -- Full herb ladder is 28 herbs in non-decreasing skill order
  local herbCount, prevSkill = 0, 0
  for _, m in ipairs(D.Materials) do
    if m.kind == "herb" then
      herbCount = herbCount + 1
      check(type(m.skill) == "number" and m.skill >= prevSkill,
        ("A7. herb '%s' (%s) stays in ascending skill order after %d"):format(
          m.name, tostring(m.skill), prevSkill))
      prevSkill = m.skill or prevSkill
    end
  end
  check(herbCount == 28, "A8. full Classic open-world herb ladder has 28 herbs (got " .. herbCount .. ")")

  -- Herbalists see Dreamfoil open; non-herbalists see it dimmed
  check(FG.IsRelevant(D.ByName["Dreamfoil"], { Herbalism = 275 }) == true,
    "A9. Dreamfoil is relevant to an Herbalist")
  check(FG.IsRelevant(D.ByName["Dreamfoil"], { Alchemy = 275 }) == true,
    "A10. Dreamfoil is relevant to an Alchemist")
  check(FG.IsRelevant(D.ByName["Dreamfoil"], {}) == false,
    "A11. Dreamfoil stays dimmed for a professionless character")
end

-- ── B. 11 Sourced Fishing Entries ──────────────────────────────────────────
do
  local expectedFish = {
    { name = "Deviate Fish",         skill = 1   },
    { name = "Oily Blackmouth",      skill = 55  },
    { name = "Firefin Snapper",      skill = 55  },
    { name = "Raw Sagefish",         skill = 100 },
    { name = "Raw Greater Sagefish", skill = 205 },
    { name = "Stonescale Eel",       skill = 205 },
    { name = "Raw Glossy Mightfish", skill = 205 },
    { name = "Raw Nightfin Snapper", skill = 205 },
    { name = "Raw Sunscale Salmon",  skill = 205 },
    { name = "Raw Summer Bass",      skill = 205 },
    { name = "Winter Squid",         skill = 225 },
  }

  for _, exp in ipairs(expectedFish) do
    local m = D.ByName[exp.name]
    check(type(m) == "table", "B1. fish exists: " .. exp.name)
    if type(m) == "table" then
      check(m.kind == "fish", "B2. " .. exp.name .. " has kind='fish'")
      check(m.skill == exp.skill,
        ("B3. %s skill is %d (got %s)"):format(exp.name, exp.skill, tostring(m.skill)))
      check(type(m.zones) == "table" and #m.zones >= 1,
        "B4. " .. exp.name .. " has sourced zones")
      check(type(m.note) == "string" and m.note ~= "",
        "B5. " .. exp.name .. " carries a helpful fishing note")
      check(FG.IsRelevant(m, {}) == true,
        "B6. " .. exp.name .. " stays open to every character")
      for _, z in ipairs(m.zones or {}) do
        check(type(D.ZoneMapIDs[z]) == "number",
          ("B7. %s zone '%s' exists in D.ZoneMapIDs"):format(exp.name, tostring(z)))
      end
    end
  end

  -- ForagerTab.ListRows emits a "Fishing" header and lists every fish in the relevant half
  local rows = TAB.ListRows({})
  local sawFishHeader, sawDeviate, sawSquid = false, false, false
  for _, r in ipairs(rows) do
    if r.header == "Fishing" and not r.dimmed then sawFishHeader = true end
    if r.name == "Deviate Fish" and not r.dimmed then sawDeviate = true end
    if r.name == "Winter Squid" and not r.dimmed then sawSquid = true end
  end
  check(sawFishHeader, "B8. ListRows renders an active 'Fishing' group header")
  check(sawDeviate and sawSquid, "B9. ListRows includes shipped fish in the active half")

  -- AnswerLines renders "Fishing skill " + note line for fish (and cave note for Ghost Mushroom)
  local nightLines = TAB.AnswerLines("Raw Nightfin Snapper", {})
  local sawFishSkill, sawNightNote = false, false
  for _, l in ipairs(nightLines) do
    if l.text == "Fishing skill 205" then sawFishSkill = true end
    if l.text:find("Nighttime only", 1, true) then sawNightNote = true end
  end
  check(sawFishSkill, "B10. Fish AnswerLines prints 'Fishing skill 205'")
  check(sawNightNote, "B11. Fish AnswerLines renders the nighttime availability note")

  local ghostLines = TAB.AnswerLines("Ghost Mushroom", { Herbalism = 250 })
  local sawHerbSkill, sawCaveNote = false, false
  for _, l in ipairs(ghostLines) do
    if l.text == "Gathering skill 245" then sawHerbSkill = true end
    if l.text:find("Caves only", 1, true) then sawCaveNote = true end
  end
  check(sawHerbSkill, "B12. Herb AnswerLines keeps 'Gathering skill 245'")
  check(sawCaveNote, "B13. Ghost Mushroom AnswerLines renders its cave note")

  -- Recording a fish catch stores cleanly in ForagerDB and surfaces in Answer
  check(FG.RecordFind("Stonescale Eel", { zone = "Azshara", sub = "Bay of Storms", x = 0.62, y = 0.51 }) == true,
    "B14. RecordFind stores a Stonescale Eel catch in ForagerDB")
  local eelAns = FG.Answer("Stonescale Eel", {})
  check(type(eelAns) == "table" and type(eelAns.found["Azshara"]) == "table" and #eelAns.found["Azshara"] == 1,
    "B15. Answer merges recorded fishing find into the zone list")
end

-- ── C. List pool headroom against real Theme.lua ───────────────────────────
do
  local maxRows = 0
  for _, profs in ipairs({
    {},
    { Herbalism = 300 },
    { Herbalism = 300, Mining = 300 },
    { Herbalism = 300, Mining = 300, Skinning = 300 },
  }) do
    local rows = TAB.ListRows(profs)
    if #rows > maxRows then maxRows = #rows end
  end
  check(maxRows <= T.size.foragerListRows,
    ("C1. Real Theme.size.foragerListRows (%d) covers worst-case ListRows (%d)"):format(
      T.size.foragerListRows, maxRows))
  check(T.size.foragerListRows > maxRows,
    ("C2. List pool (%d) keeps headroom above populated rows (%d)"):format(
      T.size.foragerListRows, maxRows))

  -- Global data integrity across ALL shipped materials
  local seenNames = {}
  for _, m in ipairs(D.Materials) do
    check(type(m.name) == "string" and m.name ~= "" and not seenNames[m.name],
      "C3. unique non-empty material name: " .. tostring(m.name))
    seenNames[m.name] = true
    local zoneSet = {}
    for _, z in ipairs(m.zones or {}) do
      zoneSet[z] = true
      check(type(D.ZoneMapIDs[z]) == "number",
        ("C4. %s zone '%s' exists in D.ZoneMapIDs"):format(tostring(m.name), tostring(z)))
    end
    for _, area in ipairs(m.areas or {}) do
      check(zoneSet[area.zone] == true,
        ("C5. %s area zone '%s' appears in its own zones list"):format(
          tostring(m.name), tostring(area.zone)))
    end
  end
end

if failed == 0 then
  print(string.format("forager_data_expansion_spec: %d check(s), 0 failed", checks))
  print("forager_data_expansion_spec: ok")
else
  print(string.format("forager_data_expansion_spec: %d of %d check(s) failed", failed, checks))
  os.exit(1)
end
