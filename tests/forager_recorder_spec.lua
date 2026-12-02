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

local function fire(event) eventFrame.scripts.OnEvent(eventFrame, event) end
local function doLoot(items)
  loot = items
  fire("LOOT_OPENED")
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

if failed == 0 then
  print("forager_recorder_spec: ok")
else
  print(("forager_recorder_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
