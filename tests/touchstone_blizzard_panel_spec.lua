-- touchstone_blizzard_panel_spec.lua — B2 (Wonder audit Part B): the
-- Blizzard settings panel for Touchstone is a dead end.
--
-- THE GAP. AddOns → Touchstone showed one sentence ("In-game item advisor.
-- Open it with /ts.") — no button, no pointer to anything — while the
-- compartment entry beside it already opens the window. A player who looks
-- in the standard place found a wall. (This is also the Nov audit tail's
-- C6 item.)
--
-- WHAT THIS FILE PINS:
--   1. the canvas registration still happens, panel named "Touchstone";
--   2. the panel carries a button labelled "Open Touchstone";
--   3. clicking it calls SF.ToggleMain (the same opener the compartment
--      entry uses) — spied, so the wiring is what is asserted, not a
--      window-state guess;
--   4. the panel names where module on/off lives: a line mentioning the
--      MightiePack panel;
--   5. the legacy InterfaceOptions path gets the same filled panel, not
--      the bare frame it used to register.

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
tinsert, tremove, tsort = table.insert, table.remove, table.sort
format = string.format
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end

-- A fake modern Settings API, installed before the modules enable so the
-- canvas path runs and hands us the panel it registered.
local captured = {}
Settings = {
  RegisterCanvasLayoutCategory = function(panel, name)
    captured.panel, captured.name = panel, name
    return { __panel = panel, __name = name }
  end,
  RegisterAddOnCategory = function(category)
    captured.category = category
  end,
}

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
local okEnable, errEnable = pcall(pkg.EnableModules)
check(okEnable, "the enabled modules start: " .. tostring(errEnable))

local SF = rawget(_G, "StatForge")
check(type(SF) == "table", "the vendored body exists")

local function panelChildren(panel)
  -- The client stub's GetChildren returns a table; the real client returns
  -- varargs. Accept either shape.
  if type(panel) ~= "table" or type(panel.GetChildren) ~= "function" then return {} end
  local kids = panel:GetChildren()
  if type(kids) == "table" and (kids[1] == nil or type(kids[1]) == "table") then return kids end
  return { kids }
end

local function findButton(panel)
  if type(panel) == "table" and type(panel.openButton) == "table" then
    return panel.openButton
  end
  for _, c in ipairs(panelChildren(panel)) do
    if c.kind == "Button" and type(c.GetText) == "function" and c:GetText() == "Open Touchstone" then
      return c
    end
  end
  return nil
end

local function panelTexts(panel)
  local texts = {}
  for _, c in ipairs(panelChildren(panel)) do
    if type(c.GetText) == "function" then
      local t = c:GetText()
      if type(t) == "string" then texts[#texts + 1] = t end
    end
  end
  return texts
end

local function anyText(panel, needle)
  for _, t in ipairs(panelTexts(panel)) do
    if t:find(needle, 1, true) then return true end
  end
  return false
end

-- ── the canvas path ──────────────────────────────────────────────────────
check(SF._settingsRegistered == "canvas",
  "1. the canvas registration ran (got " .. tostring(SF._settingsRegistered) .. ")")
check(type(captured.panel) == "table" and captured.name == "Touchstone",
  "1. the registered panel is named Touchstone")
local panel = captured.panel
if type(panel) == "table" then
  local btn = findButton(panel)
  check(btn ~= nil, "2. the panel carries an 'Open Touchstone' button")
  check(anyText(panel, "MightiePack"),
    "4. a line names the MightiePack panel as where on/off lives")
  if btn ~= nil then
    local calls = 0
    local orig = SF.ToggleMain
    SF.ToggleMain = function() calls = calls + 1 end
    check(type(btn.scripts) == "table" and type(btn.scripts.OnClick) == "function",
      "3. the button has an OnClick script")
    if type(btn.scripts) == "table" and type(btn.scripts.OnClick) == "function" then
      btn.scripts.OnClick(btn)
    end
    SF.ToggleMain = orig
    check(calls == 1, "3. clicking the button calls SF.ToggleMain exactly once (got " .. calls .. ")")
  end
end

-- ── the legacy path gets the same filled panel ───────────────────────────
local legacyPanel = nil
local savedSettings = Settings
Settings = nil
_G.InterfaceOptions_AddCategory = function(p) legacyPanel = p end
SF._settingsRegistered = nil
local okLegacy = SF.RegisterBlizzardSettings()
check(okLegacy == true and SF._settingsRegistered == "legacy",
  "5. the legacy registration ran")
check(type(legacyPanel) == "table" and findButton(legacyPanel) ~= nil,
  "5. the legacy panel carries the 'Open Touchstone' button too")
check(type(legacyPanel) == "table" and anyText(legacyPanel, "MightiePack"),
  "5. the legacy panel names the MightiePack panel too")
Settings = savedSettings
_G.InterfaceOptions_AddCategory = nil

-- ── B4-20: duplicate-registration guards ─────────────────────────────────
do
  local settingsCalls = 0
  local prevSettings = Settings
  Settings = {
    RegisterCanvasLayoutCategory = function(p, n)
      settingsCalls = settingsCalls + 1
      return { __panel = p, __name = n }
    end,
    RegisterAddOnCategory = function() end,
  }
  SF._settingsRegistered = nil
  check(SF.RegisterBlizzardSettings() == true and settingsCalls == 1,
    "B4-20: first RegisterBlizzardSettings registers once")
  check(SF.RegisterBlizzardSettings() == true and settingsCalls == 1,
    "B4-20: second RegisterBlizzardSettings is a no-op")
  Settings = prevSettings

  local compCalls = 0
  local prevComp = AddonCompartmentFrame
  AddonCompartmentFrame = {
    RegisterAddon = function() compCalls = compCalls + 1 end,
  }
  SF._compartmentRegistered = nil
  check(SF.RegisterCompartment() == true and compCalls == 1,
    "B4-20: first RegisterCompartment registers once")
  check(SF.RegisterCompartment() == true and compCalls == 1,
    "B4-20: second RegisterCompartment is a no-op")
  AddonCompartmentFrame = prevComp

  local count = 0
  for i = 1, #UISpecialFrames do
    if UISpecialFrames[i] == "StatForgeMainFrame" then count = count + 1 end
  end
  check(count <= 1, "B4-20: StatForgeMainFrame appears at most once in UISpecialFrames (got " .. count .. ")")
  local uiFh = assert(io.open(root .. "/MightiePack/Modules/Touchstone/UI.lua", "r"))
  local uiSrc = uiFh:read("*a")
  uiFh:close()
  check(uiSrc:find('UISpecialFrames[i] == "StatForgeMainFrame"', 1, true) ~= nil,
    "B4-20: UI.lua guards UISpecialFrames insertion against duplicates")
end

io.stderr:write(checks .. " checks, " .. failed .. " failed\n")
os.exit(failed == 0 and 0 or 1)
