-- tests/planner_home_band_spec.lua — Upgrade Planner Phase 2 Home-Tab Top-3 Band
-- (`MightiePack/Window/HearthTab.lua` + `MightiePack/Modules/Planner/Core.lua`).
--
-- Run from repo root:  lua5.1 tests/planner_home_band_spec.lua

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
GetAddOnMetadata = function(name, what)
  if name ~= "MightiePack" then return nil end
  if what == "Version" then return "0.4.42-dev" end
  if what == "Interface" then return "16001" end
  return nil
end
tinsert, tremove, tsort = table.insert, table.remove, table.sort
format = string.format
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end

IsInInstance = function()
  error("Contract 3 violation: IsInInstance() must never be called")
end

MightiePackDB = { modules = { Touchstone = true, Forager = true }, seen = { firstRun = true }, bugCount = 0 }
StatForgeDB = { ui = { scale = 1 }, firstUse = false }
ChestAdvisorDB = { role = {}, gearFor = "prot" }
RAID_CLASS_COLORS = { PALADIN = { r = 0.96, g = 0.55, b = 0.73 } }

local mockTime = 1700000000
time = function() return mockTime end

GetBuildInfo = function()
  return "1.15.8", "63201", "Dec 2026", 16001
end

local mockInCombat = false
InCombatLockdown = function() return mockInCombat end
UnitAffectingCombat = function() return mockInCombat end

local SECRET_SENTINEL = {}
issecretvalue = function(v) return v == SECRET_SENTINEL end

UnitName = function() return "Bulwark" end
UnitLevel = function() return 60 end
UnitClass = function() return "Paladin", "PALADIN" end
GetGuildInfo = function() return "Hearthbound" end
GetRealZoneText = function() return "Eastern Plaguelands" end
GetMoney = function() return 250000 end
UnitXP = function() return 0 end
UnitXPMax = function() return 0 end
GetXPExhaustion = function() return 0 end
GetProfessions = function() return 1, 2 end
GetProfessionInfo = function(slot)
  if slot == 1 then return "Blacksmithing", "Interface\\Icons\\Trade_BlackSmithing", 300, 300 end
  if slot == 2 then return "Mining", "Interface\\Icons\\Trade_Mining", 300, 300 end
end
C_Container = {
  GetContainerNumSlots = function(b) return (b == 0) and 16 or 0 end,
  GetContainerNumFreeSlots = function(b) return (b == 0) and 6 or 0 end,
}

local ITEMS = {
  [10]  = { name = "Worn Chest",       loc = "INVTYPE_CHEST",     ilvl = 50, qual = 3, sub = "Plate" },
  [15]  = { name = "Worn Cloak",       loc = "INVTYPE_CLOAK",     ilvl = 44, qual = 2, sub = "Cloth" },
  [16]  = { name = "Worn Sword",       loc = "INVTYPE_WEAPONMAINHAND", ilvl = 50, qual = 3, sub = "One-Handed Swords" },
  [101] = { name = "Valor Breastplate", loc = "INVTYPE_CHEST",    ilvl = 58, qual = 3, sub = "Plate" },
  [104] = { name = "Refused Set Helm",  loc = "INVTYPE_HEAD",     ilvl = 60, qual = 4, sub = "Plate" },
  [105] = { name = "Refused Proc Trinket", loc = "INVTYPE_TRINKET", ilvl = 60, qual = 4, sub = "Miscellaneous" },
  [201] = { name = "Quest Bulwark Blade", loc = "INVTYPE_WEAPONMAINHAND", ilvl = 61, qual = 3, sub = "One-Handed Swords" },
  [301] = { name = "AH Sentinel Cloak", loc = "INVTYPE_CLOAK",    ilvl = 60, qual = 3, sub = "Cloth" },
}

local function makeLink(id)
  local it = ITEMS[id]
  if not it then return nil end
  return string.format("|cff0070dd|Hitem:%d::::::::60:::::|h[%s]|h|r", id, it.name)
end

C_Item = {
  GetItemInfoInstant = function(idOrLink)
    local id = type(idOrLink) == "number" and idOrLink
      or (type(idOrLink) == "string" and tonumber(idOrLink:match("item:(%d+)")))
    local it = id and ITEMS[id]
    if not it then return nil end
    return id, "Armor", it.sub, it.loc, 134939
  end,
  GetItemInfo = function(idOrLink)
    local id = type(idOrLink) == "number" and idOrLink
      or (type(idOrLink) == "string" and tonumber(idOrLink:match("item:(%d+)")))
    local it = id and ITEMS[id]
    if not it then return nil end
    return it.name, makeLink(id), it.qual, it.ilvl, 60, "Armor", it.sub, 1, it.loc, 134939
  end,
  GetDetailedItemLevelInfo = function(idOrLink)
    local id = type(idOrLink) == "number" and idOrLink
      or (type(idOrLink) == "string" and tonumber(idOrLink:match("item:(%d+)")))
    local it = id and ITEMS[id]
    return it and it.ilvl or nil
  end,
  GetItemCount = function() return 0 end,
  IsItemDataCachedByID = function(id) return ITEMS[id] ~= nil end,
  RequestLoadItemDataByID = function() end,
}
GetItemInfoInstant = C_Item.GetItemInfoInstant
GetItemInfo = C_Item.GetItemInfo
GetDetailedItemLevelInfo = C_Item.GetDetailedItemLevelInfo
GetItemCount = C_Item.GetItemCount

local pkg = {}
local toc = assert(io.open(root .. "/MightiePack/MightiePack.toc", "r"))
local tocText = toc:read("*a")
toc:close()
for line in tocText:gmatch("[^\r\n]+") do
  local t = line:gsub("^%s+", ""):gsub("%s+$", "")
  if t ~= "" and not t:match("^##") and t:match("%.lua$") then -- harness: skip non-.lua TOC entries (client loads .xml)
    local chunk, err = loadfile(root .. "/MightiePack/" .. t)
    check(chunk ~= nil, "loadfile " .. t .. ": " .. tostring(err))
    if chunk then
      local ok, e = pcall(chunk, "MightiePack", pkg)
      check(ok, "load " .. t .. ": " .. tostring(e))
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

local W = pkg.Window
local T = pkg.Theme
local PL = pkg.Planner
local AU = pkg.AuctionUpgrades
local FG = pkg.Forager

check(type(W) == "table" and type(W.HearthTab) == "table", "setup: Window.HearthTab loaded")
check(type(PL) == "table", "setup: pkg.Planner loaded")

-- Mock Touchstone & GearRadar & QuestLog & AH
local mockSpec = {
  class = "PALADIN",
  name = "Protection",
  weightsKey = "prot",
  role = "melee",
  clientRole = "TANK",
  context = "raid",
  level = 60,
}
local mockWorn = {
  [5] = makeLink(10),
  [15] = makeLink(15),
  [16] = makeLink(16),
}
local mockVerdicts = {}
local mockJudgements = {}

ChestAdvisor._judgeEpoch = 20
ChestAdvisor.gearForKey = function() return "prot" end
ChestAdvisor.buildSpec = function() return mockSpec end
ChestAdvisor._readWornLinks = function() return mockWorn end
ChestAdvisor.readOffHandSpec = function() return nil end
ChestAdvisor.getVerdicts = function() return mockVerdicts end
ChestAdvisor._judgeQuestReward = function(link, _, id)
  local j = mockJudgements[id] or mockJudgements[link]
  if j then return j.verdict, j.reason or "", j.qrow end
  return "NOT_UPGRADE", "-1.0%", nil
end
Verdict.playerDefenseSkill = function() return 412 end

local mockRadarReport = {
  level = 60,
  classToken = "PALADIN",
  bestArmor = "Plate",
  totalSlots = 16,
  emptyCount = 1,
  wrongArmorCount = 0,
  outleveledCount = 0,
  unenchantedCount = 0,
  avgIlvl = 52.0,
  slots = {
    { slotId = 1, slotLabel = "Head", flags = { "empty" }, score = 95, orderIdx = 1, detail = "Empty head slot" },
    { slotId = 5, slotLabel = "Chest", flags = {}, score = 0, orderIdx = 5 },
    { slotId = 15, slotLabel = "Back", flags = {}, score = 0, orderIdx = 15 },
    { slotId = 16, slotLabel = "Main Hand", flags = {}, score = 0, orderIdx = 16 },
  },
}
pkg.GearRadar.Scan = function() return mockRadarReport end
pkg.Models.StatFocus.ReadLive = function()
  return { model = "tank", context = "raid", seek = { { label = "Defense" } } }
end

local questEntries = {}
local questChoices = {}
local questComplete = {}
C_QuestLog = {
  GetNumQuestLogEntries = function() return #questEntries end,
  GetInfo = function(idx) return questEntries[idx] end,
  IsComplete = function(qid) return questComplete[qid] == true end,
}
GetNumQuestLogChoices = function(qid) return questChoices[qid] and #questChoices[qid] or 0 end
GetQuestLogChoiceInfo = function(idx, qid)
  local row = questChoices[qid] and questChoices[qid][idx]
  if not row then return nil end
  return row.name, nil, 1, row.qual or 3, true, row.itemID
end
GetNumQuestLogRewards = function() return 0 end
GetQuestLogRewardInfo = function() return nil end

-- Spy GameTooltip to capture lines and SetHyperlink calls
local gtSpy = {
  owner = nil,
  text = nil,
  links = {},
  lines = {},
  shown = false,
}
local function resetGTSpy()
  gtSpy.owner = nil
  gtSpy.text = nil
  gtSpy.links = {}
  gtSpy.lines = {}
  gtSpy.shown = false
end
GameTooltip.SetOwner = function(_, owner) gtSpy.owner = owner end
GameTooltip.ClearLines = function()
  gtSpy.text = nil
  gtSpy.links = {}
  gtSpy.lines = {}
end
GameTooltip.SetText = function(_, txt) gtSpy.text = txt end
GameTooltip.SetHyperlink = function(_, lnk) gtSpy.links[#gtSpy.links + 1] = lnk end
GameTooltip.AddLine = function(_, txt, r, g, b)
  gtSpy.lines[#gtSpy.lines + 1] = { text = tostring(txt or ""), r = r, g = g, b = b }
end
GameTooltip.Show = function() gtSpy.shown = true end
GameTooltip.Hide = function() gtSpy.shown = false end

-- ═══════════════════════════════════════════════════════════════════════════════
-- 1. GEOMETRY & NON-OVERLAP
-- ═══════════════════════════════════════════════════════════════════════════════
do
  mockVerdicts = {
    [makeLink(101)] = {
      verdict = "UPGRADE",
      itemID = 101,
      equipLoc = "INVTYPE_CHEST",
      reason = "+6.4% Mitigation (+18 Defense)",
      qrow = { arbitration = { marginPercent = 6.4, model = "Tank" }, statDelta = { Defense = 18 } },
    },
    [makeLink(104)] = {
      verdict = "UNKNOWN",
      itemID = 104,
      equipLoc = "INVTYPE_HEAD",
      reason = "Set bonus tier (2/5) cannot be priced",
    },
    [makeLink(105)] = {
      verdict = "BLOCKED",
      itemID = 105,
      equipLoc = "INVTYPE_TRINKET",
      reason = "Unmodeled proc effect",
    },
  }
  questEntries = {
    { questID = 7001, title = "In Defense of the Light", isHeader = false },
    { questID = 7002, title = "Other Quest", isHeader = false },
  }
  questComplete = { [7001] = true, [7002] = false }
  questChoices = {
    [7001] = { { name = "Quest Bulwark Blade", itemID = 201 } },
    [7002] = { { name = "Refused Set Helm", itemID = 104 } },
  }
  mockJudgements = {
    [201] = { verdict = "UPGRADE", reason = "+4.2% Mitigation", qrow = { arbitration = { marginPercent = 4.2, model = "Tank" } } },
  }
  AU._setLastSnapshotForTest({
    scannedAt = mockTime - 240,
    judgeEpoch = 20,
    specKey = "prot",
    level = 60,
    upgrades = {
      {
        itemID = 301,
        link = makeLink(301),
        name = "AH Sentinel Cloak",
        equipLoc = "INVTYPE_CLOAK",
        verdict = "UPGRADE",
        reason = "+3.1% Mitigation",
        buyout = 180000,
        qrow = { arbitration = { marginPercent = 3.1, model = "Tank" } },
      },
    },
  })

  W.Open("touchstone")
  W.SelectNav("home")

  local TAB = W.HearthTab
  check(type(TAB.plannerPanel) == "table" and TAB.plannerPanel:IsShown() == true,
    "1. TAB.plannerPanel exists and is shown on Home")
  check(type(TAB.plannerHeader) == "table", "1. TAB.plannerHeader exported")
  check(type(TAB.plannerCalBtn) == "table", "1. TAB.plannerCalBtn exported")
  check(type(TAB.plannerProbeBtn) == "table", "1. TAB.plannerProbeBtn exported")
  check(type(TAB.plannerRows) == "table" and #TAB.plannerRows == 3, "1. TAB.plannerRows has 3 row entries")
  check(type(TAB.plannerEmpty) == "table", "1. TAB.plannerEmpty exported")
  check(type(TAB.plannerRefusedBtn) == "table" and type(TAB.plannerRefusedFS) == "table",
    "1. TAB.plannerRefusedBtn & plannerRefusedFS exported")

  local panelR = C.Rect(TAB.plannerPanel)
  local hostR = C.Rect(TAB.panel)
  local portraitR = C.Rect(TAB.portraitBox)

  check(panelR.width == 728, ("1. plannerPanel width is 728 (got %s)"):format(tostring(panelR.width)))
  check(panelR.height == 104, ("1. plannerPanel height is 104 (got %s)"):format(tostring(panelR.height)))
  check((panelR.top - hostR.top) <= -500,
    ("1. plannerPanel top sits below BODY_H=444 (offset %s)"):format(tostring(panelR.top - hostR.top)))
  check(panelR.bottom >= hostR.bottom,
    ("1. plannerPanel bottom stays inside 608px host (panel=%s, host=%s)")
      :format(tostring(panelR.bottom), tostring(hostR.bottom)))
  check(panelR.top <= portraitR.bottom,
    "1. plannerPanel sits below portraitBox")
  check(not C.Overlaps(TAB.plannerPanel, TAB.portraitBox),
    "1. plannerPanel does not overlap portraitBox")

  for key, tile in pairs(TAB.tiles) do
    check(not C.Overlaps(TAB.plannerPanel, tile.frame),
      "1. plannerPanel does not overlap tile " .. tostring(key))
  end
  for i, sug in ipairs(TAB.suggestionRows) do
    check(not C.Overlaps(TAB.plannerPanel, sug.btn),
      "1. plannerPanel does not overlap suggestionRow " .. tostring(i))
    if type(sug.btn.parent) == "table" then
      check(not C.Overlaps(TAB.plannerPanel, sug.btn.parent),
        "1. plannerPanel does not overlap sugPanel")
    end
  end

  -- Internal band non-overlap (header buttons vs rows vs refusal footer)
  for i = 1, 3 do
    local rowBtn = TAB.plannerRows[i].btn
    check(not C.Overlaps(rowBtn, TAB.plannerCalBtn),
      "1. row " .. i .. " does not overlap Cal button")
    check(not C.Overlaps(rowBtn, TAB.plannerProbeBtn),
      "1. row " .. i .. " does not overlap Probe Quests button")
    check(not C.Overlaps(rowBtn, TAB.plannerRefusedBtn),
      "1. row " .. i .. " does not overlap refusal footer")
  end
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- 2. ROW RENDERING, HEADER, BADGES & CLICK ACTIONS
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local TAB = W.HearthTab
  local hdrText = TAB.plannerHeader:GetText() or ""
  check(hdrText:find("ROAD AHEAD", 1, true) ~= nil and hdrText:find("Def 412/440", 1, true) ~= nil,
    "2. Header shows live Milestone text: " .. hdrText)

  local r1, r2, r3 = TAB.plannerRows[1], TAB.plannerRows[2], TAB.plannerRows[3]
  check(r1.btn:IsShown() == true and r2.btn:IsShown() == true and r3.btn:IsShown() == true,
    "2. All 3 Top-3 rows are visible")
  check(r1.nameFS:GetText() == "Valor Breastplate",
    "2. Row 1 renders Bag upgrade name (got " .. tostring(r1.nameFS:GetText()) .. ")")
  check((r1.gainFS:GetText() or ""):find("+6.4%", 1, true) ~= nil
      and (r1.gainFS:GetText() or ""):find("-> 440 Def", 1, true) ~= nil,
    "2. Row 1 renders gain + milestone badge: " .. tostring(r1.gainFS:GetText()))
  check((r1.effortFS:GetText() or ""):find("BAG", 1, true) ~= nil
      and (r1.effortFS:GetText() or ""):find("Now", 1, true) ~= nil,
    "2. Row 1 renders BAG · Now effort tag")

  check(r2.nameFS:GetText() == "Quest Bulwark Blade",
    "2. Row 2 renders Quest upgrade name (got " .. tostring(r2.nameFS:GetText()) .. ")")
  check((r2.effortFS:GetText() or ""):find("QUEST", 1, true) ~= nil
      and (r2.effortFS:GetText() or ""):find("Turn in", 1, true) ~= nil,
    "2. Row 2 renders QUEST · Turn in effort tag")

  check(r3.nameFS:GetText() == "AH Sentinel Cloak",
    "2. Row 3 renders AH upgrade name (got " .. tostring(r3.nameFS:GetText()) .. ")")
  check((r3.effortFS:GetText() or ""):find("AH", 1, true) ~= nil
      and (r3.effortFS:GetText() or ""):find("18g", 1, true) ~= nil,
    "2. Row 3 renders AH effort tag with buyout: " .. tostring(r3.effortFS:GetText()))
  check(TAB.plannerEmpty:IsShown() == false, "2. Empty text is hidden when rows exist")

  -- Row hover tooltip populates GameTooltip via SetHyperlink + T.R lines
  resetGTSpy()
  r1.btn:GetScript("OnEnter")(r1.btn)
  check(gtSpy.shown == true and #gtSpy.links == 1 and gtSpy.links[1] == makeLink(101),
    "2. Hovering item row calls GameTooltip:SetHyperlink with item link")
  check(#gtSpy.lines >= 1 and gtSpy.lines[1].r ~= nil,
    "2. Hovering item row adds themed lines using T.R")
  r1.btn:GetScript("OnLeave")(r1.btn)
  check(gtSpy.shown == false, "2. OnLeave hides GameTooltip")

  -- Clicking Bag row navigates to Touchstone Upgrades
  local origSelectNav = W.SelectNav
  local navCalls = {}
  W.SelectNav = function(key)
    navCalls[#navCalls + 1] = key
    return origSelectNav(key)
  end
  r1.btn:GetScript("OnClick")(r1.btn)
  W.SelectNav = origSelectNav
  check(navCalls[#navCalls] == "upgrades" and W.current == "touchstone"
      and W._packPage == nil and TAB.panel:IsShown() == false,
    "2. Clicking Bag row navigates to Touchstone Upgrades (lastNav=" .. tostring(navCalls[#navCalls]) .. ")")

  -- Return to Home and test Gap row navigation (Radar vs Forager)
  W.SelectNav("home")
  mockVerdicts = {}
  questEntries = {}
  AU.ClearLastSnapshot()
  pkg.Forager._profs = { Blacksmithing = 300, Mining = 300 }
  TAB.Refresh()

  local gapRow = TAB.plannerRows[1]
  check(gapRow.btn:IsShown() == true and gapRow.data and gapRow.data.isGap == true,
    "2. With 0 upgrades, Row 1 shows honest Gear Radar gap lead")
  check((gapRow.effortFS:GetText() or ""):find("GAP", 1, true) ~= nil,
    "2. Gap row displays GAP effort chip: " .. tostring(gapRow.effortFS:GetText()))

  resetGTSpy()
  gapRow.btn:GetScript("OnEnter")(gapRow.btn)
  check(gtSpy.shown == true and type(gtSpy.text) == "string" and #gtSpy.lines >= 1,
    "2. Hovering gap row populates GameTooltip with title and detail")
  gapRow.btn:GetScript("OnLeave")(gapRow.btn)

  gapRow.btn:GetScript("OnClick")(gapRow.btn)
  if gapRow.data.action == "forager" then
    check(W.current == "forager" and FG.SelectedMaterial() == gapRow.data.material,
      "2. Clicking craft-gap row opens Forager lookup on matching material")
  else
    check(W._packPage == "radar",
      "2. Clicking radar-gap row navigates to Gear Radar")
  end

  -- Clicking [Cal] navigates to Pack Settings
  W.SelectNav("home")
  resetGTSpy()
  TAB.plannerCalBtn:GetScript("OnEnter")(TAB.plannerCalBtn)
  check(gtSpy.shown == true and #gtSpy.lines >= 1,
    "2. Hovering [Cal] opens calibration tooltip")
  TAB.plannerCalBtn:GetScript("OnLeave")(TAB.plannerCalBtn)

  TAB.plannerCalBtn:GetScript("OnClick")(TAB.plannerCalBtn)
  check(W.current == "settings",
    "2. Clicking [Cal] navigates to Pack Settings (got " .. tostring(W.current) .. ")")

  -- [Probe Quests] visibility & click behavior
  W.SelectNav("home")
  check(TAB.plannerProbeBtn:IsShown() == true,
    "2. [Probe Quests] button is shown while status is unprobed")

  -- Set up 2 distinct quests so ProbeQuestLogAPI passes on click
  questEntries = {
    { questID = 7001, title = "Quest A", isHeader = false },
    { questID = 7002, title = "Quest B", isHeader = false },
  }
  questChoices = {
    [7001] = { { name = "Valor Breastplate", itemID = 101 } },
    [7002] = { { name = "Quest Bulwark Blade", itemID = 201 } },
  }
  resetGTSpy()
  TAB.plannerProbeBtn:GetScript("OnEnter")(TAB.plannerProbeBtn)
  check(gtSpy.shown == true and #gtSpy.lines >= 1,
    "2. Hovering [Probe Quests] opens probe explanation tooltip")
  TAB.plannerProbeBtn:GetScript("OnLeave")(TAB.plannerProbeBtn)

  TAB.plannerProbeBtn:GetScript("OnClick")(TAB.plannerProbeBtn)
  check(PL.GetQuestProbeStatus().status == "passed",
    "2. Clicking [Probe Quests] runs PL.ProbeQuestLogAPI() and updates status to passed")
  check(TAB.plannerProbeBtn:IsShown() == false,
    "2. [Probe Quests] hides automatically once quest probe passes")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- 3. REFUSAL FOOTER DISCLOSURE (Contract 1)
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local TAB = W.HearthTab
  mockVerdicts = {
    [makeLink(104)] = {
      verdict = "UNKNOWN",
      itemID = 104,
      equipLoc = "INVTYPE_HEAD",
      reason = "Set bonus tier (2/5) cannot be priced",
    },
    [makeLink(105)] = {
      verdict = "BLOCKED",
      itemID = 105,
      equipLoc = "INVTYPE_TRINKET",
      reason = "Unmodeled proc effect",
    },
  }
  questEntries = {}
  AU.ClearLastSnapshot()
  TAB.Refresh()

  for i = 1, 3 do
    local d = TAB.plannerRows[i].data
    check(not d or (d.itemID ~= 104 and d.itemID ~= 105),
      "3. Refused items do NOT appear in plannerRows[" .. i .. "]")
  end
  check(TAB.plannerRefusedBtn:IsShown() == true,
    "3. plannerRefusedBtn is visible when refused items exist")
  local refTxt = TAB.plannerRefusedFS:GetText() or ""
  check(refTxt:find("2 skipped by judge", 1, true) ~= nil,
    "3. Refusal footer displays exact count: " .. refTxt)

  resetGTSpy()
  TAB.plannerRefusedBtn:GetScript("OnEnter")(TAB.plannerRefusedBtn)
  local saw104, saw105 = false, false
  for _, ln in ipairs(gtSpy.lines) do
    if ln.text:find("Refused Set Helm", 1, true) and ln.text:find("Set bonus tier", 1, true) then
      saw104 = true
    end
    if ln.text:find("Refused Proc Trinket", 1, true) and ln.text:find("Unmodeled proc", 1, true) then
      saw105 = true
    end
  end
  check(gtSpy.shown == true and saw104 and saw105,
    "3. Hovering refusal footer lists refused items and reasons in GameTooltip")
  TAB.plannerRefusedBtn:GetScript("OnLeave")(TAB.plannerRefusedBtn)
  -- Clicking refusal footer is a calm no-op (no tab jump)
  local prevPage = W._packPage
  TAB.plannerRefusedBtn:GetScript("OnClick")(TAB.plannerRefusedBtn)
  check(W._packPage == prevPage, "3. Clicking refusal footer is a calm no-op")

  -- More than 8 refused items caps tooltip at 8 + "+N more" and tests snapshotOverride.plan + calDetail + questProbe states
  local manyRefused = {}
  for idx = 1, 10 do
    manyRefused[idx] = {
      name = "Refused Item " .. idx,
      route = "ah",
      reason = "Reason " .. idx,
    }
  end
  TAB.Refresh({
    name = "Bulwark",
    level = 60,
    className = "Paladin",
    classToken = "PALADIN",
    bags = { free = 6, total = 16 },
    xp = { cur = 0, max = 0, rested = 0, turnInXP = 0, upgrades = {} },
    profs = {},
    suggestions = {},
    plan = {
      rows = {},
      upgrades = {},
      gaps = {},
      refused = manyRefused,
      milestone = {
        text = "Custom Milestone",
        calNeeded = true,
        calLabel = "Cal",
        calDetail = "Custom calibration guidance",
      },
      questProbe = { status = "inconclusive", summary = "Need 2 quests" },
    },
  })
  check(TAB.plannerProbeBtn:IsShown() == true,
    "3. [Probe Quests] remains shown when questProbe.status == 'inconclusive'")
  check((TAB.plannerHeader:GetText() or ""):find("Custom Milestone", 1, true) ~= nil,
    "3. snapshotOverride.plan paints milestone header")

  resetGTSpy()
  TAB.plannerCalBtn:GetScript("OnEnter")(TAB.plannerCalBtn)
  local sawCustomCal = false
  for _, ln in ipairs(gtSpy.lines) do
    if ln.text:find("Custom calibration guidance", 1, true) then sawCustomCal = true end
  end
  check(sawCustomCal, "3. [Cal] tooltip displays milestone.calDetail when provided")
  TAB.plannerCalBtn:GetScript("OnLeave")(TAB.plannerCalBtn)

  resetGTSpy()
  TAB.plannerRefusedBtn:GetScript("OnEnter")(TAB.plannerRefusedBtn)
  local sawMore = false
  for _, ln in ipairs(gtSpy.lines) do
    if ln.text == "+2 more" then sawMore = true end
  end
  check(sawMore and #gtSpy.lines == 9,
    ("3. >8 refused items truncates tooltip to 8 lines + '+2 more' (got %d lines)"):format(#gtSpy.lines))
  TAB.plannerRefusedBtn:GetScript("OnLeave")(TAB.plannerRefusedBtn)

  TAB.Refresh({
    name = "Bulwark",
    level = 60,
    className = "Paladin",
    classToken = "PALADIN",
    bags = { free = 6, total = 16 },
    xp = { cur = 0, max = 0, rested = 0, turnInXP = 0, upgrades = {} },
    profs = {},
    suggestions = {},
    plan = {
      rows = {},
      upgrades = {},
      gaps = {},
      refused = {},
      milestone = { text = "Ready", calNeeded = false, calLabel = "Cal \226\156\147" },
      questProbe = { status = "failed", summary = "16001 ignores qid" },
    },
  })
  check(TAB.plannerProbeBtn:IsShown() == false,
    "3. [Probe Quests] hides when questProbe.status == 'failed'")
  check((TAB.plannerCalBtn:GetText() or ""):find("Cal", 1, true) ~= nil,
    "3. [Cal] button updates label from milestone.calLabel")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- 4. EMPTY STATE & PLANNER-NIL SAFETY
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local TAB = W.HearthTab
  mockVerdicts = {}
  questEntries = {}
  AU.ClearLastSnapshot()
  local savedRadar = mockRadarReport
  mockRadarReport = {
    level = 60, classToken = "PALADIN", bestArmor = "Plate",
    totalSlots = 16, emptyCount = 0, wrongArmorCount = 0, outleveledCount = 0,
    slots = {},
  }
  TAB.Refresh()
  check(TAB.plannerEmpty:IsShown() == true,
    "4. Empty state shows plannerEmpty when 0 upgrades and 0 gaps")
  for i = 1, 3 do
    check(TAB.plannerRows[i].btn:IsShown() == false,
      "4. Empty state hides plannerRows[" .. i .. "]")
  end
  check(TAB.plannerRefusedBtn:IsShown() == false,
    "4. Empty state hides refusal footer when 0 refused items")

  -- Safe when pkg.Planner is nil
  local savedPlanner = pkg.Planner
  pkg.Planner = nil
  local okNil = pcall(TAB.Refresh)
  check(okNil == true and TAB.plannerEmpty:IsShown() == true and TAB.plannerProbeBtn:IsShown() == false,
    "4. TAB.Refresh handles nil pkg.Planner gracefully without error")
  pkg.Planner = savedPlanner
  mockRadarReport = savedRadar
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- 5. COMBAT SAFETY
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local TAB = W.HearthTab
  mockVerdicts = {
    [makeLink(101)] = {
      verdict = "UPGRADE",
      itemID = 101,
      equipLoc = "INVTYPE_CHEST",
      reason = "+6.4% Mitigation",
      qrow = { arbitration = { marginPercent = 6.4, model = "Tank" } },
    },
  }
  PL._dirty = true
  TAB.Refresh()
  check(TAB.plannerRows[1].btn:IsShown() == true
      and TAB.plannerRows[1].nameFS:GetText() == "Valor Breastplate",
    "5. Pre-warmed plan renders Valor Breastplate before combat")

  local savedJudge = ChestAdvisor._judgeQuestReward
  local savedBuildSpec = ChestAdvisor.buildSpec
  local savedGetNumEntries = C_QuestLog.GetNumQuestLogEntries
  local savedRadarScan = pkg.GearRadar.Scan
  ChestAdvisor._judgeQuestReward = function() error("_judgeQuestReward called in combat") end
  ChestAdvisor.buildSpec = function() error("buildSpec called in combat") end
  C_QuestLog.GetNumQuestLogEntries = function() error("C_QuestLog called in combat") end
  pkg.GearRadar.Scan = function() error("GearRadar.Scan called in combat") end

  mockInCombat = true
  local okCombat = pcall(TAB.Refresh)
  check(okCombat == true, "5. In combat, TAB.Refresh() succeeds without calling live APIs")
  check(TAB.plannerRows[1].btn:IsShown() == true
      and TAB.plannerRows[1].nameFS:GetText() == "Valor Breastplate",
    "5. In combat, TAB.Refresh() keeps rendering cached plan")

  mockInCombat = false
  ChestAdvisor._judgeQuestReward = savedJudge
  ChestAdvisor.buildSpec = savedBuildSpec
  C_QuestLog.GetNumQuestLogEntries = savedGetNumEntries
  pkg.GearRadar.Scan = savedRadarScan
end

print(("planner_home_band_spec: %d check(s), %d failed"):format(checks, failed))
if failed == 0 then
  print("planner_home_band_spec: ok")
else
  os.exit(1)
end
