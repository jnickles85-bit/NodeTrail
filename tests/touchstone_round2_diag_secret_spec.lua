-- touchstone_round2_diag_secret_spec.lua — Jia round-2 audit VB-2.
--
-- DIAGNOSTICS MUST NEVER tostring A SECRET.
--
-- Probe.lua's describe() is the house shape: the issecretvalue check comes
-- FIRST and is the only operation performed on a secret, because reading or
-- comparing a secret raises and `tostring(secret)` is itself a read.
-- Diagnostics.lua's oneLine() and formatResult() predated that discipline:
-- oneLine opened with tostring(value), and formatResult funnelled every
-- scalar (and every error object) through it. A probed API returning a
-- secret number therefore raised inside the diagnostics report — the tool
-- whose whole job is to describe a broken client — and a table-shaped
-- secret was reported as a healthy "ok(<table>)".
--
-- The secret here is modelled the way the client behaves: a value whose
-- __tostring RAISES, with issecretvalue naming it.
--   D1 a probed API returning the secret reports SECRET, and the report
--      completes. FAILS pre-fix (raised / misreported).
--   D2 the CLIENT line (whose fields all pass through oneLine) survives a
--      secret build field and names it SECRET. FAILS pre-fix (raised).
--   D3 an ordinary value still formats exactly as before ("ok(12.5)").
--
-- Run from the repo root:  lua5.1 tests/touchstone_round2_diag_secret_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."

local failed, checks = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

-- The secret: tostring on it raises, like the client's secret values.
local SECRET = setmetatable({}, {
  __tostring = function() error("attempt to read a secret value") end,
})
issecretvalue = function(v) return v == SECRET end

-- Probed APIs: one returns the secret, one returns an ordinary number.
GetCritChance = function() return SECRET end
GetDodgeChance = function() return 12.5 end
-- The CLIENT line's first field is the secret.
GetBuildInfo = function() return SECRET, "build", "date", 16001 end

local chunk, err = loadfile(root .. "/MightiePack/Modules/Touchstone/Diagnostics.lua")
check(chunk ~= nil, "loadfile Diagnostics.lua: " .. tostring(err))
if not chunk then os.exit(1) end
local okLoad, loadErr = pcall(chunk, "MightiePack", {})
check(okLoad, "load Diagnostics.lua: " .. tostring(loadErr))

local SF = _G.StatForge
check(type(SF) == "table" and type(SF.ProbeReportLines) == "function",
  "the diagnostics module loads")
if type(SF) ~= "table" or type(SF.ProbeReportLines) ~= "function" then
  io.stderr:write("cannot continue without the diagnostics module\n")
  os.exit(1)
end

-- D1: the probe report completes and names the secret as one.
local okReport, lines = pcall(SF.ProbeReportLines)
check(okReport, "D1 the probe report completes over a secret return: " .. tostring(lines))
if okReport then
  local critLine, dodgeLine
  for _, line in ipairs(lines) do
    if line:find("GetCritChance", 1, true) then critLine = line end
    if line:find("GetDodgeChance", 1, true) then dodgeLine = line end
  end
  check(critLine ~= nil and critLine:find("SECRET", 1, true) ~= nil,
    "D1 the secret return is reported as SECRET (got: " .. tostring(critLine) .. ")")
  check(critLine ~= nil and critLine:find("ok(<table>)", 1, true) == nil,
    "D1 the secret is not misreported as a healthy table")
  -- D3: the ordinary value's formatting is untouched.
  check(dodgeLine ~= nil and dodgeLine:find("ok(12.5)", 1, true) ~= nil,
    "D3 an ordinary number still formats as ok(12.5) (got: " .. tostring(dodgeLine) .. ")")
end

-- D2: the CLIENT line survives a secret field.
local okClient, clientLine = pcall(SF.ClientReportLine)
check(okClient, "D2 the CLIENT line completes over a secret field: " .. tostring(clientLine))
if okClient then
  check(tostring(clientLine):find("SECRET", 1, true) ~= nil,
    "D2 the secret field is named SECRET in the CLIENT line (got: " .. tostring(clientLine) .. ")")
end

if failed > 0 then
  io.stderr:write(tostring(failed) .. " of " .. tostring(checks) .. " check(s) failed\n")
  os.exit(1)
end
print("touchstone_round2_diag_secret_spec: ok (" .. tostring(checks) .. " checks)")
