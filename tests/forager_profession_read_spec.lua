-- forager_profession_read_spec.lua — FG.ReadProfessions against both
-- client shapes (Jeremy's empty-paladin screenshot, Dec 2, 2026).
--
-- Shape A is the client as measured (Forever build 69913 surface): the
-- legacy skill-line API (GetNumSkillLines / GetSkillLineInfo) DOES NOT
-- EXIST, and professions are answered by GetProfessions /
-- GetProfessionInfo. On unmodified main the read comes back empty
-- there — every material sorts under "not your professions" and the
-- skinning tooltip never speaks, exactly what Jeremy's screenshot
-- showed on his Herbalism/Alchemy paladin. FAILS on main.
--
-- Shape B is a client with only the legacy skill-line API, modelled on
-- its documented signature — (name, isHeader, isExpanded, skillRank,
-- numTempPoints, ...) — with the rank and temp-points positions given
-- deliberately different values, pinning that the fallback reads the
-- rank (the FOURTH return) and not numTempPoints (the fifth). These
-- assertions pin the position against drift; they pass on main too,
-- where the shipped capture already binds that return.

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."

local failed = 0
local function check(cond, msg)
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

loadFile("Modules/Forager/Data.lua")
loadFile("Modules/Forager/Core.lua")
local FG = pkg.Forager
local D = pkg.ForagerData
check(type(FG) == "table", "pkg.Forager exists")

local function countKeys(t)
  local n = 0
  for _ in pairs(t) do n = n + 1 end
  return n
end

-- ── Shape A: the modern profession API only (the real client) ─────────
GetProfessions = function() return 3, 5, nil, nil, nil, 9 end
GetProfessionInfo = function(slot)
  -- (name, icon, skillLevel, maxSkillLevel, numAbilities, spellOffset,
  --  skillLineID, skillModifier)
  if slot == 3 then return "Herbalism", 0, 275, 300, 0, 0, 182, 0 end
  if slot == 5 then return "Alchemy", 0, 290, 300, 0, 0, 171, 0 end
  if slot == 9 then return "First Aid", 0, 150, 300, 0, 0, 129, 0 end
  return nil
end
-- GetNumSkillLines / GetSkillLineInfo stay absent: gone on this client.

local profsA = FG.ReadProfessions()
check(profsA.Herbalism == 275,
  "shape A: Herbalism read at its skill level (got " .. tostring(profsA.Herbalism) .. ")")
check(profsA.Alchemy == 290,
  "shape A: Alchemy read at its skill level (got " .. tostring(profsA.Alchemy) .. ")")
check(profsA["First Aid"] == 150,
  "shape A: First Aid read from the secondary slot (got "
    .. tostring(profsA["First Aid"]) .. ")")
check(countKeys(profsA) == 3, "shape A: exactly the three professions, no noise")

-- ── Shape A2: all SEVEN profession slots (audit T-R1) ────────────────
-- GetProfessions on this client names seven slots — two primaries, then
-- five secondaries — the same read the client's own professions frame
-- makes (Blizzard_ProfessionsFrame: prim1, prim2, sec1..sec5). The pack
-- used to bind six returns (the old 3.3.5 layout: Archaeology, Fishing,
-- Cooking, First Aid), so a profession in the FIFTH secondary slot was
-- silently dropped and a gathering profession could read as missing.
GetProfessions = function() return 3, 5, 6, 7, 8, 9, 10 end
local bySlot = {
  [3] = { "Herbalism", 275 },
  [5] = { "Alchemy", 290 },
  [6] = { "Skinning", 137 },
  [7] = { "Mining", 200 },
  [8] = { "Blacksmithing", 150 },
  [9] = { "Engineering", 120 },
  [10] = { "Tailoring", 90 },
}
GetProfessionInfo = function(slot)
  local row = bySlot[slot]
  if not row then return nil end
  return row[1], 0, row[2], 300, 0, 0, 0, 0
end
local profsA2 = FG.ReadProfessions()
check(countKeys(profsA2) == 7,
  "shape A2: all seven slots are kept (got " .. countKeys(profsA2) .. ")")
for slot, row in pairs(bySlot) do
  check(profsA2[row[1]] == row[2],
    "shape A2: slot " .. slot .. " (" .. row[1] .. ") reads " .. row[2]
      .. ", got " .. tostring(profsA2[row[1]]))
end
check(profsA2.Tailoring == 90,
  "shape A2: the fifth secondary (the seventh return) is no longer dropped")

-- ── Shape A3: a slot the client names but the character has not trained ──
-- The client can answer a secondary slot with a name and skill 0. A
-- profession at 0 is not one the character has: it must not reach the home
-- page as a 0 / 300 row, and it must not satisfy a gathering gate (a 0-rank
-- Mining cannot mine anything).
GetProfessions = function() return 3, 5, 6, 7, 8 end
GetProfessionInfo = function(slot)
  if slot == 3 then return "Herbalism", 0, 275, 300, 0, 0, 0, 0 end
  if slot == 5 then return "Alchemy", 0, 300, 300, 0, 0, 0, 0 end
  if slot == 6 then return "Skinning", 0, 0, 300, 0, 0, 0, 0 end
  if slot == 7 then return "Fishing", 0, 0, 300, 0, 0, 0, 0 end
  if slot == 8 then return "Mining", 0, 0, 300, 0, 0, 0, 0 end
  return nil
end
local profsA3 = FG.ReadProfessions()
check(countKeys(profsA3) == 2,
  "shape A3: only trained professions are kept (got " .. countKeys(profsA3) .. ")")
check(profsA3.Skinning == nil and profsA3.Fishing == nil and profsA3.Mining == nil,
  "shape A3: a slot named at rank 0 is not a profession the character has")
check(FG.IsRelevant(D.ByName["Copper Ore"], profsA3) == false,
  "shape A3: 0-rank Mining does not make ore relevant")

-- Jeremy's case: the paladin's herbs are HIS (above the divider)...
check(FG.IsRelevant(D.ByName["Peacebloom"], profsA),
  "shape A: the paladin is relevant to his herbs")
local relevantA = FG.OrderedMaterials(profsA)
local peaceLeads = false
for _, m in ipairs(relevantA) do
  if m.name == "Peacebloom" then peaceLeads = true end
end
check(peaceLeads, "shape A: Peacebloom sits in the relevant half, not the dimmed one")
-- ...cloth counts through First Aid (Jeremy's ruling)...
check(FG.IsRelevant(D.ByName["Linen Cloth"], profsA),
  "shape A: cloth is relevant through First Aid")
-- ...and the skinning tooltip stays silent: he is not a skinner.
check(FG.TooltipLine(13, "Beast", profsA) == nil,
  "shape A: no Skinning, no tooltip line")

-- ── Shape B: the legacy skill-line scan only (fallback) ───────────────
GetProfessions = nil
GetProfessionInfo = nil
local lines = {
  { name = "Professions", header = true, rank = 0, temp = 0 },
  { name = "Skinning", rank = 137, temp = 999 },
  { name = "Herbalism", rank = 275, temp = 888 },
  { name = "Mining", rank = 0, temp = 0 },
  { name = "Swords", rank = 55, temp = 777 },
}
GetNumSkillLines = function() return #lines end
GetSkillLineInfo = function(i)
  local s = lines[i]
  if not s then return nil end
  return s.name, s.header, false, s.rank, s.temp, 0, 300
end

local profsB = FG.ReadProfessions()
check(profsB.Skinning == 137,
  "shape B: the rank is the fourth return (137), not numTempPoints (999) — got "
    .. tostring(profsB.Skinning))
check(profsB.Herbalism == 275,
  "shape B: Herbalism read at 275, not its temp points (888) — got "
    .. tostring(profsB.Herbalism))
check(profsB.Swords == nil, "shape B: a weapon skill is not a profession")
check(profsB.Mining == nil,
  "shape B: a skill line at rank 0 is not a profession the character has")
check(countKeys(profsB) == 2, "shape B: headers and non-professions are filtered out")

-- ── B4-42: secret slot / name / skill returns screened safely ──────────
do
  local realType = rawget(_G, "type")
  local function boom() error("secret value touched") end
  local SECRET_NUM = setmetatable({}, {
    __tostring = function() return "secret-num" end,
    __index = boom, __eq = boom, __lt = boom, __le = boom, __concat = boom, __len = boom,
  })
  local SECRET_STR = setmetatable({}, {
    __tostring = function() return "secret-str" end,
    __index = boom, __eq = boom, __lt = boom, __le = boom, __concat = boom, __len = boom,
  })
  local proxies = { [SECRET_NUM] = "number", [SECRET_STR] = "string" }
  rawset(_G, "issecretvalue", function(v) return proxies[v] ~= nil end)
  rawset(_G, "type", function(v)
    local k = proxies[v]
    if k ~= nil then return k end
    return realType(v)
  end)
  GetNumSkillLines, GetSkillLineInfo = nil, nil
  GetProfessions = function() return SECRET_NUM, 3, 4, 5, nil, nil, nil end
  GetProfessionInfo = function(slot)
    if slot == 3 then return SECRET_STR, 0, 100, 300 end
    if slot == 4 then return "Herbalism", 0, SECRET_NUM, 300 end
    if slot == 5 then return "Mining", 0, 75, 300 end
    return nil
  end
  local okSec, profsSec = pcall(FG.ReadProfessions)
  rawset(_G, "type", realType)
  rawset(_G, "issecretvalue", nil)
  check(okSec and profsSec.Mining == 75 and profsSec.Herbalism == 0 and countKeys(profsSec) == 2,
    "B4-42: secret slot/name/skill returns in readModernProfessions are screened safely")
end

if failed == 0 then
  print("forager_profession_read_spec: ok")
else
  print(("forager_profession_read_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
