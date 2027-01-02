-- forager_button_gate_spec.lua — design §7.4 / R4: the profession-
-- window buttons, ported to Forever's Professions UI (audit G1/F7;
-- port design: bruce/2026-12-03-forager-professions-port-design.md).
--
--   * the integration is fail-quiet: without the Professions surface
--     there is nothing to attach to, and attaching says so instead of
--     erroring; while the load-on-demand addon has not loaded, one
--     arrival registration is left and that is all;
--   * a badge appears on a reagent slot's icon ONLY when the module
--     covers that material (floor or a recorded find) — no dead
--     buttons — and only on Basic slots of the player's own crafting
--     form, never the inspect form;
--   * the badge rides its pooled slot (parented to it, stored on it),
--     so pool recycling carries it and a re-shown recipe re-evaluates
--     it; an uncached item name defers the answer instead of
--     concluding "not covered";
--   * clicking it lands the lookup on that material and opens the
--     pack window on the Forager tab (FG.OpenLookup's contract).
--
-- The stub world deliberately has NO Classic trade-skill surface —
-- TradeSkillFrame_SetSelection does not exist here, exactly as on
-- the 1.60.1 client — so the pre-port code, which probed only for
-- that surface, can never attach in this world: every check below
-- fails against it. The frame chain, the pooled slots and the Init
-- hook point are modelled on the Forever branch of the client
-- source, as the port design records.

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."

local failed = 0
local function check(cond, msg)
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

-- ── Client surface: frames, item cache, the Professions chain ──────────
local function newButton()
  local b = { shown = false, scripts = {} }
  function b:Show() self.shown = true end
  function b:Hide() self.shown = false end
  function b:SetPoint(...) self.point = { ... } end
  function b:ClearAllPoints() self.point = nil end
  function b:SetSize() end
  function b:SetScript(n, fn) self.scripts[n] = fn end
  function b:SetFrameLevel(l) self.level = l end
  function b:GetFrameLevel() return self.level or 1 end
  function b:CreateFontString()
    local fs = {}
    function fs:SetPoint() end
    function fs:SetText(t) self.text = t end
    return fs
  end
  return b
end
CreateFrame = function(_, _, parent)
  local b = newButton()
  b._parent = parent
  return b
end

-- Item names by ID; 1006 is deliberately uncached until it "loads".
local itemNames = {
  [1001] = "Bruiseweed",       -- in the guide, with zones: covered
  [1002] = "Blackmouth Oil",   -- not in the guide
  [1003] = "Empty Vial",       -- not in the guide
  [1004] = "Felcloth",         -- in the guide, no floor and no find yet
  [1005] = "Mageweave Cloth",  -- in the guide, with zones: covered
  [1007] = "Swiftthistle",     -- a real herb reagent the guide does not carry
}
C_Item = { GetItemInfo = function(id) return itemNames[id] end }

-- The ContinueOnItemLoad deferral, captured per item.
local deferred = {}
Item = {
  CreateFromItemID = function(_, id)
    return { ContinueOnItemLoad = function(_, fn) deferred[id] = fn end }
  end,
}

Enum = { CraftingReagentType = { Basic = 1, Modifying = 2, Finishing = 3, Optional = 4 } }

local hooks = {}
hooksecurefunc = function(a, b, c)
  if type(a) == "table" then
    hooks[#hooks + 1] = { target = a, name = b, fn = c }
  else
    hooks[#hooks + 1] = { name = a, fn = b }
  end
end

local BASIC = Enum.CraftingReagentType.Basic
local MODIFYING = Enum.CraftingReagentType.Modifying
local function newSlot(reagentType, itemIDs)
  local reagents = {}
  for i, id in ipairs(itemIDs) do reagents[i] = { itemID = id } end
  local s = { Button = newButton() }
  s._schematic = { reagentType = reagentType, reagents = reagents }
  function s:GetReagentSlotSchematic() return self._schematic end
  return s
end
local function newForm(slots, isInspection)
  local f = { isInspection = isInspection or false, _slots = slots }
  function f:GetSlots() return self._slots end
  return f
end

local pkg = {}
local function loadFile(path, into)
  local chunk, err = loadfile(root .. "/MightiePack/" .. path)
  check(chunk ~= nil, "loadfile " .. path .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", into)
  check(ok, "load " .. path .. ": " .. tostring(e))
end

loadFile("Modules/Forager/Data.lua", pkg)
loadFile("Modules/Forager/Core.lua", pkg)
local FG = pkg.Forager
check(type(FG) == "table", "pkg.Forager exists")

ForagerDB = nil

-- ── Fail-quiet: no Professions surface, no EventUtil, no attach ────────
check(rawget(_G, "TradeSkillFrame_SetSelection") == nil,
  "this world has no Classic selection surface, as on the real client")
check(FG.AttachReagentButtons() == false,
  "with neither the Professions surface nor EventUtil, there is nothing to attach to")

-- ── Load-on-demand: one arrival registration, nothing more ─────────────
local loadCallbacks = {}
EventUtil = { ContinueOnAddOnLoaded = function(name, fn) loadCallbacks[name] = fn end }
check(FG.AttachReagentButtons() == false,
  "Blizzard_Professions not loaded yet: not attached")
check(type(loadCallbacks["Blizzard_Professions"]) == "function",
  "but one arrival registration is left for it")
check(FG._buttonsWatching == true, "and it is not registered twice over")

-- ── The addon arrives: attach, hook, and the recipe already shown ──────
local slotA = newSlot(BASIC, { 1002, 1001 })  -- uncovered entry first, covered second
local slotB = newSlot(BASIC, { 1002, 1003 })  -- nothing covered (the screenshot's rows)
local slotC = newSlot(BASIC, { 1004 })        -- Felcloth: in the guide, not covered yet
local slotD = newSlot(MODIFYING, { 1005 })    -- covered material, wrong slot kind
local slotE = newSlot(BASIC, { 1006 })        -- name not cached yet
local slotF = newSlot(BASIC, { 1007 })        -- Swiftthistle: not in the guide
local form = newForm({ slotA, slotB, slotC, slotD, slotE, slotF })
local mixin = { Init = function() end }
ProfessionsRecipeSchematicFormMixin = mixin
ProfessionsFrame = { CraftingPage = { SchematicForm = form } }

local arrive = loadCallbacks["Blizzard_Professions"]
check(type(arrive) == "function", "the arrival registration exists to fire")
if type(arrive) ~= "function" then
  -- Nothing downstream can run: this is the pre-port failure shape.
  print(("forager_button_gate_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
arrive()
check(FG._buttonsAttached == true, "when the addon loads, the attach lands")
check(#hooks == 1 and hooks[1].target == mixin and hooks[1].name == "Init",
  "the one hook is on the schematic form's Init")
local initHook = hooks[1].fn

-- Attaching evaluates the recipe already on screen, no click needed.
local badgeA = slotA._fgButton
check(type(badgeA) == "table" and badgeA.shown == true and badgeA._material == "Bruiseweed",
  "a covered reagent (Bruiseweed, floor zones) gets its badge")
check(badgeA._parent == slotA, "the badge is parented to its pooled slot")
check(type(badgeA.point) == "table" and badgeA.point[1] == "BOTTOMRIGHT"
  and badgeA.point[2] == slotA.Button and badgeA.point[3] == "BOTTOMRIGHT",
  "and sits at the icon's bottom-right corner (D1)")
check(slotB._fgButton == nil,
  "Blackmouth Oil and Empty Vial — outside the guide — get no badge")
check(slotC._fgButton == nil,
  "Felcloth — in the guide but with no floor and no find — gets no badge yet")
check(slotD._fgButton == nil, "a Modifying slot gets no badge, covered or not")
check(slotE._fgButton == nil and type(deferred[1006]) == "function",
  "an uncached name defers instead of concluding: no badge, one deferral waiting")
check(slotF._fgButton == nil,
  "Swiftthistle — a real herb reagent the guide does not carry — gets no badge")

-- ── Later recipes: the hook re-evaluates every slot ────────────────────
initHook(form)
check(badgeA.shown == true and badgeA._material == "Bruiseweed",
  "a repeat Init leaves a correct badge correct")

-- A find covers Felcloth: the same refresh now shows its badge.
FG.RecordFind("Felcloth", { zone = "Felwood", x = 0.5, y = 0.5 })
initHook(form)
local badgeC = slotC._fgButton
check(type(badgeC) == "table" and badgeC.shown == true and badgeC._material == "Felcloth",
  "once the player has found Felcloth, its badge appears")

-- The uncached item loads: the deferral re-runs the refresh by itself.
itemNames[1006] = "Grave Moss"
deferred[1006]()
local badgeE = slotE._fgButton
check(type(badgeE) == "table" and badgeE.shown == true and badgeE._material == "Grave Moss",
  "when the name lands, the deferred refresh badges Grave Moss")

-- Pool recycling: the slot is re-used for another recipe and its
-- badge — the same object — follows the schematic, both ways.
slotB._schematic = { reagentType = BASIC, reagents = { { itemID = 1005 } } }
initHook(form)
check(type(slotB._fgButton) == "table" and slotB._fgButton.shown == true
  and slotB._fgButton._material == "Mageweave Cloth",
  "a recycled slot badges its new recipe's covered reagent")
slotA._schematic = { reagentType = BASIC, reagents = { { itemID = 1003 } } }
initHook(form)
check(slotA._fgButton == badgeA and badgeA.shown == false and badgeA._material == nil,
  "and a recycled slot whose recipe covers nothing hides the same badge")

-- The inspect form renders through the same mixin: no badges there.
local inspectSlot = newSlot(BASIC, { 1001 })
initHook(newForm({ inspectSlot }, true))
check(inspectSlot._fgButton == nil, "the inspect form gets no badge (D3)")

-- ── The click lands the lookup ─────────────────────────────────────────
local openedTab = nil
pkg.Window = { Open = function(tab) openedTab = tab end }
badgeC.scripts.OnClick(badgeC)
check(FG.SelectedMaterial() == "Felcloth",
  "clicking lands the lookup on the reagent's material")
check(openedTab == "forager", "and opens the pack window on the Forager tab")

-- ── Already loaded before Forager enabled: attach is immediate ─────────
EventUtil = nil
local pkg2 = {}
loadFile("Modules/Forager/Data.lua", pkg2)
loadFile("Modules/Forager/Core.lua", pkg2)
check(pkg2.Forager.AttachReagentButtons() == true,
  "with the surface already present, the attach needs no watcher")

-- ── B4-42: secret item name in itemName() is screened safely ───────────
do
  local function boom() error("secret value touched") end
  local SECRET_NAME = setmetatable({}, {
    __tostring = function() return "secret-name" end,
    __index = boom, __eq = boom, __lt = boom, __le = boom, __concat = boom, __len = boom,
  })
  local origType = rawget(_G, "type")
  rawset(_G, "issecretvalue", function(v) return v == SECRET_NAME end)
  rawset(_G, "type", function(v)
    if v == SECRET_NAME then return "string" end
    return origType(v)
  end)
  local origGetItem = rawget(_G, "GetItemInfo")
  rawset(_G, "GetItemInfo", function(id)
    if id == 1099 then return SECRET_NAME end
    return origGetItem and origGetItem(id) or nil
  end)
  local secretSlot = newSlot(BASIC, { 1099 })
  local okS = pcall(initHook, newForm({ secretSlot }, false))
  rawset(_G, "type", origType)
  rawset(_G, "issecretvalue", nil)
  rawset(_G, "GetItemInfo", origGetItem)
  check(okS and secretSlot._fgButton == nil,
    "B4-42: secret item name from GetItemInfo is screened without badge or throw")
end

if failed == 0 then
  print("forager_button_gate_spec: ok")
else
  print(("forager_button_gate_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
