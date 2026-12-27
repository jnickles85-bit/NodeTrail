-- calm_ui_tab_grey_spec.lua — the Calm UI options page no longer lies when
-- the master switch is off (owner ruling, Dec 26 2026).
--
-- THE REPORT: an Enhancement Shaman on v0.4.45 had every sub-toggle ON and
-- Missing Buff Alerts never fired — the master Calm UI switch was OFF while
-- the sub-toggles under it still showed as on and clickable. Jeremy's
-- ruling: with the master off, the sub-options render GREYED — visible,
-- disabled; with the master on they toggle individually exactly as before.
--
-- What this pins:
--   1. MASTER OFF -> all seven subs in C.SUB_ORDER are disabled
--      (IsEnabled() false, mouse off) and their labels are painted in the
--      muted token; the checked state still shows the stored value.
--   2. MASTER ON -> all seven are enabled again immediately (no reload) and
--      their labels are back to the normal token; each sub toggles on
--      click exactly as today.
--   3. THE STORED VALUE SURVIVES: greying never rewrites cfg.subs — a sub
--      left on before the master was turned off is still on when it comes
--      back, and a stray click while the master is off changes nothing.
--   4. NO CONFIG SHAPE CHANGE: the tabs only read cfg.subs[key] == true.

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

_G.MightiePackDB = nil
_G.SlashCmdList = {}

local pkg = {}
local function loadChunk(rel, ...)
  local chunk, err = loadfile(root .. "/MightiePack/" .. rel)
  assert(chunk, "loadfile(" .. rel .. "): " .. tostring(err))
  return chunk(...)
end
loadChunk("ErrorHandler.lua", "MightiePack", pkg)
loadChunk("Core.lua", "MightiePack", pkg)
loadChunk("Modules.lua", "MightiePack", pkg)
loadChunk("Theme.lua", "MightiePack", pkg)
loadChunk("Modules/CalmUI/Core.lua", "MightiePack", pkg)
loadChunk("Modules/CalmUI/Fonts.lua", "MightiePack", pkg)
loadChunk("Window.lua", "MightiePack", pkg)
loadChunk("Window/CalmUITab.lua", "MightiePack", pkg)
_G.MightiePack = pkg

local W = pkg.Window
local T = pkg.Theme
local Calm = pkg.CalmUI
local TAB = assert(W.CalmUITab, "Window.CalmUITab exported")
check(type(Calm.SUB_ORDER) == "table" and #Calm.SUB_ORDER == 7,
  "C.SUB_ORDER carries the seven subs (" .. tostring(Calm.SUB_ORDER and #Calm.SUB_ORDER) .. ")")

-- Open the page with the master switch OFF (Calm UI is opt-in).
check(type(pkg.SetModuleEnabled) == "function", "SetModuleEnabled available")
pkg.SetModuleEnabled("CalmUI", false)
W.Open("calm_ui")
check(TAB._built == true, "the tab built")
check(Calm.IsMasterEnabled() == false, "fixture: master starts OFF")

local onR, onG, onB, onA = T.R("text")
local offR, offG, offB, offA = T.R("ledgerMuted")
check(onR ~= offR or onG ~= offG or onB ~= offB, "the two label tokens are different colours")

local function labelColour(key)
  local lbl = TAB._subLabels and TAB._subLabels[key]
  if type(lbl) ~= "table" or type(lbl.GetTextColor) ~= "function" then return nil end
  local r, g, b, a = lbl:GetTextColor()
  return { r, g, b, a }
end
local function near(c, r, g, b)
  return type(c) == "table" and c[1] and math.abs(c[1] - r) < 1e-6
    and math.abs(c[2] - g) < 1e-6 and math.abs(c[3] - b) < 1e-6
end

-- Put every sub ON in the config so "kept" is a real state to lose.
local cfg = Calm.GetConfig()
for _, key in ipairs(Calm.SUB_ORDER) do cfg.subs[key] = true end
TAB.Refresh()
local savedBefore = {}
for _, key in ipairs(Calm.SUB_ORDER) do savedBefore[key] = cfg.subs[key] end

-- ── 1. master OFF: every sub greyed (disabled, muted label, still checked)
for _, key in ipairs(Calm.SUB_ORDER) do
  local cb = TAB._subChecks[key]
  check(type(cb) == "table", "sub checkbox exists: " .. key)
  check(cb:IsEnabled() == false, "master OFF -> sub disabled: " .. key)
  check(cb:IsMouseEnabled() == false, "master OFF -> sub mouse off: " .. key)
  check(cb:GetChecked() == true, "master OFF -> the stored ON still paints: " .. key)
  check(near(labelColour(key), offR, offG, offB), "master OFF -> label greyed: " .. key)
  check(type(TAB._subLabels) == "table" and type(TAB._subLabels[key]) == "table", "sub label kept: " .. key)
end

-- ── 2. a stray click while the master is off changes nothing
do
  local cb = TAB._subChecks[Calm.SUB_ORDER[1]]
  local click = cb:GetScript("OnClick")
  check(type(click) == "function", "sub carries an OnClick script")
  if type(click) == "function" then
    cb:SetChecked(false)          -- pretend the client toggled the box first
    click(cb)
  end
  local same = true
  for _, key in ipairs(Calm.SUB_ORDER) do
    if cfg.subs[key] ~= savedBefore[key] then same = false end
  end
  check(same, "a click while the master is off leaves every stored value alone")
  check(TAB._subChecks[Calm.SUB_ORDER[1]]:GetChecked() == true,
    "the greyed box repaints to the stored value after the stray click")
end

-- ── 3. master ON: subs enabled immediately, normal label token, clickable
pkg.SetModuleEnabled("CalmUI", true)
TAB.Refresh()
check(Calm.IsMasterEnabled() == true, "fixture: master ON")
for _, key in ipairs(Calm.SUB_ORDER) do
  local cb = TAB._subChecks[key]
  check(cb:IsEnabled() == true, "master ON -> sub enabled: " .. key)
  check(cb:IsMouseEnabled() == true, "master ON -> sub mouse on: " .. key)
  check(near(labelColour(key), onR, onG, onB), "master ON -> label back to normal: " .. key)
  check(cb:GetChecked() == true, "master ON -> stored ON still shown: " .. key)
end

-- a sub toggles individually, exactly as today
do
  local key = Calm.SUB_ORDER[1]
  local cb = TAB._subChecks[key]
  cb:SetChecked(false)
  cb:GetScript("OnClick")(cb)
  check(cfg.subs[key] == false, "master ON -> click turns a sub off: " .. key)
  check(cb:IsEnabled() == true, "master ON -> the clicked sub stays enabled")
  cb:SetChecked(true)
  cb:GetScript("OnClick")(cb)
  check(cfg.subs[key] == true, "master ON -> click turns it back on: " .. key)
end

-- ── 4. master OFF again: greyed, values kept; master back ON: restored
pkg.SetModuleEnabled("CalmUI", false)
TAB.Refresh()
for _, key in ipairs(Calm.SUB_ORDER) do
  check(TAB._subChecks[key]:IsEnabled() == false, "off -> disabled again: " .. key)
  check(near(labelColour(key), offR, offG, offB), "off -> greyed again: " .. key)
  check(cfg.subs[key] == savedBefore[key], "off -> stored value kept: " .. key)
end
pkg.SetModuleEnabled("CalmUI", true)
TAB.Refresh()
local allKept = true
for _, key in ipairs(Calm.SUB_ORDER) do
  if cfg.subs[key] ~= savedBefore[key] then allKept = false end
  if TAB._subChecks[key]:IsEnabled() ~= true then allKept = false end
  if TAB._subChecks[key]:GetChecked() ~= savedBefore[key] then allKept = false end
end
check(allKept, "master off -> on: every sub clickable again with the state it had")

-- ── 5. the master button's own toggle drives the grey (no reload path)
do
  local btn = TAB._enableBtn
  check(type(btn) == "table", "the Enable/Disable button exists")
  -- currently ON -> click disables
  if type(btn) == "table" and type(btn.GetScript) == "function" then
    local click = btn:GetScript("OnClick")
    if type(click) == "function" then click(btn) end
    check(Calm.IsMasterEnabled() == false, "master button click turns Calm UI off")
    check(TAB._subChecks[Calm.SUB_ORDER[1]]:IsEnabled() == false,
      "the master button's own toggle greys the subs with no reload")
    if type(click) == "function" then click(btn) end
    check(Calm.IsMasterEnabled() == true, "master button click turns Calm UI back on")
    check(TAB._subChecks[Calm.SUB_ORDER[1]]:IsEnabled() == true,
      "and the subs come back without a reload")
  end
end

if failed > 0 then
  io.stderr:write(failed .. " of " .. tostring(checks) .. " checks failed\n")
  os.exit(1)
end
print("calm_ui_tab_grey_spec: " .. tostring(checks) .. " checks ok")
