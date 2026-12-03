-- forager_pin_spec.lua — design §7.3 / R6: the pin rule.
--
--   * map marks are for farmed drops only: herbs and ore never pin;
--   * the player's own recorded spot outranks the floor's generic area;
--   * the pin is the NEAREST own spot to where the player stands;
--   * a floor area whose camp carries SOURCED coordinates pins (the
--     Dec 2 sourcing pass — see Data.lua's pin rule); a known area
--     without sourced coordinates is honestly "unmarked" (coordinates
--     are never transcribed from a guess);
--   * choosing another material clears the live pin.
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
check(type(FG) == "table", "pkg.Forager exists")

ForagerDB = nil

-- ── Drops only ─────────────────────────────────────────────────────────
local pin, why = FG.PinFor("Peacebloom", "Westfall", 0.5, 0.5)
check(pin == nil and why == "notdroppable", "an herb never gets a pin")
pin, why = FG.PinFor("Copper Ore", "Elwynn Forest", 0.5, 0.5)
check(pin == nil and why == "notdroppable", "an ore never gets a pin")

-- Even a recorded herb find does not create a pin (R6 is about the
-- material kind, not about having been somewhere).
FG.RecordFind("Peacebloom", { zone = "Westfall", x = 0.40, y = 0.60 })
pin, why = FG.PinFor("Peacebloom", "Westfall", 0.5, 0.5)
check(pin == nil and why == "notdroppable", "a found herb still gets no pin")

-- ── Sourced floor pins, and the honestly unmarked remainder ───────────
-- (The Dec 2 sourcing pass: these checks pin the shipped data's
-- coordinates to the sources Data.lua's header cites.)
pin, why = FG.PinFor("Linen Cloth", "Westfall", 0.5, 0.5)
check(type(pin) == "table" and pin.own == false and pin.x == 0.47 and pin.y == 0.19,
  "the Jangolode Mine camp carries its sourced coordinates: a floor pin, not the player's")
pin, why = FG.PinFor("Medium Leather", "Wetlands", 0.5, 0.5)
check(type(pin) == "table" and pin.own == false and pin.x == 0.687 and pin.y == 0.313,
  "the Raptor Ridge camp pins from its sourced coordinates too")
pin, why = FG.PinFor("Runecloth", "Blasted Lands", 0.5, 0.5)
check(pin == nil and why == "unmarked",
  "Dreadmaul Hold is named but no source states its coordinates: honestly unmarked")
pin, why = FG.PinFor("Linen Cloth", "Loch Modan", 0.5, 0.5)
check(type(pin) == "table" and pin.own == false and pin.x == 0.33 and pin.y == 0.79,
  "Stonesplinter Valley pins from its sourced coordinates")
pin, why = FG.PinFor("Light Leather", "Mulgore", 0.5, 0.5)
check(pin == nil and why == "none", "a zone with no area and no find has nothing to mark")

-- ── The player's own spot outranks the area, and the nearest wins ──────
FG.RecordFind("Linen Cloth", { zone = "Westfall", sub = "Moonbrook", x = 0.40, y = 0.60 })
FG.RecordFind("Linen Cloth", { zone = "Westfall", sub = "Sentinel Hill", x = 0.10, y = 0.10 })
pin, why = FG.PinFor("Linen Cloth", "Westfall", 0.39, 0.59)
check(type(pin) == "table" and pin.own == true and pin.x == 0.40 and pin.y == 0.60,
  "standing by Moonbrook, the pin is the player's own Moonbrook spot")
check(pin and pin.label == "Moonbrook", "the pin names the player's subzone")
pin = FG.PinFor("Linen Cloth", "Westfall", 0.11, 0.09)
check(type(pin) == "table" and pin.x == 0.10,
  "standing by Sentinel Hill, the nearest own spot wins instead")

-- ── The live pin clears when the material changes (§7.3) ───────────────
local live = FG.PinFor("Linen Cloth", "Westfall", 0.39, 0.59)
FG.SetPin("Linen Cloth", "Westfall", live)
check(type(FG.Pin()) == "table" and FG.Pin().name == "Linen Cloth", "the pin is set")
FG.SelectMaterial("Wool Cloth")
check(FG.Pin() == nil, "choosing another material clears the pin")
FG.SetPin("Wool Cloth", "Ashenvale", { x = 0.5, y = 0.5, own = true })
FG.SelectMaterial("Wool Cloth")
check(type(FG.Pin()) == "table", "re-selecting the same material keeps the pin")

if failed == 0 then
  print("forager_pin_spec: ok")
else
  print(("forager_pin_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
