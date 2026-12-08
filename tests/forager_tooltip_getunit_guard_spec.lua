-- forager_tooltip_getunit_guard_spec.lua — outside audit MP-2
-- (Dec 2026).
--
-- The TooltipDataProcessor callback read the hovered unit with a
-- bare tooltip:GetUnit(). The guard above it checks AddLine's
-- shape, not GetUnit's: a tooltip-shaped table without GetUnit —
-- or a GetUnit that raises on this fork — would error inside the
-- callback, on every hover. The callback now refuses a tooltip
-- whose GetUnit is not a function and calls it through pcall,
-- returning silently on failure.
--
-- Modelled on forager_tooltip_hook_spec's client (UnitCreatureType
-- returns (name, id); professions via the modern API). The control
-- leg proves the guarded path still delivers the line; the stub
-- legs prove the silences.
--
-- Fails on the unguarded code: the no-GetUnit stub errors inside
-- the callback ("attempt to call method 'GetUnit' (a nil value)").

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
UnitCreatureType = function(unit) return "Beast", 7 end
UnitLevel = function(unit) return 13 end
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

local function lines(tip) return tip.lines or {} end
local function addLine(self, text) self.lines[#self.lines + 1] = text end

-- ── Control: a working tooltip still gets its line ─────────────────────
local good = {
  lines = {},
  GetUnit = function(self) return "Some Beast", "pet1" end,
  AddLine = addLine,
}
local okGood, errGood = pcall(hookFn, good)
check(okGood, "a working tooltip must not error (got " .. tostring(errGood) .. ")")
check(lines(good)[1] == "Skins: Light Leather · sometimes Light Hide",
  "the guarded path still delivers the line (got " .. tostring(lines(good)[1]) .. ")")

-- ── A stub tooltip with NO GetUnit: silence, never an error ────────────
local noGetUnit = { lines = {}, AddLine = addLine }
local okStub, errStub = pcall(hookFn, noGetUnit)
check(okStub, "a tooltip without GetUnit must not error (got " .. tostring(errStub) .. ")")
check(#lines(noGetUnit) == 0, "and gets no line")

-- ── A GetUnit that raises: the pcall swallows it, silence ──────────────
local raising = {
  lines = {},
  GetUnit = function(self) error("GetUnit exploded") end,
  AddLine = addLine,
}
local okRaise, errRaise = pcall(hookFn, raising)
check(okRaise, "a raising GetUnit must not escape the callback (got "
  .. tostring(errRaise) .. ")")
check(#lines(raising) == 0, "and gets no line")

-- ── Not a tooltip at all: the shape guard still returns first ──────────
local okShape, errShape = pcall(hookFn, "not a tooltip")
check(okShape, "a non-table argument must not error (got " .. tostring(errShape) .. ")")

if failed == 0 then
  print("forager_tooltip_getunit_guard_spec: ok")
else
  print(("forager_tooltip_getunit_guard_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
