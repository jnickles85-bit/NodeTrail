-- whispers_settings_surface_spec.lua — W-03: the Whispers settings surface.
--
-- Eleven of the module's twelve saved settings used to be reachable only by
-- hand-editing MightiePackWhisperDB. The pack Settings page now carries a
-- WHISPERS section wired to the ONE settings table the engine reads.
--
-- Pins (page -> the engine's settings table -> the behaviour the engine runs):
--   S1  the section renders while the Whispers module is on: a control for
--       hideFromDefaultChat, autoOpenIncoming, autoOpenOutgoing,
--       playSoundOnWhisper, playSoundOnSend, flashTaskbarOnWhisper, and the
--       retention days control; the storage caps (200 messages / 100 chats)
--       are NOT on the page and no click ever touches them; the section sits
--       under the modules card and FEATURES re-flows under it, no overlap;
--   S2  hideFromDefaultChat: the checkbox and /wm hide stay in sync BOTH
--       ways — the click registers the chat filters at once and /wm hide
--       reads it back; /wm hide on|off reticks the box with no manual
--       refresh; the engine's table is the only store;
--   S3  A8 sound coupling from the page: with playSoundOnWhisper nil the box
--       shows the EFFECTIVE value (ticked while hide is on) and ticking hide
--       flips the box; unticking writes an explicit false that wins over the
--       coupling and survives hide off/on; the page and /wm produce the same
--       saved state and the same effective value; AlertIncoming obeys it;
--   S4  autoOpenIncoming / autoOpenOutgoing: the click writes the engine's
--       table and the real ingest path opens (or leaves closed) the window;
--   S5  playSoundOnSend / flashTaskbarOnWhisper: the click reaches
--       PlaySentSound / AlertIncoming's sound and taskbar flash, no reload;
--   S6  retention days: ONE control writes BOTH messageMaxAge and
--       conversationMaxAge (7 days => 604800); the running store's config is
--       updated in place and the expiry pass runs immediately (a 10-day-old
--       conversation goes, a fresh one stays); "Never delete" writes
--       FOREVER_SECONDS; the face labels the saved value ("30 days" default);
--   S7  the section hides while the Whispers module is off, and the FEATURES
--       heading re-flows under the modules card;
--   S8  source: the Whispers block in Options.lua never touches
--       MightiePackWhisperDB itself, never names the storage caps or the age
--       fields, and writes only through the engine's setters.
--
-- Run from the repo root:  lua5.1 tests/whispers_settings_surface_spec.lua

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

-- ── The client harness: the real TOC, the real modules, the real page ───────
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

-- The client's chat-filter API (Filters.IsAvailable / Add / Remove) and the
-- installed-addon enumeration (the standalone guard reads it: only MightiePack
-- is installed, so the module runs).
local addFilterCalls, removeFilterCalls = 0, 0
_G.ChatFrameUtil = {
  AddMessageEventFilter = function() addFilterCalls = addFilterCalls + 1 end,
  RemoveMessageEventFilter = function() removeFilterCalls = removeFilterCalls + 1 end,
}
_G.GetNumAddOns = function() return 1 end
_G.GetAddOnName = function() return "MightiePack" end

-- The two sound surfaces the engine plays through, and one clock for both the
-- runtime and Retention.resolveNow.
local sounds = {}
_G.PlaySound = function(id) sounds[#sounds + 1] = id end
local flashes = 0
_G.FlashClientIcon = function() flashes = flashes + 1 end
local clock = 1700000000
_G.time = function() return clock end

local pkg = {}
local function loadFile(path)
  if not path:match("%.lua$") then return end
  local chunk, err = loadfile(root .. "/MightiePack/" .. path)
  check(chunk ~= nil, "loadfile " .. path .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. path .. ": " .. tostring(e))
end

MightiePackDB = { modules = {}, seen = { firstRun = true }, bugCount = 0 }
local toc = assert(io.open(root .. "/MightiePack/MightiePack.toc", "r"))
local tocText = toc:read("*a")
toc:close()
for line in tocText:gmatch("[^\r\n]+") do
  local t = line:gsub("^%s+", ""):gsub("%s+$", "")
  if t ~= "" and not t:match("^##") then loadFile(t) end
end
check(pcall(pkg.EnableModules), "EnableModules runs")
local W = pkg.Whispers
local rt = type(W) == "table" and W.runtime or nil
check(type(W) == "table" and type(rt) == "table", "the Whispers engine is running")
check(pkg.IsModuleEnabled("Whispers") == true and pkg.IsModuleInert("Whispers") == false,
  "precondition: Whispers is enabled and not inert")
local settings = type(MightiePackWhisperDB) == "table" and MightiePackWhisperDB.settings or nil
check(type(settings) == "table", "the engine's settings table exists")
check(rt.accountState == MightiePackWhisperDB and rt.accountState.settings == settings,
  "the running engine reads the account store's own settings table")

-- The player opens the Settings page: the one named path (pkg.SyncOptionsRows
-- through the window's tab activation).
pkg.Window.Open("settings")
local boxes = pkg.optionsBoxes
check(type(boxes) == "table", "the pack options boxes exist")

local function textsUnder(frame, out)
  out = out or {}
  if type(frame) ~= "table" or type(frame.GetChildren) ~= "function" then return out end
  for _, kid in ipairs(frame:GetChildren()) do
    if type(kid) == "table" and type(kid.GetText) == "function" then
      local ok, t = pcall(kid.GetText, kid)
      if ok and type(t) == "string" and t ~= "" then out[#out + 1] = t end
    end
    textsUnder(kid, out)
  end
  return out
end
local function findText(needle)
  local text = textsUnder(pkg.optionsPanel)
  for i = 1, #text do
    if text[i] == needle then return true end
  end
  return false
end

-- ── S1: the section, its controls, and no tuning constants ──────────────────
local FLAG_BOXES = {
  { box = "WhispersHide", key = "hideFromDefaultChat" },
  { box = "WhispersAutoOpenIncoming", key = "autoOpenIncoming" },
  { box = "WhispersAutoOpenOutgoing", key = "autoOpenOutgoing" },
  { box = "WhispersPlaySound", key = "playSoundOnWhisper" },
  { box = "WhispersPlaySoundSend", key = "playSoundOnSend" },
  { box = "WhispersFlashTaskbar", key = "flashTaskbarOnWhisper" },
  -- Bundle A-2: the /who lookup gate.
  { box = "WhispersWhoLookups", key = "whoLookups" },
  -- Bundle B behaviour toggles.
  { box = "WhispersEscCloses", key = "escClosesWindow" },
  { box = "WhispersLockPosition", key = "lockWindowPosition" },
  { box = "WhispersHideOnCombat", key = "hideOnCombat" },
  { box = "WhispersDimWhenMoving", key = "dimWhenMoving" },
  { box = "WhispersAutoFocus", key = "autoFocusChatInput" },
  { box = "WhispersDeselectAfterSend", key = "deselectAfterSend" },
  { box = "WhispersShowLevels", key = "showPlayerLevels" },
}
check(findText("WHISPERS"), "S1: the Settings page carries the WHISPERS section heading")
for _, entry in ipairs(FLAG_BOXES) do
  local cb = boxes[entry.box]
  check(type(cb) == "table", "S1: the page carries a control for " .. entry.key .. " (" .. entry.box .. ")")
  if type(cb) == "table" then
    check(cb:IsShown() == true, "S1: " .. entry.box .. " is shown while the Whispers module is on")
    local row = cb:GetParent()
    check(type(row) == "table" and row:IsShown() == true, "S1: the " .. entry.box .. " row is shown")
  end
end
local retention = boxes.WhispersRetention
check(type(retention) == "table" and type(retention.button) == "table",
  "S1: the page carries the retention days dropdown")
-- On unmodified main none of these controls exist: report the missing section
-- cleanly instead of raising on the next line.
do
  local missing = nil
  for _, entry in ipairs(FLAG_BOXES) do
    if type(boxes[entry.box]) ~= "table" then missing = entry.box break end
  end
  if missing == nil and type(retention) ~= "table" then missing = "WhispersRetention" end
  if missing ~= nil then
    print(("whispers_settings_surface_spec: %d failure(s) of %d checks (the page has no %s control — no Whispers settings section)")
      :format(failed, checks, missing))
    os.exit(1)
  end
end
check(findText("Keep whisper history"), "S1: the retention control is labelled in words")
check(settings.maxMessagesPerConversation == 200 and settings.maxConversations == 100,
  "S1: the storage caps start at the engine's defaults (200 / 100)")
-- Bundle B: the caps and the sound picks are page controls now.
for _, box in ipairs({ "WhispersMaxMessages", "WhispersMaxContacts",
  "WhispersIncomingSound", "WhispersSentSound" }) do
  local dd = boxes[box]
  check(type(dd) == "table" and type(dd.button) == "table",
    "S1: the page carries the Bundle B control " .. box)
  if type(dd) == "table" and type(dd.button) == "table" then
    check(dd.button:IsShown() == true, "S1: " .. box .. " is shown while the Whispers module is on")
  end
end
check(findText("Max messages per chat") and findText("Max contacts"),
  "S1: the cap controls are labelled in words")
check(settings.messageMaxAge == 2592000 and settings.conversationMaxAge == 2592000,
  "S1: the retention defaults are the engine's 30 days (2592000 s)")

-- Geometry: the heading is under the modules card, the rows under the heading,
-- and the FEATURES heading re-flows under the last Whispers row — no hole, no
-- overlap (the section is a real row of the page, not a floating overlay).
local moduleCard = boxes.Touchstone and boxes.Touchstone:GetParent() or nil
check(type(moduleCard) == "table", "S1: the modules card is found")
local function findFrameByText(needle)
  local function walk(node, depth)
    if type(node) ~= "table" or depth > 6 then return nil end
    if type(node.GetText) == "function" then
      local ok, t = pcall(node.GetText, node)
      if ok and t == needle then return node end
    end
    if type(node.GetChildren) == "function" then
      for _, kid in ipairs(node:GetChildren()) do
        local hit = walk(kid, depth + 1)
        if hit then return hit end
      end
    end
    return nil
  end
  return walk(pkg.optionsPanel, 0)
end
local cardRect = C.Rect(moduleCard or pkg.optionsPanel)
local headFrame = findFrameByText("WHISPERS")
check(type(headFrame) == "table", "S1: the WHISPERS heading frame is in the panel")
local featuresFrame = findFrameByText("FEATURES")
check(type(featuresFrame) == "table", "S1: the FEATURES heading frame is in the panel")
local retRow = retention and type(retention.button) == "table" and retention.button:GetParent() or nil
check(type(retRow) == "table", "S1: the retention row frame is found")
if type(headFrame) == "table" and type(retRow) == "table" then
  local headRect = C.Rect(headFrame)
  local retRect = C.Rect(retRow)
  check(headRect.top <= cardRect.bottom + 0.5,
    ("S1: the WHISPERS heading sits below the modules card (heading top %.1f, card bottom %.1f)")
      :format(headRect.top, cardRect.bottom))
  check(retRect.top <= headRect.bottom,
    "S1: the last Whispers row sits below the WHISPERS heading")
  check(not C.Overlaps(retRow, moduleCard), "S1: the Whispers rows do not overlap the modules card")
  for _, entry in ipairs(FLAG_BOXES) do
    local cb = boxes[entry.box]
    if type(cb) == "table" then
      check(not C.Overlaps(cb:GetParent(), retRow),
        "S1: the " .. entry.box .. " row does not overlap the retention row")
      check(not C.Overlaps(cb:GetParent(), moduleCard),
        "S1: the " .. entry.box .. " row does not overlap the modules card")
    end
  end
  if type(featuresFrame) == "table" then
    local featRect = C.Rect(featuresFrame)
    check(not C.Overlaps(featuresFrame, retRow),
      "S1: the FEATURES heading does not overlap the last Whispers row")
    check(featRect.top <= retRect.bottom + 0.5,
      ("S1: FEATURES re-flows under the Whispers section (FEATURES top %.1f, row bottom %.1f)")
        :format(featRect.top, retRect.bottom))
  end
end

-- ── S2: hideFromDefaultChat — the checkbox and /wm hide in sync both ways ───
check(boxes.WhispersHide:GetChecked() == false,
  "S2: hide starts unticked (hideFromDefaultChat defaults OFF)")
local addsBefore = addFilterCalls
boxes.WhispersHide:SetChecked(true)
C.FireScript(boxes.WhispersHide, "OnClick")
check(settings.hideFromDefaultChat == true,
  "S2: ticking the box writes hideFromDefaultChat = true into the engine's settings table")
check(W.Filters.AreRegistered() == true and rt.isHidingWhispers() == true,
  "S2: the chat filters register at once (no reload)")
check(addFilterCalls > addsBefore, "S2: the client's filter API was actually called")
C.ClearChat()
W.Slash("hide")
check(C.ChatHas("currently on"), "/wm hide reads the box's write back (currently on)")
C.ClearChat()
W.Slash("hide off")
check(settings.hideFromDefaultChat == false, "/wm hide off writes the engine's settings table")
check(boxes.WhispersHide:GetChecked() == false,
  "/wm hide off reticks the checkbox with no manual refresh")
check(W.Filters.AreRegistered() == false and rt.isHidingWhispers() == false,
  "/wm hide off unregisters the chat filters at once")
C.ClearChat()
W.Slash("hide on")
check(settings.hideFromDefaultChat == true, "/wm hide on writes the engine's settings table")
check(boxes.WhispersHide:GetChecked() == true,
  "/wm hide on reticks the checkbox with no manual refresh")
check(W.Filters.AreRegistered() == true, "/wm hide on registers the chat filters at once")
C.ClearChat()
W.Slash("hide")
check(C.ChatHas("currently on"), "/wm hide reads the slash write back (currently on)")
-- And the click path again: off -> the slash reads off.
boxes.WhispersHide:SetChecked(false)
C.FireScript(boxes.WhispersHide, "OnClick")
check(settings.hideFromDefaultChat == false, "S2: unticking the box writes false")
C.ClearChat()
W.Slash("hide")
check(C.ChatHas("currently off"), "/wm hide reads the box's untick back (currently off)")
check(W.Filters.AreRegistered() == false, "S2: unticking the box unregisters the filters")

-- ── S3: A8 sound coupling, identical from the page or from /wm ──────────────
-- Fresh state: hide off, playSoundOnWhisper never saved (nil).
check(settings.playSoundOnWhisper == nil, "S3: playSoundOnWhisper starts unsaved (nil = the A8 default)")
check(W.EffectivePlaySoundOnWhisper(settings) == false, "S3: nil + hide off => effective OFF")
check(boxes.WhispersPlaySound:GetChecked() == false, "S3: the sound box shows the effective OFF")

-- Tick hide on the page: the sound box must flip itself (effective true) while
-- the saved value stays nil — the coupling is shown, not baked in.
boxes.WhispersHide:SetChecked(true)
C.FireScript(boxes.WhispersHide, "OnClick")
check(W.EffectivePlaySoundOnWhisper(settings) == true, "S3: hide on + nil => effective ON (A8)")
check(settings.playSoundOnWhisper == nil, "S3: ticking hide leaves playSoundOnWhisper unsaved (nil)")
check(boxes.WhispersPlaySound:GetChecked() == true,
  "S3: the sound box flips itself to the effective ON when hide is ticked")

-- Unticking the sound box writes an EXPLICIT false, which wins over A8.
boxes.WhispersPlaySound:SetChecked(false)
C.FireScript(boxes.WhispersPlaySound, "OnClick")
check(settings.playSoundOnWhisper == false, "S3: unticking the sound box saves an explicit false")
check(W.EffectivePlaySoundOnWhisper(settings) == false,
  "S3: an explicit saved false wins over the A8 coupling (effective OFF)")
-- ... and survives hide off -> on, from the page and from /wm alike.
boxes.WhispersHide:SetChecked(false)
C.FireScript(boxes.WhispersHide, "OnClick")
C.ClearChat()
W.Slash("hide on")
check(settings.playSoundOnWhisper == false and W.EffectivePlaySoundOnWhisper(settings) == false,
  "S3: after /wm hide on the explicit false still wins")
check(boxes.WhispersPlaySound:GetChecked() == false,
  "S3: the sound box stays unticked after /wm hide on (explicit false wins)")

-- Now the page's tick: an explicit true, effective ON even with hide off.
boxes.WhispersHide:SetChecked(false)
C.FireScript(boxes.WhispersHide, "OnClick")
boxes.WhispersPlaySound:SetChecked(true)
C.FireScript(boxes.WhispersPlaySound, "OnClick")
check(settings.playSoundOnWhisper == true, "S3: ticking the sound box saves an explicit true")
check(W.EffectivePlaySoundOnWhisper(settings) == true,
  "S3: explicit true is effective ON with hide off")

-- The same state from either surface: page path vs slash path.
local function pageHide(on)
  boxes.WhispersHide:SetChecked(on)
  C.FireScript(boxes.WhispersHide, "OnClick")
  return settings.hideFromDefaultChat, W.EffectivePlaySoundOnWhisper(settings),
    boxes.WhispersPlaySound:GetChecked()
end
local function slashHide(on)
  W.Slash(on and "hide on" or "hide off")
  return settings.hideFromDefaultChat, W.EffectivePlaySoundOnWhisper(settings),
    boxes.WhispersPlaySound:GetChecked()
end
-- Explicit true + hide on, then hide off: both paths agree.
local p1, p2, p3 = pageHide(true)
local s1, s2, s3 = slashHide(true)
check(p1 == s1 and p2 == s2 and p3 == s3,
  "S3: page and /wm hide on give the same saved state, effective value and box")
local p4, p5, p6 = pageHide(false)
local s4, s5, s6 = slashHide(false)
check(p4 == s4 and p5 == s5 and p6 == s6,
  "S3: page and /wm hide off give the same saved state, effective value and box")

-- And what the engine actually does: AlertIncoming plays the sound only when
-- the effective value is on, and flashes the taskbar unless it was turned off.
local function alertOnce(key, isActive)
  clock = clock + 10
  sounds = {}
  flashes = 0
  local fired = W.AlertIncoming(rt, key, {
    kind = "user", direction = "in", id = "probe-" .. tostring(clock), sentAt = clock, text = "hi",
  }, isActive == true)
  return fired
end
-- hide off + explicit true => sound plays.
pageHide(false)
alertOnce("wow::WOW::s3a")
check(#sounds == 1 and sounds[1] == 5274, "S3: effective ON plays the ping sound (5274)")
-- explicit false while hide on => no sound (the coupling does not override it).
boxes.WhispersPlaySound:SetChecked(false)
C.FireScript(boxes.WhispersPlaySound, "OnClick")
pageHide(true)
alertOnce("wow::WOW::s3b")
check(#sounds == 0, "S3: explicit false + hide on plays NO sound")
-- nil + hide on (the raw A8 default) => sound plays.
boxes.WhispersPlaySound:SetChecked(true)
C.FireScript(boxes.WhispersPlaySound, "OnClick")
check(settings.playSoundOnWhisper == true, "S3: the sound box can be ticked back on")
-- Reset to the pristine coupled state the way a fresh profile has it, and
-- prove the engine's own default still holds.
settings.playSoundOnWhisper = nil
pkg.SyncOptionsRows()
check(W.EffectivePlaySoundOnWhisper(settings) == true and boxes.WhispersPlaySound:GetChecked() == true,
  "S3: nil + hide on reads effective ON and the box paints it")
alertOnce("wow::WOW::s3c")
check(#sounds == 1 and sounds[1] == 5274, "S3: the A8 default plays the ping sound with hide on")

-- ── S4: autoOpenIncoming / autoOpenOutgoing through the real ingest path ────
check(settings.autoOpenIncoming == false and settings.autoOpenOutgoing == false,
  "S4: auto-open starts off (the engine's defaults)")
check(rt.isWindowVisible() == false, "S4: precondition: the Whispers window is closed")
local function whisperArgs(text, name, lineID, guid)
  return text, name, "Common", nil, nil, nil, 0, 0, "", 0, lineID, guid
end
-- Off: an incoming whisper does not open the window.
W.Ingest.HandleEvent(rt, "CHAT_MSG_WHISPER", whisperArgs("hi", "Alice", 1, "Player-1-1"))
check(rt.isWindowVisible() == false, "S4: with autoOpenIncoming off an incoming whisper leaves the window closed")
-- Tick the box: the same event now opens it, with no reload.
boxes.WhispersAutoOpenIncoming:SetChecked(true)
C.FireScript(boxes.WhispersAutoOpenIncoming, "OnClick")
check(settings.autoOpenIncoming == true, "S4: ticking autoOpenIncoming writes the engine's settings table")
W.Ingest.HandleEvent(rt, "CHAT_MSG_WHISPER", whisperArgs("yo", "Bob", 2, "Player-1-2"))
check(rt.isWindowVisible() == true, "S4: autoOpenIncoming opens the window on the next incoming whisper (no reload)")
if type(W.Window) == "table" and type(W.Window.Hide) == "function" then W.Window.Hide() end
check(rt.isWindowVisible() == false, "S4: the window closes again")
-- Untick incoming, tick outgoing: our own send echo opens it.
boxes.WhispersAutoOpenIncoming:SetChecked(false)
C.FireScript(boxes.WhispersAutoOpenIncoming, "OnClick")
boxes.WhispersAutoOpenOutgoing:SetChecked(true)
C.FireScript(boxes.WhispersAutoOpenOutgoing, "OnClick")
check(settings.autoOpenIncoming == false and settings.autoOpenOutgoing == true,
  "S4: the two auto-open flags are independent")
W.Ingest.HandleEvent(rt, "CHAT_MSG_WHISPER", whisperArgs("nope", "Dana", 3, "Player-1-3"))
check(rt.isWindowVisible() == false, "S4: with only autoOpenOutgoing on an incoming whisper leaves the window closed")
W.Ingest.HandleEvent(rt, "CHAT_MSG_WHISPER_INFORM", whisperArgs("hey", "Carol", 4, nil))
check(rt.isWindowVisible() == true, "S4: autoOpenOutgoing opens the window on our own send (no reload)")
if type(W.Window) == "table" and type(W.Window.Hide) == "function" then W.Window.Hide() end

-- ── S5: playSoundOnSend and flashTaskbarOnWhisper ───────────────────────────
check(settings.playSoundOnSend == false, "S5: playSoundOnSend starts off")
check(settings.flashTaskbarOnWhisper == true, "S5: flashTaskbarOnWhisper starts on (the engine's default)")
check(boxes.WhispersFlashTaskbar:GetChecked() == true, "S5: the taskbar box shows the default ON")
sounds = {}
check(W.PlaySentSound(rt) == false and #sounds == 0, "S5: with playSoundOnSend off a send plays no sound")
boxes.WhispersPlaySoundSend:SetChecked(true)
C.FireScript(boxes.WhispersPlaySoundSend, "OnClick")
check(settings.playSoundOnSend == true, "S5: ticking playSoundOnSend writes the engine's settings table")
sounds = {}
check(W.PlaySentSound(rt) == true and #sounds == 1 and sounds[1] == 6674,
  "S5: a send now plays the sent sound (chime 6674) with no reload")
boxes.WhispersPlaySoundSend:SetChecked(false)
C.FireScript(boxes.WhispersPlaySoundSend, "OnClick")
check(settings.playSoundOnSend == false and W.PlaySentSound(rt) == false, "S5: unticking stops the sent sound")

-- Flash: default on (flashes), unticked (no flash), ticked again (flashes).
pageHide(false)
boxes.WhispersPlaySound:SetChecked(false)
C.FireScript(boxes.WhispersPlaySound, "OnClick")
alertOnce("wow::WOW::s5a")
check(flashes == 1, "S5: the taskbar flashes by default on an incoming whisper")
boxes.WhispersFlashTaskbar:SetChecked(false)
C.FireScript(boxes.WhispersFlashTaskbar, "OnClick")
check(settings.flashTaskbarOnWhisper == false, "S5: unticking flashTaskbarOnWhisper writes the engine's settings table")
alertOnce("wow::WOW::s5b")
check(flashes == 0, "S5: with the box unticked an incoming whisper does not flash the taskbar (no reload)")
boxes.WhispersFlashTaskbar:SetChecked(true)
C.FireScript(boxes.WhispersFlashTaskbar, "OnClick")
alertOnce("wow::WOW::s5c")
check(flashes == 1, "S5: ticking the box back on flashes again")

-- Bundle A-2: the /who lookup toggle — on by default, the click writes
-- whoLookups through the engine's setter and the lookup gate reads it live.
local whoBox = boxes.WhispersWhoLookups
check(type(whoBox) == "table" and whoBox:GetChecked() == true,
  "S5: the Look up players with /who box shows the default ON")
whoBox:SetChecked(false)
C.FireScript(whoBox, "OnClick")
check(settings.whoLookups == false and W.Who.IsEnabled(rt) == false,
  "S5: unticking Look up players with /who writes whoLookups = false and the gate reads closed")
whoBox:SetChecked(true)
C.FireScript(whoBox, "OnClick")
check(settings.whoLookups == true and W.Who.IsEnabled(rt) == true,
  "S5: re-ticking writes whoLookups = true and the gate reads open")

-- ── S6: retention days — one control, both age fields, applied at once ──────
check(retention.button:GetText() == "30 days", "S6: the retention face reads the saved value (30 days)")
-- Seed the live store with a conversation 10 days idle and one fresh.
local now = clock
local function seedConversation(key, name, ageSeconds)
  MightiePackWhisperDB.conversations[key] = {
    key = key, channel = "WOW", displayName = name,
    lastActivityAt = now - ageSeconds,
    lastIncomingAt = now - ageSeconds,
    messages = {
      { id = "seed-" .. key, kind = "user", direction = "in",
        sentAt = now - ageSeconds, text = "older line" },
    },
  }
end
seedConversation("wow::WOW::ten-days", "Ten", 10 * 86400)
seedConversation("wow::WOW::fresh", "Fresh", 60)
check(rt.store.config.messageMaxAge == 2592000 and rt.store.config.conversationMaxAge == 2592000,
  "S6: the running store starts on the 30-day config")

local function pickRetention(value)
  C.FireScript(retention.button, "OnClick")
  check(retention.menu:IsShown() == true, "S6: clicking the retention face opens its menu")
  local target = nil
  for _, row in ipairs(retention.rows) do
    if row:IsShown() and type(row._entry) == "table" and row._entry.value == value then
      target = row
    end
  end
  check(target ~= nil, "S6: the menu lists the " .. tostring(value) .. " choice")
  if target then C.FireScript(target, "OnClick") end
end

pickRetention(7)
check(settings.messageMaxAge == 604800 and settings.conversationMaxAge == 604800,
  "S6: picking 7 days writes BOTH messageMaxAge and conversationMaxAge = 604800 s")
check(rt.store.config.messageMaxAge == 604800 and rt.store.config.conversationMaxAge == 604800,
  "S6: the running store's config takes the new age limits in place (no reload)")
check(retention.button:GetText() == "7 days", "S6: the face now reads 7 days")
check(rt.store.conversations["wow::WOW::ten-days"] == nil and
  MightiePackWhisperDB.conversations["wow::WOW::ten-days"] == nil,
  "S6: the 10-day-idle conversation is gone at once (the expiry pass ran on the selection)")
check(rt.store.conversations["wow::WOW::fresh"] ~= nil,
  "S6: the fresh conversation is kept")

pickRetention("forever")
check(settings.messageMaxAge == W.Retention.FOREVER_SECONDS and
  settings.conversationMaxAge == W.Retention.FOREVER_SECONDS,
  "S6: 'Never delete' writes the module's FOREVER_SECONDS to both age fields")
check(rt.store.config.conversationMaxAge == W.Retention.FOREVER_SECONDS,
  "S6: the running store follows 'Never delete' too")
check(retention.button:GetText() == "Never delete", "S6: the face reads Never delete")
check(rt.store.conversations["wow::WOW::fresh"] ~= nil, "S6: the fresh conversation survives")

-- A hand-edited value (two age fields disagreeing, or odd days) stays honest.
MightiePackWhisperDB.settings.messageMaxAge = 5 * 86400
pkg.SyncOptionsRows()
check(retention.button:GetText() == "Custom",
  "S6: two disagreeing age fields show as Custom rather than a claimed single value")
MightiePackWhisperDB.settings.conversationMaxAge = 5 * 86400
pkg.SyncOptionsRows()
check(retention.button:GetText() == "5 days", "S6: a hand-edited 5-day value reads 5 days")

-- The engine refuses a nonsense days value; the page never sends one.
local nanDays = 0 / 0
check(W.SetRetentionDays(0) == nil and W.SetRetentionDays("abc") == nil
  and W.SetRetentionDays(nanDays) == nil and W.SetRetentionDays(math.huge) == nil
  and W.SetRetentionDays(-math.huge) == nil,
  "S6: a non-positive / non-numeric / NaN / non-finite days value writes nothing")
check(settings.messageMaxAge == 5 * 86400, "S6: the refused write left the settings untouched")

-- B4-60b: /mpw hide no-arg status reads W.ActiveSettings(rt), not accountState.settings directly.
do
  local savedRt = W.runtime
  local savedActive = W.ActiveSettings
  local savedPrint = pkg.Print
  local lines = {}
  pkg.Print = function(msg) lines[#lines + 1] = tostring(msg) end
  W.runtime = { accountState = { settings = { hideFromDefaultChat = false } } }
  W.ActiveSettings = function() return { hideFromDefaultChat = true } end
  W.Slash("hide")
  pkg.Print = savedPrint
  W.ActiveSettings = savedActive
  W.runtime = savedRt
  check(#lines == 1 and lines[1]:find("currently on", 1, true) ~= nil,
    "B4-60b: bare /mpw hide reports W.ActiveSettings(rt) state (" .. tostring(lines[1]) .. ")")
end

-- Bundle B: the storage caps ARE user settings now (W.SetCap, clamped,
-- applied to the running store without a reload) — and the flag write
-- path still refuses them, since caps are numbers, not booleans.
check(W.SetUserSetting("maxMessagesPerConversation", true) == nil
  and W.SetUserSetting("maxConversations", true) == nil,
  "S1: caps are refused by the boolean flag write path (they go through SetCap)")
check(W.SetCap("maxMessagesPerConversation", 50) == 50, "S1: SetCap stores 50 messages")
check(rt.store.config.maxMessagesPerConversation == 50,
  "S1: the cap reaches the running store's config at once")
check(W.SetCap("maxMessagesPerConversation", 200) == 200
  and W.SetCap("maxConversations", 100) == 100,
  "S1: the caps restore to the engine defaults")
check(settings.maxMessagesPerConversation == 200 and settings.maxConversations == 100,
  "S1: the storage caps are back at 200 / 100 after the drive")

-- ── S7: hidden while the module is off; FEATURES re-flows under the card ────
pkg.SetModuleEnabled("Whispers", false)
pkg.SyncOptionsRows()
for _, entry in ipairs(FLAG_BOXES) do
  local cb = boxes[entry.box]
  if type(cb) == "table" then
    check(cb:IsShown() == false and cb:GetParent():IsShown() == false,
      "S7: " .. entry.box .. " hides while the Whispers module is off")
  end
end
check(type(retention.button) == "table" and retention.button:IsShown() == false,
  "S7: the retention control hides while the Whispers module is off")
local featOff = findFrameByText("FEATURES")
check(type(featOff) == "table" and featOff:IsShown() == true,
  "S7: the FEATURES heading is still shown")
if type(featOff) == "table" and type(moduleCard) == "table" then
  local fr, cr = C.Rect(featOff), C.Rect(moduleCard)
  check(not C.Overlaps(featOff, moduleCard),
    "S7: with the section hidden FEATURES moves back under the modules card (no hole, no overlap)")
  check(fr.top <= cr.bottom, "S7: FEATURES sits at or below the modules card's bottom when Whispers is off")
  if type(retRow) == "table" then
    check(fr.top > C.Rect(retRow).top,
      "S7: FEATURES moved up above where the hidden Whispers rows still sit")
  end
end
-- Back on: the section returns.
pkg.SetModuleEnabled("Whispers", true)
pkg.EnableModules()
pkg.SyncOptionsRows()
check(boxes.WhispersHide:IsShown() == true and boxes.WhispersHide:GetParent():IsShown() == true,
  "S7: turning Whispers back on shows the section again")
if type(featOff) == "table" and type(retRow) == "table" then
  local fr, rr = C.Rect(featOff), C.Rect(retRow)
  check(fr.top <= rr.bottom + 0.5 and not C.Overlaps(featOff, retRow),
    "S7: FEATURES moves under the Whispers section again when the module is back on")
end

-- ── S8: the page never touches the store itself (no second source of truth) ─
local optionsSrc = readFile(root .. "/MightiePack/Options.lua") or ""
local blockStart = optionsSrc:find("-- ── WHISPERS: the module's saved settings", 1, true)
local blockEnd = optionsSrc:find("-- ── XP BAR: the turn-in overlay", 1, true)
check(blockStart ~= nil and blockEnd ~= nil and blockEnd > blockStart,
  "S8: the Whispers block is found in Options.lua")
if blockStart and blockEnd and blockEnd > blockStart then
  local block = optionsSrc:sub(blockStart, blockEnd)
  local codeLines = {}
  for line in block:gmatch("[^\r\n]+") do
    codeLines[#codeLines + 1] = (line:gsub("%-%-.*$", ""))
  end
  local code = table.concat(codeLines, "\n")
  check(code:find("MightiePackWhisperDB", 1, true) == nil,
    "S8: the page never names MightiePackWhisperDB (it goes through the engine)")
  check(code:find("maxMessagesPerConversation", 1, true) ~= nil
    and code:find("maxConversations", 1, true) ~= nil,
    "S8: the Bundle B cap rows name the caps they set")
  check(code:find("SetCap", 1, true) ~= nil,
    "S8: the cap rows write through the engine's SetCap")
  check(code:find("SetNotificationSound", 1, true) ~= nil,
    "S8: the sound rows write through the engine's SetNotificationSound")
  check(code:find("messageMaxAge", 1, true) == nil and code:find("conversationMaxAge", 1, true) == nil,
    "S8: the page does not write the age fields itself (SetRetentionDays does)")
  check(code:find("SetUserSetting", 1, true) ~= nil,
    "S8: the flag rows write through the engine's SetUserSetting")
  check(code:find("SetRetentionDays", 1, true) ~= nil,
    "S8: the retention row writes through the engine's SetRetentionDays")
  check(code:find("EffectivePlaySoundOnWhisper", 1, true) ~= nil,
    "S8: the sound box paints the engine's effective A8 value")
end

-- ── S9: moderation controls — blocked list, keyword rules (no Requests tab)
local mod = (type(W) == "table" and type(W.Moderation) == "table") and W.Moderation or nil
check(mod ~= nil, "S9: the Moderation engine is on the running module")
-- The Requests tab is gone: no "Hold whispers from strangers in a Requests
-- tab" row and no requestsTab setting anywhere on the page.
check(boxes.WhispersRequestsTab == nil, "S9: the Requests tab setting row is gone (no WhispersRequestsTab box)")
check(not findText("Hold whispers from strangers"), "S9: the Requests tab setting label is not painted")
check(settings.requestsTab == nil, "S9: no requestsTab key is written into the settings table")
-- Keyword rules: Add through the box + Add button, Remove through the row button.
local kwEdit = boxes.WhispersKeywordEdit
local kwAdd = boxes.WhispersKeywordAdd
check(type(kwEdit) == "table" and type(kwAdd) == "table",
  "S9: the keyword editor carries an input box and an Add button")
if type(kwEdit) == "table" and type(kwAdd) == "table" then
  kwEdit:SetText("gold")
  C.FireScript(kwAdd, "OnClick")
  local rules = mod.Keywords(rt)
  check(#rules == 1 and rules[1] == "gold", "S9: Add writes the rule through the engine")
  check(kwEdit:GetText() == "", "S9: Add clears the input box")
  local kwEdit2 = boxes.WhispersKeywordEdit
  -- A second rule through Enter on the box.
  if type(kwEdit2) == "table" then
    kwEdit2:SetText("wts")
    C.FireScript(kwEdit2, "OnEnterPressed")
  end
  rules = mod.Keywords(rt)
  check(#rules == 2 and rules[2] == "wts", "S9: Enter in the box adds a rule too")
  local rm = boxes.WhispersKeywordRemove1
  check(type(rm) == "table" and rm:IsShown() == true, "S9: a Remove button appears for each rule")
  if type(rm) == "table" then
    C.FireScript(rm, "OnClick")
    rules = mod.Keywords(rt)
    check(#rules == 1 and rules[1] == "wts", "S9: Remove deletes the rule through the engine")
    C.FireScript(boxes.WhispersKeywordRemove1, "OnClick")
    check(#mod.Keywords(rt) == 0, "S9: the last rule removes cleanly")
  end
end
-- Blocked players: a block row with an Unblock button wired to the engine.
mod.BlockContact(rt, { channel = "WOW", displayName = "Bother" }, "day")
pkg.SyncOptionsRows()
local unblock = boxes.WhispersUnblock1
check(type(unblock) == "table" and unblock:IsShown() == true,
  "S9: a blocked player row carries a shown Unblock button")
check(#mod.Blocks(rt) == 1, "S9: precondition: one live block")
if type(unblock) == "table" then
  C.FireScript(unblock, "OnClick")
  check(#mod.Blocks(rt) == 0, "S9: Unblock removes the block through the engine")
end
check(findText("Blocked players — block or unblock from a contact's right-click menu"),
  "S9: the blocked players heading renders")

-- ── S10: moderation block geometry + scroll height (audit N1 / N2) ──────────
-- (N1) The moderation block anchors on whispersRetentionRow one rowPitch per
-- quick-reply slot. The #477 quick-reply rows are star-anchored on that row
-- and never advance `anchor`, so a block anchored on the stale `anchor` (the
-- last choice row) drew "Blocked players — …" exactly over "Keep whisper
-- history" and its own rows over quick-reply slots 1-3.
-- (N2) The scroll content height counts the moderation rows too — 4 at zero
-- rules (block head, one block row, keyword head, keyword add row) plus one
-- per keyword rule and per extra blocked player — so the page's bottom is
-- reachable and adding or removing a rule moves the height and maxScroll.
do
  local T10 = pkg.Theme
  local pitch = T10.size.rowPitch
  local SL = pkg.optionsScrollList
  local function rowOfText(needle)
    local fs = findFrameByText(needle)
    return type(fs) == "table" and fs:GetParent() or nil
  end
  local function quickRow(slot)
    local up = rawget(_G, "MightiePackWhispersQuickUp" .. slot)
    return type(up) == "table" and up:GetParent() or nil
  end
  local function contentH()
    if type(SL) ~= "table" or type(SL.child) ~= "table" then return nil end
    local ok, h = pcall(SL.child.GetHeight, SL.child)
    if not ok then return nil end
    return tonumber(h)
  end

  local blockHead = rowOfText("Blocked players — block or unblock from a contact's right-click menu")
  local kwHead = rowOfText("Keyword filter (channel chat only — paused in fights/PvP)")
  local quick10 = quickRow(10)
  check(type(blockHead) == "table", "S10: the blocked-players heading frame is found")
  check(type(kwHead) == "table", "S10: the keyword-filter heading frame is found")
  check(type(quick10) == "table", "S10: quick-reply row 10 is found")
  check(type(retRow) == "table", "S10: the retention row frame is found")

  if type(blockHead) == "table" and type(retRow) == "table" then
    local point, rel, relPoint, _, oy = blockHead:GetPoint(1)
    check(point == "TOPLEFT" and rel == retRow and relPoint == "BOTTOMLEFT",
      "S10: the moderation block anchors on whispersRetentionRow BOTTOMLEFT, not the stale choice-row anchor")
    check(oy == -(10 * pitch),
      ("S10: the block starts one rowPitch per quick-reply slot below the retention row (got y=%s, want %s)")
        :format(tostring(oy), tostring(-(10 * pitch))))
    check(not C.Overlaps(blockHead, retRow),
      "S10: the Blocked players heading does not overlap the retention row")
    for slot = 1, 10 do
      local qr = quickRow(slot)
      if type(qr) == "table" then
        check(not C.Overlaps(blockHead, qr),
          "S10: the Blocked players heading does not overlap quick-reply row " .. slot)
      end
    end
    if type(quick10) == "table" then
      local bh, q10r = C.Rect(blockHead), C.Rect(quick10)
      check(bh.top <= q10r.bottom + 0.5,
        ("S10: the heading sits below the last quick-reply row (heading top %.1f, quick 10 bottom %.1f)")
          :format(bh.top, q10r.bottom))
    end
    if type(kwHead) == "table" then
      check(C.Rect(kwHead).top < C.Rect(blockHead).top,
        "S10: the keyword-filter heading sits below the Blocked players heading")
      check(not C.Overlaps(kwHead, retRow),
        "S10: the keyword heading does not overlap the retention row")
      for slot = 1, 10 do
        local qr = quickRow(slot)
        if type(qr) == "table" then
          check(not C.Overlaps(kwHead, qr),
            "S10: the keyword heading does not overlap quick-reply row " .. slot)
        end
      end
    end
    local blockRow1 = rowOfText("No blocked players.")
    check(type(blockRow1) == "table", "S10: the empty blocked-players row is found")
    if type(blockRow1) == "table" then
      check(not C.Overlaps(blockRow1, retRow),
        "S10: block row 1 does not overlap the retention row")
      local q1 = quickRow(1)
      if type(q1) == "table" then
        check(not C.Overlaps(blockRow1, q1),
          "S10: block row 1 does not overlap quick-reply row 1")
      end
    end
  end

  -- (N2) The layout's own content height (the value syncScrollLayout hands to
  -- the scroll list) must count the moderation rows.
  check(type(SL) == "table" and type(SL.child) == "table",
    "S10: precondition — the page scroll list exposes its content frame")
  local h0 = contentH()
  local max0 = type(SL) == "table" and SL.max or nil
  check(type(h0) == "number" and h0 > 0,
    "S10: precondition — the scroll content height is readable (got " .. tostring(h0) .. ")")
  -- The section's own fixed overhead (gap + heading line + gap + tail air);
  -- the height with the section hidden is everything else, so the difference
  -- is the Whispers section's height alone.
  local overhead = T10.size.sectionGap + T10.space.md + T10.space.sm + T10.space.xs
  -- Differential floor (audit m-07.1): the Whispers section must cover at
  -- least the overhead plus the moderation block's rows at zero rules.
  -- No hard fixedRows count: an unrelated Options.lua row added elsewhere
  -- must not fail S10 — the exact per-row deltas below (keyword/block
  -- adds and removes, each one rowPitch) still catch a real height
  -- regression in the section itself.
  local modZeroRows = 4 -- block head + one block row ("No blocked players.") + keyword head + keyword add row
  pkg.SetModuleEnabled("Whispers", false)
  pkg.SyncOptionsRows()
  local hOff = contentH()
  pkg.SetModuleEnabled("Whispers", true)
  pkg.EnableModules()
  pkg.SyncOptionsRows()
  check(boxes.WhispersHide:IsShown() == true,
    "S10: precondition — the Whispers section is back on show after the off/on probe")
  check(contentH() == h0, "S10: the content height is stable once the section is back on")
  if type(h0) == "number" and type(hOff) == "number" then
    local sectionH = h0 - hOff
    check(sectionH >= overhead + modZeroRows * pitch,
      ("S10: the Whispers section covers overhead + the 4 moderation rows at zero rules (section %.1f px, floor %.1f = overhead %.1f + %d rows * %d)")
        :format(sectionH, overhead + modZeroRows * pitch, overhead, modZeroRows, pitch))
  end

  -- Two keyword rules through the real Add button: +rowPitch each, and
  -- maxScroll follows so the bottom stays reachable.
  local function addRule(text)
    local edit = boxes.WhispersKeywordEdit
    if type(edit) ~= "table" or type(boxes.WhispersKeywordAdd) ~= "table" then return false end
    edit:SetText(text)
    C.FireScript(boxes.WhispersKeywordAdd, "OnClick")
    return true
  end
  check(addRule("gold"), "S10: precondition — a keyword rule is added through the Add button")
  local h1 = contentH()
  check(type(h1) == "number" and type(h0) == "number"
    and math.abs((h1 - h0) - pitch) < 0.01,
    ("S10: one keyword rule adds one rowPitch to the content height (got delta %s, want %s)")
      :format(tostring(type(h1) == "number" and type(h0) == "number" and (h1 - h0) or nil), tostring(pitch)))
  addRule("wts")
  check(#mod.Keywords(rt) == 2, "S10: precondition — two keyword rules are live")
  local h2 = contentH()
  check(type(h2) == "number" and type(h0) == "number"
    and math.abs((h2 - h0) - 2 * pitch) < 0.01,
    ("S10: two keyword rules add 2 * rowPitch to the content height (got delta %s, want %s)")
      :format(tostring(type(h2) == "number" and type(h0) == "number" and (h2 - h0) or nil), tostring(2 * pitch)))
  if type(SL) == "table" and type(h2) == "number" then
    local viewH = SL.frame:GetHeight()
    check(math.abs((SL.max + viewH) - h2) < 0.01,
      ("S10: maxScroll reaches the bottom of the content (max %.1f + view %.1f vs content %.1f)")
        :format(SL.max, viewH, h2))
    check(type(max0) == "number" and math.abs((SL.max - max0) - 2 * pitch) < 0.01,
      ("S10: two keyword rules extend maxScroll by 2 * rowPitch (got %s, want %s)")
        :format(tostring(SL.max - max0), tostring(2 * pitch)))
  end
  -- Removing through the Remove button takes the pitch back off.
  local rm1 = boxes.WhispersKeywordRemove1
  check(type(rm1) == "table", "S10: a Remove button exists for the first rule")
  if type(rm1) == "table" then C.FireScript(rm1, "OnClick") end
  local h1b = contentH()
  check(type(h1b) == "number" and type(h0) == "number"
    and math.abs((h1b - h0) - pitch) < 0.01,
    ("S10: removing one rule drops the content height by one rowPitch (got delta %s, want %s)")
      :format(tostring(type(h1b) == "number" and type(h0) == "number" and (h1b - h0) or nil), tostring(pitch)))
  local rm1b = boxes.WhispersKeywordRemove1
  if type(rm1b) == "table" then C.FireScript(rm1b, "OnClick") end
  check(#mod.Keywords(rt) == 0, "S10: precondition — both rules are removed again")
  check(contentH() == h0, "S10: with no rules the content height is back where it started")

  -- A second blocked player is a second row: +rowPitch; one block still fills
  -- the single slot the empty row already occupied.
  mod.BlockContact(rt, { channel = "WOW", displayName = "Bother" }, "day")
  pkg.SyncOptionsRows()
  local hb1 = contentH()
  check(type(hb1) == "number" and hb1 == h0,
    "S10: one blocked player reuses the single block-row slot (height unchanged)")
  mod.BlockContact(rt, { channel = "WOW", displayName = "Annoying" }, "day")
  pkg.SyncOptionsRows()
  local hb2 = contentH()
  check(type(hb2) == "number" and type(hb1) == "number"
    and math.abs((hb2 - hb1) - pitch) < 0.01,
    ("S10: a second blocked player adds one rowPitch to the content height (got delta %s, want %s)")
      :format(tostring(type(hb2) == "number" and type(hb1) == "number" and (hb2 - hb1) or nil), tostring(pitch)))
  -- Leave the surface as S9 left it: no blocks.
  for _, record in ipairs(mod.Blocks(rt)) do
    mod.Unblock(rt, record.key)
  end
  pkg.SyncOptionsRows()
  check(#mod.Blocks(rt) == 0 and contentH() == h0,
    "S10: unblocking both players restores the empty list and the original content height")
end

-- ── S11: the keyword box has its own row under its heading ──────────────────
-- In-client finding on 33010c4: the keyword EditBox shared the heading's single
-- row at a fixed x=232 while the label's rendered text runs to ~389 px, so the
-- typed word was drawn on top of "paused". The heading now stands alone on its
-- pitch and the box + Add button sit on the pitch under it: the box's anchor
-- frame is not the label's frame and its top is at or below the heading's
-- bottom edge, so no content width or font size can put label text under the
-- typed word. The extra pitch is counted in the scroll height (N2).
do
  local T11 = pkg.Theme
  local pitch = T11.size.rowPitch
  local SL = pkg.optionsScrollList
  local function contentH11()
    if type(SL) ~= "table" or type(SL.child) ~= "table" then return nil end
    local ok, h = pcall(SL.child.GetHeight, SL.child)
    return ok and tonumber(h) or nil
  end
  local kwLbl = findFrameByText("Keyword filter (channel chat only — paused in fights/PvP)")
  check(type(kwLbl) == "table", "S11: precondition — the keyword-filter label is on the page")
  local kwHead = type(kwLbl) == "table" and kwLbl:GetParent() or nil
  local edit = boxes.WhispersKeywordEdit
  local add = boxes.WhispersKeywordAdd
  check(type(edit) == "table" and type(add) == "table",
    "S11: precondition — the keyword EditBox and its Add button exist")
  if type(kwLbl) == "table" and type(kwHead) == "table"
    and type(edit) == "table" and type(add) == "table" then
    local editRow, addRow = edit:GetParent(), add:GetParent()
    -- 1. The box is not in the label's row.
    check(type(editRow) == "table" and editRow ~= kwHead,
      "S11: the keyword EditBox sits on a row of its own, not on the heading frame the label lives in")
    check(type(addRow) == "table" and addRow == editRow,
      "S11: the keyword EditBox and its Add button share that row")
    if type(editRow) == "table" then
      local headR, editR, addR = C.Rect(kwHead), C.Rect(edit), C.Rect(add)
      local rowR = C.Rect(editRow)
      check(editR.top <= headR.bottom + 0.5,
        ("S11: the keyword EditBox starts at or below the heading frame's bottom edge (box top %.1f, heading bottom %.1f)")
          :format(editR.top, headR.bottom))
      check(not C.Overlaps(edit, kwHead),
        "S11: the keyword EditBox does not overlap the heading frame")
      check(not C.Overlaps(edit, kwLbl),
        "S11: the keyword EditBox does not overlap the heading label text")
      check(C.Rect(kwLbl).right <= headR.right + 0.5,
        ("S11: the heading label fits the content column on its own row (label right %.1f, column right %.1f)")
          :format(C.Rect(kwLbl).right, headR.right))
      -- 2. Visible text-input treatment (in-client finding on d1b5b40): the
      --    bare EditBox had no border or background plate, so the field was
      --    invisible. It now matches the Whispers "Search chats" box — a
      --    panelDeep plate with a cardLine hairline behind the box, the EditBox
      --    covering that panel (SetAllPoints), text insets set, and the border
      --    turning whisperRose on focus. What the harness can confirm is the
      --    frame/backdrop read: the panel frame exists in the row, its backdrop
      --    has both a bg fill and a hairline edge, its colours are the panelDeep
      --    fill and cardLine border tokens, the EditBox covers the panel (same
      --    rect / SetAllPoints), SetTextInsets was recorded, and the focus
      --    scripts recolour the panel's backdrop border. What rests on the
      --    client — actual pixel visibility of the plate/hairline — is Jeremy's
      --    eyeball in game.
      local kwPanel = nil
      for _, child in ipairs(editRow:GetChildren()) do
        if child ~= edit and child ~= add and type(child) == "table"
          and type(child.GetBackdrop) == "function" then
          local okBd, bd = pcall(child.GetBackdrop, child)
          if okBd and type(bd) == "table" then kwPanel = child break end
        end
      end
      check(kwPanel ~= nil,
        "S11: the keyword EditBox has a backdrop panel behind it on its row")
      if kwPanel ~= nil then
        local bd = kwPanel:GetBackdrop()
        check(type(bd) == "table" and type(bd.bgFile) == "string" and bd.bgFile ~= ""
          and type(bd.edgeFile) == "string" and bd.edgeFile ~= "",
          "S11: the keyword box's panel carries both a bg fill and a hairline edge (panelDeep + cardLine)")
        local pr, pg, pb = T11.R("panelDeep")
        local bc = kwPanel.backdropColor or {}
        check(type(bc[1]) == "number" and math.abs(bc[1] - pr) < 0.01
          and math.abs(bc[2] - pg) < 0.01 and math.abs(bc[3] - pb) < 0.01,
          "S11: the keyword box's panel is filled with the panelDeep token")
        local cr, cg, cb = T11.R("cardLine")
        local bcol = kwPanel.backdropBorderColor or {}
        check(type(bcol[1]) == "number" and math.abs(bcol[1] - cr) < 0.01
          and math.abs(bcol[2] - cg) < 0.01 and math.abs(bcol[3] - cb) < 0.01
          and math.abs((bcol[4] or 0) - 1) < 0.01,
          "S11: the keyword box's panel border starts as the cardLine token at alpha 1")
        local panelR = C.Rect(kwPanel)
        local allPts = type(edit.GetAllPoints) == "function" and edit:GetAllPoints() or nil
        local covers = (allPts == kwPanel)
          or (math.abs(editR.left - panelR.left) < 0.01
            and math.abs(editR.right - panelR.right) < 0.01
            and math.abs(editR.top - panelR.top) < 0.01
            and math.abs(editR.bottom - panelR.bottom) < 0.01)
        check(covers,
          "S11: the keyword EditBox covers its panel (SetAllPoints to the panel, same rect)")
        -- Draw order, not just geometry (Ruth, spot-check t_cb11c163): the box
        -- and the plate are siblings of the same row at the same frame level,
        -- so the client tie-breaks by creation order (later = on top). Created
        -- after the box (42062f0), the opaque panelDeep plate covered 100% of
        -- it and the typed word/caret sat behind it. The plate must be the
        -- EARLIER sibling so the EditBox draws above its own background.
        do
          local editKey = table.concat({ C.DrawKey(edit) }, "/")
          local panelKey = table.concat({ C.DrawKey(kwPanel) }, "/")
          check(C.DrawsAbove(edit, kwPanel),
            ("S11: the keyword EditBox draws ABOVE its plate so typed text and caret are in front (edit key %s, panel key %s, panel above edit: %s)")
              :format(editKey, panelKey, tostring(C.DrawsAbove(kwPanel, edit))))
        end
        local inset = T11.size.editInset
        local ins = type(edit.textInsets) == "table" and edit.textInsets or nil
        check(type(ins) == "table" and ins[1] == inset and ins[2] == inset
          and ins[3] == inset and ins[4] == inset,
          ("S11: the keyword EditBox carries the pack text insets (got %s, want %s)"):
            format(type(ins) == "table" and table.concat(ins, ",") or "none", tostring(inset)))
        check(C.FireScript(edit, "OnEditFocusGained"),
          "S11: the keyword EditBox has an OnEditFocusGained focus border script")
        local fb = kwPanel.backdropBorderColor or {}
        local wr, wg, wb = T11.R("whisperRose")
        check(type(fb[1]) == "number" and math.abs(fb[1] - wr) < 0.01
          and math.abs(fb[2] - wg) < 0.01 and math.abs(fb[3] - wb) < 0.01
          and math.abs((fb[4] or 0) - 0.65) < 0.01,
          "S11: focusing the keyword box recolours its panel border to whisperRose at 0.65")
        check(C.FireScript(edit, "OnEditFocusLost"),
          "S11: the keyword EditBox has an OnEditFocusLost focus border script")
        local lb = kwPanel.backdropBorderColor or {}
        check(type(lb[1]) == "number" and math.abs(lb[1] - cr) < 0.01
          and math.abs(lb[2] - cg) < 0.01 and math.abs(lb[3] - cb) < 0.01
          and math.abs((lb[4] or 0) - 1) < 0.01,
          "S11: losing focus restores the keyword panel border to cardLine at alpha 1")
        check(addR.left >= panelR.right + 1 and not C.Overlaps(add, kwPanel),
          ("S11: the Add button sits to the right of the panel without overlapping it (panel right %.1f, Add left %.1f)"):
            format(panelR.right, addR.left))
      end
      -- 3. Geometry unchanged from d1b5b40: the panel (so the box over it) is
      --    inside the column and anchors LEFT on its own row at the 24 px inset;
      --    Add hangs off the box's own RIGHT edge without overlapping it.
      local geoFrame = (kwPanel ~= nil) and kwPanel or edit
      local ep, erel, erelPoint, eox = geoFrame:GetPoint(1)
      check(ep == "LEFT" and erel == editRow and erelPoint == "LEFT",
        ("S11: the keyword %s anchors LEFT on its own row (got %s / %s at %s)"):
          format(kwPanel ~= nil and "panel" or "EditBox",
            tostring(ep), tostring(erelPoint), tostring(eox)))
      check(type(eox) == "number" and math.abs(eox - 24) < 0.01 and eox < rowR.width,
        ("S11: the keyword %s keeps the 24 px row inset inside the content column (got %s, column %.1f)"):
          format(kwPanel ~= nil and "panel" or "EditBox", tostring(eox), rowR.width))
      check(editR.left >= rowR.left - 0.5 and editR.right <= rowR.right + 0.5,
        ("S11: the keyword EditBox sits inside the content column (box %.1f..%.1f, row %.1f..%.1f)")
          :format(editR.left, editR.right, rowR.left, rowR.right))
      local ap, arel, arelPoint, aox = add:GetPoint(1)
      check(ap == "LEFT" and arel == edit and arelPoint == "RIGHT"
        and type(aox) == "number" and aox > 0,
        ("S11: the Add button hangs off the box's own RIGHT edge, not a fixed offset in the row (got %s / %s / %s at %s)")
          :format(tostring(ap), tostring(arel == edit and "the keyword EditBox" or "another frame"),
            tostring(arelPoint), tostring(aox)))
      check(addR.left >= editR.right + 1 and not C.Overlaps(add, edit),
        ("S11: the Add button sits to the right of the box without overlapping it (box right %.1f, Add left %.1f)")
          :format(editR.right, addR.left))
      check(addR.right <= rowR.right + 0.5 and addR.left >= rowR.left - 0.5,
        ("S11: the Add button sits inside the content column (Add %.1f..%.1f, row %.1f..%.1f)")
          :format(addR.left, addR.right, rowR.left, rowR.right))
      -- 3. The heading block is two pitches (heading + add row), the add row is
      --    one rowPitch tall, a rule lands directly under it, and both pitches
      --    are counted in the scroll height.
      check(math.abs(rowR.height - pitch) < 0.01,
        ("S11: the keyword add row is one rowPitch tall (got %.1f, want %.1f)"):format(rowR.height, pitch))
      check(math.abs(rowR.top - headR.bottom) < 0.01,
        ("S11: the keyword add row starts at the heading frame's bottom edge (row top %.1f, heading bottom %.1f)")
          :format(rowR.top, headR.bottom))
      check(math.abs((headR.top - rowR.bottom) - 2 * pitch) < 0.01,
        ("S11: the heading + add row occupy two rowPitches (got %.1f, want %.1f)"):format(headR.top - rowR.bottom, 2 * pitch))
      local h0 = contentH11()
      check(type(h0) == "number",
        "S11: precondition — the scroll content height is readable")
      check(add:IsShown() == true and edit:IsShown() == true,
        "S11: the keyword box and its Add button are shown on the add row")
      edit:SetText("gold")
      C.FireScript(add, "OnClick")
      local rule1 = boxes.WhispersKeywordRemove1
      local ruleRow = type(rule1) == "table" and rule1:GetParent() or nil
      check(type(ruleRow) == "table",
        "S11: precondition — a keyword rule added through Add has a row")
      if type(ruleRow) == "table" then
        check(math.abs(C.Rect(ruleRow).top - C.Rect(editRow).bottom) < 0.01,
          ("S11: the first keyword rule row starts directly under the add row (rule top %.1f, add row bottom %.1f)")
            :format(C.Rect(ruleRow).top, C.Rect(editRow).bottom))
        check(not C.Overlaps(ruleRow, editRow) and not C.Overlaps(ruleRow, kwLbl),
          "S11: the rule row overlaps neither the add row nor the heading label")
      end
      local h1 = contentH11()
      check(type(h0) == "number" and type(h1) == "number" and math.abs((h1 - h0) - pitch) < 0.01,
        ("S11: the rule added under the add row adds exactly one rowPitch to the content height (got delta %s, want %s)")
          :format(tostring(type(h0) == "number" and type(h1) == "number" and (h1 - h0) or nil), tostring(pitch)))
      if type(rule1) == "table" then C.FireScript(rule1, "OnClick") end
      check(#mod.Keywords(rt) == 0 and contentH11() == h0,
        "S11: removing the rule restores the empty list and the content height")
    end
  end
end

if failed == 0 then
  print("whispers_settings_surface_spec: ok (" .. checks .. " checks)")
else
  print(("whispers_settings_surface_spec: %d failure(s) of %d checks"):format(failed, checks))
  os.exit(1)
end
