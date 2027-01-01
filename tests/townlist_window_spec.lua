-- tests/townlist_window_spec.lua — Card 2's window, driven on the fake client
-- (tests/support/wowclient.lua) with the real Theme.lua and the five TownList
-- files.
--
-- Pins:
--   W1  `/shop` opens the floating frame within the settled 240–270 px band;
--       the header carries the title, the count word, [All] and the × ;
--       an empty list says so and the message shows;
--   W2  rows: settled order, `5/20 need 15` / `3/10 buy 7` / `note`, the item
--       icon, the note marker, target-edit vs note-check controls, and the
--       window height follows the row count;
--   W3  the restock target edit: the Target button opens the box prefilled,
--       Enter commits through Engine.SetTarget, Escape cancels;
--   W4  the note check toggles done; [All] peeks the done row dimmed and the
--       default view hides it again;
--   W5  the quick-add box parses with the shared parser (Enter and Add),
--       refuses junk in words and keeps the text, and the hint follows the
--       box's text;
--   W6  InsertLink is hooked ONLY while the box has focus (routes the link
--       into the box, restored on blur — no global always-on hook);
--   W7  drag-and-drop adds the cursor's item and clears the cursor;
--   W8  row delete and Clear Done remove exactly what they say;
--   W9  dismiss × closes and latches the major zone (a doorway crossing does
--       not re-pop); the last item done shows "All caught up" and the window
--       stays open; an inn with nothing actionable stays silent;
--   W10 the module registration pins: Modules.lua registers TownList, the
--       TOC declares MightiePack_TownListDB and ships the five files in
--       order, Core.lua defaults it ON and routes `/mp shop`.
--   W11 audit R1 (the /shop-side close): `/shop close`, `/shop hide` and a
--       `/shop` toggle-off each clear the trigger's state.visible and latch
--       the major zone like the ×, so a new-zone rested edge pops the window
--       again (auto-open stays alive); the × path is unchanged. A window
--       opened by hand with `/shop` is mirrored into the trigger, so combat
--       start hides it and combat end gives it back; a bare W.Close() also
--       clears trigger.visible.
--
-- Run from the repo root:  lua5.1 tests/townlist_window_spec.lua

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
tinsert, tremove, tsort = table.insert, table.remove, table.sort
format = string.format
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end

-- ── The fake client the adapter reads ───────────────────────────────────────
local bags = {}          -- [slot] = { itemID = <n>, count = <n> } (bag 0 only)
local rested, zone = false, "Goldshire"
local inCombat, onTaxi = false, false
local cursorItem = nil   -- { itemID = <n> }
local cursorCleared = 0
local ITEMS = {
  [2589] = { name = "Linen Cloth", icon = "icon-2589" },
  [2447] = { name = "Peacebloom", icon = "icon-2447" },
  [9999] = { name = "Mystery Item", icon = "icon-9999" },
}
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
    return item.name, ("|cffffffff|Hitem:%d:0:0:0|h[%s]|h|r"):format(id, item.name)
  end,
  GetItemIconByID = function(id)
    local item = ITEMS[id]
    return item and item.icon or nil
  end,
}
C_Container = {
  GetContainerNumSlots = function(bag) return bag == 0 and 2 or 0 end,
  GetContainerItemInfo = function(bag, slot)
    if bag ~= 0 then return nil end
    local s = bags[slot]
    if not s then return nil end
    return { itemID = s.itemID, stackCount = s.count }
  end,
}
GetCursorInfo = function()
  if cursorItem then return "item", cursorItem.itemID end
  return nil
end
ClearCursor = function() cursorCleared = cursorCleared + 1 cursorItem = nil end
-- M-06 (Dec 29 2026): the adapter uses hooksecurefunc POST-HOOKS. The client's
-- own ChatEdit_InsertLink spy is the provider the hook wraps.
C.InstallPostHooks()
local clientInsertCalls = 0
ChatEdit_InsertLink = function(link) clientInsertCalls = clientInsertCalls + 1 return false end
local clientInsertRef = ChatEdit_InsertLink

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
check(type(T) == "table" and type(TL) == "table" and type(W) == "table",
  "the theme, the TownList runtime and the window load")
if type(W) ~= "table" then
  print("townlist_window_spec: could not load")
  os.exit(1)
end

local function txt(fs)
  if type(fs) ~= "table" then return nil end
  local ok, t = pcall(fs.GetText, fs)
  if ok then return t end
  return fs.text
end

local function collectTexts(frame, out)
  out = out or {}
  if type(frame) ~= "table" or type(frame.GetChildren) ~= "function" then return out end
  for _, kid in ipairs(frame:GetChildren()) do
    if type(kid) == "table" and type(kid.GetText) == "function" then
      local t = txt(kid)
      if type(t) == "string" and t ~= "" then out[#out + 1] = t end
    end
    collectTexts(kid, out)
  end
  return out
end
local function frameHasText(frame, needle)
  for _, t in ipairs(collectTexts(frame)) do
    if t:find(needle, 1, true) then return true end
  end
  return false
end
local function printedHas(needle)
  for _, line in ipairs(pkg.printed) do
    if tostring(line):find(needle, 1, true) then return true end
  end
  return false
end

-- ── W1: open on an empty list ───────────────────────────────────────────────
MightiePack_TownListDB = nil
bags = { [1] = { itemID = 2589, count = 5 }, [2] = { itemID = 2447, count = 3 } }
rested, zone = false, "Goldshire"
check(TL.Enable() == true, "the module enables")
TL.Slash("")
local f = W.frame
check(type(f) == "table", "bare /shop builds the frame")
check(W.IsShown() == true, "bare /shop opens the window")
do
  local width = f:GetWidth()
  check(width >= 240 and width <= 270,
    ("W1: the window is in the 240-270 px band (got %.0f)"):format(width))
end
check(f:GetName() == "MightiePackTownList", "W1: the frame carries the module's own name")
check(frameHasText(f, "TownList"), "W1: the header names the module")
check(txt(W.count) == "0 to do", "W1: the header count reads '0 to do' (got " .. tostring(txt(W.count)) .. ")")
check(type(W.peekBtn) == "table" and txt(W.peekBtn._label) == "[All]",
  "W1: the [All] peek toggle is in the header")
check(txt(W.closeBtn._label) == "x", "W1: the dismiss × is in the header")
check(W.message:IsShown() and txt(W.message) == "Your list is empty — add an item below.",
  "W1: an empty list says so in the body")
check(not W.rows[1]:IsShown(), "W1: no row is shown on an empty list")

-- ── W2: rows ────────────────────────────────────────────────────────────────
TL.Slash("add restock 20 Linen Cloth")
TL.Slash("add 10 |cffffffff|Hitem:2447:0:0:0|h[Peacebloom]|h|r")
TL.Slash("add buy flowers")
check(W.IsShown() == true, "W2: adding rows leaves the window open")
check(txt(W.count) == "3 to do", "W2: the header counts the three actionable rows (got "
  .. tostring(txt(W.count)) .. ")")
check(W.rows[1]:IsShown() and txt(W.rows[1].name) == "Linen Cloth",
  "W2: the restock row sorts first and is named")
check(txt(W.rows[1].qty) == "5/20 need 15",
  "W2: the restock quantity reads 5/20 need 15 (got " .. tostring(txt(W.rows[1].qty)) .. ")")
check(W.rows[1].iconTex:GetTexture() == "icon-2589", "W2: the row wears the item icon")
check(txt(W.rows[2].name) == "Peacebloom" and txt(W.rows[2].qty) == "3/10 buy 7",
  "W2: the oneoff row reads 3/10 buy 7 (got " .. tostring(txt(W.rows[2].qty)) .. ")")
check(txt(W.rows[3].name) == "buy flowers" and txt(W.rows[3].qty) == "note",
  "W2: the note row shows its text and the 'note' tag")
check(W.rows[3].noteMark:IsShown() and not W.rows[3].iconBox:IsShown(),
  "W2: a note row shows the marker instead of an icon")
check(W.rows[1].targetBtn:IsShown() and not W.rows[1].check:IsShown(),
  "W2: a restock row offers the target edit, not a note check")
check(not W.rows[2].targetBtn:IsShown() and not W.rows[2].check:IsShown(),
  "W2: a oneoff row offers neither (target edit is restock-only, Card-1 audit F1)")
check(W.rows[3].check:IsShown() and not W.rows[3].targetBtn:IsShown(),
  "W2: a note row offers the check, not a target edit")
check(not W.rows[4]:IsShown(), "W2: the pool's spare rows stay hidden")
check(math.abs(f:GetHeight() - (52 + 3 * 40 + 60)) < 0.01,
  ("W2: the window height follows the rows (got %.0f)"):format(f:GetHeight()))
check(printedHas("TownList: added Linen Cloth"), "W2: /shop add confirms in chat")
check(not W.message:IsShown(), "W2: the empty message hides once rows show")

-- ── W3: the restock target edit ─────────────────────────────────────────────
C.FireScript(W.rows[1].targetBtn, "OnClick")
check(W.rows[1].targetEdit:IsShown(), "W3: the Target button opens the edit box")
check(txt(W.rows[1].targetEdit) == "20", "W3: the box is prefilled with the target")
W.rows[1].targetEdit:SetText("30")
C.FireScript(W.rows[1].targetEdit, "OnEnterPressed")
check(not W.rows[1].targetEdit:IsShown(), "W3: Enter closes the edit box")
check(txt(W.rows[1].qty) == "5/30 need 25",
  "W3: the committed target redraws the row (got " .. tostring(txt(W.rows[1].qty)) .. ")")
C.FireScript(W.rows[1].targetBtn, "OnClick")
W.rows[1].targetEdit:SetText("999")
C.FireScript(W.rows[1].targetEdit, "OnEscapePressed")
check(not W.rows[1].targetEdit:IsShown() and txt(W.rows[1].qty) == "5/30 need 25",
  "W3: Escape cancels the edit and keeps the target")
-- the window is a second door into SetTarget: the parser's 1..9999 bound holds
pkg.printed = {}
C.FireScript(W.rows[1].targetBtn, "OnClick")
W.rows[1].targetEdit:SetText("50000")
C.FireScript(W.rows[1].targetEdit, "OnEnterPressed")
check(txt(W.rows[1].qty) == "5/30 need 25",
  "W3: an out-of-range target is refused (got " .. tostring(txt(W.rows[1].qty)) .. ")")
check(printedHas("between 1 and 9999"), "W3: the refusal says the bound in words")

-- ── W4: the note check + [All] peek ────────────────────────────────────────
W.rows[3].check:SetChecked(true)
C.FireScript(W.rows[3].check, "OnClick")
check(txt(W.count) == "2 to do", "W4: ticking the note drops it from the count (got "
  .. tostring(txt(W.count)) .. ")")
check(not W.rows[3]:IsShown(), "W4: the done note leaves the default list")
W.TogglePeek()
check(W.rows[3]:IsShown(), "W4: [All] peeks the done row")
check(W.rows[3]:GetAlpha() == T.alpha.disabled, "W4: the done row is dimmed")
check(txt(W.rows[3].qty) == "done", "W4: the done note reads done")
W.TogglePeek()
check(not W.rows[3]:IsShown(), "W4: toggling [All] back hides it again")

-- ── W5: the quick-add box ──────────────────────────────────────────────────
check(W.hint:IsShown(), "W5: the hint shows on an empty box")
W.addEdit:SetText("4 |cffffffff|Hitem:9999:0:0:0|h[Mystery Item]|h|r")
C.FireScript(W.addEdit, "OnTextChanged")
check(not W.hint:IsShown(), "W5: typing hides the hint")
C.FireScript(W.addEdit, "OnEnterPressed")
check(txt(W.addEdit) == "", "W5: Enter clears the box after a successful add")
check(txt(W.count) == "3 to do", "W5: the quick-add added an actionable row (got "
  .. tostring(txt(W.count)) .. ")")
local names = {}
for i = 1, 4 do
  if W.rows[i]:IsShown() then names[#names + 1] = txt(W.rows[i].name) end
end
check(table.concat(names, "|") == "Linen Cloth|Peacebloom|Mystery Item",
  "W5: the new oneoff sorts after the older oneoff (got " .. table.concat(names, "|") .. ")")
pkg.printed = {}
W.addEdit:SetText("20")
C.FireScript(W.addEdit, "OnEnterPressed")
check(printedHas("TownList: missing item name"), "W5: junk is refused in words")
check(txt(W.addEdit) == "20", "W5: a refused line keeps its text in the box")
W.addEdit:SetText("")
C.FireScript(W.addEdit, "OnTextChanged")
check(W.hint:IsShown(), "W5: the hint returns when the box is empty again")

-- ── W6: InsertLink post-hook armed only while focused (M-06) ───────────────
check(TL.Adapter.InsertHookActive() == false, "W6: no InsertLink hook while the box is unfocused")
check(rawget(_G, "ChatEdit_InsertLink") == clientInsertRef,
  "W6: the client's InsertLink provider is untouched at load")
C.FireScript(W.addEdit, "OnEditFocusGained")
check(TL.Adapter.InsertHookActive() == true, "W6: focusing the box arms the InsertLink post-hook")
check(type(rawget(_G, "ChatEdit_InsertLink")) == "function"
  and rawget(_G, "ChatEdit_InsertLink") ~= clientInsertRef,
  "W6: the client InsertLink is wrapped through hooksecurefunc")
local shiftLink = "|cffffffff|Hitem:2447:0:0:0|h[Peacebloom]|h|r"
local insertBefore = clientInsertCalls
local insertRet = ChatEdit_InsertLink(shiftLink)
check(insertRet == false, "W6: the provider's own return value passes straight back (post-hook)")
check(clientInsertCalls == insertBefore + 1, "W6: the client's own provider still ran")
check(txt(W.addEdit) == shiftLink, "W6: the link lands in the quick-add box (post-hook)")
C.FireScript(W.addEdit, "OnEditFocusLost")
check(TL.Adapter.InsertHookActive() == false, "W6: blur stands the InsertLink post-hook down")
W.addEdit:SetText("")
local afterBlur = clientInsertCalls
ChatEdit_InsertLink(shiftLink)
check(clientInsertCalls == afterBlur + 1 and txt(W.addEdit) == "",
  "W6: after blur the provider still runs and nothing lands in the unfocused box")

-- ── W7: drag-and-drop adds ─────────────────────────────────────────────────
cursorItem = { itemID = 2589 }
cursorCleared = 0
C.FireScript(W.addEdit, "OnReceiveDrag")
check(cursorCleared == 1, "W7: the drop clears the cursor")
check(txt(W.count) == "3 to do", "W7: the dropped already-held item latched done, count unchanged (got "
  .. tostring(txt(W.count)) .. ")")
W.TogglePeek()
local sawLinenDone = false
for i = 1, 6 do
  local row = W.rows[i]
  if row and row:IsShown() and txt(row.name) == "Linen Cloth" and txt(row.qty) == "5/1 done" then
    sawLinenDone = true
  end
end
check(sawLinenDone, "W7: the dropped Linen Cloth is a latched-done oneoff row (5/1 done)")
W.TogglePeek()
cursorItem = nil

-- ── W8: row delete + Clear Done ────────────────────────────────────────────
local before = #TL.BuildView(TL.Runtime().db, TL.Runtime().charKey, TL.Runtime().counts, { peek = true }).rows
C.FireScript(W.rows[2].del, "OnClick")
local afterDelete = #TL.BuildView(TL.Runtime().db, TL.Runtime().charKey, TL.Runtime().counts, { peek = true }).rows
check(afterDelete == before - 1, "W8: the row's × removes exactly that row")
check(txt(W.rows[2].name) == "Mystery Item", "W8: the rows below move up (got " .. tostring(txt(W.rows[2].name)) .. ")")
C.FireScript(W.clearBtn, "OnClick")
local afterClear = #TL.BuildView(TL.Runtime().db, TL.Runtime().charKey, TL.Runtime().counts, { peek = true }).rows
check(afterClear == afterDelete - 2, "W8: Clear Done removes the done oneoff and the done note ("
  .. tostring(afterDelete) .. " -> " .. tostring(afterClear) .. ")")
check(txt(W.count) == "2 to do", "W8: the restock + oneoff remain actionable (got "
  .. tostring(txt(W.count)) .. ")")

-- ── W9: dismiss latch, catch-up, silence ───────────────────────────────────
-- The trigger has to have seen the zone once before the dismiss (in game the
-- login / zone pass does that); otherwise the first Update reads the zone as
-- a change and clears the latch this leg is checking.
rested = false
TL.HandleEvent("PLAYER_ENTERING_WORLD", false, false)
C.FireScript(W.closeBtn, "OnClick")
check(W.IsShown() == false, "W9: the dismissed window hides")
check(TL.Runtime().trigger.dismissedZone == "Goldshire", "W9: dismiss latches the major zone")
rested = false
TL.HandleEvent("PLAYER_UPDATE_RESTING")
rested = true
check(TL.HandleEvent("PLAYER_UPDATE_RESTING") == "none" and not W.IsShown(),
  "W9: crossing back into the inn does not re-pop a dismissed list")

-- the last item done: "All caught up", the window stays open
MightiePack_TownListDB = nil
TL.runtime = nil
W.Close()
bags = { [1] = { itemID = 2589, count = 5 } }
rested, zone = true, "Goldshire"
TL.Enable()
TL.Slash("add 5 |cffffffff|Hitem:2589:0:0:0|h[Linen Cloth]|h|r")
check(printedHas("already have"), "W9: adding an already-held oneoff says so")
TL.Slash("")
check(W.IsShown() == true, "W9: the window is open on the caught-up list")
check(txt(W.count) == "All caught up", "W9: the header says 'All caught up' (got "
  .. tostring(txt(W.count)) .. ")")
check(W.message:IsShown() and txt(W.message) == "All caught up",
  "W9: the body shows 'All caught up'")
check(not W.rows[1]:IsShown(), "W9: no row shows on the caught-up list")
check(W.IsShown() == true, "W9: the window stays open (no snap-shut)")

-- an inn with nothing actionable stays silent; something actionable pops
TL.runtime = nil
W.Close()
rested = false
TL.Enable()
rested = true
check(TL.HandleEvent("PLAYER_UPDATE_RESTING") == "none" and not W.IsShown(),
  "W9: an inn with nothing actionable stays silent")
TL.Slash("add 10 |cffffffff|Hitem:2589:0:0:0|h[Linen Cloth]|h|r")
rested = false
TL.HandleEvent("PLAYER_UPDATE_RESTING")
rested = true
check(TL.HandleEvent("PLAYER_UPDATE_RESTING") == "show" and W.IsShown() == true,
  "W9: the inn pops when something is actionable")

-- ── W11: audit R1 — the /shop-side close + the manual open ─────────────────
-- The trigger machine tracks state.visible: a close that skipped it left
-- auto-open dead for the session, and a hand-opened window combat could not
-- hide. Driven on the real Core + Window against the fake client (the same
-- sequences Ruth's probe ran: B, C, D, F, with the × as the control, A).
local function freshTownList(opts)
  opts = opts or {}
  MightiePack_TownListDB = nil
  TL.runtime = nil
  W.Close()
  bags = opts.bags or { [1] = { itemID = 2589, count = 5 } }
  rested, zone, inCombat, onTaxi = opts.rested or false, opts.zone or "Goldshire", false, false
  TL.Enable()
  TL.Slash("add restock 20 Linen Cloth")
  TL.HandleEvent("PLAYER_ENTERING_WORLD", false, false) -- the trigger sees the zone
end

local function trig() return TL.Runtime().trigger end

-- leave the inn and come back in `newZone` (nil: the same zone): the rested
-- edge, with ZONE_CHANGED first when the zone really changes
local function restedEdge(newZone)
  if newZone then
    zone = newZone
    TL.HandleEvent("ZONE_CHANGED")
  end
  rested = false
  TL.HandleEvent("PLAYER_UPDATE_RESTING")
  rested = true
  return TL.HandleEvent("PLAYER_UPDATE_RESTING")
end

local function sameZoneEdge()
  rested = false
  TL.HandleEvent("PLAYER_UPDATE_RESTING")
  rested = true
  return TL.HandleEvent("PLAYER_UPDATE_RESTING")
end

freshTownList({ zone = "Goldshire" })
check(W.IsShown() == false and trig().visible == false,
  "W11: a fresh list is down and the trigger agrees")
check(restedEdge() == "show" and W.IsShown() == true,
  "W11: the rested edge pops the window (setup)")
check(trig().visible == true, "W11: the trigger knows the popped window is up")

-- B: /shop close
TL.Slash("close")
check(W.IsShown() == false, "W11: /shop close hides the window")
check(trig().visible == false, "W11: /shop close clears trigger.visible (audit R1, B2)")
check(trig().dismissedZone == "Goldshire",
  "W11: /shop close latches the major zone, same as the ×")
check(sameZoneEdge() == "none" and not W.IsShown(),
  "W11: the closed list stays closed in the same zone (latched)")
check(restedEdge("Stormwind") == "show" and W.IsShown() == true,
  "W11: after /shop close a new-zone rested edge pops the window again (B3)")

-- B2: /shop hide
TL.Slash("hide")
check(W.IsShown() == false and trig().visible == false,
  "W11: /shop hide clears trigger.visible too")
check(trig().dismissedZone == "Stormwind", "W11: /shop hide latches the zone like the ×")
check(restedEdge("Ironforge") == "show" and W.IsShown() == true,
  "W11: after /shop hide a new-zone rested edge pops the window again")

-- C: bare /shop toggle-off
check(trig().visible == true, "W11: the trigger agrees the window is up before the toggle")
TL.Slash("")
check(W.IsShown() == false, "W11: /shop toggle closes the open window (C1)")
check(trig().visible == false, "W11: the /shop toggle-off clears trigger.visible (C1)")
check(trig().dismissedZone == "Ironforge", "W11: the /shop toggle-off latches the zone like the ×")
check(restedEdge("Darnassus") == "show" and W.IsShown() == true,
  "W11: after a /shop toggle-off a new-zone rested edge pops the window again (C2)")

-- A: the × control path is unchanged
C.FireScript(W.closeBtn, "OnClick")
check(W.IsShown() == false and trig().visible == false
  and trig().dismissedZone == "Darnassus",
  "W11: the × still dismisses, clears and latches (control, A2)")
check(sameZoneEdge() == "none" and not W.IsShown(),
  "W11: the same-zone rested edge stays latched after the ×")
check(restedEdge("The Exodar") == "show" and W.IsShown() == true,
  "W11: the next new-zone rested edge pops again after the × (A3)")

-- D: a window opened by hand with /shop is visible to the trigger machine
freshTownList({ zone = "Westfall" })
check(W.IsShown() == false, "W11: nothing pops out in the field")
TL.Slash("open")
check(W.IsShown() == true and trig().visible == true,
  "W11: a manual /shop open is mirrored into the trigger (audit R1, D1)")
inCombat = true
check(TL.HandleEvent("PLAYER_REGEN_DISABLED") == "hide" and W.IsShown() == false,
  "W11: combat start hides the manually-opened window (audit R1, D1)")
check(trig().dismissedZone == nil, "W11: combat's hide latches nothing")
inCombat = false
check(TL.HandleEvent("PLAYER_REGEN_ENABLED") == "show" and W.IsShown() == true,
  "W11: combat end gives the manually-opened window back (out of a rested zone)")
check(trig().visible == true, "W11: the restored window is mirrored into the trigger again")

-- a /shop toggle-open is mirrored too, and its toggle-off is a latched user close
TL.Slash("")
check(W.IsShown() == false and trig().visible == false,
  "W11: /shop toggle-off clears trigger.visible")
check(trig().dismissedZone == "Westfall", "W11: the /shop toggle-off latches the zone")
TL.Slash("")
check(W.IsShown() == true and trig().visible == true,
  "W11: a /shop toggle-open is mirrored into the trigger")

-- F: a bare W.Close() takes the trigger's copy down with the frame
freshTownList({ zone = "Silverpine" })
check(restedEdge() == "show" and W.IsShown() == true and trig().visible == true,
  "W11: the trigger popped the window (F setup)")
W.Close()
check(W.IsShown() == false and trig().visible == false,
  "W11: a bare W.Close() clears trigger.visible (audit R1, F1)")
check(restedEdge("Redridge") == "show" and W.IsShown() == true,
  "W11: after a bare W.Close() a new-zone rested edge pops the window again")

-- a dismissed window is not resurrected by a combat cycle (the flag clears on
-- Dismiss; combat only gives back a window it hid)
C.FireScript(W.closeBtn, "OnClick")
check(W.IsShown() == false and trig().dismissedZone == "Redridge",
  "W11: the × dismisses again (setup)")
inCombat = true
check(TL.HandleEvent("PLAYER_REGEN_DISABLED") == "none" and W.IsShown() == false,
  "W11: combat opens nothing on its own")
inCombat = false
check(TL.HandleEvent("PLAYER_REGEN_ENABLED") == "none" and W.IsShown() == false,
  "W11: a dismissed window is not resurrected when combat ends")

-- ── W10: module registration pins ──────────────────────────────────────────
local toc = readFile(root .. "/MightiePack/MightiePack.toc") or ""
local savedVars = toc:match("## SavedVariables: ([^\r\n]+)") or ""
check(savedVars:find("MightiePack_TownListDB", 1, true) ~= nil,
  "W10: the TOC declares MightiePack_TownListDB")
local order = {
  "Modules/TownList/TownList_Parse.lua",
  "Modules/TownList/TownList_Engine.lua",
  "Modules/TownList/TownList_Adapter.lua",
  "Modules/TownList/TownList_Core.lua",
  "Modules/TownList/TownList_Window.lua",
}
local tocLines = {}
for line in toc:gmatch("[^\r\n]+") do
  local t = line:match("^%s*(.-)%s*$")
  if t ~= "" and not t:match("^#") then tocLines[#tocLines + 1] = t end
end
local at = 0
for i, line in ipairs(tocLines) do
  if line == order[1] then at = i end
end
check(at > 0, "W10: the TOC ships the TownList block")
for i, entry in ipairs(order) do
  check(tocLines[at + i - 1] == entry, "W10: " .. entry .. " loads in position " .. tostring(i))
end
local modulesSrc = readFile(root .. "/MightiePack/Modules.lua") or ""
check(modulesSrc:find('RegisterModule("TownList"', 1, true) ~= nil,
  "W10: Modules.lua registers the TownList module")
local whispersAt = modulesSrc:find('RegisterModule("Whispers"', 1, true) or 0
local townAt = modulesSrc:find('RegisterModule("TownList"', 1, true) or 0
check(townAt > whispersAt, "W10: TownList registers after the existing modules")
local coreSrc = readFile(root .. "/MightiePack/Core.lua") or ""
check(coreSrc:find("TownList = true", 1, true) ~= nil,
  "W10: Core.lua's moduleDefaults sets TownList ON")
check(coreSrc:find('first == "shop"', 1, true) ~= nil
  and coreSrc:find("pkg.TownList.HandleSlash(rest)", 1, true) ~= nil,
  "W10: Core.lua routes /mp shop to the module's handler")
check(coreSrc:find('{ aliases = { "/shop" }, window = "townlist"', 1, true) ~= nil,
  "W10: the /shop alias is in the pack's slash inventory")

-- ── B4-41 / B4-43: dynamic rows >10, single active edit, blur, combat SetFocus/StartSizing ──
do
  MightiePack_TownListDB = nil
  TL.runtime = nil
  W.Close()
  bags = {}
  rested, zone, inCombat, onTaxi = false, "Goldshire", false, false
  TL.Enable()
  for i = 1, 12 do
    TL.Slash("add restock " .. i .. " Item" .. string.char(64 + i))
  end
  TL.Slash("open")
  check(#W.rows >= 12 and W.rows[12]:IsShown() == true,
    "B4-41: row pool grows past 10 rows dynamically")
  check(txt(W.count) == "12 to do",
    "B4-41: header count has no (+N more) truncation (got " .. tostring(txt(W.count)) .. ")")

  -- Switching active target edit closes the previous row, and blur closes the active one
  C.FireScript(W.rows[1].targetBtn, "OnClick")
  check(W.rows[1].targetEdit:IsShown() == true, "B4-41 setup: row 1 targetEdit open")
  C.FireScript(W.rows[2].targetBtn, "OnClick")
  check(W.rows[1].targetEdit:IsShown() == false and W.rows[2].targetEdit:IsShown() == true,
    "B4-41: opening row 2 targetEdit closes row 1 targetEdit")
  C.FireScript(W.rows[2].targetEdit, "OnEditFocusLost")
  check(W.rows[2].targetEdit:IsShown() == false,
    "B4-41: OnEditFocusLost closes active targetEdit")

  -- Combat blocks SetFocus on PrefillAdd / beginTargetEdit and StartSizing on grip
  local focusCalls, sizingCalls = 0, 0
  local origSetFocus = W.addEdit.SetFocus
  W.addEdit.SetFocus = function(self) focusCalls = focusCalls + 1 return origSetFocus(self) end
  local origStartSizing = W.frame.StartSizing
  W.frame.StartSizing = function() sizingCalls = sizingCalls + 1 end
  inCombat = true
  W.PrefillAdd("|cffffffff|Hitem:2589:0:0:0|h[Linen Cloth]|h|r")
  check(focusCalls == 0, "B4-41: PrefillAdd does not call SetFocus in combat")
  C.FireScript(W.grip, "OnMouseDown", "LeftButton")
  check(sizingCalls == 0, "B4-43: grip OnMouseDown does not call StartSizing in combat")
  inCombat = false
  W.addEdit.SetFocus = origSetFocus
  W.frame.StartSizing = origStartSizing

  -- Bare OnMouseUp without OnMouseDown does not persist window size
  local origSetSize = TL.SetWindowSize
  local saveCalls = 0
  TL.SetWindowSize = function(...) saveCalls = saveCalls + 1 return origSetSize(...) end
  C.FireScript(W.grip, "OnMouseUp")
  TL.SetWindowSize = origSetSize
  check(saveCalls == 0, "B4-43: bare grip OnMouseUp without drag start does not call SetWindowSize")
end

if failed == 0 then
  print("townlist_window_spec: ok (" .. checks .. " checks)")
else
  print(("townlist_window_spec: %d failure(s) out of %d checks"):format(failed, checks))
  os.exit(1)
end
