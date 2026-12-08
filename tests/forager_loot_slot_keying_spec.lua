-- forager_loot_slot_keying_spec.lua — follow-up to round-2 B1: the
-- loot snapshot must be keyed by REAL slot number.
--
-- The defect: readLootNames appended each readable name with
-- names[#names + 1], SKIPPING any slot whose GetLootSlotInfo call
-- failed or returned no name (a coin slot, a failed read). The
-- snapshot's indices therefore stopped matching the loot window's
-- slot numbers, while LOOT_SLOT_CLEARED marks real slot numbers —
-- so LOOT_CLOSED paired snapshot.cleared[i] with the wrong
-- snapshot.names[i]: every slot after a skipped one shifted by one,
-- and taking slot 3 could record slot 4's item (or, at the tail,
-- nothing at all).
--
-- The fix's shape, pinned here:
--   * names[i] = name for loot slot i, gaps left where a slot has
--     no readable name;
--   * LOOT_CLOSED walks the cleared slots with pairs and records
--     names[slot] when it is a string.
--
-- Fails on PR #221's first head (e9529c75): with slot 1 nameless,
-- clearing slot 3 records nothing (the compacted names end at
-- index 2), and clearing slot 2 records slot 3's item.

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."

local failed = 0
local function check(cond, msg)
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

-- ── A small client: loot slots (one nameless), a place ────────────────
GetNumSkillLines = function() return 0 end
GetSkillLineInfo = function() return nil end

-- slots[i] is a name string, or false for a slot that exists but has
-- no readable name (a coin slot / a failed GetLootSlotInfo read).
local slots = {}
GetNumLootItems = function() return #slots end
GetLootSlotInfo = function(i)
  local s = slots[i]
  if s == nil then return nil end
  if s == false then return "texture", nil, 0 end
  return "texture", s, 1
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

local function fire(event, arg1) eventFrame.scripts.OnEvent(eventFrame, event, arg1) end
local function findCount()
  local n = 0
  local store = FG.Store()
  for _, byZone in pairs(store.finds) do
    for _, spots in pairs(byZone) do n = n + #spots end
  end
  return n
end
local function spotsFor(name)
  local finds = FG.FindsFor(name)
  if type(finds) ~= "table" or type(finds["Westfall"]) ~= "table" then return 0 end
  return #finds["Westfall"]
end

-- ── Slot 1 nameless, slots 2 and 3 hold materials; take slot 3 only ──
slots = { false, "Peacebloom", "Linen Cloth" }
fire("LOOT_OPENED")
fire("LOOT_SLOT_CLEARED", 3)
fire("LOOT_CLOSED")
check(spotsFor("Linen Cloth") == 1,
  "the taken slot 3 material records exactly one spot (got "
  .. spotsFor("Linen Cloth") .. ")")
check(spotsFor("Peacebloom") == 0,
  "slot 2's material is not recorded when only slot 3 was taken")
check(findCount() == 1,
  "exactly one find records in total (got " .. findCount() .. ")")
check(#printed == 1
  and printed[1] == "Forager: recorded 1 new spot for Linen Cloth in Westfall.",
  "only slot 3's find is announced (got: " .. tostring(printed[1]) .. ")")

-- ── Same window shape; take slot 2 only: slot 2's item, not slot 3's ──
printed = {}
slots = { false, "Peacebloom", "Linen Cloth" }
fire("LOOT_OPENED")
fire("LOOT_SLOT_CLEARED", 2)
fire("LOOT_CLOSED")
check(spotsFor("Peacebloom") == 1,
  "the taken slot 2 material records exactly one spot (got "
  .. spotsFor("Peacebloom") .. ")")
check(spotsFor("Linen Cloth") == 1,
  "slot 3's material gains no second spot when only slot 2 was taken (got "
  .. spotsFor("Linen Cloth") .. ")")
check(findCount() == 2,
  "two finds in total after both windows (got " .. findCount() .. ")")
check(#printed == 1
  and printed[1] == "Forager: recorded 1 new spot for Peacebloom in Westfall.",
  "only slot 2's find is announced (got: " .. tostring(printed[1]) .. ")")

if failed == 0 then
  print("forager_loot_slot_keying_spec: ok")
else
  print(("forager_loot_slot_keying_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
