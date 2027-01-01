-- healer_secret_screens_spec.lua — a SECRET secondary read must refuse the
-- healer snapshot, not cache a default (M8, Healer half, Dec 14 2026).
--
-- Healer.ReadTotals routed haste, manaRegen, intellect and level through
-- readOptional, which returns nil on a secret WITHOUT recording it. An ABSENT
-- api or a nil return SHOULD fall back to the default — but a secret return is
-- not absence: it silently became haste = 0 / regen 0 / intellect 200 / level
-- 60, the snapshot was stored in H._cachedHealer, and every later judgement
-- was computed from numbers the client was deliberately hiding. readRequired
-- records the field instead, and the existing `secretField` refusal then
-- returns nil WITHOUT touching the cache.
--
-- NOTE ON SCOPE. Tank.ReadTotals has the same shape and was left ALONE on
-- purpose: forever_live_fixes_spec B4 pins that a secret OPTIONAL tank read
-- degrades to 0 without failing the snapshot (a live Dec 9 Prot Paladin fix on
-- Forever 16001). That rule stands; this spec covers the healer only.
--
-- The sentinel technique is the tank spec's own: issecretvalue says yes for a
-- specific number, so the read fails closed exactly where a real secret would.
--
-- Run from the repo root:  lua5.1 tests/healer_secret_screens_spec.lua

local here = (arg and arg[0] or "tests/healer_secret_screens_spec.lua")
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
local H = assert(loadfile(root .. "/MightiePack/Modules/Models/Healer.lua"))("MightiePack", pkg)
check(type(H) == "table", "setup: the Healer model loads")

local function freshHealer()
  _G.InCombatLockdown = function() return false end
  _G.UnitLevel = function() return 60 end
  _G.UnitPowerMax = function() return 6400 end
  _G.GetSpellBonusHealing = function() return 510 end
  _G.GetSpellCritChance = function() return 16.5 end
  _G.UnitSpellHaste = function() return 4.0 end
  _G.GetManaRegen = function() return 105, 95 end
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

  -- CONTROL: an ABSENT api is not a secret — it still builds, with default 0.
  freshHealer()
  _G.UnitSpellHaste = nil
  H._cachedHealer = nil
  local snap2 = H.ReadTotals()
  check(type(snap2) == "table", "B6. an absent haste api still builds a snapshot")
  check(type(snap2) == "table" and snap2.haste == 0,
    "B7. and haste falls back to 0 (got "
    .. tostring(type(snap2) == "table" and snap2.haste) .. ")")

  -- B4-07: secret GetSpellCritChance(2) records secretField = "crit" and does
  -- NOT fall through to GetSpellCritChance().
  freshHealer()
  local fallbackCalled = false
  _G.GetSpellCritChance = function(school)
    if school == 2 then return SECRET end
    fallbackCalled = true
    return 16.5
  end
  _G.issecretvalue = function(v) return v == SECRET end
  local snap3 = H.ReadTotals()
  check(snap3 == nil and H._lastReason == "secret:crit" and not fallbackCalled,
    "B8. secret GetSpellCritChance(2) fails closed without falling through")
end

if failed > 0 then
  io.stderr:write(tostring(failed) .. " of " .. tostring(checks) .. " check(s) failed\n")
  os.exit(1)
end
print("healer_secret_screens_spec: ok (" .. tostring(checks) .. " checks)")
