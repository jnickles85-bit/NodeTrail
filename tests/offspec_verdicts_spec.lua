-- offspec_verdicts_spec.lua — Dual-Spec / Off-Spec Gear Verdicts
-- (Modules/OffSpec/Core.lua, feat/dual-spec-offspec).
--
-- Pins:
--   A. Real TOC load, default off, Pack Settings boxes.OffSpec, /mp status line
--   B. Set/alias/clear/invalid + OS.Cycle() + per-character ChestAdvisorDB.offSpec
--   C. OS.EvaluateLink: Off-spec UPGRADE, Off-spec TRADE_OFF, Main-spec UPGRADE
--      suppression, same-spec suppression, Touchstone-off guard, secret-value guard,
--      re-entrancy guard
--   D. Tooltip hook: appends sky-blue Off-spec line, skips scan tooltips, dedups
--   E. Slash command /mp offspec [spec|off|invalid] updates Pack Settings live
--
-- Run from the repo root:  lua5.1 tests/offspec_verdicts_spec.lua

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

local currentClass = "PALADIN"
UnitClass = function() return currentClass, currentClass end
UnitLevel = function() return 60 end

GetAddOnMetadata = function(name, what)
  if name ~= "MightiePack" then return nil end
  if what == "Version" then return "0.3.93-dev" end
  if what == "Interface" then return "16001" end
  return nil
end
tinsert, tremove, tsort = table.insert, table.remove, table.sort
format = string.format
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end

MightiePackDB = { modules = { Touchstone = true }, seen = { firstRun = true }, bugCount = 0 }
StatForgeDB = { ui = { scale = 1 }, firstUse = false }
ChestAdvisorDB = { role = {} }

local postCalls = {}
Enum = { TooltipDataType = { Item = 0 } }
TooltipDataProcessor = {
  AddTooltipPostCall = function(dt, fn)
    postCalls[#postCalls + 1] = { dataType = dt, fn = fn }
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

local toc = assert(io.open(root .. "/MightiePack/MightiePack.toc", "r"))
local tocText = toc:read("*a")
toc:close()
for line in tocText:gmatch("[^\r\n]+") do
  local t = line:gsub("^%s+", ""):gsub("%s+$", "")
  if t ~= "" and not t:match("^##") then loadFile(t) end
end
check(pcall(pkg.EnableModules), "A. enabled modules start cleanly")

local OS = pkg.OffSpec
local W = pkg.Window
check(type(OS) == "table", "A. pkg.OffSpec exists")
check(OS.Get() == nil and OS.Label() == "Off", "A. off-spec defaults to Off")
check(OS.EnableRuntime() == true, "A. EnableRuntime succeeds")
check(OS._hooked == true, "A. TooltipDataProcessor post-call hook registered")

W.Open("settings")
local boxes = pkg.optionsBoxes
check(type(boxes) == "table" and type(boxes.OffSpec) == "table",
  "A. Pack Settings exposes boxes.OffSpec dropdown face")
if boxes and boxes.OffSpec then
  check(boxes.OffSpec:GetText() == "Off", "A. boxes.OffSpec initially displays 'Off'")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- B. PERSISTENCE, ALIASES, CYCLING ACROSS HYBRID CLASSES
-- ═══════════════════════════════════════════════════════════════════════════════
local ok1, e1 = OS.Set("heal")
check(ok1 == true and type(e1) == "table" and e1.key == "holy",
  "B. Paladin alias 'heal' resolves to 'holy' (got " .. tostring(e1 and e1.key) .. ")")
check(ChestAdvisorDB.offSpec == "holy", "B. persisted to per-character ChestAdvisorDB.offSpec")
check(OS.Label() == "Holy", "B. Label() returns 'Holy'")
check(boxes.OffSpec:GetText() == "Holy", "B. Pack Settings button updates live to 'Holy'")

local okBad, _, errBad = OS.Set("not_a_real_spec")
check(okBad == false and type(errBad) == "string", "B. invalid spec rejected cleanly")
check(ChestAdvisorDB.offSpec == "holy", "B. invalid spec does not clobber existing off-spec")

local okClr, eClr = OS.Set("off")
check(okClr == true and eClr == nil and ChestAdvisorDB.offSpec == nil, "B. Set('off') clears off-spec")
check(boxes.OffSpec:GetText() == "Off", "B. Pack Settings button returns live to 'Off'")

-- Choosing through the dropdown menu itself (audit A-02): open the
-- face, click a spec row, the saved off-spec and the face follow;
-- click the Off row, both clear.
do
  local dd = boxes.OffSpec._dropdown
  check(type(dd) == "table" and type(dd.rows) == "table",
    "B2. the Off-spec face carries its dropdown handle")
  local function clickRow(value)
    if type(dd) ~= "table" then return false end
    if type(boxes.OffSpec.scripts) == "table"
      and type(boxes.OffSpec.scripts.OnClick) == "function" then
      boxes.OffSpec.scripts.OnClick(boxes.OffSpec) -- open the menu
    end
    for _, r in ipairs(dd.rows or {}) do
      if type(r) == "table" and type(r._entry) == "table"
        and r._entry.value == value and type(r.scripts) == "table"
        and type(r.scripts.OnClick) == "function" then
        r.scripts.OnClick(r)
        return true
      end
    end
    return false
  end
  check(clickRow("holy"), "B2. the menu offers a Holy row")
  check(ChestAdvisorDB.offSpec == "holy",
    "B2. choosing Holy in the menu persists it (got "
    .. tostring(ChestAdvisorDB.offSpec) .. ")")
  check(boxes.OffSpec:GetText() == "Holy",
    "B2. the face restates 'Holy' after the menu pick")
  check(clickRow("off"), "B2. the menu offers an Off row")
  check(ChestAdvisorDB.offSpec == nil,
    "B2. choosing Off in the menu clears the off-spec")
  check(boxes.OffSpec:GetText() == "Off",
    "B2. the face restates 'Off' after clearing")
end

-- Cycle through all 5 Paladin specs and wrap back to Off
local seenKeys = {}
for _ = 1, 5 do
  local entry = OS.Cycle()
  check(type(entry) == "table", "B. Paladin Cycle step yields spec entry")
  if entry then seenKeys[#seenKeys + 1] = entry.key end
end
check(#seenKeys == 5, "B. Paladin cycles through all 5 shipped specs")
local wrapped = OS.Cycle()
check(wrapped == nil and OS.Label() == "Off", "B. Cycle wraps cleanly back to Off")

-- Quick hybrid class alias spot checks (Warrior, Shaman, Druid)
currentClass = "WARRIOR"
local okW, eW = OS.Set("tank")
check(okW and eW and eW.key == "prot", "B. Warrior 'tank' -> 'prot'")
currentClass = "SHAMAN"
local okS, eS = OS.Set("ele")
check(okS and eS and eS.key == "elemental", "B. Shaman 'ele' -> 'elemental'")
currentClass = "DRUID"
local okD, eD = OS.Set("bear")
check(okD and eD and eD.key == "feral_bear", "B. Druid 'bear' -> 'feral_bear'")

-- Back to Paladin (Main = Retribution, Off-spec = Holy) for evaluation tests
currentClass = "PALADIN"
OS.Set("holy")

-- ═══════════════════════════════════════════════════════════════════════════════
-- C. EVALUATION LOGIC & SAFETY GUARDS
-- ═══════════════════════════════════════════════════════════════════════════════
local LINK_HEAL  = "|cff0070dd|Hitem:2001::::::::60:::::|h[Plate of Radiant Mending]|h|r"
local LINK_RET   = "|cff0070dd|Hitem:2002::::::::60:::::|h[Plate of Righteous Might]|h|r"
local LINK_MIX   = "|cff0070dd|Hitem:2003::::::::60:::::|h[Plate of Split Faith]|h|r"
local LINK_TRASH = "|cffffffff|Hitem:2004::::::::60:::::|h[Linen Cloth]|h|r"

C_Item = {
  GetItemInfoInstant = function(id)
    if id == 2001 or id == 2002 or id == 2003 then return id, "Armor", "Plate", "INVTYPE_CHEST" end
    return id, "Trade Goods", "Cloth", ""
  end,
}

local judgeCold = false -- when true, the judge reads unloaded item data: UNKNOWN
local activeMainKey = "ret"
ChestAdvisor.buildSpec = function()
  return {
    class = "PALADIN", weightsKey = activeMainKey,
    role = (activeMainKey == "holy") and "spell" or "melee",
    clientRole = (activeMainKey == "holy") and "HEALER" or "DAMAGER",
    context = "dungeon", level = 60,
  }
end
ChestAdvisor._readWornLinks = function() return {} end
ChestAdvisor._judgeQuestReward = function(link, loc, id, spec)
  if judgeCold then return "UNKNOWN", "item data not loaded" end
  if id == 2001 then
    if spec.weightsKey == "holy" then return "UPGRADE", "decided by Healing Power [Holy]" end
    return "NOT_UPGRADE", "decided by Strength [Retribution]"
  elseif id == 2002 then
    if spec.weightsKey == "ret" then return "UPGRADE", "decided by Strength [Retribution]" end
    return "UPGRADE", "also upgrade for Holy"
  elseif id == 2003 then
    if spec.weightsKey == "holy" then return "TRADE_OFF", "Trade-off: +Healing vs -Intellect" end
    return "NOT_UPGRADE", "decided by Strength [Retribution]"
  end
  return "UNKNOWN", "no verdict"
end

-- Off-spec UPGRADE when Main is NOT_UPGRADE -> surfaces callout!
local rHeal = OS.EvaluateLink(LINK_HEAL)
check(type(rHeal) == "table" and rHeal.verdict == "UPGRADE"
    and rHeal.specName == "Holy" and rHeal.line == "Off-spec upgrade (Holy)",
  "C. Ret Paladin with Holy off-spec gets 'Off-spec upgrade (Holy)' on healing plate")

-- Main-spec UPGRADE -> suppressed (no clutter on main upgrades!)
local rRet = OS.EvaluateLink(LINK_RET)
check(rRet == nil, "C. Main-spec UPGRADE suppresses redundant off-spec line")

-- Off-spec TRADE_OFF when Main is NOT_UPGRADE -> surfaces trade-off callout
local rMix = OS.EvaluateLink(LINK_MIX)
check(type(rMix) == "table" and rMix.verdict == "TRADE_OFF"
    and rMix.line == "Off-spec trade-off (Holy)",
  "C. Off-spec TRADE_OFF surfaces 'Off-spec trade-off (Holy)'")

-- Non-gear item -> nil
check(OS.EvaluateLink(LINK_TRASH) == nil, "C. Non-equippable item returns nil")

-- Same spec as active main -> suppressed!
activeMainKey = "holy"
check(OS.EvaluateLink(LINK_HEAL) == nil, "C. Off-spec matching active Main spec returns nil")
activeMainKey = "ret"

-- Touchstone disabled -> nil
MightiePackDB.modules.Touchstone = false
check(OS.EvaluateLink(LINK_HEAL) == nil, "C. Touchstone disabled suppresses off-spec evaluation")
MightiePackDB.modules.Touchstone = true

-- Secret value -> fails closed
issecretvalue = function(v) return v == LINK_HEAL end
check(OS.EvaluateLink(LINK_HEAL) == nil, "C. secret link fails closed")
issecretvalue = function() return false end

-- Re-entrancy guard -> prevents recursion
OS._evaluating = true
check(OS.EvaluateLink(LINK_HEAL) == nil, "C. re-entrancy guard prevents recursive evaluation")
OS._evaluating = false

-- Per-link memo (audit A-25): a second evaluation of the same link at
-- the same epoch replays the answer; an epoch bump re-judges.
ChestAdvisor._judgeEpoch = 0
OS._evalCache = {}
local judgeCalls = 0
local origJudge = ChestAdvisor._judgeQuestReward
ChestAdvisor._judgeQuestReward = function(...)
  judgeCalls = judgeCalls + 1
  return origJudge(...)
end
local g1 = OS.EvaluateLink(LINK_HEAL)
local afterFirst = judgeCalls
check(type(g1) == "table" and afterFirst > 0,
  "C2. (setup) the first evaluation runs the judges (audit A-25)")
local g2 = OS.EvaluateLink(LINK_HEAL)
check(judgeCalls == afterFirst and type(g2) == "table",
  "C2. A-25: a repeat evaluation replays the memo — no new judge calls (audit Hark-A-25)")
ChestAdvisor._judgeEpoch = 1
local g3 = OS.EvaluateLink(LINK_HEAL)
check(judgeCalls > afterFirst and type(g3) == "table",
  "C2. A-25: an epoch bump re-judges (audit Hark-A-25)")
ChestAdvisor._judgeQuestReward = origJudge
ChestAdvisor._judgeEpoch = nil
OS._evalCache = {}

-- UNKNOWN-then-real (Hark's review): an answer built on unloaded item
-- data is shown for that render but never stored — item-data arrival
-- rescans without bumping the epoch, so a stored UNKNOWN would keep
-- the line hidden until something unrelated moved the epoch.
ChestAdvisor._judgeEpoch = 7
OS._evalCache = {}
judgeCold = true
local uCalls = 0
local origJudge2 = ChestAdvisor._judgeQuestReward
ChestAdvisor._judgeQuestReward = function(...)
  uCalls = uCalls + 1
  return origJudge2(...)
end
local u1 = OS.EvaluateLink(LINK_HEAL)
check(u1 == nil and uCalls > 0,
  "C3. cold data: the judges run and answer no line (audit A-25)")
judgeCold = false
local afterU1 = uCalls
local u2 = OS.EvaluateLink(LINK_HEAL)
check(type(u2) == "table" and uCalls > afterU1,
  "C3. A-25: warm data re-judges — the UNKNOWN answer was not stored (Hark's review)")
local afterU2 = uCalls
local u3 = OS.EvaluateLink(LINK_HEAL)
check(type(u3) == "table" and uCalls == afterU2,
  "C3. A-25: the decisive warm answer IS stored — the next render replays it")
ChestAdvisor._judgeQuestReward = origJudge2
ChestAdvisor._judgeEpoch = nil
OS._evalCache = {}

-- A thrown worn-links read (Hark's review, round 2): the judges then
-- answer against an empty worn set, so the answer is shown but never
-- stored — the next render re-judges with the real worn set.
ChestAdvisor._judgeEpoch = 9
OS._evalCache = {}
local wCalls = 0
local origJudge3 = ChestAdvisor._judgeQuestReward
ChestAdvisor._judgeQuestReward = function(...)
  wCalls = wCalls + 1
  return origJudge3(...)
end
local origWorn = ChestAdvisor._readWornLinks
ChestAdvisor._readWornLinks = function() error("worn read unavailable") end
local w1 = OS.EvaluateLink(LINK_HEAL)
check(type(w1) == "table" and wCalls > 0,
  "C4. a thrown worn read still answers for this render (audit A-25)")
local afterW1 = wCalls
ChestAdvisor._readWornLinks = origWorn
local w2 = OS.EvaluateLink(LINK_HEAL)
check(type(w2) == "table" and wCalls > afterW1,
  "C4. A-25: the empty-worn answer was not stored — the next render re-judges (Hark's review)")
ChestAdvisor._judgeQuestReward = origJudge3
ChestAdvisor._judgeEpoch = nil
OS._evalCache = {}

-- ═══════════════════════════════════════════════════════════════════════════════
-- D. TOOLTIP HOOK: APPEND, SCAN-TOOLTIP EXCLUSION, DEDUPLICATION
-- ═══════════════════════════════════════════════════════════════════════════════
local function makeMockTooltip(name)
  local added = {}
  local tip = {
    GetName = function() return name end,
    NumLines = function() return #added end,
    GetItem = function() return "Plate of Radiant Mending", LINK_HEAL end,
    AddLine = function(_, text, r, g, b, wrap)
      local idx = #added + 1
      added[idx] = { text = text, r = r, g = g, b = b, wrap = wrap }
      _G[name .. "TextLeft" .. idx] = { GetText = function() return text end }
    end,
    _added = added,
  }
  return tip
end

local gt = makeMockTooltip("OffSpecTestGameTooltip")
OS._onTooltipItem(gt, { hyperlink = LINK_HEAL })
check(#gt._added == 1 and gt._added[1].text == "Off-spec upgrade (Holy)" and gt._added[1].wrap == true,
  "D. Tooltip hook appends wrapped 'Off-spec upgrade (Holy)' line")

-- Calling post-call a second time on same tooltip must NOT duplicate the line
OS._onTooltipItem(gt, { hyperlink = LINK_HEAL })
check(#gt._added == 1, "D. Tooltip hook deduplicates so Off-spec line never prints twice")

-- Scan tooltips are ignored completely
local scanTip = makeMockTooltip("ChestAdvisor_ScanTip")
OS._onTooltipItem(scanTip, { hyperlink = LINK_HEAL })
check(#scanTip._added == 0, "D. Scan tooltip is ignored completely")

-- ═══════════════════════════════════════════════════════════════════════════════
-- E. SLASH COMMAND /mp offspec & /mp status
-- ═══════════════════════════════════════════════════════════════════════════════
local printed = {}
local origPrint = pkg.Print
pkg.Print = function(msg) printed[#printed + 1] = tostring(msg) end

SlashCmdList.MIGHTIEPACK("offspec prot")
check(ChestAdvisorDB.offSpec == "prot" and boxes.OffSpec:GetText() == "Protection (Balanced)",
  "E. /mp offspec prot sets off-spec and updates Pack Settings live")

SlashCmdList.MIGHTIEPACK("status")
local sawStatus = false
for _, m in ipairs(printed) do
  if m:find("off-spec: Protection (Balanced)", 1, true) then sawStatus = true end
end
check(sawStatus, "E. /mp status prints 'off-spec: Protection (Balanced)'")

SlashCmdList.MIGHTIEPACK("offspec off")
check(ChestAdvisorDB.offSpec == nil and boxes.OffSpec:GetText() == "Off",
  "E. /mp offspec off clears off-spec live")

-- ═══════════════════════════════════════════════════════════════════════════════
-- F. TOUCHSTONE -> SETTINGS OFF-SPEC DROPDOWN (LIVE-SYNCED WITH PACK SETTINGS)
-- ═══════════════════════════════════════════════════════════════════════════════
local SF = rawget(_G, "StatForge")
check(type(SF) == "table" and type(SF.OffSpecProvider) == "table",
  "F. Window/TouchstoneTab wired StatForge.OffSpecProvider")

-- Open Touchstone -> Settings tab inside the unified window.
W.Open("touchstone")
if type(W.SelectNav) == "function" then W.SelectNav("options") end
if type(SF.ShowMain) == "function" then pcall(SF.ShowMain, "options") end

local layout = type(SF.OptionsTabLayout) == "function" and SF.OptionsTabLayout() or nil
local thost = type(layout) == "table" and layout.host or nil
check(type(thost) == "table" and type(thost.offSpecButton) == "table",
  "F. Touchstone Settings built offSpecButton")
if type(thost) == "table" and type(thost.offSpecButton) == "table" then
  check(thost.offSpecHeader:IsShown() == true and thost.offSpecRow:IsShown() == true,
    "F. Off-spec header and row are shown when hosted with OffSpecProvider")
  local btnText = thost.offSpecButton.label and thost.offSpecButton.label:GetText() or ""
  check(btnText == "Off  v",
    "F. initial Touchstone Settings Off-spec button reads 'Off  v' (got '" .. tostring(btnText) .. "')")

  -- Geometry: Off-spec row sits strictly below Gear for and strictly above About.
  local gr = C.Rect(thost.gearForRow)
  local osr = C.Rect(thost.offSpecRow)
  local abr = C.Rect(thost.about)
  check(osr.width > 0 and osr.height > 0 and osr.top <= gr.bottom and abr.top <= osr.bottom,
    ("F. Off-spec row sits between Gear for and About (gear=%.1f..%.1f, off=%.1f..%.1f, about=%.1f..%.1f)")
      :format(gr.top, gr.bottom, osr.top, osr.bottom, abr.top, abr.bottom))

  -- Click dropdown button -> menu opens with Off + class specs.
  local onClick = thost.offSpecButton:GetScript("OnClick")
  check(type(onClick) == "function", "F. offSpecButton has OnClick handler")
  if onClick then onClick(thost.offSpecButton) end
  check(thost.offSpecMenu:IsShown() == true and thost.offSpecCatcher:IsShown() == true,
    "F. clicking offSpecButton opens menu and outside-click catcher")

  local holyItem = nil
  local offItem = nil
  for _, item in ipairs(thost.offSpecItems or {}) do
    if item:IsShown() then
      if item.offSpecKey == "holy" then holyItem = item end
      if item.offSpecKey == nil then offItem = item end
    end
  end
  check(holyItem ~= nil and offItem ~= nil, "F. dropdown menu lists both 'Off' and 'Holy'")

  -- Clicking Holy in Touchstone Settings updates DB, Touchstone Settings, AND Pack Settings live!
  if holyItem then
    local pick = holyItem:GetScript("OnClick")
    if pick then pick(holyItem) end
  end
  check(ChestAdvisorDB.offSpec == "holy", "F. picking Holy in Touchstone Settings saves ChestAdvisorDB.offSpec")
  check(thost.offSpecMenu:IsShown() == false, "F. picking an item closes the dropdown menu")
  local afterPick = thost.offSpecButton.label and thost.offSpecButton.label:GetText() or ""
  check(afterPick == "Holy  v",
    "F. Touchstone Settings button updates to 'Holy  v' (got '" .. tostring(afterPick) .. "')")
  check(boxes.OffSpec:GetText() == "Holy",
    "F. Pack Settings Off-spec button live-syncs to 'Holy'")

  -- Changing via /mp offspec live-syncs Touchstone Settings back!
  SlashCmdList.MIGHTIEPACK("offspec prot")
  local afterSlash = thost.offSpecButton.label and thost.offSpecButton.label:GetText() or ""
  check(afterSlash == "Protection (Balanced)  v",
    "F. /mp offspec prot live-syncs Touchstone Settings to 'Protection (Balanced)  v' (got '" .. tostring(afterSlash) .. "')")

  -- Re-open menu and test outside-click catcher dismissal.
  if onClick then onClick(thost.offSpecButton) end
  check(thost.offSpecMenu:IsShown() == true, "F. menu re-opens on second click")
  local catchDown = thost.offSpecCatcher:GetScript("OnMouseDown")
  if catchDown then catchDown(thost.offSpecCatcher) end
  check(thost.offSpecMenu:IsShown() == false, "F. outside click catcher closes menu")

  -- Re-open and pick Off -> clears both surfaces cleanly.
  if onClick then onClick(thost.offSpecButton) end
  if offItem then
    local pickOff = offItem:GetScript("OnClick")
    if pickOff then pickOff(offItem) end
  end
  check(ChestAdvisorDB.offSpec == nil and boxes.OffSpec:GetText() == "Off",
    "F. picking Off in Touchstone Settings clears off-spec and syncs Pack Settings")

  -- Regression: simulate Window.AttachTouchstone calling SetFrameStrata("MEDIUM")
  -- after build(), dropping both menus and catchers back to MEDIUM / level 1.
  thost.offSpecMenu:SetFrameStrata("MEDIUM")
  thost.offSpecMenu:SetFrameLevel(1)
  thost.offSpecCatcher:SetFrameStrata("MEDIUM")
  thost.offSpecCatcher:SetFrameLevel(1)
  if onClick then onClick(thost.offSpecButton) end
  check(thost.offSpecMenu:GetFrameStrata() == "FULLSCREEN_DIALOG",
    "F. opening Off-spec menu re-asserts FULLSCREEN_DIALOG strata after MEDIUM attach")
  check(thost.offSpecCatcher:GetFrameStrata() == "FULLSCREEN",
    "F. opening Off-spec menu re-asserts FULLSCREEN strata on outside-click catcher")
  check(thost.offSpecMenu:GetFrameLevel() >= 100
    and thost.offSpecCatcher:GetFrameLevel() < thost.offSpecMenu:GetFrameLevel(),
    "F. Off-spec menu frame level sits strictly above catcher and viewport")
  check(type(holyItem) == "table" and holyItem:GetFrameStrata() == "FULLSCREEN_DIALOG"
    and holyItem:GetFrameLevel() > thost.offSpecMenu:GetFrameLevel(),
    "F. Off-spec menu item buttons sit on FULLSCREEN_DIALOG above the menu backdrop")
  local obg = thost.offSpecMenu.__opaqueBg
  check(type(obg) == "table" and type(obg.colorTexture) == "table"
    and obg.colorTexture[1] < 0.15 and (obg.colorTexture[4] or 0) >= 0.95,
    "F. Off-spec menu carries an explicit opaque dark BACKGROUND texture")

  -- Opening Gear for closes Off-spec menu and re-asserts its own strata too.
  if type(thost.gearForButton) == "table" and type(thost.gearForMenu) == "table" then
    thost.gearForMenu:SetFrameStrata("MEDIUM")
    thost.gearForMenu:SetFrameLevel(1)
    local gearClick = thost.gearForButton:GetScript("OnClick")
    if gearClick then gearClick(thost.gearForButton) end
    check(thost.offSpecMenu:IsShown() == false and thost.gearForMenu:IsShown() == true,
      "F. opening Gear for closes Off-spec menu")
    check(thost.gearForMenu:GetFrameStrata() == "FULLSCREEN_DIALOG"
      and thost.gearForMenu:GetFrameLevel() >= 100,
      "F. Gear for menu re-asserts FULLSCREEN_DIALOG strata and high frame level")
    thost.gearForMenu:Hide()
  else
    thost.offSpecMenu:Hide()
  end
end

pkg.Print = origPrint

if failed == 0 then
  print(string.format("offspec_verdicts_spec: %d check(s), 0 failed", checks))
  print("offspec_verdicts_spec: ok")
else
  print(string.format("offspec_verdicts_spec: %d of %d check(s) failed", failed, checks))
  os.exit(1)
end
