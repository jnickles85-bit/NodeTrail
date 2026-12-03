-- forager_tooltip_secret_spec.lua — the SECRET unit token a
-- world-cursor hover hands the addon (Jeremy's second live error,
-- Dec 2, 2026, 22:21: "bad argument #1 to 'UnitCreatureType' ...
-- Secret values are only allowed during untainted execution for this
-- argument", raised through Blizzard's TooltipDataHandler from
-- GameTooltip:SetWorldCursor).
--
-- The client as measured: hovering a unit through a frame (target,
-- mouseover) gives the hook a clean token, and beast hovers worked
-- all evening. A WORLD-cursor hover instead hands addons a secret
-- value for the unit token, and feeding a secret value to
-- UnitCreatureType / UnitLevel from addon code is a hard error. The
-- hook's law is silence over error: a token it may not read is a
-- hover it does not speak on.
--
-- This spec models that client:
--   * the token SECRET (a sentinel string) makes both unit reads
--     raise the live error, verbatim;
--   * the token "mouseover" is clean: a level-13 Beast;
--   * professions come from the modern API, as in the hook spec;
--   * BOTH installed hook shapes are driven — the
--     TooltipDataProcessor post-call, and (in a second, fresh module
--     load with the processor absent) the GameTooltip
--     OnTooltipSetUnit fallback.
--
-- Fails on unmodified main: the secret hover's error propagates out
-- of both hook shapes, exactly as it did in game.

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
local SECRET = "world-cursor-secret-token"
local SECRET_ERR = "bad argument #1 to 'UnitCreatureType' (Usage: "
  .. "local name, id = UnitCreatureType(unit). Secret values are only "
  .. "allowed during untainted execution for this argument.)"

UnitCreatureType = function(unit)
  if unit == SECRET then error(SECRET_ERR, 2) end
  return "Beast", 7
end
UnitLevel = function(unit)
  if unit == SECRET then error(SECRET_ERR, 2) end
  return 13
end

-- A skinner, read through the modern profession API (slot 3).
GetProfessions = function() return 3 end
GetProfessionInfo = function(slot)
  if slot == 3 then return "Skinning", 0, 100, 300, 0, 0, 393, 0 end
  return nil
end

CreateFrame = function()
  local f = { events = {}, scripts = {} }
  function f:RegisterEvent(e) self.events[e] = true end
  function f:SetScript(n, fn) self.scripts[n] = fn end
  return f
end

local function loadModule()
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
  return pkg.Forager
end

local function fakeTooltip(unit)
  return {
    lines = {},
    GetUnit = function(self) return "Some Beast", unit end,
    AddLine = function(self, text) self.lines[#self.lines + 1] = text end,
  }
end

-- ── Shape 1: the TooltipDataProcessor post-call ────────────────────────
local hookFn
TooltipDataProcessor = {
  AddTooltipPostCall = function(typeId, fn) hookFn = fn end,
}
Enum = { TooltipDataType = { Unit = 5 } }

ForagerDB = nil
local FG = loadModule()
check(type(FG) == "table", "pkg.Forager exists (processor shape)")
check(FG.EnableRuntime() == true, "the runtime starts (processor shape)")
check(type(hookFn) == "function", "the processor hook was installed")

-- Secret token, NO secret-value check on the client: the pcall around
-- the reads alone must contain the error. (On unmodified main this is
-- the live crash: the raise propagates out of the hook.)
issecretvalue = nil
local tipSecret = fakeTooltip(SECRET)
local okS, errS = pcall(hookFn, tipSecret)
check(okS, "a secret-token hover must not error out of the hook (got "
  .. tostring(errS) .. ")")
check(#tipSecret.lines == 0, "a secret-token hover adds no line")

-- Secret token, WITH the client's secret-value check present: the
-- fast path must also end in silence.
issecretvalue = function(v) return v == SECRET end
local tipSecret2 = fakeTooltip(SECRET)
local okS2, errS2 = pcall(hookFn, tipSecret2)
check(okS2, "a secret-token hover (check present) must not error (got "
  .. tostring(errS2) .. ")")
check(#tipSecret2.lines == 0, "a secret-token hover (check present) adds no line")
issecretvalue = nil

-- Clean token through the same hook: the guard must not eat the good
-- path — the skinner still gets the beast's line.
local tipClean = fakeTooltip("mouseover")
local okC, errC = pcall(hookFn, tipClean)
check(okC, "a clean hover must not error (got " .. tostring(errC) .. ")")
check(tipClean.lines[1] == "Skins: Light Leather · sometimes Light Hide",
  "the skinner still sees the leather line (got "
    .. tostring(tipClean.lines[1]) .. ")")
check(#tipClean.lines == 1, "exactly one line is added on a clean hover")

-- ── Shape 2: the GameTooltip fallback (processor absent) ───────────────
local fallbackFn
TooltipDataProcessor = nil
GameTooltip = {
  HookScript = function(self, scriptName, fn)
    if scriptName == "OnTooltipSetUnit" then fallbackFn = fn end
  end,
}

local FG2 = loadModule()
check(type(FG2) == "table", "pkg.Forager exists (fallback shape)")
check(FG2.EnableRuntime() == true, "the runtime starts (fallback shape)")
check(type(fallbackFn) == "function", "the fallback hook was installed")

local tipSecretB = fakeTooltip(SECRET)
local okSB, errSB = pcall(fallbackFn, tipSecretB)
check(okSB, "a secret-token hover must not error out of the fallback hook (got "
  .. tostring(errSB) .. ")")
check(#tipSecretB.lines == 0, "a secret-token hover adds no line (fallback)")

local tipCleanB = fakeTooltip("mouseover")
local okCB, errCB = pcall(fallbackFn, tipCleanB)
check(okCB, "a clean hover must not error (fallback) (got "
  .. tostring(errCB) .. ")")
check(tipCleanB.lines[1] == "Skins: Light Leather · sometimes Light Hide",
  "the skinner still sees the leather line (fallback) (got "
    .. tostring(tipCleanB.lines[1]) .. ")")

if failed == 0 then
  print("forager_tooltip_secret_spec: ok")
else
  print(("forager_tooltip_secret_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
