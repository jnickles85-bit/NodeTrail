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
  if t ~= "" and not t:match("^##") then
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
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- C. WINDOW INTEGRATION, /mp radar & /mp status PROBE
-- ═══════════════════════════════════════════════════════════════════════════════
do
  check(#W.TABS == 3, "C1. Outer W.TABS stays at 3 (touchstone, forager, settings)")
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

if failed == 0 then
  print(string.format("gear_radar_spec: %d check(s), 0 failed", checks))
  print("gear_radar_spec: ok")
else
  print(string.format("gear_radar_spec: %d of %d check(s) failed", failed, checks))
  os.exit(1)
end
