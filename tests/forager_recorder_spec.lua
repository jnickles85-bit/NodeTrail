-- forager_recorder_spec.lua — design §6 / R5: the recorder.
--
-- Memory is fed by LOOT EVENTS ONLY, through the module's real event
-- frame:
--
--   * looting a covered material records exactly one presence spot,
--     attributed to where the player is standing;
--   * loot that is not a covered material records nothing;
--   * skinning is a loot like any other (leather records the same way);
--   * nothing else in the module — no bag surface exists — can create a
--     find: trade, mail and vendor changes never pass through the loot
--     events, so they can never record. This spec proves the negative by
--     exercising the module's other surfaces and watching the store.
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

-- ── A small client: skills (none), loot, place ─────────────────────────
GetNumSkillLines = function() return 0 end
GetSkillLineInfo = function() return nil end

local loot = {}
GetNumLootItems = function() return #loot end
GetLootSlotInfo = function(i)
  if loot[i] then return "texture", loot[i], 1 end
  return nil
end

local place = { zone = "Westfall", sub = "Moonbrook", x = 0.42, y = 0.61 }
GetRealZoneText = function() return place.zone end
GetSubZoneText = function() return place.sub end
C_Map = {
  GetBestMapForUnit = function() return 1436 end,
  GetPlayerMapPosition = function()
    return { GetXY = function() return place.x, place.y end }
  end,
}

local eventFrame
CreateFrame = function()
  local f = { events = {}, scripts = {} }
  function f:RegisterEvent(e) self.events[e] = true end
  function f:SetScript(n, fn) self.scripts[n] = fn end
  eventFrame = f
  return f
end

local pkg = {}
local printed = {}
pkg.Print = function(msg) printed[#printed + 1] = tostring(msg) end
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

ForagerDB = nil
check(FG.EnableRuntime() == true, "the runtime starts")
check(type(eventFrame) == "table", "the runtime created its event frame")
check(eventFrame.events.LOOT_OPENED and eventFrame.events.LOOT_CLOSED
  and eventFrame.events.SKILL_LINES_CHANGED,
  "the frame registers LOOT_OPENED, LOOT_CLOSED and SKILL_LINES_CHANGED")

local function fire(event, arg1) eventFrame.scripts.OnEvent(eventFrame, event, arg1) end
-- A loot, in this harness, means the player TAKES what the window
-- holds: since round-2 B1 the recorder records only taken items, so
-- taking is modelled the way the client reports it — one
-- LOOT_SLOT_CLEARED per slot, between the open and the close.
-- (forager_loot_taken_spec covers the untouched and partial takes.)
local function doLoot(items)
  loot = items
  fire("LOOT_OPENED")
  for i = 1, #items do fire("LOOT_SLOT_CLEARED", i) end
  fire("LOOT_CLOSED")
end
local function findCount()
  local n = 0
  local store = FG.Store()
  for _, byZone in pairs(store.finds) do
    for _, spots in pairs(byZone) do n = n + #spots end
  end
  return n
end

-- ── One loot, one record, where the player stood ───────────────────────
doLoot({ "Peacebloom", "Cracked Leather Belt" })
local finds = FG.FindsFor("Peacebloom")
check(type(finds) == "table" and type(finds["Westfall"]) == "table"
  and #finds["Westfall"] == 1,
  "looting Peacebloom records exactly one spot in the zone it happened")
if finds and finds["Westfall"] and finds["Westfall"][1] then
  local spot = finds["Westfall"][1]
  check(spot.x == 0.42 and spot.y == 0.61, "the spot is where the player stood")
  check(spot.sub == "Moonbrook", "the subzone is recorded for the plain-language line")
end
check(FG.FindsFor("Cracked Leather Belt") == nil,
  "loot that is not a covered material records nothing")
check(findCount() == 1, "the store holds exactly one record (got " .. findCount() .. ")")

-- ── The negative: no other surface creates a find ──────────────────────
FG.RefreshProfessions()
FG.TooltipLine(20, "Beast", { Skinning = 100 })
FG.Answer("Peacebloom", {})
check(findCount() == 1,
  "professions, tooltips and lookups create no finds — loot events only")

-- ── Skinning records like any drop ─────────────────────────────────────
place.zone, place.sub = "The Barrens", "The Crossroads"
doLoot({ "Medium Leather", "Medium Leather" })
local leather = FG.FindsFor("Medium Leather")
check(type(leather) == "table" and type(leather["The Barrens"]) == "table"
  and #leather["The Barrens"] == 1,
  "skinning loot records the leather once (a doubled slot is one find)")

-- ── A second zone for the same material ────────────────────────────────
doLoot({ "Peacebloom" })
local pb = FG.FindsFor("Peacebloom")
check(type(pb) == "table" and pb["Westfall"] ~= nil and pb["The Barrens"] ~= nil,
  "the same material in a second zone gains its own record")

-- ── An empty loot window records nothing ───────────────────────────────
local before = findCount()
doLoot({})
check(findCount() == before, "closing an empty loot window records nothing")

-- ── F3: recorded-find feedback (§6.5) ──────────────────────────────────
-- The loots above were the first of their material+zone this session,
-- so each spoke exactly once, in order. The belt never spoke.
check(#printed == 3,
  "three first-finds spoke, nothing else (got " .. #printed .. ")")
check(printed[1] == "Forager: recorded 1 new spot for Peacebloom in Westfall.",
  "the first line names the material, the count and the zone (got: "
  .. tostring(printed[1]) .. ")")
check(printed[2] == "Forager: recorded 1 new spot for Medium Leather in The Barrens.",
  "skinning speaks the same way (got: " .. tostring(printed[2]) .. ")")
check(printed[3] == "Forager: recorded 1 new spot for Peacebloom in The Barrens.",
  "a new zone for a known material is a new line (got: "
  .. tostring(printed[3]) .. ")")

-- A genuinely new spot in a spent material+zone: stored, but silent.
place.zone, place.sub = "Westfall", "Moonbrook"
place.x, place.y = 0.90, 0.15
doLoot({ "Peacebloom" })
check(#FG.FindsFor("Peacebloom")["Westfall"] == 2,
  "a far-apart find in the same zone stores a second spot")
check(#printed == 3,
  "the session note is spent: no second line for Peacebloom in Westfall")

-- The same spot again: dedupe stores nothing and prints nothing.
doLoot({ "Peacebloom" })
check(#FG.FindsFor("Peacebloom")["Westfall"] == 2, "the same spot dedupes")
check(#printed == 3, "dedupe prints nothing")

-- Non-covered loot prints nothing.
doLoot({ "Cracked Leather Belt" })
check(#printed == 3, "loot that is not a covered material prints nothing")

-- A cap refusal prints nothing even when the session note is unspent:
-- pre-fill a zone through the store API (a previous session's memory),
-- then loot there for the first time this session.
place.zone, place.sub = "Elwynn Forest", "Goldshire"
local filled = 0
for i = 1, FG.MAX_SPOTS do
  place.x, place.y = 0.05 * i, 0.50
  if FG.RecordFind("Silk Cloth", FG.CurrentPlace()) then
    filled = filled + 1
  end
end
check(filled == FG.MAX_SPOTS, "the pre-fill reached the per-zone cap")
place.x, place.y = 0.95, 0.90
doLoot({ "Silk Cloth" })
check(#printed == 3,
  "a cap refusal prints nothing — the full zone stays silent")

-- RecordLoot's contract: the count first, the breakdown second.
place.zone, place.sub = "Duskwood", "Darkshire"
place.x, place.y = 0.30, 0.30
local nLoot, detail = FG.RecordLoot({ "Silk Cloth" }, FG.CurrentPlace())
check(nLoot == 1, "RecordLoot still returns the new-spot count first")
check(type(detail) == "table" and type(detail[1]) == "table"
  and detail[1].name == "Silk Cloth" and detail[1].count == 1,
  "the extra return names what was stored, per material")

-- The store shape is unchanged: finds is the only SavedVariables key,
-- and a spot still carries x, y and sub — nothing else (R5).
for k in pairs(ForagerDB) do
  check(k == "finds", "no new SavedVariables key appeared: " .. tostring(k))
end
for _, byZone in pairs(ForagerDB.finds) do
  for _, spots in pairs(byZone) do
    for _, spot in ipairs(spots) do
      for k in pairs(spot) do
        check(k == "x" or k == "y" or k == "sub",
          "spot shape unchanged (saw key: " .. tostring(k) .. ")")
      end
    end
  end
end

if failed == 0 then
  print("forager_recorder_spec: ok")
else
  print(("forager_recorder_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
