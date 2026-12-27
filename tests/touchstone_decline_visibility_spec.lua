-- touchstone_decline_visibility_spec.lua — B7+B4+B5 (Wonder audit Part B):
-- the decline clause, visible and in plain words.
--
-- THE GAPS. (B7) The clause that explains, in plain terms, why the model
-- did not judge a pair was folded behind Shift in the tooltip — the one
-- piece of text the tooltip doctrine exists for was the piece hidden by
-- default. (B4) Three causes (moves_unpriced, not_healer_pair,
-- no_output) fell back to the generic "the numbers do not price this
-- trade", which is wrong for at least two of them. (B5) Every clause
-- opened with "throughput", a word no player uses, and the Sidegrade
-- headline said "inside the band on throughput".
--
-- THE CALLS (Mightie's, delegated to Bruce's recommendation):
--   B7: the clause shows by default in the Full and Upgrades-only
--       views; Compact — the truly minimal view — never carries it.
--       The engine's own disclosure clause still folds behind Shift.
--   B4: the three causes get their own sentences, keyed like the rest.
--   B5: "throughput" becomes "output" in the pack's own player
--       sentences (the decline family and the Sidegrade headline,
--       which now reads "too close to call on output").
--   And /up log's chat lines take the same display reason as the Log
--   tab (B6 consistency), clause included.
--
-- WHAT THIS FILE PINS, through the real renderers with crafted rows:
--   1. the three new clauses, word for word, plus an old one unchanged
--      in substance and the fallback intact;
--   2. a declined row's tooltip line carries the clause with NO Shift
--      in the Full view — on both branches that render one (weighted
--      and ordinal) — and no "(Shift: details)" marker is owed to it;
--   3. Compact carries no clause, with or without Shift;
--   4. no player sentence the pack composes says "throughput" any
--      more (decline family + the Sidegrade headline);
--   5. /up log's chat line for a caused entry ends with the clause,
--      in the new words.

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
check(pcall(pkg.EnableModules), "the enabled modules start")

local CA = rawget(_G, "ChestAdvisor")
check(type(CA) == "table" and type(CA.tooltipLines) == "function"
  and type(CA._tooltipUI) == "table", "precondition: the advisor and its renderers exist")
if not (type(CA) == "table" and type(CA.tooltipLines) == "function") then
  io.stderr:write(failed .. " of " .. checks .. " check(s) failed\n")
  os.exit(1)
end
ChestAdvisorDB = { gearFor = "holy", context = "raid", tooltip = { detail = "full" } }

local function stripEscapes(text)
  text = tostring(text or "")
  return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end
local function firstLine(row)
  local lines = CA.tooltipLines(row)
  if type(lines) ~= "table" or type(lines[1]) ~= "table" then return nil end
  return stripEscapes(lines[1].text)
end
local clause = CA._tooltipUI.declineClause

-- ── 1+4: the sentences themselves ────────────────────────────────────────
check(clause({ arbitration = { declined = true, cause = "moves_unpriced" } })
  == " (output not judged: this pair moves a stat the numbers don't price)",
  "1. moves_unpriced has its own sentence (got "
  .. tostring(clause({ arbitration = { declined = true, cause = "moves_unpriced" } })) .. ")")
check(clause({ arbitration = { declined = true, cause = "not_healer_pair" } })
  == " (output not judged: nothing here changes your healing)",
  "1. not_healer_pair has its own sentence")
check(clause({ arbitration = { declined = true, cause = "no_output" } })
  == " (output not judged: the numbers came out at zero for this pair)",
  "1. no_output has its own sentence")
check(clause({ arbitration = { declined = true, cause = "no_totals" } })
  == " (output not judged: no mana reading yet — it is read out of combat)",
  "4. an old cause keeps its meaning in the new word")
check(clause({ arbitration = { declined = true, cause = "moves_nothing" } })
  == " (output moves nothing either way)",
  "4. the nothing-moves clause takes the new word too")
check(clause({ arbitration = { declined = true, cause = "a_cause_from_the_future" } })
  == " (output not judged: the numbers do not price this trade)",
  "1. the fallback survives, in the new word")

-- ── 2+3: visibility, on both rendering branches ──────────────────────────
local weightedRow = { verdict = "TRADE_OFF", weighted = -16, profile = "Retribution",
  reason = "better on Intellect, worse on Spirit",
  arbitration = { declined = true, cause = "no_totals" } }
local ordinalRow = { verdict = "TRADE_OFF",
  reason = "better on Intellect, worse on Spirit",
  arbitration = { declined = true, cause = "moves_unpriced" } }

IsShiftKeyDown = function() return false end
local wline = firstLine(weightedRow)
check(wline ~= nil and wline:find("(output not judged: no mana reading yet", 1, true) ~= nil,
  "2. weighted branch: the clause shows with no Shift in Full view (got " .. tostring(wline) .. ")")
check(wline ~= nil and wline:find("(Shift: details)", 1, true) == nil,
  "2. and no Shift marker is owed to it")
local oline = firstLine(ordinalRow)
check(oline ~= nil and oline:find("(output not judged: this pair moves a stat", 1, true) ~= nil,
  "2. ordinal branch: the clause shows with no Shift in Full view (got " .. tostring(oline) .. ")")

ChestAdvisorDB.tooltip.detail = "compact"
local cline = firstLine(weightedRow)
check(cline ~= nil and cline:find("output not judged", 1, true) == nil,
  "3. Compact carries no clause (got " .. tostring(cline) .. ")")
IsShiftKeyDown = function() return true end
local clineShift = firstLine(weightedRow)
check(clineShift ~= nil and clineShift:find("output not judged", 1, true) == nil,
  "3. Compact carries no clause even with Shift held")
IsShiftKeyDown = function() return false end
ChestAdvisorDB.tooltip.detail = "full"

-- ── 4: the Sidegrade headline ────────────────────────────────────────────
local sideRow = { verdict = "TRADE_OFF",
  reason = "Raid healing: under the band either way — pick the one you like.",
  arbitration = { state = "SIDEGRADE", context = "raid" } }
local sline = firstLine(sideRow)
check(sline ~= nil and sline:find("too close to call on output", 1, true) ~= nil,
  "4. the Sidegrade headline reads plainly (got " .. tostring(sline) .. ")")
check(sline ~= nil and sline:find("throughput", 1, true) == nil,
  "4. and the old word is gone from it")

-- ── 5: /up log matches the tab ───────────────────────────────────────────
ChestAdvisorDB.log = {
  { at = 1796070000, time = 120, slot = 5, slotName = "Chest",
    link = "|cnIQ3:|Hitem:9003::::::::70:1::::::|h[Chest of the Turning]|h|r",
    verdict = "TRADE_OFF", arbState = "TRADE_OFF", arbCause = "no_role",
    role = "spell", roleSource = "talents",
    reason = "decided by Healing Power — Trade-off: +Healing vs −Intellect" },
}
check(type(SlashCmdList) == "table" and type(SlashCmdList.CHESTADVISOR) == "function",
  "precondition: the slash handler exists")
C.ClearChat()
SlashCmdList.CHESTADVISOR("log")
check(C.ChatHas("(output not judged: no role chosen — /up role <melee|spell>)"),
  "5. the chat line ends with the clause, in the new words; chat was: "
  .. table.concat(C.chat or {}, " | "))

io.stderr:write(checks .. " checks, " .. failed .. " failed\n")
os.exit(failed == 0 and 0 or 1)
