-- loot_roll_overlay_spec.lua — Group Loot Roll Upgrade & Trade-off overlay
-- (Modules/LootRoll/Core.lua, feat/group-loot-roll-overlay).
--
-- Pins:
--   A. Real TOC load, Pack Settings checkbox (boxes.LootRoll), and /mp status line
--   B. UPGRADE (green), TRADE_OFF (no mark — S4), NOT_UPGRADE (hidden), non-gear (silent)
--   C. Pooled-frame safety: OnHide clears, frame reuse clears, LOOT_ROLLS_COMPLETE clears
--   D. Live Pack Settings toggle (MightiePackDB.lootRoll.enabled, no reload)
--   E. Touchstone-disabled / inert guard
--   F. Secret-value fail-closed screen & combat-lockdown deferral -> PLAYER_REGEN_ENABLED
--
-- Run from the repo root:  lua5.1 tests/loot_roll_overlay_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)[/\\]tests[/\\][^/\\]+$") or "."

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

-- Run C_Timer.After callbacks immediately in this deterministic spec
C_Timer = {
  After = function(_, fn) if type(fn) == "function" then fn() end end,
}

GetAddOnMetadata = function(name, what)
  if name ~= "MightiePack" then return nil end
  if what == "Version" then return "0.3.93-dev" end
  if what == "Interface" then return "16001" end
  return nil
end
tinsert, tremove, tsort = table.insert, table.remove, table.sort
format = string.format
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end

MightiePackDB = { modules = { Touchstone = true }, seen = { firstRun = true }, bugCount = 0 }
StatForgeDB = { ui = { scale = 1 }, firstUse = false }

local pkg = {}
local function loadFile(path)
  if not path:match("%.lua$") then return end -- harness: skip non-.lua TOC entries (client loads .xml)
  local chunk, err = loadfile(root .. "/MightiePack/" .. path)
  check(chunk ~= nil, "loadfile " .. path .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. path .. ": " .. tostring(e))
end

local toc = assert(io.open(root .. "/MightiePack/MightiePack.toc", "r"))
local tocText = toc:read("*a")
toc:close()
for line in tocText:gmatch("[^\r\n]+") do
  local t = line:gsub("^%s+", ""):gsub("%s+$", "")
  if t ~= "" and not t:match("^##") then loadFile(t) end
end
check(pcall(pkg.EnableModules), "A. enabled modules start cleanly")

local LR = pkg.LootRoll
local T = pkg.Theme
local W = pkg.Window
check(type(LR) == "table", "A. pkg.LootRoll table exists")
check(LR.Enabled() == true, "A. loot roll badges default to ON")
check(LR.EnableRuntime() == true, "A. EnableRuntime succeeds")

-- Open Pack Settings and confirm the live checkbox is wired cleanly
W.Open("settings")
local boxes = pkg.optionsBoxes
check(type(boxes) == "table" and type(boxes.LootRoll) == "table",
  "A. Pack Settings exposes boxes.LootRoll checkbox")
if boxes and boxes.LootRoll then
  check(boxes.LootRoll:GetChecked() == true, "A. boxes.LootRoll starts checked")
end

-- Build 4 mock GroupLootFrame frames (matching Blizzard's GroupLootFrame1..4 shape,
-- including HookScript on OnShow/OnHide which the real client provides)
local function makeRollFrame(name)
  local f = CreateFrame("Frame", name, UIParent)
  local hooks = {}
  function f:HookScript(ev, fn)
    hooks[ev] = hooks[ev] or {}
    hooks[ev][#hooks[ev] + 1] = fn
  end
  local origShow, origHide = f.Show, f.Hide
  function f:Show()
    local wasShown = self:IsShown()
    origShow(self)
    if not wasShown and hooks.OnShow then
      for _, fn in ipairs(hooks.OnShow) do fn(self) end
    end
  end
  function f:Hide()
    local wasShown = self:IsShown()
    origHide(self)
    if wasShown and hooks.OnHide then
      for _, fn in ipairs(hooks.OnHide) do fn(self) end
    end
  end
  local icon = CreateFrame("Button", name .. "IconFrame", f)
  f.IconFrame = icon
  f:Hide()
  return f
end

local frames = {}
for i = 1, 4 do
  frames[i] = makeRollFrame("GroupLootFrame" .. i)
  _G["GroupLootFrame" .. i] = frames[i]
end
NUM_GROUP_LOOT_FRAMES = 4

-- Stub deterministic item metadata + ChestAdvisor judge for clean unit isolation
local LINKS = {
  [101] = "|cff0070dd|Hitem:1001::::::::60:::::|h[Helm of Triumph]|h|r",
  [102] = "|cff0070dd|Hitem:1002::::::::60:::::|h[Chest of Dilemma]|h|r",
  [103] = "|cff0070dd|Hitem:1003::::::::60:::::|h[Boots of Mediocrity]|h|r",
  [104] = "|cffffffff|Hitem:1004::::::::60:::::|h[Formula: Enchant Bracer]|h|r",
}
local LOCS = {
  [1001] = "INVTYPE_HEAD",
  [1002] = "INVTYPE_CHEST",
  [1003] = "INVTYPE_FEET",
  [1004] = "", -- non-equippable recipe
}
local VERDICTS = {
  [1001] = "UPGRADE",
  [1002] = "TRADE_OFF",
  [1003] = "NOT_UPGRADE",
}

GetLootRollItemLink = function(rollID) return LINKS[rollID] end
C_Item = {
  GetItemInfoInstant = function(id)
    local loc = LOCS[id]
    if loc == nil then return nil end
    return id, "Armor", "Plate", loc
  end,
}

local glyphLog = {}
ChestAdvisor.buildSpec = function()
  return { class = "PALADIN", weightsKey = "ret", role = "melee", context = "dungeon", level = 60 }
end
ChestAdvisor._readWornLinks = function() return {} end
ChestAdvisor._judgeQuestReward = function(link, loc, id)
  return VERDICTS[id] or "UNKNOWN", "test verdict", { link = link, loc = loc }
end
ChestAdvisor._paintGlyph = function(target, kind)
  glyphLog[target] = kind
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- B. UPGRADE (green), TRADE_OFF (no mark — S4), NOT_UPGRADE (hidden), non-gear (silent)
-- ═══════════════════════════════════════════════════════════════════════════════
LR.InstallHooks()
for i = 1, 4 do
  frames[i].rollID = 100 + i
  frames[i]:Show()
end
LR.Refresh()

local stB = LR.State()
check(stB.walked == 4, "B. walked all 4 visible roll frames (got " .. tostring(stB.walked) .. ")")
check(stB.shown == 1, "B. 1 mark shown (1 UPGRADE; TRADE_OFF unmarked under S4, got " .. tostring(stB.shown) .. ")")
check(stB.upgrades == 1 and stB.tradeoffs == nil, "B. counts 1 upgrade and no tradeoffs field (got u="
  .. tostring(stB.upgrades) .. " t=" .. tostring(stB.tradeoffs) .. ")")

local m1 = frames[1].IconFrame.MightiePackLootRollMark
local m2 = frames[2].IconFrame.MightiePackLootRollMark
local m3 = frames[3].IconFrame.MightiePackLootRollMark
local m4 = frames[4].IconFrame.MightiePackLootRollMark

check(type(m1) == "table" and m1:IsShown() == true, "B. Frame 1 (UPGRADE) mark is shown")
check(frames[1].__mightiePackLootRollVerdict == "UPGRADE", "B. Frame 1 records UPGRADE verdict")
check(glyphLog[frames[1].IconFrame] == "upgrade", "B. Frame 1 paints upgrade glyph")
do
  local sr, sg, sb = T.R("ledgerUpgrade")
  local vc = m1.vertexColor or {}
  local vr, vg, vb = vc[1] or 0, vc[2] or 0, vc[3] or 0
  check(math.abs(vr - sr) < 0.01 and math.abs(vg - sg) < 0.01 and math.abs(vb - sb) < 0.01,
    "B. Frame 1 mark uses Theme ledgerUpgrade (green) colour")
end

check(m2 == nil or m2:IsShown() == false, "B. Frame 2 (TRADE_OFF) draws no mark under S4")
check(frames[2].__mightiePackLootRollVerdict == nil, "B. Frame 2 records no verdict (S4: TRADE_OFF unmarked)")
check(glyphLog[frames[2].IconFrame] == nil, "B. Frame 2 paints no glyph")

check(m3 == nil or m3:IsShown() == false, "B. Frame 3 (NOT_UPGRADE) draws no mark")
check(frames[3].__mightiePackLootRollVerdict == nil, "B. Frame 3 records no verdict")
check(m4 == nil or m4:IsShown() == false, "B. Frame 4 (non-gear recipe) draws no mark")

-- Probe line for /mp status
local probeOn = LR.ProbeLine()
check(probeOn:find("loot roll badges: on", 1, true) ~= nil and probeOn:find("upgrades 1", 1, true) ~= nil,
  "B. ProbeLine reports active counts (got: " .. tostring(probeOn) .. ")")

-- ═══════════════════════════════════════════════════════════════════════════════
-- C. POOLED-FRAME SAFETY: OnHide, reuse for downgrade, LOOT_ROLLS_COMPLETE
-- ═══════════════════════════════════════════════════════════════════════════════
frames[1]:Hide()
check(m1:IsShown() == false, "C. OnHide hook hides Frame 1 mark immediately")
check(frames[1].__mightiePackLootRollVerdict == nil, "C. OnHide clears Frame 1 verdict record")
check(glyphLog[frames[1].IconFrame] == nil, "C. OnHide clears Frame 1 glyph")

-- Reuse Frame 1 for a NOT_UPGRADE item (rollID 103)
frames[1].rollID = 103
frames[1]:Show()
LR.Refresh()
check(m1:IsShown() == false, "C. Reused Frame 1 for downgrade leaves mark hidden")
check(frames[1].__mightiePackLootRollVerdict == nil, "C. Reused Frame 1 carries no stale verdict")

-- LOOT_ROLLS_COMPLETE clears everything
local onEv = LR.events:GetScript("OnEvent")
check(type(onEv) == "function", "C. LR.events has OnEvent handler")
onEv(LR.events, "LOOT_ROLLS_COMPLETE")
check((m2 == nil or m2:IsShown() == false) and LR.State().shown == 0, "C. LOOT_ROLLS_COMPLETE clears all active marks")

-- ═══════════════════════════════════════════════════════════════════════════════
-- D. LIVE PACK SETTINGS TOGGLE (no reload)
-- ═══════════════════════════════════════════════════════════════════════════════
frames[1].rollID = 101
frames[1]:Show()
LR.Refresh()
check(m1:IsShown() == true, "D. precondition: Frame 1 UPGRADE mark shown before toggle off")

LR.SetEnabled(false)
check(MightiePackDB.lootRoll.enabled == false, "D. SetEnabled(false) persists to MightiePackDB")
check(m1:IsShown() == false, "D. SetEnabled(false) hides active mark immediately without reload")
check(LR.ProbeLine() == "loot roll badges: off", "D. ProbeLine reports off when disabled")
check(LR.Refresh() == false and m1:IsShown() == false, "D. Refresh stays silent while disabled")

LR.SetEnabled(true)
check(MightiePackDB.lootRoll.enabled == true, "D. SetEnabled(true) persists to MightiePackDB")
check(m1:IsShown() == true, "D. SetEnabled(true) restores active mark immediately without reload")

-- ═══════════════════════════════════════════════════════════════════════════════
-- E. TOUCHSTONE-OFF GUARD
-- ═══════════════════════════════════════════════════════════════════════════════
MightiePackDB.modules.Touchstone = false
check(LR.Refresh() == false and m1:IsShown() == false,
  "E. Touchstone disabled clears marks and returns false")
check(LR.ProbeLine():find("waiting", 1, true) ~= nil,
  "E. ProbeLine reports waiting when Touchstone is off")
MightiePackDB.modules.Touchstone = true

-- ═══════════════════════════════════════════════════════════════════════════════
-- F. SECRET-VALUE SCREEN & COMBAT DEFERRAL -> PLAYER_REGEN_ENABLED
-- ═══════════════════════════════════════════════════════════════════════════════
local secretSentinel = 101
issecretvalue = function(v) return v == secretSentinel end
-- Re-point Frame 2's fixture to UPGRADE for this leg: the subject is that a
-- secret frame fails closed while a non-secret sibling still draws normally.
VERDICTS[1002] = "UPGRADE"
LR.Refresh()
check(m1:IsShown() == false, "F. secret rollID fails closed and draws no mark")
local m2F = frames[2].IconFrame.MightiePackLootRollMark
check(type(m2F) == "table" and m2F:IsShown() == true, "F. non-secret sibling Frame 2 still draws normally")
VERDICTS[1002] = "TRADE_OFF"
issecretvalue = function() return false end

-- Combat deferral: simulate client refusing Show/SetShown during combat lockdown
frames[1].IconFrame.MightiePackLootRollMark = nil
local origCreateTex = frames[1].IconFrame.CreateTexture
InCombatLockdown = function() return true end
frames[1].IconFrame.CreateTexture = function() error("protected in combat") end
LR.Refresh()
check(LR.State().deferred == true, "F. combat failure marks refresh deferred")

-- Leave combat: PLAYER_REGEN_ENABLED recovers cleanly and draws the mark
InCombatLockdown = function() return false end
frames[1].IconFrame.CreateTexture = origCreateTex
onEv(LR.events, "PLAYER_REGEN_ENABLED")
check(LR.State().deferred == false, "F. PLAYER_REGEN_ENABLED clears deferred flag")
local recovered = frames[1].IconFrame.MightiePackLootRollMark
check(type(recovered) == "table" and recovered:IsShown() == true,
  "F. PLAYER_REGEN_ENABLED recovers and shows Frame 1 upgrade mark")

-- B4-48: throwing C_Timer.After falls back to immediate refresh
do
  local savedTimer = rawget(_G, "C_Timer")
  rawset(_G, "C_Timer", { After = function() error("timer boom") end })
  local before = LR.State().refreshed
  onEv(LR.events, "START_LOOT_ROLL", 101)
  rawset(_G, "C_Timer", savedTimer)
  check(LR.State().refreshed > before,
    "B4-48: LootRoll falls back to immediate refresh when C_Timer.After throws")
end

if failed == 0 then
  print(string.format("loot_roll_overlay_spec: %d check(s), 0 failed", checks))
  print("loot_roll_overlay_spec: ok")
else
  print(string.format("loot_roll_overlay_spec: %d of %d check(s) failed", failed, checks))
  os.exit(1)
end
