-- forager_profession_gate_spec.lua — design §5 / R2: the profession law.
--
-- The module only ever speaks to the relevant profession, and relevance
-- reads GATHERS IT or CRAFTS WITH IT. This pins the pure check every
-- surface consults:
--
--   * a gatherer is relevant to their own kind and nothing else's (except
--     cloth and future fishing, which any character can farm);
--   * a craft counts (Alchemy → herbs, Tailoring → cloth);
--   * cloth is open to every character regardless of professions;
--   * the lookup's order is relevant-first, the rest after, with every
--     material appearing exactly once across the two halves;
--   * cross-listing exists only for a DUAL gatherer.
--
-- Fails on unmodified main: Modules/Forager does not exist there.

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
check(type(D) == "table" and type(D.ByName) == "table", "the floor data loaded")

local function mat(name) return D.ByName[name] end
local function contains(list, name)
  for _, m in ipairs(list) do
    if (type(m) == "table" and m.name or m) == name then return true end
  end
  return false
end

-- ── Relevance: gathers it ──────────────────────────────────────────────
local herbalist = { Herbalism = 120 }
check(FG.IsRelevant(mat("Peacebloom"), herbalist), "an herbalist is relevant to Peacebloom")
check(not FG.IsRelevant(mat("Copper Ore"), herbalist), "an herbalist is not relevant to Copper Ore")
check(not FG.IsRelevant(mat("Medium Leather"), herbalist), "an herbalist is not relevant to leather")
check(FG.IsRelevant(mat("Linen Cloth"), herbalist), "cloth is open to every character (incl. an herbalist)")

local skinner = { Skinning = 200 }
check(FG.IsRelevant(mat("Heavy Leather"), skinner), "a skinner is relevant to Heavy Leather")
check(not FG.IsRelevant(mat("Peacebloom"), skinner), "a skinner is not relevant to Peacebloom")

-- ── Relevance: crafts with it ──────────────────────────────────────────
local alchemist = { Alchemy = 100 }
check(FG.IsRelevant(mat("Peacebloom"), alchemist), "an alchemist crafts with herbs")
check(not FG.IsRelevant(mat("Copper Ore"), alchemist), "an alchemist does not craft with ore")

local tailor = { Tailoring = 200 }
check(FG.IsRelevant(mat("Linen Cloth"), tailor), "a tailor crafts with cloth")
check(not FG.IsRelevant(mat("Peacebloom"), tailor), "a tailor does not craft with herbs")

-- First Aid and cloth: cloth is always open, while ore stays profession-gated.
local medic = { ["First Aid"] = 150 }
check(FG.IsRelevant(mat("Linen Cloth"), medic), "cloth stays open with First Aid")
check(not FG.IsRelevant(mat("Copper Ore"), medic), "First Aid does not make ore relevant")

-- An Alchemy/Herbalism paladin sees herbs AND cloth open, while ore/leather stay dimmed.
local paladin = { Alchemy = 300, Herbalism = 300 }
check(FG.IsRelevant(mat("Peacebloom"), paladin), "the paladin is relevant to his herbs")
check(FG.IsRelevant(mat("Linen Cloth"), paladin), "cloth is open to the paladin too")
check(not FG.IsRelevant(mat("Copper Ore"), paladin), "ore stays dimmed without Mining/Blacksmithing/Engineering")
check(not FG.IsRelevant(mat("Light Leather"), paladin), "leather stays dimmed without Skinning/Leatherworking")

-- ── The lookup order: relevant first, rest after, nothing lost ─────────
local relevant, other = FG.OrderedMaterials(herbalist)
check(contains(relevant, "Peacebloom"), "Peacebloom leads for an herbalist")
check(not contains(relevant, "Copper Ore"), "Copper Ore is not in the herbalist's half")
check(contains(other, "Copper Ore"), "Copper Ore is in the dimmed half, not hidden")
check(#relevant + #other == #D.Materials,
  "every material appears exactly once across the halves ("
    .. #relevant .. " + " .. #other .. " vs " .. #D.Materials .. ")")
for _, m in ipairs(relevant) do
  check(FG.IsRelevant(m, herbalist), "the first half is all relevant (" .. m.name .. ")")
end
for _, m in ipairs(other) do
  check(not FG.IsRelevant(m, herbalist), "the second half is none relevant (" .. m.name .. ")")
end

-- A character with no professions at all: cloth and fishing stay open in
-- the relevant half, while herbs/ore/leather sit dimmed.
local nobody = {}
local relNone, otherAll = FG.OrderedMaterials(nobody)
local openCount = 0
for _, m in ipairs(D.Materials) do
  if m.kind == "cloth" or m.kind == "fish" then openCount = openCount + 1 end
end
check(#relNone == openCount and #relNone + #otherAll == #D.Materials,
  "a professionless character sees cloth + fishing open (" .. #relNone .. " vs " .. openCount .. ") and the rest dimmed")
for _, m in ipairs(relNone) do
  check(m.kind == "cloth" or m.kind == "fish",
    "only cloth and fishing sit open for a professionless character (" .. m.name .. ")")
end
check(FG.IsRelevant(mat("Deviate Fish"), nobody),
  "shipped fishing materials are open to every character")

-- ── Cross-listing: dual gatherers only ─────────────────────────────────
check(#FG.CrossList(mat("Peacebloom"), herbalist) == 0,
  "a pure herbalist gets no ore cross-listing")
local miner = { Mining = 90 }
check(#FG.CrossList(mat("Peacebloom"), miner) == 0,
  "a pure miner looking at an herb gets no cross-listing either")

local dual = { Herbalism = 120, Mining = 90 }
local cross = FG.CrossList(mat("Peacebloom"), dual)
check(#cross == 1 and cross[1] == "Copper Ore",
  "a dual gatherer's Peacebloom cross-lists the ores sharing its zones (got "
    .. table.concat(cross, ", ") .. ")")
local crossMage = FG.CrossList(mat("Mageroyal"), dual)
check(#crossMage == 3 and crossMage[1] == "Copper Ore" and crossMage[2] == "Tin Ore"
  and crossMage[3] == "Silver Ore",
  "Mageroyal's zones (Barrens, Loch Modan, Westfall...) cross-list Copper, Tin and Silver (got "
    .. table.concat(crossMage, ", ") .. ")")
local crossBack = FG.CrossList(mat("Copper Ore"), dual)
check(contains(crossBack, "Peacebloom") and contains(crossBack, "Mageroyal"),
  "and back: Copper Ore cross-lists the herbs sharing its zones")
check(not contains(crossBack, "Plaguebloom"),
  "an herb sharing no zone with Copper Ore is not cross-listed")

-- Cloth and leather never cross-list (they are drops, not nodes).
check(#FG.CrossList(mat("Linen Cloth"), dual) == 0, "cloth has no cross-listing")
check(#FG.CrossList(mat("Heavy Leather"), dual) == 0, "leather has no cross-listing")

if failed == 0 then
  print("forager_profession_gate_spec: ok")
else
  print(("forager_profession_gate_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
