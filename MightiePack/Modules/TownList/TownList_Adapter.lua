-- MightiePack / Modules / TownList / TownList_Adapter.lua
--
-- The ONE file in TownList that reads WoW client globals: the bag scan, item
-- info, the rested / zone / taxi / combat reads the trigger machine steps on,
-- the InsertLink hook, the slash registration and the event frame. Everything
-- else in the module — Parse, Engine, the Core's rules, the Window's drawing —
-- goes through this table (or through pkg.Theme), and the pure files keep
-- their zero-WoW-globals sandbox pin.
--
-- Every read resolves the client global AT CALL TIME (rawget(_G, name)) and
-- every call is pcall'd: a client (or a spec) that lacks an API answers nil
-- rather than raising, and a provider installed after load is honoured.
--
-- The provider chains follow what Forever 16001 carries, as the pack's own
-- probes recorded (docs/AUDIT_FINDINGS.md): C_Container.GetContainerItemInfo
-- returns { iconFileID, stackCount, hyperlink, itemID, ... } and C_Item
-- provides the item reads where the legacy GetItemInfo global is absent. The
-- legacy names are kept as fallbacks for any client that carries them.
--
-- The six design probes (brief § "Probes before the design freezes") and what
-- this adapter answers for each:
--   1. PLAYER_ENTERING_WORLD args      — passed straight through (Core reads
--                                        arg1/arg2 as initial-login / reload);
--                                        live-confirm is an open acceptance item.
--   2. IsResting / PLAYER_UPDATE_RESTING / UnitOnTaxi — read live every step;
--                                        taxi flyover is accepted as the brief's
--                                        default (on-taxi suppresses the pop).
--   3. GetItemCount semantics / C_Container vs legacy / reagent bag — the bag
--                                        scan reads C_Container first, legacy
--                                        globals second; bags only (reagent bag
--                                        deferred: Adapter.INCLUDE_REAGENT_BAG).
--                                        Charge-bearing stacks: these APIs do
--                                        not expose charges, so `charges` stays
--                                        nil (Engine.StackOwned already honours
--                                        it the day a live read supplies it).
--   4. BAG_UPDATE_DELAYED vs debounced BAG_UPDATE — both registered; the
--                                        debounce timer is C_Timer.After.
--   5. ChatEdit_InsertLink vs ChatFrameUtil.InsertLink — both providers are
--                                        post-hooked (hooksecurefunc) on first
--                                        focus and armed only while the box
--                                        holds focus (M-06).
--   6. GetItemInfo vs C_Item.GetItemInfo + GET_ITEM_INFO_RECEIVED — provider
--                                        chain here; Core refreshes on the event.

local _, pkg = ...
pkg = pkg or {}
local T = pkg.TownList or {}
pkg.TownList = T

local Adapter = {}
T.Adapter = Adapter

-- ── Resolving client globals (never cached) ─────────────────────────────────

local function api(name)
  return rawget(_G, name)
end

--- pcall a client function looked up by name. Returns its first result (or
--- nil when the global is missing or the call threw).
local function callApi(name, ...)
  local fn = api(name)
  if type(fn) ~= "function" then return nil end
  local ok, a = pcall(fn, ...)
  if not ok then return nil end
  return a
end

-- ── The trigger's live facts ────────────────────────────────────────────────

local function safeIsSecret(v)
  if v == nil then return false end
  local fn = rawget(_G, "issecretvalue")
  if type(fn) ~= "function" then return false end
  local ok, res = pcall(fn, v)
  return ok and res == true
end

--- IsResting() — a throwing or missing read answers "not resting" (no pop).
function Adapter.Resting()
  local v = callApi("IsResting")
  if safeIsSecret(v) then return false end
  return v == true
end

--- The MAJOR zone the dismiss latch is keyed to (GetZoneText). Falls back to
--- the real zone name when the major-zone read is absent or empty.
function Adapter.Zone()
  local zone = callApi("GetZoneText")
  if safeIsSecret(zone) or type(zone) ~= "string" or zone == "" then
    zone = callApi("GetRealZoneText")
  end
  if safeIsSecret(zone) or type(zone) ~= "string" then return "" end
  return zone
end

--- UnitOnTaxi("player") — a missing read answers "not on a taxi".
function Adapter.OnTaxi()
  local v = callApi("UnitOnTaxi", "player")
  if safeIsSecret(v) then return false end
  return v == true
end

--- The pack's one combat read (pkg.InCombat, fail-closed), with the raw client
--- calls as the fallback so the adapter still answers when Core.lua is not the
--- one that loaded it. A read that THROWS answers "in combat" (fail-closed).
function Adapter.InCombat()
  if type(pkg.InCombat) == "function" then
    local ok, v = pcall(pkg.InCombat)
    if ok then return v == true end
    return true
  end
  local lock = api("InCombatLockdown")
  if type(lock) == "function" then
    local ok, v = pcall(lock)
    if not ok or v then return true end
  end
  local uac = api("UnitAffectingCombat")
  if type(uac) == "function" then
    local ok, v = pcall(uac, "player")
    if not ok or v then return true end
  end
  return false
end

--- The wall clock the engine stamps rows with (time() on the client; os.time in
--- a headless spec).
function Adapter.Now()
  if type(pkg.ClockNow) == "function" then return pkg.ClockNow() end
  local t = callApi("time")
  if type(t) == "number" then return t end
  local osTbl = rawget(_G, "os")
  if type(osTbl) == "table" and type(osTbl.time) == "function" then
    local ok, v = pcall(osTbl.time)
    if ok and type(v) == "number" then return v end
  end
  return 0
end

--- "Name-Realm" — the chars[] partition key (Engine.CharKey folds the parts).
function Adapter.CharKey()
  local name = callApi("UnitName", "player")
  if type(name) ~= "string" or name == "" then
    name = callApi("GetUnitName", "player")
  end
  local realm = callApi("GetRealmName")
  return T.Engine.CharKey(name, realm)
end

-- ── Bags (bags only; charges excluded by the engine's rules) ────────────────

--- Scan the reagent bag too? Off for v1: the settled brief counts bags only,
--- and the reagent-bag probe (brief probe 3) is a live read Jeremy has to take.
Adapter.INCLUDE_REAGENT_BAG = false

--- How many bag slots to walk: NUM_BAG_SLOTS on the client (4 in the classic
--- clients), 4 when the global is missing (so a headless spec still scans the
--- four it faked).
function Adapter.BagCount()
  local n = tonumber(api("NUM_BAG_SLOTS"))
  if not n or n < 0 then return 4 end
  return n
end

local function linkItemID(link)
  if type(link) ~= "string" then return nil end
  local id = tonumber(link:match("|Hitem:(%d+)"))
  if id then return id end
  return tonumber(link:match("item:(%d+)"))
end

local function linkName(link)
  if type(link) ~= "string" then return nil end
  return link:match("|h%[([^%]]*)%]|h") or link:match("%[([^%]]+)%]")
end

--- One bag slot, normalised to { itemID, count } (or nil). Modern provider
--- (C_Container.GetContainerItemInfo) answers a table; the legacy global
--- answers (texture, count, locked, quality, readable, lootable, itemLink, ...).
--- The item id comes from the modern field, then GetContainerItemID, then the
--- link. Charges are not exposed by these APIs — see the header.
local function slotStack(modernInfo, legacyResults)
  local itemID, count, link
  if type(modernInfo) == "table" then
    if safeIsSecret(modernInfo) then return nil end
    local rawID = modernInfo.itemID
    local rawCount = modernInfo.stackCount
    if rawCount == nil then rawCount = modernInfo.count end
    local rawLink = modernInfo.hyperlink
    itemID = not safeIsSecret(rawID) and tonumber(rawID) or nil
    count = not safeIsSecret(rawCount) and tonumber(rawCount) or nil
    link = not safeIsSecret(rawLink) and rawLink or nil
  elseif type(legacyResults) == "table" then
    -- results[1] is pcall's ok; [2] texture, [3] count, [8] itemLink
    count = not safeIsSecret(legacyResults[3]) and tonumber(legacyResults[3]) or nil
    link = not safeIsSecret(legacyResults[8]) and legacyResults[8] or nil
    itemID = not safeIsSecret(legacyResults[12]) and tonumber(legacyResults[12]) or nil
  end
  if not itemID then itemID = linkItemID(link) end
  if not itemID then return nil end
  if not count or count < 0 then count = 1 end
  return { itemID = itemID, count = count, link = type(link) == "string" and link or nil }
end

local function bagSlots(bag)
  local cc = api("C_Container")
  local modern = type(cc) == "table" and type(cc.GetContainerNumSlots) == "function"
    and cc.GetContainerNumSlots or nil
  local legacy = api("GetContainerNumSlots")
  local fn = modern or (type(legacy) == "function" and legacy or nil)
  if type(fn) ~= "function" then return 0 end
  local ok, slots = pcall(fn, bag)
  if not ok or safeIsSecret(slots) or type(slots) ~= "number" then return 0 end
  return slots
end

local function bagSlotInfo(bag, slot)
  local cc = api("C_Container")
  local modern = type(cc) == "table" and type(cc.GetContainerItemInfo) == "function"
    and cc.GetContainerItemInfo or nil
  if modern then
    local ok, info = pcall(modern, bag, slot)
    if not ok or safeIsSecret(info) or type(info) ~= "table" then
      return nil
    end
    return slotStack(info, nil)
  end
  local legacy = api("GetContainerItemInfo")
  local results
  if type(legacy) == "function" then
    results = { pcall(legacy, bag, slot) }
    if results[1] ~= true then return nil end
    local stack = slotStack(nil, results)
    if stack and stack.itemID then return stack end
  end
  -- item id via the legacy one-value read, then the link
  local rawID = callApi("GetContainerItemID", bag, slot)
  local id = not safeIsSecret(rawID) and tonumber(rawID) or nil
  local link = callApi("GetContainerItemLink", bag, slot)
  if safeIsSecret(link) then link = nil end
  if not link and results and not safeIsSecret(results[8]) then link = results[8] end
  if not id then id = linkItemID(link) end
  if not id then return nil end
  local count = results and not safeIsSecret(results[3]) and tonumber(results[3]) or nil
  if not count or count < 0 then count = 1 end
  return { itemID = id, count = count, link = type(link) == "string" and link or nil }
end

--- Every bag stack the engine's BuildCounts folds:
---   { { itemID = <n>, count = <n> }, ... } — bags only (0 .. NUM_BAG_SLOTS).
function Adapter.ScanBags()
  local stacks = {}
  local lastBag = Adapter.BagCount()
  if Adapter.INCLUDE_REAGENT_BAG then
    lastBag = lastBag + 1
  end
  for bag = 0, lastBag do
    local slots = bagSlots(bag)
    for slot = 1, slots do
      local stack = bagSlotInfo(bag, slot)
      if stack then
        stacks[#stacks + 1] = { itemID = stack.itemID, count = stack.count }
      end
    end
  end
  return stacks
end

--- The owned-count map (Engine.BuildCounts).
function Adapter.Counts()
  return T.Engine.BuildCounts(Adapter.ScanBags())
end

-- ── Item reads (C_Item first, legacy globals second) ───────────────────────

local function itemInfoFn()
  local ci = api("C_Item")
  if type(ci) == "table" and type(ci.GetItemInfo) == "function" then return ci.GetItemInfo end
  local legacy = api("GetItemInfo")
  if type(legacy) == "function" then return legacy end
  return nil
end

--- name, link for an item id (nil when the client has not answered yet —
--- GET_ITEM_INFO_RECEIVED is the event that re-asks).
function Adapter.ItemInfo(itemID)
  itemID = tonumber(itemID)
  local fn = itemInfoFn()
  if not itemID or type(fn) ~= "function" then return nil end
  local ok, name, link = pcall(fn, itemID)
  if not ok or safeIsSecret(name) then return nil end
  if type(name) ~= "string" or name == "" then return nil end
  if safeIsSecret(link) or type(link) ~= "string" or link == "" then
    link = nil
  end
  return name, link
end

--- The icon path for an item id: C_Item.GetItemIconByID → GetItemIcon →
--- GetItemInfoInstant's 5th return → GetItemInfo's 10th. Nil when unknown.
function Adapter.ItemIcon(itemID)
  itemID = tonumber(itemID)
  if not itemID then return nil end
  local ci = api("C_Item")
  if type(ci) == "table" and type(ci.GetItemIconByID) == "function" then
    local ok, icon = pcall(ci.GetItemIconByID, itemID)
    if ok and icon ~= nil and icon ~= "" then return icon end
  end
  local getIcon = api("GetItemIcon")
  if type(getIcon) == "function" then
    local ok, icon = pcall(getIcon, itemID)
    if ok and icon ~= nil and icon ~= "" then return icon end
  end
  local instant = api("GetItemInfoInstant")
  if type(instant) == "function" then
    local r = { pcall(instant, itemID) }
    if r[1] == true and r[6] ~= nil and r[6] ~= "" then return r[6] end
  end
  local fn = itemInfoFn()
  if type(fn) == "function" then
    local r = { pcall(fn, itemID) }
    if r[1] == true and r[12] ~= nil and r[12] ~= "" then return r[12] end
  end
  return nil
end

--- The folded-name -> itemID map the engine's ResolveNames promotes typed
--- names from: every item the bags hold whose name the client can answer.
function Adapter.NameMatches(counts)
  local out = {}
  local Engine = T.Engine
  for itemID in pairs(counts or {}) do
    local name = Adapter.ItemInfo(itemID)
    local key = name and Engine.NameKey(name)
    if key and not out[key] then out[key] = itemID end
  end
  return out
end

-- ── The cursor (drag-and-drop adds) ────────────────────────────────────────

--- A synthetic link for an item id, when the cursor read answers an id but
--- no link (the Parse.ExtractLink shape: |Hitem:<id>...|h[Name]|h).
function Adapter.MakeLink(itemID, name)
  itemID = tonumber(itemID)
  if not itemID then return nil end
  return ("|cffffffff|Hitem:%d::::::::1|h[%s]|h|r"):format(itemID, name or ("item " .. itemID))
end

--- itemID, link, name for the item riding the cursor (nil when the cursor
--- holds no item). GetCursorInfo first; GetCursorItem second.
function Adapter.CursorItem()
  local itemID, link, name
  local gci = api("GetCursorInfo")
  if type(gci) == "function" then
    local r = { pcall(gci) }
    if r[1] == true and r[2] == "item" then
      itemID = tonumber(r[3])
      link = type(r[4]) == "string" and r[4] or nil
    end
  end
  if not itemID and not link then
    local gcu = api("GetCursorItem")
    if type(gcu) == "function" then
      local r = { pcall(gcu) }
      if r[1] == true then
        itemID = tonumber(r[2])
        if type(r[3]) == "string" then link = r[3] end
      end
    end
  end
  if not itemID and not link then return nil end
  if not itemID then itemID = linkItemID(link) end
  if itemID then
    name = Adapter.ItemInfo(itemID)
    if not name and type(link) == "string" then name = linkName(link) end
    if not link then link = Adapter.MakeLink(itemID, name) end
  end
  return itemID, link, name
end

--- Drop whatever the cursor holds (after a drag-and-drop add was accepted).
function Adapter.ClearCursor()
  local fn = api("ClearCursor")
  if type(fn) == "function" then pcall(fn) end
end

-- ── The bag-frame shift-click hook (anywhere-add, Dec 28 2026) ──────────────
--
-- Item 2 of the TownList revisit: SHIFT+LEFT click on an item in the bags
-- brings it to the list. The hook is SCOPED TO THE BAG FRAMES ONLY — the
-- settled design's no-global-shift-hook rule stands everywhere else:
--
--   * M-06 (Dec 29 2026): the hook is a hooksecurefunc POST-HOOK — never an
--     overwrite-and-restore of a Blizzard global. On 1.60.1 the leaf lives on
--     the ContainerFrameItemButtonMixin TABLE (`mixin:OnModifiedClick`), the
--     global ContainerFrameItemButton_OnModifiedClick is nil, and the old
--     assignment wrapper never installed at all (bag shift-click to TownList
--     never worked on 1.60.1). So: hook the mixin's OnModifiedClick when it is
--     a function, else the global when it is one — both shapes, never an
--     error;
--   * a post-hook runs AFTER the client's handler: the client's own path is
--     never replaced and no Blizzard global or table field is overwritten by
--     assignment (hooksecurefunc is the sanctioned seam), so there is no
--     taint and nothing to restore — Unhook just stands the callback down;
--   * a bag button resolves to bag id 0..NUM_BAG_SLOTS on a ContainerFrame<N>
--     named frame (`ContainerFrame1` = backpack). Bank bags carry ids above
--     NUM_BAG_SLOTS and the keyring a negative one, so both are outside;
--   * in combat lockdown the hook does nothing: no new combat behaviour, no
--     error, no window;
--   * Jeremy's ruling (Dec 28 2026): a chat edit box holding focus stands the
--     hook down (Adapter.ChatEditFocused). TownList's own quick-add box having
--     focus is NOT chat focus: while it holds focus the InsertLink post-hook
--     (below) delivers the link into the box, so the bag post-hook stands
--     down for that one click (no double insert).

--- The link for one live bag slot: C_Container's info hyperlink first, then
--- C_Item's link for the id, then the legacy / modern link reads. A slot that
--- holds nothing answers nil. (Reads only — never writes the slot.)
function Adapter.BagSlotLink(bag, slot)
  bag, slot = tonumber(bag), tonumber(slot)
  if not bag or not slot then return nil end
  local cc = api("C_Container")
  if type(cc) == "table" and type(cc.GetContainerItemInfo) == "function" then
    local ok, info = pcall(cc.GetContainerItemInfo, bag, slot)
    if ok and type(info) == "table" then
      if type(info.hyperlink) == "string" and info.hyperlink ~= "" then
        return info.hyperlink, tonumber(info.itemID)
      end
      local id = tonumber(info.itemID)
      if id then
        local name, itemLink = Adapter.ItemInfo(id)
        if type(itemLink) == "string" and itemLink ~= "" then return itemLink, id end
        return Adapter.MakeLink(id, name), id
      end
    end
  end
  local link = callApi("GetContainerItemLink", bag, slot)
  if (type(link) ~= "string" or link == "")
    and type(cc) == "table" and type(cc.GetContainerItemLink) == "function" then
    local ok, modern = pcall(cc.GetContainerItemLink, bag, slot)
    if ok then link = modern end
  end
  if type(link) ~= "string" or link == "" then return nil end
  return link, linkItemID(link)
end

--- The bag and slot a bag item button stands for, ONLY when the button sits
--- on a BAG container frame: `ContainerFrame<N>` whose GetID() is a bag id
--- (0..NUM_BAG_SLOTS), or `ContainerFrameCombinedBags` via `button:GetBagID()`.
--- Anything else — bank bags (ids above NUM_BAG_SLOTS), the keyring (negative),
--- a button on any other frame — answers nil, and the hook never acts on it.
local function bagButtonSlot(button)
  if type(button) ~= "table" or type(button.GetParent) ~= "function" then return nil end
  local okP, parent = pcall(button.GetParent, button)
  if not okP or type(parent) ~= "table" then return nil end
  if type(parent.GetName) ~= "function" then return nil end
  local okN, name = pcall(parent.GetName, parent)
  if not okN or safeIsSecret(name) or type(name) ~= "string" then return nil end
  local isCombined = name == "ContainerFrameCombinedBags"
  if not name:match("^ContainerFrame%d+$") and not isCombined then return nil end
  local bag
  if isCombined and type(button.GetBagID) == "function" then
    local okB, b = pcall(button.GetBagID, button)
    bag = tonumber(okB and not safeIsSecret(b) and b or nil)
  elseif not isCombined and type(parent.GetID) == "function" then
    local okB, b = pcall(parent.GetID, parent)
    bag = tonumber(okB and not safeIsSecret(b) and b or nil)
  end
  if not bag or bag < 0 or bag > Adapter.BagCount() then return nil end
  if type(button.GetID) ~= "function" then return nil end
  local okS, slot = pcall(button.GetID, button)
  slot = tonumber(okS and not safeIsSecret(slot) and slot or nil)
  if not slot then return nil end
  return bag, slot
end

--- Shift held with neither Ctrl nor Alt (the client's CHATLINK chord): the
--- only chord the bag hook answers; every other chord falls through.
local function shiftChord()
  if callApi("IsShiftKeyDown") ~= true then return false end
  if callApi("IsControlKeyDown") == true then return false end
  if callApi("IsAltKeyDown") == true then return false end
  return true
end

--- Is a chat edit box focused right now? (Jeremy's ruling, Dec 28 2026 — the
--- bag shift-click stands down while a chat box has focus, so chat
--- item-linking keeps working exactly as it always has.) Reads the client's
--- OWN focus state, never a guess: ChatEdit_GetActiveWindow() first, then the
--- chat edit boxes' own HasFocus() — the default ChatFrameEditBox and
--- ChatFrame<N>EditBox — when the accessor is absent or throws. A client that
--- answers neither (a headless spec, a stripped UI) reads as "no chat focus"
--- and the hook behaves exactly as it did before the guard. TownList's own
--- quick-add box is not a chat edit box and is never consulted here.
function Adapter.ChatEditFocused()
  local getActive = api("ChatEdit_GetActiveWindow")
  if type(getActive) == "function" then
    local ok, win = pcall(getActive)
    if ok and win ~= nil and win ~= false then return true end
  end
  local function boxFocused(box)
    if type(box) ~= "table" then return false end
    local hasFocus = box.HasFocus
    if type(hasFocus) ~= "function" then return false end
    local okH, v = pcall(hasFocus, box)
    return okH and v == true
  end
  if boxFocused(api("ChatFrameEditBox")) then return true end
  local windows = tonumber(callApi("NUM_CHAT_WINDOWS")) or 10
  for i = 1, windows do
    if boxFocused(api("ChatFrame" .. i .. "EditBox")) then return true end
  end
  return false
end

--- Install one hooksecurefunc POST-HOOK (never an assignment): a table field
--- (mixin) when `holder` is a table, else a global function by name. Returns
--- false when hooksecurefunc is absent or the target is not a function now —
--- never raises. (1.60.1: hooksecurefunc is the client's sanctioned post-hook
--- seam; it wraps the target without taint and without touching the caller.)
local function installPostHook(holder, key, handler)
  if type(handler) ~= "function" then return false end
  local hsf = rawget(_G, "hooksecurefunc")
  if type(hsf) ~= "function" then return false end
  if holder ~= nil then
    if type(holder) ~= "table" or type(holder[key]) ~= "function" then return false end
    local ok = pcall(hsf, holder, key, handler)
    return ok
  end
  if type(rawget(_G, key)) ~= "function" then return false end
  local ok = pcall(hsf, key, handler)
  return ok
end

--- Installs the bag-frame shift-click post-hook: SHIFT+LEFT on a bag slot
--- button hands the slot's link to `onItem(link, bag, slot)`. The client's own
--- modified-click handler always runs (hooksecurefunc post-hook — nothing is
--- overwritten or restored); the post-hook acts only for a bag-frame item
--- button, the shift chord, out of combat, with no chat edit box focused (and
--- stands down when the focused quick-add box's InsertLink hook just took the
--- link). Targets the 1.60.1 mixin table's OnModifiedClick when it exists,
--- else the global ContainerFrameItemButton_OnModifiedClick when it is a
--- function. Calling it twice only retargets the single callback. Returns
--- false when neither target exists (nothing is installed).
function Adapter.HookBagShift(onItem)
  if type(onItem) ~= "function" then return false end
  local state = Adapter._bagShiftHook
  if type(state) == "table" then
    state.onItem = onItem
    return state.installed == true
  end
  local handler = function(button, whichButton)
    local cur = Adapter._bagShiftHook
    if type(cur) ~= "table" or type(cur.onItem) ~= "function" then return end
    -- The focused quick-add box's InsertLink post-hook may have delivered this
    -- very link already in the same click: consume its note and stand down.
    local insertState = Adapter._insertHook
    local delivered = type(insertState) == "table" and insertState.lastLink or nil
    if type(insertState) == "table" then insertState.lastLink = nil end
    local bag, slot = bagButtonSlot(button)
    if not bag or not slot then return end
    if whichButton ~= nil and whichButton ~= "LeftButton" then return end
    if not shiftChord() then return end
    if Adapter.InCombat() then return end
    if Adapter.ChatEditFocused() then return end
    local link = Adapter.BagSlotLink(bag, slot)
    if type(link) ~= "string" or link == "" then return end
    if delivered == link then return end
    pcall(cur.onItem, link, bag, slot)
  end
  state = { onItem = onItem, installed = false }
  local mixin = rawget(_G, "ContainerFrameItemButtonMixin")
  local installed = false
  if type(mixin) == "table" and type(mixin.OnModifiedClick) == "function" then
    installed = installPostHook(mixin, "OnModifiedClick", handler)
  end
  if not installed then
    installed = installPostHook(nil, "ContainerFrameItemButton_OnModifiedClick", handler)
  end
  if not installed then return false end
  state.installed = true
  Adapter._bagShiftHook = state
  return true
end

--- Stands the bag post-hook down. The hooksecurefunc wrapper stays in place
--- (it cannot be removed; nothing is restored because nothing was
--- overwritten) and does nothing while no callback is armed.
function Adapter.UnhookBagShift()
  local state = Adapter._bagShiftHook
  if type(state) ~= "table" then return false end
  Adapter._bagShiftHook = nil
  return true
end

--- Is the bag-frame shift-click hook armed right now?
function Adapter.BagShiftHookActive()
  return type(Adapter._bagShiftHook) == "table" and Adapter._bagShiftHook.installed == true
end

-- ── The InsertLink hook (only while the quick-add box is focused) ──────────

--- Installs the shift-click item post-hook: a link insert delivered while the
--- quick-add box has focus is routed to `onLink` (the focused box appends
--- it). hooksecurefunc post-hooks on both client providers when present — the
--- global ChatEdit_InsertLink and ChatFrameUtil.InsertLink — never an
--- overwrite of either, so nothing needs restoring. The focus gate is the
--- callback's lifetime: the window arms it on OnEditFocusGained and
--- UnhookInsertLink (OnEditFocusLost) stands it down. Calling Hook twice only
--- retargets the callback (never double-hooks). Returns false when the client
--- carries no provider.
function Adapter.HookInsertLink(onLink)
  if type(onLink) ~= "function" then return false end
  local state = Adapter._insertHook
  if type(state) == "table" then
    state.onLink = onLink
    return state.installed == true
  end
  local handler = function(link)
    local cur = Adapter._insertHook
    if type(cur) ~= "table" or type(cur.onLink) ~= "function" then return end
    if type(link) ~= "string" or link == "" then return end
    local ok, handled = pcall(cur.onLink, link)
    if ok and handled ~= false then
      cur.lastLink = link
    end
  end
  state = { onLink = onLink, installed = false }
  local installed = false
  if installPostHook(nil, "ChatEdit_InsertLink", handler) then installed = true end
  local cfu = rawget(_G, "ChatFrameUtil")
  if type(cfu) == "table" and type(cfu.InsertLink) == "function" then
    if installPostHook(cfu, "InsertLink", handler) then installed = true end
  end
  if not installed then return false end
  state.installed = true
  Adapter._insertHook = state
  return true
end

--- Stands the InsertLink post-hook down (the box lost focus). The provider
--- wrappers stay (hooksecurefunc), armed to nothing.
function Adapter.UnhookInsertLink()
  local state = Adapter._insertHook
  if type(state) ~= "table" then return false end
  Adapter._insertHook = nil
  return true
end

--- Is the shift-click hook armed right now?
function Adapter.InsertHookActive()
  return type(Adapter._insertHook) == "table" and Adapter._insertHook.installed == true
end

-- ── Slash registration (/shop) ─────────────────────────────────────────────

--- The one global write for the alias: SLASH_TOWNLIST1 = "/shop" (listed in
--- pkg.SlashAliases in Core.lua, checked by tests/slash_retirement_spec.lua).
--- Through pkg.ClaimSlashToken when the pack engine is loaded, so a foreign
--- /shop claim withdraws the alias with a chat line instead of clobbering it;
--- the raw write below is only the engine-loaded-alone fallback.
function Adapter.RegisterSlash(handler)
  if type(handler) ~= "function" then return false end
  if type(pkg.ClaimSlashToken) == "function" then
    return pkg.ClaimSlashToken("TOWNLIST", "/shop", handler,
      "Open the shopping list with /mp shop, or toggle Town List in Pack Settings.")
  end
  SLASH_TOWNLIST1 = "/shop"
  local list = rawget(_G, "SlashCmdList")
  if type(list) ~= "table" then return false end
  list.TOWNLIST = function(msg)
    handler(msg)
  end
  return true
end

-- ── Event frame + timers ───────────────────────────────────────────────────

--- A guarded event frame: registers `events`, routes OnEvent(event, ...) to
--- `onEvent`. Returns the frame (or nil on a client that refused one).
function Adapter.CreateEventFrame(events, onEvent)
  local cf = api("CreateFrame")
  if type(cf) ~= "function" or type(onEvent) ~= "function" then return nil end
  local ok, f = pcall(cf, "Frame")
  if not ok or type(f) ~= "table" then return nil end
  if type(f.RegisterEvent) == "function" then
    for _, ev in ipairs(events or {}) do
      pcall(f.RegisterEvent, f, ev)
    end
  end
  if type(f.SetScript) == "function" then
    pcall(f.SetScript, f, "OnEvent", function(_, event, ...)
      onEvent(event, ...)
    end)
  end
  return f
end

--- C_Timer.After when the client has it. Returns true when the timer was
--- scheduled; false when the client carries no timer (the caller falls back).
function Adapter.After(seconds, fn)
  local timer = api("C_Timer")
  if type(timer) == "table" and type(timer.After) == "function"
    and type(fn) == "function" then
    local ok = pcall(timer.After, seconds, fn)
    if ok then return true end
  end
  return false
end

-- ── The probe surface (/mp status line) ────────────────────────────────────

--- What the live client answered for each provider this adapter uses.
function Adapter.Probe()
  local cc = api("C_Container")
  local modernContainers = type(cc) == "table"
    and type(cc.GetContainerItemInfo) == "function"
  local legacyContainers = type(api("GetContainerItemInfo")) == "function"
  local ci = api("C_Item")
  local modernItems = type(ci) == "table" and type(ci.GetItemInfo) == "function"
  local legacyItems = type(api("GetItemInfo")) == "function"
  local cfu = api("ChatFrameUtil")
  local insertVia = "none"
  if type(api("ChatEdit_InsertLink")) == "function" then
    insertVia = "ChatEdit_InsertLink"
  elseif type(cfu) == "table" and type(cfu.InsertLink) == "function" then
    insertVia = "ChatFrameUtil.InsertLink"
  end
  return {
    resting = Adapter.Resting(),
    zone = Adapter.Zone(),
    onTaxi = Adapter.OnTaxi(),
    inCombat = Adapter.InCombat(),
    containers = modernContainers and "C_Container"
      or (legacyContainers and "legacy" or "none"),
    items = modernItems and "C_Item.GetItemInfo"
      or (legacyItems and "GetItemInfo" or "none"),
    insertLink = insertVia,
    bagSlots = Adapter.BagCount(),
    timer = type(api("C_Timer")) == "table",
  }
end

return Adapter
