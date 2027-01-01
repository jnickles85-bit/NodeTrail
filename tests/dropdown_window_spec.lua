-- dropdown_window_spec.lua — the owner's v0.4.8-beta test: with the
-- Gear-for dropdown open on the Touchstone Settings page and the page
-- scrolled, the menu hung off the bottom of the MightiePack window over
-- the game world.
--
-- THE MECHANISM. Both dropdown families anchor their menu below the
-- face and bound it by nothing the window owns:
--   * the vendored Settings page's lists (Gear for, Off-spec) are
--     parented to the page HOST precisely so the clipping viewport
--     cannot cut them (fk/gearfor-dropdown) — so no clip bounds them
--     either, and the wheel scrolls their buttons while the open list
--     follows, out of the window;
--   * the kit's T.Dropdown menu is clamped to the SCREEN only.
-- A face low in its window therefore opens a menu whose foot lands
-- below the window's bottom edge.
--
-- WHAT THIS FILE PINS, behaviourally, on the shipped wiring:
--   K1  kit: a face near its window's bottom flips its menu ABOVE the
--       face, wholly inside the window;
--   K2  kit: a face with room below keeps the drop below the face;
--   K3  kit: picking a row from a flipped menu still selects and closes;
--   V1  vendored: the Gear-for list opened in the real window stays
--       inside the host's bottom edge;
--   V2  vendored: scrolling the stack with the Gear-for list open
--       closes the list;
--   V3  vendored: the Off-spec list obeys the same bound.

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
_G.UnitClass = function() return "Druid", "DRUID" end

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

local T = pkg.Theme
local W = pkg.Window
local SF = rawget(_G, "StatForge")
check(type(T) == "table" and type(T.Dropdown) == "function",
  "the kit dropdown exists")
check(type(W) == "table" and type(SF) == "table",
  "the window and the vendored body exist")

local EPS = 0.05

-- ── K: the kit dropdown ──────────────────────────────────────────────
local win = CreateFrame("Frame", nil, UIParent)
win:SetSize(800, 300)
win:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 100, -100)

local picked = nil
local function makeDD()
  return T.Dropdown(win, {
    width = 220,
    getLabel = function() return "Auto" end,
    getOptions = function()
      local out = {}
      for i = 1, 6 do
        out[i] = { value = i, label = "Spec " .. i, current = i == 1 }
      end
      return out
    end,
    onSelect = function(e) picked = e end,
  })
end

-- K1: the face sits 8 units above the window's bottom; the six-row
-- menu (152 tall) cannot fit below it.
local ddLow = makeDD()
check(type(ddLow) == "table" and type(ddLow.button) == "table",
  "K1 premise: the low dropdown built")
if type(ddLow) == "table" and type(ddLow.button) == "table" then
  local face = ddLow.button
  face:SetSize(220, 24)
  face:ClearAllPoints()
  face:SetPoint("BOTTOMLEFT", win, "BOTTOMLEFT", 20, 8)
  C.FireScript(face, "OnClick")
  check(ddLow.menu:IsShown(), "K1 the menu opened")
  local mr, wr = C.Rect(ddLow.menu), C.Rect(win)
  check(mr.bottom >= wr.bottom - EPS and mr.top <= wr.top + EPS,
    ("K1 the flipped menu stays inside the window (menu %.0f..%.0f, window %.0f..%.0f)")
      :format(mr.bottom, mr.top, wr.bottom, wr.top))
  check(mr.bottom >= C.Rect(face).top - EPS,
    "K1 the flipped menu sits above the face, not over it")

  -- K3: a row pick from the flipped menu selects and closes.
  picked = nil
  local row = ddLow.rows[2]
  check(type(row) == "table", "K3 premise: the menu has rows")
  if type(row) == "table" then
    C.FireScript(row, "OnClick")
    check(picked ~= nil and picked.value == 2,
      "K3 picking the second row selects it")
    check(not ddLow.menu:IsShown(), "K3 the pick closed the menu")
  end
end

-- K2: the face near the window's top keeps the drop below.
local ddHigh = makeDD()
check(type(ddHigh) == "table" and type(ddHigh.button) == "table",
  "K2 premise: the high dropdown built")
if type(ddHigh) == "table" and type(ddHigh.button) == "table" then
  local face = ddHigh.button
  face:SetSize(220, 24)
  face:ClearAllPoints()
  face:SetPoint("TOPLEFT", win, "TOPLEFT", 20, -8)
  C.FireScript(face, "OnClick")
  check(ddHigh.menu:IsShown(), "K2 the menu opened")
  local mr, wr, fr = C.Rect(ddHigh.menu), C.Rect(win), C.Rect(face)
  check(mr.top <= fr.bottom + EPS,
    "K2 the menu drops below the face when there is room")
  check(mr.bottom >= wr.bottom - EPS,
    "K2 the dropped menu still ends inside the window")
  ddHigh:Close()
end

-- K4: keyboard propagation is established when the menu is created,
-- not after the first keypress has already been consumed. Ordinary
-- keys leave both the propagation setting and the open menu alone;
-- Escape turns propagation off for that press and closes. In combat
-- the close still happens, but the handler makes no propagation call.
local ddKeys = makeDD()
check(type(ddKeys) == "table" and type(ddKeys.menu) == "table",
  "K4 premise: the keyboard dropdown built")
if type(ddKeys) == "table" and type(ddKeys.menu) == "table" then
  local menu, face = ddKeys.menu, ddKeys.button
  check(menu.keyboard == true, "K4 the menu enables keyboard input at creation")
  check(menu.propagate == true and menu.propagateCalls == 1,
    "K4 propagation is set to true exactly once at creation")
  face:SetSize(220, 24)
  face:ClearAllPoints()
  face:SetPoint("TOPLEFT", win, "TOPLEFT", 20, -8)
  C.FireScript(face, "OnClick")
  check(menu:IsShown(), "K4 premise: the menu opened")

  local callsBefore = menu.propagateCalls or 0
  C.FireScript(menu, "OnKeyDown", "A")
  check((menu.propagateCalls or 0) == callsBefore,
    "K4 an ordinary key makes no propagation call from inside the handler")
  check(menu.propagate == true and menu:IsShown(),
    "K4 an ordinary key propagates and leaves the menu open")

  C.FireScript(menu, "OnKeyDown", "ESCAPE")
  check(menu.propagate == false
      and (menu.propagateCalls or 0) == callsBefore + 1,
    "K4 Escape explicitly turns propagation off")
  check(not menu:IsShown(), "K4 Escape closes the menu")

  -- Reopening re-arms propagation (Ara's review fix): Escape turned
  -- it off for that press, and creation runs only once — without a
  -- re-arm on show, every later session of this menu would swallow
  -- keystrokes, the defect S4-04 exists to fix.
  C.FireScript(face, "OnClick")
  check(menu:IsShown(), "K4 premise: the menu reopened after Escape")
  check(menu.propagate == true,
    "K4 reopening re-arms keyboard propagation")
  local rearmCalls = menu.propagateCalls or 0
  C.FireScript(menu, "OnKeyDown", "A")
  check((menu.propagateCalls or 0) == rearmCalls
      and menu.propagate == true and menu:IsShown(),
    "K4 a key after the re-arm propagates and leaves the menu open")
  C.FireScript(menu, "OnKeyDown", "ESCAPE")

  -- The combat leg used to read propagateCalls AFTER makeDD() and the open,
  -- by which point the count had already reached 2 — so no count could move
  -- and a propagation call at creation or open went unseen. Every site is
  -- now checked where it fires: creation, open, Escape, and the recovery.
  local realInCombat = pkg.InCombat
  pkg.InCombat = function() return true end
  local ddCombat = makeDD()
  check(type(ddCombat) == "table" and type(ddCombat.menu) == "table",
    "K4 premise: the combat dropdown built")
  if type(ddCombat) == "table" and type(ddCombat.menu) == "table" then
    local combatMenu, combatFace = ddCombat.menu, ddCombat.button
    check((combatMenu.propagateCalls or 0) == 0,
      "K4 a menu CREATED in combat makes no propagation call (got "
        .. tostring(combatMenu.propagateCalls) .. ")")
    check(combatMenu.keyboard == true,
      "K4 EnableKeyboard is still called in combat — only propagation is protected")
    combatFace:SetSize(220, 24)
    combatFace:ClearAllPoints()
    combatFace:SetPoint("TOPLEFT", win, "TOPLEFT", 20, -8)
    C.FireScript(combatFace, "OnClick")
    check(combatMenu:IsShown(), "K4 premise: the combat menu opened")
    check((combatMenu.propagateCalls or 0) == 0,
      "K4 opening in combat makes no propagation call (got "
        .. tostring(combatMenu.propagateCalls) .. ")")
    C.FireScript(combatMenu, "OnKeyDown", "ESCAPE")
    check((combatMenu.propagateCalls or 0) == 0,
      "K4 in combat Escape makes no propagation call (got "
        .. tostring(combatMenu.propagateCalls) .. ")")
    check(not combatMenu:IsShown(), "K4 in combat Escape still closes the menu")

    -- Out of combat the next open re-arms propagation, so a menu built in
    -- combat is not left permanently unable to swallow its own Escape.
    pkg.InCombat = realInCombat
    check(not (type(pkg.InCombat) == "function" and pkg.InCombat()),
      "K4 premise: combat has ended for the recovery leg")
    C.FireScript(combatFace, "OnClick")
    check(combatMenu:IsShown(), "K4 the recovery open shows the menu")
    check(combatMenu.propagate == true,
      "K4 the first open out of combat re-arms propagation")
    check((combatMenu.propagateCalls or 0) == 1,
      "K4 the recovery open makes exactly one propagation call (got "
        .. tostring(combatMenu.propagateCalls) .. ")")
    C.FireScript(combatMenu, "OnKeyDown", "ESCAPE")
    check(not combatMenu:IsShown(), "K4 the recovery menu closes on Escape")
  end
  pkg.InCombat = realInCombat
end

-- K5 (N31-A2): InCombatLockdown() blocks propagation even if pkg.InCombat
-- answers false, throwing InCombatLockdown fails closed, and
-- PLAYER_REGEN_ENABLED re-arms pending menus via the shared WatchEvents seam.
do
  local watched = nil
  local isoPkg = {
    InCombat = function() return false end,
    WatchEvents = function(spec) watched = spec end,
  }
  local chunk, err = loadfile(root .. "/MightiePack/Theme.lua")
  check(chunk ~= nil and err == nil, "K5 premise: Theme.lua loads cleanly")
  if chunk then
    local okLoad = pcall(chunk, "MightiePack", isoPkg)
    check(okLoad, "K5 premise: Theme.lua executes in isolated pkg")
    check(type(watched) == "table" and type(watched.onEvent) == "function",
      "K5 Theme.lua registers a WatchEvents listener for PLAYER_REGEN_ENABLED")
    local hasRegen = false
    for _, ev in ipairs((watched and watched.events) or {}) do
      if ev == "PLAYER_REGEN_ENABLED" then hasRegen = true end
    end
    check(hasRegen, "K5 WatchEvents listens for PLAYER_REGEN_ENABLED")

    local isoT = isoPkg.Theme
    local origICL = _G.InCombatLockdown

    -- (a) InCombatLockdown returns true while pkg.InCombat returns false.
    _G.InCombatLockdown = function() return true end
    local ddICL = isoT.Dropdown(win, {
      getLabel = function() return "A" end,
      getOptions = function() return { { value = 1, label = "One" } } end,
    })
    check(type(ddICL) == "table" and type(ddICL.menu) == "table", "K5a premise: menu built")
    if type(ddICL) == "table" and type(ddICL.menu) == "table" then
      local m = ddICL.menu
      check((m.propagateCalls or 0) == 0,
        "K5a InCombatLockdown()=true blocks creation propagation even if pkg.InCombat()=false")
      -- Regen fires after combat ends: menu is re-armed even without reopening.
      _G.InCombatLockdown = function() return false end
      watched.onEvent(nil, "PLAYER_REGEN_ENABLED")
      check(m.propagate == true and (m.propagateCalls or 0) == 1,
        "K5a PLAYER_REGEN_ENABLED re-arms propagation on pending menu")
      -- Escape turns propagation off and does NOT re-arm synchronously.
      C.FireScript(m, "OnKeyDown", "ESCAPE")
      check(m.propagate == false and (m.propagateCalls or 0) == 2,
        "K5a Escape sets propagation false without synchronous re-arm")
      -- Subsequent regen re-arms it.
      watched.onEvent(nil, "PLAYER_REGEN_ENABLED")
      check(m.propagate == true and (m.propagateCalls or 0) == 3,
        "K5a PLAYER_REGEN_ENABLED re-arms propagation after Escape")
    end

    -- (b) Throwing InCombatLockdown fails closed.
    _G.InCombatLockdown = function() error("lockdown probe failed") end
    local ddThrow = isoT.Dropdown(win, {
      getLabel = function() return "B" end,
      getOptions = function() return { { value = 1, label = "One" } } end,
    })
    if type(ddThrow) == "table" and type(ddThrow.menu) == "table" then
      check((ddThrow.menu.propagateCalls or 0) == 0,
        "K5b throwing InCombatLockdown fails closed (no propagation call)")
    end

    -- (c) Throwing pkg.InCombat fails closed.
    _G.InCombatLockdown = function() return false end
    isoPkg.InCombat = function() error("combat probe failed") end
    local ddInCombatThrow = isoT.Dropdown(win, {
      getLabel = function() return "C" end,
      getOptions = function() return { { value = 1, label = "One" } } end,
    })
    if type(ddInCombatThrow) == "table" and type(ddInCombatThrow.menu) == "table" then
      check((ddInCombatThrow.menu.propagateCalls or 0) == 0,
        "K5c throwing pkg.InCombat fails closed (no propagation call)")
    end

    -- (d) Open pending menu is NOT re-armed on PLAYER_REGEN_ENABLED; once
    -- hidden, PLAYER_REGEN_ENABLED re-arms it and clears pending state.
    isoPkg.InCombat = function() return false end
    _G.InCombatLockdown = function() return false end
    local ddOpen = isoT.Dropdown(win, {
      getLabel = function() return "D" end,
      getOptions = function() return { { value = 1, label = "One" } } end,
    })
    check(type(ddOpen) == "table" and type(ddOpen.menu) == "table", "K5d premise: menu built")
    if type(ddOpen) == "table" and type(ddOpen.menu) == "table" then
      local m = ddOpen.menu
      C.FireScript(m, "OnKeyDown", "ESCAPE")
      check(m.propagate == false and (m.propagateCalls or 0) == 2,
        "K5d premise: Escape turned propagation off and marked menu pending")
      m:Show()
      check(m:IsShown() == true, "K5d premise: menu is open when regen fires")
      watched.onEvent(nil, "PLAYER_REGEN_ENABLED")
      check(m.propagate == false and (m.propagateCalls or 0) == 2,
        "K5d open pending menu is NOT re-armed on PLAYER_REGEN_ENABLED")
      m:Hide()
      check(not m:IsShown(), "K5d premise: menu is hidden before second regen")
      watched.onEvent(nil, "PLAYER_REGEN_ENABLED")
      check(m.propagate == true and (m.propagateCalls or 0) == 3,
        "K5d hidden pending menu IS re-armed on PLAYER_REGEN_ENABLED")
      watched.onEvent(nil, "PLAYER_REGEN_ENABLED")
      check((m.propagateCalls or 0) == 3,
        "K5d pending entry is cleared after re-arm (no duplicate call)")
    end

    _G.InCombatLockdown = origICL
  end
end

-- K6 (Decision 4 / A2): next-tick C_Timer.After(0) re-arm after Escape,
-- synchronous OnHide guard during Escape dispatch, closeMenu() drain OOC,
-- and graceful C_Timer absence/throw fallback.
do
  local watched = nil
  local timers = {}
  local origTimer = rawget(_G, "C_Timer")
  local origICL = rawget(_G, "InCombatLockdown")
  local inCombat = false

  local isoPkg = {
    InCombat = function() return inCombat end,
    WatchEvents = function(spec) watched = spec end,
  }
  _G.InCombatLockdown = function() return inCombat end
  _G.C_Timer = {
    After = function(delay, fn)
      timers[#timers + 1] = { delay = delay, fn = fn }
    end,
  }

  local function flushTimers()
    local batch = timers
    timers = {}
    for _, t in ipairs(batch) do
      t.fn()
    end
  end

  local chunk, err = loadfile(root .. "/MightiePack/Theme.lua")
  check(chunk ~= nil and err == nil, "K6 premise: Theme.lua loads cleanly")
  if chunk then
    local okLoad = pcall(chunk, "MightiePack", isoPkg)
    check(okLoad, "K6 premise: Theme.lua executes in isolated pkg")
    local isoT = isoPkg.Theme

    local function makeIsoDD(label)
      return isoT.Dropdown(win, {
        getLabel = function() return label end,
        getOptions = function() return { { value = 1, label = label } } end,
      })
    end

    -- K6a: Escape OOC -> synchronous OnHide stays false -> next-tick
    -- C_Timer.After(0) runs OOC -> enter combat -> open menu in combat ->
    -- propagate is ALREADY true (zero protected calls in combat).
    inCombat = false
    timers = {}
    local ddA = makeIsoDD("Alpha")
    check(type(ddA) == "table" and type(ddA.menu) == "table", "K6a premise: menu built")
    if type(ddA) == "table" and type(ddA.menu) == "table" then
      local m, face = ddA.menu, ddA.button
      face:SetSize(220, 24)
      face:ClearAllPoints()
      face:SetPoint("TOPLEFT", win, "TOPLEFT", 20, -8)

      local origOnHide = m:GetScript("OnHide")
      local sawOnHide = false
      local onHidePropagate = nil
      local onHideCalls = nil
      m:SetScript("OnHide", function(self, ...)
        if type(origOnHide) == "function" then origOnHide(self, ...) end
        sawOnHide = true
        onHidePropagate = self.propagate
        onHideCalls = self.propagateCalls
      end)

      C.FireScript(face, "OnClick")
      check(m:IsShown() == true, "K6a premise: menu opened OOC")
      local callsBeforeEsc = m.propagateCalls or 0
      C.FireScript(m, "OnKeyDown", "ESCAPE")
      check(not m:IsShown(), "K6a Escape closes the menu")
      check(sawOnHide == true, "K6a premise: Escape triggered synchronous OnHide")
      check(onHidePropagate == false and onHideCalls == callsBeforeEsc + 1,
        "K6a synchronous OnHide during Escape does NOT re-arm propagation")
      check(m.propagate == false and (m.propagateCalls or 0) == callsBeforeEsc + 1,
        "K6a Escape leaves propagation false until next tick")
      check(#timers == 1 and timers[1].delay == 0,
        "K6a Escape schedules a single 0-second C_Timer.After re-arm")

      flushTimers()
      check(m.propagate == true and (m.propagateCalls or 0) == callsBeforeEsc + 2,
        "K6a next-tick timer re-arms propagation OOC")

      inCombat = true
      local callsBeforeCombatOpen = m.propagateCalls or 0
      C.FireScript(face, "OnClick")
      check(m:IsShown() == true, "K6a menu opens in combat")
      check(m.propagate == true and (m.propagateCalls or 0) == callsBeforeCombatOpen,
        "K6a menu opened in combat already propagates with zero protected calls")
      C.FireScript(m, "OnKeyDown", "A")
      check(m.propagate == true and m:IsShown() == true
        and (m.propagateCalls or 0) == callsBeforeCombatOpen,
        "K6a ordinary key in combat propagates with zero protected calls")
      m:Hide()
    end

    -- K6b: Escape OOC -> enter combat BEFORE 0-second tick fires -> tick runs
    -- in combat (zero protected calls) -> open menu in combat (zero protected
    -- calls) -> hide menu -> PLAYER_REGEN_ENABLED restores propagate == true.
    inCombat = false
    timers = {}
    local ddB = makeIsoDD("Bravo")
    check(type(ddB) == "table" and type(ddB.menu) == "table", "K6b premise: menu built")
    if type(ddB) == "table" and type(ddB.menu) == "table" then
      local m, face = ddB.menu, ddB.button
      face:SetSize(220, 24)
      face:ClearAllPoints()
      face:SetPoint("TOPLEFT", win, "TOPLEFT", 20, -8)

      C.FireScript(face, "OnClick")
      local callsBeforeEsc = m.propagateCalls or 0
      C.FireScript(m, "OnKeyDown", "ESCAPE")
      check(m.propagate == false and (m.propagateCalls or 0) == callsBeforeEsc + 1,
        "K6b premise: Escape turned propagation off and queued tick")
      check(#timers == 1 and timers[1].delay == 0, "K6b premise: 0s tick queued")

      inCombat = true
      local callsAtCombatEntry = m.propagateCalls or 0
      flushTimers()
      check(m.propagate == false and (m.propagateCalls or 0) == callsAtCombatEntry,
        "K6b tick firing in combat makes zero protected calls")

      C.FireScript(face, "OnClick")
      check(m:IsShown() == true and (m.propagateCalls or 0) == callsAtCombatEntry,
        "K6b opening menu in combat makes zero protected calls")

      m:Hide()
      check(not m:IsShown() and (m.propagateCalls or 0) == callsAtCombatEntry,
        "K6b hiding menu in combat makes zero protected calls")

      inCombat = false
      watched.onEvent(nil, "PLAYER_REGEN_ENABLED")
      check(m.propagate == true and (m.propagateCalls or 0) == callsAtCombatEntry + 1,
        "K6b PLAYER_REGEN_ENABLED restores propagation after combat ends")
      watched.onEvent(nil, "PLAYER_REGEN_ENABLED")
      check((m.propagateCalls or 0) == callsAtCombatEntry + 1,
        "K6b pending entry is cleared after PLAYER_REGEN_ENABLED")
    end

    -- K6c: bonus edge case — combat ends while menu is open
    -- (PLAYER_REGEN_ENABLED skips while shown) -> user closes OOC
    -- (closeMenu()) -> pendingRearmMenus drains immediately to true.
    inCombat = true
    timers = {}
    local ddC = makeIsoDD("Charlie")
    check(type(ddC) == "table" and type(ddC.menu) == "table", "K6c premise: menu built")
    if type(ddC) == "table" and type(ddC.menu) == "table" then
      local m, face = ddC.menu, ddC.button
      face:SetSize(220, 24)
      face:ClearAllPoints()
      face:SetPoint("TOPLEFT", win, "TOPLEFT", 20, -8)
      check((m.propagateCalls or 0) == 0,
        "K6c premise: menu created in combat is pending with 0 calls")

      C.FireScript(face, "OnClick")
      check(m:IsShown() == true and (m.propagateCalls or 0) == 0,
        "K6c premise: menu opened in combat with 0 calls")

      inCombat = false
      watched.onEvent(nil, "PLAYER_REGEN_ENABLED")
      check((m.propagateCalls or 0) == 0,
        "K6c PLAYER_REGEN_ENABLED skips while menu is still shown")

      ddC:Close()
      check(not m:IsShown(), "K6c closeMenu() hid the menu")
      check(m.propagate == true and (m.propagateCalls or 0) == 1,
        "K6c closeMenu() OOC drains pendingRearmMenus immediately to true")

      watched.onEvent(nil, "PLAYER_REGEN_ENABLED")
      check((m.propagateCalls or 0) == 1,
        "K6c pending entry was cleared by closeMenu() (no duplicate call)")
    end

    -- K6d: fallback — C_Timer absent and C_Timer.After throwing both fail
    -- gracefully and leave pendingRearmMenus[menu] armed for
    -- PLAYER_REGEN_ENABLED or the next openMenu().
    inCombat = false
    timers = {}
    _G.C_Timer = nil
    local ddD1 = makeIsoDD("Delta")
    check(type(ddD1) == "table" and type(ddD1.menu) == "table", "K6d1 premise: menu built")
    if type(ddD1) == "table" and type(ddD1.menu) == "table" then
      local m, face = ddD1.menu, ddD1.button
      face:SetSize(220, 24)
      face:ClearAllPoints()
      face:SetPoint("TOPLEFT", win, "TOPLEFT", 20, -8)
      C.FireScript(face, "OnClick")
      local callsBeforeEsc = m.propagateCalls or 0
      local okEsc = pcall(C.FireScript, m, "OnKeyDown", "ESCAPE")
      check(okEsc, "K6d1 Escape does not error when C_Timer is absent")
      check(not m:IsShown() and m.propagate == false
        and (m.propagateCalls or 0) == callsBeforeEsc + 1,
        "K6d1 absent C_Timer leaves propagation false (no sync re-arm)")
      watched.onEvent(nil, "PLAYER_REGEN_ENABLED")
      check(m.propagate == true and (m.propagateCalls or 0) == callsBeforeEsc + 2,
        "K6d1 PLAYER_REGEN_ENABLED re-arms pending menu when C_Timer is absent")
    end

    _G.C_Timer = {
      After = function() error("timer unavailable") end,
    }
    local ddD2 = makeIsoDD("Echo")
    check(type(ddD2) == "table" and type(ddD2.menu) == "table", "K6d2 premise: menu built")
    if type(ddD2) == "table" and type(ddD2.menu) == "table" then
      local m, face = ddD2.menu, ddD2.button
      face:SetSize(220, 24)
      face:ClearAllPoints()
      face:SetPoint("TOPLEFT", win, "TOPLEFT", 20, -8)
      C.FireScript(face, "OnClick")
      local callsBeforeEsc = m.propagateCalls or 0
      local okEsc = pcall(C.FireScript, m, "OnKeyDown", "ESCAPE")
      check(okEsc, "K6d2 Escape does not error when C_Timer.After throws")
      check(not m:IsShown() and m.propagate == false
        and (m.propagateCalls or 0) == callsBeforeEsc + 1,
        "K6d2 throwing C_Timer.After leaves propagation false (no sync re-arm)")
      C.FireScript(face, "OnClick")
      check(m:IsShown() == true and m.propagate == true
        and (m.propagateCalls or 0) == callsBeforeEsc + 2,
        "K6d2 next openMenu() re-arms pending menu after C_Timer.After throws")
      m:Hide()
    end
  end

  _G.C_Timer = origTimer
  _G.InCombatLockdown = origICL
end

-- ── V: the vendored Settings page's own lists ────────────────────────
W.Open("touchstone")
SF.SelectTab("options")
local L = type(SF.OptionsTabLayout) == "function" and SF.OptionsTabLayout() or nil
check(type(L) == "table" and type(L.host) == "table",
  "V premise: the Settings tab rendered in the window")
if type(L) == "table" and type(L.host) == "table" then
  local host, viewport = L.host, L.viewport
  local hr = C.Rect(host)

  -- The owner's exact setup: the stack scrolled until the button sits
  -- LOW in the window — visible, but with less room under it than its
  -- list needs. Scroll in wheel ticks until the button's foot is
  -- inside the host and within one list-height of its bottom edge.
  local function scrollUntilLow(btn, menuH)
    for _ = 1, 80 do
      local br = C.Rect(btn)
      if br.bottom >= hr.bottom - EPS
        and (br.bottom - hr.bottom) < menuH - 4 then
        return true
      end
      local before = host.scroll or 0
      C.FireScript(viewport, "OnMouseWheel", -1)
      if (host.scroll or 0) == before then return false end
    end
    return false
  end

  local gearBtn, gearMenu = host.gearForButton, host.gearForMenu
  check(type(gearBtn) == "table" and type(gearMenu) == "table",
    "V premise: the Gear-for button and list exist")
  if type(gearBtn) == "table" and type(gearMenu) == "table" then
    -- Measure the list once, wherever the button sits, then close it
    -- and set up the owner's position.
    C.FireScript(gearBtn, "OnClick")
    local gearMenuH = gearMenu:GetHeight() or 0
    check(gearMenuH > 30,
      ("V1 premise: the list is taller than a stub (%.0f)"):format(gearMenuH))
    gearMenu:Hide()
    check(scrollUntilLow(gearBtn, gearMenuH),
      "V premise: the stack scrolled until the Gear-for button sits low in the window")

    C.FireScript(gearBtn, "OnClick")
    check(gearMenu:IsShown(), "V1 the Gear-for list opened")
    local mr = C.Rect(gearMenu)
    check(mr.bottom >= hr.bottom - EPS,
      ("V1 the opened list stays inside the window's bottom edge (list bottom %.0f, host bottom %.0f)")
        :format(mr.bottom, hr.bottom))
    check(mr.top <= hr.top + EPS,
      "V1 the opened list stays below the window's top edge")

    -- V2: the wheel moves the stack; the open list closes rather than
    -- following its button out of the window.
    local before = host.scroll or 0
    C.FireScript(viewport, "OnMouseWheel", -1)
    check((host.scroll or 0) ~= before,
      "V2 premise: the wheel scrolled the stack")
    check(not gearMenu:IsShown(),
      "V2 scrolling closed the open Gear-for list")
  end

  local offBtn, offMenu = host.offSpecButton, host.offSpecMenu
  check(type(offBtn) == "table" and type(offMenu) == "table",
    "V3 premise: the Off-spec button and list exist")
  if type(offBtn) == "table" and type(offMenu) == "table" then
    C.FireScript(offBtn, "OnClick")
    local offMenuH = offMenu:GetHeight() or 0
    offMenu:Hide()
    check(scrollUntilLow(offBtn, offMenuH),
      "V3 premise: the stack scrolled until the Off-spec button sits low in the window")
    C.FireScript(offBtn, "OnClick")
    check(offMenu:IsShown(), "V3 the Off-spec list opened")
    local mr = C.Rect(offMenu)
    check(mr.bottom >= hr.bottom - EPS,
      ("V3 the Off-spec list stays inside the window's bottom edge (list bottom %.0f, host bottom %.0f)")
        :format(mr.bottom, hr.bottom))
    check(mr.top <= hr.top + EPS,
      "V3 the Off-spec list stays below the window's top edge")
    offMenu:Hide()
  end
end

if failed > 0 then
  io.stderr:write(tostring(failed) .. " check(s) failed\n")
  os.exit(1)
end
print("dropdown_window_spec: ok")
