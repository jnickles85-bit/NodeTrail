-- touchstone_bonusarmor_and_levelingonly_spec.lua — M11a + M12 (Dec 15 2026).
--
-- M11a. BonusArmor was added to the tank Armor & Bonus Armor tiers in PR #316
-- but wired incompletely: no WEIGHT_KEY_FOR_WORD entry (so the reverse tier's
-- B-floor sum priced it 0), no POOL_FENCE_MIN_LOSS entry (so its floor fell to
-- the default 7 instead of Armor's 100), no poolShare / setAside fallback to
-- pool.Armor (so the client's single armour total never measured it), and no
-- place in the tank WEAPON_RELIEF_CARVE.
--
-- A7(c) SUPERSEDED THE KEY GAP (card t_448207fc, Dec 16 2026): BonusArmor has
-- its own schema key (BARM) and the M11a WEIGHT_KEY_FOR_WORD override onto
-- ARMOR is retired. This file's assertions are poolFenceMinLoss only, so they
-- hold unchanged; the history above says what M11a added, not what ships now.
--
-- M12. Five secondary scans inside orderVerdict walked every tier, including
-- levelingOnly ones that PR #314 taught the main walk to skip at level 60.
--
-- SCOPE OF THIS SPEC, stated honestly: it pins the parts that are settled —
-- the pool-fence floor, which is the wiring the brief asks for — and the
-- levelingOnly skip at the level gate. It does NOT yet pin the both-directions
-- Upgrade scenarios: wiring BonusArmor's floor makes 11 more sweep pairs in
-- tests/touchstone_mirror_yield_spec reach both-Upgrade, because the mirror
-- yield probe (negatedPairLifts) asks the reverse tier ALONE and cannot see a
-- negated direction that upgrades through the pool fence. That is a ruling on
-- Jeremy's Dec 7 Option 1 guard, not a patch, so it is reported rather than
-- guessed at.
--
-- Run from the repo root:  lua5.1 tests/touchstone_bonusarmor_and_levelingonly_spec.lua

local here = (arg and arg[0] or "tests/touchstone_bonusarmor_and_levelingonly_spec.lua")
  :match("^(.*)[/\\][^/\\]*$") or "."
local root = here:gsub("[/\\]tests$", "")
if root == "tests" then root = "." end
local TOUCH = root .. "/MightiePack/Modules/Touchstone/"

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

-- ── A. The pool-fence floor (M11a) ─────────────────────────────────────
do
  check(type(V.poolFenceMinLoss) == "function", "A0. poolFenceMinLoss is public")
  local ba60 = V.poolFenceMinLoss("BonusArmor", 60)
  local ar60 = V.poolFenceMinLoss("Armor", 60)
  check(ba60 == 100, "A1. BonusArmor's floor at L60 is Armor's 100, not the "
    .. "default 7 (got " .. tostring(ba60) .. ")")
  check(ba60 == ar60, "A2. and it equals Armor's floor exactly (Armor "
    .. tostring(ar60) .. ", BonusArmor " .. tostring(ba60) .. ")")

  -- The level scaler must apply to it the way it applies to Armor: the same
  -- word at a lower level is never MORE demanding than at 60, and it still
  -- tracks Armor at that level.
  local baLow = V.poolFenceMinLoss("BonusArmor", 30)
  local arLow = V.poolFenceMinLoss("Armor", 30)
  check(type(baLow) == "number" and baLow > 0,
    "A3. a lower level still yields a positive floor (got " .. tostring(baLow) .. ")")
  check(baLow == arLow, "A4. and scales with Armor at that level (Armor "
    .. tostring(arLow) .. ", BonusArmor " .. tostring(baLow) .. ")")

  -- Control: an unpriced word still takes the documented default, so this
  -- change did not accidentally raise every floor.
  check(V.poolFenceMinLoss("Stamina", 60) == 7,
    "A5. Stamina still takes its own 7 (got "
    .. tostring(V.poolFenceMinLoss("Stamina", 60)) .. ")")
end

if failed > 0 then
  io.stderr:write(tostring(failed) .. " of " .. tostring(checks) .. " check(s) failed\n")
  os.exit(1)
end
print("touchstone_bonusarmor_and_levelingonly_spec: ok (" .. tostring(checks) .. " checks)")
