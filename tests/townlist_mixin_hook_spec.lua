-- townlist_mixin_hook_spec.lua — M-06 (Dec 29 2026): the bag shift-click hook
-- on a 1.60.1-shaped client, via hooksecurefunc post-hooks only.
--
-- In-client finding (Dec 29 2026): ContainerFrameItemButton_OnModifiedClick
-- is nil on 1.60.1 — the leaf lives on the ContainerFrameItemButtonMixin
-- TABLE (`mixin:OnModifiedClick`). The old HookBagShift required the GLOBAL
-- function, returned false when it was absent, and so never installed: bag
-- shift-click to TownList never worked on 1.60.1. The old code also
-- overwrote-and-restored Blizzard globals (ContainerFrameItemButton_OnModifiedClick,
-- ChatEdit_InsertLink, ChatFrameUtil.InsertLink).
--
-- Pins (client shaped like 1.60.1: mixin table present, global nil;
-- ChatFrameUtil.InsertLink present, ChatEdit_InsertLink nil):
--   H1  HookBagShift installs through hooksecurefunc on the mixin's
--       OnModifiedClick; the global stays nil (never written); the client's
--       handler still runs (post-hook) and the Shift-click path delivers the
--       slot's link; non-shift, bank bags, combat and chat focus deliver
--       nothing; Unhook stands the callback down (the client's handler runs,
--       nothing is delivered);
--   H2  HookInsertLink installs through hooksecurefunc on the provider(s); the
--       link is delivered only while the callback is armed (the box has
--       focus); UnhookInsertLink stands it down; the client's provider still
--       runs; a second Hook retargets;
--   H3  neither target present -> HookBagShift returns false, no error; no
--       InsertLink provider -> HookInsertLink returns false;
--   H4  source scan: TownList_Adapter.lua assigns no Blizzard global and no
--       provider field; it uses hooksecurefunc.
--
-- Fails on e0aa7ea: HookBagShift returns false on the 1.60.1 shape, and the
-- adapter overwrites the globals.
--
-- Run from the repo root:  lua5.1 tests/townlist_mixin_hook_spec.lua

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
C.InstallPostHooks()

-- Spy on hooksecurefunc: still the honest post-hook model, and every call is
-- recorded so the pins can see WHICH seam installed the hooks.
local hsfCalls = {}
local realHsf = hooksecurefunc
hooksecurefunc = function(a, b, c)
  if type(a) == "table" then
    hsfCalls[#hsfCalls + 1] = { kind = "table", holder = a, key = b }
  else
    hsfCalls[#hsfCalls + 1] = { kind = "global", holder = nil, key = a }
  end
  return realHsf(a, b, c)
end

-- ── The 1.60.1 client slice the adapter reads ───────────────────────────────
local bags = { [1] = { itemID = 2589, count = 5 }, [2] = { itemID = 2447, count = 3 } }
local ITEMS = {
  [2589] = { name = "Linen Cloth" },
  [2447] = { name = "Peacebloom" },
}
local function linkFor(id)
  local item = ITEMS[id]
  if not item then return nil end
  return ("|cffffffff|Hitem:%d:0:0:0|h[%s]|h|r"):format(id, item.name)
end
NUM_BAG_SLOTS = 4
local inCombat = false
InCombatLockdown = function() return inCombat end
UnitAffectingCombat = function() return inCombat end
C_Container = {
  GetContainerItemInfo = function(bag, slot)
    if bag == 0 and bags[slot] then
      return { itemID = bags[slot].itemID, stackCount = bags[slot].count,
        hyperlink = linkFor(bags[slot].itemID) }
    end
    if bag == 5 and slot == 1 then
      return { itemID = 2589, stackCount = 1, hyperlink = linkFor(2589) }
    end
    return nil
  end,
  GetContainerNumSlots = function(bag) return bag == 0 and 2 or 0 end,
}
C_Item = { GetItemInfo = function(id)
  local item = ITEMS[id]
  return item and item.name or nil, item and linkFor(id) or nil
end }

local shiftDown, ctrlDown, altDown = false, false, false
IsShiftKeyDown = function() return shiftDown end
IsControlKeyDown = function() return ctrlDown end
IsAltKeyDown = function() return altDown end

-- The chat focus read: ChatEdit_GetActiveWindow() answers nil when none.
local chatActiveWindow = nil
ChatEdit_GetActiveWindow = function() return chatActiveWindow end

-- A chat edit box (the fallback read never runs when the accessor answers).
ChatFrameEditBox = C.NewFrame("EditBox", "ChatFrameEditBox", UIParent)

-- ── The 1.60.1 shape: the leaf is the MIXIN TABLE, the global is nil ────────
local mixinCalls = 0
local mixinSentinel = {}
local origMixin = function(self, button, whichButton)
  mixinCalls = mixinCalls + 1
  return mixinSentinel
end
ContainerFrameItemButtonMixin = { OnModifiedClick = origMixin }
_G.ContainerFrameItemButton_OnModifiedClick = nil

-- The bag frame buttons.
local function bagButton(frameIndex, bagID, slot)
  local parent = C.NewFrame("Frame", "ContainerFrame" .. frameIndex, UIParent)
  parent.GetID = function() return bagID end
  local btn = C.NewFrame("Button", "ContainerFrame" .. frameIndex .. "Item" .. slot, parent)
  btn.GetID = function() return slot end
  return parent, btn
end
local backpack, backpackItem1 = bagButton(1, 0, 1)
local _, bankBagItem1 = bagButton(6, 5, 1)

-- ── The insert providers: ChatFrameUtil.InsertLink present, global nil ──────
local cfuCalls = {}
local origCfu = function(link)
  cfuCalls[#cfuCalls + 1] = tostring(link)
  return false
end
ChatFrameUtil = {
  AddMessageEventFilter = function() end,
  RemoveMessageEventFilter = function() end,
  InsertLink = origCfu,
}
_G.ChatEdit_InsertLink = nil

-- ── Load the adapter ────────────────────────────────────────────────────────
local pkg = { addonName = "MightiePack", printed = {} }
pkg.Print = function(msg) pkg.printed[#pkg.printed + 1] = tostring(msg) end
for _, rel in ipairs({ "Theme.lua", "Modules/TownList/TownList_Parse.lua",
  "Modules/TownList/TownList_Engine.lua", "Modules/TownList/TownList_Adapter.lua" }) do
  local chunk, err = loadfile(root .. "/MightiePack/" .. rel)
  check(chunk ~= nil, "loadfile " .. rel .. ": " .. tostring(err))
  if chunk then
    local ok, e = pcall(chunk, "MightiePack", pkg)
    check(ok, "load " .. rel .. ": " .. tostring(e))
  end
end
local A = pkg.TownList and pkg.TownList.Adapter
check(type(A) == "table", "the TownList adapter loaded")
if type(A) ~= "table" then
  print("townlist_mixin_hook_spec: could not load")
  os.exit(1)
end

-- ── H1: bag hook on the 1.60.1 shape ────────────────────────────────────────
local delivered = {}
local function onItem(link, bag, slot)
  delivered[#delivered + 1] = { link = link, bag = bag, slot = slot }
  return true
end

check(A.BagShiftHookActive() == false, "H1. no bag hook armed at load")
hsfCalls = {}
check(A.HookBagShift(onItem) == true,
  "H1. HookBagShift installs on the 1.60.1 shape (mixin table present, global nil)")
check(A.BagShiftHookActive() == true, "H1. the bag hook reads armed")
check(_G.ContainerFrameItemButton_OnModifiedClick == nil,
  "H1. the nil Blizzard global is NOT written (no assignment)")
local sawMixin = false
for _, call in ipairs(hsfCalls) do
  if call.kind == "table" and call.holder == ContainerFrameItemButtonMixin
    and call.key == "OnModifiedClick" then
    sawMixin = true
  end
end
check(sawMixin, "H1. the hook installed via hooksecurefunc(ContainerFrameItemButtonMixin, \"OnModifiedClick\", ...)")
check(ContainerFrameItemButtonMixin.OnModifiedClick ~= origMixin,
  "H1. the mixin's OnModifiedClick is wrapped (the client's handler stays underneath)")
check(type(ContainerFrameItemButtonMixin.OnModifiedClick) == "function",
  "H1. the mixin method is still callable")

-- Shift-click: the client's handler runs (post-hook) AND the link is delivered.
shiftDown, ctrlDown, altDown = true, false, false
mixinCalls = 0
local okCall, ret = pcall(ContainerFrameItemButtonMixin.OnModifiedClick, backpackItem1, "LeftButton")
check(okCall, "H1. the mixin modified-click raises nothing (" .. tostring(ret) .. ")")
check(mixinCalls == 1, "H1. the client's own handler still runs (post-hook, never replaced)")
check(ret == mixinSentinel, "H1. the client's return value comes straight back")
check(#delivered == 1, "H1. SHIFT+LEFT on a bag slot delivers to TownList (got "
  .. #delivered .. ")")
check(delivered[1] ~= nil and delivered[1].link == linkFor(2589)
  and delivered[1].bag == 0 and delivered[1].slot == 1,
  "H1. the delivered link is the slot's own (bag 0, slot 1)")

-- Non-shift chords deliver nothing.
shiftDown = false
mixinCalls = 0
delivered = {}
ContainerFrameItemButtonMixin.OnModifiedClick(backpackItem1, "LeftButton")
check(mixinCalls == 1 and #delivered == 0,
  "H1. a plain click falls through (client handler runs, nothing delivered)")
shiftDown, ctrlDown = true, true
ContainerFrameItemButtonMixin.OnModifiedClick(backpackItem1, "LeftButton")
check(#delivered == 0, "H1. CTRL+SHIFT is not the CHATLINK chord (nothing delivered)")
shiftDown, ctrlDown = true, false
ContainerFrameItemButtonMixin.OnModifiedClick(bankBagItem1, "LeftButton")
check(#delivered == 0, "H1. a bank bag slot (bag id 5) delivers nothing")

-- Combat lockdown: nothing delivered, no error.
inCombat = true
mixinCalls = 0
local okCombat, errCombat = pcall(ContainerFrameItemButtonMixin.OnModifiedClick, backpackItem1, "LeftButton")
check(okCombat, "H1. in combat the hook raises nothing (" .. tostring(errCombat) .. ")")
check(mixinCalls == 1 and #delivered == 0, "H1. in combat nothing is delivered")
inCombat = false

-- Chat focus stands the bag hook down.
local chatBox = C.NewFrame("EditBox", "ChatFrame1EditBox", UIParent)
chatActiveWindow = chatBox
mixinCalls = 0
ContainerFrameItemButtonMixin.OnModifiedClick(backpackItem1, "LeftButton")
check(mixinCalls == 1 and #delivered == 0,
  "H1. with a chat edit box focused the bag hook stands down")
chatActiveWindow = nil

-- Unhook: stands the callback down; the client's handler still runs.
check(A.UnhookBagShift() == true, "H1. UnhookBagShift stands the hook down")
check(A.BagShiftHookActive() == false, "H1. the bag hook reads inactive")
mixinCalls = 0
ContainerFrameItemButtonMixin.OnModifiedClick(backpackItem1, "LeftButton")
check(mixinCalls == 1 and #delivered == 0,
  "H1. with the hook stood down a bag shift-click is the client's own business again")
check(A.UnhookBagShift() == false, "H1. unhooking twice is a no-op")

-- ── H2: InsertLink post-hook, gated on the callback (box focus) ─────────────
local routed = {}
check(A.InsertHookActive() == false, "H2. no insert hook armed at load")
hsfCalls = {}
check(A.HookInsertLink(function(link)
  routed[#routed + 1] = tostring(link)
  return true
end) == true, "H2. HookInsertLink installs against the 1.60.1 provider (ChatFrameUtil.InsertLink)")
check(A.InsertHookActive() == true, "H2. the insert hook reads armed")
local sawCfu = false
for _, call in ipairs(hsfCalls) do
  if call.kind == "table" and call.holder == ChatFrameUtil and call.key == "InsertLink" then
    sawCfu = true
  end
end
check(sawCfu, "H2. the hook installed via hooksecurefunc(ChatFrameUtil, \"InsertLink\", ...)")
check(_G.ChatEdit_InsertLink == nil,
  "H2. the nil ChatEdit_InsertLink global is NOT written over (no assignment)")

cfuCalls = {}
local okIns, retIns = pcall(ChatFrameUtil.InsertLink, linkFor(2589))
check(okIns, "H2. the wrapped provider raises nothing (" .. tostring(retIns) .. ")")
check(#cfuCalls == 1 and cfuCalls[1] == linkFor(2589),
  "H2. the client's own InsertLink still runs (post-hook)")
check(#routed == 1 and routed[1] == linkFor(2589),
  "H2. with the box focused the link is routed to the quick-add box callback")
check(retIns == false, "H2. the provider's own return value comes straight back")

-- A second Hook retargets, never double-hooks.
routed = {}
cfuCalls = {}
A.HookInsertLink(function(link) routed[#routed + 1] = "second:" .. tostring(link) return true end)
ChatFrameUtil.InsertLink(linkFor(2447))
check(#routed == 1 and routed[1] == "second:" .. linkFor(2447),
  "H2. a second Hook retargets the one callback")
check(#cfuCalls == 1, "H2. the client provider ran once (never double-hooked)")

-- Blur: UnhookInsertLink stands it down — the provider still runs, nothing is
-- routed.
check(A.UnhookInsertLink() == true, "H2. UnhookInsertLink stands it down")
check(A.InsertHookActive() == false, "H2. the insert hook reads inactive")
routed = {}
cfuCalls = {}
ChatFrameUtil.InsertLink(linkFor(2589))
check(#cfuCalls == 1, "H2. after blur the client's provider still runs")
check(#routed == 0, "H2. after blur nothing is routed to the unfocused box")
check(A.UnhookInsertLink() == false, "H2. unhooking twice is a no-op")

-- The global provider shape too.
local globalCalls = {}
ChatEdit_InsertLink = function(link) globalCalls[#globalCalls + 1] = tostring(link); return false end
routed = {}
check(A.HookInsertLink(function(link) routed[#routed + 1] = tostring(link) return true end) == true,
  "H2. HookInsertLink installs against the global ChatEdit_InsertLink when it exists")
ChatEdit_InsertLink("global-link")
check(#globalCalls == 1 and #routed == 1 and routed[1] == "global-link",
  "H2. the global provider routes while armed and still runs")
A.UnhookInsertLink()
ChatEdit_InsertLink = nil

-- ── H3: neither target present — no error, nothing installed ────────────────
do
  local savedMixin = ContainerFrameItemButtonMixin
  ContainerFrameItemButtonMixin = nil
  _G.ContainerFrameItemButton_OnModifiedClick = nil
  check(A.HookBagShift(function() return true end) == false,
    "H3. with neither the mixin method nor the global, HookBagShift returns false")
  check(A.BagShiftHookActive() == false, "H3. nothing was installed")
  ContainerFrameItemButtonMixin = savedMixin
end
do
  local savedCfu = ChatFrameUtil
  ChatFrameUtil = {}
  _G.ChatEdit_InsertLink = nil
  check(A.HookInsertLink(function() return true end) == false,
    "H3. with no InsertLink provider, HookInsertLink returns false")
  check(A.InsertHookActive() == false, "H3. nothing was installed")
  ChatFrameUtil = savedCfu
end

-- ── H4: source scan — no Blizzard global or provider field is assigned ──────
do
  local f = io.open(root .. "/MightiePack/Modules/TownList/TownList_Adapter.lua", "r")
  local text = f and f:read("*a") or ""
  if f then f:close() end
  check(text ~= "", "H4. read TownList_Adapter.lua")
  check(text:find("_G.ContainerFrameItemButton_OnModifiedClick =", 1, true) == nil,
    "H4. the adapter never assigns ContainerFrameItemButton_OnModifiedClick")
  check(text:find("_G.ChatEdit_InsertLink =", 1, true) == nil,
    "H4. the adapter never assigns ChatEdit_InsertLink")
  check(text:find(".InsertLink = function", 1, true) == nil,
    "H4. the adapter never assigns chatFrameUtil.InsertLink")
  check(text:find("hooksecurefunc", 1, true) ~= nil,
    "H4. the adapter installs hooks through hooksecurefunc")
end

if failed == 0 then
  print("townlist_mixin_hook_spec: ok (" .. checks .. " checks)")
else
  print("townlist_mixin_hook_spec: " .. failed .. " FAIL / " .. checks)
  os.exit(1)
end
