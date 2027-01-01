-- tests/townlist_core_spec.lua — Card 2's runtime seams
-- (pkg.TownList core: SavedVariable guard, view model, trigger wiring, slash).
--
-- Headless: no client emulator. The Core reads every client fact through
-- pkg.TownList.Adapter, so this spec swaps the adapter's functions for fakes
-- (same table — Core holds the table, not its fields) and records what the
-- window was told to do.
--
-- Pins:
--   V1  BuildView, the pure view model: settled row order (restock shortfalls
--       → oneoffs → notes → done dimmed), peek shows done rows, the quantity
--       wording (`5/20 need 15`, `3/10 buy 7`, `ok` / `done` when closed),
--       the header count word, the empty-list sentence and the last-item-done
--       "All caught up" state;
--   V2  RowView fallbacks: link-only name, bare itemID, note text as the name;
--   G1  GuardDB: a non-table SavedVariable is kept under _corrupt, printed
--       once, reset; a fresh install gets the Engine.NewDB shape with
--       autoPopup ON; an existing store is kept;
--   T1  Enable hydrates the runtime, registers the events and the /shop
--       handler; the trigger pops on the rested edge ONLY with something
--       actionable; Dismiss latches the major zone (a doorway crossing does
--       not re-pop); a zone change clears the latch; combat auto-hides with
--       NO latch and comes back when combat ends; autoPopup off is silent;
--       login-while-rested pops, a reload never does; taxi suppresses;
--   T2  bag / item-info events refresh the rows without popping and the
--       window stays open through the last item ("All caught up");
--       BAG_UPDATE is debounced through C_Timer.After (BAG_UPDATE_DELAYED is
--       the immediate path);
--   S1  /shop: toggle/open/close, add (parser errors + warnings + notices
--       print), auto on|off, all, clear, probe, unknown -> usage;
--   S2  ProbeLine names the provider answers and the counts.
--
-- Run from the repo root:  lua5.1 tests/townlist_core_spec.lua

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
local Parse = T.Parse
local Engine = T.Engine
local A = T.Adapter

local CHAR = "Tester-Testrealm"
local LINK_LINEN = "|cffffffff|Hitem:2589:0:0:0|h[Linen Cloth]|h|r"
local LINK_PEACE = "|cffffffff|Hitem:2447:0:0:0|h[Peacebloom]|h|r"

local function printedHas(needle)
  for _, line in ipairs(pkg.printed) do
    if tostring(line):find(needle, 1, true) then return true end
  end
  return false
end
local function clearPrinted()
  for i = #pkg.printed, 1, -1 do pkg.printed[i] = nil end
end

-- ── V1 / V2: the view model ─────────────────────────────────────────────────
local db = Engine.NewDB()
local counts = { [2589] = 5, [2447] = 3, [2592] = 4 }
Engine.Add(db, CHAR, { kind = "restock", scope = "char", target = 20, itemID = 2589, name = "Linen Cloth" }, counts, 100)
Engine.Add(db, CHAR, Parse.Parse("10 " .. LINK_PEACE), counts, 101)
Engine.Add(db, CHAR, Parse.Parse("buy flowers"), counts, 102)
Engine.Add(db, CHAR, Parse.Parse("5 " .. LINK_LINEN), counts, 103)   -- 5/5: latches done
Engine.Add(db, CHAR, { kind = "restock", scope = "char", target = 2, itemID = 2592, name = "Heavy Leather" }, counts, 104)

local view = T.BuildView(db, CHAR, counts, {})
check(view.total == 5, "V1: total counts every row this character sees (got " .. view.total .. ")")
check(view.actionable == 3, "V1: actionable is the three open rows (got " .. view.actionable .. ")")
check(#view.rows == 3, "V1: without the peek only actionable rows show (got " .. #view.rows .. ")")
check(view.countText == "3 to do", "V1: the header reads '3 to do' (got " .. tostring(view.countText) .. ")")
check(view.message == nil, "V1: no message while rows show")
check(view.rows[1].kind == "restock" and view.rows[1].name == "Linen Cloth",
  "V1: restock shortfall sorts first")
check(view.rows[1].qtyText == "5/20 need 15",
  "V1: restock wording is owned/target need remaining (got " .. tostring(view.rows[1].qtyText) .. ")")
check(view.rows[2].kind == "oneoff" and view.rows[2].qtyText == "3/10 buy 7",
  "V1: oneoff wording is owned/target buy remaining (got " .. tostring(view.rows[2].qtyText) .. ")")
check(view.rows[3].kind == "note" and view.rows[3].name == "buy flowers"
  and view.rows[3].qtyText == "note", "V1: a note is its own text with the 'note' tag")
check(view.rows[1].dim == false and view.rows[2].dim == false and view.rows[3].dim == false,
  "V1: actionable rows are not dimmed")
check(view.rows[1].canEditTarget == true and view.rows[1].canCheck == false,
  "V1: a restock row can edit its target, not tick a check")
check(view.rows[2].canEditTarget == false and view.rows[2].canCheck == false,
  "V1: a oneoff row has no target edit (the target edit is restock-only — so the window never reaches Engine.SetTarget's oneoff latch path, Card-1 audit F1)")
check(view.rows[3].canCheck == true and view.rows[3].canEditTarget == false,
  "V1: a note row can be ticked, not target-edited")
check(view.rows[1].target == 20 and view.rows[1].remaining == 15 and view.rows[1].owned == 5,
  "V1: the row carries target / owned / remaining")

local peek = T.BuildView(db, CHAR, counts, { peek = true })
check(#peek.rows == 5, "V1: the [All] peek shows every row (got " .. #peek.rows .. ")")
check(peek.actionable == 3 and peek.countText == "3 to do", "V1: the peek leaves the count word alone")
local doneOneoff, doneRestock
for _, row in ipairs(peek.rows) do
  if row.kind == "oneoff" and row.dim then doneOneoff = row end
  if row.kind == "restock" and row.dim then doneRestock = row end
end
check(doneOneoff ~= nil and doneOneoff.qtyText == "5/5 done",
  "V1: a latched oneoff is dimmed and reads done (got " .. tostring(doneOneoff and doneOneoff.qtyText) .. ")")
check(doneRestock ~= nil and doneRestock.qtyText == "4/2 ok",
  "V1: a satisfied restock is dimmed and reads ok (got " .. tostring(doneRestock and doneRestock.qtyText) .. ")")
check(peek.rows[4].dim == true and peek.rows[5].dim == true, "V1: done rows sort last, dimmed")
check(peek.rows[4].id < peek.rows[5].id, "V1: done rows keep add order inside their rank")

-- last item done: "All caught up", the window is told to stay open (no message
-- to close); every row closed = no rows without the peek
local caughtDb = Engine.NewDB()
Engine.Add(caughtDb, CHAR, Parse.Parse("5 " .. LINK_LINEN), { [2589] = 5 }, 200)
local caught = T.BuildView(caughtDb, CHAR, { [2589] = 5 }, {})
check(caught.actionable == 0 and #caught.rows == 0, "V1: all done -> no actionable rows")
check(caught.message == "All caught up", "V1: all done -> 'All caught up'")
check(caught.countText == "All caught up", "V1: the header count says 'All caught up' too")
local caughtPeek = T.BuildView(caughtDb, CHAR, { [2589] = 5 }, { peek = true })
check(#caughtPeek.rows == 1 and caughtPeek.rows[1].dim == true and caughtPeek.message == nil,
  "V1: peeking the caught-up list shows the dimmed done row and no message")

local empty = T.BuildView(Engine.NewDB(), CHAR, {}, {})
check(empty.total == 0 and empty.message == "Your list is empty — add an item below."
  and empty.countText == "0 to do", "V1: an empty list says so")

-- V2: row-name fallbacks
check(T.RowView({ entry = { id = "tl_1", kind = "oneoff", itemID = 2589, target = 1 },
  owned = 0, remaining = 1, done = false, actionable = true }).name == "item 2589",
  "V2: an id-only item row is named 'item <id>'")
check(T.RowView({ entry = { id = "tl_2", kind = "oneoff", target = 1,
  link = "|cff9d9d9d|Hitem:2589:0:0:0|h[Linen Cloth]|h|r" },
  owned = 0, remaining = 1, done = false, actionable = true }).name == "Linen Cloth",
  "V2: a link-only row takes the link's name")
check(T.RowView({ entry = { id = "tl_3", kind = "note", text = "remember the bank alt", done = false },
  done = false, actionable = true }).name == "remember the bank alt",
  "V2: a note's name is its text")

-- ── G1: the SavedVariable guard + hydration ─────────────────────────────────
clearPrinted()
MightiePack_TownListDB = "junk-value"
local guarded = T.GuardDB()
check(type(guarded) == "table", "G1: a non-table SavedVariable is reset to a table")
check(guarded._corrupt == "junk-value", "G1: the bad value is kept under _corrupt")
check(printedHas("MightiePack_TownListDB was not a table") and printedHas("_corrupt"),
  "G1: the reset is said once, naming the store")
check(type(guarded.account) == "table" and type(guarded.chars) == "table",
  "G1: the reset store has the account/chars shape")
check(guarded.account.settings.autoPopup == true, "G1: auto-open defaults ON")
check(guarded.schemaVersion == Engine.SCHEMA_VERSION, "G1: schemaVersion is filled to the engine's")

clearPrinted()
MightiePack_TownListDB = nil
local fresh = T.GuardDB()
check(type(fresh) == "table" and fresh.account.settings.autoPopup == true,
  "G1: a fresh install gets Engine.NewDB's shape")
check(#pkg.printed == 0, "G1: a fresh install prints nothing")
check(MightiePack_TownListDB == fresh, "G1: the hydrated store IS the global")

local kept = Engine.NewDB()
Engine.Add(kept, CHAR, Parse.Parse("restock 5 " .. LINK_LINEN), {}, 300)
MightiePack_TownListDB = kept
local keptBack = T.GuardDB()
check(keptBack == kept and #keptBack.chars[CHAR].entries == 1,
  "G1: an existing store keeps its rows")

-- ── Runtime fakes: adapter + window recorder ───────────────────────────────
local fake = { resting = false, zone = "Goldshire", onTaxi = false, inCombat = false,
  now = 100, counts = {}, charKey = CHAR, timers = {}, slash = nil, events = nil, onEvent = nil }
local win = { shown = false, opens = 0, closes = 0, refreshes = 0, toggles = 0, peeks = 0 }

local function installFakeWindow()
  win.shown, win.opens, win.closes, win.refreshes, win.toggles, win.peeks =
    false, 0, 0, 0, 0, 0
  T.Window = {
    Open = function() win.opens = win.opens + 1 win.shown = true return true end,
    Close = function() win.closes = win.closes + 1 win.shown = false end,
    IsShown = function() return win.shown end,
    Toggle = function()
      win.toggles = win.toggles + 1
      win.shown = not win.shown
    end,
    Refresh = function() win.refreshes = win.refreshes + 1 end,
    TogglePeek = function() win.peeks = win.peeks + 1 end,
  }
end

local function installFakeAdapter()
  A.Resting = function() return fake.resting end
  A.Zone = function() return fake.zone end
  A.OnTaxi = function() return fake.onTaxi end
  A.InCombat = function() return fake.inCombat end
  A.Now = function() return fake.now end
  A.CharKey = function() return fake.charKey end
  A.Counts = function() return fake.counts end
  A.NameMatches = function() return {} end
  A.ItemInfo = function() return nil end
  A.ItemIcon = function() return nil end
  A.CursorItem = function() return nil end
  A.After = function(seconds, fn)
    fake.timers[#fake.timers + 1] = { seconds = seconds, fn = fn }
    return true
  end
  A.RegisterSlash = function(handler) fake.slash = handler return true end
  A.CreateEventFrame = function(events, onEvent)
    fake.events = events
    fake.onEvent = onEvent
    return { fake = true }
  end
  A.Probe = function()
    return {
      resting = fake.resting, zone = fake.zone, onTaxi = fake.onTaxi,
      inCombat = fake.inCombat, containers = "C_Container",
      items = "C_Item.GetItemInfo", insertLink = "ChatEdit_InsertLink",
      bagSlots = 4, timer = true,
    }
  end
end

local function freshRuntime(opts)
  opts = opts or {}
  MightiePack_TownListDB = opts.db
  T.runtime = nil
  installFakeWindow()
  installFakeAdapter()
  fake.resting = opts.resting or false
  fake.zone = opts.zone or "Goldshire"
  fake.onTaxi = false
  fake.inCombat = false
  fake.counts = opts.counts or {}
  fake.now = 100
  fake.timers = {}
  clearPrinted()
  check(T.Enable() == true, "T1: Enable returns true")
end

-- ── T1: Enable + the trigger machine on live facts ──────────────────────────
freshRuntime()
check(T.runtime ~= nil and T.runtime.db == MightiePack_TownListDB,
  "T1: Enable hydrates the runtime over the SavedVariable")
check(T.runtime.charKey == CHAR, "T1: the runtime takes the character key from the adapter")
check(type(T.runtime.trigger) == "table", "T1: the runtime owns a Trigger state")
check(type(fake.slash) == "function", "T1: the /shop handler is registered")
check(type(fake.onEvent) == "function" and #fake.events == #T.EVENTS,
  "T1: the event frame registers every event in T.EVENTS")
check(fake.events[1] == "PLAYER_ENTERING_WORLD" and fake.events[#fake.events] == "GET_ITEM_INFO_RECEIVED",
  "T1: the event list spans login -> item info")
check(T.Enable() == true and fake.onEvent ~= nil, "T1: Enable twice is harmless")

-- an empty list never pops, even on the rested edge
fake.resting = true
check(T.HandleEvent("PLAYER_UPDATE_RESTING") == "none" and win.opens == 0,
  "T1: the rested edge is silent when nothing is actionable")
fake.resting = false
T.Update()

-- one actionable restock: the rested edge pops
T.AddFromText("restock 5 Linen Cloth", 100)
local row = Engine.Rows(T.runtime.db, CHAR, fake.counts)[1]
check(row ~= nil and row.kind == "restock", "T1: the quick-add line became a restock row")
fake.resting = false
T.HandleEvent("PLAYER_UPDATE_RESTING")
fake.resting = true
check(T.HandleEvent("PLAYER_UPDATE_RESTING") == "show", "T1: the rested false->true edge pops")
check(win.opens == 1 and win.shown == true, "T1: the window was told to open")

-- dismiss latches the major zone: a doorway crossing does not re-pop
T.Dismiss()
check(win.shown == false and win.closes == 1, "T1: Dismiss closes the window")
check(T.runtime.trigger.dismissedZone == "Goldshire", "T1: Dismiss latches the major zone")
fake.resting = false
check(T.HandleEvent("PLAYER_UPDATE_RESTING") == "none", "T1: walking out is silent")
fake.resting = true
check(T.HandleEvent("PLAYER_UPDATE_RESTING") == "none" and win.opens == 1,
  "T1: crossing back into the inn does not re-pop (dismiss latch)")

-- a zone change clears the latch; the next rested edge pops again
fake.zone = "Stormwind"
check(T.HandleEvent("ZONE_CHANGED") == "none", "T1: a zone change alone does not pop")
check(T.runtime.trigger.dismissedZone == nil, "T1: a zone change clears the dismiss latch")
fake.resting = false
T.HandleEvent("PLAYER_UPDATE_RESTING")
fake.resting = true
check(T.HandleEvent("PLAYER_UPDATE_RESTING") == "show" and win.opens == 2,
  "T1: the next rested edge in the new zone pops")

-- combat auto-hides with NO latch, and the pop returns when combat ends
fake.inCombat = true
check(T.HandleEvent("PLAYER_REGEN_DISABLED") == "hide", "T1: combat hides the window")
check(win.shown == false and T.runtime.trigger.dismissedZone == nil,
  "T1: combat's hide does not set the dismiss latch")
fake.inCombat = false
check(T.HandleEvent("PLAYER_REGEN_ENABLED") == "show" and win.shown == true,
  "T1: the window returns when combat ends while still eligible")
check(win.opens == 3, "T1: the combat-end re-show is a fresh open")

-- autoPopup off: the edge is silent; on again: the next edge pops
T.Dismiss()
fake.zone = "Darnassus"
T.HandleEvent("ZONE_CHANGED") -- a new zone clears the dismiss latch
T.SetAutoPopup(false)
check(T.AutoPopup() == false, "T1: SetAutoPopup(false) persists in the store")
fake.resting = false
T.HandleEvent("PLAYER_UPDATE_RESTING")
fake.resting = true
check(T.HandleEvent("PLAYER_UPDATE_RESTING") == "none",
  "T1: auto-open off suppresses the pop")
T.SetAutoPopup(true)
fake.resting = false
T.HandleEvent("PLAYER_UPDATE_RESTING")
fake.resting = true
check(T.HandleEvent("PLAYER_UPDATE_RESTING") == "show" and win.shown == true,
  "T1: auto-open on restores the pop")

-- login while rested pops; a reload never does
freshRuntime({ resting = true, zone = "The Inn" })
T.AddFromText("restock 5 Linen Cloth", 100)
check(T.HandleEvent("PLAYER_ENTERING_WORLD", true, false) == "show" and win.shown == true,
  "T1: initial login while rested pops")
freshRuntime({ resting = true, zone = "The Inn" })
T.AddFromText("restock 5 Linen Cloth", 100)
check(T.HandleEvent("PLAYER_ENTERING_WORLD", false, true) == "none" and win.opens == 0,
  "T1: a reload never pops")
check(T.HandleEvent("PLAYER_UPDATE_RESTING") == "none",
  "T1: the reload consumed the rested edge — no pop until the next edge")

-- taxi suppresses the pop
freshRuntime({ resting = true, zone = "The Inn" })
T.AddFromText("restock 5 Linen Cloth", 100)
fake.onTaxi = true
check(T.HandleEvent("PLAYER_ENTERING_WORLD", true, false) == "none" and win.opens == 0,
  "T1: a taxi suppresses the login pop")
fake.onTaxi = false
check(T.HandleEvent("PLAYER_CONTROL_GAINED") == "none" and win.opens == 0,
  "T1: landing on the taxi's rested edge does not pop (taxi suppressed it)")

-- ── T2: bag refresh, the last item done, the BAG_UPDATE debounce ────────────
freshRuntime({ resting = true, counts = {} })
T.AddFromText("restock 5 " .. LINK_LINEN, 100)
local targetID = Engine.Rows(T.runtime.db, CHAR, fake.counts)[1].id
local badEntry, badErr = T.SetTarget(targetID, 50000)
check(badEntry == nil and type(badErr) == "string" and badErr:find("between 1 and 9999", 1, true) ~= nil,
  "T2: SetTarget refuses a target over the parser's 9999 cap (Card-1 audit F3)")
check(T.SetTarget(targetID, 0) == nil, "T2: SetTarget refuses a target below 1")
local goodEntry = T.SetTarget(targetID, 7)
check(goodEntry ~= nil and goodEntry.target == 7, "T2: an in-range target commits")
T.SetTarget(targetID, 5)
T.HandleEvent("PLAYER_ENTERING_WORLD", true, false)
check(win.shown == true, "T2: the restock pop opened the window")
fake.counts = { [2589] = 5 } -- the bags now hold the whole target
local refreshesBefore = win.refreshes
check(T.HandleEvent("BAG_UPDATE_DELAYED") == "none", "T2: BAG_UPDATE_DELAYED only refreshes")
check(win.refreshes == refreshesBefore + 1, "T2: the bag event redraws the open window")
check(win.shown == true and win.closes == 0,
  "T2: the window stays open when the last item is done (no snap-shut)")
local after = T.BuildView(T.runtime.db, CHAR, T.runtime.counts, {})
check(after.actionable == 0 and after.message == "All caught up",
  "T2: the view after the bag refresh is All caught up")

fake.timers = {}
fake.counts = { [2589] = 0 }
check(T.HandleEvent("BAG_UPDATE") == "none", "T2: BAG_UPDATE schedules a debounce")
check(#fake.timers == 1 and fake.timers[1].seconds == T.BAG_UPDATE_DEBOUNCE,
  "T2: the debounce is BAG_UPDATE_DEBOUNCE seconds")
local refreshesNow = win.refreshes
check(T.HandleEvent("BAG_UPDATE") == "none" and #fake.timers == 1,
  "T2: a second BAG_UPDATE while one is pending schedules nothing new")
fake.timers[1].fn()
check(win.refreshes == refreshesNow + 1, "T2: the debounced timer runs the refresh")
check(T.runtime.counts[2589] == 0, "T2: the refresh re-read the bags")
check(T.HandleEvent("GET_ITEM_INFO_RECEIVED") == "none"
  and win.refreshes == refreshesNow + 2, "T2: GET_ITEM_INFO_RECEIVED refreshes too")

-- ── S1: the slash surface ───────────────────────────────────────────────────
freshRuntime({ counts = {} })
clearPrinted()
T.Slash("")
check(win.toggles == 1, "S1: bare /shop toggles the window")
T.Slash("open")
check(win.opens >= 1 and win.shown == true, "S1: /shop open opens the window")
T.Slash("close")
check(win.shown == false, "S1: /shop close closes it")
T.Slash("show")
T.Slash("hide")
check(win.shown == false, "S1: /shop show / hide are the same pair")

clearPrinted()
T.Slash("auto off")
check(T.AutoPopup() == false and printedHas("auto-open in rested zones off"),
  "S1: /shop auto off stores and says so")
clearPrinted()
T.Slash("auto")
check(printedHas("auto-open in rested zones is off"), "S1: /shop auto reports the state")
T.Slash("auto on")
check(T.AutoPopup() == true, "S1: /shop auto on turns it back on")

clearPrinted()
T.Slash("add 3 " .. LINK_LINEN)
check(printedHas("TownList: added Linen Cloth"), "S1: /shop add confirms the row")
local entries = Engine.Rows(T.runtime.db, CHAR, {})
check(#entries == 1, "S1: /shop add wrote one row")

clearPrinted()
T.Slash("add shared restock 5 Linen Cloth")
check(printedHas("restock is per-character"), "S1: a restock warning prints")

clearPrinted()
T.Slash("add 5 " .. LINK_PEACE .. " shared")
check(#Engine.Rows(T.runtime.db, CHAR, {}) == 3, "S1: the shared prefix is an account row")

clearPrinted()
T.Slash("add 20")
check(printedHas("TownList: missing item name"), "S1: a parser error prints in words")
clearPrinted()
T.Slash("add")
check(printedHas("/shop add <item, qty, or note>"), "S1: bare /shop add prints its usage")

clearPrinted()
fake.counts = { [2589] = 9 }
T.Slash("add " .. LINK_LINEN)
check(printedHas("already have"), "S1: an already-held oneoff prints the satisfied notice")

clearPrinted()
local beforeClear = #Engine.Rows(T.runtime.db, CHAR, {})
T.Slash("clear")
check(printedHas("cleared") and printedHas("done row"), "S1: /shop clear reports what it removed")
check(#Engine.Rows(T.runtime.db, CHAR, {}) <= beforeClear, "S1: Clear Done only removes rows")

clearPrinted()
T.Slash("all")
check(win.peeks == 1, "S1: /shop all toggles the peek")
clearPrinted()
T.Slash("nonsense")
check(printedHas("/shop — open the TownList shopping list"), "S1: an unknown word prints the usage")

-- ── S2: the probe line ──────────────────────────────────────────────────────
freshRuntime({ resting = true, zone = "Goldshire", counts = { [2589] = 5 } })
T.AddFromText("restock 5 " .. LINK_LINEN, 100)
local line = T.ProbeLine()
check(type(line) == "string" and line:find("^townlist: ") ~= nil, "S2: the probe line leads with townlist:")
check(line:find("resting=yes", 1, true) ~= nil, "S2: the probe line reports the rested read")
check(line:find('zone="Goldshire"', 1, true) ~= nil, "S2: the probe line reports the zone")
check(line:find("containers=C_Container", 1, true) ~= nil, "S2: the probe line names the container provider")
check(line:find("items=C_Item.GetItemInfo", 1, true) ~= nil, "S2: the probe line names the item provider")
check(line:find("autoPopup=on", 1, true) ~= nil, "S2: the probe line reports the auto-open setting")
check(line:find("entries=1 actionable=0", 1, true) ~= nil,
  "S2: the probe line counts entries and actionable rows (got " .. tostring(line) .. ")")
check(pkg.TownListProbeLine == T.ProbeLine, "S2: pkg.TownListProbeLine is published for /mp status")

-- ── B4-41: callWindow surfaces errors through pkg.ReportCaughtError ─────────
do
  local reported = nil
  pkg.ReportCaughtError = function(where, err) reported = { where, tostring(err) } end
  local origRefresh = T.Window.Refresh
  T.Window.Refresh = function() error("boom-win") end
  T.Redraw()
  T.Window.Refresh = origRefresh
  pkg.ReportCaughtError = nil
  check(reported ~= nil and reported[1] == "TownList.Window.Refresh"
    and reported[2]:find("boom-win", 1, true) ~= nil,
    "B4-41: callWindow reports caught window errors via pkg.ReportCaughtError")
end

if failed == 0 then
  print("townlist_core_spec: ok (" .. checks .. " checks)")
else
  print(("townlist_core_spec: %d failure(s) out of %d checks"):format(failed, checks))
  os.exit(1)
end
