-- Node Sparkles: sparkles on the soft interact herb/ore node, CVars saved and
-- restored, nothing drawn for NPCs, combat or instances.

local function loadChunk(path, ...)
  local chunk, err = loadfile(path)
  assert(chunk, "loadfile(" .. path .. "): " .. tostring(err))
  return chunk(...)
end

local fails = 0
local function check(cond, msg)
  if not cond then
    io.stderr:write("FAIL: " .. msg .. "\n")
    fails = fails + 1
  end
end

_G.MightiePackDB = nil
_G.SlashCmdList = {}
_G.DEFAULT_CHAT_FRAME = { AddMessage = function() end }

local combat, instance = false, false
_G.InCombatLockdown = function() return combat end
_G.UnitAffectingCombat = function() return false end
_G.IsInInstance = function() return instance end

-- CVar store: the player's own values before the module touches anything.
local cvars = {
  SoftTargetInteract = "1",
  SoftTargetInteractRange = "10",
  SoftTargetInteractArc = "0",
  SoftTargetNameplateInteract = "0",
}
_G.GetCVar = function(n) return cvars[n] end
_G.SetCVar = function(n, v) if cvars[n] ~= nil then cvars[n] = tostring(v) end end

-- The soft target.
local target = nil -- { guid = ..., name = ... }
_G.UnitExists = function(u) return u == "softinteract" and target ~= nil end
_G.UnitGUID = function(u) return u == "softinteract" and target and target.guid or nil end
_G.UnitName = function(u) return u == "softinteract" and target and target.name or nil end

local plate = { IsForbidden = function() return false end }
local plateForbidden = false
plate.IsForbidden = function() return plateForbidden end
_G.C_NamePlate = {
  GetNamePlateForUnit = function(u)
    if u == "softinteract" and target then return plate end
    return nil
  end,
}

-- Minimal frame mock.
local frames = {}
local function newTexture()
  local t = { shown = false }
  function t:SetTexture(v) self.tex = v; return true end
  function t:SetBlendMode() end
  function t:SetVertexColor(r, g, b) self.color = { r, g, b } end
  function t:ClearAllPoints() end
  function t:SetPoint() end
  function t:SetSize() end
  function t:SetAlpha() end
  function t:Show() self.shown = true end
  function t:Hide() self.shown = false end
  return t
end
_G.UIParent = {}
_G.CreateFrame = function()
  local f = { shown = true, events = {}, scripts = {} }
  function f:RegisterEvent(e) self.events[e] = true end
  function f:UnregisterEvent(e) self.events[e] = nil end
  function f:SetScript(k, fn) self.scripts[k] = fn end
  function f:SetSize() end
  function f:SetFrameStrata() end
  function f:CreateTexture() return newTexture() end
  function f:ClearAllPoints() self.anchor = nil end
  function f:SetPoint(_, rel) self.anchor = rel end
  function f:Show() self.shown = true end
  function f:Hide() self.shown = false end
  frames[#frames + 1] = f
  return f
end

local pkg = {}
loadChunk("MightiePack/ErrorHandler.lua", "MightiePack", pkg)
loadChunk("MightiePack/Core.lua", "MightiePack", pkg)
loadChunk("MightiePack/Modules.lua", "MightiePack", pkg)
loadChunk("MightiePack/Theme.lua", "MightiePack", pkg)
loadChunk("MightiePack/Modules/Forager/Data.lua", "MightiePack", pkg)
loadChunk("MightiePack/Modules/NodeSparkles/Core.lua", "MightiePack", pkg)

local NS = assert(pkg.NodeSparkles, "pkg.NodeSparkles exported")

-- Registration and default.
check(pkg.modules.NodeSparkles ~= nil, "NodeSparkles is a registered module")
check(pkg.moduleDefaults.NodeSparkles == true, "NodeSparkles is on by default (plug-and-play)")

-- Classification.
check(NS.KindForName("Peacebloom") == "herb", "Peacebloom is a herb")
check(NS.KindForName("Khadgar's Whisker") == "herb", "Khadgar's Whisker is a herb")
check(NS.KindForName("Copper Vein") == "ore", "Copper Vein is ore")
check(NS.KindForName("Rich Thorium Vein") == "ore", "Rich Thorium Vein is ore")
check(NS.KindForName("Truesilver Deposit") == "ore", "Truesilver Deposit is ore")
check(NS.KindForName("Mailbox") == nil, "Mailbox is not a node")
check(NS.KindForName("Vein") == nil, "bare 'Vein' is not a node")
check(NS.KindForName(nil) == nil, "nil name is not a node")

-- Off: nothing happens, no CVar touched.
check(NS.Refresh() == "off", "Refresh before Enable answers off")
check(cvars.SoftTargetInteract == "1", "no CVar written before Enable")

-- Enable: saves the player's values, then writes ours.
check(NS.Enable() == true, "Enable succeeds")
local cfg = NS.GetConfig()
check(type(cfg.savedCVars) == "table" and cfg.savedCVars.SoftTargetInteractRange == "10",
  "player's own range saved before writing")
check(cvars.SoftTargetInteract == "3", "SoftTargetInteract set to 3")
check(cvars.SoftTargetInteractRange == "15", "range set to 15 yards")
check(cvars.SoftTargetNameplateInteract == "1", "soft interact nameplate on")

-- A second Enable must not save our values as theirs.
NS._enabled = false
NS.Enable()
check(cfg.savedCVars.SoftTargetInteract == "1", "second Enable keeps the original saved values")

-- No target.
check(NS.Refresh() == "none", "no soft target -> none")

-- Herb node.
target = { guid = "GameObject-0-1-2-3-1617-000", name = "Peacebloom" }
check(NS.Refresh() == "herb", "Peacebloom node sparkles as herb")
check(NS._frame and NS._frame.shown == true, "sparkle frame shown on a herb")
check(NS._frame.anchor == plate, "sparkle frame anchored to the soft interact plate")
local col = NS._frame._sprites[1].color
check(col and col[2] == 1.00 and col[1] < 0.5, "herb sparkles are green")

-- Ore node.
target = { guid = "GameObject-0-1-2-3-1731-000", name = "Copper Vein" }
check(NS.Refresh() == "ore", "Copper Vein node sparkles as ore")
col = NS._frame._sprites[1].color
check(col and col[1] == 1.00 and col[3] < 0.5, "ore sparkles are orange")

-- An NPC with a herb's name is not a node.
target = { guid = "Creature-0-1-2-3-999-000", name = "Peacebloom" }
check(NS.Refresh() == "none", "a Creature GUID never sparkles")
check(NS._frame.shown == false, "frame hidden for a non-node")

-- A game object that is not a node.
target = { guid = "GameObject-0-1-2-3-55-000", name = "Mailbox" }
check(NS.Refresh() == "none", "a non-node game object never sparkles")

-- Kind turned off.
target = { guid = "GameObject-0-1-2-3-1731-000", name = "Copper Vein" }
cfg.ore = false
check(NS.Refresh() == "skip", "ore off -> skip")
cfg.ore = true

-- Combat and instances.
combat = true
check(NS.Refresh() == "combat", "hidden in combat")
check(NS._frame.shown == false, "frame hidden in combat")
combat = false
instance = true
check(NS.Refresh() == "instance", "hidden in instances")
instance = false

-- Forbidden plate.
plateForbidden = true
check(NS.Refresh() == "noplate", "forbidden plate is skipped")
plateForbidden = false
check(NS.Refresh() == "ore", "back to sparkling once the plate is allowed")

-- Disable restores the player's CVars.
NS.Disable()
check(cvars.SoftTargetInteract == "1", "SoftTargetInteract restored")
check(cvars.SoftTargetInteractRange == "10", "range restored")
check(cvars.SoftTargetInteractArc == "0", "arc restored")
check(cvars.SoftTargetNameplateInteract == "0", "nameplate CVar restored")
check(cfg.savedCVars == nil, "saved values cleared after restore")
check(NS._frame.shown == false, "frame hidden after Disable")

-- Reload with the module off: RestoreIfOff gives the CVars back.
NS.Enable()
check(cvars.SoftTargetInteract == "3", "re-enabled")
NS._enabled = false
pkg.SetModuleEnabled("NodeSparkles", false)
check(NS.RestoreIfOff() == true, "RestoreIfOff restores when the module is off")
check(cvars.SoftTargetInteractRange == "10", "range restored on an off load")
pkg.SetModuleEnabled("NodeSparkles", true)
check(NS.RestoreIfOff() == false, "RestoreIfOff does nothing while the module is on")

-- A CVar the client does not have is never invented.
cvars.SoftTargetInteractArc = nil
NS.Enable()
check(cvars.SoftTargetInteractArc == nil, "a missing CVar is not created")
check(NS.GetConfig().savedCVars.SoftTargetInteractArc == nil, "a missing CVar is not saved")

-- Corrupt store is kept, not lost.
_G.MightiePackDB.nodeSparkles = "junk"
NS.GetConfig()
check(type(_G.MightiePackDB.nodeSparkles) == "table", "corrupt store reset to a table")
check(type(_G.MightiePackDB._corrupt) == "table" and _G.MightiePackDB._corrupt.nodeSparkles == "junk",
  "corrupt value kept under _corrupt")

-- Can-harvest filter (owner ruling, Dec 26, 2026): sparkles only on
-- nodes this character can pick. Requirements ride Forager's floor
-- data; the profession read is Forager's.
check(NS.RequirementFor("herb", "Peacebloom") == 1, "Peacebloom asks Herbalism 1")
check(NS.RequirementFor("herb", "Earthroot") == 15, "Earthroot asks Herbalism 15")
check(NS.RequirementFor("ore", "Copper Vein") == 1, "Copper Vein asks Mining 1")
check(NS.RequirementFor("ore", "Tin Vein") == 65, "Tin Vein asks Mining 65")
check(NS.RequirementFor("ore", "Rich Thorium Vein") == 245, "Rich Thorium asks Mining 245")
check(NS.RequirementFor("ore", "Ooze Covered Rich Thorium Vein") == 245,
  "prefixed Thorium reads as Thorium")
check(NS.RequirementFor("ore", "Dark Iron Deposit") == 230, "Dark Iron asks Mining 230")
check(NS.RequirementFor("ore", "Incendicite Mineral Vein") == 65, "Incendicite asks Mining 65")
check(NS.RequirementFor("ore", "Lesser Bloodstone Deposit") == 75, "Lesser Bloodstone asks Mining 75")
check(NS.RequirementFor("ore", "Fel Iron Vein") == nil, "an unlisted node has no known requirement")

-- No profession read in this environment (Forager's logic is not
-- loaded, and neither profession API exists): fail open.
target = { guid = "GameObject-0-1-2-3-1617-000", name = "Earthroot" }
check(NS.Refresh() == "herb", "unreadable professions -> fail open, Earthroot sparkles")

-- Make a read possible: the modern API surface exists (readability),
-- and Forager's cached read answers the scenario's table.
_G.GetProfessions = function() return 1, 2 end
_G.GetProfessionInfo = function() return nil end
local profsStub = { Herbalism = 1 }
pkg.Forager = {
  GATHER_PROF = { herb = "Herbalism", ore = "Mining", leather = "Skinning" },
  Professions = function() return profsStub end,
  RefreshProfessions = function() return profsStub end,
}

-- Has the profession, rank meets the requirement.
target = { guid = "GameObject-0-1-2-3-1617-000", name = "Peacebloom" }
check(NS.Refresh() == "herb", "Herbalism 1 can pick Peacebloom (asks 1)")
-- Rank below the requirement.
target = { guid = "GameObject-0-1-2-3-1618-000", name = "Earthroot" }
check(NS.Refresh() == "cant", "Herbalism 1 cannot pick Earthroot (asks 15)")
check(NS._frame.shown == false, "frame hidden for a node the character cannot pick")
-- No gathering profession at all for the kind.
profsStub = { Mining = 300 }
target = { guid = "GameObject-0-1-2-3-1617-000", name = "Peacebloom" }
check(NS.Refresh() == "cant", "a miner without Herbalism gets no herb sparkles")
-- Ore: rank exactly at, below, and above the requirement.
target = { guid = "GameObject-0-1-2-3-1732-000", name = "Tin Vein" }
profsStub = { Mining = 65 }
check(NS.Refresh() == "ore", "Mining 65 can mine Tin (asks 65)")
profsStub = { Mining = 64 }
check(NS.Refresh() == "cant", "Mining 64 cannot mine Tin (asks 65)")
target = { guid = "GameObject-0-1-2-3-1733-000", name = "Iron Deposit" }
check(NS.Refresh() == "cant", "Mining 64 cannot mine Iron (asks 125)")
target = { guid = "GameObject-0-1-2-3-1731-000", name = "Copper Vein" }
check(NS.Refresh() == "ore", "Mining 64 can mine Copper (asks 1)")
-- Unknown requirement fails open even with a readable read.
target = { guid = "GameObject-0-1-2-3-1734-000", name = "Fel Iron Vein" }
profsStub = {}
check(NS.Refresh() == "ore", "unknown requirement -> sparkles (fail open)")
-- A read that errors is unreadable: fail open.
pkg.Forager.Professions = function() error("boom") end
target = { guid = "GameObject-0-1-2-3-1618-000", name = "Earthroot" }
check(NS.Refresh() == "herb", "an erroring profession read -> fail open")
pkg.Forager = nil
check(NS.CanHarvest("herb", "Earthroot") == true, "no Forager read -> fail open")

-- TOC load order: after Forager's data, before the window.
local toc = {}
for line in io.lines("MightiePack/MightiePack.toc") do toc[#toc + 1] = line end
local iData, iNS
for i, l in ipairs(toc) do
  if l == "Modules/Forager/Data.lua" then iData = i end
  if l == "Modules/NodeSparkles/Core.lua" then iNS = i end
end
check(iNS ~= nil, "TOC ships Modules/NodeSparkles/Core.lua")
check(iData and iNS and iNS > iData, "NodeSparkles loads after Forager's data")

if fails > 0 then
  io.stderr:write(fails .. " failure(s)\n")
  os.exit(1)
end
print("node_sparkles_spec: all checks passed")
