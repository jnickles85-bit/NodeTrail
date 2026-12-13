-- touchstone_fence_extension_spec.lua — THE FENCE EXTENSION WITH THE
-- H3 ALL-LOSSES GUARD (Jeremy, Dec 5, 2026, on the Jailer trace: the
-- expected verdict is Trade-off, and the build is this extension with
-- the guard — "every priced loss must be within a tenth, and at least
-- one priced gain must be present, for the result to be Trade-off").
--
-- THE GAP IT CLOSES. The mirror fence arms only on a loss of the
-- profile's DOMINANT word. Jeremy's Jailer's Discarded Chain against
-- his Lilac Sash (+12 Attack Power, +7 Stamina, +93 Armor against
-- −9 Intellect — 6.6% of his 136 pool — and −3 Spirit, priced on
-- neither Ret list) loses no dominant word at all: a waist swap
-- carries no Weapon DPS and no Crit. So the fence never computed,
-- though its other conditions would have passed, and the pair read
-- Downgrade, decided by Intellect. His ruling pins the pair as
-- Trade-off and extends the fence family to the plain walk: a
-- Downgrade the mirror fence did not convert converts to Trade-off
-- when the deciding loss is measured and within a tenth of its
-- pool, EVERY priced loss is measured and within a tenth of its own
-- pool, and at least one priced gain is present.
--
-- THE H3 GUARD. The extension as first scoped looked at the deciding
-- loss alone. The Dec 5 measurement's hunt found the dangerous shape
-- one step past the line: in the 0.10–0.20 deciding-share band, 1,416
-- corpus rows carry a SECOND priced loss over a tenth beside the
-- small deciding one — invisible to a deciding-loss-only rule, which
-- would forgive it unseen. The guard is Jeremy's amendment: all
-- priced losses within the tenth, or no conversion. An unmeasured
-- priced loss blocks outright — fail-closed, the fence family's
-- standing doctrine (it never forgives what it cannot measure).
--
-- THE MEASUREMENT IT LANDS ON. On the standard corpus the extension
-- converts ZERO cases, in both pool modes: every in-shape pair there
-- (7,963) was already converted by the shipped mirror fence, and the
-- smallest deciding share among the remaining gain-carrying
-- downgrades is 0.1035 — the corpus builds its pairs around the
-- dominant word, so the target shape is structurally absent there.
-- Its territory is off-grid pairs like the Jailer, whose deciding
-- word is not the dominant one. The mirror fence keeps priority:
-- a pair it catches keeps its name and its line (section F).
--
-- This spec drives Verdict.orderVerdict directly (the mirror fence
-- spec's seam), plus the Jailer pair through evaluate as the live
-- hover reads it, and one weapon pair through compareWeapon.
--
-- Run from the repo root:  lua5.1 tests/touchstone_fence_extension_spec.lua

local here = (arg and arg[0] or "tests/touchstone_fence_extension_spec.lua"):match("^(.*)[/\\][^/\\]*$") or "."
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

local MINUS = "\226\136\146" -- U+2212, the trade-off text's minus

_G.UnitLevel = function() return 40 end
local V = assert(loadfile(TOUCH .. "ChestAdvisor/Verdict.lua"))()
_G.Verdict = V
check(type(V) == "table", "Verdict loads")
check(type(V.FENCE_EXTENSION_NUM) == "number" and type(V.FENCE_EXTENSION_DEN) == "number"
    and V.FENCE_EXTENSION_NUM / V.FENCE_EXTENSION_DEN == 1 / 10,
  "Verdict.FENCE_EXTENSION_NUM/DEN exist and stand at a tenth")

local POOL40 = { Strength = 83, Agility = 53, Stamina = 169,
  Intellect = 136, Spirit = 128, Armor = 765, Healing = 62,
  SpellDamage = 55 }
local JAILER = { Armor = 136, Stamina = 7, AttackPower = 12 }
local LILAC = { Armor = 43, Intellect = 9, Spirit = 3 }

local function retSpec(cx)
  return { class = "PALADIN", weightsKey = "ret", level = 40,
    context = cx, profileSource = "talents" }
end

-- ═══════════════════════════════════════════════════════════════════
-- A. THE JAILER PAIR (Jeremy's own, pinned by his Dec 5 ruling).
--    Both contexts read Trade-off under the extension; the mirror
--    fence is not the converter; the detail carries the extension's
--    paper — the deciding loss, every priced loss with its pool,
--    and the priced gains.
-- ═══════════════════════════════════════════════════════════════════
local WANT = {
  -- RE-PINNED (Jeremy, Dec 13, 2026): the owner leveling append ranks Stamina
  -- last on Retribution's list, so the same pair now names Stamina on the gain
  -- side (and reads its pool) instead of stopping at Attack Power.
  leveling = "decided by Intellect (ranked for Champion of the Light)"
    .. " [Retribution (talents)] — Trade-off: +Attack Power, +Stamina vs "
    .. MINUS .. "Intellect — the 9 Intellect you'd give up is only 7% "
    .. "of the 136 Intellect you have, and the 7 Stamina you'd gain "
    .. "is 4% of the 169 Stamina you have, so the loss does not settle it",
  dungeon = "decided by Intellect (ranked for Champion of the Light)"
    .. " [Retribution (talents)] — Trade-off: +Attack Power, +Stamina vs "
    .. MINUS .. "Intellect — the 9 Intellect you'd give up is only 7% "
    .. "of the 136 Intellect you have, and the 7 Stamina you'd gain "
    .. "is 4% of the 169 Stamina you have, so the loss does not settle it",
}
for _, cx in ipairs({ "leveling", "dungeon" }) do
  local spec = retSpec(cx)
  local v, r, d = V.orderVerdict(JAILER, LILAC, spec, nil,
    V.profileFor(spec), nil, POOL40)
  print(("A. Jailer, %s: %s — %s"):format(cx, tostring(v), tostring(r)))
  check(v == "TRADE_OFF",
    "A. Jailer (" .. cx .. ") converts to Trade-off (got " .. tostring(v) .. ")")
  check(r == WANT[cx],
    "A. Jailer (" .. cx .. ") reason is the extension's line (got: " .. tostring(r) .. ")")
  check(type(d) == "table" and d.mirrorFenced == nil,
    "A. Jailer (" .. cx .. "): the mirror fence did not catch it")
  check(type(d) == "table" and type(d.fenceExtended) == "table"
      and d.fenceExtended.word == "Intellect" and d.fenceExtended.loss == 9
      and d.fenceExtended.pool == 136,
    "A. Jailer (" .. cx .. "): the detail records the extension's deciding loss")
  check(type(d) == "table" and type(d.fenceExtended) == "table"
      and type(d.fenceExtended.losses) == "table"
      and #d.fenceExtended.losses == 1
      and d.fenceExtended.losses[1].word == "Intellect",
    "A. Jailer (" .. cx .. "): exactly one priced loss — Spirit is priced "
    .. "on neither Ret list, so it cannot block or be listed")
  check(type(d) == "table" and type(d.decidingLoss) == "table"
      and d.decidingLoss.word == "Intellect" and d.decidingLoss.loss == 9,
    "A. Jailer (" .. cx .. "): decidingLoss names the converted loss")
  check(type(d) == "table" and d.orderOutcome == "trade-off"
      and d.decidedBy == "Intellect",
    "A. Jailer (" .. cx .. "): outcome is the trade-off it became; "
    .. "decidedBy keeps the bare word")
end

-- ═══════════════════════════════════════════════════════════════════
-- B. THE JAILER THROUGH EVALUATE, as the live hover reads it (the
--    AP line is unplaceable by the text parse; the client's own
--    read supplies it — the naming spec's construction).
-- ═══════════════════════════════════════════════════════════════════
do
  local cand = { "Jailer's Discarded Chain", "Waist  Mail", "136 Armor",
    "+7 Stamina", "Equip: Increases attack power by 12." }
  local worn = { "Lilac Sash", "Waist  Cloth", "43 Armor",
    "+9 Intellect", "+3 Spirit" }
  local totals = { stats = { Strength = 83, Agility = 53, Stamina = 169,
    Intellect = 136, Spirit = 128, Armor = 765 }, bonusHealing = 62,
    bonusDamage = 55, level = 40 }
  local api = { candidate = { words = { AttackPower = 12 } } }
  for _, cx in ipairs({ "leveling", "dungeon" }) do
    local spec = retSpec(cx)
    local v, r, d = V.evaluate({ canUse = true, line = cand },
      { line = worn }, spec, api, nil, totals)
    check(v == "TRADE_OFF" and r == WANT[cx],
      "B. Jailer via evaluate (" .. cx .. ") converts with the same line "
      .. "(got: " .. tostring(v) .. " — " .. tostring(r) .. ")")
    check(type(d) == "table" and type(d.fenceExtended) == "table",
      "B. Jailer via evaluate (" .. cx .. ") carries the extension's detail")
  end
end

-- ═══════════════════════════════════════════════════════════════════
-- C. THE H3 GUARD: the deciding loss is small (Intellect −9, 6.6%),
--    but a second priced loss past the tenth (Agility −20, 38% of
--    its pool of 53) rides below it. The pair stays a Downgrade —
--    and the detail's decidingLoss proves the small loss was the
--    decider, so the block is the guard's, not the decider test's.
-- ═══════════════════════════════════════════════════════════════════
do
  local spec = retSpec("leveling")
  local v, r, d = V.orderVerdict({ Armor = 136, AttackPower = 12 },
    { Armor = 43, Intellect = 9, Agility = 20 }, spec, nil,
    V.profileFor(spec), nil, POOL40)
  print(("C. H3-blocked: %s — %s"):format(tostring(v), tostring(r)))
  check(v == "NOT_UPGRADE",
    "C. a second priced loss past the tenth blocks the conversion (got "
    .. tostring(v) .. ")")
  check(type(d) == "table" and d.fenceExtended == nil,
    "C. no extension paper on a blocked pair")
  check(type(d) == "table" and type(d.decidingLoss) == "table"
      and d.decidingLoss.word == "Intellect",
    "C. the deciding loss was the small Intellect loss — H3 did the blocking")
end

-- ═══════════════════════════════════════════════════════════════════
-- D. AN UNMEASURED PRICED LOSS BLOCKS — and the same pair converts
--    once the pool carries the word. Crit −5 is priced on the Ret
--    leveling list (tier 6); Jeremy's pools carry no Crit read.
--    With one (140), the pair converts and the line lists every
--    priced loss with its share — the guard, auditable.
-- ═══════════════════════════════════════════════════════════════════
do
  local spec = retSpec("leveling")
  local cand = { Armor = 136, AttackPower = 12 }
  local eq = { Armor = 43, Intellect = 9, Crit = 5 }
  local v, r, d = V.orderVerdict(cand, eq, spec, nil,
    V.profileFor(spec), nil, POOL40)
  check(v == "NOT_UPGRADE" and type(d) == "table" and d.fenceExtended == nil,
    "D. an unmeasured priced loss blocks, fail-closed (got " .. tostring(v) .. ")")
  local poolCrit = {}
  for k, x in pairs(POOL40) do poolCrit[k] = x end
  poolCrit.Crit = 140
  local v2, r2, d2 = V.orderVerdict(cand, eq, spec, nil,
    V.profileFor(spec), nil, poolCrit)
  print(("D. measured twin: %s — %s"):format(tostring(v2), tostring(r2)))
  check(v2 == "TRADE_OFF" and type(d2) == "table"
      and type(d2.fenceExtended) == "table"
      and #d2.fenceExtended.losses == 2,
    "D. with the Crit pool read present, the same pair converts")
  check(type(r2) == "string" and r2:find("every priced loss is within "
      .. "a tenth of its pool: Intellect 7%, Crit 4%", 1, true) ~= nil,
    "D. the line lists every priced loss with its share (got: "
    .. tostring(r2) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════
-- E. NO PRICED GAIN: the Jailer minus its Attack Power — a plain
--    belt against the Lilac Sash. Armor is priced on neither Ret
--    list, so no priced gain stands beside the small loss, and the
--    pair stays a Downgrade (the measurement's gain-less shape).
-- ═══════════════════════════════════════════════════════════════════
do
  local spec = retSpec("leveling")
  local v, r, d = V.orderVerdict({ Armor = 136 }, LILAC, spec, nil,
    V.profileFor(spec), nil, POOL40)
  check(v == "NOT_UPGRADE" and type(d) == "table" and d.fenceExtended == nil,
    "E. a small deciding loss with no priced gain stays a Downgrade (got "
    .. tostring(v) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════
-- F. THE MIRROR FENCE KEEPS PRIORITY. The narrow-catch cuffs shape
--    (Silkstream on Wolfsbane numbers): a −2 Healing loss against
--    +5 Intellect on a halved Healing pool. The extension's own
--    conditions also hold here — but the fence caught the pair
--    first, so the conversion is the fence's, with its name and
--    its line, and no extension paper.
-- ═══════════════════════════════════════════════════════════════════
do
  _G.UnitLevel = function() return 39 end
  local spec = { class = "PALADIN", weightsKey = "holy", level = 39,
    context = "leveling" }
  local pool = { Healing = 32, Intellect = 123, Stamina = 117,
    Spirit = 105, Armor = 2000 }
  local v, r, d = V.orderVerdict({ Intellect = 5, Armor = 22 },
    { Healing = 2, Armor = 19 }, spec, nil, V.profileFor(spec), nil, pool)
  print(("F. mirror priority: %s — %s"):format(tostring(v), tostring(r)))
  check(v == "TRADE_OFF",
    "F. the cuffs shape is a Trade-off (got " .. tostring(v) .. ")")
  check(type(d) == "table" and d.mirrorFenced ~= nil,
    "F. the mirror fence is the converter of record")
  check(type(d) == "table" and d.fenceExtended == nil,
    "F. no extension paper on a fence-caught pair")
  _G.UnitLevel = function() return 40 end
end

-- ═══════════════════════════════════════════════════════════════════
-- G. THE BOUNDARY, EXACT: a deciding loss of exactly a tenth of
--    its pool converts (9 of 90); a hair past it (9 of 89) does
--    not. The fences' exact-compare discipline, no floats.
-- ═══════════════════════════════════════════════════════════════════
do
  local spec = retSpec("leveling")
  local function poolInt(n)
    local p = {}
    for k, x in pairs(POOL40) do p[k] = x end
    p.Intellect = n
    return p
  end
  local v1, _, d1 = V.orderVerdict(JAILER, LILAC, spec, nil,
    V.profileFor(spec), nil, poolInt(90))
  check(v1 == "TRADE_OFF" and type(d1) == "table" and d1.fenceExtended ~= nil,
    "G. exactly a tenth converts (got " .. tostring(v1) .. ")")
  local v2, _, d2 = V.orderVerdict(JAILER, LILAC, spec, nil,
    V.profileFor(spec), nil, poolInt(89))
  check(v2 == "NOT_UPGRADE" and type(d2) == "table" and d2.fenceExtended == nil,
    "G. a hair past a tenth does not (got " .. tostring(v2) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════
-- H. THE WEAPON PATH. The extension lives in the same finish
--    funnel compareWeapon's order branch finishes through: a
--    strict orderVerdict on a weapon-shaped pair converts, and
--    the end-to-end compareWeapon pair converts with it.
-- ═══════════════════════════════════════════════════════════════════
do
  local spec = retSpec("leveling")
  local v, r, d = V.orderVerdict({ WeaponDps = 25.0, Agility = 12 },
    { WeaponDps = 25.0, Intellect = 9 }, spec, nil,
    V.profileFor(spec), true, POOL40)
  print(("H. strict weapon-shaped: %s — %s"):format(tostring(v), tostring(r)))
  check(v == "TRADE_OFF" and type(d) == "table" and d.fenceExtended ~= nil,
    "H. the strict (weapon) path converts (got " .. tostring(v) .. ")")

  local cand = { "Cand Sword", "Two-Hand  Sword", "60 - 90 Damage  Speed 3.00",
    "(25.0 damage per second)", "+12 Agility" }
  local worn = { "Worn Sword", "Two-Hand  Sword", "60 - 90 Damage  Speed 3.00",
    "(25.0 damage per second)", "+9 Intellect" }
  local totals = { stats = { Strength = 83, Agility = 53, Stamina = 169,
    Intellect = 136, Spirit = 128, Armor = 765 }, bonusHealing = 62,
    bonusDamage = 55, level = 40 }
  local v2, r2 = V.compareWeapon(cand, worn, true, spec, true, nil, nil, totals)
  print(("H. compareWeapon: %s — %s"):format(tostring(v2), tostring(r2)))
  check(v2 == "TRADE_OFF",
    "H. compareWeapon converts the pair end-to-end (got " .. tostring(v2) .. ")")
end

io.stdout:write(string.format("fence extension spec: %d checks, %d failed\n", checks, failed))
os.exit(failed == 0 and 0 or 1)
