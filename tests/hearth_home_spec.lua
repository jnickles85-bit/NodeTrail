-- hearth_home_spec.lua — Phase 5 PR #2: Adventurer's Hearth Home Dashboard
-- (`MightiePack/Modules/Hearth/Core.lua` + `MightiePack/Window/HearthTab.lua`).
--
-- Pins:
--   A. Pure helpers (`H.FormatMoney`, `H.FormatMoneyIcons`, `H.ReadBagSpace`,
--      `H.ReadProfessions`, `H.BuildSuggestions` priority ordering & fallback).
--   B. Live `H.Snapshot()` out-of-combat reader, combat-lockdown cache, and
--      `issecretvalue` screening.
--   C. Window integration, `/mp home`, `/mp status` probe, valid Theme.font
--      tokens, real non-zero geometry inside panel bounds, `hearth-scene.tga`
--      backdrop, filigree corners, and interactive tile/suggestion navigation.
--
-- Run from the repo root:  lua5.1 tests/hearth_home_spec.lua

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
GetAddOnMetadata = function(name, what)
  if name ~= "MightiePack" then return nil end
  if what == "Version" then return "0.4.0-beta" end
  if what == "Interface" then return "16001" end
  return nil
end
tinsert, tremove, tsort = table.insert, table.remove, table.sort
format = string.format
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end

local printed = {}
DEFAULT_CHAT_FRAME = {
  AddMessage = function(_, m) printed[#printed + 1] = tostring(m) end,
  GetName = function() return "ChatFrame1" end,
}

RAID_CLASS_COLORS = {
  PALADIN = { r = 0.96, g = 0.55, b = 0.73 },
}

MightiePackDB = { modules = { Touchstone = true, Forager = true }, seen = { firstRun = true }, bugCount = 0 }
StatForgeDB = { ui = { scale = 1 }, firstUse = false }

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

local H = pkg.Hearth
local W = pkg.Window
local T = pkg.Theme
local GR = pkg.GearRadar
local FG = pkg.Forager
local XO = pkg.XpOverlay

check(type(H) == "table", "setup: pkg.Hearth loaded")
check(type(W) == "table" and type(W.HearthTab) == "table", "setup: Window.HearthTab loaded")

-- ═══════════════════════════════════════════════════════════════════════════════
-- A. PURE HELPERS & CO-PILOT SUGGESTION PRIORITY
-- ═══════════════════════════════════════════════════════════════════════════════
do
  check(H.FormatMoney(487215) == "48g 72s 15c", "A1. FormatMoney formats g/s/c cleanly")
  check(H.FormatMoney(1205) == "12s 5c", "A2. FormatMoney omits zero gold")
  check(H.FormatMoney(0) == "0c", "A3. FormatMoney formats zero copper")
  check(H.FormatMoneyIcons(487215):find("UI-GoldIcon", 1, true) ~= nil,
    "A4. FormatMoneyIcons includes native WoW gold coin icon")

  -- Bag space reader
  C_Container = {
    GetContainerNumSlots = function(b) return (b == 0) and 16 or (b == 1 and 12 or 0) end,
    GetContainerNumFreeSlots = function(b) return (b == 0) and 2 or (b == 1 and 1 or 0) end,
  }
  local free, total = H.ReadBagSpace()
  check(free == 3 and total == 28,
    ("A5. ReadBagSpace sums bags 0..4 cleanly (got %d/%d)"):format(free, total))

  -- Profession reader (explicit nil holes in secondary slots)
  GetProfessions = function() return 1, 2, nil, 4, nil, 6 end
  GetProfessionInfo = function(slot)
    if slot == 1 then return "Blacksmithing", "Interface\\Icons\\Trade_BlackSmithing", 225, 300 end
    if slot == 2 then return "Mining", "Interface\\Icons\\Trade_Mining", 230, 300 end
    if slot == 4 then return "Fishing", "Interface\\Icons\\Trade_Fishing", 165, 225 end
    if slot == 6 then return "First Aid", "Interface\\Icons\\Spell_Holy_SealOfSacrifice", 210, 300 end
  end
  local profs = H.ReadProfessions()
  check(#profs == 4 and profs[1].name == "Blacksmithing" and profs[1].rank == 225
      and profs[3].name == "Fishing" and profs[4].name == "First Aid",
    "A6. ReadProfessions reads 4 slots across nil holes cleanly")

  -- A13 (audit T-R1): the modern seven-slot shape. GetProfessions names two
  -- primaries then five secondaries; a sixth secondary (slot 7) used to be
  -- read by nobody in the pack. Tailoring sits exactly there.
  GetProfessions = function() return 1, 2, 3, nil, nil, nil, 7 end
  GetProfessionInfo = function(slot)
    if slot == 1 then return "Blacksmithing", "Interface\\Icons\\Trade_BlackSmithing", 225, 300 end
    if slot == 2 then return "Mining", "Interface\\Icons\\Trade_Mining", 230, 300 end
    if slot == 3 then return "Engineering", "Interface\\Icons\\Trade_Engineering", 140, 300 end
    if slot == 7 then return "Tailoring", "Interface\\Icons\\Trade_Tailoring", 90, 300 end
  end
  local seven = H.ReadProfessions()
  check(#seven == 4, ("A13. all seven slots are read (got %d)"):format(#seven))
  check(seven[4] and seven[4].name == "Tailoring",
    "A13. the seventh slot (Tailoring) is not dropped")

  -- A14: only professions the character actually has. The client can name a
  -- secondary slot it has never trained; a row at 0 / 300 is a profession
  -- the player does not have, and the home page must not show it.
  GetProfessions = function() return 1, 2, 3, 4 end
  GetProfessionInfo = function(slot)
    if slot == 1 then return "Blacksmithing", "Interface\\Icons\\Trade_BlackSmithing", 225, 300 end
    if slot == 2 then return "Mining", "Interface\\Icons\\Trade_Mining", 230, 300 end
    if slot == 3 then return "Engineering", "Interface\\Icons\\Trade_Engineering", 0, 300 end
    if slot == 4 then return "Fishing", "Interface\\Icons\\Trade_Fishing", 0, 300 end
  end
  local actual = H.ReadProfessions()
  check(#actual == 2,
    ("A14. only trained professions are listed (got %d)"):format(#actual))
  check(actual[1] and actual[1].name == "Blacksmithing" and actual[2]
    and actual[2].name == "Mining", "A14. the two the character has are kept")

  -- A15: a profession the client names but does not rank is a profession the
  -- character HAS. Unknown is not zero: the row stays, with no rank printed,
  -- rather than being swallowed as untrained (Forager reads the same case the
  -- same way, so the two readers must not disagree about who exists).
  GetProfessions = function() return 1 end
  GetProfessionInfo = function() return "Enchanting", nil, nil, 75 end
  local unranked = H.ReadProfessions()
  check(#unranked == 1 and unranked[1].name == "Enchanting",
    ("A15. a nil rank is not read as untrained (got %d row(s))"):format(#unranked))
  check(unranked[1] and unranked[1].rank == nil,
    "A15. an unknown rank stays unknown instead of becoming 0")

  -- A16: Forager's fallback map answers 0 for a profession whose rank it could
  -- not read. Those entries already passed Forager's own filter, so a 0 here
  -- means "present, unranked" and Hearth must keep it.
  FG._profs = { Enchanting = 0, Mining = 230 }
  GetProfessions = nil
  local fallback = H.ReadProfessions()
  check(#fallback == 2, ("A16. the fallback keeps the unranked entry (got %d)"):format(#fallback))
  check(fallback[1] and fallback[1].name == "Enchanting" and fallback[1].rank == nil,
    "A16. a fallback 0 reads as unknown, not as untrained")
  GetProfessions = function() return 1, 2 end
  -- Restore the two-profession shape the later panel checks render from.
  GetProfessionInfo = function(slot)
    if slot == 1 then return "Blacksmithing", "Interface\\Icons\\Trade_BlackSmithing", 225, 300 end
    if slot == 2 then return "Mining", "Interface\\Icons\\Trade_Mining", 230, 300 end
  end

  -- Suggestions priority: Quest upgrade > Forager craft bridge > Urgent radar > Low bags
  FG._profs = { Blacksmithing = 225, Mining = 230 }
  local audit = GR.Audit({
    level = 42,
    classToken = "PALADIN",
    slots = {
      [5]  = { name = "Plate Chest", ilvl = 42, quality = 3, subType = "Plate", enchantId = 100 },
      [10] = { name = "Gemmed Gloves", ilvl = 36, quality = 2, subType = "Cloth", enchantId = 100 },
      [16] = { name = "Big Hammer", ilvl = 42, quality = 3, subType = "Two-Handed Maces", equipLoc = "INVTYPE_2HWEAPON", enchantId = 250 },
    },
  })
  local sugs = H.BuildSuggestions({
    xp = {
      upgrades = {
        { questTitle = "Khan Hratha", itemName = "Warden's Plate Helm", kind = "upgrade" },
      },
    },
    radar = audit,
    bags = { free = 3, total = 28 },
  })
  check(#sugs == 4, "A7. BuildSuggestions returns up to 4 prioritized moves (got " .. tostring(#sugs) .. ")")
  check(sugs[1].action == "upgrades" and sugs[1].title:find("Khan Hratha", 1, true) ~= nil,
    "A8. Suggestion #1 is the ready-to-turn-in quest upgrade")
  check(sugs[2].action == "forager" and sugs[2].material == "Mithril Ore",
    "A9. Suggestion #2 is the Gear Radar -> Forager Mithril Ore craft bridge (got "
      .. tostring(sugs[2] and sugs[2].material) .. ")")
  check(sugs[3].action == "radar", "A10. Suggestion #3 summarizes urgent Gear Radar slots")
  check(sugs[4].title:find("bag space", 1, true) ~= nil, "A11. Suggestion #4 warns on low bag space")

  -- Clean state fallback
  local cleanSugs = H.BuildSuggestions({ xp = { upgrades = {} }, bags = { free = 20, total = 40 } })
  check(#cleanSugs == 1 and cleanSugs[1].title:find("look sharp", 1, true) ~= nil,
    "A12. Clean snapshot returns the friendly fallback suggestion")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- B. LIVE SNAPSHOT, COMBAT CACHE & SECRET SCREENING
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local combat = false
  local secretVal = nil
  _G.InCombatLockdown = function() return combat end
  _G.issecretvalue = function(v) return secretVal ~= nil and v == secretVal end
  _G.UnitName = function() return "Merciful" end
  _G.UnitLevel = function() return 42 end
  _G.UnitClass = function() return "Paladin", "PALADIN" end
  _G.GetGuildInfo = function() return "Hearthbound" end
  _G.GetRealZoneText = function() return "Badlands" end
  _G.GetMoney = function() return 487215 end
  _G.UnitXP = function() return 54600 end
  _G.UnitXPMax = function() return 105000 end
  _G.GetXPExhaustion = function() return 40000 end
  XO.cache = {
    total = 14500,
    count = 3,
    upgrades = {
      { questTitle = "Khan Hratha", itemName = "Warden's Plate Helm", kind = "upgrade" },
    },
  }
  local inv = {
    [10] = "|cff1eff00|Hitem:501:0:0:0|h[Gemmed Gloves]|h|r",
    [16] = "|cff0070dd|Hitem:502:803:0:0|h[Big Hammer]|h|r",
  }
  _G.GetInventoryItemLink = function(_, id) return inv[id] end
  _G.GetInventoryItemTexture = function(_, id) return inv[id] and ("icon_" .. id) or nil end
  _G.GetItemInfo = function(link)
    if link == inv[10] then return "Gemmed Gloves", link, 2, 36, 30, "Armor", "Cloth", 1, "INVTYPE_HAND", "icon_10" end
    if link == inv[16] then return "Big Hammer", link, 3, 42, 40, "Weapon", "Two-Handed Maces", 1, "INVTYPE_2HWEAPON", "icon_16" end
  end

  GR._cachedAudit = nil
  H._cachedSnapshot = nil
  local snap = H.Snapshot()
  check(type(snap) == "table" and snap.name == "Merciful" and snap.level == 42
      and snap.guild == "Hearthbound" and snap.zone == "Badlands" and snap.money == 487215,
    "B1. Live Snapshot captures character identity, zone, guild, and money")
  check(snap.xp.cur == 54600 and snap.xp.max == 105000 and snap.xp.turnInXP == 14500,
    "B2. Live Snapshot merges UnitXP and XpOverlay cached turn-ins")

  -- Combat returns cached snapshot without calling live APIs
  combat = true
  _G.GetMoney = function() error("must not call GetMoney in combat") end
  check(H.Snapshot() == snap, "B3. Snapshot returns cached snapshot during InCombatLockdown")
  combat = false
  _G.GetMoney = function() return 487215 end

  -- Secret value screening
  secretVal = "SECRET_GUILD"
  _G.GetGuildInfo = function() return "SECRET_GUILD" end
  H._cachedSnapshot = nil
  local secSnap = H.Snapshot()
  check(type(secSnap) == "table" and secSnap.guild == nil,
    "B4. Secret guild name is screened out safely")
  secretVal = nil
  _G.GetGuildInfo = function() return "Hearthbound" end
  H._cachedSnapshot = nil
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- C. WINDOW INTEGRATION, GEOMETRY, INTERACTION & /mp status
-- ═══════════════════════════════════════════════════════════════════════════════
do
  check(#W.TABS == 4, "C1. Outer W.TABS stays at 4 (touchstone, forager, calm_ui, settings)")
  W.Open("touchstone")
  check(type(W.navButtons) == "table" and type(W.navButtons.home) == "table",
    "C2. Sidebar carries the Home nav button")
  check(type(W.groupLabels) == "table" and type(W.groupLabels.HEARTH) == "table",
    "C3. Sidebar carries the HEARTH group label above TOUCHSTONE")

  -- Open via /mp home
  SlashCmdList.MIGHTIEPACK("home")
  check(W._packPage == "home", "C4. /mp home sets W._packPage == 'home'")
  check(type(W.HearthTab.panel) == "table" and W.HearthTab.panel:IsShown() == true,
    "C5. HearthTab panel is built and shown")
  check(type(W.HearthTab.portraitScene) == "table"
      and W.HearthTab.portraitScene.texture == T.MediaPath("hearth-scene.tga"),
    "C6. Portrait panel renders Media/hearth-scene.tga fireplace backdrop")
  check(type(W.HearthTab.portraitBox._filigree) == "table"
      and #W.HearthTab.portraitBox._filigree == 4,
    "C7. Portrait panel wears 4 curled antique-brass filigree corners")
  check(W.HearthTab.charNameFS:GetText() == "Merciful",
    "C8. Character name displays live player name")
  check(W.HearthTab.tiles.upgrades.value:GetText():find("1 ready to turn in", 1, true) ~= nil,
    "C9. Quest Upgrades tile shows live ready-to-turn-in count")
  check(W.HearthTab.profSlots[1].frame:IsShown() == true
      and W.HearthTab.profSlots[1].name:GetText() == "Blacksmithing",
    "C10. Professions panel renders live profession bars")

  -- Every T.Text font token used in HearthTab.lua must exist in Theme.font
  local tf = assert(io.open(root .. "/MightiePack/Window/HearthTab.lua", "r"))
  local tabSrc = tf:read("*a")
  tf:close()
  for fontTok in tabSrc:gmatch('T%.Text%([^,]+,%s*"([^"]+)"') do
    check(type(T.font[fontTok]) == "string",
      "C11. HearthTab uses valid Theme.font token '" .. fontTok .. "'")
  end

  -- Real non-zero geometry inside panel bounds
  local pr = C.Rect(W.HearthTab.panel)
  local boxR = C.Rect(W.HearthTab.portraitBox)
  local xpR = C.Rect(W.HearthTab.xpBar.cavity)
  local tileR = C.Rect(W.HearthTab.tiles.radar.frame)
  local sugR = C.Rect(W.HearthTab.suggestionRows[1].btn)
  check(pr.width > 0 and pr.height > 0 and boxR.width > 0 and boxR.height > 0
      and boxR.top <= pr.top and boxR.bottom >= pr.bottom,
    "C12. Portrait panel is a real, sized rect inside HearthTab panel bounds")
  check(xpR.width > 0 and xpR.height > 0 and xpR.left >= boxR.right,
    "C13. XP bar cavity sits cleanly to the right of portrait panel with real size")
  check(tileR.width > 0 and tileR.height > 0 and tileR.left >= boxR.right,
    "C14. Stat tiles sit cleanly to the right of portrait panel with real size")
  check(sugR.width > 0 and sugR.height > 0 and sugR.left >= boxR.right,
    "C15. Co-Pilot suggestion rows sit cleanly to the right of portrait panel with real size")

  -- The XP bar's segments through Refresh (kit T.Bar, audit A-04):
  -- the standard mocks give cur 54600 / max 105000 and 14500 turn-in.
  do
    local innerW = xpR.width - 2
    local fillR = C.Rect(W.HearthTab.xpBar.fill)
    local turnR = C.Rect(W.HearthTab.xpBar.turnIn)
    check(fillR.width == math.floor(innerW * (54600 / 105000)),
      "C15b. XP fill is the current fraction of the cavity (got "
      .. tostring(fillR.width) .. ")")
    check(turnR.width == math.floor(innerW * (14500 / 105000)),
      "C15c. turn-in segment stacks the turn-in fraction after it (got "
      .. tostring(turnR.width) .. ")")
    check(W.HearthTab.xpBar.turnIn:IsShown() == true,
      "C15d. the turn-in segment shows when there is XP to turn in")
    local savedMax = _G.UnitXPMax
    _G.UnitXPMax = function() return 0 end
    W.HearthTab.Refresh()
    local fillMax = C.Rect(W.HearthTab.xpBar.fill)
    check(fillMax.width == innerW,
      "C15e. at max level the fill takes the whole cavity")
    check(W.HearthTab.xpBar.turnIn:IsShown() == false,
      "C15f. at max level the turn-in segment hides")
    _G.UnitXPMax = savedMax
    W.HearthTab.Refresh()
  end



  -- Clicking Gear Radar tile switches cleanly to radar and hides HearthTab
  local radarClick = W.HearthTab.tiles.radar.frame:GetScript("OnClick")
  check(type(radarClick) == "function", "C16. Gear Radar tile wires OnClick navigation")
  radarClick(W.HearthTab.tiles.radar.frame)
  check(W._packPage == "radar" and W.HearthTab.panel:IsShown() == false,
    "C17. Clicking Gear Radar tile switches to radar and hides HearthTab")

  -- Back to Home, click the Forager crafting suggestion -> opens Forager on Mithril Ore
  W.SelectNav("home")
  local foragerBtn = nil
  for _, e in ipairs(W.HearthTab.suggestionRows) do
    if e.suggestion and e.suggestion.action == "forager" then foragerBtn = e.btn break end
  end
  check(type(foragerBtn) == "table", "C18. Co-Pilot suggestions include clickable Forager crafting row")
  if foragerBtn then
    local clickFn = foragerBtn:GetScript("OnClick")
    clickFn(foragerBtn)
    check(W.current == "forager" and FG.SelectedMaterial() == "Mithril Ore",
      "C19. Clicking Forager suggestion opens Forager -> Lookup on Mithril Ore")
  end

  -- `/mp status` emits hearth probe line
  printed = {}
  SlashCmdList.MIGHTIEPACK("status")
  local foundProbe = false
  for _, m in ipairs(printed) do
    if m:find("hearth:", 1, true) then foundProbe = true break end
  end
  check(foundProbe, "C20. /mp status emits the hearth probe line")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- D. ANCHORED EVENT FRAMES & DEBOUNCED LIVE REFRESH
-- ═══════════════════════════════════════════════════════════════════════════════
do
  check(type(H._bootFrame) == "table", "D1. Boot frame is anchored on pkg.Hearth to prevent GC")
  local bootOnEvent = H._bootFrame and H._bootFrame:GetScript("OnEvent")
  check(type(bootOnEvent) == "function", "D2. Boot frame wires ADDON_LOADED OnEvent")

  -- Fire ADDON_LOADED for MightiePack -> arms & anchors H._eventFrame
  if type(bootOnEvent) == "function" then
    bootOnEvent(H._bootFrame, "ADDON_LOADED", "MightiePack")
  end
  check(type(H._eventFrame) == "table", "D3. Event frame is anchored on pkg.Hearth after ADDON_LOADED")
  local evOnEvent = H._eventFrame and H._eventFrame:GetScript("OnEvent")
  check(type(evOnEvent) == "function", "D4. Event frame wires OnEvent handler")

  -- Spy on C_Timer.After + W.HearthTab.Refresh to verify burst coalescing
  local timerCalls = {}
  local origTimer = rawget(_G, "C_Timer")
  _G.C_Timer = {
    After = function(delay, fn)
      timerCalls[#timerCalls + 1] = { delay = delay, fn = fn }
    end,
  }
  local origRefresh = W.HearthTab.Refresh
  local refreshCount = 0
  W.HearthTab.Refresh = function(...)
    refreshCount = refreshCount + 1
    return origRefresh(...)
  end

  -- While on Home, a burst of 5 events schedules only ONE debounced refresh
  W.Open("touchstone")
  W.SelectNav("home")
  refreshCount = 0
  timerCalls = {}
  H._refreshPending = false
  if type(evOnEvent) == "function" then
    evOnEvent(H._eventFrame, "BAG_UPDATE_DELAYED")
    evOnEvent(H._eventFrame, "PLAYER_MONEY")
    evOnEvent(H._eventFrame, "PLAYER_XP_UPDATE")
    evOnEvent(H._eventFrame, "QUEST_LOG_UPDATE")
    evOnEvent(H._eventFrame, "PLAYER_EQUIPMENT_CHANGED")
  end
  check(#timerCalls == 1 and timerCalls[1].delay == H.DEBOUNCE_SECONDS,
    ("D5. Burst of 5 events coalesces into 1 debounced timer (got %d)"):format(#timerCalls))
  check(refreshCount == 0, "D6. Refresh does not run synchronously during event burst")
  if timerCalls[1] and type(timerCalls[1].fn) == "function" then
    timerCalls[1].fn()
  end
  check(refreshCount == 1, ("D7. Debounced flush repaints Home exactly once (got %d)"):format(refreshCount))

  -- While away from Home (e.g. Gear Radar), events schedule zero timers and zero repaints
  W.SelectNav("radar")
  refreshCount = 0
  timerCalls = {}
  if type(evOnEvent) == "function" then
    evOnEvent(H._eventFrame, "BAG_UPDATE_DELAYED")
    evOnEvent(H._eventFrame, "PLAYER_MONEY")
  end
  check(#timerCalls == 0 and refreshCount == 0,
    "D8. Events while away from Home schedule zero timers and zero Gear Radar scans")

  W.HearthTab.Refresh = origRefresh
  _G.C_Timer = origTimer
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- E. MODEL RELOAD DISCIPLINE (audit A-22)
-- ═══════════════════════════════════════════════════════════════════════════════
do
  -- The driver flags model staleness only for the events that can change
  -- what the player model should wear or look like; every other event
  -- flushes a text-only repaint.
  local evOnEvent = H._eventFrame and H._eventFrame:GetScript("OnEvent")
  check(type(evOnEvent) == "function", "E0. Event frame wires OnEvent handler")
  local timerCalls = {}
  local origTimer = rawget(_G, "C_Timer")
  _G.C_Timer = {
    After = function(delay, fn)
      timerCalls[#timerCalls + 1] = { delay = delay, fn = fn }
    end,
  }
  local origRefresh = W.HearthTab.Refresh
  local staleSeen = {}
  W.HearthTab.Refresh = function(snap, stale)
    staleSeen[#staleSeen + 1] = stale
    return origRefresh(snap, stale)
  end
  W.Open("touchstone")
  W.SelectNav("home")
  local function fireAndFlush(event, arg1)
    staleSeen = {}
    timerCalls = {}
    H._refreshPending = false
    H._modelStale = false
    if type(evOnEvent) == "function" then evOnEvent(H._eventFrame, event, arg1) end
    if timerCalls[1] and type(timerCalls[1].fn) == "function" then timerCalls[1].fn() end
    return staleSeen[1]
  end
  local s = fireAndFlush("PLAYER_MONEY")
  check(s == nil or s == false,
    "E1. PLAYER_MONEY flush repaints text only (model not flagged stale)")
  s = fireAndFlush("PLAYER_EQUIPMENT_CHANGED")
  check(s == true, "E2. PLAYER_EQUIPMENT_CHANGED flush flags the model stale")
  s = fireAndFlush("UNIT_MODEL_CHANGED", "player")
  check(s == true, "E3. UNIT_MODEL_CHANGED for the player flags the model stale")
  s = fireAndFlush("UNIT_MODEL_CHANGED", "target")
  check(s ~= true, "E4. UNIT_MODEL_CHANGED for another unit does not flag the model")
  W.HearthTab.Refresh = origRefresh
  _G.C_Timer = origTimer

  -- The driver must actually register for the model event, or E3 can
  -- never happen on the real client. Behaviour, not source text: the
  -- mock records what the event frame registered for.
  check(type(H._eventFrame) == "table"
    and type(H._eventFrame._registered) == "table"
    and H._eventFrame._registered["UNIT_MODEL_CHANGED"] ~= nil,
    "E5. Hearth's event frame registers UNIT_MODEL_CHANGED")

  -- Refresh spends a SetUnit only when the model is stale: first load,
  -- a fresh Show, or a flagged equipment/model change.
  local model = W.HearthTab.model
  check(type(model) == "table", "E6. HearthTab exposes its player model frame")
  if type(model) == "table" then
    local setUnitCount = 0
    local origSetUnit = model.SetUnit
    model.SetUnit = function(...) setUnitCount = setUnitCount + 1 end
    W.HearthTab.Refresh()
    check(setUnitCount == 0,
      ("E7. A plain Refresh does not reload the player model (got %d)"):format(setUnitCount))
    W.HearthTab.Refresh(nil, true)
    check(setUnitCount == 1,
      ("E8. A stale-flagged Refresh reloads the player model exactly once (got %d)"):format(setUnitCount))
    W.HearthTab.Refresh()
    check(setUnitCount == 1,
      ("E9. The reload clears the staleness; the next plain Refresh is text-only (got %d)"):format(setUnitCount))
    W.HearthTab.Show()
    check(setUnitCount == 2,
      ("E10. Show reloads the player model (got %d)"):format(setUnitCount))
    model.SetUnit = origSetUnit
  end
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- F. STALE-FLAG LIFECYCLE (audit A-22 review, Hark)
-- ═══════════════════════════════════════════════════════════════════════════════
do
  -- The flag is cleared by Refresh at the moment it spends the reload —
  -- not by the driver's flush, and not left behind by a Show.
  local evOnEvent = H._eventFrame and H._eventFrame:GetScript("OnEvent")
  local timerCalls = {}
  local origTimer = rawget(_G, "C_Timer")
  _G.C_Timer = {
    After = function(delay, fn)
      timerCalls[#timerCalls + 1] = { delay = delay, fn = fn }
    end,
  }
  local origRefresh = W.HearthTab.Refresh
  local staleSeen = {}
  W.HearthTab.Refresh = function(snap, stale)
    staleSeen[#staleSeen + 1] = stale
    return origRefresh(snap, stale)
  end
  local model = W.HearthTab.model
  local setUnitCount = 0
  local origSetUnit = model.SetUnit
  model.SetUnit = function(...) setUnitCount = setUnitCount + 1 end
  local function flush()
    if timerCalls[1] and type(timerCalls[1].fn) == "function" then timerCalls[1].fn() end
    timerCalls = {}
  end

  -- A world entry flags the model stale too (a loading screen can blank it).
  W.Open("touchstone")
  W.SelectNav("home")
  staleSeen = {}
  H._refreshPending = false
  H._modelStale = false
  if type(evOnEvent) == "function" then evOnEvent(H._eventFrame, "PLAYER_ENTERING_WORLD") end
  flush()
  check(staleSeen[1] == true, "F1. PLAYER_ENTERING_WORLD flush flags the model stale")

  -- Gear change with a repaint still pending, and a Show lands first:
  -- the Show spends the flag, and the pending flush must NOT buy a
  -- second reload when it fires.
  W.SelectNav("home")
  H._refreshPending = false
  H._modelStale = false
  timerCalls = {}
  staleSeen = {}
  setUnitCount = 0
  if type(evOnEvent) == "function" then evOnEvent(H._eventFrame, "PLAYER_EQUIPMENT_CHANGED") end
  check(H._modelStale == true, "F2. Gear change sets the stale flag")
  W.HearthTab.Show()
  check(setUnitCount == 1,
    ("F3. Show spends the waiting flag on exactly one reload (got %d)"):format(setUnitCount))
  check(H._modelStale == false, "F4. The spend clears the flag")
  flush()
  check(staleSeen[#staleSeen] ~= true and setUnitCount == 1,
    ("F5. The pending flush repaints text only; no second reload (got %d)"):format(setUnitCount))

  model.SetUnit = origSetUnit
  W.HearthTab.Refresh = origRefresh
  _G.C_Timer = origTimer
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- G. MODEL DRAG OnUpdate LIFECYCLE (audit A-23)
-- ═══════════════════════════════════════════════════════════════════════════════
do
  -- The drag spin's OnUpdate exists only during a drag: installed on
  -- mouse-down, cleared on mouse-up and on hide — the Marks driver
  -- pattern — instead of living on the model for as long as Home does.
  local model = W.HearthTab.model
  check(type(model) == "table", "G0. HearthTab exposes its model frame")
  if type(model) == "table" then
    local origCursor = rawget(_G, "GetCursorPosition")
    _G.GetCursorPosition = function() return 100 end
    check(model:GetScript("OnUpdate") == nil,
      "G1. No OnUpdate on the model before any drag")
    local onDown = model:GetScript("OnMouseDown")
    local onUp = model:GetScript("OnMouseUp")
    local onHide = model:GetScript("OnHide")
    if type(onDown) == "function" then onDown(model, "LeftButton") end
    check(type(model:GetScript("OnUpdate")) == "function",
      "G2. Mouse-down installs the drag OnUpdate")
    if type(onUp) == "function" then onUp(model) end
    check(model:GetScript("OnUpdate") == nil,
      "G3. Mouse-up clears the drag OnUpdate")
    if type(onDown) == "function" then onDown(model, "LeftButton") end
    if type(onHide) == "function" then onHide(model) end
    check(model:GetScript("OnUpdate") == nil,
      "G4. Hide clears the drag OnUpdate")
    -- The lost-mouse-up case: the button is simply no longer held when
    -- the tick runs, and the tick stops itself (review leg, Dec 11).
    local origBtn = rawget(_G, "IsMouseButtonDown")
    _G.IsMouseButtonDown = function() return false end
    if type(onDown) == "function" then onDown(model, "LeftButton") end
    check(type(model:GetScript("OnUpdate")) == "function",
      "G5. (setup) drag installed again for the self-stop leg")
    local tick = model:GetScript("OnUpdate")
    if type(tick) == "function" then tick(model) end
    check(model:GetScript("OnUpdate") == nil,
      "G5. The drag tick stops itself when the button is no longer held")
    _G.IsMouseButtonDown = origBtn
    _G.GetCursorPosition = origCursor
  end
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- H. PROFESSIONS BEYOND FOUR + THE FOURTH SUGGESTION (audit V6 + V17)
-- ═══════════════════════════════════════════════════════════════════════════════
do
  -- The read keeps every trained profession (the cap was 4) and tags
  -- primaries by SLOT, so nil holes cannot promote a secondary.
  GetProfessions = function() return 1, 2, 3, 4, 5, 6, 7 end
  GetProfessionInfo = function(slot)
    local names = { "Alchemy", "Herbalism", "Cooking", "First Aid",
                    "Fishing", "Mining", "Skinning" }
    return names[slot], "Interface\\Icons\\Trade_Alchemy", 100 + slot, 300
  end
  local all = H.ReadProfessions()
  check(#all == 7, ("H1. all seven trained professions are read (got %d)"):format(#all))
  check(all[1] and all[1].primary == true and all[2] and all[2].primary == true
      and all[3] and all[3].primary == false and all[7] and all[7].primary == false,
    "H2. primaries are tagged by slot (first two), secondaries are not primary")
  GetProfessions = function() return 1, nil, 3, nil, nil, nil, 7 end
  GetProfessionInfo = function(slot)
    local names = { [1] = "Alchemy", [3] = "Cooking", [7] = "Fishing" }
    return names[slot], "Interface\\Icons\\Trade_Alchemy", 120, 300
  end
  local holed = H.ReadProfessions()
  check(#holed == 3 and holed[1].primary == true and holed[2].primary == false
      and holed[3].primary == false,
    "H2b. a secondary in a later slot stays secondary across nil holes")

  -- Paint: two primaries take the full slots; three secondaries ride
  -- the chip row; nothing is dropped.
  GetProfessions = function() return 1, 2, 3, 4, 5 end
  GetProfessionInfo = function(slot)
    local names = { "Alchemy", "Herbalism", "Cooking", "First Aid", "Fishing" }
    return names[slot], "Interface\\Icons\\Trade_Alchemy", 100 + slot, 300
  end
  W.SelectNav("home")
  check(W.HearthTab.profSlots[1].frame:IsShown() == true
      and W.HearthTab.profSlots[1].name:GetText() == "Alchemy"
      and W.HearthTab.profSlots[2].frame:IsShown() == true
      and W.HearthTab.profSlots[2].name:GetText() == "Herbalism",
    "H3. the two primaries paint in the full slots")
  local chips = W.HearthTab.profChips
  check(type(chips) == "table" and chips[1].frame:IsShown() == true
      and chips[1].name:GetText() == "Cooking"
      and chips[2].frame:IsShown() == true
      and chips[2].name:GetText() == "First Aid"
      and chips[3].frame:IsShown() == true
      and chips[3].name:GetText() == "Fishing"
      and chips[4].frame:IsShown() == false,
    "H4. the secondaries paint as chips, all three, none dropped")

  -- V17: the panel draws three suggestion rows; a fourth is stated in
  -- the header instead of vanishing.
  local origBuild = H.BuildSuggestions
  H.BuildSuggestions = function()
    return {
      { title = "One", detail = "d1", tone = "hearthCream" },
      { title = "Two", detail = "d2", tone = "hearthCream" },
      { title = "Three", detail = "d3", tone = "hearthCream" },
      { title = "Four", detail = "d4", tone = "hearthCream" },
    }
  end
  W.HearthTab.Refresh()
  local hdr = W.HearthTab.sugHeader
  check(type(hdr) == "table" and hdr:GetText() == "CO-PILOT SUGGESTIONS (+1 MORE)",
    "H5. a fourth suggestion is stated in the header (+1 MORE)")
  H.BuildSuggestions = function() return {} end
  W.HearthTab.Refresh()
  check(type(hdr) == "table" and hdr:GetText() == "CO-PILOT SUGGESTIONS",
    "H6. with nothing over the rows, the header is the plain title")
  H.BuildSuggestions = origBuild
  GetProfessions = nil
  GetProfessionInfo = nil
end

if failed == 0 then
  print(string.format("hearth_home_spec: %d check(s), 0 failed", checks))
  print("hearth_home_spec: ok")
else
  print(string.format("hearth_home_spec: %d of %d check(s) failed", failed, checks))
  os.exit(1)
end
