-- touchstone_spellpower_pool_spec.lua — audit S1-03 (Dec 12, 2026):
-- the SpellPower pool fallback existed only in the pool fence.
--
-- THE DEFECT. poolFromTotals never sets a SpellPower key — the
-- snapshot carries one damage read (totals.bonusDamage), folded in
-- as the SpellDamage pool. The pool fence has always fallen back
-- to that pool for a SpellPower loss (on its conditions), but the
-- gain fence, the reverse tier, the mirror fence and the fence
-- extension read pool.SpellPower raw, so a SpellPower gain or loss
-- measured as NOTHING there and was silently skipped. The same
-- pair therefore judged differently depending on which of the two
-- words the item happened to print — Hark's driven pair below is
-- the proof: +57 Stamina against −9 SpellPower / −2 Intellect read
-- UPGRADE, while the identical pair spelled with −9 SpellDamage
-- read TRADE_OFF.
--
-- THE FIX. One shared poolShare(pool, word) helper every fence
-- reads through: SpellPower falls back to the SpellDamage pool
-- when its own pool is absent or empty; every other word reads
-- its own pool, and a word with no pool read stays unmeasured.
-- The pool fence's own conditional gating (shared tier, the pair
-- not losing SpellDamage, the weapon exclusions) is unchanged —
-- its fallback read goes through the same helper.
--
-- Each section drives Verdict.orderVerdict directly (the gain
-- fence spec's seam) with a pair that isolates one fence, and
-- every section's fixed expectation differs from base in exactly
-- the way the finding predicts.
--
-- Run from the repo root:  lua5.1 tests/touchstone_spellpower_pool_spec.lua

local here = (arg and arg[0] or "tests/touchstone_spellpower_pool_spec.lua"):match("^(.*)[/\\][^/\\]*$") or "."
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
check(type(V) == "table", "Verdict loads")

local function verdictP(cand, eq, class, key, ctx, level, pool)
  local s = { class = class, weightsKey = key, level = level, context = ctx }
  return V.orderVerdict(cand, eq, s, nil, V.profileFor(s), nil, pool)
end

local POOL = { Stamina = 600, SpellDamage = 100, Intellect = 50 }

-- ═══════════════════════════════════════════════════════════════════════
-- A. HARK'S PAIR — MOVED BY THE Dec 2026 FLOOR FIXUP. Prot Paladin,
--    Dungeon: +57 Stamina (9.5% of its pool, a small forgiving gain)
--    against −9 of the damage word and −2 Intellect (4% of its pool).
--    The section used to pin the GAIN FENCE converting this pair to a
--    Trade-off by weighing the 9% damage-word loss into the sum.
--    POOL_FENCE_MIN_LOSS is now tested ABOVE the proportional compare,
--    and 9 is below minLoss(SpellPower) = 11 on a 100-point damage
--    pool, so the loss floors and rides out UNMEASURED: there is no
--    counted 9% to sum, and the pair stands as the Upgrade top-stat
--    dominance already made it. That is the floor's own contract — the
--    loss is at or below the word's minimum, so it is not believed
--    against any pool. The section's real invariant survives and is
--    what it asserts below: both spellings read the SAME verdict.
-- ═══════════════════════════════════════════════════════════════════════
do
  local cand = { Stamina = 157 }
  local vSP, rSP, dSP = verdictP(cand, { Stamina = 100, SpellPower = 9, Intellect = 2 },
    "PALADIN", "prot", "dungeon", 60, POOL)
  print(("A. SpellPower spelling: %s — %s"):format(tostring(vSP), tostring(rSP)))
  check(vSP == "UPGRADE", "A. the SpellPower spelling reads UPGRADE "
    .. "(the 9-point loss is below minLoss 11 and floors) (got " .. tostring(vSP) .. ")")
  check(not (type(dSP) == "table" and type(dSP.gainFenced) == "table"),
    "A. no gain fence is recorded — nothing counted the floored loss")

  local vSD, rSD = verdictP(cand, { Stamina = 100, SpellDamage = 9, Intellect = 2 },
    "PALADIN", "prot", "dungeon", 60, POOL)
  print(("A. SpellDamage spelling: %s — %s"):format(tostring(vSD), tostring(rSD)))
  check(vSD == "UPGRADE", "A. the SpellDamage spelling reads UPGRADE "
    .. "(got " .. tostring(vSD) .. ")")
  check(vSP == vSD, "A. the verdict no longer turns on which word "
    .. "the item prints")

  -- The fallback's own limit: with NO damage pool in the snapshot
  -- the SpellPower loss is still unmeasured, and the pair keeps
  -- the unmeasured word's old answer.
  local vNP = verdictP(cand, { Stamina = 100, SpellPower = 9, Intellect = 2 },
    "PALADIN", "prot", "dungeon", 60, { Stamina = 600, Intellect = 50 })
  check(vNP == "UPGRADE", "A. no damage pool: the SpellPower loss "
    .. "stays unmeasured and the pair stands (got " .. tostring(vNP) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════
-- B. THE REVERSE TIER. +30 Stamina (5% of its pool) against −9
--    SpellPower: the tier demotes an Upgrade whose top-stat gain
--    share does not beat the largest priced loss share. Weighed
--    against the damage pool the loss is 9% > 5%, so the Upgrade
--    falls; unmeasured, there was no priced loss and it stood.
-- ═══════════════════════════════════════════════════════════════════════
do
  local v, r, d = verdictP({ Stamina = 130 }, { Stamina = 100, SpellPower = 9 },
    "PALADIN", "prot", "dungeon", 60, POOL)
  print(("B. reverse-tier pair: %s — %s"):format(tostring(v), tostring(r)))
  check(v == "TRADE_OFF", "B. the reverse tier demotes the pair "
    .. "(got " .. tostring(v) .. ")")
  check(type(d) == "table" and d.reverseTiered ~= nil,
    "B. the detail records the reverse tier as the demoter")
  check(type(r) == "string"
      and r:find("doesn't outweigh the −9 Spell Power you'd give up", 1, true) ~= nil,
    "B. the line names the SpellPower loss the gain failed to "
    .. "outweigh (got " .. tostring(r) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════
-- C. THE MIRROR TIER'S OTHER-LOSSES TEST. The mirror fence
--    catches a −10 Stamina loss beside a gain whose share (20%)
--    clears the tier's 3-to-1 bar over the loss's (1.7%); the
--    tier then asks whether the gain's share also beats the
--    pair's OTHER priced losses summed (by the 5/4 margin since
--    Dec 13, 2026). A −9 SpellPower on the pair is such a loss:
--    counted (9%), the gain still clears — 20% > 3×1.7% and
--    > 9% × 5/4 — so the pair stays UPGRADE, but the line must
--    now COUNT it instead of claiming there was nothing else
--    priced given up.
--
--    THE GAIN WORD CHANGED (Dec 13, 2026): this pair originally
--    gained +10 Intellect. Intellect is last on the Prot dungeon
--    list (tier 15 of 15), and the mirror tier's rank gate
--    (Jeremy, Dec 13, 2026) bars a bottom-half gain from carrying
--    a conversion at all — that pair now stops at the gate's
--    Trade-off and is pinned as such in
--    touchstone_mirror_tier_gate_spec (B3). The measurement this
--    section exists to pin — the SpellPower loss counted in the
--    tier's combined sum through the pool fallback — is
--    unchanged; it is exercised here on a +60 Armor gain (tier 5,
--    top half) against a 300 Armor pool, the same 20% share.
-- ═══════════════════════════════════════════════════════════════════════
do
  local CPOOL = { Stamina = 600, SpellDamage = 100, Intellect = 50,
    Armor = 300 }
  local v, r = verdictP({ Stamina = 90, Armor = 60 },
    { Stamina = 100, SpellPower = 9 }, "PALADIN", "prot", "dungeon", 60, CPOOL)
  print(("C. mirror tier pair: %s — %s"):format(tostring(v), tostring(r)))
  check(v == "UPGRADE", "C. the pair still converts (got " .. tostring(v) .. ")")
  check(type(r) == "string"
      and r:find("the 9% the Spell Power you'd give up adds up to", 1, true) ~= nil,
    "C. the line counts the SpellPower loss among the other "
    .. "losses the gain had to beat (got " .. tostring(r) .. ")")
  check(type(r) == "string"
      and r:find("with nothing else priced given up", 1, true) == nil,
    "C. the line no longer claims nothing else was given up")
end

-- ═══════════════════════════════════════════════════════════════════════
-- D. THE FENCE EXTENSION. A plain-walk Downgrade whose deciding
--    loss is −9 SpellPower, with a priced +5 Agility beside it.
--    The extension converts only when EVERY priced loss is
--    measured and within a tenth of its pool; unmeasured, the
--    SpellPower loss blocked it outright (fail-closed) and the
--    pair stayed a Downgrade. Measured at 9% of the damage pool,
--    the extension converts it to a Trade-off.
-- ═══════════════════════════════════════════════════════════════════════
do
  local pool = { Stamina = 600, SpellDamage = 100, Intellect = 50, Agility = 120 }
  local v, r, d = verdictP({ Stamina = 100, Agility = 5 },
    { Stamina = 100, SpellPower = 9 }, "PALADIN", "prot", "dungeon", 60, pool)
  print(("D. extension pair: %s — %s"):format(tostring(v), tostring(r)))
  check(v == "TRADE_OFF", "D. the extension converts the pair "
    .. "(got " .. tostring(v) .. ")")
  check(type(d) == "table" and d.fenceExtended ~= nil,
    "D. the detail records the fence extension as the converter")
  check(type(r) == "string"
      and r:find("the 9 Spell Power you'd give up is only 9% of the 100 Spell Power you have", 1, true) ~= nil,
    "D. the line measures the SpellPower loss against the damage "
    .. "pool (got " .. tostring(r) .. ")")
end

if failed > 0 then
  io.stderr:write(("touchstone_spellpower_pool_spec: %d of %d failed\n"):format(failed, checks))
  os.exit(1)
end
print(("touchstone_spellpower_pool_spec: %d checks ok"):format(checks))
