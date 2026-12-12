-- MightiePack — the ONE window (card t_a5de2f16; reshaped by card t_2d2c37b0).
--
-- The window is the pack's house, and the pack's product is Touchstone:
--
--   Touchstone     the vendored window's content, its pages switched from
--                  this window's sidebar (Phase 1 retired its inner rail)
--   Pack Settings  the options panel (Options.lua)
--
-- Herbs and Skinning were this window's other two tabs until NodeTrail left the
-- pack (card t_75309c97). They are gone, not hidden: there is no placeholder, no
-- "coming soon" panel and no link. Forager, the pack's second module, earned
-- the middle tab when it shipped (Dec 2, 2026): the window has three tabs.
--
-- ── The design pass (card t_2d2c37b0) ────────────────────────────────────
-- The chrome is built from MightiePack/Theme.lua and nothing else. Three
-- palettes used to meet inside this frame — the gold/brown window, the cyan
-- Touchstone body, the grey options panel — which is what "a panel of panels"
-- reads as. Now every colour, font, offset and texture in this file is a token
-- from that one file, and the palette itself is the body's own table, so the
-- frame and its content cannot drift apart. tests/theme_tokens_spec.lua holds
-- the line: a colour literal written inline here fails the suite.
--
-- The hierarchy is a sidebar and one body (the warm overhaul, Dec 2,
-- 2026 — the Polestar layout lessons Jeremy kept, on the MasterCraft
-- palette he picked; the top title band and tab strip are gone):
--
--   sidebar      the pack's brand ("MightiePack" + version) at its head,
--                the navigation under it — grouped: TOUCHSTONE (the
--                body's three pages: Upgrades / Log / Settings) and
--                FORAGER (Lookup) — with Report a bug and Pack Settings
--                at its foot. It is also the drag handle.
--   content      one host per tab, right of the sidebar; the active
--                module's own heading leads it. The Touchstone content
--                is headed by the body's own header — the character chip
--                and the four verdict tiles — and the counts are stated
--                once, there, not in the sidebar: the sidebar status
--                line and the summary strip that used to repeat them
--                are both gone (Phase 1 of the visual pass).
--
-- What this file owns:
--   * the frame, its sidebar, its drag, its close and its ESC entry;
--   * the sidebar's navigation buttons and the content hosts;
--   * the navigation — the groups, the page switching it drives, and the
--     verdict summary the body's tiles are fed from;
--   * where the window was last put — ONE SavedVariables key with a default,
--     never an existing position key (hard rule 1);
--   * open / close / toggle / select, which the slashes call.
--
-- What it does NOT own: any module's own state, or any of NodeTrail's surfaces
-- (those live in the NodeTrail addon).
--
-- COMBAT (hard rule 4, Interface 16001): no frame this file creates is
-- protected, and no protected frame is touched anywhere here. Opening,
-- closing, dragging and tab switching only Show/Hide/SetPoint our own frames
-- and reparent two unprotected addon frames (the options panel and the
-- Touchstone content frame) — the same operations a player's click already
-- performs on them today. There is no combat-time layout churn beyond that
-- single reparent, which happens once per session per surface and is a no-op
-- afterwards. The navigation reads public addon state only; it changes no
-- protected value and calls no protected function.

local _, pkg = ...

local W = {}
pkg.Window = W
-- The window's widget kit IS the theme (MightiePack/Theme.lua): one file owns
-- the tokens and the three primitives that name them. `W.UI` stays as the name
-- the tab files already use.
W.UI = pkg.Theme

local T = pkg.Theme
if type(T) ~= "table" then
  -- The TOC lists Theme.lua before this file. A build without it has no
  -- palette at all, and guessing one here is how the second palette came back
  -- the first time, so this fails loudly rather than quietly.
  error("MightiePack/Window.lua needs MightiePack/Theme.lua loaded first", 0)
end

W.NAME = "MightiePackWindow"
W.WIDTH = T.size.windowW
W.HEIGHT = T.size.windowH
W.DEFAULT_TAB = "settings"
W.TABS = { "touchstone", "forager", "settings" }
W.TAB_LABELS = {
  touchstone = "Touchstone",
  forager = "Forager",
  settings = "Pack Settings",
}
-- The sidebar's navigation (Phase 1 of the visual pass): grouped entries.
-- The TOUCHSTONE group's three entries are the vendored body's PAGES, not
-- window tabs — the window still has one Touchstone tab, and these switch
-- the page inside it (through W.SelectPage, the seam's route, with the
-- body's own page switches reported back through its nav hook). FORAGER's
-- Lookup is the Forager tab itself. Pack Settings is the settings tab,
-- pinned to the sidebar's foot rather than stacked with the groups.
W.NAV = {
  { group = "HEARTH" },
  { key = "home", label = "Home", tab = "touchstone", page = "home" },
  { group = "TOUCHSTONE" },
  { key = "upgrades", label = "Upgrades", tab = "touchstone", page = "upgrades" },
  { key = "log", label = "Log", tab = "touchstone", page = "log" },
  { key = "options", label = "Settings", tab = "touchstone", page = "options" },
  { key = "radar", label = "Gear Radar", tab = "touchstone", page = "radar" },
  { group = "FORAGER" },
  { key = "forager", label = "Lookup", tab = "forager" },
  { key = "settings", label = "Pack Settings", tab = "settings" },
}
W.NAV_BY_KEY = {}
for _, e in ipairs(W.NAV) do
  if e.key then W.NAV_BY_KEY[e.key] = e end
end
-- The new key. Hard rule 1: add-only, defaulted, and it never reads or writes
-- StatForgeDB.ui.* or any other existing position/scale key.
W.POS_KEY = "windowPos"

-- The vendored body's own chrome (a 40px title bar, a close button, a bordered
-- content frame) is not recognised from here any more (card t_07f778ca, review
-- 2). The pack tells the body it is hosted — SF.SetHostedChrome(true) — and the
-- body's own creation path skips that chrome. Matching the title bar by its
-- measured height was the defect: the harness and the live client disagreed,
-- and the client kept drawing the title bar and its close button.

local function call(obj, name, ...)
  local f = type(obj) == "table" and obj[name]
  if type(f) ~= "function" then return false end
  local ok, r = pcall(f, obj, ...)
  if not ok then return false end
  return true, r
end

local function num(obj, name)
  local ok, v = call(obj, name)
  if ok and type(v) == "number" then return v end
  return nil
end

-- Frame, font and rectangle creation come from the theme's kit (Theme.lua): one
-- guarded implementation for the window, the options panel and the tab seam, so
-- a client that refuses a template fails the same way everywhere.
local newFrame = T.NewFrame
local function newFontString(parent, template)
  return T.Label(parent, template, "")
end
local swatch = T.Swatch

local function settings()
  if type(pkg.GetSettings) == "function" then
    local ok, s = pcall(pkg.GetSettings)
    if ok and type(s) == "table" then return s end
  end
  return nil
end

-- ── Position: one new key, with a default ─────────────────────────────────
--- The saved top-left, or nil when the player has never moved the window.
--- A saved pair is only honoured when both numbers are real: a half-written
--- table falls back to the default instead of parking the window at 0,0.
function W.SavedPosition()
  local s = settings()
  local row = type(s) == "table" and s[W.POS_KEY] or nil
  if type(row) ~= "table" then return nil end
  local left, top = tonumber(row.left), tonumber(row.top)
  if left == nil or top == nil then return nil end
  return left, top
end

--- Write the window's current top-left. Called on drag stop only, so a tab
--- switch or a scale change never writes SavedVariables.
function W.SavePosition()
  local f = W.frame
  if type(f) ~= "table" then return false end
  local left, top = num(f, "GetLeft"), num(f, "GetTop")
  if left == nil or top == nil then return false end
  local s = settings()
  if type(s) ~= "table" then return false end
  s[W.POS_KEY] = { left = left, top = top }
  return true
end

-- ── The refresh repaint ───────────────────────────────────────────────────
-- The sidebar status line is GONE (Phase 1 of the visual pass): it repeated
-- the verdict counts the summary strip stated, and the strip repeated them
-- back — the duplication this file's own comments used to apologise for.
-- Both are replaced by the four tiles on the Touchstone body's header,
-- fed from W.Summary below. What remains here is the repaint the seam
-- calls on every vendored refresh and SelectTab calls on every
-- activation: refresh the cached summary, repaint the navigation's
-- active entries, and ask the body to repaint its tiles — so none of
-- them can go stale while the window is up.
function W.PaintStatus()
  local s = W.Summary()
  W.summary = s
  W.PaintNavAll()
  local SF = rawget(_G, "StatForge")
  if type(SF) == "table" and type(SF.RefreshTiles) == "function" then
    pcall(SF.RefreshTiles)
  end
  return s
end

-- ── The verdict summary: the tiles' source ────────────────────────────────
-- The counts come from the verdict LIST, every time: no cached total, no
-- number typed in.
--
-- THE SHAPE MATTERS: ChestAdvisor.getVerdicts() returns a table KEYED BY LINK
-- (`verdicts[link] = { verdict = … }`), not an array — so this walks it with
-- pairs(). Walking it with ipairs() reads an empty list and prints "0 of 0"
-- over a full one, which is the exact class of lie a summary must never tell.
--
-- This table is the ONE counting path. The sidebar status line and the top
-- summary strip both read it before Phase 1 retired them; the body's four
-- tiles read it now, through W.SummaryProvider — claimed by the attach as
-- the body's SF.SetSummaryProvider — so the tiles can never disagree with
-- the advisor's list by counting it a second way.
local function tradeOffToken()
  local V = rawget(_G, "Verdict")
  if type(V) == "table" and type(V.TRADE_OFF) == "string" then return V.TRADE_OFF end
  return "TRADE_OFF"
end

--- Count the advisor's own verdict list: how many rows, how many are worth
--- taking (an UPGRADE — the verdict that means "equip it"), how many are
--- trade-offs, how many were refused, how many the advisor could not
--- judge (UNKNOWN — its own word is "Can't judge", and a row it could not
--- judge is not a refusal; Wonder audit A-10), and how many are BLOCKED
--- (Dec 5, 2026: an off-hand item the equipped two-hander makes unusable
--- — its own kind, counted in the total and in NO tile: the four tiles
--- keep their four buckets, and a blocked row is not a can't-judge). The
--- parts add up to the total.
function W.Summary()
  local rows = {}
  local ca = rawget(_G, "ChestAdvisor")
  if type(ca) == "table" and type(ca.getVerdicts) == "function" then
    local ok, list = pcall(ca.getVerdicts)
    if ok and type(list) == "table" then rows = list end
  end
  local trade = tradeOffToken()
  local out = { total = 0, upgrade = 0, tradeoff = 0, refused = 0, unknown = 0, blocked = 0, worth = 0 }
  -- pairs(), not ipairs(): the list is keyed by item link (see above).
  for _, r in pairs(rows) do
    if type(r) == "table" then
      out.total = out.total + 1
      local v = r.verdict
      if v == "UPGRADE" then
        out.upgrade = out.upgrade + 1
      elseif v == trade or v == "TRADE_OFF" then
        out.tradeoff = out.tradeoff + 1
      elseif v == "UNKNOWN" then
        out.unknown = out.unknown + 1
      elseif v == "BLOCKED" then
        out.blocked = out.blocked + 1
      else
        out.refused = out.refused + 1
      end
    end
  end
  out.worth = out.upgrade
  return out
end

--- The tiles' provider: the summary itself, cached on W as it is handed
--- over, so a reader sees the same table the tiles painted.
function W.SummaryProvider()
  local s = W.Summary()
  W.summary = s
  return s
end

-- ── Frame ─────────────────────────────────────────────────────────────────
--- Is a nav entry the current one? A page entry is current when the
--- window is on its tab AND the body is showing its page; the body's own
--- page switches report back through the nav hook, so this reads the
--- body's live page rather than remembering the last click.
local function navActive(key)
  local e = W.NAV_BY_KEY[key]
  if not e then return false end
  if e.page then
    if W.current ~= e.tab then return false end
    if type(W._packPage) == "string" then
      return e.page == W._packPage
    end
    local SF = rawget(_G, "StatForge")
    if type(SF) == "table" and type(SF.ActiveTab) == "function" then
      local ok, page = pcall(SF.ActiveTab)
      if ok and type(page) == "string" then return page == e.page end
    end
    return e.page == "upgrades"
  end
  return W.current == e.tab
end

--- Build a nav entry's gold plate (the tabHi art): the ONE creation
--- path, called by the button build and by PaintNav's self-heal alike.
--- The art is the flat gold plate from the theme's tokens (ArtFlat), BY
--- CHOICE: the slot resolves no file, ArtApply stands down, and ArtFlat
--- paints the plate. It lies over the plate (BACKGROUND layer: above
--- the backdrop fill, below the label), hidden until PaintNav shows it
--- for the current entry. A refused build leaves btn.artHi unset,
--- exactly as before. `lazy` marks a plate PaintNav built after the
--- fact, so /mp texcheck can say the plate arrived late rather than
--- never (Theme.navPlateLazyBuilt, read by T.ArtReport).
local function buildNavPlate(btn, lazy)
  if type(btn) ~= "table" or type(btn.artHi) == "table" then return false end
  if type(btn.CreateTexture) ~= "function"
    or type(T.ArtApply) ~= "function" then
    return false
  end
  local okHi, hi = pcall(btn.CreateTexture, btn, nil, "BACKGROUND")
  if not okHi or type(hi) ~= "table" then return false end
  call(hi, "SetPoint", "TOPLEFT", btn, "TOPLEFT",
    T.size.windowEdge, -T.size.windowEdge)
  call(hi, "SetPoint", "BOTTOMRIGHT", btn, "BOTTOMRIGHT",
    -T.size.windowEdge, T.size.windowEdge)
  if T.ArtApply(hi, "tabHi") then
    local hr, hg, hb, ha = T.R("accent")
    call(hi, "SetVertexColor", hr, hg, hb, ha)
    btn.artHi = hi
  elseif type(T.ArtFlat) == "function" and T.ArtFlat(hi, "tabHi") then
    btn.artHi = hi
  end
  -- The plate must sit strictly above the button's backdrop fill. On
  -- the owner's client that fill is a texture at BACKGROUND, sublevel
  -- 0 (the /mp platediag region walks, Dec 7, 2026) — the plate's own
  -- creation layer and sublevel, where the draw order between them is
  -- undefined and the fill won: the plate read perfect on every value
  -- and never showed. Raise the plate one sublevel, whichever paint
  -- path built it; the accent bar (ARTWORK) and the label (OVERLAY)
  -- stay above it.
  call(hi, "SetDrawLayer", "BACKGROUND", 1)
  call(hi, "Hide")
  if type(btn.artHi) ~= "table" then return false end
  if lazy then
    btn.artHiLazy = true
    T.navPlateLazyBuilt = true
  end
  return true
end

--- Paint one nav entry: its label colour, its plate, its accent bar and
--- its button state. One helper, so the hover script and the state
--- repaint cannot disagree.
function W.PaintNav(key)
  local btn = W.navButtons and W.navButtons[key]
  if type(btn) ~= "table" then return false end
  local current = navActive(key)
  local hovered = btn._hover == true
  -- SELF-HEAL (Dec 6, 2026): the plate's one build sits behind a pcall
  -- at button creation, and on the owner's client that build failed
  -- silently — the plate stayed missing for the whole session and the
  -- entry's dark word sat on the dark recess with nothing under it. A
  -- paint that finds the current entry plateless rebuilds the plate on
  -- the spot, through the same path the build used; once built, the
  -- guard in buildNavPlate makes every later paint a no-op, so this is
  -- safe to run on every paint.
  if current and type(btn.artHi) ~= "table" then
    buildNavPlate(btn, true)
  end
  if type(btn.label) == "table" then
    -- The current entry's word is DARK (Jeremy, Dec 5, 2026): it sits on
    -- the flat gold plate (the tabHi art shown below), where the gold
    -- accent word was gold on gold. Inactive and hovered entries keep
    -- the words they had. The dark word is painted only when the plate
    -- is actually under it: a current entry whose plate could not be
    -- built (the heal above failed too) falls back to the light word
    -- rather than going dark on dark.
    local token
    if current then
      token = type(btn.artHi) == "table" and "navActiveText" or "text"
    else
      token = hovered and "hearthCream" or "navIdleText"
    end
    local r, g, b, a = T.R(token)
    call(btn.label, "SetTextColor", r, g, b, a)
  end
  if type(btn.SetBackdropColor) == "function" then
    local token = current and "tabActive" or (hovered and "tabHover" or "tabOff")
    local r, g, b, a = T.R(token)
    call(btn, "SetBackdropColor", r, g, b, a)
    local er, eg, eb, ea = T.R("hairline", current and 0.85 or 0.35)
    call(btn, "SetBackdropBorderColor", er, eg, eb, ea)
  end
  if type(btn.accent) == "table" then
    if current then call(btn.accent, "Show") else call(btn.accent, "Hide") end
  end
  if type(btn.artHi) == "table" then
    -- The Phase 2 glow rides with the accent bar: the current entry
    -- wears it, no other does. Absent entirely when the slot fell back.
    if current then call(btn.artHi, "Show") else call(btn.artHi, "Hide") end
  end
  if type(btn.SetButtonState) == "function" then
    -- No lock. `SetButtonState(state, true)` was passed here once, which locks
    -- the button's state on EVERY tab — the current one to PUSHED and the other
    -- three to NORMAL. A locked button ignores mouse-driven state changes, and
    -- this was the one thing in the code that applied to all buttons at once,
    -- i.e. consistent with the whole row being dead rather than one tab.
    -- The plate and the accent bar are what distinguish current from the rest,
    -- so the lock bought nothing.
    pcall(btn.SetButtonState, btn, current and "PUSHED" or "NORMAL")
  end
  return true
end

--- Repaint every nav entry (the group labels carry no paint).
function W.PaintNavAll()
  if type(W.navButtons) ~= "table" then return end
  for _, e in ipairs(W.NAV) do
    if e.key then W.PaintNav(e.key) end
  end
end

--- The tab-level painter, kept for the callers that think in tabs: a tab
--- id repaints the nav entries that belong to it.
function W.PaintTab(id)
  if id == "touchstone" then
    W.PaintNav("home")
    W.PaintNav("upgrades")
    W.PaintNav("radar")
    W.PaintNav("log")
    W.PaintNav("options")
  else
    W.PaintNav(id)
  end
  return true
end

--- The window could not be built: say so ONCE, in chat, at the failure.
--- _Ensure is retried by every open, so without the latch the line would
--- repeat all session; the standing state lives in W._error, which
--- /mp status prints (Core.lua) for every look after this one. A failed
--- window is otherwise silent — the pack runs, the slash answers, and
--- nothing anywhere says the house was never built.
local function announceWindowError()
  if W._errorAnnounced then return end
  W._errorAnnounced = true
  if type(pkg.Print) == "function" then
    pkg.Print("the pack window could not be built: " .. tostring(W._error)
      .. " (/mp status carries the state)")
  end
end

--- The window build itself, run only through W._Ensure's guard below.
local function buildWindow()
  if type(CreateFrame) ~= "function" then
    W._error = "CreateFrame is not available on this client"
    announceWindowError()
    return nil
  end
  local parent = (type(UIParent) == "table") and UIParent or nil
  local f = newFrame("Frame", W.NAME, parent, "BackdropTemplate")
  if not f then
    W._error = "CreateFrame refused the window frame"
    announceWindowError()
    return nil
  end
  -- W.frame is NOT assigned here (audit round 2, B4): it is cached only at
  -- the end of this build, so a build that fails midway leaves nothing
  -- cached and the next open retries the whole build. The frame IS named
  -- as the in-progress build, so a re-entrant _Ensure from inside the
  -- build (a tab renderer reaching the window mid-build) is handed this
  -- frame instead of starting a second, recursive build.
  W._inProgress = f
  -- Hidden at birth (H-3, the B5 popup precedent): a frame is BORN
  -- shown, so without this a throw anywhere below would leave a
  -- visible half-built window standing, and the retry would create a
  -- second frame under the same global name. The build's last step
  -- hides the finished frame anyway, and W.Open shows it — nothing in
  -- the build needs the frame shown while it is being built.
  call(f, "Hide")
  call(f, "SetSize", W.WIDTH, W.HEIGHT)
  call(f, "SetFrameStrata", "DIALOG")
  -- ── The window frame does NOT take clicks (card t_cdee6bb6) ─────────────
  -- It used to: `EnableMouse(true)` here, while the window sits in DIALOG and
  -- the hosted Touchstone body sits in MEDIUM. Mouse hit-testing follows the
  -- same order as painting — strata first, then level — so this frame was ABOVE
  -- the body for input as well and took every click over it. The body's own
  -- controls (its Upgrades / Log / Settings strip, its panel buttons) were
  -- present, wired and correct, and never reached; the OUTER tabs worked
  -- because they are children of this frame, in the same DIALOG strata.
  --
  -- Nothing is lost by turning it off: dragging lives on the sidebar
  -- (`side:EnableMouse(true)` + RegisterForDrag, below), the nav entries
  -- and the close button are their own buttons, and the "do not click through to the
  -- world" duty moves DOWN to the fill, which is the only frame that should
  -- own empty window space. See W.bg, below.
  call(f, "EnableMouse", false)
  call(f, "SetClampedToScreen", true)
  call(f, "SetMovable", true)
  call(f, "SetToplevel", true)
  -- ── The fill has its own frame, UNDER everything (card t_5d0cc41a) ───────
  -- This window frame used to carry the opaque backdrop itself, in DIALOG. A
  -- body reparented into the window keeps its OWN strata (StatForgeMainFrame is
  -- MEDIUM, see AttachTouchstone), and strata beats frame level outright, so
  -- the fill drew OVER the entire Touchstone body. No covering-frame detector
  -- could see it: the culprit is an ancestor, and an ancestor is excluded from
  -- "what draws over me" by definition.
  --
  -- So the fill moves here and the ordering becomes STRUCTURE, not a per-tab
  -- fix:   fill (BACKGROUND) < content (MEDIUM) < chrome (DIALOG).
  -- Any future reparented body at MEDIUM is correct without its own strata
  -- hack, which is the point of fixing the class instead of the instance.
  --
  -- The three properties that make it safe:
  --   * SetAllPoints(window): exactly the window's area, nothing more;
  --   * EnableMouse(true): the fill is where the "do not click through to the
  --     world" duty now lives. It is the LOWEST layer, so content (MEDIUM) and
  --     chrome (DIALOG) still win the hit test over it;
  --   * a level at or below the window's, so on a client that also orders by
  --     level inside a strata the fill still loses.
  --
  -- The colour is the theme's windowBg (the body's brand bg, ours for alpha):
  -- one palette, and the fill is still opaque so the interior never goes
  -- see-through over live terrain (AC-N7).
  local bg = newFrame("Frame", W.NAME .. "Background", f, "BackdropTemplate")
  if type(bg) == "table" then
    W.bg = bg
    call(bg, "SetAllPoints", f)
    call(bg, "SetFrameStrata", "BACKGROUND")
    call(bg, "EnableMouse", true)
    local okLevel, winLevel = call(f, "GetFrameLevel")
    if okLevel and type(winLevel) == "number" then
      call(bg, "SetFrameLevel", math.max(1, winLevel - 1))
    end
    -- THE ROUNDED FILL (Phase 3 fix): nine textures sliced from the shipped
    -- panel-fill art, tinted the window's bg colour, so the fill's
    -- silhouette follows the ring's curve. A flat backdrop fill is a
    -- SQUARE — its corners poked past the ring's rounded corners in game
    -- (the owner's v0.3.22-beta screenshots). If the art cannot be
    -- resolved, the flat fill stands instead.
    local fillDrawn = false
    -- A nil path is not cached or drawn (audit round 2, B4): the guarded
    -- helper answers nil when the host cannot resolve the art, and the
    -- flat fill below stands instead.
    --
    -- A NON-EMPTY path is not proof either (.84c): the vendored body is
    -- loaded even with the Touchstone module off, and its AssetPath then
    -- answers from its own default root — the standalone addon's folder,
    -- which is not installed. The slices draw as nothing, fillDrawn was
    -- set anyway, and the flat fill never stood: the see-through window
    -- the owner photographed on 2026-12-07. So the slices are taken only
    -- for a path under the root THIS PACK claimed (pkg.assetRoot, recorded
    -- by Modules.lua's claimPresentation when it claimed it), the creation
    -- is guarded, and fillDrawn is set only when all nine pieces exist.
    -- Every other shape — no claim, a foreign path, a failed creation —
    -- falls through to the flat fill below.
    local fillPath = nil
    if type(T.AssetPath) == "function" then
      local okPath, p = pcall(T.AssetPath, "panel-fill.tga")
      if okPath and type(p) == "string" and p ~= "" then fillPath = p end
    end
    local claimedRoot = nil
    if type(pkg.assetRoot) == "string" and pkg.assetRoot ~= "" then
      claimedRoot = pkg.assetRoot
    end
    if fillPath and claimedRoot
      and fillPath:sub(1, #claimedRoot) == claimedRoot
      and type(bg.CreateTexture) == "function" then
      local path = fillPath
      local T3, CORNER = 1 / 3, T.size.artCorner
      local fr, fg, fb, fa = T.R("windowBg")
      local pieces = {}
      local function fpiece(coords, point, relPoint, x, y, w, h,
                            point2, relPoint2, x2, y2)
        local t = bg:CreateTexture(nil, "BACKGROUND")
        t:SetTexture(path)
        t:SetTexCoord(coords[1], coords[2], coords[3], coords[4])
        t:SetVertexColor(fr, fg, fb, fa or 1)
        if w then t:SetSize(w, h) end
        t:SetPoint(point, bg, relPoint, x, y)
        if point2 then t:SetPoint(point2, bg, relPoint2, x2, y2) end
        pieces[#pieces + 1] = t
        return t
      end
      local okFill = pcall(function()
        fpiece({ 0, T3, 0, T3 }, "TOPLEFT", "TOPLEFT", 0, 0, CORNER, CORNER)
        fpiece({ 2 * T3, 1, 0, T3 }, "TOPRIGHT", "TOPRIGHT", 0, 0, CORNER, CORNER)
        fpiece({ 0, T3, 2 * T3, 1 }, "BOTTOMLEFT", "BOTTOMLEFT", 0, 0, CORNER, CORNER)
        fpiece({ 2 * T3, 1, 2 * T3, 1 }, "BOTTOMRIGHT", "BOTTOMRIGHT", 0, 0, CORNER, CORNER)
        fpiece({ T3, 2 * T3, 0, T3 }, "TOPLEFT", "TOPLEFT", CORNER, 0, nil, nil,
          "TOPRIGHT", "TOPRIGHT", -CORNER, 0):SetHeight(CORNER)
        fpiece({ T3, 2 * T3, 2 * T3, 1 }, "BOTTOMLEFT", "BOTTOMLEFT", CORNER, 0, nil, nil,
          "BOTTOMRIGHT", "BOTTOMRIGHT", -CORNER, 0):SetHeight(CORNER)
        fpiece({ 0, T3, T3, 2 * T3 }, "TOPLEFT", "TOPLEFT", 0, -CORNER, nil, nil,
          "BOTTOMLEFT", "BOTTOMLEFT", 0, CORNER):SetWidth(CORNER)
        fpiece({ 2 * T3, 1, T3, 2 * T3 }, "TOPRIGHT", "TOPRIGHT", 0, -CORNER, nil, nil,
          "BOTTOMRIGHT", "BOTTOMRIGHT", 0, CORNER):SetWidth(CORNER)
        fpiece({ T3, 2 * T3, T3, 2 * T3 }, "TOPLEFT", "TOPLEFT", CORNER, -CORNER,
          nil, nil, "BOTTOMRIGHT", "BOTTOMRIGHT", -CORNER, CORNER)
      end)
      if okFill and #pieces == 9 then
        W.bgFill = pieces
        fillDrawn = true
      end
    end
    if not fillDrawn then T.FillBackdrop(bg, "windowBg", {}) end
  end

  -- Phase 2 groundwork: the client's own dialog border, when this client
  -- carries it. The theme's probe decides BEFORE anything draws (see
  -- Theme.lua's T.art): resolved, the frame takes a border-only backdrop
  -- with the resolved edge file — the same shape the hairline fallback
  -- below already uses, so the fill stays W.bg's and nothing about the
  -- strata story changes — and the shipped ring never draws. Unresolved,
  -- the ring and its hairline stand exactly as they were: the fallback
  -- is the current art, untouched.
  local ringDrawn = false
  local artBorderId = (type(T.ArtFile) == "function")
    and T.ArtFile("frameBorder") or nil
  if artBorderId and type(f.SetBackdrop) == "function" then
    local spec = type(T.art) == "table" and T.art.frameBorder or nil
    call(f, "SetBackdrop", {
      edgeFile = artBorderId,
      tile = false, edgeSize = (spec and spec.edge) or 32,
      insets = T.inset.edge,
    })
    local r, g, b, a = T.R("cardLine")
    call(f, "SetBackdropBorderColor", r, g, b, a)
    W.frameArtBorder = artBorderId
    ringDrawn = true
  end

  -- The .84c gate, shared by the ring and the sidebar below (H-2): an
  -- asset path counts only when it resolves AND sits under the root
  -- THIS PACK claimed (pkg.assetRoot, recorded by Modules.lua's
  -- claimPresentation when it claimed it). With Touchstone off no
  -- claim ever runs, and the vendored default answers from the
  -- standalone addon's folder — a perfectly non-empty path to art that
  -- is not there. An ungated reader draws slices of nothing, marks
  -- itself drawn, and its fallback never stands: that was the fill's
  -- see-through window (.84c), and the ring and the sidebar carried
  -- the same shape until H-2 put them behind this gate too.
  local function claimedAssetPath(name)
    if type(T.AssetPath) ~= "function" then return nil end
    local okP, p = pcall(T.AssetPath, name)
    if not okP or type(p) ~= "string" or p == "" then return nil end
    if type(pkg.assetRoot) ~= "string" or pkg.assetRoot == "" then
      return nil
    end
    if p:sub(1, #pkg.assetRoot) ~= pkg.assetRoot then return nil end
    return p
  end

  -- The chrome frame's border (Concept A Phase 3): a rounded, gold-trimmed
  -- ring drawn as eight textures sliced from the shipped panel-edge art —
  -- the card borders' mechanism, adopted after the backdrop's edge tiling
  -- shredded a ring texture on the cards (v0.3.20-beta). The frame keeps NO
  -- fill: the fill is W.bg above; a bgFile here would sit in DIALOG, above
  -- every hosted body, which is exactly the defect t_5d0cc41a fixed. If the
  -- art cannot be resolved, the old hairline backdrop stands instead.
  local ringPath = (not ringDrawn) and claimedAssetPath("panel-edge.tga")
    or nil
  if ringPath and type(f.CreateTexture) == "function" then
    local path = ringPath
    local T3, CORNER = 1 / 3, T.size.artCorner
    local r, g, b = T.R("cardLine")
    local pieces = {}
    local function piece(coords, point, relPoint, x, y, w, h, point2, relPoint2, x2, y2)
      local t = f:CreateTexture(nil, "BORDER")
      t:SetTexture(path)
      t:SetTexCoord(coords[1], coords[2], coords[3], coords[4])
      t:SetVertexColor(r, g, b, 1)
      if w then t:SetSize(w, h) end
      t:SetPoint(point, f, relPoint, x, y)
      if point2 then t:SetPoint(point2, f, relPoint2, x2, y2) end
      pieces[#pieces + 1] = t
      return t
    end
    -- Creation is guarded and counted, like the fill's (H-2): the ring
    -- counts as drawn only when every piece of BOTH rules exists — a
    -- throw midway leaves ringDrawn false and the hairline stands.
    local okOuter = pcall(function()
      piece({ 0, T3, 0, T3 }, "TOPLEFT", "TOPLEFT", 0, 0, CORNER, CORNER)
      piece({ 2 * T3, 1, 0, T3 }, "TOPRIGHT", "TOPRIGHT", 0, 0, CORNER, CORNER)
      piece({ 0, T3, 2 * T3, 1 }, "BOTTOMLEFT", "BOTTOMLEFT", 0, 0, CORNER, CORNER)
      piece({ 2 * T3, 1, 2 * T3, 1 }, "BOTTOMRIGHT", "BOTTOMRIGHT", 0, 0, CORNER, CORNER)
      piece({ T3, 2 * T3, 0, T3 }, "TOPLEFT", "TOPLEFT", CORNER, 0, nil, nil,
        "TOPRIGHT", "TOPRIGHT", -CORNER, 0):SetHeight(CORNER)
      piece({ T3, 2 * T3, 2 * T3, 1 }, "BOTTOMLEFT", "BOTTOMLEFT", CORNER, 0, nil, nil,
        "BOTTOMRIGHT", "BOTTOMRIGHT", -CORNER, 0):SetHeight(CORNER)
      piece({ 0, T3, T3, 2 * T3 }, "TOPLEFT", "TOPLEFT", 0, -CORNER, nil, nil,
        "BOTTOMLEFT", "BOTTOMLEFT", 0, CORNER):SetWidth(CORNER)
      piece({ 2 * T3, 1, T3, 2 * T3 }, "TOPRIGHT", "TOPRIGHT", 0, -CORNER, nil, nil,
        "BOTTOMRIGHT", "BOTTOMRIGHT", 0, CORNER):SetWidth(CORNER)
    end)
    -- The inner hairline (the owner's pick, Phase 3 fix): the same ring,
    -- inset by T.size.ringInset and dimmed to T.alpha.ringInner — a
    -- double-rule frame.
    local inner = {}
    local RI = T.size.ringInset
    local function ipiece(coords, point, relPoint, x, y, w, h,
                          point2, relPoint2, x2, y2)
      local t = f:CreateTexture(nil, "BORDER")
      t:SetTexture(path)
      t:SetTexCoord(coords[1], coords[2], coords[3], coords[4])
      t:SetVertexColor(r, g, b, T.alpha.ringInner)
      if w then t:SetSize(w, h) end
      t:SetPoint(point, f, relPoint, x, y)
      if point2 then t:SetPoint(point2, f, relPoint2, x2, y2) end
      inner[#inner + 1] = t
      return t
    end
    local okInner = pcall(function()
      ipiece({ 0, T3, 0, T3 }, "TOPLEFT", "TOPLEFT", RI, -RI, CORNER, CORNER)
      ipiece({ 2 * T3, 1, 0, T3 }, "TOPRIGHT", "TOPRIGHT", -RI, -RI, CORNER, CORNER)
      ipiece({ 0, T3, 2 * T3, 1 }, "BOTTOMLEFT", "BOTTOMLEFT", RI, RI, CORNER, CORNER)
      ipiece({ 2 * T3, 1, 2 * T3, 1 }, "BOTTOMRIGHT", "BOTTOMRIGHT", -RI, RI, CORNER, CORNER)
      ipiece({ T3, 2 * T3, 0, T3 }, "TOPLEFT", "TOPLEFT", RI + CORNER, -RI, nil, nil,
        "TOPRIGHT", "TOPRIGHT", -RI - CORNER, -RI):SetHeight(CORNER)
      ipiece({ T3, 2 * T3, 2 * T3, 1 }, "BOTTOMLEFT", "BOTTOMLEFT", RI + CORNER, RI, nil, nil,
        "BOTTOMRIGHT", "BOTTOMRIGHT", -RI - CORNER, RI):SetHeight(CORNER)
      ipiece({ 0, T3, T3, 2 * T3 }, "TOPLEFT", "TOPLEFT", RI, -RI - CORNER, nil, nil,
        "BOTTOMLEFT", "BOTTOMLEFT", RI, RI + CORNER):SetWidth(CORNER)
      ipiece({ 2 * T3, 1, T3, 2 * T3 }, "TOPRIGHT", "TOPRIGHT", -RI, -RI - CORNER, nil, nil,
        "BOTTOMRIGHT", "BOTTOMRIGHT", -RI, RI + CORNER):SetWidth(CORNER)
    end)
    if okOuter and okInner and #pieces == 8 and #inner == 8 then
      W.frameRing = pieces
      W.frameRingInner = inner
      ringDrawn = true
    end
  end
  if not ringDrawn and type(f.SetBackdrop) == "function" then
    call(f, "SetBackdrop", {
      edgeFile = T.tex.edge,
      tile = false, edgeSize = T.size.windowEdge,
      insets = T.inset.edge,
    })
    local r, g, b, a = T.R("hairline")
    call(f, "SetBackdropBorderColor", r, g, b, a)
  end

  -- Phase 5 Hearth & Walnut Lodge finish (pack-owned Media/*.tga, works
  -- whether Touchstone is on or off): tiled saddle-leather field, curled
  -- antique-brass corners, top-left overlapping Hearth Medallion crest, and
  -- carved top-center brass name plaque.
  if type(W.bg) == "table" and type(T.Tile) == "function" then
    W.lodgeBgTile = T.Tile(W.bg, "leather-tile.tga", 128, 128, {
      layer = "BACKGROUND", sublevel = 2, alpha = T.alpha.tileLeather,
    })
  end
  if type(T.FiligreeCorners) == "function" then
    W.lodgeCorners = T.FiligreeCorners(f, "brassEdge", 18)
  end
  do
    local okLvl, baseLvl = call(f, "GetFrameLevel")
    local topLvl = (okLvl and type(baseLvl) == "number") and baseLvl or 10

    -- Overlapping top-left Hearth Medallion crest (breaks cleanly over corner)
    local crest = newFrame("Frame", nil, f)
    if type(crest) == "table" and type(crest.CreateTexture) == "function" then
      call(crest, "SetSize", 48, 48)
      call(crest, "SetPoint", "TOPLEFT", f, "TOPLEFT", -22, 18)
      call(crest, "SetFrameLevel", topLvl + 25)
      local okTex, ctex = pcall(crest.CreateTexture, crest, nil, "OVERLAY")
      if okTex and type(ctex) == "table" and type(T.MediaPath) == "function" then
        call(ctex, "SetAllPoints", crest)
        call(ctex, "SetTexture", T.MediaPath("crest.tga"))
        crest.texture = ctex
      end
      W.crest = crest
    end

    -- Carved top-center walnut & brass name plaque straddling the top edge
    local plaque = newFrame("Frame", nil, f)
    if type(plaque) == "table" and type(plaque.CreateTexture) == "function" then
      call(plaque, "SetSize", 200, 28)
      call(plaque, "SetPoint", "CENTER", f, "TOP", 0, 2)
      call(plaque, "SetFrameLevel", topLvl + 24)
      local okBg, pbg = pcall(plaque.CreateTexture, plaque, nil, "ARTWORK")
      if okBg and type(pbg) == "table" and type(T.MediaPath) == "function" then
        call(pbg, "SetAllPoints", plaque)
        call(pbg, "SetTexture", T.MediaPath("plaque-bg.tga"))
        plaque.bg = pbg
      end
      local pfs = newFontString(plaque, T.font.heading)
      if type(pfs) == "table" then
        call(pfs, "SetPoint", "CENTER", plaque, "CENTER", 0, 0)
        call(pfs, "SetText", "MightiePack")
        local pr, pg, pb, pa = T.R("hearthCream")
        call(pfs, "SetTextColor", pr, pg, pb, pa)
        if type(T.TextShadow) == "function" then T.TextShadow(pfs, true) end
        local SFp = rawget(_G, "StatForge")
        if type(SFp) == "table" and type(SFp.ApplyHeadingFont) == "function" then
          pcall(SFp.ApplyHeadingFont, pfs)
        end
        plaque.label = pfs
      end
      W.plaque = plaque
    end
  end
  local left, top = W.SavedPosition()
  if left and top then
    -- The saved values are GetLeft()/GetTop(): screen coordinates measured
    -- from the screen's BOTTOM-left. The restore must anchor against the
    -- parent's BOTTOMLEFT to replay them — against TOPLEFT the same numbers
    -- read as an offset down from the top edge and the window lands in a
    -- different spot than the one it was dragged to.
    call(f, "SetPoint", "TOPLEFT", parent or nil, "BOTTOMLEFT", left, top)
  elseif type(parent) == "table" then
    call(f, "SetPoint", "CENTER", parent, "CENTER", 0, 0)
  else
    call(f, "SetPoint", "CENTER", nil, "CENTER", 0, 0)
  end
  call(f, "SetScript", "OnHide", function()
    if type(W.onHide) == "table" then
      for _, fn in ipairs(W.onHide) do pcall(fn) end
    end
  end)

  -- Nine-slice art, tinted: the mechanism the window fill and the frame
  -- ring above already use, factored for the sidebar's two skins (its
  -- wood fill and its brass edge). Returns the pieces, or nil when the
  -- art cannot be resolved — the caller then falls back to a flat fill.
  local function slice9(host, path, layer, r, g, b, a, withCentre)
    if type(host) ~= "table" or type(host.CreateTexture) ~= "function" then
      return nil
    end
    local T3, CORNER = 1 / 3, T.size.artCorner
    local pieces = {}
    local function piece(coords, point, relPoint, x, y, w, h,
                         point2, relPoint2, x2, y2)
      local t = host:CreateTexture(nil, layer)
      t:SetTexture(path)
      t:SetTexCoord(coords[1], coords[2], coords[3], coords[4])
      t:SetVertexColor(r, g, b, a or 1)
      if w then t:SetSize(w, h) end
      t:SetPoint(point, host, relPoint, x, y)
      if point2 then t:SetPoint(point2, host, relPoint2, x2, y2) end
      pieces[#pieces + 1] = t
      return t
    end
    piece({ 0, T3, 0, T3 }, "TOPLEFT", "TOPLEFT", 0, 0, CORNER, CORNER)
    piece({ 2 * T3, 1, 0, T3 }, "TOPRIGHT", "TOPRIGHT", 0, 0, CORNER, CORNER)
    piece({ 0, T3, 2 * T3, 1 }, "BOTTOMLEFT", "BOTTOMLEFT", 0, 0, CORNER, CORNER)
    piece({ 2 * T3, 1, 2 * T3, 1 }, "BOTTOMRIGHT", "BOTTOMRIGHT", 0, 0, CORNER, CORNER)
    piece({ T3, 2 * T3, 0, T3 }, "TOPLEFT", "TOPLEFT", CORNER, 0, nil, nil,
      "TOPRIGHT", "TOPRIGHT", -CORNER, 0):SetHeight(CORNER)
    piece({ T3, 2 * T3, 2 * T3, 1 }, "BOTTOMLEFT", "BOTTOMLEFT", CORNER, 0, nil, nil,
      "BOTTOMRIGHT", "BOTTOMRIGHT", -CORNER, 0):SetHeight(CORNER)
    piece({ 0, T3, T3, 2 * T3 }, "TOPLEFT", "TOPLEFT", 0, -CORNER, nil, nil,
      "BOTTOMLEFT", "BOTTOMLEFT", 0, CORNER):SetWidth(CORNER)
    piece({ 2 * T3, 1, T3, 2 * T3 }, "TOPRIGHT", "TOPRIGHT", 0, -CORNER, nil, nil,
      "BOTTOMRIGHT", "BOTTOMRIGHT", 0, CORNER):SetWidth(CORNER)
    if withCentre then
      piece({ T3, 2 * T3, T3, 2 * T3 }, "TOPLEFT", "TOPLEFT", CORNER, -CORNER,
        nil, nil, "BOTTOMRIGHT", "BOTTOMRIGHT", -CORNER, CORNER)
    end
    return pieces
  end

  -- ── The sidebar ──────────────────────────────────────────────────────────
  -- The pack's furniture, down the left: the brand at its head, the
  -- grouped navigation under it, and Report a bug with Pack Settings
  -- at its foot. It replaces the title band AND the tab
  -- strip (the warm overhaul, Dec 2, 2026): there is no band across the
  -- top any more, so the content's own heading leads the content. The
  -- sidebar is also the drag handle — the surface that names the pack
  -- is the surface that moves it.
  --
  -- Its skin is DRAWN, not backdropped, for the reason the band's was:
  -- the sidebar spans the window's full height at its left edge, and a
  -- flat square fill's corners would poke past the frame ring's rounded
  -- corners (the owner's v0.3.23-beta "square ears" on the old band).
  -- So the wood fill and the brass edge are nine-slice art tinted from
  -- the theme; the flat fill stands if the art cannot be resolved. The
  -- frame sits at the fill's level — below the window frame's own — so
  -- the ring draws over its outer edge, the same ordering W.bg's level
  -- already guarantees for the field (card t_5d0cc41a).
  local side = newFrame("Frame", nil, f, "BackdropTemplate")
    or newFrame("Frame", nil, f)
  W.sidebar = side
  if type(side) == "table" then
    call(side, "SetPoint", "TOPLEFT", f, "TOPLEFT", T.space.sm, -T.space.sm)
    call(side, "SetPoint", "BOTTOMLEFT", f, "BOTTOMLEFT", T.space.sm, T.space.sm)
    call(side, "SetWidth", T.size.sidebarW - T.space.md)
    local okSideLevel, winLevel = call(f, "GetFrameLevel")
    if okSideLevel and type(winLevel) == "number" then
      call(side, "SetFrameLevel", math.max(1, winLevel - 1))
    end
    call(side, "EnableMouse", true)
    if type(side.RegisterForDrag) == "function" then
      pcall(side.RegisterForDrag, side, "LeftButton")
      pcall(side.SetScript, side, "OnDragStart", function()
        if type(f.StartMoving) == "function" then pcall(f.StartMoving, f) end
      end)
      pcall(side.SetScript, side, "OnDragStop", function()
        -- Save the position ONLY here: a drag is the one event that moves it.
        if type(f.StopMovingOrSizing) == "function" then
          pcall(f.StopMovingOrSizing, f)
        end
        W.SavePosition()
      end)
    end
    local sideDrawn = false
    -- Phase 2 groundwork: the client's dialog-panel fill as the sidebar's
    -- skin, when this client carries it (the theme's probe decides). The
    -- brass slice9 edge still frames it — the slot is the backdrop, not
    -- the furniture's trim. Unresolved, the shipped wood fill below
    -- stands exactly as it was.
    local sideArtId = (type(T.ArtFile) == "function")
      and T.ArtFile("sidebarBg") or nil
    if sideArtId and type(side.SetBackdrop) == "function" then
      call(side, "SetBackdrop", {
        bgFile = sideArtId, tile = true, tileSize = 32,
        insets = T.inset.zero,
      })
      local wr, wg, wb, wa = T.R("white")
      call(side, "SetBackdropColor", wr, wg, wb, wa)
      W.sidebarArt = sideArtId
      local edgePath = claimedAssetPath("panel-edge.tga")
      if edgePath then
        local er, eg, eb = T.R("cardLine")
        local okEdge, edge = pcall(slice9, side, edgePath, "BORDER",
          er, eg, eb, 1, false)
        if okEdge and type(edge) == "table" and #edge == 8 then
          W.sidebarEdge = edge
        end
      end
      sideDrawn = true
    end
    if not sideDrawn then
      local sr, sg, sb, sa = T.R("sidebarBg")
      local fillPath = claimedAssetPath("panel-fill.tga")
      local fill = nil
      if fillPath then
        local okFill, res = pcall(slice9, side, fillPath, "BACKGROUND",
          sr, sg, sb, sa, true)
        if okFill and type(res) == "table" and #res == 9 then
          fill = res
        end
      end
      if fill then
        W.sidebarFill = fill
        local er, eg, eb = T.R("cardLine")
        local edgePath = claimedAssetPath("panel-edge.tga")
        if edgePath then
          local okEdge, edge = pcall(slice9, side, edgePath, "BORDER",
            er, eg, eb, 1, false)
          if okEdge and type(edge) == "table" and #edge == 8 then
            W.sidebarEdge = edge
          end
        end
        sideDrawn = true
      end
    end
    if not sideDrawn then T.FillBackdrop(side, "sidebarBg", { edge = "cardLine" }) end
    if type(T.Tile) == "function" then
      W.lodgeSidebarTile = T.Tile(side, "wood-tile.tga", 128, 128, {
        layer = "BACKGROUND", sublevel = 2, alpha = T.alpha.tileWood,
      })
    end
  end

  -- ── The brand block: the pack's name and version, at the sidebar's head ──
  local title = newFontString(side, T.font.display)
  W.title = title
  if type(title) == "table" then
    call(title, "SetPoint", "TOPLEFT", side, "TOPLEFT", T.space.md, -T.space.md)
    local r, g, b, a = T.R("text")
    call(title, "SetTextColor", r, g, b, a)
    if type(T.TextShadow) == "function" then T.TextShadow(title, true) end
    call(title, "SetText", "MightiePack")
    -- The heading serif (Concept A Phase 4): the pack title takes the
    -- shipped serif when the Touchstone body has loaded it; the client
    -- font stands otherwise.
    local SFg = rawget(_G, "StatForge")
    if type(SFg) == "table" and type(SFg.ApplyHeadingFont) == "function" then
      pcall(SFg.ApplyHeadingFont, title)
    end
  end

  -- The version is secondary: dim, small, beside the name rather than in it, so
  -- the name reads as a name.
  -- One rule, two surfaces: the label is Core.lua's pkg.VersionLabel — the same
  -- function the Options footer calls. A version gets one "v", `dev` gets none.
  -- This file used to own a local copy of that rule, so the header and the
  -- footer could (and did) disagree on a dev build (card t_60042e97).
  local label = nil
  if type(pkg.PackVersion) == "function" and type(pkg.VersionLabel) == "function" then
    local okV, v = pcall(pkg.PackVersion)
    if okV then label = pkg.VersionLabel(v) end
  end
  if type(title) == "table" and label then
    local version = newFontString(side, T.font.small)
    W.version = version
    if type(version) == "table" then
      -- The version gets the whole sidebar width UNDER the name (Dec 10,
      -- 2026). Beside the name it had roughly eight characters of room —
      -- enough for `v0.3.35-beta` and nothing else — so a dev stamp like
      -- `v0.4.1-dev.ac1e1ca` was clipped to `v0.4.1-…` and the build could
      -- not be read off a screenshot. The brand block already reserves a
      -- line's clearance between the name and the first group label, so
      -- the label uses it: same anchor chain, same left edge, same right
      -- pad, one line down.
      call(version, "SetPoint", "TOPLEFT", title, "BOTTOMLEFT", 0, 0)
      -- The label's right pad (Dec 6, 2026): a long beta string ran to
      -- the sidebar's right edge and touched it in game. The anchor
      -- beside the name stands; this second point bounds the label's
      -- right edge one theme inset inside the sidebar — the same
      -- two-point idiom the Pack Settings footer draws with — so the
      -- label keeps its room at the edge whatever the string's length.
      call(version, "SetPoint", "RIGHT", side, "RIGHT", -T.space.md, 0)
      call(version, "SetJustifyH", "LEFT")
      -- One line, always (Dec 7, 2026): a lettered beta string broke at
      -- its hyphen inside the bounded width and stacked onto two lines
      -- beside the name. Word wrap off — the label can never wrap.
      call(version, "SetWordWrap", false)
      local r, g, b, a = T.R("textMuted")
      call(version, "SetTextColor", r, g, b, a)
      call(version, "SetText", label)
      -- The version is SET at the theme's smaller size, not left at its
      -- font object's own: the name takes the heading serif at size + 2,
      -- and at the small font's native size the pair ran to the sidebar's
      -- right edge (Jeremy's v0.3.35-beta screenshots). The font object
      -- and the anchor beside the name are unchanged — only the set size.
      T.SetFont(version, T.size.versionSize)
    end
  end

  -- No status line (Phase 1): the dot-and-sentence that sat here repeated
  -- the verdict counts, and the summary strip repeated them back. The
  -- counts live on the Touchstone body's tiles now, stated once. The
  -- navigation starts directly under the brand.

  -- The close button floats over the content column's top-right corner
  -- (the band that used to carry it is gone). Its level is raised above
  -- the hosts, so a hosted panel filling its host can never take its
  -- clicks — the same +N level trick the nav buttons use.
  -- The template button, by choice (Phase 2 fix pass): the groundwork
  -- build probed the toast close glyph by ID and it rendered as a pale
  -- blue X in a light box, so the slot is closed — the shipped template
  -- (the red X in the brass square) is the button, and Theme's art
  -- table records the choice for /mp texcheck to report honestly.
  local close = newFrame("Button", nil, f, "UIPanelCloseButton") or newFrame("Button", nil, f)
  if type(close) == "table" then
    call(close, "ClearAllPoints")
    call(close, "SetPoint", "TOPRIGHT", f, "TOPRIGHT", -T.space.sm, -T.space.sm)
    local okCloseLevel, closeBase = call(f, "GetFrameLevel")
    if okCloseLevel and type(closeBase) == "number" then
      call(close, "SetFrameLevel", closeBase + 20)
    end
    -- The template brings its own art. Only a client that refused the template
    -- needs the fallback, and even that draws from the theme's texture list.
    -- The test is the texture the button actually HAS (audit round 2, V-F):
    -- GetNormalTexture exists as a method on every button, template or not,
    -- so testing the method's existence never fired the fallback on a client
    -- whose template came back bare. A bare button also gets the fallback's
    -- size from the theme, since the template's 32px never arrived either.
    local okTex, normalTex = call(close, "GetNormalTexture")
    if (not okTex or normalTex == nil) and type(close.SetNormalTexture) == "function" then
      call(close, "SetNormalTexture", T.tex.close)
      call(close, "SetSize", T.size.closeBtn, T.size.closeBtn)
    end
    call(close, "SetScript", "OnClick", function() W.Close() end)
    W.close = close
  end

  -- ── The navigation ───────────────────────────────────────────────────────
  -- The entries are the sidebar's rows: a plate, a left-aligned label,
  -- and the current entry's brass accent bar inside its left edge. They
  -- stack in W.NAV's order under their group labels (TOUCHSTONE, then
  -- FORAGER). The TOUCHSTONE entries switch the vendored body's PAGE
  -- (W.SelectNav, through the seam's page route); Lookup and Pack
  -- Settings switch the window's tab. Pack Settings is anchored to the
  -- sidebar's FOOT rather than stacked — it is the house's own room, not
  -- a module — with Report a bug directly above it, the foot pair the
  -- design mock settles. W.tabButtons keeps the three TAB ids mapped
  -- onto their entries for the callers that think in tabs.
  W.navButtons = {}
  W.groupLabels = {}
  local function navButton(key, foot)
    local e = W.NAV_BY_KEY[key]
    local btn = newFrame("Button", nil, side, "BackdropTemplate")
      or newFrame("Button", nil, side)
    if type(btn) ~= "table" then return nil end
    call(btn, "SetHeight", T.size.tabH)
    if foot then
      call(btn, "SetPoint", "BOTTOMLEFT", side, "BOTTOMLEFT", T.space.sm, T.space.sm)
      call(btn, "SetPoint", "BOTTOMRIGHT", side, "BOTTOMRIGHT", -T.space.sm, T.space.sm)
    end
    call(btn, "EnableMouse", true)
    -- A nav plate: a fill PLUS the hairline it is judged by, so T.Fill
    -- takes the edge — the fill then starts exactly where the border
    -- ends and the plate has no transparent ring of its own
    -- (card t_07f778ca).
    T.FillBackdrop(btn, "tabOff", { edge = "hairline" })
    -- Above the sidebar's skin, so nothing in the sidebar can draw over
    -- the row and take its clicks (card t_ea66cd84).
    local okLevel, sideLevel = call(side, "GetFrameLevel")
    if okLevel and type(sideLevel) == "number" then
      call(btn, "SetFrameLevel", sideLevel + 5)
    end
    local fs = newFontString(btn, T.font.heading)
    if type(fs) == "table" then
      call(fs, "SetText", e and e.label or key)
      call(fs, "SetPoint", "LEFT", btn, "LEFT", T.space.md, 0)
      call(fs, "SetJustifyH", "LEFT")
      if type(T.TextShadow) == "function" then T.TextShadow(fs, false) end
    end
    btn.label = fs
    -- Phase 2: the current entry's glow — buildNavPlate does the work
    -- (the flat gold plate, by choice; PaintNav shows it for the
    -- current entry only). If this one build is refused, PaintNav's
    -- self-heal retries it on the next paint, so a refused build is no
    -- longer a session-long sentence.
    buildNavPlate(btn, false)
    -- The current entry's accent bar, inside the plate's left edge.
    local bar = swatch(btn, "tabUnder", T.size.underline, T.size.tabH)
    if type(bar) == "table" then
      btn.accent = bar
      call(bar, "SetPoint", "LEFT", btn, "LEFT", T.size.windowEdge, 0)
      call(bar, "Hide")
    end
    btn._hover = false
    btn.navKey = key
    call(btn, "SetScript", "OnEnter", function()
      btn._hover = true
      W.PaintNav(key)
    end)
    call(btn, "SetScript", "OnLeave", function()
      btn._hover = false
      W.PaintNav(key)
    end)
    call(btn, "SetScript", "OnClick", function()
      if e and e.page then
        W.SelectNav(key)
      else
        W.SelectTab(e and e.tab or key)
      end
    end)
    W.navButtons[key] = btn
    return btn
  end
  -- The groups stack under the brand; the foot pair is anchored, not stacked.
  W.navSeparators = {}
  local navY = -(T.space.md + T.space.xl)
  for _, e in ipairs(W.NAV) do
    if e.group then
      local fs = newFontString(side, T.font.small)
      if type(fs) == "table" then
        call(fs, "SetPoint", "TOPLEFT", side, "TOPLEFT", T.space.md, navY)
        local r, g, b, a = T.R("navGroupText")
        call(fs, "SetTextColor", r, g, b, a)
        if type(T.TextShadow) == "function" then T.TextShadow(fs, false) end
        call(fs, "SetText", e.group)
        W.groupLabels[e.group] = fs
      end
      navY = navY - (T.space.md + 2)
    elseif e.key ~= "settings" then
      local btn = navButton(e.key, false)
      if type(btn) == "table" then
        call(btn, "SetPoint", "TOPLEFT", side, "TOPLEFT", T.space.sm, navY)
        call(btn, "SetPoint", "TOPRIGHT", side, "TOPRIGHT", -T.space.sm, navY)
        if type(side.CreateTexture) == "function" and type(T.MediaPath) == "function" then
          local okS, sep = pcall(side.CreateTexture, side, nil, "ARTWORK")
          if okS and type(sep) == "table" then
            call(sep, "SetTexture", T.MediaPath("nav-sep.tga"))
            call(sep, "SetHeight", 2)
            call(sep, "SetPoint", "TOPLEFT", btn, "BOTTOMLEFT", T.space.xs, -T.space.xs / 2)
            call(sep, "SetPoint", "TOPRIGHT", btn, "BOTTOMRIGHT", -T.space.xs, -T.space.xs / 2)
            W.navSeparators[#W.navSeparators + 1] = sep
          end
        end
      end
      navY = navY - (T.size.tabH + T.space.sm)
    end
  end
  navButton("settings", true)
  -- Report a bug, directly above Pack Settings at the foot: the same form
  -- the /mpack bug slash and the Options panel's button open
  -- (pkg.OpenBugReport). A plain plate with a danger-coloured label — it
  -- is furniture, not navigation, so it carries no accent bar and no
  -- current state.
  local bug = newFrame("Button", nil, side, "BackdropTemplate")
    or newFrame("Button", nil, side)
  if type(bug) == "table" then
    W.bugButton = bug
    call(bug, "SetHeight", T.size.tabH)
    call(bug, "SetPoint", "BOTTOMLEFT", side, "BOTTOMLEFT",
      T.space.sm, T.space.sm + T.size.tabH + T.space.sm)
    call(bug, "SetPoint", "BOTTOMRIGHT", side, "BOTTOMRIGHT",
      -T.space.sm, T.space.sm + T.size.tabH + T.space.sm)
    call(bug, "EnableMouse", true)
    T.FillBackdrop(bug, "tabOff", { edge = "hairline" })
    local okLevel, sideLevel = call(side, "GetFrameLevel")
    if okLevel and type(sideLevel) == "number" then
      call(bug, "SetFrameLevel", sideLevel + 5)
    end
    local bfs = newFontString(bug, T.font.heading)
    if type(bfs) == "table" then
      call(bfs, "SetText", "Report a bug")
      call(bfs, "SetPoint", "LEFT", bug, "LEFT", T.space.md, 0)
      call(bfs, "SetJustifyH", "LEFT")
      local r, g, b, a = T.R("danger")
      call(bfs, "SetTextColor", r, g, b, a)
      -- The same shadow every other sidebar label takes (audit V4).
      if type(T.TextShadow) == "function" then T.TextShadow(bfs, false) end
    end
    bug.label = bfs
    bug._hover = false
    local function paintBug()
      if type(bug.SetBackdropColor) == "function" then
        local r, g, b, a = T.R(bug._hover and "tabHover" or "tabOff")
        call(bug, "SetBackdropColor", r, g, b, a)
      end
    end
    call(bug, "SetScript", "OnEnter", function() bug._hover = true paintBug() end)
    call(bug, "SetScript", "OnLeave", function() bug._hover = false paintBug() end)
    call(bug, "SetScript", "OnClick", function()
      if type(pkg.OpenBugReport) == "function" then
        pcall(pkg.OpenBugReport)
      elseif type(pkg.Print) == "function" then
        pkg.Print("the bug report form is unavailable (the BugReport module did not load)")
      end
    end)
  end
  -- The tab-id view of the same buttons, for the callers that think in tabs.
  W.tabButtons = {
    touchstone = W.navButtons.upgrades,
    forager = W.navButtons.forager,
    settings = W.navButtons.settings,
  }

  -- No summary strip (Phase 1): the strip that headed the Touchstone
  -- content here is retired with the sidebar line it duplicated. The
  -- counts live on the Touchstone body's own tiles, and every host takes
  -- the content column's full height, its own heading leading.

  -- One content host per tab, in the content column right of the
  -- sidebar. They are always created, so switching tabs is a Show/Hide
  -- of frames we own, never a frame creation mid-fight. Every host
  -- takes the column's full height, its own heading leading.
  W.hosts = {}
  for _, id in ipairs(W.TABS) do
    local host = newFrame("Frame", nil, f)
    -- A host the client refused is not cached (audit round 2, B4): a nil in
    -- this table would read as "built" to every later caller.
    if type(host) == "table" then
      call(host, "SetPoint", "TOPLEFT", f, "TOPLEFT",
        T.size.sidebarW + T.space.md, -T.space.md)
      call(host, "SetPoint", "BOTTOMRIGHT", f, "BOTTOMRIGHT", -T.space.md, T.space.md)
      call(host, "Hide")
      W.hosts[id] = host
    end
  end

  -- ESC closes the ONE window. StatForgeMainFrame is dropped from the list at
  -- attach time because hiding the content frame would leave this window open
  -- on an empty tab.
  if type(UISpecialFrames) == "table" then
    local found = false
    for _, name in ipairs(UISpecialFrames) do
      if name == W.NAME then found = true end
    end
    if not found then table.insert(UISpecialFrames, W.NAME) end
  end
  W.SelectTab(W.current or W.DEFAULT_TAB)
  call(f, "Hide")
  -- The build completed: only NOW is the frame cached (audit round 2, B4).
  W.frame = f
  return f
end

--- Ensure the window exists. The build runs under a guard (audit round 2,
--- B4): a re-entrant call from inside the build returns the in-progress
--- frame rather than recursing, and a build that THROWS caches nothing —
--- the in-progress marker is cleared, the error is recorded on W._error,
--- and the next call retries the whole build.
function W._Ensure()
  if type(W.frame) == "table" then return W.frame end
  if W._building then return W._inProgress end
  W._building = true
  local ok, f = pcall(buildWindow)
  W._building = false
  if not ok then
    -- A failed build leaves nothing shown (H-3): hide the in-progress
    -- frame before the marker is cleared. The frame is hidden at
    -- birth, so this is the belt to that brace — a build path that
    -- ever showed its frame mid-build still cannot strand it visible.
    if type(W._inProgress) == "table" then call(W._inProgress, "Hide") end
    W._inProgress = nil
    W._error = tostring(f)
    return nil
  end
  W._inProgress = nil
  return f
end

function W.Frame()
  return W._Ensure()
end

-- ── Tabs ──────────────────────────────────────────────────────────────────
--- Register the renderer a tab runs every time it becomes active. The tab
--- files call this at load; a tab with no renderer still opens (it just shows
--- its host's static content).
function W.OnSelect(id, fn)
  W.renderers = W.renderers or {}
  W.renderers[id] = fn
end

function W.Current()
  return W.current
end

--- Select a sidebar nav entry. A page entry lands the window on its tab
--- and switches the vendored body to its page (through the seam's
--- W.SelectPage); a plain entry is simply its tab. The body's own page
--- switches report back through the nav hook and repaint the same
--- entries, so the accent follows the page by either route.
function W.SelectNav(key)
  local e = W.NAV_BY_KEY[key]
  if not e then return false end
  if e.page then
    W.SelectTab(e.tab)
    if type(W.SelectPage) == "function" then pcall(W.SelectPage, e.page) end
    W.PaintNavAll()
    return true
  end
  return W.SelectTab(e.tab)
end

--- Make a tab the visible one. Safe at any time, including in combat: it only
--- shows/hides our own unprotected frames and runs the tab's renderer.
function W.SelectTab(id)
  local f = W._Ensure()
  if not f then return false end
  if type(id) ~= "string" or W.TAB_LABELS[id] == nil then id = W.DEFAULT_TAB end
  W.current = id
  for _, t in ipairs(W.TABS) do
    local host = W.hosts and W.hosts[t]
    if type(host) == "table" then
      if t == id then call(host, "Show") else call(host, "Hide") end
    end
  end
  W.PaintNavAll()
  -- The Pack Settings body is Options.lua's panel. Claim it on every
  -- activation: the Settings canvas can take it (a player opening
  -- AddOns > MightiePack), and the next visit to this tab must get it back.
  if id == "settings" and type(W.AttachSettings) == "function" then
    W.AttachSettings()
  elseif type(W.HideSettingsPanel) == "function" then
    -- PART A3 (card t_07f778ca): leaving the tab hides the panel. Before this,
    -- a shown panel stayed shown over whatever tab was active — invisible, and
    -- therefore never reported, but a frame above the content all the same.
    W.HideSettingsPanel()
  end
  local fn = W.renderers and W.renderers[id]
  if type(fn) == "function" then
    local ok, err = pcall(fn, id)
    -- The standing render state (round-2 audit B6): recorded on a
    -- throw, cleared by the next clean render, and read by /mp
    -- status. Before B6 the store was written and never read
    -- anywhere, so a throwing renderer meant a silently blank tab
    -- with the evidence sitting in a field nobody looked at.
    if ok then W._renderError = nil else W._renderError = tostring(err) end
  end
  -- After the renderer: a renderer may have just changed what the body knows
  -- (the Touchstone attach is what creates the frame the verdicts live in).
  W.PaintStatus()
  return true
end

-- ── Open / close ──────────────────────────────────────────────────────────
--- Open the window on a tab. No argument re-opens the last tab the player was
--- on (the window's own memory, not a new saved key).
function W.Open(tab)
  local f = W._Ensure()
  if not f then return false end
  call(f, "Show")
  return W.SelectTab(tab or W.current or W.DEFAULT_TAB)
end

function W.Close()
  local f = W.frame
  if type(f) ~= "table" then return false end
  call(f, "Hide")
  return true
end

--- Toggle the window FOR a tab (audit round 2, B9): shown on another tab
--- is not "open" for this command — the bare Touchstone aliases promise the
--- Touchstone tab (README), so a window sitting on Pack Settings switches
--- to Touchstone instead of closing. It closes only when it is already
--- shown on the tab asked for (or when no tab is named).
function W.Toggle(tab)
  if W.IsShown() then
    if type(tab) == "string" and not W.IsOn(tab) then return W.Open(tab) end
    return W.Close()
  end
  return W.Open(tab)
end

function W.IsShown()
  local f = W.frame
  if type(f) ~= "table" then return false end
  local ok, shown = call(f, "IsShown")
  return ok and shown == true
end

--- Shown AND on a given tab.
function W.IsOn(tab)
  return W.IsShown() and W.current == tab
end

-- ── The options panel becomes the Pack Settings tab ───────────────────────
--- Build the Pack Settings rows. One named path, called from the tab's own
--- activation AND from the panel's OnShow (card t_ea66cd84, AC-N3).
---
--- Why activation has to do it: a frame created by CreateFrame is BORN SHOWN,
--- so the birth OnShow is already spent before this tab can ever be opened, and
--- `panel:Show()` on an already-shown frame fires nothing. On its own, OnShow
--- can therefore never build the rows — which is why the client showed the
--- load-time widgets and none of the module rows.
--- The settings build failed: say so ONCE per failure spell, in
--- chat, at the failure — the same shape as the window build's
--- announcement above. AttachSettings runs the build on EVERY
--- settings activation, so without the latch the line would repeat
--- on every visit while the failure persists; a clean build resets
--- the latch, so a later, distinct failure speaks again. The
--- standing state lives in W._settingsBuildError, which /mp status
--- prints. Reporting here, at the store, is deliberate: every caller
--- of the build gets the report, so AttachSettings needs no
--- return-value check of its own (round-2 audit B6 — before it, the
--- store was written and never read, and AttachSettings ignored the
--- failure entirely: a blank settings tab with no trace anywhere).
local function announceSettingsError()
  if W._settingsErrorAnnounced then return end
  W._settingsErrorAnnounced = true
  if type(pkg.Print) == "function" then
    pkg.Print("the pack settings could not be built: "
      .. tostring(W._settingsBuildError) .. " (/mp status carries the state)")
  end
end

local function buildSettings()
  if type(pkg.SyncOptionsRows) ~= "function" then return false end
  local ok, err = pcall(pkg.SyncOptionsRows)
  -- An explicit branch, not `ok and nil or ...`: that idiom stores
  -- the STRING "nil" on success, which the new status surface would
  -- have printed as a standing error that never clears.
  if ok then W._settingsBuildError = nil else W._settingsBuildError = tostring(err) end
  if ok then
    W._settingsErrorAnnounced = nil
  else
    announceSettingsError()
  end
  return ok
end
W.BuildSettings = buildSettings

--- Reparent Options.lua's panel into the settings host. Idempotent: the
--- Settings canvas can reparent it (a player opening AddOns > MightiePack
--- still gets the same panel), and every open of this window claims it back.
function W.AttachSettings()
  local host = W.hosts and W.hosts.settings
  local panel = pkg.optionsPanel
  if type(host) ~= "table" or type(panel) ~= "table" then return false end
  local okParent, parent = call(panel, "GetParent")
  local hosted = okParent and parent == host and W._settingsHosted
  if not hosted then
    call(panel, "SetParent", host)
    call(panel, "ClearAllPoints")
    call(panel, "SetAllPoints", host)
    W._settingsHosted = true
  end
  -- Show on EVERY activation, not only on the reparent. The Settings canvas
  -- hides the panel when the player leaves AddOns; returning early left it
  -- hidden inside a shown host, so the tab stayed blank for the rest of the
  -- session (AC-N2).
  call(panel, "Show")
  buildSettings()
  return true
end

--- Hide Options.lua's panel — but ONLY when this window owns it. While the
--- Settings canvas holds the panel, its visibility is Blizzard's business (a
--- player reading AddOns > MightiePack must keep the page they are looking at);
--- the moment the window hosts it, the window is the owner and the tab decides
--- (card t_07f778ca, PART A3).
function W.HideSettingsPanel()
  local panel = pkg.optionsPanel
  if type(panel) ~= "table" then return false end
  local host = W.hosts and W.hosts.settings
  local okParent, parent = call(panel, "GetParent")
  if not (okParent and type(host) == "table" and parent == host) then return false end
  call(panel, "Hide")
  return true
end

-- ── The vendored Touchstone frame becomes the Touchstone tab ──────────────
--- Move StatForgeMainFrame in whole. Its pages (Upgrades / Log / Settings)
--- are switched from this window's sidebar — the body's inner rail is
--- retired hosted (Phase 1) — and the frame keeps its own tab renderers, its
--- own scale memory (StatForgeDB.ui.scale, applied to this frame) and its own
--- first-use splash. The attach also claims the body's summary provider —
--- the table its tiles paint from (W.SummaryProvider, the same W.Summary
--- the retired sidebar line and summary strip read); the nav hook is
--- claimed in the seam file (Window/TouchstoneTab.lua).
---
--- HOSTED, THE BODY DRAWS NO CHROME OF ITS OWN (card t_07f778ca, review 2).
--- The window owns the only title, the only close button and the only frame, so
--- the body is told that BEFORE it is created — SF.SetHostedChrome(true), which
--- the vendored UI reads in its own creation path — and told again on the live
--- frame, for a body a /ts session had already built. This file no longer hides
--- a title bar, guesses at the strip or strips the content frame's border: the
--- body does that itself, from a flag it was given, in the file that owns it.
--- Matching chrome by measuring a child's height is the defect this replaces —
--- on the live client the measurement did not hide the bar, and nothing asserted
--- the rendered result.
function W.AttachTouchstone()
  local host = W.hosts and W.hosts.touchstone
  if type(host) ~= "table" then return false end
  local SF = rawget(_G, "StatForge")
  if type(SF) ~= "table" then return false end
  -- Before anything is created: the body's creation path must know it is hosted
  -- (otherwise it builds a title bar and a close button we would have to find
  -- and hide afterwards, which is the mistake).
  local hostedHook = type(SF.SetHostedChrome) == "function" and SF.SetHostedChrome or nil
  if hostedHook then pcall(hostedHook, true) end
  -- The tiles' provider, claimed before anything is created, so a body
  -- born hosted is born with its tiles live.
  if type(SF.SetSummaryProvider) == "function" then
    pcall(SF.SetSummaryProvider, W.SummaryProvider)
  end
  local main = rawget(_G, "StatForgeMainFrame")
  if type(main) ~= "table" then
    -- Not created yet: the vendored entry point creates it, selects a tab and
    -- may show the splash.
    if type(W._sfShowMain) == "function" then
      -- No tab argument (audit round 2, B8): the vendored ShowMain restores
      -- StatForgeDB.ui.lastTab itself when none is named. Passing the
      -- hardcoded "upgrades" here stomped the player's last inner tab on
      -- every first attach of a session.
      local ok, err = pcall(W._sfShowMain)
      if not ok and type(pkg.ReportCaughtError) == "function" then
        pkg.ReportCaughtError("the window attach", err)
      end
      main = rawget(_G, "StatForgeMainFrame")
    end
  end
  if type(main) ~= "table" then return false end
  if W._touchstoneHosted and select(2, call(main, "GetParent")) == host then
    call(main, "Show")
    if hostedHook then pcall(hostedHook, true) end
    if type(SF.SetSummaryProvider) == "function" then
      pcall(SF.SetSummaryProvider, W.SummaryProvider)
    end
    return true
  end
  call(main, "SetParent", host)
  call(main, "ClearAllPoints")
  call(main, "SetAllPoints", host)
  -- Card t_5d0cc41a. The invariant, not a workaround:
  --     fill (W.bg, BACKGROUND)  <  content (this frame, MEDIUM)  <  chrome (DIALOG)
  -- The body stays on MEDIUM so it can never climb into the chrome and cover the
  -- sidebar or the close button. What made it fatal inside the
  -- window was the window painting its own opaque fill in DIALOG: strata beats
  -- frame level, so the fill drew over this whole body. The fill now lives on a
  -- BACKGROUND-strata frame (W.bg), and this line keeps the body above it.
  call(main, "SetFrameStrata", "MEDIUM")
  call(main, "Show")
  -- ONE WINDOW, ONE FRAME (card t_07f778ca, PART A2). The body's own backdrop
  -- is claimed here as well: it keeps its backdrop TABLE (the rows still paint
  -- on it) but paints no border and no fill. This is Part A's approved
  -- statement of "the window is the only frame"; the body's own hosted mode
  -- handles its chrome, its content frame and its palette.
  if type(main.SetBackdrop) == "function" then
    call(main, "SetBackdrop", {
      bgFile = T.tex.solid, tile = false, insets = T.inset.zero,
    })
    local cr, cg, cb, ca = T.Ledger("black", 0)
    call(main, "SetBackdropColor", cr, cg, cb, ca)
  end
  -- Hosted mode, on the live frame: a body created before the flag existed (a
  -- /ts session, or a client that loaded the window late) loses its title bar,
  -- its close button, its border, its fill and its vendored accent here.
  if hostedHook then pcall(hostedHook, true) end
  if type(UISpecialFrames) == "table" then
    for i = #UISpecialFrames, 1, -1 do
      if UISpecialFrames[i] == "StatForgeMainFrame" then
        table.remove(UISpecialFrames, i)
      end
    end
  end
  W._touchstoneHosted = true
  return true
end

--- Is the Touchstone module usable right now? The tab says so plainly when it
--- is not, instead of showing an empty body.
function W.TouchstoneState()
  local SF = rawget(_G, "StatForge")
  if type(SF) ~= "table" then return "missing" end
  -- Inert is its own state (audit round 2, B7): the module loaded and was
  -- enabled, but it refused to run because the standalone Touchstone folder
  -- is installed. It is not "off" — turning it on in Pack Settings changes
  -- nothing while that folder is there — so it must not wear off's words.
  local def = type(pkg.modules) == "table" and pkg.modules.Touchstone or nil
  if type(def) == "table" and def.inert then return "inert" end
  if type(pkg.IsModuleEnabled) == "function" then
    local ok, on = pcall(pkg.IsModuleEnabled, "Touchstone")
    if ok and not on then return "off" end
  end
  return "ready"
end

--- The label a tab's body shows when its module is off. Kept here so every
--- tab module and every spec says the same words.
W.MODULE_OFF_TEXT = {
  touchstone = "Touchstone is off. Turn it on in Pack Settings.",
  forager = "Forager is off. Turn it on in Pack Settings.",
}

--- The Touchstone tab's sentence for each state it can be in (audit round 2,
--- B7): missing, off and inert are three different problems with three
--- different fixes, so each gets its own words. Only "off" is fixed by
--- turning the module on, so only "off" says so.
W.TOUCHSTONE_STATE_TEXT = {
  missing = "Touchstone is missing: its module files did not load.",
  off = "Touchstone is off. Turn it on in Pack Settings.",
  inert = "Touchstone cannot run: the standalone Touchstone folder is installed. "
    .. "Remove that folder from AddOns, then reload.",
}
