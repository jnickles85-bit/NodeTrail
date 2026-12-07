-- xp_turnin_overlay_spec.lua — the turn-in XP overlay (Dec 6, 2026).
--
-- Run from the repo root:  lua5.1 tests/xp_turnin_overlay_spec.lua
--
-- The feature (Modules/XpOverlay/Core.lua): sum the reward XP of the
-- quest log's COMPLETED quests and draw it as a gold segment on the XP
-- bar, from the player's current XP. Hark's guardrails, adopted by
-- Jeremy, are the spec:
--
--   P1  the sum counts ONLY IsComplete quests, and uses the FIRST
--       return of GetQuestLogRewardXP (this client returns it twice;
--       the stub's second return is junk on purpose).
--   P2  segment geometry: from the current-XP fraction to the
--       current+pending fraction of the bar's own rect.
--   P3  overflow caps the segment at the bar's end, shows the level-up
--       mark, and the tooltip data carries the level and remainder.
--   P4  hidden at max level (UnitXPMax reads 0).
--   P5  hidden when no quest is complete.
--   P6  the Pack Settings toggle: off hides and persists; the panel's
--       checkbox drives the same setter.
--   P7  no bar frame: no error, nothing drawn, probe says "none".
--   P8  bar frame hidden: overlay hidden.
--   P9  combat: a refresh event performs NO quest-log scan (the API
--       stubs record zero calls) but still redraws from the cache;
--       the deferred scan runs on PLAYER_REGEN_ENABLED.
--   P10 refresh is throttled/coalesced: events alone do not scan; a
--       burst inside the window is one scan.
--   P11 the probe line names the bar frame discovery found.
--   P12 the segment paints with the xpSegment theme token (craft gold,
--       stated alpha) — not the rested-XP blue, not a literal.
--   P13 source: the module never calls a mutating method on the bar
--       (no SetScript / HookScript / SetParent / SetSize / SetPoint on
--       the bar handle) — guardrail 1, pinned as text.
--
-- The client is tests/support/wowclient.lua; the quest API is stubbed
-- per the surface Jeremy's probes proved on 1.60.1 (Dec 6, 2026).

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."

local failed = 0
local function check(cond, msg)
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install({ width = 1920, height = 1080 })

-- ── The stubbed client surface ────────────────────────────────────────
local counts = { num = 0, info = 0, isComplete = 0, reward = 0 }
local function resetCounts()
  counts.num, counts.info, counts.isComplete, counts.reward = 0, 0, 0, 0
end

-- The log: a header, two complete quests, one incomplete. Quest 103's
-- reward stub returns (500, 999999): the second return is junk, and
-- P1 exists to prove the code never sees it.
local entries = {
  { title = "The Barrens", isHeader = true },
  { title = "Quest A", questID = 101 },
  { title = "Quest B", questID = 102 },
  { title = "Quest C", questID = 103 },
}
local complete = { [101] = true, [102] = false, [103] = true }
local rewards = { [101] = { 1500, 1500 }, [102] = { 2000, 2000 }, [103] = { 500, 999999 } }

C_QuestLog = {
  GetNumQuestLogEntries = function()
    counts.num = counts.num + 1
    return #entries
  end,
  GetInfo = function(i)
    counts.info = counts.info + 1
    local e = entries[i]
    if not e then return nil end
    return {
      title = e.title, questID = e.questID, isHeader = e.isHeader and true or false,
      questLogIndex = i, level = 20,
    }
  end,
  IsComplete = function(id)
    counts.isComplete = counts.isComplete + 1
    return complete[id] and true or false
  end,
}
GetQuestLogRewardXP = function(id)
  counts.reward = counts.reward + 1
  local r = rewards[id]
  if not r then return nil end
  return r[1], r[2]
end

local xpNow, xpMax, levelNow, combat = 1000, 4000, 41, false
UnitXP = function() return xpNow end
UnitXPMax = function() return xpMax end
UnitLevel = function() return levelNow end
InCombatLockdown = function() return combat end

-- The Blizzard bar this fork carries: a plain frame with a rect.
local bar = CreateFrame("Frame", "MainMenuExpBar", UIParent)
bar:SetSize(400, 20)
bar:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 100, -100)

-- ── Load the pack files the feature touches ───────────────────────────
local pkg = {}
local function loadFile(path)
  local chunk, err = loadfile(root .. "/MightiePack/" .. path)
  check(chunk ~= nil, "loadfile " .. path .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. path .. ": " .. tostring(e))
end
MightiePackDB = {}
loadFile("Core.lua")
loadFile("Modules.lua")
loadFile("Theme.lua")
loadFile("Modules/XpOverlay/Core.lua")
loadFile("Options.lua")

local XO = pkg.XpOverlay
local T = pkg.Theme
check(type(XO) == "table", "the feature publishes pkg.XpOverlay")
check(type(T) == "table", "the theme loaded")

-- P12 (token half): xpSegment resolves to the craft gold, stated alpha.
if type(T) == "table" and type(T.R) == "function" then
  local r, g, b = T.R("xpSegment")
  local gold = T.craftPalette and T.craftPalette.gold or {}
  check(r == gold[1] and g == gold[2] and b == gold[3],
    "xpSegment resolves to the craft gold (not the rested-XP blue)")
  check(type(T.pack.xpSegment) == "table" and T.pack.xpSegment.alpha == 0.9,
    "xpSegment states its alpha (0.9)")
end

-- ── Runtime: the first scan and draw ──────────────────────────────────
check(XO.EnableRuntime() == true, "the runtime starts")
check(XO.cache.total == 2000 and XO.cache.count == 2,
  ("P1: the sum is the two complete quests at their FIRST reward return "
    .. "(got total %s, count %s)"):format(tostring(XO.cache.total), tostring(XO.cache.count)))
check(C.Visible(XO.overlay), "the overlay is drawn")

-- P2: geometry — bar at left 100, width 400; XP 1000/4000 -> the
-- segment covers [0.25, 0.75] of the bar: left 200, width 200.
local barRect, segRect = C.Rect(bar), C.Rect(XO.overlay)
check(math.abs(segRect.left - (barRect.left + 100)) < 0.5,
  ("P2: the segment starts at the current-XP fraction (left %.1f, expected %.1f)")
    :format(segRect.left, barRect.left + 100))
check(math.abs(segRect.width - 200) < 0.5,
  ("P2: the segment spans the pending fraction (width %.1f, expected 200)")
    :format(segRect.width))
check(math.abs(segRect.top - barRect.top) < 0.5 and math.abs(segRect.height - barRect.height) < 0.5,
  "P2: the segment wears the bar's own height and top")

-- P12 (paint half): the segment texture carries the token's colour+alpha.
if type(XO.seg) == "table" and type(XO.seg.colorTexture) == "table" then
  local ct = XO.seg.colorTexture
  check(math.abs(ct[1] - 0.855) < 0.001 and math.abs(ct[4] - 0.9) < 0.001,
    "P12: the segment paints craft gold at the token's stated alpha")
else
  check(false, "P12: the segment texture recorded its colour")
end

-- P11: the probe names the found frame.
check(type(XO.ProbeLine()) == "string" and XO.ProbeLine():find("MainMenuExpBar", 1, true) ~= nil,
  "P11: the probe line names the found bar frame")

-- ── P10: throttled, coalesced refresh ─────────────────────────────────
resetCounts()
C.FireScript(XO.events, "OnEvent", "QUEST_LOG_UPDATE")
C.FireScript(XO.events, "OnEvent", "QUEST_LOG_UPDATE")
C.FireScript(XO.events, "OnEvent", "QUEST_LOG_UPDATE")
check(counts.num == 0, "P10: events alone do not scan (the throttle holds them)")
C.FireScript(XO.events, "OnUpdate", 0.1)
check(counts.num == 0, "P10: inside the throttle window, still no scan")
C.FireScript(XO.events, "OnUpdate", 0.15)
check(counts.num == 1, "P10: the burst coalesced into exactly one scan")

-- ── P3: overflow ──────────────────────────────────────────────────────
xpNow = 3000 -- 3000 + 2000 pending = 5000 against a 4000 bar
C.FireScript(XO.events, "OnEvent", "PLAYER_XP_UPDATE")
C.FireScript(XO.events, "OnUpdate", 0.25)
segRect = C.Rect(XO.overlay)
check(math.abs(segRect.width - 100) < 0.5 and math.abs(segRect.right - barRect.right) < 0.5,
  ("P3: the overflow segment caps at the bar's end (width %.1f, right %.1f)")
    :format(segRect.width, segRect.right))
check(type(XO.mark) == "table" and XO.mark.shown == true,
  "P3: the level-up mark stands at the cap")
check(XO.state.overflow == 1000, "P3: the state carries the remainder (1000)")
local tip = XO.TooltipData()
check(type(tip) == "table" and tip.title == "Turn-in XP", "P3: the tooltip data exists")
if type(tip) == "table" then
  check(tip.lines[1]:find("2,000 XP from 2 completed quests", 1, true) ~= nil,
    "P3: the tooltip states the total and the count (got: " .. tostring(tip.lines[1]) .. ")")
  check(tip.lines[2] ~= nil and tip.lines[2]:find("level 42", 1, true) ~= nil
    and tip.lines[2]:find("1,000", 1, true) ~= nil,
    "P3: the tooltip states the level reached and the remainder (got: "
      .. tostring(tip.lines[2]) .. ")")
end
xpNow = 1000
C.FireScript(XO.events, "OnEvent", "PLAYER_XP_UPDATE")
C.FireScript(XO.events, "OnUpdate", 0.25)
check(type(XO.mark) == "table" and XO.mark.shown == false,
  "P3: the mark stands down when the turn-ins no longer overflow")

-- ── P9: combat — no scan, redraw from cache, deferred scan after ──────
complete[102] = true -- a quest completes mid-fight: worth 2000 more
combat = true
resetCounts()
C.FireScript(XO.events, "OnEvent", "QUEST_LOG_UPDATE")
C.FireScript(XO.events, "OnUpdate", 0.3)
check(counts.num == 0 and counts.info == 0 and counts.isComplete == 0 and counts.reward == 0,
  "P9: in combat the refresh performs NO quest-log scan (zero API calls)")
check(XO._scanDeferred == true, "P9: the scan is marked deferred")
check(C.Visible(XO.overlay) and math.abs(C.Rect(XO.overlay).width - 200) < 0.5,
  "P9: the combat redraw still paints, from the cached totals")
combat = false
C.FireScript(XO.events, "OnEvent", "PLAYER_REGEN_ENABLED")
C.FireScript(XO.events, "OnUpdate", 0.3)
check(counts.num > 0 and XO.cache.total == 4000 and XO.cache.count == 3,
  ("P9: the deferred scan runs when combat ends (total %s, count %s)")
    :format(tostring(XO.cache.total), tostring(XO.cache.count)))
check(XO._scanDeferred == false, "P9: the deferred flag clears")

-- ── P4: max level ─────────────────────────────────────────────────────
xpMax = 0
C.FireScript(XO.events, "OnEvent", "PLAYER_XP_UPDATE")
C.FireScript(XO.events, "OnUpdate", 0.25)
check(not C.Visible(XO.overlay) and XO.state.reason == "max-level",
  "P4: at max level the overlay hides")
xpMax = 4000
C.FireScript(XO.events, "OnEvent", "PLAYER_XP_UPDATE")
C.FireScript(XO.events, "OnUpdate", 0.25)
check(C.Visible(XO.overlay), "P4: leaving the max-level read restores the segment")

-- ── P5: no completed quests ───────────────────────────────────────────
complete[101], complete[102], complete[103] = false, false, false
C.FireScript(XO.events, "OnEvent", "QUEST_LOG_UPDATE")
C.FireScript(XO.events, "OnUpdate", 0.25)
check(XO.cache.count == 0 and not C.Visible(XO.overlay),
  "P5: with no completed quests the overlay hides")
complete[101], complete[103] = true, true
C.FireScript(XO.events, "OnEvent", "QUEST_LOG_UPDATE")
C.FireScript(XO.events, "OnUpdate", 0.25)
check(C.Visible(XO.overlay), "P5: completed quests returning restores the segment")

-- ── P8: the bar hidden ────────────────────────────────────────────────
bar:Hide()
XO.Draw()
check(not C.Visible(XO.overlay) and XO.state.reason == "bar-hidden",
  "P8: a hidden bar hides the overlay (fail quiet)")
bar:Show()
XO.Draw()
check(C.Visible(XO.overlay), "P8: the bar returning restores the segment")

-- ── P7: no bar at all ─────────────────────────────────────────────────
local savedBar = rawget(_G, "MainMenuExpBar")
rawset(_G, "MainMenuExpBar", nil)
local okDraw = pcall(XO.Draw)
check(okDraw and not C.Visible(XO.overlay) and XO.state.reason == "no-bar",
  "P7: no bar frame — no error, nothing drawn")
check(XO.ProbeLine():find("none", 1, true) ~= nil,
  "P7: the probe reports that no bar was found")
rawset(_G, "MainMenuExpBar", savedBar)
XO.Draw()
check(C.Visible(XO.overlay), "P7: the bar returning restores the segment")

-- ── P6: the toggle ────────────────────────────────────────────────────
check(XO.Enabled() == true, "P6: the toggle defaults ON")
XO.SetEnabled(false)
check(XO.Enabled() == false and not C.Visible(XO.overlay),
  "P6: off hides the overlay")
check(type(MightiePackDB.xpOverlay) == "table" and MightiePackDB.xpOverlay.enabled == false,
  "P6: off persists in MightiePackDB")
local cb = pkg.optionsBoxes and pkg.optionsBoxes.XpOverlay
check(type(cb) == "table", "P6: the Pack Settings row exists")
if type(cb) == "table" then
  pkg.SyncOptionsRows()
  check(cb:GetChecked() == false, "P6: the panel row reads the saved state back")
  cb:SetChecked(true)
  C.FireScript(cb, "OnClick")
  check(XO.Enabled() == true and MightiePackDB.xpOverlay.enabled == true,
    "P6: the panel row turns the feature back on, live")
  check(C.Visible(XO.overlay), "P6: turning it back on redraws the segment")
end

-- ── P13: guardrail 1 as text ──────────────────────────────────────────
local f = io.open(root .. "/MightiePack/Modules/XpOverlay/Core.lua", "r")
local modSrc = f and f:read("*a") or ""
if f then f:close() end
check(modSrc ~= "", "P13: the module source is readable")
for _, pat in ipairs({
  "bar:SetScript", "bar:HookScript", "bar:SetParent", "bar:SetSize",
  "bar:SetPoint", "bar:SetAllPoints", "bar:ClearAllPoints", "hooksecurefunc",
}) do
  check(modSrc:find(pat, 1, true) == nil,
    "P13: the module never calls " .. pat .. " on the bar")
end

if failed == 0 then
  print("xp_turnin_overlay_spec: ok")
else
  print(("xp_turnin_overlay_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
