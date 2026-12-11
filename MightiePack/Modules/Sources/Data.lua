-- MightiePack / Sources — the cited-row table (design: the 100x roadmap, M1).
--
-- WHAT THIS FILE IS. A table of item -> source rows that the pack SHIPS, each
-- one carrying the citation it rests on. It is deliberately empty today, and
-- that is not an oversight:
--
--   * Nothing in the pack may state where an item comes from without a source
--     that can be checked. A row typed from memory ("this drops in Uldaman,
--     probably") is exactly the failure this project exists to avoid, and a
--     wrong source is worse than no source: it sends the player to a dungeon
--     that never had the item.
--   * Wowhead's Classic tables are NOT Forever's tables. This client has its
--     own class changes and its own drops (the Protection paladin re-source on
--     2026-12-09 records the same lesson: the sheet was Classic's, the client
--     was not). A row lifted from another client's database is a guess wearing
--     a citation.
--   * The observation store in Core.lua already answers "where did I get this
--     before" from things the player actually looted, with a count and a date.
--     That answer costs nothing and cannot be wrong. This table exists for the
--     sources the player has NOT yet seen — vendors, quests, crafts — where a
--     citation must come first and the row second.
--
-- HOW A ROW IS ADDED (the only procedure):
--   1. Find the fact somewhere checkable: the client's own tooltip text read in
--      game, an addon that ships the table (AtlasLoot, the dungeon journal), or
--      this server's own patch notes.
--   2. Put that somewhere in `basis`, in a form another person can re-run.
--   3. Add the row. `Data.Validate` rejects it at load if `basis` is missing or
--      empty, and the refusal is counted, not swallowed.
--
-- ROW SHAPES (kind is the only required discriminator besides basis):
--
--   { kind = "quest",  itemID = N, basis = "...", questID = N, name = "...",
--     zone = "...", level = N, faction = "Horde"|"Alliance"|nil }
--   { kind = "vendor", itemID = N, basis = "...", name = "...",
--     zone = "...", price = <copper> }
--   { kind = "craft",  itemID = N, basis = "...", profession = "...",
--     skill = N, recipeID = N, reagents = { { itemID = N, count = N }, ... } }
--   { kind = "drop",   itemID = N, basis = "...", name = "...", place = "...",
--     chance = N|nil }   -- nil chance means the source did not state one
--
-- `chance` nil is meaningful and prints as "chance not stated", never as 100%.

local _, pkg = ...

local SD = {}
pkg.SourceData = SD

SD.SCHEMA = 1

--- itemID -> array of rows. Empty by design; see the header.
SD.rows = {}

local KINDS = {
  quest = true, vendor = true, craft = true, drop = true,
}

local REQUIRED = {
  quest = { "questID" },
  vendor = { "name" },
  craft = { "profession" },
  drop = { "name" },
}

--- Is this row fit to answer a player's question?
--- Returns true, or false + the reason. A caller that ignores this and prints
--- an unvalidated row has broken the doctrine, so Core.lua refuses to read a
--- row it has not validated.
function SD.Validate(row)
  if type(row) ~= "table" then return false, "row_not_a_table" end
  if type(row.kind) ~= "string" or not KINDS[row.kind] then
    return false, "unknown_kind"
  end
  if type(row.basis) ~= "string" or row.basis:match("^%s*$") then
    return false, "no_basis"
  end
  if type(row.itemID) ~= "number" or row.itemID <= 0 then
    return false, "no_item_id"
  end
  for _, field in ipairs(REQUIRED[row.kind]) do
    local v = row[field]
    if v == nil or (type(v) == "string" and v:match("^%s*$")) then
      return false, "missing_" .. field
    end
  end
  if row.kind == "drop" and row.chance ~= nil then
    if type(row.chance) ~= "number" or row.chance < 0 or row.chance > 1 then
      return false, "chance_not_fraction"
    end
  end
  return true
end

--- Every validated row for one item, in table order. Invalid rows are skipped;
--- the count of skipped ones is reported by Core.lua's audit rather than hidden.
function SD.For(itemID)
  local rows = SD.rows[itemID]
  if type(rows) ~= "table" then return {} end
  local out = {}
  for _, row in ipairs(rows) do
    if (SD.Validate(row)) then out[#out + 1] = row end
  end
  return out
end

--- How many rows ship today, and how many the table carries. Reported by
--- `/mp source` so an empty table says so out loud instead of looking broken.
function SD.Count()
  local ok, total = 0, 0
  for _, rows in pairs(SD.rows) do
    if type(rows) == "table" then
      for _, row in ipairs(rows) do
        total = total + 1
        if (SD.Validate(row)) then ok = ok + 1 end
      end
    end
  end
  return ok, total
end
