-- touchstone_window_plain_language_spec.lua — B6 (Wonder audit Part B):
-- the window rows bypass the tooltip's plain-language layer.
--
-- THE GAP. The tooltip shortens and maps what it shows: an eligibility
-- UNKNOWN reads "eligibility unconfirmed", and a pair the model declined
-- carries its plain clause ("output not judged: ..."). The Upgrades
-- and Log tabs printed the stored reason byte for byte — the fail-closed
-- eligibility string, "verdict unavailable: ..." — and never showed the
-- decline clause at all. The Ledger is the surface a player sits and
-- reads; it was the one surface still talking like a debug console.
--
-- WHAT THIS FILE PINS, in the hosted window with the store seeded:
--   1. an eligibility UNKNOWN row's reason line reads the tooltip's
--      short form, "eligibility unconfirmed" — the raw fail-closed
--      string is nowhere on screen;
--   2. a declined row's reason line gains its decline clause, in the
--      tooltip's words, for a mapped cause AND for the fallback;
--   3. an ordinary row's reason is byte-identical (the transform is not
--      a rewrite of everything);
--   4. the transform is display-only: the stored rows keep their raw
--      reasons (diag and the store are untouched);
--   5. the disagreement log RECORDS the decline cause (arbCause, one
--      short string beside arbState), so the Log tab can show the
--      clause for entries written from now on;
--   6. the Log tab appends the clause for an entry that carries a
--      cause, and leaves a legacy entry (no cause recorded) exactly
--      as stored.

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."

local failed, checks = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install({ width = 1920, height = 1080 })

-- The client's clock (B11's debounce runs through C_Timer.After).
local clock, pending = 0, {}
local function schedule(delay, fn)
  pending[#pending + 1] = { at = clock + (delay or 0), fn = fn }
end
local function advanceTimers(dt)
  local target = clock + dt
  while true do
    local bi, best = nil, nil
    for i, t in ipairs(pending) do
      if t.at <= target and (best == nil or t.at < best.at) then bi, best = i, t end
    end
    if not bi then break end
    table.remove(pending, bi)
    clock = best.at
    best.fn()
  end
  clock = target
end
_G.C_Timer = {
  After = function(d, fn) schedule(d, fn) end,
  NewTimer = function(d, fn)
    local obj = { cancelled = false }
    schedule(d, function() if not obj.cancelled then fn() end end)
    obj.Cancel = function() obj.cancelled = true end
    return obj
  end,
  NewTicker = function() return { Cancel = function() end } end,
}
tinsert, tremove, tsort = table.insert, table.remove, table.sort
format = string.format
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end

local WORN_LINK = "|cnIQ3:|Hitem:9100::::::::70:1::::::|h[Worn Chest of the Parish]|h|r"
local ELIG_LINK = "|cnIQ3:|Hitem:9002::::::::70:1::::::|h[Sealed Chest of Omens]|h|r"
local DECL_LINK = "|cnIQ3:|Hitem:9003::::::::70:1::::::|h[Chest of the Turning]|h|r"
local FALL_LINK = "|cnIQ3:|Hitem:9004::::::::70:1::::::|h[Chest of Distant Thunder]|h|r"
local CTRL_LINK = "|cnIQ3:|Hitem:9005::::::::70:1::::::|h[Plain Chest of the Parish]|h|r"
local CAND_LINK = "|cnIQ3:|Hitem:9001::::::::70:1::::::|h[Parity Chest of the Trade]|h|r"

local LINES = {
  [WORN_LINK] = { "Worn Chest of the Parish", "Chest", "14 Armor", "+9 Intellect", "+8 Healing" },
  [ELIG_LINK] = { "Sealed Chest of Omens", "Chest", "16 Armor", "+6 Intellect" },
  [DECL_LINK] = { "Chest of the Turning", "Chest", "16 Armor", "+8 Healing" },
  [FALL_LINK] = { "Chest of Distant Thunder", "Chest", "16 Armor", "+8 Healing" },
  [CTRL_LINK] = { "Plain Chest of the Parish", "Chest", "15 Armor", "+4 Intellect" },
  [CAND_LINK] = { "Parity Chest of the Trade", "Chest", "16 Armor", "+6 Intellect", "+8 Healing" },
}
local BAG = {}
local wornSlot5 = WORN_LINK

function GetInventoryItemLink(unit, slot)
  if unit == "player" and slot == 5 then return wornSlot5 end
  return nil
end
function UnitClass(unit) if unit == "player" then return "Paladin", "PALADIN", 2 end end
function UnitLevel(unit) if unit == "player" then return 70 end end
function UnitName(unit) if unit == "player" then return "Testpally" end end
C_Item = {
  GetItemInfoInstant = function(id)
    return id, "Item " .. tostring(id), nil, "INVTYPE_CHEST", 0, 4, 1
  end,
  GetItemInfo = function(link)
    local lines = LINES[link]
    return lines and lines[1] or nil, link, 3, 70, 1, "Armor", "Mail",
      1, "INVTYPE_CHEST", nil, 500
  end,
}
C_PlayerInfo = { CanUseItem = function() return true end }
C_Container = {
  GetContainerNumSlots = function(bag) if bag == 0 then return 4 end return 0 end,
  GetContainerItemInfo = function(bag, slot)
    local link = (bag == 0) and BAG[slot] or nil
    if link == nil then return nil end
    return { hyperlink = link, itemID = tonumber(link:match("item:(%d+)")) }
  end,
}
C_TooltipInfo = {
  GetHyperlink = function(link)
    local lines = LINES[link]
    if lines == nil then return nil end
    return { lines = lines }
  end,
}

MightiePackDB = { modules = { Touchstone = true }, seen = { firstRun = true }, bugCount = 0 }
StatForgeDB = { ui = { scale = 1 }, firstUse = false }

local pkg = {}
local function loadFile(path)
  if not path:match("%.lua$") then return end -- harness: skip non-.lua TOC entries (client loads .xml)
  local chunk, err = loadfile(root .. "/MightiePack/" .. path)
  check(chunk ~= nil, "loadfile " .. path .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. path .. ": " .. tostring(e))
end
local toc = assert(io.open(root .. "/MightiePack/MightiePack.toc", "r"))
local tocText = toc:read("*a")
toc:close()
for line in tocText:gmatch("[^\r\n]+") do
  local t = line:gsub("^%s+", ""):gsub("%s+$", "")
  if t ~= "" and not t:match("^##") then loadFile(t) end
end
check(pcall(pkg.EnableModules), "the enabled modules start (as they do at login)")
advanceTimers(1)

local W = pkg.Window
local SF = rawget(_G, "StatForge")
local CA = rawget(_G, "ChestAdvisor")
check(type(W) == "table" and type(SF) == "table" and type(CA) == "table",
  "the window, the vendored body and the advisor exist")
if not (type(W) == "table" and type(SF) == "table" and type(CA) == "table") then
  io.stderr:write(failed .. " of " .. checks .. " check(s) failed\n")
  os.exit(1)
end
ChestAdvisorDB = { gearFor = "holy", context = "raid" }

local function allTexts(onlyVisible)
  local out, seen, stack = {}, {}, { W.Frame() }
  while #stack > 0 do
    local f = table.remove(stack)
    if type(f) == "table" and not seen[f] then
      seen[f] = true
      local drawn = (not onlyVisible) or C.Visible(f)
      if drawn and type(f.GetText) == "function" then
        local ok, t = pcall(f.GetText, f)
        if ok and type(t) == "string" and t ~= "" then out[#out + 1] = t end
      end
      for _, child in ipairs(f:GetChildren() or {}) do stack[#stack + 1] = child end
    end
  end
  return out
end
local function hasVisibleText(needle)
  for _, t in ipairs(allTexts(true)) do
    if t == needle then return true end
  end
  return false
end
local function anyVisibleTextContaining(needle)
  for _, t in ipairs(allTexts(true)) do
    if t:find(needle, 1, true) then return true end
  end
  return false
end

-- ── The Upgrades tab, over a seeded store ────────────────────────────────
local ELIG_REASON = "eligibility unconfirmed (fail-closed): the client returned the secret-value sentinel"
local DECL_REASON = "decided by Healing Power [Holy (chosen)] — Trade-off: +Healing vs −Intellect"
local FALL_REASON = "decided by Healing Power [Holy (chosen)] — Trade-off: +Healing vs −Stamina"
local CTRL_REASON = "worse on Intellect than what's equipped"
CA.__verdicts = {
  [ELIG_LINK] = { verdict = "UNKNOWN", reason = ELIG_REASON, slotWord = "Chest", id = 9002 },
  [DECL_LINK] = { verdict = "TRADE_OFF", reason = DECL_REASON, slotWord = "Chest", id = 9003,
    arbitration = { declined = true, cause = "no_totals" } },
  [FALL_LINK] = { verdict = "TRADE_OFF", reason = FALL_REASON, slotWord = "Chest", id = 9004,
    arbitration = { declined = true, cause = "a_cause_from_the_future" } },
  [CTRL_LINK] = { verdict = "NOT_UPGRADE", reason = CTRL_REASON, slotWord = "Chest", id = 9005 },
}
check(pcall(SF.ShowMain, "upgrades"), "the window opens on the Upgrades tab")
SF.SelectTab("upgrades")
if type(SF.RefreshActiveTab) == "function" then SF.RefreshActiveTab() end

-- Phase 2 (Nov 30): the rows are CARDS now — taller than the ledger's lines,
-- so this fixture's four rows no longer share one page (three cards fit the
-- window). The eligibility row sorts last; page to it for its two checks,
-- then page back for the rest. The checks themselves are unchanged.
local function upgradesHost()
  local seen, stack = {}, { W.Frame() }
  while #stack > 0 do
    local f = table.remove(stack)
    if type(f) == "table" and not seen[f] then
      seen[f] = true
      if type(f.scrollBy) == "function" and f.colSlot ~= nil then return f end
      for _, kid in ipairs(f:GetChildren() or {}) do stack[#stack + 1] = kid end
    end
  end
  return nil
end
local host = upgradesHost()
check(host ~= nil, "the upgrades host is reachable for paging")
if host then host.scrollBy(1) end

check(hasVisibleText("eligibility unconfirmed"),
  "1. the eligibility row reads the short form; visible texts include: "
  .. table.concat(allTexts(true), " | "))
check(not anyVisibleTextContaining("fail-closed"),
  "1. the raw fail-closed string is nowhere on screen")
if host then host.scrollBy(-1) end
check(hasVisibleText(DECL_REASON .. " (output not judged: no mana reading yet — it is read out of combat)"),
  "2. the declined row carries the mapped clause")
check(hasVisibleText(FALL_REASON .. " (output not judged: the numbers do not price this trade)"),
  "2. an unmapped cause carries the fallback clause")
check(hasVisibleText(CTRL_REASON), "3. the ordinary row's reason is byte-identical")
check(CA.__verdicts[ELIG_LINK].reason == ELIG_REASON
  and CA.__verdicts[DECL_LINK].reason == DECL_REASON,
  "4. the stored reasons are untouched (display-only)")

-- ── The log records the cause; the Log tab shows it ──────────────────────
CA.__verdicts[CAND_LINK] = { verdict = "TRADE_OFF", reason = DECL_REASON, slotWord = "Chest",
  id = 9001, role = "spell", arbitration = { declined = true, cause = "no_totals", state = "TRADE_OFF" } }
wornSlot5 = CAND_LINK
local eventFrame = rawget(_G, "ChestAdvisor_Frame")
check(type(eventFrame) == "table", "the advisor's event frame exists")
check(C.FireScript(eventFrame, "OnEvent", "PLAYER_EQUIPMENT_CHANGED", 5),
  "5. the equip event runs")
local entries = type(CA.getLog) == "function" and CA.getLog() or {}
check(#entries == 1 and entries[1].arbCause == "no_totals",
  "5. the recorded entry carries arbCause (got " .. tostring(#entries == 1 and entries[1].arbCause) .. ")")
check(#entries == 1 and entries[1].reason == DECL_REASON,
  "5. and its stored reason stays raw")
advanceTimers(0.2)

ChestAdvisorDB.log = {
  { at = 1796070000, time = 120, slot = 5, slotName = "Chest", link = DECL_LINK,
    verdict = "TRADE_OFF", arbState = "TRADE_OFF", arbCause = "no_role",
    role = "spell", roleSource = "talents",
    reason = "decided by Healing Power — Trade-off: +Healing vs −Intellect" },
  { at = 1796060000, time = 60, slot = 5, slotName = "Chest", link = CTRL_LINK,
    verdict = "NOT_UPGRADE", role = "spell", roleSource = "talents",
    reason = CTRL_REASON },
}
SF.SelectTab("log")
if type(SF.RefreshActiveTab) == "function" then SF.RefreshActiveTab() end
check(hasVisibleText("decided by Healing Power — Trade-off: +Healing vs −Intellect"
  .. " (output not judged: no role chosen — /up role <melee|spell>)"),
  "6. the Log tab appends the clause for an entry with a recorded cause")
check(hasVisibleText(CTRL_REASON),
  "6. the legacy entry (no cause) renders exactly as stored")

io.stderr:write(checks .. " checks, " .. failed .. " failed\n")
os.exit(failed == 0 and 0 or 1)
