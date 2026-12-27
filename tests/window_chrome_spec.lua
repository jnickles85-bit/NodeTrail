-- window_chrome_spec.lua — card t_2d2c37b0 (the reshape + design pass).
--
-- What this file pins, and why each is a fact rather than a restatement:
--
--   1. THE SHAPE. The window has exactly two tabs (Touchstone, Pack Settings)
--      and no third surface hiding anywhere in the frame. Herbs and Skinning
--      left with NodeTrail; they are gone, not hidden.
--   2. THE HIERARCHY. A sidebar down the left — brand at its head, the
--      module entries as its navigation, Pack Settings at its foot — and
--      the content column right of it, its geometry read from the theme.
--      Every one of those numbers is READ FROM THE THEME, so a value cannot be
--      "close enough" in one file and different in another. The title band
--      and tab strip the sidebar replaced are asserted GONE: a leftover
--      band is how a window ends up with two competing chromes.
--   3. THE READOUT. What Touchstone knows is stated on the body's tiles
--      now: the sidebar status line and the summary strip that used to
--      repeat the counts are both gone (Phase 1 of the visual pass). The
--      spec drives the verdict list through real inputs and requires
--      W.PaintStatus — the repaint every activation and vendored refresh
--      runs — to keep the cached summary, and the tiles fed from it,
--      honest. A readout that says "ready" when there is no data is worse
--      than none: Jeremy's product promise is "see yes, and trust it".
--   4. LIVE, NOT PAINTED ONCE. A state change followed by a tab activation
--      or a vendored refresh repaints the readout. It is a readout, not
--      an ornament.
--   5. THE GRID. The bands and insets are the theme's; the chrome rects do not
--      overlap each other.
--
-- Not a screenshot: this is harness geometry/draw evidence. A true in-game
-- capture needs the live client (the card's OWNER-RUN / BLOCKED note).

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

-- Load in TOC order, exactly as the client does.
local toc = assert(io.open(root .. "/MightiePack/MightiePack.toc", "r"))
local tocText = toc:read("*a")
toc:close()
local files = {}
for line in tocText:gmatch("[^\r\n]+") do
  local t = line:gsub("^%s+", ""):gsub("%s+$", "")
  if t ~= "" and not t:match("^##") then files[#files + 1] = t end
end
for _, path in ipairs(files) do loadFile(path) end

local okEnable, errEnable = pcall(pkg.EnableModules)
check(okEnable, "the enabled modules start (as they do at login): " .. tostring(errEnable))

local W = pkg.Window
local T = pkg.Theme
check(type(W) == "table" and type(T) == "table", "the window and the theme exist")
local f = W.Frame()
check(type(f) == "table", "the window frame is created")

local function rect(frame)
  return C.Rect(frame)
end
local function text(frame)
  if type(frame) ~= "table" then return nil end
  local ok, t = pcall(frame.GetText, frame)
  return ok and t or nil
end
local function findChild(parent, pred)
  local kids = parent and parent.GetChildren and parent:GetChildren() or {}
  for _, kid in ipairs(kids) do
    if pred(kid) then return kid end
  end
  return nil
end
local function findByText(parent, needle)
  local kids = parent and parent.GetChildren and parent:GetChildren() or {}
  for _, kid in ipairs(kids) do
    if type(kid) == "table" and type(kid.GetText) == "function" then
      local t = text(kid)
      if type(t) == "string" and t:find(needle, 1, true) then return kid end
    end
  end
  return nil
end

-- ── 1. THE SHAPE: four tabs, and only four ──────────────────────────────
check(#W.TABS == 4, "the window has four outer tabs (got " .. tostring(#W.TABS) .. ")")
check(W.TABS[1] == "touchstone" and W.TABS[2] == "forager"
  and W.TABS[3] == "calm_ui" and W.TABS[4] == "settings",
  "the four tabs are Touchstone, Forager, Calm UI, then Pack Settings")
check(W.tabButtons.touchstone ~= nil and W.tabButtons.forager ~= nil
  and W.tabButtons.calm_ui ~= nil and W.tabButtons.settings ~= nil,
  "all four tab buttons exist")
check(W.tabButtons.herbs == nil and W.tabButtons.skinning == nil,
  "there is no Herbs or Skinning tab button left anywhere in the frame")
check(W.hosts.herbs == nil and W.hosts.skinning == nil,
  "there is no Herbs or Skinning host left anywhere in the frame")

-- ── 2. THE HIERARCHY: the sidebar and the column, from the theme ─────────────────────
local win = rect(f)
check(W.sidebar ~= nil, "the sidebar exists (W.sidebar)")
check(W.titleBar == nil and W.tabStrip == nil,
  "the title band and the tab strip are gone — the sidebar replaced both")
local side = rect(W.sidebar)
check(math.abs(side.left - (win.left + T.space.sm)) < 0.5
  and math.abs(side.top - (win.top - T.space.sm)) < 0.5
  and math.abs(side.bottom - (win.bottom + T.space.sm)) < 0.5,
  "the sidebar hugs the window's left edge, top to bottom")
check(side.width == T.size.sidebarW - T.space.md,
  ("the sidebar is the theme's width (%s, expected %s)")
    :format(tostring(side.width), tostring(T.size.sidebarW - T.space.md)))
check(T.size.sidebarW % T.space.grid == 0,
  "the sidebar's column sits on the 8px grid")
check(W.sidebar:GetParent() == f, "the sidebar hangs off the window frame itself")
check(type(W.sidebarFill) == "table" and #W.sidebarFill == 9,
  "the sidebar's wood fill is drawn (nine slices), not a flat square")
check(type(W.sidebarEdge) == "table" and #W.sidebarEdge == 8,
  "the sidebar carries a drawn brass edge (eight slices)")

check(text(W.title) == "MightiePack",
  "the sidebar states the pack's name (got " .. tostring(text(W.title)) .. ")")
local tr, tg, tb = T.R("text", 1)
local titler, titleg, titleb = W.title:GetTextColor()
check(titler == tr and titleg == tg and titleb == tb,
  "the name is painted with the theme's text colour")
check(W.title:GetParent() == W.sidebar, "the name lives in the sidebar")

-- The nav entries live in the sidebar: the modules stack in tab order
-- under the brand, and Pack Settings sits at the foot.
for _, id in ipairs(W.TABS) do
  local b = rect(W.tabButtons[id])
  check(W.tabButtons[id]:GetParent() == W.sidebar,
    (id .. ": the nav entry is a child of the sidebar"))
  check(b.left >= side.left - 0.5 and b.right <= side.right + 0.5,
    (id .. ": the nav entry lives inside the sidebar's column"))
end
check(rect(W.tabButtons.touchstone).top > rect(W.tabButtons.forager).top,
  "Touchstone's entry sits above Forager's in the sidebar")
check(math.abs(rect(W.tabButtons.settings).bottom - (side.bottom + T.space.sm)) < 0.5,
  "Pack Settings sits at the sidebar's foot")
check(rect(W.tabButtons.settings).top < rect(W.tabButtons.forager).bottom,
  "Pack Settings is below the module entries, not stacked with them")

local pad = T.space.md
-- The content column starts right of the sidebar. Every host takes the
-- column's full height (Phase 1: no summary strip heads the Touchstone
-- host any more), its own heading leading.
local contentLeft = win.left + T.size.sidebarW + pad
for _, id in ipairs(W.TABS) do
  local h = rect(W.hosts[id])
  check(math.abs(h.left - contentLeft) < 0.5,
    (id .. ": the content starts right of the sidebar (%.0f vs %.0f)")
      :format(h.left, contentLeft))
  check(math.abs(h.right - (win.right - pad)) < 0.5,
    (id .. ": the content ends one content-pad from the frame's right (%.0f vs %.0f)")
      :format(h.right, win.right - pad))
  check(math.abs(h.bottom - (win.bottom + pad)) < 0.5,
    (id .. ": the content ends one content-pad above the frame's bottom (%.0f vs %.0f)")
      :format(h.bottom, win.bottom + pad))
  local wantTop = win.top - pad
  check(math.abs(h.top - wantTop) < 0.5,
    (id .. ": the content top is the column's top"
      .. (" (%.0f vs %.0f)"):format(h.top, wantTop)))
  check(h.height % T.space.grid == 0,
    (id .. ": the content height is on the grid (%.0f)")
      :format(h.height))
end

-- No summary strip (Phase 1): the strip that headed the Touchstone
-- content is retired, with the sidebar line it duplicated. The counts
-- live on the Touchstone body's tiles (window_tiles_spec pins them).
check(W.summaryFrame == nil, "the summary strip is gone (W.summaryFrame is nil)")
W.SelectTab("touchstone")

-- Nothing in the chrome overlaps anything else in it. (Overlap is how a band
-- and a strip become one grey smear in the client.)
local chrome = { W.sidebar, W.hosts[W.TABS[1]], W.hosts[W.TABS[2]], W.hosts[W.TABS[3]] }
for i = 1, #chrome do
  for j = i + 1, #chrome do
    -- Two content hosts share the same rect by design: only one is visible at
    -- any moment. Every pair that is actually on screen at once must not.
    local bothVisible = chrome[i]:IsShown() and chrome[j]:IsShown()
    if bothVisible then
      check(not C.Overlaps(chrome[i], chrome[j]),
        ("visible chrome rects %d and %d do not overlap"):format(i, j))
    end
  end
end
local tabs = { W.tabButtons[W.TABS[1]], W.tabButtons[W.TABS[2]], W.tabButtons[W.TABS[3]] }
check(not C.Overlaps(tabs[1], tabs[2]), "the first two tab buttons do not overlap")
check(not C.Overlaps(tabs[2], tabs[3]), "the last two tab buttons do not overlap")

-- ── 3. THE READOUT: the summary follows the advisor's list ───────────────
check(W.statusText == nil and W.statusDot == nil,
  "the sidebar status line is gone (Phase 1: no dot, no status text)")

local CA = rawget(_G, "ChestAdvisor")
check(type(CA) == "table", "precondition: the Touchstone body loaded (ChestAdvisor)")
local realGet = CA and CA.getVerdicts

-- State: no data.
CA.getVerdicts = function() return {} end
local s0 = W.PaintStatus()
check(type(s0) == "table" and s0.total == 0
  and type(W.summary) == "table" and W.summary.total == 0,
  "no verdicts: the cached summary is an honest 0 of 0")

-- State: verdicts present (2 upgrades, 1 trade-off, 6 unchanged).
CA.getVerdicts = function()
  return {
    a = { verdict = "UPGRADE", id = 9101 }, b = { verdict = "UPGRADE", id = 9102 },
    c = { verdict = "TRADE_OFF", id = 9103 },
    d = { verdict = "NOT_UPGRADE", id = 9104 }, e = { verdict = "NOT_UPGRADE", id = 9105 },
    f = { verdict = "NOT_UPGRADE", id = 9106 }, g = { verdict = "NOT_UPGRADE", id = 9107 },
    h = { verdict = "NOT_UPGRADE", id = 9108 }, i = { verdict = "NOT_UPGRADE", id = 9109 },
  }
end
local s1 = W.PaintStatus()
check(type(s1) == "table" and s1.total == 9 and s1.upgrade == 2
  and s1.tradeoff == 1 and s1.refused == 6 and s1.unknown == 0,
  "verdicts present: the summary counts them honestly (got total "
    .. tostring(s1 and s1.total) .. ", upgrade " .. tostring(s1 and s1.upgrade)
    .. ", tradeoff " .. tostring(s1 and s1.tradeoff)
    .. ", refused " .. tostring(s1 and s1.refused) .. ")")

-- The tiles the summary feeds, on the live body.
W.Open("touchstone")
local SF = rawget(_G, "StatForge")
local bodyChrome = type(SF) == "table" and SF.Chrome() or {}
check(type(bodyChrome.tileList) == "table" and #bodyChrome.tileList == 3,
  "the body carries the three tiles")
if type(bodyChrome.tileList) == "table" then
  local tl = bodyChrome.tileList
  check(tl[1].count:GetText() == "2" and tl[1].of:GetText() == "of 9",
    "the Upgrades tile reads the summary (got "
      .. tostring(tl[1].count:GetText()) .. " " .. tostring(tl[1].of:GetText()) .. ")")
  check(tl[2].count:GetText() == "7" and tl[3].count:GetText() == "0",
    "the Not an upgrade / Can't judge tiles read the summary too (got "
      .. tostring(tl[2].count:GetText()) .. " / " .. tostring(tl[3].count:GetText()) .. ")")
end

-- ── 4. LIVE, NOT PAINTED ONCE ────────────────────────────────────────────
CA.getVerdicts = function() return { only = { verdict = "UPGRADE", id = 9110 } } end
W.SelectTab("settings")
W.SelectTab("touchstone")
check(type(W.summary) == "table" and W.summary.total == 1 and W.summary.upgrade == 1,
  "activating the tab repaints the summary from live state (got total "
    .. tostring(W.summary and W.summary.total) .. ")")

-- A refresh (bag open, rescan) repaints too, without a tab switch.
CA.getVerdicts = function() return {} end
if type(SF) == "table" and type(SF.RefreshActiveTab) == "function" then
  pcall(SF.RefreshActiveTab)
  check(type(W.summary) == "table" and W.summary.total == 0,
    "a vendored refresh repaints the summary (got total "
      .. tostring(W.summary and W.summary.total) .. ")")
else
  check(false, "the Touchstone seam is in place (SF.RefreshActiveTab)")
end

-- Restore the body's real function for anything loaded after this point.
if CA and realGet then CA.getVerdicts = realGet end

-- ── 5. THE SIDEBAR IS NOT PART OF THE CONTENT ─────────────────────────────
-- The sidebar is chrome: it must not be inside a content host, or a body
-- reparented into that host would be laid out under it.
for _, id in ipairs(W.TABS) do
  local host = W.hosts[id]
  local parent = W.sidebar and W.sidebar:GetParent()
  check(parent == f, "the sidebar hangs off the window frame itself")
  check(host ~= parent, "the sidebar is not inside the " .. id .. " host")
end


-- ═══════════════════════════════════════════════════════════════════════════
-- V16. ONE NINE-SLICE LAYOUT (audit Qwen-V16)
-- ═══════════════════════════════════════════════════════════════════════════
-- The window fill, both frame-ring rules and the sidebar skins all build
-- through the single slice9 helper: exactly one piece-builder exists in
-- Window.lua, and the hand-written fpiece/ipiece copies are gone.
do
  local f = io.open(root .. "/MightiePack/Window.lua", "r")
  local winSrc = f and f:read("*a") or ""
  if f then f:close() end
  local _, pieceCount = winSrc:gsub("local function piece%(", "")
  check(pieceCount == 1,
    "V16. exactly one nine-slice piece builder remains in Window.lua (audit Qwen-V16)")
  check(winSrc:find("fpiece", 1, true) == nil and winSrc:find("ipiece", 1, true) == nil,
    "V16. the fill and inner-ring hand copies are retired (audit Qwen-V16)")
  check(winSrc:find("withCentre, inset", 1, true) ~= nil,
    "V16. slice9 carries the inset the inner ring needs (audit Qwen-V16)")
end

if failed == 0 then
  print("window_chrome_spec: ok")
else
  print(("window_chrome_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
