-- touchstone_levelingonly_skip_fixture_spec.lua — the CONSTRUCTED FIXTURE for the
-- `levelingOnly`-skip (the B8 coverage gap flagged in PR 2, part 3).
--
-- WHY IT EXISTS. The skip shipped with PR 1 (the L60 SHAMAN.resto defect: a
-- leveling-only Spell Damage tail sat in the ENDGAME board, so the board's bottom
-- slot was a tier no level-60 player could ever buy, and the bottom-slot
-- forgiveness forgave nothing). PR 2's defect fix then removed that tail — and
-- with it the last `levelingOnly` tier any shipped endgame list carried. The
-- skip's behaviour stayed, but B8's coverage of it went with the board. This
-- spec constructs the board the shipped data no longer contains, so the skip is
-- pinned by behaviour rather than by a record that might come back or not.
--
-- WHAT IT PINS, on a profile built here (Stamina > Intellect > MP5 > Spell
-- Damage, the last tagged levelingOnly — the retired Resto Shaman shape):
--   A. minorLossFloor skips the inactive tier: at 60 the bottom slot is MP5
--      (tier 3 of 4) and the bottom TWO start at Intellect (tier 2); at 59 the
--      same calls return 4 and 3.
--   B. The tier WEIGHT board shrinks with it: MP5 weighs 1/3 at 60 and 2/4 at
--      59 — N counts active positions only, so a skipped tier cannot dilute
--      every other tier's weight.
--   C. End to end, the defect's exact shape: +5 Intellect against −1 MP5 is
--      forgiven at 60 (MP5 is the bottom ACTIVE slot) and is a Trade-off at 59
--      (MP5 sits above the leveling-only tier that is the bottom there).
--   D. The floor still has a floor: at 60 a −8 MP5 loss is past it and is not
--      forgiven.
--   E. At 60 a loss on the leveling-only tier is not ranked at all — +5
--      Intellect against −20 Spell Damage is an Upgrade at 60 (nothing to lose)
--      and a Trade-off at 59 (the tier is live there).
--
-- MEASURED, THEN MUTATION-CHECKED. Every expected value below was read off the
-- shipped engine. The spec was then run against a copy of Verdict.lua with the
-- `outAt60` skip in minorLossFloor and distinctPositions removed: A1, A3, B1, B3
-- and C1 fail there (5 of 13), so the skip is what carries them. A2, A4, B2, C2
-- and E2 are level-59 legs and cannot move. D1 and E1 pass on the mutant too —
-- a past-the-floor loss is a Trade-off whether or not the skip runs, and the
-- engine forgives the Spell Damage loss either way — so they pin the shipped
-- behaviour without discriminating on the skip, and are recorded as such.
--
-- Run from the repo root:  lua5.1 tests/touchstone_levelingonly_skip_fixture_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."
local VERDICT_SRC = os.getenv("TS_VERDICT_SRC") or (root .. "/MightiePack/Modules/Touchstone/ChestAdvisor/Verdict.lua")

local failed, checks = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

_G.UnitLevel = function() return 60 end
local V = assert(loadfile(VERDICT_SRC))()
_G.Verdict = V
check(type(V) == "table", "Verdict loads")

-- The constructed board: the retired Resto Shaman endgame shape, with the
-- leveling-only tail still on it.
local P = { name = "Constructed leveling-only tail", kind = "order", tiers = {
  { name = "Stamina", stats = { "Stamina" } },
  { name = "Intellect", stats = { "Intellect" } },
  { name = "MP5", stats = { "MP5" } },
  { name = "Spell Damage", stats = { "SpellDamage" }, levelingOnly = true },
} }

local function go(cand, eq, level)
  local spec = { class = "SHAMAN", weightsKey = "resto", level = level }
  return V.orderVerdict(cand, eq, spec, nil, P)
end

-- ── A. the bottom slot is the last ACTIVE tier ──────────────────────────────
check(V.minorLossFloor(P, 1, 60) == 3,
  "A1. at 60 the bottom slot is MP5, tier 3 of 4 (got " .. tostring(V.minorLossFloor(P, 1, 60)) .. ")")
check(V.minorLossFloor(P, 1, 59) == 4,
  "A2. at 59 the bottom slot is the leveling-only tier itself (got " .. tostring(V.minorLossFloor(P, 1, 59)) .. ")")
check(V.minorLossFloor(P, 2, 60) == 2,
  "A3. at 60 the bottom TWO start at Intellect, tier 2 (got " .. tostring(V.minorLossFloor(P, 2, 60)) .. ")")
check(V.minorLossFloor(P, 2, 59) == 3,
  "A4. at 59 the bottom two start at MP5, tier 3 (got " .. tostring(V.minorLossFloor(P, 2, 59)) .. ")")

-- ── B. the weight board shrinks with the skip ───────────────────────────────
do
  local w60, n60 = V.lopsidedTierRank(3, P, 60)
  local w59, n59 = V.lopsidedTierRank(3, P, 59)
  check(n60 == 3 and w60 == 1,
    "B1. at 60 MP5 is the bottom of a 3-position board (got " .. w60 .. "/" .. n60 .. ")")
  check(n59 == 4 and w59 == 2,
    "B2. at 59 MP5 is 2 of 4 positions (got " .. w59 .. "/" .. n59 .. ")")
  check(math.abs(V.lopsidedTierWeight(3, P, 60) - 1 / 3) < 1e-9
      and math.abs(V.lopsidedTierWeight(3, P, 59) - 2 / 4) < 1e-9,
    "B3. the weight is 1/3 at 60 and 2/4 at 59")
end

-- ── C. the defect's exact shape: forgiven at 60, not at 59 ──────────────────
check(go({ Intellect = 5 }, { MP5 = 1 }, 60) == "UPGRADE",
  "C1. +5 Intellect vs -1 MP5 is forgiven at 60 — MP5 is the bottom ACTIVE slot (got "
    .. tostring(go({ Intellect = 5 }, { MP5 = 1 }, 60)) .. ")")
check(go({ Intellect = 5 }, { MP5 = 1 }, 59) == "TRADE_OFF",
  "C2. the same pair at 59 is a Trade-off — MP5 sits above the leveling-only bottom (got "
    .. tostring(go({ Intellect = 5 }, { MP5 = 1 }, 59)) .. ")")

-- ── D. the floor still has a floor ──────────────────────────────────────────
check(go({ Intellect = 5 }, { MP5 = 8 }, 60) == "TRADE_OFF",
  "D1. a -8 MP5 loss is past the floor and is not forgiven at 60 (got "
    .. tostring(go({ Intellect = 5 }, { MP5 = 8 }, 60)) .. ")")

-- ── E. an inactive tier is not ranked at all ────────────────────────────────
check(go({ Intellect = 5 }, { SpellDamage = 20 }, 60) == "UPGRADE",
  "E1. at 60 the leveling-only tier is not ranked: -20 Spell Damage costs nothing (got "
    .. tostring(go({ Intellect = 5 }, { SpellDamage = 20 }, 60)) .. ")")
check(go({ Intellect = 5 }, { SpellDamage = 20 }, 59) == "TRADE_OFF",
  "E2. the same pair at 59 is a Trade-off — the tier is live there (got "
    .. tostring(go({ Intellect = 5 }, { SpellDamage = 20 }, 59)) .. ")")

if failed == 0 then
  print(string.format("touchstone_levelingonly_skip_fixture_spec: %d check(s), 0 failed", checks))
  print("touchstone_levelingonly_skip_fixture_spec: ok")
else
  print(string.format("touchstone_levelingonly_skip_fixture_spec: %d of %d check(s) failed", failed, checks))
  os.exit(1)
end
