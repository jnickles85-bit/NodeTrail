-- touchstone_first_words_spec.lua — B3+B12+B8(i) (Wonder audit Part B):
-- the first words a new user reads.
--
-- THE GAPS. (B3) The one-time ready line — the first thing a character
-- who has just enabled Touchstone ever sees — said "hover your bags"
-- and never mentioned /ts or the window. (B12) The first-open splash
-- told the player to hover "a chest, weapon or armour piece", but the
-- advisor judges every slot. (B8i) The no-role decline clause taught
-- "/upgrade role" while every other surface teaches "/up role".
--
-- WHAT THIS FILE PINS:
--   1. the ready line names /ts, fires once for a fresh character, and
--      stays silent for a veteran (the gating is untouched);
--   2. the splash's first step invites any piece of gear, and the old
--      three-slot list is gone;
--   3. the no-role clause teaches /up role, in the family's new words.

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

local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install({ width = 1920, height = 1080 })
tinsert, tremove, tsort = table.insert, table.remove, table.sort
format = string.format
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end

local pkg = {}
local function loadFile(path)
  if not path:match("%.lua$") then return end -- harness: skip non-.lua TOC entries (client loads .xml)
  local chunk, err = loadfile(root .. "/MightiePack/" .. path)
  check(chunk ~= nil, "loadfile " .. path .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. path .. ": " .. tostring(e))
end

MightiePackDB = { modules = { Touchstone = true }, seen = { firstRun = true }, bugCount = 0 }
StatForgeDB = { ui = { scale = 1 }, firstUse = true }

local toc = assert(io.open(root .. "/MightiePack/MightiePack.toc", "r"))
local tocText = toc:read("*a")
toc:close()
for line in tocText:gmatch("[^\r\n]+") do
  local t = line:gsub("^%s+", ""):gsub("%s+$", "")
  if t ~= "" and not t:match("^##") then loadFile(t) end
end
check(pcall(pkg.EnableModules), "the enabled modules start")

local W = pkg.Window
local SF = rawget(_G, "StatForge")
local CA = rawget(_G, "ChestAdvisor")
check(type(SF) == "table" and type(SF.MaybeAnnounceReady) == "function",
  "precondition: the module and its ready line exist")
check(type(CA) == "table" and type(CA._tooltipUI) == "table",
  "precondition: the advisor exists")
if not (type(SF) == "table" and type(CA) == "table") then
  io.stderr:write(failed .. " of " .. checks .. " check(s) failed\n")
  os.exit(1)
end

-- ── 1: the ready line ────────────────────────────────────────────────────
-- SF.Print writes through print() (the client's chat frame in game; the
-- harness's stdout here), so the spec captures print for these calls.
local printed = {}
local realPrint = print
print = function(...)
  local parts = {}
  for i = 1, select("#", ...) do parts[#parts + 1] = tostring(select(i, ...)) end
  printed[#printed + 1] = table.concat(parts, " ")
end
local function printedHas(needle)
  for _, m in ipairs(printed) do
    if m:find(needle, 1, true) then return true end
  end
  return false
end
ChestAdvisorDB = { role = {} } -- the first-run default, exactly
SF.MaybeAnnounceReady()
check(printedHas("ready — hover your bags, or type /ts for the window"),
  "1. the ready line names /ts; printed: " .. table.concat(printed, " | "))
printed = {}
SF.MaybeAnnounceReady()
check(not printedHas("ready —"), "1. and it fires once only")
ChestAdvisorDB = { role = {}, log = {} } -- a veteran: the log proves prior use
printed = {}
SF.MaybeAnnounceReady()
check(not printedHas("ready —"), "1. and a veteran stays quiet")
print = realPrint

-- ── 2: the splash ────────────────────────────────────────────────────────
local function allTexts(onlyVisible)
  local out, seen, stack = {}, {}, { W.Frame() }
  while #stack > 0 do
    local f = table.remove(stack)
    if type(f) == "table" and not seen[f] then
      seen[f] = true
      local drawn = (not onlyVisible) or C.Visible(f)
      if drawn and type(f.GetText) == "function" then
        local ok, t = pcall(f.GetText, f)
        if ok and type(t) == "string" and t ~= "" then out[#out + 1] = t end
      end
      for _, child in ipairs(f:GetChildren() or {}) do stack[#stack + 1] = child end
    end
  end
  return out
end
check(pcall(SF.ShowMain, "upgrades"), "the window opens (first use)")
local texts = allTexts(false)
local splash = nil
for _, t in ipairs(texts) do
  if t:find("Touchstone reads the gear", 1, true) then splash = t end
end
check(splash ~= nil, "2. the first-open splash is showing")
check(splash ~= nil and splash:find("Hover any piece of gear in your bags to see the call.", 1, true) ~= nil,
  "2. its first step invites any piece of gear (got " .. tostring(splash) .. ")")
check(splash ~= nil and splash:find("chest, weapon or armour", 1, true) == nil,
  "2. and the three-slot list is gone")

-- ── 3: the clause's spelling ─────────────────────────────────────────────
check(CA._tooltipUI.declineClause({ arbitration = { declined = true, cause = "no_role" } })
  == " (output not judged: no role chosen — /up role <melee|spell>)",
  "3. the no-role clause teaches /up role (got "
  .. tostring(CA._tooltipUI.declineClause({ arbitration = { declined = true, cause = "no_role" } })) .. ")")

-- ── 3b: the stored reasons agree (the sweep that followed B8(i)) ─────────
-- Two comparator reasons taught the same command with the long spelling.
-- The shipped bytes are the pin: no player string teaches "run /upgrade
-- role" any more, and the short form is what both reasons say.
do
  local f = assert(io.open(root .. "/MightiePack/Modules/Touchstone/ChestAdvisor/ChestAdvisor.lua", "r"))
  local text = f:read("*a")
  f:close()
  check(text:find("run /upgrade role", 1, true) == nil,
    "3b. no shipped reason teaches the long spelling")
  local _, count = text:gsub("run /up role <melee|spell>", "")
  check(count == 2, "3b. both reasons teach /up role (found " .. count .. ")")
end

io.stderr:write(checks .. " checks, " .. failed .. " failed\n")
os.exit(failed == 0 and 0 or 1)
