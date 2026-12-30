-- options_lazy_build_spec.lua — M-01: the Pack Settings page builds lazily on
-- first open (not during the loading screen), every Moderation closure
-- resolves the engine and its runtime at CLICK time, and Unblock from Pack
-- Settings refreshes an open Whispers window.
--
-- The defect at e56afcb: Options.lua ended with a top-level
-- pkg.SyncOptionsRows() call, so the whole page (150+ frames) was built at
-- file load — before SavedVariables and ADDON_LOADED. The Moderation closures
-- (Add / Remove / Unblock) captured `rtMod` at build time, and the Unblock
-- button never called rt.refreshWindow().
--
-- Pins (each FAILS at e56afcb where it applies):
--   L1  Options.lua at FILE LOAD creates 0 rows under the scroll content, 0
--       GameTooltip calls, and touches 0 MightiePackDB keys — counted through
--       wrappers installed on pkg.Theme, GameTooltip and a DB proxy around the
--       Options.lua chunk. (At e56afcb: the Theme row/widget count is in the
--       hundreds and the DB is read by the build; GameTooltip stays 0 since
--       Q6.) pkg.optionsBoxes is empty after the load.
--   L2  the first open — the panel's own OnShow — builds the page: the same
--       rows and states exist after the open (Touchstone / Whispers /
--       XpOverlay / ProofInspector boxes, the retention dropdown, the quick
--       reply buttons, the moderation controls), and a second
--       pkg.SyncOptionsRows() creates no new frames (the build is once).
--   L3  pkg.relayoutOptions() / pkg.SyncOptionsRows() fired before the first
--       open builds the rows rather than indexing nil, and
--       pkg.EnsureOptionsBuilt() is the idempotent build-once gate.
--   L4  pkg.Window.Open("settings") (-> W.AttachSettings) and
--       pkg.OpenOptions() are entry points that build the page.
--   L5  after the page is built, swapping W.runtime: Unblock removes the
--       block from the SWAPPED runtime, calls its refreshWindow() and adds /
--       removes keyword rules on the swapped runtime. (At e56afcb:
--       refreshWindow is never called.)
--   L6  a world where the engine was already running when Options.lua loaded
--       (the fixed head's real order: the first build happens post-Enable, on
--       first open): after the runtime is swapped, Add / Remove / Unblock all
--       act on the SWAPPED runtime, never the one that was live at build
--       time. (At e56afcb the closures captured the old runtime at load and
--       write into it.)
--
-- Run from the repo root:  lua5.1 tests/options_lazy_build_spec.lua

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

-- ── The client ─────────────────────────────────────────────────────────────
local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install({ width = 1920, height = 1080 })
GetAddOnMetadata = function(name, what)
  if name ~= "MightiePack" then return nil end
  if what == "Version" then return "9.9.9" end
  if what == "Interface" then return "16001" end
  return nil
end
tinsert, tremove, tsort = table.insert, table.remove, table.sort
format = string.format
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end

_G.ChatFrameUtil = {
  AddMessageEventFilter = function() end,
  RemoveMessageEventFilter = function() end,
}
_G.GetNumAddOns = function() return 1 end
_G.GetAddOnName = function() return "MightiePack" end
_G.PlaySound = function() end
_G.FlashClientIcon = function() end

-- Every GameTooltip method a tip() path can reach, counted (the client owns
-- the tooltip; the pack must not touch it at load).
local GTCalls = 0
for _, method in ipairs({ "SetOwner", "Show", "SetText", "AddLine", "ClearLines", "Hide" }) do
  local orig = GameTooltip[method]
  GameTooltip[method] = function(...)
    GTCalls = GTCalls + 1
    if type(orig) == "function" then return orig(...) end
  end
end

-- ── The TOC, in shipped order ──────────────────────────────────────────────
local tocFiles = {}
do
  local toc = assert(io.open(root .. "/MightiePack/MightiePack.toc", "r"))
  local text = toc:read("*a")
  toc:close()
  for line in text:gmatch("[^\r\n]+") do
    local t = line:gsub("^%s+", ""):gsub("%s+$", "")
    if t ~= "" and not t:match("^##") then tocFiles[#tocFiles + 1] = t end
  end
end

-- The Theme constructors that make a row/widget — the names the L1 count
-- watches. Text (a FontString) is counted separately: the subtitle is the one
-- FontString the page owns at file scope and is furniture, not a row.
local CONSTRUCTORS = {
  NewFrame = true, Button = true, Checkbox = true, EditBox = true, Panel = true,
  Dropdown = true, Slider = true, Rule = true, ScrollList = true,
}

-- ── A fresh world ──────────────────────────────────────────────────────────
-- opts.optionsLast: load every other TOC file first, EnableModules (the
-- Whispers runtime is then LIVE), and only then load Options.lua — the fixed
-- head's real order, and the shape that catches a build-time runtime capture.
local function newWorld(opts)
  opts = opts or {}
  local pkg = {}
  local world = { pkg = pkg, counts = {} }
  MightiePackDB = { modules = {}, seen = { firstRun = true }, bugCount = 0 }
  StatForgeDB = { ui = { scale = 1 }, firstUse = false }
  for _, name in ipairs({ "MightiePackOptionsPanel", "MightiePackWhispersKeyword",
    "MightiePackWhispersKeywordAdd" }) do
    rawset(_G, name, nil)
  end
  for slot = 1, 10 do
    rawset(_G, "MightiePackWhispersQuick" .. slot, nil)
    rawset(_G, "MightiePackWhispersQuickUp" .. slot, nil)
    rawset(_G, "MightiePackWhispersQuickDown" .. slot, nil)
    rawset(_G, "MightiePackWhispersKeywordRemove" .. slot, nil)
    rawset(_G, "MightiePackWhispersUnblock" .. slot, nil)
  end

  local function loadFile(path)
    local chunk, err = loadfile(root .. "/MightiePack/" .. path)
    check(chunk ~= nil, "loadfile " .. path .. ": " .. tostring(err))
    if not chunk then return false end
    local ok, e = pcall(chunk, "MightiePack", pkg)
    check(ok, "load " .. path .. ": " .. tostring(e))
    return ok
  end

  -- Wrap the Theme constructors, the GameTooltip counter and the DB for the
  -- duration of ONE chunk, then classify what was created under the scroll
  -- content host and restore everything.
  local function instrumentedLoadOptions()
    local T = pkg.Theme
    local saved, calls = {}, {}
    for key, fn in pairs(T) do
      if type(fn) == "function" then
        saved[key] = fn
        T[key] = function(...)
          calls[#calls + 1] = { name = key, args = { ... } }
          return fn(...)
        end
      end
    end
    local realDB = MightiePackDB
    local dbTouched = {}
    local proxy = setmetatable({}, {
      __index = function(_, key)
        dbTouched[#dbTouched + 1] = "read:" .. tostring(key)
        return realDB[key]
      end,
      __newindex = function(_, key, value)
        dbTouched[#dbTouched + 1] = "write:" .. tostring(key)
        realDB[key] = value
      end,
    })
    MightiePackDB = proxy
    GTCalls = 0
    local ok, err = pcall(loadFile, "Options.lua")
    MightiePackDB = realDB
    for key, fn in pairs(saved) do T[key] = fn end
    check(ok, "Options.lua loads with instrumentation: " .. tostring(err))

    local content = pkg.optionsScrollList
      and (pkg.optionsScrollList.child or pkg.optionsScrollList.content) or nil
    local function underContent(frame)
      local node, depth = frame, 0
      while type(node) == "table" and depth < 12 do
        if node == content then return true end
        node = rawget(node, "parent")
        depth = depth + 1
      end
      return false
    end
    local rows, texts = {}, {}
    for _, c in ipairs(calls) do
      if CONSTRUCTORS[c.name] or c.name == "Text" then
        local under = false
        for i = 1, #c.args do
          local a = c.args[i]
          if type(a) == "table" and underContent(a) then under = true end
        end
        if under then
          if c.name == "Text" then
            texts[#texts + 1] = c.name
          else
            rows[#rows + 1] = c.name
          end
        end
      end
    end
    world.counts = {
      rows = rows, texts = texts, gt = GTCalls, db = dbTouched,
      content = content,
    }
  end

  for _, path in ipairs(tocFiles) do
    if path == "Options.lua" then
      if not opts.optionsLast then instrumentedLoadOptions() end
    else
      loadFile(path)
    end
  end
  if opts.optionsLast then
    check(pcall(pkg.EnableModules), "EnableModules runs (before Options.lua loads)")
    instrumentedLoadOptions()
  else
    check(pcall(pkg.EnableModules), "EnableModules runs")
  end
  return world
end

local function openOnShow(pkg)
  local panel = pkg.optionsPanel
  check(type(panel) == "table", "the options panel exists")
  if type(panel) ~= "table" then return false end
  local onShow = type(panel.GetScript) == "function" and panel:GetScript("OnShow")
  check(type(onShow) == "function", "the panel carries its OnShow build script")
  if type(onShow) ~= "function" then return false end
  return C.FireScript(panel, "OnShow")
end

local function boxCount(boxes)
  local n = 0
  for _ in pairs(boxes or {}) do n = n + 1 end
  return n
end

-- ── L1 + L2: load creates nothing; the first open builds the same page ─────
do
  local world = newWorld()
  local pkg, counts = world.pkg, world.counts
  check(#counts.rows == 0,
    ("L1: Options.lua at file load creates 0 rows under the scroll content (got %d: %s)")
      :format(#counts.rows, table.concat(counts.rows, ", ")))
  check(#counts.texts <= 1,
    ("L1: the only FontString under the content at load is the subtitle (got %d)")
      :format(#counts.texts))
  check(counts.gt == 0,
    ("L1: Options.lua at file load makes 0 GameTooltip calls (got %d)"):format(counts.gt))
  check(#counts.db == 0,
    ("L1: Options.lua at file load touches 0 MightiePackDB keys (got %d: %s)")
      :format(#counts.db, table.concat(counts.db, ", ")))
  check(boxCount(pkg.optionsBoxes) == 0,
    ("L1: pkg.optionsBoxes is empty after the load (got %d keys)")
      :format(boxCount(pkg.optionsBoxes)))
  check(type(pkg.EnsureOptionsBuilt) == "function",
    "L1: pkg.EnsureOptionsBuilt is the published build-once gate")
  check(type(pkg.SyncOptionsRows) == "function" and type(pkg.relayoutOptions) == "function",
    "L1: the named sync paths still exist")

  -- First open: the panel's own OnShow.
  openOnShow(pkg)
  local boxes = pkg.optionsBoxes
  check(type(boxes.Touchstone) == "table", "L2: first open builds the Touchstone module row")
  check(type(boxes.WhispersHide) == "table", "L2: first open builds the Whispers hide checkbox")
  check(type(boxes.WhispersRetention) == "table", "L2: first open builds the retention dropdown")
  check(type(boxes.WhispersKeywordAdd) == "table" and type(boxes.WhispersKeywordEdit) == "table",
    "L2: first open builds the moderation keyword add row")
  check(type(boxes.XpOverlay) == "table", "L2: first open builds the XP overlay toggle")
  check(type(boxes.ProofInspector) == "table", "L2: first open builds the Proof Inspector toggle")
  check(type(rawget(_G, "MightiePackWhispersQuickUp1")) == "table"
    and type(rawget(_G, "MightiePackWhispersQuick1")) == "table",
    "L2: first open builds the quick-reply buttons and edits")
  check(boxCount(boxes) > 20,
    ("L2: first open builds the whole page (boxes=%d)"):format(boxCount(boxes)))
  -- The states read the same sources as before: module on/off, Whispers
  -- defaults, XpOverlay default on.
  if type(boxes.Touchstone) == "table" then
    check(boxes.Touchstone:GetChecked() == (pkg.IsModuleEnabled("Touchstone") == true),
      "L2: the Touchstone checkbox reads the module's enabled state")
  end
  if type(boxes.WhispersHide) == "table" then
    check(boxes.WhispersHide:GetChecked() == false,
      "L2: the Whispers hide checkbox reads the saved default (off)")
  end
  if type(boxes.XpOverlay) == "table" then
    check(boxes.XpOverlay:GetChecked() == true,
      "L2: the XP overlay checkbox reads the saved default (on)")
  end
  -- Nothing built twice: the build is once, a later sync only re-reads.
  local created = C.createCount
  pkg.SyncOptionsRows()
  check(C.createCount == created,
    ("L2: a second pkg.SyncOptionsRows() creates no new frames (%d new)")
      :format(C.createCount - created))
  check(type(pkg.EnsureOptionsBuilt) == "function" and pkg.EnsureOptionsBuilt() == false,
    "L2: pkg.EnsureOptionsBuilt() reports the page already built")
end

-- ── L3: a sync fired before the first open builds the rows ─────────────────
do
  local world = newWorld()
  local pkg = world.pkg
  check(boxCount(pkg.optionsBoxes) == 0, "L3: precondition — nothing built at load")
  local ok, err = pcall(pkg.relayoutOptions)
  check(ok, "L3: pkg.relayoutOptions() before the first open runs without error: "
    .. tostring(err))
  check(type(pkg.optionsBoxes.Touchstone) == "table"
    and type(pkg.optionsBoxes.WhispersHide) == "table",
    "L3: a sync fired before the first open builds the rows (no nil indexing)")
  check(type(pkg.EnsureOptionsBuilt) == "function" and pkg.EnsureOptionsBuilt() == false,
    "L3: the build-once gate is spent after that sync")

  -- And the nil-EditBox / unbuilt-panel shape: SyncOptionsRows on its own.
  local world2 = newWorld()
  local pkg2 = world2.pkg
  local ok2, err2 = pcall(pkg2.SyncOptionsRows)
  check(ok2, "L3: pkg.SyncOptionsRows() before the first open runs without error: "
    .. tostring(err2))
  check(type(pkg2.optionsBoxes.WhispersKeywordAdd) == "table",
    "L3: pkg.SyncOptionsRows() built the moderation controls on its own")
end

-- ── L4: Window.AttachSettings and pkg.OpenOptions build the page ───────────
do
  local world = newWorld()
  local pkg = world.pkg
  check(boxCount(pkg.optionsBoxes) == 0, "L4: precondition — nothing built at load")
  check(type(pkg.Window) == "table" and type(pkg.Window.AttachSettings) == "function",
    "L4: pkg.Window.AttachSettings exists")
  pkg.Window.Open("settings")
  check(type(pkg.optionsBoxes.Touchstone) == "table"
    and type(pkg.optionsBoxes.WhispersHide) == "table",
    "L4: the Whispers window's Settings tab (W.Open -> AttachSettings) builds the page")

  local world2 = newWorld()
  local pkg2 = world2.pkg
  check(boxCount(pkg2.optionsBoxes) == 0, "L4: precondition — nothing built at load (OpenOptions world)")
  local okO, resO = pcall(pkg2.OpenOptions)
  check(okO, "L4: pkg.OpenOptions() runs without error: " .. tostring(resO))
  check(type(pkg2.optionsBoxes.Touchstone) == "table",
    "L4: pkg.OpenOptions() builds the page")
end

-- ── Helpers for the runtime-swap pins ──────────────────────────────────────
local function freshRuntime(W, account, tag)
  local character = { activeConversationKey = nil }
  W.FillCharacterDefaults(character)
  W.FillSettingsDefaults(account.settings)
  account.conversations = account.conversations or {}
  account.blocks = account.blocks or {}
  return W.BuildRuntime({
    accountState = account,
    characterState = character,
    localProfileId = "tester-realm",
    localPlayerName = "Tester",
    localPlayerClassTag = "MAGE",
    now = function() return tag end,
    chatApi = {},
    bnetApi = {},
  })
end

local BOB = { channel = "WOW", displayName = "Bob" }

local function seedBlocksAndRules(W, rt)
  W.Moderation.BlockContact(rt, BOB, "forever")
  W.Moderation.AddKeyword("oldrule", rt)
end

local function keywordList(W, rt)
  return W.Moderation.Keywords(rt)
end

local function hasKeyword(list, want)
  for _, entry in ipairs(list or {}) do
    if entry == want then return true end
  end
  return false
end

-- ── L5: a built page acts on the SWAPPED runtime; Unblock refreshes ────────
do
  local world = newWorld()
  local pkg = world.pkg
  local W = pkg.Whispers
  local rtA = W.runtime
  check(type(rtA) == "table", "L5: precondition — the engine built a runtime at Enable")
  seedBlocksAndRules(W, rtA)
  pkg.Window.Open("settings")
  local boxes = pkg.optionsBoxes
  local unblock = boxes.WhispersUnblock1
  check(type(unblock) == "table" and unblock._blockKey == "WOW::bob",
    "L5: precondition — the blocked player has an Unblock button")
  check(type(boxes.WhispersKeywordAdd) == "table"
    and type(boxes.WhispersKeywordRemove1) == "table",
    "L5: precondition — the keyword rule has its Remove button")

  -- The runtime is swapped under the built page, as a reloaded engine would.
  local accountB = { schemaVersion = 1, conversations = {}, settings = {} }
  local rtB = freshRuntime(W, accountB, 2000000)
  seedBlocksAndRules(W, rtB)
  local refreshB = 0
  rtB.refreshWindow = function() refreshB = refreshB + 1 end
  W.runtime = rtB

  if type(unblock) == "table" then
    C.FireScript(unblock, "OnClick")
  end
  check(refreshB >= 1,
    ("L5: Unblock from Pack Settings calls the runtime's refreshWindow() (got %d)")
      :format(refreshB))
  check(accountB.blocks["WOW::bob"] == nil,
    "L5: Unblock removes the block from the swapped runtime")
  check(type(rtA.accountState.blocks["WOW::bob"]) == "table",
    "L5: the old runtime's block is untouched")

  local edit = boxes.WhispersKeywordEdit
  edit:SetText("newrule")
  C.FireScript(boxes.WhispersKeywordAdd, "OnClick")
  check(hasKeyword(keywordList(W, rtB), "newrule"),
    "L5: Add after the swap writes the rule into the swapped runtime")
  check(not hasKeyword(keywordList(W, rtA), "newrule"),
    "L5: the old runtime's rules are untouched")

  local remove1 = boxes.WhispersKeywordRemove1
  check(type(remove1) == "table" and remove1._keyword == "oldrule",
    "L5: precondition — Remove row 1 still names the first rule")
  C.FireScript(remove1, "OnClick")
  check(not hasKeyword(keywordList(W, rtB), "oldrule"),
    "L5: Remove after the swap removes the rule from the swapped runtime")
  check(hasKeyword(keywordList(W, rtA), "oldrule"),
    "L5: the old runtime keeps its rule")
end

-- ── L6: build-time runtime capture vs click-time resolution ────────────────
-- The engine is RUNNING when Options.lua loads (the fixed head's real order:
-- the first build is lazy, post-Enable), the page builds with runtime A, and
-- A is then swapped for B. Every moderation closure must act on B.
do
  local world = newWorld({ optionsLast = true })
  local pkg, counts = world.pkg, world.counts
  local W = pkg.Whispers
  local rtA = W.runtime
  check(type(rtA) == "table", "L6: precondition — the engine was running when Options.lua loaded")
  -- At the fixed head the load still builds nothing, even with a live runtime.
  check(#counts.rows == 0,
    ("L6: Options.lua with the engine running still builds 0 rows at load (got %d)")
      :format(#counts.rows))
  seedBlocksAndRules(W, rtA)
  -- First open (lazy build) — the moderation buttons are created now.
  openOnShow(pkg)
  local boxes = pkg.optionsBoxes
  local unblock = boxes.WhispersUnblock1
  local remove1 = boxes.WhispersKeywordRemove1
  check(type(unblock) == "table" and unblock._blockKey == "WOW::bob",
    "L6: precondition — the Unblock button exists after the first open")
  check(type(remove1) == "table" and remove1._keyword == "oldrule",
    "L6: precondition — the Remove button exists after the first open")
  check(type(boxes.WhispersKeywordAdd) == "table",
    "L6: precondition — the Add button exists after the first open")

  local accountB = { schemaVersion = 1, conversations = {}, settings = {} }
  local rtB = freshRuntime(W, accountB, 3000000)
  seedBlocksAndRules(W, rtB)
  local refreshB = 0
  rtB.refreshWindow = function() refreshB = refreshB + 1 end
  W.runtime = rtB

  -- Add: must land in B, never in the runtime that was live at build time.
  boxes.WhispersKeywordEdit:SetText("newrule")
  C.FireScript(boxes.WhispersKeywordAdd, "OnClick")
  check(hasKeyword(keywordList(W, rtB), "newrule"),
    "L6: Add resolves W.runtime at click time (the rule lands in the swapped runtime)")
  check(not hasKeyword(keywordList(W, rtA), "newrule"),
    "L6: Add does not write into the build-time runtime")

  -- Unblock: must clear B's block and refresh B's window.
  if type(unblock) == "table" then C.FireScript(unblock, "OnClick") end
  check(accountB.blocks["WOW::bob"] == nil,
    "L6: Unblock resolves W.runtime at click time (the swapped runtime loses the block)")
  check(type(rtA.accountState.blocks["WOW::bob"]) == "table",
    "L6: Unblock does not clear the build-time runtime's block")
  check(refreshB >= 1,
    ("L6: Unblock refreshes the swapped runtime's window (got %d)"):format(refreshB))

  -- Remove: must remove from B, never from A.
  local rm = boxes.WhispersKeywordRemove1
  check(type(rm) == "table" and rm._keyword == "oldrule",
    "L6: precondition — Remove row 1 still names the rule the swapped runtime holds")
  if type(rm) == "table" then C.FireScript(rm, "OnClick") end
  check(not hasKeyword(keywordList(W, rtB), "oldrule"),
    "L6: Remove resolves W.runtime at click time (the rule goes from the swapped runtime)")
  check(hasKeyword(keywordList(W, rtA), "oldrule"),
    "L6: Remove does not remove from the build-time runtime")
end

print(("-- options_lazy_build_spec: %d checks, %d failed"):format(checks, failed))
io.stdout:flush()
if failed > 0 then
  os.exit(1)
end
