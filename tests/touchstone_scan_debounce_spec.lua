-- touchstone_scan_debounce_spec.lua — B11 (Wonder audit Part B): full-bag
-- rescans on un-debounced bag events.
--
-- THE GAP. The item-data rescan arm is debounced (0.10 s, generation
-- counter) and the totals arm learned the same shape, but the plain
-- bag/equip arm — PLAYER_LOGIN, PLAYER_ENTERING_WORLD,
-- BAG_UPDATE_DELAYED, PLAYER_EQUIPMENT_CHANGED — called
-- ChestAdvisor.scan() directly, once per event. A mass-loot or mailbox
-- burst stacks several full bag walks back-to-back, each reading up to
-- 30 tooltip lines per item.
--
-- WHAT THIS FILE PINS, through the advisor's real event frame with a
-- virtual-clock C_Timer installed (the stub's own After is a no-op, so
-- the spec supplies the client's timer the way toast_trace_spec does):
--   1. a burst of five BAG_UPDATE_DELAYED events runs NO scan until the
--      debounce window passes, then exactly ONE;
--   2. a second burst is a second scan — bursts collapse, events are
--      not swallowed;
--   3. PLAYER_EQUIPMENT_CHANGED keeps its ordering: the disagreement
--      record happens synchronously, BEFORE any scan runs, no scan runs
--      inside the window either, and the scan follows on the debounce;
--   4. PLAYER_LOGIN rides the same debounce;
--   5. with no C_Timer at all, the arm still scans (the fallback every
--      debounce in this file carries);
--   6. a second event inside the window RESTARTS the delay: the scan
--      lands a full window after the LAST event, not the first.
-- Legs 3's in-window check and 6 were added on Review's audit of #77–#95:
-- the original legs could not catch an equip arm that scans immediately
-- after its record, nor a debounce that never re-arms.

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
tinsert, tremove, tsort = table.insert, table.remove, table.sort
format = string.format
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end

-- A virtual clock for C_Timer: callbacks land in a queue and run when
-- the spec advances time past their deadline, earliest first.
local clock, pending = 0, {}
local function schedule(delay, fn)
  pending[#pending + 1] = { at = clock + (delay or 0), fn = fn }
end
local function advance(dt)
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

local pkg = {}
local function loadFile(path)
  if not path:match("%.lua$") then return end -- harness: skip non-.lua TOC entries (client loads .xml)
  local chunk, err = loadfile(root .. "/MightiePack/" .. path)
  check(chunk ~= nil, "loadfile " .. path .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. path .. ": " .. tostring(e))
end

MightiePackDB = { modules = { Touchstone = true }, seen = { firstRun = true }, bugCount = 0 }
StatForgeDB = { ui = { scale = 1 }, firstUse = false }

local toc = assert(io.open(root .. "/MightiePack/MightiePack.toc", "r"))
local tocText = toc:read("*a")
toc:close()
for line in tocText:gmatch("[^\r\n]+") do
  local t = line:gsub("^%s+", ""):gsub("%s+$", "")
  if t ~= "" and not t:match("^##") then loadFile(t) end
end
local okEnable, errEnable = pcall(pkg.EnableModules)
check(okEnable, "the enabled modules start: " .. tostring(errEnable))
advance(1) -- let anything the enable itself scheduled settle

local CA = rawget(_G, "ChestAdvisor")
check(type(CA) == "table" and type(CA.scan) == "function", "precondition: the advisor and its scan exist")
local eventFrame = rawget(_G, "ChestAdvisor_Frame")
check(type(eventFrame) == "table", "precondition: the advisor's event frame exists")
if not (type(CA) == "table" and type(eventFrame) == "table") then
  io.stderr:write(failed .. " of " .. checks .. " check(s) failed\n")
  os.exit(1)
end

local scans = 0
local realScan = CA.scan
CA.scan = function(...)
  scans = scans + 1
  return realScan(...)
end
local function fire(ev, ...)
  return C.FireScript(eventFrame, "OnEvent", ev, ...)
end

-- ── 1+2: bursts collapse to one scan per burst ───────────────────────────
local base = scans
for _ = 1, 5 do fire("BAG_UPDATE_DELAYED") end
check(scans == base, "1. five bag events run no scan synchronously (got " .. (scans - base) .. ")")
advance(0.09)
check(scans == base, "1. still no scan inside the 0.10s window")
advance(0.02)
check(scans == base + 1, "1. exactly one scan once the window passes (got " .. (scans - base) .. ")")
for _ = 1, 3 do fire("BAG_UPDATE_DELAYED") end
advance(0.11)
check(scans == base + 2, "2. a second burst is a second scan (got " .. (scans - base) .. ")")

-- ── 3: the equip record stays synchronous and first ──────────────────────
local recorded = {}
local realLog = CA._logDisagreement
CA._logDisagreement = function(slot)
  recorded[#recorded + 1] = { slot = slot, scansAtRecord = scans }
end
base = scans
fire("PLAYER_EQUIPMENT_CHANGED", 5)
check(#recorded == 1 and recorded[1].slot == 5,
  "3. the disagreement record ran synchronously for the equip")
check(#recorded == 1 and recorded[1].scansAtRecord == base,
  "3. and it ran BEFORE any scan (record first, scan second)")
advance(0.09)
check(scans == base, "3. and the equip runs no scan inside the window either (got "
  .. (scans - base) .. ")")
advance(0.02)
check(scans == base + 1, "3. the equip's scan follows on the debounce (got " .. (scans - base) .. ")")
CA._logDisagreement = realLog

-- ── 4: login rides the same debounce ─────────────────────────────────────
base = scans
fire("PLAYER_LOGIN")
check(scans == base, "4. login runs no scan synchronously")
advance(0.11)
check(scans == base + 1, "4. login's scan lands after the window (got " .. (scans - base) .. ")")

-- ── 6: a fresh event restarts the delay ──────────────────────────────────
base = scans
fire("BAG_UPDATE_DELAYED")
advance(0.06)
fire("BAG_UPDATE_DELAYED")
advance(0.05)
check(scans == base, "6. no scan on the FIRST event's deadline — the second event "
  .. "restarted the delay (got " .. (scans - base) .. ")")
advance(0.06)
check(scans == base + 1, "6. the scan lands a full window after the LAST event, once "
  .. "(got " .. (scans - base) .. ")")

-- ── 5: no C_Timer, no problem ────────────────────────────────────────────
local savedTimer = _G.C_Timer
_G.C_Timer = nil
base = scans
fire("BAG_UPDATE_DELAYED")
check(scans == base + 1, "5. with no C_Timer the arm scans immediately (got " .. (scans - base) .. ")")
_G.C_Timer = savedTimer

CA.scan = realScan
io.stderr:write(checks .. " checks, " .. failed .. " failed\n")
os.exit(failed == 0 and 0 or 1)
