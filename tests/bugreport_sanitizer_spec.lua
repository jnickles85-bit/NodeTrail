-- bugreport_sanitizer_spec.lua
-- The path scrubber (pkg.Sanitize in ErrorHandler.lua) against the two
-- sanitizer findings of the v0.4.9-beta code audit:
--
--   S5-04 — paths whose folder names contain spaces leaked the rest of
--     the path (the user-profile folder carries the player's real name)
--     because every path rule stopped its match at the first space.
--   S5-03 — the AddOns rule worked per LINE, not per token: its greedy
--     prefix deleted the error text before a path (everything up to the
--     last AddOns path on the line, the first path's line number
--     included), and its replacement rewrote every "/" on the rest of
--     the line, turning "/mp" into "\mp".
--
-- Behaviour only: the real pkg.Sanitize is driven with spaced paths,
-- Windows / POSIX / mixed separators, message-before-path lines, the
-- debugstack "[string ...]" shape (the exact client format is
-- UNVERIFIED; the defect reproduced in both shapes), two paths on one
-- line, and a path followed by the slash commands the player typed.
-- The identity stubs below deliberately return names that appear in NO
-- test path, so what is proven is the structural scrub, not the
-- name/realm backstop at the end of Sanitize.
--
-- ErrorHandler.lua is loaded ALONE: no Theme, no other pack file. That
-- is its shipped contract (earliest TOC file, and BugReport.lua's
-- Theme-less harness shape).
--
-- On the base tree the S5-03 / S5-04 legs fail and the regression legs
-- (space-free paths, slash commands, the kept AddOns-relative path)
-- pass; on the fixed tree everything passes. The last section is the
-- Ara review round: the parenthesised-folder shapes (one of them a
-- regression the first build of this fix introduced against base),
-- the spaced-final-folder residual, and eq pins for line numbers.

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."

local failed = 0
local function check(cond, msg)
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. msg .. "\n")
  end
end

local function has(text, needle, label)
  check(type(text) == "string" and text:find(needle, 1, true) ~= nil,
    label .. " (missing '" .. needle .. "' in '" .. tostring(text) .. "')")
end
local function lacks(text, needle, label)
  check(type(text) == "string" and text:find(needle, 1, true) == nil,
    label .. " (should not contain '" .. needle .. "' in '" .. tostring(text) .. "')")
end
local function eq(text, want, label)
  check(text == want,
    label .. " (got '" .. tostring(text) .. "', want '" .. want .. "')")
end

-- Error-handler stubs: enough for ErrorHandler.lua's load-time install.
local currentHandler = function() return "prev" end
function geterrorhandler() return currentHandler end
function seterrorhandler(fn) currentHandler = fn return fn end

-- Identity: a character name and realm that appear in no path below
-- (and not inside the addon's own name either).
UnitName = function() return "Testchar" end
GetRealmName = function() return "Somerealm" end

local pkg = {}
do
  local chunk = assert(loadfile(root .. "/MightiePack/ErrorHandler.lua"),
    "loadfile ErrorHandler.lua")
  local ok, err = pcall(chunk, "MightiePack", pkg)
  check(ok, "ErrorHandler.lua loads alone (no Theme): " .. tostring(err))
end
check(type(pkg.Sanitize) == "function", "Sanitize exported")
check(pkg.Theme == nil, "harness really has no Theme loaded")

local S = pkg.Sanitize

-- ── S5-04: spaced folder names leak nothing past the path ──────────
do
  -- Hark's probes, verbatim shapes.
  eq(S([[C:\Users\Jeremy Nickles\Documents\WoW\WTF\Account\X\SavedVariables\MightiePack.lua]]),
    "<path>", "S5-04: spaced profile path is one token")
  eq(S([[/Users/Jeremy Nickles/Library/Logs/wow.log]]),
    "<path>", "S5-04: spaced /Users path is one token")
  eq(S([[Locals: path = "C:\Users\Jeremy Nickles\x.lua"]]),
    [[Locals: path = "<path>"]], "S5-04: quoted spaced path in a locals dump")

  -- Forward slashes and mixed separators scrub the same way.
  local fwd = S("boom C:/Users/Jeremy Nickles/Documents/file.lua:9")
  has(fwd, "<path>", "S5-04: forward-slash spaced path replaced")
  lacks(fwd, "Nickles", "S5-04: forward-slash surname gone")
  lacks(fwd, "Jeremy", "S5-04: forward-slash first name gone")
  eq(S([[C:\Users/Jeremy Nickles\Documents\file.lua]]),
    "<path>", "S5-04: mixed separators, spaced profile segment")

  -- Spaced folders outside the profile: install folders.
  eq(S([[D:\Program Files\World of Warcraft\WTF\file.lua]]),
    "<path>", "S5-04: spaced install folders are one token")
  eq(S([[/home/jeremy nickles/games/file.lua]]),
    "<path>", "S5-04: spaced POSIX profile segment")

  -- The profile segment as the FINAL segment is consumed whole:
  -- trimming it is exactly how the surname survived.
  local prof = S([[error in C:\Users\Jeremy Nickles]])
  has(prof, "<path>", "S5-04: trailing profile segment replaced")
  lacks(prof, "Nickles", "S5-04: trailing surname gone")
  lacks(prof, "Jeremy", "S5-04: trailing first name gone")

  -- A spaced FILE name at the end of a path: the name is scrubbed,
  -- the prose after it is not eaten.
  local prose = S([[C:\Users\sam\My File.lua and it broke]])
  has(prose, "<path>", "S5-04: spaced file name replaced")
  lacks(prose, "File.lua", "S5-04: spaced file name gone")
  has(prose, "and it broke", "S5-04: prose after the path survives")

  -- A spaced install prefix before Interface\AddOns: the prefix is
  -- stripped whole, surname included; the AddOns tail stays readable.
  local addons = S([[C:\Users\Jeremy Nickles\Games\World of Warcraft\Interface\AddOns\MightiePack\Core.lua:42: broke]])
  eq(addons, [[Interface\AddOns\MightiePack\Core.lua:42: broke]],
    "S5-04: spaced prefix before AddOns stripped, tail kept")
  lacks(addons, "Nickles", "S5-04: no surname in the AddOns prefix")

  -- End to end: a captured error carrying a spaced path.
  pkg.ObserveLuaError([[Interface\AddOns\MightiePack\Core.lua:1: failed loading C:\Users\Jeremy Nickles\x.lua]])
  local captured = pkg.GetCapturedLuaError()
  has(captured, "<path>", "S5-04: captured error scrubbed")
  lacks(captured, "Nickles", "S5-04: captured error has no surname")
end

-- ── S5-03: the AddOns rule works per token, not per line ───────────
do
  -- Message before the path: the message survives whole.
  local msg = [[bad argument #1 to 'SetPoint' (Usage: x) - called from Interface\AddOns\MightiePack\Window.lua:12]]
  eq(S(msg), msg, "S5-03: error text before a path is kept")

  -- The debugstack shape: both paths on the line are normalised and
  -- BOTH line numbers survive (the first path's number used to be
  -- eaten by the greedy prefix).
  eq(S([[[string "@Interface/AddOns/MightiePack/Window.lua"]:1460: in function <Interface/AddOns/MightiePack/Window.lua:1440>]]),
    [[[string "@Interface\AddOns\MightiePack\Window.lua"]:1460: in function <Interface\AddOns\MightiePack\Window.lua:1440>]],
    "S5-03: stack line keeps both paths and both line numbers")

  -- Two paths, prose between them: the prose survives.
  eq(S([[C:\Games\WoW\Interface\AddOns\MightiePack\Core.lua:11: first; then Interface\AddOns\Other\B.lua:22: second]]),
    [[Interface\AddOns\MightiePack\Core.lua:11: first; then Interface\AddOns\Other\B.lua:22: second]],
    "S5-03: two paths on one line, text between them kept")

  -- A path followed by the commands the player typed: the slashes of
  -- "/mp" and "/reload" are NOT rewritten to "\".
  local cmd = [[Interface\AddOns\MightiePack\Core.lua:12: bad value; run /mp status or /reload]]
  eq(S(cmd), cmd, "S5-03: commands after a path keep their slashes")

  -- Forward-slash spaced prefix, command after the path.
  local fwd = S([[boom C:/Games/World of Warcraft/Interface/AddOns/MightiePack/Core.lua:7: bad /reload]])
  has(fwd, [[Interface\AddOns\MightiePack\Core.lua:7: bad /reload]],
    "S5-03: forward-slash AddOns path normalised, command kept")
  lacks(fwd, "Warcraft", "S5-03: spaced prefix stripped")
  lacks(fwd, "C:/Games", "S5-03: drive prefix stripped")
end

-- ── Regression: what the old rules already pinned ──────────────────
do
  -- Slash commands are not paths (audit T-R15 / O12).
  eq(S("/mp"), "/mp", "command /mp survives")
  eq(S("/up talents"), "/up talents", "command /up talents survives")
  eq(S("/mp source"), "/mp source", "command /mp source survives")
  eq(S("type /mp status then reload"), "type /mp status then reload",
    "command inside a sentence survives")

  -- Space-free paths still scrub whole. The drive and POSIX legs are
  -- eq, not has/lacks: the line number must survive verbatim, and an
  -- eq is what kills the colonEndsSegment mutation (a build where a
  -- ":" never ends a segment eats ":3" into the token and still
  -- satisfies has("<path>")/lacks("C:\Users")).
  local unix = S("boom /home/foo/bar.lua:1")
  eq(unix, "boom <path>:1", "unix path replaced, line number kept")
  lacks(unix, "/home/foo", "unix path stripped")
  local drive = S([[boom C:\Users\sam\addon.lua:3]])
  eq(drive, [[boom <path>:3]], "drive path replaced, line number kept")
  lacks(drive, [[C:\Users]], "drive path stripped")
  local fdrive = S("boom C:/Users/sam/addon.lua:2")
  has(fdrive, "<path>", "forward-slash drive path replaced")
  lacks(fdrive, "C:/Users", "forward-slash drive path stripped")
  local unc = S([[boom \\server\share\file.lua:4]])
  has(unc, "<path>", "UNC path replaced")
  lacks(unc, [[\\server\share]], "UNC path stripped")

  -- The AddOns-relative path stays readable, prefix stripped.
  eq(S("/home/x/Interface/AddOns/MightiePack/Core.lua:42: broke"),
    [[Interface\AddOns\MightiePack\Core.lua:42: broke]],
    "AddOns-relative path kept after unix prefix")
  eq(S([[Interface\AddOns\MightiePack\Core.lua:42: broke]]),
    [[Interface\AddOns\MightiePack\Core.lua:42: broke]],
    "AddOns-relative path kept as-is")
end

-- ── Ara review round: parens, the final-segment residual, eq pins ──
do
  -- Parentheses are segment characters. "(x86)" used to stop the
  -- token at "Program Files ", and the AddOns pass then glued
  -- Interface\AddOns\ onto the surviving half — a true regression:
  -- base produced the clean AddOns-relative path for the stock
  -- Windows install path, the first build of this fix did not.
  eq(S([[C:\Program Files (x86)\World of Warcraft\_retail_\Interface\AddOns\MightiePack\Core.lua:12: boom]]),
    [[Interface\AddOns\MightiePack\Core.lua:12: boom]],
    "Ara: (x86) AddOns path keeps its clean relative form")
  eq(S([[see C:\Program Files (x86)\MightiePack\x.lua:3: boom]]),
    [[see <path>:3: boom]],
    "Ara: (x86) non-AddOns path is one token")
  local parenName = S([[C:\Users\John (Nickles)\x.lua:4: b]])
  eq(parenName, [[<path>:4: b]], "Ara: surname in parens is one segment")
  lacks(parenName, "Nickles", "Ara: parenthesised surname gone")

  -- A spaced final segment that is NOT after Users/home is a folder
  -- name (no dot anywhere in it), so it is consumed whole when the
  -- token runs to the end of the text — trimming it shed its tail
  -- words, surname included.
  eq(S([[\\fileserver\Team Share\John Nickles]]),
    "<path>", "Ara: spaced final folder on a UNC share consumed whole")
  eq(S([[C:\Users\John\OneDrive - Contoso Inc]]),
    "<path>", "Ara: spaced final folder consumed whole")

  -- The prose trim still rules when the final segment DOES carry a
  -- dotted word: that is a file name with prose after it, not a
  -- folder (the S5-04 prose leg above pins the same distinction).
  local prose = S([[C:\Users\sam\My File.lua and it broke]])
  has(prose, "and it broke", "Ara: dotted final segment still trims prose")

  -- A path wrapped in prose parentheses keeps its closing paren:
  -- the ")" is prose punctuation, not a name character, even though
  -- parentheses are segment characters inside a name ("(x86)").
  eq(S([[see (C:\a\b.lua) done]]), [[see (<path>) done]],
    "Ara: prose closing paren survives the trim")
end

-- ── M7: a SECRET identity degrades to nil instead of crashing ────────────
-- On 16001 a secret string reports type(v) == "string" and throws when it is
-- turned into text, so patternEscape(secret) raised inside Sanitize. Inside
-- ObserveLuaError that dropped the capture; inside BugReport it failed the
-- scrub OPEN on raw text. The proxy below is a table whose type reports
-- "string", which issecretvalue calls secret, and whose tostring RAISES — so
-- the screen is what makes this pass, not the value.
do
  local realType = rawget(_G, "type")
  local proxies = {}
  local function secretString(label)
    local v = setmetatable({}, {
      __tostring = function() error("secret string: " .. label) end,
    })
    proxies[v] = "string"
    return v
  end
  _G.issecretvalue = function(v) return proxies[v] ~= nil end
  _G.type = function(v)
    local k = proxies[v]
    if k ~= nil then return k end
    return realType(v)
  end

  local savedName, savedRealm = UnitName, GetRealmName
  local RAW = "C:\\Users\\Alice Smith\\foo.lua Player-1-ABCDEF Alice#1234"

  UnitName = function() return secretString("name") end
  GetRealmName = function() return "Somerealm" end
  local ok1, out1 = pcall(pkg.Sanitize, RAW)
  check(ok1, "M7-a. a secret UnitName does not make Sanitize throw: " .. tostring(out1))
  has(ok1 and out1 or "", "<path>", "M7-b. the Windows path is still scrubbed")
  has(ok1 and out1 or "", "<guid>", "M7-c. the GUID is still scrubbed")
  has(ok1 and out1 or "", "<battletag>", "M7-d. the BattleTag is still scrubbed")
  lacks(ok1 and out1 or "", "Alice Smith", "M7-d2. the raw user folder does not survive")

  UnitName = function() return "Testchar" end
  GetRealmName = function() return secretString("realm") end
  local ok2, out2 = pcall(pkg.Sanitize, RAW)
  check(ok2, "M7-e. a secret GetRealmName does not make Sanitize throw: " .. tostring(out2))
  has(ok2 and out2 or "", "<path>", "M7-f. the path is still scrubbed")
  has(ok2 and out2 or "", "<battletag>", "M7-g. the BattleTag is still scrubbed")

  UnitName = function() return secretString("both") end
  local ok3, out3 = pcall(pkg.Sanitize, RAW)
  check(ok3, "M7-h. a secret name and realm together do not throw: " .. tostring(out3))
  lacks(ok3 and out3 or "", "Alice Smith", "M7-i. and the raw folder still never survives")

  UnitName, GetRealmName = savedName, savedRealm
  _G.type = realType
  _G.issecretvalue = nil
end

if failed > 0 then
  io.stderr:write(failed .. " checks failed\n")
  os.exit(1)
end
print("bugreport_sanitizer_spec: ok")
