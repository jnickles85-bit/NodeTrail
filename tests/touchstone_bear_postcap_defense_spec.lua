-- touchstone_bear_postcap_defense_spec.lua — the Feral Bear raid list's two
-- post-cap Defense tiers (audit 2026-12-14, finding F-01).
--
-- WHAT WAS WRONG. The Wowhead Feral Druid Tank Defensive list (updated
-- 2026-12-06) ranks Defense three times: "2. Defense (<440 Skill, Thick
-- Hide)", "4. Defense (>440, Thick Hide)" and "7. Defense (Otherwise)".
-- Tier 4 is the stat ranked ABOVE its cap; tier 7 "(Otherwise)" is the
-- Thick Hide TALENT alternative (a bear without the talent ranks Defense
-- 7th at any value), and this pack assumes Thick Hide — so tier 7 is an
-- inert duplicate of tier 4. The generator read both entries through the
-- page's caps map and stamped `capValue = 440` on them, and the
-- second-cap pass then added `afterValue = 440`: a [440, 440] clamp
-- window of width zero. Both tiers priced at nothing in BOTH directions —
-- +10 Defense above the cap was a "no change", and a +10 Defense gain
-- against a −10 Dodge loss was called NOT_UPGRADE "decided by Dodge".
-- Every other tank list (Warrior/Paladin prot, and Bear Dungeon) uses an
-- after-only tier and priced correctly.
--
-- THE FIX. `tools/gen_wowhead_priorities.py::parse_cap` now reads a
-- ">N" line as an after-floor (afterValue, capUnit raw for Defense)
-- instead of falling through to the caps map, and an "(Otherwise)" line
-- inherits that after-floor ONLY when the stat already has a ">N" tier
-- earlier on the same list (generator-narrowed after the PR #336 third-
-- party review, R-1; the generator-driving legs are in
-- tests/touchstone_gen_postcap_parse_spec.lua). The shipped raid tiers
-- are afterValue-only, regenerated from the JSON.
--
-- These checks drive Verdict.orderVerdict on the shipped profile; the
-- structural check reads the tier cap fields, not any wording.
--
-- Run from the repo root:  lua5.1 tests/touchstone_bear_postcap_defense_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."
local VERDICT_SRC = os.getenv("TS_VERDICT_SRC")
  or (root .. "/MightiePack/Modules/Touchstone/ChestAdvisor/Verdict.lua")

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
check(type(V) == "table" and type(V.WEIGHTS) == "table", "Verdict loads with WEIGHTS")

local function judge(class, key, ctx, cand, eq, extra)
  local spec = { class = class, weightsKey = key, context = ctx, level = 60 }
  for k, v in pairs(extra or {}) do spec[k] = v end
  local p = V.profileFor(spec)
  if not p then return nil, nil, nil end
  return V.orderVerdict(cand, eq, spec, nil, p)
end

-- A. The defect pair: +10 Defense ABOVE the 440 cap is an Upgrade, decided
-- by the after-cap Defense tier.
do
  local v, r, d = judge("DRUID", "feral_bear", "raid",
    { Defense = 460 }, { Defense = 450 }, { playerDefense = 450 })
  check(v == "UPGRADE", "A. bear raid +10 Defense above the 440 cap is an "
    .. "Upgrade (got " .. tostring(v) .. ")")
  check(d and d.decidedBy == "Defense (after 440)",
    "A. decided by Defense (after 440) (got " .. tostring(d and d.decidedBy) .. ")")
end

-- B. Below the cap the capped window still decides (no regression).
do
  local v, r, d = judge("DRUID", "feral_bear", "raid",
    { Defense = 420 }, { Defense = 410 }, { playerDefense = 400 })
  check(v == "UPGRADE", "B. bear raid +10 Defense below the cap is an Upgrade "
    .. "(got " .. tostring(v) .. ")")
  check(d and d.decidedBy == "Defense (below 440 cap)",
    "B. decided by Defense (below 440 cap) (got " .. tostring(d and d.decidedBy) .. ")")
end

-- C. The Dungeon list (after 435) is the reference the raid list now matches.
do
  local v, r, d = judge("DRUID", "feral_bear", "dungeon",
    { Defense = 460 }, { Defense = 450 }, { playerDefense = 450 })
  check(v == "UPGRADE", "C. bear dungeon +10 Defense above 435 is an Upgrade "
    .. "(got " .. tostring(v) .. ")")
  check(d and d.decidedBy == "Defense (after 435)",
    "C. decided by Defense (after 435) (got " .. tostring(d and d.decidedBy) .. ")")
end

-- D. The damaging shape: a Defense gain against a Dodge loss.
-- Batch 2 audit B3: Wowhead's trailing duplicate "Defense (Otherwise)" tier
-- (tier 8) is intentionally preserved as an inert bottom tier so Dodge
-- (tier 7, a survival stat) is never promoted into MINOR_LOSS_BOTTOM_TIERS.
-- +10 Defense (above 440) vs -10 Dodge must remain TRADE_OFF (never a
-- forgiveness UPGRADE).
do
  local v, r, d = judge("DRUID", "feral_bear", "raid",
    { Defense = 10 }, { Dodge = 10 }, { playerDefense = 450 })
  check(v == "TRADE_OFF", "D. +10 Defense (above cap) vs -10 Dodge is a "
    .. "Trade-off, not a forgiveness Upgrade (got " .. tostring(v) .. ")")
  check(d and d.decidedBy == "Defense (after 440)",
    "D. the Defense gain decides first (got " .. tostring(d and d.decidedBy) .. ")")
  local p = V.profileFor({ class = "DRUID", weightsKey = "feral_bear", context = "raid", level = 60 })
  local tiers = p and p.tiers or {}
  check(#tiers == 8, "D2. bear raid keeps 8 tiers including inert bottom Defense tier (got " .. #tiers .. ")")
  local last = tiers[#tiers]
  check(last and last.stats and last.stats[1] == "Defense" and last.afterValue == 440,
    "D2. tier 8 is the inert Defense (afterValue 440) bottom tier, keeping Dodge out of the forgiven slot")
end

-- E. No zero-width clamp window anywhere on the bear raid list: no tier
-- carries capValue and afterValue at the same bound.
do
  local p = V.profileFor({ class = "DRUID", weightsKey = "feral_bear", context = "raid", level = 60 })
  local zero = 0
  for _, t in ipairs(p and p.tiers or {}) do
    if type(t.capValue) == "number" and type(t.afterValue) == "number"
      and t.capValue <= t.afterValue then
      zero = zero + 1
    end
    if type(t.capPercent) == "number" and type(t.afterPercent) == "number"
      and t.capPercent <= t.afterPercent then
      zero = zero + 1
    end
  end
  check(zero == 0, "E. no zero-width cap window on the bear raid list (got "
    .. zero .. ")")
end

-- F. The other tank lists are untouched: the same pair still reads Upgrade
-- "Defense (after 440)".
do
  local v, r, d = judge("PALADIN", "prot", "raid",
    { Defense = 460 }, { Defense = 450 }, { playerDefense = 450 })
  check(v == "UPGRADE" and d and d.decidedBy == "Defense (after 440)",
    "F. Paladin prot raid still reads Upgrade decided by Defense (after 440)")
  local v2, r2, d2 = judge("WARRIOR", "prot_defensive", "raid",
    { Defense = 460 }, { Defense = 450 }, { playerDefense = 450 })
  check(v2 == "UPGRADE" and d2 and d2.decidedBy == "Defense (after 440)",
    "F. Warrior prot defensive raid still reads Upgrade decided by Defense (after 440)")
end

print(("touchstone_bear_postcap_defense_spec: %d check(s), %d failed")
  :format(checks, failed))
if failed == 0 then
  print("touchstone_bear_postcap_defense_spec: ok")
end
os.exit(failed == 0 and 0 or 1)
