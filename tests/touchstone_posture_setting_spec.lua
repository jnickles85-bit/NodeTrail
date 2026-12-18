-- touchstone_posture_setting_spec.lua — card t_1b6c4893 (Settings: the
-- three-way Tank posture control in the Touchstone Options tab).
--
-- WHAT THIS PINS, on the SHIPPED files:
--   P1  the Options tab creates one check box per ChestAdvisor.tankPostureOptions
--       entry (Survival-first / Balanced / Threat-first), labelled with the
--       option's own label, registered as host.postureChecks[word] and
--       SF.optionControls.postureChecks[word], with the heading registered as
--       SF.optionControls.postureHeader and reading "Tank posture".
--   P2  a click goes through the REAL command path: fire the box's own
--       OnClick and the shipped /up posture handler (the real
--       SlashCmdList.CHESTADVISOR) writes the canonical word to
--       ChestAdvisorDB.tankPosture — `/up posture` stays the ONE writer — and
--       the tab shows exactly that box checked.
--   P3  the checked box follows ChestAdvisor.tankPosture() on every render:
--       a fresh DB renders Balanced checked and nothing else; a character
--       already set to threat-first via /up posture renders THAT box checked
--       and nothing else.
--   P4  the flow pays for the column: the three boxes share one left edge and
--       stack downward without overlapping, and the About block starts under
--       the last posture box (gearRowHeight measures the posture reach).
--   P5  the /up help sentence is the new one — "(tank specs; persisted per
--       character; default balanced)" — and the stale "Protection paladin"
--       parenthetical is gone.
--
-- AND ITS OWN NON-VACUITY: a mutated copy of the shipped source with the
-- posture build block removed draws NO posture boxes and registers none (the
-- pre-card shape), so the P1 rows cannot pass on a tab that never grew the
-- control.
--
-- The command path is the REAL stack (the same file list
-- touchstone_s2_tank_authority_spec loads): the tab's advisorSlash reaches
-- SlashCmdList.CHESTADVISOR, which is the shipped /up handler, so "clicking a
-- box" is proven to be the command path and not a copy of it.
-- Run from the repo root: lua5.1 tests/touchstone_posture_setting_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."
local TOUCH = root .. "/MightiePack/Modules/Touchstone/"
local MODELS = root .. "/MightiePack/Modules/Models/"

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
tinsert = table.insert
tremove = table.remove
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
MightiePackDB = { modules = {} }
StatForgeDB = { ui = { scale = 1 }, firstUse = false }
local chat = {}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) chat[#chat + 1] = m end }
local function freshDB()
  return { gearFor = "auto", context = "dungeon", role = {}, tooltip = { detail = "full" } }
end
ChestAdvisorDB = freshDB()
InCombatLockdown = function() return false end
UnitAffectingCombat = function() return false end
TooltipDataProcessor = { AddTooltipPostCall = function() end }
Enum = { TooltipDataType = { Item = 0 } }
CreateColor = function(r, g, b)
  return { GetRGB = function() return r, g, b end }
end
function GetInventoryItemID() return nil end
function UnitClass(unit) if unit == "player" then return "Paladin", "PALADIN", 2 end end
function UnitLevel(unit) if unit == "player" then return 48 end end
function UnitName(unit) if unit == "player" then return "Mightie Stank" end end
C_Item = {
  GetItemInfoInstant = function(id) return id, "Item " .. tostring(id), nil, "INVTYPE_SHOULDER", 0, 14, 4 end,
  GetItemInfo = function() return nil end,
  GetItemStats = function() return {} end,
}
C_PlayerInfo = { CanUseItem = function() return true end }
C_TooltipInfo = { GetHyperlink = function() return nil end }

local TOUCH_FILES = {
  "Bootstrap.lua", "Constants.lua", "Weights.lua", "UI.lua",
  "UpgradesTab.lua", "LogTab.lua",
  "ChestAdvisor/Marks.lua", "ChestAdvisor/Verdict.lua",
  "ChestAdvisor/StatOrders.lua",
  "ChestAdvisor/Arbitration.lua", "ChestAdvisor/ChestAdvisor.lua",
  "GearAPI.lua",
}

local function loadStack(pkg)
  local function loadFile(path, label)
    local chunk, err = loadfile(path)
    check(chunk ~= nil, "loadfile " .. label .. ": " .. tostring(err))
    if not chunk then return end
    local ok, e = pcall(chunk, "MightiePack", pkg)
    check(ok, "load " .. label .. ": " .. tostring(e))
  end
  for _, name in ipairs(TOUCH_FILES) do loadFile(TOUCH .. name, name) end
  loadFile(MODELS .. "Tank.lua", "Tank.lua")
  loadFile(MODELS .. "Threat.lua", "Threat.lua")
  loadFile(MODELS .. "TankAuthority.lua", "TankAuthority.lua")
  local CA = _G.ChestAdvisor
  if type(CA) == "table" and type(CA.Enable) == "function" then pcall(CA.Enable) end
  return CA
end
local pkg = { PackVersion = function() return "0.5.0" end, Models = {} }
_G.MightiePack = pkg
local CA = loadStack(pkg)
check(type(CA) == "table" and type(CA.tankPosture) == "function",
  "the shipped stack loads with the posture read surface")
check(type(CA.tankPostureOptions) == "table" and #CA.tankPostureOptions == 3,
  "the advisor offers three postures")
if type(CA) ~= "table" then
  print(("touchstone_posture_setting_spec: %d checks, %d failed (cannot continue: the stack did not load)")
    :format(checks, failed))
  os.exit(1)
end

local function slash(msg)
  chat = {}
  local fn = SlashCmdList.CHESTADVISOR
  local ok, err = pcall(fn, msg)
  check(ok, "/up " .. tostring(msg) .. " ran: " .. tostring(err))
  return table.concat(chat, "\n")
end

-- The smallest StatForge a standalone load of the tab needs — the same stub
-- touchstone_context_anchor_spec uses. Nothing here implements the tab's
-- behaviour: it is the host surface the file reads.
local COLOR = { accent = { 0.4, 0.9, 0.95 }, accentDim = { 0.48, 0.385, 0.2 },
  bg = { 0.055, 0.052, 0.047 }, textMuted = { 0.6, 0.6, 0.6 } }
local function makeSF()
  local SF = {}
  SF.Colors = COLOR
  SF.optionControls = {}
  SF.VERSION = "spec"
  SF.RegisterTab = function(name, render) SF._tab = { name = name, render = render } end
  function SF.UI_CreateLabel(parent, text)
    local fs = parent:CreateFontString()
    fs:SetText(text or "")
    return fs
  end
  function SF.UI_CreateButton(parent, text, w, h)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(w or 100, h or 24)
    b:SetText(text or "")
    return b
  end
  function SF.UI_SetAccent() end
  function SF.UI_AccentText(s) return s end
  function SF.Accent(s) return "|cff66e6f2" .. tostring(s) .. "|r" end
  function SF.RepaintAccent() end
  function SF.SetTheme() end
  function SF.LogTabState() return {} end
  function SF.UpgradesTabState() return {} end
  function SF.ThemeAccent() return COLOR.accent end
  function SF.OnAccentRepaint() end
  function SF.GetWindowScale() return 1 end
  function SF.SetWindowScale() end
  function SF.WindowScaleBounds() return 0.5, 1.5 end
  function SF.ShowDiagnosticsPanel() end
  function SF.UpdateMinimapButton() end
  return SF
end

local function loadTab(source, sf)
  local savedSF = StatForge
  StatForge = sf
  local loader = loadstring or load
  local chunk, err = loader(source, "OptionsTab")
  local ok, e = false, err
  if chunk then ok, e = pcall(chunk) end
  StatForge = savedSF
  check(ok, "the shipped OptionsTab.lua loads: " .. tostring(e))
  return sf._tab
end

local hostCount = 0
local function rendered(tab)
  hostCount = hostCount + 1
  local host = CreateFrame("Frame", "TouchstonePostureHost" .. hostCount, UIParent)
  host:SetSize(900, 441)
  tab.render(host)
  return host
end

local PATH = TOUCH .. "OptionsTab.lua"
local fh = assert(io.open(PATH, "rb"))
local SOURCE = fh:read("*a"):gsub("\r\n", "\n")
fh:close()

-- ── the shipped file ───────────────────────────────────────────────────────
local sf = makeSF()
local tab = loadTab(SOURCE, sf)
check(type(tab) == "table" and type(tab.render) == "function",
  "the tab registers its render with SF.RegisterTab")

ChestAdvisorDB = freshDB()
local host = rendered(tab)
local opts = CA.tankPostureOptions
local boxes = {}
-- P1
for i, opt in ipairs(opts) do
  local cb = host.postureChecks and host.postureChecks[opt.word] or nil
  check(cb ~= nil, "P1: a posture check box exists for " .. opt.word)
  boxes[i] = cb
  if cb and cb.label then
    check(cb.label:GetText() == opt.label,
      "P1: the " .. opt.word .. " box carries the advisor's own label (got "
        .. tostring(cb.label:GetText()) .. ", want " .. opt.label .. ")")
  elseif cb then
    check(false, "P1: the " .. opt.word .. " box carries a label")
  end
end
check(type(sf.optionControls.postureHeader) == "table"
    and sf.optionControls.postureHeader:GetText() == "Tank posture",
  "P1: the heading is registered as SF.optionControls.postureHeader and reads 'Tank posture'")
check(sf.optionControls.postureChecks == host.postureChecks,
  "P1: the boxes are registered as SF.optionControls.postureChecks")
-- the heading hangs off the Context column, never on the parent's origin
if type(host.postureHeader) == "table" then
  check(host.postureHeader:GetNumPoints() == 1,
    "P1: the Tank posture heading has exactly ONE anchor (has "
      .. tostring(host.postureHeader:GetNumPoints()) .. ")")
end

-- P2 — every box's own OnClick, through the real /up posture handler
for i, opt in ipairs(opts) do
  local cb = boxes[i]
  if cb then
    local fn = cb:GetScript("OnClick")
    check(fn ~= nil, "P2: the " .. opt.word .. " box has an OnClick")
    if fn then fn(cb) end
    check(ChestAdvisorDB.tankPosture == opt.word,
      "P2: clicking the " .. opt.word .. " box stores the canonical word through /up posture (got "
        .. tostring(ChestAdvisorDB.tankPosture) .. ")")
    check(cb:GetChecked() == true,
      "P2: the " .. opt.word .. " box is checked after its click")
    local others = 0
    for j, o2 in ipairs(opts) do
      if j ~= i and boxes[j] and boxes[j]:GetChecked() then others = others + 1 end
    end
    check(others == 0, "P2: exactly one box is checked after the " .. opt.word .. " click")
  end
end

-- P3 — the checked box follows ChestAdvisor.tankPosture() on every render
ChestAdvisorDB = freshDB()
check(CA.tankPosture() == "balanced", "P3: a fresh DB reads the default balanced")
tab.render(host) -- a re-render: syncShown re-runs against the new DB
for i, opt in ipairs(opts) do
  local cb = boxes[i]
  if cb then
    local want = (opt.word == "balanced")
    check(cb:GetChecked() == want,
      "P3: a fresh DB renders the " .. opt.word .. " box checked=" .. tostring(want)
        .. " (got " .. tostring(cb:GetChecked()) .. ")")
  end
end
slash("posture threat-first")
check(ChestAdvisorDB.tankPosture == "threat-first",
  "P3: /up posture threat-first stored (got " .. tostring(ChestAdvisorDB.tankPosture) .. ")")
tab.render(host)
for i, opt in ipairs(opts) do
  local cb = boxes[i]
  if cb then
    local want = (opt.word == "threat-first")
    check(cb:GetChecked() == want,
      "P3: threat-first renders the " .. opt.word .. " box checked=" .. tostring(want)
        .. " (got " .. tostring(cb:GetChecked()) .. ")")
  end
end

-- P4 — the column stacks, and the flow pays for its reach
local function overlaps(a, b)
  if not (a and b) then return false end
  return a.left < b.right and b.left < a.right and a.top > b.bottom and b.top > a.bottom
end
local rects = {}
for i, cb in ipairs(boxes) do
  if cb then rects[i] = C.Rect(cb) end
end
for i = 1, 3 do
  for j = i + 1, 3 do
    check(not overlaps(rects[i], rects[j]),
      "P4: the " .. opts[i].word .. " and " .. opts[j].word .. " boxes do not overlap")
  end
end
if rects[1] and rects[2] and rects[3] then
  check(math.abs(rects[1].left - rects[2].left) < 0.5
    and math.abs(rects[2].left - rects[3].left) < 0.5,
    "P4: the three boxes share one left edge — a column, not a row")
  check(rects[1].top > rects[2].top and rects[2].top > rects[3].top,
    "P4: the three boxes stack downward in the postures' own order")
end
if type(host.about) == "table" and rects[3] then
  local aboutR = C.Rect(host.about)
  check(aboutR.top <= rects[3].bottom + 0.5,
    "P4: the About block starts under the last posture box (about top "
      .. tostring(aboutR.top) .. ", " .. opts[3].word .. " bottom "
      .. tostring(rects[3].bottom) .. ")")
end

-- P5 — the help sentence (the N2 copy fix)
local help = slash("help")
check(help:find("  /up posture <survival-first||balanced||threat-first>  how much a threat loss may veto or a threat gain may promote (tank specs; persisted per character; default balanced)", 1, true) ~= nil,
  "P5: the /up help posture line reads (tank specs; ...)")
check(help:find("(Protection paladin; persisted per character; default balanced)", 1, true) == nil,
  "P5: the help line no longer says Protection paladin")

-- ── non-vacuity: the pre-card shape, in a second copy ──────────────────────
-- Remove the whole posture build block; the tab must draw NO posture boxes.
local FROM = "  -- Card t_1b6c4893 (owner: the posture should be a settings option, not a\n"
local at = SOURCE:find(FROM, 1, true)
check(at ~= nil, "the posture block this spec reverts is present in the shipped source")
if at then
  local END = "    SF.optionControls.postureChecks = host.postureChecks\n  end\n\n"
  local e2 = SOURCE:find(END, at, true)
  check(e2 ~= nil, "the posture block's closing registration is present")
  if e2 then
    local mutated = SOURCE:sub(1, at - 1) .. SOURCE:sub(e2 + #END)
    local sf2 = makeSF()
    local tab2 = loadTab(mutated, sf2)
    if type(tab2) == "table" and type(tab2.render) == "function" then
      local host2 = rendered(tab2)
      check(host2.postureChecks == nil
          and sf2.optionControls.postureChecks == nil
          and sf2.optionControls.postureHeader == nil,
        "NON-VACUITY: with the posture block removed the tab draws NO posture boxes "
          .. "and registers none — the pre-card shape")
    end
  end
end

print(("touchstone_posture_setting_spec: %d check(s), %d failed"):format(checks, failed))
if failed > 0 then
  os.exit(1)
end
print("touchstone_posture_setting_spec: ok")