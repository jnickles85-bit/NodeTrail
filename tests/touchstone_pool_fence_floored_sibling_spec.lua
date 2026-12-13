-- touchstone_pool_fence_floored_sibling_spec.lua — the 12-pair hole Bruce's
-- verification of #314 found in the re-baseline.
--
-- THE SHAPE. A dominated pair carries TWO losses on the same reduced walk:
--   * SpellDamage 1–2  — at or below its POOL_FENCE_MIN_LOSS (11) and therefore
--     legitimately FLOORED, and
--   * SpellPower 18    — ABOVE its minimum, so it must be measured.
-- SpellPower has no pool of its own; poolShare resolves it against the
-- SpellDamage pool (the S1-03 fallback), which is 30 here, so the loss reads
-- 18/30 = 60% of a tenth-plus and the gain fence must convert the pair.
--
-- THE DEFECT (merged tree, #314). Flooring SpellDamage removes its entry from
-- the REDUCED pool (fencePool) the gain fence reads. SpellPower's measurement
-- IS that entry, so the above-minimum SpellPower loss silently found no pool,
-- contributed no term, and the pair read UPGRADE — an above-floor loss riding
-- unmeasured as a side effect of a floored sibling.
--
-- THE PRINCIPLE PINNED HERE. Flooring a word removes THAT WORD'S LOSS from
-- measurement. It must never remove the pool used to measure ANOTHER word's
-- loss. The reduced-pool hand-off itself stays: a floored loss is still not a
-- counted term, and the reverse tier still does not see it.
--
-- These legs FAIL on the merged tree (UPGRADE) and pass with the fix
-- (TRADE_OFF, with the SpellPower loss measured and named).
--
-- Run from the repo root:  lua5.1 tests/touchstone_pool_fence_floored_sibling_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)[/\\]tests[/\\][^/\\]+$")
if root == nil or root == "" then root = "." end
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

-- The dominance walk both affected specs use: Crit dominates, SpellDamage is
-- the first dominated word, SpellPower the second. Read from the shipped
-- profile, never hardcoded, so a future re-order is caught here.
local function dominanceOf(class, key, context)
  local spec = { class = class, weightsKey = key, context = context, level = 60 }
  local prof = V.profileFor(spec)
  local dom = prof and V.profileDominance(prof, 60) or nil
  local D, L, L2 = nil, nil, nil
  if type(dom) == "table" then
    -- RE-PINNED (Jeremy, Dec 13, 2026): the dominated list's ORDER is a Lua
    -- table's, so pick the two words by NAME — the fixture needs the spell
    -- damage pair specifically, not whatever sorts first.
    local function pick(list, want)
      for _, w in ipairs(list or {}) do
        if w == want then return w end
      end
      return list and list[1] or nil
    end
    for w, dominated in pairs(dom) do
      D = w
      L = pick(dominated, "SpellDamage")
      L2 = pick(dominated, "SpellPower")
      break
    end
  end
  return spec, prof, D, L, L2
end

-- The pool the grid uses for these pairs: a 30-point SpellDamage pool, so the
-- 18-point SpellPower loss is 60% of it through the fallback.
local function gridPool()
  return { Crit = 140, SpellDamage = 30, Intellect = 300, Stamina = 400, Spirit = 150 }
end

-- orient G, as the grid builds it: cand gains g on the dominant word and
-- carries the losses; eq carries them back.
local function pair(D, L, L2, sdLoss, otherLoss, gain)
  local cand = { [D] = 50 + (gain or 1), [L] = 40, [L2] = 30 }
  local eq = { [D] = 50, [L] = 40 + sdLoss, [L2] = 30 + (otherLoss or 0) }
  return cand, eq
end

-- ── A. the two affected specs, both floor-band SpellDamage losses ─────────────
-- RE-PINNED (Jeremy, Dec 13, 2026): the owner caster order puts the spell line at
-- tier 2 on every caster, so Crit no longer dominates it anywhere except Balance
-- (Crit 2, Haste 3, spell line 4) — the one shipped profile that still has the
-- shape this fixture describes.
for _, cs in ipairs({ { "DRUID", "balance" } }) do
  local spec, prof, D, L, L2 = dominanceOf(cs[1], cs[2], "dungeon")
  local tag = cs[1] .. "." .. cs[2]
  check(D == "Crit" and L == "SpellDamage" and L2 == "SpellPower",
    "A0. " .. tag .. " dungeon dominance is Crit > SpellDamage > SpellPower (got "
      .. tostring(D) .. " > " .. tostring(L) .. " > " .. tostring(L2) .. ")")

  check(V.poolFenceMinLoss("SpellDamage", 60) == 11
      and V.poolFenceMinLoss("SpellPower", 60) == 11,
    "A0b. the fixture sits on the real minimums (SpellDamage/SpellPower minLoss 11)")

  for _, sdLoss in ipairs({ 1, 2 }) do
    local cand, eq = pair(D, L, L2, sdLoss, 18)
    local v, r = V.orderVerdict(cand, eq, spec, nil, prof, nil, gridPool())
    print(("A. %-14s l=%d o=18 => %s"):format(tag, sdLoss, tostring(v)))
    check(v == "TRADE_OFF",
      ("A1. %s: a floored %d SpellDamage loss must not take the SpellPower pool with it "
        .. "— the 18-point SpellPower loss is above its minimum and must be measured "
        .. "(=> TRADE_OFF), got %s"):format(tag, sdLoss, tostring(v)))
    check(type(r) == "string" and r:find("Spell Power", 1, true) ~= nil,
      ("A2. %s: the line names the counted SpellPower loss (got %s)"):format(tag, tostring(r)))
    check(type(r) == "string" and r:find("60%", 1, true) ~= nil,
      ("A3. %s: and quotes its share of the 30-point damage pool, 18/30 = 60%% (got %s)")
        :format(tag, tostring(r)))
  end
end

-- ── B. the floor itself still works: no sibling loss, so nothing to measure ───
do
  local spec, prof, D, L, L2 = dominanceOf("DRUID", "balance", "dungeon")
  local cand, eq = pair(D, L, L2, 2, 0)
  local v = V.orderVerdict(cand, eq, spec, nil, prof, nil, gridPool())
  print(("B. floored SpellDamage alone => %s"):format(tostring(v)))
  check(v == "UPGRADE",
    "B1. a 2-point SpellDamage loss alone is still floored and forgiven (got " .. tostring(v) .. ")")
end

-- ── C. an AT-or-below-minimum SpellPower loss stays unmeasured too ────────────
do
  local spec, prof, D, L, L2 = dominanceOf("DRUID", "balance", "dungeon")
  local cand, eq = pair(D, L, L2, 2, 9)
  local v = V.orderVerdict(cand, eq, spec, nil, prof, nil, gridPool())
  print(("C. floored SpellDamage + 9 SpellPower => %s"):format(tostring(v)))
  check(v == "UPGRADE",
    "C1. a 9-point SpellPower loss is at or below minLoss 11 and stays unmeasured "
      .. "(got " .. tostring(v) .. ")")
end

-- ── D. the reduced-pool hand-off is NOT widened: the floored word is still
--       absent from the counted terms, so a floored sibling never counts ──────
do
  local spec, prof, D, L, L2 = dominanceOf("DRUID", "balance", "dungeon")
  -- SpellDamage 2 (floored) with NO SpellPower move: if the fix had wrongly
  -- restored the floored WORD into measurement this would be a Trade-off.
  local cand = { Crit = 51, SpellDamage = 40 }
  local eq = { Crit = 50, SpellDamage = 42 }
  local v, r = V.orderVerdict(cand, eq, spec, nil, prof, nil, gridPool())
  print(("D. floored word not re-counted => %s"):format(tostring(v)))
  check(v == "UPGRADE",
    "D1. the floored SpellDamage loss is still not a counted term (got " .. tostring(v)
      .. " — " .. tostring(r) .. ")")
end

if failed == 0 then
  print(string.format("touchstone_pool_fence_floored_sibling_spec: %d check(s), 0 failed", checks))
  print("touchstone_pool_fence_floored_sibling_spec: ok")
else
  print(string.format("touchstone_pool_fence_floored_sibling_spec: %d of %d check(s) failed",
    failed, checks))
  os.exit(1)
end
