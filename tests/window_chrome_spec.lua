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
--   3. THE STATUS LINE. The frame states what Touchstone knows — off, waiting,
--      no data, scored, verdict — and the spec drives each state through real
--      inputs (the advisor's verdict table, its combat deferral flag, the
--      module switch) and requires the words and the dot colour to follow. A
--      status line that says "ready" when there is no data is worse than none:
--      Jeremy's product promise is "see yes, and trust it".
--   4. LIVE, NOT PAINTED ONCE. A state change followed by a tab activation
--      repaints the line. The line is a readout, not an ornament.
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

-- ── 1. THE SHAPE: three tabs, and only three ─────────────────────────────
check(#W.TABS == 3, "the window has three outer tabs (got " .. tostring(#W.TABS) .. ")")
check(W.TABS[1] == "touchstone" and W.TABS[2] == "forager" and W.TABS[3] == "settings",
  "the three tabs are Touchstone, Forager, then Pack Settings")
check(W.tabButtons.touchstone ~= nil and W.tabButtons.forager ~= nil
  and W.tabButtons.settings ~= nil,
  "all three tab buttons exist")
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
-- The content column starts right of the sidebar. The Touchstone host
-- hangs under the summary strip (that tab's heading); the other hosts
-- take the column's full height, their own headings leading.
local summaryRect = rect(W.summaryFrame)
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
  local wantTop = (id == "touchstone") and (summaryRect.bottom - T.space.sm)
    or (win.top - pad)
  check(math.abs(h.top - wantTop) < 0.5,
    (id .. ": the content top is " .. (id == "touchstone"
      and "one step below the summary strip" or "the column's top")
      .. (" (%.0f vs %.0f)"):format(h.top, wantTop)))
  check(h.height % T.space.grid == 0,
    (id .. ": the content height is on the grid (%.0f)")
      :format(h.height))
end

-- The summary strip heads the content column, measured from the theme
-- like the rest of the chrome, with the V4 meter on it.
check(type(W.summaryFrame) == "table", "the window carries a summary strip (W.summaryFrame)")
if type(W.summaryFrame) == "table" then
  check(math.abs(summaryRect.height - T.size.summaryStrip) < 0.5,
    ("the summary strip is the theme's height (%.0f, expected %s)")
      :format(summaryRect.height, tostring(T.size.summaryStrip)))
  check(math.abs(summaryRect.left - contentLeft) < 0.5,
    "the summary strip starts where the content column starts")
  check(math.abs(summaryRect.top - (win.top - pad)) < 0.5,
    "the summary strip heads the content column")
  check(T.size.summaryStrip % T.space.grid == 0,
    "the summary strip's height sits on the 8px grid")
end

-- The strip is the Touchstone tab's heading, not window chrome: present
-- on that tab, absent on the others, so the verdict counts are stated
-- once — on the tab they describe — and never ride over another module.
W.SelectTab("touchstone")
check(W.summaryFrame:IsShown(), "the summary strip is shown on the Touchstone tab")
W.SelectTab("forager")
check(not W.summaryFrame:IsShown(), "the summary strip is absent on the Forager tab")
W.SelectTab("settings")
check(not W.summaryFrame:IsShown(), "the summary strip is absent on Pack Settings")
W.SelectTab("touchstone")

-- Nothing in the chrome overlaps anything else in it. (Overlap is how a band
-- and a strip become one grey smear in the client.)
local chrome = { W.sidebar, W.summaryFrame, W.hosts[W.TABS[1]], W.hosts[W.TABS[2]], W.hosts[W.TABS[3]] }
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

-- ── 3. THE STATUS LINE: five real states, five honest lines ───────────────
check(W.statusText ~= nil and W.statusDot ~= nil,
  "the sidebar carries a status dot and a status line")
check(W.statusDot.width == T.size.statusDot and W.statusDot.height == T.size.statusDot,
  "the status dot is the theme's size")
local function dotIs(token)
  local r, g, b, a = T.R(token)
  local got = W.statusDot.colorTexture
  if type(got) ~= "table" then return false end
  return got[1] == r and got[2] == g and got[3] == b and got[4] == a
end

local CA = rawget(_G, "ChestAdvisor")
check(type(CA) == "table", "precondition: the Touchstone body loaded (ChestAdvisor)")
local realGet = CA and CA.getVerdicts
local realEnabled = pkg.IsModuleEnabled

-- State: no data.
CA.getVerdicts = function() return {} end
CA._scanDeferred = nil
W.PaintStatus()
check(W.statusText:GetText() == "No verdicts yet — open your bags",
  "no verdicts: the line says so (got " .. tostring(W.statusText:GetText()) .. ")")
check(dotIs("dotEmpty"), "no verdicts: the dot is the muted 'nothing yet' colour")

-- State: verdicts present (2 upgrades, 1 trade-off, 6 unchanged).
CA.getVerdicts = function()
  return {
    a = { verdict = "UPGRADE" }, b = { verdict = "UPGRADE" },
    c = { verdict = "TRADE_OFF" },
    d = { verdict = "NOT_UPGRADE" }, e = { verdict = "NOT_UPGRADE" },
    f = { verdict = "NOT_UPGRADE" }, g = { verdict = "NOT_UPGRADE" },
    h = { verdict = "NOT_UPGRADE" }, i = { verdict = "NOT_UPGRADE" },
  }
end
W.PaintStatus()
check(W.statusText:GetText() == "2 upgrades · 1 trade-off · 9 items scored",
  "verdicts present: the line counts them honestly (got "
    .. tostring(W.statusText:GetText()) .. ")")
check(dotIs("dotVerdict"), "verdicts present: the dot is the success colour")
check(W.status and W.status.state == "verdict", "the state key is 'verdict'")

-- State: scored, and none of them a change. Saying "ready" here would be the
-- polite lie the card forbids.
CA.getVerdicts = function()
  return { a = { verdict = "NOT_UPGRADE" }, b = { verdict = "NOT_UPGRADE" },
           c = { verdict = "NOT_UPGRADE" } }
end
W.PaintStatus()
check(W.statusText:GetText() == "3 items scored · no change",
  "scored with no upgrades: the line says 'no change' (got "
    .. tostring(W.statusText:GetText()) .. ")")
check(dotIs("dotScored"), "scored with no upgrades: the dot is the calm accent")

-- State: a scan was deferred by combat (the advisor's only in-flight signal).
CA._scanDeferred = true
W.PaintStatus()
check(W.statusText:GetText() == "Scan waits for combat to end",
  "a deferred scan says it is waiting (got " .. tostring(W.statusText:GetText()) .. ")")
check(dotIs("dotWaiting"), "a deferred scan warns rather than claims progress")
CA._scanDeferred = nil

-- State: the module is off.
pkg.IsModuleEnabled = function(name) return name ~= "Touchstone" end
W.PaintStatus()
check(W.statusText:GetText() == "Touchstone off — see Pack Settings",
  "module off: the line points at the switch (got " .. tostring(W.statusText:GetText()) .. ")")
check(dotIs("dotOff"), "module off: the dot is dim, not a warning")
pkg.IsModuleEnabled = realEnabled

-- ── 4. LIVE, NOT PAINTED ONCE ────────────────────────────────────────────
CA.getVerdicts = function() return { only = { verdict = "UPGRADE" } } end
W.SelectTab("settings")
W.SelectTab("touchstone")
check(W.statusText:GetText() == "1 upgrade · 1 item scored",
  "activating the tab repaints the line from live state (got "
    .. tostring(W.statusText:GetText()) .. ") — singular forms are not '1 upgrades'")

-- A refresh (bag open, rescan) repaints too, without a tab switch.
CA.getVerdicts = function() return {} end
local SF = rawget(_G, "StatForge")
if type(SF) == "table" and type(SF.RefreshActiveTab) == "function" then
  pcall(SF.RefreshActiveTab)
  check(W.statusText:GetText() == "No verdicts yet — open your bags",
    "a vendored refresh repaints the status line (got "
      .. tostring(W.statusText:GetText()) .. ")")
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

if failed == 0 then
  print("window_chrome_spec: ok")
else
  print(("window_chrome_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
