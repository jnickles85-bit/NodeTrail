-- combat_bag_open_guard_spec.lua — Dec 6, 2026, taint-audit insurance.
--
-- Run from the repo root:  lua5.1 tests/combat_bag_open_guard_spec.lua
--
-- THE AUDIT'S ONE UNCLEARED PATH. The Dec 6 taint audit cleared every
-- in-pack path it could read EXCEPT an addon calling the bag openers from
-- its own click handlers. Two sites do: the upgrade toast's left click
-- (ChestAdvisor.lua) and the Upgrades tab's row click (UpgradesTab.lua's
-- openBags). No incident convicts either — the one captured
-- ADDON_ACTION_BLOCKED named Healium — so this is insurance: while
-- InCombatLockdown() holds, neither site calls a bag opener. Bags already
-- on screen still get the toast's cell flash; bags down get ONE quiet
-- line, exactly "Open your bags after combat to see this upgrade." Out of
-- combat both sites are their old selves, call for call.
--
-- WHAT THIS FILE PINS, on the SHIPPED files (both real handlers driven,
-- nothing re-implemented):
--   A1  toast, combat, bags DOWN: no opener called, no flash, the quiet
--       line printed exactly once.
--   A2  toast, combat, bags UP:   no opener called, the flash still runs
--       on the toast item's link, no line.
--   A3  toast, no combat, bags DOWN: OpenAllBags then OpenBackpack, in
--       that order, then the flash — the pre-guard behaviour, unchanged.
--   A4  toast, no combat, bags UP:   the same calls as A3.
--   B1  row, combat, bags DOWN: no opener called, the quiet line printed
--       exactly once (through SF.Print, the tab's print channel).
--   B2  row, combat, bags UP:   no opener called, no line.
--   B3  row, no combat: the FIRST available opener only — OpenAllBags
--       when all four exist.
--   B4  row, no combat, OpenAllBags absent: ToggleAllBags.
--   B5  row, no combat, only ToggleBackpack present: ToggleBackpack.
--       (B3–B5 pin the sweep's preference order, unchanged.)
--   S1  both shipped files carry the guard's quiet line verbatim.

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."

local failed = 0
local function check(cond, msg)
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

local QUIET = "Open your bags after combat to see this upgrade."
local function countQuiet(lines)
  local n = 0
  for _, m in ipairs(lines) do
    if tostring(m):find(QUIET, 1, true) then n = n + 1 end
  end
  return n
end

-- ═══ Part A: the toast's left click (real ChestAdvisor.lua) ═════════════
-- The simulated client follows tests/toast_test_spec.lua's harness: a
-- virtual clock, frames with animation groups, and the addon file loaded
-- fresh into each scenario. The toast is raised the real way — a silent
-- baseline scan, then a new UPGRADE the scan has never seen — while OUT of
-- combat (a toast raised in combat is held by design), and the click is
-- what the scenario's lockdown state governs.
local ADVISOR = root .. "/MightiePack/Modules/Touchstone/ChestAdvisor/ChestAdvisor.lua"
local TOAST_LINK = "[Looted Fang]"

local function toastScenario(opts, body)
  local clock = 0
  local pending = {}
  local function schedule(delay, fn)
    local t = { at = clock + delay, fn = fn }
    pending[#pending + 1] = t
    return t
  end
  local function step(dt)
    local target = clock + dt
    while true do
      local best, bi
      for i = 1, #pending do
        local t = pending[i]
        if not t.cancelled and t.at <= target + 1e-9 and (not best or t.at < best.at) then
          best, bi = t, i
        end
      end
      if not best then break end
      clock = best.at
      table.remove(pending, bi)
      best.fn()
    end
    clock = target
  end

  _G.C_Timer = {
    After = function(d, fn) return schedule(d, fn) end,
    NewTicker = function(interval, fn)
      local obj = { cancelled = false }
      local function tick()
        if obj.cancelled then return end
        fn()
        if not obj.cancelled then schedule(interval, tick) end
      end
      obj.Cancel = function() obj.cancelled = true end
      schedule(interval, tick)
      return obj
    end,
  }

  local function makeTexture()
    local t = {}
    local function noop() end
    t.SetPoint, t.SetAllPoints, t.SetColorTexture, t.SetTexCoord, t.SetSize,
      t.SetWidth, t.SetHeight, t.SetShown, t.SetVertexColor, t.SetBlendMode,
      t.Hide, t.Show = noop, noop, noop, noop, noop, noop, noop, noop, noop, noop, noop, noop
    t.SetTexture = function(_, v) t.texture = v end
    t.GetTexture = function() return t.texture end
    return t
  end
  local function makeFontString()
    local fs = { text = "" }
    local function noop() end
    fs.SetPoint, fs.SetAllPoints, fs.SetTextColor, fs.SetJustifyH, fs.SetShown,
      fs.Hide, fs.Show = noop, noop, noop, noop, noop, noop, noop
    fs.SetText = function(_, v) fs.text = tostring(v) end
    fs.GetText = function() return fs.text end
    return fs
  end
  local function makeAnimGroup(frame)
    local ag = { scripts = {}, animations = {}, frame = frame }
    function ag:CreateAnimation(kind)
      local a = { kind = kind, duration = 0 }
      function a:SetDuration(d) self.duration = d end
      function a:SetFromAlpha(v) self.from = v end
      function a:SetToAlpha(v) self.to = v end
      function a:SetOffset(x, y) self.dx, self.dy = x, y end
      function a:SetSmoothing() end
      function a:SetOrder() end
      self.animations[#self.animations + 1] = a
      return a
    end
    function ag:SetScript(k, fn) self.scripts[k] = fn end
    function ag:GetScript(k) return self.scripts[k] end
    function ag:IsPlaying() return self.playing == true end
    function ag:Play()
      local dur = 0
      for _, a in ipairs(self.animations) do if a.duration > dur then dur = a.duration end end
      self.playing = true
      self.ticket = schedule(dur, function()
        self.playing = false
        self.ticket = nil
        for _, a in ipairs(self.animations) do
          if a.kind == "Alpha" and a.to and self.frame and self.frame.SetAlpha then
            self.frame:SetAlpha(a.to)
          end
        end
        local cb = self.scripts.OnFinished
        if cb then cb() end
      end)
      return true
    end
    function ag:Stop()
      if self.ticket then self.ticket.cancelled = true; self.ticket = nil end
      self.playing = false
    end
    function ag:Finish()
      if self.ticket then self.ticket.cancelled = true; self.ticket = nil end
      self.playing = false
      local cb = self.scripts.OnFinished
      if cb then cb() end
    end
    return ag
  end

  local function makeFrame(kind, name, parent, template)
    local f = { kind = kind, name = name, parent = parent, template = template,
      scripts = {}, events = {}, alpha = 1, shown = true }
    local function noop() end
    f.RegisterEvent = function(_, e) f.events[e] = true end
    f.UnregisterEvent = function(_, e) f.events[e] = nil end
    f.IsEventRegistered = function(_, e) return f.events[e] == true end
    f.SetScript = function(_, k, fn) f.scripts[k] = fn end
    f.GetScript = function(_, k) return f.scripts[k] end
    f.HookScript = noop
    f.SetPoint = function(self, p, _, _, x, y) self.point, self.x, self.y = p, x, y end
    f.GetPoint = function(self) return self.point or "TOP", nil, "TOP", self.x or 0, self.y or -140 end
    f.ClearAllPoints = noop
    f.SetAllPoints, f.SetSize, f.SetWidth, f.SetHeight, f.SetScale,
      f.SetFrameStrata, f.SetFrameLevel, f.SetParent, f.SetClampedToScreen,
      f.SetBackdrop, f.SetBackdropColor, f.SetBackdropBorderColor, f.EnableMouse,
      f.RegisterForClicks, f.SetMovable, f.RegisterForDrag, f.StartMoving,
      f.StopMovingOrSizing, f.SetText = noop, noop, noop, noop, noop, noop, noop, noop, noop, noop,
      noop, noop, noop, noop, noop, noop, noop, noop, noop, noop
    f.GetFrameLevel = function() return 1 end
    f.GetFrameStrata = function() return "HIGH" end
    f.SetAlpha = function(self, a) self.alpha = a end
    f.GetAlpha = function(self) return self.alpha end
    f.Show = function(self) self.shown = true end
    f.Hide = function(self) self.shown = false end
    f.IsShown = function(self) return self.shown == true end
    f.CreateTexture = function() return makeTexture() end
    f.CreateFontString = function() return makeFontString() end
    f.CreateAnimationGroup = function() return makeAnimGroup(f) end
    if name then _G[name] = f end
    setmetatable(f, { __index = function(_, k)
      if type(k) == "string" and k:match("^[A-Z]") then return function() end end
      return nil
    end })
    return f
  end

  local chat = {}
  _G.DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) chat[#chat + 1] = tostring(m) end }
  _G.SlashCmdList = {}
  _G.CreateFrame = makeFrame
  _G.UIParent = makeFrame("Frame", "UIParent")

  -- The two governed surfaces: lockdown and bag visibility, both mutable
  -- so a scenario can raise the toast in one state and click in another.
  local lockdown = false
  local bagsUp = opts.bagsUp == true
  _G.InCombatLockdown = function() return lockdown end
  _G.ContainerFrame1 = { IsShown = function() return bagsUp end }

  local calls = {}
  _G.OpenAllBags = function() calls[#calls + 1] = "OpenAllBags" end
  _G.OpenBackpack = function() calls[#calls + 1] = "OpenBackpack" end
  _G.GetTime = function() return clock end
  _G.GetLocale = function() return "enUS" end
  _G.C_Item = {
    GetItemIconByID = function() error("no icon in the harness") end,
    GetItemInfo = function() error("no item info in the harness") end,
    GetItemInfoInstant = function() error("no item info in the harness") end,
  }
  _G.C_PlayerInfo = { CanUseItem = function() return true end }
  _G.C_Map = { GetBestMapForUnit = function() return 0 end }
  _G.Verdict = {}
  _G.ChestAdvisor = nil
  _G.ChestAdvisorDB = { role = {}, toast = {} }
  _G.ChestAdvisorToast = nil

  local pkg = {
    Print = function(_, m) chat[#chat + 1] = tostring(m) end,
    modules = {}, modState = {},
  }
  pkg.IsModuleEnabled = function() return true end
  pkg.RegisterModule = function() end

  local chunk, loadErr = loadfile(ADVISOR)
  check(chunk ~= nil, "loadfile ChestAdvisor.lua: " .. tostring(loadErr))
  if not chunk then return end
  local ok, runErr = pcall(chunk, "MightiePack", pkg)
  check(ok, "ChestAdvisor.lua loads: " .. tostring(runErr))
  if not ok then return end
  ChestAdvisor._initToastSurface()
  ChestAdvisor._initLogAndSlash()

  -- The flash is the handler's leaf, not its decision: spy on it (the
  -- handler reaches it through the ChestAdvisor table at click time).
  local flashes = {}
  ChestAdvisor.flashUpgradeCell = function(link)
    flashes[#flashes + 1] = link
    return true
  end

  -- Raise a real toast with a real link: silent baseline first, then news.
  ChestAdvisor._maybeToastUpgrades({
    ["[Baseline Vest]"] = { verdict = "UPGRADE", id = 100, bag = 0, slot = 1 },
  })
  ChestAdvisor._maybeToastUpgrades({
    [TOAST_LINK] = { verdict = "UPGRADE", id = 101, bag = 0, slot = 2 },
  })
  local st = ChestAdvisor.toastState()
  check(st and st.shown == true, "the linked toast is on screen before the click")
  local f = _G.ChestAdvisorToast
  check(f ~= nil and type(f.scripts.OnClick) == "function", "the toast carries its click handler")
  if not (f and type(f.scripts.OnClick) == "function") then return end

  lockdown = opts.combat == true
  for i = #chat, 1, -1 do chat[i] = nil end
  f.scripts.OnClick(f, "LeftButton")

  body({
    calls = calls,
    flashes = flashes,
    chat = chat,
    step = step,
  })
end

toastScenario({ combat = true, bagsUp = false }, function(c)
  check(#c.calls == 0, "A1: in combat with bags down, no bag opener is called (got "
    .. table.concat(c.calls, ",") .. ")")
  check(#c.flashes == 0, "A1: bags down — no flash (nothing on screen to flash)")
  check(countQuiet(c.chat) == 1, "A1: the quiet line prints exactly once (got "
    .. countQuiet(c.chat) .. " of " .. #c.chat .. " line(s))")
  check(c.chat[1] == "|cffd79b35Touchstone:|r " .. QUIET,
    "A1: the line is the channel's own format (got: " .. tostring(c.chat[1]) .. ")")
end)

toastScenario({ combat = true, bagsUp = true }, function(c)
  check(#c.calls == 0, "A2: in combat with bags up, no bag opener is called (got "
    .. table.concat(c.calls, ",") .. ")")
  check(#c.flashes == 1 and c.flashes[1] == TOAST_LINK,
    "A2: the flash still runs, on the toast item's link (got " .. #c.flashes .. ")")
  check(countQuiet(c.chat) == 0, "A2: bags up — no quiet line")
end)

toastScenario({ combat = false, bagsUp = false }, function(c)
  check(#c.calls == 2 and c.calls[1] == "OpenAllBags" and c.calls[2] == "OpenBackpack",
    "A3: out of combat the openers run as before, OpenAllBags then OpenBackpack (got "
    .. table.concat(c.calls, ",") .. ")")
  check(#c.flashes == 1 and c.flashes[1] == TOAST_LINK,
    "A3: the flash follows the openers, on the item's link")
  check(countQuiet(c.chat) == 0, "A3: out of combat — no quiet line")
end)

toastScenario({ combat = false, bagsUp = true }, function(c)
  check(#c.calls == 2 and c.calls[1] == "OpenAllBags" and c.calls[2] == "OpenBackpack",
    "A4: out of combat with bags up, the calls are A3's, unchanged (got "
    .. table.concat(c.calls, ",") .. ")")
  check(#c.flashes == 1 and c.flashes[1] == TOAST_LINK, "A4: the flash still follows")
  check(countQuiet(c.chat) == 0, "A4: out of combat — no quiet line")
end)

-- ═══ Part B: the Upgrades row click (real UpgradesTab.lua) ═════════════
-- The wowclient harness, as tests/touchstone_shift_link_spec.lua drives
-- the same rows. openBags reads the openers and the lockdown flag at call
-- time, so each case re-stubs, clears the recorders, and clicks the real
-- row's real handler.
local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install({ width = 1920, height = 1080 })

local lockdownB = false
InCombatLockdown = function() return lockdownB end
local bagsUpB = false
_G.ContainerFrame1 = { IsShown = function() return bagsUpB end }

local callsB = {}
local function recorder(name)
  return function() callsB[#callsB + 1] = name end
end
local OPENER_NAMES = { "OpenAllBags", "ToggleAllBags", "OpenBackpack", "ToggleBackpack" }
local function setOpeners(present)
  for _, name in ipairs(OPENER_NAMES) do
    if present[name] then _G[name] = recorder(name) else _G[name] = nil end
  end
end
local ALL_OPENERS = { OpenAllBags = true, ToggleAllBags = true, OpenBackpack = true, ToggleBackpack = true }
setOpeners(ALL_OPENERS)

-- SF.Print rides Lua's print; record it for the length of Part B (the
-- spec's own output goes through io.write, never print).
local printed = {}
local realPrint = print
print = function(...)
  local parts = {}
  for i = 1, select("#", ...) do parts[#parts + 1] = tostring(select(i, ...)) end
  printed[#printed + 1] = table.concat(parts, "\t")
end

local pkgB = { PackVersion = function() return "0.5.0" end }
_G.MightiePack = pkgB
StatForgeDB = { ui = { scale = 1 }, firstUse = false }
tinsert = table.insert
tremove = table.remove
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
ChestAdvisor = {
  getVerdicts = function()
    return {
      ["[Amber Chain Vest]"] = { verdict = "UPGRADE", id = 1001, slotWord = "Chest",
        reason = "more spell power than the equipped robe" },
    }
  end,
  getLog = function() return {} end,
}

local function loadTab(path)
  local chunk, err = loadfile(root .. "/MightiePack/Modules/Touchstone/" .. path)
  check(chunk ~= nil, "loadfile " .. path .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkgB)
  check(ok, "load " .. path .. ": " .. tostring(e))
end
loadTab("Constants.lua")
loadTab("UI.lua")
loadTab("UpgradesTab.lua")

local SF = _G.StatForge
check(type(SF) == "table" and type(SF.ShowMain) == "function", "the window loads")
if type(SF) == "table" and type(SF.ShowMain) == "function" then
  SF.ShowMain("upgrades")
  local content = SF.GetContentFrame()
  local main = content and content:GetParent()

  local function findNamed(frame, name, seen)
    if type(frame) ~= "table" then return nil end
    if frame.Name == name then return frame end
    seen = seen or {}
    if seen[frame] then return nil end
    seen[frame] = true
    for _, child in ipairs(frame:GetChildren()) do
      local hit = findNamed(child, name, seen)
      if hit then return hit end
    end
    return nil
  end

  local row = findNamed(main, "TouchstoneUpgradeRow1")
  check(row ~= nil, "the first Upgrades row exists")
  if row then
    local handler = row:GetScript("OnClick")
    check(type(handler) == "function", "the row carries an OnClick handler")
    local function clickRow()
      for i = #callsB, 1, -1 do callsB[i] = nil end
      for i = #printed, 1, -1 do printed[i] = nil end
      handler(row, "LeftButton")
    end

    lockdownB, bagsUpB = true, false
    setOpeners(ALL_OPENERS)
    clickRow()
    check(#callsB == 0, "B1: in combat with bags down, no bag opener is called (got "
      .. table.concat(callsB, ",") .. ")")
    check(countQuiet(printed) == 1, "B1: the quiet line prints exactly once (got "
      .. countQuiet(printed) .. " of " .. #printed .. " line(s))")

    lockdownB, bagsUpB = true, true
    clickRow()
    check(#callsB == 0, "B2: in combat with bags up, no bag opener is called (got "
      .. table.concat(callsB, ",") .. ")")
    check(countQuiet(printed) == 0, "B2: bags up — no quiet line")

    lockdownB, bagsUpB = false, false
    setOpeners(ALL_OPENERS)
    clickRow()
    check(#callsB == 1 and callsB[1] == "OpenAllBags",
      "B3: out of combat the first available opener runs — OpenAllBags (got "
      .. table.concat(callsB, ",") .. ")")
    check(countQuiet(printed) == 0, "B3: out of combat — no quiet line")

    setOpeners({ ToggleAllBags = true, OpenBackpack = true, ToggleBackpack = true })
    clickRow()
    check(#callsB == 1 and callsB[1] == "ToggleAllBags",
      "B4: OpenAllBags absent — ToggleAllBags is next (got " .. table.concat(callsB, ",") .. ")")

    setOpeners({ ToggleBackpack = true })
    clickRow()
    check(#callsB == 1 and callsB[1] == "ToggleBackpack",
      "B5: only ToggleBackpack present — it runs (got " .. table.concat(callsB, ",") .. ")")
    setOpeners(ALL_OPENERS)
  end
end
print = realPrint

-- ═══ S1: the wiring is in the shipped sources ═══════════════════════════
for _, path in ipairs({
  "ChestAdvisor/ChestAdvisor.lua",
  "UpgradesTab.lua",
}) do
  local fh = assert(io.open(root .. "/MightiePack/Modules/Touchstone/" .. path, "rb"))
  local text = fh:read("*a")
  fh:close()
  check(text:find(QUIET, 1, true) ~= nil,
    "S1: " .. path .. " carries the guard's quiet line verbatim")
  check(text:find("InCombatLockdown", 1, true) ~= nil,
    "S1: " .. path .. " reads the lockdown flag")
end

if failed > 0 then
  io.stderr:write(tostring(failed) .. " check(s) failed\n")
  os.exit(1)
end
io.write("PASS: in combat neither the toast's left click nor the Upgrades row "
  .. "click calls a bag opener — bags up still flash / need nothing, bags "
  .. "down print the one quiet line; out of combat both sites call exactly "
  .. "what they called before the guard.\n")
