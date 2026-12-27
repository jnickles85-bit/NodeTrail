-- loot_roll_offspec_bridge_spec.lua — Off-spec OS+ / OS? badges on Group Loot
-- Roll popups (Modules/LootRoll + Modules/OffSpec bridge, PR #233).
--
-- Pins:
--   A. Unmistakable separation from Main-spec Need arrows:
--      - Off-spec UPGRADE (Main NOT_UPGRADE): sky-blue "OS+" pill at BOTTOMRIGHT,
--        ZERO TOPRIGHT arrow (cannot be mistaken for a Main-spec Need roll)
--      - Off-spec TRADE_OFF (Main NOT_UPGRADE): no mark at all (S4: OS? retired)
--      - Main UPGRADE (+ Off-spec UPGRADE): green TOPRIGHT arrow only, NO OS pill
--      - Main TRADE_OFF + Off-spec UPGRADE: no main mark (S4) but the sky-blue
--        BOTTOMRIGHT "OS+" pill still shows (the off-spec verdict is UPGRADE)
--   B. Live reactivity: /mp offspec off immediately removes OS pills while
--      keeping Main arrows; /mp offspec holy restores them live without reload
--   C. Pooled-frame teardown: OnHide, LOOT_ROLLS_COMPLETE, LR.SetEnabled(false),
--      and combat-lockdown deferral -> PLAYER_REGEN_ENABLED recovery
--
-- Run from the repo root:  lua5.1 tests/loot_roll_offspec_bridge_spec.lua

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

C_Timer = {
  After = function(_, fn) if type(fn) == "function" then fn() end end,
}

UnitClass = function() return "PALADIN", "PALADIN" end
UnitLevel = function() return 60 end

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
ChestAdvisorDB = { role = {} }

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
check(pcall(pkg.EnableModules), "setup: enabled modules start cleanly")

local LR = pkg.LootRoll
local OS = pkg.OffSpec
check(type(LR) == "table" and type(OS) == "table", "setup: LootRoll and OffSpec loaded")
check(LR.EnableRuntime() == true and OS.EnableRuntime() == true, "setup: runtimes armed")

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

local LINKS = {
  [201] = "|cff0070dd|Hitem:3001::::::::60:::::|h[Plate of Radiant Mending]|h|r",   -- Main NOT_UPGRADE, OS UPGRADE
  [202] = "|cff0070dd|Hitem:3002::::::::60:::::|h[Plate of Split Faith]|h|r",       -- Main NOT_UPGRADE, OS TRADE_OFF
  [203] = "|cff0070dd|Hitem:3003::::::::60:::::|h[Plate of Righteous Might]|h|r",   -- Main UPGRADE,     OS UPGRADE
  [204] = "|cff0070dd|Hitem:3004::::::::60:::::|h[Plate of Hybrid Zeal]|h|r",       -- Main TRADE_OFF,   OS UPGRADE
}

GetLootRollItemLink = function(rollID) return LINKS[rollID] end
C_Item = {
  GetItemInfoInstant = function(id)
    if id >= 3001 and id <= 3004 then return id, "Armor", "Plate", "INVTYPE_CHEST" end
    return nil
  end,
}

ChestAdvisor.buildSpec = function()
  return { class = "PALADIN", weightsKey = "ret", role = "melee", clientRole = "DAMAGER", context = "dungeon", level = 60 }
end
ChestAdvisor._readWornLinks = function() return {} end
ChestAdvisor._judgeQuestReward = function(link, loc, id, spec)
  if id == 3001 then
    if spec.weightsKey == "holy" then return "UPGRADE", "Healing [Holy]" end
    return "NOT_UPGRADE", "Strength [Ret]"
  elseif id == 3002 then
    if spec.weightsKey == "holy" then return "TRADE_OFF", "Healing vs Int [Holy]" end
    return "NOT_UPGRADE", "Strength [Ret]"
  elseif id == 3003 then
    return "UPGRADE", "Upgrade for both"
  elseif id == 3004 then
    if spec.weightsKey == "holy" then return "UPGRADE", "Healing [Holy]" end
    return "TRADE_OFF", "Str vs Crit [Ret]"
  end
  return "UNKNOWN", "no verdict"
end
ChestAdvisor._paintGlyph = function() end

-- Enable Holy off-spec on Retribution Paladin
local okSet = OS.Set("holy")
check(okSet == true and OS.Label() == "Holy", "setup: Holy off-spec active")

LR.InstallHooks()
for i = 1, 4 do
  frames[i].rollID = 200 + i
  frames[i]:Show()
end
LR.Refresh()

-- ═══════════════════════════════════════════════════════════════════════════════
-- A. VISUAL & SPATIAL SEPARATION ON ALL 4 ROLL COMBINATIONS
-- ═══════════════════════════════════════════════════════════════════════════════
local stA = LR.State()
check(stA.shown == 3, "A. 3 frames marked — frame 2 (off-spec TRADE_OFF) is unmarked (got " .. tostring(stA.shown) .. ")")
check(stA.upgrades == 1 and stA.tradeoffs == nil and stA.offspec == 2,
  "A. counts 1 main upgrade, no tradeoffs field, 2 offspec badges (got u="
    .. tostring(stA.upgrades) .. " t=" .. tostring(stA.tradeoffs) .. " os=" .. tostring(stA.offspec) .. ")")
check(LR.ProbeLine():find("offspec 2", 1, true) ~= nil,
  "A. ProbeLine reports offspec count (got: " .. tostring(LR.ProbeLine()) .. ")")

-- Frame 1: Off-spec UPGRADE only -> BOTTOMRIGHT "OS+" pill, ZERO TOPRIGHT arrow!
local f1Icon = frames[1].IconFrame
local f1Main = f1Icon.MightiePackLootRollMark
local f1Bg   = f1Icon.MightiePackLootRollOffSpec
local f1Txt  = f1Icon.MightiePackLootRollOffSpecText
check(f1Main == nil or f1Main:IsShown() == false,
  "A. Frame 1 (off-spec only) draws NO TOPRIGHT main arrow")
check(type(f1Bg) == "table" and f1Bg:IsShown() == true, "A. Frame 1 draws OS pill backing")
check(type(f1Bg.points) == "table" and f1Bg.points[1] and f1Bg.points[1][1] == "BOTTOMRIGHT",
  "A. Frame 1 OS pill is anchored BOTTOMRIGHT (opposite corner from main arrow)")
check(type(f1Txt) == "table" and f1Txt:IsShown() == true and f1Txt:GetText() == "OS+",
  "A. Frame 1 OS pill text reads 'OS+' (got " .. tostring(f1Txt and f1Txt:GetText()) .. ")")
check(frames[1].__mightiePackLootRollOffSpec == "UPGRADE"
    and frames[1].__mightiePackLootRollOffSpecName == "Holy",
  "A. Frame 1 records off-spec UPGRADE + spec name 'Holy'")

-- Frame 2: Off-spec TRADE_OFF only -> NO mark at all (S4: OS? retired, Not an upgrade never notifies)
local f2Icon = frames[2].IconFrame
local f2Main = f2Icon.MightiePackLootRollMark
local f2Bg   = f2Icon.MightiePackLootRollOffSpec
local f2Txt  = f2Icon.MightiePackLootRollOffSpecText
check(f2Main == nil or f2Main:IsShown() == false,
  "A. Frame 2 (off-spec trade-off only) draws NO TOPRIGHT main arrow")
check(f2Bg == nil or f2Bg:IsShown() == false,
  "A. Frame 2 (off-spec trade-off only) draws NO OS pill backing (OS? retired)")
check(f2Txt == nil or f2Txt:IsShown() == false,
  "A. Frame 2 (off-spec trade-off only) draws NO OS pill text (got "
    .. tostring(f2Txt and f2Txt:GetText()) .. ")")

-- Frame 3: Main UPGRADE (+ Off-spec UPGRADE) -> Main green arrow ONLY, NO OS pill!
local f3Icon = frames[3].IconFrame
local f3Main = f3Icon.MightiePackLootRollMark
local f3Bg   = f3Icon.MightiePackLootRollOffSpec
check(type(f3Main) == "table" and f3Main:IsShown() == true, "A. Frame 3 shows Main UPGRADE arrow")
check(f3Bg == nil or f3Bg:IsShown() == false,
  "A. Frame 3 suppresses OS pill when item is already a Main UPGRADE")

-- Frame 4: Main TRADE_OFF + Off-spec UPGRADE -> no main mark (S4); the OS+ pill shows!
local f4Icon = frames[4].IconFrame
local f4Main = f4Icon.MightiePackLootRollMark
local f4Bg   = f4Icon.MightiePackLootRollOffSpec
local f4Txt  = f4Icon.MightiePackLootRollOffSpecText
check(f4Main == nil or f4Main:IsShown() == false, "A. Frame 4 (Main TRADE_OFF) draws NO main arrow (S4)")
check(type(f4Bg) == "table" and f4Bg:IsShown() == true and f4Txt:GetText() == "OS+",
  "A. Frame 4 still shows Off-spec 'OS+' pill at BOTTOMRIGHT")

-- ═══════════════════════════════════════════════════════════════════════════════
-- B. LIVE OFF-SPEC SWITCH UPDATES ACTIVE ROLL FRAMES IMMEDIATELY
-- ═══════════════════════════════════════════════════════════════════════════════
OS.Set("off")
check(f1Bg:IsShown() == false and f1Txt:IsShown() == false,
  "B. OS.Set('off') immediately hides Frame 1 OS+ pill without reload")
check(f4Bg:IsShown() == false and (f4Main == nil or f4Main:IsShown() == false),
  "B. OS.Set('off') hides Frame 4 OS+ pill and keeps no Main TRADE_OFF mark (S4)")
check(f3Main:IsShown() == true, "B. OS.Set('off') keeps Frame 3 Main UPGRADE arrow")
check(LR.State().offspec == 0, "B. State().offspec drops to 0 when off-spec is cleared")

OS.Set("holy")
check(f1Bg:IsShown() == true and f1Txt:IsShown() == true and LR.State().offspec == 2,
  "B. OS.Set('holy') immediately restores all 2 OS badges live")

-- ═══════════════════════════════════════════════════════════════════════════════
-- C. POOLED-FRAME TEARDOWN & COMBAT RECOVERY
-- ═══════════════════════════════════════════════════════════════════════════════
frames[1]:Hide()
check(f1Bg:IsShown() == false and f1Txt:IsShown() == false,
  "C. OnHide hides both OS pill backdrop and OS text")
check(frames[1].__mightiePackLootRollOffSpec == nil
    and frames[1].__mightiePackLootRollOffSpecName == nil,
  "C. OnHide clears off-spec verdict and spec name records")

local onEv = LR.events:GetScript("OnEvent")
onEv(LR.events, "LOOT_ROLLS_COMPLETE")
check((f2Bg == nil or f2Bg:IsShown() == false) and f4Bg:IsShown() == false and LR.State().offspec == 0,
  "C. LOOT_ROLLS_COMPLETE clears all off-spec badges")

-- Combat deferral on OS badge creation -> recovers on PLAYER_REGEN_ENABLED
frames[1]:Show()
f1Icon.MightiePackLootRollOffSpec = nil
f1Icon.MightiePackLootRollOffSpecText = nil
local origCreateTex = f1Icon.CreateTexture
InCombatLockdown = function() return true end
f1Icon.CreateTexture = function() error("protected in combat") end
LR.Refresh()
check(LR.State().deferred == true, "C. combat failure on OS badge sets deferred flag")

InCombatLockdown = function() return false end
f1Icon.CreateTexture = origCreateTex
onEv(LR.events, "PLAYER_REGEN_ENABLED")
check(LR.State().deferred == false, "C. PLAYER_REGEN_ENABLED clears deferred flag")
check(type(f1Icon.MightiePackLootRollOffSpec) == "table"
    and f1Icon.MightiePackLootRollOffSpec:IsShown() == true,
  "C. PLAYER_REGEN_ENABLED recovers and shows Frame 1 OS+ badge")

if failed == 0 then
  print(string.format("loot_roll_offspec_bridge_spec: %d check(s), 0 failed", checks))
  print("loot_roll_offspec_bridge_spec: ok")
else
  print(string.format("loot_roll_offspec_bridge_spec: %d of %d check(s) failed", failed, checks))
  os.exit(1)
end
