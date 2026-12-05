-- touchstone_spirit_tail_spec.lua — the spirit tail leaves the rows
-- (Jeremy's ruling, Dec 4, 2026, 22:31 ET, approving Bruce's proposal:
-- "Spirit tail approved").
--
-- THE COMPLAINT. "(output not judged: no spirit reading for this
-- character)" repeated at the end of EVERY healer row in the Ledger.
-- The clause is a character-wide condition, not a per-pair fact: the
-- pair was turned away because the Spirit it moves enters the healer
-- model through a regen slope nobody has measured, and on a healer
-- nearly every judged pair moves Spirit — so the tail taught nothing
-- after the first row and lengthened lines that were already long.
--
-- THE CHANGE, in three parts, all pinned here.
--   ROWS. TOOLTIP_UI.displayReason — the one transform the Upgrades
--     tab, the Log tab and the /up log list all read — returns the
--     bare reason for a row declined on spirit_slope_unmeasured.
--     Every OTHER decline still rides its row (those are per-pair
--     facts), and a row the model never declined is untouched.
--   THE NOTE. The Upgrades tab prints the fact ONCE above its list
--     when any judged row carries the condition, in the clause's own
--     words (TOOLTIP_UI.spiritNoteText), and hides it when none does;
--     the column labels move down to make its room.
--   THE TOOLTIP. Unchanged, byte for byte: TOOLTIP_UI.declineClause
--     still speaks the clause on the item tooltip, the full text a
--     player opens on ONE pair.
--
-- Fails-first: on the pre-fix tree, A1 (the row keeps its tail), C1
-- (no note exists — UpgradesTabState has no spiritNote) and C3 (the
-- row in the tab still shows the tail) fail; the rest pin what the
-- change may not move and pass on both.
--
-- Run from the repo root:  lua5.1 tests/touchstone_spirit_tail_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."
local TOUCH = root .. "/MightiePack/Modules/Touchstone/"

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
tinsert = table.insert
tremove = table.remove
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
MightiePackDB = { modules = {} }
StatForgeDB = { ui = { scale = 1 }, firstUse = false }
ChestAdvisorDB = { gearFor = "holy", context = "leveling", role = {} }
local pkg = { PackVersion = function() return "0.5.0" end }
_G.MightiePack = pkg

function UnitClass(unit) if unit == "player" then return "Paladin", "PALADIN", 2 end end
function UnitLevel(unit) if unit == "player" then return 39 end end
function UnitName(unit) if unit == "player" then return "Mightie Stank" end end
function GetInventoryItemLink() return nil end
C_Item = {
  GetItemInfo = function() return nil end,
  GetItemIconByID = function(id) return "Interface\\Icons\\INV_Test_" .. tostring(id) end,
}

local function loadPath(path, label)
  local chunk, err = loadfile(path)
  check(chunk ~= nil, "loadfile " .. label .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. label .. ": " .. tostring(e))
end
for _, name in ipairs({ "Bootstrap.lua", "Constants.lua", "Weights.lua", "UI.lua",
  "UpgradesTab.lua", "LogTab.lua", "ChestAdvisor/Marks.lua",
  "ChestAdvisor/Verdict.lua", "ChestAdvisor/StatOrders.lua",
  "ChestAdvisor/Arbitration.lua", "ChestAdvisor/ChestAdvisor.lua" }) do
  loadPath(TOUCH .. name, name)
end

local CA = _G.ChestAdvisor
local SF = _G.StatForge
if type(CA) ~= "table" or type(CA._tooltipUI) ~= "table" then
  io.stderr:write("FAIL: the vendored tree did not load\n")
  os.exit(1)
end
pcall(CA.Enable)
local UI = CA._tooltipUI

local SPIRIT_CLAUSE = " (output not judged: no spirit reading for this character)"
local SPIRIT_NOTE = "output not judged: no spirit reading for this character"
local REASON = "decided by Healing Power [Holy (talents)]"
  .. " — Trade-off: +5 Intellect vs −2 Healing."
  .. " Healer model: Spirit moves and the regen slope is unmeasured"

local function rowWith(cause)
  return { verdict = "TRADE_OFF", reason = REASON,
    arbitration = { declined = true, cause = cause } }
end

-- Asked defensively: on the pre-fix tree the helpers do not exist, and
-- the spec must REPORT that as failures, not die on it.
local function spiritUnmeasured(row)
  if type(UI.spiritUnmeasured) ~= "function" then return nil end
  return UI.spiritUnmeasured(row)
end
local function spiritNoteText()
  if type(UI.spiritNoteText) ~= "function" then return nil end
  return UI.spiritNoteText()
end

-- ════════════════════════════════════════════════════════════════════
-- A. ROW REASONS (displayReason — the tabs' one transform)
-- ════════════════════════════════════════════════════════════════════
check(spiritUnmeasured(rowWith("spirit_slope_unmeasured")) == true,
  "A: the predicate names the spirit decline")
check(spiritUnmeasured(rowWith("secret_totals")) == false
    and spiritUnmeasured({ verdict = "UPGRADE", reason = REASON }) == false
    and spiritUnmeasured(nil) == false,
  "A: the predicate is the spirit decline only")
check(UI.displayReason(rowWith("spirit_slope_unmeasured")) == REASON,
  "A1: a spirit-declined ROW shows the bare reason — no tail (got "
    .. tostring(UI.displayReason(rowWith("spirit_slope_unmeasured"))) .. ")")
check(UI.displayReason(rowWith("secret_totals"))
    == REASON .. " (output not judged: the client did not give your mana numbers)",
  "A2: another decline still rides its row (got "
    .. tostring(UI.displayReason(rowWith("secret_totals"))) .. ")")
check(UI.displayReason(rowWith("no_role"))
    == REASON .. " (output not judged: no role chosen — /up role <melee|spell>)",
  "A2: the role decline still rides its row")
check(UI.displayReason({ verdict = "UPGRADE", reason = REASON }) == REASON,
  "A3: a row the model never declined is untouched")

-- ════════════════════════════════════════════════════════════════════
-- B. THE TOOLTIP KEEPS THE SENTENCE
-- ════════════════════════════════════════════════════════════════════
check(UI.declineClause(rowWith("spirit_slope_unmeasured")) == SPIRIT_CLAUSE,
  "B: the tooltip's clause renderer still speaks the spirit clause, byte for byte (got "
    .. tostring(UI.declineClause(rowWith("spirit_slope_unmeasured"))) .. ")")
check(spiritNoteText() == SPIRIT_NOTE,
  "B: the note's words are the clause's own sentence (got "
    .. tostring(spiritNoteText()) .. ")")
do
  local f = io.open(TOUCH .. "ChestAdvisor/ChestAdvisor.lua", "r")
  local text = f and f:read("*a") or ""
  if f then f:close() end
  local _, n = text:gsub("return reason %.%. TOOLTIP_UI%.declineClause%(row%)", "")
  check(n == 1, "B: displayReason still ends in the one declineClause call "
    .. "for every non-spirit row (the decline census's shape is kept)")
end

-- ════════════════════════════════════════════════════════════════════
-- C. THE NOTE, IN THE TAB
-- ════════════════════════════════════════════════════════════════════
local function rowsOf(prefix)
  local out = {}
  for i = 1, 20 do
    local r = rawget(_G, prefix .. i)
    if type(r) ~= "table" then break end
    out[#out + 1] = r
  end
  return out
end
local function rowNamed(prefix, name)
  for _, r in ipairs(rowsOf(prefix)) do
    if r.itemName and r.itemName:GetText() == name then return r end
  end
  return nil
end

local CUFFS = { verdict = "TRADE_OFF", id = 2001, slotWord = "wrist", reason = REASON,
  arbitration = { declined = true, cause = "spirit_slope_unmeasured" } }
local ROBE = { verdict = "UPGRADE", id = 2002, slotWord = "chest",
  reason = "upgrade: more Intellect" }
CA.getVerdicts = function()
  return { ["[Silkstream Cuffs]"] = CUFFS, ["[Mystic Robe]"] = ROBE }
end
CA.getLog = function()
  return {
    { at = 1700000000, slotName = "wrist", link = "[Silkstream Cuffs]",
      verdict = "TRADE_OFF", reason = REASON, arbCause = "spirit_slope_unmeasured" },
    { at = 1700000060, slotName = "chest", link = "[Mystic Robe]",
      verdict = "TRADE_OFF", reason = REASON, arbCause = "secret_totals" },
  }
end

SF.ShowMain("upgrades")
if type(SF.SelectTab) == "function" then pcall(SF.SelectTab, "upgrades") end
local st = SF.UpgradesTabState()
print("C. note shown: " .. tostring(st.spiritNoteShown) .. "  text: " .. tostring(st.spiritNote))
check(st.total == 2, "C: both judged rows are in the list (got " .. tostring(st.total) .. ")")
check(st.spiritNoteShown == true,
  "C1: the note shows when a judged row carries the spirit decline")
check(st.spiritNote == SPIRIT_NOTE,
  "C1: the note is the clause's sentence (got " .. tostring(st.spiritNote) .. ")")
local cuffs = rowNamed("TouchstoneUpgradeRow", "Silkstream Cuffs")
check(cuffs ~= nil, "C: the cuffs row is drawn")
if cuffs then
  check(cuffs.reason:GetText() == REASON,
    "C3: the cuffs ROW text is the bare reason — the tail is gone from the row (got "
      .. tostring(cuffs.reason:GetText()) .. ")")
end

-- The Log tab reads the same transform: its spirit entry drops the
-- tail, its mana entry keeps its clause.
if type(SF.SelectTab) == "function" then pcall(SF.SelectTab, "log") end
local logCuffs = rowNamed("TouchstoneLogRow", "Silkstream Cuffs")
local logRobe = rowNamed("TouchstoneLogRow", "Mystic Robe")
check(logCuffs ~= nil and logRobe ~= nil, "C: both log rows are drawn")
if logCuffs then
  check(logCuffs.reason:GetText() == REASON,
    "C4: the LOG row for the spirit entry shows the bare reason (got "
      .. tostring(logCuffs.reason:GetText()) .. ")")
end
if logRobe then
  check(logRobe.reason:GetText()
      == REASON .. " (output not judged: the client did not give your mana numbers)",
    "C4: the LOG row for the mana entry keeps its clause (got "
      .. tostring(logRobe.reason:GetText()) .. ")")
end

-- No judged row carries the condition: the note hides again.
CA.getVerdicts = function()
  return { ["[Silkstream Cuffs]"] = { verdict = "TRADE_OFF", id = 2001,
      slotWord = "wrist", reason = REASON,
      arbitration = { declined = true, cause = "secret_totals" } },
    ["[Mystic Robe]"] = ROBE }
end
if type(SF.SelectTab) == "function" then
  pcall(SF.SelectTab, "log")
  pcall(SF.SelectTab, "upgrades")
end
local st2 = SF.UpgradesTabState()
check(st2.spiritNoteShown == false,
  "C2: with no spirit-declined row judged, the note hides (got "
    .. tostring(st2.spiritNoteShown) .. ")")
local cuffs2 = rowNamed("TouchstoneUpgradeRow", "Silkstream Cuffs")
if cuffs2 then
  check(cuffs2.reason:GetText()
      == REASON .. " (output not judged: the client did not give your mana numbers)",
    "C2: the same row, declined on mana instead, carries its clause in the tab (got "
      .. tostring(cuffs2.reason:GetText()) .. ")")
end

print(("touchstone_spirit_tail_spec: %d check(s), %d failed"):format(checks, failed))
os.exit(failed == 0 and 0 or 1)
