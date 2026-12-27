-- audit_round2_player_spec.lua — Jia's round-2 audit fixes, PR E
-- (B7, B9, B8, B16, V-F, V-C, B21, XpOverlay-off, B24).
--
-- What this pins, and why each is a fact rather than a restatement:
--
--   E1 (B7)  the Touchstone tab's not-ready sentence is per-state:
--            missing, off and inert each get their own words; the inert
--            sentence names the standalone Touchstone folder; ONLY the
--            off sentence sends the player to Pack Settings.
--   E2 (B9)  bare /touchstone (the SF.ToggleMain seam): with the window
--            shown on Pack Settings it SWITCHES to Touchstone; it closes
--            only when already on Touchstone (README's promise).
--   E3 (B8)  first attach restores StatForgeDB.ui.lastTab instead of the
--            hardcoded "upgrades"; an explicit inner tab still wins; and
--            the seam's ShowMain returns W.Open's real result.
--   E4 (B16) turn-ins reaching EXACTLY the next level show the level-up
--            mark and the tooltip's level line (no "to spare" — there
--            is nothing to spare).
--   E5 (V-F) the close-button fallback tests GetNormalTexture()'s RESULT:
--            a button whose template came back bare (method present,
--            texture nil, size 0) gets the theme's fallback texture at
--            the T.size.closeBtn size.
--   E6 (V-C) a wrapped ZONE row advances the Forager answer column by
--            its measured height, the plain-line rule — the next row no
--            longer overprints it.
--   E7 (B21) TAB.ShowPin returns true only when SetUserWaypoint actually
--            succeeded, and a success opens the world map on the pinned
--            zone (counted through C_Map.OpenWorldMap).
--   E8       a disabled XpOverlay ignores quest events and runs no
--            OnUpdate work; turning it on IN COMBAT draws from the cache
--            only (zero bar-discovery calls) and defers the scan to
--            PLAYER_REGEN_ENABLED.
--   E9 (B24) README: glyphs default on, the /mp texcheck, /up context,
--            /up talents, /up bagmark and /touchstone probe reset <spec>
--            rows exist, the retired words name herbs and skinning, and
--            the module table, the sidebar entries and the Layout
--            inventory are compared as SETS against the code and the
--            TOC — every shipped file listed, nothing listed that does
--            not ship, every registered module and every W.NAV entry
--            named. (The old shape only asked whether a handful of
--            hand-picked strings were present, so the README could say
--            "three tabs" and omit eight shipping files and still pass.)
--
-- Every section fails on base 4626f614 for the stated reason.

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."

local failed = 0
local function check(cond, msg)
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install({ width = 1920, height = 1080 })
tinsert, tremove, tsort = table.insert, table.remove, table.sort
format = string.format
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end

-- E5's client: a template that REFUSED — the button exists, its methods
-- exist, but it came back with no normal texture and no size. The wrapper
-- models exactly that for every UIPanelCloseButton creation, so the
-- window's fallback is the only thing that can give W.close its art.
local realCreateFrame = CreateFrame
CreateFrame = function(kind, name, parent, template)
  local f = realCreateFrame(kind, name, parent, template)
  if type(f) == "table" and type(template) == "string"
    and template:lower():find("uipanelclosebutton", 1, true) then
    f.normalTexture = nil
    f.width, f.height = 0, 0
  end
  return f
end

-- ── The XP stub surface (E4/E8), in place before the module loads ─────
local counts = { num = 0 }
local entries = {
  { title = "The Barrens", isHeader = true },
  { title = "Quest A", questID = 101 },
  { title = "Quest C", questID = 103 },
}
local complete = { [101] = true, [103] = true }
local rewards = { [101] = { 1500, 1500 }, [103] = { 500, 999999 } }
C_QuestLog = {
  GetNumQuestLogEntries = function() counts.num = counts.num + 1 return #entries end,
  GetInfo = function(i)
    local e = entries[i]
    if not e then return nil end
    return { title = e.title, questID = e.questID,
      isHeader = e.isHeader and true or false, questLogIndex = i, level = 20 }
  end,
  IsComplete = function(id) return complete[id] and true or false end,
}
GetQuestLogRewardXP = function(id)
  local r = rewards[id]
  if not r then return nil end
  return r[1], r[2]
end
local xpNow, xpMax, combat = 2000, 4000, false
UnitXP = function() return xpNow end
UnitXPMax = function() return xpMax end
UnitLevel = function() return 41 end
InCombatLockdown = function() return combat end

-- ── The Forager map surface (E6/E7) ───────────────────────────────────
local waypoints, openWorldMapCalls = {}, {}
local waypointRefused = false
C_Map.SetUserWaypoint = function(p)
  if waypointRefused then error("the client refuses the waypoint") end
  waypoints[#waypoints + 1] = p
end
C_Map.OpenWorldMap = function(id) openWorldMapCalls[#openWorldMapCalls + 1] = id end
C_Map.GetPlayerMapPosition = function() return { GetXY = function() return 0.50, 0.50 end } end
UiMapPoint = {
  CreateFromCoordinates = function(id, x, y)
    return { uiMapID = id, position = { x = x, y = y } }
  end,
}
GetRealZoneText = function() return "Elwynn Forest" end
GetSubZoneText = function() return "" end

-- ── Load the pack in TOC order ────────────────────────────────────────
local pkg = {}
local function loadFile(path)
  if not path:match("%.lua$") then return end -- harness: skip non-.lua TOC entries (client loads .xml)
  local chunk, err = loadfile(root .. "/MightiePack/" .. path)
  check(chunk ~= nil, "loadfile " .. path .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. path .. ": " .. tostring(e))
end

MightiePackDB = { modules = { Touchstone = true, Forager = true }, seen = { firstRun = true }, bugCount = 0 }
StatForgeDB = { ui = { scale = 1, lastTab = "log" }, firstUse = false }

local toc = assert(io.open(root .. "/MightiePack/MightiePack.toc", "r"))
local tocText = toc:read("*a")
toc:close()
for line in tocText:gmatch("[^\r\n]+") do
  local t = line:gsub("^%s+", ""):gsub("%s+$", "")
  if t ~= "" and not t:match("^##") then loadFile(t) end
end

local okEnable, errEnable = pcall(pkg.EnableModules)
check(okEnable, "the enabled modules start (as they do at login): " .. tostring(errEnable))

local W = pkg.Window
local T = pkg.Theme
local SF = rawget(_G, "StatForge")
check(type(W) == "table" and type(T) == "table", "the window and the theme exist")
check(type(SF) == "table", "the vendored body published StatForge")

-- The XP bar the overlay draws on.
local bar = CreateFrame("Frame", "MainMenuExpBar", UIParent)
bar:SetSize(400, 20)
bar:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 100, -100)

-- ── E5 (V-F): the close-button fallback ───────────────────────────────
local f = W.Frame()
check(type(f) == "table", "the window frame is created")
check(type(T.size.closeBtn) == "number",
  "E5: the theme states the close-button fallback size (T.size.closeBtn)")
if type(W.close) == "table" then
  check(W.close.normalTexture == T.tex.close,
    "E5: a bare-template close button wears the fallback texture (got "
      .. tostring(W.close.normalTexture) .. ")")
  check(W.close:GetWidth() == T.size.closeBtn and W.close:GetHeight() == T.size.closeBtn,
    "E5: the fallback close button is sized from T.size.closeBtn (got "
      .. tostring(W.close:GetWidth()) .. "x" .. tostring(W.close:GetHeight()) .. ")")
else
  check(false, "E5: the window has a close button")
end

-- ── E3 (B8): lastTab restored on first attach; seam honesty ───────────
check(rawget(_G, "StatForgeMainFrame") == nil,
  "E3 precondition: the vendored main frame is not created yet")
local okAttach = pcall(W.AttachTouchstone)
check(okAttach, "E3: the first attach ran")
check(StatForgeDB.ui.lastTab == "log",
  "E3: the first attach restored the saved inner tab 'log' (got "
    .. tostring(StatForgeDB.ui.lastTab) .. ")")

-- An explicit inner tab still wins over the saved one.
SF.ShowMain("upgrades")
check(StatForgeDB.ui.lastTab == "upgrades",
  "E3: an explicit inner tab ('upgrades') still wins (got "
    .. tostring(StatForgeDB.ui.lastTab) .. ")")

-- The seam returns W.Open's real result, not an unconditional true.
local realOpen = W.Open
W.Open = function() return false end
local seamResult = SF.ShowMain()
W.Open = realOpen
check(seamResult == false,
  "E3: SF.ShowMain returns W.Open's real result (got " .. tostring(seamResult) .. ")")

-- ── E2 (B9): the bare-alias toggle ────────────────────────────────────
W.Close()
W.Open("settings")
check(W.IsShown() and W.Current() == "settings", "E2 precondition: window open on Pack Settings")
SF.ToggleMain()
check(W.IsShown() == true and W.Current() == "touchstone",
  "E2: bare /touchstone on another tab switches to Touchstone instead of closing (shown="
    .. tostring(W.IsShown()) .. ", tab=" .. tostring(W.Current()) .. ")")
SF.ToggleMain()
check(W.IsShown() == false,
  "E2: bare /touchstone already on Touchstone closes the window")

-- ── E1 (B7): the tab's sentence, per state ────────────────────────────
local TAB = pkg.Window.TouchstoneTab
check(type(TAB) == "table", "the Touchstone tab module exists")
local function tabText()
  if type(TAB.body) ~= "table" then return nil end
  local ok, t = pcall(TAB.body.GetText, TAB.body)
  return ok and t or nil
end
-- The tab's renderer is TAB.Render, registered with W.OnSelect by the
-- tab file itself (#224's naming); TAB.body is where its sentence
-- lands. The theme carries no renderer.
check(pkg.Theme.Render == nil, "the theme carries no renderer (pkg.Theme.Render is nil)")
local tsRender = TAB.Render
check(type(tsRender) == "function", "the Touchstone tab renderer is registered")
local function renderTab()
  local ok, r = pcall(tsRender)
  check(ok, "E1: the tab renders without raising: " .. tostring(r))
  return r
end

MightiePackDB.modules.Touchstone = false
renderTab()
local offText = tabText()
check(type(offText) == "string" and offText:find("Turn it on in Pack Settings", 1, true) ~= nil,
  "E1: the OFF sentence sends the player to Pack Settings (got: " .. tostring(offText) .. ")")

MightiePackDB.modules.Touchstone = true
pkg.modules.Touchstone.inert = true
renderTab()
local inertText = tabText()
check(type(inertText) == "string" and inertText:find("standalone Touchstone folder is installed", 1, true) ~= nil,
  "E1: the INERT sentence names the standalone Touchstone folder (got: " .. tostring(inertText) .. ")")
check(type(inertText) == "string" and inertText:find("Turn it on in Pack Settings", 1, true) == nil,
  "E1: the INERT sentence does NOT send the player to Pack Settings")
check(inertText ~= offText, "E1: inert and off are different sentences")
pkg.modules.Touchstone.inert = nil

local savedSF = rawget(_G, "StatForge")
rawset(_G, "StatForge", nil)
renderTab()
local missingText = tabText()
rawset(_G, "StatForge", savedSF)
check(type(missingText) == "string" and missingText:find("missing", 1, true) ~= nil,
  "E1: the MISSING sentence says the module is missing (got: " .. tostring(missingText) .. ")")
check(type(missingText) == "string" and missingText:find("Turn it on in Pack Settings", 1, true) == nil,
  "E1: the MISSING sentence does NOT send the player to Pack Settings")
check(missingText ~= offText and missingText ~= inertText,
  "E1: missing, off and inert are three different sentences")
check(W.TouchstoneState() == "ready", "E1: state reads ready again once restored")

-- ── E4 (B16) + E8: the XP overlay ─────────────────────────────────────
local XO = pkg.XpOverlay
check(type(XO) == "table", "the XP overlay module exists")
check(XO.EnableRuntime() == true, "the XP overlay runtime starts")
check(XO.cache.total == 2000 and XO.cache.count == 2,
  "E4 precondition: the cache holds exactly 2000 XP of turn-ins")

-- xpNow 2000 + 2000 pending == xpMax 4000: the EXACT level.
XO.Draw()
check(C.Visible(XO.overlay), "E4: the exact-level segment is drawn")
check(type(XO.mark) == "table" and XO.mark.shown == true,
  "E4: reaching exactly the next level shows the level-up mark")
check(XO.state.reachesLevel == true and XO.state.overflow == 0,
  "E4: the state records an exact reach (reachesLevel, zero overflow)")
local tip = XO.TooltipData()
check(type(tip) == "table" and tip.lines[2] ~= nil
  and tip.lines[2]:find("level 42", 1, true) ~= nil,
  "E4: the tooltip carries the level line on an exact reach (got: "
    .. tostring(type(tip) == "table" and tip.lines[2] or nil) .. ")")
check(type(tip) == "table" and tip.lines[2] ~= nil
  and tip.lines[2]:find("to spare", 1, true) == nil,
  "E4: the exact-reach line claims nothing to spare")

-- E8a: while off, quest events and OnUpdate do nothing.
XO.SetEnabled(false)
counts.num = 0
C.FireScript(XO.events, "OnEvent", "QUEST_LOG_UPDATE")
C.FireScript(XO.events, "OnUpdate", 0.3)
check(counts.num == 0,
  "E8: while off, a quest event triggers no scan (quest-log reads: " .. counts.num .. ")")
check(not C.Visible(XO.overlay), "E8: while off, the overlay stays hidden")

-- E8b: turning on in combat — cache only, no discovery, scan deferred.
local findBarCalls = 0
local realFindBar = XO.FindBar
XO.FindBar = function(...) findBarCalls = findBarCalls + 1 return realFindBar(...) end
combat = true
XO.SetEnabled(true)
check(findBarCalls == 0,
  "E8: turning on in combat performs NO bar discovery (FindBar calls: " .. findBarCalls .. ")")
check(XO._scanDeferred == true, "E8: the combat turn-on defers its scan")
check(C.Visible(XO.overlay), "E8: the combat turn-on still draws, from the cache")
XO.FindBar = realFindBar
counts.num = 0
combat = false
C.FireScript(XO.events, "OnEvent", "PLAYER_REGEN_ENABLED")
C.FireScript(XO.events, "OnUpdate", 0.3)
check(counts.num > 0 and XO._scanDeferred == false,
  "E8: the deferred scan runs at PLAYER_REGEN_ENABLED")

-- ── E7 (B21) + E6 (V-C): the Forager tab ──────────────────────────────
local FG = pkg.Forager
local FTAB = pkg.Window.ForagerTab
check(type(FG) == "table" and type(FTAB) == "table", "the Forager module and tab exist")
FG._profs = { ["First Aid"] = 50 }
FG.SelectMaterial("Linen Cloth")

local pinOK = FTAB.ShowPin()
check(pinOK == true, "E7: ShowPin reports success when the waypoint lands")
check(#waypoints == 1, "E7: exactly one waypoint was dropped")
check(#openWorldMapCalls == 1 and openWorldMapCalls[1] == 1432,
  "E7: the success opens the world map on the pinned zone, Loch Modan 1432 (got "
    .. tostring(openWorldMapCalls[1]) .. ")")

waypointRefused = true
local pinRefused = FTAB.ShowPin()
waypointRefused = false
check(pinRefused == false,
  "E7: ShowPin reports failure when SetUserWaypoint refuses (got " .. tostring(pinRefused) .. ")")
check(#waypoints == 1, "E7: a refused waypoint dropped nothing")

-- E6: a find with a long subzone name in a MAPPED zone makes a wrapped
-- zone row; the next shown row must start where the wrapped row ends.
local LONG_SUB = "the flooded second tunnel past the drowned mine shaft, "
  .. "where the path forks under the hill and the water runs black"
FG.RecordFind("Linen Cloth", { zone = "Loch Modan", sub = LONG_SUB, x = 0.50, y = 0.50 })
FG.SelectMaterial("Linen Cloth")
check(FTAB.Render() == true, "E6: the tab renders the wrapped zone answer")
local w = FTAB.widgets
local function yOffOf(frame)
  if type(frame) ~= "table" or type(frame.GetPoint) ~= "function" then return nil end
  local _, _, _, _, y = frame:GetPoint(1)
  return type(y) == "number" and -y or nil
end
local slots = {}
if type(w) == "table" and type(w.panel) == "table" then
  for i = 1, #w.panel do
    local fs = w.panel[i]
    local btn = type(w.zoneRows) == "table" and w.zoneRows[i] or nil
    if type(btn) == "table" and btn:IsShown() then
      local lh = type(btn.label) == "table" and type(btn.label.GetStringHeight) == "function"
        and btn.label:GetStringHeight() or 0
      slots[#slots + 1] = { y = yOffOf(btn), h = math.max(18, lh), zone = true,
        text = btn.label and btn.label:GetText() }
    elseif type(fs) == "table" and fs:IsShown() then
      local lh = type(fs.GetStringHeight) == "function" and fs:GetStringHeight() or 0
      slots[#slots + 1] = { y = yOffOf(fs), h = math.max(18, lh), text = fs:GetText() }
    end
  end
end
local wrappedZone = nil
for i, s in ipairs(slots) do
  if s.zone and s.h > 18 then wrappedZone = i break end
end
check(wrappedZone ~= nil, "E6: the long Loch Modan zone row actually wrapped (non-vacuity)")
if wrappedZone and slots[wrappedZone + 1] then
  local z, n = slots[wrappedZone], slots[wrappedZone + 1]
  check(type(n.y) == "number" and type(z.y) == "number"
    and math.abs(n.y - (z.y + z.h)) < 0.001,
    "E6: the row after a wrapped zone row starts where it ends (gap "
      .. tostring(type(n.y) == "number" and type(z.y) == "number" and (n.y - z.y) or nil)
      .. ", measured height " .. tostring(z.h) .. ")")
end

-- ── E9 (B24): the README tells the truth ──────────────────────────────
local rf = io.open(root .. "/README.md", "r")
local readme = rf and rf:read("*a") or ""
if rf then rf:close() end
check(readme ~= "", "E9: the README is readable")
local function readmeHas(needle)
  return readme:find(needle, 1, true) ~= nil
end
local glyphsLine = readme:match("[^\n]*%/up glyphs[^\n]*") or ""
check(glyphsLine:find("default on", 1, true) ~= nil,
  "E9: the glyphs row states the real default (on) — got: " .. glyphsLine)
for _, needle in ipairs({
  "/mp texcheck", "/up context", "/up talents", "/up bagmark",
  "/touchstone probe reset <spec>",
}) do
  check(readmeHas(needle), "E9: the slash table lists " .. needle)
end
local retiredAt = readme:find("Retired Touchstone words", 1, true) or 1
local retired = readme:sub(retiredAt, retiredAt + 400)
check(retired:find("herbs", 1, true) ~= nil and retired:find("skinning", 1, true) ~= nil,
  "E9: the retired words name herbs and skinning")

-- A hand-kept spec count is a promise the suite stops keeping the moment someone
-- adds one (it read "146 specs" while 197 existed). The folder is the list.
local countClaim = readme:match("[^\n]*%d+ specs[^\n]*")
check(countClaim == nil,
  "E9: the README states no hand-kept spec count — point at tests/ instead, got: "
    .. tostring(countClaim))

local function readLines(path)
  local f = io.open(path, "r")
  if not f then return nil end
  local t = {}
  for line in f:lines() do
    t[#t + 1] = (line:gsub("\r$", ""))
  end
  f:close()
  return t
end

-- The shipped set, derived from the TOC rather than typed a second time: the TOC
-- itself, every .lua it loads, every asset its Assets line names, and the three
-- repo-root files the packager drops in beside it.
local toc = readLines(root .. "/MightiePack/MightiePack.toc") or {}
local shipped, shippedList = {}, {}
local function addShipped(path)
  path = path:match("^%s*(.-)%s*$")
  if path == "" or shipped[path] then return end
  shipped[path] = true
  shippedList[#shippedList + 1] = path
end
addShipped("MightiePack/MightiePack.toc")
for _, line in ipairs(toc) do
  if line:match("^%s*##%s*Assets:") then
    local rest = line:gsub("^%s*##%s*Assets:%s*", "")
    for entry in rest:gmatch("[^,]+") do
      entry = entry:match("^%s*(.-)%s*$")
      if entry ~= "" then addShipped("MightiePack/" .. entry) end
    end
  elseif not line:match("^%s*##") and line:match("%.lua%s*$") then
    addShipped("MightiePack/" .. line)
  end
end
addShipped("MightiePack/Bindings.xml")
addShipped("MightiePack/Fonts/OFL.txt")
addShipped("CHANGELOG.md")
addShipped("LICENSE")
addShipped("RELEASING.md")
check(#shippedList > 40,
  ("E9: the shipped set was read off the TOC (non-vacuity) — got %d file(s)"):format(#shippedList))

-- The Layout block, as a set, both directions.
local layoutAt = readme:find("## Layout", 1, true)
check(layoutAt ~= nil, "E9: the README has a Layout section")
local fenceOpen = layoutAt and readme:find("```", layoutAt, true)
local fenceClose = fenceOpen and readme:find("```", fenceOpen + 3, true)
check(fenceOpen ~= nil and fenceClose ~= nil, "E9: the Layout section has a fenced file list")
local listed, listedSet = {}, {}
if fenceOpen then
  local body = readme:sub(fenceOpen + 3, fenceClose - 1) .. "\n"
  for line in body:gmatch("([^\n]*)\n") do
    line = line:gsub("\r", ""):match("^%s*(.-)%s*$")
    if line ~= "" then
      listed[#listed + 1] = line
      listedSet[line] = true
    end
  end
end
-- The fenced block is the addon folder; the package root's own three files ride a
-- sentence under it, because they do not sit inside MightiePack/.
local alsoLine = readme:match("[^\n]*Also shipped in the zip[^\n]*")
check(alsoLine ~= nil, "E9: the Layout section names the root files the zip carries")
local rootListed = 0
if alsoLine then
  for name in alsoLine:gmatch("`([^`]+)`") do
    rootListed = rootListed + 1
    listedSet[name] = true
  end
end
check(rootListed > 0, "E9: the root-file sentence names its files (non-vacuity)")
for _, path in ipairs(shippedList) do
  check(listedSet[path] == true, "E9: the Layout inventory lists every shipped file — missing " .. path)
end
for _, path in ipairs(listed) do
  check(shipped[path] == true, "E9: the Layout inventory lists nothing that does not ship — extra " .. path)
end
check(#listed + rootListed == #shippedList,
  ("E9: the Layout inventory is the shipped set exactly — %d in the folder + %d at the root, %d ship")
    :format(#listed, rootListed, #shippedList))

-- Every module the pack registers is in the module table.
local modulesSrc = table.concat(readLines(root .. "/MightiePack/Modules.lua") or {}, "\n")
local modulesNamed = 0
for name in modulesSrc:gmatch('pkg%.RegisterModule%(%s*"([^"]+)"') do
  modulesNamed = modulesNamed + 1
  check(readmeHas(name),
    "E9: the Modules table names every module the pack registers — missing " .. name)
end
check(modulesNamed > 0,
  ("E9: RegisterModule names were read (non-vacuity) — got %d"):format(modulesNamed))

-- Every sidebar entry and group the window builds is named in Options — and in
-- Options, not merely somewhere in the file: the feature table mentions HEARTH
-- too, so a label check against the whole document would pass even if the
-- sidebar list itself had lost the entry.
local optionsAt = readme:find("## Options", 1, true)
check(optionsAt ~= nil, "E9: the README has an Options section")
local optionsEnd = optionsAt and readme:find("\n## ", optionsAt + 1, true) or #readme
local optionsText = readme:sub(optionsAt or 1, optionsEnd)
local function optionsHas(needle)
  return optionsText:find(needle, 1, true) ~= nil
end
local windowLines = readLines(root .. "/MightiePack/Window.lua") or {}
local navLabels, navGroups, inNav = {}, {}, false
for _, line in ipairs(windowLines) do
  if line:match("^W%.NAV = {") then
    inNav = true
  elseif inNav then
    if line:match("^}") then
      inNav = false
    else
      local group = line:match('group = "([^"]+)"')
      if group then navGroups[#navGroups + 1] = group end
      local label = line:match('label = "([^"]+)"')
      if label then navLabels[#navLabels + 1] = label end
    end
  end
end
check(#navGroups > 0 and #navLabels > 0,
  ("E9: W.NAV was read (non-vacuity) — %d group(s), %d entry(s)")
    :format(#navGroups, #navLabels))
for _, group in ipairs(navGroups) do
  check(optionsHas(group), "E9: the Options section names every sidebar group — missing " .. group)
end
for _, label in ipairs(navLabels) do
  check(optionsHas(label), "E9: the Options section names every sidebar entry — missing " .. label)
end

if failed == 0 then
  print("audit_round2_player_spec: ok")
else
  print(("audit_round2_player_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
