-- tests/townlist_revisit_spec.lua — the TownList revisit (Dec 28 2026, from
-- Jeremy's first live test): the four cards' pins on the fake client
-- (tests/support/wowclient.lua) with the real Theme.lua and the five TownList
-- files. Every section is RED on the base tree (b9126f6).
--
--   R1  drag-and-drop onto the WINDOW: the frame body, a row, a row control,
--       the Add button and the scroll frame all receive a drop through the
--       same path as a quick-add commit; OnDragStart moves the window only
--       when no item rides the cursor; a drop of nothing is a quiet no-op.
--   R2  bag shift-click anywhere-add: SHIFT+LEFT on a bag item button opens
--       (or focuses) the window with the link prefilled in the quick-add box
--       and the caret at 0 (a typed quantity lands in front of the link);
--       Enter commits through the shared parser; while the box has focus the
--       link APPENDS. Non-shift chords, bank slots and other frames fall
--       through to the client; an empty slot and combat lockdown are quiet;
--       ChatEdit_InsertLink is never called and never wrapped outside the
--       focused box; the hook restores exactly.
--   N2  Jeremy's ruling (Dec 28 2026): while a chat edit box holds focus the
--       bag hook stands down — the client's own modified-click handler runs
--       with the same arguments and its return value passes back, TownList
--       neither opens nor focuses, and chat item-linking works exactly as it
--       always has. The read is the client's own focus state:
--       ChatEdit_GetActiveWindow(), and the chat edit boxes' HasFocus() on a
--       client with no such accessor. Without chat focus the gesture is
--       unchanged (opens/focuses prefilled), and the quick-add box having
--       focus is NOT chat focus (R2's append pin stands).
--   R3  the resize grip: the Whispers ghost glyph (shared texture, hover-only,
--       textMeta), BOTTOMRIGHT sizing, the size persists in
--       MightiePack_TownListDB and restores next session, the floor clamps,
--       the list scrolls inside a small frame (range, cue gutter, child size),
--       the footer follows the width and never collides at the floor, and an
--       unresized window still follows its content.
--   R4  the header: × and [All] never overlap at the default or the floor
--       width, both sit inside the header band, [All] keeps clear of the title.
--   R5  the Settings tooltip: the TownList module text carries the add paths.
--
-- Run from the repo root:  lua5.1 tests/townlist_revisit_spec.lua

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

local function readFile(path)
  local f = io.open(path, "r")
  if not f then return nil end
  local text = f:read("*a")
  f:close()
  return text
end

local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install({ width = 1920, height = 1080 })
-- M-06 (Dec 29 2026): the adapter installs hooksecurefunc POST-HOOKS — the
-- spec runs the client-honest hooksecurefunc model (original first, hook
-- after, return values preserved).
C.InstallPostHooks()
tinsert, tremove, tsort = table.insert, table.remove, table.sort
format = string.format
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end

-- ── The fake client the adapter reads ───────────────────────────────────────
local bags = {}
local rested, zone = false, "Goldshire"
local inCombat, onTaxi = false, false
local cursorItem = nil
local cursorCleared = 0
local ITEMS = {
  [2589] = { name = "Linen Cloth", icon = "icon-2589" },
  [2447] = { name = "Peacebloom", icon = "icon-2447" },
}
local function linkFor(id)
  local item = ITEMS[id]
  if not item then return nil end
  return ("|cffffffff|Hitem:%d:0:0:0|h[%s]|h|r"):format(id, item.name)
end
IsResting = function() return rested end
GetZoneText = function() return zone end
UnitOnTaxi = function() return onTaxi end
UnitAffectingCombat = function() return inCombat end
InCombatLockdown = function() return inCombat end
UnitName = function(unit) return unit == "player" and "Testchar" or nil end
NUM_BAG_SLOTS = 4
C_Item = {
  GetItemInfo = function(id)
    local item = ITEMS[id]
    if not item then return nil end
    return item.name, linkFor(id)
  end,
  GetItemIconByID = function(id)
    local item = ITEMS[id]
    return item and item.icon or nil
  end,
}
C_Container = {
  GetContainerNumSlots = function(bag) return bag == 0 and 2 or 0 end,
  GetContainerItemInfo = function(bag, slot)
    if bag == 0 then
      local s = bags[slot]
      if not s then return nil end
      return { itemID = s.itemID, stackCount = s.count, hyperlink = linkFor(s.itemID) }
    end
    -- a bank bag (id 5 is above NUM_BAG_SLOTS = 4): carries an item so a
    -- scope leak would be visible
    if bag == 5 and slot == 1 then
      return { itemID = 2589, stackCount = 1, hyperlink = linkFor(2589) }
    end
    return nil
  end,
}
GetCursorInfo = function()
  if cursorItem then return "item", cursorItem.itemID end
  return nil
end
ClearCursor = function() cursorCleared = cursorCleared + 1 cursorItem = nil end

-- The shift/ctrl/alt keys the bag hook reads (the client's modifiers).
local shiftDown, ctrlDown, altDown = false, false, false
IsShiftKeyDown = function() return shiftDown end
IsControlKeyDown = function() return ctrlDown end
IsAltKeyDown = function() return altDown end

-- The client's bag item-button modified-click leaf (the one real global the
-- bag hook wraps). A caller counts; nothing is inserted into chat. It records
-- the arguments it was handed and answers a sentinel, so the N2 pins can show
-- the wrapper passes the client's own call through untouched.
local bagHandlerCalls = 0
local bagHandlerLastButton, bagHandlerLastWhich = nil, nil
local bagHandlerSentinel = {}
local bagHandlerOrig = function(button, whichButton)
  bagHandlerCalls = bagHandlerCalls + 1
  bagHandlerLastButton, bagHandlerLastWhich = button, whichButton
  return bagHandlerSentinel
end
ContainerFrameItemButton_OnModifiedClick = bagHandlerOrig

-- The chat insert: a spy, so "ChatEdit_InsertLink is never called" and "never
-- wrapped outside the focused box" are both measurable.
local chatInserts = {}
local chatSpy = function(link)
  chatInserts[#chatInserts + 1] = tostring(link)
  return false
end
ChatEdit_InsertLink = chatSpy

-- ── The chat edit boxes: the client's own chat-focus reads (N2) ─────────────
-- ChatEdit_GetActiveWindow() answers the chat edit box that holds focus (nil
-- when none does). A client with no such accessor is read through the chat
-- edit boxes' own HasFocus() — the default ChatFrameEditBox, then
-- ChatFrame<N>EditBox.
local chatActiveWindow = nil
local function chatGetActive() return chatActiveWindow end
ChatEdit_GetActiveWindow = chatGetActive
local chatBox = C.NewFrame("EditBox", "ChatFrameEditBox", UIParent)
ChatFrameEditBox = chatBox
local chatEditWindow = C.NewFrame("EditBox", "ChatFrame1EditBox", UIParent)
-- Focus a chat box through whatever the fake client's EditBox carries (the
-- focus methods are a lane addition to wowclient.lua, so the base tree has
-- none — the base RED run must FAIL its pins, not throw here).
local function chatFocus(box, on)
  if type(box) ~= "table" then return end
  local fn
  if on then fn = box.SetFocus else fn = box.ClearFocus end
  if type(fn) == "function" then fn(box) end
end

-- ── The bag frames: the backpack, a bank bag, and the bank itself ───────────
local function bagButton(frameIndex, bagID, slot)
  local parent = C.NewFrame("Frame", "ContainerFrame" .. frameIndex, UIParent)
  parent.GetID = function() return bagID end
  local btn = C.NewFrame("Button", "ContainerFrame" .. frameIndex .. "Item" .. slot, parent)
  btn.GetID = function() return slot end
  return parent, btn
end
local backpack, backpackItem1 = bagButton(1, 0, 1)     -- bag 0, slot 1 (Linen Cloth)
local _, backpackItem2 = bagButton(1, 0, 2)            -- bag 0, slot 2 (Peacebloom)
local _, backpackItem3 = bagButton(1, 0, 3)            -- bag 0, slot 3 (empty)
local bankBag, bankBagItem1 = bagButton(6, 5, 1)       -- bank bag id 5 (> NUM_BAG_SLOTS)
local bankFrame = C.NewFrame("Frame", "BankFrame", UIParent)
bankFrame.GetID = function() return 0 end
local bankItem = C.NewFrame("Button", "BankFrameItem1", bankFrame)
bankItem.GetID = function() return 1 end

-- ── Load the pack's theme and the five TownList files ───────────────────────
local pkg = { addonName = "MightiePack", printed = {} }
pkg.Print = function(msg) pkg.printed[#pkg.printed + 1] = tostring(msg) end
local function loadPackFile(rel)
  local chunk, err = loadfile(root .. "/MightiePack/" .. rel)
  check(chunk ~= nil, "loadfile " .. rel .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. rel .. ": " .. tostring(e))
end
loadPackFile("Theme.lua")
for _, file in ipairs({ "TownList_Parse.lua", "TownList_Engine.lua",
  "TownList_Adapter.lua", "TownList_Core.lua", "TownList_Window.lua" }) do
  loadPackFile("Modules/TownList/" .. file)
end

local T = pkg.Theme
local TL = pkg.TownList
local W = TL and TL.Window
local A = TL and TL.Adapter
check(type(T) == "table" and type(TL) == "table" and type(W) == "table" and type(A) == "table",
  "the theme, the runtime, the adapter and the window load")
if type(W) ~= "table" or type(A) ~= "table" then
  print("townlist_revisit_spec: could not load")
  os.exit(1)
end

local function txt(fs)
  if type(fs) ~= "table" then return nil end
  local ok, t = pcall(fs.GetText, fs)
  if ok then return t end
  return fs.text
end

--- A fresh session: the saved db may be kept (`opts.db`) to prove persistence;
--- the window and its pieces are dropped so the next Open rebuilds the frame.
local function fresh(opts)
  opts = opts or {}
  MightiePack_TownListDB = opts.db
  TL.runtime = nil
  if type(W.frame) == "table" then W.Close() end
  W.frame, W.rows, W.scroll = nil, nil, nil
  W.grip, W.gripGlyph, W.addBtn, W.addEdit, W.hint = nil, nil, nil, nil, nil
  W.closeBtn, W.peekBtn, W.count, W.title, W.message, W.clearBtn = nil, nil, nil, nil, nil, nil
  W._peek, W._shownRows = false, 0
  bags = opts.bags or { [1] = { itemID = 2589, count = 5 }, [2] = { itemID = 2447, count = 3 } }
  rested, zone, inCombat, onTaxi = false, opts.zone or "Goldshire", false, false
  cursorItem = nil
  shiftDown, ctrlDown, altDown = false, false, false
  bagHandlerCalls, cursorCleared = 0, 0
  bagHandlerLastButton, bagHandlerLastWhich = nil, nil
  chatActiveWindow = nil
  ChatEdit_GetActiveWindow = chatGetActive
  chatFocus(chatBox, false)
  chatBox:SetText("")
  -- M-06: the focus-armed InsertLink post-hook stands down at every fresh
  -- session, and the client's own provider is what the next focus hooks.
  if type(A) == "table" and type(A.UnhookInsertLink) == "function" then
    A.UnhookInsertLink()
  end
  _G.ChatEdit_InsertLink = chatSpy
  for i = #chatInserts, 1, -1 do chatInserts[i] = nil end
  TL.Enable()
  TL.HandleEvent("PLAYER_ENTERING_WORLD", false, false)
end

local function peekRows()
  return TL.BuildView(TL.Runtime().db, TL.Runtime().charKey, TL.Runtime().counts, { peek = true }).rows
end

local function rowFor(itemID)
  for _, rv in ipairs(peekRows()) do
    if rv.itemID == itemID then return rv end
  end
  return nil
end

local function bagShiftClick(button)
  _G.ContainerFrameItemButton_OnModifiedClick(button, "LeftButton")
end

-- Adapter seams added by this card: guarded so the base tree fails the pins
-- instead of throwing on a missing function.
local function bagHookActive()
  return type(A.BagShiftHookActive) == "function" and A.BagShiftHookActive() == true
end
local function unhookBag()
  if type(A.UnhookBagShift) ~= "function" then return nil end
  return A.UnhookBagShift()
end

-- nil-safe readers for the quick-add box: on the base tree the window never
-- opens for a bag shift-click, so these keep the spec failing cleanly instead
-- of throwing on a missing box.
local function box() return type(W.addEdit) == "table" and W.addEdit or nil end
local function boxText() return txt(box()) end
local function boxSet(text) local e = box() if e then e:SetText(text) end end
local function boxFire(script) local e = box() if e then C.FireScript(e, script) end end
local function boxFocus(on)
  local e = box()
  if not e then return end
  local fn
  if on then fn = e.SetFocus else fn = e.ClearFocus end
  if type(fn) == "function" then fn(e) end
end
local function boxFocused() local e = box() return e ~= nil and e.focused == true end
local function boxCursor() local e = box() return e and e.cursorPos end

-- ══ R1 — drag-and-drop onto the window ══════════════════════════════════════
fresh()
TL.Slash("open")
local f = W.frame
check(type(f) == "table" and W.IsShown(), "R1: the window opens")
check(type(f:GetScript("OnReceiveDrag")) == "function",
  "R1: the window frame is a drop target (it had no OnReceiveDrag on b9126f6)")

-- the frame body receives the drop
cursorItem = { itemID = 2447 }
cursorCleared = 0
C.FireScript(f, "OnReceiveDrag")
check(cursorCleared == 1, "R1: a drop on the window body clears the cursor")
local rv = rowFor(2447)
check(rv ~= nil and rv.kind == "oneoff", "R1: dropping on the window body adds the item as a one-off row")

-- dragging the body still moves the window when no item rides the cursor
local moves = 0
f.StartMoving = function(self) moves = moves + 1 end
cursorItem = { itemID = 2589 }
C.FireScript(f, "OnDragStart")
check(moves == 0, "R1: a drag while an item rides the cursor never starts a window move")
cursorItem = nil
C.FireScript(f, "OnDragStart")
check(moves == 1, "R1: a plain drag on the body still starts the window move (control)")

-- a row is a drop target too (it owns the mouse where it sits)
check(type(W.rows[1]:GetScript("OnReceiveDrag")) == "function",
  "R1: a row is a drop target (it owns the mouse where it sits)")
cursorItem = { itemID = 2589 }
cursorCleared = 0
C.FireScript(W.rows[1], "OnReceiveDrag")
check(cursorCleared == 1 and rowFor(2589) ~= nil,
  "R1: a drop on a row adds the item")

-- a row control and the Add button forward the drop as well
check(type(W.rows[1].del:GetScript("OnReceiveDrag")) == "function",
  "R1: a row's × forwards a drop")
check(type(W.addBtn) == "table" and type(W.addBtn:GetScript("OnReceiveDrag")) == "function",
  "R1: the Add button forwards a drop")
check(type(W.scroll) == "table" and type(W.scroll.frame) == "table"
  and type(W.scroll.frame:GetScript("OnReceiveDrag")) == "function",
  "R1: the scroll frame (empty list space) forwards a drop")
check(type(W.addEdit:GetScript("OnReceiveDrag")) == "function",
  "R1: the quick-add box keeps its own OnReceiveDrag")
cursorItem = { itemID = 2447 }
cursorCleared = 0
C.FireScript(W.rows[1].del, "OnReceiveDrag")
check(cursorCleared == 1, "R1: a drop on a row's × still adds (it does not eat the drop)")

-- a drop of nothing is a quiet no-op
local before = #peekRows()
cursorItem = nil
cursorCleared = 0
local printsBefore = #pkg.printed
C.FireScript(f, "OnReceiveDrag")
check(#peekRows() == before and cursorCleared == 0 and #pkg.printed == printsBefore,
  "R1: a drop with no item on the cursor is a quiet no-op")

-- ══ R2 — bag shift-click anywhere-add ════════════════════════════════════════
fresh()
check(bagHookActive() == true, "R2: Enable installs the bag-frame shift-click hook")
check(_G.ChatEdit_InsertLink == chatSpy,
  "R2: ChatEdit_InsertLink is NOT wrapped while the module is merely enabled")
check(A.InsertHookActive() == false, "R2: no focused-box InsertLink hook until the box gains focus")
check(W.IsShown() == false, "R2: the window starts closed")

-- SHIFT+LEFT on the backpack's Linen Cloth slot: the window opens, prefilled.
-- M-06 (Dec 29 2026): the hook is a hooksecurefunc POST-hook — the client's
-- own handler always runs first; the TownList side effect is what the pin
-- watches now.
shiftDown = true
bagHandlerCalls = 0
bagShiftClick(backpackItem1)
check(bagHandlerCalls == 1, "R2: the client's own handler still runs (post-hook — never replaced)")
check(W.IsShown() == true, "R2: a bag shift-click opens the closed window")
check(boxText() == linkFor(2589),
  "R2: the quick-add box is prefilled with the item link (got " .. tostring(boxText()) .. ")")
check(boxCursor() == 0, "R2: the caret sits at 0 — a typed quantity lands before the link")
check(boxFocused() == true, "R2: the quick-add box takes focus")
check(#chatInserts == 0, "R2: ChatEdit_InsertLink is never called")
check(_G.ChatEdit_InsertLink == chatSpy, "R2: ChatEdit_InsertLink is still untouched")

-- Enter commits through the existing parser (the link alone is one one-off)
boxFire("OnEnterPressed")
local rv2 = rowFor(2589)
check(rv2 ~= nil and rv2.target == 1,
  "R2: Enter commits the prefilled link through the shared parser (one-off, target 1)")
check(boxText() == "", "R2: the box clears after the commit")
check(rv2 and rv2.qtyText == "5/1 done", "R2: owned 5 against target 1 latches done (the parser's own rule)")

-- a quantity typed in front of the link commits through the same parser
shiftDown = true
bagShiftClick(backpackItem2)
check(boxText() == linkFor(2447), "R2: a second bag shift-click prefills the new link")
boxSet("7 " .. linkFor(2447))
boxFire("OnEnterPressed")
local rv3 = rowFor(2447)
check(rv3 ~= nil and rv3.target == 7,
  "R2: the parser reads the typed quantity in front of the link (target 7, got "
    .. tostring(rv3 and rv3.target) .. ")")
boxSet("")
boxFocus(false)

-- the window is open and the box unfocused: the gesture focuses and prefills
shiftDown = true
bagShiftClick(backpackItem2)
check(W.IsShown() and boxFocused() == true and boxText() == linkFor(2447),
  "R2: with the window open, a bag shift-click focuses the box and prefills the link")
check(#chatInserts == 0, "R2: still no ChatEdit_InsertLink call")

-- while the box HAS focus, the link appends after what is typed there
boxSet("5 ")
boxFocus(true)
shiftDown = true
bagShiftClick(backpackItem1)
check(boxText() == "5 " .. linkFor(2589),
  "R2: with the box focused the link appends after the typed quantity (got "
    .. tostring(boxText()) .. ")")
boxSet("")
boxFocus(false)

-- the focused-box InsertLink post-hook is the only InsertLink seam
boxFire("OnEditFocusGained")
check(A.InsertHookActive() == true and _G.ChatEdit_InsertLink ~= chatSpy,
  "R2: focusing the box arms the focus-only InsertLink post-hook (hooksecurefunc)")
local chatFocusBefore = #chatInserts
local insRet = _G.ChatEdit_InsertLink(linkFor(2589))
check(insRet == false, "R2: the provider's own return value passes straight back (post-hook)")
check(#chatInserts == chatFocusBefore + 1,
  "R2: the client's own InsertLink spy still ran underneath (post-hook)")
check(boxText() == linkFor(2589),
  "R2: the focus-armed post-hook routes a link into the box (got " .. tostring(boxText()) .. ")")
boxFire("OnEditFocusLost")
check(A.InsertHookActive() == false,
  "R2: blur stands the InsertLink post-hook down (the wrapper stays; nothing is restored)")
local chatBlurBefore = #chatInserts
_G.ChatEdit_InsertLink("blurred")
check(#chatInserts == chatBlurBefore + 1 and boxText() == linkFor(2589),
  "R2: after blur the provider still runs and nothing more lands in the unfocused box")

-- non-shift chords, bank slots and other frames all fall through to the client
shiftDown, ctrlDown, altDown = false, false, false
bagHandlerCalls = 0
bagShiftClick(backpackItem1)
check(bagHandlerCalls == 1, "R2: a plain click on a bag slot falls through to the client")
ctrlDown = true
shiftDown = true
bagHandlerCalls = 0
bagShiftClick(backpackItem1)
check(bagHandlerCalls == 1, "R2: CTRL+SHIFT on a bag slot falls through (not the CHATLINK chord)")
ctrlDown = false
shiftDown = true
bagHandlerCalls = 0
bagShiftClick(bankBagItem1)
check(bagHandlerCalls == 1, "R2: a shift-click on a BANK BAG slot falls through (bag frames only)")
bagHandlerCalls = 0
bagShiftClick(bankItem)
check(bagHandlerCalls == 1, "R2: a shift-click on a BankFrame slot falls through (bag frames only)")
bagHandlerCalls = 0
_G.ContainerFrameItemButton_OnModifiedClick(backpack) -- a non-item frame: no error
check(bagHandlerCalls == 1, "R2: a container modified-click that is not an item button falls through")

-- an empty bag slot is a quiet no-op
fresh()
shiftDown = true
bagHandlerCalls = 0
local prints0 = #pkg.printed
local okEmpty, errEmpty = pcall(bagShiftClick, backpackItem3)
check(okEmpty, "R2: an empty bag slot raises nothing (" .. tostring(errEmpty) .. ")")
check(bagHandlerCalls == 1 and W.IsShown() == false and #pkg.printed == prints0,
  "R2: an empty bag slot falls through quietly and opens nothing")

-- combat lockdown: quiet, no window, no error, the client's handler runs
fresh()
inCombat = true
shiftDown = true
bagHandlerCalls = 0
local printsCombat = #pkg.printed
local okCombat, errCombat = pcall(bagShiftClick, backpackItem1)
check(okCombat, "R2: a bag shift-click in combat raises nothing (" .. tostring(errCombat) .. ")")
check(bagHandlerCalls == 1, "R2: in combat the client's own handler runs (no new combat behaviour)")
check(W.IsShown() == false and #pkg.printed == printsCombat,
  "R2: in combat nothing opens and nothing prints")
inCombat = false

-- unhook stands the callback down; nothing is overwritten or restored (a
-- hooksecurefunc wrapper is permanent)
fresh()
check(unhookBag() == true, "R2: UnhookBagShift stands the hook down")
check(_G.ContainerFrameItemButton_OnModifiedClick ~= bagHandlerOrig,
  "R2: the client's handler is NOT overwritten or restored (the hooksecurefunc wrapper stays)")
check(bagHookActive() == false, "R2: the bag shift hook reads inactive")
check(unhookBag() == false, "R2: unhooking twice is a no-op")
shiftDown = true
bagHandlerCalls = 0
bagShiftClick(backpackItem1)
check(bagHandlerCalls == 1 and W.IsShown() == false,
  "R2: with the hook stood down a bag shift-click is the client's own business again")
-- a client without the container handler: nothing installs, no error
_G.ContainerFrameItemButton_OnModifiedClick = nil
if type(A.HookBagShift) == "function" then
  check(A.HookBagShift(function() return true end) == false,
    "R2: a client without the container modified-click handler installs nothing")
else
  check(false, "R2: the adapter carries HookBagShift (missing on the base tree)")
end
_G.ContainerFrameItemButton_OnModifiedClick = bagHandlerOrig

-- R2 source pin: no InsertLink call in the window or the core, and the bag
-- hook's wrapper is the only always-on hook the adapter installs at Enable.
for _, file in ipairs({ "TownList_Window.lua", "TownList_Core.lua", "TownList_Engine.lua" }) do
  local text = readFile(root .. "/MightiePack/Modules/TownList/" .. file) or ""
  check(text:find("ChatEdit_InsertLink", 1, true) == nil,
    "R2: " .. file .. " never names ChatEdit_InsertLink")
  check(text:find("HandleModifiedItemClick", 1, true) == nil,
    "R2: " .. file .. " never hooks the global HandleModifiedItemClick")
end
local adapterSrc = readFile(root .. "/MightiePack/Modules/TownList/TownList_Adapter.lua") or ""
check(adapterSrc:find("_G.ContainerFrameItemButton_OnModifiedClick =", 1, true) == nil,
  "R2: M-06: the adapter NEVER assigns ContainerFrameItemButton_OnModifiedClick")
check(adapterSrc:find("_G.ChatEdit_InsertLink =", 1, true) == nil,
  "R2: M-06: the adapter NEVER assigns ChatEdit_InsertLink")
check(adapterSrc:find("hooksecurefunc", 1, true) ~= nil,
  "R2: M-06: the adapter installs its hooks through hooksecurefunc post-hooks")
check(adapterSrc:find("HandleModifiedItemClick", 1, true) == nil,
  "R2: the adapter never wraps HandleModifiedItemClick (a global, all-UI hook)")

-- ══ R2-N2 — Jeremy's ruling (Dec 28 2026): the bag shift-click STANDS DOWN
-- while a chat edit box has focus, so chat item-linking keeps working exactly
-- as it always has. The guard reads the client's own focus state:
-- ChatEdit_GetActiveWindow() first, then the chat boxes' own HasFocus().
fresh()
shiftDown = true
chatActiveWindow = chatEditWindow
bagHandlerCalls = 0
bagShiftClick(backpackItem1)
check(bagHandlerCalls == 1,
  "N2: with a chat box focused, SHIFT+LEFT on a bag item falls through to the client's own handler")
check(W.IsShown() == false,
  "N2: with a chat box focused, the bag shift-click does not open TownList")
check(W.addEdit == nil or (boxText() == "" and boxFocused() == false),
  "N2: with a chat box focused, nothing is prefilled and the quick-add box is not focused")
check(bagHookActive() == true and _G.ContainerFrameItemButton_OnModifiedClick ~= bagHandlerOrig,
  "N2: the hook stayed installed — it stood down for this click, it did not unhook")

-- the original runs with the client's own arguments and its answer comes back
bagHandlerCalls = 0
local okPass, retPass = pcall(_G.ContainerFrameItemButton_OnModifiedClick, backpackItem1, "LeftButton")
check(okPass and bagHandlerCalls == 1 and retPass == bagHandlerSentinel,
  "N2: the original's own return value passes straight back through the wrapper (got "
    .. tostring(retPass) .. ")")
check(bagHandlerLastButton == backpackItem1 and bagHandlerLastWhich == "LeftButton",
  "N2: the original receives the same button and mouse-button the client gave the hook")
check(#chatInserts == 0 and _G.ChatEdit_InsertLink == chatSpy,
  "N2: the stand-down never calls or wraps ChatEdit_InsertLink — the client's own handler owns the insert")

-- with the window already open and its box unfocused, the click leaves it be
fresh()
TL.Slash("open")
boxSet("")
boxFocus(false)
chatActiveWindow = chatEditWindow
shiftDown = true
bagHandlerCalls = 0
bagShiftClick(backpackItem1)
check(bagHandlerCalls == 1 and boxFocused() == false and (boxText() or "") == "",
  "N2: with a chat box focused, a bag shift-click neither focuses the quick-add box nor writes the link into it")
check(W.IsShown() == true and #chatInserts == 0 and _G.ChatEdit_InsertLink == chatSpy,
  "N2: the open window is left as it was, and ChatEdit_InsertLink is still neither called nor wrapped")

-- control: release the chat focus and the very same click opens the window
fresh()
chatActiveWindow = chatEditWindow
shiftDown = true
bagHandlerCalls = 0
bagShiftClick(backpackItem1)
check(bagHandlerCalls == 1 and W.IsShown() == false,
  "N2 (setup): with a chat box focused the window stays closed and the client's handler runs")
chatActiveWindow = nil
bagHandlerCalls = 0
bagShiftClick(backpackItem1)
check(bagHandlerCalls == 1 and W.IsShown() == true and boxText() == linkFor(2589)
  and boxFocused() == true and boxCursor() == 0,
  "N2: without chat focus the same bag shift-click opens the window prefilled, focused, caret at 0 (unchanged)")

-- the focus read itself
if type(A.ChatEditFocused) == "function" then
  chatActiveWindow = chatEditWindow
  check(A.ChatEditFocused() == true,
    "N2: Adapter.ChatEditFocused reads true from ChatEdit_GetActiveWindow")
  chatActiveWindow = nil
  check(A.ChatEditFocused() == false,
    "N2: Adapter.ChatEditFocused reads false with no chat box focused")
else
  check(false, "N2: the adapter carries Adapter.ChatEditFocused (missing on the old head)")
end

-- a client with no ChatEdit_GetActiveWindow accessor: the chat edit boxes'
-- own HasFocus() is the read (ChatFrameEditBox, then ChatFrame<N>EditBox)
fresh()
ChatEdit_GetActiveWindow = nil
local savedNumChatWindows = NUM_CHAT_WINDOWS
NUM_CHAT_WINDOWS = 2
local box2 = C.NewFrame("EditBox", "ChatFrame2EditBox", UIParent)
ChatFrame2EditBox = box2
shiftDown = true
chatFocus(chatBox, true)
bagHandlerCalls = 0
bagShiftClick(backpackItem1)
check(bagHandlerCalls == 1 and W.IsShown() == false,
  "N2: without the accessor, a focused ChatFrameEditBox stands the hook down (the box's own HasFocus)")
chatFocus(chatBox, false)
chatFocus(box2, true)
bagHandlerCalls = 0
bagShiftClick(backpackItem1)
check(bagHandlerCalls == 1 and W.IsShown() == false,
  "N2: without the accessor, a focused ChatFrame2EditBox stands the hook down too")
chatFocus(box2, false)
bagHandlerCalls = 0
bagShiftClick(backpackItem1)
check(bagHandlerCalls == 1 and W.IsShown() == true and boxText() == linkFor(2589) and boxFocused() == true,
  "N2: without the accessor and no chat box focused the bag shift-click opens the window as before")
ChatFrame2EditBox = nil
NUM_CHAT_WINDOWS = savedNumChatWindows
ChatEdit_GetActiveWindow = chatGetActive
chatActiveWindow = nil
-- the quick-add box holding focus is NOT chat focus (R2's append pin stands)
fresh()
shiftDown = true
bagHandlerCalls = 0
bagShiftClick(backpackItem1)
boxSet("5 ")
boxFocus(true)
check(type(A.ChatEditFocused) == "function" and A.ChatEditFocused() == false,
  "N2: the quick-add box holding focus does not read as chat focus")
bagHandlerCalls = 0
bagShiftClick(backpackItem2)
check(bagHandlerCalls == 1 and boxText() == "5 " .. linkFor(2447),
  "N2: with the quick-add box focused the bag shift-click still appends to it (unchanged)")
boxSet("")
boxFocus(false)

-- ══ R3 — the resize grip, persistence, the floor and the scroll ═════════════
fresh()
TL.Slash("open")
f = W.frame
check(f:GetWidth() == 260, "R3: default width is the settled 260")
check(f:GetHeight() == 52 + 44 + 60, "R3: an empty unresized window is 52+44+60 tall (got "
  .. tostring(f:GetHeight()) .. ")")

local grip = W.grip
if type(grip) ~= "table" then
  check(false, "R3: the window carries an 18×18 resize grip (the base window has none)")
else
check(type(grip) == "table" and grip:GetWidth() == 18 and grip:GetHeight() == 18,
  "R3: the window carries an 18×18 resize grip")
check(grip.backdrop ~= nil and grip.backdrop.edgeFile == nil,
  "R3: the grip has NO square outline (no edgeFile)")
check(grip.backdropColor ~= nil and grip.backdropColor[4] == 0,
  "R3: the grip's hit box is invisible at rest")
check(grip:IsMouseEnabled(), "R3: the grip is mouse-enabled")
local gg = W.gripGlyph
check(type(gg) == "table", "R3: the grip carries its corner glyph")
check(gg:GetTexture() == T.WhispersMediaPath(T.whispersMedia.grip),
  "R3: the grip glyph is the shared Whispers grip mask (got " .. tostring(gg:GetTexture()) .. ")")
check(gg:GetDrawLayer() == "ARTWORK", "R3: the glyph draws on ARTWORK")
check(gg:IsShown() == false, "R3: the grip glyph is hidden at rest (hover-only)")
grip:GetScript("OnEnter")(grip)
check(gg:IsShown() == true, "R3: hovering the grip reveals the glyph")
grip:GetScript("OnLeave")(grip)
check(gg:IsShown() == false, "R3: leaving the grip hides the glyph again")
local sizingPoint = nil
f.StartSizing = function(self, point) sizingPoint = point end
grip:GetScript("OnMouseDown")(grip, "LeftButton")
check(sizingPoint == "BOTTOMRIGHT", "R3: the grip starts sizing the frame from BOTTOMRIGHT")
grip:GetScript("OnMouseDown")(grip, "RightButton")
check(sizingPoint == "BOTTOMRIGHT", "R3: a right-click on the grip starts no sizing")

-- default (never resized) window still follows its content, rows at full width
TL.Slash("add restock 20 Linen Cloth")
check(f:GetHeight() == 52 + 40 + 60 and f:GetWidth() == 260,
  "R3: an unresized window grows with its rows (got " .. tostring(f:GetHeight()) .. ")")
check(W.rows[1]:GetWidth() == 228, "R3: at the default width a row spans the inner 228 px (got "
  .. tostring(W.rows[1]:GetWidth()) .. ")")
check(W.scroll.max == 0, "R3: no scroll range while everything fits")

-- drag the grip bigger: the size lands in MightiePack_TownListDB
f:SetSize(360, 420)
grip:GetScript("OnMouseUp")(grip)
local saved = MightiePack_TownListDB.account.settings.window
check(type(saved) == "table" and saved.w == 360 and saved.h == 420,
  "R3: the resize persists to MightiePack_TownListDB.account.settings.window")
check(W.rows[1]:GetWidth() == 360 - 32,
  "R3: rows follow the wider frame (got " .. tostring(W.rows[1]:GetWidth()) .. ")")
check(W.addEdit:GetWidth() == 360 - 32 - 46 - 6,
  "R3: the quick-add box follows the wider frame")
check(C.Rect(W.addBtn).right == C.Rect(f).right - 16,
  "R3: the Add button sits on the inner column's right edge")

-- the rows do not auto-grow the window once the owner has set a size
TL.Slash("add 4 Peacebloom 4")
check(f:GetWidth() == 360 and f:GetHeight() == 420,
  "R3: a sized window keeps its size as rows are added")

-- drag below the floor: the frame settles on the floor, not the drag
grip:GetScript("OnMouseDown")(grip, "LeftButton")
f:SetSize(120, 90)
grip:GetScript("OnMouseUp")(grip)
check(f:GetWidth() == 220 and f:GetHeight() == 52 + 40 + 60,
  ("R3: the floor clamps the frame to 220 × 152 (got %.0f × %.0f)"):format(f:GetWidth(), f:GetHeight()))
check(saved.w == 220 and saved.h == 152, "R3: the clamped floor size is what persists")

-- at the floor with two rows the list overflows and scrolls inside the frame
check(not C.Overlaps(W.addEdit, W.addBtn), "R3: the quick-add box never collides with Add at the floor")
check(not C.Overlaps(W.scroll.frame, W.addEdit), "R3: the list never overlaps the quick-add row")
check(not C.Overlaps(W.scroll.frame, W.clearBtn), "R3: the list never overlaps Clear Done")
check(C.Rect(W.clearBtn).left >= C.Rect(f).left and C.Rect(W.clearBtn).right <= C.Rect(f).right,
  "R3: Clear Done stays inside the frame at the floor")
check(C.Rect(W.addBtn).right <= C.Rect(f).right - 16 + 0.01,
  "R3: Add stays inside the frame at the floor")
check(W.addEdit:GetWidth() == 220 - 32 - 46 - 6,
  "R3: the quick-add box is 136 wide at the floor (got " .. tostring(W.addEdit:GetWidth()) .. ")")
local viewH = 152 - 52 - 60
local contentH = 2 * 40
check(W.scroll.frame:GetHeight() == viewH, ("R3: the viewport is %d tall at the floor"):format(viewH))
check(W.scroll.child:GetHeight() == contentH, "R3: the scroll child is as tall as its rows")
check(W.scroll.max == contentH - viewH,
  ("R3: the scroll range is rows − viewport (%d, got %s)"):format(contentH - viewH, tostring(W.scroll.max)))
check(W.rows[1]:GetWidth() == 220 - 32 - T.size.scrollCueGutter,
  "R3: while scrolling, rows yield the cue's gutter")
check(W.scroll:GetOffset() == 0, "R3: the list opens at the top")
W.scroll:SetOffset(40)
check(W.scroll:GetOffset() == 40, "R3: the list scrolls by the wheel step")
W.scroll:SetOffset(999)
check(W.scroll:GetOffset() == contentH - viewH, "R3: the scroll offset clamps to the range")

-- the saved size survives a drag (SetWindowPos merges, never replaces)
f:ClearAllPoints()
f:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 40, -40)
f:GetScript("OnDragStop")(f)
check(saved.point == "TOPLEFT" and saved.w == 220 and saved.h == 152,
  "R3: a drag saves the position without dropping the saved size")

-- next session: the frame opens at the saved size (no resize this time)
grip:GetScript("OnMouseDown")(grip, "LeftButton")
f:SetSize(240, 160)
grip:GetScript("OnMouseUp")(grip)
local keepDB = MightiePack_TownListDB
fresh({ db = keepDB })
TL.Slash("open")
f = W.frame
check(f:GetWidth() == 240 and f:GetHeight() == 160,
  ("R3: the saved size is restored next session (got %.0f × %.0f)"):format(f:GetWidth(), f:GetHeight()))
check(W.scroll.max == 2 * 40 - (160 - 52 - 60),
  "R3: the restored frame scrolls its list from the first paint (got "
    .. tostring(W.scroll.max) .. ")")

-- an empty list resized small keeps the teaching state
fresh()
TL.Slash("open")
f = W.frame
W.grip:GetScript("OnMouseUp")(W.grip) -- nothing moved: default stays
check(W.message:IsShown() and txt(W.message) == "Your list is empty — add an item below.",
  "R3: the empty state still teaches (unchanged)")
end

-- ══ R4 — the header: × and [All] get real room ══════════════════════════════
fresh()
TL.Slash("open")
f = W.frame
check(not C.Overlaps(W.closeBtn, W.peekBtn),
  "R4: the × and [All] do not overlap at the default width (260)")
check(C.Rect(W.closeBtn).left >= C.Rect(W.peekBtn).right + 4 - 0.01,
  "R4: [All] sits at least 4 px left of the × (close "
    .. tostring(C.Rect(W.closeBtn).left) .. ", peek " .. tostring(C.Rect(W.peekBtn).right) .. ")")
check(C.Rect(W.closeBtn).left >= C.Rect(f).left and C.Rect(W.closeBtn).right <= C.Rect(f).right
  and C.Rect(W.peekBtn).left >= C.Rect(f).left and C.Rect(W.peekBtn).right <= C.Rect(f).right,
  "R4: both controls stay inside the frame")
check(C.Rect(W.closeBtn).bottom >= C.Rect(f).top - 52
  and C.Rect(W.peekBtn).bottom >= C.Rect(f).top - 52,
  "R4: both controls sit inside the header band")
local titleGapDefault = C.Rect(W.peekBtn).left - C.Rect(W.title).right
check(titleGapDefault > 0, "R4: [All] clears the title at the default width (gap "
  .. tostring(titleGapDefault) .. ")")
if type(W.grip) == "table" then W.grip:GetScript("OnMouseDown")(W.grip, "LeftButton") end
f:SetSize(120, 90)
if type(W.grip) == "table" then W.grip:GetScript("OnMouseUp")(W.grip) end
check(f:GetWidth() == 220, "R4: the floor width is 220 (setup)")
check(not C.Overlaps(W.closeBtn, W.peekBtn),
  "R4: the × and [All] do not overlap at the 220 px floor")
local titleGapFloor = C.Rect(W.peekBtn).left - C.Rect(W.title).right
check(titleGapFloor > 0, "R4: [All] clears the title at the 220 px floor (gap "
  .. tostring(titleGapFloor) .. ")")
check(C.Rect(W.closeBtn).left >= C.Rect(W.peekBtn).right + 4 - 0.01
  and C.Rect(W.peekBtn).bottom >= C.Rect(f).top - 52,
  "R4: the header layout holds at the floor too")

-- ══ R5 — the Settings tooltip teaches the how ═══════════════════════════════
local modulesSrc = readFile(root .. "/MightiePack/Modules.lua") or ""
local optionsSrc = readFile(root .. "/MightiePack/Options.lua") or ""
local notesLine = nil
for line in modulesSrc:gmatch("[^\r\n]+") do
  if line:find("notes = \"A shopping list that pops", 1, true) then notesLine = line end
end
check(notesLine ~= nil, "R5: the TownList module text is the one Modules.lua registers")
notesLine = notesLine or ""
for _, phrase in ipairs({
  "A shopping list that pops when you enter a rested zone",
  "Add with /shop — type a name, shift-click a link, drop an item on the window, or shift-click an item in your bags.",
}) do
  check(notesLine:find(phrase, 1, true) ~= nil,
    "R5: the TownList tooltip text carries: " .. phrase)
end
check(optionsSrc:find("tip(self, (def and def.title) or name, def and def.notes)", 1, true) ~= nil,
  "R5: the Settings MODULES row tooltip shows the module's notes (so the add line is what Jeremy reads)")

if failed == 0 then
  print("townlist_revisit_spec: ok (" .. checks .. " checks)")
else
  print(("townlist_revisit_spec: %d failure(s) out of %d checks"):format(failed, checks))
  os.exit(1)
end
