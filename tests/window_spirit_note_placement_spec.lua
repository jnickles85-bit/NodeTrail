-- window_spirit_note_placement_spec.lua — the spirit note's home in the
-- Phase 1 window (Jeremy's ship instruction, Dec 4, 2026, 23:57 ET:
-- re-home the #191 note into the Phase 1 layout — once, in the Upgrades
-- view, between the tiles and the list; never on rows).
--
-- #191 (touchstone_spirit_tail_spec.lua) pins the note at the vendored
-- tab level: it shows when a judged row carries the unmeasured-spirit
-- decline, in the clause's own words, and the rows are bare. What that
-- spec cannot see is the Phase 1 composition: in the hosted body the
-- four tiles are the chip's bottom row and the tab's content frame
-- hangs off the chip, so the note's place is a fact about BOTH files.
-- This spec loads the whole pack, opens the real window, and pins the
-- placement where the player meets it:
--   1. exactly ONE shown widget in the whole window carries the
--      sentence, and only on the Upgrades page;
--   2. its rect sits below the tiles and above the column labels and
--      the first row — between the tiles and the list;
--   3. its colour is the ledgerMuted Theme token, nothing hard-coded;
--   4. no drawn row (Upgrades or Log) carries the sentence;
--   5. the item tooltip still speaks the clause, byte for byte;
--   6. with no spirit-declined row judged, no note shows anywhere.
--
-- Run from the repo root:  lua tests/window_spirit_note_placement_spec.lua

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
check(pcall(pkg.EnableModules), "the enabled modules start (as they do at login)")

local W, T = pkg.Window, pkg.Theme
local SF = rawget(_G, "StatForge")
local CA = rawget(_G, "ChestAdvisor")
check(type(W) == "table" and type(SF) == "table" and type(CA) == "table",
  "the window, the vendored body and the advisor exist")
if type(CA) ~= "table" or type(SF) ~= "table" then os.exit(1) end

local NOTE = "output not judged: no spirit reading for this character"
local CLAUSE = " (output not judged: no spirit reading for this character)"
local REASON = "decided by Healing Power [Holy (talents)]"
  .. " — Trade-off: +5 Intellect vs −2 Healing."
  .. " Healer model: Spirit moves and the regen slope is unmeasured"

local function spiritRow()
  return { verdict = "TRADE_OFF", id = 2001, slotWord = "wrist", reason = REASON,
    arbitration = { declined = true, cause = "spirit_slope_unmeasured" } }
end
local ROBE = { verdict = "UPGRADE", id = 2002, slotWord = "chest",
  reason = "upgrade: more Intellect" }

CA.getVerdicts = function()
  return { ["[Silkstream Cuffs]"] = spiritRow(), ["[Mystic Robe]"] = ROBE }
end
CA.getLog = function()
  return {
    { at = 1700000000, slotName = "wrist", link = "[Silkstream Cuffs]",
      verdict = "TRADE_OFF", reason = REASON, arbCause = "spirit_slope_unmeasured" },
    { at = 1700000060, slotName = "chest", link = "[Mystic Robe]",
      verdict = "TRADE_OFF", reason = REASON, arbCause = "secret_totals" },
  }
end

W.Open("touchstone")
SF.SelectTab("upgrades")
if type(SF.RefreshActiveTab) == "function" then SF.RefreshActiveTab() end

-- Every widget in the window carrying the sentence, shown or not.
local function noteFrames()
  local out = {}
  for _, f in ipairs(C.allFrames) do
    if type(f.GetText) == "function" and f:GetText() == NOTE then
      out[#out + 1] = f
    end
  end
  return out
end
local function shownNotes()
  local out = {}
  for _, f in ipairs(noteFrames()) do
    if C.Visible(f) then out[#out + 1] = f end
  end
  return out
end
local function rowsOf(prefix)
  local out = {}
  for i = 1, 24 do
    local r = rawget(_G, prefix .. i)
    if type(r) ~= "table" then break end
    out[#out + 1] = r
  end
  return out
end

-- ═══ 1–3. ONE NOTE, BETWEEN THE TILES AND THE LIST, TOKEN COLOUR ═══
local chrome = SF.Chrome()
check(type(chrome.tiles) == "table", "the Phase 1 tiles exist in the body")
local shown = shownNotes()
check(#shown == 1,
  "exactly one shown widget carries the spirit sentence (got " .. #shown .. ")")
local note = shown[1]
if note and chrome.tiles then
  local tilesR, noteR = C.Rect(chrome.tiles), C.Rect(note)
  check(noteR.top <= tilesR.bottom + 0.5,
    ("the note hangs below the tiles (note top %.1f, tiles bottom %.1f)")
      :format(noteR.top, tilesR.bottom))
  local cols = rawget(_G, "TouchstoneUpgradesColumns")
  check(type(cols) == "table", "the list's column labels exist")
  if cols then
    local colsR = C.Rect(cols)
    check(noteR.bottom >= colsR.top - 0.5,
      ("the note sits above the column labels (note bottom %.1f, labels top %.1f)")
        :format(noteR.bottom, colsR.top))
  end
  local rows = rowsOf("TouchstoneUpgradeRow")
  check(#rows > 0, "the list draws rows under the note")
  if rows[1] then
    local rowR = C.Rect(rows[1])
    check(noteR.bottom >= rowR.top - 0.5,
      ("the note sits above the first row (note bottom %.1f, row top %.1f)")
        :format(noteR.bottom, rowR.top))
  end
  local nr, ng, nb = note:GetTextColor()
  local tr, tg, tb = T.R("ledgerMuted")
  check(nr == tr and ng == tg and nb == tb,
    "the note's colour is the ledgerMuted Theme token")
end

-- ═══ 4. NO ROW CARRIES IT — UPGRADES OR LOG ═══
for _, r in ipairs(rowsOf("TouchstoneUpgradeRow")) do
  local txt = r.reason and r.reason:GetText() or ""
  check(not txt:find(NOTE, 1, true),
    "an Upgrades row reason is bare of the spirit sentence (got " .. tostring(txt) .. ")")
end
SF.SelectTab("log")
check(#shownNotes() == 0,
  "the note belongs to the Upgrades view: none shows on the Log page")
for _, r in ipairs(rowsOf("TouchstoneLogRow")) do
  local txt = r.reason and r.reason:GetText() or ""
  check(not txt:find(NOTE, 1, true),
    "a Log row reason is bare of the spirit sentence (got " .. tostring(txt) .. ")")
end
SF.SelectTab("upgrades")
if type(SF.RefreshActiveTab) == "function" then SF.RefreshActiveTab() end

-- ═══ 5. THE TOOLTIP KEEPS THE SENTENCE ═══
local UI = CA._tooltipUI
check(type(UI) == "table" and type(UI.declineClause) == "function"
    and UI.declineClause(spiritRow()) == CLAUSE,
  "the tooltip's clause still speaks the spirit sentence, byte for byte")

-- ═══ 6. NO SPIRIT-DECLINED ROW: NO NOTE ANYWHERE ═══
CA.getVerdicts = function()
  return { ["[Silkstream Cuffs]"] = { verdict = "TRADE_OFF", id = 2001,
      slotWord = "wrist", reason = REASON,
      arbitration = { declined = true, cause = "secret_totals" } },
    ["[Mystic Robe]"] = ROBE }
end
SF.SelectTab("log")
SF.SelectTab("upgrades")
if type(SF.RefreshActiveTab) == "function" then SF.RefreshActiveTab() end
check(#shownNotes() == 0,
  "with no spirit-declined row judged, no note shows (got " .. #shownNotes() .. ")")
check(SF.UpgradesTabState().spiritNoteShown == false,
  "the tab state agrees: the note is hidden")

print(("window_spirit_note_placement_spec: %d check(s), %d failed"):format(checks, failed))
if failed > 0 then os.exit(1) end
print("window_spirit_note_placement_spec: ok")
