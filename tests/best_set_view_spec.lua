-- best_set_view_spec.lua — §10 Spec #9 + BestSetView UI states + combat guard + Equip seam.
--
-- Run from the repo root:  lua5.1 tests/best_set_view_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."

local failed, checks = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    print("FAIL: " .. tostring(msg))
  end
end
local function eq(a, b, msg)
  check(a == b, ("%s (got %s, want %s)"):format(msg, tostring(a), tostring(b)))
end

local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install({ width = 1920, height = 1080 })

-- R-29: a click no longer runs the search on its own stack — it paints the
-- busy state, then hands the heavy work to C_Timer.After(0, ...). This client
-- is deterministic and has no frame loop, so the timer queue is driven by
-- hand: `flushTimers()` runs whatever the click scheduled, in order.
local PENDING_TIMERS = {}
C_Timer = {
  After = function(_seconds, fn) PENDING_TIMERS[#PENDING_TIMERS + 1] = fn end,
  NewTimer = function() return { Cancel = function() end } end,
}
local function flushTimers()
  local guard = 0
  while #PENDING_TIMERS > 0 and guard < 100 do
    guard = guard + 1
    local fn = table.remove(PENDING_TIMERS, 1)
    fn()
  end
end

local TOUCH = root .. "/MightiePack/Modules/Touchstone/"

tinsert = table.insert
tremove = table.remove
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
MightiePackDB = { modules = {} }
StatForgeDB = { ui = { scale = 1 }, firstUse = false }
ChestAdvisorDB = { gearFor = "combat", context = "leveling" }

local pkg = { PackVersion = function() return "0.5.0" end }
_G.MightiePack = pkg

local COMBAT = false
InCombatLockdown = function() return COMBAT end
UnitAffectingCombat = function() return COMBAT end
TooltipDataProcessor = { AddTooltipPostCall = function() end }
Enum = { TooltipDataType = { Item = 0 } }
CreateColor = function(r, g, b) return { GetRGB = function() return r, g, b end } end

local function link(id, name)
  return ("|cnIQ3:|Hitem:%d::::::::70:1::::::|h[%s]|h|r"):format(id, name)
end

local R_STRONG = link(9701, "Band of the Tiger")
local R_WEAK   = link(9702, "Cracked Band")
local R_CAND   = link(9703, "Ring of the Bear")
local MH_WORN  = link(9710, "Warlord's Sword")
local MH_CAND  = link(9711, "Keen Main-Hand Blade")

local LINES = {
  [R_STRONG] = { "Band of the Tiger", "Finger", "+20 Agility", "Item Level 40" },
  [R_WEAK]   = { "Cracked Band", "Finger", "+3 Agility", "Item Level 30" },
  [R_CAND]   = { "Ring of the Bear", "Finger", "+8 Agility", "Item Level 40" },
  [MH_WORN]  = { "Warlord's Sword", "Main Hand  Sword", "40 - 56 Damage  Speed 2.00", "(24.0 damage per second)" },
  [MH_CAND]  = { "Keen Main-Hand Blade", "Main Hand  Sword", "50 - 70 Damage  Speed 2.00", "(30.0 damage per second)" },
}
local TOKEN = {
  [9701] = "INVTYPE_FINGER", [9702] = "INVTYPE_FINGER", [9703] = "INVTYPE_FINGER",
  [9710] = "INVTYPE_WEAPONMAINHAND", [9711] = "INVTYPE_WEAPONMAINHAND",
}

local WORN = { [11] = R_STRONG, [12] = R_WEAK, [16] = MH_WORN }
local WORN_IDS = { [11] = 9701, [12] = 9702, [16] = 9710 }
function GetInventoryItemLink(unit, slot)
  if unit == "player" then return WORN[slot] end
  return nil
end
function GetInventoryItemID(unit, slot)
  if unit == "player" then return WORN_IDS[slot] end
  return nil
end
function UnitClass(unit) if unit == "player" then return "Rogue", "ROGUE", 4 end end
function UnitLevel(unit) if unit == "player" then return 40 end end
function UnitName(unit) if unit == "player" then return "Testrogue" end end

C_Item = {
  GetItemInfoInstant = function(id)
    return id, "Item " .. tostring(id), nil, TOKEN[id] or "INVTYPE_FINGER", 0, 14, 4
  end,
  GetItemInfo = function(l)
    local lines = LINES[l]
    local id = l and tonumber(l:match("item:(%d+)")) or nil
    return lines and lines[1] or nil, l, 3, 70, 1, "Armor", "Misc",
      1, (id and TOKEN[id]) or "INVTYPE_FINGER", nil, 500
  end,
  GetItemIconByID = function(id)
    return 130000 + (tonumber(id) or 0)
  end,
}
C_PlayerInfo = { CanUseItem = function() return true end }

local BAGS = {
  [0] = {
    [1] = { hyperlink = R_CAND, itemID = 9703, iconFileID = 139703 },
    [2] = { hyperlink = MH_CAND, itemID = 9711, iconFileID = 139711 },
  },
}
local EQUIP_LOG = {}
local function resetEquipLog() EQUIP_LOG = {} end

C_Container = {
  GetContainerNumSlots = function(bag) return #(BAGS[bag] or {}) end,
  GetContainerItemInfo = function(bag, slot) return (BAGS[bag] or {})[slot] end,
  GetContainerItemLink = function(bag, slot)
    local info = (BAGS[bag] or {})[slot]
    return info and info.hyperlink or nil
  end,
  PickupContainerItem = function(bag, slot)
    EQUIP_LOG[#EQUIP_LOG + 1] = { api = "C_Container.PickupContainerItem", bag = bag, slot = slot }
  end,
}
function PickupInventoryItem(invSlot)
  EQUIP_LOG[#EQUIP_LOG + 1] = { api = "PickupInventoryItem", slot = invSlot }
end
C_TooltipInfo = {
  GetHyperlink = function(l)
    local lines = LINES[l]
    if lines == nil then return nil end
    return { lines = lines }
  end,
}

local function loadTouch(name)
  local chunk, err = loadfile(TOUCH .. name)
  check(chunk ~= nil, "loadfile " .. name .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. name .. ": " .. tostring(e))
end
for _, name in ipairs({
  "Bootstrap.lua", "Constants.lua", "Weights.lua", "UI.lua",
  "UpgradesTab.lua", "LogTab.lua",
  "ChestAdvisor/Marks.lua", "ChestAdvisor/Verdict.lua", "ChestAdvisor/StatOrders.lua",
  "ChestAdvisor/Arbitration.lua", "ChestAdvisor/ChestAdvisor.lua", "GearAPI.lua",
}) do loadTouch(name) end

local function loadPack(rel)
  local chunk, err = loadfile(root .. "/MightiePack/" .. rel)
  check(chunk ~= nil, "loadfile " .. rel .. ": " .. tostring(err))
  if not chunk then return false end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. rel .. ": " .. tostring(e))
  return ok
end

loadPack("Modules/Window/BestSetView.lua")

local CA = _G.ChestAdvisor
local SF = _G.StatForge
local BSV = pkg.Window and pkg.Window.BestSetView
check(type(SF) == "table", "StatForge loaded")
check(type(SF.UpgradesTabEquipRow) == "function", "UpgradesTab exports SF.UpgradesTabEquipRow")
check(type(SF.UpgradesTabEquipBlockReason) == "function", "UpgradesTab exports SF.UpgradesTabEquipBlockReason")
check(type(BSV) == "table", "pkg.Window.BestSetView loaded")
check(type(SF.BestSetMount) == "table", "SF.BestSetMount registered")

if type(BSV) ~= "table" or type(SF.BestSetMount) ~= "table" or type(SF.UpgradesTabEquipRow) ~= "function" then
  print(("best_set_view_spec: %d checks, %d failures (missing module/seam)"):format(checks, failed))
  os.exit(1)
end

check(pcall(CA.Enable), "ChestAdvisor.Enable")
CA._totals = function()
  return { stats = { Strength = 90, Agility = 130, Stamina = 95, Intellect = 40, Spirit = 45, Armor = 900, AttackPower = 220 } }
end
CA.scan()

local ENCHANT_NOTE = "New enchants/gems not counted (enchants already on your worn gear stay counted against bag pieces — the gain shown is a floor)."

local searchCalls = 0
local nextSearchResult = nil
BSV._searchFn = function()
  searchCalls = searchCalls + 1
  return nextSearchResult
end

-- ═══ 1. Header button placement & initial closed state ═════════════════════
SF.ShowMain("upgrades")

local st = BSV.State()
eq(st.open, false, "1: panel starts closed")
eq(st.buttonEnabled, true, "1: Find best set button enabled out of combat")
eq(st.combatReason, nil, "1: no combat reason out of combat")

local host = nil
for _, f in ipairs(C.allFrames) do
  if type(f) == "table" and type(f.bestSetBtn) == "table" then
    host = f
    break
  end
end
check(host ~= nil, "1: UpgradesTab host carries bestSetBtn")
if host then
  check(host.bestSetBtn:IsShown(), "1: bestSetBtn is shown")
  check(host.bestSetBtn:IsEnabled(), "1: bestSetBtn is enabled out of combat")
  eq(host.bestSetBtn.label and host.bestSetBtn.label:GetText(), "Find best set", "1: button label")
  check(host.bestSetBtn._primary == true, "1: bestSetBtn carries the primary (accent) treatment")
  check(type(host.bestSetPanel) == "table" and host.bestSetPanel.backBtn._primary == true,
    "1: Back to list carries the primary (accent) treatment")
  check(type(host.bestSetPanel) == "table" and host.bestSetPanel.rerunBtn._primary == true,
    "1: Re-run carries the primary (accent) treatment")
  local btnR = C.Rect(host.bestSetBtn)
  local togR = C.Rect(host.toggle)
  check(btnR.right <= togR.left + 0.01,
    ("1: bestSetBtn sits left of toggle (btn right %.1f, toggle left %.1f)"):format(btnR.right, togR.left))
  check(type(host.bestSetPanel) == "table" and not host.bestSetPanel:IsShown(),
    "1: bestSetPanel starts hidden")
  check(host.columns:IsShown(), "1: normal UpgradesTab columns shown initially")
end

-- The topmost frame above the tab host (the main window), for resize cases.
local function rootFrame()
  local top = host
  while type(top) == "table" and type(top.GetParent) == "function"
    and type(top:GetParent()) == "table" and top:GetParent() ~= UIParent do
    top = top:GetParent()
  end
  return top
end

-- ═══ 2. Combat guard (§8) ══════════════════════════════════════════════════
COMBAT = true
SF.RefreshActiveTab()
st = BSV.State()
eq(st.buttonEnabled, false, "2: in combat buttonEnabled is false")
eq(st.combatReason, "Disabled in combat", "2: combatReason names combat")
if host then
  check(not host.bestSetBtn:IsEnabled(), "2: bestSetBtn disabled in combat")
  local before = searchCalls
  C.lastScriptError = nil
  C.FireScript(host.bestSetBtn, "OnClick")
  eq(searchCalls, before, "2: clicking Find best set in combat does not call search")
  eq(BSV.State().open, false, "2: clicking in combat keeps panel closed")
  eq(C.lastScriptError, nil, "2: in-combat click raises no error")
end

COMBAT = false
SF.RefreshActiveTab()
eq(BSV.State().buttonEnabled, true, "2: out of combat buttonEnabled restored")
eq(BSV.State().combatReason, nil, "2: out of combat combatReason cleared")

-- ═══ 3. Result state (a): proposal with tank two-axis gain, ignored, §7 note ═
nextSearchResult = {
  status = "proposal",
  authority = "tank",
  context = "raid",
  posture = "balanced",
  swaps = {
    {
      equipSlot = 12, slotWord = "finger",
      bag = 0, slot = 1, link = R_CAND, name = "Ring of the Bear", id = 9703,
      wornLink = R_WEAK, wornName = "Cracked Band", wornId = 9702,
    },
    {
      equipSlot = 16, slotWord = "main hand",
      bag = 0, slot = 2, link = MH_CAND, name = "Keen Main-Hand Blade", id = 9711,
      wornLink = MH_WORN, wornName = "Warlord's Sword", wornId = 9710,
    },
  },
  gainText = "survival +4.2% (+3.8% to +4.6%) · threat -1.1% (-1.4% to -0.8%)",
  ignoredText = "Ignored words: +10 Frost Resistance",
  enchantNote = ENCHANT_NOTE,
  stale = false,
}

C.FireScript(host.bestSetBtn, "OnClick")
flushTimers()
st = BSV.State()
eq(searchCalls, 1, "3: clicking Find best set invokes search once")
eq(st.open, true, "3: panel opens")
eq(st.status, "proposal", "3: status is proposal")
eq(st.stale, false, "3: fresh proposal is not stale")
eq(st.swapsCount, 2, "3: swapsCount is 2")
eq(#st.rows, 2, "3: 2 swap rows displayed")
check(host.bestSetPanel:IsShown(), "3: bestSetPanel shown")
check(not host.columns:IsShown(), "3: normal columns hidden when panel open")
check(not host.viewport:IsShown(), "3: normal viewport hidden when panel open")
check(not host.empty:IsShown(), "3: normal empty label hidden when panel open")
check(type(st.summaryText) == "string"
  and st.summaryText:find("survival +4.2%", 1, true) ~= nil
  and st.summaryText:find("threat -1.1%", 1, true) ~= nil,
  "3: tank two-axis gainText displayed (" .. tostring(st.summaryText) .. ")")
eq(st.ignoredText, "Ignored words: +10 Frost Resistance", "3: ignored disclosure displayed")
eq(st.enchantNote, ENCHANT_NOTE, "3: §7 enchant floor note displayed")
eq(st.staleText, nil, "3: no stale banner on fresh proposal")

-- Verify row contents
eq(st.rows[1].slotWord, "finger", "3: row 1 slotWord")
eq(st.rows[1].name, "Ring of the Bear", "3: row 1 proposed name")
eq(st.rows[1].vsText, "vs Cracked Band", "3: row 1 vs wornName")
eq(st.rows[1].equipEnabled, true, "3: row 1 Equip enabled")
eq(st.rows[2].slotWord, "main hand", "3: row 2 slotWord")
eq(st.rows[2].name, "Keen Main-Hand Blade", "3: row 2 proposed name")
eq(st.rows[2].vsText, "vs Warlord's Sword", "3: row 2 vs wornName")
eq(st.rows[2].equipEnabled, true, "3: row 2 Equip enabled")

-- ═══ 4. Spec #9: Stale after equip + Re-run + OnEquipmentChanged ═══════════
resetEquipLog()
local rowFrame1 = host.bestSetPanel.rows[1]
local rowFrame2 = host.bestSetPanel.rows[2]
check(type(rowFrame1) == "table" and type(rowFrame1.equip) == "table", "4: row 1 has equip button")
C.FireScript(rowFrame1.equip, "OnClick")

eq(#EQUIP_LOG, 2, "4: clicking Equip triggers real 2-call equip seam")
eq(EQUIP_LOG[1] and EQUIP_LOG[1].api, "C_Container.PickupContainerItem", "4: bag pickup called")
eq(EQUIP_LOG[1] and EQUIP_LOG[1].bag, 0, "4: bag 0")
eq(EQUIP_LOG[1] and EQUIP_LOG[1].slot, 1, "4: slot 1")
eq(EQUIP_LOG[2] and EQUIP_LOG[2].api, "PickupInventoryItem", "4: inventory slot click called")
eq(EQUIP_LOG[2] and EQUIP_LOG[2].slot, 12, "4: destination slot 12")

st = BSV.State()
eq(st.stale, true, "4: proposal IMMEDIATELY marked stale after Equip")
check(type(st.staleText) == "string" and st.staleText:lower():find("stale", 1, true) ~= nil,
  "4: stale banner shown (" .. tostring(st.staleText) .. ")")
check(not rowFrame2.equip:IsEnabled(), "4: remaining Equip button disabled when stale")
eq(st.rows[2].equipEnabled, false, "4: state reports row 2 Equip disabled")

-- Clicking disabled/stale row 2 Equip refuses cleanly
resetEquipLog()
C.FireScript(rowFrame2.equip, "OnClick")
eq(#EQUIP_LOG, 0, "4: clicking stale Equip makes zero client calls")

-- In combat, Re-run is disabled and refuses cleanly
COMBAT = true
BSV.OnCombatChanged()
check(not host.bestSetPanel.rerunBtn:IsEnabled(), "4: Re-run disabled in combat")
local callsBeforeCombatRerun = searchCalls
C.FireScript(host.bestSetPanel.rerunBtn, "OnClick")
eq(searchCalls, callsBeforeCombatRerun, "4: Re-run in combat does not search")

COMBAT = false
BSV.OnCombatChanged()
check(host.bestSetPanel.rerunBtn:IsEnabled(), "4: Re-run re-enabled out of combat")

-- Click Re-run out of combat -> clears stale and restores fresh proposal
C.FireScript(host.bestSetPanel.rerunBtn, "OnClick")
flushTimers()
eq(searchCalls, 2, "4: Re-run invokes search")
st = BSV.State()
eq(st.stale, false, "4: Re-run clears stale flag")
eq(st.staleText, nil, "4: stale banner hidden after Re-run")
eq(st.rows[1].equipEnabled, true, "4: Equip enabled again after Re-run")

-- PLAYER_EQUIPMENT_CHANGED / BSV.OnEquipmentChanged() marks open proposal stale
BSV.OnEquipmentChanged()
st = BSV.State()
eq(st.stale, true, "4: OnEquipmentChanged marks open proposal stale")
check(type(st.staleText) == "string" and st.staleText:lower():find("stale", 1, true) ~= nil,
  "4: stale banner shown after OnEquipmentChanged")
check(not rowFrame1.equip:IsEnabled(), "4: Equip disabled after OnEquipmentChanged")

-- ═══ 5. Result state (b): about_even ═══════════════════════════════════════
nextSearchResult = {
  status = "about_even",
  reason = "Margin is within perturbation tolerance.",
}
C.FireScript(host.bestSetPanel.rerunBtn, "OnClick")
flushTimers()
st = BSV.State()
eq(st.status, "about_even", "5: status is about_even")
eq(st.swapsCount, 0, "5: swapsCount is 0")
eq(#st.rows, 0, "5: 0 swap rows rendered")
check(type(st.summaryText) == "string"
  and st.summaryText:find("About even — keep what you're wearing.", 1, true) ~= nil,
  "5: about_even one-liner shown (" .. tostring(st.summaryText) .. ")")
eq(st.enchantNote, nil, "5: enchant note hidden on about_even")

-- ═══ 6. Result state (c): nothing_searchable and blocked ═══════════════════
nextSearchResult = {
  status = "nothing_searchable",
  reason = "No equippable bag items for searchable slots.",
}
C.FireScript(host.bestSetPanel.rerunBtn, "OnClick")
flushTimers()
st = BSV.State()
eq(st.status, "nothing_searchable", "6a: status is nothing_searchable")
eq(st.swapsCount, 0, "6a: swapsCount is 0")
eq(#st.rows, 0, "6a: 0 swap rows rendered")
eq(st.summaryText, "No equippable bag items for searchable slots.", "6a: reason displayed")
eq(st.enchantNote, nil, "6a: enchant note hidden")

nextSearchResult = {
  status = "blocked",
  cause = "secret_totals",
  reason = "Character stats are temporarily secret.",
}
C.FireScript(host.bestSetPanel.rerunBtn, "OnClick")
flushTimers()
st = BSV.State()
eq(st.status, "blocked", "6b: status is blocked")
eq(st.swapsCount, 0, "6b: swapsCount is 0")
eq(#st.rows, 0, "6b: 0 swap rows rendered")
eq(st.summaryText, "Character stats are temporarily secret.", "6b: reason displayed")

-- ═══ 7. Back to list ═══════════════════════════════════════════════════════
C.FireScript(host.bestSetPanel.backBtn, "OnClick")
st = BSV.State()
eq(st.open, false, "7: Back to list closes panel")
check(not host.bestSetPanel:IsShown(), "7: bestSetPanel hidden")
check(host.columns:IsShown(), "7: UpgradesTab columns restored")
check(host.viewport:IsShown(), "7: UpgradesTab viewport restored")

-- ═══ 8. R-29: one search at a time, painted before it runs ═════════════════
-- The click used to run the whole bag-wide search on its own stack, so the
-- button never got a frame to show it was working and a second click queued a
-- second run. Now: busy → click is a no-op → the deferred run lands once.
do
  local function swapFor(i)
    return {
      equipSlot = 12, slotWord = "finger",
      bag = 0, slot = 1, link = R_CAND, name = "Ring " .. i, id = 9703,
      wornLink = R_WEAK, wornName = "Cracked Band", wornId = 9702,
    }
  end
  nextSearchResult = { status = "proposal", swaps = { swapFor(1) }, gainText = "" }
  local before = searchCalls
  C.FireScript(host.bestSetBtn, "OnClick")
  eq(searchCalls, before, "8: the click itself does not run the search on its own stack")
  check(BSV.State().busy == true, "8: the click leaves the module busy")
  check(not host.bestSetBtn:IsEnabled(), "8: Find best set is disabled while busy")
  eq(host.bestSetBtn.label and host.bestSetBtn.label:GetText(), "Searching...",
    "8: the button says it is searching")
  check(not host.bestSetPanel.rerunBtn:IsEnabled(), "8: Re-run is disabled while busy")

  -- A second click while the first is still queued must do nothing at all.
  C.FireScript(host.bestSetBtn, "OnClick")
  C.FireScript(host.bestSetPanel.rerunBtn, "OnClick")
  eq(searchCalls, before, "8: a second click while busy is a no-op")
  eq(#PENDING_TIMERS, 1, "8: the busy guard queues no second run")

  flushTimers()
  eq(searchCalls, before + 1, "8: the deferred run invokes the search exactly once")
  local st8 = BSV.State()
  eq(st8.busy, false, "8: the run clears the busy flag")
  check(host.bestSetBtn:IsEnabled(), "8: Find best set is enabled again")
  eq(host.bestSetBtn.label and host.bestSetBtn.label:GetText(), "Find best set",
    "8: the button label returns to its own text")
  eq(st8.status, "proposal", "8: the deferred run lands its result")
end

-- ═══ 9. R-10: the panel draws at most 6 rows and states the rest ═══════════
do
  local function proposal(n)
    local swaps = {}
    for i = 1, n do
      swaps[i] = {
        equipSlot = 12, slotWord = "finger",
        bag = 0, slot = 1, link = R_CAND, name = "Ring " .. i, id = 9703,
        wornLink = R_WEAK, wornName = "Cracked Band", wornId = 9702,
      }
    end
    return { status = "proposal", swaps = swaps, gainText = "survival +1.0%" }
  end

  nextSearchResult = proposal(9)
  C.FireScript(host.bestSetPanel.rerunBtn, "OnClick")
  flushTimers()
  local st9 = BSV.State()
  eq(st9.swapsCount, 9, "9: the proposal carries 9 swaps")
  -- At this panel height the summary block leaves room for 5 rows; the
  -- fit cap (case 16) draws 5 and states the rest rather than spilling.
  eq(#st9.rows, 5, "9: the panel renders 5 rows at this height, not 9")
  local more = host.bestSetPanel.moreLabel
  check(type(more) == "table", "9: the panel carries a tail label")
  if more then
    eq(more:GetText(), "+4 more upgrades", "9: the tail states the 4 hidden upgrades")
    check(more:IsShown(), "9: the tail line is shown")
  end
  check(host.bestSetPanel.rows[6] == nil or not host.bestSetPanel.rows[6]:IsShown(),
    "9: no sixth row frame is shown")
  eq(st9.rows[5].name, "Ring 5", "9: the fifth rendered row is the fifth swap")

  -- Exactly at the cap, on a panel tall enough to hold it: six rows and
  -- no tail line.
  local root9 = rootFrame()
  local root9W, root9H = C.Rect(root9).width, C.Rect(root9).height
  if type(root9.SetSize) == "function" then root9:SetSize(root9W, 1000) end
  nextSearchResult = proposal(6)
  C.FireScript(host.bestSetPanel.rerunBtn, "OnClick")
  flushTimers()
  eq(#BSV.State().rows, 6, "9: a 6-swap proposal renders all 6 rows on a tall panel")
  if more then
    check(not more:IsShown(), "9: no tail line at exactly the cap")
    eq(more:GetText(), "", "9: the tail line is blank at exactly the cap")
  end
  if type(root9.SetSize) == "function" then root9:SetSize(root9W, root9H) end

  -- A shorter proposal hides the row frames the longer one created.
  nextSearchResult = proposal(2)
  C.FireScript(host.bestSetPanel.rerunBtn, "OnClick")
  flushTimers()
  eq(#BSV.State().rows, 2, "9: a 2-swap proposal renders 2 rows")
  local shown = 0
  for _, r in ipairs(host.bestSetPanel.rows) do
    if r:IsShown() then shown = shown + 1 end
  end
  eq(shown, 2, "9: the 4 leftover row frames are hidden")
  if more then
    check(not more:IsShown(), "9: no tail line on a short proposal")
  end

  -- And the non-proposal branches clear the tail too.
  nextSearchResult = { status = "about_even", reason = "Too close to call." }
  C.FireScript(host.bestSetPanel.rerunBtn, "OnClick")
  flushTimers()
  if more then
    check(not more:IsShown(), "9: the tail is hidden on an about_even answer")
    eq(more:GetText(), "", "9: the tail text is cleared on an about_even answer")
  end
end

-- ═══ 10. Dec 24, 2026: Disable under the cursor fires OnLeave ═════════════
-- On the owner's client, disabling a button the cursor is resting on fires
-- the button's OnLeave script, and this view's leave handler repaints the
-- combat widgets — which disable the button again. Live, clicking Find
-- best set looped that to a C stack overflow. This section re-arms the
-- search button with the client's behaviour (every Disable also fires
-- OnLeave) and proves the click still lands exactly one deferred search.
do
  local btn = host.bestSetBtn
  local rawDisable = btn.Disable
  local disableCalls = 0
  btn.Disable = function(self, ...)
    disableCalls = disableCalls + 1
    local out = rawDisable(self, ...)
    C.FireScript(self, "OnLeave")
    return out
  end

  nextSearchResult = { status = "proposal", swaps = { {
    equipSlot = 12, slotWord = "finger",
    bag = 0, slot = 1, link = R_CAND, name = "Ring 10", id = 9703,
    wornLink = R_WEAK, wornName = "Cracked Band", wornId = 9702,
  } }, gainText = "" }
  local before = searchCalls
  C.FireScript(btn, "OnClick")
  check(BSV.State().busy == true, "10: the click still leaves the module busy")
  eq(disableCalls, 1, "10: the busy paint disables the search button exactly once")
  eq(#PENDING_TIMERS, 1, "10: exactly one deferred search is queued")
  flushTimers()
  eq(searchCalls, before + 1, "10: the deferred search runs exactly once")
  eq(BSV.State().busy, false, "10: busy clears after the run")
  check(btn:IsEnabled(), "10: the search button is enabled again")
  btn.Disable = rawDisable
end

-- ═══ 11. PR #405 F1: a throwing paint must not latch the painter ══════════
-- The re-entrancy guard is a flag, and the paint body makes unprotected
-- native calls. If one ever throws, the flag must still clear — a latched
-- painter makes every later repaint a no-op and the search button never
-- comes back (Ruth's review probe). Here the search button's IsEnabled
-- throws exactly once, in the middle of the busy paint: the click must
-- survive it, the deferred search must still run, and busy must clear.
do
  local btn = host.bestSetBtn
  local rawIsEnabled = btn.IsEnabled
  local calls = 0
  btn.IsEnabled = function(self, ...)
    calls = calls + 1
    if calls == 1 then error("probe: IsEnabled throws once") end
    return rawIsEnabled(self, ...)
  end

  nextSearchResult = { status = "proposal", swaps = { {
    equipSlot = 12, slotWord = "finger",
    bag = 0, slot = 1, link = R_CAND, name = "Ring 11", id = 9703,
    wornLink = R_WEAK, wornName = "Cracked Band", wornId = 9702,
  } }, gainText = "" }
  local before = searchCalls
  C.FireScript(btn, "OnClick")
  flushTimers()
  eq(searchCalls, before + 1, "11: the search still runs after a throwing paint")
  eq(BSV.State().busy, false, "11: busy clears after a throwing paint")
  check(btn:IsEnabled(), "11: the search button is repainted back to enabled")
  btn.IsEnabled = rawIsEnabled
end

-- ═══ 12. N-08: throwing _searchFn reports via pkg.ReportCaughtError ═══════
do
  local caught = {}
  local origReport = pkg.ReportCaughtError
  local origSearch = BSV._searchFn
  pkg.ReportCaughtError = function(site, err)
    caught[#caught + 1] = { site = site, err = tostring(err or "") }
  end
  BSV._searchFn = function()
    error("boom-best-set-search")
  end

  local ok = pcall(BSV.RunSearch)
  check(ok, "12: BSV.RunSearch does not crash when _searchFn throws")
  flushTimers()

  local st12 = BSV.State()
  eq(st12.busy, false, "12: busy resets to false when _searchFn throws")
  eq(st12.status, "blocked", "12: status is 'blocked' when _searchFn throws")
  eq(st12.summaryText, "Best-set search failed.",
    "12: user-facing blocked reason is 'Best-set search failed.'")
  check(host and host.bestSetPanel and host.bestSetPanel:IsShown(),
    "12: bestSetPanel is shown with the blocked state")
  check(host and host.bestSetPanel and host.bestSetPanel.message
      and host.bestSetPanel.message:GetText() == "Best-set search failed.",
    "12: panel message displays 'Best-set search failed.'")
  check(#caught == 1,
    "12: pkg.ReportCaughtError called once when _searchFn throws (got " .. tostring(#caught) .. ")")
  check(#caught >= 1 and type(caught[1].site) == "string" and caught[1].site ~= "",
    "12: ReportCaughtError received a non-empty site")
  check(#caught >= 1 and caught[1].err:find("boom-best-set-search", 1, true) ~= nil,
    "12: ReportCaughtError received the thrown error message")

  BSV._searchFn = origSearch
  pkg.ReportCaughtError = origReport
end

-- ═══ 13. Tank 2H weaponNote disclosure on proposal + clear on reset ═════════
do
  local NOTE = "Weapons weren't judged: you're wearing a two-hander and have no one-hander or shield in your bags"
  nextSearchResult = {
    status = "proposal",
    swaps = { {
      equipSlot = 12, slotWord = "finger",
      bag = 0, slot = 1, link = R_CAND, name = "Ring 13", id = 9703,
      wornLink = R_WEAK, wornName = "Cracked Band", wornId = 9702,
    } },
    gainText = "survival +2.0%",
    weaponNote = NOTE,
    enchantNote = ENCHANT_NOTE,
  }
  C.FireScript(host.bestSetPanel.rerunBtn, "OnClick")
  flushTimers()
  local st13 = BSV.State()
  eq(st13.weaponNote, NOTE, "13: BSV.State().weaponNote carries proposal weaponNote")
  local wnLabel = host and host.bestSetPanel and host.bestSetPanel.weaponNoteLabel
  check(type(wnLabel) == "table", "13: panel carries weaponNoteLabel")
  if wnLabel then
    check(wnLabel:IsShown(), "13: weaponNoteLabel is shown on proposal with weaponNote")
    eq(wnLabel:GetText(), NOTE, "13: weaponNoteLabel displays exact weaponNote")
  end

  -- Clear on clean proposal (weaponNote == nil)
  nextSearchResult = {
    status = "proposal",
    swaps = { {
      equipSlot = 12, slotWord = "finger",
      bag = 0, slot = 1, link = R_CAND, name = "Ring 13b", id = 9703,
      wornLink = R_WEAK, wornName = "Cracked Band", wornId = 9702,
    } },
    gainText = "survival +2.0%",
    weaponNote = nil,
    enchantNote = ENCHANT_NOTE,
  }
  C.FireScript(host.bestSetPanel.rerunBtn, "OnClick")
  flushTimers()
  eq(BSV.State().weaponNote, nil, "13: clean proposal clears BSV.State().weaponNote")
  if wnLabel then
    check(not wnLabel:IsShown(), "13: weaponNoteLabel hidden on clean proposal")
    eq(wnLabel:GetText(), "", "13: weaponNoteLabel cleared on clean proposal")
  end

  -- Re-show then clear on about_even with weaponNote == nil
  nextSearchResult = {
    status = "proposal",
    swaps = { {
      equipSlot = 12, slotWord = "finger",
      bag = 0, slot = 1, link = R_CAND, name = "Ring 13c", id = 9703,
      wornLink = R_WEAK, wornName = "Cracked Band", wornId = 9702,
    } },
    gainText = "survival +2.0%",
    weaponNote = NOTE,
    enchantNote = ENCHANT_NOTE,
  }
  C.FireScript(host.bestSetPanel.rerunBtn, "OnClick")
  flushTimers()
  eq(BSV.State().weaponNote, NOTE, "13: weaponNote re-armed before about_even")

  nextSearchResult = {
    status = "about_even",
    reason = "Margin is within perturbation tolerance.",
    weaponNote = nil,
  }
  C.FireScript(host.bestSetPanel.rerunBtn, "OnClick")
  flushTimers()
  eq(BSV.State().weaponNote, nil, "13: about_even without weaponNote clears BSV.State().weaponNote")
  if wnLabel then
    check(not wnLabel:IsShown(), "13: weaponNoteLabel hidden on about_even")
    eq(wnLabel:GetText(), "", "13: weaponNoteLabel cleared on about_even")
  end
end

-- 14 (B4-29 / A7): combat check delegates to pkg.InCombat and fails closed on throw / truthy.
do
  local savedInCombat = pkg.InCombat
  local savedICL = InCombatLockdown
  local delegated = 0
  pkg.InCombat = function()
    delegated = delegated + 1
    return true
  end
  COMBAT = false
  BSV.OnCombatChanged()
  check(delegated >= 1, "14: BSV delegates combat check to pkg.InCombat")
  eq(BSV.State().buttonEnabled, false, "14: pkg.InCombat() == true disables BestSetView")
  eq(BSV.State().combatReason, "Disabled in combat", "14: pkg.InCombat() == true sets combatReason")

  -- Fallback path when pkg.InCombat is absent: throwing InCombatLockdown fails closed.
  pkg.InCombat = nil
  InCombatLockdown = function() error("lockdown probe failed") end
  BSV.OnCombatChanged()
  eq(BSV.State().buttonEnabled, false, "14: throwing InCombatLockdown fails closed to buttonEnabled = false")
  eq(BSV.State().combatReason, "Disabled in combat", "14: throwing InCombatLockdown sets combatReason")

  -- Fallback path: truthy non-boolean value also fails closed.
  InCombatLockdown = function() return 1 end
  BSV.OnCombatChanged()
  eq(BSV.State().buttonEnabled, false, "14: truthy non-boolean InCombatLockdown fails closed to buttonEnabled = false")
  eq(BSV.State().combatReason, "Disabled in combat", "14: truthy non-boolean InCombatLockdown sets combatReason")

  InCombatLockdown = savedICL
  pkg.InCombat = savedInCombat
  COMBAT = false
  BSV.OnCombatChanged()
end

-- 15 (PR 1 / Rev 4): 1-line confidence footer renders, updates BSV.State().confidenceText, and clears on non-proposal.
do
  local confFooter = "Confidence: Medium \194\183 Physical model (2026-12-17) \226\128\148 hover for details"
  nextSearchResult = {
    status = "proposal",
    swaps = { {
      equipSlot = 5, slotWord = "chest",
      bag = 0, slot = 1, link = R_CAND, name = "Aldric's Vest", id = 9801,
      wornLink = R_WEAK, wornName = "Torn Tunic", wornId = 9802,
    } },
    gainText = "physical DPS +3.0%",
    enchantNote = ENCHANT_NOTE,
    evidence = { tier = "medium", tierLabel = "Medium", source = "Physical DPS model (declared sheet)", date = "2026-12-17", reasons = { "Level 55 scaling estimated" } },
    confidenceText = confFooter,
  }
  C.FireScript(host.bestSetPanel.rerunBtn, "OnClick")
  flushTimers()
  eq(BSV.State().confidenceText, confFooter, "15: confidenceText published on proposal")
  check(host.bestSetPanel.confidenceFrame ~= nil and host.bestSetPanel.confidenceFrame:IsShown(),
    "15: confidenceFrame shown on proposal")
  eq(host.bestSetPanel.confidenceLabel:GetText(), confFooter, "15: confidenceLabel displays 1-line footer")

  -- Non-proposal clears confidence footer
  nextSearchResult = { status = "about_even", reason = "Inside band." }
  C.FireScript(host.bestSetPanel.rerunBtn, "OnClick")
  flushTimers()
  eq(BSV.State().confidenceText, nil, "15: confidenceText cleared on about_even")
  check(not host.bestSetPanel.confidenceFrame:IsShown(), "15: confidenceFrame hidden on about_even")
end

-- 16: the summary block + confidence footer stay INSIDE the panel — the
-- row count flexes to the panel height instead of the stack painting
-- past the panel's bottom edge (in-game smoke-test find, 2027-01-01).
do
  local swaps = {}
  for i = 1, 9 do
    swaps[i] = {
      equipSlot = 12, slotWord = "finger",
      bag = 0, slot = 1, link = R_CAND, name = "Ring " .. i, id = 9703,
      wornLink = R_WEAK, wornName = "Cracked Band", wornId = 9702,
    }
  end
  nextSearchResult = {
    status = "proposal", swaps = swaps,
    gainText = "healing +35.3% (+17.0% to +44.2%)",
    ignoredText = "Ignored (not measured): Armor, Stamina, Strength, Agility, Fire Resistance, Nature Resistance, Shadow Resistance, Weapon DPS, Weapon Speed",
    enchantNote = ENCHANT_NOTE,
    evidence = { tier = "medium", tierLabel = "Medium", source = "Healer model (declared sheet)", date = "2026-12-16", reasons = {} },
    confidenceText = "Confidence: Medium \194\183 Healer model (2026-12-16) \226\128\148 hover for details",
  }
  C.FireScript(host.bestSetPanel.rerunBtn, "OnClick")
  flushTimers()
  local panel = host.bestSetPanel
  local pR = C.Rect(panel)
  local cR = C.Rect(panel.confidenceFrame)
  check(panel.confidenceFrame:IsShown(), "16: confidence footer shown on the long proposal")
  check(cR.bottom >= pR.bottom - 0.5,
    ("16: confidence footer sits inside the panel (footer bottom %.1f, panel bottom %.1f)"):format(cR.bottom, pR.bottom))
  local shownHere = #BSV.State().rows
  check(shownHere >= 1 and shownHere <= 6, "16: rendered rows within the R-10 cap")

  -- Shrink the window: the row count must flex down, never spill.
  local root16 = rootFrame()
  local root16W0, root16H0 = C.Rect(root16).width, C.Rect(root16).height
  if type(root16.SetSize) == "function" and root16 ~= host then
    root16:SetSize(root16W0 > 0 and root16W0 or 960, 470)
    C.FireScript(host.bestSetPanel.rerunBtn, "OnClick")
    flushTimers()
    local pR2 = C.Rect(panel)
    if pR2.height < pR.height - 20 then
      local shownSmall = #BSV.State().rows
      check(shownSmall < shownHere,
        ("16: rows flex down on a short panel (%d -> %d)"):format(shownHere, shownSmall))
      local cR2 = C.Rect(panel.confidenceFrame)
      check(cR2.bottom >= pR2.bottom - 0.5,
        ("16: footer still inside the short panel (footer bottom %.1f, panel bottom %.1f)"):format(cR2.bottom, pR2.bottom))
      eq(panel.moreLabel:GetText(), ("+%d more upgrades"):format(9 - shownSmall),
        "16: the tail restates the flexed row count")
    end
    root16:SetSize(root16W0 > 0 and root16W0 or 960, root16H0 > 0 and root16H0 or 640)
  end
end

-- 17: short-panel never-spill invariant under the full 10-swap Druid-shaped
-- summary block (gain line + 2-line Ignored + 2-line enchant note + Confidence
-- footer) with trimmed note padding.
do
  local panel = host.bestSetPanel
  local root17 = rootFrame()
  local w0, h0 = C.Rect(root17).width, C.Rect(root17).height
  if type(root17.SetSize) == "function" and root17 ~= host then
    root17:SetSize(w0 > 0 and w0 or 960, 470)
  end

  local swaps = {}
  for i = 1, 10 do
    swaps[i] = {
      equipSlot = 12, slotWord = "finger",
      bag = 0, slot = 1, link = R_CAND, name = "Ring " .. i, id = 9703,
      wornLink = R_WEAK, wornName = "Cracked Band", wornId = 9702,
    }
  end
  nextSearchResult = {
    status = "proposal", swaps = swaps,
    gainText = "healing +35.3% (+17.0% to +44.2%)",
    ignoredText = "Ignored (not measured): Armor, Stamina, Strength, Agility, Fire Resistance, Nature Resistance, Shadow Resistance, Weapon DPS, Weapon Speed",
    enchantNote = ENCHANT_NOTE,
    evidence = { tier = "medium", tierLabel = "Medium", source = "Healer model (declared sheet)", date = "2026-12-16", reasons = {} },
    confidenceText = "Confidence: Medium \194\183 Healer model (2026-12-16) \226\128\148 hover for details",
  }
  C.FireScript(panel.rerunBtn, "OnClick")
  flushTimers()

  local pR = C.Rect(panel)
  local cR = C.Rect(panel.confidenceFrame)
  local shown17 = #BSV.State().rows
  check(panel.confidenceFrame:IsShown(), "17: confidence footer shown on short Druid proposal")
  check(cR.bottom >= pR.bottom - 0.5,
    ("17: footer stays inside short panel (footer bottom %.1f, panel bottom %.1f)"):format(cR.bottom, pR.bottom))
  check(shown17 >= 1 and shown17 < 6,
    ("17: rendered rows flex below cap on short panel (got %d)"):format(shown17))
  eq(panel.moreLabel:GetText(), ("+%d more upgrades"):format(10 - shown17),
    "17: tail restates the hidden upgrades truthfully")

  if type(root17.SetSize) == "function" and root17 ~= host then
    root17:SetSize(w0 > 0 and w0 or 960, h0 > 0 and h0 or 640)
  end
end

-- 17b: the same Druid-shaped block at the fit boundary (root 449, panel 279).
-- Pins the seams the row-trim PR changed: at this height the base renders
-- exactly 2 rows with the footer slack equal to the fit pad (6). Restoring
-- the +4 note padding (M1) or the budget-side gap (M3) drops a row; a
-- draw-side gap drift (M2) or a zeroed fit pad (M4) eats the slack below 6.
do
  local panel = host.bestSetPanel
  local root17b = rootFrame()
  local w0, h0 = C.Rect(root17b).width, C.Rect(root17b).height
  if type(root17b.SetSize) == "function" and root17b ~= host then
    root17b:SetSize(w0 > 0 and w0 or 960, 449)
  end

  local swaps = {}
  for i = 1, 10 do
    swaps[i] = {
      equipSlot = 12, slotWord = "finger",
      bag = 0, slot = 1, link = R_CAND, name = "Ring " .. i, id = 9703,
      wornLink = R_WEAK, wornName = "Cracked Band", wornId = 9702,
    }
  end
  nextSearchResult = {
    status = "proposal", swaps = swaps,
    gainText = "healing +35.3% (+17.0% to +44.2%)",
    ignoredText = "Ignored (not measured): Armor, Stamina, Strength, Agility, Fire Resistance, Nature Resistance, Shadow Resistance, Weapon DPS, Weapon Speed",
    enchantNote = ENCHANT_NOTE,
    evidence = { tier = "medium", tierLabel = "Medium", source = "Healer model (declared sheet)", date = "2026-12-16", reasons = {} },
    confidenceText = "Confidence: Medium \194\183 Healer model (2026-12-16) \226\128\148 hover for details",
  }
  C.FireScript(panel.rerunBtn, "OnClick")
  flushTimers()

  local pR = C.Rect(panel)
  local cR = C.Rect(panel.confidenceFrame)
  local shown17b = #BSV.State().rows
  local slack17b = cR.bottom - pR.bottom
  eq(shown17b, 2, "17b: boundary panel renders exactly 2 rows")
  check(slack17b >= 6 - 0.5,
    ("17b: footer slack honours the fit pad (slack %.1f, want >= 5.5)"):format(slack17b))
  check(slack17b < 6 + 62,
    ("17b: footer slack below one row plus pad (slack %.1f, want < 68)"):format(slack17b))

  if type(root17b.SetSize) == "function" and root17b ~= host then
    root17b:SetSize(w0 > 0 and w0 or 960, h0 > 0 and h0 or 640)
  end
end

-- 17c: the same block at root 507 (panel 337), where the fit pad is the only
-- thing holding the third row out: zeroing the pad (M4) leaves the footer's
-- placed position untouched at 17b's height, so only a height where the pad
-- binds the row count can pin it. Base: 2 rows, slack 64.
do
  local panel = host.bestSetPanel
  local root17c = rootFrame()
  local w0, h0 = C.Rect(root17c).width, C.Rect(root17c).height
  if type(root17c.SetSize) == "function" and root17c ~= host then
    root17c:SetSize(w0 > 0 and w0 or 960, 507)
  end

  local swaps = {}
  for i = 1, 10 do
    swaps[i] = {
      equipSlot = 12, slotWord = "finger",
      bag = 0, slot = 1, link = R_CAND, name = "Ring " .. i, id = 9703,
      wornLink = R_WEAK, wornName = "Cracked Band", wornId = 9702,
    }
  end
  nextSearchResult = {
    status = "proposal", swaps = swaps,
    gainText = "healing +35.3% (+17.0% to +44.2%)",
    ignoredText = "Ignored (not measured): Armor, Stamina, Strength, Agility, Fire Resistance, Nature Resistance, Shadow Resistance, Weapon DPS, Weapon Speed",
    enchantNote = ENCHANT_NOTE,
    evidence = { tier = "medium", tierLabel = "Medium", source = "Healer model (declared sheet)", date = "2026-12-16", reasons = {} },
    confidenceText = "Confidence: Medium \194\183 Healer model (2026-12-16) \226\128\148 hover for details",
  }
  C.FireScript(panel.rerunBtn, "OnClick")
  flushTimers()

  local pR = C.Rect(panel)
  local cR = C.Rect(panel.confidenceFrame)
  local shown17c = #BSV.State().rows
  local slack17c = cR.bottom - pR.bottom
  eq(shown17c, 2, "17c: fit pad holds the third row out at panel 337")
  check(slack17c >= 6 - 0.5 and slack17c < 6 + 62,
    ("17c: footer slack in bounds (slack %.1f)"):format(slack17c))

  if type(root17c.SetSize) == "function" and root17c ~= host then
    root17c:SetSize(w0 > 0 and w0 or 960, h0 > 0 and h0 or 640)
  end
end

print(("best_set_view_spec: %d checks, %d failures"):format(checks, failed))
if failed > 0 then os.exit(1) end
