-- gear_radar_spec.lua — Phase 4 PR #1: Weakest-Slot Gear Radar
-- (`MightiePack/Modules/GearRadar/Core.lua` + `MightiePack/Window/GearRadarTab.lua`).
--
-- Pins:
--   A. Pure audit physics (`GR.Audit`):
--      * empty combat slots rank first (severity=critical), while 2H Main Hand
--        cleanly suppresses Off Hand empty warnings and low-level Trinkets/Relics
--        do not false-alarm
--      * wrong armor material below class best (e.g. Cloth gloves on L42 Plate Paladin)
--        flags `wrong_armor` with exact class best-armor message
--      * outleveled ilvl (`level - ilvl >= 10`) and white/grey quality (`quality <= 1`
--        at L15+) flag `outleveled`
--      * enchant ID parsing (`item:<id>:<enchantId>:...`) flags missing enchants
--        only on enchantable slots at L20+ (including Off Hand shields)
--   B. Live `GR.Scan()` out-of-combat reader:
--      * captures equipped slots via GetInventoryItemLink / GetItemInfo
--      * returns cached snapshot during InCombatLockdown() without touching APIs
--      * screens secret values cleanly via issecretvalue
--   C. Window integration & sidebar navigation:
--      * `W.TABS` stays 3 outer tabs (`touchstone`, `forager`, `settings`)
--      * `Gear Radar` appears in `TOUCHSTONE` nav group (`W.navButtons.radar`)
--      * clicking / `/mp radar` opens Gear Radar panel, populates 4 tiles + ranked
--        slot cards, hides StatForgeMainFrame, and switching back to `upgrades`
--        hides Gear Radar cleanly
--      * `/mp status` emits `gear radar: ...` probe line
--
-- Run from the repo root:  lua5.1 tests/gear_radar_spec.lua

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
  if what == "Version" then return "0.3.92" end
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

local GR = pkg.GearRadar
local W = pkg.Window
check(type(GR) == "table", "setup: pkg.GearRadar loaded")
check(type(W) == "table" and type(W.GearRadarTab) == "table", "setup: Window.GearRadarTab loaded")

-- ═══════════════════════════════════════════════════════════════════════════════
-- A. PURE AUDIT PHYSICS & SORTING
-- ═══════════════════════════════════════════════════════════════════════════════
do
  -- Enchant ID parser
  check(GR.ParseEnchantId("|cff1eff00|Hitem:1234:849:0:0|h[Sword]|h|r") == 849,
    "A1. ParseEnchantId extracts positive enchant ID (849)")
  check(GR.ParseEnchantId("|cff1eff00|Hitem:1234:0:0:0|h[Sword]|h|r") == 0,
    "A2. ParseEnchantId returns 0 when unenchanted")
  check(GR.ParseEnchantId("|cff1eff00|Hitem:1234::::|h[Sword]|h|r") == 0,
    "A3. ParseEnchantId returns 0 on blank enchant field")

  -- Level 42 Protection Paladin (can wear Plate!):
  --   * Head (1): EMPTY (L42 >= 25 => critical empty!)
  --   * Hands (10): Cloth Gemmed Gloves, ilvl 36, unenchanted => wrong_armor + no_enchant!
  --   * Finger 1 (11): Ring, ilvl 24 => outleveled (-18 vs L42)
  --   * Chest (5): Plate Chest, ilvl 42, unenchanted => no_enchant only
  --   * Legs (7): Plate Legs, ilvl 42 => clean OK
  --   * Main Hand (16): 2H Mace, ilvl 42, enchanted => clean OK AND suppresses Off Hand (17) empty!
  local rep = GR.Audit({
    level = 42,
    classToken = "PALADIN",
    slots = {
      [2]  = { name = "Neck",  ilvl = 40, quality = 2, subType = "Miscellaneous" },
      [3]  = { name = "Shld",  ilvl = 40, quality = 2, subType = "Plate" },
      [15] = { name = "Cloak", ilvl = 40, quality = 2, subType = "Cloth", enchantId = 100 },
      [5]  = { name = "Plate Chest", ilvl = 42, quality = 3, subType = "Plate", enchantId = 0 },
      [9]  = { name = "Plate Wrist", ilvl = 41, quality = 2, subType = "Plate", enchantId = 100 },
      [10] = { name = "Gemmed Gloves", ilvl = 36, quality = 2, subType = "Cloth", enchantId = 0 },
      [6]  = { name = "Plate Belt",  ilvl = 41, quality = 2, subType = "Plate" },
      [7]  = { name = "Plate Legs",  ilvl = 42, quality = 3, subType = "Plate" },
      [8]  = { name = "Plate Boots", ilvl = 42, quality = 2, subType = "Plate", enchantId = 100 },
      [11] = { name = "Old Ring",    ilvl = 24, quality = 2, subType = "Miscellaneous" },
      [12] = { name = "Good Ring",   ilvl = 40, quality = 2, subType = "Miscellaneous" },
      [13] = { name = "Trinket A",   ilvl = 40, quality = 3, subType = "Miscellaneous" },
      [14] = { name = "Trinket B",   ilvl = 40, quality = 3, subType = "Miscellaneous" },
      [16] = { name = "Big Hammer",  ilvl = 42, quality = 3, subType = "Two-Handed Maces", equipLoc = "INVTYPE_2HWEAPON", enchantId = 250 },
    },
  })
  check(type(rep) == "table" and rep.bestArmor == "Plate", "A4. L42 Paladin bestArmor resolves to Plate")
  check(rep.wearing2H == true, "A5. 2H Main Hand detected")
  check(rep.emptyCount == 1, "A6. Exactly 1 empty slot (Head; 2H covers Off Hand & Paladin Relic skipped; got " .. tostring(rep.emptyCount) .. ")")
  check(rep.wrongArmorCount == 1, "A7. Cloth Gemmed Gloves flags 1 wrong_armor (Back Cloth NOT flagged; got " .. tostring(rep.wrongArmorCount) .. ")")
  check(rep.outleveledCount == 1, "A8. Old Ring ilvl 24 flags 1 outleveled (got " .. tostring(rep.outleveledCount) .. ")")
  check(rep.unenchantedCount == 2, "A9. Plate Chest + Gemmed Gloves flag 2 unenchanted (got " .. tostring(rep.unenchantedCount) .. ")")

  -- Severity-first sorting: Empty Head (critical) ALWAYS sorts #1 above Wrong armor (warn)
  check(rep.slots[1].slotKey == "Head" and rep.slots[1].severity == "critical",
    "A10. Empty Head (critical) ranks strictly #1 above Wrong armor (got " .. tostring(rep.slots[1].slotKey) .. ")")
  check(rep.slots[2].slotKey == "Hands" and rep.slots[2].tag == "Wrong armor"
      and rep.slots[2].detail:find("Cloth (can wear Plate)", 1, true) ~= nil,
    "A11. Cloth+unenchanted Hands on L42 Plate Paladin ranks #2 with 'Cloth (can wear Plate)' (got "
      .. tostring(rep.slots[2].slotKey) .. ": " .. tostring(rep.slots[2].detail) .. ")")
  check(rep.slots[3].slotKey == "Finger1" and rep.slots[3].tag == "Outleveled",
    "A12. Outleveled Ring (-18 vs L42) ranks #3 (got " .. tostring(rep.slots[3].slotKey) .. ")")
  check(rep.slots[4].slotKey == "Chest" and rep.slots[4].tag == "No enchant",
    "A13. Unenchanted Chest ranks #4 (got " .. tostring(rep.slots[4].slotKey) .. ")")

  -- Low-level alt (L12) does NOT get false empty-Trinket / empty-Head / missing-enchant spam
  local repLow = GR.Audit({ level = 12, classToken = "WARRIOR", slots = {
    [5] = { name = "Mail Tunic", ilvl = 12, quality = 2, subType = "Mail" },
    [7] = { name = "Mail Pants", ilvl = 12, quality = 2, subType = "Mail" },
    [16] = { name = "Sword", ilvl = 12, quality = 2, subType = "One-Handed Swords" },
  } })
  check(repLow.unenchantedCount == 0, "A14. L12 alt has 0 missing-enchant warnings")
  local headFlagged = false
  for _, s in ipairs(repLow.slots) do
    if (s.slotKey == "Head" or s.slotKey == "Trinket1") and s.severity == "critical" then headFlagged = true end
  end
  check(not headFlagged, "A15. L12 alt does not flag empty Head or Trinket1 as critical")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- B. LIVE OUT-OF-COMBAT SCANNER, COMBAT CACHE & SECRET SCREENING
-- ═══════════════════════════════════════════════════════════════════════════════
do
  _G.InCombatLockdown = function() return false end
  _G.issecretvalue = function() return false end
  _G.UnitLevel = function() return 40 end
  _G.UnitClass = function() return "Paladin", "PALADIN" end
  local inv = {
    [5]  = "|cff1eff00|Hitem:500:0:0:0|h[Mail Hauberk]|h|r",
    [10] = "|cff1eff00|Hitem:501:0:0:0|h[Gemmed Gloves]|h|r",
    [16] = "|cff0070dd|Hitem:502:803:0:0|h[Knight Mace]|h|r",
    [17] = "|cff0070dd|Hitem:503:0:0:0|h[Wall Shield]|h|r",
  }
  _G.GetInventoryItemLink = function(_, id) return inv[id] end
  _G.GetInventoryItemTexture = function(_, id) return inv[id] and ("icon_" .. id) or nil end
  _G.GetItemInfo = function(link)
    if link == inv[5]  then return "Mail Hauberk",  link, 2, 38, 35, "Armor",  "Mail",    1, "INVTYPE_CHEST", "icon_5" end
    if link == inv[10] then return "Gemmed Gloves", link, 2, 36, 30, "Armor",  "Cloth",   1, "INVTYPE_HAND",  "icon_10" end
    if link == inv[16] then return "Knight Mace",   link, 3, 40, 38, "Weapon", "One-Handed Maces", 1, "INVTYPE_WEAPON", "icon_16" end
    if link == inv[17] then return "Wall Shield",   link, 3, 40, 38, "Armor",  "Shields", 1, "INVTYPE_SHIELD", "icon_17" end
  end
  GR._cachedAudit = nil

  local live = GR.Scan()
  check(type(live) == "table" and live.wrongArmorCount == 2,
    "B1. Live Scan catches Mail Chest + Cloth Gloves on L40 Plate Paladin (got " .. tostring(live and live.wrongArmorCount) .. ")")
  check(type(live) == "table" and live.unenchantedCount == 3,
    "B2. Live Scan catches unenchanted Chest, Gloves, and Off-Hand Shield (got " .. tostring(live and live.unenchantedCount) .. ")")

  -- Combat lockdown returns cached snapshot without calling live APIs
  _G.InCombatLockdown = function() return true end
  _G.GetInventoryItemLink = function() error("must not call in combat") end
  check(GR.Scan() == live, "B3. Scan returns cached audit during combat lockdown")

  -- Secret link screened cleanly
  _G.InCombatLockdown = function() return false end
  _G.GetInventoryItemLink = function(_, id) return (id == 5) and "SECRET_LINK" or nil end
  _G.issecretvalue = function(v) return v == "SECRET_LINK" end
  GR._cachedAudit = nil
  local secRep = GR.Scan()
  check(type(secRep) == "table" and secRep.slots[1].link ~= "SECRET_LINK",
    "B4. Secret inventory link is screened out safely")
  _G.issecretvalue = function() return false end
  _G.GetInventoryItemLink = function(_, id) return inv[id] end
  GR._cachedAudit = nil

  -- M8 (Dec 14 2026): subType, equipLoc and icon were never screened. A
  -- secret subtype reaches GR.Audit's subType:lower() and a secret equipLoc
  -- its 2H-weapon test — both THROW. An unreadable item is not auditable.
  local function slotNamed(rep, link)
    if type(rep) ~= "table" or type(rep.slots) ~= "table" then return nil end
    for _, s in ipairs(rep.slots) do
      if type(s) == "table" and s.link == link then return s end
    end
    return nil
  end

  local realInfo = _G.GetItemInfo
  _G.GetItemInfo = function(link)
    if link == inv[5] then
      return "Mail Hauberk", link, 2, 38, 35, "Armor", "Mail", 1, "INVTYPE_CHEST", "icon_5"
    end
    return realInfo(link)
  end

  -- B5/B6: a secret subType and a secret equipLoc make that slot unreadable.
  for _, which in ipairs({ "subType", "equipLoc" }) do
    _G.issecretvalue = function(v) return v == "SECRET_FIELD" end
    _G.GetItemInfo = function(link)
      if link == inv[5] then
        local st, el = "Mail", "INVTYPE_CHEST"
        if which == "subType" then st = "SECRET_FIELD" else el = "SECRET_FIELD" end
        return "Mail Hauberk", link, 2, 38, 35, "Armor", st, 1, el, "icon_5"
      end
      return realInfo(link)
    end
    GR._cachedAudit = nil
    local okS, repS = pcall(GR.Scan)
    check(okS, "B5." .. which .. ": a secret " .. which .. " does not raise")
    -- An unreadable item is NOT audited: GR.Scan keeps the link-preserved
    -- placeholder (name from the link) but carries no quality/ilvl/subType,
    -- so it can neither feed GR.Audit nor throw in it.
    local slot = okS and slotNamed(repS, inv[5]) or nil
    check(okS and (slot == nil or (slot.quality == nil and slot.subType == nil)),
      "B6." .. which .. ": the item with a secret " .. which
      .. " is not audited (quality " .. tostring(slot and slot.quality)
      .. ", subType " .. tostring(slot and slot.subType) .. ")")
  end

  -- B7: a secret icon is no icon — the slot still scans. Both icon sources
  -- are made secret, because Scan falls back to the texture API.
  _G.issecretvalue = function(v) return v == "SECRET_FIELD" end
  local realTex = _G.GetInventoryItemTexture
  _G.GetInventoryItemTexture = function() return "SECRET_FIELD" end
  _G.GetItemInfo = function(link)
    if link == inv[5] then
      return "Mail Hauberk", link, 2, 38, 35, "Armor", "Mail", 1, "INVTYPE_CHEST", "SECRET_FIELD"
    end
    return realInfo(link)
  end
  GR._cachedAudit = nil
  local okI, repI = pcall(GR.Scan)
  check(okI, "B7. a secret icon does not raise")
  local slotI = okI and slotNamed(repI, inv[5]) or nil
  check(okI and slotI ~= nil and slotI.name == "Mail Hauberk",
    "B8. the slot still scans with a readable name")
  check(okI and slotI ~= nil and slotI.icon == nil, "B9. and its icon is nil")
  _G.GetInventoryItemTexture = realTex

  _G.issecretvalue = function() return false end
  _G.GetItemInfo = realInfo
  GR._cachedAudit = nil
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- C. WINDOW INTEGRATION, /mp radar & /mp status PROBE
-- ═══════════════════════════════════════════════════════════════════════════════
do
  check(#W.TABS == 4, "C1. Outer W.TABS stays at 4 (touchstone, forager, calm_ui, settings)")
  W.Open("touchstone")
  check(type(W.navButtons) == "table" and type(W.navButtons.radar) == "table",
    "C2. Sidebar carries the Gear Radar nav button")

  -- Open via /mp radar
  SlashCmdList.MIGHTIEPACK("radar")
  check(W._packPage == "radar", "C3. /mp radar sets W._packPage == 'radar'")
  check(type(W.GearRadarTab.panel) == "table" and W.GearRadarTab.panel:IsShown() == true,
    "C4. Gear Radar panel is built and shown")
  check(W.GearRadarTab.tiles.urgent.value:GetText() ~= "",
    "C5. Gear Radar summary tiles render live counts")

  -- Every T.Text font token used in GearRadarTab.lua must exist in Theme.font (no silent nil FontStrings!)
  local tf = assert(io.open(root .. "/MightiePack/Window/GearRadarTab.lua", "r"))
  local tabSrc = tf:read("*a")
  tf:close()
  local T = pkg.Theme
  for fontTok in tabSrc:gmatch('T%.Text%([^,]+,%s*"([^"]+)"') do
    check(type(T.font[fontTok]) == "string",
      "C9. GearRadarTab uses valid Theme.font token '" .. fontTok .. "'")
  end
  -- Geometry: title, subtitle, and tiles all sit strictly INSIDE the Gear Radar panel bounds.
  -- C.Rect(nil) returns an all-zero rect, and 0 <= 0 is TRUE — so containment alone would
  -- pass a layout with no frames at all. Every rect must also have real size.
  local pr = C.Rect(W.GearRadarTab.panel)
  local sr = C.Rect(W.GearRadarTab.subFS)
  local tr = C.Rect(W.GearRadarTab.tiles.urgent.frame)
  check(pr.width > 0 and pr.height > 0
      and sr.width > 0 and sr.height > 0
      and sr.top <= pr.top and sr.bottom >= pr.bottom,
    "C10. Gear Radar subtitle is a real, sized rect inside panel bounds (sub=" .. tostring(sr.top) .. ".." .. tostring(sr.bottom)
      .. " " .. tostring(sr.width) .. "x" .. tostring(sr.height)
      .. ", panel=" .. tostring(pr.top) .. ".." .. tostring(pr.bottom) .. " " .. tostring(pr.width) .. "x" .. tostring(pr.height) .. ")")
  check(pr.width > 0 and pr.height > 0
      and tr.width > 0 and tr.height > 0
      and tr.top <= pr.top and tr.bottom >= pr.bottom,
    "C11. Gear Radar summary tiles are real, sized rects inside panel bounds (tile=" .. tostring(tr.top) .. ".." .. tostring(tr.bottom)
      .. " " .. tostring(tr.width) .. "x" .. tostring(tr.height)
      .. ", panel=" .. tostring(pr.top) .. ".." .. tostring(pr.bottom) .. " " .. tostring(pr.width) .. "x" .. tostring(pr.height) .. ")")

  -- The Stat Focus strip: a real plaque between the tiles and the rule, painted
  -- from whatever pkg.Models.StatFocus reports (stubbed here so this spec owns
  -- the PAINTING path and stat_focus_spec.lua owns the reading).
  do
    local saved = pkg.Models.StatFocus
    pkg.Models.StatFocus = {
      ReadLive = function()
        return {
          source = "live", model = "physical", specName = "Arms", context = "raid",
          contextLabel = "Raid", regime = "building hit",
          seek = { { key = "Hit", label = "Hit", margin = 0.0100 },
                   { key = "Strength", label = "Strength", margin = 0.0080 } },
          helpful = { { key = "Crit", label = "Crit", margin = 0.0030 } },
          capped = {},
          unmeasured = {},
        }
      end,
    }
    W.GearRadarTab.Refresh()
    local fr = C.Rect(W.GearRadarTab.focusStrip)
    local tr2 = C.Rect(W.GearRadarTab.tiles.urgent.frame)
    check(fr.width > 0 and fr.height > 0
        and fr.top <= pr.top and fr.bottom >= pr.bottom,
      "C15. Stat Focus strip is a real, sized rect inside panel bounds ("
        .. tostring(fr.width) .. "x" .. tostring(fr.height) .. ")")
    check(tr2.bottom >= fr.top,
      "C16. the strip sits BELOW the summary tiles (tile bottom " .. tostring(tr2.bottom)
        .. " vs strip top " .. tostring(fr.top) .. ")")
    check(W.GearRadarTab.focusStrip:IsShown() == true,
      "C17. the strip shows once a reading exists")
    local seekTxt = tostring(W.GearRadarTab.focusSeek:GetText() or "")
    local preTxt = tostring(W.GearRadarTab.focusPre:GetText() or "")
    check(seekTxt:find("Seek:", 1, true) ~= nil and seekTxt:find("Hit", 1, true) ~= nil,
      "C18. the strip names the seek tier (got '" .. seekTxt .. "')")
    check(preTxt:find("Arms", 1, true) ~= nil and preTxt:find("Raid", 1, true) ~= nil,
      "C19. the prefix names the spec and the CAPITALISED context (got '" .. preTxt .. "')")
    -- no reading -> the strip hides rather than showing a stale or empty plaque
    pkg.Models.StatFocus = { ReadLive = function() return nil end }
    W.GearRadarTab.Refresh()
    check(W.GearRadarTab.focusStrip:IsShown() == false,
      "C20. with no reading the strip hides cleanly")
    pkg.Models.StatFocus = saved
    W.GearRadarTab.Refresh()
  end

  -- Clicking a summary tile filters & highlights matching slots (including multi-flag slots),
  -- and clicking the same tile again clears the filter!
  local function shownCardCount()
    local n = 0
    for _, e in ipairs(W.GearRadarTab.rows) do
      if e.card and e.card:IsShown() then n = n + 1 end
    end
    return n
  end
  local allShown = shownCardCount()
  local enchTile = W.GearRadarTab.tiles.enchant
  check(type(enchTile) == "table" and type(enchTile.frame.scripts.OnClick) == "function",
    "C12. Summary tiles wire OnClick filter handlers")
  enchTile.frame.scripts.OnClick(enchTile.frame)
  check(W.GearRadarTab.activeFilter == "enchant", "C13. Clicking NO ENCHANT activates 'enchant' filter")
  local enchShown = shownCardCount()
  check(enchShown == 3, "C14. NO ENCHANT filter shows exact 3 unenchanted slots (incl. multi-flag Cloth Gloves; got "
    .. tostring(enchShown) .. ")")
  check(W.GearRadarTab.subFS:GetText():find("Showing: No enchant (3)", 1, true) ~= nil,
    "C15. Subtitle announces active filter and count (" .. tostring(W.GearRadarTab.subFS:GetText()) .. ")")
  -- Highlight check: matching card border takes the tile's accent colour
  local bc = W.GearRadarTab.rows[1].card.backdropBorderColor or {}
  local ar, ag, ab = T.R("accent")
  check(bc[1] == ar and bc[2] == ag and bc[3] == ab,
    "C16. Filtered cards highlight border in active tile's accent token")
  -- Clicking the same tile again clears the filter back to all slots
  enchTile.frame.scripts.OnClick(enchTile.frame)
  check(W.GearRadarTab.activeFilter == nil and shownCardCount() == allShown,
    "C17. Clicking active tile a second time clears filter back to all " .. tostring(allShown) .. " slots")

  -- Switching back to Upgrades hides Gear Radar cleanly
  W.SelectNav("upgrades")
  check(W._packPage == nil, "C6. Selecting Upgrades clears W._packPage")
  check(W.GearRadarTab.panel:IsShown() == false, "C7. Gear Radar panel hides on leaving to Upgrades")

  -- `/mp status` emits gear radar probe line
  printed = {}
  SlashCmdList.MIGHTIEPACK("status")
  local foundProbe = false
  for _, m in ipairs(printed) do
    if m:find("gear radar:", 1, true) then foundProbe = true break end
  end
  check(foundProbe, "C8. /mp status emits the gear radar probe line")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- D. PHASE 4 PR #3: GEAR RADAR -> FORAGER BRIDGE
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local FG = pkg.Forager
  local FD = pkg.ForagerData
  local T = pkg.Theme
  check(type(GR.CraftingMaterialForSlot) == "function",
    "D1. GR.CraftingMaterialForSlot helper is exposed")

  local weakHead = { slotId = 1, slotKey = "Head", flags = { "empty" } }
  local weakHands = { slotId = 10, slotKey = "Hands", flags = { "wrong_armor" } }
  local outlvlLegs = { slotId = 7, slotKey = "Legs", flags = { "outleveled" } }

  -- D2. Level-band mapping for all 4 armor types + Hunter/Shaman vs Warrior/Paladin Mail split
  local matrix = {
    { armor = "Cloth",   class = "MAGE",    prof = { Tailoring = 250 },      levels = {
      { 10, "Linen Cloth" }, { 25, "Wool Cloth" }, { 35, "Silk Cloth" },
      { 45, "Mageweave Cloth" }, { 58, "Runecloth" },
    } },
    { armor = "Leather", class = "ROGUE",   prof = { Leatherworking = 250 }, levels = {
      { 10, "Light Leather" }, { 25, "Medium Leather" }, { 35, "Heavy Leather" },
      { 45, "Thick Leather" }, { 58, "Rugged Leather" },
    } },
    { armor = "Mail",    class = "HUNTER",  prof = { Leatherworking = 250 }, levels = {
      { 42, "Thick Leather" }, { 55, "Rugged Leather" },
    } },
    { armor = "Mail",    class = "SHAMAN",  prof = { Leatherworking = 250 }, levels = {
      { 42, "Thick Leather" }, { 55, "Rugged Leather" },
    } },
    { armor = "Mail",    class = "WARRIOR", prof = { Blacksmithing = 250 },  levels = {
      { 10, "Copper Ore" }, { 25, "Tin Ore" }, { 35, "Iron Ore" },
    } },
    { armor = "Mail",    class = "PALADIN", prof = { Blacksmithing = 250 },  levels = {
      { 10, "Copper Ore" }, { 25, "Tin Ore" }, { 35, "Iron Ore" },
    } },
    { armor = "Plate",   class = "PALADIN", prof = { Blacksmithing = 250 },  levels = {
      { 42, "Mithril Ore" }, { 58, "Thorium Ore" },
    } },
    { armor = "Plate",   class = "WARRIOR", prof = { Blacksmithing = 250 },  levels = {
      { 42, "Mithril Ore" }, { 58, "Thorium Ore" },
    } },
  }
  for _, case in ipairs(matrix) do
    for _, pair in ipairs(case.levels) do
      local lvl, want = pair[1], pair[2]
      local got = GR.CraftingMaterialForSlot(weakHead, lvl, case.armor, case.class, case.prof)
      check(got == want,
        ("D2. %s %s L%d -> %s (got %s)"):format(case.class, case.armor, lvl, want, tostring(got)))
      check(type(FD) == "table" and type(FD.ByName) == "table" and FD.ByName[got] ~= nil,
        "D2b. Returned material exists in pkg.ForagerData.ByName (" .. tostring(got) .. ")")
      check(type(FG) == "table" and FG.Covered(got) == true,
        "D2c. Returned material is covered by pkg.Forager.Covered (" .. tostring(got) .. ")")
    end
  end

  -- Exact level-band boundaries (19/20, 29/30, 39/40, 49/50) & case-insensitive classToken
  local boundaries = {
    { 19, "Linen Cloth" }, { 20, "Wool Cloth" }, { 29, "Wool Cloth" }, { 30, "Silk Cloth" },
    { 39, "Silk Cloth" }, { 40, "Mageweave Cloth" }, { 49, "Mageweave Cloth" }, { 50, "Runecloth" },
  }
  for _, b in ipairs(boundaries) do
    local got = GR.CraftingMaterialForSlot(weakHead, b[1], "Cloth", "MAGE", { Tailoring = 300 })
    check(got == b[2], ("D2d. Cloth boundary L%d -> %s (got %s)"):format(b[1], b[2], tostring(got)))
  end
  check(GR.CraftingMaterialForSlot(weakHead, 45, "Mail", "hunter", { Leatherworking = 250 }) == "Thick Leather",
    "D2e. Case-insensitive classToken ('hunter') still routes Mail to Leatherworking")

  -- Wrong crafting profession for class/armor returns nil
  check(GR.CraftingMaterialForSlot(weakHead, 45, "Mail", "HUNTER", { Blacksmithing = 250 }) == nil,
    "D3. Hunter L45 Mail does NOT recommend Ore for Blacksmithing-only")
  check(GR.CraftingMaterialForSlot(weakHead, 45, "Mail", "SHAMAN", { Blacksmithing = 250 }) == nil,
    "D4. Shaman L45 Mail does NOT recommend Ore for Blacksmithing-only")
  check(GR.CraftingMaterialForSlot(weakHead, 25, "Mail", "WARRIOR", { Leatherworking = 250 }) == nil,
    "D5. Warrior L25 Mail does NOT recommend Leather for Leatherworking-only")
  check(GR.CraftingMaterialForSlot(weakHead, 45, "Plate", "PALADIN", { Herbalism = 200, Mining = 200 }) == nil,
    "D6. Paladin Plate without Blacksmithing returns nil (Mining alone cannot craft armor)")
  check(GR.CraftingMaterialForSlot(weakHands, 35, "Cloth", "MAGE", { Herbalism = 200 }) == nil,
    "D7. Mage Cloth without Tailoring returns nil")

  -- Negative slot & module gates
  check(GR.CraftingMaterialForSlot({ slotId = 5, slotKey = "Chest", flags = {} }, 42, "Plate", "PALADIN", { Blacksmithing = 250 }) == nil,
    "D8. Clean armor slot returns nil")
  check(GR.CraftingMaterialForSlot({ slotId = 5, slotKey = "Chest", flags = { "no_enchant" } }, 42, "Plate", "PALADIN", { Blacksmithing = 250 }) == nil,
    "D9. Unenchanted-only armor slot returns nil")
  for _, nonArmor in ipairs({
    { slotId = 15, slotKey = "Back",     flags = { "empty" } },
    { slotId = 2,  slotKey = "Neck",     flags = { "empty" } },
    { slotId = 11, slotKey = "Finger1",  flags = { "outleveled" } },
    { slotId = 13, slotKey = "Trinket1", flags = { "empty" } },
    { slotId = 16, slotKey = "MainHand", flags = { "outleveled" } },
    { slotId = 17, slotKey = "OffHand",  flags = { "empty" } },
    { slotId = 18, slotKey = "Ranged",   flags = { "empty" } },
  }) do
    check(GR.CraftingMaterialForSlot(nonArmor, 42, "Plate", "PALADIN", { Blacksmithing = 250 }) == nil,
      "D10. Non-armor slot " .. nonArmor.slotKey .. " returns nil")
  end
  check(GR.CraftingMaterialForSlot(outlvlLegs, 42, "Plate", "PALADIN", { Blacksmithing = 250 }) == "Mithril Ore",
    "D11. Outleveled armor slot qualifies and returns Mithril Ore")

  MightiePackDB.modules.Forager = false
  check(GR.CraftingMaterialForSlot(weakHead, 42, "Plate", "PALADIN", { Blacksmithing = 250 }) == nil,
    "D12. Disabled Forager module returns nil")
  MightiePackDB.modules.Forager = true

  -- D13. UI "Farm <Material>" button, click -> OpenLookup, auto-scroll, and Theme.Button
  FG._profs = { Blacksmithing = 225, Mining = 225 }
  local bridgeAudit = GR.Audit({
    level = 42,
    classToken = "PALADIN",
    slots = {
      [2]  = { name = "Neck",  ilvl = 40, quality = 2, subType = "Miscellaneous" },
      [3]  = { name = "Shld",  ilvl = 40, quality = 2, subType = "Plate" },
      [15] = { name = "Cloak", ilvl = 40, quality = 2, subType = "Cloth", enchantId = 100 },
      [5]  = { name = "Plate Chest", ilvl = 42, quality = 3, subType = "Plate", enchantId = 0 },
      [9]  = { name = "Plate Wrist", ilvl = 41, quality = 2, subType = "Plate", enchantId = 100 },
      [10] = { name = "Gemmed Gloves", ilvl = 36, quality = 2, subType = "Cloth", enchantId = 0 },
      [6]  = { name = "Plate Belt",  ilvl = 41, quality = 2, subType = "Plate" },
      [7]  = { name = "Plate Legs",  ilvl = 42, quality = 3, subType = "Plate" },
      [8]  = { name = "Plate Boots", ilvl = 42, quality = 2, subType = "Plate", enchantId = 100 },
      [11] = { name = "Old Ring",    ilvl = 24, quality = 2, subType = "Miscellaneous" },
      [12] = { name = "Good Ring",   ilvl = 40, quality = 2, subType = "Miscellaneous" },
      [13] = { name = "Trinket A",   ilvl = 40, quality = 3, subType = "Miscellaneous" },
      [14] = { name = "Trinket B",   ilvl = 40, quality = 3, subType = "Miscellaneous" },
      [16] = { name = "Big Hammer",  ilvl = 42, quality = 3, subType = "Two-Handed Maces", equipLoc = "INVTYPE_2HWEAPON", enchantId = 250 },
    },
  })
  W.SelectNav("radar")
  W.GearRadarTab.Refresh(bridgeAudit)

  local bySlot = {}
  for _, e in ipairs(W.GearRadarTab.rows) do
    if e.row and e.card and e.card:IsShown() then
      bySlot[e.row.slotKey] = e
    end
  end
  local headEntry = bySlot.Head
  local handsEntry = bySlot.Hands
  local ringEntry = bySlot.Finger1
  local chestEntry = bySlot.Chest
  local legsEntry = bySlot.Legs

  check(headEntry and headEntry.farmBtn and headEntry.farmBtn:IsShown()
      and headEntry.farmBtn:GetText() == "Farm Mithril Ore",
    "D13. Empty Head row shows 'Farm Mithril Ore' button (got "
      .. tostring(headEntry and headEntry.farmBtn and headEntry.farmBtn:GetText()) .. ")")
  check(handsEntry and handsEntry.farmBtn and handsEntry.farmBtn:IsShown()
      and handsEntry.farmBtn:GetText() == "Farm Mithril Ore",
    "D14. Wrong-armor Hands row shows 'Farm Mithril Ore' button")
  check(ringEntry and ringEntry.farmBtn and not ringEntry.farmBtn:IsShown(),
    "D15. Outleveled Ring (non-armor) hides farm button")
  check(chestEntry and chestEntry.farmBtn and not chestEntry.farmBtn:IsShown(),
    "D16. Unenchanted-only Plate Chest hides farm button")
  check(legsEntry and legsEntry.farmBtn and not legsEntry.farmBtn:IsShown(),
    "D17. Clean Plate Legs hides farm button")

  -- D18. Non-overlapping geometry on a shown card with farmBtn visible
  local cardR   = C.Rect(headEntry.card)
  local btnR    = C.Rect(headEntry.farmBtn)
  local nameR   = C.Rect(headEntry.name)
  local detailR = C.Rect(headEntry.detail)
  local slotR   = C.Rect(headEntry.slot)
  local tagR    = C.Rect(headEntry.tag)
  check(cardR.width > 0 and cardR.height > 0
      and btnR.width > 0 and btnR.height > 0
      and nameR.width > 0 and nameR.height > 0
      and detailR.width > 0 and detailR.height > 0
      and slotR.width > 0 and slotR.height > 0
      and tagR.width > 0 and tagR.height > 0,
    ("D18. All card rects have real size (btn=%.0fx%.0f, name=%.0fx%.0f, detail=%.0fx%.0f, slot=%.0fx%.0f, tag=%.0fx%.0f)")
      :format(btnR.width, btnR.height, nameR.width, nameR.height, detailR.width, detailR.height, slotR.width, slotR.height, tagR.width, tagR.height))
  check(btnR.left >= cardR.left and btnR.right <= cardR.right
      and btnR.top <= cardR.top and btnR.bottom >= cardR.bottom,
    ("D19. Farm button sits strictly inside card bounds (btn=[%.0f..%.0f, %.0f..%.0f], card=[%.0f..%.0f, %.0f..%.0f])")
      :format(btnR.left, btnR.right, btnR.top, btnR.bottom, cardR.left, cardR.right, cardR.top, cardR.bottom))
  check(nameR.right <= btnR.left and detailR.right <= btnR.left,
    ("D20. Left name/detail text never overlaps farm button (nameR=%.0f, detailR=%.0f, btnL=%.0f)")
      :format(nameR.right, detailR.right, btnR.left))
  check(btnR.right <= slotR.left and btnR.right <= tagR.left,
    ("D21. Farm button never overlaps right slot/tag labels (btnR=%.0f, slotL=%.0f, tagL=%.0f)")
      :format(btnR.right, slotR.left, tagR.left))

  -- D22. Clicking the farm button opens Forager -> Lookup on Mithril Ore
  local clickFn = headEntry.farmBtn:GetScript("OnClick")
  check(type(clickFn) == "function", "D22. Farm button wires OnClick handler")
  clickFn(headEntry.farmBtn)
  check(W.current == "forager", "D23. Clicking Farm Mithril Ore switches window to Forager tab")
  check(FG.SelectedMaterial() == "Mithril Ore", "D24. Forager selects Mithril Ore")
  check(type(W.ForagerTab.widgets) == "table"
      and type(W.ForagerTab.widgets.bandName) == "table"
      and W.ForagerTab.widgets.bandName:GetText() == "Mithril Ore",
    "D25. Forager answer header band displays Mithril Ore")

  -- D26. Forager pinButton ("Show on map") uses Theme.Button crimson-wax action fill
  local pb = W.ForagerTab.widgets.pinButton
  local cr, cg, cb = T.R("crimsonBg")
  local pbc = type(pb) == "table" and pb.backdropColor or {}
  check(pbc[1] == cr and pbc[2] == cg and pbc[3] == cb,
    "D26. Forager 'Show on map' button uses Theme.Button crimsonBg token")

  -- D27. Forager OpenLookup auto-scrolls the left material list when target is below viewport
  FG._profs = { Herbalism = 200 }
  FG.OpenLookup("Rugged Hide")
  local scrollY = W.ForagerTab.widgets.scroll:GetVerticalScroll()
  check(type(scrollY) == "number" and scrollY > 0,
    "D27. OpenLookup auto-scrolls left material list to off-screen target (scrollY=" .. tostring(scrollY) .. ")")

  -- D28. Disabling Forager hides every farm button on Gear Radar
  FG._profs = { Blacksmithing = 225 }
  W.SelectNav("radar")
  MightiePackDB.modules.Forager = false
  W.GearRadarTab.Refresh(bridgeAudit)
  local anyFarmShown = false
  for _, e in ipairs(W.GearRadarTab.rows) do
    if e.farmBtn and e.farmBtn:IsShown() then anyFarmShown = true end
  end
  check(not anyFarmShown, "D28. Disabling Forager hides all farm buttons on Gear Radar")
  MightiePackDB.modules.Forager = true
  W.GearRadarTab.Refresh(bridgeAudit)
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- E. ROW POOL GROWTH & SCROLL PRESERVATION (audit V5)
-- ═══════════════════════════════════════════════════════════════════════════════
do
  W.SelectNav("radar")
  W.GearRadarTab.activeFilter = nil
  local function fixtureReport(n)
    local slots = {}
    for i = 1, n do
      slots[i] = {
        name = "Fixture Item " .. i, slotLabel = "Slot " .. i,
        detail = "fixture", severity = "ok", ilvl = 10, slotId = i,
      }
    end
    return {
      slots = slots, level = 40, avgIlvl = 10.5,
      emptyCount = 0, wrongArmorCount = 0, outleveledCount = 0,
      unenchantedCount = 0, cleanCount = n,
    }
  end
  local function shownRows()
    local n = 0
    for _, e in ipairs(W.GearRadarTab.rows) do
      if e.card and e.card:IsShown() then n = n + 1 end
    end
    return n
  end

  -- A list longer than the original 17-row pool renders in full: the
  -- pool grows to the list instead of silently clipping its tail.
  W.GearRadarTab.Refresh(fixtureReport(20))
  check(#W.GearRadarTab.rows >= 20,
    ("E1. The row pool grows past 17 for a 20-row list (got %d)"):format(#W.GearRadarTab.rows))
  check(shownRows() == 20,
    ("E2. All 20 rows render; the tail is not clipped (got %d)"):format(shownRows()))
  local tail = W.GearRadarTab.rows[20]
  check(type(tail) == "table" and tail.row ~= nil
      and tail.row.name == "Fixture Item 20",
    "E3. The 20th row carries the 20th item")

  -- Scroll position survives a repaint of the same list, and clamps
  -- when a shorter list shrinks the scrollable range.
  local sf = W.GearRadarTab.scrollFrame
  check(type(sf) == "table", "E4. GearRadarTab exposes its scroll frame")
  if type(sf) == "table" then
    local lastScroll = nil
    local origSet = sf.SetVerticalScroll
    sf.SetVerticalScroll = function(_, v) lastScroll = v end
    local wheel = sf:GetScript("OnMouseWheel")
    check(type(wheel) == "function", "E5. The scroll frame wires OnMouseWheel")
    if type(wheel) == "function" then wheel(sf, -3) end
    check(type(lastScroll) == "number" and lastScroll > 0,
      ("E6. Wheeling down scrolls the list (got %s)"):format(tostring(lastScroll)))
    local kept = lastScroll
    W.GearRadarTab.Refresh(fixtureReport(20))
    check(lastScroll == kept,
      ("E7. A repaint preserves the scroll position (was %s, now %s)")
        :format(tostring(kept), tostring(lastScroll)))
    W.GearRadarTab.Refresh(fixtureReport(3))
    check(lastScroll == 0,
      ("E8. A shorter list clamps the scroll to the new range (got %s)"):format(tostring(lastScroll)))
    sf.SetVerticalScroll = origSet
  end

  -- The more-below cue at tab level (audit A-18): shown for a list
  -- longer than the viewport, hidden when everything fits.
  local function cueShown()
    local sl = W.GearRadarTab.scrollList
    if type(sl) ~= "table" or type(sl.cue) ~= "table" then return nil end
    for _, c in ipairs(sl.cue.children or {}) do
      if c.kind == "Texture" or c._kind == "Texture" then
        return c:IsShown()
      end
    end
    return nil
  end
  W.GearRadarTab.Refresh(fixtureReport(20))
  check(cueShown() == true, "E9. The cue shows for a 20-row list")
  W.GearRadarTab.Refresh(fixtureReport(3))
  check(cueShown() == false, "E10. The cue hides when the list fits")

  -- The cue's gutter (the owner's v0.4.8-beta test: the cue drew over
  -- the cards' right edge, "in the way"). The cards and the scroll
  -- content end one gutter short of the scroll frame's right edge, so
  -- the cue's strip is the cards' neighbour, never their overlay.
  W.GearRadarTab.Refresh(fixtureReport(20))
  local slG = W.GearRadarTab.scrollList
  local trackG = nil
  if type(slG) == "table" and type(slG.cue) == "table" then
    for _, c in ipairs(slG.cue.children or {}) do
      if c.kind == "Texture" or c._kind == "Texture" then trackG = c break end
    end
  end
  local cardG = nil
  for _, e in ipairs(W.GearRadarTab.rows) do
    if e.card and e.card:IsShown() then cardG = e.card break end
  end
  check(type(trackG) == "table" and type(cardG) == "table",
    "E11. The gutter legs have a cue track and a shown card to measure")
  if type(trackG) == "table" and type(cardG) == "table" then
    local cr, tr, fr = C.Rect(cardG), C.Rect(trackG), C.Rect(slG.frame)
    check(cr.right <= tr.left,
      ("E11. A card ends before the cue's strip begins (card right %.0f, cue left %.0f)")
        :format(cr.right, tr.left))
    check(math.abs((fr.right - cr.right) - (pkg.Theme.size.scrollCueGutter or -1)) < 0.5,
      ("E12. The reserved strip is exactly the gutter token (%.0f, expected %.0f)")
        :format(fr.right - cr.right, pkg.Theme.size.scrollCueGutter or -1))
    check(math.abs(C.Rect(slG.child).width - cr.width) < 0.5,
      "E13. The scroll content is sized to the guttered card width")
  end

  -- B4-32 (A11): a nil report after a populated report resets maxScroll / range to 0.
  W.GearRadarTab.Refresh(fixtureReport(20))
  check(W.GearRadarTab.scrollList.max > 0,
    "E14a. Populated 20-row report leaves scroll range > 0 (got "
      .. tostring(W.GearRadarTab.scrollList.max) .. ")")
  local origScan = GR.Scan
  GR.Scan = function() return nil end
  local okNil = W.GearRadarTab.Refresh()
  GR.Scan = origScan
  check(okNil == false, "E14b. Refresh with nil report returns false")
  check(W.GearRadarTab.scrollList.max == 0,
    "E14c. Nil report after populated report resets scrollList max/range to 0 (got "
      .. tostring(W.GearRadarTab.scrollList.max) .. ")")
  check(cueShown() == false, "E14d. Cue hides when nil report resets range to 0")
end

if failed == 0 then
  print(string.format("gear_radar_spec: %d check(s), 0 failed", checks))
  print("gear_radar_spec: ok")
else
  print(string.format("gear_radar_spec: %d of %d check(s) failed", failed, checks))
  os.exit(1)
end
