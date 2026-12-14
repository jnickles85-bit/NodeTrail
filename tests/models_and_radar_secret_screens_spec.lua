-- models_and_radar_secret_screens_spec.lua — a SECRET secondary read must
-- refuse the snapshot, not cache a default (M8, Dec 14 2026).
--
-- Tank.ReadTotals and Healer.ReadTotals routed their single-source secondary
-- reads (level, dodge, parry, block, hpPerStamina / haste, manaRegen,
-- intellect, level) through readOptional, which returns nil on a secret
-- without recording it. An ABSENT api or a nil return SHOULD fall back to the
-- default — but a secret return is not absence: it silently became dodge = 0 /
-- haste = 0, the snapshot was stored in T._cachedTank / H._cachedHealer, and
-- every later judgement was computed from that lie. readRequired records the
-- field instead, and the existing `secretField` refusal then returns nil
-- WITHOUT touching the cache.
--
-- The sentinel technique is the tank spec's own: issecretvalue says yes for a
-- specific number, so the read fails closed exactly where a real secret would.
--
-- Run from the repo root:  lua5.1 tests/models_and_radar_secret_screens_spec.lua

local here = (arg and arg[0] or "tests/models_and_radar_secret_screens_spec.lua")
  :match("^(.*)[/\\][^/\\]*$") or "."
local root = here:gsub("[/\\]tests$", "")
if root == "tests" then root = "." end
local TOUCH = root .. "/MightiePack/Modules/Touchstone/"
local SECRET = 9999

local failed, checks = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

_G.UnitLevel = function() return 60 end
assert(loadfile(TOUCH .. "Constants.lua"))()
assert(loadfile(TOUCH .. "Weights.lua"))()
assert(loadfile(TOUCH .. "ChestAdvisor/StatOrders.lua"))()
local V = assert(loadfile(TOUCH .. "ChestAdvisor/Verdict.lua"))()
_G.Verdict = V
_G.Arbitration = assert(loadfile(TOUCH .. "ChestAdvisor/Arbitration.lua"))()

local pkg = {}
assert(loadfile(root .. "/MightiePack/Modules/Models/Physical.lua"))("MightiePack", pkg)
local T = assert(loadfile(root .. "/MightiePack/Modules/Models/Tank.lua"))("MightiePack", pkg)
local H = assert(loadfile(root .. "/MightiePack/Modules/Models/Healer.lua"))("MightiePack", pkg)
check(type(T) == "table" and type(H) == "table", "setup: both models load")

local function freshTank()
  _G.InCombatLockdown = function() return false end
  _G.UnitLevel = function() return 60 end
  _G.UnitHealthMax = function() return 7400 end
  _G.UnitArmor = function() return 500, 7800 end
  _G.UnitDefense = function() return 300, 115 end
  _G.GetDodgeChance = function() return 13.5 end
  _G.GetParryChance = function() return 11.0 end
  _G.GetBlockChance = function() return 16.5 end
  _G.GetShieldBlock = function() return 125 end
  _G.UnitHPPerStamina = function() return 15 end
  _G.issecretvalue = function() return false end
  T._cachedTank, T._lastReason = nil, nil
end
local SP = { class = "WARRIOR", weightsKey = "prot_defensive", context = "raid",
  level = 60, playerDefense = 410 }

-- ════════════════════════════════════════════════════════════════════
-- A. Tank: a secret secondary read refuses the snapshot.
-- ════════════════════════════════════════════════════════════════════
do
  freshTank()
  local snap = T.ReadTotals(SP)
  check(type(snap) == "table" and snap.dodge == 13.5,
    "A1. baseline: every readable field builds a snapshot")

  local secrets = {
    { name = "GetDodgeChance",    field = "dodge" },
    { name = "GetParryChance",    field = "parry" },
    { name = "GetBlockChance",    field = "blockChance" },
    { name = "GetShieldBlock",    field = "blockValue" },
    { name = "UnitHPPerStamina",  field = "hpPerStamina" },
    { name = "UnitLevel",         field = "level" },
  }
  for _, s in ipairs(secrets) do
    freshTank()
    local real = rawget(_G, s.name)
    _G[s.name] = function() return SECRET end
    _G.issecretvalue = function(v) return v == SECRET end
    local ok, res = pcall(T.ReadTotals, SP)
    check(ok, "A2." .. s.field .. ": a secret read does not raise")
    check(ok and res == nil,
      "A3." .. s.field .. ": a secret read refuses the snapshot (got "
      .. tostring(ok and res) .. ")")
    check(T._lastReason == ("secret:" .. s.field),
      "A4." .. s.field .. ": the reason names the field (got "
      .. tostring(T._lastReason) .. ")")
    check(T._cachedTank == nil,
      "A5." .. s.field .. ": nothing was cached from the poisoned read")
    _G[s.name] = real
  end

  -- CONTROL: an ABSENT api is not a secret — it still builds, with default 0.
  freshTank()
  _G.GetParryChance = nil
  T._cachedTank = nil
  local snap2 = T.ReadTotals(SP)
  check(type(snap2) == "table", "A6. an absent parry api still builds a snapshot")
  check(type(snap2) == "table" and snap2.parry == 0,
    "A7. and parry falls back to 0, exactly as before (got "
    .. tostring(type(snap2) == "table" and snap2.parry) .. ")")
end

-- ════════════════════════════════════════════════════════════════════
-- B. Healer: the same rule for its four secondary reads.
-- ════════════════════════════════════════════════════════════════════
local function freshHealer()
  _G.InCombatLockdown = function() return false end
  _G.UnitLevel = function() return 60 end
  _G.UnitPowerMax = function() return 6400 end
  _G.GetSpellBonusHealing = function() return 510 end
  _G.GetSpellCritChance = function() return 16.5 end
  _G.UnitSpellHaste = function() return 4.0 end
  _G.GetManaRegen = function() return 105 end
  _G.UnitStat = function() return 350, 350, 0, 0 end
  _G.issecretvalue = function() return false end
  H._cachedHealer, H._lastReason = nil, nil
end
do
  freshHealer()
  local snap = H.ReadTotals()
  check(type(snap) == "table" and snap.haste == 4.0,
    "B1. baseline: a readable healer snapshot builds")

  -- ReadTotals takes GetManaRegen's SECOND return and UnitStat's SECOND
  -- return, so each secret body keeps the shape the code expects.
  local secrets = {
    { name = "UnitSpellHaste", field = "haste",
      body = function() return SECRET end },
    { name = "GetManaRegen", field = "manaRegen",
      body = function() return 105, SECRET end },
    { name = "UnitStat", field = "intellect",
      body = function() return 350, SECRET, 0, 0 end },
    { name = "UnitLevel", field = "level",
      body = function() return SECRET end },
  }
  for _, s in ipairs(secrets) do
    freshHealer()
    local real = rawget(_G, s.name)
    _G[s.name] = s.body
    _G.issecretvalue = function(v) return v == SECRET end
    local ok, res = pcall(H.ReadTotals)
    check(ok, "B2." .. s.field .. ": a secret read does not raise")
    check(ok and res == nil,
      "B3." .. s.field .. ": a secret read refuses the snapshot (got "
      .. tostring(ok and res) .. ")")
    check(H._lastReason == ("secret:" .. s.field),
      "B4." .. s.field .. ": the reason names the field (got "
      .. tostring(H._lastReason) .. ")")
    check(H._cachedHealer == nil,
      "B5." .. s.field .. ": nothing was cached from the poisoned read")
    _G[s.name] = real
  end

  freshHealer()
  _G.UnitSpellHaste = nil
  H._cachedHealer = nil
  local snap2 = H.ReadTotals()
  check(type(snap2) == "table", "B6. an absent haste api still builds a snapshot")
  check(type(snap2) == "table" and snap2.haste == 0,
    "B7. and haste falls back to 0 (got "
    .. tostring(type(snap2) == "table" and snap2.haste) .. ")")
end

if failed > 0 then
  io.stderr:write(tostring(failed) .. " of " .. tostring(checks) .. " check(s) failed\n")
  os.exit(1)
end
print("models_and_radar_secret_screens_spec: ok (" .. tostring(checks) .. " checks)")
