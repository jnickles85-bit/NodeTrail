-- MightiePack / Modules / TownList / TownList_Core.lua
--
-- The TownList runtime: SavedVariable hydration + corruption guard, the event
-- wiring, the trigger machine's live facts (through the Adapter), the pure
-- view model the window draws from, and the slash surface (`/shop`, and
-- `/mp shop` through Core.lua's dispatcher).
--
-- Load order (TOC): TownList_Parse, TownList_Engine, TownList_Adapter,
-- TownList_Core, TownList_Window. Enable() is the module's single init point
-- (pkg.RegisterModule in Modules.lua), called on ADDON_LOADED with the
-- SavedVariables already restored.
--
-- What lives where:
--   Engine / Parse   rules + parser — pure Lua, no client globals (Card 1)
--   Adapter          every WoW client read (bags, items, rested, zone, events)
--   this file        runtime state, trigger glue, the view model, slash
--   Window           the floating frame (OnTheGrind style, Theme tokens)

local _, pkg = ...
pkg = pkg or {}
local T = pkg.TownList or {}
pkg.TownList = T

local Engine = T.Engine
local Parse = T.Parse
local Trigger = T.Trigger
local Adapter = T.Adapter

--- The SavedVariable is declared by the TOC (`## SavedVariables:`), account
--- wide: `account` holds the settings + account-scope rows, `chars[charKey]`
--- the character-scope rows and every restock row (Engine's storage model).
T.SAVED_VARIABLE = "MightiePack_TownListDB"

--- Events the runtime listens for. The list is the trigger's live inputs plus
--- the bag / item-info refreshes:
---   PLAYER_ENTERING_WORLD   (isInitialLogin, isReloadingUi) — the login pop
---                           and the reload suppression
---   PLAYER_UPDATE_RESTING   the rested edge; ZONE_CHANGED* the latch key
---   PLAYER_CONTROL_LOST/GAINED  taxi start / end (brief probe 2)
---   PLAYER_REGEN_DISABLED/ENABLED  combat auto-hide / re-show
---   BAG_UPDATE_DELAYED      the bag refresh (brief probe 4)
---   BAG_UPDATE              debounced fallback for a client without the above
---   GET_ITEM_INFO_RECEIVED  a lazy item name arrived (brief probe 6)
T.EVENTS = {
  "PLAYER_ENTERING_WORLD",
  "PLAYER_UPDATE_RESTING",
  "ZONE_CHANGED",
  "ZONE_CHANGED_NEW_AREA",
  "PLAYER_CONTROL_LOST",
  "PLAYER_CONTROL_GAINED",
  "PLAYER_REGEN_DISABLED",
  "PLAYER_REGEN_ENABLED",
  "BAG_UPDATE_DELAYED",
  "BAG_UPDATE",
  "GET_ITEM_INFO_RECEIVED",
}

-- The events that re-run the trigger machine (everything else only refreshes
-- the rows the window is already showing).
local TRIGGER_EVENTS = {
  PLAYER_UPDATE_RESTING = true,
  ZONE_CHANGED = true,
  ZONE_CHANGED_NEW_AREA = true,
  PLAYER_CONTROL_LOST = true,
  PLAYER_CONTROL_GAINED = true,
  PLAYER_REGEN_DISABLED = true,
  PLAYER_REGEN_ENABLED = true,
}

T.BAG_UPDATE_DEBOUNCE = 1

-- ── SavedVariable hydration + corruption guard ─────────────────────────────

--- The pack's corruption-guard discipline (Core.lua's MightiePackDB, audit
--- round 2 B15): a non-table value is kept under `_corrupt`, said once, and
--- only then is the store reset. Returns the Ensure'd db.
function T.GuardDB()
  if MightiePack_TownListDB ~= nil and type(MightiePack_TownListDB) ~= "table" then
    local bad = MightiePack_TownListDB
    MightiePack_TownListDB = { _corrupt = bad }
    pkg.Print("MightiePack_TownListDB was not a table; the old value was kept under "
      .. "MightiePack_TownListDB._corrupt and the list was reset.")
  end
  if type(MightiePack_TownListDB) ~= "table" then
    MightiePack_TownListDB = {}
  end
  return Engine.Ensure(MightiePack_TownListDB)
end

--- The live runtime table: { db, charKey, trigger, counts, events, ... }.
function T.Runtime()
  return T.runtime
end

-- ── The view model (pure: no client reads) ─────────────────────────────────

--- The row title: the item's name, the note's text, or the best fallback.
local function rowName(entry)
  if type(entry.name) == "string" and entry.name ~= "" then
    return entry.name
  end
  if entry.kind == "note" and type(entry.text) == "string" and entry.text ~= "" then
    return entry.text
  end
  if type(entry.link) == "string" then
    local _, linkName = Parse.ExtractLink(entry.link)
    if type(linkName) == "string" and linkName ~= "" then return linkName end
  end
  if entry.itemID then return "item " .. tostring(entry.itemID) end
  return "(unnamed)"
end

--- One evaluated row (Engine.Evaluate output) as the window's plain fields.
--- The settled quantity wording (brief, Card 2):
---   restock  `5/20 need 15`   (owned/target need remaining)
---   oneoff   `3/10 buy 7`     (owned/target buy remaining)
---   satisfied / done rows (only visible under the [All] peek) read
---   `20/20 ok` / `10/10 done`, and a note row reads `note` or `done`.
function T.RowView(ev)
  local entry = ev.entry
  local row = {
    id = entry.id,
    kind = entry.kind,
    scope = entry.scope,
    name = rowName(entry),
    itemID = entry.itemID,
    link = entry.link,
    target = tonumber(entry.target),
    owned = tonumber(ev.owned) or 0,
    remaining = ev.remaining,
    actionable = ev.actionable and true or false,
    dim = ev.done and true or false,
    canEditTarget = entry.kind == "restock",
    canCheck = entry.kind == "note",
  }
  if entry.kind == "restock" then
    if ev.done then
      row.qtyText = ("%d/%d ok"):format(row.owned, row.target or 1)
    else
      row.qtyText = ("%d/%d need %d"):format(row.owned, row.target or 1,
        tonumber(ev.remaining) or 0)
    end
  elseif entry.kind == "oneoff" then
    if ev.done then
      row.qtyText = ("%d/%d done"):format(row.owned, row.target or 1)
    else
      row.qtyText = ("%d/%d buy %d"):format(row.owned, row.target or 1,
        tonumber(ev.remaining) or 0)
    end
  else
    row.qtyText = ev.done and "done" or "note"
  end
  return row
end

--- The whole window state for the current character. Pure: everything comes
--- from `db`, `charKey`, `counts` and `opts`.
---
---   peek         show every row, including done / satisfied ones (the [All]
---                toggle). Off: only actionable rows.
---   rows         in Engine.Rows' settled order (restock shortfalls → oneoffs
---                → notes → done dimmed)
---   actionable   how many rows want the player's attention right now
---   total        every row on the list (this character's view)
---   countText    the header's count word
---   message      the body's empty-state sentence (nil when rows show); the
---                last item done in town lands on "All caught up" — the window
---                stays open (no snap-shut)
function T.BuildView(db, charKey, counts, opts)
  opts = opts or {}
  local peek = opts.peek and true or false
  counts = type(counts) == "table" and counts or {}
  local evaluated = Engine.Rows(db, charKey, counts)
  local total = #evaluated
  local actionable = 0
  local rows = {}
  for _, ev in ipairs(evaluated) do
    if ev.actionable then actionable = actionable + 1 end
    if peek or ev.actionable then
      rows[#rows + 1] = T.RowView(ev)
    end
  end
  local view = {
    actionable = actionable,
    total = total,
    peek = peek,
    rows = rows,
  }
  if total == 0 then
    view.countText = "0 to do"
    view.message = "Your list is empty — add an item below."
  elseif actionable == 0 then
    view.countText = "All caught up"
    if #rows == 0 then
      view.message = "All caught up"
    end
  else
    view.countText = ("%d to do"):format(actionable)
  end
  return view
end

-- ── Engine glue: add / remove / clear / target / note check ─────────────────

local function callWindow(name, ...)
  local W = T.Window
  if type(W) == "table" and type(W[name]) == "function" then
    local ok, a = pcall(W[name], ...)
    if ok then return a end
    if type(pkg.ReportCaughtError) == "function" then
      pkg.ReportCaughtError("TownList.Window." .. tostring(name), a)
    end
  end
  return nil
end

--- Redraw the window from the runtime's current db/counts (never pops it).
function T.Redraw()
  callWindow("Refresh")
end

--- Is the floating frame on screen right now?
local function windowShown()
  local W = T.Window
  if type(W) == "table" and type(W.IsShown) == "function" then
    return callWindow("IsShown") == true
  end
  return false
end

local function hasUnresolved(db, charKey)
  local function scan(rows)
    for _, entry in ipairs(rows) do
      if (entry.kind == "oneoff" or entry.kind == "restock")
        and entry.itemID == nil and entry.nameKey then
        return true
      end
    end
    return false
  end
  if scan(db.account.entries) then return true end
  local store = db.chars[charKey or "?"]
  if type(store) == "table" and type(store.entries) == "table" then
    return scan(store.entries)
  end
  return false
end

--- One live pass over the bags: counts, lazy name promotion (only when an
--- unresolved typed name is waiting), the oneoff latch, then redraw. Never
--- pops the window — the trigger owns popping.
function T.Refresh(now)
  local rt = T.runtime
  if type(rt) ~= "table" then return nil, nil end
  local counts = Adapter.Counts()
  rt.counts = counts
  if hasUnresolved(rt.db, rt.charKey) then
    Engine.ResolveNames(rt.db, rt.charKey, Adapter.NameMatches(counts))
  end
  local newlyDone = Engine.Refresh(rt.db, rt.charKey, counts, now or Adapter.Now())
  T.Redraw()
  return counts, newlyDone
end

--- Adds one already-parsed entry (the quick-add box, drag-and-drop, /shop add
--- and /mp shop all funnel through here or AddFromText).
function T.AddParsed(parsed, now, opts)
  local rt = T.runtime
  if type(rt) ~= "table" then return nil, "TownList is not running" end
  opts = opts or {}
  local counts = Adapter.Counts()
  rt.counts = counts
  if hasUnresolved(rt.db, rt.charKey) then
    Engine.ResolveNames(rt.db, rt.charKey, Adapter.NameMatches(counts))
  end
  local result, err = Engine.Add(rt.db, rt.charKey, parsed, counts, now or Adapter.Now())
  if not result then
    if opts.quiet ~= true then pkg.Print("TownList: " .. tostring(err)) end
    return nil, err
  end
  if type(parsed.warnings) == "table" then
    for _, warning in ipairs(parsed.warnings) do
      pkg.Print("TownList: " .. tostring(warning))
    end
  end
  if result.notice then pkg.Print("TownList: " .. tostring(result.notice)) end
  Engine.ResolveNames(rt.db, rt.charKey, Adapter.NameMatches(counts))
  T.Redraw()
  return result
end

--- Parses one line with the shared parser (the same one the engine's specs
--- pin) and adds it.
function T.AddFromText(text, now, opts)
  local parsed, err = Parse.Parse(text)
  if not parsed then
    if not (opts and opts.quiet == true) then
      pkg.Print("TownList: " .. tostring(err))
    end
    return nil, err
  end
  return T.AddParsed(parsed, now, opts)
end

--- Removes one row by id. Returns the removed entry (or nil).
function T.Remove(entryID)
  local rt = T.runtime
  if type(rt) ~= "table" then return nil end
  local removed = Engine.Remove(rt.db, entryID)
  T.Redraw()
  return removed
end

--- Clear Done: removes only done oneoff / note rows for the current view.
function T.ClearDone()
  local rt = T.runtime
  if type(rt) ~= "table" then return 0 end
  local removed = Engine.ClearDone(rt.db, rt.charKey)
  T.Redraw()
  return removed
end

--- Edits a row's target (the window's restock target edit). The 1..Parse.MAX_QTY
--- bound is stated here as well as in the parser: the target edit box is a
--- second door into Engine.SetTarget, and the parser's cap must not be
--- bypassable from the window (Ruth's Card-1 audit F3).
function T.SetTarget(entryID, target, now)
  local rt = T.runtime
  if type(rt) ~= "table" then return nil, "TownList is not running" end
  target = tonumber(target)
  if not target or target < 1 or target > Parse.MAX_QTY then
    return nil, ("target must be between 1 and %d"):format(Parse.MAX_QTY)
  end
  local counts = Adapter.Counts()
  rt.counts = counts
  local entry, err = Engine.SetTarget(rt.db, entryID, target, counts, now or Adapter.Now())
  T.Redraw()
  return entry, err
end

--- The note row's manual check.
function T.SetNoteDone(entryID, done, now)
  local rt = T.runtime
  if type(rt) ~= "table" then return false end
  local changed = Engine.SetNoteDone(rt.db, entryID, done, now or Adapter.Now())
  T.Redraw()
  return changed
end

-- ── Settings + window position (stored in the account partition) ───────────

function T.AutoPopup()
  local rt = T.runtime
  if type(rt) ~= "table" then return true end
  return Engine.AutoPopup(rt.db)
end

function T.SetAutoPopup(on)
  local rt = T.runtime
  if type(rt) ~= "table" then return false end
  return Engine.SetAutoPopup(rt.db, on)
end

function T.WindowPos()
  local rt = T.runtime
  if type(rt) ~= "table" then return nil end
  local pos = rt.db.account.settings.window
  if type(pos) == "table" then return pos end
  return nil
end

--- Merges into the window's saved state (never replaces it): the position
--- fields and the size fields (Item 3's resize) live side by side in
--- `account.settings.window`, so a drag and a resize can never drop each
--- other's half.
function T.SetWindowPos(pos)
  local rt = T.runtime
  if type(rt) ~= "table" or type(pos) ~= "table" then return end
  local cur = rt.db.account.settings.window
  if type(cur) ~= "table" then
    cur = {}
    rt.db.account.settings.window = cur
  end
  if type(pos.point) == "string" then
    cur.point = pos.point
    cur.x = tonumber(pos.x) or 0
    cur.y = tonumber(pos.y) or 0
  end
  if tonumber(pos.w) then cur.w = tonumber(pos.w) end
  if tonumber(pos.h) then cur.h = tonumber(pos.h) end
end

--- The user's saved window size (Item 3): width, height, or nil when the
--- window has never been resized (the window then follows its content).
function T.WindowSize()
  local rt = T.runtime
  if type(rt) ~= "table" then return nil end
  local pos = rt.db.account.settings.window
  if type(pos) ~= "table" then return nil end
  local w, h = tonumber(pos.w), tonumber(pos.h)
  if not w or not h then return nil end
  return w, h
end

--- Persists the window's size after a grip drag (Item 3): stored beside the
--- position in `account.settings.window` (MightiePack_TownListDB).
function T.SetWindowSize(w, h)
  local rt = T.runtime
  if type(rt) ~= "table" then return end
  w, h = tonumber(w), tonumber(h)
  if not w or not h then return end
  local cur = rt.db.account.settings.window
  if type(cur) ~= "table" then
    cur = {}
    rt.db.account.settings.window = cur
  end
  cur.w, cur.h = w, h
end

-- ── The trigger machine's live facts ───────────────────────────────────────

--- Facts for Trigger.Update: every client read comes through the Adapter.
function T.GatherFacts(opts)
  opts = opts or {}
  local rt = T.runtime
  local counts = Adapter.Counts()
  rt.counts = counts
  return {
    resting = Adapter.Resting(),
    zone = Adapter.Zone(),
    actionable = Engine.ActionableCount(rt.db, rt.charKey, counts),
    autoPopup = Engine.AutoPopup(rt.db),
    initialLogin = opts.initialLogin,
    reloading = opts.reloading,
    onTaxi = Adapter.OnTaxi(),
    inCombat = Adapter.InCombat(),
    now = opts.now or Adapter.Now(),
  }
end

--- One step of the trigger machine against the live client, then apply its
--- action to the window: "show" opens it, "hide" closes it (combat), and a
--- no-op re-draws it if it is already open (the bags moved).
---
--- The trigger machine's "hide" is combat's hide and nothing else (only the
--- in-combat branch clears state.visible), and it is temporary: whatever the
--- fight took off screen — an auto-pop or a window the player opened by hand
--- with /shop — comes back when the fight ends, even where the auto-pop
--- conditions would not fire (out in the field, not rested). Without that,
--- combat silently ate a manually-opened window (Ruth's Card-2 audit R1).
function T.Update(opts)
  local rt = T.runtime
  if type(rt) ~= "table" then return "none" end
  local facts = T.GatherFacts(opts)
  local action = Trigger.Update(rt.trigger, facts)
  if action == "show" then
    rt.hiddenByCombat = nil
    callWindow("Open")
  elseif action == "hide" then
    rt.hiddenByCombat = true
    callWindow("Close")
  elseif rt.hiddenByCombat and not facts.inCombat then
    rt.hiddenByCombat = nil
    if not windowShown() then
      callWindow("Open")
      action = "show"
    end
  elseif windowShown() then
    T.Redraw()
  end
  rt.lastAction = action
  return action
end

--- A user close: latches the dismiss to the major zone through the trigger
--- machine (so nothing re-pops here) and hides the window. Every close the
--- player asks for lands here — the ×, `/shop close|hide` and a `/shop`
--- toggle-off — because the trigger machine tracks state.visible and a close
--- that skipped it left the list unable to auto-open again (audit R1).
function T.Dismiss()
  local rt = T.runtime
  if type(rt) ~= "table" then return end
  Trigger.Dismiss(rt.trigger, Adapter.Zone())
  rt.hiddenByCombat = nil
  callWindow("Close")
end

--- One client event. PLAYER_ENTERING_WORLD carries (isInitialLogin,
--- isReloadingUi) — the trigger machine reads both; a reload never pops.
function T.HandleEvent(event, ...)
  local rt = T.runtime
  if type(rt) ~= "table" then return "none" end
  if event == "PLAYER_ENTERING_WORLD" then
    local initialLogin, reloading = ...
    return T.Update({ initialLogin = initialLogin, reloading = reloading })
  elseif TRIGGER_EVENTS[event] then
    return T.Update()
  elseif event == "BAG_UPDATE_DELAYED" then
    rt.bagPending = false
    T.Refresh()
    return "none"
  elseif event == "BAG_UPDATE" then
    if not rt.bagPending then
      rt.bagPending = true
      local scheduled = Adapter.After(T.BAG_UPDATE_DEBOUNCE, function()
        rt.bagPending = false
        if T.runtime == rt then T.Refresh() end
      end)
      if not scheduled then
        -- no timer on this client: the delayed event is the refresh path;
        -- when it is absent too, refresh straight away rather than never.
        rt.bagPending = false
        T.Refresh()
      end
    end
    return "none"
  elseif event == "GET_ITEM_INFO_RECEIVED" then
    T.Refresh()
    return "none"
  end
  return "none"
end

-- ── Enable (pkg.RegisterModule's single init point) ─────────────────────────

--- Hydrates the SavedVariable, builds the runtime, registers /shop and the
--- event frame. Runs on ADDON_LOADED, after the client restored the
--- SavedVariables (the ADDON_LOADED handler in Core.lua runs EnableModules).
function T.Enable()
  if T.runtime ~= nil then return true end
  local db = T.GuardDB()
  local rt = {
    db = db,
    charKey = Adapter.CharKey(),
    trigger = Trigger.New(),
    counts = {},
  }
  T.runtime = rt
  Adapter.RegisterSlash(function(msg) T.Slash(msg) end)
  rt.events = Adapter.CreateEventFrame(T.EVENTS, function(event, ...)
    T.HandleEvent(event, ...)
  end)
  -- Item 2: the bag-frame shift-click gesture (bag frames only — see the
  -- Adapter's hook header). The link opens/focuses the window with the link
  -- prefilled in the quick-add box; Enter commits through the shared parser.
  if type(Adapter.HookBagShift) == "function" then
    Adapter.HookBagShift(function(link)
      if T.runtime ~= rt then return false end
      return callWindow("PrefillAdd", link) == true
    end)
  end
  return true
end

-- ── The probe surface (/mp status) ────────────────────────────────────────

--- One paste-friendly line for `/mp status`: the live provider answers, the
--- trigger facts, and the list's counts. This is the adapter's probe surface
--- (brief probes 1–6) — Jeremy's live reads come back through here.
function T.ProbeLine()
  local probe = Adapter.Probe()
  local rt = T.runtime
  local entries, actionable = 0, 0
  if type(rt) == "table" then
    local counts = Adapter.Counts()
    rt.counts = counts
    entries = #Engine.Rows(rt.db, rt.charKey, counts)
    actionable = Engine.ActionableCount(rt.db, rt.charKey, counts)
  end
  return ("townlist: resting=%s zone=\"%s\" taxi=%s combat=%s containers=%s items=%s insertLink=%s bagSlots=%d timer=%s autoPopup=%s entries=%d actionable=%d"):format(
    probe.resting and "yes" or "no",
    tostring(probe.zone or ""),
    probe.onTaxi and "yes" or "no",
    probe.inCombat and "yes" or "no",
    probe.containers, probe.items, probe.insertLink, probe.bagSlots or 0,
    probe.timer and "yes" or "no",
    (type(rt) == "table" and T.AutoPopup()) and "on" or "off",
    entries, actionable)
end

pkg.TownListProbeLine = T.ProbeLine

-- ── Slash surface (/shop, and /mp shop through Core.lua) ────────────────────

function T.Slash(msg)
  local text = tostring(msg or ""):match("^%s*(.-)%s*$") or ""
  local cmd, rest = text:match("^(%S+)%s*(.*)$")
  cmd = (cmd or ""):lower()
  rest = (rest or ""):match("^%s*(.-)%s*$") or ""

  if cmd == "" or cmd == "toggle" then
    if type(T.runtime) ~= "table" then
      pkg.Print("TownList is not running.")
      return
    end
    callWindow("Toggle")
  elseif cmd == "open" or cmd == "show" then
    if type(T.runtime) ~= "table" then
      pkg.Print("TownList is not running.")
      return
    end
    callWindow("Open")
  elseif cmd == "close" or cmd == "hide" then
    if type(T.runtime) == "table" then
      T.Dismiss()
    else
      callWindow("Close")
    end
  elseif cmd == "auto" then
    local arg = rest:lower()
    if arg == "on" or arg == "off" then
      T.SetAutoPopup(arg == "on")
      pkg.Print("TownList: auto-open in rested zones " .. (arg == "on" and "on" or "off"))
    elseif type(T.runtime) == "table" then
      pkg.Print("TownList: auto-open in rested zones is " .. (T.AutoPopup() and "on" or "off")
        .. " (/shop auto on|off)")
    else
      pkg.Print("TownList is not running.")
    end
  elseif cmd == "all" then
    callWindow("TogglePeek")
  elseif cmd == "add" then
    if rest == "" then
      pkg.Print("TownList: /shop add <item, qty, or note>")
    else
      local result, err = T.AddFromText(rest)
      if result then
        local label = result.entry and (result.entry.name or result.entry.text) or "row"
        pkg.Print(("TownList: %s %s."):format(result.action or "added", tostring(label)))
      elseif err then
        pkg.Print("TownList: " .. tostring(err))
      end
    end
  elseif cmd == "clear" then
    if type(T.runtime) ~= "table" then
      pkg.Print("TownList is not running.")
      return
    end
    local removed = T.ClearDone()
    pkg.Print(("TownList: cleared %d done row(s)."):format(tonumber(removed) or 0))
  elseif cmd == "probe" or cmd == "status" then
    pkg.Print(T.ProbeLine())
  else
    local cmdName = pkg.SlashShort or "/mp"
    pkg.Print("/shop — open the TownList shopping list (or " .. cmdName .. " shop)")
    pkg.Print("/shop add <item, qty, or note> — quick-add a row")
    pkg.Print("/shop auto <on|off> — auto-open in rested zones (currently "
      .. ((type(T.runtime) == "table" and T.AutoPopup()) and "on" or "off") .. ")")
    pkg.Print("/shop all — peek the done rows · /shop clear — clear done rows · /shop probe — diagnostics")
  end
end

T.HandleSlash = T.Slash

return T
