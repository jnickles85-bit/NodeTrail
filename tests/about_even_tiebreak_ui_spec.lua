-- about_even_tiebreak_ui_spec.lua — Task 3 specs for Tooltip, Upgrades Tab,
-- and UI surfaces (ChestAdvisor.lua, UpgradesTab.lua).
--
-- Run from the repo root:
--   C:\Users\Player\tools\lua51\lua5.1.exe tests\about_even_tiebreak_ui_spec.lua

local here = (arg and arg[0] or "tests/about_even_tiebreak_ui_spec.lua"):match("^(.*)[/\\][^/\\]*$") or "."
local root = here:gsub("[/\\]tests$", "")
if root == "tests" then root = "." end

local failed, checks = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

local function eq(actual, expected, msg)
  checks = checks + 1
  if actual ~= expected then
    failed = failed + 1
    io.stderr:write(string.format("FAIL: %s (expected=%q actual=%q)\n",
      tostring(msg), tostring(expected), tostring(actual)))
  end
end

local function rgbEq(c, r, g, b)
  return type(c) == "table"
    and math.abs((c[1] or -1) - r) < 1e-6
    and math.abs((c[2] or -1) - g) < 1e-6
    and math.abs((c[3] or -1) - b) < 1e-6
end

local EMDASH = "\226\128\148"
local MINUS = "\226\136\146"
local MIDDOT = "\194\183"
local PLUSMINUS = "\194\177"

local wc = dofile(root .. "/tests/support/wowclient.lua")
wc.Install({ width = 1920, height = 1080 })
tinsert = table.insert
tremove = table.remove
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
MightiePackDB = { modules = { Touchstone = true }, seen = { firstRun = true }, bugCount = 0 }
StatForgeDB = { ui = { scale = 1 }, firstUse = false }
ChestAdvisorDB = { gearFor = "auto", context = "dungeon", role = {}, tooltip = { detail = "full" } }
DEFAULT_CHAT_FRAME = { AddMessage = function() end }
InCombatLockdown = function() return false end
UnitAffectingCombat = function() return false end
TooltipDataProcessor = { AddTooltipPostCall = function() end }
Enum = { TooltipDataType = { Item = 0 } }
CreateColor = function(r, g, b) return { GetRGB = function() return r, g, b end } end
function GetInventoryItemID() return nil end
function UnitClass(unit) if unit == "player" then return "Druid", "DRUID", 11 end end
function UnitLevel(unit) if unit == "player" then return 26 end end
function UnitName(unit) if unit == "player" then return "RestoTester" end end
C_Item = {
  GetItemInfoInstant = function(id) return id, "Item " .. tostring(id), nil, "INVTYPE_WAIST", 0, 14, 2 end,
  GetItemInfo = function() return nil end,
  GetItemIconByID = function(id) return "Interface\\Icons\\INV_Belt_" .. tostring(id) end,
  GetItemStats = function() return {} end,
}
C_PlayerInfo = { CanUseItem = function() return true end }
C_TooltipInfo = { GetHyperlink = function() return nil end }

local pkg = {}
_G.MightiePack = pkg
local function loadRel(rel)
  if not rel:match("%.lua$") then return end -- harness: skip non-.lua TOC entries (client loads .xml)
  local chunk, err = loadfile(root .. "/MightiePack/" .. rel)
  check(chunk ~= nil, "loadfile " .. rel .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. rel .. ": " .. tostring(e))
end

local toc = assert(io.open(root .. "/MightiePack/MightiePack.toc", "r"))
local tocText = toc:read("*a")
toc:close()
for line in tocText:gmatch("[^\r\n]+") do
  local t = line:gsub("^%s+", ""):gsub("%s+$", "")
  if t ~= "" and not t:match("^##") then loadRel(t) end
end
check(pcall(pkg.EnableModules), "enabled modules start")

local W = pkg.Window
local SF = rawget(_G, "StatForge")
local CA = rawget(_G, "ChestAdvisor")
local V = rawget(_G, "Verdict")
local T = rawget(_G, "MightiePackTheme")
local TB = pkg.Models and pkg.Models.TieBreak
local UI = CA and CA.tooltipUI
local GearAPI = rawget(_G, "GearAPI")

check(type(CA) == "table" and type(V) == "table" and type(TB) == "table"
  and type(UI) == "table" and type(T) == "table" and type(GearAPI) == "table",
  "core stack loaded (CA, Verdict, TieBreak, tooltipUI, Theme, GearAPI)")

local function plain(text)
  return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

local FORBIDDEN = { "trade-off", "tradeoff", "sidegrade", "downgrade", "no change", "your call" }
local LEAD_WORDS = { "Trade-off", "Sidegrade", "Upgrade", "Not an upgrade", "No change", "Downgrade" }
local function assertCleanCopy(label, text)
  local low = tostring(text):lower()
  for _, w in ipairs(FORBIDDEN) do
    check(low:find(w, 1, true) == nil, label .. ": forbidden word '" .. w .. "' in: " .. tostring(text))
  end
end

-- Helper to construct canonical tieBreak payloads via TieBreak.lua (no hand-built mocks)
local function makeAcceptanceForwardTB()
  return TB.resolveSingleTrack({
    margin = 0.009,
    band = 0.015,
    axisLabel = "healing",
    candName = "Belt of Arugal",
    wornName = "Scaled Leather Belt of the Owl",
    candStats = { Intellect = 10, Spirit = 3, Stamina = 3 },
    eqStats = { Intellect = 6, Spirit = 6, Armor = 48 },
  })
end

local function makeAcceptanceReversedTB()
  return TB.resolveSingleTrack({
    margin = -0.009,
    band = 0.015,
    axisLabel = "healing",
    candName = "Scaled Leather Belt of the Owl",
    wornName = "Belt of Arugal",
    candStats = { Intellect = 6, Spirit = 6, Armor = 48 },
    eqStats = { Intellect = 10, Spirit = 3, Stamina = 3 },
  })
end

-- ═══════════════════════════════════════════════════════════════════════════
-- 1. Acceptance example rendered through ChestAdvisor.tooltipLines
-- ═══════════════════════════════════════════════════════════════════════════
do
  ChestAdvisorDB.tooltip = { detail = "full" }
  local fwdTB = makeAcceptanceForwardTB()
  local fwdRow = {
    verdict = "NOT_UPGRADE",
    reason = "about even (healing +0.9% " .. MIDDOT .. " band " .. PLUSMINUS .. "1.5%)",
    tieBreak = fwdTB,
  }
  local fwdLines = CA.tooltipLines(fwdRow)
  check(type(fwdLines) == "table" and #fwdLines == 1,
    "1. forward acceptance renders exactly 1 line (modeled_lean adds no detail line, got "
      .. tostring(type(fwdLines) == "table" and #fwdLines) .. ")")
  if type(fwdLines) == "table" and fwdLines[1] then
    local wantFwd = "About even " .. EMDASH .. " lean: Belt of Arugal (healing +0.9% "
      .. MIDDOT .. " band " .. PLUSMINUS .. "1.5%)"
    eq(plain(fwdLines[1].text), wantFwd, "1. forward acceptance headline")
    eq(fwdLines[1].colour, "amber", "1. forward acceptance colour is amber")
    check(plain(fwdLines[1].text):find("Not an upgrade", 1, true) == nil,
      "1. forward acceptance drops 'Not an upgrade' prefix")
    assertCleanCopy("1. forward acceptance", plain(fwdLines[1].text))
  end

  local revTB = makeAcceptanceReversedTB()
  local revRow = {
    verdict = "NOT_UPGRADE",
    reason = "about even (healing " .. MINUS .. "0.9% " .. MIDDOT .. " band " .. PLUSMINUS .. "1.5%)",
    tieBreak = revTB,
  }
  local revLines = CA.tooltipLines(revRow)
  check(type(revLines) == "table" and #revLines == 1,
    "1. reversed acceptance renders exactly 1 line")
  if type(revLines) == "table" and revLines[1] then
    local wantRev = "About even " .. EMDASH .. " keep Belt of Arugal (healing " .. MINUS
      .. "0.9% " .. MIDDOT .. " band " .. PLUSMINUS .. "1.5%)"
    eq(plain(revLines[1].text), wantRev, "1. reversed acceptance headline")
    eq(revLines[1].colour, "amber", "1. reversed acceptance colour is amber")
    check(plain(revLines[1].text):find("Not an upgrade", 1, true) == nil,
      "1. reversed acceptance drops 'Not an upgrade' prefix")
    assertCleanCopy("1. reversed acceptance", plain(revLines[1].text))
  end

  -- Fallback: row carrying tieBreak only on row.judgement.tieBreak
  local nestedLines = CA.tooltipLines({
    verdict = "NOT_UPGRADE",
    reason = "about even",
    judgement = { tieBreak = fwdTB },
  })
  check(type(nestedLines) == "table" and #nestedLines == 1
    and nestedLines[1].colour == "amber"
    and plain(nestedLines[1].text):find("About even " .. EMDASH .. " lean: Belt of Arugal", 1, true) == 1,
    "1. tooltipLines reads row.judgement.tieBreak fallback")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- 2. Bag arrow & GearAPI guard + Upgrades-only suppression
-- ═══════════════════════════════════════════════════════════════════════════
do
  local link = "|cff1eff00|Hitem:6392:0:0:0:0:0:0:0|h[Belt of Arugal]|h|r"
  local fwdTB = makeAcceptanceForwardTB()
  CA._judged = true
  CA._judgements = CA._judgements or {}
  CA._judgements[link] = {
    verdict = "NOT_UPGRADE",
    reason = "about even",
    tieBreak = fwdTB,
    __epoch = CA._judgeEpoch,
  }
  eq(CA._isUpgrade(link), false, "2. _isUpgrade(link) stays false on tie-broken candidate-win row")
  eq(CA._markKind(link), nil, "2. _markKind(link) stays nil (no bag arrow in v1)")
  eq(GearAPI.IsUpgrade(link), false, "2. GearAPI.IsUpgrade(link) stays false")
  local gain = GearAPI.GetGain(link)
  check(type(gain) == "table" and gain.verdict == "NOT_UPGRADE" and gain.word == "About even",
    "2. GearAPI.GetGain keeps NOT_UPGRADE token and reports word 'About even'")
  CA._judgements[link] = nil

  -- Upgrades-only setting suppresses tie-broken NOT_UPGRADE rows
  ChestAdvisorDB.tooltip = { detail = "upgrades" }
  local suppressed = CA.tooltipLines({ verdict = "NOT_UPGRADE", reason = "about even", tieBreak = fwdTB })
  eq(suppressed, nil, "2. Upgrades-only mode suppresses tie-broken NOT_UPGRADE row")
  ChestAdvisorDB.tooltip = { detail = "full" }
end

-- ═══════════════════════════════════════════════════════════════════════════
-- 3. Non-modeled_lean rungs (priority_stat detail line + Compact/Shift gating)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local prioTB = TB.resolveSingleTrack({
    margin = 0.001,
    band = 0.015,
    axisLabel = "healing",
    candName = "Belt of Arugal",
    wornName = "Scaled Leather Belt of the Owl",
    candStats = { Healing = 18, Intellect = 6 },
    eqStats = { Healing = 12, Intellect = 6 },
    spec = { class = "DRUID", weightsKey = "resto", role = "healer", level = 26, context = "dungeon" },
  })
  eq(prioTB.rung, "priority_stat", "3. fixture lands on priority_stat rung")
  local row = { verdict = "NOT_UPGRADE", reason = "about even", tieBreak = prioTB }

  ChestAdvisorDB.tooltip = { detail = "full" }
  local lines = CA.tooltipLines(row)
  check(type(lines) == "table" and #lines == 2,
    "3. priority_stat with showDetail=true renders headline + 1 detail line (got "
      .. tostring(type(lines) == "table" and #lines) .. ")")
  if type(lines) == "table" and #lines >= 2 then
    eq(lines[1].colour, "amber", "3. priority_stat headline colour is amber")
    eq(lines[2].colour, "grey", "3. priority_stat detail colour is grey")
    eq(plain(lines[2].text), "tie-break: Belt of Arugal (wins on Healing Power, priority #2)",
      "3. priority_stat detail line exact text")
    assertCleanCopy("3. priority_stat detail", plain(lines[2].text))
  end

  -- Compact mode hides detail without Shift, shows it with Shift
  ChestAdvisorDB.tooltip = { detail = "compact" }
  local savedShift = IsShiftKeyDown
  IsShiftKeyDown = function() return false end
  local compactLines = CA.tooltipLines(row)
  check(type(compactLines) == "table" and #compactLines == 1,
    "3. compact without Shift hides tie-break detail line")
  IsShiftKeyDown = function() return true end
  local shiftLines = CA.tooltipLines(row)
  check(type(shiftLines) == "table" and #shiftLines == 2,
    "3. compact with Shift shows tie-break detail line")
  IsShiftKeyDown = savedShift
  ChestAdvisorDB.tooltip = { detail = "full" }
end

-- ═══════════════════════════════════════════════════════════════════════════
-- 4. Unmeasured leg caveat on losing item
-- ═══════════════════════════════════════════════════════════════════════════
do
  local cavTB = TB.resolveSingleTrack({
    margin = 0.009,
    band = 0.015,
    axisLabel = "healing",
    candName = "Belt of Arugal",
    wornName = "Scaled Leather Belt of the Owl",
    candStats = { Intellect = 10, Spirit = 3 },
    eqStats = { Intellect = 6, Spirit = 8 },
    ignored = { "Spirit" },
  })
  check(cavTB.basis.measuredOnly == true, "4. fixture marks measuredOnly")
  local lines = CA.tooltipLines({ verdict = "NOT_UPGRADE", reason = "about even", tieBreak = cavTB })
  check(type(lines) == "table" and #lines == 2,
    "4. unmeasured leg on losing item adds grey caveat line (got "
      .. tostring(type(lines) == "table" and #lines) .. ")")
  if type(lines) == "table" and #lines >= 2 then
    eq(lines[2].colour, "grey", "4. caveat line colour is grey")
    eq(plain(lines[2].text),
      "measured stats only " .. EMDASH .. " Scaled Leather Belt of the Owl has unmeasured Spirit",
      "4. caveat line exact text")
  end
end

-- ═══════════════════════════════════════════════════════════════════════════
-- 5. Calibration nudge tail on headline
-- ═══════════════════════════════════════════════════════════════════════════
do
  local calTB = TB.resolveSingleTrack({
    margin = 0.009,
    band = 0.015,
    bandSource = "Int->Crit slope unmeasured",
    axisLabel = "healing",
    candName = "Belt of Arugal",
    wornName = "Scaled Leather Belt of the Owl",
    candStats = { Intellect = 10 },
    eqStats = { Intellect = 6 },
    totals = { level = 26 },
  })
  check(type(calTB.calibrationNudge) == "table" and calTB.calibrationNudge.primaryLeg == "Int->Crit",
    "5. fixture produces Int->Crit calibration nudge")
  local lines = CA.tooltipLines({ verdict = "NOT_UPGRADE", reason = "about even", tieBreak = calTB })
  check(type(lines) == "table" and #lines == 1, "5. calibration nudge rides headline")
  if type(lines) == "table" and lines[1] then
    local text = plain(lines[1].text)
    check(text:find(" " .. MIDDOT .. " Calibrate Int->Crit to confirm", 1, true) ~= nil,
      "5. headline appends ' · Calibrate Int->Crit to confirm' (got: " .. text .. ")")
    eq(lines[1].colour, "amber", "5. calibrated nudge headline stays amber")
  end
end

-- ═══════════════════════════════════════════════════════════════════════════
-- 6. Order-path tiebreak_stamina / tiebreak_incumbent renders cleanly
-- ═══════════════════════════════════════════════════════════════════════════
do
  local decSta, tbSta = TB.resolveOrderTie({ Stamina = 10 }, { Stamina = 5 }, "Band A", "Band B")
  eq(decSta, "tiebreak_stamina", "6. order tie stamina decidedBy")
  local rowSta = {
    verdict = "NOT_UPGRADE",
    reason = "about even",
    decidedBy = decSta,
    profile = "Protection",
    tieBreak = tbSta,
  }
  eq(UI.weighted(rowSta), nil, "6. TOOLTIP_UI.weighted ignores tiebreak_stamina")
  local linesSta = CA.tooltipLines(rowSta)
  check(type(linesSta) == "table" and #linesSta == 2,
    "6. order-path tiebreak_stamina renders headline + stamina detail line")
  if type(linesSta) == "table" and #linesSta >= 2 then
    local joined = plain(linesSta[1].text) .. "\n" .. plain(linesSta[2].text)
    check(joined:find("tiebreak_stamina", 1, true) == nil,
      "6. no raw 'tiebreak_stamina' printed: " .. joined)
    check(joined:find("decided by", 1, true) == nil,
      "6. no raw 'decided by' printed: " .. joined)
    eq(linesSta[1].colour, "amber", "6. tiebreak_stamina headline is amber")
    eq(plain(linesSta[1].text), "About even " .. EMDASH .. " lean: Band A",
      "6. tiebreak_stamina headline")
    eq(plain(linesSta[2].text), "tie-break: Band A (wins on Stamina)",
      "6. tiebreak_stamina detail")
  end

  local decInc, tbInc = TB.resolveOrderTie({ Stamina = 5 }, { Stamina = 5 }, "Band A", "Band B")
  eq(decInc, "tiebreak_incumbent", "6. order tie incumbent decidedBy")
  local rowInc = {
    verdict = "NOT_UPGRADE",
    reason = "about even",
    decidedBy = decInc,
    profile = "Protection",
    tieBreak = tbInc,
  }
  eq(UI.weighted(rowInc), nil, "6. TOOLTIP_UI.weighted ignores tiebreak_incumbent")
  local linesInc = CA.tooltipLines(rowInc)
  check(type(linesInc) == "table" and #linesInc == 2,
    "6. order-path tiebreak_incumbent renders headline + incumbent detail line")
  if type(linesInc) == "table" and #linesInc >= 2 then
    local joined = plain(linesInc[1].text) .. "\n" .. plain(linesInc[2].text)
    check(joined:find("tiebreak_incumbent", 1, true) == nil,
      "6. no raw 'tiebreak_incumbent' printed: " .. joined)
    eq(linesInc[1].colour, "amber", "6. tiebreak_incumbent headline is amber")
    eq(plain(linesInc[1].text), "About even " .. EMDASH .. " keep Band B",
      "6. tiebreak_incumbent headline")
    eq(plain(linesInc[2].text), "tie-break: Band B (incumbent kept)",
      "6. tiebreak_incumbent detail")
  end

  -- Even without a tieBreak table, decidedBy = tiebreak_incumbent never prints raw token
  eq(UI.weighted({ verdict = "NOT_UPGRADE", decidedBy = "tiebreak_incumbent" }), nil,
    "6. TOOLTIP_UI.weighted returns nil for bare tiebreak_incumbent")
  local bareHead = UI.rowText({ verdict = "NOT_UPGRADE", decidedBy = "tiebreak_incumbent" })
  check(bareHead == nil or tostring(bareHead):find("tiebreak_incumbent", 1, true) == nil,
    "6. TOOLTIP_UI.rowText never prints raw tiebreak_incumbent")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- 7. TOOLTIP_UI.wordFor & TOOLTIP_UI.rowText (S4 compliance)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local fwdTB = makeAcceptanceForwardTB()
  eq(UI.wordFor({ verdict = "NOT_UPGRADE", tieBreak = fwdTB }), "About even",
    "7. wordFor returns 'About even' on tie-broken NOT_UPGRADE row")
  eq(UI.wordFor({ verdict = "NOT_UPGRADE", judgement = { tieBreak = fwdTB } }), "About even",
    "7. wordFor returns 'About even' on row.judgement.tieBreak")
  eq(UI.wordFor({ verdict = "NOT_UPGRADE" }), "Not an upgrade",
    "7. wordFor returns 'Not an upgrade' on ordinary NOT_UPGRADE row")
  eq(UI.wordFor({ verdict = "UPGRADE", tieBreak = fwdTB }), "Upgrade",
    "7. wordFor ignores tieBreak if verdict is UPGRADE")

  -- TOOLTIP_UI.words stays closed at 5 keys (S4 invariant)
  local nWords = 0
  for _ in pairs(UI.words) do nWords = nWords + 1 end
  eq(nWords, 5, "7. TOOLTIP_UI.words still has exactly 5 keys")

  -- rowText on modeled_lean: omitPrefix headline, nil detail, no forbidden S4 lead words
  local h1, d1 = UI.rowText({ verdict = "NOT_UPGRADE", tieBreak = fwdTB })
  eq(h1, "lean: Belt of Arugal (healing +0.9% " .. MIDDOT .. " band " .. PLUSMINUS .. "1.5%)",
    "7. rowText forward headline omits prefix")
  eq(d1, nil, "7. rowText modeled_lean without caveat has nil detail")
  for _, w in ipairs(LEAD_WORDS) do
    check(type(h1) == "string" and h1:sub(1, #w) ~= w,
      "7. rowText headline does not lead with '" .. w .. "'")
  end
  assertCleanCopy("7. rowText forward", h1)

  -- rowText on priority_stat + caveat: joins detail line and caveat
  local prioCavTB = TB.resolveSingleTrack({
    margin = 0.001,
    band = 0.015,
    axisLabel = "healing",
    candName = "Belt of Arugal",
    wornName = "Scaled Leather Belt of the Owl",
    candStats = { Healing = 18, Spirit = 3 },
    eqStats = { Healing = 12, Spirit = 8 },
    ignored = { "Spirit" },
    spec = { class = "SHAMAN", weightsKey = "resto", role = "healer", level = 26, context = "dungeon" },
  })
  local h2, d2 = UI.rowText({ verdict = "NOT_UPGRADE", tieBreak = prioCavTB })
  check(type(h2) == "string" and h2:sub(1, 5) == "lean:", "7. rowText priority_stat headline")
  check(type(d2) == "string"
    and d2:find("tie-break: Belt of Arugal (wins on Healing Power, priority #1)", 1, true) ~= nil
    and d2:find("measured stats only " .. EMDASH .. " Scaled Leather Belt of the Owl has unmeasured Spirit", 1, true) ~= nil,
    "7. rowText detail joins formatDetailLine and formatCaveat (got: " .. tostring(d2) .. ")")
  assertCleanCopy("7. rowText detail", d2)
end

-- ═══════════════════════════════════════════════════════════════════════════
-- 8. Row propagation: judgeQuestReward carries detail.tieBreak onto row
-- ═══════════════════════════════════════════════════════════════════════════
do
  check(type(CA._judgeQuestReward) == "function", "8. _judgeQuestReward exposed")
  if type(CA._judgeQuestReward) == "function" then
    local origEval = V.evaluate
    local origGetTip = C_TooltipInfo.GetHyperlink
    local fwdTB = makeAcceptanceForwardTB()
    C_TooltipInfo.GetHyperlink = function(lnk)
      return { lines = { { leftText = tostring(lnk) }, { leftText = "Waist" }, { leftText = "Leather" }, { leftText = "+5 Intellect" } } }
    end
    V.evaluate = function()
      return "NOT_UPGRADE", "about even", { tieBreak = fwdTB }
    end
    local candLink = "|cff1eff00|Hitem:6392:0:0:0:0:0:0:0|h[Belt of Arugal]|h|r"
    local wornLink = "|cff1eff00|Hitem:6393:0:0:0:0:0:0:0|h[Scaled Leather Belt of the Owl]|h|r"
    local spec = { class = "DRUID", weightsKey = "resto", role = "spell", level = 26, context = "dungeon",
      order = V.classRoleOrder("DRUID", "spell") }
    local okRun, v, _, qrow = pcall(CA._judgeQuestReward, candLink, "INVTYPE_WAIST", 6392, spec, { [6] = wornLink })
    V.evaluate = origEval
    C_TooltipInfo.GetHyperlink = origGetTip
    check(okRun, "8. judgeQuestReward ran cleanly")
    eq(v, "NOT_UPGRADE", "8. judgeQuestReward keeps NOT_UPGRADE verdict")
    check(type(qrow) == "table" and qrow.tieBreak == fwdTB,
      "8. judgeQuestReward propagates detail.tieBreak onto row.tieBreak")
  end
end

-- ═══════════════════════════════════════════════════════════════════════════
-- 9. UpgradesTab: preserves tieBreak on tabRow & tints pill amber via Theme
-- ═══════════════════════════════════════════════════════════════════════════
do
  local fwdTB = makeAcceptanceForwardTB()
  local prioTB = TB.resolveSingleTrack({
    margin = 0.001,
    band = 0.015,
    axisLabel = "healing",
    candName = "Belt of Arugal",
    wornName = "Scaled Leather Belt of the Owl",
    candStats = { Healing = 18 },
    eqStats = { Healing = 12 },
    spec = { class = "DRUID", weightsKey = "resto", role = "healer", level = 26, context = "dungeon" },
  })
  local FIXTURE = {
    ["|cff1eff00|Hitem:6390:0:0:0:0:0:0:0|h[Alpha Upgrade Belt]|h|r"] = {
      verdict = "UPGRADE", id = 6390, slotWord = "waist", equipLoc = "INVTYPE_WAIST",
      reason = "better on Healing Power",
    },
    ["|cff1eff00|Hitem:6392:0:0:0:0:0:0:0|h[Belt of Arugal]|h|r"] = {
      verdict = "NOT_UPGRADE", id = 6392, slotWord = "waist", equipLoc = "INVTYPE_WAIST",
      reason = "about even",
      tieBreak = prioTB,
    },
    ["|cff1eff00|Hitem:6394:0:0:0:0:0:0:0|h[Zeta Plain Loss Belt]|h|r"] = {
      verdict = "NOT_UPGRADE", id = 6394, slotWord = "waist", equipLoc = "INVTYPE_WAIST",
      reason = "net loss (healing -4.2%)",
    },
  }
  local savedGetVerdicts = CA.getVerdicts
  CA.getVerdicts = function() return FIXTURE end

  W.Open("touchstone")
  SF.SelectTab("upgrades")

  local st = SF.UpgradesTabState()
  eq(st.total, 3, "9. UpgradesTab renders all 3 rows")

  -- Find Belt of Arugal and Zeta Plain Loss Belt in rendered rows & pool widgets
  local arugalIdx, zetaIdx = nil, nil
  for i, r in ipairs(st.rendered) do
    if r.name == "Belt of Arugal" then arugalIdx = i end
    if r.name == "Zeta Plain Loss Belt" then zetaIdx = i end
  end
  check(arugalIdx ~= nil and zetaIdx ~= nil, "9. found both Belt of Arugal and Zeta Plain Loss Belt")
  if arugalIdx ~= nil then
    check(st.rendered[arugalIdx].tieBreak == prioTB,
      "9. UpgradesTab preserves tieBreak on tabRow")
    local rowWidget = rawget(_G, "TouchstoneUpgradeRow" .. arugalIdx)
    check(type(rowWidget) == "table", "9. TouchstoneUpgradeRow widget exists for Belt of Arugal")
    if type(rowWidget) == "table" then
      eq(rowWidget.verdictWord:GetText(), "About even",
        "9. tie-broken pill text reads 'About even'")
      local ar, ag, ab = T.R("ledgerTradeoff")
      check(rgbEq(rowWidget.pillMid.vertexColor, ar, ag, ab),
        "9. tie-broken pill mid wears ledgerTradeoff amber")
      check(rgbEq(rowWidget.pillCapL.vertexColor, ar, ag, ab)
        and rgbEq(rowWidget.pillCapR.vertexColor, ar, ag, ab),
        "9. tie-broken pill caps wear ledgerTradeoff amber")
      local pr, pg, pb = T.R("pillText")
      local wr, wg, wb = rowWidget.verdictWord:GetTextColor()
      check(rgbEq({ wr, wg, wb }, pr, pg, pb),
        "9. tie-broken pill word wears pillText dark contrast")
      check(rowWidget.reason:GetText():sub(1, 20) == "lean: Belt of Arugal",
        "9. tie-broken row headline renders clean lean text (got: "
          .. tostring(rowWidget.reason:GetText()) .. ")")
      check(rowWidget.detail:IsShown()
        and rowWidget.detail:GetText():find("tie-break: Belt of Arugal (wins on Healing Power, priority #2)", 1, true) ~= nil,
        "9. tie-broken row detail shows priority_stat tie-break reason")
    end
  end

  if zetaIdx ~= nil then
    eq(st.rendered[zetaIdx].tieBreak, nil, "9. ordinary NOT_UPGRADE tabRow has nil tieBreak")
    local rowWidget = rawget(_G, "TouchstoneUpgradeRow" .. zetaIdx)
    if type(rowWidget) == "table" then
      eq(rowWidget.verdictWord:GetText(), "Not an upgrade",
        "9. ordinary NOT_UPGRADE pill text stays 'Not an upgrade'")
      local rr, rg, rb = T.R("ledgerRefused")
      check(rgbEq(rowWidget.pillMid.vertexColor, rr, rg, rb),
        "9. ordinary NOT_UPGRADE pill stays ledgerRefused red-brown")
    end
  end

  CA.getVerdicts = savedGetVerdicts

  -- Source guard: UpgradesTab uses ledgerTradeoff token, no inline RGB literals added
  local upSrc = assert(io.open(root .. "/MightiePack/Modules/Touchstone/UpgradesTab.lua", "r")):read("*a")
  check(upSrc:find('ledgerColor("ledgerTradeoff"', 1, true) ~= nil,
    "9. UpgradesTab.lua tints tie-broken pill via Theme ledgerTradeoff token")
  check(upSrc:find("r.tieBreak", 1, true) ~= nil,
    "9. UpgradesTab.lua reads r.tieBreak without re-deriving winner")
end

print(string.format("about_even_tiebreak_ui_spec: %d checks, %d failed", checks, failed))
if failed > 0 then os.exit(1) end
