-- dec5_fix_round_spec.lua — the six-item fix round (Jeremy, Dec 5, 2026,
-- from his retest screenshots of the combined dev build):
--
--   1. The first Upgrades row painted its pill and icon but NOT its name,
--      headline or detail, in a settled window, on a client carrying the
--      Phase 2 card-border art. The harness cannot reproduce the client's
--      render failure (it models no render pipeline — the probe that
--      mirrors this fixture draws row 1 whole on the old code too), so
--      this spec pins (a) the harness-reachable shape: Jeremy's three-row
--      list on a carrying-client model, row 1's texts DRAWN with their
--      text, and (b) the construction facts the fix rests on, read from
--      the source: the card-border slot resolves BEFORE the pool loop,
--      and the overlay is built after the card's text regions, as a
--      child of the row.
--   2. The current nav entry's word is dark on the flat gold plate.
--   3. Blocked pills wear ledgerBlocked grey, Not an upgrade pills
--      ledgerRefused red-brown, Can't judge keeps the cardLine tan —
--      on both tabs.
--   4. (Tab leg) a level-Blocked row reads "Blocked: requires level 20."
--      — the advisor legs live in upgrades_view_fixes_spec, scenario C.
--   5. A two-hander-Blocked row names the one-handed Upgrade in the same
--      list that unblocks it; no qualifying row, no note; a level-Blocked
--      row never takes it.
--   6. Log cards wear the same art-border overlay as Upgrades cards
--      (their sliced bottom corners broke), slices hidden when it answers.
--
-- Run from the repo root:  lua5.1 tests/dec5_fix_round_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."

local failed = 0
local function check(cond, msg)
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end
local function eq(a, b, msg)
  check(a == b, ("%s (got %s, want %s)"):format(msg, tostring(a), tostring(b)))
end

local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install({ width = 1920, height = 1080 })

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

local W = pkg.Window
local SF = rawget(_G, "StatForge")
local CA = rawget(_G, "ChestAdvisor")
local T = rawget(_G, "MightiePackTheme")
local V = rawget(_G, "Verdict")
check(type(W) == "table" and type(SF) == "table" and type(CA) == "table"
  and type(T) == "table" and type(V) == "table", "window, module, advisor, theme, verdict loaded")

-- The carrying-client model: this client HAS the card-border file, the
-- state Jeremy's texcheck proved and his screenshots were taken under.
T.artStatus.cardBorder = { using = 137057, via = "primary", primaryOk = true, backupOk = true }

C_Item = {
  GetItemInfo = function() return nil end,
  GetItemIconByID = function(id) return "Interface\\Icons\\INV_Test_" .. tostring(id) end,
}

local G0 = V.REASON.G0
local FIXTURE = {
  ["[Trogg Scepter]"] = { verdict = "UPGRADE", id = 9402, slotWord = "main hand",
    equipLoc = "INVTYPE_WEAPON", reason = "decided by Strength" },
  ["[Cracked Mace]"] = { verdict = "NOT_UPGRADE", id = 9405, slotWord = "main hand",
    equipLoc = "INVTYPE_WEAPON", reason = "not an upgrade" },
  ["[Native Branch of Stamina]"] = { verdict = "BLOCKED", id = 9403, slotWord = "off hand",
    equipLoc = "INVTYPE_HOLDABLE", reason = G0 },
  ["[Slime-encrusted Pads]"] = { verdict = "BLOCKED", id = 9408, slotWord = "shoulder",
    equipLoc = "INVTYPE_SHOULDER",
    reason = "cannot equip \226\128\148 requires level 20" },
  ["[Worn Dagger]"] = { verdict = "UNKNOWN", id = 9406, slotWord = "main hand",
    equipLoc = "INVTYPE_WEAPON", reason = "the client could not classify this weapon" },
}
CA.getVerdicts = function() return FIXTURE end
CA.getLog = function()
  return {
    { at = 1700000000, slot = 5, slotName = "chest", link = "[Mystic Robe]",
      verdict = "TRADE_OFF", reason = "you equipped it anyway" },
    { at = 1700000060, slot = 16, slotName = "main hand", link = "[Worn Axe]",
      verdict = "NOT_UPGRADE", reason = "you equipped it anyway" },
  }
end
-- Jeremy's row 1 carried a headline AND a detail; the composer is the
-- advisor's, so the fixture wraps it for the Trogg record alone.
local origRowText = CA.tooltipUI.rowText
CA.tooltipUI.rowText = function(row)
  if type(row) == "table" and row.name == "Trogg Scepter" then
    return "Upgrade: decided by Strength.", "+5 Strength vs the worn staff"
  end
  return origRowText(row)
end

W.Open("touchstone")
SF.SelectTab("upgrades")

local function upRow(i) return rawget(_G, "TouchstoneUpgradeRow" .. i) end
local function rgbEq(c, r, g, b)
  return type(c) == "table"
    and math.abs((c[1] or -1) - r) < 1e-6
    and math.abs((c[2] or -1) - g) < 1e-6
    and math.abs((c[3] or -1) - b) < 1e-6
end
local function pillIs(row, token, label)
  local er, eg, eb = T.R(token)
  check(rgbEq(row.pillMid.vertexColor, er, eg, eb),
    label .. ": the pill wears " .. token)
end

-- ── Item 1: row 1 paints its full text on a carrying client ────────────
local r1 = upRow(1)
check(r1 ~= nil, "row 1 exists")
eq(r1.itemName:GetText(), "Trogg Scepter", "row 1 is the Trogg row")
local okN, whyN = C.Drawn(r1.itemName)
check(okN, "row 1's NAME is drawn (" .. tostring(whyN) .. ")")
eq(r1.reason:GetText(), "Upgrade: decided by Strength.", "row 1 headline text")
local okR, whyR = C.Drawn(r1.reason)
check(okR, "row 1's HEADLINE is drawn (" .. tostring(whyR) .. ")")
check(r1.detail:IsShown(), "row 1's detail string is shown")
eq(r1.detail:GetText(), "+5 Strength vs the worn staff", "row 1 detail text")
local okD, whyD = C.Drawn(r1.detail)
check(okD, "row 1's DETAIL is drawn (" .. tostring(whyD) .. ")")
check((r1:GetHeight() or 0) > (upRow(2):GetHeight() or 0),
  "row 1 is the taller card (name + headline + detail), as in Jeremy's screenshot")

-- Item 1, the construction facts (source pins — the harness cannot
-- reproduce the client's failure, so the fix's shape is what is pinned):
local upSrc = assert(io.open(root .. "/MightiePack/Modules/Touchstone/UpgradesTab.lua", "r")):read("*a")
local preResolve = upSrc:find('pcall(THEME.ArtFile, "cardBorder")', 1, true)
local poolLoop = upSrc:find("state.pool[i] = buildRow(host.rowParent, i)", 1, true)
check(preResolve ~= nil and poolLoop ~= nil and preResolve < poolLoop,
  "the card-border slot resolves before the pool loop builds any row")
local detailMade = upSrc:find("row.detail = detail", 1, true)
local overlayMade = upSrc:find("edgeFile = artId", 1, true)
check(detailMade ~= nil and overlayMade ~= nil and detailMade < overlayMade,
  "the art overlay is built after the card's text regions exist")
local overlayParent = upSrc:find('CreateFrame("Frame", nil, row, "BackdropTemplate")', overlayMade and (overlayMade - 1200) or 1, true)
check(overlayParent ~= nil and overlayParent > detailMade and overlayParent < overlayMade,
  "the art overlay is a child of the ROW, not of the card")

-- ── Item 5 + Item 4 (tab leg): the two Blocked rows' exact text ────────
local r3 = upRow(3)
eq(r3.itemName:GetText(), "Native Branch of Stamina", "row 3 is the branch row")
eq(r3.reason:GetText(),
  "Blocked: your two-handed weapon uses both hands. Usable with Trogg Scepter.",
  "two-hander Blocked names its enabler (Jeremy's sentence)")
local r4 = upRow(4)
eq(r4.itemName:GetText(), "Slime-encrusted Pads", "row 4 is the pads row")
eq(r4.reason:GetText(), "Blocked: requires level 20.",
  "level Blocked names its level — and takes no usable-with note")

-- ── Item 3: the pill tints, per kind ───────────────────────────────────
pillIs(r1, "ledgerUpgrade", "upgrade row")
pillIs(upRow(2), "ledgerRefused", "not-an-upgrade row")
pillIs(r3, "ledgerBlocked", "two-hander blocked row")
pillIs(r4, "ledgerBlocked", "level blocked row")
pillIs(upRow(5), "cardLine", "can't-judge row keeps the tan")

-- ── Item 2: the current nav word is dark on the plate ──────────────────
local nav = W.navButtons or {}
check(type(nav.upgrades) == "table" and type(nav.upgrades.label) == "table",
  "the nav carries the upgrades entry")
if type(nav.upgrades) == "table" and type(nav.upgrades.label) == "table" then
  local er, eg, eb = T.R("navActiveText")
  local cr, cg, cb = nav.upgrades.label:GetTextColor()
  check(math.abs(cr - er) < 1e-6 and math.abs(cg - eg) < 1e-6 and math.abs(cb - eb) < 1e-6,
    "the CURRENT entry's word is the dark navActiveText")
  local mr, mg, mb = T.R("navIdleText")
  local lr, lg, lb = nav.log.label:GetTextColor()
  check(math.abs(lr - mr) < 1e-6 and math.abs(lg - mg) < 1e-6 and math.abs(lb - mb) < 1e-6,
    "an inactive entry wears navIdleText over walnut wood")
end

-- ── Item 6: Log cards wear the same art border ─────────────────────────
SF.SelectTab("log")
local l1 = rawget(_G, "TouchstoneLogRow1")
check(l1 ~= nil, "log row 1 exists")
check(type(l1.cardArtBorder) == "table", "the log card wears the art-border overlay")
if type(l1.cardArtBorder) == "table" then
  check(type(l1.cardArtBorder.backdrop) == "table"
    and l1.cardArtBorder.backdrop.edgeFile == 137057,
    "the log overlay's edge file is the card-border art")
end
check(type(l1.cardEdges) == "table" and l1.cardEdges[1]:IsShown() == false,
  "the log card's sliced edges hide while the overlay answers")
pillIs(l1, "ledgerRefused", "log trade-off row (S4: TRADE_OFF wears ledgerRefused)")
local l2 = rawget(_G, "TouchstoneLogRow2")
pillIs(l2, "ledgerRefused", "log not-an-upgrade row (Item 3, log leg)")
local enter = l1:GetScript("OnEnter")
local leave = l1:GetScript("OnLeave")
if type(enter) == "function" and type(leave) == "function" then
  pcall(enter, l1)
  local hr, hg, hb = T.R("cardLineHover")
  check(rgbEq(l1.cardArtBorder.backdropBorderColor, hr, hg, hb),
    "hover warms the log card's art border (cardLineHover)")
  pcall(leave, l1)
  local rr, rg, rb = T.R("cardLine")
  check(rgbEq(l1.cardArtBorder.backdropBorderColor, rr, rg, rb),
    "leaving restores the log card's art border (cardLine)")
end
local logSrc = assert(io.open(root .. "/MightiePack/Modules/Touchstone/LogTab.lua", "r")):read("*a")
check(logSrc:find("row.cardArtBorder = artFrame", 1, true) ~= nil,
  "LogTab builds the overlay (source pin)")

-- ── Item 5, the other direction: a two-handed Upgrade enables nothing ──
FIXTURE["[Trogg Scepter]"].equipLoc = "INVTYPE_2HWEAPON"
SF.SelectTab("upgrades")
local r3b = upRow(3)
eq(r3b.itemName:GetText(), "Native Branch of Stamina", "row 3 is still the branch row")
eq(r3b.reason:GetText(), "Blocked: your two-handed weapon uses both hands.",
  "a two-handed Upgrade does not unblock the off hand — no note")

print(("dec5_fix_round_spec: %s"):format(failed == 0 and "ok" or (failed .. " failure(s)")))
if failed > 0 then os.exit(1) end
