-- touchstone_marks_probe_spec.lua — audit round 2, PR F (B-tests).
--
-- Two vendored surfaces that had no spec of their own:
--
--   * The Marks DRIVER (ChestAdvisor/Marks.lua): one shared clock, started
--     by the first attach and stopped by the last detach. The legs drive
--     the real file against a fake client and read the driver's own state
--     surface (Marks.State / Running / Visible) — attach starts it, a
--     second attach shares it, detach of the last arrow stops it, and the
--     parked-animation seam (SetAnimated(false)) never starts it.
--
--   * The Probe ARMS (Probe.lua): SF.RunDeepProbe must never throw on a
--     client missing the APIs it probes (every row answers ABSENT), a
--     throwing API is reported as THREW, a secret value is described as
--     SECRET without being read, and SF.StatProbe declines quietly when
--     the item surface is missing.
--
-- Run from the repo root:  lua5.1 tests/touchstone_marks_probe_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."

local failed = 0
local function check(cond, msg)
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

-- ═══ The Marks driver ════════════════════════════════════════════════════
do
  local function newTexture()
    local t = {}
    function t:SetColorTexture() end
    function t:SetTexture() end
    function t:SetSize() end
    function t:SetPoint() end
    function t:SetVertexColor() end
    function t:SetBlendMode() end
    function t:SetAlpha() end
    return t
  end
  local function newFrame()
    local f = { scripts = {}, shown = false }
    function f:SetSize() end
    function f:SetFrameLevel() end
    function f:GetFrameLevel() return 10 end
    function f:EnableMouse() end
    function f:SetSnapToPixelGrid() end
    function f:CreateTexture() return newTexture() end
    function f:SetShown(v) self.shown = v and true or false end
    function f:IsShown() return self.shown end
    function f:SetScript(k, fn) self.scripts[k] = fn end
    function f:GetScript(k) return self.scripts[k] end
    function f:SetPoint() end
    return f
  end
  CreateFrame = function() return newFrame() end
  local clockNow = 100
  GetTime = function() return clockNow end
  _G.StatForge = nil

  local chunk, err = loadfile(root
    .. "/MightiePack/Modules/Touchstone/ChestAdvisor/Marks.lua")
  check(chunk ~= nil, "loadfile Marks.lua: " .. tostring(err))
  if chunk then
    local ok, e = pcall(chunk)
    check(ok, "load Marks.lua: " .. tostring(e))
  end
  local Marks = _G.TouchstoneMarks
  check(type(Marks) == "table", "Marks published its table")
  if type(Marks) ~= "table" then os.exit(1) end

  -- The motion formula, asserted as numbers (the card's own constants).
  check(math.abs(Marks.up(0) - 0) < 1e-9, "up(0) is rest")
  check(math.abs(Marks.up(0.8) - 1) < 1e-6, "up(half period) is the top")
  check(math.abs(Marks.offset(0.8) - 2) < 1e-6, "the bob travels 2px")
  local spec = Marks.Spec()
  check(spec.PERIOD == 1.6 and spec.SIZE == 15 and spec.MAX_FPS == 30,
    "Marks.Spec states the card's constants")

  -- Idle: no driver, nothing running.
  check(Marks.Visible() == 0 and Marks.Running() == false,
    "an idle Marks has no arrows and no driver")

  -- First attach starts the one driver.
  local btnA, btnB = newFrame(), newFrame()
  local arrowA = Marks.Attach(btnA)
  check(type(arrowA) == "table", "attach builds an arrow frame")
  check(Marks.Visible() == 1, "one arrow is registered")
  check(Marks.Running() == true, "the driver runs while an arrow shows")
  check(type(Marks.Driver()) == "table", "the driver frame exists")

  -- A second attach shares the same driver and the same clock.
  Marks.Attach(btnB)
  check(Marks.Visible() == 2, "two arrows are registered")
  local st = Marks.State()
  check(st.arrows == 2 and st.running == true, "State reports both arrows")

  -- Detaching one keeps the driver; detaching the last stops it.
  Marks.Detach(btnA)
  check(Marks.Visible() == 1 and Marks.Running() == true,
    "the driver survives while one arrow remains")
  Marks.Detach(btnB)
  check(Marks.Visible() == 0 and Marks.Running() == false,
    "the driver stops when the last arrow detaches")

  -- The parked seam: animation off means attach never starts the driver.
  Marks.SetAnimated(false)
  local btnC = newFrame()
  Marks.Attach(btnC)
  check(Marks.Visible() == 1 and Marks.Running() == false,
    "parked animation: the arrow rests and the driver never starts")
  Marks.DetachAll()
  check(Marks.Visible() == 0, "DetachAll clears the registry")
  Marks.SetAnimated(true)

  -- P1 (fix batch 4): bags closed — no arrow's button visible — the
  -- driver keeps running but places nothing; the moment a button is
  -- visible again, placement resumes on the next tick.
  local btnHidden = newFrame()
  btnHidden.IsVisible = function() return false end
  Marks.Attach(btnHidden)
  check(Marks.Running() == true,
    "P1. the driver runs while an arrow is registered")
  local drv = Marks.Driver()
  local tickFn = type(drv) == "table" and drv.scripts
    and drv.scripts.OnUpdate or nil
  check(type(tickFn) == "function", "P1. the driver frame carries the tick")
  if type(tickFn) == "function" then
    local before = Marks.State().placedTicks
    clockNow = clockNow + 1
    tickFn(drv)
    clockNow = clockNow + 1
    tickFn(drv)
    check(Marks.State().placedTicks == before,
      "P1. no placement lands while every button is hidden")
    btnHidden.IsVisible = function() return true end
    clockNow = clockNow + 1
    tickFn(drv)
    check(Marks.State().placedTicks > before,
      "P1. placement resumes the moment a button is visible")
  end
  Marks.DetachAll()

  -- P1, the mixed case: one hidden button and one visible — placement
  -- still lands (the visible arrow needs its frames). And a button
  -- whose IsVisible throws counts as visible, never frozen.
  local btnMixHidden = newFrame()
  btnMixHidden.IsVisible = function() return false end
  local btnMixShown = newFrame()
  btnMixShown.IsVisible = function() return true end
  Marks.Attach(btnMixHidden)
  Marks.Attach(btnMixShown)
  local drv2 = Marks.Driver()
  local tick2 = type(drv2) == "table" and drv2.scripts
    and drv2.scripts.OnUpdate or nil
  if type(tick2) == "function" then
    local before2 = Marks.State().placedTicks
    clockNow = clockNow + 1
    tick2(drv2)
    check(Marks.State().placedTicks > before2,
      "P1. one visible button is enough — placement lands")
  end
  Marks.DetachAll()
  local btnErr = newFrame()
  btnErr.IsVisible = function() error("client refused", 0) end
  Marks.Attach(btnErr)
  local drv3 = Marks.Driver()
  local tick3 = type(drv3) == "table" and drv3.scripts
    and drv3.scripts.OnUpdate or nil
  if type(tick3) == "function" then
    local before3 = Marks.State().placedTicks
    clockNow = clockNow + 1
    tick3(drv3)
    check(Marks.State().placedTicks > before3,
      "P1. an unreadable visibility counts as visible")
  end
  Marks.DetachAll()
end

-- ═══ The Probe arms ══════════════════════════════════════════════════════
do
  _G.StatForge = { VERSION = "0.8.3", TOC_INTERFACE = 16001,
    Print = function() end }
  date = os.date  -- the client's global alias for os.date
  -- A bare client: nothing the probe reads exists.
  local chunk, err = loadfile(root .. "/MightiePack/Modules/Touchstone/Probe.lua")
  check(chunk ~= nil, "loadfile Probe.lua: " .. tostring(err))
  if chunk then
    local ok, e = pcall(chunk)
    check(ok, "load Probe.lua: " .. tostring(e))
  end
  local SF = _G.StatForge
  check(type(SF.RunDeepProbe) == "function", "the deep probe arm exists")

  local ok, lines = pcall(SF.RunDeepProbe)
  check(ok and type(lines) == "table" and #lines > 10,
    "RunDeepProbe answers lines on a bare client")
  if ok and type(lines) == "table" then
    check(lines[1] == "Touchstone deep probe", "the report names itself")
    local sawAbsent = false
    for _, line in ipairs(lines) do
      if line:find("= ABSENT", 1, true) then sawAbsent = true end
    end
    check(sawAbsent, "missing APIs are reported ABSENT, never thrown")
  end

  -- A throwing API is a THREW row, not a raised error.
  GetBuildInfo = function() error("client refused", 0) end
  local ok2, lines2 = pcall(SF.RunDeepProbe)
  check(ok2 and type(lines2) == "table",
    "RunDeepProbe survives a throwing API")
  if ok2 and type(lines2) == "table" then
    local sawThrew = false
    for _, line in ipairs(lines2) do
      if line:find("GetBuildInfo = THREW", 1, true) then sawThrew = true end
    end
    check(sawThrew, "a throwing API is reported as a THREW row")
  end
  GetBuildInfo = nil

  -- A secret value is described as SECRET, never read into the report.
  local SECRET = 99.125001
  issecretvalue = function(v) return v == SECRET end
  UnitLevel = function() return SECRET end
  local ok3, lines3 = pcall(SF.RunDeepProbe)
  check(ok3 and type(lines3) == "table", "RunDeepProbe survives a secret")
  if ok3 and type(lines3) == "table" then
    local sawSecret, leaked = false, false
    for _, line in ipairs(lines3) do
      if line:find("UnitLevel", 1, true) and line:find("SECRET", 1, true) then
        sawSecret = true
      end
      if line:find("99.125001", 1, true) then leaked = true end
    end
    check(sawSecret, "a secret read is described as SECRET")
    check(not leaked, "the secret's value never reaches the report")
  end
  issecretvalue = nil
  UnitLevel = nil

  -- StatProbe with no item surface declines quietly.
  local ok4 = pcall(SF.StatProbe, nil)
  check(ok4, "StatProbe declines quietly with no item surface")

  -- B4-16: secret UnitLevel/UnitName in SaveDeepProbe and secret GetItemInfo name in StatProbe.
  local SECRET_STR = "SECRETTEXT"
  local savedDB = StatForgeDB
  local savedItem = C_Item
  local savedTime = time
  time = os.time
  local savedPrints = {}
  local origPrint = SF.Print
  SF.Print = function(m) savedPrints[#savedPrints + 1] = tostring(m) end
  issecretvalue = function(v)
    if v == SECRET_STR then return true end
    return false
  end
  UnitLevel = function() return SECRET_STR end
  UnitName = function() return SECRET_STR end
  StatForgeDB = {}
  local okSave, errSave = pcall(SF.SaveDeepProbe)
  check(okSave and type(StatForgeDB.deepProbe) == "table"
    and StatForgeDB.deepProbe.level == "SECRET"
    and StatForgeDB.deepProbe.name == "SECRET",
    "B4-16: SaveDeepProbe masks secret level and name (" .. tostring(errSave) .. ")")

  C_Item = {
    GetItemInfo = function() return SECRET_STR end,
    GetItemStats = function() return {} end,
  }
  savedPrints = {}
  local okStat = pcall(SF.StatProbe, "item:12345")
  check(okStat, "B4-16: StatProbe survives secret GetItemInfo name")
  local sawFallback, leakedName = false, false
  for _, line in ipairs(savedPrints) do
    if line:find("item id 12345", 1, true) then sawFallback = true end
    if line:find(SECRET_STR, 1, true) then leakedName = true end
  end
  check(sawFallback and not leakedName, "B4-16: StatProbe falls back to item id without leaking secret name")

  -- B4-16: throwing issecretvalue must not crash describe().
  issecretvalue = function() error("secret check threw", 0) end
  UnitLevel = function() return 40 end
  local okThrow = pcall(SF.RunDeepProbe)
  check(okThrow, "B4-16: RunDeepProbe survives throwing issecretvalue")

  SF.Print = origPrint
  StatForgeDB = savedDB
  C_Item = savedItem
  time = savedTime
  issecretvalue = nil
  UnitLevel = nil
  UnitName = nil
  _G.StatForge = nil
end

if failed == 0 then
  print("touchstone_marks_probe_spec: ok")
else
  print(("touchstone_marks_probe_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
