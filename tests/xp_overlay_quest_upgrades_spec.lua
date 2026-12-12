-- xp_overlay_quest_upgrades_spec.lua — Phase 4 PR #4: Touchstone x XpOverlay
-- Quest-Upgrade Tracker (`MightiePack/Modules/XpOverlay/Core.lua` + `Modules/OffSpec/Core.lua`).
--
-- Pins:
--   1. Completed quests with Main-spec UPGRADE choice rewards appear in
--      `XO.cache.upgrades` and `XO.TooltipData()` with token `"success"`.
--   2. Completed quests with Off-spec UPGRADE fixed rewards appear AFTER
--      Main-spec upgrades with token `"accent"` and `(Off-spec: <Spec>)`.
--   3. Trade-offs, non-upgrades, non-equippable items, and incomplete quests
--      are excluded cleanly.
--   4. Tooltip `onEnter` paints level-up line with `xpSegment`, Main-spec
--      upgrades with `success`, and Off-spec upgrades with `accent` even
--      when upgrade lines follow the level-up line.
--   5. Tooltip cap: > 6 ready upgrades show 6 lines + `...and N more`.
--   6. Combat lockdown: zero quest-reward/judge calls while cached upgrades
--      remain readable in `XO.TooltipData()`.
--   7. Secret values (`issecretvalue`) are screened out with zero errors.
--   8. Touchstone disabled returns empty upgrades without breaking XP display.
--   9. `XO.ProbeLine()` stays clean at 0 upgrades and appends count at > 0.
--  10. `PLAYER_EQUIPMENT_CHANGED` and `OffSpec.Set()` trigger refresh.
--  11. `C_QuestLog.SetSelectedQuest` is NEVER called.
--
-- Run from the repo root:  lua5.1 tests/xp_overlay_quest_upgrades_spec.lua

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

-- ── Stubbed client & Touchstone surfaces ───────────────────────────────
local entries = {
  { title = "Desolace", isHeader = true },
  { title = "Khan Hratha", questID = 201 },
  { title = "Bone Collector", questID = 202 },
  { title = "Incomplete Hunt", questID = 203 },
  { title = "Trade-off Only", questID = 204 },
}
local complete = { [201] = true, [202] = true, [203] = false, [204] = true }
local xpRewards = { [201] = 2200, [202] = 1800, [203] = 3000, [204] = 1000 }

local choicesByQuest = {
  [201] = {
    { name = "Warden's Plate Helm", itemID = 9001 },
    { name = "Junk Potion",         itemID = 9002 },
  },
  [203] = {
    { name = "Unfinished Sword",    itemID = 9003 },
  },
  [204] = {
    { name = "Sidegrade Belt",      itemID = 9004 },
  },
}
local fixedByQuest = {
  [202] = {
    { name = "Bulwark Shield",      itemID = 9005 },
  },
}

local items = {
  [9001] = { name = "Warden's Plate Helm", link = "|cff0070dd|Hitem:9001:0:0:0|h[Warden's Plate Helm]|h|r", loc = "INVTYPE_HEAD" },
  [9002] = { name = "Junk Potion",         link = "|cffffffff|Hitem:9002:0:0:0|h[Junk Potion]|h|r",         loc = "INVTYPE_NON_EQUIP" },
  [9003] = { name = "Unfinished Sword",    link = "|cff0070dd|Hitem:9003:0:0:0|h[Unfinished Sword]|h|r",    loc = "INVTYPE_WEAPON" },
  [9004] = { name = "Sidegrade Belt",      link = "|cff1eff00|Hitem:9004:0:0:0|h[Sidegrade Belt]|h|r",      loc = "INVTYPE_WAIST" },
  [9005] = { name = "Bulwark Shield",      link = "|cff0070dd|Hitem:9005:0:0:0|h[Bulwark Shield]|h|r",      loc = "INVTYPE_SHIELD" },
}

local calls = { choices = 0, rewards = 0, judge = 0 }
local judgeCold = false -- when true, the judge reads unloaded item data: UNKNOWN
local function resetCalls()
  calls.choices, calls.rewards, calls.judge = 0, 0, 0
end

C_QuestLog = {
  GetNumQuestLogEntries = function() return #entries end,
  GetInfo = function(i)
    local e = entries[i]
    if not e then return nil end
    return { title = e.title, questID = e.questID, isHeader = e.isHeader and true or false }
  end,
  IsComplete = function(id) return complete[id] == true end,
  SetSelectedQuest = function() error("must never mutate quest log selection") end,
}
GetQuestLogRewardXP = function(id) return xpRewards[id], 999999 end

GetNumQuestLogChoices = function(qid)
  calls.choices = calls.choices + 1
  local list = choicesByQuest[qid]
  return list and #list or 0
end
GetQuestLogChoiceInfo = function(idx, qid)
  local list = choicesByQuest[qid]
  local e = list and list[idx]
  if not e then return nil end
  return e.name, "tex", 1, 3, true, e.itemID
end
GetNumQuestLogRewards = function(qid)
  calls.rewards = calls.rewards + 1
  local list = fixedByQuest[qid]
  return list and #list or 0
end
GetQuestLogRewardInfo = function(idx, qid)
  local list = fixedByQuest[qid]
  local e = list and list[idx]
  if not e then return nil end
  return e.name, "tex", 1, 3, true, e.itemID
end

GetItemInfoInstant = function(id)
  local it = items[id]
  if not it then return nil end
  return id, "Armor", "Plate", it.loc, "icon"
end
GetItemInfo = function(id)
  local it = items[id]
  if not it then return nil end
  return it.name, it.link, 3, 42
end

local secretVal = nil
issecretvalue = function(v) return secretVal ~= nil and v == secretVal end

local xpNow, xpMax, levelNow, combat = 3000, 6000, 42, false
UnitXP = function() return xpNow end
UnitXPMax = function() return xpMax end
UnitLevel = function() return levelNow end
UnitClass = function() return "Paladin", "PALADIN" end
InCombatLockdown = function() return combat end

local bar = CreateFrame("Frame", "MainMenuExpBar", UIParent)
bar:SetSize(500, 18)
bar:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 100, -100)

local tipLines = {}
GameTooltip = {
  SetOwner = function() tipLines = {} end,
  SetText = function() end,
  AddLine = function(_, text, r, g, b)
    tipLines[#tipLines + 1] = { text = text, r = r, g = g, b = b }
  end,
  Show = function() end,
  Hide = function() end,
}

ChestAdvisor = {
  buildSpec = function() return { class = "PALADIN", role = "melee", weightsKey = "ret" } end,
  _readWornLinks = function() return {} end,
  _judgeEpoch = 0,
  _judgeQuestReward = function(_, _, itemID)
    calls.judge = calls.judge + 1
    if judgeCold then return "UNKNOWN" end
    if itemID == 9001 or itemID == 9003 or (itemID >= 9101 and itemID <= 9108) then
      return "UPGRADE"
    end
    if itemID == 9004 then return "TRADE_OFF" end
    return "NOT_UPGRADE"
  end,
  parseSpecArg = function(_, arg)
    if tostring(arg):lower() == "prot" then return "prot" end
    return nil
  end,
  lookupSpec = function(_, key)
    if key == "prot" then return { key = "prot", name = "Protection", weightsKey = "prot", role = "TANK" } end
    return nil
  end,
}

local pkg = {}
local function loadFile(path)
  local chunk, err = loadfile(root .. "/MightiePack/" .. path)
  check(chunk ~= nil, "loadfile " .. path .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. path .. ": " .. tostring(e))
end

MightiePackDB = { modules = { Touchstone = true } }
ChestAdvisorDB = {}
loadFile("Core.lua")
loadFile("Modules.lua")
loadFile("Theme.lua")
loadFile("Modules/OffSpec/Core.lua")
loadFile("Modules/XpOverlay/Core.lua")

local touchstoneEnabled = true
pkg.IsModuleEnabled = function(name)
  if name == "Touchstone" then return touchstoneEnabled end
  return true
end
pkg.IsModuleInert = function() return false end

-- Override OffSpec.EvaluateLink for deterministic unit test of shield 9005
local realSet = pkg.OffSpec.Set
pkg.OffSpec.EvaluateLink = function(link)
  if type(link) == "string" and link:find("9005", 1, true) then
    return { verdict = "UPGRADE", specName = "Protection", specKey = "prot" }
  end
  return nil
end

local XO = pkg.XpOverlay
local T = pkg.Theme
check(XO.EnableRuntime() == true, "1. XpOverlay runtime starts cleanly")

-- 1-3: Main-spec first, Off-spec second, no trade-offs / non-equippable / incomplete quests
local ups = XO.cache.upgrades
check(type(ups) == "table" and #ups == 2,
  "2. Exactly 2 ready upgrades found (got " .. tostring(type(ups) == "table" and #ups or ups) .. ")")
check(ups[1] and ups[1].kind == "upgrade" and ups[1].itemID == 9001 and ups[1].questTitle == "Khan Hratha",
  "3. Main-spec choice upgrade ranks #1 (Khan Hratha — Warden's Plate Helm)")
check(ups[2] and ups[2].kind == "offspec" and ups[2].itemID == 9005 and ups[2].specName == "Protection",
  "4. Off-spec fixed upgrade ranks #2 (Bone Collector — Bulwark Shield)")

-- 4: Tooltip data + theme colours on overflow (3000 + 5000 = 8000 > 6000)
local tip = XO.TooltipData()
check(type(tip) == "table" and tip.title == "Turn-in XP", "5. TooltipData keeps title 'Turn-in XP'")
check(tip.lines[1]:find("5,000 XP from 3 completed quests", 1, true) ~= nil,
  "6. Line 1 keeps XP total & completed quest count (got " .. tostring(tip.lines[1]) .. ")")
check(tip.lines[2]:find("level 43", 1, true) ~= nil and tip.lineTokens[2] == "xpSegment",
  "7. Line 2 keeps level-up text with xpSegment token")
check(tip.lines[3]:find("Ready-to-turn-in gear upgrades (2):", 1, true) ~= nil and tip.lineTokens[3] == "textMuted",
  "8. Line 3 shows upgrade header with textMuted token")
check(tip.lines[4]:find("Khan Hratha — Warden's Plate Helm (Upgrade)", 1, true) ~= nil and tip.lineTokens[4] == "success",
  "9. Line 4 shows Main-spec upgrade with success token")
check(tip.lines[5]:find("Bone Collector — Bulwark Shield (Off-spec: Protection)", 1, true) ~= nil and tip.lineTokens[5] == "accent",
  "10. Line 5 shows Off-spec upgrade with accent token")

-- Fire actual OnEnter and confirm GameTooltip receives Theme.R colours
C.FireScript(XO.overlay, "OnEnter")
local function colorEq(lineObj, tok)
  local r, g, b = T.R(tok)
  return lineObj and lineObj.r == r and lineObj.g == g and lineObj.b == b
end
check(colorEq(tipLines[2], "xpSegment"), "11. OnEnter paints overflow level-up line with xpSegment even with upgrades below")
check(colorEq(tipLines[4], "success"),   "12. OnEnter paints Main-spec upgrade line with success token")
check(colorEq(tipLines[5], "accent"),    "13. OnEnter paints Off-spec upgrade line with accent token")

-- 9: Probe line reports ready quest upgrades
check(XO.ProbeLine():find(", 2 quest upgrades ready", 1, true) ~= nil,
  "14. ProbeLine appends ', 2 quest upgrades ready' (got " .. tostring(XO.ProbeLine()) .. ")")

-- 6: Combat safety — zero reward/judge calls, cached upgrades survive
combat = true
resetCalls()
C.FireScript(XO.events, "OnEvent", "QUEST_LOG_UPDATE")
C.FireScript(XO.events, "OnUpdate", 0.3)
check(calls.choices == 0 and calls.rewards == 0 and calls.judge == 0,
  "15. Combat lockdown performs zero quest-reward or verdict calls")
check(#(XO.TooltipData().upgrades or {}) == 2,
  "16. Tooltip still serves cached upgrades during combat")
combat = false

-- 7: Secret value screening
secretVal = items[9001].link
XO.Scan()
XO.Draw()
check(#XO.cache.upgrades == 1 and XO.cache.upgrades[1].itemID == 9005,
  "17. Secret reward link is skipped safely without error")
secretVal = nil

-- 8: Touchstone disabled -> empty upgrades, clean probe line
touchstoneEnabled = false
XO.Scan()
XO.Draw()
check(#XO.cache.upgrades == 0, "18. Touchstone disabled yields 0 quest upgrades")
check(XO.ProbeLine():find("quest upgrade", 1, true) == nil,
  "19. ProbeLine omits upgrade suffix when 0 upgrades are cached")
touchstoneEnabled = true

-- 5: Tooltip cap (> 6 upgrades shows 6 + "...and 2 more")
for idx = 1, 8 do
  local id = 9100 + idx
  items[id] = { name = "Epic Piece " .. idx, link = "|cffa335ee|Hitem:" .. id .. ":0:0:0|h[Epic Piece " .. idx .. "]|h|r", loc = "INVTYPE_CHEST" }
  entries[#entries + 1] = { title = "Raid Quest " .. idx, questID = 300 + idx }
  complete[300 + idx] = true
  xpRewards[300 + idx] = 100
  choicesByQuest[300 + idx] = { { name = "Epic Piece " .. idx, itemID = id } }
end
XO.Scan()
XO.Draw()
local bigTip = XO.TooltipData()
check(#bigTip.upgrades == 10, "20. Scanner records all 10 ready upgrades")
local lastLine = bigTip.lines[#bigTip.lines]
check(lastLine and lastLine:find("...and 4 more", 1, true) ~= nil,
  "21. Tooltip caps at 6 upgrade rows and appends '...and 4 more' (got " .. tostring(lastLine) .. ")")

-- 10: PLAYER_EQUIPMENT_CHANGED & OffSpec.Set queue a scan refresh
XO._pendingScan, XO._pendingDraw = false, false
C.FireScript(XO.events, "OnEvent", "PLAYER_EQUIPMENT_CHANGED")
check(XO._pendingScan == true and XO._pendingDraw == true,
  "22. PLAYER_EQUIPMENT_CHANGED queues a throttled scan + redraw")

XO._pendingScan, XO._pendingDraw = false, false
realSet("prot")
check(XO._pendingScan == true and XO._pendingDraw == true,
  "23. Changing OffSpec queues an XpOverlay quest-upgrade refresh")

-- 12: T-R6 — an idle frame must not read settings. OnUpdate runs on every
-- frame (~60/s); reading the SavedVariables-backed settings there is the
-- only per-frame cost this feature has, and there is nothing to decide
-- until a pending flag is set.
XO._pendingScan, XO._pendingDraw = false, false
local realGetSettings = pkg.GetSettings
local settingsReads = 0
pkg.GetSettings = function()
  settingsReads = settingsReads + 1
  return realGetSettings()
end
for _ = 1, 10 do C.FireScript(XO.events, "OnUpdate", 0.05) end
check(settingsReads == 0,
  "24. ten idle OnUpdate frames read settings zero times (got " .. settingsReads .. ")")

-- Non-vacuity: the same counter proves a pending frame DOES consult the
-- settings (the toggle is still honoured), and the pending work runs.
XO._pendingDraw = true
C.FireScript(XO.events, "OnUpdate", 0.3)
check(settingsReads >= 1,
  "25. a pending frame still reads settings (the counter observes the real path)")
check(XO._pendingDraw == false, "26. the pending draw ran and cleared")
pkg.GetSettings = realGetSettings
XO._pendingScan, XO._pendingDraw = false, false


-- 12: A-24 verdict memo — at a fresh epoch the first scan judges every
-- reward; a second scan at the same epoch judges none of them again
-- (the walk and its screens still run); a new epoch re-judges.
ChestAdvisor._judgeEpoch = 41
resetCalls()
XO.Scan()
local judgedOnce = calls.judge
check(judgedOnce > 0, "27. (setup) the first scan at a fresh epoch judges the rewards")
resetCalls()
XO.Scan()
check(calls.judge == 0,
  "28. A-24: a same-epoch rescan re-judges nothing (audit Hark-A-24)")
ChestAdvisor._judgeEpoch = 42
resetCalls()
XO.Scan()
check(calls.judge == judgedOnce,
  "29. A-24: an epoch bump re-judges every reward (audit Hark-A-24)")
ChestAdvisor._judgeEpoch = 0

-- 13: cold-then-warm (Hark's review) — UNKNOWN verdicts are never
-- memoised: item-data arrival rescans without bumping the epoch, so a
-- stored UNKNOWN would hide a real upgrade until something unrelated
-- moved the epoch.
ChestAdvisor._judgeEpoch = 43
judgeCold = true
resetCalls()
XO.Scan()
check(calls.judge > 0 and #XO.cache.upgrades == 1
  and XO.cache.upgrades[1].itemID == 9005,
  "30. cold item data: every judged reward answers UNKNOWN — the only claim "
    .. "left is the harness's judge-free off-spec stub (shield 9005)")
judgeCold = false
resetCalls()
XO.Scan()
check(calls.judge > 0,
  "31. A-24: once the data lands the rewards re-judge — the UNKNOWNs were not memoised")
local warmHas9001 = false
for _, u in ipairs(XO.cache.upgrades) do
  if u.itemID == 9001 then warmHas9001 = true end
end
check(warmHas9001,
  "32. A-24: the warm scan claims the judged upgrade (9001) the cold scan could not see")
ChestAdvisor._judgeEpoch = 0

if failed == 0 then
  print(string.format("xp_overlay_quest_upgrades_spec: %d check(s), 0 failed", checks))
  print("xp_overlay_quest_upgrades_spec: ok")
else
  print(string.format("xp_overlay_quest_upgrades_spec: %d of %d check(s) failed", failed, checks))
  os.exit(1)
end
