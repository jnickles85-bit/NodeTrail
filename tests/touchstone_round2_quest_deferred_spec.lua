-- touchstone_round2_quest_deferred_spec.lua — Jia round-2 audit VB-3, PINNED.
--
-- THE AUDIT SAID the quest-reward hooks and the QUEST_* frame install at
-- load (ChestAdvisor.lua:8062-8063), so a disabled module would still hook
-- the quest UI. Verified against the shipped bytes before any fix was
-- attempted: the two calls at those lines sit INSIDE
-- `initQuestSurface()`, and the only caller of that function is
-- ChestAdvisor.Enable() (the fold that deferred every load-time surface).
-- A disabled module installs nothing — the finding does not hold at the
-- base this spec runs against, so there is no fix to make; this spec pins
-- the behaviour so a future re-cut cannot quietly move the calls back to
-- load time.
--   Q1 after LOAD, no Enable: no ChestAdvisor_QuestFrame exists, no
--      QUEST_* event is registered, refreshQuestMarkers is unpublished.
--   Q2 after Enable: the frame exists and the four QUEST_* events are
--      registered.
--
-- NOTE: unlike the round-2 fix specs, this one PASSES on the base — it is
-- a regression pin for already-correct behaviour, not a fix proof.
--
-- Run from the repo root:
--   lua5.1 tests/touchstone_round2_quest_deferred_spec.lua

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

tinsert = table.insert
tremove = table.remove
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
MightiePackDB = { modules = {} }
StatForgeDB = { ui = { scale = 1 }, firstUse = false }
ChestAdvisorDB = { gearFor = "holy", context = "raid" }

local pkg = { PackVersion = function() return "0.5.0" end }
_G.MightiePack = pkg

local framesByName = {}
local questRegistrations = 0
local rawCreateFrame = CreateFrame
CreateFrame = function(kind, name, parent, template)
  local f = rawCreateFrame(kind, name, parent, template)
  if name then framesByName[name] = f end
  local rawReg = f.RegisterEvent
  f.RegisterEvent = function(self, ev)
    if type(ev) == "string" and ev:sub(1, 6) == "QUEST_" then
      questRegistrations = questRegistrations + 1
    end
    if rawReg then return rawReg(self, ev) end
  end
  return f
end

local TOUCH = root .. "/MightiePack/Modules/Touchstone/"
local function loadFile(name)
  local chunk, err = loadfile(TOUCH .. name)
  check(chunk ~= nil, "loadfile " .. name .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. name .. ": " .. tostring(e))
end

for _, name in ipairs({
  "Bootstrap.lua", "Constants.lua", "Weights.lua",
  "ChestAdvisor/Marks.lua", "ChestAdvisor/Verdict.lua", "ChestAdvisor/StatOrders.lua",
  "ChestAdvisor/Arbitration.lua", "ChestAdvisor/ChestAdvisor.lua", "GearAPI.lua",
}) do
  loadFile(name)
end

local CA = _G.ChestAdvisor
check(type(CA) == "table", "the advisor loads")

-- Q1: loaded but never enabled — nothing quest-shaped exists.
check(framesByName["ChestAdvisor_QuestFrame"] == nil,
  "Q1 no quest event frame exists before Enable")
check(questRegistrations == 0,
  "Q1 no QUEST_* event is registered before Enable (got " .. tostring(questRegistrations) .. ")")
check(type(CA.refreshQuestMarkers) == "nil",
  "Q1 refreshQuestMarkers is not published before Enable")

-- Q2: Enable installs the surface, exactly as the fold promises.
local okEnable, enableErr = pcall(CA.Enable)
check(okEnable, "ChestAdvisor.Enable: " .. tostring(enableErr))
check(framesByName["ChestAdvisor_QuestFrame"] ~= nil,
  "Q2 the quest event frame exists after Enable")
check(questRegistrations == 4,
  "Q2 the four QUEST_* events register at Enable (got " .. tostring(questRegistrations) .. ")")
check(type(CA.refreshQuestMarkers) == "function",
  "Q2 refreshQuestMarkers is published after Enable")

if failed > 0 then
  io.stderr:write(tostring(failed) .. " of " .. tostring(checks) .. " check(s) failed\n")
  os.exit(1)
end
print("touchstone_round2_quest_deferred_spec: ok (" .. tostring(checks) .. " checks)")
