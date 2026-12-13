-- touchstone_mirror_yield_spec.lua — THE MIRROR YIELD AND THE TIER'S
-- OWN NAME (Jeremy, Dec 7-8, 2026 — Options 1 + 3, ruled on the
-- both-directions-Upgrade bug found live on v0.3.86-beta).
--
-- THE BUG. On the owner's Protection Paladin, with Jailer's Discarded
-- Chain equipped, the Lilac Sash in bags read "Upgrade, decided by
-- Stamina" — while the Chain, against the Sash, read "Upgrade,
-- decided by Stamina & Armor". Two of his own rulings were colliding:
-- the mirror fence's upgrade tier (Dec 3-4) promoted the Sash on its
-- +9 Intellect (a big share of his small tank-gear Intellect pool),
-- and B-floor's reverse-tier lift (Dec 7) promoted the Chain the
-- other way. Each direction had its own "second chance" exit, and
-- where both fired on one pair, both items read Upgrade — and the
-- mirror side's headline named Stamina, the stat the Sash LOSES,
-- because the conversion kept the walk's deciding word.
--
-- THE RULING. (Option 1) Where the pair's negated direction is
-- demoted by the reverse tier and lifted by the B-floor sum, the
-- mirror conversion yields: the pair stays the fence's plain
-- Trade-off. The yield test is BOUNDED — the negated pair's
-- reverse-tier test alone, run at the negated direction's OWN totals
-- (the pool shifted by the swap: judge the swap as the wearer of the
-- other item would see it). The shared-pool variant was measured and
-- rejected: at one shared pool the negated pair does not lift in the
-- live case (13.9% against a 15.8% loss at the Chain-equipped
-- totals), so the Sash still read Upgrade there. A full evaluation
-- of the negated pair stays parked until it gets its own analysis
-- run. Mirror side only: the lifted direction is never re-examined.
-- (Option 3) A mirror-tier Upgrade that fires is decided by the gain
-- that qualified it, never by the loss it overruled.
--
-- WHAT THIS PINS
--   1. ANTISYMMETRY AT SHARED TOTALS (the corpus convention: both
--      directions judged against one totals table — the evaluation
--      the diagnosis and the doctrine analyses were measured on).
--      Before this commit the corpora held 261 both-Upgrade pairs,
--      every one mirror x lift. The bounded yield demotes 232 of
--      them; the remaining 29 are pairs whose mirror side the yield
--      cannot reach at a shared pool, because the yield's own probe
--      is run at the shifted (per-direction) totals. Those 29 are
--      pinned below as an explicit fixture: the both-Upgrade set at
--      shared totals must equal the fixture exactly — a 30th pair,
--      or one of the 29 disappearing, fails this spec. (The set
--      grew to 782 under the pool fence's floor, and to 830 on
--      the stacked tree — see THE FLOOR'S AMENDMENT and THE
--      STACKED CENSUS below; all 29 of these pairs still stand.)
--   2. ANTISYMMETRY AT PER-DIRECTION TOTALS (each direction judged
--      at its own totals — the totals the live client judges at).
--      The collision shape is DEAD there: no pair may stand with one
--      direction an Upgrade through the reverse-tier lift and the
--      other an Upgrade through the mirror tier. What remains is a
--      pre-existing population (90 pairs across the corpora, a strict
--      subset of the 466 the B-floor-only build showed): one
--      direction a plain walk Upgrade, the other a mirror-tier
--      Upgrade — the Dec 3-4 mirror tier working as ruled, at totals
--      that genuinely differ between the two hovers. That class
--      predates B-floor, is untouched by this commit, and is pinned
--      by shape and count so it cannot quietly grow. (The floor
--      grew it to 917 — 138 grid + 779 sweep (971 on the stacked
--      tree: 138 + 833); see THE FLOOR'S AMENDMENT and THE STACKED
--      CENSUS. Its shape pin and the collision ban are unmoved.)
--   2b. THE FLOOR'S AMENDMENT (Dec 13, 2026 — the pool fence's
--      floor, Jeremy's tiny-loss ruling, built the same day). A
--      loss at or below its word's minimum loss is unmeasured at
--      the pool fence AND for the two mechanisms that re-weigh a
--      forgiven loss by its pool share (the gain fence's sum, the
--      reverse tier). Measured against this spec: with the floor
--      disabled the corpora read exactly as they did before it
--      (29 / 36 / 54, all checks green), and with the floor at the
--      fence compare alone they still do — every new pair below
--      arrives through the re-weighing half. At shared totals the
--      both-Upgrade set grows 29 -> 782 (98 grid + 655 sweep new);
--      every new sweep pair's loss was checked against its word's
--      floor and sits at or below it (the corpora's spell pools
--      are 30, MP5's 40 — synthetic losses of 3.6-9 and 4.8-6.4
--      points against floors of 11 and 7 at 60), and every new
--      grid pair's loss is 1, 2, 5 or 10 points at dungeon 60.
--      At per-direction totals the walk x mirror population grows
--      90 -> 917 (grid 36 -> 138, sweep 54 -> 779), same cause:
--      a mirror promotion whose only opposition was a floored
--      loss's outsized share now stands. The properties this spec
--      exists for did not move: the mirror x lift collision class
--      is still dead (0), every both-Upgrade pair is still one
--      mirror side against a plain side (0 off-shape), and no
--      Upgrade anywhere names a stat the candidate loses (0).
--   2c. THE STACKED CENSUS (Dec 13, 2026 — PR #310 rebased onto
--      PR #311, Ara's review fix). The counts in 2b were measured
--      on #310's own tree, over PR #309's profiles. On the stacked
--      tree the corpus is built from #311's profiles, and the two
--      changes interact in exactly one place: the Protection
--      offensive pack's new Dungeon list prices the spell words in
--      dungeon context, where #310's tree read the endgame list —
--      so 48 further sweep pairs (PALADIN prot_offensive, dungeon,
--      HolyPower / SpellDamage losses of 3.6-9 points on the 30
--      pool, all under the spell family's floor of 11) gain a
--      mirror promotion whose only opposition was the floored
--      loss. The shared-totals fixture grows 782 -> 830; the
--      per-direction sweep population grows 779 -> 833 (grid
--      unmoved at 138; the population total is 971). Attribution
--      re-measured on this tree: with the floor disabled the
--      corpora read exactly #311's census (29 / 36 / 54, zero
--      pairs outside the original fixture) — every pair beyond
--      that arrives through the floor. Read the growth honestly:
--      the corpora are small-pool synthetic pairs, the population
--      a floor that ignores pool size legitimately promotes; the
--      numbers did not move because real pairs were mis-scored
--      before. The safety properties are unmoved (0 / 0 / 0).
--   3. THE DECIDED-BY PROPERTY. On any Upgrade, in every evaluation,
--      the named deciding stat is never a stat the candidate LOSES.
--      Before this commit the corpora held 17,823 such rows (every
--      one a mirror-tier Upgrade wearing its overruled loss); the
--      count is now 0. (A softer class — a decider naming only
--      zero-delta stats, mostly "Weapon DPS" tier names on pairs
--      carrying no weapon delta — is a harness shape the diagnosis
--      noted separately; it is not this property and not this bug.)
--   4. THE NAMED PAIR, BOTH POOL SHAPES. At the L41 snapshot pools:
--      the Chain is an Upgrade decided by "Stamina & Armor" and the
--      Sash a Trade-off (no mirror promotion exists at that pool, so
--      nothing yields). At the owner's live-shaped totals
--      (Chain-equipped Intellect 57, Sash-equipped 66): the Chain is
--      the same Upgrade, and the Sash is a Trade-off WITH the yield
--      mark — the live bug, closed.
--   5. MUD'S CRUSHERS is a Trade-off decided by Armor, unchanged.
--   6. THE WINDCHASER RENAME (Option 3 on the owner's own Dec 3
--      pair): Windchaser Cuffs against Elder's Bracers of the
--      Channeler read "Upgrade, decided by Healing Power" — the
--      loss — before this commit; they now read "Upgrade, decided
--      by Intellect", the gain that qualified, in both contexts.
--
-- RE-PINNED, THEN RESTORED (Prot priorities Part 1, Dec 13, 2026).
-- The Dec 13 package's first cut flipped what the named pair reads,
-- without touching the yield machinery this spec exists to pin:
--   * The three Protection packs resolve a DUNGEON list now (pin 4's
--     context), and on the first cut Intellect stood eighth there,
--     not last — the Chain's −9 Intellect was no minor loss, the
--     walk refused it ("more than a tenth"), and the Chain read a
--     plain Trade-off, while the Sash read the mirror tier's own
--     Upgrade by Intellect.
--   * PALADIN.tank's Armor price fell 0.35 -> 0.08 in the same
--     package, under the B-floor the Intellect loss sets (0.2): even
--     on the unchanged Raid list the Chain's lift no longer fired
--     (pinned in touchstone_reverse_tier_bfloor_spec §1c).
-- The owner ruled the same day to KEEP his Dec 8, 2026 ruling on
-- this pair: the Armor price reverted to 0.35 (the cut was premised
-- on the price being inert; this tier spends it), and Intellect on
-- the Dungeon list moved down — first to just above Strength, which
-- still failed, because minor-loss relief forgives only a profile's
-- LAST tier (Verdict.MINOR_LOSS_BOTTOM_TIERS = 1); the owner's
-- Option A ruling then stood it dead last, below Strength, the
-- exact tail the Raid list ships. Pin 4 below therefore carries
-- the pair's ORIGINAL reads, restored: the Chain an Upgrade decided
-- by "Stamina & Armor" and the Sash a Trade-off (with the yield
-- mark at the live-shaped totals), in both pool shapes. Pins 1–3,
-- 5 and 6 are unchanged — the antisymmetry populations, the 29-pair
-- fixture and the zero decided-by violations all hold over the
-- rebuilt corpora. The corpus census moved with the profiles the
-- corpora are constructed from (a dungeon list where the endgame
-- list stood; two fewer priced words on PALADIN.tank): the grid is
-- 107,136 pairs and the sweep 57,322.
--
-- The corpora are the doctrine grid (107,136 pairs) and the off-grid
-- sweep (57,322 pairs, adversarial families and the Jailer control
-- included), constructed exactly as the analysis harnesses construct
-- them. Measured on the built code: 1,837 verdicts change against
-- the B-floor-only build (59 grid + 1,778 sweep), every one a
-- mirror-side demotion to Trade-off; of the 17,823 mislabelled rows,
-- 1,250 are demoted and 16,573 survive renamed. The full breakdown
-- is in PR #225's body.
--
-- Run from the repo root:  lua5.1 tests/touchstone_mirror_yield_spec.lua

local here = (arg and arg[0] or "tests/touchstone_mirror_yield_spec.lua"):match("^(.*)[/\\][^/\\]*$") or "."
local root = here:gsub("[/\\]tests$", "")
if root == "tests" then root = "." end
local TOUCH = root .. "/MightiePack/Modules/Touchstone/"

local failed = 0
local function check(cond, msg)
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

_G.UnitLevel = function() return 60 end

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

-- ── the decided-by check (the diagnosis harness's, verbatim in ──
-- ── substance): class A = a named decider the candidate loses. ──
local REASON_INV = {
  ["Feral AP"] = "FeralAttackPower", ["Holy Power"] = "HolyPower",
  ["Fire Power"] = "FirePower", ["Frost Power"] = "FrostPower",
  ["Shadow Power"] = "ShadowPower", ["Nature Power"] = "NaturePower",
  ["Arcane Power"] = "ArcanePower", ["Holy Resistance"] = "HolyResistance",
  ["Fire Resistance"] = "FireResistance", ["Nature Resistance"] = "NatureResistance",
  ["Frost Resistance"] = "FrostResistance", ["Shadow Resistance"] = "ShadowResistance",
  ["Arcane Resistance"] = "ArcaneResistance", ["Spell Damage"] = "SpellDamage",
}
local WKEY = { Strength = "STR", Agility = "AGI", Stamina = "STA",
  Intellect = "INT", Spirit = "SPI", Armor = "ARMOR", BlockChance = "BLOCK",
  Block = "BLOCK", Hit = "HIT", Crit = "CRIT", AttackPower = "AP",
  RangedAttackPower = "RAP", FeralAttackPower = "FAP", MP5 = "MP5",
  HP5 = "HP5", Defense = "DEF", Dodge = "DODGE", Parry = "PARRY",
  WeaponDps = "WDN", Healing = "HEAL", SpellPower = "SPOW",
  HolyPower = "SPHOLY", FirePower = "SPFIRE", FrostPower = "SPFROST",
  ShadowPower = "SPSHADOW", NaturePower = "SPNATURE",
  ArcanePower = "SPARCANE", SpellDamage = "SPOW" }
local KNOWN_WORD = {}
for w in pairs(WKEY) do KNOWN_WORD[w] = true end
for _, w in ipairs({ "SpellPower", "BlockValue", "WeaponSkill", "Expertise",
  "ExpertiseRating", "Haste", "SpellPenetration", "Resilience" }) do
  KNOWN_WORD[w] = true
end
local function splitWords(s)
  local out = {}
  for w in tostring(s):gmatch("[^&]+") do
    w = w:gsub("^%s+", ""):gsub("%s+$", "")
    if w ~= "" then out[#out + 1] = w end
  end
  return out
end
local function resolveWords(component, prof)
  if KNOWN_WORD[component] then return { component } end
  if REASON_INV[component] then return { REASON_INV[component] } end
  if type(prof) == "table" and type(prof.tiers) == "table" then
    for _, tier in ipairs(prof.tiers) do
      if type(tier) == "table" and tier.name == component
        and type(tier.stats) == "table" then
        return tier.stats
      end
    end
  end
  return nil
end
local function deciderNamesLoss(detail, cand, eq, prof)
  if type(detail) ~= "table" or type(detail.decidedBy) ~= "string" then
    return false
  end
  for _, comp in ipairs(splitWords(detail.decidedBy)) do
    local words = resolveWords(comp, prof)
    if words ~= nil then
      for _, w in ipairs(words) do
        local delta = (tonumber(cand[w]) or 0) - (tonumber(eq[w]) or 0)
        if delta < 0 then return true end
      end
    end
  end
  return false
end

-- ── the shared-totals fixture (see WHAT THIS PINS, item 1) ──
-- 1007 pairs as of the PR 2 physical family (Dec 13, 2026): the twelve physical
-- specs gained Dungeon blocks and the owner order reshaped their lists, which
-- added 48 pairs. Every id below was written from a measured dump of the
-- corpora, never predicted — 1007 is what the shipped board produces.
-- The healer LEVELING family (also Dec 13) moved only the corpora, no pairs:
-- sweep corpus 60,742 -> 61,012 and the grid walk x mirror population 261 -> 255.
-- 959 before that (the healer family: five healer Dungeon lists, 157 added and
-- 30 retired, three of them Disc sweeps whose SpellDamage loss stopped being a
-- ranked word). 909 before that, since the fence floor was tested ABOVE the
-- proportional test
-- (Dec 13, 2026; this block's own tail records the 79 it moved; the block below
-- held 830 while the floor sat nested inside that test)
-- held 29 before it, as FIXTURE29, and 782 on PR #310's own tree —
-- the last 48 arrived only on the stacked tree, where PR #311's
-- Dungeon list prices the spell words the floor un-measures; see
-- THE STACKED CENSUS in the header). Every pair the floor added
-- carries a loss at or below its word's ruled minimum loss — the
-- corpora's spell-family pools are 30 and MP5's is 40, so their
-- synthetic losses (3.6-9 spell points, 4.8-6.4 MP5) sit under the
-- floors the ruling set (11 at 60 for the spell family, 7 for the
-- default MP5 takes) — and the safety properties did not move: no
-- collisions, no off-shape pairs, no Upgrade naming a loss. The
-- full reasoning is in WHAT THIS PINS, items 1-2, as amended.
local FIXTURE = {}
for _, id in ipairs({
  "grid|without|DRUID|resto|dungeon|G|full|l10|g10|sd0|o6",
  "grid|without|DRUID|resto|dungeon|G|full|l10|g10|sd1|o6",
  "grid|without|DRUID|resto|dungeon|G|full|l1|g10|sd0|o6",
  "grid|without|DRUID|resto|dungeon|G|full|l1|g10|sd1|o6",
  "grid|without|DRUID|resto|dungeon|G|full|l1|g1|sd0|o6",
  "grid|without|DRUID|resto|dungeon|G|full|l1|g1|sd1|o6",
  "grid|without|DRUID|resto|dungeon|G|full|l1|g4|sd0|o6",
  "grid|without|DRUID|resto|dungeon|G|full|l1|g4|sd1|o6",
  "grid|without|DRUID|resto|dungeon|G|full|l2|g10|sd0|o6",
  "grid|without|DRUID|resto|dungeon|G|full|l2|g10|sd1|o6",
  "grid|without|DRUID|resto|dungeon|G|full|l2|g4|sd0|o6",
  "grid|without|DRUID|resto|dungeon|G|full|l2|g4|sd1|o6",
  "grid|without|DRUID|resto|dungeon|G|full|l5|g10|sd0|o6",
  "grid|without|DRUID|resto|dungeon|G|full|l5|g10|sd1|o6",
  "grid|without|PRIEST|disc|dungeon|G|full|l10|g10|sd0|o6",
  "grid|without|PRIEST|disc|dungeon|G|full|l10|g10|sd1|o6",
  "grid|without|PRIEST|disc|dungeon|G|full|l1|g10|sd0|o6",
  "grid|without|PRIEST|disc|dungeon|G|full|l1|g10|sd1|o6",
  "grid|without|PRIEST|disc|dungeon|G|full|l1|g1|sd0|o6",
  "grid|without|PRIEST|disc|dungeon|G|full|l1|g1|sd1|o6",
  "grid|without|PRIEST|disc|dungeon|G|full|l1|g4|sd0|o6",
  "grid|without|PRIEST|disc|dungeon|G|full|l1|g4|sd1|o6",
  "grid|without|PRIEST|disc|dungeon|G|full|l2|g10|sd0|o6",
  "grid|without|PRIEST|disc|dungeon|G|full|l2|g10|sd1|o6",
  "grid|without|PRIEST|disc|dungeon|G|full|l2|g4|sd0|o6",
  "grid|without|PRIEST|disc|dungeon|G|full|l2|g4|sd1|o6",
  "grid|without|PRIEST|disc|dungeon|G|full|l5|g10|sd0|o6",
  "grid|without|PRIEST|disc|dungeon|G|full|l5|g10|sd1|o6",
  "grid|without|PRIEST|disc|dungeon|G|full|l5|g4|sd0|o6",
  "grid|without|PRIEST|disc|dungeon|G|full|l5|g4|sd1|o6",
  "grid|without|PRIEST|holy|dungeon|G|full|l10|g10|sd0|o6",
  "grid|without|PRIEST|holy|dungeon|G|full|l10|g10|sd1|o6",
  "grid|without|PRIEST|holy|dungeon|G|full|l1|g10|sd0|o6",
  "grid|without|PRIEST|holy|dungeon|G|full|l1|g10|sd1|o6",
  "grid|without|PRIEST|holy|dungeon|G|full|l1|g1|sd0|o6",
  "grid|without|PRIEST|holy|dungeon|G|full|l1|g1|sd1|o6",
  "grid|without|PRIEST|holy|dungeon|G|full|l1|g4|sd0|o6",
  "grid|without|PRIEST|holy|dungeon|G|full|l1|g4|sd1|o6",
  "grid|without|PRIEST|holy|dungeon|G|full|l2|g10|sd0|o6",
  "grid|without|PRIEST|holy|dungeon|G|full|l2|g10|sd1|o6",
  "grid|without|PRIEST|holy|dungeon|G|full|l2|g4|sd0|o6",
  "grid|without|PRIEST|holy|dungeon|G|full|l2|g4|sd1|o6",
  "grid|without|PRIEST|holy|dungeon|G|full|l5|g10|sd0|o6",
  "grid|without|PRIEST|holy|dungeon|G|full|l5|g10|sd1|o6",
  "grid|without|PRIEST|holy|dungeon|G|full|l5|g4|sd0|o6",
  "grid|without|PRIEST|holy|dungeon|G|full|l5|g4|sd1|o6",
  "grid|without|SHAMAN|resto|dungeon|G|full|l1|g1|sd0|o0",
  "grid|without|SHAMAN|resto|dungeon|G|full|l1|g1|sd1|o0",
  "grid|without|SHAMAN|resto|dungeon|G|full|l2|g1|sd0|o0",
  "grid|without|SHAMAN|resto|dungeon|G|full|l2|g1|sd1|o0",
  "grid|without|SHAMAN|resto|dungeon|G|full|l2|g4|sd0|o0",
  "grid|without|SHAMAN|resto|dungeon|G|full|l2|g4|sd1|o0",
  "grid|without|SHAMAN|resto|dungeon|G|full|l5|g10|sd0|o0",
  "grid|without|SHAMAN|resto|dungeon|G|full|l5|g10|sd0|o6",
  "grid|without|SHAMAN|resto|dungeon|G|full|l5|g10|sd1|o0",
  "grid|without|SHAMAN|resto|dungeon|G|full|l5|g10|sd1|o6",
  "grid|without|SHAMAN|resto|dungeon|G|full|l5|g1|sd0|o0",
  "grid|without|SHAMAN|resto|dungeon|G|full|l5|g1|sd1|o0",
  "grid|without|SHAMAN|resto|dungeon|G|full|l5|g4|sd0|o0",
  "grid|without|SHAMAN|resto|dungeon|G|full|l5|g4|sd1|o0",
  "grid|without|SHAMAN|resto|dungeon|M|full|l1|g1|sd0|o0",
  "grid|without|SHAMAN|resto|dungeon|M|full|l1|g1|sd1|o0",
  "grid|without|SHAMAN|resto|dungeon|M|full|l1|g4|sd0|o0",
  "grid|without|SHAMAN|resto|dungeon|M|full|l1|g4|sd0|o6",
  "grid|without|SHAMAN|resto|dungeon|M|full|l1|g4|sd1|o0",
  "grid|without|SHAMAN|resto|dungeon|M|full|l1|g4|sd1|o6",
  "grid|without|SHAMAN|resto|dungeon|M|full|l2|g1|sd0|o0",
  "grid|without|SHAMAN|resto|dungeon|M|full|l2|g1|sd1|o0",
  "grid|without|SHAMAN|resto|dungeon|M|full|l2|g4|sd0|o0",
  "grid|without|SHAMAN|resto|dungeon|M|full|l2|g4|sd0|o6",
  "grid|without|SHAMAN|resto|dungeon|M|full|l2|g4|sd1|o0",
  "grid|without|SHAMAN|resto|dungeon|M|full|l2|g4|sd1|o6",
  "grid|without|SHAMAN|resto|dungeon|M|full|l5|g4|sd0|o0",
  "grid|without|SHAMAN|resto|dungeon|M|full|l5|g4|sd0|o6",
  "grid|without|SHAMAN|resto|dungeon|M|full|l5|g4|sd1|o0",
  "grid|without|SHAMAN|resto|dungeon|M|full|l5|g4|sd1|o6",
  "grid|without|WARRIOR|prot_defensive|leveling|M|full|l10|g30|sd0|o6",
  "grid|without|WARRIOR|prot_offensive|leveling|M|full|l10|g30|sd0|o6",
  "grid|without|WARRIOR|prot|leveling|M|full|l10|g30|sd0|o6",
  "grid|with|DRUID|resto|dungeon|G|full|l10|g10|sd0|o6",
  "grid|with|DRUID|resto|dungeon|G|full|l10|g10|sd1|o6",
  "grid|with|DRUID|resto|dungeon|G|full|l1|g10|sd0|o6",
  "grid|with|DRUID|resto|dungeon|G|full|l1|g10|sd1|o6",
  "grid|with|DRUID|resto|dungeon|G|full|l1|g1|sd0|o6",
  "grid|with|DRUID|resto|dungeon|G|full|l1|g1|sd1|o6",
  "grid|with|DRUID|resto|dungeon|G|full|l1|g4|sd0|o6",
  "grid|with|DRUID|resto|dungeon|G|full|l1|g4|sd1|o6",
  "grid|with|DRUID|resto|dungeon|G|full|l2|g10|sd0|o6",
  "grid|with|DRUID|resto|dungeon|G|full|l2|g10|sd1|o6",
  "grid|with|DRUID|resto|dungeon|G|full|l2|g4|sd0|o6",
  "grid|with|DRUID|resto|dungeon|G|full|l2|g4|sd1|o6",
  "grid|with|DRUID|resto|dungeon|G|full|l5|g10|sd0|o6",
  "grid|with|DRUID|resto|dungeon|G|full|l5|g10|sd1|o6",
  "grid|with|MAGE|arcane|leveling|M|full|l2|g10|sd0|o6",
  "grid|with|MAGE|frost|dungeon|G|full|l10|g10|sd0|o0",
  "grid|with|MAGE|frost|dungeon|G|full|l10|g10|sd0|o6",
  "grid|with|MAGE|frost|dungeon|G|full|l10|g1|sd0|o0",
  "grid|with|MAGE|frost|dungeon|G|full|l10|g1|sd0|o6",
  "grid|with|MAGE|frost|dungeon|G|full|l10|g4|sd0|o0",
  "grid|with|MAGE|frost|dungeon|G|full|l10|g4|sd0|o6",
  "grid|with|MAGE|frost|dungeon|G|full|l5|g1|sd0|o0",
  "grid|with|MAGE|frost|dungeon|G|full|l5|g1|sd0|o6",
  "grid|with|MAGE|frost|dungeon|G|full|l5|g4|sd0|o0",
  "grid|with|MAGE|frost|dungeon|G|full|l5|g4|sd0|o6",
  "grid|with|MAGE|frost|dungeon|M|full|l10|g10|sd0|o0",
  "grid|with|MAGE|frost|dungeon|M|full|l10|g10|sd0|o6",
  "grid|with|MAGE|frost|dungeon|M|full|l10|g30|sd1|o0",
  "grid|with|MAGE|frost|dungeon|M|full|l10|g30|sd1|o6",
  "grid|with|MAGE|frost|dungeon|M|full|l1|g10|sd0|o0",
  "grid|with|MAGE|frost|dungeon|M|full|l1|g10|sd0|o6",
  "grid|with|MAGE|frost|dungeon|M|full|l1|g30|sd1|o0",
  "grid|with|MAGE|frost|dungeon|M|full|l1|g30|sd1|o6",
  "grid|with|MAGE|frost|dungeon|M|full|l1|g4|sd0|o0",
  "grid|with|MAGE|frost|dungeon|M|full|l2|g10|sd0|o0",
  "grid|with|MAGE|frost|dungeon|M|full|l2|g10|sd0|o6",
  "grid|with|MAGE|frost|dungeon|M|full|l2|g30|sd1|o0",
  "grid|with|MAGE|frost|dungeon|M|full|l2|g30|sd1|o6",
  "grid|with|MAGE|frost|dungeon|M|full|l2|g4|sd0|o0",
  "grid|with|MAGE|frost|dungeon|M|full|l5|g10|sd0|o0",
  "grid|with|MAGE|frost|dungeon|M|full|l5|g10|sd0|o6",
  "grid|with|MAGE|frost|dungeon|M|full|l5|g30|sd1|o0",
  "grid|with|MAGE|frost|dungeon|M|full|l5|g30|sd1|o6",
  "grid|with|MAGE|frost|dungeon|M|full|l5|g4|sd0|o0",
  "grid|with|PRIEST|disc|dungeon|G|full|l10|g10|sd0|o6",
  "grid|with|PRIEST|disc|dungeon|G|full|l10|g10|sd1|o6",
  "grid|with|PRIEST|disc|dungeon|G|full|l1|g10|sd0|o6",
  "grid|with|PRIEST|disc|dungeon|G|full|l1|g10|sd1|o6",
  "grid|with|PRIEST|disc|dungeon|G|full|l1|g1|sd0|o6",
  "grid|with|PRIEST|disc|dungeon|G|full|l1|g1|sd1|o6",
  "grid|with|PRIEST|disc|dungeon|G|full|l1|g4|sd0|o6",
  "grid|with|PRIEST|disc|dungeon|G|full|l1|g4|sd1|o6",
  "grid|with|PRIEST|disc|dungeon|G|full|l2|g10|sd0|o6",
  "grid|with|PRIEST|disc|dungeon|G|full|l2|g10|sd1|o6",
  "grid|with|PRIEST|disc|dungeon|G|full|l2|g4|sd0|o6",
  "grid|with|PRIEST|disc|dungeon|G|full|l2|g4|sd1|o6",
  "grid|with|PRIEST|disc|dungeon|G|full|l5|g10|sd0|o6",
  "grid|with|PRIEST|disc|dungeon|G|full|l5|g10|sd1|o6",
  "grid|with|PRIEST|disc|dungeon|G|full|l5|g4|sd0|o6",
  "grid|with|PRIEST|disc|dungeon|G|full|l5|g4|sd1|o6",
  "grid|with|PRIEST|holy|dungeon|G|full|l10|g10|sd0|o6",
  "grid|with|PRIEST|holy|dungeon|G|full|l10|g10|sd1|o6",
  "grid|with|PRIEST|holy|dungeon|G|full|l1|g10|sd0|o6",
  "grid|with|PRIEST|holy|dungeon|G|full|l1|g10|sd1|o6",
  "grid|with|PRIEST|holy|dungeon|G|full|l1|g1|sd0|o6",
  "grid|with|PRIEST|holy|dungeon|G|full|l1|g1|sd1|o6",
  "grid|with|PRIEST|holy|dungeon|G|full|l1|g4|sd0|o6",
  "grid|with|PRIEST|holy|dungeon|G|full|l1|g4|sd1|o6",
  "grid|with|PRIEST|holy|dungeon|G|full|l2|g10|sd0|o6",
  "grid|with|PRIEST|holy|dungeon|G|full|l2|g10|sd1|o6",
  "grid|with|PRIEST|holy|dungeon|G|full|l2|g4|sd0|o6",
  "grid|with|PRIEST|holy|dungeon|G|full|l2|g4|sd1|o6",
  "grid|with|PRIEST|holy|dungeon|G|full|l5|g10|sd0|o6",
  "grid|with|PRIEST|holy|dungeon|G|full|l5|g10|sd1|o6",
  "grid|with|PRIEST|holy|dungeon|G|full|l5|g4|sd0|o6",
  "grid|with|PRIEST|holy|dungeon|G|full|l5|g4|sd1|o6",
  "grid|with|PRIEST|shadow|dungeon|G|full|l10|g10|sd0|o0",
  "grid|with|PRIEST|shadow|dungeon|G|full|l10|g10|sd0|o6",
  "grid|with|PRIEST|shadow|dungeon|G|full|l10|g1|sd0|o0",
  "grid|with|PRIEST|shadow|dungeon|G|full|l10|g1|sd0|o6",
  "grid|with|PRIEST|shadow|dungeon|G|full|l10|g4|sd0|o0",
  "grid|with|PRIEST|shadow|dungeon|G|full|l10|g4|sd0|o6",
  "grid|with|PRIEST|shadow|dungeon|G|full|l5|g1|sd0|o0",
  "grid|with|PRIEST|shadow|dungeon|G|full|l5|g1|sd0|o6",
  "grid|with|PRIEST|shadow|dungeon|G|full|l5|g4|sd0|o0",
  "grid|with|PRIEST|shadow|dungeon|G|full|l5|g4|sd0|o6",
  "grid|with|PRIEST|shadow|dungeon|M|full|l10|g10|sd0|o0",
  "grid|with|PRIEST|shadow|dungeon|M|full|l10|g10|sd0|o6",
  "grid|with|PRIEST|shadow|dungeon|M|full|l10|g30|sd1|o0",
  "grid|with|PRIEST|shadow|dungeon|M|full|l10|g30|sd1|o6",
  "grid|with|PRIEST|shadow|dungeon|M|full|l1|g10|sd0|o0",
  "grid|with|PRIEST|shadow|dungeon|M|full|l1|g10|sd0|o6",
  "grid|with|PRIEST|shadow|dungeon|M|full|l1|g30|sd1|o0",
  "grid|with|PRIEST|shadow|dungeon|M|full|l1|g30|sd1|o6",
  "grid|with|PRIEST|shadow|dungeon|M|full|l1|g4|sd0|o0",
  "grid|with|PRIEST|shadow|dungeon|M|full|l2|g10|sd0|o0",
  "grid|with|PRIEST|shadow|dungeon|M|full|l2|g10|sd0|o6",
  "grid|with|PRIEST|shadow|dungeon|M|full|l2|g30|sd1|o0",
  "grid|with|PRIEST|shadow|dungeon|M|full|l2|g30|sd1|o6",
  "grid|with|PRIEST|shadow|dungeon|M|full|l2|g4|sd0|o0",
  "grid|with|PRIEST|shadow|dungeon|M|full|l5|g10|sd0|o0",
  "grid|with|PRIEST|shadow|dungeon|M|full|l5|g10|sd0|o6",
  "grid|with|PRIEST|shadow|dungeon|M|full|l5|g30|sd1|o0",
  "grid|with|PRIEST|shadow|dungeon|M|full|l5|g30|sd1|o6",
  "grid|with|PRIEST|shadow|dungeon|M|full|l5|g4|sd0|o0",
  "grid|with|SHAMAN|resto|dungeon|G|full|l1|g1|sd0|o0",
  "grid|with|SHAMAN|resto|dungeon|G|full|l1|g1|sd1|o0",
  "grid|with|SHAMAN|resto|dungeon|G|full|l2|g1|sd0|o0",
  "grid|with|SHAMAN|resto|dungeon|G|full|l2|g1|sd1|o0",
  "grid|with|SHAMAN|resto|dungeon|G|full|l2|g4|sd0|o0",
  "grid|with|SHAMAN|resto|dungeon|G|full|l2|g4|sd1|o0",
  "grid|with|SHAMAN|resto|dungeon|G|full|l5|g10|sd0|o0",
  "grid|with|SHAMAN|resto|dungeon|G|full|l5|g10|sd0|o6",
  "grid|with|SHAMAN|resto|dungeon|G|full|l5|g10|sd1|o0",
  "grid|with|SHAMAN|resto|dungeon|G|full|l5|g10|sd1|o6",
  "grid|with|SHAMAN|resto|dungeon|G|full|l5|g1|sd0|o0",
  "grid|with|SHAMAN|resto|dungeon|G|full|l5|g1|sd1|o0",
  "grid|with|SHAMAN|resto|dungeon|G|full|l5|g4|sd0|o0",
  "grid|with|SHAMAN|resto|dungeon|G|full|l5|g4|sd1|o0",
  "grid|with|SHAMAN|resto|dungeon|M|full|l1|g1|sd0|o0",
  "grid|with|SHAMAN|resto|dungeon|M|full|l1|g1|sd1|o0",
  "grid|with|SHAMAN|resto|dungeon|M|full|l1|g4|sd0|o0",
  "grid|with|SHAMAN|resto|dungeon|M|full|l1|g4|sd0|o6",
  "grid|with|SHAMAN|resto|dungeon|M|full|l1|g4|sd1|o0",
  "grid|with|SHAMAN|resto|dungeon|M|full|l1|g4|sd1|o6",
  "grid|with|SHAMAN|resto|dungeon|M|full|l2|g1|sd0|o0",
  "grid|with|SHAMAN|resto|dungeon|M|full|l2|g1|sd1|o0",
  "grid|with|SHAMAN|resto|dungeon|M|full|l2|g4|sd0|o0",
  "grid|with|SHAMAN|resto|dungeon|M|full|l2|g4|sd0|o6",
  "grid|with|SHAMAN|resto|dungeon|M|full|l2|g4|sd1|o0",
  "grid|with|SHAMAN|resto|dungeon|M|full|l2|g4|sd1|o6",
  "grid|with|SHAMAN|resto|dungeon|M|full|l5|g4|sd0|o0",
  "grid|with|SHAMAN|resto|dungeon|M|full|l5|g4|sd0|o6",
  "grid|with|SHAMAN|resto|dungeon|M|full|l5|g4|sd1|o0",
  "grid|with|SHAMAN|resto|dungeon|M|full|l5|g4|sd1|o6",
  "grid|with|WARRIOR|prot_defensive|leveling|M|full|l10|g30|sd0|o6",
  "grid|with|WARRIOR|prot_offensive|leveling|M|full|l10|g30|sd0|o6",
  "grid|with|WARRIOR|prot|leveling|M|full|l10|g30|sd0|o6",
  "sweep|DRUID|balance|leveling|loss=ArcanePower|set=hi2|ls=0.12|gs=0.03",
  "sweep|DRUID|balance|leveling|loss=ArcanePower|set=hi2|ls=0.12|gs=0.05",
  "sweep|DRUID|balance|leveling|loss=ArcanePower|set=hi2|ls=0.12|gs=0.08",
  "sweep|DRUID|balance|leveling|loss=ArcanePower|set=hi2|ls=0.16|gs=0.03",
  "sweep|DRUID|balance|leveling|loss=ArcanePower|set=hi2|ls=0.16|gs=0.05",
  "sweep|DRUID|balance|leveling|loss=ArcanePower|set=hi2|ls=0.16|gs=0.08",
  "sweep|DRUID|balance|leveling|loss=ArcanePower|set=hi2|ls=0.2|gs=0.03",
  "sweep|DRUID|balance|leveling|loss=ArcanePower|set=hi2|ls=0.2|gs=0.05",
  "sweep|DRUID|balance|leveling|loss=ArcanePower|set=hi2|ls=0.2|gs=0.08",
  "sweep|DRUID|balance|leveling|loss=ArcanePower|set=hi3|ls=0.12|gs=0.03",
  "sweep|DRUID|balance|leveling|loss=ArcanePower|set=hi3|ls=0.12|gs=0.05",
  "sweep|DRUID|balance|leveling|loss=ArcanePower|set=hi3|ls=0.16|gs=0.03",
  "sweep|DRUID|balance|leveling|loss=ArcanePower|set=hi3|ls=0.16|gs=0.05",
  "sweep|DRUID|balance|leveling|loss=ArcanePower|set=hi3|ls=0.2|gs=0.03",
  "sweep|DRUID|balance|leveling|loss=ArcanePower|set=hi3|ls=0.2|gs=0.05",
  "sweep|DRUID|balance|leveling|loss=ArcanePower|set=hi3|ls=0.2|gs=0.08",
  "sweep|DRUID|balance|leveling|loss=ArcanePower|set=hi4|ls=0.12|gs=0.03",
  "sweep|DRUID|balance|leveling|loss=ArcanePower|set=hi4|ls=0.16|gs=0.03",
  "sweep|DRUID|balance|leveling|loss=ArcanePower|set=hi4|ls=0.16|gs=0.05",
  "sweep|DRUID|balance|leveling|loss=ArcanePower|set=hi4|ls=0.2|gs=0.03",
  "sweep|DRUID|balance|leveling|loss=ArcanePower|set=hi4|ls=0.2|gs=0.05",
  "sweep|DRUID|balance|leveling|loss=NaturePower|set=hi2|ls=0.12|gs=0.03",
  "sweep|DRUID|balance|leveling|loss=NaturePower|set=hi2|ls=0.12|gs=0.05",
  "sweep|DRUID|balance|leveling|loss=NaturePower|set=hi2|ls=0.12|gs=0.08",
  "sweep|DRUID|balance|leveling|loss=NaturePower|set=hi2|ls=0.16|gs=0.03",
  "sweep|DRUID|balance|leveling|loss=NaturePower|set=hi2|ls=0.16|gs=0.05",
  "sweep|DRUID|balance|leveling|loss=NaturePower|set=hi2|ls=0.16|gs=0.08",
  "sweep|DRUID|balance|leveling|loss=NaturePower|set=hi2|ls=0.2|gs=0.03",
  "sweep|DRUID|balance|leveling|loss=NaturePower|set=hi2|ls=0.2|gs=0.05",
  "sweep|DRUID|balance|leveling|loss=NaturePower|set=hi2|ls=0.2|gs=0.08",
  "sweep|DRUID|balance|leveling|loss=NaturePower|set=hi3|ls=0.12|gs=0.03",
  "sweep|DRUID|balance|leveling|loss=NaturePower|set=hi3|ls=0.12|gs=0.05",
  "sweep|DRUID|balance|leveling|loss=NaturePower|set=hi3|ls=0.16|gs=0.03",
  "sweep|DRUID|balance|leveling|loss=NaturePower|set=hi3|ls=0.16|gs=0.05",
  "sweep|DRUID|balance|leveling|loss=NaturePower|set=hi3|ls=0.2|gs=0.03",
  "sweep|DRUID|balance|leveling|loss=NaturePower|set=hi3|ls=0.2|gs=0.05",
  "sweep|DRUID|balance|leveling|loss=NaturePower|set=hi3|ls=0.2|gs=0.08",
  "sweep|DRUID|balance|leveling|loss=NaturePower|set=hi4|ls=0.12|gs=0.03",
  "sweep|DRUID|balance|leveling|loss=NaturePower|set=hi4|ls=0.16|gs=0.03",
  "sweep|DRUID|balance|leveling|loss=NaturePower|set=hi4|ls=0.16|gs=0.05",
  "sweep|DRUID|balance|leveling|loss=NaturePower|set=hi4|ls=0.2|gs=0.03",
  "sweep|DRUID|balance|leveling|loss=NaturePower|set=hi4|ls=0.2|gs=0.05",
  "sweep|DRUID|feral_bear|dungeon|loss=Dodge|set=hi2|ls=0.12|gs=0.03",
  "sweep|DRUID|feral_bear|dungeon|loss=Dodge|set=hi3|ls=0.12|gs=0.03",
  "sweep|DRUID|feral_bear|dungeon|loss=Dodge|set=hi4|ls=0.12|gs=0.03",
  "sweep|DRUID|resto|dungeon|loss=MP5|set=hi2|ls=0.12|gs=0.03",
  "sweep|DRUID|resto|dungeon|loss=MP5|set=hi2|ls=0.12|gs=0.05",
  "sweep|DRUID|resto|dungeon|loss=MP5|set=hi2|ls=0.12|gs=0.08",
  "sweep|DRUID|resto|dungeon|loss=MP5|set=hi2|ls=0.16|gs=0.03",
  "sweep|DRUID|resto|dungeon|loss=MP5|set=hi2|ls=0.16|gs=0.05",
  "sweep|DRUID|resto|dungeon|loss=MP5|set=hi2|ls=0.16|gs=0.08",
  "sweep|DRUID|resto|dungeon|loss=MP5|set=hi3|ls=0.12|gs=0.03",
  "sweep|DRUID|resto|dungeon|loss=MP5|set=hi3|ls=0.12|gs=0.05",
  "sweep|DRUID|resto|dungeon|loss=MP5|set=hi3|ls=0.16|gs=0.03",
  "sweep|DRUID|resto|dungeon|loss=MP5|set=hi3|ls=0.16|gs=0.05",
  "sweep|DRUID|resto|dungeon|loss=MP5|set=hi4|ls=0.12|gs=0.03",
  "sweep|DRUID|resto|dungeon|loss=MP5|set=hi4|ls=0.16|gs=0.03",
  "sweep|DRUID|resto|dungeon|loss=MP5|set=hi4|ls=0.16|gs=0.05",
  "sweep|HUNTER|beast_mastery|leveling|loss=Intellect|set=hi2|ls=0.08|gs=0.08",
  "sweep|HUNTER|marksmanship|leveling|loss=Intellect|set=hi2|ls=0.08|gs=0.08",
  "sweep|HUNTER|survival|leveling|loss=Intellect|set=hi2|ls=0.08|gs=0.08",
  "sweep|MAGE|arcane|leveling|loss=Crit|set=hi2|ls=0.08|gs=0.08",
  "sweep|MAGE|arcane|leveling|loss=Intellect|set=hi2|ls=0.08|gs=0.08",
  "sweep|MAGE|arcane|leveling|loss=MP5|set=hi2|ls=0.08|gs=0.08",
  "sweep|MAGE|fire|leveling|loss=Crit|set=hi2|ls=0.08|gs=0.08",
  "sweep|MAGE|fire|leveling|loss=Intellect|set=hi2|ls=0.08|gs=0.08",
  "sweep|MAGE|fire|leveling|loss=MP5|set=hi2|ls=0.08|gs=0.08",
  "sweep|MAGE|frost|dungeon|loss=ArcanePower|set=lo3|ls=0.12|gs=0.03",
  "sweep|MAGE|frost|dungeon|loss=ArcanePower|set=lo3|ls=0.16|gs=0.03",
  "sweep|MAGE|frost|dungeon|loss=ArcanePower|set=lo3|ls=0.2|gs=0.03",
  "sweep|MAGE|frost|dungeon|loss=ArcanePower|set=lo3|ls=0.2|gs=0.05",
  "sweep|MAGE|frost|dungeon|loss=ArcanePower|set=lo3|ls=0.3|gs=0.03",
  "sweep|MAGE|frost|dungeon|loss=ArcanePower|set=lo3|ls=0.3|gs=0.05",
  "sweep|MAGE|frost|dungeon|loss=ArcanePower|set=lo4|ls=0.16|gs=0.03",
  "sweep|MAGE|frost|dungeon|loss=ArcanePower|set=lo4|ls=0.2|gs=0.03",
  "sweep|MAGE|frost|dungeon|loss=ArcanePower|set=lo4|ls=0.3|gs=0.03",
  "sweep|MAGE|frost|dungeon|loss=ArcanePower|set=lo4|ls=0.3|gs=0.05",
  "sweep|MAGE|frost|dungeon|loss=FrostPower|set=lo4|ls=0.12|gs=0.03",
  "sweep|MAGE|frost|dungeon|loss=FrostPower|set=lo4|ls=0.16|gs=0.03",
  "sweep|MAGE|frost|dungeon|loss=FrostPower|set=lo4|ls=0.16|gs=0.05",
  "sweep|MAGE|frost|dungeon|loss=FrostPower|set=lo4|ls=0.2|gs=0.03",
  "sweep|MAGE|frost|dungeon|loss=FrostPower|set=lo4|ls=0.2|gs=0.05",
  "sweep|MAGE|frost|dungeon|loss=FrostPower|set=lo4|ls=0.3|gs=0.03",
  "sweep|MAGE|frost|dungeon|loss=FrostPower|set=lo4|ls=0.3|gs=0.05",
  "sweep|MAGE|frost|dungeon|loss=FrostPower|set=lo4|ls=0.3|gs=0.08",
  "sweep|MAGE|frost|dungeon|loss=SpellDamage|set=lo4|ls=0.12|gs=0.03",
  "sweep|MAGE|frost|dungeon|loss=SpellDamage|set=lo4|ls=0.16|gs=0.03",
  "sweep|MAGE|frost|dungeon|loss=SpellDamage|set=lo4|ls=0.16|gs=0.05",
  "sweep|MAGE|frost|dungeon|loss=SpellDamage|set=lo4|ls=0.2|gs=0.03",
  "sweep|MAGE|frost|dungeon|loss=SpellDamage|set=lo4|ls=0.2|gs=0.05",
  "sweep|MAGE|frost|dungeon|loss=SpellDamage|set=lo4|ls=0.3|gs=0.03",
  "sweep|MAGE|frost|dungeon|loss=SpellDamage|set=lo4|ls=0.3|gs=0.05",
  "sweep|MAGE|frost|dungeon|loss=SpellDamage|set=lo4|ls=0.3|gs=0.08",
  "sweep|MAGE|frost|leveling|loss=Crit|set=hi2|ls=0.08|gs=0.08",
  "sweep|MAGE|frost|leveling|loss=Intellect|set=hi2|ls=0.08|gs=0.08",
  "sweep|MAGE|frost|leveling|loss=MP5|set=hi2|ls=0.08|gs=0.08",
  "sweep|PALADIN|holy|dungeon|loss=MP5|set=hi2|ls=0.08|gs=0.03",
  "sweep|PALADIN|holy|dungeon|loss=MP5|set=hi2|ls=0.08|gs=0.05",
  "sweep|PALADIN|holy|dungeon|loss=MP5|set=hi2|ls=0.08|gs=0.08",
  "sweep|PALADIN|holy|dungeon|loss=MP5|set=hi2|ls=0.12|gs=0.03",
  "sweep|PALADIN|holy|dungeon|loss=MP5|set=hi2|ls=0.12|gs=0.05",
  "sweep|PALADIN|holy|dungeon|loss=MP5|set=hi2|ls=0.12|gs=0.08",
  "sweep|PALADIN|holy|dungeon|loss=MP5|set=hi2|ls=0.16|gs=0.03",
  "sweep|PALADIN|holy|dungeon|loss=MP5|set=hi2|ls=0.16|gs=0.05",
  "sweep|PALADIN|holy|dungeon|loss=MP5|set=hi2|ls=0.16|gs=0.08",
  "sweep|PALADIN|holy|dungeon|loss=MP5|set=hi3|ls=0.08|gs=0.03",
  "sweep|PALADIN|holy|dungeon|loss=MP5|set=hi3|ls=0.12|gs=0.03",
  "sweep|PALADIN|holy|dungeon|loss=MP5|set=hi3|ls=0.12|gs=0.05",
  "sweep|PALADIN|holy|dungeon|loss=MP5|set=hi3|ls=0.16|gs=0.03",
  "sweep|PALADIN|holy|dungeon|loss=MP5|set=hi3|ls=0.16|gs=0.05",
  "sweep|PALADIN|holy|dungeon|loss=MP5|set=hi4|ls=0.12|gs=0.03",
  "sweep|PALADIN|holy|dungeon|loss=MP5|set=hi4|ls=0.16|gs=0.03",
  "sweep|PALADIN|holy|dungeon|loss=MP5|set=hi4|ls=0.16|gs=0.05",
  "sweep|PALADIN|prot_defensive|dungeon|loss=Dodge|set=hi2|ls=0.12|gs=0.03",
  "sweep|PALADIN|prot_defensive|dungeon|loss=Dodge|set=hi3|ls=0.12|gs=0.03",
  "sweep|PALADIN|prot_defensive|dungeon|loss=Dodge|set=hi4|ls=0.12|gs=0.03",
  "sweep|PALADIN|prot_defensive|dungeon|loss=HolyPower|set=hi2|ls=0.12|gs=0.03",
  "sweep|PALADIN|prot_defensive|dungeon|loss=HolyPower|set=hi2|ls=0.16|gs=0.03",
  "sweep|PALADIN|prot_defensive|dungeon|loss=HolyPower|set=hi2|ls=0.16|gs=0.05",
  "sweep|PALADIN|prot_defensive|dungeon|loss=HolyPower|set=hi2|ls=0.2|gs=0.03",
  "sweep|PALADIN|prot_defensive|dungeon|loss=HolyPower|set=hi2|ls=0.2|gs=0.05",
  "sweep|PALADIN|prot_defensive|dungeon|loss=HolyPower|set=hi2|ls=0.3|gs=0.03",
  "sweep|PALADIN|prot_defensive|dungeon|loss=HolyPower|set=hi2|ls=0.3|gs=0.05",
  "sweep|PALADIN|prot_defensive|dungeon|loss=HolyPower|set=hi2|ls=0.3|gs=0.08",
  "sweep|PALADIN|prot_defensive|dungeon|loss=HolyPower|set=hi3|ls=0.12|gs=0.03",
  "sweep|PALADIN|prot_defensive|dungeon|loss=HolyPower|set=hi3|ls=0.16|gs=0.03",
  "sweep|PALADIN|prot_defensive|dungeon|loss=HolyPower|set=hi3|ls=0.16|gs=0.05",
  "sweep|PALADIN|prot_defensive|dungeon|loss=HolyPower|set=hi3|ls=0.2|gs=0.03",
  "sweep|PALADIN|prot_defensive|dungeon|loss=HolyPower|set=hi3|ls=0.2|gs=0.05",
  "sweep|PALADIN|prot_defensive|dungeon|loss=HolyPower|set=hi3|ls=0.3|gs=0.03",
  "sweep|PALADIN|prot_defensive|dungeon|loss=HolyPower|set=hi3|ls=0.3|gs=0.05",
  "sweep|PALADIN|prot_defensive|dungeon|loss=HolyPower|set=hi3|ls=0.3|gs=0.08",
  "sweep|PALADIN|prot_defensive|dungeon|loss=HolyPower|set=hi4|ls=0.12|gs=0.03",
  "sweep|PALADIN|prot_defensive|dungeon|loss=HolyPower|set=hi4|ls=0.16|gs=0.03",
  "sweep|PALADIN|prot_defensive|dungeon|loss=HolyPower|set=hi4|ls=0.16|gs=0.05",
  "sweep|PALADIN|prot_defensive|dungeon|loss=HolyPower|set=hi4|ls=0.2|gs=0.03",
  "sweep|PALADIN|prot_defensive|dungeon|loss=HolyPower|set=hi4|ls=0.2|gs=0.05",
  "sweep|PALADIN|prot_defensive|dungeon|loss=HolyPower|set=hi4|ls=0.3|gs=0.03",
  "sweep|PALADIN|prot_defensive|dungeon|loss=HolyPower|set=hi4|ls=0.3|gs=0.05",
  "sweep|PALADIN|prot_defensive|dungeon|loss=HolyPower|set=hi4|ls=0.3|gs=0.08",
  "sweep|PALADIN|prot_defensive|dungeon|loss=Parry|set=hi2|ls=0.12|gs=0.03",
  "sweep|PALADIN|prot_defensive|dungeon|loss=Parry|set=hi3|ls=0.12|gs=0.03",
  "sweep|PALADIN|prot_defensive|dungeon|loss=Parry|set=hi4|ls=0.12|gs=0.03",
  "sweep|PALADIN|prot_defensive|dungeon|loss=SpellDamage|set=hi2|ls=0.12|gs=0.03",
  "sweep|PALADIN|prot_defensive|dungeon|loss=SpellDamage|set=hi2|ls=0.16|gs=0.03",
  "sweep|PALADIN|prot_defensive|dungeon|loss=SpellDamage|set=hi2|ls=0.16|gs=0.05",
  "sweep|PALADIN|prot_defensive|dungeon|loss=SpellDamage|set=hi2|ls=0.2|gs=0.03",
  "sweep|PALADIN|prot_defensive|dungeon|loss=SpellDamage|set=hi2|ls=0.2|gs=0.05",
  "sweep|PALADIN|prot_defensive|dungeon|loss=SpellDamage|set=hi2|ls=0.3|gs=0.03",
  "sweep|PALADIN|prot_defensive|dungeon|loss=SpellDamage|set=hi2|ls=0.3|gs=0.05",
  "sweep|PALADIN|prot_defensive|dungeon|loss=SpellDamage|set=hi2|ls=0.3|gs=0.08",
  "sweep|PALADIN|prot_defensive|dungeon|loss=SpellDamage|set=hi3|ls=0.12|gs=0.03",
  "sweep|PALADIN|prot_defensive|dungeon|loss=SpellDamage|set=hi3|ls=0.16|gs=0.03",
  "sweep|PALADIN|prot_defensive|dungeon|loss=SpellDamage|set=hi3|ls=0.16|gs=0.05",
  "sweep|PALADIN|prot_defensive|dungeon|loss=SpellDamage|set=hi3|ls=0.2|gs=0.03",
  "sweep|PALADIN|prot_defensive|dungeon|loss=SpellDamage|set=hi3|ls=0.2|gs=0.05",
  "sweep|PALADIN|prot_defensive|dungeon|loss=SpellDamage|set=hi3|ls=0.3|gs=0.03",
  "sweep|PALADIN|prot_defensive|dungeon|loss=SpellDamage|set=hi3|ls=0.3|gs=0.05",
  "sweep|PALADIN|prot_defensive|dungeon|loss=SpellDamage|set=hi3|ls=0.3|gs=0.08",
  "sweep|PALADIN|prot_defensive|dungeon|loss=SpellDamage|set=hi4|ls=0.12|gs=0.03",
  "sweep|PALADIN|prot_defensive|dungeon|loss=SpellDamage|set=hi4|ls=0.16|gs=0.03",
  "sweep|PALADIN|prot_defensive|dungeon|loss=SpellDamage|set=hi4|ls=0.16|gs=0.05",
  "sweep|PALADIN|prot_defensive|dungeon|loss=SpellDamage|set=hi4|ls=0.2|gs=0.03",
  "sweep|PALADIN|prot_defensive|dungeon|loss=SpellDamage|set=hi4|ls=0.2|gs=0.05",
  "sweep|PALADIN|prot_defensive|dungeon|loss=SpellDamage|set=hi4|ls=0.3|gs=0.03",
  "sweep|PALADIN|prot_defensive|dungeon|loss=SpellDamage|set=hi4|ls=0.3|gs=0.05",
  "sweep|PALADIN|prot_defensive|dungeon|loss=SpellDamage|set=hi4|ls=0.3|gs=0.08",
  "sweep|PALADIN|prot_defensive|leveling|loss=HolyPower|set=hi2|ls=0.12|gs=0.03",
  "sweep|PALADIN|prot_defensive|leveling|loss=HolyPower|set=hi2|ls=0.12|gs=0.05",
  "sweep|PALADIN|prot_defensive|leveling|loss=HolyPower|set=hi2|ls=0.12|gs=0.08",
  "sweep|PALADIN|prot_defensive|leveling|loss=HolyPower|set=hi2|ls=0.16|gs=0.03",
  "sweep|PALADIN|prot_defensive|leveling|loss=HolyPower|set=hi2|ls=0.16|gs=0.05",
  "sweep|PALADIN|prot_defensive|leveling|loss=HolyPower|set=hi2|ls=0.16|gs=0.08",
  "sweep|PALADIN|prot_defensive|leveling|loss=HolyPower|set=hi2|ls=0.2|gs=0.03",
  "sweep|PALADIN|prot_defensive|leveling|loss=HolyPower|set=hi2|ls=0.2|gs=0.05",
  "sweep|PALADIN|prot_defensive|leveling|loss=HolyPower|set=hi2|ls=0.2|gs=0.08",
  "sweep|PALADIN|prot_defensive|leveling|loss=HolyPower|set=hi3|ls=0.12|gs=0.03",
  "sweep|PALADIN|prot_defensive|leveling|loss=HolyPower|set=hi3|ls=0.12|gs=0.05",
  "sweep|PALADIN|prot_defensive|leveling|loss=HolyPower|set=hi3|ls=0.16|gs=0.03",
  "sweep|PALADIN|prot_defensive|leveling|loss=HolyPower|set=hi3|ls=0.16|gs=0.05",
  "sweep|PALADIN|prot_defensive|leveling|loss=HolyPower|set=hi3|ls=0.2|gs=0.03",
  "sweep|PALADIN|prot_defensive|leveling|loss=HolyPower|set=hi3|ls=0.2|gs=0.05",
  "sweep|PALADIN|prot_defensive|leveling|loss=HolyPower|set=hi3|ls=0.2|gs=0.08",
  "sweep|PALADIN|prot_defensive|leveling|loss=HolyPower|set=hi4|ls=0.12|gs=0.03",
  "sweep|PALADIN|prot_defensive|leveling|loss=HolyPower|set=hi4|ls=0.16|gs=0.03",
  "sweep|PALADIN|prot_defensive|leveling|loss=HolyPower|set=hi4|ls=0.16|gs=0.05",
  "sweep|PALADIN|prot_defensive|leveling|loss=HolyPower|set=hi4|ls=0.2|gs=0.03",
  "sweep|PALADIN|prot_defensive|leveling|loss=HolyPower|set=hi4|ls=0.2|gs=0.05",
  "sweep|PALADIN|prot_defensive|leveling|loss=SpellDamage|set=hi2|ls=0.12|gs=0.03",
  "sweep|PALADIN|prot_defensive|leveling|loss=SpellDamage|set=hi2|ls=0.12|gs=0.05",
  "sweep|PALADIN|prot_defensive|leveling|loss=SpellDamage|set=hi2|ls=0.12|gs=0.08",
  "sweep|PALADIN|prot_defensive|leveling|loss=SpellDamage|set=hi2|ls=0.16|gs=0.03",
  "sweep|PALADIN|prot_defensive|leveling|loss=SpellDamage|set=hi2|ls=0.16|gs=0.05",
  "sweep|PALADIN|prot_defensive|leveling|loss=SpellDamage|set=hi2|ls=0.16|gs=0.08",
  "sweep|PALADIN|prot_defensive|leveling|loss=SpellDamage|set=hi2|ls=0.2|gs=0.03",
  "sweep|PALADIN|prot_defensive|leveling|loss=SpellDamage|set=hi2|ls=0.2|gs=0.05",
  "sweep|PALADIN|prot_defensive|leveling|loss=SpellDamage|set=hi2|ls=0.2|gs=0.08",
  "sweep|PALADIN|prot_defensive|leveling|loss=SpellDamage|set=hi3|ls=0.12|gs=0.03",
  "sweep|PALADIN|prot_defensive|leveling|loss=SpellDamage|set=hi3|ls=0.12|gs=0.05",
  "sweep|PALADIN|prot_defensive|leveling|loss=SpellDamage|set=hi3|ls=0.16|gs=0.03",
  "sweep|PALADIN|prot_defensive|leveling|loss=SpellDamage|set=hi3|ls=0.16|gs=0.05",
  "sweep|PALADIN|prot_defensive|leveling|loss=SpellDamage|set=hi3|ls=0.2|gs=0.03",
  "sweep|PALADIN|prot_defensive|leveling|loss=SpellDamage|set=hi3|ls=0.2|gs=0.05",
  "sweep|PALADIN|prot_defensive|leveling|loss=SpellDamage|set=hi3|ls=0.2|gs=0.08",
  "sweep|PALADIN|prot_defensive|leveling|loss=SpellDamage|set=hi4|ls=0.12|gs=0.03",
  "sweep|PALADIN|prot_defensive|leveling|loss=SpellDamage|set=hi4|ls=0.16|gs=0.03",
  "sweep|PALADIN|prot_defensive|leveling|loss=SpellDamage|set=hi4|ls=0.16|gs=0.05",
  "sweep|PALADIN|prot_defensive|leveling|loss=SpellDamage|set=hi4|ls=0.2|gs=0.03",
  "sweep|PALADIN|prot_defensive|leveling|loss=SpellDamage|set=hi4|ls=0.2|gs=0.05",
  "sweep|PALADIN|prot_offensive|dungeon|loss=Dodge|set=hi3|ls=0.12|gs=0.03",
  "sweep|PALADIN|prot_offensive|dungeon|loss=Dodge|set=hi4|ls=0.12|gs=0.03",
  "sweep|PALADIN|prot_offensive|dungeon|loss=Parry|set=hi3|ls=0.12|gs=0.03",
  "sweep|PALADIN|prot_offensive|dungeon|loss=Parry|set=hi4|ls=0.12|gs=0.03",
  "sweep|PALADIN|prot_offensive|leveling|loss=HolyPower|set=hi2|ls=0.12|gs=0.03",
  "sweep|PALADIN|prot_offensive|leveling|loss=HolyPower|set=hi2|ls=0.12|gs=0.05",
  "sweep|PALADIN|prot_offensive|leveling|loss=HolyPower|set=hi2|ls=0.12|gs=0.08",
  "sweep|PALADIN|prot_offensive|leveling|loss=HolyPower|set=hi2|ls=0.16|gs=0.03",
  "sweep|PALADIN|prot_offensive|leveling|loss=HolyPower|set=hi2|ls=0.16|gs=0.05",
  "sweep|PALADIN|prot_offensive|leveling|loss=HolyPower|set=hi2|ls=0.16|gs=0.08",
  "sweep|PALADIN|prot_offensive|leveling|loss=HolyPower|set=hi2|ls=0.2|gs=0.03",
  "sweep|PALADIN|prot_offensive|leveling|loss=HolyPower|set=hi2|ls=0.2|gs=0.05",
  "sweep|PALADIN|prot_offensive|leveling|loss=HolyPower|set=hi2|ls=0.2|gs=0.08",
  "sweep|PALADIN|prot_offensive|leveling|loss=HolyPower|set=hi3|ls=0.12|gs=0.03",
  "sweep|PALADIN|prot_offensive|leveling|loss=HolyPower|set=hi3|ls=0.12|gs=0.05",
  "sweep|PALADIN|prot_offensive|leveling|loss=HolyPower|set=hi3|ls=0.16|gs=0.03",
  "sweep|PALADIN|prot_offensive|leveling|loss=HolyPower|set=hi3|ls=0.16|gs=0.05",
  "sweep|PALADIN|prot_offensive|leveling|loss=HolyPower|set=hi3|ls=0.2|gs=0.03",
  "sweep|PALADIN|prot_offensive|leveling|loss=HolyPower|set=hi3|ls=0.2|gs=0.05",
  "sweep|PALADIN|prot_offensive|leveling|loss=HolyPower|set=hi3|ls=0.2|gs=0.08",
  "sweep|PALADIN|prot_offensive|leveling|loss=HolyPower|set=hi4|ls=0.12|gs=0.03",
  "sweep|PALADIN|prot_offensive|leveling|loss=HolyPower|set=hi4|ls=0.16|gs=0.03",
  "sweep|PALADIN|prot_offensive|leveling|loss=HolyPower|set=hi4|ls=0.16|gs=0.05",
  "sweep|PALADIN|prot_offensive|leveling|loss=HolyPower|set=hi4|ls=0.2|gs=0.03",
  "sweep|PALADIN|prot_offensive|leveling|loss=HolyPower|set=hi4|ls=0.2|gs=0.05",
  "sweep|PALADIN|prot_offensive|leveling|loss=SpellDamage|set=hi2|ls=0.12|gs=0.03",
  "sweep|PALADIN|prot_offensive|leveling|loss=SpellDamage|set=hi2|ls=0.12|gs=0.05",
  "sweep|PALADIN|prot_offensive|leveling|loss=SpellDamage|set=hi2|ls=0.12|gs=0.08",
  "sweep|PALADIN|prot_offensive|leveling|loss=SpellDamage|set=hi2|ls=0.16|gs=0.03",
  "sweep|PALADIN|prot_offensive|leveling|loss=SpellDamage|set=hi2|ls=0.16|gs=0.05",
  "sweep|PALADIN|prot_offensive|leveling|loss=SpellDamage|set=hi2|ls=0.16|gs=0.08",
  "sweep|PALADIN|prot_offensive|leveling|loss=SpellDamage|set=hi2|ls=0.2|gs=0.03",
  "sweep|PALADIN|prot_offensive|leveling|loss=SpellDamage|set=hi2|ls=0.2|gs=0.05",
  "sweep|PALADIN|prot_offensive|leveling|loss=SpellDamage|set=hi2|ls=0.2|gs=0.08",
  "sweep|PALADIN|prot_offensive|leveling|loss=SpellDamage|set=hi3|ls=0.12|gs=0.03",
  "sweep|PALADIN|prot_offensive|leveling|loss=SpellDamage|set=hi3|ls=0.12|gs=0.05",
  "sweep|PALADIN|prot_offensive|leveling|loss=SpellDamage|set=hi3|ls=0.16|gs=0.03",
  "sweep|PALADIN|prot_offensive|leveling|loss=SpellDamage|set=hi3|ls=0.16|gs=0.05",
  "sweep|PALADIN|prot_offensive|leveling|loss=SpellDamage|set=hi3|ls=0.2|gs=0.03",
  "sweep|PALADIN|prot_offensive|leveling|loss=SpellDamage|set=hi3|ls=0.2|gs=0.05",
  "sweep|PALADIN|prot_offensive|leveling|loss=SpellDamage|set=hi3|ls=0.2|gs=0.08",
  "sweep|PALADIN|prot_offensive|leveling|loss=SpellDamage|set=hi4|ls=0.12|gs=0.03",
  "sweep|PALADIN|prot_offensive|leveling|loss=SpellDamage|set=hi4|ls=0.16|gs=0.03",
  "sweep|PALADIN|prot_offensive|leveling|loss=SpellDamage|set=hi4|ls=0.16|gs=0.05",
  "sweep|PALADIN|prot_offensive|leveling|loss=SpellDamage|set=hi4|ls=0.2|gs=0.03",
  "sweep|PALADIN|prot_offensive|leveling|loss=SpellDamage|set=hi4|ls=0.2|gs=0.05",
  "sweep|PALADIN|prot|dungeon|loss=Dodge|set=hi2|ls=0.12|gs=0.03",
  "sweep|PALADIN|prot|dungeon|loss=Dodge|set=hi3|ls=0.12|gs=0.03",
  "sweep|PALADIN|prot|dungeon|loss=Dodge|set=hi4|ls=0.12|gs=0.03",
  "sweep|PALADIN|prot|dungeon|loss=HolyPower|set=hi2|ls=0.12|gs=0.03",
  "sweep|PALADIN|prot|dungeon|loss=HolyPower|set=hi2|ls=0.16|gs=0.03",
  "sweep|PALADIN|prot|dungeon|loss=HolyPower|set=hi2|ls=0.16|gs=0.05",
  "sweep|PALADIN|prot|dungeon|loss=HolyPower|set=hi2|ls=0.2|gs=0.03",
  "sweep|PALADIN|prot|dungeon|loss=HolyPower|set=hi2|ls=0.2|gs=0.05",
  "sweep|PALADIN|prot|dungeon|loss=HolyPower|set=hi2|ls=0.3|gs=0.03",
  "sweep|PALADIN|prot|dungeon|loss=HolyPower|set=hi2|ls=0.3|gs=0.05",
  "sweep|PALADIN|prot|dungeon|loss=HolyPower|set=hi2|ls=0.3|gs=0.08",
  "sweep|PALADIN|prot|dungeon|loss=HolyPower|set=hi3|ls=0.12|gs=0.03",
  "sweep|PALADIN|prot|dungeon|loss=HolyPower|set=hi3|ls=0.16|gs=0.03",
  "sweep|PALADIN|prot|dungeon|loss=HolyPower|set=hi3|ls=0.16|gs=0.05",
  "sweep|PALADIN|prot|dungeon|loss=HolyPower|set=hi3|ls=0.2|gs=0.03",
  "sweep|PALADIN|prot|dungeon|loss=HolyPower|set=hi3|ls=0.2|gs=0.05",
  "sweep|PALADIN|prot|dungeon|loss=HolyPower|set=hi3|ls=0.3|gs=0.03",
  "sweep|PALADIN|prot|dungeon|loss=HolyPower|set=hi3|ls=0.3|gs=0.05",
  "sweep|PALADIN|prot|dungeon|loss=HolyPower|set=hi3|ls=0.3|gs=0.08",
  "sweep|PALADIN|prot|dungeon|loss=HolyPower|set=hi4|ls=0.12|gs=0.03",
  "sweep|PALADIN|prot|dungeon|loss=HolyPower|set=hi4|ls=0.16|gs=0.03",
  "sweep|PALADIN|prot|dungeon|loss=HolyPower|set=hi4|ls=0.16|gs=0.05",
  "sweep|PALADIN|prot|dungeon|loss=HolyPower|set=hi4|ls=0.2|gs=0.03",
  "sweep|PALADIN|prot|dungeon|loss=HolyPower|set=hi4|ls=0.2|gs=0.05",
  "sweep|PALADIN|prot|dungeon|loss=HolyPower|set=hi4|ls=0.3|gs=0.03",
  "sweep|PALADIN|prot|dungeon|loss=HolyPower|set=hi4|ls=0.3|gs=0.05",
  "sweep|PALADIN|prot|dungeon|loss=HolyPower|set=hi4|ls=0.3|gs=0.08",
  "sweep|PALADIN|prot|dungeon|loss=Parry|set=hi2|ls=0.12|gs=0.03",
  "sweep|PALADIN|prot|dungeon|loss=Parry|set=hi3|ls=0.12|gs=0.03",
  "sweep|PALADIN|prot|dungeon|loss=Parry|set=hi4|ls=0.12|gs=0.03",
  "sweep|PALADIN|prot|dungeon|loss=SpellDamage|set=hi2|ls=0.12|gs=0.03",
  "sweep|PALADIN|prot|dungeon|loss=SpellDamage|set=hi2|ls=0.16|gs=0.03",
  "sweep|PALADIN|prot|dungeon|loss=SpellDamage|set=hi2|ls=0.16|gs=0.05",
  "sweep|PALADIN|prot|dungeon|loss=SpellDamage|set=hi2|ls=0.2|gs=0.03",
  "sweep|PALADIN|prot|dungeon|loss=SpellDamage|set=hi2|ls=0.2|gs=0.05",
  "sweep|PALADIN|prot|dungeon|loss=SpellDamage|set=hi2|ls=0.3|gs=0.03",
  "sweep|PALADIN|prot|dungeon|loss=SpellDamage|set=hi2|ls=0.3|gs=0.05",
  "sweep|PALADIN|prot|dungeon|loss=SpellDamage|set=hi2|ls=0.3|gs=0.08",
  "sweep|PALADIN|prot|dungeon|loss=SpellDamage|set=hi3|ls=0.12|gs=0.03",
  "sweep|PALADIN|prot|dungeon|loss=SpellDamage|set=hi3|ls=0.16|gs=0.03",
  "sweep|PALADIN|prot|dungeon|loss=SpellDamage|set=hi3|ls=0.16|gs=0.05",
  "sweep|PALADIN|prot|dungeon|loss=SpellDamage|set=hi3|ls=0.2|gs=0.03",
  "sweep|PALADIN|prot|dungeon|loss=SpellDamage|set=hi3|ls=0.2|gs=0.05",
  "sweep|PALADIN|prot|dungeon|loss=SpellDamage|set=hi3|ls=0.3|gs=0.03",
  "sweep|PALADIN|prot|dungeon|loss=SpellDamage|set=hi3|ls=0.3|gs=0.05",
  "sweep|PALADIN|prot|dungeon|loss=SpellDamage|set=hi3|ls=0.3|gs=0.08",
  "sweep|PALADIN|prot|dungeon|loss=SpellDamage|set=hi4|ls=0.12|gs=0.03",
  "sweep|PALADIN|prot|dungeon|loss=SpellDamage|set=hi4|ls=0.16|gs=0.03",
  "sweep|PALADIN|prot|dungeon|loss=SpellDamage|set=hi4|ls=0.16|gs=0.05",
  "sweep|PALADIN|prot|dungeon|loss=SpellDamage|set=hi4|ls=0.2|gs=0.03",
  "sweep|PALADIN|prot|dungeon|loss=SpellDamage|set=hi4|ls=0.2|gs=0.05",
  "sweep|PALADIN|prot|dungeon|loss=SpellDamage|set=hi4|ls=0.3|gs=0.03",
  "sweep|PALADIN|prot|dungeon|loss=SpellDamage|set=hi4|ls=0.3|gs=0.05",
  "sweep|PALADIN|prot|dungeon|loss=SpellDamage|set=hi4|ls=0.3|gs=0.08",
  "sweep|PALADIN|prot|leveling|loss=HolyPower|set=hi2|ls=0.12|gs=0.03",
  "sweep|PALADIN|prot|leveling|loss=HolyPower|set=hi2|ls=0.12|gs=0.05",
  "sweep|PALADIN|prot|leveling|loss=HolyPower|set=hi2|ls=0.12|gs=0.08",
  "sweep|PALADIN|prot|leveling|loss=HolyPower|set=hi2|ls=0.16|gs=0.03",
  "sweep|PALADIN|prot|leveling|loss=HolyPower|set=hi2|ls=0.16|gs=0.05",
  "sweep|PALADIN|prot|leveling|loss=HolyPower|set=hi2|ls=0.16|gs=0.08",
  "sweep|PALADIN|prot|leveling|loss=HolyPower|set=hi2|ls=0.2|gs=0.03",
  "sweep|PALADIN|prot|leveling|loss=HolyPower|set=hi2|ls=0.2|gs=0.05",
  "sweep|PALADIN|prot|leveling|loss=HolyPower|set=hi2|ls=0.2|gs=0.08",
  "sweep|PALADIN|prot|leveling|loss=HolyPower|set=hi3|ls=0.12|gs=0.03",
  "sweep|PALADIN|prot|leveling|loss=HolyPower|set=hi3|ls=0.12|gs=0.05",
  "sweep|PALADIN|prot|leveling|loss=HolyPower|set=hi3|ls=0.16|gs=0.03",
  "sweep|PALADIN|prot|leveling|loss=HolyPower|set=hi3|ls=0.16|gs=0.05",
  "sweep|PALADIN|prot|leveling|loss=HolyPower|set=hi3|ls=0.2|gs=0.03",
  "sweep|PALADIN|prot|leveling|loss=HolyPower|set=hi3|ls=0.2|gs=0.05",
  "sweep|PALADIN|prot|leveling|loss=HolyPower|set=hi3|ls=0.2|gs=0.08",
  "sweep|PALADIN|prot|leveling|loss=HolyPower|set=hi4|ls=0.12|gs=0.03",
  "sweep|PALADIN|prot|leveling|loss=HolyPower|set=hi4|ls=0.16|gs=0.03",
  "sweep|PALADIN|prot|leveling|loss=HolyPower|set=hi4|ls=0.16|gs=0.05",
  "sweep|PALADIN|prot|leveling|loss=HolyPower|set=hi4|ls=0.2|gs=0.03",
  "sweep|PALADIN|prot|leveling|loss=HolyPower|set=hi4|ls=0.2|gs=0.05",
  "sweep|PALADIN|prot|leveling|loss=SpellDamage|set=hi2|ls=0.12|gs=0.03",
  "sweep|PALADIN|prot|leveling|loss=SpellDamage|set=hi2|ls=0.12|gs=0.05",
  "sweep|PALADIN|prot|leveling|loss=SpellDamage|set=hi2|ls=0.12|gs=0.08",
  "sweep|PALADIN|prot|leveling|loss=SpellDamage|set=hi2|ls=0.16|gs=0.03",
  "sweep|PALADIN|prot|leveling|loss=SpellDamage|set=hi2|ls=0.16|gs=0.05",
  "sweep|PALADIN|prot|leveling|loss=SpellDamage|set=hi2|ls=0.16|gs=0.08",
  "sweep|PALADIN|prot|leveling|loss=SpellDamage|set=hi2|ls=0.2|gs=0.03",
  "sweep|PALADIN|prot|leveling|loss=SpellDamage|set=hi2|ls=0.2|gs=0.05",
  "sweep|PALADIN|prot|leveling|loss=SpellDamage|set=hi2|ls=0.2|gs=0.08",
  "sweep|PALADIN|prot|leveling|loss=SpellDamage|set=hi3|ls=0.12|gs=0.03",
  "sweep|PALADIN|prot|leveling|loss=SpellDamage|set=hi3|ls=0.12|gs=0.05",
  "sweep|PALADIN|prot|leveling|loss=SpellDamage|set=hi3|ls=0.16|gs=0.03",
  "sweep|PALADIN|prot|leveling|loss=SpellDamage|set=hi3|ls=0.16|gs=0.05",
  "sweep|PALADIN|prot|leveling|loss=SpellDamage|set=hi3|ls=0.2|gs=0.03",
  "sweep|PALADIN|prot|leveling|loss=SpellDamage|set=hi3|ls=0.2|gs=0.05",
  "sweep|PALADIN|prot|leveling|loss=SpellDamage|set=hi3|ls=0.2|gs=0.08",
  "sweep|PALADIN|prot|leveling|loss=SpellDamage|set=hi4|ls=0.12|gs=0.03",
  "sweep|PALADIN|prot|leveling|loss=SpellDamage|set=hi4|ls=0.16|gs=0.03",
  "sweep|PALADIN|prot|leveling|loss=SpellDamage|set=hi4|ls=0.16|gs=0.05",
  "sweep|PALADIN|prot|leveling|loss=SpellDamage|set=hi4|ls=0.2|gs=0.03",
  "sweep|PALADIN|prot|leveling|loss=SpellDamage|set=hi4|ls=0.2|gs=0.05",
  "sweep|PALADIN|ret|dungeon|loss=HolyPower|set=hi2|ls=0.12|gs=0.03",
  "sweep|PALADIN|ret|dungeon|loss=HolyPower|set=hi2|ls=0.16|gs=0.03",
  "sweep|PALADIN|ret|dungeon|loss=HolyPower|set=hi2|ls=0.16|gs=0.05",
  "sweep|PALADIN|ret|dungeon|loss=HolyPower|set=hi2|ls=0.2|gs=0.03",
  "sweep|PALADIN|ret|dungeon|loss=HolyPower|set=hi2|ls=0.2|gs=0.05",
  "sweep|PALADIN|ret|dungeon|loss=HolyPower|set=hi2|ls=0.3|gs=0.03",
  "sweep|PALADIN|ret|dungeon|loss=HolyPower|set=hi2|ls=0.3|gs=0.05",
  "sweep|PALADIN|ret|dungeon|loss=HolyPower|set=hi2|ls=0.3|gs=0.08",
  "sweep|PALADIN|ret|dungeon|loss=HolyPower|set=hi3|ls=0.12|gs=0.03",
  "sweep|PALADIN|ret|dungeon|loss=HolyPower|set=hi3|ls=0.16|gs=0.03",
  "sweep|PALADIN|ret|dungeon|loss=HolyPower|set=hi3|ls=0.16|gs=0.05",
  "sweep|PALADIN|ret|dungeon|loss=HolyPower|set=hi3|ls=0.2|gs=0.03",
  "sweep|PALADIN|ret|dungeon|loss=HolyPower|set=hi3|ls=0.2|gs=0.05",
  "sweep|PALADIN|ret|dungeon|loss=HolyPower|set=hi3|ls=0.3|gs=0.03",
  "sweep|PALADIN|ret|dungeon|loss=HolyPower|set=hi3|ls=0.3|gs=0.05",
  "sweep|PALADIN|ret|dungeon|loss=HolyPower|set=hi3|ls=0.3|gs=0.08",
  "sweep|PALADIN|ret|dungeon|loss=HolyPower|set=hi4|ls=0.12|gs=0.03",
  "sweep|PALADIN|ret|dungeon|loss=HolyPower|set=hi4|ls=0.16|gs=0.03",
  "sweep|PALADIN|ret|dungeon|loss=HolyPower|set=hi4|ls=0.16|gs=0.05",
  "sweep|PALADIN|ret|dungeon|loss=HolyPower|set=hi4|ls=0.2|gs=0.03",
  "sweep|PALADIN|ret|dungeon|loss=HolyPower|set=hi4|ls=0.2|gs=0.05",
  "sweep|PALADIN|ret|dungeon|loss=HolyPower|set=hi4|ls=0.3|gs=0.03",
  "sweep|PALADIN|ret|dungeon|loss=HolyPower|set=hi4|ls=0.3|gs=0.05",
  "sweep|PALADIN|ret|dungeon|loss=HolyPower|set=hi4|ls=0.3|gs=0.08",
  "sweep|PALADIN|ret|dungeon|loss=SpellDamage|set=hi2|ls=0.12|gs=0.03",
  "sweep|PALADIN|ret|dungeon|loss=SpellDamage|set=hi2|ls=0.16|gs=0.03",
  "sweep|PALADIN|ret|dungeon|loss=SpellDamage|set=hi2|ls=0.16|gs=0.05",
  "sweep|PALADIN|ret|dungeon|loss=SpellDamage|set=hi2|ls=0.2|gs=0.03",
  "sweep|PALADIN|ret|dungeon|loss=SpellDamage|set=hi2|ls=0.2|gs=0.05",
  "sweep|PALADIN|ret|dungeon|loss=SpellDamage|set=hi2|ls=0.3|gs=0.03",
  "sweep|PALADIN|ret|dungeon|loss=SpellDamage|set=hi2|ls=0.3|gs=0.05",
  "sweep|PALADIN|ret|dungeon|loss=SpellDamage|set=hi2|ls=0.3|gs=0.08",
  "sweep|PALADIN|ret|dungeon|loss=SpellDamage|set=hi3|ls=0.12|gs=0.03",
  "sweep|PALADIN|ret|dungeon|loss=SpellDamage|set=hi3|ls=0.16|gs=0.03",
  "sweep|PALADIN|ret|dungeon|loss=SpellDamage|set=hi3|ls=0.16|gs=0.05",
  "sweep|PALADIN|ret|dungeon|loss=SpellDamage|set=hi3|ls=0.2|gs=0.03",
  "sweep|PALADIN|ret|dungeon|loss=SpellDamage|set=hi3|ls=0.2|gs=0.05",
  "sweep|PALADIN|ret|dungeon|loss=SpellDamage|set=hi3|ls=0.3|gs=0.03",
  "sweep|PALADIN|ret|dungeon|loss=SpellDamage|set=hi3|ls=0.3|gs=0.05",
  "sweep|PALADIN|ret|dungeon|loss=SpellDamage|set=hi3|ls=0.3|gs=0.08",
  "sweep|PALADIN|ret|dungeon|loss=SpellDamage|set=hi4|ls=0.12|gs=0.03",
  "sweep|PALADIN|ret|dungeon|loss=SpellDamage|set=hi4|ls=0.16|gs=0.03",
  "sweep|PALADIN|ret|dungeon|loss=SpellDamage|set=hi4|ls=0.16|gs=0.05",
  "sweep|PALADIN|ret|dungeon|loss=SpellDamage|set=hi4|ls=0.2|gs=0.03",
  "sweep|PALADIN|ret|dungeon|loss=SpellDamage|set=hi4|ls=0.2|gs=0.05",
  "sweep|PALADIN|ret|dungeon|loss=SpellDamage|set=hi4|ls=0.3|gs=0.03",
  "sweep|PALADIN|ret|dungeon|loss=SpellDamage|set=hi4|ls=0.3|gs=0.05",
  "sweep|PALADIN|ret|dungeon|loss=SpellDamage|set=hi4|ls=0.3|gs=0.08",
  "sweep|PALADIN|ret|leveling|loss=HolyPower|set=hi2|ls=0.12|gs=0.03",
  "sweep|PALADIN|ret|leveling|loss=HolyPower|set=hi2|ls=0.12|gs=0.05",
  "sweep|PALADIN|ret|leveling|loss=HolyPower|set=hi2|ls=0.12|gs=0.08",
  "sweep|PALADIN|ret|leveling|loss=HolyPower|set=hi2|ls=0.16|gs=0.03",
  "sweep|PALADIN|ret|leveling|loss=HolyPower|set=hi2|ls=0.16|gs=0.05",
  "sweep|PALADIN|ret|leveling|loss=HolyPower|set=hi2|ls=0.16|gs=0.08",
  "sweep|PALADIN|ret|leveling|loss=HolyPower|set=hi2|ls=0.2|gs=0.03",
  "sweep|PALADIN|ret|leveling|loss=HolyPower|set=hi2|ls=0.2|gs=0.05",
  "sweep|PALADIN|ret|leveling|loss=HolyPower|set=hi2|ls=0.2|gs=0.08",
  "sweep|PALADIN|ret|leveling|loss=HolyPower|set=hi3|ls=0.12|gs=0.03",
  "sweep|PALADIN|ret|leveling|loss=HolyPower|set=hi3|ls=0.12|gs=0.05",
  "sweep|PALADIN|ret|leveling|loss=HolyPower|set=hi3|ls=0.16|gs=0.03",
  "sweep|PALADIN|ret|leveling|loss=HolyPower|set=hi3|ls=0.16|gs=0.05",
  "sweep|PALADIN|ret|leveling|loss=HolyPower|set=hi3|ls=0.2|gs=0.03",
  "sweep|PALADIN|ret|leveling|loss=HolyPower|set=hi3|ls=0.2|gs=0.05",
  "sweep|PALADIN|ret|leveling|loss=HolyPower|set=hi3|ls=0.2|gs=0.08",
  "sweep|PALADIN|ret|leveling|loss=HolyPower|set=hi4|ls=0.12|gs=0.03",
  "sweep|PALADIN|ret|leveling|loss=HolyPower|set=hi4|ls=0.16|gs=0.03",
  "sweep|PALADIN|ret|leveling|loss=HolyPower|set=hi4|ls=0.16|gs=0.05",
  "sweep|PALADIN|ret|leveling|loss=HolyPower|set=hi4|ls=0.2|gs=0.03",
  "sweep|PALADIN|ret|leveling|loss=HolyPower|set=hi4|ls=0.2|gs=0.05",
  "sweep|PALADIN|ret|leveling|loss=SpellDamage|set=hi2|ls=0.12|gs=0.03",
  "sweep|PALADIN|ret|leveling|loss=SpellDamage|set=hi2|ls=0.12|gs=0.05",
  "sweep|PALADIN|ret|leveling|loss=SpellDamage|set=hi2|ls=0.12|gs=0.08",
  "sweep|PALADIN|ret|leveling|loss=SpellDamage|set=hi2|ls=0.16|gs=0.03",
  "sweep|PALADIN|ret|leveling|loss=SpellDamage|set=hi2|ls=0.16|gs=0.05",
  "sweep|PALADIN|ret|leveling|loss=SpellDamage|set=hi2|ls=0.16|gs=0.08",
  "sweep|PALADIN|ret|leveling|loss=SpellDamage|set=hi2|ls=0.2|gs=0.03",
  "sweep|PALADIN|ret|leveling|loss=SpellDamage|set=hi2|ls=0.2|gs=0.05",
  "sweep|PALADIN|ret|leveling|loss=SpellDamage|set=hi2|ls=0.2|gs=0.08",
  "sweep|PALADIN|ret|leveling|loss=SpellDamage|set=hi3|ls=0.12|gs=0.03",
  "sweep|PALADIN|ret|leveling|loss=SpellDamage|set=hi3|ls=0.12|gs=0.05",
  "sweep|PALADIN|ret|leveling|loss=SpellDamage|set=hi3|ls=0.16|gs=0.03",
  "sweep|PALADIN|ret|leveling|loss=SpellDamage|set=hi3|ls=0.16|gs=0.05",
  "sweep|PALADIN|ret|leveling|loss=SpellDamage|set=hi3|ls=0.2|gs=0.03",
  "sweep|PALADIN|ret|leveling|loss=SpellDamage|set=hi3|ls=0.2|gs=0.05",
  "sweep|PALADIN|ret|leveling|loss=SpellDamage|set=hi3|ls=0.2|gs=0.08",
  "sweep|PALADIN|ret|leveling|loss=SpellDamage|set=hi4|ls=0.12|gs=0.03",
  "sweep|PALADIN|ret|leveling|loss=SpellDamage|set=hi4|ls=0.16|gs=0.03",
  "sweep|PALADIN|ret|leveling|loss=SpellDamage|set=hi4|ls=0.16|gs=0.05",
  "sweep|PALADIN|ret|leveling|loss=SpellDamage|set=hi4|ls=0.2|gs=0.03",
  "sweep|PALADIN|ret|leveling|loss=SpellDamage|set=hi4|ls=0.2|gs=0.05",
  "sweep|PRIEST|disc|dungeon|loss=MP5|set=hi2|ls=0.08|gs=0.03",
  "sweep|PRIEST|disc|dungeon|loss=MP5|set=hi2|ls=0.08|gs=0.05",
  "sweep|PRIEST|disc|dungeon|loss=MP5|set=hi2|ls=0.08|gs=0.08",
  "sweep|PRIEST|disc|dungeon|loss=MP5|set=hi2|ls=0.12|gs=0.03",
  "sweep|PRIEST|disc|dungeon|loss=MP5|set=hi2|ls=0.12|gs=0.05",
  "sweep|PRIEST|disc|dungeon|loss=MP5|set=hi2|ls=0.12|gs=0.08",
  "sweep|PRIEST|disc|dungeon|loss=MP5|set=hi2|ls=0.16|gs=0.03",
  "sweep|PRIEST|disc|dungeon|loss=MP5|set=hi2|ls=0.16|gs=0.05",
  "sweep|PRIEST|disc|dungeon|loss=MP5|set=hi2|ls=0.16|gs=0.08",
  "sweep|PRIEST|disc|dungeon|loss=MP5|set=hi3|ls=0.08|gs=0.03",
  "sweep|PRIEST|disc|dungeon|loss=MP5|set=hi3|ls=0.12|gs=0.03",
  "sweep|PRIEST|disc|dungeon|loss=MP5|set=hi3|ls=0.12|gs=0.05",
  "sweep|PRIEST|disc|dungeon|loss=MP5|set=hi3|ls=0.16|gs=0.03",
  "sweep|PRIEST|disc|dungeon|loss=MP5|set=hi3|ls=0.16|gs=0.05",
  "sweep|PRIEST|disc|dungeon|loss=MP5|set=hi4|ls=0.12|gs=0.03",
  "sweep|PRIEST|disc|dungeon|loss=MP5|set=hi4|ls=0.16|gs=0.03",
  "sweep|PRIEST|holy|dungeon|loss=MP5|set=hi2|ls=0.12|gs=0.03",
  "sweep|PRIEST|holy|dungeon|loss=MP5|set=hi2|ls=0.12|gs=0.05",
  "sweep|PRIEST|holy|dungeon|loss=MP5|set=hi2|ls=0.12|gs=0.08",
  "sweep|PRIEST|holy|dungeon|loss=MP5|set=hi2|ls=0.16|gs=0.03",
  "sweep|PRIEST|holy|dungeon|loss=MP5|set=hi2|ls=0.16|gs=0.05",
  "sweep|PRIEST|holy|dungeon|loss=MP5|set=hi2|ls=0.16|gs=0.08",
  "sweep|PRIEST|holy|dungeon|loss=MP5|set=hi3|ls=0.12|gs=0.03",
  "sweep|PRIEST|holy|dungeon|loss=MP5|set=hi3|ls=0.12|gs=0.05",
  "sweep|PRIEST|holy|dungeon|loss=MP5|set=hi3|ls=0.16|gs=0.03",
  "sweep|PRIEST|holy|dungeon|loss=MP5|set=hi3|ls=0.16|gs=0.05",
  "sweep|PRIEST|holy|dungeon|loss=MP5|set=hi4|ls=0.12|gs=0.03",
  "sweep|PRIEST|holy|dungeon|loss=MP5|set=hi4|ls=0.16|gs=0.03",
  "sweep|PRIEST|shadow|dungeon|loss=ShadowPower|set=lo3|ls=0.12|gs=0.03",
  "sweep|PRIEST|shadow|dungeon|loss=ShadowPower|set=lo3|ls=0.16|gs=0.03",
  "sweep|PRIEST|shadow|dungeon|loss=ShadowPower|set=lo3|ls=0.16|gs=0.05",
  "sweep|PRIEST|shadow|dungeon|loss=ShadowPower|set=lo3|ls=0.2|gs=0.03",
  "sweep|PRIEST|shadow|dungeon|loss=ShadowPower|set=lo3|ls=0.2|gs=0.05",
  "sweep|PRIEST|shadow|dungeon|loss=ShadowPower|set=lo3|ls=0.3|gs=0.03",
  "sweep|PRIEST|shadow|dungeon|loss=ShadowPower|set=lo3|ls=0.3|gs=0.05",
  "sweep|PRIEST|shadow|dungeon|loss=ShadowPower|set=lo3|ls=0.3|gs=0.08",
  "sweep|PRIEST|shadow|dungeon|loss=ShadowPower|set=lo4|ls=0.12|gs=0.03",
  "sweep|PRIEST|shadow|dungeon|loss=ShadowPower|set=lo4|ls=0.16|gs=0.03",
  "sweep|PRIEST|shadow|dungeon|loss=ShadowPower|set=lo4|ls=0.16|gs=0.05",
  "sweep|PRIEST|shadow|dungeon|loss=ShadowPower|set=lo4|ls=0.2|gs=0.03",
  "sweep|PRIEST|shadow|dungeon|loss=ShadowPower|set=lo4|ls=0.2|gs=0.05",
  "sweep|PRIEST|shadow|dungeon|loss=ShadowPower|set=lo4|ls=0.3|gs=0.03",
  "sweep|PRIEST|shadow|dungeon|loss=ShadowPower|set=lo4|ls=0.3|gs=0.05",
  "sweep|PRIEST|shadow|dungeon|loss=ShadowPower|set=lo4|ls=0.3|gs=0.08",
  "sweep|PRIEST|shadow|dungeon|loss=SpellDamage|set=lo3|ls=0.12|gs=0.03",
  "sweep|PRIEST|shadow|dungeon|loss=SpellDamage|set=lo3|ls=0.16|gs=0.03",
  "sweep|PRIEST|shadow|dungeon|loss=SpellDamage|set=lo3|ls=0.16|gs=0.05",
  "sweep|PRIEST|shadow|dungeon|loss=SpellDamage|set=lo3|ls=0.2|gs=0.03",
  "sweep|PRIEST|shadow|dungeon|loss=SpellDamage|set=lo3|ls=0.2|gs=0.05",
  "sweep|PRIEST|shadow|dungeon|loss=SpellDamage|set=lo3|ls=0.3|gs=0.03",
  "sweep|PRIEST|shadow|dungeon|loss=SpellDamage|set=lo3|ls=0.3|gs=0.05",
  "sweep|PRIEST|shadow|dungeon|loss=SpellDamage|set=lo3|ls=0.3|gs=0.08",
  "sweep|PRIEST|shadow|dungeon|loss=SpellDamage|set=lo4|ls=0.12|gs=0.03",
  "sweep|PRIEST|shadow|dungeon|loss=SpellDamage|set=lo4|ls=0.16|gs=0.03",
  "sweep|PRIEST|shadow|dungeon|loss=SpellDamage|set=lo4|ls=0.16|gs=0.05",
  "sweep|PRIEST|shadow|dungeon|loss=SpellDamage|set=lo4|ls=0.2|gs=0.03",
  "sweep|PRIEST|shadow|dungeon|loss=SpellDamage|set=lo4|ls=0.2|gs=0.05",
  "sweep|PRIEST|shadow|dungeon|loss=SpellDamage|set=lo4|ls=0.3|gs=0.03",
  "sweep|PRIEST|shadow|dungeon|loss=SpellDamage|set=lo4|ls=0.3|gs=0.05",
  "sweep|PRIEST|shadow|dungeon|loss=SpellDamage|set=lo4|ls=0.3|gs=0.08",
  "sweep|PRIEST|shadow|leveling|loss=Crit|set=hi2|ls=0.08|gs=0.08",
  "sweep|PRIEST|shadow|leveling|loss=Intellect|set=hi2|ls=0.08|gs=0.08",
  "sweep|SHAMAN|elemental|dungeon|loss=FirePower|set=lo2|ls=0.12|gs=0.03",
  "sweep|SHAMAN|elemental|dungeon|loss=FirePower|set=lo2|ls=0.16|gs=0.03",
  "sweep|SHAMAN|elemental|dungeon|loss=FirePower|set=lo2|ls=0.16|gs=0.05",
  "sweep|SHAMAN|elemental|dungeon|loss=FirePower|set=lo2|ls=0.2|gs=0.03",
  "sweep|SHAMAN|elemental|dungeon|loss=FirePower|set=lo2|ls=0.2|gs=0.05",
  "sweep|SHAMAN|elemental|dungeon|loss=FirePower|set=lo2|ls=0.3|gs=0.03",
  "sweep|SHAMAN|elemental|dungeon|loss=FirePower|set=lo2|ls=0.3|gs=0.05",
  "sweep|SHAMAN|elemental|dungeon|loss=FirePower|set=lo2|ls=0.3|gs=0.08",
  "sweep|SHAMAN|elemental|dungeon|loss=FirePower|set=lo3|ls=0.12|gs=0.03",
  "sweep|SHAMAN|elemental|dungeon|loss=FirePower|set=lo3|ls=0.16|gs=0.03",
  "sweep|SHAMAN|elemental|dungeon|loss=FirePower|set=lo3|ls=0.16|gs=0.05",
  "sweep|SHAMAN|elemental|dungeon|loss=FirePower|set=lo3|ls=0.2|gs=0.03",
  "sweep|SHAMAN|elemental|dungeon|loss=FirePower|set=lo3|ls=0.2|gs=0.05",
  "sweep|SHAMAN|elemental|dungeon|loss=FirePower|set=lo3|ls=0.3|gs=0.03",
  "sweep|SHAMAN|elemental|dungeon|loss=FirePower|set=lo3|ls=0.3|gs=0.05",
  "sweep|SHAMAN|elemental|dungeon|loss=FirePower|set=lo3|ls=0.3|gs=0.08",
  "sweep|SHAMAN|elemental|dungeon|loss=FirePower|set=lo4|ls=0.12|gs=0.03",
  "sweep|SHAMAN|elemental|dungeon|loss=FirePower|set=lo4|ls=0.16|gs=0.03",
  "sweep|SHAMAN|elemental|dungeon|loss=FirePower|set=lo4|ls=0.16|gs=0.05",
  "sweep|SHAMAN|elemental|dungeon|loss=FirePower|set=lo4|ls=0.2|gs=0.03",
  "sweep|SHAMAN|elemental|dungeon|loss=FirePower|set=lo4|ls=0.2|gs=0.05",
  "sweep|SHAMAN|elemental|dungeon|loss=FirePower|set=lo4|ls=0.3|gs=0.03",
  "sweep|SHAMAN|elemental|dungeon|loss=FirePower|set=lo4|ls=0.3|gs=0.05",
  "sweep|SHAMAN|elemental|dungeon|loss=FirePower|set=lo4|ls=0.3|gs=0.08",
  "sweep|SHAMAN|elemental|dungeon|loss=NaturePower|set=lo2|ls=0.12|gs=0.03",
  "sweep|SHAMAN|elemental|dungeon|loss=NaturePower|set=lo2|ls=0.16|gs=0.03",
  "sweep|SHAMAN|elemental|dungeon|loss=NaturePower|set=lo2|ls=0.16|gs=0.05",
  "sweep|SHAMAN|elemental|dungeon|loss=NaturePower|set=lo2|ls=0.2|gs=0.03",
  "sweep|SHAMAN|elemental|dungeon|loss=NaturePower|set=lo2|ls=0.2|gs=0.05",
  "sweep|SHAMAN|elemental|dungeon|loss=NaturePower|set=lo2|ls=0.3|gs=0.03",
  "sweep|SHAMAN|elemental|dungeon|loss=NaturePower|set=lo2|ls=0.3|gs=0.05",
  "sweep|SHAMAN|elemental|dungeon|loss=NaturePower|set=lo2|ls=0.3|gs=0.08",
  "sweep|SHAMAN|elemental|dungeon|loss=NaturePower|set=lo3|ls=0.12|gs=0.03",
  "sweep|SHAMAN|elemental|dungeon|loss=NaturePower|set=lo3|ls=0.16|gs=0.03",
  "sweep|SHAMAN|elemental|dungeon|loss=NaturePower|set=lo3|ls=0.16|gs=0.05",
  "sweep|SHAMAN|elemental|dungeon|loss=NaturePower|set=lo3|ls=0.2|gs=0.03",
  "sweep|SHAMAN|elemental|dungeon|loss=NaturePower|set=lo3|ls=0.2|gs=0.05",
  "sweep|SHAMAN|elemental|dungeon|loss=NaturePower|set=lo3|ls=0.3|gs=0.03",
  "sweep|SHAMAN|elemental|dungeon|loss=NaturePower|set=lo3|ls=0.3|gs=0.05",
  "sweep|SHAMAN|elemental|dungeon|loss=NaturePower|set=lo3|ls=0.3|gs=0.08",
  "sweep|SHAMAN|elemental|dungeon|loss=NaturePower|set=lo4|ls=0.12|gs=0.03",
  "sweep|SHAMAN|elemental|dungeon|loss=NaturePower|set=lo4|ls=0.16|gs=0.03",
  "sweep|SHAMAN|elemental|dungeon|loss=NaturePower|set=lo4|ls=0.16|gs=0.05",
  "sweep|SHAMAN|elemental|dungeon|loss=NaturePower|set=lo4|ls=0.2|gs=0.03",
  "sweep|SHAMAN|elemental|dungeon|loss=NaturePower|set=lo4|ls=0.2|gs=0.05",
  "sweep|SHAMAN|elemental|dungeon|loss=NaturePower|set=lo4|ls=0.3|gs=0.03",
  "sweep|SHAMAN|elemental|dungeon|loss=NaturePower|set=lo4|ls=0.3|gs=0.05",
  "sweep|SHAMAN|elemental|dungeon|loss=NaturePower|set=lo4|ls=0.3|gs=0.08",
  "sweep|SHAMAN|elemental|dungeon|loss=SpellDamage|set=lo2|ls=0.12|gs=0.03",
  "sweep|SHAMAN|elemental|dungeon|loss=SpellDamage|set=lo2|ls=0.16|gs=0.03",
  "sweep|SHAMAN|elemental|dungeon|loss=SpellDamage|set=lo2|ls=0.16|gs=0.05",
  "sweep|SHAMAN|elemental|dungeon|loss=SpellDamage|set=lo2|ls=0.2|gs=0.03",
  "sweep|SHAMAN|elemental|dungeon|loss=SpellDamage|set=lo2|ls=0.2|gs=0.05",
  "sweep|SHAMAN|elemental|dungeon|loss=SpellDamage|set=lo2|ls=0.3|gs=0.03",
  "sweep|SHAMAN|elemental|dungeon|loss=SpellDamage|set=lo2|ls=0.3|gs=0.05",
  "sweep|SHAMAN|elemental|dungeon|loss=SpellDamage|set=lo2|ls=0.3|gs=0.08",
  "sweep|SHAMAN|elemental|dungeon|loss=SpellDamage|set=lo3|ls=0.12|gs=0.03",
  "sweep|SHAMAN|elemental|dungeon|loss=SpellDamage|set=lo3|ls=0.16|gs=0.03",
  "sweep|SHAMAN|elemental|dungeon|loss=SpellDamage|set=lo3|ls=0.16|gs=0.05",
  "sweep|SHAMAN|elemental|dungeon|loss=SpellDamage|set=lo3|ls=0.2|gs=0.03",
  "sweep|SHAMAN|elemental|dungeon|loss=SpellDamage|set=lo3|ls=0.2|gs=0.05",
  "sweep|SHAMAN|elemental|dungeon|loss=SpellDamage|set=lo3|ls=0.3|gs=0.03",
  "sweep|SHAMAN|elemental|dungeon|loss=SpellDamage|set=lo3|ls=0.3|gs=0.05",
  "sweep|SHAMAN|elemental|dungeon|loss=SpellDamage|set=lo3|ls=0.3|gs=0.08",
  "sweep|SHAMAN|elemental|dungeon|loss=SpellDamage|set=lo4|ls=0.12|gs=0.03",
  "sweep|SHAMAN|elemental|dungeon|loss=SpellDamage|set=lo4|ls=0.16|gs=0.03",
  "sweep|SHAMAN|elemental|dungeon|loss=SpellDamage|set=lo4|ls=0.16|gs=0.05",
  "sweep|SHAMAN|elemental|dungeon|loss=SpellDamage|set=lo4|ls=0.2|gs=0.03",
  "sweep|SHAMAN|elemental|dungeon|loss=SpellDamage|set=lo4|ls=0.2|gs=0.05",
  "sweep|SHAMAN|elemental|dungeon|loss=SpellDamage|set=lo4|ls=0.3|gs=0.03",
  "sweep|SHAMAN|elemental|dungeon|loss=SpellDamage|set=lo4|ls=0.3|gs=0.05",
  "sweep|SHAMAN|elemental|dungeon|loss=SpellDamage|set=lo4|ls=0.3|gs=0.08",
  "sweep|SHAMAN|elemental|leveling|loss=NaturePower|set=hi2|ls=0.12|gs=0.03",
  "sweep|SHAMAN|elemental|leveling|loss=NaturePower|set=hi2|ls=0.12|gs=0.05",
  "sweep|SHAMAN|elemental|leveling|loss=NaturePower|set=hi2|ls=0.12|gs=0.08",
  "sweep|SHAMAN|elemental|leveling|loss=NaturePower|set=hi2|ls=0.16|gs=0.03",
  "sweep|SHAMAN|elemental|leveling|loss=NaturePower|set=hi2|ls=0.16|gs=0.05",
  "sweep|SHAMAN|elemental|leveling|loss=NaturePower|set=hi2|ls=0.16|gs=0.08",
  "sweep|SHAMAN|elemental|leveling|loss=NaturePower|set=hi2|ls=0.2|gs=0.03",
  "sweep|SHAMAN|elemental|leveling|loss=NaturePower|set=hi2|ls=0.2|gs=0.05",
  "sweep|SHAMAN|elemental|leveling|loss=NaturePower|set=hi2|ls=0.2|gs=0.08",
  "sweep|SHAMAN|elemental|leveling|loss=NaturePower|set=hi3|ls=0.12|gs=0.03",
  "sweep|SHAMAN|elemental|leveling|loss=NaturePower|set=hi3|ls=0.12|gs=0.05",
  "sweep|SHAMAN|elemental|leveling|loss=NaturePower|set=hi3|ls=0.16|gs=0.03",
  "sweep|SHAMAN|elemental|leveling|loss=NaturePower|set=hi3|ls=0.16|gs=0.05",
  "sweep|SHAMAN|elemental|leveling|loss=NaturePower|set=hi3|ls=0.2|gs=0.03",
  "sweep|SHAMAN|elemental|leveling|loss=NaturePower|set=hi3|ls=0.2|gs=0.05",
  "sweep|SHAMAN|elemental|leveling|loss=NaturePower|set=hi3|ls=0.2|gs=0.08",
  "sweep|SHAMAN|elemental|leveling|loss=NaturePower|set=hi4|ls=0.12|gs=0.03",
  "sweep|SHAMAN|elemental|leveling|loss=NaturePower|set=hi4|ls=0.16|gs=0.03",
  "sweep|SHAMAN|elemental|leveling|loss=NaturePower|set=hi4|ls=0.16|gs=0.05",
  "sweep|SHAMAN|elemental|leveling|loss=NaturePower|set=hi4|ls=0.2|gs=0.03",
  "sweep|SHAMAN|elemental|leveling|loss=NaturePower|set=hi4|ls=0.2|gs=0.05",
  "sweep|SHAMAN|enhancement|dungeon|loss=FirePower|set=hi2|ls=0.12|gs=0.03",
  "sweep|SHAMAN|enhancement|dungeon|loss=FirePower|set=hi2|ls=0.16|gs=0.03",
  "sweep|SHAMAN|enhancement|dungeon|loss=FirePower|set=hi2|ls=0.16|gs=0.05",
  "sweep|SHAMAN|enhancement|dungeon|loss=FirePower|set=hi2|ls=0.2|gs=0.03",
  "sweep|SHAMAN|enhancement|dungeon|loss=FirePower|set=hi2|ls=0.2|gs=0.05",
  "sweep|SHAMAN|enhancement|dungeon|loss=FirePower|set=hi2|ls=0.3|gs=0.03",
  "sweep|SHAMAN|enhancement|dungeon|loss=FirePower|set=hi2|ls=0.3|gs=0.05",
  "sweep|SHAMAN|enhancement|dungeon|loss=FirePower|set=hi2|ls=0.3|gs=0.08",
  "sweep|SHAMAN|enhancement|dungeon|loss=FirePower|set=hi3|ls=0.12|gs=0.03",
  "sweep|SHAMAN|enhancement|dungeon|loss=FirePower|set=hi3|ls=0.16|gs=0.03",
  "sweep|SHAMAN|enhancement|dungeon|loss=FirePower|set=hi3|ls=0.16|gs=0.05",
  "sweep|SHAMAN|enhancement|dungeon|loss=FirePower|set=hi3|ls=0.2|gs=0.03",
  "sweep|SHAMAN|enhancement|dungeon|loss=FirePower|set=hi3|ls=0.2|gs=0.05",
  "sweep|SHAMAN|enhancement|dungeon|loss=FirePower|set=hi3|ls=0.3|gs=0.03",
  "sweep|SHAMAN|enhancement|dungeon|loss=FirePower|set=hi3|ls=0.3|gs=0.05",
  "sweep|SHAMAN|enhancement|dungeon|loss=FirePower|set=hi3|ls=0.3|gs=0.08",
  "sweep|SHAMAN|enhancement|dungeon|loss=FirePower|set=hi4|ls=0.12|gs=0.03",
  "sweep|SHAMAN|enhancement|dungeon|loss=FirePower|set=hi4|ls=0.16|gs=0.03",
  "sweep|SHAMAN|enhancement|dungeon|loss=FirePower|set=hi4|ls=0.16|gs=0.05",
  "sweep|SHAMAN|enhancement|dungeon|loss=FirePower|set=hi4|ls=0.2|gs=0.03",
  "sweep|SHAMAN|enhancement|dungeon|loss=FirePower|set=hi4|ls=0.2|gs=0.05",
  "sweep|SHAMAN|enhancement|dungeon|loss=FirePower|set=hi4|ls=0.3|gs=0.03",
  "sweep|SHAMAN|enhancement|dungeon|loss=FirePower|set=hi4|ls=0.3|gs=0.05",
  "sweep|SHAMAN|enhancement|dungeon|loss=FirePower|set=hi4|ls=0.3|gs=0.08",
  "sweep|SHAMAN|enhancement|dungeon|loss=NaturePower|set=hi2|ls=0.12|gs=0.03",
  "sweep|SHAMAN|enhancement|dungeon|loss=NaturePower|set=hi2|ls=0.16|gs=0.03",
  "sweep|SHAMAN|enhancement|dungeon|loss=NaturePower|set=hi2|ls=0.16|gs=0.05",
  "sweep|SHAMAN|enhancement|dungeon|loss=NaturePower|set=hi2|ls=0.2|gs=0.03",
  "sweep|SHAMAN|enhancement|dungeon|loss=NaturePower|set=hi2|ls=0.2|gs=0.05",
  "sweep|SHAMAN|enhancement|dungeon|loss=NaturePower|set=hi2|ls=0.3|gs=0.03",
  "sweep|SHAMAN|enhancement|dungeon|loss=NaturePower|set=hi2|ls=0.3|gs=0.05",
  "sweep|SHAMAN|enhancement|dungeon|loss=NaturePower|set=hi2|ls=0.3|gs=0.08",
  "sweep|SHAMAN|enhancement|dungeon|loss=NaturePower|set=hi3|ls=0.12|gs=0.03",
  "sweep|SHAMAN|enhancement|dungeon|loss=NaturePower|set=hi3|ls=0.16|gs=0.03",
  "sweep|SHAMAN|enhancement|dungeon|loss=NaturePower|set=hi3|ls=0.16|gs=0.05",
  "sweep|SHAMAN|enhancement|dungeon|loss=NaturePower|set=hi3|ls=0.2|gs=0.03",
  "sweep|SHAMAN|enhancement|dungeon|loss=NaturePower|set=hi3|ls=0.2|gs=0.05",
  "sweep|SHAMAN|enhancement|dungeon|loss=NaturePower|set=hi3|ls=0.3|gs=0.03",
  "sweep|SHAMAN|enhancement|dungeon|loss=NaturePower|set=hi3|ls=0.3|gs=0.05",
  "sweep|SHAMAN|enhancement|dungeon|loss=NaturePower|set=hi3|ls=0.3|gs=0.08",
  "sweep|SHAMAN|enhancement|dungeon|loss=NaturePower|set=hi4|ls=0.12|gs=0.03",
  "sweep|SHAMAN|enhancement|dungeon|loss=NaturePower|set=hi4|ls=0.16|gs=0.03",
  "sweep|SHAMAN|enhancement|dungeon|loss=NaturePower|set=hi4|ls=0.16|gs=0.05",
  "sweep|SHAMAN|enhancement|dungeon|loss=NaturePower|set=hi4|ls=0.2|gs=0.03",
  "sweep|SHAMAN|enhancement|dungeon|loss=NaturePower|set=hi4|ls=0.2|gs=0.05",
  "sweep|SHAMAN|enhancement|dungeon|loss=NaturePower|set=hi4|ls=0.3|gs=0.03",
  "sweep|SHAMAN|enhancement|dungeon|loss=NaturePower|set=hi4|ls=0.3|gs=0.05",
  "sweep|SHAMAN|enhancement|dungeon|loss=NaturePower|set=hi4|ls=0.3|gs=0.08",
  "sweep|SHAMAN|enhancement|dungeon|loss=SpellDamage|set=hi2|ls=0.12|gs=0.03",
  "sweep|SHAMAN|enhancement|dungeon|loss=SpellDamage|set=hi2|ls=0.16|gs=0.03",
  "sweep|SHAMAN|enhancement|dungeon|loss=SpellDamage|set=hi2|ls=0.16|gs=0.05",
  "sweep|SHAMAN|enhancement|dungeon|loss=SpellDamage|set=hi2|ls=0.2|gs=0.03",
  "sweep|SHAMAN|enhancement|dungeon|loss=SpellDamage|set=hi2|ls=0.2|gs=0.05",
  "sweep|SHAMAN|enhancement|dungeon|loss=SpellDamage|set=hi2|ls=0.3|gs=0.03",
  "sweep|SHAMAN|enhancement|dungeon|loss=SpellDamage|set=hi2|ls=0.3|gs=0.05",
  "sweep|SHAMAN|enhancement|dungeon|loss=SpellDamage|set=hi2|ls=0.3|gs=0.08",
  "sweep|SHAMAN|enhancement|dungeon|loss=SpellDamage|set=hi3|ls=0.12|gs=0.03",
  "sweep|SHAMAN|enhancement|dungeon|loss=SpellDamage|set=hi3|ls=0.16|gs=0.03",
  "sweep|SHAMAN|enhancement|dungeon|loss=SpellDamage|set=hi3|ls=0.16|gs=0.05",
  "sweep|SHAMAN|enhancement|dungeon|loss=SpellDamage|set=hi3|ls=0.2|gs=0.03",
  "sweep|SHAMAN|enhancement|dungeon|loss=SpellDamage|set=hi3|ls=0.2|gs=0.05",
  "sweep|SHAMAN|enhancement|dungeon|loss=SpellDamage|set=hi3|ls=0.3|gs=0.03",
  "sweep|SHAMAN|enhancement|dungeon|loss=SpellDamage|set=hi3|ls=0.3|gs=0.05",
  "sweep|SHAMAN|enhancement|dungeon|loss=SpellDamage|set=hi3|ls=0.3|gs=0.08",
  "sweep|SHAMAN|enhancement|dungeon|loss=SpellDamage|set=hi4|ls=0.12|gs=0.03",
  "sweep|SHAMAN|enhancement|dungeon|loss=SpellDamage|set=hi4|ls=0.16|gs=0.03",
  "sweep|SHAMAN|enhancement|dungeon|loss=SpellDamage|set=hi4|ls=0.16|gs=0.05",
  "sweep|SHAMAN|enhancement|dungeon|loss=SpellDamage|set=hi4|ls=0.2|gs=0.03",
  "sweep|SHAMAN|enhancement|dungeon|loss=SpellDamage|set=hi4|ls=0.2|gs=0.05",
  "sweep|SHAMAN|enhancement|dungeon|loss=SpellDamage|set=hi4|ls=0.3|gs=0.03",
  "sweep|SHAMAN|enhancement|dungeon|loss=SpellDamage|set=hi4|ls=0.3|gs=0.05",
  "sweep|SHAMAN|enhancement|dungeon|loss=SpellDamage|set=hi4|ls=0.3|gs=0.08",
  "sweep|SHAMAN|enhancement|leveling|loss=SpellDamage|set=hi2|ls=0.12|gs=0.03",
  "sweep|SHAMAN|enhancement|leveling|loss=SpellDamage|set=hi2|ls=0.12|gs=0.05",
  "sweep|SHAMAN|enhancement|leveling|loss=SpellDamage|set=hi2|ls=0.12|gs=0.08",
  "sweep|SHAMAN|enhancement|leveling|loss=SpellDamage|set=hi2|ls=0.16|gs=0.03",
  "sweep|SHAMAN|enhancement|leveling|loss=SpellDamage|set=hi2|ls=0.16|gs=0.05",
  "sweep|SHAMAN|enhancement|leveling|loss=SpellDamage|set=hi2|ls=0.16|gs=0.08",
  "sweep|SHAMAN|enhancement|leveling|loss=SpellDamage|set=hi2|ls=0.2|gs=0.03",
  "sweep|SHAMAN|enhancement|leveling|loss=SpellDamage|set=hi2|ls=0.2|gs=0.05",
  "sweep|SHAMAN|enhancement|leveling|loss=SpellDamage|set=hi2|ls=0.2|gs=0.08",
  "sweep|SHAMAN|enhancement|leveling|loss=SpellDamage|set=hi3|ls=0.12|gs=0.03",
  "sweep|SHAMAN|enhancement|leveling|loss=SpellDamage|set=hi3|ls=0.12|gs=0.05",
  "sweep|SHAMAN|enhancement|leveling|loss=SpellDamage|set=hi3|ls=0.16|gs=0.03",
  "sweep|SHAMAN|enhancement|leveling|loss=SpellDamage|set=hi3|ls=0.16|gs=0.05",
  "sweep|SHAMAN|enhancement|leveling|loss=SpellDamage|set=hi3|ls=0.2|gs=0.03",
  "sweep|SHAMAN|enhancement|leveling|loss=SpellDamage|set=hi3|ls=0.2|gs=0.05",
  "sweep|SHAMAN|enhancement|leveling|loss=SpellDamage|set=hi3|ls=0.2|gs=0.08",
  "sweep|SHAMAN|enhancement|leveling|loss=SpellDamage|set=hi4|ls=0.12|gs=0.03",
  "sweep|SHAMAN|enhancement|leveling|loss=SpellDamage|set=hi4|ls=0.16|gs=0.03",
  "sweep|SHAMAN|enhancement|leveling|loss=SpellDamage|set=hi4|ls=0.16|gs=0.05",
  "sweep|SHAMAN|enhancement|leveling|loss=SpellDamage|set=hi4|ls=0.2|gs=0.03",
  "sweep|SHAMAN|enhancement|leveling|loss=SpellDamage|set=hi4|ls=0.2|gs=0.05",
  "sweep|SHAMAN|resto|dungeon|loss=MP5|set=hi2|ls=0.12|gs=0.03",
  "sweep|SHAMAN|resto|dungeon|loss=MP5|set=hi2|ls=0.12|gs=0.05",
  "sweep|SHAMAN|resto|dungeon|loss=MP5|set=hi2|ls=0.12|gs=0.08",
  "sweep|SHAMAN|resto|dungeon|loss=MP5|set=hi2|ls=0.16|gs=0.03",
  "sweep|SHAMAN|resto|dungeon|loss=MP5|set=hi2|ls=0.16|gs=0.05",
  "sweep|SHAMAN|resto|dungeon|loss=MP5|set=hi2|ls=0.16|gs=0.08",
  "sweep|SHAMAN|resto|dungeon|loss=MP5|set=hi3|ls=0.12|gs=0.03",
  "sweep|SHAMAN|resto|dungeon|loss=MP5|set=hi3|ls=0.12|gs=0.05",
  "sweep|SHAMAN|resto|dungeon|loss=MP5|set=hi3|ls=0.16|gs=0.03",
  "sweep|SHAMAN|resto|dungeon|loss=MP5|set=hi3|ls=0.16|gs=0.05",
  "sweep|SHAMAN|resto|dungeon|loss=MP5|set=hi4|ls=0.12|gs=0.03",
  "sweep|SHAMAN|resto|dungeon|loss=MP5|set=hi4|ls=0.16|gs=0.03",
  "sweep|SHAMAN|resto|dungeon|loss=MP5|set=hi4|ls=0.16|gs=0.05",
  "sweep|WARLOCK|affliction|leveling|loss=Crit|set=hi2|ls=0.08|gs=0.08",
  "sweep|WARLOCK|affliction|leveling|loss=Intellect|set=hi2|ls=0.08|gs=0.08",
  "sweep|WARLOCK|demonology|leveling|loss=Crit|set=hi2|ls=0.08|gs=0.08",
  "sweep|WARLOCK|demonology|leveling|loss=Intellect|set=hi2|ls=0.08|gs=0.08",
  "sweep|WARLOCK|destruction|leveling|loss=Crit|set=hi2|ls=0.08|gs=0.08",
  "sweep|WARLOCK|destruction|leveling|loss=Intellect|set=hi2|ls=0.08|gs=0.08",
  "sweep|WARRIOR|arms|leveling|loss=Crit|set=hi2|ls=0.08|gs=0.08",
  "sweep|WARRIOR|fury|leveling|loss=Crit|set=hi2|ls=0.08|gs=0.08",
  "sweep|WARRIOR|prot_defensive|dungeon|loss=Dodge|set=hi2|ls=0.12|gs=0.03",
  "sweep|WARRIOR|prot_defensive|dungeon|loss=Dodge|set=hi3|ls=0.12|gs=0.03",
  "sweep|WARRIOR|prot_defensive|dungeon|loss=Dodge|set=hi4|ls=0.12|gs=0.03",
  "sweep|WARRIOR|prot_defensive|dungeon|loss=Parry|set=hi3|ls=0.12|gs=0.03",
  "sweep|WARRIOR|prot_defensive|dungeon|loss=Parry|set=hi4|ls=0.12|gs=0.03",
  "sweep|WARRIOR|prot_offensive|dungeon|loss=Dodge|set=lo2|ls=0.12|gs=0.03",
  "sweep|WARRIOR|prot_offensive|dungeon|loss=Dodge|set=lo3|ls=0.12|gs=0.03",
  "sweep|WARRIOR|prot_offensive|dungeon|loss=Dodge|set=lo4|ls=0.12|gs=0.03",
  "sweep|WARRIOR|prot_offensive|dungeon|loss=Parry|set=lo2|ls=0.12|gs=0.03",
  "sweep|WARRIOR|prot_offensive|dungeon|loss=Parry|set=lo3|ls=0.12|gs=0.03",
  "sweep|WARRIOR|prot_offensive|dungeon|loss=Parry|set=lo4|ls=0.12|gs=0.03",
  "sweep|WARRIOR|prot|dungeon|loss=Dodge|set=hi2|ls=0.12|gs=0.03",
  "sweep|WARRIOR|prot|dungeon|loss=Dodge|set=hi3|ls=0.12|gs=0.03",
  "sweep|WARRIOR|prot|dungeon|loss=Dodge|set=hi4|ls=0.12|gs=0.03",
  "sweep|WARRIOR|prot|dungeon|loss=Parry|set=hi3|ls=0.12|gs=0.03",
  "sweep|WARRIOR|prot|dungeon|loss=Parry|set=hi4|ls=0.12|gs=0.03",
}) do FIXTURE[id] = true end

-- THE Dec 2026 POOL-FENCE FLOOR growth (POOL_FENCE_MIN_LOSS tested above the
-- proportional test). A loss at or below the word's minimum is now floored in
-- the small-pool regime too, so it rides out UNMEASURED instead of being
-- re-weighed and demoted by the reverse tier. That is the documented contract
-- ("not counted, and it does not demote"); these 79 pairs are the population it
-- moves, recorded here so any further drift is still caught by name.
for _, id in ipairs({

  "grid|with|MAGE|frost|dungeon|G|full|l1|g1|sd0|o0",
  "grid|with|MAGE|frost|dungeon|G|full|l1|g1|sd0|o6",
  "grid|with|MAGE|frost|dungeon|G|full|l1|g4|sd0|o6",
  "grid|with|MAGE|frost|dungeon|G|full|l2|g1|sd0|o0",
  "grid|with|MAGE|frost|dungeon|G|full|l2|g1|sd0|o6",
  "grid|with|MAGE|frost|dungeon|G|full|l2|g4|sd0|o6",
  "grid|with|MAGE|frost|dungeon|M|full|l1|g1|sd0|o0",
  "grid|with|PRIEST|shadow|dungeon|G|full|l1|g1|sd0|o0",
  "grid|with|PRIEST|shadow|dungeon|G|full|l1|g1|sd0|o6",
  "grid|with|PRIEST|shadow|dungeon|G|full|l1|g4|sd0|o6",
  "grid|with|PRIEST|shadow|dungeon|G|full|l2|g1|sd0|o0",
  "grid|with|PRIEST|shadow|dungeon|G|full|l2|g1|sd0|o6",
  "grid|with|PRIEST|shadow|dungeon|G|full|l2|g4|sd0|o6",
  "grid|with|PRIEST|shadow|dungeon|M|full|l1|g1|sd0|o0",
  "sweep|DRUID|balance|leveling|loss=ArcanePower|set=hi2|ls=0.08|gs=0.03",
  "sweep|DRUID|balance|leveling|loss=ArcanePower|set=hi2|ls=0.08|gs=0.05",
  "sweep|DRUID|balance|leveling|loss=ArcanePower|set=hi3|ls=0.08|gs=0.03",
  "sweep|DRUID|balance|leveling|loss=NaturePower|set=hi2|ls=0.08|gs=0.03",
  "sweep|DRUID|balance|leveling|loss=NaturePower|set=hi2|ls=0.08|gs=0.05",
  "sweep|DRUID|balance|leveling|loss=NaturePower|set=hi3|ls=0.08|gs=0.03",
  "sweep|DRUID|resto|dungeon|loss=Healing|set=hi2|ls=0.08|gs=0.08",
  "sweep|DRUID|resto|dungeon|loss=MP5|set=hi2|ls=0.08|gs=0.03",
  "sweep|DRUID|resto|dungeon|loss=MP5|set=hi2|ls=0.08|gs=0.05",
  "sweep|DRUID|resto|dungeon|loss=MP5|set=hi2|ls=0.08|gs=0.08",
  "sweep|DRUID|resto|dungeon|loss=MP5|set=hi3|ls=0.08|gs=0.03",
  "sweep|PALADIN|prot_defensive|leveling|loss=HolyPower|set=hi2|ls=0.08|gs=0.03",
  "sweep|PALADIN|prot_defensive|leveling|loss=HolyPower|set=hi2|ls=0.08|gs=0.05",
  "sweep|PALADIN|prot_defensive|leveling|loss=HolyPower|set=hi3|ls=0.08|gs=0.03",
  "sweep|PALADIN|prot_defensive|leveling|loss=SpellDamage|set=hi2|ls=0.08|gs=0.03",
  "sweep|PALADIN|prot_defensive|leveling|loss=SpellDamage|set=hi2|ls=0.08|gs=0.05",
  "sweep|PALADIN|prot_defensive|leveling|loss=SpellDamage|set=hi3|ls=0.08|gs=0.03",
  "sweep|PALADIN|prot_offensive|leveling|loss=HolyPower|set=hi2|ls=0.08|gs=0.03",
  "sweep|PALADIN|prot_offensive|leveling|loss=HolyPower|set=hi2|ls=0.08|gs=0.05",
  "sweep|PALADIN|prot_offensive|leveling|loss=HolyPower|set=hi3|ls=0.08|gs=0.03",
  "sweep|PALADIN|prot_offensive|leveling|loss=SpellDamage|set=hi2|ls=0.08|gs=0.03",
  "sweep|PALADIN|prot_offensive|leveling|loss=SpellDamage|set=hi2|ls=0.08|gs=0.05",
  "sweep|PALADIN|prot_offensive|leveling|loss=SpellDamage|set=hi3|ls=0.08|gs=0.03",
  "sweep|PALADIN|prot|leveling|loss=HolyPower|set=hi2|ls=0.08|gs=0.03",
  "sweep|PALADIN|prot|leveling|loss=HolyPower|set=hi2|ls=0.08|gs=0.05",
  "sweep|PALADIN|prot|leveling|loss=HolyPower|set=hi3|ls=0.08|gs=0.03",
  "sweep|PALADIN|prot|leveling|loss=SpellDamage|set=hi2|ls=0.08|gs=0.03",
  "sweep|PALADIN|prot|leveling|loss=SpellDamage|set=hi2|ls=0.08|gs=0.05",
  "sweep|PALADIN|prot|leveling|loss=SpellDamage|set=hi3|ls=0.08|gs=0.03",
  "sweep|PALADIN|ret|leveling|loss=HolyPower|set=hi2|ls=0.08|gs=0.03",
  "sweep|PALADIN|ret|leveling|loss=HolyPower|set=hi2|ls=0.08|gs=0.05",
  "sweep|PALADIN|ret|leveling|loss=HolyPower|set=hi3|ls=0.08|gs=0.03",
  "sweep|PALADIN|ret|leveling|loss=SpellDamage|set=hi2|ls=0.08|gs=0.03",
  "sweep|PALADIN|ret|leveling|loss=SpellDamage|set=hi2|ls=0.08|gs=0.05",
  "sweep|PALADIN|ret|leveling|loss=SpellDamage|set=hi3|ls=0.08|gs=0.03",
  "sweep|PRIEST|holy|dungeon|loss=MP5|set=hi2|ls=0.08|gs=0.03",
  "sweep|PRIEST|holy|dungeon|loss=MP5|set=hi2|ls=0.08|gs=0.05",
  "sweep|PRIEST|holy|dungeon|loss=MP5|set=hi2|ls=0.08|gs=0.08",
  "sweep|PRIEST|holy|dungeon|loss=MP5|set=hi3|ls=0.08|gs=0.03",
  "sweep|SHAMAN|elemental|leveling|loss=NaturePower|set=hi2|ls=0.08|gs=0.03",
  "sweep|SHAMAN|elemental|leveling|loss=NaturePower|set=hi2|ls=0.08|gs=0.05",
  "sweep|SHAMAN|elemental|leveling|loss=NaturePower|set=hi3|ls=0.08|gs=0.03",
  "sweep|SHAMAN|enhancement|leveling|loss=SpellDamage|set=hi2|ls=0.08|gs=0.03",
  "sweep|SHAMAN|enhancement|leveling|loss=SpellDamage|set=hi2|ls=0.08|gs=0.05",
  "sweep|SHAMAN|enhancement|leveling|loss=SpellDamage|set=hi3|ls=0.08|gs=0.03",
  "sweep|SHAMAN|resto|dungeon|loss=Healing|set=hi2|ls=0.08|gs=0.08",
  "sweep|SHAMAN|resto|dungeon|loss=MP5|set=hi2|ls=0.08|gs=0.03",
  "sweep|SHAMAN|resto|dungeon|loss=MP5|set=hi2|ls=0.08|gs=0.05",
  "sweep|SHAMAN|resto|dungeon|loss=MP5|set=hi2|ls=0.08|gs=0.08",
  "sweep|SHAMAN|resto|dungeon|loss=MP5|set=hi3|ls=0.08|gs=0.03",
}) do FIXTURE[id] = true end

-- ── corpus accounting ──
local sharedBothUp = {}   -- set of case ids, both directions Upgrade at shared totals
local pdBothUpCount = { grid = 0, sweep = 0 }
local pdCollisionCount = 0
local pdShapeBad = 0
local classACount = 0
local caseCount = { grid = 0, sweep = 0 }

local function shiftedPool(pool, cand, eq)
  if type(pool) ~= "table" then return pool end
  local out = {}
  for w, v in pairs(pool) do
    out[w] = v + ((tonumber(cand[w]) or 0) - (tonumber(eq[w]) or 0))
  end
  return out
end

local function runCase(corpus, id, cand, eq, spec, prof, pool)
  caseCount[corpus] = caseCount[corpus] + 1
  local vf, _, df = V.orderVerdict(cand, eq, spec, nil, prof, nil, pool)
  local vr, _, dr = V.orderVerdict(eq, cand, spec, nil, prof, nil, pool)
  local vr2, _, dr2 = V.orderVerdict(eq, cand, spec, nil, prof, nil,
    shiftedPool(pool, cand, eq))
  -- decided-by property, every evaluation
  if vf == "UPGRADE" and deciderNamesLoss(df, cand, eq, prof) then
    classACount = classACount + 1
  end
  if vr == "UPGRADE" and deciderNamesLoss(dr, eq, cand, prof) then
    classACount = classACount + 1
  end
  if vr2 == "UPGRADE" and deciderNamesLoss(dr2, eq, cand, prof) then
    classACount = classACount + 1
  end
  -- antisymmetry at shared totals
  if vf == "UPGRADE" and vr == "UPGRADE" then
    sharedBothUp[corpus .. "|" .. id] = true
  end
  -- antisymmetry at per-direction totals
  if vf == "UPGRADE" and vr2 == "UPGRADE" then
    pdBothUpCount[corpus] = pdBothUpCount[corpus] + 1
    local fLift = type(df) == "table" and df.reverseTierLifted ~= nil
    local rLift = type(dr2) == "table" and dr2.reverseTierLifted ~= nil
    local fMirror = type(df) == "table" and df.mirrorUpgraded ~= nil
    local rMirror = type(dr2) == "table" and dr2.mirrorUpgraded ~= nil
    if (fLift and rMirror) or (rLift and fMirror) then
      pdCollisionCount = pdCollisionCount + 1
    end
    if not ((fMirror and not rMirror and not fLift and not rLift)
      or (rMirror and not fMirror and not fLift and not rLift)) then
      pdShapeBad = pdShapeBad + 1
    end
  end
end

-- ═══════════════════════════════════════════════════════════════════
-- THE GRID (the doctrine corpus construction, as the analyses run it)
-- ═══════════════════════════════════════════════════════════════════
do
  local contexts = { { "leveling", 39 }, { "dungeon", 60 } }
  local losses = { 1, 2, 5, 10, 20, 30 }
  local gains = { 1, 4, 10, 30 }
  local others = { 0, 6, 18 }
  local BASEPOOL = { Strength = 150, Agility = 120, Stamina = 130,
    Intellect = 114, Spirit = 105, Armor = 2000, BonusArmor = 400,
    Healing = 100, SpellDamage = 30, Defense = 350,
    Crit = 140, MP5 = 40, Hit = 100, Haste = 100, ExpertiseRating = 100,
    AttackPower = 400, Block = 100, Dodge = 100, Parry = 100 }
  for _, sdmode in ipairs({ "with", "without" }) do
    for class, roles in pairs(V.WEIGHTS) do
      for key in pairs(roles) do
        for _, cx in ipairs(contexts) do
          local spec = { class = class, weightsKey = key, level = cx[2], context = cx[1] }
          local prof = V.profileFor(spec)
          local dom = prof and V.profileDominance(prof, cx[2]) or nil
          if dom then
            local D, L, L2 = nil, nil, nil
            for w, dominated in pairs(dom) do
              D = w
              L = dominated and dominated[1] or nil
              L2 = dominated and dominated[2] or nil
              break
            end
            if D and L then
              for _, orient in ipairs({ "M", "G" }) do
                for _, poolVar in ipairs({ "full", "nodom", "none" }) do
                  for _, l in ipairs(losses) do
                    for _, g in ipairs(gains) do
                      for _, sd in ipairs({ 0, 1 }) do
                        for _, o in ipairs(others) do
                          if o == 0 or (L2 ~= nil and L2 ~= "SpellDamage") then
                            local pool = nil
                            if poolVar ~= "none" then
                              pool = {}
                              for k, v in pairs(BASEPOOL) do pool[k] = v end
                              if sdmode == "without" then pool.SpellDamage = nil end
                              if poolVar == "nodom" then pool[D] = nil end
                            end
                            local cand, eq
                            if orient == "M" then
                              cand = { [D] = 50, [L] = 40 + g }
                              eq = { [D] = 50 + l, [L] = 40 }
                            else
                              cand = { [D] = 50 + g, [L] = 40 }
                              eq = { [D] = 50, [L] = 40 + l }
                            end
                            if o > 0 then
                              cand[L2] = 30
                              eq[L2] = 30 + o
                            end
                            if sd == 1 then
                              cand.SpellDamage = (cand.SpellDamage or 0) + 5
                              eq.SpellDamage = (eq.SpellDamage or 0) + 25
                              cand.WeaponDps = 10.0
                              eq.WeaponDps = 16.0
                            end
                            local caseId = table.concat({ sdmode, class, key, cx[1],
                              orient, poolVar, "l" .. l, "g" .. g, "sd" .. sd, "o" .. o }, "|")
                            runCase("grid", caseId, cand, eq, spec, prof, pool)
                          end
                        end
                      end
                    end
                  end
                end
              end
            end
          end
        end
      end
    end
  end
end

-- ═══════════════════════════════════════════════════════════════════
-- THE OFF-GRID SWEEP (the synthetic multi-gain construction, the
-- adversarial families, and the Jailer control)
-- ═══════════════════════════════════════════════════════════════════
local NUMW = _G.StatForge and _G.StatForge.Weights or {}
local NUMKEY = {
  DRUID   = { balance = "damager", resto = "spell", feral_cat = "melee",
    feral_bear = "tank", feral_bear_offensive = "tank" },
  HUNTER  = { beast_mastery = "melee", marksmanship = "melee", survival = "melee" },
  MAGE    = { arcane = "spell", fire = "spell", frost = "spell" },
  PALADIN = { holy = "spell", ret = "melee", prot = "tank",
    prot_defensive = "tank", prot_offensive = "tank" },
  PRIEST  = { disc = "healer", holy = "healer", shadow = "spell" },
  ROGUE   = { assassination = "melee", combat = "melee", subtlety = "melee" },
  SHAMAN  = { elemental = "spell", enhancement = "melee", resto = "healer" },
  WARLOCK = { affliction = "spell", demonology = "spell", destruction = "spell" },
  WARRIOR = { arms = "melee", fury = "melee", prot = "tank",
    prot_defensive = "tank", prot_offensive = "tank" },
}
local function weightOf(profileKey, class, word)
  local nk = NUMKEY[class] and NUMKEY[class][profileKey] or nil
  local tab = nk and NUMW[class] and NUMW[class][nk] or nil
  if type(tab) ~= "table" then return 0 end
  local k = WKEY[word]
  if k == nil then return 0 end
  return tonumber(tab[k]) or 0
end
do
  local POOL = { Strength = 150, Agility = 120, Stamina = 130,
    Intellect = 114, Spirit = 105, Armor = 2000,
    Healing = 100, SpellDamage = 30, Defense = 350,
    Crit = 140, MP5 = 40, Hit = 100, Haste = 100, ExpertiseRating = 100,
    AttackPower = 400, Block = 100, Dodge = 100, Parry = 100,
    SpellPower = 100, HolyPower = 30, FirePower = 30, FrostPower = 30,
    ShadowPower = 30, NaturePower = 30, ArcanePower = 30,
    BlockChance = 100, Expertise = 100, WeaponSkill = 100,
    SpellPenetration = 100, RangedAttackPower = 400,
    FeralAttackPower = 400, BonusArmor = 400, HP5 = 20, WeaponDps = 25 }
  local function tierWords(profile)
    local words, seen = {}, {}
    for _, tier in ipairs(profile.tiers or {}) do
      for _, w in ipairs(type(tier) == "table" and tier.stats or {}) do
        if not seen[w] then seen[w] = true; words[#words + 1] = w end
      end
    end
    return words
  end
  local LOSS_SHARES = { 0.08, 0.12, 0.16, 0.20, 0.30 }
  local GAIN_SHARES = { 0.03, 0.05, 0.08 }
  local CONTEXTS = { { "leveling", 39 }, { "dungeon", 60 } }
  local classKeys = {}
  for class, roles in pairs(V.WEIGHTS) do
    for key in pairs(roles) do classKeys[#classKeys + 1] = { class, key } end
  end
  table.sort(classKeys, function(a, b)
    if a[1] ~= b[1] then return a[1] < b[1] end
    return a[2] < b[2]
  end)
  for _, ck in ipairs(classKeys) do
    local class, key = ck[1], ck[2]
    for _, cx in ipairs(CONTEXTS) do
      local spec = { class = class, weightsKey = key, level = cx[2], context = cx[1] }
      local prof = V.profileFor(spec)
      local dom = prof and V.profileDominance(prof, cx[2]) or nil
      if prof and dom then
        local words = tierWords(prof)
        local pos = {}
        for i, w in ipairs(words) do pos[w] = i end
        for _, lw in ipairs(words) do
          local othersW = {}
          for _, w in ipairs(words) do
            if w ~= lw then othersW[#othersW + 1] = w end
          end
          for _, k in ipairs({ 2, 3, 4 }) do
            if #othersW >= k then
              local byHi, byLo = {}, {}
              for _, w in ipairs(othersW) do
                byHi[#byHi + 1] = w; byLo[#byLo + 1] = w
              end
              table.sort(byHi, function(a, b)
                local wa, wb = weightOf(key, class, a) or 0, weightOf(key, class, b) or 0
                if wa ~= wb then return wa > wb end
                return pos[a] < pos[b]
              end)
              table.sort(byLo, function(a, b)
                local wa, wb = weightOf(key, class, a) or 0, weightOf(key, class, b) or 0
                if wa ~= wb then return wa < wb end
                return pos[a] < pos[b]
              end)
              local sets, seenSet = {}, {}
              for _, cand2 in ipairs({ { "hi", byHi }, { "lo", byLo } }) do
                local gset = {}
                for i = 1, k do gset[#gset + 1] = cand2[2][i] end
                local idParts = {}
                for _, w in ipairs(gset) do idParts[#idParts + 1] = w end
                table.sort(idParts)
                local sid2 = table.concat(idParts, ",")
                if not seenSet[sid2] then
                  seenSet[sid2] = true
                  sets[#sets + 1] = { kind = cand2[1], gains = gset }
                end
              end
              for _, set in ipairs(sets) do
                for _, ls in ipairs(LOSS_SHARES) do
                  for _, gs in ipairs(GAIN_SHARES) do
                    local cand, eq = {}, {}
                    cand[lw] = 50; eq[lw] = 50 + ls * POOL[lw]
                    for _, g in ipairs(set.gains) do
                      cand[g] = 50 + gs * POOL[g]; eq[g] = 50
                    end
                    local caseId = table.concat({ class, key, cx[1],
                      "loss=" .. lw, "set=" .. set.kind .. k,
                      "ls=" .. ls, "gs=" .. gs }, "|")
                    runCase("sweep", caseId, cand, eq, spec, prof, POOL)
                  end
                end
              end
            end
          end
        end
      end
    end
  end
  local ADV = {
    { "MAGE", "fire", "Intellect", { 0.15, 0.20 }, { "Stamina", "Armor", "Spirit" } },
    { "PRIEST", "holy", "Intellect", { 0.15, 0.20 }, { "Stamina", "Armor", "Spirit" } },
    { "PALADIN", "holy", "Intellect", { 0.15, 0.20 }, { "Stamina", "Armor", "Spirit" } },
    { "DRUID", "resto", "Intellect", { 0.15, 0.20 }, { "Stamina", "Armor", "Spirit" } },
    { "WARRIOR", "arms", "Strength", { 0.15 }, { "Stamina", "Armor", "Agility" } },
    { "HUNTER", "marksmanship", "Agility", { 0.15 }, { "Stamina", "Intellect", "Armor" } },
    { "PALADIN", "prot", "SpellPower", { 0.15 }, { "Stamina", "Armor", "BlockChance" } },
  }
  for _, a in ipairs(ADV) do
    for _, cx in ipairs(CONTEXTS) do
      local spec = { class = a[1], weightsKey = a[2], level = cx[2], context = cx[1] }
      local prof = V.profileFor(spec)
      for _, ls in ipairs(a[4]) do
        for _, gs in ipairs(GAIN_SHARES) do
          local cand, eq = {}, {}
          cand[a[3]] = 50; eq[a[3]] = 50 + ls * POOL[a[3]]
          for _, g in ipairs(a[5]) do
            cand[g] = 50 + gs * POOL[g]; eq[g] = 50
          end
          runCase("sweep", "ADV|" .. a[1] .. "." .. a[2] .. "|" .. cx[1]
            .. "|loss=" .. a[3] .. "|ls=" .. ls .. "|gs=" .. gs,
            cand, eq, spec, prof, POOL)
        end
      end
    end
  end
  _G.UnitLevel = function() return 41 end
  local JPOOL = { Strength = 108, Agility = 45, Stamina = 140, Intellect = 89,
    Spirit = 83, Armor = 955, Defense = 205, Crit = 90, MP5 = 20, Hit = 40,
    AttackPower = 300, Healing = 92, SpellDamage = 43 }
  local JSPEC = { class = "PALADIN", weightsKey = "prot", level = 41,
    clientRole = "TANK", context = "dungeon" }
  local JPROF = V.profileFor(JSPEC)
  runCase("sweep", "JAILER-CONTROL", { Stamina = 107, Armor = 893, Intellect = 41 },
    { Stamina = 100, Armor = 800, Intellect = 50 }, JSPEC, JPROF, JPOOL)
  _G.UnitLevel = function() return 60 end
end

-- ═══════════════════════════════════════════════════════════════════
-- THE CORPUS ASSERTIONS
-- ═══════════════════════════════════════════════════════════════════
check(caseCount.grid == 109440,
  "grid corpus construction: 109,440 cases (got " .. caseCount.grid .. ")")
check(caseCount.sweep == 61012,
  "sweep corpus construction: 61,012 cases (got " .. caseCount.sweep .. ")")
check(classACount == 0,
  "decided-by property: no Upgrade names a stat the candidate loses "
  .. "(got " .. classACount .. " across the corpora)")

local fixtureSeen = 0
for id in pairs(sharedBothUp) do
  if FIXTURE[id] then fixtureSeen = fixtureSeen + 1 end
  check(FIXTURE[id] == true,
    "shared totals: both-Upgrade pair outside the fixture: " .. id)
end
local fixtureTotal = 0
for _ in pairs(FIXTURE) do fixtureTotal = fixtureTotal + 1 end
check(fixtureTotal == 1007, "the fixture holds 1007 pairs (got " .. fixtureTotal .. ")")
check(fixtureSeen == 1007,
  "shared totals: all 1007 fixture pairs still stand (saw " .. fixtureSeen .. ")")

check(pdCollisionCount == 0,
  "per-direction totals: no mirror x lift both-Upgrade pair (got "
  .. pdCollisionCount .. ")")
check(pdShapeBad == 0,
  "per-direction totals: every both-Upgrade pair is one mirror side "
  .. "against a plain walk side (got " .. pdShapeBad .. " of another shape)")
check(pdBothUpCount.grid == 255,
  "per-direction totals: the grid's walk x mirror population "
  .. "is 255 (got " .. pdBothUpCount.grid .. ")")
check(pdBothUpCount.sweep == 893,
  "per-direction totals: the sweep's walk x mirror population "
  .. "is 893 (got " .. pdBothUpCount.sweep .. ")")

-- ═══════════════════════════════════════════════════════════════════
-- THE NAMED PAIR (Protection (Balanced), L41)
-- ═══════════════════════════════════════════════════════════════════
_G.UnitLevel = function() return 41 end
local CHAIN = { Stamina = 107, Armor = 893, Intellect = 41 }
local SASH = { Stamina = 100, Armor = 800, Intellect = 50 }
local PSPEC = { class = "PALADIN", weightsKey = "prot", role = "spell",
  clientRole = "TANK", level = 41, context = "dungeon" }
local PPROF = V.profileFor(PSPEC)
check(type(PPROF) == "table", "the Protection (Balanced) profile resolves")

-- Snapshot pools (the L41 anchors fixture): the Chain lifts, the Sash
-- never mirror-promotes at this pool, so nothing yields. These are
-- the Dec 8, 2026 ruled reads, restored by the owner's Dec 13, 2026
-- ruling after the Dec 13 package's first cut flipped them (see the
-- header note): ARMOR back at 0.35 and Intellect at the bottom of
-- the Dungeon list put the pair back exactly here.
do
  local JPOOL = { Strength = 108, Agility = 45, Stamina = 140, Intellect = 89,
    Spirit = 83, Armor = 955, Defense = 205, Crit = 90, MP5 = 20, Hit = 40,
    AttackPower = 300, Healing = 92, SpellDamage = 43 }
  local vf, _, df = V.orderVerdict(CHAIN, SASH, PSPEC, nil, PPROF, nil, JPOOL)
  check(vf == "UPGRADE",
    "snapshot: Chain over Sash is an Upgrade (got " .. tostring(vf) .. ")")
  check(type(df) == "table" and df.decidedBy == "Stamina & Armor",
    "snapshot: the Chain is decided by Stamina & Armor (got "
    .. tostring(type(df) == "table" and df.decidedBy or nil) .. ")")
  local vr, _, dr = V.orderVerdict(SASH, CHAIN, PSPEC, nil, PPROF, nil, JPOOL)
  check(vr == "TRADE_OFF",
    "snapshot: Sash over Chain is a Trade-off (got " .. tostring(vr) .. ")")
  check(type(dr) == "table" and dr.mirrorYielded == nil,
    "snapshot: no yield at the snapshot pool — no promotion existed to yield")
end

-- Live-shaped totals (the owner's, from the diagnosis: Chain-equipped
-- Intellect 57, Sash-equipped 66; the Armor totals move with the worn
-- piece, 955 against 1048): the forward direction lifts, and the
-- reverse direction's mirror conversion YIELDS — the Dec 8, 2026
-- ruled reads, restored by the Dec 13, 2026 ruling (see the header
-- note).
do
  local function livePool(intellect, armor)
    return { Strength = 108, Agility = 45, Stamina = 140,
      Intellect = intellect, Spirit = 83, Armor = armor, Defense = 205,
      Crit = 90, MP5 = 20, Hit = 40, AttackPower = 300,
      Healing = 92, SpellDamage = 43 }
  end
  local vf, _, df = V.orderVerdict(CHAIN, SASH, PSPEC, nil, PPROF, nil,
    livePool(66, 955))
  check(vf == "UPGRADE",
    "live totals: Chain over Sash is an Upgrade (got " .. tostring(vf) .. ")")
  check(type(df) == "table" and df.decidedBy == "Stamina & Armor",
    "live totals: the Chain is decided by Stamina & Armor (got "
    .. tostring(type(df) == "table" and df.decidedBy or nil) .. ")")
  check(type(df) == "table" and type(df.reverseTierLifted) == "table",
    "live totals: the Chain's Upgrade is the reverse tier's lift")
  local vr, _, dr = V.orderVerdict(SASH, CHAIN, PSPEC, nil, PPROF, nil,
    livePool(57, 1048))
  check(vr == "TRADE_OFF",
    "live totals: Sash over Chain is a Trade-off, never an Upgrade (got "
    .. tostring(vr) .. ")")
  check(type(dr) == "table" and type(dr.mirrorYielded) == "table",
    "live totals: the Sash's mirror conversion yielded to the lifted "
    .. "negated pair")
  check(not (type(dr) == "table" and dr.decidedBy == "Stamina"
      and vr == "UPGRADE"),
    "live totals: no Upgrade decided by a stat the Sash loses")
end

-- Mud's Crushers: a plain mixed trade, decided by Armor, unchanged.
do
  local JPOOL = { Strength = 108, Agility = 45, Stamina = 140, Intellect = 89,
    Spirit = 83, Armor = 955, Defense = 205, Crit = 90, MP5 = 20, Hit = 40,
    AttackPower = 300, Healing = 92, SpellDamage = 43 }
  local cand = { Armor = 835, Strength = 111, Agility = 40, Intellect = 44 }
  local eq = { Armor = 800, Strength = 100, Agility = 45, Intellect = 50 }
  local v, _, d = V.orderVerdict(cand, eq, PSPEC, nil, PPROF, nil, JPOOL)
  check(v == "TRADE_OFF",
    "Mud's Crushers stays a Trade-off (got " .. tostring(v) .. ")")
  check(type(d) == "table" and d.decidedBy == "Armor",
    "Mud's Crushers is decided by Armor (got "
    .. tostring(type(d) == "table" and d.decidedBy or nil) .. ")")
end

-- The Windchaser rename: the owner's own Dec 3 pair, Holy Paladin.
-- Before this commit the headline named Healing Power — the −2 loss
-- the tier overruled; it now names Intellect, the qualifying gain.
do
  local CUFFS = { Intellect = 9, Armor = 25, Agility = 2 }
  local BRACERS = { Stamina = 4, Spirit = 2, SpellPower = 2, Armor = 19 }
  local POOL = { Healing = 100, Intellect = 134, Stamina = 117, Spirit = 105 }
  for _, ctx in ipairs({ "leveling", "dungeon" }) do
    local s = { class = "PALADIN", weightsKey = "holy", level = 39, context = ctx }
    local v, _, d = V.orderVerdict(CUFFS, BRACERS, s, nil, V.profileFor(s), nil, POOL)
    check(v == "UPGRADE",
      "Windchaser (" .. ctx .. "): the pair is an Upgrade (got "
      .. tostring(v) .. ")")
    check(type(d) == "table" and type(d.mirrorUpgraded) == "table",
      "Windchaser (" .. ctx .. "): the Upgrade is the mirror tier's")
    check(type(d) == "table" and d.decidedBy == "Intellect",
      "Windchaser (" .. ctx .. "): decided by Intellect, the qualifying "
      .. "gain — not Healing Power, the overruled loss (got "
      .. tostring(type(d) == "table" and d.decidedBy or nil) .. ")")
  end
end

if failed > 0 then
  io.stderr:write(("touchstone_mirror_yield_spec: %d check(s) failed\n"):format(failed))
  os.exit(1)
end
print("touchstone_mirror_yield_spec: all checks passed")
