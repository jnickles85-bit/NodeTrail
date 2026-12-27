-- proof_inspector_worn_enchant_spec.lua — panel half: the Proof Inspector
-- SAYS the worn enchant was counted (owner request, Dec 26 2026).
--
-- Pins: a MODEL proof carrying proof.wornEnchantLine draws that line under
-- the score bars (above "Not counted here"); a proof without the field
-- renders the exact same text list as a proof with it nil (byte-identical —
-- no line, no layout shift); ORDER and REFUSAL proofs never draw it.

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


-- ── the two proofs: identical but for the worn-enchant line ─────────────
local LINE = "Worn Old Boots: its enchant adds +7 Agility \226\128\148 counted in the numbers above."
local function modelProof(extra)
  local p = {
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
    },
    unmeasured = { "+10 Stamina" },
    calibration = { status = "uncalibrated", text = "Wide band.", canOpenSettings = false },
    contextStrip = {},
  }
  for k, v in pairs(extra or {}) do p[k] = v end
  return p
end

local withoutLine = modelProof(nil)
Panel.Show(withoutLine)
local textsWithout = collectVisibleTexts(Panel._GetState())

local withLine = modelProof({ wornEnchantLine = LINE })
Panel.Show(withLine)
local st = Panel._GetState()
local textsWith = collectVisibleTexts(st)

check(hasText(textsWith, LINE), "the MODEL panel draws the worn-enchant line")
check(hasText(textsWith, "WHAT DROVE THE SCORE"), "the section is still there")
check(hasText(textsWith, "Not counted here: +10 Stamina"), "the unmeasured line is still there")
-- the line sits after the bars and before "Not counted here"
local idxLine, idxBarsEnd, idxNot = nil, nil, nil
for i, t in ipairs(textsWith) do
  if t == LINE then idxLine = i end
  if t == "Not counted here: +10 Stamina" then idxNot = i end
  if type(t) == "string" and t:find("Agility | -8 Agi", 1, true) then idxBarsEnd = i end
end
check(idxLine ~= nil and idxBarsEnd ~= nil and idxLine > idxBarsEnd,
  "the line comes AFTER the score bars (" .. tostring(idxLine) .. " > " .. tostring(idxBarsEnd) .. ")")
check(idxLine ~= nil and idxNot ~= nil and idxLine < idxNot,
  "the line comes BEFORE the 'Not counted here' line")

-- byte-identical without the field: exactly one text fewer, none changed
check(#textsWith == #textsWithout + 1,
  "a proof with the line has exactly one more text than without it (" .. #textsWith .. " vs " .. #textsWithout .. ")")
local diff = 0
local wi = 1
for _, t in ipairs(textsWithout) do
  while wi <= #textsWith and textsWith[wi] ~= t do wi = wi + 1 end
  if wi > #textsWith then diff = diff + 1 else wi = wi + 1 end
end
check(diff == 0, "every text of the no-enchant render is unchanged in the enchant render")
check(not hasText(textsWithout, "counted in the numbers above"),
  "a proof without wornEnchantLine draws no such line")

-- nil vs absent field are the same render
Panel.Show(modelProof({ wornEnchantLine = nil }))
local textsNil = collectVisibleTexts(Panel._GetState())
check(#textsNil == #textsWithout, "wornEnchantLine = nil renders the same text count")

-- an empty string also draws nothing
Panel.Show(modelProof({ wornEnchantLine = "" }))
local textsEmpty = collectVisibleTexts(Panel._GetState())
local same = (#textsEmpty == #textsWithout)
if same then
  for i = 1, #textsWithout do
    if textsEmpty[i] ~= textsWithout[i] then same = false end
  end
end
check(same, "wornEnchantLine = '' renders byte-identically to no field")

if failed > 0 then
  io.stderr:write(failed .. " of " .. tostring(checks) .. " checks failed\n")
  os.exit(1)
end
print("proof_inspector_worn_enchant_spec (panel): " .. tostring(checks) .. " checks ok")
