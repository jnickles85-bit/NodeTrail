-- loot_roll_rejudge_spec.lua — the loot-roll badge re-judges when the
-- data it judged on completes (Modules/LootRoll/Core.lua).
--
-- Jeremy's live report (Dec 12, 2026, measured live on the owner's L25 resto druid): the
-- roll badge stamped Serpent's Shoulders UPGRADE while the bag verdict
-- for the same pair said TRADE_OFF. Diagnosis (harness-proven): the two
-- surfaces run the SAME judge; the badge judged once, 0.05s after the
-- roll opened, inside the post-kill secrecy window, where the structured
-- read withholds the worn pads' two "Restores ... per 5 sec" lines whole
-- (a secret field is dropped, not garbled) -- so the pair's only priced
-- loss (-3 MP5) did not exist in that judgement, and the roll surface
-- had NO trigger that ever asked again: it never registered
-- GET_ITEM_INFO_RECEIVED / ITEM_DATA_LOAD_RESULT, and its
-- PLAYER_REGEN_ENABLED arm re-ran only when a draw had been deferred.
--
-- Pins:
--   A. EnableRuntime registers both item-data events (the client only
--      delivers registered events -- on the old code they never arrive).
--   B. Withheld-lines roll -> UPGRADE; item-data arrival -> debounced
--      re-judge -> TRADE_OFF. No manual epoch invalidation anywhere in
--      this spec: the correction must come through the judge's own memo
--      key changing with the line signature, proving the memo does not
--      block the corrected answer once a re-judge runs.
--   C. Same withheld-lines roll -> UPGRADE; PLAYER_REGEN_ENABLED with
--      NO deferred draw -> re-judge -> TRADE_OFF.
--   D. Full-data roll -> TRADE_OFF from the start; both re-judge
--      triggers fire and the verdict does not move.
--   E. Debounce: a burst of item-data events judges nothing until the
--      window closes, then costs exactly one refresh pass.
--   F. Off state (Ara's review, P1): with the feature disabled, all
--      three triggers are delivered and nothing happens -- no judge
--      call, no badge, nothing even scheduled. A glyph-paint counter
--      proves no silent clear pass runs either: a mutant that calls
--      Refresh anyway still runs Clear() before Refresh's own
--      Enabled bail, and Clear paints every frame.
--   G. UPGRADE -> no badge (Ara's review, P2): judged UPGRADE inside
--      the secrecy window, then the worn side becomes strictly
--      better mid-roll; the re-judge must REMOVE the drawn mark, not
--      leave the stale UPGRADE standing.
--
-- On the old code B fails at the delivery check and the verdict (the
-- badge stays UPGRADE), C fails at the verdict (regen does nothing
-- without a deferred draw), and A fails outright. F fails at the
-- delivery checks (the events were never registered); G fails
-- because nothing ever re-judges, so the stale UPGRADE stands.
--
-- Run from the repo root:  lua5.1 tests/loot_roll_rejudge_spec.lua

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

-- Immediate timers while the pack loads (the overlay spec's shape);
-- the drives below swap in a manual queue to observe the debounce.
C_Timer = {
  After = function(_, fn) if type(fn) == "function" then fn() end end,
}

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
-- Use dungeon context (Maxroll Resto Druid leveling omits MP5; dungeon ranks
-- MP5 so the deferred MP5 line still flips UPGRADE -> TRADE_OFF).
ChestAdvisorDB = { gearFor = "resto", context = "dungeon" }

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
check(pcall(pkg.EnableModules), "setup: enabled modules start cleanly")

local LR = pkg.LootRoll
local CA = rawget(_G, "ChestAdvisor")
local V = rawget(_G, "Verdict")
check(type(LR) == "table", "setup: pkg.LootRoll table exists")
check(type(CA) == "table" and type(CA._judgeQuestReward) == "function",
  "setup: the real ChestAdvisor judge is loaded")
check(LR.EnableRuntime() == true, "setup: EnableRuntime succeeds")

-- ═══════════════════════════════════════════════════════════════════
-- A. REGISTRATION — the client delivers only registered events.
-- ═══════════════════════════════════════════════════════════════════
check(type(LR.events) == "table" and type(LR.events._registered) == "table",
  "A. LR.events records its registrations")
if type(LR.events) == "table" and type(LR.events._registered) == "table" then
  check(LR.events._registered["START_LOOT_ROLL"] == true,
    "A. START_LOOT_ROLL still registered")
  check(LR.events._registered["PLAYER_REGEN_ENABLED"] == true,
    "A. PLAYER_REGEN_ENABLED still registered")
  check(LR.events._registered["GET_ITEM_INFO_RECEIVED"] == true,
    "A. GET_ITEM_INFO_RECEIVED is registered (was: never)")
  check(LR.events._registered["ITEM_DATA_LOAD_RESULT"] == true,
    "A. ITEM_DATA_LOAD_RESULT is registered (was: never)")
end

-- Deliver an event the way the client does: only to a frame that
-- registered for it.
local function fireEvent(ev, ...)
  if not (type(LR.events) == "table" and type(LR.events._registered) == "table"
    and LR.events._registered[ev]) then
    return false
  end
  local onEv = LR.events:GetScript("OnEvent")
  if type(onEv) ~= "function" then return false end
  onEv(LR.events, ev, ...)
  return true
end

-- Manual timer queue from here on: scheduleRefresh reads C_Timer at
-- call time, so the drives can watch the debounce window directly.
local timerQueue = {}
C_Timer = {
  After = function(_, fn)
    if type(fn) == "function" then timerQueue[#timerQueue + 1] = fn end
  end,
}
local function drainTimers()
  local guard = 0
  while #timerQueue > 0 and guard < 200 do
    guard = guard + 1
    local fn = table.remove(timerQueue, 1)
    fn()
  end
end

-- ═══════════════════════════════════════════════════════════════════
-- The diagnosis environment: Serpent's Shoulders vs the worn
-- Slime-encrusted Pads (measured live on the owner's L25 resto druid). The pads' MP5
-- exists only through the client stat read; the two "Restores" lines
-- are the pair's only priced loss (MP5 pool 12 -> 3 is a 25% share,
-- far past the pool fence).
-- ═══════════════════════════════════════════════════════════════════
local function link(id, name)
  return ("|cnIQ2:|Hitem:%d::::::::20:1::::::|h[%s]|h|r"):format(id, name)
end
local CAND = link(9001, "Serpent's Shoulders")
local WORN = link(9002, "Slime-encrusted Pads")

local CAND_LINES = { "Serpent's Shoulders", "Binds when picked up",
  "Shoulder", "68 Armor", "+5 Agility", "+7 Spirit",
  "Requires Level 18", "Sell Price: 9 Silver 59 Copper" }
local WORN_LINES = { "Slime-encrusted Pads", "Soulbound",
  "Shoulder", "32 Armor",
  "Equip: Restores 3 Mana per 5 sec.",
  "Equip: Restores 10 Health per 5 sec.",
  "Durability 36 / 45", "Requires Level 20", "Sell Price: 9 Silver 9 Copper" }
local LINES = { [CAND] = CAND_LINES, [WORN] = WORN_LINES }
local TOKEN = { [9001] = "INVTYPE_SHOULDER", [9002] = "INVTYPE_SHOULDER" }
local STATS = {
  ["item:9001"] = { ITEM_MOD_AGILITY_SHORT = 5, ITEM_MOD_SPIRIT_SHORT = 7 },
  ["item:9002"] = { ITEM_MOD_MANA_REGENERATION = 3, ITEM_MOD_HEALTH_REGEN = 10 },
}

-- Secret registry (the chestadvisor_secret_values_spec pattern): while
-- the secrecy window is open the worn item's structured read returns
-- its two Equip: lines as secret fields, and the reader drops those
-- whole lines. Closing the window must ALSO clear the registry -- the
-- reader's field coercion consults the predicate for plain-string
-- lines too, so a stale registry would keep withholding the lines in
-- both shapes (the diagnosis spec's D6 discipline).
local SECRET_STRINGS = {}
function issecretvalue(v) return SECRET_STRINGS[v] == true end
local SECRET_MODE = false
local function setSecretWindow(open)
  SECRET_MODE = open
  SECRET_STRINGS = {}
  if open then
    SECRET_STRINGS["Equip: Restores 3 Mana per 5 sec."] = true
    SECRET_STRINGS["Equip: Restores 10 Health per 5 sec."] = true
  end
end

local WORN_BY_SLOT = { [3] = WORN }
function GetInventoryItemLink(unit, slot)
  if unit == "player" then return WORN_BY_SLOT[slot] end
  return nil
end
function GetInventoryItemID(unit, slot)
  if unit == "player" and slot == 3 then return 9002 end
  return nil
end
function UnitClass(unit) if unit == "player" then return "Druid", "DRUID", 11 end end
function UnitLevel(unit) if unit == "player" then return 20 end end
function UnitName(unit) if unit == "player" then return "Fixturechar" end end

C_Item = {
  GetItemInfoInstant = function(id)
    return id, "Item " .. tostring(id), nil, TOKEN[id] or "INVTYPE_SHOULDER", 0, 7, 2
  end,
  GetItemInfo = function(l)
    local lines = LINES[l]
    local id = l and tonumber(l:match("item:(%d+)")) or nil
    return lines and lines[1] or nil, l, 2, 20, 1, "Armor", "Leather",
      1, (id and TOKEN[id]) or "INVTYPE_SHOULDER", nil, 500
  end,
  GetItemStats = function(arg) return STATS[arg] end,
}
C_PlayerInfo = { CanUseItem = function() return true end }
C_TooltipInfo = {
  GetHyperlink = function(l)
    local lines = LINES[l]
    if lines == nil then return nil end
    if SECRET_MODE and l == WORN then
      local out = {}
      for i, s in ipairs(lines) do out[i] = { leftText = s } end
      return { lines = out }
    end
    return { lines = lines }
  end,
}
-- The judging spec, hand-built the way buildSpec builds it for a
-- talent-resto druid (the diagnosis spec's fixture). buildSpec itself
-- is an input factory, not the surface under test; the judge, the
-- worn-link read and the line reader are the shipped ones.
local spec = {
  class = "DRUID", role = "spell", clientRole = "HEALER",
  order = V.classRoleOrder("DRUID", "spell"), level = 20,
  weightsKey = "resto", context = "dungeon", name = "Restoration",
}
CA.buildSpec = function() return spec end

-- Totals fixture (diagnosis): MP5 pool 12, so the pads' 3 MP5 is a
-- quarter of the pool and cannot be forgiven by the fences.
CA._totals = function()
  return { stats = { Strength = 40, Agility = 60, Stamina = 70,
    Intellect = 80, Spirit = 90, Armor = 1200,
    Healing = 60, SpellDamage = 20, Defense = 100,
    Crit = 100, MP5 = 12, HP5 = 10, Hit = 100, Haste = 100,
    AttackPower = 50, Block = 100, Dodge = 100, Parry = 100 } }
end

-- Count real judge calls (the debounce leg measures re-judges).
local realJudge = CA._judgeQuestReward
local judgeCalls = 0
CA._judgeQuestReward = function(...)
  judgeCalls = judgeCalls + 1
  return realJudge(...)
end
local glyphLog = {}
local realPaint = CA._paintGlyph
CA._paintGlyph = function(target, kind, mark)
  glyphLog[target] = kind
  if type(realPaint) == "function" then pcall(realPaint, target, kind, mark) end
end

-- Roll frames (the overlay spec's pooled-frame shape).
local function makeRollFrame(name)
  local f = CreateFrame("Frame", name, UIParent)
  local hooks = {}
  function f:HookScript(ev, fn)
    hooks[ev] = hooks[ev] or {}
    hooks[ev][#hooks[ev] + 1] = fn
  end
  local origShow, origHide = f.Show, f.Hide
  function f:Show()
    local wasShown = self:IsShown()
    origShow(self)
    if not wasShown and hooks.OnShow then
      for _, fn in ipairs(hooks.OnShow) do fn(self) end
    end
  end
  function f:Hide()
    local wasShown = self:IsShown()
    origHide(self)
    if wasShown and hooks.OnHide then
      for _, fn in ipairs(hooks.OnHide) do fn(self) end
    end
  end
  local icon = CreateFrame("Button", name .. "IconFrame", f)
  f.IconFrame = icon
  f:Hide()
  return f
end

local frames = {}
for i = 1, 4 do
  frames[i] = makeRollFrame("GroupLootFrame" .. i)
  _G["GroupLootFrame" .. i] = frames[i]
end
NUM_GROUP_LOOT_FRAMES = 4
GetLootRollItemLink = function(rollID)
  if rollID == 101 or rollID == 102 then return CAND end
  return nil
end
LR.InstallHooks()

local function showRoll(frame, rollID)
  frame.rollID = rollID
  frame:Show()
  drainTimers()
end
local function verdictOf(frame)
  return frame.__mightiePackLootRollVerdict
end
local function markShown(frame)
  local m = frame.IconFrame.MightiePackLootRollMark
  return type(m) == "table" and m:IsShown() == true
end

-- ═══════════════════════════════════════════════════════════════════
-- B. WITHHELD LINES AT ROLL-OPEN; ITEM DATA ARRIVES; BADGE CORRECTS.
-- ═══════════════════════════════════════════════════════════════════
setSecretWindow(true)
showRoll(frames[1], 101)
check(verdictOf(frames[1]) == "UPGRADE",
  "B. roll judged inside the secrecy window stamps UPGRADE "
    .. "(the -MP5 loss does not exist yet; got " .. tostring(verdictOf(frames[1])) .. ")")
check(markShown(frames[1]) == true, "B. the UPGRADE mark is drawn")
check(glyphLog[frames[1].IconFrame] == "upgrade", "B. the upgrade glyph is painted")

setSecretWindow(false)  -- the withheld lines now read normally
local callsBefore = judgeCalls
local delivered = fireEvent("GET_ITEM_INFO_RECEIVED", 9002)
check(delivered == true,
  "B. GET_ITEM_INFO_RECEIVED is delivered to the roll surface (registered)")
check(judgeCalls == callsBefore,
  "B. the arrival does not re-judge synchronously (debounce window first)")
drainTimers()
check(judgeCalls > callsBefore, "B. the debounced pass re-judges the roll")
check(verdictOf(frames[1]) == nil,
  "B. the badge corrects to Not an upgrade (TRADE_OFF, no mark) once the lines arrive "
    .. "(got " .. tostring(verdictOf(frames[1])) .. ")")
check(markShown(frames[1]) == false, "B. the UPGRADE mark is removed on the correction")
check(glyphLog[frames[1].IconFrame] == nil, "B. the upgrade glyph is cleared")

-- ═══════════════════════════════════════════════════════════════════
-- C. WITHHELD LINES; COMBAT ENDS WITH NO DEFERRED DRAW; BADGE CORRECTS.
-- ═══════════════════════════════════════════════════════════════════
frames[1]:Hide()
setSecretWindow(true)
showRoll(frames[1], 101)
check(verdictOf(frames[1]) == "UPGRADE",
  "C. precondition: the window-stamped badge reads UPGRADE again")
check(LR.State().deferred == false,
  "C. precondition: no draw was deferred (the badge drew fine)")

setSecretWindow(false)  -- combat ends; the secrecy window closes
check(fireEvent("PLAYER_REGEN_ENABLED") == true, "C. PLAYER_REGEN_ENABLED is delivered")
check(verdictOf(frames[1]) == nil,
  "C. combat ending re-judges even without a deferred draw to Not an upgrade (no mark) "
    .. "(got " .. tostring(verdictOf(frames[1])) .. ")")

-- ═══════════════════════════════════════════════════════════════════
-- D. FULL DATA FROM THE START: TRADE_OFF, AND THE TRIGGERS MOVE NOTHING.
-- ═══════════════════════════════════════════════════════════════════
setSecretWindow(false)
showRoll(frames[2], 102)
check(verdictOf(frames[2]) == nil,
  "D. a roll judged on full data is TRADE_OFF (no badge) from the start "
    .. "(got " .. tostring(verdictOf(frames[2])) .. ")")
fireEvent("GET_ITEM_INFO_RECEIVED", 9001)
drainTimers()
check(verdictOf(frames[2]) == nil,
  "D. an item-data re-judge does not move a correct verdict (still no badge)")
fireEvent("PLAYER_REGEN_ENABLED")
check(verdictOf(frames[2]) == nil,
  "D. a combat-end re-judge does not move a correct verdict (still no badge)")

-- ═══════════════════════════════════════════════════════════════════
-- E. DEBOUNCE: A BURST OF ITEM-DATA EVENTS COSTS ONE REFRESH PASS.
-- ═══════════════════════════════════════════════════════════════════
frames[1]:Hide()  -- frame 2 is now the only shown roll
judgeCalls = 0
local refreshedBefore = LR.State().refreshed
for _ = 1, 3 do fireEvent("GET_ITEM_INFO_RECEIVED", 9001) end
for _ = 1, 3 do fireEvent("ITEM_DATA_LOAD_RESULT", 9001, true) end
check(judgeCalls == 0,
  "E. six item-data events inside the window judge nothing yet")
drainTimers()
check(LR.State().refreshed == refreshedBefore + 1,
  "E. the burst collapses into exactly one refresh pass (got "
    .. tostring(LR.State().refreshed - refreshedBefore) .. ")")
check(judgeCalls == 1,
  "E. the one pass judges the one shown roll exactly once (got "
    .. tostring(judgeCalls) .. ")")

-- ═══════════════════════════════════════════════════════════════════
-- F. OFF STATE: EVERY TRIGGER ARRIVES; NOTHING HAPPENS AT ALL.
-- ═══════════════════════════════════════════════════════════════════
frames[1]:Hide()
frames[2]:Hide()
setSecretWindow(false)
showRoll(frames[3], 101)
check(verdictOf(frames[3]) == nil,
  "F. precondition: a full-data roll is TRADE_OFF (no badge) while on")
LR.SetEnabled(false)
check(LR.State().enabled == false, "F. the feature reads off after the toggle")
check(verdictOf(frames[3]) == nil and markShown(frames[3]) == false,
  "F. the toggle itself clears the drawn badge (SetEnabled's contract)")
frames[3]:Hide()

-- Count every glyph paint from here. Refresh bails on its own when
-- the feature is off, but only AFTER running Clear() -- so a mutant
-- that drops a guard and calls Refresh anyway is invisible to the
-- judge counter, yet still paints a clear over every frame. The
-- paint counter is what makes "genuinely silent" testable.
local paintCalls = 0
local glyphPaint = CA._paintGlyph
CA._paintGlyph = function(target, kind, mark)
  paintCalls = paintCalls + 1
  return glyphPaint(target, kind, mark)
end

showRoll(frames[4], 102)
check(verdictOf(frames[4]) == nil,
  "F. a roll opening while off is never judged (the OnShow hook stays silent)")
local callsOff = judgeCalls
local refreshedOff = LR.State().refreshed
check(fireEvent("GET_ITEM_INFO_RECEIVED", 9001) == true,
  "F. GET_ITEM_INFO_RECEIVED is delivered while off (registered)")
check(fireEvent("ITEM_DATA_LOAD_RESULT", 9001, true) == true,
  "F. ITEM_DATA_LOAD_RESULT is delivered while off (registered)")
check(fireEvent("PLAYER_REGEN_ENABLED") == true,
  "F. PLAYER_REGEN_ENABLED is delivered while off (registered)")
check(#timerQueue == 0,
  "F. no trigger schedules a refresh while off (got "
    .. tostring(#timerQueue) .. " queued)")
drainTimers()
check(judgeCalls == callsOff, "F. no trigger judges while off")
check(paintCalls == 0,
  "F. no trigger paints or clears while off (got "
    .. tostring(paintCalls) .. " paint calls)")
check(LR.State().refreshed == refreshedOff, "F. no refresh pass runs while off")
check(verdictOf(frames[4]) == nil and markShown(frames[4]) == false,
  "F. no badge is stamped while off")
LR.SetEnabled(true)
check(verdictOf(frames[4]) == nil and markShown(frames[4]) == false,
  "F. turning the feature back on re-judges the visible roll (TRADE_OFF still unmarked)")
check(judgeCalls > callsOff, "F. the re-enable actually re-judged the visible roll")
frames[4]:Hide()

-- ═══════════════════════════════════════════════════════════════════
-- G. UPGRADE -> NO BADGE: THE WORN SIDE BECOMES STRICTLY BETTER
-- MID-ROLL; THE RE-JUDGE MUST REMOVE THE DRAWN MARK.
-- ═══════════════════════════════════════════════════════════════════
local WORN2 = link(9003, "Pristine Pads")
LINES[WORN2] = { "Pristine Pads", "Soulbound", "Shoulder", "70 Armor",
  "+8 Agility", "+10 Spirit",
  "Equip: Restores 3 Mana per 5 sec.",
  "Equip: Restores 10 Health per 5 sec.",
  "Durability 40 / 40", "Requires Level 20", "Sell Price: 9 Silver 9 Copper" }
TOKEN[9003] = "INVTYPE_SHOULDER"
STATS["item:9003"] = { ITEM_MOD_AGILITY_SHORT = 8, ITEM_MOD_SPIRIT_SHORT = 10,
  ITEM_MOD_MANA_REGENERATION = 3, ITEM_MOD_HEALTH_REGEN = 10 }

setSecretWindow(true)
showRoll(frames[2], 102)
check(verdictOf(frames[2]) == "UPGRADE" and markShown(frames[2]) == true,
  "G. precondition: the window-stamped badge reads UPGRADE, mark drawn")

WORN_BY_SLOT[3] = WORN2  -- the worn side becomes strictly better
setSecretWindow(false)
local refreshedG = LR.State().refreshed
check(fireEvent("GET_ITEM_INFO_RECEIVED", 9003) == true,
  "G. the new worn item's data arrival is delivered")
drainTimers()
check(LR.State().refreshed == refreshedG + 1,
  "G. the arrival costs exactly one re-judge pass")
check(verdictOf(frames[2]) == nil,
  "G. the pair leaves badge territory (got "
    .. tostring(verdictOf(frames[2])) .. ")")
check(markShown(frames[2]) == false,
  "G. the drawn UPGRADE mark is removed, not left stale")
check(glyphLog[frames[2].IconFrame] == nil,
  "G. the upgrade glyph is cleared with the mark")
WORN_BY_SLOT[3] = WORN
frames[2]:Hide()

if failed == 0 then
  print(string.format("loot_roll_rejudge_spec: %d check(s), 0 failed", checks))
  print("loot_roll_rejudge_spec: ok")
else
  print(string.format("loot_roll_rejudge_spec: %d of %d check(s) failed", failed, checks))
  os.exit(1)
end
