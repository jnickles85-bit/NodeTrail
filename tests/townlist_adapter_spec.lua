-- tests/townlist_adapter_spec.lua — Card 2's adapter seams
-- (pkg.TownList.Adapter, MightiePack/Modules/TownList/TownList_Adapter.lua).
--
-- The adapter is the one TownList file that reads WoW client globals. Pins:
--   A1  every read resolves its global AT CALL TIME (a provider installed
--       after load is honoured) and a missing/throwing read answers the safe
--       default (no rest -> no pop; no taxi -> false; a combat read that
--       throws is combat; zone "" not nil);
--   A2  the bag scan reads C_Container first (probe 3), folds the info table
--       (itemID / stackCount / hyperlink), scans bags 0..NUM_BAG_SLOTS;
--   A3  the legacy provider still works (GetContainerNumSlots +
--       GetContainerItemInfo's multi-return, item id from the link);
--   A4  ItemInfo: C_Item.GetItemInfo first, legacy GetItemInfo second, nil on
--       throw/unknown; NameMatches folds bag names to item ids;
--   A5  ItemIcon: C_Item.GetItemIconByID -> GetItemIcon -> GetItemInfoInstant;
--   A6  the InsertLink hook installs only on demand, routes to the callback,
--       falls through when the callback refuses, restores EXACTLY what was
--       there on unhook (global and ChatFrameUtil.InsertLink), and a second
--       Hook only retargets (never double-wraps);
--   A7  RegisterSlash writes SLASH_TOWNLIST1 = "/shop" and SlashCmdList.TOWNLIST;
--   A8  CreateEventFrame registers every event and routes OnEvent(event, ...);
--       After uses C_Timer.After when present;
--   A9  CursorItem reads GetCursorInfo / GetCursorItem and builds a parseable
--       link when the client answers an id only;
--   A10 Probe names the providers the client carries;
--   A11 SOURCE: the client data APIs live in the adapter ONLY — no other
--       TownList file (engine, core, window) reads bags, items, rested, zone,
--       taxi, combat, InsertLink, SlashCmdList or C_Timer.
--
-- Run from the repo root:  lua5.1 tests/townlist_adapter_spec.lua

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

local H = dofile(root .. "/tests/support/townlist.lua")
local pkg, T = H.LoadModule(root)
local A = T.Adapter
local Engine = T.Engine

local GLOBAL_NAMES = {
  "IsResting", "GetZoneText", "GetRealZoneText", "UnitOnTaxi", "InCombatLockdown",
  "UnitAffectingCombat", "UnitName", "GetUnitName", "GetRealmName", "time",
  "NUM_BAG_SLOTS", "C_Container", "GetContainerNumSlots", "GetContainerItemInfo",
  "GetContainerItemLink", "GetContainerItemID", "C_Item", "GetItemInfo",
  "GetItemIcon", "GetItemInfoInstant", "GetCursorInfo", "GetCursorItem",
  "ClearCursor", "ChatEdit_InsertLink", "ChatFrameUtil", "CreateFrame",
  "C_Timer", "SlashCmdList", "SLASH_TOWNLIST1",
}
local function clearGlobals()
  for _, name in ipairs(GLOBAL_NAMES) do rawset(_G, name, nil) end
end
clearGlobals()

-- ── A1: call-time resolution and the safe defaults ──────────────────────────
check(A.Resting() == false, "A1: no IsResting answers not-resting")
IsResting = function() return true end
check(A.Resting() == true, "A1: IsResting() true reads true (call-time lookup)")
IsResting = function() error("boom") end
check(A.Resting() == false, "A1: a throwing IsResting answers not-resting (no pop)")
IsResting = nil

check(A.Zone() == "", "A1: no zone read answers the empty string, never nil")
GetZoneText = function() return "Goldshire" end
check(A.Zone() == "Goldshire", "A1: GetZoneText is the major zone the latch keys on")
GetZoneText = function() return "" end
GetRealZoneText = function() return "Elwynn Forest" end
check(A.Zone() == "Elwynn Forest", "A1: an empty major zone falls back to the real zone")
GetZoneText = nil; GetRealZoneText = nil

check(A.OnTaxi() == false, "A1: no UnitOnTaxi answers not-on-taxi")
local taxiUnit = nil
UnitOnTaxi = function(unit) taxiUnit = unit return true end
check(A.OnTaxi() == true and taxiUnit == "player", "A1: UnitOnTaxi is asked for the player")
UnitOnTaxi = nil

check(A.InCombat() == false, "A1: no combat read answers out of combat")
InCombatLockdown = function() return true end
check(A.InCombat() == true, "A1: InCombatLockdown true is combat (fallback path)")
InCombatLockdown = function() error("boom") end
check(A.InCombat() == true, "A1: a combat read that throws is combat (fail-closed)")
InCombatLockdown = nil
UnitAffectingCombat = function() error("boom") end
check(A.InCombat() == true, "A1: UnitAffectingCombat throwing is combat too")
UnitAffectingCombat = nil
pkg.InCombat = function() return false end
check(A.InCombat() == false, "A1: pkg.InCombat is preferred when Core.lua is loaded")
pkg.InCombat = nil

UnitName = function(unit) return unit == "player" and "Testchar" or nil end
GetRealmName = function() return "Testrealm" end
check(A.CharKey() == "Testchar-Testrealm", "A1: CharKey folds UnitName + GetRealmName")
UnitName = nil
GetUnitName = function() return "Fallback" end
check(A.CharKey() == "Fallback-Testrealm", "A1: GetUnitName is the name fallback")
GetUnitName = nil; GetRealmName = nil
check(A.CharKey() == "?-?", "A1: a missing name/realm still yields a key")

time = function() return 4242 end
check(A.Now() == 4242, "A1: Now() reads time()")
time = nil

-- ── A2: the C_Container bag scan ────────────────────────────────────────────
NUM_BAG_SLOTS = 4
local scannedBags = {}
C_Container = {
  GetContainerNumSlots = function(bag)
    scannedBags[#scannedBags + 1] = bag
    if bag == 0 then return 4 end
    if bag == 2 then return 1 end
    return 0
  end,
  GetContainerItemInfo = function(bag, slot)
    if bag == 0 and slot == 1 then return { itemID = 2589, stackCount = 5, iconFileID = 1 } end
    if bag == 0 and slot == 2 then return { itemID = 2592, stackCount = 2 } end
    if bag == 0 and slot == 3 then
      -- an info table with no itemID field: the id comes off the hyperlink
      return { stackCount = 1, hyperlink = "|cffffffff|Hitem:2447:0:0:0|h[Peacebloom]|h|r" }
    end
    if bag == 2 and slot == 1 then return { itemID = 2589, stackCount = 3 } end
    return nil
  end,
}
local stacks = A.ScanBags()
check(#scannedBags == 5, "A2: bags 0..NUM_BAG_SLOTS are walked (" .. #scannedBags .. " asked)")
local counts = A.Counts()
check(counts[2589] == 8, "A2: the two Linen Cloth stacks sum to 8 (got " .. tostring(counts[2589]) .. ")")
check(counts[2592] == 2, "A2: a second item's stack count is read")
check(counts[2447] == 1, "A2: a missing itemID is parsed from the hyperlink")
check(Engine.BuildCounts(stacks)[2589] == 8, "A2: ScanBags output feeds Engine.BuildCounts")
C_Container = nil
check(#A.ScanBags() == 0, "A2: no container API answers an empty scan, never raises")

-- ── A3: the legacy provider ─────────────────────────────────────────────────
NUM_BAG_SLOTS = 2
GetContainerNumSlots = function(bag) return bag == 0 and 2 or 0 end
GetContainerItemInfo = function(bag, slot)
  if bag == 0 and slot == 1 then
    return "Interface\\Icons\\x", 7, false, 1, false, false,
      "|cffffffff|Hitem:2589:0:0:0|h[Linen Cloth]|h|r"
  end
  return nil
end
local legacyCounts = A.Counts()
check(legacyCounts[2589] == 7, "A3: the legacy multi-return supplies count + link item id (got "
  .. tostring(legacyCounts[2589]) .. ")")
GetContainerNumSlots = nil; GetContainerItemInfo = nil

-- ── A4: ItemInfo provider chain + NameMatches ───────────────────────────────
C_Item = { GetItemInfo = function(id)
  if id == 2589 then return "Linen Cloth", "|cffffffff|Hitem:2589:0:0:0|h[Linen Cloth]|h|r" end
  return nil
end }
local name, link = A.ItemInfo(2589)
check(name == "Linen Cloth" and type(link) == "string", "A4: C_Item.GetItemInfo answers name + link")
check(A.ItemInfo(99999) == nil, "A4: an unknown item is nil")
C_Item = { GetItemInfo = function() error("boom") end }
check(A.ItemInfo(2589) == nil, "A4: a throwing provider is nil, never a raise")
C_Item = nil
GetItemInfo = function(id)
  if id == 2589 then return "Linen Cloth" end
  return nil
end
local legacyName = A.ItemInfo(2589)
check(legacyName == "Linen Cloth", "A4: the legacy GetItemInfo global is the fallback")
GetItemInfo = nil
check(A.ItemInfo(2589) == nil, "A4: no provider is nil")
local matches = A.NameMatches({ [2589] = 3 })
check(matches["linen cloth"] == nil, "A4: with no provider NameMatches is empty")
C_Item = { GetItemInfo = function(id) return id == 2589 and "Linen Cloth" or nil end }
matches = A.NameMatches({ [2589] = 3, [777] = 1 })
check(matches["linen cloth"] == 2589, "A4: NameMatches folds the item name to its id")
check(matches["item 777"] == nil and matches["777"] == nil, "A4: an unnamed item adds no match")
C_Item = nil

-- ── A5: ItemIcon provider chain ─────────────────────────────────────────────
C_Item = { GetItemIconByID = function(id) return "icon-modern-" .. tostring(id) end }
check(A.ItemIcon(2589) == "icon-modern-2589", "A5: C_Item.GetItemIconByID first")
C_Item = nil
GetItemIcon = function(id) return "icon-legacy-" .. tostring(id) end
check(A.ItemIcon(2589) == "icon-legacy-2589", "A5: GetItemIcon second")
GetItemIcon = nil
GetItemInfoInstant = function(id) return id, "Trade Goods", "Cloth", "", "icon-instant" end
check(A.ItemIcon(2589) == "icon-instant", "A5: GetItemInfoInstant's 5th return third")
GetItemInfoInstant = nil
check(A.ItemIcon(2589) == nil, "A5: no icon provider is nil")
check(A.ItemIcon(nil) == nil, "A5: nil item id is nil")

-- ── A6: the InsertLink post-hook (M-06, Dec 29 2026) ────────────────────────
-- The adapter installs its hooks through hooksecurefunc only: the client's
-- provider ALWAYS runs first (post-hook), the callback is armed while the
-- quick-add box holds focus (HookInsertLink on focus, UnhookInsertLink on
-- blur), and nothing is overwritten or restored.
hooksecurefunc = function(a, b, c)
  local holder, key, fn
  if type(a) == "table" then
    holder, key, fn = a, b, c
  else
    holder, key, fn = _G, a, b
  end
  local orig = holder[key]
  if type(orig) ~= "function" or type(fn) ~= "function" then
    error("hooksecurefunc: '" .. tostring(key) .. "' is not a function", 2)
  end
  holder[key] = function(...)
    local r1, r2, r3, r4 = orig(...)
    fn(...)
    return r1, r2, r3, r4
  end
end
local insertCalls = {}
local originalInsert = function(lnk) insertCalls[#insertCalls + 1] = "orig:" .. tostring(lnk) return false end
ChatEdit_InsertLink = originalInsert
local routed = {}
check(A.InsertHookActive() == false, "A6: no hook armed until HookInsertLink runs")
check(A.HookInsertLink(function(lnk) routed[#routed + 1] = lnk return true end) == true,
  "A6: HookInsertLink installs against the global provider (hooksecurefunc post-hook)")
check(A.InsertHookActive() == true, "A6: the hook reads armed")
local ret = ChatEdit_InsertLink("|Hitem:2589|h[Linen Cloth]|h")
check(#routed == 1 and routed[1] == "|Hitem:2589|h[Linen Cloth]|h",
  "A6: the armed callback receives the link")
check(#insertCalls == 1 and insertCalls[1] == "orig:|Hitem:2589|h[Linen Cloth]|h",
  "A6: the client's original runs first (post-hook — never swallowed)")
check(ret == false, "A6: the provider's own return value comes straight back")
-- A callback that declines still leaves the client's provider running.
A.HookInsertLink(function() return false end)
ret = ChatEdit_InsertLink("refused-link")
check(ret == false and #insertCalls == 2 and insertCalls[2] == "orig:refused-link",
  "A6: the provider runs whether or not the callback declines")
-- A second Hook retargets, never double-hooks.
A.HookInsertLink(function(lnk) routed[#routed + 1] = "second:" .. tostring(lnk) return true end)
local before = #routed
local origBefore = #insertCalls
ChatEdit_InsertLink("once")
check(#routed == before + 1 and routed[#routed] == "second:once",
  "A6: a second Hook retargets the one callback")
check(#insertCalls == origBefore + 1, "A6: the provider still ran exactly once (no double-hook)")
-- Blur: UnhookInsertLink stands the callback down; the provider is untouched
-- (a hooksecurefunc wrapper is permanent — there is nothing to restore).
local wrapper = ChatEdit_InsertLink
check(A.UnhookInsertLink() == true, "A6: UnhookInsertLink stands the hook down")
check(ChatEdit_InsertLink == wrapper, "A6: the provider wrapper is not overwritten or replaced on unhook")
check(A.InsertHookActive() == false, "A6: the hook reads inactive after unhook")
local routedBefore = #routed
local insertBefore = #insertCalls
ChatEdit_InsertLink("blurred")
check(#insertCalls == insertBefore + 1 and #routed == routedBefore,
  "A6: after blur the client's provider still runs and nothing is routed to the unfocused box")
check(A.UnhookInsertLink() == false, "A6: unhooking twice is a no-op")

-- A client with no global but ChatFrameUtil.InsertLink: hook that provider.
ChatEdit_InsertLink = nil
local cfuCalls = {}
local origCfu = function(lnk) cfuCalls[#cfuCalls + 1] = lnk return false end
ChatFrameUtil = { InsertLink = origCfu }
local routedCfu = {}
check(A.HookInsertLink(function(lnk) routedCfu[#routedCfu + 1] = lnk return true end) == true,
  "A6: the ChatFrameUtil.InsertLink provider is hooked too")
check(ChatEdit_InsertLink == nil, "A6: a nil global provider is NOT written to (no assignment)")
ChatFrameUtil.InsertLink("cfu-link")
check(#cfuCalls == 1 and cfuCalls[1] == "cfu-link",
  "A6: the client's ChatFrameUtil.InsertLink still runs")
check(#routedCfu == 1 and routedCfu[1] == "cfu-link", "A6: ChatFrameUtil.InsertLink routes to the callback")
A.UnhookInsertLink()
routedCfu = {}
ChatFrameUtil.InsertLink("cfu-after-blur")
check(#cfuCalls == 2 and #routedCfu == 0, "A6: after unhook nothing is routed through ChatFrameUtil")
ChatFrameUtil = nil
hooksecurefunc = nil

-- ── A7: the slash registration ──────────────────────────────────────────────
local handled = {}
SlashCmdList = {}
check(A.RegisterSlash(function(msg) handled[#handled + 1] = msg end) == true,
  "A7: RegisterSlash installs the alias")
check(SLASH_TOWNLIST1 == "/shop", "A7: SLASH_TOWNLIST1 is /shop")
check(type(SlashCmdList.TOWNLIST) == "function", "A7: SlashCmdList.TOWNLIST is registered")
SlashCmdList.TOWNLIST("auto on")
check(handled[1] == "auto on", "A7: the handler receives the message verbatim")
check(A.RegisterSlash(nil) == false, "A7: a nil handler is refused")
SlashCmdList = nil; SLASH_TOWNLIST1 = nil

-- ── A8: the event frame + the debounce timer ────────────────────────────────
local registered, scripted = {}, {}
local fakeFrame = {
  RegisterEvent = function(self, ev) registered[#registered + 1] = ev end,
  SetScript = function(self, name, fn) scripted[name] = fn end,
}
CreateFrame = function(kind) return fakeFrame end
local seenEvents = {}
local frame = A.CreateEventFrame({ "PLAYER_UPDATE_RESTING", "BAG_UPDATE_DELAYED" },
  function(event, a, b) seenEvents[#seenEvents + 1] = { event, a, b } end)
check(frame == fakeFrame, "A8: CreateEventFrame returns the frame")
check(#registered == 2 and registered[1] == "PLAYER_UPDATE_RESTING"
  and registered[2] == "BAG_UPDATE_DELAYED", "A8: every event is registered")
check(type(scripted.OnEvent) == "function", "A8: OnEvent is scripted")
scripted.OnEvent(fakeFrame, "PLAYER_UPDATE_RESTING", "a", "b")
check(seenEvents[1][1] == "PLAYER_UPDATE_RESTING" and seenEvents[1][2] == "a"
  and seenEvents[1][3] == "b", "A8: OnEvent routes (event, ...) to the callback")
CreateFrame = nil
check(A.CreateEventFrame({ "X" }, function() end) == nil, "A8: no CreateFrame answers nil")

local afterDelay, afterFn = nil, nil
C_Timer = { After = function(seconds, fn) afterDelay = seconds afterFn = fn end }
check(A.After(1, function() end) == true, "A8: After schedules through C_Timer.After")
check(afterDelay == 1 and type(afterFn) == "function", "A8: the delay and callback are passed through")
C_Timer = nil
check(A.After(1, function() end) == false, "A8: no C_Timer answers false (caller falls back)")

-- ── A9: the cursor reads ────────────────────────────────────────────────────
C_Item = { GetItemInfo = function(id) return id == 2589 and "Linen Cloth" or nil end }
GetCursorInfo = function() return "item", 2589 end
local curID, curLink, curName = A.CursorItem()
check(curID == 2589 and curName == "Linen Cloth", "A9: GetCursorInfo supplies the item id")
check(type(curLink) == "string" and curLink:find("|Hitem:2589", 1, true) ~= nil
  and curLink:find("[Linen Cloth]", 1, true) ~= nil,
  "A9: a missing link is built in the parser's link shape")
local parsed = T.Parse.Parse(curLink)
check(parsed and parsed.kind == "oneoff" and parsed.itemID == 2589 and parsed.name == "Linen Cloth",
  "A9: the built link parses back to the item")
GetCursorInfo = function() return "money" end
check(A.CursorItem() == nil, "A9: a cursor that holds no item answers nil")
local cleared = 0
ClearCursor = function() cleared = cleared + 1 end
A.ClearCursor()
check(cleared == 1, "A9: ClearCursor is called through")
GetCursorInfo = nil; ClearCursor = nil; C_Item = nil

-- ── A10: the probe names the live providers ─────────────────────────────────
C_Container = { GetContainerItemInfo = function() end, GetContainerNumSlots = function() return 0 end }
C_Item = { GetItemInfo = function() end }
ChatEdit_InsertLink = function() end
C_Timer = { After = function() end }
local probe = A.Probe()
check(probe.containers == "C_Container", "A10: the probe names the container provider")
check(probe.items == "C_Item.GetItemInfo", "A10: the probe names the item-info provider")
check(probe.insertLink == "ChatEdit_InsertLink", "A10: the probe names the insert-link provider")
check(probe.timer == true, "A10: the probe reports the timer")
clearGlobals()

-- ── A11: the source pin — client data APIs live in the adapter only ─────────
local function readFile(path)
  local f = io.open(path, "r")
  if not f then return nil end
  local text = f:read("*a")
  f:close()
  return text
end
local ADAPTER_ONLY = {
  "IsResting", "GetZoneText", "GetRealZoneText", "UnitOnTaxi", "InCombatLockdown",
  "UnitAffectingCombat", "C_Container", "GetContainerNumSlots", "GetContainerItemInfo",
  "GetContainerItemLink", "GetContainerItemID", "C_Item", "GetCursorInfo",
  "GetCursorItem", "ChatEdit_InsertLink", "ChatFrameUtil",
  "SlashCmdList", "C_Timer", "NUM_BAG_SLOTS", "IsAddOnLoaded",
}
local others = {
  "TownList_Parse.lua", "TownList_Engine.lua", "TownList_Core.lua", "TownList_Window.lua",
}
for _, file in ipairs(others) do
  local text = readFile(root .. "/MightiePack/Modules/TownList/" .. file) or ""
  check(text ~= "", "A11: " .. file .. " is readable")
  for _, api in ipairs(ADAPTER_ONLY) do
    local offender = nil
    for line in (text .. "\n"):gmatch("(.-)\n") do
      local trimmed = line:gsub("^%s+", "")
      if trimmed:sub(1, 2) ~= "--" and line:find(api, 1, true) then
        offender = line
        break
      end
    end
    check(offender == nil, "A11: " .. file .. " does not reach for " .. api
      .. " directly (found: " .. tostring(offender) .. ")")
  end
end
local adapterSrc = readFile(root .. "/MightiePack/Modules/TownList/TownList_Adapter.lua") or ""
for _, api in ipairs({ "C_Container", "IsResting", "UnitOnTaxi", "ChatEdit_InsertLink", "SlashCmdList" }) do
  check(adapterSrc:find(api, 1, true) ~= nil, "A11: the adapter itself handles " .. api)
end

-- ── B4-38 & B4-42: os.time fallback 0, secrets, no legacy fallthrough, combined bags ──
do
  local savedOs = rawget(_G, "os")
  rawset(_G, "time", nil)
  rawset(_G, "os", nil)
  check(A.Now() == 0, "B4-38: Adapter.Now returns 0 when time and os are absent")
  rawset(_G, "os", savedOs)

  local SECRET_VAL = setmetatable({}, { __tostring = function() return "secret" end })
  rawset(_G, "issecretvalue", function(v) return v == SECRET_VAL end)
  IsResting = function() return SECRET_VAL end
  check(A.Resting() == false, "B4-42: secret IsResting returns false")
  GetZoneText = function() return SECRET_VAL end
  GetRealZoneText = function() return SECRET_VAL end
  check(A.Zone() == "", "B4-42: secret zone returns empty string")
  UnitOnTaxi = function() return SECRET_VAL end
  check(A.OnTaxi() == false, "B4-42: secret UnitOnTaxi returns false")
  C_Item = { GetItemInfo = function() return SECRET_VAL, SECRET_VAL end }
  check(A.ItemInfo(2589) == nil, "B4-42: secret ItemInfo returns nil")
  rawset(_G, "issecretvalue", nil)

  -- Modern C_Container returning nil must NOT fall through to legacy globals
  local legacyCalls = 0
  NUM_BAG_SLOTS = 0
  C_Container = {
    GetContainerNumSlots = function() return 1 end,
    GetContainerItemInfo = function() return nil end,
  }
  GetContainerItemInfo = function() legacyCalls = legacyCalls + 1 return "tex", 5, false, 1, false, false, "|Hitem:2589|h[Linen Cloth]|h" end
  GetContainerItemID = function() legacyCalls = legacyCalls + 1 return 2589 end
  GetContainerItemLink = function() legacyCalls = legacyCalls + 1 return "|Hitem:2589|h[Linen Cloth]|h" end
  local emptyScan = A.ScanBags()
  check(#emptyScan == 0 and legacyCalls == 0,
    "B4-42: empty modern bag slot returns nil without falling through to legacy globals")

  -- Combined bags shift-click support
  local gotCombined = nil
  hooksecurefunc = function(a, b, c)
    local holder, key, fn
    if type(a) == "table" then holder, key, fn = a, b, c else holder, key, fn = _G, a, b end
    local orig = holder[key]
    holder[key] = function(...) orig(...) fn(...) end
  end
  C_Container.GetContainerItemInfo = function(bag, slot)
    if bag == 2 and slot == 3 then
      return { itemID = 2589, stackCount = 1, hyperlink = "|cffffffff|Hitem:2589:0:0:0|h[Linen Cloth]|h|r" }
    end
    return nil
  end
  IsShiftKeyDown = function() return true end
  IsControlKeyDown = function() return false end
  IsAltKeyDown = function() return false end
  NUM_BAG_SLOTS = 4
  ContainerFrameItemButton_OnModifiedClick = function() end
  A.HookBagShift(function(lnk, bag, slot) gotCombined = { lnk, bag, slot } end)
  local combinedParent = { GetName = function() return "ContainerFrameCombinedBags" end }
  local combinedBtn = {
    GetParent = function() return combinedParent end,
    GetBagID = function() return 2 end,
    GetID = function() return 3 end,
  }
  ContainerFrameItemButton_OnModifiedClick(combinedBtn, "LeftButton")
  check(gotCombined and gotCombined[2] == 2 and gotCombined[3] == 3,
    "B4-42: bagButtonSlot supports ContainerFrameCombinedBags via button:GetBagID()")
  gotCombined = nil
  local combinedBtnNoBagID = {
    GetParent = function()
      return {
        GetName = function() return "ContainerFrameCombinedBags" end,
        GetID = function() return 1 end,
      }
    end,
    GetID = function() return 3 end,
  }
  ContainerFrameItemButton_OnModifiedClick(combinedBtnNoBagID, "LeftButton")
  check(gotCombined == nil,
    "H-14: ContainerFrameCombinedBags without button:GetBagID() does not fall back to parent:GetID()")
  A.UnhookBagShift()
  clearGlobals()
  hooksecurefunc = nil
end

if failed == 0 then
  print("townlist_adapter_spec: ok (" .. checks .. " checks)")
else
  print(("townlist_adapter_spec: %d failure(s) out of %d checks"):format(failed, checks))
  os.exit(1)
end
