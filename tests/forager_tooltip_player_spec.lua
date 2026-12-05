-- forager_tooltip_player_spec.lua — players never get the skinning
-- line (Jeremy's live catch, Wailing Caverns, Dec 5, 2026).
--
-- The hovered unit was his party member Jizabella Virreuta, a level
-- 18 Tauren druid. Shapeshifted, the client reports her creature
-- type as "Beast", and the tooltip path never excluded players — so
-- she got "Skins: Medium Leather · sometimes Light Leather ·
-- sometimes Medium Hide" like any beast in the cave.
--
-- The guard sits in unitTooltipLine, the one eligibility seam both
-- hook sites share, as a UnitIsPlayer check alongside the existing
-- secret-token guard. This spec drives the real TooltipDataProcessor
-- hook the runtime installs, with the client stubbed the way the
-- hook spec models it (UnitCreatureType returns name + id):
--   * a player unit whose creature type reads Beast gets NO line;
--   * the equivalent NPC beast still gets the line, byte for byte;
--   * a party member's pet (not a player) still gets the line — the
--     exclusion is players, not party units.
--
-- Fails on unmodified main: the player case receives the line.

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."

local failed = 0
local function check(cond, msg)
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

-- ── The client, as measured ────────────────────────────────────────────
-- Every unit in this spec reads as a Beast: that is the shapeshift
-- shape that caused the bug, and the NPC control wears it too.
UnitCreatureType = function(unit) return "Beast", 7 end
UnitLevel = function(unit) return 18 end
-- Only the party1 token is a player. The NPC and the pet are not.
UnitIsPlayer = function(unit) return unit == "party1" end

-- A skinner, read through the modern profession API (slot 3).
GetProfessions = function() return 3 end
GetProfessionInfo = function(slot)
  if slot == 3 then return "Skinning", 0, 100, 300, 0, 0, 393, 0 end
  return nil
end

local hookFn
TooltipDataProcessor = {
  AddTooltipPostCall = function(typeId, fn) hookFn = fn end,
}
Enum = { TooltipDataType = { Unit = 5 } }

CreateFrame = function()
  local f = { events = {}, scripts = {} }
  function f:RegisterEvent(e) self.events[e] = true end
  function f:SetScript(n, fn) self.scripts[n] = fn end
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
check(type(hookFn) == "function", "the unit tooltip hook was installed")

local EXPECTED = "Skins: Medium Leather · sometimes Light Leather · sometimes Medium Hide"

local function fakeTooltip(name, unit)
  return {
    lines = {},
    GetUnit = function(self) return name, unit end,
    AddLine = function(self, text) self.lines[#self.lines + 1] = text end,
  }
end

-- ── The live catch, replayed: a beast-form druid PLAYER ───────────────
local tipPlayer = fakeTooltip("Jizabella Virreuta", "party1")
local okPlayer, errPlayer = pcall(hookFn, tipPlayer)
check(okPlayer, "hovering a player must not error (got " .. tostring(errPlayer) .. ")")
check(#tipPlayer.lines == 0,
  "a player in beast form gets NO skinning line (got "
    .. tostring(tipPlayer.lines[1]) .. ")")

-- ── The control: the equivalent NPC beast still gets the line ─────────
local tipNpc = fakeTooltip("Deviate Ravager", "target")
local okNpc, errNpc = pcall(hookFn, tipNpc)
check(okNpc, "hovering an NPC beast must not error (got " .. tostring(errNpc) .. ")")
check(tipNpc.lines[1] == EXPECTED,
  "the NPC beast keeps the line exactly as shipped (got "
    .. tostring(tipNpc.lines[1]) .. ")")
check(#tipNpc.lines == 1, "exactly one line is added for the NPC")

-- ── Not over-broad: a party member's pet is not a player ──────────────
local tipPet = fakeTooltip("Cat", "partypet1")
local okPet, errPet = pcall(hookFn, tipPet)
check(okPet, "hovering a pet must not error (got " .. tostring(errPet) .. ")")
check(tipPet.lines[1] == EXPECTED,
  "a party pet still gets the line (got " .. tostring(tipPet.lines[1]) .. ")")

if failed == 0 then
  print("forager_tooltip_player_spec: ok")
else
  print(("forager_tooltip_player_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
