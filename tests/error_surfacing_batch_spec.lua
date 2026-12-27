-- error_surfacing_batch_spec.lua — pick-list group 2 (merged code-audit
-- review §R2.4, build 2): the Dec 5, 2026 dev-build ruling — protected
-- wrappers must not swallow errors silently; they report through
-- pkg.ReportCaughtError — applied to the wrappers the audits found
-- still silent around the four good ones.
--
-- Pins, by audit item:
--   S5-01  W.SelectNav's page route: a throwing W.SelectPage surfaces
--          (chat + capture) and leaves W._renderError set.
--   S5-02  W._Ensure: a build that THROWS announces in chat and
--          reports; a later successful build CLEARS W._error (and the
--          announce latch), so /mp status stops crying wolf.
--   S5-05  BugReport: this session's capture is preferred over
--          BugGrabber's cross-session store; BugGrabber is the
--          fallback when the capture is empty.
--   S5-06  W.Summary: a throwing getVerdicts marks the summary
--   (≡C15) unavailable (never honest zeros), reports, and the tile
--          provider hands over nil so the strip hides instead of
--          painting 0 of 0. PaintStatus's RefreshTiles wrapper too.
--   S5-07  W.SelectTab: a throwing renderer reports, not just stores.
--   S5-08  Event repaints: Hearth's flushRefresh and GearRadar's
--          event handler report a throwing tab Refresh.
--   C14    The vendored-entry wrappers: GearRadarTab's Stat Focus
--          strip, StatFocus.ReadLive's three reads, and the
--          _judgeQuestReward calls in LootRoll, XpOverlay and
--          OffSpec (both of OffSpec's judges, each pinned under its
--          own label) — plus all nine /mp status probe lines in
--          Core.lua, each driven and pinned under its own label.
--
-- Every leg drives the real wrapper with a throwing callee in a dev
-- build and asserts the report fires; the StatFocus legs also run in a
-- release build, where the wrappers must stay silent and behave
-- exactly as shipped. (The Verdict.lua arbitrateModel site from C14
-- is deliberately NOT pinned here: the vendored comparator reads no
-- globals and has no host error hook — see the PR body.)

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."

local failed = 0
local function check(cond, msg)
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

local function loadInto(path, pkg)
  if not path:match("%.lua$") then return end -- harness: skip non-.lua TOC entries (client loads .xml)
  local chunk = assert(loadfile(root .. "/MightiePack/" .. path), "loadfile " .. path)
  local ok, err = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. path .. ": " .. tostring(err))
end

-- ═══ Part 1 — bare dev/release harnesses: StatFocus.ReadLive (C14) ═══
local chat = {}
DEFAULT_CHAT_FRAME = {
  AddMessage = function(_, m) chat[#chat + 1] = tostring(m) end,
}
local currentHandler = function() end
function geterrorhandler() return currentHandler end
function seterrorhandler(fn) currentHandler = fn return fn end
function CreateFrame()
  return { RegisterEvent = function() end, SetScript = function() end }
end
UnitName = function() return "Specrunner" end
GetRealmName = function() return "SpecRealm" end
InCombatLockdown = function() return false end

local function chatHas(needle)
  for _, line in ipairs(chat) do
    if line:find(needle, 1, true) then return true end
  end
  return false
end

local function loadStatFocus(packVersion)
  local pkg = { PackVersion = function() return packVersion end }
  loadInto("ErrorHandler.lua", pkg)
  loadInto("Modules/Models/StatFocus.lua", pkg)
  return pkg
end

do
  local pkg = loadStatFocus("dev")
  local SF = pkg.Models.StatFocus
  check(type(SF) == "table" and type(SF.ReadLive) == "function",
    "P1. StatFocus loads bare and exports ReadLive")
  chat = {}
  _G.ChestAdvisor = {
    buildSpec = function() error("Interface\\AddOns\\MightiePack\\X.lua:1: boom-specbuild") end,
  }
  check(SF.ReadLive() == nil, "P1. a throwing buildSpec still answers the cache (nil)")
  check(chatHas("the Stat Focus spec build") and chatHas("boom-specbuild"),
    "P1. dev: the buildSpec throw is reported, not swallowed")
  check(type(pkg.GetCapturedLuaError()) == "string"
    and pkg.GetCapturedLuaError():find("boom-specbuild", 1, true) ~= nil,
    "P1. dev: the buildSpec throw reached the bug-log capture")

  chat = {}
  _G.ChestAdvisor = {
    buildSpec = function() return { class = "PALADIN" } end,
    _totals = function() error("boom-totals") end,
  }
  check(SF.ReadLive() == nil, "P1. a throwing _totals still answers the cache (nil)")
  check(chatHas("the Stat Focus totals") and chatHas("boom-totals"),
    "P1. dev: the _totals throw is reported, not swallowed")

  chat = {}
  _G.ChestAdvisor = {
    buildSpec = function() return { class = "PALADIN" } end,
    _totals = function() return { secret = false } end,
  }
  local realEvaluate = SF.Evaluate
  SF.Evaluate = function() error("boom-evaluate") end
  check(SF.ReadLive() == nil, "P1. a throwing Evaluate still answers the cache (nil)")
  check(chatHas("the Stat Focus evaluation") and chatHas("boom-evaluate"),
    "P1. dev: the Evaluate throw is reported, not swallowed")
  SF.Evaluate = realEvaluate
  _G.ChestAdvisor = nil
end

do
  local pkg = loadStatFocus("0.4.9")
  local SF = pkg.Models.StatFocus
  chat = {}
  _G.ChestAdvisor = {
    buildSpec = function() error("boom-release") end,
  }
  check(SF.ReadLive() == nil, "P1. release: a throwing buildSpec still answers the cache")
  check(#chat == 0, "P1. release: the wrapper stays silent, exactly as shipped")
  check(pkg.GetCapturedLuaError() == nil, "P1. release: nothing is captured")
  _G.ChestAdvisor = nil
end

-- ═══ Part 2 — the full stack (wowclient, TOC load order) ═══
local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install({ width = 1920, height = 1080 })

UnitClass = function() return "Paladin", "PALADIN" end
UnitLevel = function() return 60 end
C_AddOns = {
  GetAddOnMetadata = function(_, field)
    if field == "Version" then return "@project-version@" end
    if field == "Interface" then return 16001 end
    return nil
  end,
}
GetAddOnMetadata = function(_, field)
  if field == "Version" then return "@project-version@" end
  if field == "Interface" then return "16001" end
  return nil
end
tinsert, tremove, tsort = table.insert, table.remove, table.sort
format = string.format
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end

MightiePackDB = { modules = { Touchstone = true }, seen = { firstRun = true }, bugCount = 0 }
NodeTrailDB = {
  schema = 2,
  herbs = {
    schema = 2, total = 0, maps = {}, mapTotals = {},
    stats = { gathers = {}, co = {}, names = {} }, hotspots = {}, folded = {},
  },
  skinning = { enabled = true, schema = 2, chars = {} },
  route = {},
}
StatForgeDB = { ui = { scale = 1 }, firstUse = false }
ChestAdvisorDB = { role = {} }
ForagerDB = {}

local pkg = {}
local function loadFile(path)
  if not path:match("%.lua$") then return end -- harness: skip non-.lua TOC entries (client loads .xml)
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

local W = pkg.Window
check(type(W) == "table", "P2. the window module loaded")
check(pkg.IsDevBuild() == true, "P2. the harness runs as a dev build")

-- ── S5-05 first, while the session capture is still empty ──
do
  _G.BugGrabber = {
    GetDB = function()
      return { { message = "older session MightiePack error", stack = "stack" } }
    end,
  }
  local before = pkg.BuildBugReport()
  check(before:find("older session MightiePack error", 1, true) ~= nil,
    "S5-05. with an empty capture, BugGrabber's stored error is the fallback")
  pkg.ObserveLuaError("Interface\\AddOns\\MightiePack\\Core.lua:7: fresh session boom")
  local after = pkg.BuildBugReport()
  check(after:find("fresh session boom", 1, true) ~= nil,
    "S5-05. this session's capture is shown once it exists")
  check(after:find("older session MightiePack error", 1, true) == nil,
    "S5-05. BugGrabber's older error no longer shadows the fresh capture")
  _G.BugGrabber = nil
end

-- ── S5-02 next, while no build has succeeded yet ──
do
  local T = pkg.Theme
  local realR = T.R
  T.R = function() error("boom-build") end
  local f = W.Frame()
  check(f == nil, "S5-02. a throwing build hands back no frame")
  check(type(W._error) == "string" and W._error:find("boom-build", 1, true) ~= nil,
    "S5-02. the build throw is recorded on W._error")
  check(C.ChatHas("could not be built"),
    "S5-02. dev: the build throw is ANNOUNCED in chat, like the refusal paths")
  check(C.ChatHas("the window build"),
    "S5-02. dev: the build throw is reported through ReportCaughtError")
  check(type(pkg.GetCapturedLuaError()) == "string"
    and pkg.GetCapturedLuaError():find("boom-build", 1, true) ~= nil,
    "S5-02. dev: the build throw reached the bug-log capture")
  T.R = realR
  local f2 = W.Frame()
  check(type(f2) == "table", "S5-02. the retry builds the window")
  check(W._error == nil,
    "S5-02. a successful build CLEARS W._error — /mp status stops crying wolf")
  check(W._errorAnnounced == false,
    "S5-02. the announce latch re-arms after a successful build")
end

check(pcall(pkg.EnableModules), "P2. enabled modules start")

-- Fire ADDON_LOADED on the module boot frames so WatchEvents arms.
local function armModule(mod)
  local boot = mod and mod._bootFrame
  if type(boot) == "table" then C.FireScript(boot, "OnEvent", "ADDON_LOADED", "MightiePack") end
end
armModule(pkg.Hearth)
armModule(pkg.GearRadar)

-- ── S5-06 / C15: the summary must never paint honest zeros ──
do
  local realCA = _G.ChestAdvisor
  _G.ChestAdvisor = { getVerdicts = function() error("boom-summary") end }
  C.ClearChat()
  local s = W.Summary()
  check(s.unavailable == true, "S5-06. a throwing getVerdicts marks the summary unavailable")
  check(s.total == 0, "S5-06. the counts stay zero — the flag, not the numbers, carries it")
  check(W.SummaryProvider() == nil,
    "S5-06. the tile provider hands over nil, so the strip hides instead of painting 0 of 0")
  check(C.ChatHas("the verdict summary") and C.ChatHas("boom-summary"),
    "S5-06. dev: the getVerdicts throw is reported, not swallowed")
  _G.ChestAdvisor = {
    getVerdicts = function()
      return {
        ["|Hitem:1|h[a]|h"] = { verdict = "UPGRADE" },
        ["|Hitem:2|h[b]|h"] = { verdict = "TRADE_OFF" },
      }
    end,
  }
  local s2 = W.Summary()
  check(s2.total == 2 and s2.upgrade == 1 and s2.tradeoff == 1,
    "S5-06. a healthy judge counts as before")
  check(not s2.unavailable, "S5-06. a healthy summary is not marked unavailable")
  check(type(W.SummaryProvider()) == "table",
    "S5-06. a healthy summary reaches the tiles again")
  _G.ChestAdvisor = realCA

  -- PaintStatus's RefreshTiles wrapper (same item's second site).
  local realSF = _G.StatForge
  _G.StatForge = { RefreshTiles = function() error("boom-tiles") end }
  C.ClearChat()
  W.PaintStatus()
  check(C.ChatHas("the summary tiles repaint") and C.ChatHas("boom-tiles"),
    "S5-06. dev: a throwing RefreshTiles is reported, not swallowed")
  _G.StatForge = realSF
end

-- ── S5-01: the page route through W.SelectNav ──
do
  local realSelectPage = W.SelectPage
  W.SelectPage = function() error("boom-route") end
  C.ClearChat()
  check(W.SelectNav("upgrades") == true, "S5-01. the nav click still lands")
  check(C.ChatHas("the page route") and C.ChatHas("boom-route"),
    "S5-01. dev: the page route's throw is reported, not swallowed")
  check(type(W._renderError) == "string"
    and W._renderError:find("boom-route", 1, true) ~= nil,
    "S5-01. the route's throw is left where /mp status reads it")
  W.SelectPage = realSelectPage
end

-- ── S5-07: a throwing tab renderer reports ──
do
  local realRenderer = W.renderers and W.renderers.forager
  W.OnSelect("forager", function() error("boom-render") end)
  C.ClearChat()
  W.SelectTab("forager")
  check(C.ChatHas("the tab render") and C.ChatHas("boom-render"),
    "S5-07. dev: the renderer's throw is reported, not only stored")
  check(type(W._renderError) == "string"
    and W._renderError:find("boom-render", 1, true) ~= nil,
    "S5-07. the renderer's throw is still stored for /mp status")
  W.OnSelect("forager", function() end)
  W.SelectTab("forager")
  check(W._renderError == nil, "S5-07. the next clean render clears the stored error")
  if realRenderer then W.OnSelect("forager", realRenderer) end
end

-- ── C14: GearRadarTab's Stat Focus strip ──
do
  local SF = pkg.Models.StatFocus
  local realReadLive = SF.ReadLive
  SF.ReadLive = function() error("boom-strip") end
  W.Open("radar")
  C.ClearChat()
  local ok = W.GearRadarTab.Refresh({
    slots = {}, emptyCount = 0, wrongArmorCount = 0, outleveledCount = 0,
    unenchantedCount = 0, cleanCount = 0,
  })
  check(ok == true, "C14. the radar repaint still completes when ReadLive throws")
  check(C.ChatHas("the Stat Focus strip") and C.ChatHas("boom-strip"),
    "C14. dev: the ReadLive throw behind the strip is reported, not swallowed")
  SF.ReadLive = realReadLive
end

-- ── C14: OffSpec's two judge calls ──
do
  local OS = pkg.OffSpec
  check(type(OS) == "table" and type(OS.Set) == "function", "C14. OffSpec loaded")
  OS.Set("holy")
  check(OS.Get() ~= nil, "C14. fixture: an off-spec is chosen (holy)")
  local CA, realCItem = _G.ChestAdvisor, _G.C_Item
  -- Mutate the REAL advisor table (its helpers consult the global's
  -- other fields, so a wholesale stub starves them): only the three
  -- seams this leg drives are bent, and restored after. The main spec
  -- comes from the real buildSpec — a hand-rolled table is too thin
  -- for Verdict's role order — with its key bent so it differs from
  -- the holy off-spec.
  local realBuild, realWorn, realJudge =
    CA.buildSpec, CA._readWornLinks, CA._judgeQuestReward
  local mainCopy = {}
  for k, v in pairs(realBuild()) do mainCopy[k] = v end
  mainCopy.weightsKey = "shadow"
  CA.buildSpec = function() return mainCopy end
  CA._readWornLinks = function() return {} end
  _G.C_Item = {
    GetItemInfoInstant = function(id) return id, "Armor", "Plate", "INVTYPE_HEAD" end,
  }
  local link = "|cff0070dd|Hitem:2001::::::::60:::::|h[Test Helm]|h|r"
  -- The two judge calls take different spec tables — the main call
  -- gets mainCopy itself, the off call gets BuildSpec's clone — so
  -- the stub can throw for exactly one of them. Each judge is pinned
  -- under its OWN label: the shared substring "the off-spec judge"
  -- is satisfied by either report, which is how a missing one used
  -- to pass. (An errored judge is never memoised — EvaluateLink's
  -- decisive flag — so the second leg re-judges the same link.)
  CA._judgeQuestReward = function(_, _, _, spec)
    if spec == mainCopy then error("boom-offspec-main") end
    return "DOWNGRADE"
  end
  C.ClearChat()
  local res = OS.EvaluateLink(link)
  check(res == nil, "C14. a throwing main-spec judge still answers nil (no badge)")
  check(C.ChatHas("the off-spec judge (main spec)") and C.ChatHas("boom-offspec-main"),
    "C14. dev: the main-spec judge's throw is reported under its own label")
  check(not C.ChatHas("the off-spec judge - "),
    "C14. the off-spec judge stays silent when only the main-spec judge threw")
  CA._judgeQuestReward = function(_, _, _, spec)
    if spec == mainCopy then return "DOWNGRADE" end
    error("boom-offspec-off")
  end
  C.ClearChat()
  res = OS.EvaluateLink(link)
  check(res == nil, "C14. a throwing off-spec judge still answers nil (no badge)")
  check(C.ChatHas("the off-spec judge - ") and C.ChatHas("boom-offspec-off"),
    "C14. dev: the off-spec judge's throw is reported under its own label")
  check(not C.ChatHas("the off-spec judge (main spec)"),
    "C14. the main-spec judge stays silent when only the off-spec judge threw")
  CA.buildSpec, CA._readWornLinks, CA._judgeQuestReward = realBuild, realWorn, realJudge
  _G.C_Item = realCItem
end

-- ── C14: LootRoll's judge call ──
do
  local LR = pkg.LootRoll
  check(type(LR) == "table" and LR.EnableRuntime() == true,
    "C14. LootRoll runtime enables")
  local CA, realCItem = _G.ChestAdvisor, _G.C_Item
  local realLink, realFrames = _G.GetLootRollItemLink, _G.NUM_GROUP_LOOT_FRAMES
  local realBuild, realWorn, realJudge =
    CA.buildSpec, CA._readWornLinks, CA._judgeQuestReward
  local mainCopy = {}
  for k, v in pairs(realBuild()) do mainCopy[k] = v end
  mainCopy.weightsKey = "ret"
  CA.buildSpec = function() return mainCopy end
  CA._readWornLinks = function() return {} end
  CA._judgeQuestReward = function() error("boom-lootroll") end
  _G.C_Item = {
    GetItemInfoInstant = function(id) return id, "Armor", "Plate", "INVTYPE_HEAD" end,
  }
  _G.GetLootRollItemLink = function()
    return "|cff0070dd|Hitem:2001::::::::60:::::|h[Test Helm]|h|r"
  end
  _G.NUM_GROUP_LOOT_FRAMES = 1
  local f = CreateFrame("Frame", "GroupLootFrame1", UIParent)
  f.rollID = 101
  f:Show()
  _G.GroupLootFrame1 = f
  C.ClearChat()
  LR.Refresh()
  check(C.ChatHas("the loot roll judge") and C.ChatHas("boom-lootroll"),
    "C14. dev: the loot roll judge's throw is reported, not swallowed")
  f:Hide()
  _G.GroupLootFrame1 = nil
  CA.buildSpec, CA._readWornLinks, CA._judgeQuestReward = realBuild, realWorn, realJudge
  _G.C_Item = realCItem
  _G.GetLootRollItemLink, _G.NUM_GROUP_LOOT_FRAMES = realLink, realFrames
end

-- ── C14: XpOverlay's judge call ──
do
  local XO = pkg.XpOverlay
  check(type(XO) == "table" and type(XO.ScanQuestUpgrades) == "function",
    "C14. XpOverlay loaded")
  local CA, realCItem = _G.ChestAdvisor, _G.C_Item
  local realNum, realInfo = _G.GetNumQuestLogRewards, _G.GetQuestLogRewardInfo
  local realBuild, realWorn, realJudge =
    CA.buildSpec, CA._readWornLinks, CA._judgeQuestReward
  local mainCopy = {}
  for k, v in pairs(realBuild()) do mainCopy[k] = v end
  mainCopy.weightsKey = "ret"
  CA.buildSpec = function() return mainCopy end
  CA._readWornLinks = function() return {} end
  CA._judgeQuestReward = function() error("boom-xpjudge") end
  _G.C_Item = {
    GetItemInfoInstant = function(id) return id, "Armor", "Plate", "INVTYPE_HEAD" end,
    GetItemInfo = function(id)
      return "Test Helm", "|cff0070dd|Hitem:2001::::::::60:::::|h[Test Helm]|h|r"
    end,
  }
  _G.GetNumQuestLogRewards = function() return 1 end
  -- itemID rides the SIXTH return (the scan's unpack takes it there).
  _G.GetQuestLogRewardInfo = function() return "Test Helm", nil, 1, 1, false, 2001 end
  C.ClearChat()
  local out = XO.ScanQuestUpgrades({ { questID = 77, title = "Test Quest" } })
  check(type(out) == "table" and #out == 0,
    "C14. a throwing judge still answers an empty upgrade list")
  check(C.ChatHas("the turn-in XP judge") and C.ChatHas("boom-xpjudge"),
    "C14. dev: the turn-in XP judge's throw is reported, not swallowed")
  CA.buildSpec, CA._readWornLinks, CA._judgeQuestReward = realBuild, realWorn, realJudge
  _G.C_Item = realCItem
  _G.GetNumQuestLogRewards, _G.GetQuestLogRewardInfo = realNum, realInfo
end

-- ── S5-08: event-driven repaints report a throwing Refresh ──
do
  local W2 = W
  -- Gear Radar's event handler. Since the C08 debounce the repaint is
  -- scheduled, not synchronous, so — exactly like the Hearth half
  -- below — capture the timer callback and run the flush by hand.
  local GR = pkg.GearRadar
  local realRadarRefresh = W2.GearRadarTab.Refresh
  W2.GearRadarTab.Refresh = function() error("boom-radar") end
  W2._packPage = "radar"
  local radarFn
  local realTimerR = _G.C_Timer
  _G.C_Timer = {
    After = function(_, fn) radarFn = fn end,
    NewTimer = function() return { Cancel = function() end } end,
  }
  C.ClearChat()
  local evf = GR and GR._eventFrame
  check(type(evf) == "table", "S5-08. fixture: Gear Radar's event frame is armed")
  if type(evf) == "table" then
    C.FireScript(evf, "OnEvent", "PLAYER_EQUIPMENT_CHANGED", 1, nil)
  end
  check(type(radarFn) == "function", "S5-08. fixture: the radar repaint was scheduled")
  if type(radarFn) == "function" then radarFn() end
  check(C.ChatHas("the Gear Radar repaint") and C.ChatHas("boom-radar"),
    "S5-08. dev: a throwing Gear Radar repaint is reported, not swallowed")
  _G.C_Timer = realTimerR
  W2.GearRadarTab.Refresh = realRadarRefresh

  -- Hearth's debounced repaint (flushRefresh). Home must genuinely
  -- be the showing page (an earlier leg left the Forager tab current),
  -- so navigate there for real before bending the repaint.
  local H = pkg.Hearth
  local realHomeRefresh = W2.HearthTab.Refresh
  W2.SelectNav("home")
  W2.HearthTab.Refresh = function() error("boom-home") end
  local pendingFn
  local realTimer = _G.C_Timer
  _G.C_Timer = {
    After = function(_, fn) pendingFn = fn end,
    NewTimer = function() return { Cancel = function() end } end,
  }
  C.ClearChat()
  local hevf = H and H._eventFrame
  check(type(hevf) == "table", "S5-08. fixture: Hearth's event frame is armed")
  if type(hevf) == "table" then
    C.FireScript(hevf, "OnEvent", "PLAYER_MONEY")
  end
  check(type(pendingFn) == "function", "S5-08. fixture: the repaint was scheduled")
  if type(pendingFn) == "function" then pendingFn() end
  check(C.ChatHas("the Home repaint") and C.ChatHas("boom-home"),
    "S5-08. dev: a throwing Home repaint is reported, not swallowed")
  _G.C_Timer = realTimer
  W2.HearthTab.Refresh = realHomeRefresh
end

-- ── C14: the /mp status probe lines ──
do
  -- All nine probe wrappers in Core.lua's status branch, each bent in
  -- turn and pinned under its OWN label with its OWN error: the
  -- shared substring "the /mp status probe" is satisfied by any one
  -- report, which is how five missing ones used to pass.
  local probes = {
    { field = "XpOverlayProbeLine", label = "the /mp status probe (XP overlay)",
      boom = "boom-probe-xp" },
    { field = "LootRollProbeLine", label = "the /mp status probe (loot roll)",
      boom = "boom-probe-loot" },
    { field = "QuestRewardsProbeLine", label = "the /mp status probe (quest rewards)",
      boom = "boom-probe-quest" },
    { field = "OffSpecProbeLine", label = "the /mp status probe (off-spec)",
      boom = "boom-probe-offspec" },
    { field = "ModelsProbeLine", label = "the /mp status probe (models)",
      boom = "boom-probe-models" },
    { field = "SpiritCalProbeLine", label = "the /mp status probe (Spirit calibration)",
      boom = "boom-probe-spirit" },
    -- M6 (Dec 14 2026): the three newest probes were added without this
    -- branch, so a throw in any of them vanished even in a dev build.
    { field = "SourcesProbeLine", label = "the /mp status probe (sources)",
      boom = "boom-probe-sources" },
    { field = "GearRadarProbeLine", label = "the /mp status probe (Gear Radar)",
      boom = "boom-probe-gearradar" },
    { field = "HearthProbeLine", label = "the /mp status probe (Hearth)",
      boom = "boom-probe-hearth" },
  }
  for _, p in ipairs(probes) do
    local realProbe = pkg[p.field]
    pkg[p.field] = function() error(p.boom) end
    C.ClearChat()
    SlashCmdList.MIGHTIEPACK("status")
    check(C.ChatHas(p.label) and C.ChatHas(p.boom),
      "C14. dev: a throwing " .. p.field .. " is reported under its own label, not swallowed")
    pkg[p.field] = realProbe
  end
end

if failed == 0 then
  print("error_surfacing_batch_spec: ok")
else
  print(("error_surfacing_batch_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
