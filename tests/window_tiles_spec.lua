-- window_tiles_spec.lua — Phase 1 of the visual pass.
--
-- The three stat tiles on the Touchstone body's header — Upgrades /
-- Not an upgrade / Can't judge, each "N of M" with a verdict-coloured
-- left edge (S4) — replace BOTH of the pack's old summaries: the sidebar
-- status line and the top summary strip (this spec succeeds
-- window_summary_strip_spec.lua, whose counting legs live on here).
--
-- Their whole value is that they are TRUE: the counts must come from the
-- advisor's own verdict list, through the ONE counting path (W.Summary,
-- claimed by the attach as the body's summary provider), on every refresh —
-- or the tiles are decoration that will one day contradict the list under
-- them.
--
-- Legs:
--   1. THREE FIXTURES — all upgrades, none, mixed — with W.Summary's counts
--      and the tiles' texts checked against the list itself.
--   2. THE TILES' GEOMETRY: three equal tiles across the chip, gaps between
--      them, each edge in its verdict's Theme token colour.
--   3. THE EMPTY LIST renders without error: "0 of 0" on every tile.
--   4. IT IS LIVE, not painted once: changing the list and repainting
--      changes the tiles.
--   5. UNKNOWN IS NOT "NOT AN UPGRADE" (Wonder audit A-10): a row the advisor
--      could not judge counts on the Can't judge tile, not the Not an upgrade tile.
--
-- Harness: tests/support/wowclient.lua, the real pack, and a stubbed verdict
-- list (the advisor's own return shape: a table KEYED BY ITEM LINK).

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."

local failed = 0
local function check(cond, msg)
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
check(type(W) == "table" and type(T) == "table" and type(SF) == "table",
  "the window, the theme and the vendored body exist")

local CA = rawget(_G, "ChestAdvisor")
check(type(CA) == "table", "the advisor is loaded (its verdict list is the source)")
local realGet = CA and CA.getVerdicts

-- The live path: open the window on the Touchstone tab so the body exists
-- and its tiles are live.
W.Open("touchstone")
local chrome = SF.Chrome()
check(type(chrome.tiles) == "table" and type(chrome.tileList) == "table"
  and #chrome.tileList == 3, "the body carries three tiles")
if type(chrome.tileList) ~= "table" then
  print("window_tiles_spec: cannot continue without the tiles")
  os.exit(1)
end
local tiles = chrome.tileList
local TILE_LABEL = { "UPGRADES", "NOT AN UPGRADE", "CAN'T JUDGE" }
local TILE_TOKEN = { "ledgerUpgrade", "ledgerNoUpgrade", "ledgerDim" }
for i, tile in ipairs(tiles) do
  check(tile.label:GetText() == TILE_LABEL[i],
    "tile " .. i .. " is labelled " .. TILE_LABEL[i]
      .. " (got " .. tostring(tile.label:GetText()) .. ")")
end

-- ── Fixtures ───────────────────────────────────────────────────────────────
-- THE SHAPE IS THE ADVISOR'S, not a convenience: ChestAdvisor.getVerdicts()
-- returns a table KEYED BY ITEM LINK. A fixture in array form would let a
-- summary that walks the list with ipairs() pass every leg here and print
-- "0 of 0" in the client over a full list. So the fixtures are keyed.
local fixtureLinks = 0
local function listOf(upgrade, tradeoff, refused)
  local out = {}
  fixtureLinks = 0
  local function put(row)
    fixtureLinks = fixtureLinks + 1
    out["[Fixture Item " .. fixtureLinks .. "]"] = row
  end
  for i = 1, (upgrade or 0) do put({ verdict = "UPGRADE", reason = "u" .. i }) end
  for i = 1, (tradeoff or 0) do put({ verdict = "TRADE_OFF", reason = "t" .. i }) end
  for i = 1, (refused or 0) do put({ verdict = "NOT_UPGRADE", reason = "n" .. i }) end
  return out
end

local function useList(list)
  CA.getVerdicts = function() return list end
  return W.PaintStatus() and W.summary
end

local function tileTexts(i)
  local tile = tiles[i]
  return tile.count:GetText(), tile.of:GetText()
end

-- ── 1. Three fixtures: the summary's counts and the tiles' texts ───────────
-- counts = { UPGRADES, NOT AN UPGRADE (tradeoff + refused, S4), CAN'T JUDGE }
local fixtures = {
  { name = "all upgrades", list = listOf(3, 0, 0), counts = { 3, 0, 0 }, total = 3 },
  { name = "none", list = {}, counts = { 0, 0, 0 }, total = 0 },
  { name = "mixed", list = listOf(2, 1, 2), counts = { 2, 3, 0 }, total = 5 },
}
for _, fx in ipairs(fixtures) do
  local s = useList(fx.list)
  check(type(s) == "table", fx.name .. ": a summary was painted")
  if type(s) == "table" then
    check(s.total == fx.total, ("%s: total is the list's length (%d, expected %d)")
      :format(fx.name, s.total, fx.total))
    local wantTradeoff = fx.name == "mixed" and 1 or 0
    local wantRefused = fx.name == "mixed" and 2 or 0
    check(s.upgrade == fx.counts[1] and s.tradeoff == wantTradeoff
      and s.refused == wantRefused and s.unknown == fx.counts[3],
      ("%s: the summary counts the parts (%d/%d/%d/%d)")
        :format(fx.name, s.upgrade, s.tradeoff, s.refused, s.unknown))
    check(s.notUpgrade == s.tradeoff + s.refused and s.notUpgrade == fx.counts[2],
      ("%s: notUpgrade = tradeoff + refused (%s)"):format(fx.name, tostring(s.notUpgrade)))
    check(s.upgrade + s.tradeoff + s.refused + s.unknown == s.total,
      fx.name .. ": the parts add up to the whole")
    check(s.worth == s.upgrade, fx.name .. ": worth taking is the upgrade count")
  end
  for i = 1, 3 do
    local n, of = tileTexts(i)
    check(n == tostring(fx.counts[i]),
      ("%s: tile %d reads %d (got %s)"):format(fx.name, i, fx.counts[i], tostring(n)))
    check(of == "of " .. tostring(fx.total),
      ("%s: tile %d reads 'of %d' (got %s)"):format(fx.name, i, fx.total, tostring(of)))
  end
end

-- ── 2. Geometry and edge colours ───────────────────────────────────────────
check(C.Visible(chrome.tiles), "the tiles are shown on the Upgrades page")
local chipW = C.Rect(chrome.chip).width
local tw = {}
for i, tile in ipairs(tiles) do tw[i] = C.Rect(tile).width end
check(math.abs(tw[1] - tw[2]) < 0.5 and math.abs(tw[2] - tw[3]) < 0.5,
  "the three tiles are equal width")
local span = tw[1] * 3 + 2 * 6
check(span <= chipW + 0.5,
  "the three tiles and their gaps fit inside the chip (3 × " .. string.format("%.1f", tw[1])
    .. " + 12 = " .. string.format("%.1f", span) .. " vs " .. string.format("%.1f", chipW) .. ")")
local gap = C.Rect(tiles[2]).left - C.Rect(tiles[1]).right
check(math.abs(gap - 6) < 0.5, "the tiles sit 6 apart (got " .. string.format("%.1f", gap) .. ")")
for i, tile in ipairs(tiles) do
  local ct = tile.edge.colorTexture
  local r, g, b = T.R(TILE_TOKEN[i])
  check(type(ct) == "table" and ct[1] == r and ct[2] == g and ct[3] == b,
    "tile " .. i .. "'s edge is the " .. TILE_TOKEN[i] .. " token")
  check(math.abs(C.Rect(tile.edge).width - 3) < 0.5,
    "tile " .. i .. "'s edge is a thin 3px rule")
end

-- ── 3. The empty list: 0 of 0, no error ────────────────────────────────────
local emptyOk, emptySummary = pcall(function() return useList({}) end)
check(emptyOk, "an empty list renders without error: " .. tostring(emptySummary))
if emptyOk and type(emptySummary) == "table" then
  check(emptySummary.total == 0 and emptySummary.upgrade == 0,
    "the empty list is 0 of 0")
  local n, of = tileTexts(1)
  check(n == "0" and of == "of 0", "the empty list's tiles read 0 of 0")
end

-- ── 4. LIVE, not painted once ─────────────────────────────────────────────
useList(listOf(1, 0, 0))
local before = tileTexts(1)
local unknownList = {}
for i = 1, 7 do unknownList["[U" .. i .. "]"] = { verdict = "UNKNOWN", reason = "u" } end
useList(unknownList)
local afterN, afterOf = tileTexts(3)
check(before == "1" and afterN == "7" and afterOf == "of 7",
  "the tiles follow the list (upgrades 1 -> can't judge 7 of 7)")

-- The KEYED shape is the one the client hands over. A list with no array
-- part (only link keys) must count, or the tiles lie on every real login.
local keyed = { ["[A]"] = { verdict = "UPGRADE" }, ["[B]"] = { verdict = "UPGRADE" },
                ["[C]"] = { verdict = "NOT_UPGRADE" } }
check(#keyed == 0, "precondition: the fixture has no array part (the advisor's own shape)")
local s = useList(keyed)
check(type(s) == "table" and s.total == 3 and s.worth == 2,
  ("a link-keyed verdict table is counted (%s of %s)")
    :format(tostring(s and s.worth), tostring(s and s.total)))

-- ── 5. UNKNOWN IS NOT "NOT AN UPGRADE" (Wonder audit A-10) ─────────────────
local mixedUnknown = {
  ["[U1]"] = { verdict = "UPGRADE" },
  ["[U2]"] = { verdict = "TRADE_OFF" },
  ["[U3]"] = { verdict = "NOT_UPGRADE" },
  ["[U4]"] = { verdict = "UNKNOWN" },
  ["[U5]"] = { verdict = "UNKNOWN" },
}
local su = useList(mixedUnknown)
check(type(su) == "table" and su.total == 5 and su.upgrade == 1 and su.tradeoff == 1
    and su.refused == 1 and su.unknown == 2 and su.notUpgrade == 2,
  ("A-10: UNKNOWN rows count as can't-judge, not as not-an-upgrade (total %s, notUpgrade %s, unknown %s)")
    :format(tostring(su and su.total), tostring(su and su.notUpgrade), tostring(su and su.unknown)))
local un, uof = tileTexts(3)
check(un == "2" and uof == "of 5",
  "A-10: the Can't judge tile carries them (got " .. tostring(un) .. " " .. tostring(uof) .. ")")
local nn = tileTexts(2)
check(nn == "2", "A-10: the Not an upgrade tile does not absorb UNKNOWN (got " .. tostring(nn) .. ")")

-- The tiles ride every page of the body, not just Upgrades.
SF.SelectTab("log")
check(C.Visible(chrome.tiles), "the tiles are shown on the Log page too")
SF.SelectTab("options")
check(C.Visible(chrome.tiles), "the tiles are shown on the Settings page too")
SF.SelectTab("upgrades")

if type(CA) == "table" and realGet then CA.getVerdicts = realGet end

if failed == 0 then
  print("window_tiles_spec: ok")
else
  print(("window_tiles_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
