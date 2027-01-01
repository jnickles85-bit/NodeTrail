-- tests/proof_inspector_panel_spec.lua — Proof Inspector Stage 1 Task 3 panel tests.
--
-- Verifies MightiePack/Modules/ProofInspector/Panel.lua against a headless WoW
-- frame model (tests/support/wowclient.lua) and Theme.lua:
--   1. Empty state (`Panel.Show(nil)`), auto-registration, Show/Hide/Toggle/IsShown/GetFrame.
--   2. MODEL mode: waterfall bars, bar hover tooltip, unmeasured & channel lines,
--      Uncertainty Ruler, Context Strip (Leveling/Dungeon/Raid + Flips!),
--      Calibration button visibility & click -> MightiePackWindow.Open("settings") / SelectTab("settings"),
--      plus pool reuse across re-renders.
--   3. WEAPON_MODEL & Tank two-track render: weapon profile bar + Survival/Threat posture lines.
--   4. ORDER mode: zero `%` bars, hides ruler/context strip, renders fallbackWhy, order, gains, losses, rules.
--   5. REFUSAL mode & Historical/Combat banners: headline, gateReason, parsedStats, banners.
--   6. Dual-slot switcher: visible with >=2 slots, click invokes PI.InspectLink(link, { slotOverride = altSlot, source = "switch" }).
--   7. Drag-drop slot: OnReceiveDrag / OnMouseUp with GetCursorInfo() -> "item" invokes PI.InspectCursor();
--      hover calls GameTooltip:SetHyperlink.
--   8. Combat & Escape safety + position persistence: UISpecialFrames contains MightiePackProofFrame once,
--      SetPropagateKeyboardInput is NEVER called (static + runtime), drag saves MightiePackDB.proofPos.
--
-- Run from repo root: lua5.1 tests/proof_inspector_panel_spec.lua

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

-- Runtime spy: SetPropagateKeyboardInput must NEVER be called anywhere in Panel.lua
local propagateCalls = 0
local origCreateFrame = CreateFrame
CreateFrame = function(...)
  local f = origCreateFrame(...)
  if type(f) == "table" then
    f.SetPropagateKeyboardInput = function()
      propagateCalls = propagateCalls + 1
    end
  end
  return f
end

tinsert, tremove, tsort = table.insert, table.remove, table.sort
format = string.format
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end

UISpecialFrames = {}
MightiePackDB = {}
StatForgeDB = { ui = { scale = 1 } }

local IN_COMBAT = false
InCombatLockdown = function() return IN_COMBAT end
UnitAffectingCombat = function() return IN_COMBAT end
issecretvalue = function() return false end

-- Tooltip & cursor mocks
local tipCalls = { owner = nil, hyperlink = nil, text = nil, lines = {}, shown = false }
GameTooltip = {
  SetOwner = function(_, owner)
    tipCalls.owner = owner
    tipCalls.hyperlink = nil
    tipCalls.text = nil
    tipCalls.lines = {}
  end,
  SetHyperlink = function(_, link) tipCalls.hyperlink = link end,
  SetText = function(_, text) tipCalls.text = text end,
  AddLine = function(_, line) tipCalls.lines[#tipCalls.lines + 1] = line end,
  Show = function() tipCalls.shown = true end,
  Hide = function() tipCalls.shown = false end,
}

local mockCursorKind, mockCursorID, mockCursorLink = nil, nil, nil
GetCursorInfo = function()
  return mockCursorKind, mockCursorID, mockCursorLink
end
ClearCursor = function()
  mockCursorKind, mockCursorID, mockCursorLink = nil, nil, nil
end

C_Item = {
  GetItemInfo = function(link)
    if type(link) == "string" then
      return "Mock Item", link, 3, 60
    end
    return nil
  end,
  GetItemQualityColor = function(q)
    if q == 3 then return 0.0, 0.44, 0.87 end
    return 1, 1, 1
  end,
}

-- Mock MightiePackWindow target for Calibration button
local winCalls = {}
MightiePackWindow = {
  Open = function(tab)
    winCalls[#winCalls + 1] = { method = "Open", tab = tab }
  end,
  SelectTab = function(tab)
    winCalls[#winCalls + 1] = { method = "SelectTab", tab = tab }
  end,
}

-- Load Theme.lua, ProofInspector/Core.lua, and ProofInspector/Panel.lua
local pkg = {
  addonName = "MightiePack",
  InCombat = function() return IN_COMBAT end,
}
_G.MightiePack = pkg

local function loadChunk(rel)
  local path = root .. "/MightiePack/" .. rel
  local chunk, err = loadfile(path)
  assert(chunk, "loadfile(" .. rel .. "): " .. tostring(err))
  return chunk("MightiePack", pkg)
end

loadChunk("Theme.lua")
loadChunk("Modules/ProofInspector/Core.lua")

-- Spy on PI methods before/after Panel loads
local PI = pkg.ProofInspector
local panelHandlerSet = nil
local origSetHandler = PI.SetPanelHandler
PI.SetPanelHandler = function(fn)
  panelHandlerSet = fn
  return origSetHandler(fn)
end

loadChunk("Modules/ProofInspector/Panel.lua")

local Panel = pkg.ProofInspectorPanel
check(type(Panel) == "table" and _G.MightiePackProofInspectorPanel == Panel,
  "Panel exported as pkg.ProofInspectorPanel and _G.MightiePackProofInspectorPanel")
check(panelHandlerSet == Panel.Show,
  "Panel auto-registers Panel.Show with PI.SetPanelHandler on load")

-- Helper to collect all visible text strings under state
local function collectVisibleTexts(state)
  local out = {}
  local f = Panel.GetFrame()
  if type(f) == "table" then
    for _, key in ipairs({ "verdictWordFS", "marginBandFS", "contextRoleFS", "bannerText" }) do
      local fs = f[key]
      if type(fs) == "table" and fs:IsShown() then
        out[#out + 1] = fs:GetText()
      end
    end
  end
  for _, s in ipairs(state.sections or {}) do
    if s.frame and s.frame:IsShown() and s.label then
      out[#out + 1] = s.label:GetText()
    end
  end
  for _, b in ipairs(state.bars or {}) do
    if b.frame and b.frame:IsShown() then
      out[#out + 1] = (b.labelFS and b.labelFS:GetText() or "") .. " | "
        .. (b.deltaFS and b.deltaFS:GetText() or "") .. " | "
        .. (b.pctFS and b.pctFS:GetText() or "")
    end
  end
  for _, t in ipairs(state.texts or {}) do
    if t and t:IsShown() then
      out[#out + 1] = t:GetText()
    end
  end
  if state.ruler and state.ruler.frame and state.ruler.frame:IsShown() then
    if state.ruler.summaryFS then out[#out + 1] = state.ruler.summaryFS:GetText() end
    if state.ruler.calFS then out[#out + 1] = state.ruler.calFS:GetText() end
  end
  for _, tile in ipairs(state.contextTiles or {}) do
    if tile.frame and tile.frame:IsShown() then
      out[#out + 1] = (tile.labelFS and tile.labelFS:GetText() or "") .. " :: "
        .. (tile.verdictFS and tile.verdictFS:GetText() or "")
        .. (tile.flipFS and tile.flipFS:IsShown() and (" :: " .. tile.flipFS:GetText()) or "")
    end
  end
  return out
end

local function hasText(lines, needle)
  for _, l in ipairs(lines) do
    if type(l) == "string" and l:find(needle, 1, true) then
      return true
    end
  end
  return false
end

local function countVisibleBars(state)
  local n = 0
  for _, b in ipairs(state.bars or {}) do
    if b.frame and b.frame:IsShown() then n = n + 1 end
  end
  return n
end

-- ── 1. Empty State & Lifecycle ────────────────────────────────────────────
do
  check(Panel.GetFrame() == nil, "frame is lazily built (nil before first Show)")
  check(Panel.IsShown() == false, "IsShown() is false before Show")

  Panel.Show(nil)
  local f = Panel.GetFrame()
  check(type(f) == "table" and f:GetName() == "MightiePackProofFrame",
    "Panel.Show(nil) builds MightiePackProofFrame")
  check(Panel.IsShown() == true, "IsShown() is true after Panel.Show(nil)")
  check(f:GetFrameStrata() == "DIALOG", "frame strata is DIALOG")
  check(f:GetWidth() == 510 and f:GetHeight() == 540, "frame size is 510x540")
  check(f.switchSlotBtn and not f.switchSlotBtn:IsShown(),
    "empty state hides dual-slot switcher")
  local st = Panel._GetState()
  check(st.ruler == nil or not st.ruler.frame:IsShown(),
    "empty state hides Uncertainty Ruler")
  check(st.ruler == nil or not st.ruler.calBtn:IsShown(),
    "empty state hides Calibration button")
  check(countVisibleBars(st) == 0, "empty state renders 0 bars")

  -- Empty prompt visible
  check(f.emptyPromptFS ~= nil and f.emptyPromptFS:IsShown()
    and f.emptyPromptFS:GetText() == "Drop any item here, click Why? on a row, or use /mp why",
    "empty state displays drop-slot prompt")

  -- Close button hides frame
  f.closeBtn:GetScript("OnClick")(f.closeBtn)
  check(Panel.IsShown() == false, "clicking X close button hides frame")

  -- Toggle opens with PI.LastProof() and closes again
  local toggleOpen = Panel.Toggle()
  check(toggleOpen == true and Panel.IsShown() == true, "Toggle() opens frame when hidden")
  local toggleClose = Panel.Toggle()
  check(toggleClose == false and Panel.IsShown() == false, "Toggle() hides frame when shown")
end

-- ── 2. MODEL mode render + Calibration button + Context Strip + Pooling ───
do
  local modelProof = {
    mode = "MODEL",
    verdict = "UPGRADE",
    verdictWord = "Upgrade",
    roleLabel = "Fury Warrior",
    contextKey = "dungeon",
    contextLabel = "Dungeon",
    item = { link = "|Hitem:1234|h[Lionheart Helm]|h", name = "Lionheart Helm", icon = 133122, slotWord = "head" },
    worn = { link = "|Hitem:1000|h[Old Helm]|h", name = "Old Helm", icon = 133100 },
    margin = 0.021,
    band = 0.004,
    gate = { kind = "asymmetric_a2", lossFloor = -0.004, gainFloor = 0.005 },
    bars = {
      { kind = "stat", word = "Strength", label = "Strength", delta = 15, deltaText = "+15 Str", margin = 0.026 },
      { kind = "stat", word = "Agility", label = "Agility", delta = -8, deltaText = "-8 Agi", margin = -0.014 },
      { kind = "setbonus", word = "SetBonus", label = "Activates (2) Valor", deltaText = "+40 AP", margin = 0.007 },
      { kind = "synergy", word = "Synergy", label = "Stat synergy / interaction", deltaText = "", margin = 0.002, note = "Combined stat scaling" },
    },
    unmeasured = { "+10 Stamina" },
    channelBreakdown = { terms = { melee = 0.015, spell = 0.006, seal = 0, judgement = 0, holystrike = 0 } },
    calibration = {
      status = "uncalibrated",
      text = "Wide band: Agi->Crit is estimated — open Calibration in Pack Settings.",
      canOpenSettings = true,
    },
    contextStrip = {
      { key = "leveling", label = "Leveling", margin = -0.008, band = 0.004, verdictWord = "Not an upgrade", flipped = true },
      { key = "dungeon",  label = "Dungeon",  margin = 0.021,  band = 0.004, verdictWord = "Upgrade",        flipped = false },
      { key = "raid",     label = "Raid",     margin = 0.025,  band = 0.004, verdictWord = "Upgrade",        flipped = false },
    },
  }

  Panel.Show(modelProof)
  local st = Panel._GetState()
  local texts = collectVisibleTexts(st)

  check(Panel.IsShown() == true, "MODEL Show displays frame")
  check(hasText(texts, "Upgrade"), "MODEL displays verdictWord")
  check(hasText(texts, "+2.1% (±0.4% band)"), "MODEL displays formatted margin and band")
  check(hasText(texts, "Dungeon · Fury Warrior"), "MODEL displays contextLabel · roleLabel")
  check(hasText(texts, "WHAT DROVE THE SCORE"), "MODEL renders WHAT DROVE THE SCORE section")
  check(countVisibleBars(st) == 4, "MODEL renders all 4 waterfall bars")
  check(hasText(texts, "Strength | +15 Str | +2.6%"), "MODEL renders positive stat bar")
  check(hasText(texts, "Agility | -8 Agi | -1.4%"), "MODEL renders negative stat bar")
  check(hasText(texts, "Activates (2) Valor | +40 AP | +0.7%"), "MODEL renders setbonus bar")
  check(hasText(texts, "Not counted here: +10 Stamina"), "MODEL renders unmeasured stats line")
  check(hasText(texts, "Channels: Melee: +1.5% · Spell: +0.6%"), "MODEL renders channel breakdown")
  check(hasText(texts, "HOW CLEAR IS THE CALL?"), "MODEL renders Uncertainty Ruler section")
  check(hasText(texts, "Loss < -0.4% | Band -0.4% <= score <= +0.5% | Gain > +0.5% | Score +2.1%"), "MODEL renders Uncertainty Ruler summary")
  check(hasText(texts, "WOULD CONTEXT CHANGE IT?"), "MODEL renders Context Strip section")
  check(hasText(texts, "Leveling :: Not an upgrade (-0.8%) :: Flips!"), "MODEL marks flipped context in Context Strip")
  check(hasText(texts, "Dungeon (Active) :: Upgrade (+2.1%)"), "MODEL marks active context in Context Strip")

  -- Hovering synergy bar with note triggers GameTooltip
  local synRow = st.bars[4]
  synRow.frame:GetScript("OnEnter")(synRow.frame)
  check(tipCalls.shown == true and tipCalls.text == "Stat synergy / interaction"
    and tipCalls.lines[1] == "Combined stat scaling",
    "hovering bar with note shows T.Tooltip with note")
  synRow.frame:GetScript("OnLeave")(synRow.frame)
  check(tipCalls.shown == false, "leaving bar hides tooltip")

  -- Calibration button visible when canOpenSettings = true, click opens settings
  check(st.ruler.calBtn:IsShown() == true, "Calibration button visible when canOpenSettings = true")
  winCalls = {}
  st.ruler.calBtn:GetScript("OnClick")(st.ruler.calBtn)
  check(#winCalls == 1 and winCalls[1].tab == "settings",
    "clicking Open Calibration opens MightiePackWindow to 'settings'")

  -- Fallback to SelectTab if Open is absent
  local savedOpen = MightiePackWindow.Open
  MightiePackWindow.Open = nil
  winCalls = {}
  st.ruler.calBtn:GetScript("OnClick")(st.ruler.calBtn)
  check(#winCalls == 1 and winCalls[1].method == "SelectTab" and winCalls[1].tab == "settings",
    "Calibration button falls back to SelectTab('settings') when Open is absent")
  MightiePackWindow.Open = savedOpen

  -- canOpenSettings = false hides button; re-render reuses bar pool (no frame leak)
  local prevBarPoolSize = #st.bars
  modelProof.calibration.canOpenSettings = false
  modelProof.bars = { modelProof.bars[1], modelProof.bars[2] }
  Panel.Show(modelProof)
  check(st.ruler.calBtn:IsShown() == false, "Calibration button hidden when canOpenSettings = false")
  check(#st.bars == prevBarPoolSize and countVisibleBars(st) == 2,
    "re-render reuses pooled bar rows without allocating extra frames")
end

-- ── 3. WEAPON_MODEL & Tank two-track render ───────────────────────────────
do
  local weaponTankProof = {
    mode = "WEAPON_MODEL",
    verdict = "NOT_UPGRADE",
    verdictWord = "Not an upgrade",
    roleLabel = "Protection Warrior",
    contextKey = "raid",
    contextLabel = "Raid",
    item = { link = "|Hitem:2222|h[Fast Tank Blade]|h", name = "Fast Tank Blade", icon = 135349, slotWord = "main hand" },
    worn = { link = "|Hitem:2221|h[Slow Mace]|h", name = "Slow Mace", icon = 133045 },
    margin = -0.018,
    band = 0.004,
    gate = { kind = "asymmetric_a2", lossFloor = -0.004, gainFloor = 0.005 },
    bars = {
      { kind = "weapon", word = "WeaponProfile", label = "Weapon profile (DPS / speed)", deltaText = "+2.5 DPS, -0.4 spd", margin = -0.022, note = "Includes weapon normalization shift" },
      { kind = "stat", word = "Stamina", label = "Stamina", delta = 6, deltaText = "+6 Stamina", margin = 0.004 },
    },
    tankTracks = {
      posture = "balanced",
      postureReason = "Threat loss vetoes minor survival gain",
      decidingTrack = "threat",
      survival = { margin = 0.006, band = 0.004, state = "pos", driving = "Stamina" },
      threat   = { margin = -0.018, band = 0.004, state = "neg", driving = "Weapon DPS" },
    },
    calibration = { status = "calibrated", text = "Narrow band: calibrated on this character.", canOpenSettings = false },
    contextStrip = {},
  }

  Panel.Show(weaponTankProof)
  local st = Panel._GetState()
  local texts = collectVisibleTexts(st)
  check(hasText(texts, "Weapon profile (DPS / speed) | +2.5 DPS, -0.4 spd | -2.2%"),
    "WEAPON_MODEL renders WeaponProfile bar")
  check(hasText(texts, "Posture: balanced"), "Tank two-track displays posture")
  check(hasText(texts, "Threat loss vetoes minor survival gain"), "Tank two-track displays postureReason")
  check(hasText(texts, "Survival: +0.6% (±0.4% band) · Stamina"), "Tank two-track displays Survival track")
  check(hasText(texts, "Threat [Deciding]: -1.8% (±0.4% band) · Weapon DPS"), "Tank two-track marks deciding Threat track")
end

-- ── 4. ORDER mode render (zero % bars) ────────────────────────────────────
do
  local orderProof = {
    mode = "ORDER",
    verdict = "UPGRADE",
    verdictWord = "Upgrade",
    roleLabel = "Arms Warrior",
    contextKey = "leveling",
    contextLabel = "Leveling",
    item = { link = "|Hitem:3333|h[Leveling Greaves]|h", name = "Leveling Greaves", icon = 132541, slotWord = "legs" },
    worn = { link = "|Hitem:3330|h[Old Greaves]|h", name = "Old Greaves", icon = 132540 },
    bars = {},
    ladder = {
      fallbackWhy = "Below level 60 model floor; using leveling stat priority.",
      order = { "Strength", "Agility", "Stamina" },
      gains = { { word = "Strength", label = "Strength", amount = 8 } },
      losses = { { word = "Agility", label = "Agility", amount = 3 } },
      rules = { "Decided by Strength", "Pool fence applied" },
    },
  }

  Panel.Show(orderProof)
  local st = Panel._GetState()
  local texts = collectVisibleTexts(st)

  check(countVisibleBars(st) == 0, "ORDER mode hides all % waterfall bars")
  check(not st.ruler.frame:IsShown(), "ORDER mode hides Uncertainty Ruler")
  check(not (st.contextTiles[1] and st.contextTiles[1].frame:IsShown()),
    "ORDER mode hides Context Strip")
  for _, line in ipairs(texts) do
    check(not line:find("%", 1, true), "ORDER mode displays zero '%' strings (saw: " .. tostring(line) .. ")")
  end
  check(hasText(texts, "WHY PRIORITY LADDER RAN"), "ORDER mode renders WHY PRIORITY LADDER RAN")
  check(hasText(texts, "Below level 60 model floor; using leveling stat priority."), "ORDER mode displays fallbackWhy")
  check(hasText(texts, "Order: Strength > Agility > Stamina"), "ORDER mode displays priority order")
  check(hasText(texts, "+8 Strength"), "ORDER mode displays gains")
  check(hasText(texts, "-3 Agility"), "ORDER mode displays losses")
  check(hasText(texts, "Decided by Strength"), "ORDER mode displays rules")
end

-- ── 5. REFUSAL mode & Historical / Combat Banners ─────────────────────────
do
  local refusalProof = {
    mode = "REFUSAL",
    verdict = "UNKNOWN",
    verdictWord = "Can't judge",
    roleLabel = "Holy Priest",
    contextKey = "raid",
    contextLabel = "Raid",
    item = { link = "|Hitem:4444|h[Mystery Trinket]|h", name = "Mystery Trinket", icon = 134001, slotWord = "trinket" },
    worn = {},
    bars = {},
    refusal = {
      headline = "Can't judge this item",
      gateReason = "Equip: Chance on spell cast proc is unmodeled.",
      parsedStats = { "+12 Intellect", "+9 Spirit" },
    },
    historicalNote = "Re-inspected against current gear & spec (logged verdict was: Upgrade)",
    inCombatReadOnly = true,
  }

  Panel.Show(refusalProof)
  local st = Panel._GetState()
  local f = Panel.GetFrame()
  local texts = collectVisibleTexts(st)

  check(countVisibleBars(st) == 0, "REFUSAL mode renders 0 bars")
  check(hasText(texts, "WHY TOUCHSTONE STOPPED"), "REFUSAL mode renders WHY TOUCHSTONE STOPPED")
  check(hasText(texts, "Can't judge this item"), "REFUSAL mode displays refusal headline")
  check(hasText(texts, "Equip: Chance on spell cast proc is unmodeled."), "REFUSAL mode displays gateReason")
  check(hasText(texts, "STATS TOUCHSTONE DID READ"), "REFUSAL mode renders STATS TOUCHSTONE DID READ")
  check(hasText(texts, "+12 Intellect"), "REFUSAL mode lists parsedStats")
  check(f.bannerBox:IsShown() == true, "banner visible when historicalNote / inCombatReadOnly present")
  check(hasText(texts, "Read-only in combat"), "combat banner displays read-only message")
  check(hasText(texts, "Re-inspected against current gear & spec"), "historical banner displays historicalNote")

  -- Empty parsedStats fallback
  refusalProof.refusal.parsedStats = {}
  refusalProof.inCombatReadOnly = false
  refusalProof.historicalNote = nil
  Panel.Show(refusalProof)
  local texts2 = collectVisibleTexts(Panel._GetState())
  check(hasText(texts2, "No readable combat stats on this item."), "REFUSAL displays empty parsedStats fallback")
  check(f.bannerBox:IsShown() == false, "banner hides when neither combat nor historical note is set")
end

-- ── 6. Dual-slot switcher ─────────────────────────────────────────────────
do
  local inspectCalls = {}
  local origInspectLink = PI.InspectLink
  PI.InspectLink = function(link, opts)
    inspectCalls[#inspectCalls + 1] = { link = link, opts = opts }
  end

  local ringProof = {
    mode = "MODEL",
    verdict = "UPGRADE",
    verdictWord = "Upgrade",
    roleLabel = "Mage",
    contextKey = "dungeon",
    contextLabel = "Dungeon",
    item = { link = "|Hitem:5555|h[Band of Power]|h", name = "Band of Power", icon = 133344, slotWord = "finger" },
    worn = { name = "Old Ring" },
    activeSlot = 11,
    dualSlots = {
      { slot = 11, label = "Ring 1" },
      { slot = 12, label = "Ring 2" },
    },
    margin = 0.015,
    band = 0.004,
    gate = { kind = "asymmetric_a2", lossFloor = -0.004, gainFloor = 0.005 },
    bars = { { kind = "stat", word = "Intellect", label = "Intellect", deltaText = "+10 Int", margin = 0.015 } },
    calibration = { status = "model", text = "Model sensitivity.", canOpenSettings = false },
    contextStrip = {},
  }

  Panel.Show(ringProof)
  local f = Panel.GetFrame()
  check(f.switchSlotBtn:IsShown() == true, "switchSlotBtn visible when dualSlots has 2 slots")
  check(f.switchSlotBtn:GetText() == "Switch to Ring 2",
    "switchSlotBtn label targets alternate slot (got " .. tostring(f.switchSlotBtn:GetText()) .. ")")

  f.switchSlotBtn:GetScript("OnClick")(f.switchSlotBtn)
  check(#inspectCalls == 1
    and inspectCalls[1].link == "|Hitem:5555|h[Band of Power]|h"
    and type(inspectCalls[1].opts) == "table"
    and inspectCalls[1].opts.slotOverride == 12
    and inspectCalls[1].opts.source == "switch",
    "clicking switchSlotBtn invokes PI.InspectLink(link, { slotOverride = 12, source = 'switch' })")

  PI.InspectLink = origInspectLink
end

-- ── 7. Drag-drop slot & item tooltip hover ────────────────────────────────
do
  local cursorCalls = 0
  local origInspectCursor = PI.InspectCursor
  PI.InspectCursor = function()
    cursorCalls = cursorCalls + 1
  end

  local f = Panel.GetFrame()
  mockCursorKind, mockCursorID, mockCursorLink = "item", 6666, "|Hitem:6666|h[Dropped Axe]|h"
  f.dropSlot:GetScript("OnReceiveDrag")(f.dropSlot)
  check(cursorCalls == 1, "dropSlot OnReceiveDrag with cursor item invokes PI.InspectCursor()")

  f.dropSlot:GetScript("OnMouseUp")(f.dropSlot, "LeftButton")
  check(cursorCalls == 2, "dropSlot OnMouseUp with cursor item invokes PI.InspectCursor()")

  mockCursorKind = nil
  f.dropSlot:GetScript("OnReceiveDrag")(f.dropSlot)
  check(cursorCalls == 2, "dropSlot ignores drag when cursor does not hold an item")

  -- Hovering dropSlot sets hyperlink on GameTooltip
  f.dropSlot:GetScript("OnEnter")(f.dropSlot)
  check(tipCalls.shown == true and tipCalls.hyperlink == "|Hitem:5555|h[Band of Power]|h",
    "hovering dropSlot calls GameTooltip:SetHyperlink with current proof item link")
  f.dropSlot:GetScript("OnLeave")(f.dropSlot)
  check(tipCalls.shown == false, "leaving dropSlot hides GameTooltip")

  PI.InspectCursor = origInspectCursor
end

-- ── 8. Combat, Escape (UISpecialFrames), Position Save & Static Hygiene ───
do
  local usfCount = 0
  for _, n in ipairs(UISpecialFrames) do
    if n == "MightiePackProofFrame" then usfCount = usfCount + 1 end
  end
  check(usfCount == 1, "UISpecialFrames contains 'MightiePackProofFrame' exactly once (got " .. usfCount .. ")")
  check(propagateCalls == 0, "SetPropagateKeyboardInput was NEVER called at runtime (calls=" .. propagateCalls .. ")")

  -- Static check: Panel.lua must never mention SetPropagateKeyboardInput
  local fh = assert(io.open(root .. "/MightiePack/Modules/ProofInspector/Panel.lua", "r"))
  local srcText = fh:read("*a")
  fh:close()
  check(srcText:find("SetPropagateKeyboardInput", 1, true) == nil,
    "Panel.lua contains zero SetPropagateKeyboardInput references")

  -- Dragging headerBar saves MightiePackDB.proofPos
  local f = Panel.GetFrame()
  -- B4-53: headerBar OnDragStart does not call StartMoving in combat
  local moveCalls = 0
  local origStartMoving = f.StartMoving
  f.StartMoving = function(...) moveCalls = moveCalls + 1 if origStartMoving then return origStartMoving(...) end end
  IN_COMBAT = true
  f.headerBar:GetScript("OnDragStart")(f.headerBar)
  check(moveCalls == 0, "B4-53: headerBar OnDragStart does not call StartMoving in combat")
  IN_COMBAT = false
  f.StartMoving = origStartMoving
  f:ClearAllPoints()
  f:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 140, -90)
  f.headerBar:GetScript("OnDragStart")(f.headerBar)
  f.headerBar:GetScript("OnDragStop")(f.headerBar)
  check(type(MightiePackDB.proofPos) == "table"
    and MightiePackDB.proofPos.point == "TOPLEFT"
    and MightiePackDB.proofPos.x == 140
    and MightiePackDB.proofPos.y == -90,
    "headerBar OnDragStop saves { point, x, y } to MightiePackDB.proofPos")

  -- Combat fail-safe rendering works without throwing
  IN_COMBAT = true
  local combatProof = {
    mode = "REFUSAL",
    verdict = "BLOCKED",
    verdictWord = "Can't judge",
    roleLabel = "Mage",
    contextLabel = "Raid",
    item = {},
    worn = {},
    bars = {},
    refusal = { headline = "Paused in combat", gateReason = "Finish combat to inspect a new item.", parsedStats = {} },
    inCombatReadOnly = true,
  }
  local okC = pcall(Panel.Show, combatProof)
  check(okC == true and Panel.IsShown() == true, "Panel.Show works safely in combat")
  IN_COMBAT = false
end

-- ── 9. Geometry checks (C.Drawn & C.Overlaps via wowclient.lua) ───────────
do
  local geomProof = {
    mode = "MODEL",
    verdict = "UPGRADE",
    verdictWord = "Upgrade",
    roleLabel = "Protection Paladin",
    contextKey = "dungeon",
    contextLabel = "Dungeon",
    item = { link = "|Hitem:7777|h[Signet of Deep Geometry]|h", name = "Signet of Deep Geometry", icon = 133344, slotWord = "finger" },
    worn = { link = "|Hitem:7776|h[Old Copper Band]|h", name = "Old Copper Band", icon = 133300 },
    activeSlot = 11,
    dualSlots = {
      { slot = 11, label = "Ring 1" },
      { slot = 12, label = "Ring 2" },
    },
    margin = 0.021,
    band = 0.004,
    gate = { kind = "asymmetric_a2", lossFloor = -0.004, gainFloor = 0.005 },
    bars = {
      { kind = "stat", word = "Stamina", label = "Stamina", deltaText = "+12 Stamina", margin = 0.015 },
      { kind = "stat", word = "Intellect", label = "Intellect", deltaText = "+8 Intellect", margin = 0.006 },
    },
    calibration = {
      status = "uncalibrated",
      text = "Wide band: Agi->Dodge and Int->Crit scaling on this character are currently estimated from level curves. Open Calibration in Pack Settings to measure your true character ratios.",
      canOpenSettings = true,
    },
    contextStrip = {
      { key = "leveling", label = "Leveling", margin = -0.100, band = 0.004, verdictWord = "Not an upgrade", flipped = true },
      { key = "dungeon",  label = "Dungeon",  margin = 0.021,  band = 0.004, verdictWord = "Upgrade",        flipped = false },
      { key = "raid",     label = "Raid",     margin = 0.025,  band = 0.004, verdictWord = "Upgrade",        flipped = false },
    },
    historicalNote = "Re-inspected against current gear & spec (logged verdict was: Sidegrade)",
  }

  Panel.Show(geomProof)
  local f = Panel.GetFrame()
  local st = Panel._GetState()

  -- Drop-slot FontStrings + icon + dual-slot switcher
  local rDrop = C.Rect(f.dropSlot)
  local rName = C.Rect(f.itemNameFS)
  local rWorn = C.Rect(f.wornFS)
  check(C.Drawn(f.itemNameFS) == true and rName.height > 0,
    "geometry: itemNameFS is Drawn with positive height (got " .. tostring(rName.height) .. ")")
  check(C.Drawn(f.wornFS) == true and rWorn.height > 0,
    "geometry: wornFS is Drawn with positive height (got " .. tostring(rWorn.height) .. ")")
  check(rName.bottom >= rDrop.bottom and rWorn.bottom >= rDrop.bottom,
    "geometry: itemNameFS and wornFS stay inside dropSlot vertically")
  check(not C.Overlaps(f.itemNameFS, f.wornFS), "geometry: itemNameFS and wornFS do not overlap")
  check(not C.Overlaps(f.itemNameFS, f.itemIconBox), "geometry: itemNameFS does not overlap icon")
  check(not C.Overlaps(f.wornFS, f.itemIconBox), "geometry: wornFS does not overlap icon")
  check(not C.Overlaps(f.itemNameFS, f.switchSlotBtn), "geometry: itemNameFS does not overlap switchSlotBtn")
  check(not C.Overlaps(f.wornFS, f.switchSlotBtn), "geometry: wornFS does not overlap switchSlotBtn")

  -- Verdict & Banner strip
  check(C.Drawn(f.verdictWordFS) == true, "geometry: verdictWordFS is Drawn")
  check(C.Drawn(f.marginBandFS) == true, "geometry: marginBandFS is Drawn")
  check(C.Drawn(f.contextRoleFS) == true, "geometry: contextRoleFS is Drawn")
  check(C.Drawn(f.bannerText) == true, "geometry: bannerText is Drawn")
  check(not C.Overlaps(f.verdictWordFS, f.contextRoleFS), "geometry: verdictWordFS and contextRoleFS do not overlap")
  check(not C.Overlaps(f.contextRoleFS, f.bannerBox), "geometry: contextRoleFS and bannerBox do not overlap")

  -- Waterfall bar rows
  for idx, row in ipairs(st.bars) do
    if row.frame and row.frame:IsShown() then
      check(C.Drawn(row.labelFS) == true, "geometry: bar " .. idx .. " labelFS Drawn")
      check(C.Drawn(row.deltaFS) == true, "geometry: bar " .. idx .. " deltaFS Drawn")
      check(C.Drawn(row.pctFS) == true, "geometry: bar " .. idx .. " pctFS Drawn")
      check(not C.Overlaps(row.labelFS, row.deltaFS), "geometry: bar " .. idx .. " labelFS/deltaFS no overlap")
      check(not C.Overlaps(row.deltaFS, row.bar.cavity), "geometry: bar " .. idx .. " deltaFS/cavity no overlap")
      check(not C.Overlaps(row.bar.cavity, row.pctFS), "geometry: bar " .. idx .. " cavity/pctFS no overlap")
    end
  end

  -- Uncertainty Ruler (3-line calibration text + Open Calibration button)
  local rb = st.ruler
  local rRuler = C.Rect(rb.frame)
  local rCal = C.Rect(rb.calFS)
  check(C.Drawn(rb.frame) == true, "geometry: rulerBlock frame is Drawn")
  check(C.Drawn(rb.summaryFS) == true, "geometry: ruler summaryFS is Drawn")
  check(C.Drawn(rb.calFS) == true, "geometry: ruler 3-line calFS is Drawn")
  check(C.Drawn(rb.calBtn) == true, "geometry: ruler calBtn is Drawn")
  check(not C.Overlaps(rb.summaryFS, rb.calFS), "geometry: ruler summaryFS and calFS do not overlap")
  check(not C.Overlaps(rb.calFS, rb.calBtn), "geometry: ruler calFS and calBtn do not overlap")
  check(rCal.bottom >= rRuler.bottom,
    "geometry: 3-line calFS fits inside rulerBlock.frame (calBottom=" .. tostring(rCal.bottom)
      .. " >= rulerBottom=" .. tostring(rRuler.bottom) .. ")")
  local ctxSection = st.sections[3]
  check(ctxSection ~= nil and not C.Overlaps(rb.frame, ctxSection.frame),
    "geometry: rulerBlock does not overlap Context Strip section header")

  -- Context Strip tiles (including 2-line verdict + Flips! badge)
  for idx = 1, 3 do
    local tile = st.contextTiles[idx]
    local rTile = C.Rect(tile.frame)
    local rFlip = C.Rect(tile.flipFS)
    check(C.Drawn(tile.frame) == true, "geometry: contextTile " .. idx .. " is Drawn")
    check(C.Drawn(tile.labelFS) == true, "geometry: contextTile " .. idx .. " labelFS is Drawn")
    check(C.Drawn(tile.verdictFS) == true, "geometry: contextTile " .. idx .. " verdictFS is Drawn")
    check(not C.Overlaps(tile.labelFS, tile.verdictFS),
      "geometry: contextTile " .. idx .. " labelFS/verdictFS do not overlap")
    if idx == 1 then
      check(C.Drawn(tile.flipFS) == true, "geometry: flipped tile flipFS is Drawn")
      check(not C.Overlaps(tile.verdictFS, tile.flipFS),
        "geometry: flipped tile verdictFS and flipFS do not overlap")
      check(rFlip.bottom >= rTile.bottom,
        "geometry: flipFS stays inside contextTile bounds")
    end
  end
  check(not C.Overlaps(st.contextTiles[1].frame, st.contextTiles[2].frame),
    "geometry: contextTile 1 and 2 do not overlap")
  check(not C.Overlaps(st.contextTiles[2].frame, st.contextTiles[3].frame),
    "geometry: contextTile 2 and 3 do not overlap")

  -- Also check dropSlot without dual-slot switcher
  geomProof.dualSlots = nil
  Panel.Show(geomProof)
  local rNameNoSwitch = C.Rect(f.itemNameFS)
  local rWornNoSwitch = C.Rect(f.wornFS)
  check(C.Drawn(f.itemNameFS) == true and rNameNoSwitch.height > 0,
    "geometry: itemNameFS Drawn without switchSlotBtn")
  check(C.Drawn(f.wornFS) == true and rWornNoSwitch.height > 0,
    "geometry: wornFS Drawn without switchSlotBtn")
  check(not C.Overlaps(f.itemNameFS, f.wornFS),
    "geometry: itemNameFS and wornFS do not overlap without switchSlotBtn")

  -- EVIDENCE & CONFIDENCE section renders at st.sections[4] (AFTER Context Strip)
  geomProof.dualSlots = { { slot = 11, slotWord = "finger" }, { slot = 12, slotWord = "finger" } }
  geomProof.evidence = {
    isRefusal = false,
    tier = "medium",
    tierLabel = "Medium",
    source = "Caster DPS model (declared sheet)",
    date = "2026-12-17",
    stampNote = "formula-derived from a declared sheet",
    guideSource = "Wowhead Fire guide",
    guideDate = "2026-12-05",
    reasons = { "Talents not scanned — assuming default template for Precision" },
    traitStatus = { missingLabels = { "Precision" }, rankZero = {} },
    disagreement = { summary = "Model says Upgrade; Wowhead Fire guide (2026-12-05) favors equipped on Crit", detail = "Why they differ: live model vs static order." },
  }
  Panel.Show(geomProof)
  local evSection = st.sections[4]
  check(evSection ~= nil and evSection.label:GetText() == "EVIDENCE & CONFIDENCE",
    "evidence section placed at st.sections[4] after Context Strip")
  check(st.sections[3] ~= nil and st.sections[3].label:GetText() == "WOULD CONTEXT CHANGE IT?",
    "st.sections[3] remains Context Strip")

  -- N1: with an EMPTY context strip, the evidence section takes the
  -- strip's place at st.sections[3] — its index is positional, not 4.
  geomProof.contextStrip = {}
  Panel.Show(geomProof)
  local evSection3 = st.sections[3]
  check(evSection3 ~= nil and evSection3.label:GetText() == "EVIDENCE & CONFIDENCE",
    "evidence section sits at st.sections[3] when the Context Strip is empty")
  check(st.sections[4] == nil or not C.Drawn(st.sections[4].frame),
    "no fourth section is drawn when the Context Strip is empty")
  geomProof.contextStrip = {
    { key = "leveling", label = "Leveling", margin = -0.100, band = 0.004, verdictWord = "Not an upgrade", flipped = true },
    { key = "dungeon",  label = "Dungeon",  margin = 0.021,  band = 0.004, verdictWord = "Upgrade",        flipped = false },
    { key = "raid",     label = "Raid",     margin = 0.025,  band = 0.004, verdictWord = "Upgrade",        flipped = false },
  }
end

if failed == 0 then
  print(("proof_inspector_panel_spec: %d check(s), 0 failed"):format(checks))
  print("proof_inspector_panel_spec: ok")
else
  io.stderr:write(("proof_inspector_panel_spec: %d failure(s) out of %d check(s)\n"):format(failed, checks))
  os.exit(1)
end
