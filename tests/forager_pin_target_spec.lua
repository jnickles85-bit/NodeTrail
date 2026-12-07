-- forager_pin_target_spec.lua — round-2 audit B2: "Show on map" must
-- honour the player's own finds OUTSIDE the floor zones.
--
-- The defect: TAB.PinTarget walked only ans.zones — the floor's zone
-- list — in both of its loops. A find of your own in a zone the floor
-- does not list (Elwynn Forest Linen Cloth, say) never got a look-in,
-- so the button pinned the floor's Loch Modan camp instead of your
-- spot, even though FG.PinFor's own rule is "own spot outranks area".
--
-- What this pins (in one shared store, in order):
--   * no finds at all -> the floor camp answers (Loch Modan, not own);
--   * a find only in Elwynn -> Elwynn answers, with the player's spot;
--   * a find in a floor zone as well -> the floor-order own find
--     still answers first (the existing priority among own finds).
--
-- Fails on unmodified main: the Elwynn leg gets Loch Modan.

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."

local failed = 0
local function check(cond, msg)
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

GetNumSkillLines = function() return 0 end
GetSkillLineInfo = function() return nil end

local pkg = { Window = {} }
local function loadFile(path)
  local chunk, err = loadfile(root .. "/MightiePack/" .. path)
  check(chunk ~= nil, "loadfile " .. path .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. path .. ": " .. tostring(e))
end

loadFile("Modules/Forager/Data.lua")
loadFile("Modules/Forager/Core.lua")
loadFile("Window/ForagerTab.lua")
local FG = pkg.Forager
local TAB = pkg.Window.ForagerTab
check(type(FG) == "table", "pkg.Forager exists")
check(type(TAB) == "table" and type(TAB.PinTarget) == "function",
  "the tab publishes PinTarget")

ForagerDB = nil

-- ── No finds: the floor camp answers, as before ───────────────────────
local zone, pin = TAB.PinTarget("Linen Cloth", 0.5, 0.5)
check(zone == "Loch Modan" and type(pin) == "table" and pin.own == false,
  "with no finds of your own, the floor camp answers (got zone "
  .. tostring(zone) .. ", own " .. tostring(pin and pin.own) .. ")")

-- ── A find only in Elwynn (not a floor zone): your spot answers ───────
check(FG.RecordFind("Linen Cloth",
  { zone = "Elwynn Forest", sub = "Goldshire", x = 0.44, y = 0.65 }) == true,
  "the Elwynn find records")
zone, pin = TAB.PinTarget("Linen Cloth", 0.5, 0.5)
check(zone == "Elwynn Forest",
  "your own off-floor find outranks the floor camp (got zone " .. tostring(zone) .. ")")
check(type(pin) == "table" and pin.own == true
  and pin.x == 0.44 and pin.y == 0.65,
  "the pin is your Elwynn spot, marked own")

-- ── A floor-zone find as well: floor order among own finds holds ──────
check(FG.RecordFind("Linen Cloth",
  { zone = "Westfall", sub = "Moonbrook", x = 0.42, y = 0.61 }) == true,
  "the Westfall find records")
zone, pin = TAB.PinTarget("Linen Cloth", 0.5, 0.5)
check(zone == "Westfall" and type(pin) == "table" and pin.own == true,
  "among your own finds the floor-order zone still answers first (got zone "
  .. tostring(zone) .. ")")

if failed == 0 then
  print("forager_pin_target_spec: ok")
else
  print(("forager_pin_target_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
