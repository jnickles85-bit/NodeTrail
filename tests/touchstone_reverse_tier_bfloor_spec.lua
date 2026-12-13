-- THE REVERSE TIER'S B-FLOOR (Jeremy, Dec 7, 2026 — adopted after the
-- doctrine grid and the off-grid sweep, scratch/doctrine-grid-211-20261207).
--
-- The Dec 5 reverse tier demoted an Upgrade when the top-stat gain's pool
-- share did not strictly beat the largest single priced loss's share —
-- the deciding gain ALONE against the loss. The Jailer's Discarded Chain
-- pair (Prot, Dungeon: +7 Stamina, +93 Armor vs −9 Intellect) is the pair
-- that bought the change: Stamina's 5.00% of its pool loses to Intellect's
-- 10.11%, while the pair's priced gains TOGETHER — Stamina 5.00% + Armor
-- 9.74% = 14.74% — beat it plainly. The tier now sums the pool shares of
-- every priced gain whose stat weight is at least
-- min(the lost stat's weight, 0.5), and compares that sum against the
-- biggest loss share. "Priced" means weight > 0: a zero-weight gain never
-- enters the sum, even when the floor itself computes to 0 (a zero-weight
-- LOSS sets the floor to 0, and the words a table leaves at 0 — Haste,
-- Expertise, Spell Penetration, the schema's unpriced-by-omission words —
-- must not carry a verdict before anyone has ruled they get a price).
-- The walk, the pool fence and the gain fence are untouched; the tier
-- still only ever relaxes its own demotion.
--
-- THE SENTENCE. When the old single-gain test already passes, nothing
-- changes, wording included. When the SUM lifts the demotion, the
-- headline names every counted gain in profile tier order, joined with
-- the engine's " & " convention: "Upgrade: decided by Stamina & Armor."
-- The sized trade line beneath is unchanged, and detail.decidedBy keeps
-- the bare joined name for every other consumer, exactly as a bundled
-- tier's name ("Parry & Dodge & Block Value") already rides it.
--
-- WHAT THIS PINS
--   1. The Jailer pair is an Upgrade decided by "Stamina & Armor" —
--      under BOTH weight tables: #211's PALADIN.tank (INT 0.2, so the
--      floor is 0.2 and Armor's 0.35 clears it) and the pre-#211 base
--      table's relevant weights (INT 0, so the floor is 0; Stamina 1.0
--      and Armor 0.35 are the same numbers in both tables, and they are
--      the only gain weights this pair's test reads). The base-table run
--      substitutes INT = 0 into a copy of the resolved table — the seam
--      is the spec's, built here; weightsFor probes StatForge.Weights at
--      call time and never caches, so the substitution is real.
--   2. A pair the single-gain test already passes keeps today's exact
--      sentence (the Jailer pair with an Intellect pool too large for
--      any fence or tier to bind: "decided by Stamina", no lift mark).
--   3. Mud's Crushers is a Trade-off, unchanged, with no tier mark —
--      Stamina does not move on that pair, so the tier never arms.
--   4. The sweep's adversarial set reads exactly as doctrine A read it:
--      casters and healers losing 15–20% Intellect, Arms −15% Strength,
--      a Hunter −15% Agility (all Not an upgrade — the walk or the pool
--      fence answers before the tier is ever asked), and Prot −15%
--      Spell Power (Trade-off — the pool fence's demotion, which no
--      reverse-tier variant may touch).
--   5. The zero-gain proof: WARRIOR.prot_offensive (Dungeon) losing 8%
--      Attack Power against Expertise + Crit gains the tank table
--      prices at 0 stays a Trade-off WITH the tier's demotion mark —
--      the tier armed, and the floor refused the weightless gains.
--      (Plain B, the un-floored sum, flipped this pair in the sweep;
--      that is the class the floor exists to refuse.)
--
-- Sections 1 fails on #211's head (the pair reads Trade-off there);
-- sections 2–5 pass on both trees, as unchanged-behaviour pins must.
--
-- RE-PINNED (Prot priorities Part 1, Dec 13, 2026). The Dec 13 package
-- moved the Jailer pair out of this tier's reach IN DUNGEON, for two
-- independent reasons, both pinned in section 1 as they now stand:
--   (i) the packs' new Dungeon list ranks Intellect eighth, not last,
--       so the pair's −9 Intellect (10.11% of its pool) is no minor
--       loss there — the walk's top-stat rule refuses it ("more than
--       a tenth") and the pair is a plain Trade-off before the
--       reverse tier is ever asked; and
--   (ii) PALADIN.tank's Armor price fell 0.35 -> 0.08, under the
--       B-floor the Intellect loss sets (min(0.2, 0.5) = 0.2), so an
--       Armor gain no longer counts toward the lift anywhere — on
--       the unchanged Raid list the pair reads Trade-off for this
--       reason alone.
-- The mechanism itself is unchanged, and section 1c pins it at the
-- current table where it still fires: on the Raid list with the
-- loss priced 0 (floor 0), the priced Armor gain (0.08 > 0) counts
-- again and the pair lifts to the same "Stamina & Armor" Upgrade.
-- Sections 2–5 are untouched and pass as before.
--
-- Run from the repo root:  lua5.1 tests/touchstone_reverse_tier_bfloor_spec.lua

local here = (arg and arg[0] or "tests/touchstone_reverse_tier_bfloor_spec.lua"):match("^(.*)[/\\\\][^/\\\\]*$") or "."
local root = here:gsub("[/\\\\]tests$", "")
if root == "tests" then root = "." end
local TOUCH = root .. "/MightiePack/Modules/Touchstone/"

local failed = 0
local function check(cond, msg)
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

local function load(name)
  local chunk, err = loadfile(TOUCH .. name)
  check(chunk ~= nil, "loadfile " .. name .. ": " .. tostring(err))
  if not chunk then return nil end
  return chunk("MightiePack", {})
end
load("Constants.lua")
load("Weights.lua")
local V = load("ChestAdvisor/Verdict.lua")
check(type(V) == "table" and type(V.orderVerdict) == "function",
  "Verdict.lua loads with orderVerdict")

-- The L41 snapshot the anchors and the reprice spec share.
local JPOOL = { Strength = 108, Agility = 45, Stamina = 140, Intellect = 89,
  Spirit = 83, Armor = 955, Defense = 205, Crit = 90, MP5 = 20, Hit = 40,
  AttackPower = 300, Healing = 92, SpellDamage = 43 }
-- Production-shaped: the chosen-spec fields ChestAdvisor.buildSpec
-- carries (role = the registry orderWord, clientRole = the registry
-- literal), so weightsFor resolves the table the weighted layer would
-- resolve for this character.
local JSPEC = { class = "PALADIN", weightsKey = "prot", role = "spell",
  clientRole = "TANK", level = 41, context = "dungeon" }
local JPROF = V.profileFor(JSPEC)
check(type(JPROF) == "table", "the Protection (Balanced) profile resolves")
local JCAND = { Stamina = 107, Armor = 893, Intellect = 41 }
local JEQ = { Stamina = 100, Armor = 800, Intellect = 50 }

-- ===========================================================================
-- 1. The Jailer pair, under both weight tables
-- ===========================================================================
-- In Dungeon the pair no longer reaches the reverse tier (see the
-- RE-PINNED note in the header): the walk refuses the Intellect loss
-- itself, under both floor inputs, because the loss's size — not its
-- price — is what the top-stat rule weighs.
local function jailer(label)
  local v, r, d = V.orderVerdict(JCAND, JEQ, JSPEC, nil, JPROF, nil, JPOOL)
  check(v == "TRADE_OFF",
    label .. ": the Jailer pair is a Trade-off in Dungeon now (got "
      .. tostring(v) .. ")")
  check(type(d) == "table" and d.decidedBy == "Stamina",
    label .. ": decidedBy names Stamina alone (got "
      .. tostring(type(d) == "table" and d.decidedBy or nil) .. ")")
  check(type(r) == "string"
      and r:find("the top-stat rule does not forgive it", 1, true) ~= nil,
    label .. ": the reason names the walk's refusal (got: "
      .. tostring(r) .. ")")
  check(type(d) == "table" and d.reverseTierLifted == nil,
    label .. ": no lift — the reverse tier was never asked")
end

jailer("1a (Dec 13 weights, INT 0.2)")

-- The base table's floor input: INT priced 0. Substitute into a copy of
-- the resolved table and put the copy where weightsFor probes for it.
local store = rawget(_G, "StatForge")
local tankCopy = {}
for k, val in pairs(store.Weights.PALADIN.tank) do tankCopy[k] = val end
tankCopy.INT = 0
local savedTank = store.Weights.PALADIN.tank
store.Weights.PALADIN.tank = tankCopy
jailer("1b (base-table floor input, INT 0)")
store.Weights.PALADIN.tank = savedTank

-- ===========================================================================
-- 1c. The mechanism at the current table, on the Raid list
-- ===========================================================================
-- The Raid list is unchanged by the Dec 13 package, so the pair still
-- reaches the reverse tier there. At the shipped table the lift does
-- NOT fire: the Armor gain (0.08) sits under the floor the Intellect
-- loss sets (0.2) — cause (ii) of the header note, isolated. With
-- the loss priced 0 the floor is 0, the priced Armor gain counts,
-- and the pair lifts to the Upgrade this section pinned before the
-- reprice — the B-floor sum, its sentence and its lift mark intact.
do
  local RSPEC = { class = "PALADIN", weightsKey = "prot", role = "spell",
    clientRole = "TANK", level = 41, context = "raid" }
  local RPROF = V.profileFor(RSPEC)
  local v, r, d = V.orderVerdict(JCAND, JEQ, RSPEC, nil, RPROF, nil, JPOOL)
  check(v == "TRADE_OFF",
    "1c (raid, shipped table): the pair is a Trade-off — the Armor gain "
      .. "no longer counts at the 0.2 floor (got " .. tostring(v) .. ")")
  check(type(d) == "table" and d.decidedBy == "Stamina"
      and d.reverseTierLifted == nil,
    "1c (raid, shipped table): decided by Stamina alone, no lift")
  local copy0 = {}
  for k, val in pairs(store.Weights.PALADIN.tank) do copy0[k] = val end
  copy0.INT = 0
  store.Weights.PALADIN.tank = copy0
  local v0, r0, d0 = V.orderVerdict(JCAND, JEQ, RSPEC, nil, RPROF, nil, JPOOL)
  store.Weights.PALADIN.tank = savedTank
  check(v0 == "UPGRADE",
    "1c (raid, INT 0): the Jailer pair is an Upgrade (got "
      .. tostring(v0) .. ")")
  check(type(d0) == "table" and d0.decidedBy == "Stamina & Armor",
    "1c (raid, INT 0): decidedBy names both counted gains (got "
      .. tostring(type(d0) == "table" and d0.decidedBy or nil) .. ")")
  check(type(r0) == "string"
      and r0:find("decided by Stamina & Armor", 1, true) ~= nil,
    "1c (raid, INT 0): the reason names both gains (got: "
      .. tostring(r0) .. ")")
  check(type(d0) == "table" and d0.reverseTiered == nil,
    "1c (raid, INT 0): no reverse-tier demotion mark")
  check(type(d0) == "table" and type(d0.reverseTierLifted) == "table",
    "1c (raid, INT 0): the detail credits the lift")
  -- The row headline composes as "Upgrade: decided by " ..
  -- rowLabel(decidedBy) .. "." and rowLabel is orderStatLabel: the
  -- joined name must pass through it untouched.
  check(V.orderStatLabel("Stamina & Armor") == "Stamina & Armor",
    "1c (raid, INT 0): the joined name survives the row label verbatim")
end

-- ===========================================================================
-- 2. Single-gain behaviour and sentence, untouched
-- ===========================================================================
do
  local bigPool = {}
  for k, val in pairs(JPOOL) do bigPool[k] = val end
  bigPool.Intellect = 900
  local v, r, d = V.orderVerdict(JCAND, JEQ, JSPEC, nil, JPROF, nil, bigPool)
  check(v == "UPGRADE", "2: the unbound pair is an Upgrade (got "
    .. tostring(v) .. ")")
  check(type(d) == "table" and d.decidedBy == "Stamina",
    "2: the single-gain sentence names Stamina alone (got "
      .. tostring(type(d) == "table" and d.decidedBy or nil) .. ")")
  check(type(d) == "table" and d.reverseTierLifted == nil,
    "2: no lift mark when the single gain already carried the pair")
end

-- ===========================================================================
-- 3. Mud's Crushers: a plain mixed trade, no tier involvement
-- ===========================================================================
do
  local cand = { Armor = 835, Strength = 111, Agility = 40, Intellect = 44 }
  local eq = { Armor = 800, Strength = 100, Agility = 45, Intellect = 50 }
  local v, _, d = V.orderVerdict(cand, eq, JSPEC, nil, JPROF, nil, JPOOL)
  check(v == "TRADE_OFF", "3: Mud's Crushers stays a Trade-off (got "
    .. tostring(v) .. ")")
  check(type(d) == "table" and d.reverseTiered == nil,
    "3: no reverse-tier mark on Mud's Crushers")
  check(type(d) == "table" and d.reverseTierLifted == nil,
    "3: no lift mark on Mud's Crushers")
end

-- ===========================================================================
-- 4. The adversarial set: doctrine A's reads, unchanged
-- ===========================================================================
-- The sweep's pools and construction: base 50 on every involved stat,
-- the loss at its share of pool, each gain at its share of its own pool.
local SPOOL = { Strength = 150, Agility = 120, Stamina = 130,
  Intellect = 114, Spirit = 105, Armor = 2000,
  Healing = 100, SpellDamage = 30, Defense = 350,
  Crit = 140, MP5 = 40, Hit = 100, Haste = 100, ExpertiseRating = 100,
  AttackPower = 400, Block = 100, Dodge = 100, Parry = 100,
  SpellPower = 100, HolyPower = 30, FirePower = 30, FrostPower = 30,
  ShadowPower = 30, NaturePower = 30, ArcanePower = 30,
  BlockChance = 100, Expertise = 100, WeaponSkill = 100,
  SpellPenetration = 100, RangedAttackPower = 400,
  FeralAttackPower = 400, HP5 = 20, WeaponDps = 25 }

local CONTEXTS = { { "leveling", 39 }, { "dungeon", 60 } }
local GAIN_SHARES = { 0.03, 0.05, 0.08 }

-- expected: function(context, lossShare, gainShare) -> verdict
local function adversarial(label, class, key, orderWord, clientRole,
    lossWord, lossShares, gainWords, expected)
  for _, cx in ipairs(CONTEXTS) do
    local spec = { class = class, weightsKey = key, role = orderWord,
      clientRole = clientRole, level = cx[2], context = cx[1] }
    local prof = V.profileFor(spec)
    check(type(prof) == "table", label .. ": profile resolves (" .. cx[1] .. ")")
    for _, ls in ipairs(lossShares) do
      for _, gs in ipairs(GAIN_SHARES) do
        local cand, eq = {}, {}
        cand[lossWord] = 50
        eq[lossWord] = 50 + ls * SPOOL[lossWord]
        for _, g in ipairs(gainWords) do
          cand[g] = 50 + gs * SPOOL[g]
          eq[g] = 50
        end
        local v = V.orderVerdict(cand, eq, spec, nil, prof, nil, SPOOL)
        local want = expected(cx[1], ls, gs)
        check(v == want, ("%s [%s loss %.0f%% gains @%.0f%%]: %s (got %s)")
          :format(label, cx[1], ls * 100, gs * 100, want, tostring(v)))
      end
    end
  end
end

local function always(want)
  return function() return want end
end

adversarial("4a Mage fire -Intellect", "MAGE", "fire", "spell", "DAMAGER",
  "Intellect", { 0.15, 0.20 }, { "Stamina", "Armor", "Spirit" },
  always("NOT_UPGRADE"))
adversarial("4b Priest holy -Intellect", "PRIEST", "holy", "spell", "HEALER",
  "Intellect", { 0.15, 0.20 }, { "Stamina", "Armor", "Spirit" },
  function(cx, ls, gs)
    if cx == "leveling" and ls == 0.15 and gs == 0.08 then
      return "TRADE_OFF" -- the sweep's one plain mixed trade in this set
    end
    return "NOT_UPGRADE"
  end)
adversarial("4c Paladin holy -Intellect", "PALADIN", "holy", "spell", "HEALER",
  "Intellect", { 0.15, 0.20 }, { "Stamina", "Armor", "Spirit" },
  always("NOT_UPGRADE"))
adversarial("4d Druid resto -Intellect", "DRUID", "resto", "spell", "HEALER",
  "Intellect", { 0.15, 0.20 }, { "Stamina", "Armor", "Spirit" },
  function(cx, ls, gs)
    if cx == "dungeon" and ls == 0.15 and gs == 0.08 then
      return "TRADE_OFF" -- the sweep's one plain mixed trade in this set
    end
    return "NOT_UPGRADE"
  end)
adversarial("4e Arms -Strength", "WARRIOR", "arms", "melee", "DAMAGER",
  "Strength", { 0.15 }, { "Stamina", "Armor", "Agility" },
  always("NOT_UPGRADE"))
adversarial("4f Hunter marksmanship -Agility", "HUNTER", "marksmanship",
  "melee", "DAMAGER",
  "Agility", { 0.15 }, { "Stamina", "Intellect", "Armor" },
  always("NOT_UPGRADE"))
adversarial("4g Prot -SpellPower", "PALADIN", "prot", "spell", "TANK",
  "SpellPower", { 0.15 }, { "Stamina", "Armor", "BlockChance" },
  always("TRADE_OFF"))

-- ===========================================================================
-- 5. The zero-gain proof (one of the sweep's 202 B-only cases)
-- ===========================================================================
do
  local spec = { class = "WARRIOR", weightsKey = "prot_offensive",
    role = "melee", clientRole = "TANK", level = 60, context = "dungeon" }
  local prof = V.profileFor(spec)
  check(type(prof) == "table", "5: the prot_offensive profile resolves")
  -- Attack Power −8% of its pool; Expertise and Crit +5% of theirs.
  -- WARRIOR.tank prices AttackPower 0.2 and Crit 0; Expertise has no
  -- key in the schema at all. The floor is min(0.2, 0.5) = 0.2 and
  -- neither gain is priced, so the sum stays 0 and the tier's demotion
  -- stands — with its mark, proving the tier armed and was refused.
  local cand = { AttackPower = 50, Expertise = 55, Crit = 57 }
  local eq = { AttackPower = 82, Expertise = 50, Crit = 50 }
  local v, _, d = V.orderVerdict(cand, eq, spec, nil, prof, nil, SPOOL)
  check(v == "TRADE_OFF", "5: the zero-gain pair stays a Trade-off (got "
    .. tostring(v) .. ")")
  check(type(d) == "table" and type(d.reverseTiered) == "table",
    "5: the reverse tier armed and demoted (its mark is on the detail)")
  check(type(d) == "table" and d.reverseTierLifted == nil,
    "5: no lift — zero-weight gains never enter the sum")
end

if failed > 0 then
  io.stderr:write(("touchstone_reverse_tier_bfloor_spec: %d failure(s)\n"):format(failed))
  os.exit(1)
end
print("touchstone_reverse_tier_bfloor_spec: all checks passed")
