-- touchstone_top_stat_dominance_spec.lua — the top-stat rollout
-- (Mightie, Nov 30, 2026: "All classes should prioritize their top stats",
-- generalising the Warrior STAT_DOMINANCE rule; scope and shape settled
-- with Bruce's pre-flight the same day).
--
-- THE RULE. Every spec's top stat decides the way Strength already decides
-- for Arms and Fury: when the candidate gains the top stat, the ranked
-- stats it loses are set aside before the verdict — however large the
-- loss — and when it loses the top stat, gains below it cannot forgive
-- that. Three scope decisions, Mightie's word on Bruce's recommendation:
--
--   1. The top stat dominates EVERY lower-ranked stat, not just the next
--      one down ("losses only on lower-priority stats, regardless of
--      loss size").
--   2. The top stat is read off the list IN FORCE for the spec and
--      context — the profile the verdict itself walks — so the rule
--      follows the lists when they are revised, instead of drifting
--      from a second table. The named Warrior pair (Strength over
--      Agility) is NOT derived and stays exactly as it was.
--   3. A CAPPED stat never dominates: Hit, Expertise and Defense lose
--      their value at the cap (the priority sheet's own use note), so
--      the dominant stat is the profile's highest UNCAPPED tier. A gain
--      on a capped stat, however large the loss below it, is judged by
--      the normal rules.
--
-- This spec drives Verdict.orderVerdict / evaluate directly, the seam the
-- lopsided spec uses: the pairs are the ruling's own shapes, per spec,
-- plus a battery over every shipped profile.
--
-- Run from the repo root:  lua5.1 tests/touchstone_top_stat_dominance_spec.lua

local here = (arg and arg[0] or "tests/touchstone_top_stat_dominance_spec.lua"):match("^(.*)[/\\][^/\\]*$") or "."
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
local V = assert(loadfile(TOUCH .. "ChestAdvisor/Verdict.lua"))()
_G.Verdict = V
_G.Arbitration = assert(loadfile(TOUCH .. "ChestAdvisor/Arbitration.lua"))()
check(type(V) == "table" and type(_G.Arbitration) == "table", "Verdict and Arbitration load")

local function spec(class, key, ctx, level)
  return { class = class, weightsKey = key, level = level or 60, context = ctx }
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- A. THE DERIVATION: each profile's dominant stat, read off its own list
-- ═══════════════════════════════════════════════════════════════════════════════
check(type(V.profileDominance) == "function",
  "Verdict.profileDominance exists (the derived dominance the rollout adds)")

local function dominantSet(class, key, ctx, level)
  if type(V.profileDominance) ~= "function" then return nil end
  local p = V.profileFor(spec(class, key, ctx, level))
  if type(p) ~= "table" then return nil end
  local m = V.profileDominance(p, level)
  if type(m) ~= "table" then return nil end
  local out = {}
  for word in pairs(m) do out[#out + 1] = word end
  table.sort(out)
  return table.concat(out, "+")
end

if type(V.profileDominance) == "function" then
  local CASES = {
    -- class, key, context, level, expected dominant stat set
    { "PALADIN", "holy", "dungeon", 60, "Healing" },
    { "DRUID", "resto", "dungeon", 60, "Healing" },
    { "SHAMAN", "resto", "dungeon", 60, "Healing" },
    { "WARRIOR", "arms", "dungeon", 60, "WeaponDps" },    -- Hit + Expertise capped; Weapon DPS now sits above Crit (owner-adopted placement)
    { "WARRIOR", "fury", "dungeon", 60, "WeaponDps" },    -- Weapon Skill + Hit capped; same placement
    { "WARRIOR", "arms", "leveling", 14, "WeaponDps" },
    { "MAGE", "frost", "dungeon", 60, "ArcanePower+FrostPower+SpellDamage+SpellPower" }, -- owner caster order
    { "MAGE", "arcane", "dungeon", 60, "ArcanePower+SpellDamage+SpellPower" }, -- Arcane damage added as a defect
    { "WARLOCK", "affliction", "dungeon", 60, "ShadowPower+SpellDamage+SpellPower" },
    { "SHAMAN", "elemental", "dungeon", 60, "SpellDamage+SpellPower" }, -- owner caster order
    { "DRUID", "feral_bear", "dungeon", 60, "Stamina" },
    { "HUNTER", "beast_mastery", "leveling", 14, "WeaponDps" },
    { "HUNTER", "beast_mastery", "dungeon", 60, "WeaponDps" }, -- Hit capped; ranged Weapon DPS sits above Crit (owner-adopted placement)
    -- Leveling rows (FIN-11): each leveling list is its doc line, and Hit,
    -- Expertise and Defense carry the doc's caps, so they are skipped here
    -- as at endgame.
    { "PRIEST", "shadow", "leveling", 14, "ShadowPower+SpellDamage+SpellPower" }, -- Hit 4% capped: skipped
    { "MAGE", "frost", "leveling", 14, "FrostPower+SpellDamage+SpellPower" },     -- Hit 4% capped: skipped
    { "DRUID", "balance", "leveling", 14, "SpellDamage+SpellPower" },              -- Hit 4% capped: skipped
    { "DRUID", "resto", "leveling", 14, "Healing" },
    { "WARRIOR", "prot", "leveling", 14, "Stamina" },              -- the doc's line has no Weapon DPS
    { "PALADIN", "prot", "leveling", 14, "Stamina" },              -- Defense 440 capped: skipped
    { "DRUID", "feral_bear", "leveling", 14, "Armor+Stamina" },     -- the Survival line
    { "DRUID", "feral_bear_offensive", "leveling", 14, "WeaponDps" }, -- the Threat line
    { "ROGUE", "assassination", "leveling", 14, "WeaponDps" },
  }
  for _, c in ipairs(CASES) do
    local got = dominantSet(c[1], c[2], c[3], c[4])
    print(("A. %-8s %-14s %-8s dominant: %s"):format(c[1], c[2], c[3], tostring(got)))
    check(got == c[5], ("A. %s %s %s: dominant is %s (got %s)"):format(c[1], c[2], c[3], c[5], tostring(got)))
  end
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- B. THE RULING'S OWN PAIRS, per spec (endgame unless noted)
-- ═══════════════════════════════════════════════════════════════════════════════
local function verdict(cand, eq, class, key, ctx, level)
  local s = spec(class, key, ctx, level)
  return V.orderVerdict(cand, eq, s, nil, V.profileFor(s))
end

-- Holy Paladin: the pair the Wonder audit traced (+1 Healing / -20 Intellect
-- read NOT_UPGRADE before the rollout; the ruling reads it Upgrade).
local hv, _, hd = verdict({ Healing = 1 }, { Intellect = 20 }, "PALADIN", "holy", "dungeon")
print(("B. Holy +1 Healing vs -20 Intellect: %s"):format(tostring(hv)))
check(hv == "UPGRADE", "B. Holy: +1 Healing vs -20 Intellect is an Upgrade (got " .. tostring(hv) .. ")")
check(type(hd) == "table" and type(hd.dominated) == "table" and #hd.dominated > 0,
  "B. Holy: the detail records the set-aside (the disclosure the tooltip names)")
local rv = verdict({ Intellect = 20 }, { Healing = 1 }, "PALADIN", "holy", "dungeon")
check(rv == "NOT_UPGRADE", "B. Holy reversed: -1 Healing vs +20 Intellect is a Downgrade (got " .. tostring(rv) .. ")")
-- Every lower stat at once: still an Upgrade (decision 1).
local av = verdict({ Healing = 1 }, { Intellect = 20, Crit = 15, Spirit = 10 }, "PALADIN", "holy", "dungeon")
check(av == "UPGRADE", "B. Holy: +1 Healing vs -20 Int -15 Crit -10 Spirit is an Upgrade (got " .. tostring(av) .. ")")
-- Top stat equal: dominance does not fire; the pair is judged by the normal
-- rules and nothing is set aside.
local ev, _, ed = verdict({ Healing = 5, Intellect = 5 }, { Healing = 5, Crit = 3 }, "PALADIN", "holy", "dungeon")
print(("B. Holy equal-Healing pair: %s (dominated: %s)"):format(tostring(ev), tostring(type(ed) == "table" and ed.dominated or nil)))
check(type(ed) == "table" and (ed.dominated == nil or #ed.dominated == 0),
  "B. Holy: with Healing equal, nothing is set aside")

-- Arms Warrior, endgame: with the owner-adopted Weapon DPS placement (Jeremy, Dec 13,
-- 2026) Weapon DPS is the dominant stat, not Crit — Hit/Expertise stay capped and the
-- new tier 3 outranks Crit at 4. A Crit gain against a Strength loss is therefore a
-- gain on a DOMINATED stat and no longer settles the pair.
local cv = verdict({ Crit = 1 }, { Strength = 20 }, "WARRIOR", "arms", "dungeon")
print(("B. Arms +1 Crit vs -20 Strength: %s"):format(tostring(cv)))
check(cv == "TRADE_OFF", "B. Arms: +1 Crit vs -20 Strength is a Trade-off now that "
  .. "Weapon DPS dominates Crit (got " .. tostring(cv) .. ")")
local crv = verdict({ Strength = 20 }, { Crit = 1 }, "WARRIOR", "arms", "dungeon")
check(crv == "NOT_UPGRADE", "B. Arms reversed: -1 Crit vs +20 Strength is a Downgrade (got " .. tostring(crv) .. ")")
-- The named Warrior pair is untouched by the derivation.
local wv = verdict({ Strength = 1 }, { Agility = 50 }, "WARRIOR", "arms", "dungeon")
check(wv == "UPGRADE", "B. Arms: the named pair still reads +1 Strength vs -50 Agility as an Upgrade (got " .. tostring(wv) .. ")")
-- A capped stat does not dominate (decision 3): +Hit against a big
-- Strength loss is judged by the normal rules, and they do not call it
-- an Upgrade.
local hv2 = verdict({ Hit = 2 }, { Strength = 20 }, "WARRIOR", "arms", "dungeon")
print(("B. Arms +2 Hit vs -20 Strength: %s"):format(tostring(hv2)))
check(hv2 ~= "UPGRADE", "B. Arms: capped Hit does not dominate (got " .. tostring(hv2) .. ")")

-- Affliction Warlock: the shipped list ranks the Spell Power tier first;
-- Hit sits below it and is set aside.
local lv = verdict({ SpellPower = 1 }, { Hit = 10 }, "WARLOCK", "affliction", "dungeon")
print(("B. Affliction +1 SpellPower vs -10 Hit: %s"):format(tostring(lv)))
check(lv == "UPGRADE", "B. Affliction: +1 SpellPower vs -10 Hit is an Upgrade (got " .. tostring(lv) .. ")")
local lrv = verdict({ Hit = 10 }, { SpellPower = 1 }, "WARLOCK", "affliction", "dungeon")
check(lrv == "NOT_UPGRADE", "B. Affliction reversed is a Downgrade (got " .. tostring(lrv) .. ")")

-- Feral Bear (Defensive): Stamina dominates.
local bv = verdict({ Stamina = 1 }, { Agility = 20 }, "DRUID", "feral_bear", "dungeon")
check(bv == "UPGRADE", "B. Bear: +1 Stamina vs -20 Agility is an Upgrade (got " .. tostring(bv) .. ")")

-- Restoration Shaman: Healing dominates Crit.
local sv = verdict({ Healing = 1 }, { Crit = 20 }, "SHAMAN", "resto", "dungeon")
check(sv == "UPGRADE", "B. Resto Shaman: +1 Healing vs -20 Crit is an Upgrade (got " .. tostring(sv) .. ")")

-- ═══════════════════════════════════════════════════════════════════════════════
-- C. LEVELING LISTS: the list in force decides there too
-- ═══════════════════════════════════════════════════════════════════════════════
local alv = verdict({ WeaponDps = 1 }, { Strength = 20 }, "WARRIOR", "arms", "leveling", 14)
print(("C. Arms leveling +1 WeaponDps vs -20 Strength: %s"):format(tostring(alv)))
check(alv == "UPGRADE", "C. Arms leveling: +1 WeaponDps vs -20 Strength is an Upgrade (got " .. tostring(alv) .. ")")
local blv = verdict({ WeaponDps = 1 }, { Agility = 20 }, "HUNTER", "beast_mastery", "leveling", 14)
check(blv == "UPGRADE", "C. BM leveling: +1 WeaponDps vs -20 Agility is an Upgrade (got " .. tostring(blv) .. ")")
-- FIN-11: a caster's leveling Hit is capped at the doc's same-level 4%, so
-- Spell Power is the top stat there, and a Hit gain does not dominate.
local flv = verdict({ SpellPower = 1 }, { Intellect = 20 }, "MAGE", "frost", "leveling", 14)
print(("C. Frost leveling +1 SpellPower vs -20 Intellect: %s"):format(tostring(flv)))
check(flv == "UPGRADE", "C. Frost leveling: +1 SpellPower vs -20 Intellect is an Upgrade (got " .. tostring(flv) .. ")")
local fhv = verdict({ Hit = 1 }, { SpellPower = 20 }, "MAGE", "frost", "leveling", 14)
print(("C. Frost leveling +1 Hit vs -20 SpellPower: %s"):format(tostring(fhv)))
check(fhv ~= "UPGRADE", "C. Frost leveling: capped Hit does not dominate (got " .. tostring(fhv) .. ")")
local ahv = verdict({ Hit = 1 }, { Strength = 20 }, "WARRIOR", "arms", "leveling", 14)
check(ahv ~= "UPGRADE", "C. Arms leveling: capped Hit does not dominate (got " .. tostring(ahv) .. ")")
-- Feral Bear gains leveling lists (Mightie, 2026-11-30).
local bsv = verdict({ Stamina = 1 }, { Agility = 20 }, "DRUID", "feral_bear", "leveling", 14)
check(bsv == "UPGRADE", "C. Bear Survival leveling: +1 Stamina vs -20 Agility is an Upgrade (got " .. tostring(bsv) .. ")")
local btv = verdict({ WeaponDps = 1 }, { Strength = 20 }, "DRUID", "feral_bear_offensive", "leveling", 14)
check(btv == "UPGRADE", "C. Bear Threat leveling: +1 WeaponDps vs -20 Strength is an Upgrade (got " .. tostring(btv) .. ")")

-- ═══════════════════════════════════════════════════════════════════════════════
-- D. THE ARMOUR PATH (evaluate), the Holy pair as items
-- ═══════════════════════════════════════════════════════════════════════════════
local HS = spec("PALADIN", "holy", "dungeon", 60)
local evv = V.evaluate(
  { canUse = true, line = { "C", "Chest Plate", "400 Armor", "+1 Healing" } },
  { line = { "W", "Chest Plate", "400 Armor", "+20 Intellect" } }, HS)
print(("D. Holy armour path, +1 Healing chest vs +20 Intellect chest: %s"):format(tostring(evv)))
check(evv == "UPGRADE", "D. Holy armour: the +1 Healing chest is an Upgrade (got " .. tostring(evv) .. ")")

-- ═══════════════════════════════════════════════════════════════════════════════
-- E. BATTERY: every shipped profile, both directions
-- ═══════════════════════════════════════════════════════════════════════════════
if type(V.profileDominance) == "function" then
  local classes = {}
  for class in pairs(V.WEIGHTS) do classes[#classes + 1] = class end
  table.sort(classes)
  local profiles, skipped = 0, 0
  for _, class in ipairs(classes) do
    local keys = {}
    for k in pairs(V.WEIGHTS[class]) do keys[#keys + 1] = k end
    table.sort(keys)
    for _, key in ipairs(keys) do
      for _, ctx in ipairs({ "dungeon", "leveling" }) do
        local level = (ctx == "leveling") and 14 or 60
        local s = spec(class, key, ctx, level)
        local p = V.profileFor(s)
        if type(p) == "table" and V.isOrderProfile(p) then
          local m = V.profileDominance(p, level)
          if type(m) == "table" then
            -- the pair is built from the derived map itself: a dominant
            -- word, and the last stat on its dominated list
            local dom = nil
            for word in pairs(m) do dom = word break end
            local lower = nil
            if dom and type(m[dom]) == "table" and #m[dom] > 0 then
              lower = m[dom][#m[dom]]
            end
            if dom and lower then
              profiles = profiles + 1
              local up = V.orderVerdict({ [dom] = 1 }, { [lower] = 50 }, s, nil, p)
              check(up == "UPGRADE",
                ("E. %s %s %s: +1 %s vs -50 %s is an Upgrade (got %s)"):format(class, key, ctx, dom, lower, tostring(up)))
              local down = V.orderVerdict({ [lower] = 50 }, { [dom] = 1 }, s, nil, p)
              check(down == "NOT_UPGRADE",
                ("E. %s %s %s: -1 %s vs +50 %s is a Downgrade (got %s)"):format(class, key, ctx, dom, lower, tostring(down)))
            else
              skipped = skipped + 1
            end
          else
            skipped = skipped + 1
          end
        end
      end
    end
  end
  print(("E. battery: %d profile-contexts exercised, %d skipped (no uncapped tier or no lower stat)"):format(profiles, skipped))
  check(profiles >= 50, "E. the battery exercised the shipped profiles broadly (got " .. profiles .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- F. A COMPARATOR-SPECIAL TIER IS NOT A RANKED TIER
-- ═══════════════════════════════════════════════════════════════════════════════
-- The dps_then_speed tier (kept in the comparator for the old Ret list)
-- reports weapon speed without ranking it. Dominance must not read its
-- words as a top stat: with equal DPS, the Strength tier below decides,
-- and the speed difference sets nothing aside.
do
  local fixture = {
    name = "Speed Fixture", kind = "order",
    tiers = {
      { name = "Weapon DPS & Speed", stats = { "WeaponDps", "WeaponSpeed" }, special = "dps_then_speed" },
      { name = "Strength & Attack Power", stats = { "Strength", "AttackPower" } },
    },
  }
  if type(V.profileDominance) == "function" then
    check(V.profileDominance(fixture, 60) == nil,
      "F. a special tier cannot dominate, and nothing ranks below the first ranked tier here")
  end
  local fs = { class = "PALADIN", weightsKey = "ret", level = 60, context = "dungeon" }
  local fv = V.orderVerdict(
    { WeaponDps = 18, WeaponSpeed = 2.0, Strength = 12 },
    { WeaponDps = 18, WeaponSpeed = 3.6, Strength = 8 }, fs, nil, fixture)
  print(("F. speed fixture, equal DPS, +4 Strength: %s"):format(tostring(fv)))
  check(fv == "UPGRADE", "F. equal DPS defers to Strength; speed is not set aside or ranked (got " .. tostring(fv) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- G. THE POOL FENCE (Mightie, Nov 30, 2026): a dominated loss larger
-- than a tenth of the character's pool for that stat is NOT forgiven.
-- ═══════════════════════════════════════════════════════════════════════════════
local function verdictP(cand, eq, class, key, ctx, level, pool)
  local s = spec(class, key, ctx, level)
  return V.orderVerdict(cand, eq, s, nil, V.profileFor(s), nil, pool)
end

-- Mightie's own pair. Protection (dungeon list): Stamina on top,
-- Strength ranked below it.
local pv, pr, pd = verdictP({ Stamina = 10 }, { Strength = 20 },
  "WARRIOR", "prot", "dungeon", 60, { Strength = 150 })
print(("G. Prot +10 Stamina vs -20 Strength, pool 150: %s"):format(tostring(pv)))
check(pv == "TRADE_OFF", "G. Prot: +10 Stamina vs -20 Strength on a 150 Strength "
  .. "pool is a Trade-off, not an Upgrade (got " .. tostring(pv) .. ")")
check(type(pr) == "string" and pr:find("more than a tenth", 1, true) ~= nil,
  "G. Prot: the reason names the fence (got " .. tostring(pr) .. ")")
-- The veto-naming pass (Jeremy, Dec 3): the blocked loss is named
-- with its share of the pool — 20 of 150 is 13% — so the line can
-- be audited at a glance, the same as the gain fence's line.
check(type(pr) == "string"
    and pr:find("20 Strength you'd give up is 13% of the 150 Strength you have",
      1, true) ~= nil,
  "G. Prot: the reason names the blocked loss with its pool share (got "
  .. tostring(pr) .. ")")
check(type(pd) == "table" and type(pd.poolFenced) == "table" and #pd.poolFenced == 1
    and pd.poolFenced[1].word == "Strength",
  "G. Prot: the detail records the fenced loss")
-- No pool read: nothing to measure against, the plain rule stands.
local nv = verdictP({ Stamina = 10 }, { Strength = 20 },
  "WARRIOR", "prot", "dungeon", 60, nil)
check(nv == "UPGRADE", "G. Prot: with no pool the pair keeps the plain rule (got "
  .. tostring(nv) .. ")")
-- Exactly a tenth is not MORE than a tenth.
local bv2 = verdictP({ Stamina = 10 }, { Strength = 20 },
  "WARRIOR", "prot", "dungeon", 60, { Strength = 200 })
check(bv2 == "UPGRADE", "G. Prot: a loss of exactly a tenth is still forgiven (got "
  .. tostring(bv2) .. ")")
-- A bigger pool forgives the same loss.
local gv = verdictP({ Stamina = 10 }, { Strength = 20 },
  "WARRIOR", "prot", "dungeon", 60, { Strength = 250 })
check(gv == "UPGRADE", "G. Prot: on a 250 pool the same pair is an Upgrade (got "
  .. tostring(gv) .. ")")
-- A small loss on the same pool is forgiven.
local sv = verdictP({ Stamina = 10 }, { Strength = 12 },
  "WARRIOR", "prot", "dungeon", 60, { Strength = 150 })
check(sv == "UPGRADE", "G. Prot: -12 Strength on a 150 pool is forgiven (got "
  .. tostring(sv) .. ")")
-- The fence never softens a loss ON the top stat.
local dv = verdictP({ Strength = 20 }, { Stamina = 10 },
  "WARRIOR", "prot", "dungeon", 60, { Strength = 150 })
check(dv == "NOT_UPGRADE", "G. Prot reversed: -10 Stamina stays a Downgrade (got "
  .. tostring(dv) .. ")")
-- A dominated stat with no pool read (Armor) keeps the plain rule.
local av2 = verdictP({ Stamina = 10 }, { Armor = 30 },
  "WARRIOR", "prot", "dungeon", 60, { Strength = 150 })
check(av2 == "UPGRADE", "G. Prot: a loss on a stat with no pool read keeps the "
  .. "plain rule (got " .. tostring(av2) .. ")")
-- The NAMED Warrior rule (Strength over Agility) is a separate ruling
-- and is not fenced, even with a pool in hand.
local wv2 = verdictP({ Strength = 1 }, { Agility = 50 },
  "WARRIOR", "arms", "dungeon", 60, { Agility = 100 })
check(wv2 == "UPGRADE", "G. Arms: the named pair is not fenced (got "
  .. tostring(wv2) .. ")")

print("")
if failed > 0 then
  print(("%d of %d check(s) failed"):format(failed, checks))
  os.exit(1)
end
print(("%d check(s) passed: the top stat decides for every spec, off the list in force"):format(checks))
