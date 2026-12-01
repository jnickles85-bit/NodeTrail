-- touchstone_shift_link_spec.lua — UI/UX audit §4.1, shipped Nov 30.
--
-- THE GAP. Item links were displayed everywhere (tooltips, both lists) and
-- insertable nowhere: ChatEdit_InsertLink appeared in no shipped file, so
-- showing an item to your party meant finding the physical item in your
-- bags first. Both list tabs now answer SHIFT-click with the row's link.
--
-- WHAT THIS FILE PINS, on the SHIPPED files:
--   S1  Upgrades: SHIFT-click a row -> ChatEdit_InsertLink receives exactly
--       that row's link, and the bags do NOT open.
--   S2  Upgrades: a plain click keeps its old behaviour — no insert, the
--       bags open.
--   S3  Log: SHIFT-click a row -> the logged entry's link is inserted.
--   S4  Log: a plain click inserts nothing (a log row has no other click).
--   S5  With NO chat surface able to take the link, a SHIFT-click falls
--       back to the plain behaviour (Upgrades opens the bags; Log does
--       nothing) — the probe at call time, not a load-time assumption.
--   S6  The shipped sources carry the wiring this spec drives (a rewritten
--       handler fails here rather than passing on a stale fixture).
--   S7  Chat CLOSED (the insert reports nowhere to land), Upgrades:
--       SHIFT-click opens the chat with the row's link in the box — the
--       bags stay shut. (Jeremy's in-game report, Dec 1: the link only
--       appeared when a chat box was already open.)
--   S8  Chat CLOSED, Log: SHIFT-click opens the chat with the logged link.
--   S9  The insert surface ABSENT but the open surface present: the link
--       still lands, via the open.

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

-- The client's chat surfaces, as recorders the spec drives. The insert
-- models the real surface: it lands the link (and returns true) only while
-- a chat edit box is open; with none open it returns false and takes
-- nothing. The open surface records what it was asked to open with and
-- leaves the chat open, as the real one does.
local shiftDown = false
local chatOpen = true
local inserted = {}
local openedWith = {}
local bagsOpened = 0
IsShiftKeyDown = function() return shiftDown end
ChatEdit_InsertLink = function(link)
  if not chatOpen then return false end
  inserted[#inserted + 1] = link
  return true
end
ChatFrame_OpenChat = function(text)
  openedWith[#openedWith + 1] = text
  chatOpen = true
end
OpenAllBags = function() bagsOpened = bagsOpened + 1 end

local pkg = { PackVersion = function() return "0.5.0" end }
_G.MightiePack = pkg

local function loadFile(path)
  local chunk, err = loadfile(root .. "/MightiePack/Modules/Touchstone/" .. path)
  check(chunk ~= nil, "loadfile " .. path .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. path .. ": " .. tostring(e))
end

StatForgeDB = { ui = { scale = 1 }, firstUse = false }
tinsert = table.insert
tremove = table.remove
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end

local REASON = "more spell power than the equipped robe"
ChestAdvisor = {
  getVerdicts = function()
    return {
      ["[Amber Chain Vest]"] = { verdict = "UPGRADE", id = 1001, slotWord = "Chest", reason = REASON },
      ["[Mystic Robe]"] = { verdict = "UPGRADE", id = 1002, slotWord = "Chest", reason = REASON },
      ["[Emberstone Ring]"] = { verdict = "TRADE_OFF", id = 1008, slotWord = "Finger", reason = REASON },
    }
  end,
  getLog = function()
    return {
      { at = 1700000000, slotName = "Chest", link = "[Logged Vest]", verdict = "UPGRADE", reason = REASON },
      { at = 1700003600, slotName = "Finger", link = "[Logged Ring]", verdict = "TRADE_OFF", reason = REASON },
    }
  end,
}

loadFile("Constants.lua")
loadFile("UI.lua")
loadFile("UpgradesTab.lua")
loadFile("LogTab.lua")

local SF = _G.StatForge
check(type(SF) == "table", "the module loads")
if failed > 0 then os.exit(1) end

local function findNamed(frame, name, seen)
  if type(frame) ~= "table" then return nil end
  if frame.Name == name then return frame end
  seen = seen or {}
  if seen[frame] then return nil end
  seen[frame] = true
  for _, child in ipairs(frame:GetChildren()) do
    local hit = findNamed(child, name, seen)
    if hit then return hit end
  end
  return nil
end

local function click(row)
  local handler = type(row) == "table" and row:GetScript("OnClick")
  check(type(handler) == "function", "the row carries an OnClick handler")
  if handler then handler(row, "LeftButton") end
end

SF.ShowMain("upgrades")
local content = SF.GetContentFrame()
local main = content and content:GetParent()

-- ── Upgrades ─────────────────────────────────────────────────────────────
local uRow = findNamed(main, "TouchstoneUpgradeRow1")
check(uRow ~= nil, "the first Upgrades row exists")
if uRow then
  check(type(uRow.__link) == "string", "the row is bound to its item link")
  shiftDown = true
  click(uRow)
  check(#inserted == 1 and inserted[1] == uRow.__link,
    "S1: SHIFT-click inserts the row's own link")
  check(bagsOpened == 0, "S1: SHIFT-click leaves the bags shut")
  shiftDown = false
  click(uRow)
  check(#inserted == 1, "S2: a plain click inserts nothing more")
  check(bagsOpened == 1, "S2: a plain click still opens the bags")
end

-- ── Log ──────────────────────────────────────────────────────────────────
SF.SelectTab("log")
local lRow = findNamed(main, "TouchstoneLogRow1")
check(lRow ~= nil, "the first Log row exists")
if lRow then
  check(type(lRow.__link) == "string", "the log row is bound to its entry's link")
  local before = #inserted
  shiftDown = true
  click(lRow)
  check(#inserted == before + 1 and inserted[#inserted] == lRow.__link,
    "S3: SHIFT-click inserts the logged item's link")
  shiftDown = false
  click(lRow)
  check(#inserted == before + 1, "S4: a plain click on a log row inserts nothing")
  check(bagsOpened == 1, "S4: a log click never opens the bags")
end

-- ── S7/S8: chat closed — the link opens the chat ─────────────────────────
chatOpen = false
if uRow then
  local openedBefore, insertedBefore = #openedWith, #inserted
  shiftDown = true
  click(uRow)
  check(#openedWith == openedBefore + 1 and openedWith[#openedWith] == uRow.__link,
    "S7: chat closed — SHIFT-click opens the chat with the row's link")
  check(#inserted == insertedBefore, "S7: nothing inserted into a closed chat")
  check(bagsOpened == 1, "S7: the bags stay shut")
end
chatOpen = false
if lRow then
  local openedBefore = #openedWith
  click(lRow)
  check(#openedWith == openedBefore + 1 and openedWith[#openedWith] == lRow.__link,
    "S8: chat closed — a log SHIFT-click opens the chat with the logged link")
end
shiftDown = false

-- ── S9: insert surface absent, open surface present ──────────────────────
local savedInsert = ChatEdit_InsertLink
ChatEdit_InsertLink = nil
chatOpen = false
if uRow then
  local openedBefore = #openedWith
  shiftDown = true
  click(uRow)
  check(#openedWith == openedBefore + 1 and openedWith[#openedWith] == uRow.__link,
    "S9: no insert surface — the link still lands, via the open")
  check(bagsOpened == 1, "S9: the bags stay shut")
end
shiftDown = false

-- ── S5: no surface can take the link — plain behaviour ───────────────────
local savedOpen = ChatFrame_OpenChat
ChatFrame_OpenChat = nil
chatOpen = false
if uRow then
  shiftDown = true
  click(uRow)
  check(bagsOpened == 2, "S5: nowhere for the link to land — SHIFT-click falls back to the bags")
end
ChatEdit_InsertLink = savedInsert
if lRow then
  local before = #inserted
  local openedBefore = #openedWith
  click(lRow)
  check(#inserted == before and #openedWith == openedBefore,
    "S5: nowhere for the link to land — a log SHIFT-click stays inert")
end
ChatFrame_OpenChat = savedOpen
shiftDown = false
chatOpen = true

-- ── S6: the wiring is in the shipped sources ─────────────────────────────
for _, path in ipairs({ "UpgradesTab.lua", "LogTab.lua" }) do
  local fh = assert(io.open(root .. "/MightiePack/Modules/Touchstone/" .. path, "rb"))
  local text = fh:read("*a")
  fh:close()
  check(text:find("ChatEdit_InsertLink", 1, true) ~= nil,
    "S6: " .. path .. " carries the chat-insert wiring")
  check(text:find("ChatFrame_OpenChat", 1, true) ~= nil,
    "S6: " .. path .. " carries the chat-open wiring")
  check(text:find("shiftLink(self.__link)", 1, true) ~= nil,
    "S6: " .. path .. "'s row click goes through shiftLink")
end

if failed > 0 then
  io.stderr:write(tostring(failed) .. " check(s) failed\n")
  os.exit(1)
end
io.write("PASS: SHIFT-click links the row's item in both lists — into an open "
  .. "chat box, or opening the chat with the link when none is open; plain "
  .. "clicks keep their behaviour; no surface to land in falls back cleanly.\n")
