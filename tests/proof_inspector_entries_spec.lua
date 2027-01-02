-- proof_inspector_entries_spec.lua — Proof Inspector Stage 1 Seam D:
-- Discoverable Entry Points, Keybinding, Options, TOC, & Row Triggers.
--
-- Verifies:
--   1. Bindings.xml & Core.lua: binding globals + /mp why (hover & link) + help text.
--   2. MightiePack.toc: ProofInspector Core & Panel load after Theme/Touchstone/Models
--      and before Options.lua / Window.lua; Bindings.xml is NOT a TOC entry (it is
--      auto-loaded by name — a TOC-listed .xml is parsed as UI XML, #438 revert).
--   3. Options.lua: 6th FEATURES row ("Proof Inspector"), checkbox toggles PI.SetEnabled,
--      "Open" button calls Panel.Show(LastProof), 6-row height scaling, zero overlap.
--   4. HearthTab.lua: Why? button on non-gap plannerRows calls PI.InspectLink without
--      invoking PL.ExecuteAction; hidden on isGap == true rows; zero overlap with
--      effortFS / chevFS.
--   5. AuctionUpgrades/Panel.lua: Why? button on AH rows calls PI.InspectLink without
--      calling OpenInAH; zero overlap with priceFS / gainFS.
--   6. UpgradesTab.lua: row Why? button calls PI.InspectLink (source="upgrades"),
--      header "Proof Inspector" opens Panel.Show(LastProof), Shift-click preserves
--      chat link, zero overlap with Equip / equipNote / change / BestSet / toggle / count.
--   7. LogTab.lua: row Why? button calls PI.InspectLink (source="log", historicalVerdict,
--      slotOverride=rawSlot), Shift-click preserves chat link, zero overlap with stamp.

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

local function readAll(path)
  local f = io.open(path, "r")
  if not f then return nil end
  local s = f:read("*a")
  f:close()
  return s
end

-- ── 1 & 2. Static file checks (Bindings.xml & MightiePack.toc) ──────────
local bindingsXml = readAll(root .. "/MightiePack/Bindings.xml")
check(type(bindingsXml) == "string" and bindingsXml ~= "", "1: MightiePack/Bindings.xml exists")
if type(bindingsXml) == "string" then
  check(bindingsXml:find('name="MIGHTIEPACK_PROOF_INSPECT"', 1, true) ~= nil,
    "1: Bindings.xml declares MIGHTIEPACK_PROOF_INSPECT")
  -- R-01 (bindings) root cause: a binding with only `header=` registers no Key
  -- Bindings section on this client (the only one of the nine installed
  -- Bindings.xml files with no `category=`). The `category=` attribute names
  -- the section the row lands under.
  local bindingTag = bindingsXml:match("<Binding[^>]*MIGHTIEPACK_PROOF_INSPECT[^>]*>")
  check(bindingTag ~= nil and bindingTag:find('category="MightiePack"', 1, true) ~= nil,
    "1: Bindings.xml binding carries category=\"MightiePack\" (registers the Key Bindings section)")
  check(bindingsXml:find("MightiePack.ProofInspector.InspectHovered()", 1, true) ~= nil,
    "1: Bindings.xml calls MightiePack.ProofInspector.InspectHovered()")
end

local tocText = readAll(root .. "/MightiePack/MightiePack.toc")
check(type(tocText) == "string" and tocText ~= "", "2: MightiePack.toc readable")
local tocFiles = {}
local tocIndex = {}
for line in (tocText or ""):gmatch("[^\r\n]+") do
  local t = line:gsub("^%s+", ""):gsub("%s+$", "")
  if t ~= "" and not t:match("^##") then
    tocFiles[#tocFiles + 1] = t
    tocIndex[t] = #tocFiles
  end
end

local piCoreIdx = tocIndex["Modules/ProofInspector/Core.lua"]
local piPanelIdx = tocIndex["Modules/ProofInspector/Panel.lua"]
local themeIdx = tocIndex["Theme.lua"]
local tsEndIdx = tocIndex["Modules/Touchstone/BootstrapEnd.lua"]
local modelsIdx = tocIndex["Modules/Models/BestSet.lua"]
local optionsIdx = tocIndex["Options.lua"]
local windowIdx = tocIndex["Window.lua"]
local bindingsIdx = tocIndex["Bindings.xml"]

-- Revert of #438 (R-01 was a false positive): Bindings.xml is auto-loaded by
-- name and must NOT be a TOC entry. A TOC-listed .xml is parsed as UI XML,
-- and <Binding> is not a UI element — the client errors on every load.
check(bindingsIdx == nil,
  "2: MightiePack.toc does NOT list Bindings.xml (auto-loaded by name; a TOC-listed .xml is parsed as UI XML)")

check(piCoreIdx ~= nil, "2: MightiePack.toc lists Modules/ProofInspector/Core.lua")
check(piPanelIdx ~= nil, "2: MightiePack.toc lists Modules/ProofInspector/Panel.lua")
if piCoreIdx and piPanelIdx and themeIdx and tsEndIdx and modelsIdx and optionsIdx and windowIdx then
  check(piCoreIdx > themeIdx and piCoreIdx > tsEndIdx and piCoreIdx > modelsIdx,
    "2: ProofInspector/Core.lua loads after Theme, Touchstone, and Models")
  check(piPanelIdx > piCoreIdx, "2: ProofInspector/Panel.lua loads after ProofInspector/Core.lua")
  check(piPanelIdx < optionsIdx and piPanelIdx < windowIdx,
    "2: ProofInspector loads before Options.lua and Window.lua")
end

-- ── Install wowclient harness and load full TOC ─────────────────────────
local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install({ width = 1920, height = 1080 })

tinsert = table.insert
tremove = table.remove
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end

MightiePackDB = { modules = { Touchstone = true, Forager = true, OnTheGrind = true }, seen = { firstRun = true }, bugCount = 0 }
MightiePackCharDB = {}
StatForgeDB = { ui = { scale = 1 }, firstUse = false }
ChestAdvisorDB = { gearFor = "combat", context = "leveling", log = {} }

local chatLog = {}
DEFAULT_CHAT_FRAME = {
  AddMessage = function(_, msg) chatLog[#chatLog + 1] = tostring(msg or "") end,
}

local insertedLinks = {}
local openedChatLinks = {}
local shiftDown = false
IsShiftKeyDown = function() return shiftDown end
ChatEdit_InsertLink = function(lnk)
  insertedLinks[#insertedLinks + 1] = lnk
  return true
end
ChatFrame_OpenChat = function(txt)
  openedChatLinks[#openedChatLinks + 1] = txt
end

local COMBAT = false
InCombatLockdown = function() return COMBAT end
UnitAffectingCombat = function() return COMBAT end
UnitClass = function(u) if u == "player" then return "Rogue", "ROGUE", 4 end end
UnitLevel = function(u) if u == "player" then return 60 end end
UnitName = function(u) if u == "player" then return "Testrogue" end end
GetInventoryItemLink = function() return nil end
GetInventoryItemID = function() return nil end
TooltipDataProcessor = { AddTooltipPostCall = function() end }
Enum = { TooltipDataType = { Item = 0 } }
CreateColor = function(r, g, b) return { GetRGB = function() return r, g, b end } end
C_Item = {
  GetItemInfoInstant = function(id) return id, "Item " .. tostring(id), nil, "INVTYPE_FINGER", 0, 14, 4 end,
  GetItemInfo = function() return nil end,
  GetItemIconByID = function() return 134400 end,
}
GetItemInfo = function() return nil end
GetItemIcon = function() return 134400 end

local ahShown = false
AuctionHouseFrame = {
  IsShown = function() return ahShown end,
  GetRight = function() return 900 end,
  GetTop = function() return 800 end,
  GetBottom = function() return 200 end,
  GetLeft = function() return 100 end,
}

local pkg = {}
for _, rel in ipairs(tocFiles) do
  -- The harness executes Lua only; the client loads .xml entries (e.g.
  -- Bindings.xml) itself, so skip non-.lua TOC entries here.
  if rel:match("%.lua$") then
    local chunk, err = loadfile(root .. "/MightiePack/" .. rel)
    check(chunk ~= nil, "loadfile " .. rel .. ": " .. tostring(err))
    if chunk then
      local ok, e = pcall(chunk, "MightiePack", pkg)
      check(ok, "load " .. rel .. ": " .. tostring(e))
    end
  end
end

pkg.EnableModules()
for _, f in ipairs(C.allFrames) do
  local handler = f.GetScript and f:GetScript("OnEvent")
  if type(handler) == "function" then
    pcall(handler, f, "ADDON_LOADED", "MightiePack")
  end
end

local PI = pkg.ProofInspector
local PIPanel = pkg.ProofInspectorPanel
local W = pkg.Window
local T = pkg.Theme
local PL = pkg.Planner
local AU = pkg.AuctionUpgrades
local AUPanel = pkg.AuctionUpgradesPanel

check(type(PI) == "table" and type(PIPanel) == "table", "setup: ProofInspector Core & Panel loaded")

-- Spy ProofInspector calls
local inspectLinkCalls = {}
local inspectHoveredCalls = 0
local panelShowCalls = {}
local sentinelProof = { mode = "modeled", link = "|Hitem:999|h[Last]|h", name = "Last" }

PI.InspectLink = function(link, opts)
  inspectLinkCalls[#inspectLinkCalls + 1] = { link = link, opts = opts }
  return sentinelProof
end
PI.InspectHovered = function()
  inspectHoveredCalls = inspectHoveredCalls + 1
  return sentinelProof
end
PI.LastProof = function()
  return sentinelProof
end
PIPanel.Show = function(proof)
  panelShowCalls[#panelShowCalls + 1] = proof
  return {}
end

-- ── 1b. Core.lua binding globals & /mp why slash command ────────────────
check(_G.BINDING_HEADER_MIGHTIEPACK == "MightiePack",
  "1: Core.lua sets BINDING_HEADER_MIGHTIEPACK = 'MightiePack'")
check(_G.BINDING_NAME_MIGHTIEPACK_PROOF_INSPECT == "Inspect hovered item (Why? Proof)",
  "1: Core.lua sets BINDING_NAME_MIGHTIEPACK_PROOF_INSPECT")

inspectHoveredCalls = 0
inspectLinkCalls = {}
SlashCmdList.MIGHTIEPACK("why")
check(inspectHoveredCalls == 1 and #inspectLinkCalls == 0,
  "1: /mp why dispatches PI.InspectHovered()")

local sampleLink = "|cff0070dd|Hitem:12345::::::::60:1::::::|h[Test Blade]|h|r"
SlashCmdList.MIGHTIEPACK("why " .. sampleLink)
check(#inspectLinkCalls == 1 and inspectLinkCalls[1].link == sampleLink
  and type(inspectLinkCalls[1].opts) == "table" and inspectLinkCalls[1].opts.source == "slash",
  "1: /mp why <link> dispatches PI.InspectLink(link, { source = 'slash' })")

chatLog = {}
SlashCmdList.MIGHTIEPACK("help")
local sawWhyHelp = false
for _, msg in ipairs(chatLog) do
  if msg:find("why", 1, true) then sawWhyHelp = true break end
end
check(sawWhyHelp, "1: /mp help includes /mp why")

-- ── 3. Options.lua: 6th FEATURES row, toggle, Open button, height & geometry
W.Open("settings")
local boxes = pkg.optionsBoxes
check(type(boxes) == "table", "3: pkg.optionsBoxes exists")
check(type(boxes.ProofInspector) == "table", "3: boxes.ProofInspector checkbox exists")
check(type(boxes.ProofInspectorOpen) == "table", "3: boxes.ProofInspectorOpen button exists")

if type(boxes.ProofInspector) == "table" then
  check(boxes.ProofInspector:GetChecked() == true, "3: Proof Inspector checkbox starts checked")
  boxes.ProofInspector:SetChecked(false)
  C.FireScript(boxes.ProofInspector, "OnClick")
  check(PI.Enabled() == false and MightiePackDB.proofInspector == false,
    "3: unchecking Proof Inspector calls PI.SetEnabled(false)")
  boxes.ProofInspector:SetChecked(true)
  C.FireScript(boxes.ProofInspector, "OnClick")
  check(PI.Enabled() == true and MightiePackDB.proofInspector == true,
    "3: checking Proof Inspector calls PI.SetEnabled(true)")
end

panelShowCalls = {}
if type(boxes.ProofInspectorOpen) == "table" then
  C.FireScript(boxes.ProofInspectorOpen, "OnClick")
  check(#panelShowCalls == 1 and panelShowCalls[1] == sentinelProof,
    "3: Open button calls Panel.Show(PI.LastProof())")
end

-- Geometry & height check on Options.lua
local proofRow = boxes.ProofInspector and boxes.ProofInspector:GetParent()
local offSpecBtn = boxes.OffSpec
local offSpecRow = offSpecBtn and offSpecBtn:GetParent()
check(type(proofRow) == "table" and type(offSpecRow) == "table", "3: proofRow and offSpecRow exist")
if type(proofRow) == "table" and type(offSpecRow) == "table" then
  check(not C.Overlaps(proofRow, offSpecRow), "3: proofRow does not overlap offSpecRow")
  check(not C.Overlaps(boxes.ProofInspector, boxes.ProofInspectorOpen),
    "3: Proof Inspector checkbox and Open button do not overlap")
  -- Find CALIBRATION heading in optionsPanel
  local calHeading = nil
  local function walkFind(node, depth)
    if type(node) ~= "table" or depth > 6 or calHeading then return end
    if type(node.GetText) == "function" and node:GetText() == "CALIBRATION" then
      calHeading = node
      return
    end
    if type(node.GetChildren) == "function" then
      for _, k in ipairs(node:GetChildren()) do walkFind(k, depth + 1) end
    end
  end
  walkFind(pkg.optionsPanel, 0)
  check(type(calHeading) == "table", "3: CALIBRATION heading found")
  if type(calHeading) == "table" then
    check(not C.Overlaps(proofRow, calHeading),
      "3: proofRow does not overlap CALIBRATION heading")
    local pr = C.Rect(proofRow)
    local cr = C.Rect(calHeading)
    check(pr.bottom >= cr.top - 0.5,
      ("3: CALIBRATION sits below proofRow (proof bottom %.1f, cal top %.1f)"):format(pr.bottom, cr.top))
  end
end

-- Check computeContentHeight scaled to 6 rows
local sl = pkg.optionsScrollList
local contentH = type(sl) == "table" and type(sl.child) == "table" and sl.child:GetHeight() or 0
check(type(sl) == "table" and type(contentH) == "number" and contentH > 0,
  "3: optionsScrollList.child height recorded (" .. tostring(contentH) .. ")")
if type(contentH) == "number" and contentH > 0 then
  check(contentH > 500, "3: contentHeight scales cleanly with 6 FEATURES rows (" .. tostring(contentH) .. ")")
end

-- ── 4. HearthTab.lua: Road Ahead plannerRows Why? button ────────────────
local execCalls = {}
PL.ExecuteAction = function(row)
  execCalls[#execCalls + 1] = row
  return true
end

local planItemLink = "|cff1eff00|Hitem:22222::::::::60:1::::::|h[Planner Helm]|h|r"
local planSnapshot = {
  plan = {
    spec = { name = "Combat", weightsKey = "combat", level = 60 },
    context = "raid",
    milestone = { text = "Level 60" },
    questProbe = { status = "ok" },
    refused = {},
    rows = {
      {
        name = "Planner Helm",
        link = planItemLink,
        slot = 1,
        icon = 134400,
        gainText = "+2.4% dps",
        effortText = "In Bags",
        isGap = false,
      },
      {
        name = "Empty Neck Slot",
        link = nil,
        slot = 2,
        detail = "Check Gear Radar",
        effortText = "Gear Radar",
        isGap = true,
      },
    },
  },
}

W.Open("touchstone")
W.SelectNav("home")
local HT = W.HearthTab
HT.Show(planSnapshot)

local pRows = HT.plannerRows
check(type(pRows) == "table" and #pRows >= 2, "4: HearthTab.plannerRows populated")
if type(pRows) == "table" and pRows[1] and pRows[2] then
  local r1, r2 = pRows[1], pRows[2]
  check(type(r1.whyBtn) == "table" and r1.whyBtn:IsShown(),
    "4: Why? button shown on non-gap planner row with link")
  check(type(r2.whyBtn) == "table" and not r2.whyBtn:IsShown(),
    "4: Why? button hidden on isGap == true planner row")

  check(not C.Overlaps(r1.effortFS, r1.whyBtn),
    "4: planner row effortFS does not overlap Why? button")
  check(not C.Overlaps(r1.whyBtn, r1.chevFS),
    "4: planner row Why? button does not overlap chevFS")
  check(not C.Overlaps(r1.gainFS, r1.effortFS),
    "4: planner row gainFS does not overlap effortFS when shifted")

  inspectLinkCalls = {}
  execCalls = {}
  C.FireScript(r1.whyBtn, "OnClick")
  check(#inspectLinkCalls == 1 and inspectLinkCalls[1].link == planItemLink
    and inspectLinkCalls[1].opts.source == "planner"
    and inspectLinkCalls[1].opts.slotOverride == 1,
    "4: clicking Why? on planner row calls PI.InspectLink(link, { source='planner', slotOverride=1 })")
  check(#execCalls == 0,
    "4: clicking Why? on planner row does NOT invoke PL.ExecuteAction")

  -- Disabled toggle hides Why?
  PI.SetEnabled(false)
  HT.Refresh(planSnapshot, true)
  check(not r1.whyBtn:IsShown(), "4: Why? hidden when ProofInspector is disabled")
  PI.SetEnabled(true)
  HT.Refresh(planSnapshot, true)
  check(r1.whyBtn:IsShown(), "4: Why? shown again when ProofInspector is re-enabled")
end

-- ── 5. AuctionUpgrades/Panel.lua: AH row Why? button ────────────────────
local openInAHCalls = {}
local ahLink = "|cff0070dd|Hitem:33333::::::::60:1::::::|h[Auction Pauldrons]|h|r"
local origCA = rawget(_G, "ChestAdvisor")
local savedCA = origCA
local savedJudge = type(savedCA) == "table" and savedCA._judgeQuestReward or nil
if type(savedCA) ~= "table" then
  savedCA = {}
  rawset(_G, "ChestAdvisor", savedCA)
end
savedCA._judgeQuestReward = function()
  return "UPGRADE", "+3.1%", { equipSlot = 3 }
end
local builtAhRow = AU.EvaluateItemLink(ahLink, 33333, "INVTYPE_SHOULDER", {
  spec = {},
  wornLinks = {},
})
savedCA._judgeQuestReward = savedJudge
rawset(_G, "ChestAdvisor", origCA)
check(type(builtAhRow) == "table" and builtAhRow.slot == 3,
  "5: AU.EvaluateItemLink populates entry.slot from resolved inventory slot")
builtAhRow = builtAhRow or { itemID = 33333, link = ahLink }
builtAhRow.name = "Auction Pauldrons"
builtAhRow.quality = 3
builtAhRow.icon = 134400
builtAhRow.gainText = "+3.1%"
builtAhRow.minBuyout = 50000
local ahResults = { builtAhRow }
AU.GetResults = function() return ahResults end
AU.OpenInAH = function(entry) openInAHCalls[#openInAHCalls + 1] = entry end
AU.GetStatus = function() return { phase = "done", found = 1, text = "1 upgrade found" } end
AU.SetEnabled(true)

ahShown = true
check(AUPanel.OnAuctionHouseShow() == true, "5: AH panel builds out of combat")
AUPanel.Show()
AUPanel.Refresh()

local ahSlot = AUPanel.rows and AUPanel.rows[1]
check(type(ahSlot) == "table" and type(ahSlot.whyBtn) == "table" and ahSlot.whyBtn:IsShown(),
  "5: Why? button shown on AH row")
if type(ahSlot) == "table" and type(ahSlot.whyBtn) == "table" then
  check(not C.Overlaps(ahSlot.price, ahSlot.whyBtn),
    "5: AH row priceFS does not overlap Why? button")
  check(not C.Overlaps(ahSlot.gain, ahSlot.whyBtn),
    "5: AH row gainFS does not overlap Why? button")
  check(not C.Overlaps(ahSlot.name, ahSlot.whyBtn),
    "5: AH row nameFS does not overlap Why? button")

  inspectLinkCalls = {}
  openInAHCalls = {}
  C.FireScript(ahSlot.whyBtn, "OnClick")
  check(#inspectLinkCalls == 1 and inspectLinkCalls[1].link == ahLink
    and inspectLinkCalls[1].opts.source == "ah"
    and inspectLinkCalls[1].opts.slotOverride == 3,
    "5: clicking Why? on AH row calls PI.InspectLink(link, { source='ah', slotOverride=3 })")
  check(#openInAHCalls == 0,
    "5: clicking Why? on AH row does NOT trigger AU.OpenInAH")
end

-- ── 6. UpgradesTab.lua: row Why?, header Proof Inspector, Shift-click ───
local upLink = "|cff1eff00|Hitem:44444::::::::60:1::::::|h[Bag Ring]|h|r"
local bankLink = "|cff1eff00|Hitem:44445::::::::60:1::::::|h[Bank Ring]|h|r"
local worseLink = "|cffffffff|Hitem:44446::::::::60:1::::::|h[Worse Ring]|h|r"
local mockVerdicts = {
  [upLink] = {
    verdict = "UPGRADE",
    reason = "+10 Agility",
    slotWord = "finger",
    link = upLink,
    id = 44444,
    bag = 0,
    slot = 1,
    invSlot = 12,
    equipSlot = 12,
  },
  [bankLink] = {
    verdict = "UPGRADE",
    reason = "+12 Agility",
    slotWord = "finger",
    link = bankLink,
    id = 44445,
    bag = -1,
    slot = 2,
    invSlot = 11,
    equipSlot = 11,
  },
  [worseLink] = {
    verdict = "NOT_UPGRADE",
    reason = "-4 Agility",
    slotWord = "finger",
    link = worseLink,
    id = 44446,
    bag = 0,
    slot = 3,
    invSlot = 11,
    equipSlot = 11,
  },
}
ChestAdvisor.getVerdicts = function() return mockVerdicts end

W.Open("touchstone")
W.SelectNav("upgrades")
local sf = _G.StatForge
local upHost = W.hosts and W.hosts.touchstone
-- Find UpgradesTab host and rowPool via SF.UpgradesTabState + children
check(type(sf.UpgradesTabState) == "function", "6: StatForge.UpgradesTabState exists")

-- Locate upgrades host (it has proofInspectorBtn, bestSetBtn, toggle)
local upgradesHost = nil
for _, f in ipairs(C.allFrames) do
  if type(f) == "table" and type(f.proofInspectorBtn) == "table" and type(f.toggle) == "table" then
    upgradesHost = f
    break
  end
end
check(upgradesHost ~= nil, "6: UpgradesTab host carries proofInspectorBtn")
if upgradesHost then
  check(upgradesHost.proofInspectorBtn:IsShown(), "6: header Proof Inspector button is shown")
  if type(upgradesHost.bestSetBtn) == "table" then
    check(not C.Overlaps(upgradesHost.proofInspectorBtn, upgradesHost.bestSetBtn),
      "6: Proof Inspector header button does not overlap Best set button")
  end
  check(not C.Overlaps(upgradesHost.proofInspectorBtn, upgradesHost.toggle),
    "6: Proof Inspector header button does not overlap filter toggle")
  if type(upgradesHost.count) == "table" then
    check(not C.Overlaps(upgradesHost.count, upgradesHost.proofInspectorBtn),
      "6: header count text does not overlap Proof Inspector button")
  end

  panelShowCalls = {}
  C.FireScript(upgradesHost.proofInspectorBtn, "OnClick")
  check(#panelShowCalls == 1 and panelShowCalls[1] == sentinelProof,
    "6: header Proof Inspector button calls Panel.Show(PI.LastProof())")

  -- Collect drawn row cards inside rowParent
  local drawnRows = {}
  if type(upgradesHost.rowParent) == "table" and type(upgradesHost.rowParent.GetChildren) == "function" then
    for _, kid in ipairs(upgradesHost.rowParent:GetChildren()) do
      if type(kid) == "table" and kid:IsShown() and type(kid.whyBtn) == "table" then
        drawnRows[#drawnRows + 1] = kid
      end
    end
  end
  check(#drawnRows == 3, "6: all 3 Upgrades rows drawn with whyBtn (got " .. tostring(#drawnRows) .. ")")
  for idx, row in ipairs(drawnRows) do
    check(row.whyBtn:IsShown(), "6: Upgrades row " .. idx .. " whyBtn is shown")
    check(not C.Overlaps(row.whyBtn, row.change),
      "6: Upgrades row " .. idx .. " whyBtn does not overlap slot label")
    if type(row.equip) == "table" and row.equip:IsShown() then
      check(not C.Overlaps(row.whyBtn, row.equip),
        "6: Upgrades row " .. idx .. " whyBtn does not overlap Equip button")
    end
    if type(row.equipNote) == "table" and row.equipNote:IsShown() then
      check(not C.Overlaps(row.whyBtn, row.equipNote),
        "6: Upgrades row " .. idx .. " whyBtn does not overlap equipNote")
    end
  end

  if drawnRows[1] then
    inspectLinkCalls = {}
    C.FireScript(drawnRows[1].whyBtn, "OnClick")
    check(#inspectLinkCalls == 1
      and inspectLinkCalls[1].link == drawnRows[1].__link
      and inspectLinkCalls[1].opts.source == "upgrades"
      and type(inspectLinkCalls[1].opts.slotOverride) == "number",
      "6: clicking Upgrades row Why? calls PI.InspectLink with source='upgrades' & slotOverride")

    -- Shift-click still links in chat
    insertedLinks = {}
    shiftDown = true
    C.FireScript(drawnRows[1], "OnClick")
    shiftDown = false
    check(#insertedLinks == 1 and insertedLinks[1] == drawnRows[1].__link,
      "6: Shift-click on Upgrades row still inserts link into chat")
  end
end

-- ── 7. LogTab.lua: row Why? with historicalVerdict & rawSlot, Shift-click
local logLink = "|cff0070dd|Hitem:55555::::::::60:1::::::|h[Logged Finger]|h|r"
ChestAdvisor.getLog = function()
  return {
    {
      at = 1794333381,
      link = logLink,
      slot = 12,
      slotName = "finger",
      verdict = "NOT_UPGRADE",
      reason = "fewer primary stats",
    },
  }
end

W.SelectNav("log")
local logHost = nil
for _, f in ipairs(C.allFrames) do
  if type(f) == "table" and type(f.clear) == "table" and type(f.rowParent) == "table" then
    logHost = f
    break
  end
end
check(logHost ~= nil, "7: LogTab host built")
if logHost then
  local logRows = {}
  for _, kid in ipairs(logHost.rowParent:GetChildren()) do
    if type(kid) == "table" and kid:IsShown() and type(kid.whyBtn) == "table" then
      logRows[#logRows + 1] = kid
    end
  end
  check(#logRows == 1, "7: LogTab rendered 1 row with whyBtn")
  if logRows[1] then
    local lrow = logRows[1]
    check(lrow.whyBtn:IsShown(), "7: Log row whyBtn is shown")
    check(not C.Overlaps(lrow.whyBtn, lrow.stamp),
      "7: Log row whyBtn does not overlap stamp")
    check(not C.Overlaps(lrow.whyBtn, lrow.change),
      "7: Log row whyBtn does not overlap change/slot label")

    inspectLinkCalls = {}
    C.FireScript(lrow.whyBtn, "OnClick")
    check(#inspectLinkCalls == 1 and inspectLinkCalls[1].link == logLink,
      "7: clicking Log row Why? calls PI.InspectLink with logged link")
    if inspectLinkCalls[1] then
      check(inspectLinkCalls[1].opts.source == "log",
        "7: Log row Why? passes source='log'")
      check(inspectLinkCalls[1].opts.slotOverride == 12,
        "7: Log row Why? passes slotOverride=rawSlot (12)")
      check(type(inspectLinkCalls[1].opts.historicalVerdict) == "string"
        and inspectLinkCalls[1].opts.historicalVerdict ~= "",
        "7: Log row Why? passes non-empty historicalVerdict (got "
          .. tostring(inspectLinkCalls[1].opts.historicalVerdict) .. ")")
    end

    -- Shift-click still links in chat
    insertedLinks = {}
    shiftDown = true
    C.FireScript(lrow, "OnClick")
    shiftDown = false
    check(#insertedLinks == 1 and insertedLinks[1] == logLink,
      "7: Shift-click on Log row still inserts link into chat")
  end
end

print(("proof_inspector_entries_spec: %d check(s), %d failed"):format(checks, failed))
if failed > 0 then os.exit(1) end
print("proof_inspector_entries_spec: ok")
