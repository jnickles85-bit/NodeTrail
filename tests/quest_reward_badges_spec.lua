-- quest_reward_badges_spec.lua — Phase 4 PR #2: Quest reward off-spec badges
-- + Minimap button outer-rim orbit.
--
-- Covers:
--   A. Minimap outer-rim orbit (UI.lua): radius scales to Minimap size (+7 pad),
--      falls back cleanly on nil/0/secret dimensions, survives drag & resize.
-- B. Quest Turn-in off-spec badges (QuestInfoFrame.questLog = false):
--      OS+ (sky-blue) pill at TOPLEFT for off-spec UPGRADE only (S4: OS? retired);
--      never double-badges Main-spec upgrades, skips currency & hidden buttons,
--      zero collision with Touchstone's TOPRIGHT/BOTTOMRIGHT marks.
--   C. Quest Log context switch (QuestInfoFrame.questLog = true): reads ONLY
--      GetQuestLogItemLink and fails closed (never falls back to GetQuestItemLink).
--   D. Teardown, secret values, combat deferral, live Off-spec & Pack Settings
--      toggle, /mp status probe, and Pack Settings layout checks.

local src = debug.getinfo(1, "S").source:gsub("^@", ""):gsub("\\", "/")
local root = src:match("^(.*)/tests/[^/]+$") or "."

local failed = 0
local passed = 0
local function check(cond, msg)
  if cond then
    passed = passed + 1
  else
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install({ width = 1920, height = 1080 })
do
  local origCF = CreateFrame
  CreateFrame = function(ftype, name, parent, tmpl)
    local f = origCF(ftype, name, parent, tmpl)
    if type(f) == "table" then
      if type(f.RegisterForDrag) ~= "function" then f.RegisterForDrag = function() end end
      if type(f.RegisterForClicks) ~= "function" then f.RegisterForClicks = function() end end
      if type(f.SetHighlightTexture) ~= "function" then f.SetHighlightTexture = function() end end
      if type(f.HookScript) ~= "function" then
        f.HookScript = function(self, ev, fn)
          local prev = self.scripts and self.scripts[ev]
          self:SetScript(ev, function(...)
            if type(prev) == "function" then prev(...) end
            return fn(...)
          end)
        end
      end
    end
    return f
  end
end

tinsert, tremove, tsort = table.insert, table.remove, table.sort
format = string.format
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end

GetAddOnMetadata = function(name, what)
  if name ~= "MightiePack" then return nil end
  if what == "Version" then return "9.9.9" end
  if what == "Interface" then return "16001" end
  return nil
end

-- Client globals controllable by test sections.
local secretSet = {}
issecretvalue = function(v)
  return v ~= nil and secretSet[v] == true
end

local combatLocked = false
InCombatLockdown = function() return combatLocked end

local playerClassToken = "PALADIN"
UnitClass = function() return "Paladin", playerClassToken end

local itemEquipLocs = {
  [1001] = "INVTYPE_WAIST",   -- Off-spec Holy upgrade (Cloth belt)
  [1002] = "INVTYPE_HAND",    -- Off-spec Holy trade-off (Cloth gloves)
  [1003] = "INVTYPE_CHEST",   -- Main-spec Prot upgrade (Plate chest)
  [1004] = "INVTYPE_FEET",    -- Not an upgrade for either spec
  [1005] = "INVTYPE_HEAD",    -- Quest-log off-spec upgrade
  [1006] = "INVTYPE_WRIST",   -- Stale dialog link (must not leak in questLog)
}
C_Item = {
  GetItemInfoInstant = function(id)
    local loc = itemEquipLocs[id]
    if not loc then return nil end
    return id, "Armor", "Cloth", loc
  end,
}

local dialogLinks = {}
local logLinks = {}
local dialogReadCalls = 0
local logReadCalls = 0

GetQuestItemLink = function(qtype, idx)
  dialogReadCalls = dialogReadCalls + 1
  return dialogLinks[tostring(qtype) .. ":" .. tostring(idx)]
end

GetQuestLogItemLink = function(qtype, idx)
  logReadCalls = logReadCalls + 1
  return logLinks[tostring(qtype) .. ":" .. tostring(idx)]
end

local hookedGlobals = {}
hooksecurefunc = function(name, fn)
  local orig = rawget(_G, name)
  if type(orig) == "function" then
    rawset(_G, name, function(...)
      local r1, r2 = orig(...)
      fn(...)
      return r1, r2
    end)
    hookedGlobals[name] = (hookedGlobals[name] or 0) + 1
  end
end

QuestInfo_ShowRewards = function() end
QuestInfo_Display = function() end

-- Build mock Minimap BEFORE loading Touchstone so CreateMinimapButton uses it.
local minimapW, minimapH = 198, 198
local minimapCenterX, minimapCenterY = 1800, 960
local cursorX, cursorY = 1800, 1060
Minimap = CreateFrame("Frame", "Minimap")
Minimap.GetWidth = function() return minimapW end
Minimap.GetHeight = function() return minimapH end
Minimap.GetCenter = function() return minimapCenterX, minimapCenterY end
Minimap.GetEffectiveScale = function() return 1 end
GetCursorPosition = function() return cursorX, cursorY end

-- Mock Quest reward frames.
local function makeRewardButton(name, qtype, id, objectType)
  local b = CreateFrame("Button", name)
  b.type = qtype
  b.objectType = objectType
  b._id = id
  b.GetID = function(self) return self._id end
  b._level = 5
  b.GetFrameLevel = function(self) return self._level end
  b:Show()
  return b
end

local questRewardsFrame = CreateFrame("Frame", "QuestInfoRewardsFrame")
questRewardsFrame.RewardButtons = {}
questRewardsFrame:Hide()
_G["QuestInfoRewardsFrame"] = questRewardsFrame

local mapRewardsFrame = CreateFrame("Frame", "MapQuestInfoRewardsFrame")
mapRewardsFrame.RewardButtons = {}
mapRewardsFrame:Hide()
_G["MapQuestInfoRewardsFrame"] = mapRewardsFrame

local questInfoFrame = { questLog = false, rewardsFrame = questRewardsFrame }
_G["QuestInfoFrame"] = questInfoFrame

-- Load the full addon in TOC order.
MightiePackDB = { modules = { Touchstone = true, Forager = true }, seen = { firstRun = true }, bugCount = 0 }
StatForgeDB = { ui = { scale = 1 }, firstUse = false, minimapAngle = 90 }
ChestAdvisorDB = { role = {} }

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

local SF = rawget(_G, "StatForge")
local QR = pkg.QuestRewards
local OS = pkg.OffSpec

check(type(SF) == "table", "StatForge loaded")
check(type(QR) == "table", "pkg.QuestRewards loaded")
check(type(OS) == "table", "pkg.OffSpec loaded")

-- ── SECTION A: Minimap button outer-rim orbit ─────────────────────────────
check(type(SF.MinimapRadius) == "function", "A1: SF.MinimapRadius is exported")

local rx, ry = SF.MinimapRadius()
check(rx == 106 and ry == 106,
  ("A2: 198x198 Forever Minimap yields outer-rim radius 106 (got %s, %s)"):format(tostring(rx), tostring(ry)))

minimapW, minimapH = 140, 140
rx, ry = SF.MinimapRadius()
check(rx == 77 and ry == 77,
  ("A3: 140x140 Classic Minimap yields outer-rim radius 77 (got %s, %s)"):format(tostring(rx), tostring(ry)))

minimapW, minimapH = 0, nil
rx, ry = SF.MinimapRadius()
check(rx == 80 and ry == 80,
  ("A4: zero/nil Minimap dimensions fall back to 80 (got %s, %s)"):format(tostring(rx), tostring(ry)))

local secretDim = 999
secretSet[secretDim] = true
minimapW, minimapH = secretDim, secretDim
rx, ry = SF.MinimapRadius()
check(rx == 80 and ry == 80,
  ("A5: secret Minimap dimensions fall back to 80 (got %s, %s)"):format(tostring(rx), tostring(ry)))
secretSet[secretDim] = nil

-- Create minimap button on Forever 198x198 minimap at angle 90 (12 o'clock).
minimapW, minimapH = 198, 198
StatForgeDB.minimapAngle = 90
local mBtn = SF.CreateMinimapButton()
check(type(mBtn) == "table", "A6: StatForgeMinimapButton builds")
if type(mBtn) == "table" and type(mBtn.points) == "table" and mBtn.points[1] then
  local p = mBtn.points[1]
  local px, py = p[4] or 0, p[5] or 0
  local dist = math.sqrt(px * px + py * py)
  check(p[1] == "CENTER" and math.abs(dist - 106) < 0.01 and py > 105,
    ("A7: initial placement sits on outer rim at r=106, 12 o'clock (got %.2f, %.2f, r=%.2f)"):format(px, py, dist))
end

-- Drag to 3 o'clock (angle 0) and confirm radius stays on outer rim (106).
cursorX, cursorY = minimapCenterX + 120, minimapCenterY
if type(mBtn) == "table" and type(mBtn.scripts) == "table" then
  local onDragStart = mBtn.scripts["OnDragStart"]
  local onDragStop = mBtn.scripts["OnDragStop"]
  check(type(onDragStart) == "function" and type(onDragStop) == "function",
    "A8: minimap button has drag handlers")
  if onDragStart then
    onDragStart(mBtn)
    local onUpdate = mBtn.scripts["OnUpdate"]
    check(type(onUpdate) == "function", "A9: drag installs OnUpdate")
    if onUpdate then onUpdate(mBtn, 0.016) end
    if onDragStop then onDragStop(mBtn) end
    check(mBtn.scripts["OnUpdate"] == nil, "A10: OnDragStop removes OnUpdate")
    local p = mBtn.points and mBtn.points[1]
    local px, py = p and p[4] or 0, p and p[5] or 0
    local dist = math.sqrt(px * px + py * py)
    check(math.abs(dist - 106) < 0.01 and px > 105,
      ("A11: dragged button stays on outer rim at r=106, 3 o'clock (got %.2f, %.2f, r=%.2f)"):format(px, py, dist))
  end
end

-- Resize Minimap to 220x220 and call SF.UpdateMinimapButton -> snaps to r=117.
minimapW, minimapH = 220, 220
SF.UpdateMinimapButton()
if type(mBtn) == "table" and type(mBtn.points) == "table" and mBtn.points[1] then
  local p = mBtn.points[1]
  local dist = math.sqrt((p[4] or 0)^2 + (p[5] or 0)^2)
  check(math.abs(dist - 117) < 0.01,
    ("A12: UpdateMinimapButton re-snaps to resized outer rim r=117 (got %.2f)"):format(dist))
end

-- ── SECTION B: Quest Turn-in off-spec badges ──────────────────────────────
-- Stub ChestAdvisor._judgeQuestReward cleanly so verdicts are deterministic
-- while still exercising the real OffSpec.EvaluateLink + QuestRewards pipeline.
local ca = rawget(_G, "ChestAdvisor")
check(type(ca) == "table", "B0: ChestAdvisor loaded")

local origJudge = ca._judgeQuestReward
local origBuildSpec = ca.buildSpec
local origReadWorn = ca._readWornLinks

ca.buildSpec = function()
  return {
    class = "PALADIN",
    role = "tank",
    clientRole = "TANK",
    weightsKey = "tank",
    level = 44,
    context = "dungeon",
  }
end
ca._readWornLinks = function() return {} end
ca._judgeQuestReward = function(_, _, id, spec)
  local wk = spec and spec.weightsKey or ""
  if id == 1001 then
    if wk == "holy" then return "UPGRADE", "+9 Intellect, +12 Healing" end
    return "NOT_UPGRADE", "cloth: you're wearing plate"
  elseif id == 1002 then
    if wk == "holy" then return "TRADE_OFF", "+6 Intellect vs -4 Spirit" end
    return "NOT_UPGRADE", "cloth: you're wearing plate"
  elseif id == 1003 then
    -- Main-spec UPGRADE and also Holy upgrade -> must NOT show OS+ pill!
    return "UPGRADE", "+20 Stamina"
  elseif id == 1005 then
    if wk == "holy" then return "UPGRADE", "+15 Healing" end
    return "NOT_UPGRADE", "cloth"
  elseif id == 1006 then
    if wk == "holy" then return "UPGRADE", "stale dialog item" end
    return "NOT_UPGRADE", "stale"
  end
  return "NOT_UPGRADE", "worse stats"
end

-- Arm runtime explicitly (simulating post-ADDON_LOADED).
QR.EnableRuntime()
check(QR._runtime == true, "B1: QuestRewards runtime armed")
check(hookedGlobals["QuestInfo_ShowRewards"] ~= nil, "B2: hooked QuestInfo_ShowRewards")
check(hookedGlobals["QuestInfo_Display"] ~= nil, "B3: hooked QuestInfo_Display")

-- Configure Holy off-spec.
local okSet, entry = OS.Set("holy")
check(okSet and type(entry) == "table" and entry.key == "holy", "B4: Off-spec set to Holy")

-- Populate 5 reward buttons on QuestInfoRewardsFrame (dialog context).
local btn1 = makeRewardButton("QuestInfoItem1", "choice", 1, "item")
local btn2 = makeRewardButton("QuestInfoItem2", "choice", 2, "item")
local btn3 = makeRewardButton("QuestInfoItem3", "choice", 3, "item")
local btn4 = makeRewardButton("QuestInfoItem4", "reward", 1, "item")
local btn5 = makeRewardButton("QuestInfoItem5", "reward", 2, "currency")
local btn6 = makeRewardButton("QuestInfoItem6", "choice", 4, "item")
btn6:Hide()

questRewardsFrame.RewardButtons = { btn1, btn2, btn3, btn4, btn5, btn6 }
dialogLinks = {
  ["choice:1"] = "|cffffffff|Hitem:1001::::::::44:::::|h[Lilac Sash]|h|r",
  ["choice:2"] = "|cffffffff|Hitem:1002::::::::44:::::|h[Gemmed Gloves]|h|r",
  ["choice:3"] = "|cffffffff|Hitem:1003::::::::44:::::|h[Vanguard Breastplate]|h|r",
  ["reward:1"] = "|cffffffff|Hitem:1004::::::::44:::::|h[Worn Boots]|h|r",
  ["choice:4"] = "|cffffffff|Hitem:1001::::::::44:::::|h[Hidden Duplicate]|h|r",
}
logLinks = {}

questInfoFrame.questLog = false
questInfoFrame.rewardsFrame = questRewardsFrame
questRewardsFrame:Show()
dialogReadCalls, logReadCalls = 0, 0

local ran = QR.Refresh()
check(ran == true, "B5: QuestRewards.Refresh ran for visible turn-in panel")
check(dialogReadCalls > 0 and logReadCalls == 0,
  ("B6: dialog context calls GetQuestItemLink only (dialog=%d, log=%d)"):format(dialogReadCalls, logReadCalls))

local st = QR.State()
check(st.walked == 5, ("B7: walked 5 visible buttons (skipped hidden btn6); got %d"):format(st.walked))
check(st.shown == 1 and st.upgrades == 1 and st.tradeoffs == nil,
  ("B8: stamped 1 pill (1 OS+; off-spec TRADE_OFF unmarked under S4); got shown=%d up=%d tr=%s")
    :format(st.shown, st.upgrades, tostring(st.tradeoffs)))

-- Verify btn1 got sky-blue OS+ at TOPLEFT (never TOPRIGHT/BOTTOMRIGHT).
check(btn1.__mightiePackQuestOffSpec == "UPGRADE", "B9: btn1 tagged UPGRADE")
check(type(btn1.MightiePackQuestOffSpecPill) == "table" and btn1.MightiePackQuestOffSpecPill:IsShown(),
  "B10: btn1 OS+ pill frame shown")
check(type(btn1.MightiePackQuestOffSpecText) == "table" and btn1.MightiePackQuestOffSpecText:GetText() == "OS+",
  "B11: btn1 pill text is OS+")
if type(btn1.MightiePackQuestOffSpecBack) == "table" and type(btn1.MightiePackQuestOffSpecBack.colorTexture) == "table" then
  local c = btn1.MightiePackQuestOffSpecBack.colorTexture
  check(c[1] < 0.15 and c[2] < 0.15 and c[3] < 0.15 and (c[4] or 0) >= 0.85,
    ("B11b: OS+ pill backdrop is dark ledger #0E0D0C, not white fallback (got %.3f, %.3f, %.3f, %.2f)")
      :format(c[1] or -1, c[2] or -1, c[3] or -1, c[4] or -1))
else
  check(false, "B11b: btn1 pill backdrop recorded colorTexture")
end
if type(pkg.Theme) == "table" and type(pkg.Theme.R) == "function" then
  local pr, pg, pb, pa = pkg.Theme.R("offSpecPillBg")
  check(pr < 0.15 and pg < 0.15 and pb < 0.15 and pa >= 0.85,
    ("B11c: Theme.R('offSpecPillBg') resolves to dark craft panelDeep (got %.3f, %.3f, %.3f, %.2f)")
      :format(pr or -1, pg or -1, pb or -1, pa or -1))
end
do
  local Marks = rawget(_G, "TouchstoneMarks")
  check(type(Marks) == "table" and Marks.__mightiePackGlowSuppressed == true,
    "B11d: TouchstoneMarks.Attach post-hook installed to hide boxy square glow")
  if type(Marks) == "table" and type(Marks.Attach) == "function" then
    local sampleBtn = makeRewardButton("QuestGlowCheckBtn", "choice", 9, "item")
    local arrow = Marks.Attach(sampleBtn)
    check(type(arrow) == "table" and type(arrow.__glow) == "table", "B11e: Marks.Attach built arrow frame")
    if type(arrow) == "table" then
      check(arrow.__glow:IsShown() == false,
        "B11f: boxy 25x25 green square glow (__glow) is hidden on attach")
      check(arrow.__arrow:IsShown() == true and arrow.__dark:IsShown() == true,
        "B11g: bright upgrade arrow and dark contrast backing stay shown")
    end
    Marks.Detach(sampleBtn)
  end
end
if type(btn1.MightiePackQuestOffSpecPill) == "table" and btn1.MightiePackQuestOffSpecPill.points[1] then
  local pt = btn1.MightiePackQuestOffSpecPill.points[1]
  check(pt[1] == "TOPLEFT" and pt[3] == "TOPLEFT",
    ("B12: OS+ pill anchors at TOPLEFT clear of Touchstone marks (got %s -> %s)"):format(tostring(pt[1]), tostring(pt[3])))
end

-- Verify btn2 (off-spec TRADE_OFF) got NO badge (S4: OS? retired).
check(btn2.__mightiePackQuestOffSpec == nil, "B13: btn2 (off-spec TRADE_OFF) tagged nil under S4")
check(btn2.MightiePackQuestOffSpecText == nil
    or btn2.MightiePackQuestOffSpecText:IsShown() == false
    or btn2.MightiePackQuestOffSpecText:GetText() ~= "OS?",
  "B14: btn2 draws no OS? pill (OS? retired)")

-- Verify btn3 (Main-spec UPGRADE) got NO off-spec pill.
check(btn3.__mightiePackQuestOffSpec == nil, "B15: Main-spec UPGRADE does not get double-badged with OS+")
check(btn3.MightiePackQuestOffSpecPill == nil or not btn3.MightiePackQuestOffSpecPill:IsShown(),
  "B16: btn3 pill absent/hidden")

-- Verify btn4 (NOT_UPGRADE) and btn5 (currency) and btn6 (hidden) got NO pills.
check(btn4.__mightiePackQuestOffSpec == nil, "B17: NOT_UPGRADE gets no pill")
check(btn5.__mightiePackQuestOffSpec == nil, "B18: currency button skipped")
check(btn6.__mightiePackQuestOffSpec == nil, "B19: hidden button skipped")

-- ── SECTION C: Quest Log context switch & fail-closed ─────────────────────
questRewardsFrame:Hide()
check(btn1.__mightiePackQuestOffSpec == nil and not btn1.MightiePackQuestOffSpecPill:IsShown(),
  "C1: OnHide clears pooled reward pills immediately")

local mapBtn1 = makeRewardButton("MapQuestInfoItem1", "choice", 1, "item")
mapRewardsFrame.RewardButtons = { mapBtn1 }
questInfoFrame.questLog = true
questInfoFrame.rewardsFrame = mapRewardsFrame
mapRewardsFrame:Show()

-- Fail-closed test: GetQuestLogItemLink returns nil while GetQuestItemLink still has a stale link.
dialogLinks = { ["choice:1"] = "|cffffffff|Hitem:1006::::::::44:::::|h[Stale Dialog Helm]|h|r" }
logLinks = {}
dialogReadCalls, logReadCalls = 0, 0
QR.Refresh()
check(logReadCalls == 1 and dialogReadCalls == 0,
  ("C2: questLog context reads GetQuestLogItemLink only (log=%d, dialog=%d)"):format(logReadCalls, dialogReadCalls))
check(mapBtn1.__mightiePackQuestOffSpec == nil and QR.State().shown == 0,
  "C3: missing questLog link fails closed (never falls back to stale dialog link)")

-- Valid questLog link -> stamps OS+ cleanly.
logLinks = { ["choice:1"] = "|cffffffff|Hitem:1005::::::::44:::::|h[Mooncloth Circlet]|h|r" }
QR.Refresh()
check(mapBtn1.__mightiePackQuestOffSpec == "UPGRADE" and QR.State().shown == 1,
  "C4: valid questLog off-spec upgrade stamps OS+ pill")

-- ── SECTION D: Secret values, combat deferral, live toggles & UI ──────────
-- D1: Secret-value link is ignored cleanly.
local secretLink = "|cffffffff|Hitem:1005::::::::44:::::|h[Secret Helm]|h|r"
secretSet[secretLink] = true
logLinks = { ["choice:1"] = secretLink }
QR.Refresh()
check(mapBtn1.__mightiePackQuestOffSpec == nil and QR.State().shown == 0,
  "D1: secret-value quest reward link is screened and skipped")
secretSet[secretLink] = nil

-- D2: Combat lockdown defers refresh; PLAYER_REGEN_ENABLED flushes it.
logLinks = { ["choice:1"] = "|cffffffff|Hitem:1005::::::::44:::::|h[Mooncloth Circlet]|h|r" }
combatLocked = true
local combatRan = QR.Refresh()
check(combatRan == false and QR.State().deferred == true and mapBtn1.__mightiePackQuestOffSpec == nil,
  "D2: InCombatLockdown defers quest pill refresh cleanly")
combatLocked = false
local evFrame = QR._eventFrame()
check(type(evFrame) == "table" and type(evFrame.scripts) == "table" and type(evFrame.scripts["OnEvent"]) == "function",
  "D3: event frame registered")
if evFrame and evFrame.scripts and evFrame.scripts["OnEvent"] then
  evFrame.scripts["OnEvent"](evFrame, "PLAYER_REGEN_ENABLED")
end
check(QR.State().deferred == false and mapBtn1.__mightiePackQuestOffSpec == "UPGRADE",
  "D4: PLAYER_REGEN_ENABLED flushes deferred refresh and stamps OS+")

-- D5: QUEST_FINISHED clears active pills.
if evFrame and evFrame.scripts and evFrame.scripts["OnEvent"] then
  evFrame.scripts["OnEvent"](evFrame, "QUEST_FINISHED")
end
check(mapBtn1.__mightiePackQuestOffSpec == nil and QR.State().shown == 0,
  "D5: QUEST_FINISHED tears down active pills")

-- D6: OffSpec.Set refreshes open quest frame live!
OS.Set("holy")
check(mapBtn1.__mightiePackQuestOffSpec == "UPGRADE" and QR.State().shown == 1,
  "D6: OffSpec.Set('holy') refreshes visible quest frame live")
OS.Set("off")
check(mapBtn1.__mightiePackQuestOffSpec == nil and QR.State().shown == 0,
  "D7: OffSpec.Set('off') clears visible quest pills live")
OS.Set("holy")
check(mapBtn1.__mightiePackQuestOffSpec == "UPGRADE",
  "D8: OffSpec.Set('holy') restores pills live")

-- D9: Live setting toggle + /mp status probe line.
local probeOn = pkg.QuestRewardsProbeLine()
check(probeOn == "quest rewards: on (shown 1, upgrades 1)",
  ("D9: probe line when enabled (got '%s')"):format(tostring(probeOn)))

QR.SetEnabled(false)
check(QR.Enabled() == false and mapBtn1.__mightiePackQuestOffSpec == nil,
  "D10: SetEnabled(false) clears pills immediately")
check(pkg.QuestRewardsProbeLine() == "quest rewards: off",
  ("D11: probe line when disabled (got '%s')"):format(tostring(pkg.QuestRewardsProbeLine())))

QR.SetEnabled(true)
check(QR.Enabled() == true and mapBtn1.__mightiePackQuestOffSpec == "UPGRADE",
  "D12: SetEnabled(true) re-stamps pills live")

-- D13: Pack Settings panel contains QuestRewards checkbox with real non-overlapping geometry.
pcall(pkg.EnableModules)
local W = pkg.Window
W.Open("settings")
local boxes = pkg.optionsBoxes
check(type(boxes) == "table" and type(boxes.QuestRewards) == "table",
  "D13: Pack Settings builds boxes.QuestRewards checkbox")
if type(boxes) == "table" and boxes.QuestRewards and boxes.LootRoll and boxes.OffSpec then
  local rl, rq, ro = C.Rect(boxes.LootRoll), C.Rect(boxes.QuestRewards), C.Rect(boxes.OffSpec)
  check(not C.Overlaps(boxes.LootRoll, boxes.QuestRewards) and rq.top <= rl.bottom,
    ("D14: QuestRewards checkbox sits strictly below LootRoll (LR=%.1f..%.1f, QR=%.1f..%.1f)")
      :format(rl.top, rl.bottom, rq.top, rq.bottom))
  check(not C.Overlaps(boxes.QuestRewards, boxes.OffSpec) and ro.top <= rq.bottom,
    ("D15: OffSpec button sits strictly below QuestRewards (QR=%.1f..%.1f, OS=%.1f..%.1f)")
      :format(rq.top, rq.bottom, ro.top, ro.bottom))
end

-- ═══════════════════════════════════════════════════════════════════════
-- M10 (Dec 14 2026): item-data arrival is watched, and a mid-combat refresh
-- preserves the pills it cannot restamp.
-- ═══════════════════════════════════════════════════════════════════════
do
  local m10ev = QR._eventFrame()
  -- The fake client records registrations on frame._registered.
  local reg = type(m10ev) == "table" and type(m10ev._registered) == "table"
    and m10ev._registered or nil
  check(reg ~= nil and reg["GET_ITEM_INFO_RECEIVED"] == true,
    "M10-A1: GET_ITEM_INFO_RECEIVED is registered (item data arriving restamps the pill)")
  check(reg ~= nil and reg["ITEM_DATA_LOAD_RESULT"] == true,
    "M10-A2: ITEM_DATA_LOAD_RESULT is registered")

  -- B. A refresh that fires mid-fight must not wipe pills it cannot restamp.
  OS.Set("holy")
  check(mapBtn1.__mightiePackQuestOffSpec == "UPGRADE",
    "M10-B1: baseline: the pill is stamped out of combat")
  combatLocked = true
  local m10Ran = QR.Refresh()
  check(m10Ran == false, "M10-B2: a mid-combat Refresh returns false")
  check(QR.State().deferred == true, "M10-B3: and sets the deferral")
  check(mapBtn1.__mightiePackQuestOffSpec == "UPGRADE",
    "M10-B4: the visible pill SURVIVES the combat refresh (before M10, Clear ran first and wiped it)")
  check(QR.State().shown == 1, "M10-B5: and it is still counted as shown")
  combatLocked = false
  if type(m10ev) == "table" and type(m10ev.scripts) == "table"
    and type(m10ev.scripts["OnEvent"]) == "function" then
    m10ev.scripts["OnEvent"](m10ev, "PLAYER_REGEN_ENABLED")
  end
  check(QR.State().deferred == false and mapBtn1.__mightiePackQuestOffSpec == "UPGRADE",
    "M10-B6: PLAYER_REGEN_ENABLED re-runs the refresh cleanly")
  OS.Set("off")
end

-- Restore stubs cleanly.
ca._judgeQuestReward = origJudge
ca.buildSpec = origBuildSpec
ca._readWornLinks = origReadWorn

-- B4-48: throwing C_Timer.After falls back to immediate refresh
do
  OS.Set("holy")
  local savedTimer = rawget(_G, "C_Timer")
  rawset(_G, "C_Timer", { After = function() error("timer boom") end })
  local evF = QR._eventFrame()
  local before = QR.State().refreshed
  if evF and evF.scripts and evF.scripts["OnEvent"] then
    evF.scripts["OnEvent"](evF, "QUEST_DETAIL")
  end
  rawset(_G, "C_Timer", savedTimer)
  OS.Set("off")
  check(QR.State().refreshed > before,
    "B4-48: QuestRewards falls back to immediate refresh when C_Timer.After throws")
end

if failed == 0 then
  print(("quest_reward_badges_spec: ok (%d/%d checks)"):format(passed, passed))
else
  print(("quest_reward_badges_spec: %d of %d check(s) failed"):format(failed, passed + failed))
  os.exit(1)
end
