-- MightiePack / Modules / TownList / TownList_Window.lua
--
-- The TownList window: its own small floating frame (not a tab in the pack
-- window), OnTheGrind's shape — ~260 px wide, built from Theme.lua tokens and
-- kit primitives only (no inline colours or texture paths;
-- tests/theme_tokens_spec.lua lists this file).
--
--   header   title, the actionable count, the [All] peek toggle, dismiss ×
--   rows     restock shortfalls → oneoffs → notes → done dimmed (Engine.Rows'
--            settled order); each row: icon, name, `5/20 need 15` /
--            `3/10 buy 7`, delete ×, restock target edit, note check
--   footer   quick-add box (the shared parser; InsertLink is hooked only while
--            the box is focused; drag-and-drop adds) + Clear Done
--   message  "All caught up" when the last item is done in town — the window
--            stays open (no snap-shut); an empty list says so
--
-- The window never decides rules: Core's BuildView is the state, this file
-- only draws it and forwards clicks to pkg.TownList (Core).

local _, pkg = ...

local T = pkg.Theme
if type(T) ~= "table" then
  error("MightiePack/Modules/TownList/TownList_Window.lua needs MightiePack/Theme.lua loaded first", 0)
end

local TL = pkg.TownList
if type(TL) ~= "table" then
  error("MightiePack/Modules/TownList/TownList_Window.lua needs Modules/TownList/TownList_Core.lua loaded first", 0)
end

local W = {}
TL.Window = W

local function call(obj, name, ...)
  if type(obj) ~= "table" or type(obj[name]) ~= "function" then return false end
  local ok, r = pcall(obj[name], obj, ...)
  return ok, r
end

local PAD = T.space.md
local WIDTH = 260          -- the settled band: ~240–270 px
local HEADER_H = 52
local ROW_H = 40
local ROW_BODY_H = 36
local FOOTER_H = 60        -- Clear Done row + quick-add row + bottom pad
local MESSAGE_H = 44
local MAX_ROWS = 10
local ICON = 24
local ICON_GAP = 8
local TEXT_X = ICON + ICON_GAP
local CONTENT_W = WIDTH - PAD * 2

local function setText(fs, text)
  if type(fs) == "table" then call(fs, "SetText", text or "") end
end

local function hideTooltip()
  local tip = rawget(_G, "GameTooltip")
  if type(tip) == "table" and type(tip.Hide) == "function" then
    pcall(tip.Hide, tip)
  end
end

local function adapter()
  local tl = pkg.TownList
  return type(tl) == "table" and tl.Adapter or nil
end

--- The trigger machine's state once the runtime exists (nil before Enable).
--- The window owns the frame, so it tells the machine whenever the frame goes
--- up or down: Trigger.Update reads state.visible for both the auto-pop and
--- combat's auto-hide, so a window opened by hand with /shop must be visible
--- to it and every close must clear it (Ruth's Card-2 audit R1).
local function triggerState()
  local tl = pkg.TownList
  local rt = type(tl) == "table" and type(tl.Runtime) == "function" and tl.Runtime() or nil
  if type(rt) ~= "table" or type(rt.trigger) ~= "table" then return nil end
  return rt.trigger
end

-- ── A single-line edit box (the kit's T.EditBox is multiline by design) ──────

local function newEdit(parent, opts)
  opts = opts or {}
  local edit = T.NewFrame("EditBox", opts.name, parent)
  if type(edit) ~= "table" then return nil end
  local applied = false
  if type(edit.SetFontObject) == "function" then
    for _, fontName in ipairs({ "ChatFontNormal", "GameFontHighlight", "GameFontNormal" }) do
      local font = rawget(_G, fontName)
      if font ~= nil and pcall(edit.SetFontObject, edit, font) then
        applied = true
        break
      end
    end
  end
  if not applied then
    if not T.SetFont(edit, T.size.editFont, "") and type(edit.SetFont) == "function" then
      pcall(edit.SetFont, edit, "Fonts\\FRIZQT__.TTF", T.size.editFont, "")
    end
  end
  if type(edit.EnableMouse) == "function" then pcall(edit.EnableMouse, edit, true) end
  if type(edit.EnableKeyboard) == "function" then pcall(edit.EnableKeyboard, edit, true) end
  if type(edit.SetAutoFocus) == "function" then pcall(edit.SetAutoFocus, edit, false) end
  if type(edit.SetMultiLine) == "function" then pcall(edit.SetMultiLine, edit, false) end
  if type(edit.SetTextInsets) == "function" then
    pcall(edit.SetTextInsets, edit, T.size.editInset, T.size.editInset,
      T.size.editInset, T.size.editInset)
  end
  if type(edit.SetTextColor) == "function" then
    local r, g, b, a = T.R("text")
    pcall(edit.SetTextColor, edit, r, g, b, a)
  end
  return edit
end

-- ── Row parts ───────────────────────────────────────────────────────────────

local function paintPeek()
  local btn = W.peekBtn
  if type(btn) == "table" and type(btn._label) == "table" then
    local r, g, b, a = T.R(W._peek and "accent" or "textMuted")
    call(btn._label, "SetTextColor", r, g, b, a)
  end
end

local function beginTargetEdit(row)
  local edit = row and row.targetEdit
  if type(edit) ~= "table" or not row._id then return end
  row._editing = row._id
  call(edit, "Show")
  if type(row.qty) == "table" then call(row.qty, "Hide") end
  call(edit, "SetText", tostring(row._target or ""))
  call(edit, "SetFocus")
end

local function endTargetEdit(row, commit)
  local edit = row and row.targetEdit
  if type(edit) ~= "table" then return end
  row._editing = nil
  call(edit, "Hide")
  if type(row.qty) == "table" then call(row.qty, "Show") end
  if not commit or not row._id then return end
  local tl = pkg.TownList
  if type(tl) ~= "table" or type(tl.SetTarget) ~= "function" then return end
  local ok, text = call(edit, "GetText")
  local entry, err = tl.SetTarget(row._id, tonumber(ok and text or ""))
  if not entry and err and type(pkg.Print) == "function" then
    pkg.Print("TownList: " .. tostring(err))
  end
end

local function buildRow(f, index)
  local row = T.NewFrame("Frame", nil, f)
  if type(row) ~= "table" then return nil end
  call(row, "SetSize", CONTENT_W, ROW_BODY_H)
  call(row, "SetPoint", "TOPLEFT", f, "TOPLEFT", PAD, -(HEADER_H + (index - 1) * ROW_H))
  call(row, "EnableMouse", true)

  local box, iconTex = T.IconFrame(row, nil, ICON)
  if type(box) == "table" then
    call(box, "ClearAllPoints")
    call(box, "SetPoint", "LEFT", row, "LEFT", 0, 0)
  end
  row.iconBox = box
  row.iconTex = iconTex

  row.noteMark = T.Diamond(row, "accentDim", 8)
  if type(row.noteMark) == "table" then
    call(row.noteMark, "SetPoint", "LEFT", row, "LEFT", 8, 0)
  end

  row.name = T.Text(row, "body", "text", "")
  if type(row.name) == "table" then
    call(row.name, "SetPoint", "TOPLEFT", row, "TOPLEFT", TEXT_X, -2)
    call(row.name, "SetWidth", CONTENT_W - TEXT_X - 22)
    call(row.name, "SetJustifyH", "LEFT")
    call(row.name, "SetWordWrap", false)
  end
  row.qty = T.Text(row, "small", "textMuted", "")
  if type(row.qty) == "table" then
    call(row.qty, "SetPoint", "BOTTOMLEFT", row, "BOTTOMLEFT", TEXT_X, 3)
    call(row.qty, "SetJustifyH", "LEFT")
    call(row.qty, "SetWordWrap", false)
  end

  row.del = T.Button(row, "x", {
    font = "small",
    onClick = function()
      local tl = pkg.TownList
      if type(tl) == "table" and type(tl.Remove) == "function" and row._id then
        tl.Remove(row._id)
      end
    end,
    onEnter = function(self) T.Tooltip(self, "Delete", "Remove this row from the list.") end,
    onLeave = hideTooltip,
  })
  if type(row.del) == "table" then
    call(row.del, "SetSize", 18, 18)
    call(row.del, "SetPoint", "RIGHT", row, "RIGHT", 0, 0)
  end

  row.targetBtn = T.Button(row, "Target", {
    font = "small",
    onClick = function() beginTargetEdit(row) end,
    onEnter = function(self)
      T.Tooltip(self, "Keep at least", "Edit the restock target — the total you want to keep in your bags.")
    end,
    onLeave = hideTooltip,
  })
  if type(row.targetBtn) == "table" then
    call(row.targetBtn, "SetSize", 46, 18)
    call(row.targetBtn, "SetPoint", "RIGHT", row.del or row, "LEFT", -4, 0)
  end

  row.targetEdit = newEdit(row)
  if type(row.targetEdit) == "table" then
    call(row.targetEdit, "SetSize", 60, 16)
    call(row.targetEdit, "SetPoint", "BOTTOMLEFT", row, "BOTTOMLEFT", TEXT_X, 1)
    call(row.targetEdit, "SetScript", "OnEnterPressed", function() endTargetEdit(row, true) end)
    call(row.targetEdit, "SetScript", "OnEscapePressed", function() endTargetEdit(row, false) end)
    call(row.targetEdit, "Hide")
  end

  row.check = T.Checkbox(row, {
    onClick = function(self, checked)
      local tl = pkg.TownList
      if type(tl) == "table" and type(tl.SetNoteDone) == "function" and row._id then
        tl.SetNoteDone(row._id, checked)
      end
    end,
    onEnter = function(self) T.Tooltip(self, "Done", "Tick the note off the list.") end,
    onLeave = hideTooltip,
  })
  if type(row.check) == "table" then
    call(row.check, "ClearAllPoints")
    call(row.check, "SetPoint", "RIGHT", row.del or row, "LEFT", -20, 0)
  end

  call(row, "SetScript", "OnEnter", function(self)
    local tip = rawget(_G, "GameTooltip")
    if type(tip) == "table" and type(self._link) == "string" and self._link ~= ""
      and type(tip.SetHyperlink) == "function" then
      pcall(tip.SetOwner, tip, self, "ANCHOR_RIGHT")
      pcall(tip.SetHyperlink, tip, self._link)
      if type(tip.Show) == "function" then pcall(tip.Show, tip) end
    end
  end)
  call(row, "SetScript", "OnLeave", hideTooltip)
  call(row, "Hide")
  return row
end

-- ── Build ───────────────────────────────────────────────────────────────────

local function buildHeader(f)
  W.title = T.Text(f, "display", "hearthCream", "TownList")
  if type(W.title) == "table" then
    T.HeadingFont(W.title)
    call(W.title, "SetPoint", "TOPLEFT", f, "TOPLEFT", PAD, -PAD)
  end

  W.closeBtn = T.Button(f, "x", {
    font = "small",
    onClick = function()
      local tl = pkg.TownList
      if type(tl) == "table" and type(tl.Dismiss) == "function" then
        tl.Dismiss()
      else
        W.Close()
      end
    end,
    onEnter = function(self)
      T.Tooltip(self, "Dismiss", "Close the list for this zone — it will not re-open here.")
    end,
    onLeave = hideTooltip,
  })
  if type(W.closeBtn) == "table" then
    call(W.closeBtn, "SetSize", 22, 22)
    call(W.closeBtn, "SetPoint", "TOPRIGHT", f, "TOPRIGHT", -PAD, -PAD)
  end

  W.count = T.Text(f, "small", "textMuted", "")
  if type(W.count) == "table" then
    call(W.count, "SetPoint", "TOPLEFT", f, "TOPLEFT", PAD, -(PAD + 22))
    call(W.count, "SetJustifyH", "LEFT")
  end

  W.peekBtn = T.Button(f, "[All]", {
    font = "small",
    onClick = function() W.TogglePeek() end,
    onEnter = function(self)
      T.Tooltip(self, "Show all", "Peek at the done rows too (dimmed). [All] shows everything on the list.")
    end,
    onLeave = hideTooltip,
  })
  if type(W.peekBtn) == "table" then
    call(W.peekBtn, "SetSize", 44, 18)
    call(W.peekBtn, "SetPoint", "TOPRIGHT", f, "TOPRIGHT", -PAD, -(PAD + 16))
  end

  W.message = T.Text(f, "body", "hearthCream", "")
  if type(W.message) == "table" then
    call(W.message, "SetPoint", "TOPLEFT", f, "TOPLEFT", PAD, -(HEADER_H + 14))
    call(W.message, "SetJustifyH", "LEFT")
    call(W.message, "Hide")
  end
end

local function buildFooter(f)
  W.clearBtn = T.Button(f, "Clear Done", {
    font = "small",
    onClick = function()
      local tl = pkg.TownList
      if type(tl) == "table" and type(tl.ClearDone) == "function" then
        tl.ClearDone()
      end
    end,
    onEnter = function(self)
      T.Tooltip(self, "Clear Done", "Remove every done one-off and note row.")
    end,
    onLeave = hideTooltip,
  })
  if type(W.clearBtn) == "table" then
    call(W.clearBtn, "SetSize", 84, 20)
    call(W.clearBtn, "SetPoint", "BOTTOMLEFT", f, "BOTTOMLEFT", PAD, 8)
  end

  local addBtn = T.Button(f, "Add", {
    font = "small",
    onClick = function() W.SubmitAdd() end,
    onEnter = function(self)
      T.Tooltip(self, "Add", "Add the line to the list (Enter in the box does the same).")
    end,
    onLeave = hideTooltip,
  })
  if type(addBtn) == "table" then
    call(addBtn, "SetSize", 46, 22)
    call(addBtn, "SetPoint", "BOTTOMLEFT", f, "BOTTOMLEFT", PAD + CONTENT_W - 46, 34)
  end

  W.addEdit = newEdit(f)
  if type(W.addEdit) == "table" then
    call(W.addEdit, "SetSize", CONTENT_W - 46 - 6, 22)
    call(W.addEdit, "SetPoint", "BOTTOMLEFT", f, "BOTTOMLEFT", PAD, 34)

    W.hint = T.Text(W.addEdit, "small", "textDim", "Add item, qty, or note…")
    if type(W.hint) == "table" then
      call(W.hint, "SetPoint", "LEFT", W.addEdit, "LEFT", T.size.editInset, 0)
    end

    call(W.addEdit, "SetScript", "OnEnterPressed", function() W.SubmitAdd() end)
    call(W.addEdit, "SetScript", "OnEscapePressed", function(self)
      call(self, "ClearFocus")
    end)
    call(W.addEdit, "SetScript", "OnTextChanged", function(self)
      local ok, text = call(self, "GetText")
      if type(W.hint) == "table" then
        if tostring(ok and text or "") == "" then
          call(W.hint, "Show")
        else
          call(W.hint, "Hide")
        end
      end
    end)
    call(W.addEdit, "SetScript", "OnReceiveDrag", function() W.AcceptCursorDrop() end)
    -- Shift-click an item: the InsertLink hook lives only while this box has
    -- focus (added here, removed on blur — never a global always-on hook).
    call(W.addEdit, "SetScript", "OnEditFocusGained", function(self)
      local a = adapter()
      if type(a) == "table" and type(a.HookInsertLink) == "function" then
        a.HookInsertLink(function(link)
          if type(link) ~= "string" or link == "" then return false end
          local ok, cur = call(self, "GetText")
          cur = ok and tostring(cur or "") or ""
          if cur ~= "" and cur:sub(-1) ~= " " then cur = cur .. " " end
          call(self, "SetText", cur .. link)
          call(self, "SetFocus")
          return true
        end)
      end
    end)
    call(W.addEdit, "SetScript", "OnEditFocusLost", function()
      local a = adapter()
      if type(a) == "table" and type(a.UnhookInsertLink) == "function" then
        a.UnhookInsertLink()
      end
    end)
  end
end

-- ── Refresh (draw the view Core.BuildView returns) ──────────────────────────

local function applyRows(view)
  for i = 1, MAX_ROWS do
    local row = W.rows[i]
    local rv = view.rows[i]
    if type(row) == "table" then
      if rv then
        row._id = rv.id
        row._kind = rv.kind
        row._link = rv.link
        row._target = rv.target
        call(row, "Show")
        setText(row.name, rv.name)
        setText(row.qty, rv.qtyText or "")
        if rv.kind == "note" then
          if type(row.iconBox) == "table" then call(row.iconBox, "Hide") end
          if type(row.noteMark) == "table" then call(row.noteMark, "Show") end
        else
          if type(row.iconBox) == "table" then call(row.iconBox, "Show") end
          if type(row.noteMark) == "table" then call(row.noteMark, "Hide") end
          local a = adapter()
          local icon = (rv.itemID and type(a) == "table" and type(a.ItemIcon) == "function")
            and a.ItemIcon(rv.itemID) or nil
          if icon and type(row.iconTex) == "table" then
            call(row.iconTex, "SetTexture", icon)
          end
        end
        call(row, "SetAlpha", rv.dim and T.alpha.disabled or 1)
        if type(row.targetBtn) == "table" then
          if rv.canEditTarget then call(row.targetBtn, "Show") else call(row.targetBtn, "Hide") end
        end
        if type(row.check) == "table" then
          if rv.canCheck then
            call(row.check, "SetChecked", rv.dim and true or false)
            call(row.check, "Show")
          else
            call(row.check, "Hide")
          end
        end
        if row._editing == rv.id then
          if type(row.targetEdit) == "table" then call(row.targetEdit, "Show") end
          if type(row.qty) == "table" then call(row.qty, "Hide") end
        else
          if type(row.targetEdit) == "table" then call(row.targetEdit, "Hide") end
          if type(row.qty) == "table" then call(row.qty, "Show") end
        end
      else
        call(row, "Hide")
        row._id = nil
        row._editing = nil
        if type(row.targetEdit) == "table" then call(row.targetEdit, "Hide") end
      end
    end
  end
end

--- Redraws from the runtime's current db / counts. Never opens or closes the
--- frame (Core owns show/hide).
function W.Refresh()
  local f = W.frame
  if type(f) ~= "table" then return end
  local tl = pkg.TownList
  local rt = type(tl) == "table" and tl.Runtime and tl.Runtime() or nil
  if type(rt) ~= "table" then return end
  local view = tl.BuildView(rt.db, rt.charKey, rt.counts or {}, { peek = W._peek })
  local countText = view.countText or ""
  if #view.rows > MAX_ROWS then
    countText = countText .. (" (+%d more)"):format(#view.rows - MAX_ROWS)
  end
  setText(W.count, countText)
  paintPeek()
  applyRows(view)
  if type(W.message) == "table" then
    if view.message and #view.rows == 0 then
      setText(W.message, view.message)
      call(W.message, "Show")
    else
      call(W.message, "Hide")
    end
  end
  local shown = math.min(#view.rows, MAX_ROWS)
  local bodyH = shown > 0 and (shown * ROW_H) or MESSAGE_H
  call(f, "SetHeight", HEADER_H + bodyH + FOOTER_H)
end

-- ── Public actions ──────────────────────────────────────────────────────────

--- Quick-add: parse the box's text with the engine's parser and add it.
function W.SubmitAdd()
  local edit = W.addEdit
  if type(edit) ~= "table" then return false end
  local ok, text = call(edit, "GetText")
  local trimmed = tostring(ok and text or ""):match("^%s*(.-)%s*$") or ""
  if trimmed == "" then return false end
  local tl = pkg.TownList
  if type(tl) ~= "table" or type(tl.AddFromText) ~= "function" then return false end
  local result = tl.AddFromText(trimmed)
  if result then
    call(edit, "SetText", "")
    return true
  end
  return false
end

--- Drag-and-drop: whatever item rides the cursor becomes a one-off row.
function W.AcceptCursorDrop()
  local tl = pkg.TownList
  local a = adapter()
  if type(a) ~= "table" or type(a.CursorItem) ~= "function" then return false end
  local itemID, link, name = a.CursorItem()
  if not itemID and not link then return false end
  local parsed = {
    kind = "oneoff",
    scope = "account",
    target = 1,
    itemID = itemID,
    name = name,
    link = link,
  }
  if type(tl) ~= "table" or type(tl.AddParsed) ~= "function" then return false end
  local result = tl.AddParsed(parsed)
  if result then
    if type(a.ClearCursor) == "function" then a.ClearCursor() end
    return true
  end
  return false
end

--- Toggle the [All] peek (done rows dimmed).
function W.TogglePeek()
  W._peek = not W._peek
  W.Refresh()
  return W._peek
end

local function savePosition()
  local f = W.frame
  local tl = pkg.TownList
  if type(f) ~= "table" or type(tl) ~= "table" or type(tl.SetWindowPos) ~= "function" then
    return
  end
  local ok, point, _, _, x, y = pcall(f.GetPoint, f, 1)
  if ok and type(point) == "string" then
    tl.SetWindowPos({ point = point, x = tonumber(x) or 0, y = tonumber(y) or 0 })
  end
end

function W._Ensure()
  if type(W.frame) == "table" then return W.frame end

  local f = T.Fill(rawget(_G, "UIParent"), "windowBg", {
    name = "MightiePackTownList", kind = "Frame", edge = "hairline",
  })
  if type(f) ~= "table" then return nil end
  W.frame = f
  call(f, "SetSize", WIDTH, HEADER_H + MESSAGE_H + FOOTER_H)
  call(f, "SetClampedToScreen", true)
  call(f, "SetMovable", true)
  call(f, "EnableMouse", true)
  call(f, "RegisterForDrag", "LeftButton")
  call(f, "SetScript", "OnDragStart", function(self) call(self, "StartMoving") end)
  call(f, "SetScript", "OnDragStop", function(self)
    call(self, "StopMovingOrSizing")
    savePosition()
  end)

  local parent = rawget(_G, "UIParent")
  local pos = type(pkg.TownList.WindowPos) == "function" and pkg.TownList.WindowPos() or nil
  if type(pos) == "table" and type(pos.point) == "string" then
    call(f, "SetPoint", pos.point, parent, pos.point,
      tonumber(pos.x) or 0, tonumber(pos.y) or 0)
  else
    call(f, "SetPoint", "CENTER", parent, "CENTER", 0, 0)
  end

  buildHeader(f)
  W.rows = {}
  for i = 1, MAX_ROWS do
    W.rows[i] = buildRow(f, i)
  end
  buildFooter(f)

  W._peek = false
  call(f, "Hide")
  return f
end

function W.Open()
  local f = W._Ensure()
  if type(f) ~= "table" then return false end
  call(f, "Show")
  local tr = triggerState()
  if tr then tr.visible = true end
  local tl = pkg.TownList
  if type(tl) == "table" and type(tl.Refresh) == "function" then
    tl.Refresh()
  else
    W.Refresh()
  end
  return true
end

--- The raw hide: takes the frame down and tells the trigger machine the window
--- is no longer up. This is the leg combat's "hide" action and the × fallback
--- use; a user close goes through Core's T.Dismiss, which latches the zone
--- too (audit R1).
function W.Close()
  if type(W.frame) == "table" then call(W.frame, "Hide") end
  local tr = triggerState()
  if tr then tr.visible = false end
end

function W.Toggle()
  if W.IsShown() then
    -- a /shop toggle-off is a user close: same latch as the × (audit R1)
    local tl = pkg.TownList
    if type(tl) == "table" and type(tl.Dismiss) == "function" then
      tl.Dismiss()
    else
      W.Close()
    end
    return false
  end
  return W.Open()
end

function W.IsShown()
  if type(W.frame) ~= "table" then return false end
  local ok, shown = call(W.frame, "IsShown")
  return ok == true and shown == true
end

return W
