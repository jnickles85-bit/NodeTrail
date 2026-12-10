-- MightiePack — the Touchstone tab (card t_a5de2f16, review layout item 3).
--
-- The vendored window's CONTENT moves into the unified window in whole: its
-- renderers, its scale memory (StatForgeDB.ui.scale, applied to the frame
-- itself) and its first-use splash all stay exactly as upstream wrote them.
-- Only the outer chrome goes — the title bar is hidden by
-- Window.AttachTouchstone and the close button with it, because the unified
-- window has the only title and the only close — and, since Phase 1 of the
-- visual pass, its inner rail goes too: the vendored hosted mode retires it
-- itself, and this window's sidebar switches the body's pages instead.
--
-- This file is the seam, and it is deliberately thin:
--
--   * it captures the vendored entry points ONCE at load and replaces them
--     with window-aware ones, so every existing caller — /up, /upgrade,
--     /chestadvice, /ts, /touchstone, /sf, /statforge, the minimap button and
--     anything in the vendored code that calls SF.ShowMain — reaches the same
--     one window. No slash alias is touched, re-registered or dropped.
--   * it registers the tab's renderer, which attaches the content frame on
--     first activation and asks the vendored module to repaint afterwards.
--
-- No vendored file is edited for any of this (hard rule 3): the seam is a
-- runtime replacement of five public functions on a table the fold owns,
-- plus two Phase 1 claims the vendored UI offers a host (its nav hook and
-- its summary provider).

local _, pkg = ...

local W = pkg.Window
local T = pkg.Theme
local SF = rawget(_G, "StatForge")
if type(SF) == "table" and type(pkg.OffSpec) == "table" then
  local OS = pkg.OffSpec
  SF.OffSpecProvider = {
    specs = function() return OS.SpecsForPlayer() end,
    getKey = function() return OS.GetKey() end,
    label = function() return OS.Label() end,
    set = function(key) return OS.Set(key) end,
  }
end
local TAB = {}
if type(W) == "table" then W.TouchstoneTab = TAB end

local function body(host)
  if type(TAB.body) == "table" then return TAB.body end
  local C = W and W.UI
  if type(C) ~= "table" or type(host) ~= "table" then return nil end
  local fs = C.Label(host, "display", "")
  if type(fs) ~= "table" then return nil end
  if type(T) == "table" then
    local r, g, b, a = T.R("textMuted")
    pcall(fs.SetTextColor, fs, r, g, b, a)
    pcall(fs.SetPoint, fs, "TOPLEFT", host, "TOPLEFT", T.space.md, -T.space.md)
  else
    pcall(fs.SetPoint, fs, "TOPLEFT", host, "TOPLEFT", 8, -8)
  end
  TAB.body = fs
  return fs
end

local function say(text)
  local fs = body(W.hosts and W.hosts.touchstone)
  if type(fs) == "table" then
    pcall(fs.SetText, fs, text or "")
    pcall(fs.Show, fs)
  end
end

--- The tab's renderer.
function TAB.Render()
  local host = W.hosts and W.hosts.touchstone
  if type(host) ~= "table" then return false end
  if W._packPage == "home" and type(W.HearthTab) == "table" then
    local fs = body(host)
    if type(fs) == "table" then pcall(fs.Hide, fs) end
    local main = rawget(_G, "StatForgeMainFrame")
    if type(main) == "table" then pcall(main.Hide, main) end
    if type(W.GearRadarTab) == "table" and type(W.GearRadarTab.Hide) == "function" then
      pcall(W.GearRadarTab.Hide)
    end
    return W.HearthTab.Show()
  end
  if W._packPage == "radar" and type(W.GearRadarTab) == "table" then
    local fs = body(host)
    if type(fs) == "table" then pcall(fs.Hide, fs) end
    local main = rawget(_G, "StatForgeMainFrame")
    if type(main) == "table" then pcall(main.Hide, main) end
    if type(W.HearthTab) == "table" and type(W.HearthTab.Hide) == "function" then
      pcall(W.HearthTab.Hide)
    end
    return W.GearRadarTab.Show()
  end
  if type(W.GearRadarTab) == "table" and type(W.GearRadarTab.Hide) == "function" then
    pcall(W.GearRadarTab.Hide)
  end
  if type(W.HearthTab) == "table" and type(W.HearthTab.Hide) == "function" then
    pcall(W.HearthTab.Hide)
  end
  local state = W.TouchstoneState()
  if state ~= "ready" then
    -- Each state its own sentence (audit round 2, B7): missing, off and
    -- inert are different problems. The old line sent every one of them to
    -- Pack Settings, which fixes only "off".
    say(W.TOUCHSTONE_STATE_TEXT[state] or W.MODULE_OFF_TEXT.touchstone)
    return false
  end
  local fs = body(host)
  if type(fs) == "table" then
    -- An empty label over the moved-in content would sit on top of it.
    pcall(fs.SetText, fs, "")
    pcall(fs.Hide, fs)
  end
  if not W.AttachTouchstone() then
    say("Touchstone could not be shown: the module's window was not created.")
    return false
  end
  -- Repaint the inner tab that is active. The vendored refresh is a no-op when
  -- the frame is hidden; this window is visible by definition here.
  if type(W._sfRefresh) == "function" then
    local ok, err = pcall(W._sfRefresh)
    if not ok and type(pkg.ReportCaughtError) == "function" then
      pkg.ReportCaughtError("the Touchstone refresh", err)
    end
  end
  return true
end

-- ── The seam ──────────────────────────────────────────────────────────────
-- Five public functions on StatForge, replaced once, a sixth captured for
-- the page route, and the body's two host seams claimed. Each replacement
-- keeps the original in W so nothing is lost: the attach path still calls
-- the vendored creator to build the frame, and the refresh still asks the
-- vendored module to repaint.
if type(SF) == "table" and type(W) == "table" then
  W._sfShowMain = type(SF.ShowMain) == "function" and SF.ShowMain or nil
  W._sfRefresh = type(SF.RefreshActiveTab) == "function" and SF.RefreshActiveTab or nil
  -- Captured, NOT replaced: the page route below calls the original, and
  -- the body's own callers keep reaching the vendored function untouched.
  W._sfSelectTab = type(SF.SelectTab) == "function" and SF.SelectTab or nil

  SF.ShowMain = function(tabId)
    -- The seam reports W.Open's real result (audit round 2, B8): a caller
    -- that asks whether the window opened deserves the window's answer,
    -- not an unconditional true.
    W._packPage = nil
    if type(W.GearRadarTab) == "table" and type(W.GearRadarTab.Hide) == "function" then
      pcall(W.GearRadarTab.Hide)
    end
    if type(W.HearthTab) == "table" and type(W.HearthTab.Hide) == "function" then
      pcall(W.HearthTab.Hide)
    end
    local opened = W.Open("touchstone")
    -- An explicit inner tab (Upgrades / Log / Settings) still wins, exactly as
    -- the vendored ShowMain's own argument did.
    if type(tabId) == "string" and type(SF.SelectTab) == "function" then
      local ok, err = pcall(SF.SelectTab, tabId)
      if not ok and type(pkg.ReportCaughtError) == "function" then
        pkg.ReportCaughtError("the page route", err)
      end
    end
    -- The sidebar's accent follows the page this landed on.
    if type(W.PaintNavAll) == "function" then pcall(W.PaintNavAll) end
    return opened
  end

  SF.HideMain = function()
    W.Close()
    return true
  end

  SF.ToggleMain = function()
    W.Toggle("touchstone")
    return W.IsOn("touchstone")
  end

  SF.IsMainShown = function()
    return W.IsOn("touchstone")
  end

  SF.RefreshActiveTab = function()
    -- The window's readouts (the nav's active entry, the body's tiles)
    -- read live state, so a refresh is exactly when they can have changed
    -- (a bag open, a rescan, a deferral clearing).
    if type(W.PaintStatus) == "function" then pcall(W.PaintStatus) end
    if W.IsOn("touchstone") and type(W._sfRefresh) == "function" then
      return W._sfRefresh()
    end
    return false
  end

  -- The Phase 1 host seams, claimed at load so a body created later is
  -- born hosted-shaped: the nav hook (a page switch, by any route,
  -- repaints the pack sidebar's active entry) and the summary provider
  -- (the body's tiles paint W.Summary's counts; the attach claims it
  -- again, harmlessly).
  if type(SF.SetHostNav) == "function" then
    pcall(SF.SetHostNav, function()
      if type(W.PaintNavAll) == "function" then pcall(W.PaintNavAll) end
    end)
  end
  if type(SF.SetSummaryProvider) == "function"
    and type(W.SummaryProvider) == "function" then
    pcall(SF.SetSummaryProvider, W.SummaryProvider)
  end
end

-- The page route (Phase 1 + pack-owned Home/Radar pages): defined whenever
-- W exists — even if Touchstone (`StatForge`) is disabled or absent — so
-- clicking Home or Gear Radar always works cleanly.
if type(W) == "table" then
  W.SelectPage = function(page)
    if page == "home" and type(W.HearthTab) == "table" then
      W._packPage = "home"
      local host = W.hosts and W.hosts.touchstone
      local fs = type(host) == "table" and body(host) or nil
      if type(fs) == "table" then pcall(fs.Hide, fs) end
      local main = rawget(_G, "StatForgeMainFrame")
      if type(main) == "table" then pcall(main.Hide, main) end
      if type(W.GearRadarTab) == "table" and type(W.GearRadarTab.Hide) == "function" then
        pcall(W.GearRadarTab.Hide)
      end
      local okShow = W.HearthTab.Show()
      if type(W.PaintNavAll) == "function" then pcall(W.PaintNavAll) end
      return okShow
    end
    if page == "radar" and type(W.GearRadarTab) == "table" then
      W._packPage = "radar"
      local host = W.hosts and W.hosts.touchstone
      local fs = type(host) == "table" and body(host) or nil
      if type(fs) == "table" then pcall(fs.Hide, fs) end
      local main = rawget(_G, "StatForgeMainFrame")
      if type(main) == "table" then pcall(main.Hide, main) end
      if type(W.HearthTab) == "table" and type(W.HearthTab.Hide) == "function" then
        pcall(W.HearthTab.Hide)
      end
      local okShow = W.GearRadarTab.Show()
      if type(W.PaintNavAll) == "function" then pcall(W.PaintNavAll) end
      return okShow
    end
    W._packPage = nil
    if type(W.GearRadarTab) == "table" and type(W.GearRadarTab.Hide) == "function" then
      pcall(W.GearRadarTab.Hide)
    end
    if type(W.HearthTab) == "table" and type(W.HearthTab.Hide) == "function" then
      pcall(W.HearthTab.Hide)
    end
    local main = rawget(_G, "StatForgeMainFrame")
    if type(main) == "table" and W._touchstoneHosted then
      pcall(main.Show, main)
    end
    if type(W._sfSelectTab) == "function" then
      local res = { pcall(W._sfSelectTab, page) }
      if not res[1] and type(pkg.ReportCaughtError) == "function" then
        pkg.ReportCaughtError("the page route", res[2])
      end
      -- Version-safe unpack (audit round 2): the global `unpack` is Lua
      -- 5.1's; 5.2+ moved it to table.unpack. Resolve whichever this
      -- client carries instead of assuming the bare global.
      local unpackFn = unpack
      if type(unpackFn) ~= "function" and type(table) == "table" then
        unpackFn = rawget(table, "unpack")
      end
      if type(unpackFn) == "function" then return unpackFn(res) end
      return res[1], res[2]
    end
    return false
  end
end

if type(W) == "table" and type(W.OnSelect) == "function" then
  W.OnSelect("touchstone", TAB.Render)
end
