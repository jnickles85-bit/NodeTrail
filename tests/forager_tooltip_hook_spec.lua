-- forager_tooltip_hook_spec.lua — the tooltip HOOK path, driven the
-- way the live client drives it (Jeremy's crash, Dec 2, 2026).
--
-- The existing tooltip spec calls FG.TooltipLine with explicit
-- arguments. The live crash never passed through there: on this client
-- UnitCreatureType returns TWO values (localized name, numeric type
-- id), and both hook sites passed the call in LAST argument position —
-- so the id expanded into TooltipLine's `profs` parameter, survived
-- `profs = profs or ...` (a number is truthy) and exploded at the
-- Skinning read ("attempt to index local 'profs' (a number value)",
-- Core.lua:386, first seen hovering a party member's pet).
--
-- This spec models the client as measured (build 69913 surface):
--   * UnitCreatureType returns (name, id);
--   * professions come from GetProfessions / GetProfessionInfo — the
--     legacy skill-line API does not exist on this client at all;
--   * the line is delivered through the real TooltipDataProcessor hook
--     the runtime installs, not a direct call.
--
-- Fails on unmodified main: the hook call errors inside TooltipLine
-- (the live crash, reproduced), and the profession cache stays empty.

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
local creatureName, creatureId = "Beast", 7
UnitCreatureType = function(unit) return creatureName, creatureId end
local creatureFamily = "Wolf"
UnitCreatureFamily = function(unit) return creatureFamily end
UnitLevel = function(unit) return 13 end

-- A skinner, read through the modern profession API (slot 3).
GetProfessions = function() return 3 end
GetProfessionInfo = function(slot)
  if slot == 3 then return "Skinning", 0, 100, 300, 0, 0, 393, 0 end
  return nil
end
-- Deliberately NO GetNumSkillLines / GetSkillLineInfo: gone on this
-- client, which is why the module must not depend on them.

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
check(FG.Professions()["Skinning"] == 100,
  "the profession cache was fed by the modern API (got "
    .. tostring(FG.Professions()["Skinning"]) .. ")")

local function fakeTooltip()
  return {
    lines = {},
    GetUnit = function(self) return "Some Pet", "partypet1" end,
    AddLine = function(self, text) self.lines[#self.lines + 1] = text end,
  }
end

-- ── The live crash, replayed: hover a beast (a party member's pet) ────
local tip = fakeTooltip()
local okHover, errHover = pcall(hookFn, tip)
check(okHover, "hovering a beast must not error (got " .. tostring(errHover) .. ")")
check(tip.lines[1] == "Skins: Light Leather · sometimes Light Hide",
  "the skinner sees the leather line through the hook (got "
    .. tostring(tip.lines[1]) .. ")")
check(#tip.lines == 1, "exactly one line is added")

-- ── A non-beast through the same hook: silence, and no error ───────────
creatureName, creatureId = "Humanoid", 6
local tip2 = fakeTooltip()
local okHum, errHum = pcall(hookFn, tip2)
check(okHum, "hovering a humanoid must not error (got " .. tostring(errHum) .. ")")
check(#tip2.lines == 0, "a humanoid gets no line")
creatureName, creatureId = "Beast", 7

-- ── Defence in depth: the poisoned call shape, made directly ──────────
-- A caller handing TooltipLine a non-table third argument (exactly the
-- numeric id the expansion produced) must degrade to the cached
-- profession read, never error.
local okDirect, lineDirect = pcall(FG.TooltipLine, 13, "Beast", 7)
check(okDirect, "a numeric profs argument must not error (got "
  .. tostring(lineDirect) .. ")")
check(lineDirect == "Skins: Light Leather · sometimes Light Hide",
  "and the line still answers from the cached professions (got "
    .. tostring(lineDirect) .. ")")

-- ── A spider through the hook: silence (Jeremy, in game Dec 6) ───────
-- Spiders are beasts but not skinnable on this fork; the hook reads the
-- family and the line stays home. Any other family keeps the line.
creatureFamily = "Spider"
local tip3 = fakeTooltip()
local okSpi, errSpi = pcall(hookFn, tip3)
check(okSpi, "hovering a spider must not error (got " .. tostring(errSpi) .. ")")
check(#tip3.lines == 0, "a spider gets no skinning line through the hook")
creatureFamily = "Wolf"
local tip4 = fakeTooltip()
pcall(hookFn, tip4)
check(tip4.lines[1] == "Skins: Light Leather · sometimes Light Hide",
  "a skinnable family keeps the line through the hook")

if failed == 0 then
  print("forager_tooltip_hook_spec: ok")
else
  print(("forager_tooltip_hook_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
