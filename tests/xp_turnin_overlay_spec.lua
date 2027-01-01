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
--   P13 the module never calls a mutating method on the bar
--       (no SetScript / HookScript / SetParent / SetSize / SetPoint on
--       the bar handle) — guardrail 1, pinned as BEHAVIOUR since
--       audit S6-01: a recorder wrapped around the bar logs every
--       mutating call dispatched to it. (It was pinned as source
--       text before, grepping for colon-syntax calls the module
--       never uses — it dispatches by string — so the leg could
--       not fail.)
--   P14 discovery v2 (.77): the container walk picks the VISIBLE bar
--       wearing the XP texture (8143695) over a visible bar in the
--       secondary container; the probe reports the structural path.
--   P15 a single visible candidate is accepted without the texture.
--   P16 several visible candidates, none wearing the texture: no
--       pick, overlay hidden, no error — discovery refuses to guess.
--   P17 the pick is never trusted past its draw: the picked bar
--       hiding takes the overlay down, and the pick follows the XP
--       texture when the pooled frames trade dress.
--   P18 source: the module never reads the bar's own numbers (they
--       are secret values on this client) — pinned as text.
--   P19 in combat a refresh performs NO discovery walk either: the
--       redraw re-anchors to the cached pick only.
--   P20 the XP reads are screened for secret values (audit S4-03):
--       a secret UnitXP/UnitXPMax/UnitLevel read is unreadable, and
--       the draw keeps its last state instead of painting on a
--       number it cannot see.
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

-- Guardrail 1's recorder (audit S6-01): every mutating method the
-- fake bar carries is wrapped, from before the module loads, with
-- a delegate that logs the call and performs it. The module
-- dispatches to the bar by string — call(bar, "SetPoint", ...) —
-- so any mutation it ever attempts lands in this log, whatever
-- syntax it uses. P13 and the end of this file assert on the log.
local barMutations = {}
for _, name in ipairs({
  "SetScript", "HookScript", "SetParent", "SetSize", "SetWidth",
  "SetHeight", "SetPoint", "SetAllPoints", "ClearAllPoints",
  "SetFrameStrata", "SetFrameLevel", "Show", "Hide", "SetShown",
}) do
  local orig = bar[name]
  if type(orig) == "function" then
    bar[name] = function(self, ...)
      barMutations[#barMutations + 1] = name
      return orig(self, ...)
    end
  end
end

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
do
  local okS, s = pcall(XO.events.GetScript, XO.events, "OnUpdate")
  check(okS and s == nil,
    "P6b: off removes the OnUpdate script entirely (audit P5) — no per-frame cost while disabled")
end
check(type(MightiePackDB.xpOverlay) == "table" and MightiePackDB.xpOverlay.enabled == false,
  "P6: off persists in MightiePackDB")
-- The Pack Settings rows build lazily on first open (M-01): go through the one
-- named build path so the XpOverlay row exists before it is read.
pkg.SyncOptionsRows()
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
  local okS2, s2 = pcall(XO.events.GetScript, XO.events, "OnUpdate")
  check(okS2 and type(s2) == "function",
    "P6c: turning it back on reinstalls the OnUpdate script (audit P5)")
end
-- The same reinstall, pinned at the API level so it cannot silently
-- skip when the panel row is not built (review, Dec 11).
XO.SetEnabled(false)
XO.SetEnabled(true)
do
  local okS3, s3 = pcall(XO.events.GetScript, XO.events, "OnUpdate")
  check(okS3 and type(s3) == "function",
    "P6d: the API toggle reinstalls the OnUpdate script, panel row or not (audit P5)")
end

-- ── P13: guardrail 1 as behaviour (audit S6-01) ───────────────────────
-- Everything above ran with the recorder live: the only mutating
-- calls it may hold are this spec's own P8 pair (the bar hidden and
-- shown by hand, above) — the module's scans, draws and toggles
-- across P1–P12 added none.
check(#barMutations == 2 and barMutations[1] == "Hide"
    and barMutations[2] == "Show",
  "P13: through P1–P12 the only bar mutations are the spec's own "
  .. "P8 Hide/Show (got " .. #barMutations .. ": "
  .. table.concat(barMutations, ", ") .. ")")
-- And a fresh module cycle, start to finish, mutates nothing.
barMutations = {}
XO.Scan()
XO.Draw()
XO.SetEnabled(false)
XO.SetEnabled(true)
XO.Draw()
check(#barMutations == 0,
  "P13: a Scan/Draw/toggle cycle mutates the bar zero times (got "
  .. #barMutations .. ": " .. table.concat(barMutations, ", ") .. ")")

-- ── P20: secret XP reads keep the last state (audit S4-03) ────────────
-- playerXP's reads (and Draw's UnitLevel read) are screened with
-- safeIsSecret: a secret value is UNREADABLE — the draw keeps its
-- last state exactly, instead of comparing and dividing a number
-- it cannot see (the path runs in combat, where these reads may
-- go secret; whether they do on 16001 is an open probe, and the
-- screen is correct either way). On the unscreened code the
-- sentinel below reads as a plain 9999: cur >= max paints
-- "max-level" and hides a live overlay.
do
  local secretXP, secretLevel = false, false
  _G.issecretvalue = function(v)
    if v ~= 9999 then return false end
    return secretXP or secretLevel
  end
  local realUnitXP, realUnitLevel = UnitXP, UnitLevel
  UnitXP = function() if secretXP then return 9999 end return xpNow end
  UnitLevel = function() if secretLevel then return 9999 end return levelNow end

  XO.Draw()
  local st0 = XO.state
  check(type(st0) == "table" and st0.visible == true,
    "P20 premise: a readable draw paints a visible state")
  secretXP = true
  local stSecret = XO.Draw()
  check(stSecret == st0 and XO.state == st0,
    "P20: a secret UnitXP read keeps the last state, table and all")
  check(C.Visible(XO.overlay),
    "P20: the overlay is not hidden by an unreadable read")
  secretXP = false
  local st1 = XO.Draw()
  check(type(st1) == "table" and st1 ~= st0 and st1.visible == true,
    "P20: the next readable draw paints fresh state again")

  secretLevel = true
  local st2 = XO.Draw()
  check(type(st2) == "table" and st2.visible == true
      and st2.nextLevel == nil,
    "P20: a secret UnitLevel read leaves nextLevel unstated, "
    .. "not built on the unseen number (got "
    .. tostring(type(st2) == "table" and st2.nextLevel or nil) .. ")")
  secretLevel = false
  local st3 = XO.Draw()
  check(type(st3) == "table" and st3.nextLevel == levelNow + 1,
    "P20: a readable UnitLevel states the next level again")

  UnitXP, UnitLevel = realUnitXP, realUnitLevel
  _G.issecretvalue = nil
end

-- ── P18: guardrail — the bar's numbers are never read ─────────────────
local f = io.open(root .. "/MightiePack/Modules/XpOverlay/Core.lua", "r")
local modSrc = f and f:read("*a") or ""
if f then f:close() end
check(modSrc ~= "", "P18: the module source is readable")
for _, pat in ipairs({ "GetValue", "GetMinMaxValues" }) do
  check(modSrc:find(pat, 1, true) == nil,
    "P18: the module never calls " .. pat
      .. " (the bar's own numbers are secret values on this client)")
end

-- ── P14–P17, P19: discovery v2 — the container walk ───────────────────
-- The tree Jeremy's probes mapped on this fork (Dec 6, 2026): the XP
-- bar is an unnamed pooled wrapper inside MainStatusTrackingBar
-- Container, and the widget is the wrapper's StatusBar descendant.
-- The named candidates sit this section out. A fake bar's texture is
-- a mutable file id, the way pooled frames change dress on reuse.
rawset(_G, "MainMenuExpBar", nil)

local function fakeBar(parent, texID, w)
  local b = CreateFrame("StatusBar", nil, parent)
  b:SetSize(w or 891, 14)
  local tex = { id = texID }
  tex.GetTexture = function(self) return self.id end
  b.GetObjectType = function() return "StatusBar" end
  b.GetStatusBarTexture = function() return tex end
  b._tex = tex
  return b
end
local function fakeWrap(parent) return CreateFrame("Frame", nil, parent) end

local mainCont = CreateFrame("Frame", "MainStatusTrackingBarContainer", UIParent)
local secCont = CreateFrame("Frame", "SecondaryStatusTrackingBarContainer", UIParent)

-- Main's pool: a hidden bar in old dress, a hidden bar already wearing
-- the XP texture, and the one live bar — visible, XP texture, 891 wide.
local mainHiddenOld = fakeBar(fakeWrap(mainCont), 137012)
mainHiddenOld:Hide()
local mainHiddenXP = fakeBar(fakeWrap(mainCont), 8143695)
mainHiddenXP:Hide()
local mainLive = fakeBar(fakeWrap(mainCont), 8143695, 891)
-- Secondary's pool: one live bar in foreign dress.
local secLive = fakeBar(fakeWrap(secCont), 999, 1189)

-- P14: visibility first, texture as the preference among the visible.
local pick, pickDesc = XO.FindBar()
check(pick == mainLive,
  "P14: the visible XP-textured bar in the main container is the pick")
check(pickDesc == "MainStatusTrackingBarContainer > StatusBar (texture 8143695)",
  "P14: the pick's description is structural (got: " .. tostring(pickDesc) .. ")")
check(XO.ProbeLine():find("MainStatusTrackingBarContainer > StatusBar (texture 8143695)", 1, true) ~= nil,
  "P14: the probe line reports the container pick")
XO.Draw()
local segR, liveR = C.Rect(XO.overlay), C.Rect(mainLive)
check(C.Visible(XO.overlay)
  and math.abs(segR.left - (liveR.left + liveR.width * 0.25)) < 0.5
  and math.abs(segR.width - liveR.width * 0.5) < 0.5,
  "P14: the segment paints on the container pick, from the current-XP fraction")

-- P15: with the XP bar hidden, one visible candidate is enough.
mainLive:Hide()
local pick2, pickDesc2 = XO.FindBar()
check(pick2 == secLive,
  "P15: a single visible candidate is accepted without the XP texture")
check(type(pickDesc2) == "string"
  and pickDesc2:find("SecondaryStatusTrackingBarContainer", 1, true) ~= nil,
  "P15: the description names the secondary container (got: " .. tostring(pickDesc2) .. ")")

-- P16: two visible bars, neither in XP dress — refuse to guess.
mainHiddenOld:Show()
local okFind, pick3 = pcall(XO.FindBar)
check(okFind and pick3 == nil,
  "P16: two visible non-fingerprint bars — discovery refuses to guess")
local okDraw3 = pcall(XO.Draw)
check(okDraw3 and not C.Visible(XO.overlay) and XO.state.reason == "no-bar",
  "P16: no pick — the overlay hides, no error (fail quiet)")

-- P17: the pick is re-made on every draw, never trusted stale.
secLive:Hide()
mainHiddenOld:Hide()
mainLive:Show()
check(XO.FindBar() == mainLive, "P17: the XP bar's return restores it as the pick")
XO.Draw()
check(C.Visible(XO.overlay), "P17: the segment is back on the restored pick")
mainLive:Hide()
XO.Draw()
check(not C.Visible(XO.overlay) and XO.state.reason == "no-bar",
  "P17: the picked bar hiding takes the overlay with it (no stale anchor)")
mainLive._tex.id = 137012 -- the pooled frame is redressed…
secLive._tex.id = 8143695 -- …and the XP dress moves to the other bar
mainLive:Show()
secLive:Show()
local pick5, pickDesc5 = XO.FindBar()
check(pick5 == secLive,
  "P17: the pick follows the XP texture to the bar now wearing it")
check(type(pickDesc5) == "string"
  and pickDesc5:find("SecondaryStatusTrackingBarContainer", 1, true) ~= nil,
  "P17: the description follows the pick")
mainLive._tex.id = 8143695
secLive._tex.id = 999

-- P19: in combat, a refresh does not even walk — cached pick only.
XO.Draw() -- caches the current pick (mainLive) out of combat
check(C.Visible(XO.overlay), "P19: setup — the segment is up on the container pick")
local walkCalls = 0
for _, cont in ipairs({ mainCont, secCont }) do
  local orig = cont.GetChildren
  cont.GetChildren = function(self, ...)
    walkCalls = walkCalls + 1
    return orig(self, ...)
  end
end
combat = true
resetCounts()
C.FireScript(XO.events, "OnEvent", "QUEST_LOG_UPDATE")
C.FireScript(XO.events, "OnUpdate", 0.3)
check(walkCalls == 0, "P19: in combat the redraw performs NO discovery walk")
check(counts.num == 0, "P19: in combat the redraw performs no scan either")
check(C.Visible(XO.overlay),
  "P19: the combat redraw still paints, from the cached pick")
combat = false
C.FireScript(XO.events, "OnEvent", "PLAYER_REGEN_ENABLED")
C.FireScript(XO.events, "OnUpdate", 0.3)
check(walkCalls > 0, "P19: out of combat, refresh rediscovers (the walk runs again)")

-- Guardrail 1, whole file: nothing after P13 mutated the bar
-- either (the discovery sections work on their own bars; the
-- module's hands stay off all of them — the recorder speaks for
-- the named bar every section shared).
check(#barMutations == 0,
  "P13: no bar mutations anywhere after the P13 cycle (got "
  .. #barMutations .. ": " .. table.concat(barMutations, ", ") .. ")")

-- ══════════════════════════════════════════════════════════════════════
-- H9: secret values and combat deferral (Dec 14 2026).
--
-- On 16001 a secret value reports type(v) == "number" and THROWS on any
-- relational comparison, so the proxies below are tables whose `type` is
-- reported as a number: reaching a comparison raises, screening first does
-- not. That makes these legs evaluation-order proofs, not value assertions.
--
-- ITS LIMIT, stated rather than hidden: a table proxy can only reproduce a
-- throw where the code COMPARES. `tonumber(table)` is nil and `x == false`
-- is an equality, so the draw-side screens (visibility, geometry, strata,
-- level) cannot be falsified this way — those legs assert the documented
-- behaviour and pass with the screens removed. The scan guard, the scan's
-- numeric screens and the reload deferral ARE falsified: see the mutations
-- in the card (A2/A3, B1, D2/D4/D5).
-- ══════════════════════════════════════════════════════════════════════
do
  local realType = rawget(_G, "type")
  local proxies = {}
  local function proxy(kind, label)
    local v = setmetatable({}, { __tostring = function() return label end })
    proxies[v] = kind
    return v
  end
  _G.issecretvalue = function(v) return proxies[v] ~= nil end
  _G.type = function(v)
    local k = proxies[v]
    if k ~= nil then return k end
    return realType(v)
  end
  local SEC_ID = proxy("number", "secret-id")
  local SEC_FLAG = proxy("number", "secret-flag")
  local SEC_XP = proxy("number", "secret-xp")

  -- ── H9-A. Scan() in combat does nothing at all. ─────────────────────
  combat = true
  XO.cache = { total = 77, count = 2, upgrades = { { questID = 1, title = "kept" } } }
  local numBefore = counts.num
  local okA = pcall(XO.Scan)
  check(okA, "H9-A1. Scan() in combat does not raise")
  check(counts.num == numBefore, "H9-A2. Scan() in combat makes no quest-log calls")
  check(XO.cache.total == 77 and XO.cache.count == 2
    and type(XO.cache.upgrades) == "table" and #XO.cache.upgrades == 1,
    "H9-A3. the cache is untouched, upgrades included")
  combat = false

  -- ── H9-B. Secret reads are screened; readable siblings still sum. ───
  XO.cache = { total = 0, count = 0, upgrades = {} }
  local origNumFn = C_QuestLog.GetNumQuestLogEntries
  C_QuestLog.GetNumQuestLogEntries = function()
    counts.num = counts.num + 1
    return SEC_ID
  end
  local okB0 = pcall(XO.Scan)
  check(okB0, "H9-B1. a secret quest count does not raise")
  check(XO.cache.total == 0 and XO.cache.count == 0,
    "H9-B2. a secret quest count leaves the cache alone")
  C_QuestLog.GetNumQuestLogEntries = origNumFn

  -- One of each secret shape. The stub NORMALISES (e.isHeader and true or
  -- false), so these legs override the accessors to hand the proxies through
  -- exactly as the client would.
  entries[5] = { title = "Quest D", questID = 104 }
  complete[104] = true
  rewards[103] = { SEC_XP, SEC_XP }
  rewards[104] = { 700, 700 }
  local origInfo, origComplete = C_QuestLog.GetInfo, C_QuestLog.IsComplete
  C_QuestLog.GetInfo = function(i)
    counts.info = counts.info + 1
    if i == 1 then return { title = "The Barrens", isHeader = SEC_FLAG, questLogIndex = i } end
    if i == 3 then return { title = "Quest B", questID = SEC_ID, isHeader = false, questLogIndex = i } end
    local e = entries[i]
    if not e then return nil end
    return { title = e.title, questID = e.questID, isHeader = false, questLogIndex = i }
  end
  C_QuestLog.IsComplete = function(id)
    counts.isComplete = counts.isComplete + 1
    if id == 101 then return SEC_FLAG end
    return complete[id] and true or false
  end

  local okB, cacheB = pcall(XO.Scan)
  check(okB, "H9-B3. secret header/id/complete/reward reads do not raise")
  check(okB and type(cacheB) == "table" and cacheB.total == 700
    and cacheB.count == 1,
    "H9-B4. only the readable quest sums (total "
    .. tostring(okB and cacheB and cacheB.total) .. ", count "
    .. tostring(okB and cacheB and cacheB.count) .. ")")

  -- restore the log
  C_QuestLog.GetInfo, C_QuestLog.IsComplete = origInfo, origComplete
  entries[5] = nil
  complete[104] = nil
  rewards[103] = { 500, 999999 }
  rewards[104] = nil

  -- ── H9-C. Draw() with secret StatusBar reads keeps the last state. ──
  -- NOTE: the frame the overlay actually paints on is whatever FindBar
  -- DISCOVERS — on this fake client that is the tracked-bar container, not
  -- the MainMenuExpBar the earlier sections use. The secrets go on the
  -- discovered frame, or they never reach the draw.
  XO.cache = { total = 4000, count = 3, upgrades = {} }
  xpNow, xpMax, combat = 1000, 4000, false
  bar:Show()
  XO.Draw()
  check(C.Visible(XO.overlay), "H9-C1. the overlay paints before the secret reads")
  local usedBar = XO.FindBar()
  check(type(usedBar) == "table", "H9-C1b. a bar was discovered")

  if type(usedBar) == "table" then
    local oShown = usedBar.IsShown
    usedBar.IsShown = function() return SEC_FLAG end
    local okC1 = pcall(XO.Draw)
    check(okC1, "H9-C2. a secret IsShown does not raise")
    check(C.Visible(XO.overlay), "H9-C3. a secret IsShown does NOT hide the overlay")
    usedBar.IsShown = oShown

    local oVisible = usedBar.IsVisible
    usedBar.IsVisible = function() return SEC_FLAG end
    local okC2 = pcall(XO.Draw)
    check(okC2, "H9-C4. a secret IsVisible does not raise")
    check(C.Visible(XO.overlay), "H9-C5. a secret IsVisible keeps the overlay up")
    usedBar.IsVisible = oVisible

    local oW, oH = usedBar.GetWidth, usedBar.GetHeight
    usedBar.GetWidth = function() return SEC_ID end
    usedBar.GetHeight = function() return SEC_ID end
    local okC3 = pcall(XO.Draw)
    check(okC3, "H9-C6. a secret width/height does not raise")
    check(C.Visible(XO.overlay),
      "H9-C7. a secret geometry read keeps the overlay up (reason "
      .. tostring(XO.state and XO.state.reason) .. ")")
    usedBar.GetWidth, usedBar.GetHeight = oW, oH

    local oStrata, oLevel = usedBar.GetFrameStrata, usedBar.GetFrameLevel
    usedBar.GetFrameStrata = function() return proxy("string", "secret-strata") end
    usedBar.GetFrameLevel = function() return SEC_ID end
    local okC4 = pcall(XO.Draw)
    check(okC4, "H9-C8. a secret strata/level does not raise")
    check(C.Visible(XO.overlay), "H9-C9. the draw still completes with secrets there")
    usedBar.GetFrameStrata, usedBar.GetFrameLevel = oStrata, oLevel
  end

  -- ── H9-D. /reload IN COMBAT defers the scan (audit Medium #2). ──────
  local origFindBar = XO.FindBar
  local findCalls = 0
  XO.FindBar = function(...)
    findCalls = findCalls + 1
    return origFindBar(...)
  end
  combat = true
  XO._runtime = false
  XO._scanDeferred = nil
  local numD = counts.num
  local okD = pcall(XO.EnableRuntime)
  check(okD, "H9-D1. EnableRuntime in combat does not raise")
  check(XO._scanDeferred == true, "H9-D2. the reload defers the scan")
  check(counts.num == numD, "H9-D3. no quest-log scan ran in combat")
  check(findCalls == 0, "H9-D4. no bar discovery ran in combat (got "
    .. tostring(findCalls) .. ")")

  combat = false
  C.FireScript(XO.events, "OnEvent", "PLAYER_REGEN_ENABLED")
  C.FireScript(XO.events, "OnUpdate", 0.3)
  check(counts.num > numD, "H9-D5. the deferred scan runs when combat ends")
  check(C.Visible(XO.overlay), "H9-D6. and the overlay paints")

  -- ── H9-E. ProbeLine() never walks containers in combat. ─────────────
  findCalls = 0
  combat = true
  local okE, line = pcall(XO.ProbeLine)
  check(okE, "H9-E1. ProbeLine in combat does not raise")
  check(findCalls == 0, "H9-E2. ProbeLine in combat performs no bar discovery (got "
    .. tostring(findCalls) .. ")")
  check(type(line) == "string", "H9-E3. the probe line still answers")
  combat = false
  XO.FindBar = origFindBar

  _G.type = realType
  _G.issecretvalue = nil
end

-- ── B4-50: processPending catches Scan/Draw errors & EnableRuntime reuses overlay ──
do
  local reported = {}
  local savedReport = pkg.ReportCaughtError
  pkg.ReportCaughtError = function(where, err) reported[#reported + 1] = { where, tostring(err) } end
  local origScan, origDraw = XO.Scan, XO.Draw
  XO.Scan = function() error("scan-boom") end
  XO.Draw = function() error("draw-boom") end
  combat = false
  XO._pendingScan, XO._pendingDraw = true, true
  local okP = pcall(XO.ProcessPending)
  XO.Scan, XO.Draw = origScan, origDraw
  pkg.ReportCaughtError = savedReport
  check(okP and #reported == 2 and reported[1][1] == "XpOverlay.Scan" and reported[2][1] == "XpOverlay.Draw",
    "B4-50: processPending catches and reports Scan and Draw errors")

  -- Partial-failure retry reuses existing XO.overlay instead of leaking duplicate frames
  local existingOverlay = XO.overlay
  local createCalls = 0
  local savedCF = rawget(_G, "CreateFrame")
  rawset(_G, "CreateFrame", function(kind, name, parent)
    if name == "MightiePackXpOverlay" then createCalls = createCalls + 1 end
    return savedCF(kind, name, parent)
  end)
  XO._runtime = false
  XO.EnableRuntime()
  rawset(_G, "CreateFrame", savedCF)
  check(createCalls == 0 and XO.overlay == existingOverlay,
    "B4-50: EnableRuntime reuses existing XO.overlay on retry")
end

if failed == 0 then
  print("xp_turnin_overlay_spec: ok")
else
  print(("xp_turnin_overlay_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
