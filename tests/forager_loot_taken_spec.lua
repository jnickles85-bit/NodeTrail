-- forager_loot_taken_spec.lua — round-2 audit B1: the recorder must
-- record only loot that was actually TAKEN.
--
-- The defect: LOOT_OPENED snapshotted every slot name and LOOT_CLOSED
-- recorded the whole snapshot. Closing the window untouched still
-- recorded a spot, announced it in chat, burned one of the zone's
-- MAX_SPOTS slots, and — through the dedupe radius — could block a
-- real find nearby from ever recording.
--
-- The fix's shape, pinned here:
--   * the place is sampled at LOOT_OPENED (where the loot was, not
--     wherever the player has walked to by the time it closes);
--   * LOOT_SLOT_CLEARED marks the slots that were actually looted;
--   * LOOT_CLOSED records only the marked slots' names.
--
-- LOOT_SLOT_CLEARED is the one new client surface (marked
-- needs-in-game-check in the PR): this harness models it as the
-- client documents it — one event per looted slot, none for slots
-- left untouched when the window closes.
--
-- Fails on unmodified main: closing untouched records everything.

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."

local failed = 0
local function check(cond, msg)
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

-- ── A small client: loot slots, a place ───────────────────────────────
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
check(eventFrame.events.LOOT_SLOT_CLEARED == true,
  "the frame registers LOOT_SLOT_CLEARED (the taken signal)")

local function fire(event, arg1) eventFrame.scripts.OnEvent(eventFrame, event, arg1) end
local function findCount()
  local n = 0
  local store = FG.Store()
  for _, byZone in pairs(store.finds) do
    for _, spots in pairs(byZone) do n = n + #spots end
  end
  return n
end

-- ── Close untouched: nothing records, nothing announces ───────────────
loot = { "Peacebloom", "Linen Cloth" }
fire("LOOT_OPENED")
fire("LOOT_CLOSED")
check(findCount() == 0,
  "closing the loot window untouched records no spot (got " .. findCount() .. ")")
check(#printed == 0, "an untouched close announces nothing")

-- ── Take one of two: only the taken one records ───────────────────────
loot = { "Peacebloom", "Linen Cloth" }
fire("LOOT_OPENED")
fire("LOOT_SLOT_CLEARED", 2)
fire("LOOT_CLOSED")
check(FG.FindsFor("Peacebloom") == nil,
  "the item left in the window is not recorded")
local linen = FG.FindsFor("Linen Cloth")
check(type(linen) == "table" and type(linen["Westfall"]) == "table"
  and #linen["Westfall"] == 1,
  "the taken item records exactly one spot")
check(#printed == 1
  and printed[1] == "Forager: recorded 1 new spot for Linen Cloth in Westfall.",
  "only the taken find is announced (got: " .. tostring(printed[1]) .. ")")

-- ── The place is sampled at OPEN, not at close ────────────────────────
place.x, place.y = 0.10, 0.20
loot = { "Peacebloom" }
fire("LOOT_OPENED")
place.x, place.y = 0.90, 0.85 -- the player walks off before closing
fire("LOOT_SLOT_CLEARED", 1)
fire("LOOT_CLOSED")
local pb = FG.FindsFor("Peacebloom")
check(type(pb) == "table" and type(pb["Westfall"]) == "table" and #pb["Westfall"] == 1,
  "a taken Peacebloom records")
if pb and pb["Westfall"] and pb["Westfall"][1] then
  local spot = pb["Westfall"][1]
  check(spot.x == 0.10 and spot.y == 0.20,
    "the spot is where the loot OPENED, not where it closed (got "
    .. tostring(spot.x) .. ", " .. tostring(spot.y) .. ")")
end

-- ── Cleared marks do not leak into the next window ────────────────────
local before = findCount()
loot = { "Wool Cloth" }
fire("LOOT_OPENED")
fire("LOOT_CLOSED")
check(findCount() == before,
  "a later untouched window records nothing (no stale cleared marks)")

if failed == 0 then
  print("forager_loot_taken_spec: ok")
else
  print(("forager_loot_taken_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
