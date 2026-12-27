-- touchstone_log_chat_format_spec.lua — B9 (Wonder audit Part B): `/up log`
-- chat output is a debug dump.
--
-- THE GAP. The Log TAB renders a disagreement entry cleanly — stamp, slot
-- word, item name, the player verdict word, the reason. The same entry
-- printed by `/up log` in chat read:
--   1) <stamp>  Chest  Not an upgrade role=spell(talents) link=|Hitem...|h reason=...
-- role=(source) and a raw item link are a developer's fields, not a
-- player's sentence, and the tab proves the clean shape already exists.
--
-- WHAT THIS FILE PINS, through the real slash handler with chat captured:
--   1. a listed line carries the stamp, the slot word, the item NAME, the
--      player verdict word and the reason — the tab's five pieces;
--   2. no listed line carries "role=" or "link=";
--   3. a legacy entry (no stamp, no slot name) still lists, with the
--      "earlier" stamp and the "slot N" fallback the tab also uses;
--   4. `/up log clear` still empties the log and says so;
--   5. an empty log still prints its explicit empty message.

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
StatForgeDB = { ui = { scale = 1 }, firstUse = false }

local toc = assert(io.open(root .. "/MightiePack/MightiePack.toc", "r"))
local tocText = toc:read("*a")
toc:close()
for line in tocText:gmatch("[^\r\n]+") do
  local t = line:gsub("^%s+", ""):gsub("%s+$", "")
  if t ~= "" and not t:match("^##") then loadFile(t) end
end
local okEnable, errEnable = pcall(pkg.EnableModules)
check(okEnable, "the enabled modules start: " .. tostring(errEnable))
check(type(SlashCmdList) == "table" and type(SlashCmdList.CHESTADVISOR) == "function",
  "precondition: the /up handler is registered")

-- Chat capture: chatOut falls back to print() when no DEFAULT_CHAT_FRAME
-- routes it; capture both that and the stub's chat log.
local printed = {}
local realPrint = print
_G.print = function(...)
  local parts = {}
  for i = 1, select("#", ...) do parts[#parts + 1] = tostring(select(i, ...)) end
  printed[#printed + 1] = table.concat(parts, "\t")
end
local function runLog(args)
  printed = {}
  if type(C.ClearChat) == "function" then C.ClearChat() end
  SlashCmdList.CHESTADVISOR(args)
  local all = table.concat(printed, "\n")
  if type(C.chat) == "table" then
    for _, line in ipairs(C.chat) do all = all .. "\n" .. tostring(line) end
  end
  return all
end

ChestAdvisorDB = ChestAdvisorDB or {}
ChestAdvisorDB.log = {
  {
    at = 1796070000, time = 120, slot = 5, slotName = "Chest",
    verdict = "NOT_UPGRADE", role = "spell", roleSource = "talents",
    link = "|cff9d9d9d|Hitem:14148:0:0:0|h[Mageweave Vest]|h|r",
    reason = "worse on Intellect than what's equipped",
  },
  {
    -- a legacy entry: no at, no slotName, no arbState
    time = 55, slot = 9, verdict = "TRADE_OFF",
    role = "melee", roleSource = "command",
    link = "|Hitem:777:0:0:0|h[Old Boots]|h",
    reason = "equal to what's equipped",
  },
}

local out = runLog("log")
check(out:find("disagreements logged: 2", 1, true) ~= nil,
  "the header still counts the entries; got:\n" .. out)
local line1 = out:match("1%)[^\n]*") or ""
local line2 = out:match("2%)[^\n]*") or ""
check(line1:find("Chest", 1, true) ~= nil, "1. line 1 carries the slot word; got: " .. line1)
check(line1:find("Mageweave Vest", 1, true) ~= nil, "1. line 1 carries the item name; got: " .. line1)
check(line1:find("Not an upgrade", 1, true) ~= nil, "1. line 1 carries the player verdict word; got: " .. line1)
check(line1:find("worse on Intellect", 1, true) ~= nil, "1. line 1 carries the reason; got: " .. line1)
check(out:find("role=", 1, true) == nil, "2. no line carries role=; got:\n" .. out)
check(out:find("link=", 1, true) == nil, "2. no line carries link=; got:\n" .. out)
check(line2:find("earlier", 1, true) ~= nil, "3. the legacy entry prints its 'earlier' stamp; got: " .. line2)
check(line2:find("slot 9", 1, true) ~= nil, "3. the legacy entry falls back to 'slot 9'; got: " .. line2)
check(line2:find("Old Boots", 1, true) ~= nil, "3. the legacy entry still names its item; got: " .. line2)

local outClear = runLog("log clear")
check(outClear:find("disagreement log cleared", 1, true) ~= nil,
  "4. clear still confirms; got: " .. outClear)
check(type(ChestAdvisorDB.log) == "table" and #ChestAdvisorDB.log == 0,
  "4. clear still empties the log")

local outEmpty = runLog("log")
check(outEmpty:find("no disagreements logged yet", 1, true) ~= nil,
  "5. the empty log still says so explicitly; got: " .. outEmpty)

_G.print = realPrint
io.stderr:write(checks .. " checks, " .. failed .. " failed\n")
os.exit(failed == 0 and 0 or 1)
