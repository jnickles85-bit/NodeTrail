-- MightiePack / Forager — the gathering companion (design:
-- bruce/2026-12-02-gathering-module-design.md, rulings of Dec 2, 2026).
--
-- One question, answered where it is asked: "Where do I get this?"
-- This file is the module's logic — the profession check (§5), the
-- recorder and the account-wide memory (§6), the answer merge (§7.2),
-- the pin choice (§7.3) and the skinning tooltip line (§8). The shipped
-- floor lives in Data.lua; the window page lives in Window/ForagerTab.lua.
-- Presentation never reads raw data directly: it asks this file what is
-- true and whether it may speak (§4).
--
-- Deliberate difference from Touchstone, ruled not accidental (§6.3):
-- ForagerDB is an ACCOUNT-WIDE SavedVariables store. Gear picks are a
-- character's business; gathering memory is the player's — "Jeremy
-- knows, not just Merciful Mightie."

local _, pkg = ...

local FG = {}
pkg.Forager = FG

local D = pkg.ForagerData

-- ── Constants (design §6.2, accepted as designed Dec 2) ────────────────
FG.DEDUPE_RADIUS = 0.04   -- map-coordinate distance that is "the same spot"
FG.MAX_SPOTS = 12         -- hard cap of spots per material per zone

-- The skinning requirement formula is published-sourced (Wowpedia,
-- "Skinning", stated verbatim; Wowhead's WoW Forever overview; the
-- Forever skinning guide at theforeverguides.com) but NOT yet verified
-- on the Forever client. Until Jeremy's in-game boundary check verifies
-- it, the tooltip prints NO skill verdict (design §3.2 / §8 case 4):
-- leather and hide only, never a guessed "too high". Flipping this flag
-- is the verification act, not a code change.
FG.VERIFIED_FORMULA = false

-- ── The profession check (§5) ──────────────────────────────────────────
FG.GATHER_PROF = { herb = "Herbalism", ore = "Mining", leather = "Skinning" }

-- Which kinds each craft consumes, at kind granularity (§5.1: the check
-- is written generally, so any craft that consumes a covered kind
-- counts). First Aid counts for cloth — Jeremy's ruling, Dec 2.
FG.CRAFT_USES = {
  Alchemy = { herb = true },
  Blacksmithing = { ore = true },
  Engineering = { ore = true },
  Leatherworking = { leather = true },
  Tailoring = { cloth = true },
  ["First Aid"] = { cloth = true },
}

FG.KNOWN_PROFS = {
  Herbalism = true, Mining = true, Skinning = true,
  Alchemy = true, Blacksmithing = true, Engineering = true,
  Leatherworking = true, Tailoring = true, ["First Aid"] = true,
}

--- The modern profession API (§5.1): GetProfessions names the
--- character's profession slots — two primaries, then FIVE secondaries
--- (audit T-R1: the client's own professions frame reads
--- prim1, prim2, sec1..sec5, Blizzard_ProfessionsFrame). The pack used
--- to bind six returns, the old 3.3.5 layout, so a profession in the
--- fifth secondary slot vanished. GetProfessionInfo answers
--- (name, icon, skillLevel, ...) for a slot. This is the only profession
--- surface the Forever client has — measured on build 69913, its legacy
--- skill-line API (GetNumSkillLines / GetSkillLineInfo) does not exist
--- there, so a skill-line-only read silently returns nothing in game
--- (Jeremy's Herbalism/Alchemy paladin read as professionless, Dec 2, 2026).
--- Every step is guarded; any surprise leaves `out` untouched and the
--- caller falls back. Returns true when at least one known profession
--- was read.
local function readModernProfessions(out)
  if type(GetProfessions) ~= "function" or type(GetProfessionInfo) ~= "function" then
    return false
  end
  local ok, p1, p2, s1, s2, s3, s4, s5 = pcall(GetProfessions)
  if not ok then return false end
  local found = false
  -- Each slot is taken explicitly, never via ipairs over a packed
  -- table: untrained slots come back nil, and a nil hole would stop
  -- ipairs before the later slots (a First Aid behind untrained
  -- Fishing/Cooking is exactly the common case).
  local function take(slot)
    if type(slot) ~= "number" then return end
    local okInfo, name, _, skill = pcall(GetProfessionInfo, slot)
    if okInfo and type(name) == "string" and FG.KNOWN_PROFS[name] then
      -- A slot the client names at rank 0 is a profession this character
      -- does not have — learning one grants skill 1. Keeping it would show
      -- a 0 / 300 row on the home page and let a gathering gate pass for a
      -- profession that cannot gather anything.
      local rank = tonumber(skill)
      if rank == nil or rank > 0 then
        out[name] = rank or 0
        found = true
      end
    end
  end
  take(p1)
  take(p2)
  take(s1)
  take(s2)
  take(s3)
  take(s4)
  take(s5)
  return found
end

--- Read the character's professions and ranks (§5.1). Returns
--- { [professionName] = rank }. The modern API is preferred; the
--- legacy skill-line scan is the fallback for clients that still have
--- it. Defensive by shape: a client (or a spec stub) with neither API
--- answers an empty table, and the module then simply has nothing to
--- say.
function FG.ReadProfessions()
  local out = {}
  if readModernProfessions(out) then return out end
  if type(GetNumSkillLines) ~= "function" or type(GetSkillLineInfo) ~= "function" then
    return out
  end
  local ok, n = pcall(GetNumSkillLines)
  if not ok or type(n) ~= "number" then return out end
  for i = 1, n do
    -- GetSkillLineInfo returns (name, isHeader, isExpanded, skillRank,
    -- numTempPoints, ...): the rank is the FOURTH return. The returns
    -- are bound as one table so the position is explicit — line[1] is
    -- pcall's status, so the rank sits at line[5] and numTempPoints
    -- at line[6]; reading line[6] as the rank would report every
    -- profession at its temp-points value.
    local line = { pcall(GetSkillLineInfo, i) }
    if line[1] and type(line[2]) == "string" and not line[3]
      and FG.KNOWN_PROFS[line[2]] then
      local rank = tonumber(line[5])
      -- Same rule as the modern read: rank 0 is a profession the character
      -- does not have (see readModernProfessions).
      if rank == nil or rank > 0 then
        out[line[2]] = rank or 0
      end
    end
  end
  return out
end

--- The cached profession table, read on first use and refreshed on
--- skill changes (§5.1) by the runtime's SKILL_LINES_CHANGED handler.
function FG.Professions()
  if type(FG._profs) ~= "table" then
    FG._profs = FG.ReadProfessions()
  end
  return FG._profs
end

function FG.RefreshProfessions()
  FG._profs = FG.ReadProfessions()
  return FG._profs
end

--- The relevance function every surface consults (R2): cloth (and future
--- fishing) can be farmed by any character regardless of professions;
--- herbs, ore and leather stay gated to characters who GATHER or CRAFT
--- WITH them.
function FG.IsRelevant(mat, profs)
  if type(mat) ~= "table" then return false end
  if mat.kind == "cloth" or mat.kind == "fish" then return true end
  profs = profs or FG.Professions()
  local gather = FG.GATHER_PROF[mat.kind]
  if gather and profs[gather] ~= nil then return true end
  for craft, kinds in pairs(FG.CRAFT_USES) do
    if profs[craft] ~= nil and kinds[mat.kind] then return true end
  end
  return false
end

--- The lookup's order (§5.2.2): the character's materials first, the
--- rest after — each half in floor order. The tab draws the divider
--- between the two halves and dims the second.
function FG.OrderedMaterials(profs)
  profs = profs or FG.Professions()
  local relevant, other = {}, {}
  for _, mat in ipairs(D and D.Materials or {}) do
    if FG.IsRelevant(mat, profs) then
      relevant[#relevant + 1] = mat
    else
      other[#other + 1] = mat
    end
  end
  return relevant, other
end

--- Cross-listing (R3, §5.2.3): for a DUAL gatherer, the other gathering
--- kind's materials that share the looked-up material's zones. A single
--- gatherer gets an empty list — no noise from a profession they do not
--- practise.
function FG.CrossList(mat, profs)
  local out = {}
  if type(mat) ~= "table" then return out end
  profs = profs or FG.Professions()
  local otherKind
  if mat.kind == "herb" then otherKind = "ore"
  elseif mat.kind == "ore" then otherKind = "herb"
  else return out end
  -- Dual means dual: the character gathers BOTH kinds.
  if profs[FG.GATHER_PROF[mat.kind]] == nil then return out end
  if profs[FG.GATHER_PROF[otherKind]] == nil then return out end
  local zoneSet = {}
  for _, z in ipairs(mat.zones or {}) do zoneSet[z] = true end
  for _, m in ipairs(D and D.Materials or {}) do
    if m.kind == otherKind then
      for _, z in ipairs(m.zones or {}) do
        if zoneSet[z] then
          out[#out + 1] = m.name
          break
        end
      end
    end
  end
  return out
end

-- ── Memory: the account-wide store (§6) ────────────────────────────────
--- The store, created on first touch. Shape:
---   ForagerDB.finds = { [itemName] = { [zone] = { {x, y, sub}, ... } } }
--- Presence only (R5): no timestamps, no counters.
function FG.Store()
  if ForagerDB ~= nil and type(ForagerDB) ~= "table" then
    -- Corrupt SavedVariables (audit round 2, B15): keep the value under
    -- _corrupt, say so once in chat, and only then reset the store.
    local bad = ForagerDB
    ForagerDB = { _corrupt = bad }
    if type(pkg.Print) == "function" then
      pkg.Print("ForagerDB was not a table; the old value was kept under "
        .. "ForagerDB._corrupt and the store was reset.")
    end
  end
  if type(ForagerDB) ~= "table" then ForagerDB = {} end
  if ForagerDB.finds ~= nil and type(ForagerDB.finds) ~= "table" then
    -- The sub-table gets the root's discipline (audit F6 / Hark
    -- S3-08): keep the value under _corrupt, say so once, and only
    -- then reset — the old shape replaced it silently and the
    -- remembered finds vanished without a trace. Kept values do
    -- not nest: corrupting the same key twice overwrites the first
    -- kept value (true at every _corrupt site; Ara's group-8 note).
    local bad = ForagerDB.finds
    ForagerDB.finds = {}
    if type(ForagerDB._corrupt) == "table" then
      ForagerDB._corrupt.finds = bad
    elseif ForagerDB._corrupt == nil then
      ForagerDB._corrupt = { finds = bad }
    else
      ForagerDB._corrupt = { kept = ForagerDB._corrupt, finds = bad }
    end
    if type(pkg.Print) == "function" then
      pkg.Print("ForagerDB.finds was not a table; the old value was kept under "
        .. "ForagerDB._corrupt.finds and the finds were reset.")
    end
  end
  if type(ForagerDB.finds) ~= "table" then ForagerDB.finds = {} end
  return ForagerDB
end

local function dist2(ax, ay, bx, by)
  local dx, dy = (ax or 0) - (bx or 0), (ay or 0) - (by or 0)
  return dx * dx + dy * dy
end

-- ── Secret-safe reads (M5, Dec 14 2026) ────────────────────────────────
-- On this client a secret value still reports type(v) == "number" (or
-- "string") and THROWS on any relational comparison, so the secret check
-- comes FIRST in every helper below.
local function safeIsSecret(v)
  if v == nil then return false end
  local fn = rawget(_G, "issecretvalue")
  if type(fn) ~= "function" then return false end
  local ok, res = pcall(fn, v)
  return ok and res == true
end

local function safeNum(v)
  if safeIsSecret(v) then return nil end
  if type(v) ~= "number" or v ~= v then return nil end
  return v
end

local function safeStr(v)
  if safeIsSecret(v) then return nil end
  if type(v) ~= "string" or v == "" then return nil end
  return v
end

-- Combat read (S4-01): delegates to the pack's one fail-closed helper.
local function inCombat()
  if type(pkg.InCombat) == "function" then return pkg.InCombat() end
  local fn = rawget(_G, "InCombatLockdown")
  if type(fn) ~= "function" then return false end
  local ok, res = pcall(fn)
  if not ok or res then return true end
  return false
end

--- Record one find (§6.2). `place` = { zone, sub, x, y } (x/y may be
--- nil when the client cannot position the player; the subzone then
--- carries the dedupe). Dedupe matches like against like: a coord'd
--- find dedupes only against coord'd spots (by radius), a coord-less
--- find only against coord-less spots (by subzone). Returns true when a NEW spot was stored —
--- a find inside the dedupe radius of a known spot, or beyond the
--- per-zone cap, stores nothing and returns false. That pair of rules
--- is the size bound (§6.4): records can never exceed
--- materials × zones × MAX_SPOTS.
function FG.RecordFind(itemName, place)
  if type(itemName) ~= "string" or not (D and D.ByName[itemName]) then return false end
  if type(place) ~= "table" or type(place.zone) ~= "string" or place.zone == "" then
    return false
  end
  local store = FG.Store()
  local byZone = store.finds[itemName]
  if type(byZone) ~= "table" then
    byZone = {}
    store.finds[itemName] = byZone
  end
  local spots = byZone[place.zone]
  if type(spots) ~= "table" then
    spots = {}
    byZone[place.zone] = spots
  end
  local r2 = FG.DEDUPE_RADIUS * FG.DEDUPE_RADIUS
  -- M4: only a spot whose coordinates are BOTH numbers can be measured.
  local placeHasCoords = type(place.x) == "number" and type(place.y) == "number"
  local placeCoordless = place.x == nil and place.y == nil
  for _, spot in ipairs(spots) do
    -- A malformed stored entry (audit C12 / R-14): the store is
    -- persisted, so a non-table spot written by anything else would
    -- throw here on every LOOT_CLOSED that records — the pin and
    -- nearest-find readers already skip entries that are not tables;
    -- the recorder now does the same.
    local spotIsTable = type(spot) == "table"
    local spotHasCoords = spotIsTable and type(spot.x) == "number"
      and type(spot.y) == "number"
    local spotCoordless = spotIsTable and spot.x == nil and spot.y == nil
    if placeHasCoords and spotHasCoords then
      if dist2(place.x, place.y, spot.x, spot.y) < r2 then return false end
    elseif placeCoordless and spotCoordless
      and (place.sub or "") == (spot.sub or "") then
      -- Neither find has coordinates to tell two finds apart: same
      -- zone and subzone is the same spot as far as anyone can
      -- honestly say. A MIXED pair — one find with coordinates, one
      -- without — never dedupes (audit C09): the coord-less record
      -- cannot honestly stand in for a spot on the map, and the
      -- coord'd one says nothing about the subzone as a whole, so
      -- neither shape blocks the other in that subzone.
      return false
    end
  end
  if #spots >= FG.MAX_SPOTS then return false end
  spots[#spots + 1] = { x = place.x, y = place.y, sub = place.sub }
  return true
end

--- Feed a looted set of item names into memory (§6.1). Only covered
--- materials record; anything else in the loot window is not ours.
--- Returns how many NEW spots were stored, and — as a second value —
--- a per-material breakdown ({ { name = ..., count = ... }, ... },
--- in first-seen order) for the recorded-find feedback (§6.5): the
--- bare count cannot say WHAT was found. Existing callers that take
--- only the first value are unaffected.
function FG.RecordLoot(itemNames, place)
  local added = 0
  local detail = {}
  if type(itemNames) ~= "table" then return 0, detail end
  local seen = {}
  for _, name in ipairs(itemNames) do
    if type(name) == "string" and not seen[name] then
      seen[name] = true
      if FG.RecordFind(name, place) then
        added = added + 1
        detail[#detail + 1] = { name = name, count = 1 }
      end
    end
  end
  return added, detail
end

--- Recorded-find feedback (§6.5, F3): the first time a material gains
--- new spots in a zone in this session, say so once in chat —
--- "Forager: recorded 2 new spots for Silk Cloth in Ashenvale."
--- The note is spent per material+zone for the session: later finds
--- of the same pair store silently, and a dedupe or a cap refusal
--- never reaches this function at all (RecordLoot's breakdown only
--- lists spots actually stored). The spent-notes table lives on the
--- module, in memory only — no SavedVariables key, and the store
--- stays presence-only (R5): no counters, no timestamps.
function FG.AnnounceFinds(detail, place)
  if type(detail) ~= "table" or #detail == 0 then return end
  if type(place) ~= "table" or type(place.zone) ~= "string" or place.zone == "" then
    return
  end
  if type(FG._findNotes) ~= "table" then FG._findNotes = {} end
  for _, entry in ipairs(detail) do
    local byZone = FG._findNotes[entry.name]
    if type(byZone) ~= "table" then
      byZone = {}
      FG._findNotes[entry.name] = byZone
    end
    if not byZone[place.zone] then
      byZone[place.zone] = true
      if type(pkg.Print) == "function" then
        pkg.Print(("Forager: recorded %d new spot%s for %s in %s."):format(
          entry.count, entry.count == 1 and "" or "s", entry.name, place.zone))
      end
    end
  end
end

--- The player's finds for one material: { [zone] = spots } or nil.
function FG.FindsFor(itemName)
  local store = FG.Store()
  local byZone = store.finds[itemName]
  if type(byZone) ~= "table" then return nil end
  return byZone
end

--- Does the module have anything to say about this material — a floor
--- (zones or areas) or any recorded find? The profession-window button
--- shows only for covered materials (§7.4): a dead button is how
--- addons lose trust.
function FG.Covered(itemName)
  local mat = D and D.ByName[itemName]
  if not mat then return false end
  if (mat.zones and #mat.zones > 0) or (mat.areas and #mat.areas > 0) then
    return true
  end
  -- An empty finds table is not coverage (audit round 2, B20): the store
  -- can carry a material key with no spots under it, and a dead button is
  -- exactly what this function exists to prevent.
  local byZone = FG.FindsFor(itemName)
  if type(byZone) ~= "table" then return false end
  for _, spots in pairs(byZone) do
    if type(spots) == "table" and #spots > 0 then return true end
  end
  return false
end

-- ── The answer (§7.2): floor and memory as one document ────────────────
--- { mat, zones, found = { [zone] = spots }, gap, cross }
--- `gap` is the honest-gap case (§2.2): the material is ours to list
--- but no sourced floor exists for it yet.
function FG.Answer(itemName, profs)
  local mat = D and D.ByName[itemName]
  if not mat then return nil end
  profs = profs or FG.Professions()
  local found = FG.FindsFor(itemName) or {}
  return {
    mat = mat,
    zones = mat.zones or {},
    found = found,
    gap = not (mat.zones and #mat.zones > 0),
    cross = FG.CrossList(mat, profs),
  }
end

-- ── The pin (§7.3): drops only, one pin, own spot outranks area ────────
--- The floor's farming pin for a material in a zone: the first floor
--- area for the zone that carries SOURCED coordinates (Data.lua's pin
--- rule). Drops only — herbs and ore have no areas and never pin (R6).
--- Returns { x, y, label } or nil. A material can name more than one
--- area in a zone (a labelled camp beside a pinned one), so the scan
--- does not stop at an unpinned entry.
function FG.FloorPin(itemName, zone)
  local mat = D and D.ByName[itemName]
  if not mat then return nil end
  if mat.kind ~= "cloth" and mat.kind ~= "leather" then return nil end
  if type(mat.areas) ~= "table" then return nil end
  for _, area in ipairs(mat.areas) do
    if area.zone == zone and type(area.x) == "number" and type(area.y) == "number" then
      return { x = area.x, y = area.y, label = area.label }
    end
  end
  return nil
end

--- Returns a pin { x, y, label, own } or nil plus a reason:
---   "notdroppable" — herbs and ore never get a pin (R6);
---   "unmarked"     — a farming area is known for this zone but none
---                    carries sourced coordinates, and the player has
---                    no own spot;
---   "none"         — nothing to mark in this zone.
function FG.PinFor(itemName, zone, px, py)
  local mat = D and D.ByName[itemName]
  if not mat then return nil, "none" end
  if mat.kind ~= "cloth" and mat.kind ~= "leather" then
    return nil, "notdroppable"
  end
  local byZone = FG.FindsFor(itemName)
  local spots = byZone and byZone[zone]
  if type(spots) == "table" and #spots > 0 then
    local best, bestD = nil, nil
    local havePos = type(px) == "number" and type(py) == "number"
    for _, spot in ipairs(spots) do
      -- M4: a stored spot with non-numeric coordinates is skipped, never
      -- measured. With no player position, the FIRST valid spot answers —
      -- what FG.NearestFind does — instead of the one nearest (0, 0).
      if type(spot) == "table" and type(spot.x) == "number"
        and type(spot.y) == "number" then
        if not havePos then
          best = spot
          break
        end
        local d = dist2(px, py, spot.x, spot.y)
        if bestD == nil or d < bestD then best, bestD = spot, d end
      end
    end
    if best then
      return { x = best.x, y = best.y, label = best.sub or zone, own = true }
    end
  end
  local floor = FG.FloorPin(itemName, zone)
  if floor then
    return { x = floor.x, y = floor.y, label = floor.label, own = false }
  end
  if type(mat.areas) == "table" then
    for _, area in ipairs(mat.areas) do
      if area.zone == zone then return nil, "unmarked" end
    end
  end
  return nil, "none"
end

--- The live pin state. Choosing another material clears it (§7.3);
--- it never persists across sessions (it lives here, not in the DB).
function FG.SetPin(itemName, zone, pin)
  FG._pin = { name = itemName, zone = zone, pin = pin }
  return FG._pin
end

function FG.Pin()
  return FG._pin
end

function FG.ClearPin()
  FG._pin = nil
end

-- ── Zone maps: the answer panel's clickable zones ──────────────────────
--- The uiMapID for a zone name, from the sourced table in Data.lua
--- ([WMAP]: Wowpedia's UiMapID listing, cross-checked against
--- AzerDex's Forever atlas). Nil for any zone the sources do not name —
--- the tab then renders the row as plain text: no sourced ID, no
--- click, never an invented one.
function FG.MapIDFor(zone)
  if type(zone) ~= "string" then return nil end
  local map = D and D.ZoneMapIDs
  if type(map) ~= "table" then return nil end
  return map[zone]
end

--- The player's recorded spot for this material in this zone, nearest
--- to (px, py) — the waypoint a zone click drops. Spots without
--- coordinates cannot anchor a waypoint and are skipped; with no
--- player position to measure from, the first recorded spot answers.
function FG.NearestFind(itemName, zone, px, py)
  local byZone = FG.FindsFor(itemName)
  local spots = byZone and byZone[zone]
  if type(spots) ~= "table" then return nil end
  local best, bestD = nil, nil
  for _, spot in ipairs(spots) do
    if type(spot) == "table" and type(spot.x) == "number" and type(spot.y) == "number" then
      if type(px) ~= "number" or type(py) ~= "number" then return spot end
      local d = dist2(px, py, spot.x, spot.y)
      if bestD == nil or d < bestD then best, bestD = spot, d end
    end
  end
  return best
end

--- Open the world map at a zone, and — when (x, y) names a recorded
--- spot — drop the user waypoint there too. Every client surface is
--- probed and the attempt is fail-quiet, like the pin (§7.3): a client
--- without the map API or the waypoint API simply does less, never
--- errors. Returns true when the map was asked to open at the zone.
---
--- The open itself prefers C_Map.OpenWorldMap — Forever's documented
--- route, which goes through the client's own panel handling. Showing
--- the WorldMapFrame directly stays as the fallback for a client
--- without that API (or one where the call refuses).
function FG.OpenZoneMap(zone, x, y)
  -- M5: never show the world map from inside combat.
  if inCombat() then return false end
  local mapID = FG.MapIDFor(zone)
  if not mapID then return false end
  local opened = false
  local cmapOpen = rawget(_G, "C_Map")
  if type(cmapOpen) == "table" and type(cmapOpen.OpenWorldMap) == "function" then
    opened = pcall(cmapOpen.OpenWorldMap, mapID)
  end
  if not opened then
    local wmf = rawget(_G, "WorldMapFrame")
    if type(wmf) ~= "table" then return false end
    if type(wmf.Show) == "function" then pcall(wmf.Show, wmf) end
    if type(wmf.SetMapID) == "function" then pcall(wmf.SetMapID, wmf, mapID) end
  end
  if type(x) == "number" and type(y) == "number" then
    local cmap = rawget(_G, "C_Map")
    local uiPoint = rawget(_G, "UiMapPoint")
    if type(cmap) == "table" and type(cmap.SetUserWaypoint) == "function"
      and type(uiPoint) == "table"
      and type(uiPoint.CreateFromCoordinates) == "function" then
      local okP, point = pcall(uiPoint.CreateFromCoordinates, mapID, x, y)
      if okP and point then pcall(cmap.SetUserWaypoint, point) end
    end
  end
  return true
end

--- The lookup's selected material. The profession-window buttons set
--- it through OpenLookup; the tab reads it on every render. The world-map
--- overlay follows the same selection (MapOverlay.lua), so a change here
--- redraws it at once.
function FG.SelectMaterial(itemName)
  if FG._selected ~= itemName then FG.ClearPin() end
  FG._selected = itemName
  if type(FG.MapOverlay) == "table" and type(FG.MapOverlay.Refresh) == "function" then
    pcall(FG.MapOverlay.Refresh)
  end
  return FG._selected
end

function FG.SelectedMaterial()
  return FG._selected
end

--- R4's one click: land the lookup on a material and open the window.
function FG.OpenLookup(itemName)
  FG.SelectMaterial(itemName)
  local W = pkg.Window
  if type(W) == "table" and type(W.Open) == "function" then
    pcall(W.Open, "forager")
  end
  return true
end

-- ── Skinning: bands, requirement, tooltip (§3, §8) ─────────────────────
--- The band answer for a beast level: the primary tier (highest `min`
--- in range), the secondary tier it overlaps, and the primary's hide
--- when this level is in the hide's range. Nil outside the table —
--- the tooltip never guesses a leather (§8).
function FG.LeatherForLevel(level)
  if type(level) ~= "number" then return nil end
  local primary, secondary = nil, nil
  for _, band in ipairs(D and D.LeatherBands or {}) do
    if level >= band.min and level <= band.max then
      if not primary or band.min > primary.min then
        secondary = primary
        primary = band
      elseif not secondary or band.min > secondary.min then
        secondary = band
      end
    end
  end
  if not primary then return nil end
  local hide = nil
  if primary.hide and level >= (primary.hideMin or primary.min)
    and level <= (primary.hideMax or primary.max) then
    hide = primary.hide
  end
  return primary.leather, secondary and secondary.leather or nil, hide
end

--- The published requirement formula (see VERIFIED_FORMULA above):
--- level 1–10 → 1; 11–20 → (level − 10) × 10; 21+ → level × 5.
function FG.SkinningRequired(level)
  if type(level) ~= "number" then return nil end
  if level <= 10 then return 1 end
  if level <= 20 then return (level - 10) * 10 end
  return level * 5
end

--- Families that are beasts but NOT skinnable on this fork (Jeremy, in
--- game Dec 6, 2026): the floor's bands derive from Classic, where
--- spiders skin; Forever flags the Spider family unskinnable, so the
--- line on a spider corpse — "Skins: Medium Leather · sometimes Light
--- Leather · sometimes Medium Hide" on a level 20 Forest Moss Creeper —
--- is a lie the floor has no business telling. SPIDERS ONLY: no other
--- family joins this set without in-game evidence on this fork (the
--- owner's scope ruling on the card). Keys are the family names as the
--- client reports them, the same basis as the "Beast" comparison below.
FG.UNSKINNABLE_FAMILIES = { Spider = true }

--- The tooltip line (§8), or nil for silence. Silence is the feature:
--- non-skinners, non-beasts and out-of-table beasts get nothing.
--- With the formula unverified (the shipped state), the line is the
--- leather answer with NO skill verdict (case 4). Once verified, a
--- beast above the character's skill names itself too high (case 2);
--- the can-skin line is the same leather answer (case 1).
function FG.TooltipLine(level, creatureType, profs, family)
  if creatureType ~= "Beast" then return nil end
  if type(family) == "string" and FG.UNSKINNABLE_FAMILIES[family] then return nil end
  -- A non-table profs is no profs at all: degrade to the cached read,
  -- never index the stray value (defence in depth behind the hook
  -- sites' truncation — a numeric profs crashed this line in game).
  if type(profs) ~= "table" then profs = FG.Professions() end
  local skill = profs["Skinning"]
  if skill == nil then return nil end
  local leather, secondary, hide = FG.LeatherForLevel(level)
  if not leather then return nil end
  if FG.VERIFIED_FORMULA then
    local required = FG.SkinningRequired(level)
    if required and skill < required then
      return "Skins: " .. leather .. " · too high for your skinning yet"
    end
  end
  local parts = { "Skins: " .. leather }
  if secondary then parts[#parts + 1] = "sometimes " .. secondary end
  if hide then parts[#parts + 1] = "sometimes " .. hide end
  return table.concat(parts, " · ")
end

-- ── Where the player is standing (§6.1) ────────────────────────────────
--- { zone, sub, x, y } from the client's own surfaces, each piece
--- guarded: a missing surface degrades the record, never errors.
function FG.CurrentPlace()
  local place = {}
  if type(GetRealZoneText) == "function" then
    local ok, zone = pcall(GetRealZoneText)
    -- M5: a secret zone is not a zone.
    if ok then place.zone = safeStr(zone) end
  end
  if type(GetSubZoneText) == "function" then
    local ok, sub = pcall(GetSubZoneText)
    if ok then place.sub = safeStr(sub) end
  end
  local cmap = rawget(_G, "C_Map")
  if type(cmap) == "table" and type(cmap.GetBestMapForUnit) == "function"
    and type(cmap.GetPlayerMapPosition) == "function" then
    local ok, mapID = pcall(cmap.GetBestMapForUnit, "player")
    -- M5: screen the map id before any truthy test or hand-off.
    if ok and not safeIsSecret(mapID) and mapID then
      local okPos, pos = pcall(cmap.GetPlayerMapPosition, mapID, "player")
      if okPos and type(pos) == "table" and type(pos.GetXY) == "function" then
        local okXY, x, y = pcall(pos.GetXY, pos)
        -- Only a PAIR of real numbers is a position; a secret or half-read
        -- coordinate leaves the place coord-less rather than at (0, y).
        local sx, sy = okXY and safeNum(x) or nil, okXY and safeNum(y) or nil
        if sx ~= nil and sy ~= nil then
          place.x, place.y = sx, sy
        end
      end
    end
  end
  return place
end

-- ── Profession-window buttons (R4, §7.4) ───────────────────────────────
-- A small "?" badge on the corner of each covered reagent's icon in
-- the player's own crafting window, opening the lookup on that
-- material. Only covered materials get a badge (§7.4): a dead button
-- is how addons lose trust.
--
-- Forever has no Blizzard_TradeSkillUI — the Classic surface this
-- feature was first written against (TradeSkillFrame_SetSelection
-- and friends) does not exist on this client, so the original
-- integration probed for it, found nothing, and silently never
-- appeared (pack audit G1, Dec 3, 2026). The port targets the surface
-- Forever actually has: Blizzard_Professions, a load-on-demand addon
-- whose schematic form builds one pooled slot per reagent on every
-- recipe display. Design: bruce/2026-12-03-forager-professions-port-
-- design.md — frame chain, slot pooling and the Init hook point are
-- read from the Forever branch of the client source, not assumed.
--
-- Placement (D1, Jeremy's call, refined by his Dec 3 screenshot):
-- reagents are full-width rows, icon at the left; the icon's
-- TOP-RIGHT corner already carries another addon's badge, so the
-- Forager badge sits at the icon's BOTTOM-RIGHT, inside the slot.
--
-- The integration stays FAIL-QUIET, as the design requires: every
-- surface is probed and guarded, and a client that differs simply
-- gets no badges — never an error, never a dead button.

--- An item's name, or nil when the client has not cached it yet.
--- C_Item.GetItemInfo answers nil for an uncached item; that is a
--- deferral, not a conclusion (the refresh re-runs when it lands).
local function itemName(itemID)
  local ci = rawget(_G, "C_Item")
  if type(ci) == "table" and type(ci.GetItemInfo) == "function" then
    local ok, name = pcall(ci.GetItemInfo, itemID)
    if ok and type(name) == "string" and name ~= "" then return name end
  end
  if type(GetItemInfo) == "function" then
    local ok, name = pcall(GetItemInfo, itemID)
    if ok and type(name) == "string" and name ~= "" then return name end
  end
  return nil
end

--- The badge for a pooled reagent slot, created lazily and parented
--- to the slot itself. The pool recycles slots wholesale — releasing
--- a slot takes its children with it — so a badge parented to its
--- slot rides the recycling for free, and the next refresh simply
--- re-evaluates it. Returns nil when the client refuses the frame;
--- the caller treats that as "no badge", silently.
local function slotBadge(slot)
  local btn = slot._fgButton
  if type(btn) == "table" then return btn end
  if type(CreateFrame) ~= "function" then return nil end
  local ok, b = pcall(CreateFrame, "Button", nil, slot)
  if not ok or type(b) ~= "table" then return nil end
  btn = b
  slot._fgButton = btn
  if type(btn.CreateFontString) == "function" then
    local okFs, fs = pcall(btn.CreateFontString, btn, nil, "OVERLAY", "GameFontNormalSmall")
    if okFs and type(fs) == "table" then
      btn.label = fs
      pcall(fs.SetPoint, fs, "CENTER", btn, "CENTER", 0, 0)
      pcall(fs.SetText, fs, "?")
    end
  end
  if type(btn.SetSize) == "function" then pcall(btn.SetSize, btn, 16, 16) end
  -- Draw above the slot's own item button, whose corner it shares.
  if type(slot.Button) == "table" and type(btn.SetFrameLevel) == "function"
    and type(slot.Button.GetFrameLevel) == "function" then
    local okLvl, lvl = pcall(slot.Button.GetFrameLevel, slot.Button)
    if okLvl and type(lvl) == "number" then
      pcall(btn.SetFrameLevel, btn, lvl + 5)
    end
  end
  if type(btn.SetScript) == "function" then
    pcall(btn.SetScript, btn, "OnClick", function()
      if type(btn._material) == "string" then FG.OpenLookup(btn._material) end
    end)
  end
  if type(btn.Hide) == "function" then pcall(btn.Hide, btn) end
  return btn
end

--- Resolve a slot's badge material: the first of its reagent entries
--- whose item resolves to a name the module covers (D2 — a slot can
--- list several items; the first covered one wins). Returns the name,
--- or nil plus the itemIDs whose names are not cached yet, so the
--- caller can defer rather than conclude "not covered".
local function slotMaterial(slot)
  if type(slot.GetReagentSlotSchematic) ~= "function" then return nil end
  local okS, schematic = pcall(slot.GetReagentSlotSchematic, slot)
  if not okS or type(schematic) ~= "table" then return nil end
  -- Basic reagents only: the optional/finishing/modifying slots are
  -- a different question (they are chosen, not farmed as listed).
  if type(Enum) ~= "table" or type(Enum.CraftingReagentType) ~= "table"
    or schematic.reagentType ~= Enum.CraftingReagentType.Basic then
    return nil
  end
  if type(schematic.reagents) ~= "table" then return nil end
  local pending = nil
  for _, entry in ipairs(schematic.reagents) do
    local itemID = type(entry) == "table" and entry.itemID or nil
    if type(itemID) == "number" then
      local name = itemName(itemID)
      if name then
        if FG.Covered(name) then return name end
      else
        pending = pending or {}
        pending[#pending + 1] = itemID
      end
    end
  end
  return nil, pending
end

--- Re-run the form's refresh once an uncached item's data lands —
--- the deferral pattern the client's own slot code uses. One
--- outstanding deferral per item; the refresh itself is idempotent.
local function deferRefresh(form, itemID)
  FG._fgDeferred = FG._fgDeferred or {}
  if FG._fgDeferred[itemID] then return end
  local item = rawget(_G, "Item")
  if type(item) ~= "table" or type(item.CreateFromItemID) ~= "function" then return end
  local ok, obj = pcall(item.CreateFromItemID, item, itemID)
  if not ok or type(obj) ~= "table" or type(obj.ContinueOnItemLoad) ~= "function" then
    return
  end
  FG._fgDeferred[itemID] = true
  local okReg = pcall(obj.ContinueOnItemLoad, obj, function()
    FG._fgDeferred[itemID] = nil
    pcall(FG.RefreshReagentButtons, form)
  end)
  if not okReg then
    -- Registration itself failed (audit round 2, B19): clear the flag so
    -- the next refresh can retry the deferral instead of waiting forever
    -- on a callback that will never fire.
    FG._fgDeferred[itemID] = nil
  end
end

--- Re-evaluate the badges on a schematic form's live slots. Called
--- from the Init hook; safe to call any time (a form that is not what
--- it expects simply gets no badges).
function FG.RefreshReagentButtons(form)
  if type(form) ~= "table" then return false end
  -- The inspect-recipe window renders through the same form class;
  -- the badges belong to the player's own crafting only (D3).
  if form.isInspection then return false end
  if type(form.GetSlots) ~= "function" then return false end
  local ok, slots = pcall(form.GetSlots, form)
  if not ok or type(slots) ~= "table" then return false end
  for _, slot in ipairs(slots) do
    if type(slot) == "table" then
      local name, pending = slotMaterial(slot)
      local btn = nil
      if name and type(slot.Button) == "table" then btn = slotBadge(slot) end
      if type(btn) == "table" then
        btn._material = name
        if type(btn.SetPoint) == "function" then
          pcall(btn.ClearAllPoints, btn)
          pcall(btn.SetPoint, btn, "BOTTOMRIGHT", slot.Button, "BOTTOMRIGHT", 2, -2)
        end
        if type(btn.Show) == "function" then pcall(btn.Show, btn) end
      elseif type(slot._fgButton) == "table" then
        slot._fgButton._material = nil
        if type(slot._fgButton.Hide) == "function" then
          pcall(slot._fgButton.Hide, slot._fgButton)
        end
      end
      if pending then
        for _, itemID in ipairs(pending) do deferRefresh(form, itemID) end
      end
    end
  end
  return true
end

--- Attach to the Professions surface, if it is present. Every probe
--- is fail-quiet; any miss returns false and leaves the feature off.
local function tryAttachProfessions()
  if FG._buttonsAttached then return true end
  if type(hooksecurefunc) ~= "function" then return false end
  local frame = rawget(_G, "ProfessionsFrame")
  local mixin = rawget(_G, "ProfessionsRecipeSchematicFormMixin")
  if type(frame) ~= "table" or type(mixin) ~= "table"
    or type(mixin.Init) ~= "function" then
    return false
  end
  local page = frame.CraftingPage
  if type(page) ~= "table" or type(page.SchematicForm) ~= "table" then
    return false
  end
  -- Slots are built inside Init, so by the time the hook runs every
  -- live slot already carries its schematic: one hook point suffices,
  -- and it fires for every recipe the player opens from then on.
  local ok = pcall(hooksecurefunc, mixin, "Init", function(form)
    pcall(FG.RefreshReagentButtons, form)
  end)
  if not ok then return false end
  FG._buttonsAttached = true
  -- A recipe may already be on screen (the window was open before
  -- Forager enabled): evaluate it now rather than waiting for the
  -- player's next click.
  pcall(FG.RefreshReagentButtons, page.SchematicForm)
  return true
end

--- Hook the profession window's schematic form. Blizzard_Professions
--- is load-on-demand — it does not exist until the player first opens
--- a profession — so when it is not loaded yet, register once for its
--- arrival instead of probing for it on a timer.
function FG.AttachReagentButtons()
  if FG._buttonsAttached then return true end
  if tryAttachProfessions() then return true end
  local eu = rawget(_G, "EventUtil")
  if type(eu) == "table" and type(eu.ContinueOnAddOnLoaded) == "function"
    and not FG._buttonsWatching then
    local ok = pcall(eu.ContinueOnAddOnLoaded, "Blizzard_Professions", function()
      pcall(tryAttachProfessions)
    end)
    if ok then FG._buttonsWatching = true end
  end
  return FG._buttonsAttached == true
end

-- ── Runtime: events and the tooltip hook ───────────────────────────────
-- Everything in this section is created by Enable (the module toggle),
-- never at file load: a pack with Forager off pays nothing for it.
local function readLootNames()
  local names = {}
  if type(GetNumLootItems) ~= "function" or type(GetLootSlotInfo) ~= "function" then
    return names
  end
  local ok, nRaw = pcall(GetNumLootItems)
  local n = ok and safeNum(nRaw) or nil
  if n == nil then return names end
  -- Keyed by REAL slot number, gaps left where a slot's read fails
  -- or returns no name (a coin slot): LOOT_SLOT_CLEARED marks real
  -- slot numbers, so a compacted array would pair every later slot
  -- with the wrong name — taking slot 3 could record slot 4's item.
  for i = 1, n do
    local okSlot, _, name = pcall(GetLootSlotInfo, i)
    local nm = okSlot and safeStr(name) or nil
    if nm ~= nil then names[i] = nm end
  end
  return names
end

--- The tooltip line for a hovered unit token, or nil — shared by both
--- hook sites so the guards live in exactly one place. Two failure
--- shapes must both end in silence, never an error on hover:
---   * A world-cursor tooltip can hand the addon a SECRET unit token
---     on this client, and feeding a secret value to UnitCreatureType
---     or UnitLevel from addon code is a hard error ("Secret values
---     are only allowed during untainted execution", Jeremy's Dec 2
---     world-hover error). Frame hovers give clean tokens, which is
---     why beast hovers worked all evening and only the world hover
---     errored. Where the client exposes a secret-value check, a
---     secret token is silence up front; regardless, the reads run
---     under pcall and any failure is silence too.
---   * UnitCreatureType returns (name, id) on this client; the name is
---     bound to a local before TooltipLine is called — a call in last
---     argument position expands BOTH, and the numeric id landed in
---     TooltipLine's `profs` and crashed the Skinning read (Jeremy's
---     first Dec 2 error).
local function unitTooltipLine(unit)
  if not unit then return nil end
  local isSecret = rawget(_G, "issecretvalue")
  if type(isSecret) == "function" then
    local okSecret, secret = pcall(isSecret, unit)
    if okSecret and secret then return nil end
  end
  -- A player is never a skinning answer, whatever shape they are in:
  -- a shapeshifted druid's creature type reads "Beast", so the Beast
  -- check alone handed Jeremy's party member the line in Wailing
  -- Caverns (Dec 5). The exclusion lives here, at the shared seam, so
  -- both hook sites inherit it. A failed read falls through to the
  -- guarded reads below, which fail silent on their own.
  local unitIsPlayer = rawget(_G, "UnitIsPlayer")
  if type(unitIsPlayer) == "function" then
    local okPlayer, isPlayer = pcall(unitIsPlayer, unit)
    -- M5: a secret answer is not a "yes", and it is not a safe compare either.
    if okPlayer and not safeIsSecret(isPlayer) and isPlayer then return nil end
  end
  -- The creature family, read the UnitIsPlayer way: an absent API or a
  -- failed read leaves family nil and the guarded reads below decide —
  -- a bad token fails them too, so the fall-through is silence either
  -- way. A spider read cleanly is excluded inside TooltipLine.
  local family = nil
  local creatureFamilyFn = rawget(_G, "UnitCreatureFamily")
  if type(creatureFamilyFn) == "function" then
    local okFam, fam = pcall(creatureFamilyFn, unit)
    if okFam then family = safeStr(fam) end
  end
  local ok, line = pcall(function()
    local creatureType = UnitCreatureType(unit)
    return FG.TooltipLine(UnitLevel(unit), creatureType, nil, family)
  end)
  if ok then return line end
  return nil
end

local function installTooltipHook()
  if FG._tooltipHooked then return true end
  local processor = rawget(_G, "TooltipDataProcessor")
  if type(processor) == "table" and type(processor.AddTooltipPostCall) == "function"
    and type(Enum) == "table" and type(Enum.TooltipDataType) == "table"
    and Enum.TooltipDataType.Unit ~= nil then
    local ok = pcall(processor.AddTooltipPostCall, Enum.TooltipDataType.Unit,
      function(tooltip)
        if type(tooltip) ~= "table" or type(tooltip.AddLine) ~= "function" then return end
        -- A tooltip-shaped table without GetUnit, or a GetUnit that
        -- raises, is silence (outside audit MP-2): the guard above
        -- cannot see either, and an error here lands on every hover.
        if type(tooltip.GetUnit) ~= "function" then return end
        local okUnit, _, unit = pcall(tooltip.GetUnit, tooltip)
        if not okUnit then return end
        local line = unitTooltipLine(unit)
        if line then pcall(tooltip.AddLine, tooltip, line) end
      end)
    if ok then
      FG._tooltipHooked = true
      return true
    end
  end
  local tip = rawget(_G, "GameTooltip")
  if type(tip) == "table" and type(tip.HookScript) == "function" then
    local ok = pcall(tip.HookScript, tip, "OnTooltipSetUnit", function(self)
      -- L9: the fallback path called GetUnit unguarded. A tooltip-shaped
      -- self without it (or one that raises) must not error on hover.
      if type(self) ~= "table" or type(self.GetUnit) ~= "function" then return end
      local okU, _, unit = pcall(self.GetUnit, self)
      if not okU then return end
      -- Same shared guard as the processor hook above: a secret token
      -- or a failed read is silence, never an error on hover.
      local line = unitTooltipLine(unit)
      if line then pcall(self.AddLine, self, line) end
    end)
    if ok then
      FG._tooltipHooked = true
      return true
    end
  end
  return false
end

--- The module's single initialisation point (called by the registry's
--- Enable). Creates the event frame, installs the hooks, reads the
--- character's professions. Returns false only when the client refuses
--- the frame outright.
function FG.EnableRuntime()
  if FG._runtime then return true end
  FG.RefreshProfessions()
  installTooltipHook()
  FG.AttachReagentButtons()
  if type(CreateFrame) ~= "function" then return false end
  local ok, frame = pcall(CreateFrame, "Frame")
  if not ok or type(frame) ~= "table" then return false end
  FG._frame = frame
  -- Loot is read while the loot window is open (LOOT_OPENED) and the
  -- find is recorded as it closes (LOOT_CLOSED, §6.1): the snapshot is
  -- what makes "loot events only" enforceable — bag changes through
  -- trade, mail or vendors never pass through here.
  --
  -- Only loot that was actually TAKEN records (round-2 audit B1: the
  -- snapshot alone recorded everything the window ever showed, so
  -- closing it untouched still stored a spot, announced it, and spent
  -- one of the zone's MAX_SPOTS). LOOT_SLOT_CLEARED is the taken
  -- signal — one event per slot the player loots — and the place is
  -- sampled at OPEN, where the loot was, not wherever the player has
  -- walked to by the time the window closes. LOOT_SLOT_CLEARED is
  -- this recorder's one new client surface, marked needs-in-game-check
  -- in the round-2 PR: the event is the client's standard per-slot
  -- signal, but this fork's exact behaviour (fires per looted slot,
  -- never for untouched slots at close) wants one live confirmation.
  frame:SetScript("OnEvent", function(_, event, slot)
    if event == "LOOT_OPENED" then
      FG._lootSnapshot = {
        names = readLootNames(),
        place = FG.CurrentPlace(),
        cleared = {},
      }
    elseif event == "LOOT_SLOT_CLEARED" then
      local snapshot = FG._lootSnapshot
      local slotN = safeNum(slot)
      if type(snapshot) == "table" and slotN ~= nil then
        snapshot.cleared[slotN] = true
      end
    elseif event == "LOOT_CLOSED" then
      local snapshot = FG._lootSnapshot
      FG._lootSnapshot = nil
      if type(snapshot) == "table" then
        local taken = {}
        for clearedSlot in pairs(snapshot.cleared) do
          local name = snapshot.names[clearedSlot]
          if type(name) == "string" then taken[#taken + 1] = name end
        end
        if #taken > 0 then
          local _, detail = FG.RecordLoot(taken, snapshot.place)
          FG.AnnounceFinds(detail, snapshot.place)
        end
      end
    elseif event == "SKILL_LINES_CHANGED"
      or event == "PLAYER_LOGIN"
      or event == "PLAYER_ENTERING_WORLD" then
      FG.RefreshProfessions()
    end
  end)
  if type(frame.RegisterEvent) == "function" then
    pcall(frame.RegisterEvent, frame, "LOOT_OPENED")
    pcall(frame.RegisterEvent, frame, "LOOT_SLOT_CLEARED")
    pcall(frame.RegisterEvent, frame, "LOOT_CLOSED")
    pcall(frame.RegisterEvent, frame, "SKILL_LINES_CHANGED")
    pcall(frame.RegisterEvent, frame, "PLAYER_LOGIN")
    pcall(frame.RegisterEvent, frame, "PLAYER_ENTERING_WORLD")
  end
  -- The world-map overlay (Modules/Forager/MapOverlay.lua) is part of the
  -- module's runtime: its map hooks and event frame exist only while
  -- Forager is on, like everything else in this function.
  if type(FG.MapOverlay) == "table" and type(FG.MapOverlay.Enable) == "function" then
    pcall(FG.MapOverlay.Enable)
  end
  FG._runtime = true
  return true
end
