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
  SoftTargetIconGameObject = "0",
  nameplateGameObjectMaxDistance = "20",
  SoftTargetInteractOnlyInRange = "1",
}
_G.GetCVar = function(n) return cvars[n] end
_G.SetCVar = function(n, v) if cvars[n] ~= nil then cvars[n] = tostring(v) end end

-- C_Timer mock: retries are captured, run by the spec when it wants them.
local timers = {}
_G.C_Timer = { After = function(sec, fn) timers[#timers + 1] = fn end }
local function runTimers()
  local pending = timers
  timers = {}
  for _, fn in ipairs(pending) do fn() end
end

-- The soft target.
local target = nil -- { guid = ..., name = ... }
_G.UnitExists = function(u) return u == "softinteract" and target ~= nil end
_G.UnitGUID = function(u) return u == "softinteract" and target and target.guid or nil end
_G.UnitName = function(u) return u == "softinteract" and target and target.name or nil end

-- The plate frame a soft target sits on: a frame object the client RECYCLES
-- between units. plate.unit is the unit the frame is showing right now.
local plate = { unit = "nameplate1", IsForbidden = function() return false end }
local plateForbidden = false
local plateLookup = true        -- C_NamePlate.GetNamePlateForUnit answers
local plateIsSoft = true        -- UnitIsUnit(plate.unit, "softinteract")
plate.IsForbidden = function() return plateForbidden end
plate.GetUnit = function(self) return self.unit end
_G.UnitIsUnit = function(a, b)
  if b == "softinteract" then return plateIsSoft and a == plate.unit or false end
  return a == b
end
_G.C_NamePlate = {
  GetNamePlateForUnit = function(u)
    if u == "softinteract" and target and plateLookup then return plate end
    return nil
  end,
  GetNamePlates = function() return { plate } end,
}

-- Minimal frame mock.
local frames = {}
local textureRefusesId = true   -- build 71619 refuses file ID 984391
local function newTexture()
  local t = { shown = false }
  function t:SetTexture(v)
    if type(v) == "number" and textureRefusesId then return false end
    self.tex = v
    return true
  end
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
check(cvars.SoftTargetIconGameObject == "1", "the OBJECT plate cvar is on (a node's plate)")
check(cvars.nameplateGameObjectMaxDistance == "40", "node plates up to 40 yards")
check(cvars.SoftTargetInteractOnlyInRange == "0", "nodes picked before gather range")
check(cvars.SoftTargetNameplateInteract == "0", "the UNIT plate cvar stays quiet (no friendly NPC plates)")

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
check(cvars.SoftTargetIconGameObject == "0", "object plate CVar restored")
check(cvars.nameplateGameObjectMaxDistance == "20", "node plate distance restored")
check(cvars.SoftTargetInteractOnlyInRange == "1", "only-in-range restored")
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

-- ══ THE DEC 26, 2026 FIX — the cvar set, the plate anchor, both leak routes
-- (owner live check: herb nodes got nothing; NPC Dar sparkled with the star
-- fallback art; faced vendors got big friendly plates. Diagnosis card
-- t_1e73fa28.)

local function isShown()
  return NS._frame ~= nil and NS._frame.shown == true
end
local function resetCVars()
  cvars.SoftTargetInteract = "1"
  cvars.SoftTargetInteractRange = "10"
  cvars.SoftTargetInteractArc = "0"
  cvars.SoftTargetNameplateInteract = "0"
  cvars.SoftTargetIconGameObject = "0"
  cvars.nameplateGameObjectMaxDistance = "20"
  cvars.SoftTargetInteractOnlyInRange = "1"
end
local function freshStore()
  NS._enabled = false
  NS.Hide()
  _G.MightiePackDB.nodeSparkles = {}
  resetCVars()
end

-- (a) the cvar set: the OBJECT plate cvar is on, the UNIT cvar is quiet.
freshStore()
check(NS.Enable() == true, "Enable (fresh store, new cvar set)")
local cfgA = NS.GetConfig()
check(cvars.SoftTargetIconGameObject == "1", "SoftTargetIconGameObject=1 — the plate a node gets")
check(cvars.SoftTargetNameplateInteract == "0", "SoftTargetNameplateInteract held at 0 — no friendly NPC plates")
check(cvars.nameplateGameObjectMaxDistance == "40", "nameplateGameObjectMaxDistance at 40 yards")
check(cvars.SoftTargetInteractOnlyInRange == "0", "SoftTargetInteractOnlyInRange=0 — picked before gather range")
check(cfgA.savedCVars.SoftTargetIconGameObject == "0", "the player's own object-cvar value is saved")
check(cfgA.savedCVars.nameplateGameObjectMaxDistance == "20", "the player's own plate distance is saved")
NS.Disable()
check(cvars.SoftTargetIconGameObject == "0" and cvars.nameplateGameObjectMaxDistance == "20"
  and cvars.SoftTargetInteractOnlyInRange == "1" and cvars.SoftTargetNameplateInteract == "0",
  "Disable puts the player's own values back (new set too)")

-- (b) upgrade: a store saved by the OLD cvar set still restores, and gains the
-- new names (their originals read now, never our values).
freshStore()
_G.MightiePackDB.nodeSparkles = { savedCVars = {
  SoftTargetInteract = "1", SoftTargetInteractRange = "10",
  SoftTargetInteractArc = "0", SoftTargetNameplateInteract = "0",
} }
check(NS.Enable() == true, "Enable on an old-set store")
local cfgB = NS.GetConfig()
check(cvars.SoftTargetInteract == "3", "upgrade: the new set is written")
check(cvars.SoftTargetIconGameObject == "1", "upgrade: the object cvar is written")
check(cfgB.savedCVars.SoftTargetInteract == "1", "upgrade: the old saved original is kept (not ours)")
check(cfgB.savedCVars.SoftTargetIconGameObject == "0", "upgrade: the new name's original is read and saved")
check(cfgB.savedCVars.nameplateGameObjectMaxDistance == "20", "upgrade: plate distance original saved")
NS.Disable()
check(cvars.SoftTargetInteract == "1" and cvars.SoftTargetInteractRange == "10"
  and cvars.SoftTargetInteractArc == "0" and cvars.SoftTargetNameplateInteract == "0"
  and cvars.SoftTargetIconGameObject == "0" and cvars.nameplateGameObjectMaxDistance == "20"
  and cvars.SoftTargetInteractOnlyInRange == "1",
  "upgrade: Disable restores the old set AND the new set")
check(NS.GetConfig().savedCVars == nil, "upgrade: saved table cleared after restore")

-- (c) readiness: settings not loaded at Enable — nothing is saved or written
-- silently; a retry lands when they answer, and the world event re-applies.
local cvarsLoaded = false
local plainGet, plainSet = function(n) return cvars[n] end,
  function(n, v) if cvars[n] ~= nil then cvars[n] = tostring(v) end end
_G.GetCVar = function(n) if not cvarsLoaded then return nil end return cvars[n] end
_G.SetCVar = function(n, v) if cvarsLoaded and cvars[n] ~= nil then cvars[n] = tostring(v) end end
freshStore()
timers = {}
NS.Enable()
check(next(NS.GetConfig().savedCVars) == nil, "not loaded: nothing saved yet (not a fake saved table)")
check(cvars.SoftTargetIconGameObject == "0", "not loaded: nothing written yet")
check(#timers >= 1, "not loaded: a retry is scheduled instead of silently writing nothing")
cvarsLoaded = true
runTimers()
check(cvars.SoftTargetIconGameObject == "1", "retry: the set is written once the settings answer")
check(NS.GetConfig().savedCVars.SoftTargetIconGameObject == "0", "retry: the player's original is saved then")
check(#timers == 0, "retry: no further retries once applied")
-- the world event path, with no timer to help
freshStore()
cvarsLoaded = false
NS.Enable()
timers = {}
cvarsLoaded = true
NS._eventFrame.scripts.OnEvent(NS._eventFrame, "PLAYER_ENTERING_WORLD")
check(cvars.SoftTargetIconGameObject == "1", "PLAYER_ENTERING_WORLD re-applies when the load-time read failed")
_G.GetCVar, _G.SetCVar = plainGet, plainSet

-- (d) classifier: no UnitExists gate — a game object is not a unit.
freshStore()
_G.UnitExists = function() return false end
plate.unit = "nameplate1"; plateIsSoft = true; plateLookup = true
target = { guid = "GameObject-0-1-2-3-1617-000", name = "Peacebloom" }
check(NS.Enable() == true, "Enable for the classifier checks")
local k, n = NS.CurrentKind()
check(k == "herb" and n == "Peacebloom",
  "classifier: name + GameObject GUID decide with UnitExists false")
check(NS.Refresh() == "herb", "a herb node sparkles even though UnitExists('softinteract') is false")
check(isShown(), "frame shown for the node")

-- (e) leak route 1 — an NPC soft target with no node anywhere draws nothing.
target = { guid = "Creature-0-1-2-3-999-000", name = "Dar" }
check(NS.Refresh() == "none", "route 1: an NPC soft target is no kind")
check(not isShown(), "route 1: nothing drawn on the NPC's plate")
target = { guid = "Creature-0-1-2-3-999-000", name = "Peacebloom" }
check(NS.Refresh() == "none", "route 1: a Creature GUID with a herb name never sparkles")

-- (f) leak route 2 — the plate was the node's and gets recycled to another
-- unit: the quarter-second tick drops the sparkle at once.
target = { guid = "GameObject-0-1-2-3-1617-000", name = "Peacebloom" }
plate.unit = "nameplate1"; plateIsSoft = true
check(NS.Refresh() == "herb", "node sparkles on its own plate")
local fr = NS._frame
fr.scripts.OnUpdate(fr, 0.3)
check(fr.shown == true, "tick: an anchor that is still the soft target's keeps the sparkles")
plate.unit = "nameplate7"; plateIsSoft = false      -- the client recycled it
fr.scripts.OnUpdate(fr, 0.3)
check(fr.shown == false, "route 2: a plate recycled to another unit drops the sparkle on the tick")
check(NS._kind == nil and NS._plate == nil, "route 2: no kind and no plate left after the drop")

-- (g) Refresh refuses a plate that is not the soft target's.
plate.unit = "nameplate1"; plateIsSoft = false
local okFresh = NS.Refresh() == "staleplate"
check(okFresh, "Refresh: a plate whose unit is not the soft target is refused (staleplate)")
check(not isShown(), "staleplate hides the frame")
plateIsSoft = true

-- (h) plate lookup falls back to scanning the live plates.
plateLookup = false
check(NS.Refresh() == "herb", "plate found by scanning live plates (GetNamePlateForUnit answered nil)")
check(NS._frame ~= nil and NS._frame.anchor == plate, "anchored to the scanned plate")
check(isShown(), "shown on the scanned plate")
plateLookup = true

-- N-02: animate() shows sprites only when the count changes. A second
-- OnUpdate tick at the same count must not call Show() again; changing
-- _count re-shows, and dropping the count hides only the dropped tail.
do
  local fr = NS._frame
  local shows = 0
  for _, tex in ipairs(fr._sprites) do
    local origShow = tex.Show
    tex.Show = function(self) shows = shows + 1 return origShow(self) end
  end
  fr._shownCount = nil
  shows = 0
  fr.scripts.OnUpdate(fr, 0.016)
  local firstShows = shows
  check(firstShows > 0, "N-02. first animate shows the sprites (got " .. firstShows .. ")")
  shows = 0
  fr.scripts.OnUpdate(fr, 0.016)
  check(shows == 0, "N-02. second animate at the same count does not call Show again (got " .. shows .. ")")
  fr._count = (fr._count or 10) + 1
  shows = 0
  fr.scripts.OnUpdate(fr, 0.016)
  check(shows > 0, "N-02. a count change calls Show again (got " .. shows .. ")")
end

-- (i) texture: the file ID is refused on build 71619; the stock star draws.
textureRefusesId = true
NS._frame = nil; NS._texture = nil
check(NS.Refresh() == "herb", "Refresh rebuilds the frame for the texture check")
check(NS._texture == "Interface\\Cooldown\\star4", "ID refused -> the star fallback is what renders")
check(NS._frame ~= nil and NS._frame._sprites[1].tex == "Interface\\Cooldown\\star4", "the sprites carry the star texture")
textureRefusesId = false
NS._frame = nil; NS._texture = nil
check(NS.Refresh() == "herb", "Refresh rebuilds the frame again")
check(NS._texture == 984391, "when the client accepts the file ID it wins")
textureRefusesId = true
NS.Disable()

-- ══ M-08 (Dec 29 2026): CVar writes are deferred in combat and flushed on
-- PLAYER_REGEN_ENABLED (SetCVar is protected: it raises in combat).
freshStore()
combat = false
check(NS.Enable() == true, "M-08 setup: Enable out of combat")
check(cvars.SoftTargetInteract == "3", "M-08 out of combat: ApplyCVars writes immediately")
NS.Disable()
check(cvars.SoftTargetInteract == "1", "M-08 out of combat: RestoreCVars is immediate")

freshStore()
combat = true
local cvarWrites = 0
local realSetCVar = _G.SetCVar
_G.SetCVar = function(n, v) cvarWrites = cvarWrites + 1; return realSetCVar(n, v) end
check(NS.Enable() == true, "M-08: Enable in combat succeeds")
check(cvarWrites == 0, "M-08: in combat Enable writes NO CVar (SetCVar calls: " .. cvarWrites .. ")")
check(cvars.SoftTargetInteract == "1", "M-08: the player's CVar is untouched in combat")
check(NS._cvarsPending == "apply", "M-08: the apply call is queued")
-- Lockdown ends: the event flushes the queue.
combat = false
NS._eventFrame.scripts.OnEvent(NS._eventFrame, "PLAYER_REGEN_ENABLED")
check(cvarWrites > 0 and cvars.SoftTargetInteract == "3",
  "M-08: PLAYER_REGEN_ENABLED flushes the queued apply")
check(NS._cvarsPending == nil, "M-08: the queue is cleared after the flush")

-- Restore in combat: queued, no write; flushed on regen.
cvarWrites = 0
combat = true
NS.Disable()
check(cvarWrites == 0, "M-08: in combat RestoreCVars writes NO CVar")
check(cvars.SoftTargetInteract == "3", "M-08: the CVar stays ours while the restore is queued")
check(NS._cvarsPending == "restore", "M-08: the restore call is queued")
combat = false
NS._eventFrame.scripts.OnEvent(NS._eventFrame, "PLAYER_REGEN_ENABLED")
check(cvars.SoftTargetInteract == "1" and cvars.SoftTargetInteractRange == "10",
  "M-08: PLAYER_REGEN_ENABLED flushes the queued restore")
check(NS._cvarsPending == nil, "M-08: the restore queue is cleared")
_G.SetCVar = realSetCVar
freshStore()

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

-- ══ N31-N1: forbidden plates and metatable GetUnit/IsForbidden guards ══════
do
  freshStore()
  combat = false
  instance = false
  plateForbidden = false
  plateLookup = true
  plateIsSoft = true
  target = { guid = "GameObject-0-1-2-3-4-5", name = "Peacebloom" }
  check(NS.Enable() == true, "N31-N1 setup: Enable")

  local function makeMetaPlate(forbiddenVal, unitVal, throwForbidden)
    return setmetatable({}, {
      __index = {
        IsForbidden = function()
          if throwForbidden then error("forbidden probe threw") end
          return forbiddenVal
        end,
        GetUnit = function() return unitVal end,
      },
    })
  end

  local metaAllowed = makeMetaPlate(false, "nameplate1", false)
  local metaForbidden = makeMetaPlate(true, "nameplate1", false)
  local metaThrow = makeMetaPlate(false, "nameplate1", true)

  check(NS.PlateIsSoftTarget(metaAllowed) == true,
    "N31-N1: metatable GetUnit works when IsForbidden is false")
  check(NS.PlateIsSoftTarget(metaForbidden) == false,
    "N31-N1: forbidden plate (metatable IsForbidden) fails closed in PlateIsSoftTarget")
  check(NS.PlateIsSoftTarget(metaThrow) == false,
    "N31-N1: throwing IsForbidden fails closed in PlateIsSoftTarget")

  -- findPlate skips a forbidden result from GetNamePlateForUnit and falls
  -- through to GetNamePlates.
  local origGetForUnit = _G.C_NamePlate.GetNamePlateForUnit
  local origGetPlates = _G.C_NamePlate.GetNamePlates
  _G.C_NamePlate.GetNamePlateForUnit = function() return metaForbidden end
  _G.C_NamePlate.GetNamePlates = function() return { metaForbidden, metaAllowed } end
  check(NS.Refresh() == "herb", "N31-N1: Refresh skips forbidden lookup plate and anchors to allowed plate")
  check(NS._plate == metaAllowed, "N31-N1: anchored plate is the non-forbidden one")

  -- VerifyAnchor takes the frame down if the anchored plate turns forbidden.
  NS._plate = metaForbidden
  check(NS.VerifyAnchor() == false, "N31-N1: VerifyAnchor hides frame for forbidden plate")

  _G.C_NamePlate.GetNamePlateForUnit = origGetForUnit
  _G.C_NamePlate.GetNamePlates = origGetPlates
  NS.Disable()
end

-- B4-44: steady-state animate() does not call ClearAllPoints per sprite every frame.
do
  target = { guid = "GameObject-0-1-2-3-1617-000", name = "Peacebloom" }
  NS.Enable()
  check(NS.Refresh() == "herb", "B4-44 setup: herb node shown")
  local onUpdate = NS._frame and NS._frame.scripts and NS._frame.scripts.OnUpdate
  check(type(onUpdate) == "function", "B4-44 setup: OnUpdate installed")
  local clears = 0
  local origClears = {}
  for i, tex in ipairs(NS._frame._sprites) do
    origClears[i] = tex.ClearAllPoints
    tex.ClearAllPoints = function(self) clears = clears + 1 return origClears[i](self) end
  end
  onUpdate(NS._frame, 0.016)
  local firstFrameClears = clears
  clears = 0
  onUpdate(NS._frame, 0.016)
  onUpdate(NS._frame, 0.016)
  for i, tex in ipairs(NS._frame._sprites) do
    tex.ClearAllPoints = origClears[i]
  end
  check(firstFrameClears >= 1, "B4-44: initial frame clears points once per sprite")
  check(clears == 0, "B4-44: steady-state animate() calls ClearAllPoints 0 times (got " .. tostring(clears) .. ")")
  NS.Disable()
end

if fails > 0 then
  io.stderr:write(fails .. " failure(s)\n")
  os.exit(1)
end
print("node_sparkles_spec: all checks passed")
