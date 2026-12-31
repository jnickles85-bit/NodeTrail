-- touchstone_mirror_tier_gate_spec.lua — the mirror tier's rank gate
-- and combined-test margin (Jeremy, Dec 13, 2026, from live play on
-- v0.4.12-beta).
--
-- THE LIVE READS THAT BOUGHT THIS. On his Prot paladin (level 47,
-- Leveling, pools Stamina 190 / Intellect 130 / Agility 75 /
-- Strength 170 / Spirit 95 / Armor 3100 / Healing 200 /
-- SpellDamage 159), three pairs read "Upgrade — decided by
-- Agility": a cape (+6 Agility against −2 Stamina, −5 Intellect,
-- −5 Armor, −8 Healing, −3 Spell Damage), the Failed Flying
-- Experiment shoulders (+10 Agility, +10 Strength, +57 Armor
-- against −5 Stamina, −10 Intellect, −7 spell power), and Khan's
-- Mantle (+12 Agility, +155 Armor, the same losses). Agility is
-- tier 10 of 13 on the Prot leveling list; it decided because the
-- mirror tier compares POOL SHARES, and +10 of a 75 pool is a
-- bigger share than the losses against pools of 130–3,100. The
-- combined-loss test existed and ran — the shoulders' gain beat
-- the combined losses 13.3% to 12.1%, an edge, not a margin.
--
-- THE RULING (Jeremy, Dec 13, 2026 — gate + 1.25x, chosen over
-- 1.5x when the numbers were put to him, because 1.5x also flips
-- the Windchaser Cuffs, the mirror tier's founding pair):
--
--   (1) THE RANK GATE: a gain can carry an Upgrade by itself only
--       if its stat ranks in the top half of the profile's tier
--       list. A bottom-half gain still catches with the mirror
--       fence and names the Trade-off; it never names an Upgrade.
--   (2) THE MARGIN: the gain's pool share must beat the combined
--       priced losses by 5/4 (Verdict.MIRROR_UPGRADE_COMBINED_NUM
--       / DEN), not merely edge past them.
--
-- CALIBRATION, measured on his own pairs (gain share vs combined
-- other losses): Failed Flying Experiment 1.10-to-1 (fails the
-- margin), Darktide Cape 1.36-to-1 (passes the margin, stopped by
-- the gate), Khan's Mantle 1.32-to-1 (gate), the Dec 3 proof pair
-- 1.26-to-1 (stands), Windchaser 1.37-to-1 (stands). One named
-- cost, pinned deliberately in section E: the Silkstream Cuffs
-- stand at 1.19-to-1 and now stop at Trade-off — the margin's
-- price, accepted when 1.25 was chosen with Windchaser named as
-- the pair that had to stand.
--
-- The Prot pairs are driven at the live seam (Verdict.evaluate,
-- raw tooltip lines, his level-47 totals) through the full
-- bootstrap; the healer pairs at orderVerdict with the mirror
-- fence spec's own fixtures. Mutation note: on the pre-fix tree
-- sections A, B, B2, D and E fail (the pairs convert, or the gate
-- record is absent); C and the Windchaser legs of E pass on both
-- trees and say so.
--
-- Run from the repo root:  lua5.1 tests/touchstone_mirror_tier_gate_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."
local TOUCH = root .. "/MightiePack/Modules/Touchstone/"

local failed, checks = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

-- Full bootstrap (the shipped-tank-lists spec's preamble): the
-- evaluate seam needs the whole advisor loaded.
local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install({ width = 1920, height = 1080 })
tinsert = table.insert
tremove = table.remove
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
MightiePackDB = { modules = {} }
StatForgeDB = { ui = { scale = 1 }, firstUse = false }
ChestAdvisorDB = { gearFor = "holy", context = "dungeon" }
local pkg = { PackVersion = function() return "dev" end }
_G.MightiePack = pkg
InCombatLockdown = function() return false end
UnitAffectingCombat = function() return false end
TooltipDataProcessor = { AddTooltipPostCall = function() end }
Enum = { TooltipDataType = { Item = 0 } }
CreateColor = function(r, g, b) return { GetRGB = function() return r, g, b end } end
local function loadFile(name)
  local chunk, err = loadfile(TOUCH .. name)
  assert(chunk, "loadfile " .. name .. ": " .. tostring(err))
  local ok, e = pcall(chunk, "MightiePack", pkg)
  assert(ok, "load " .. name .. ": " .. tostring(e))
end
for _, name in ipairs({
  "Bootstrap.lua", "Constants.lua", "Weights.lua", "UI.lua",
  "UpgradesTab.lua", "LogTab.lua",
  "ChestAdvisor/Marks.lua", "ChestAdvisor/Verdict.lua",
  "ChestAdvisor/StatOrders.lua", "ChestAdvisor/Arbitration.lua",
  "ChestAdvisor/ChestAdvisor.lua", "GearAPI.lua",
}) do loadFile(name) end
local CA = _G.ChestAdvisor
local V = _G.Verdict
assert(pcall(CA.Enable), "advisor enables")
check(type(V) == "table", "Verdict loads")
check(type(V.MIRROR_UPGRADE_COMBINED_NUM) == "number"
    and type(V.MIRROR_UPGRADE_COMBINED_DEN) == "number"
    and V.MIRROR_UPGRADE_COMBINED_NUM / V.MIRROR_UPGRADE_COMBINED_DEN == 1.25,
  "0. the combined-test margin constants stand at 5/4 (Jeremy, Dec 13, 2026)")

_G.UnitLevel = function() return 47 end
local function protSpec()
  return { class = "PALADIN", weightsKey = "prot", level = 47,
    context = "leveling", role = "spell", clientRole = "TANK",
    profileSource = "talents", talentTree = "Protection",
    order = V.classRoleOrder("PALADIN", "spell") }
end
local function protTotals(agiPool)
  return { level = 47, pool = 0, regenCasting = 0, crit = 5, haste = 0,
    hpPerStamina = 15, bonusHealing = 200, bonusDamage = 159,
    stats = { Strength = 170, Agility = agiPool or 75, Stamina = 190,
      Intellect = 130, Spirit = 95, Armor = 3100 } }
end

-- ═══════════════════════════════════════════════════════════════
-- A. DARKTIDE CAPE vs WILD LEATHER CLOAK OF THE PHYSICIAN.
--    The margin alone would pass this pair (8.0% against 5.9%
--    combined — 1.36-to-1); the GATE stops it: Agility is tier
--    10 of 13, bottom half.
-- ═══════════════════════════════════════════════════════════════
do
  local cand = { "Darktide Cape", "Soulbound", "Back", "28 Armor",
    "+6 Agility", "+7 Stamina" }
  local eq = { "Wild Leather Cloak of the Physician", "Soulbound", "Back",
    "33 Armor", "+9 Stamina", "+5 Intellect",
    "Equip: Increases healing done by up to 8 and damage done by up to 3 for all magical spells and effects.",
    "Requires Level 45" }
  local v, r, d = V.evaluate(cand, eq, protSpec(), nil, "Back", protTotals())
  print(("A. cape: %s — %s"):format(tostring(v), tostring(r)))
  check(v == "TRADE_OFF", "A. the cape stops at Trade-off (got "
    .. tostring(v) .. ")")
  check(type(d) == "table" and type(d.mirrorFenced) == "table"
      and type(d.mirrorFenced.rankGate) == "table"
      and d.mirrorFenced.rankGate.gainWord == "Agility"
      and d.mirrorFenced.rankGate.tier == 10
      and d.mirrorFenced.rankGate.tiers == 13,
    "A. the detail records the rank gate (Agility, tier 10 of 13)")
  check(type(r) == "string"
      and r:find("ranks in the bottom half of this list", 1, true) ~= nil,
    "A. the line names the gate (got " .. tostring(r) .. ")")
end

-- ═══════════════════════════════════════════════════════════════
-- B. FAILED FLYING EXPERIMENT vs BERYLLINE PADS. The MARGIN
--    stops this one first: 13.3% against 12.1% combined is
--    1.10-to-1, under 5/4 — the (ii)-failure clause names the
--    combined share, and no gate record is written (the tier
--    never reached the conversion the gate guards).
-- ═══════════════════════════════════════════════════════════════
do
  local cand = { "Failed Flying Experiment", "Soulbound", "Shoulder",
    "Leather", "96 Armor", "+10 Strength", "+10 Agility",
    "Durability 50 / 50" }
  local eq = { "Berylline Pads", "Soulbound", "Shoulder", "Cloth",
    "39 Armor", "+5 Stamina", "+10 Intellect",
    "Equip: Increases damage and healing done by magical spells and effects by up to 7.",
    "Durability 48 / 50" }
  local v, r, d = V.evaluate(cand, eq, protSpec(), nil, "Shoulder", protTotals())
  print(("B. shoulders: %s — %s"):format(tostring(v), tostring(r)))
  check(v == "TRADE_OFF", "B. the shoulders stop at Trade-off (got "
    .. tostring(v) .. ")")
  check(type(d) == "table" and not d.mirrorUpgraded,
    "B. the tier did not convert")
  check(type(r) == "string"
      and r:find("adds up to 12%, so the pair is not an upgrade", 1, true) ~= nil,
    "B. the line names the combined share it failed to clear "
    .. "by the margin (got " .. tostring(r) .. ")")

  -- B2. KHAN'S MANTLE (constructed from Jeremy's stated deltas:
  -- +12 Agility, +155 Armor against the same pads). 16% against
  -- the same 12.1% combined passes the margin (1.32-to-1); the
  -- GATE stops it.
  local khan = { "Khan's Mantle", "Soulbound", "Shoulder", "Leather",
    "194 Armor", "+12 Agility", "Durability 50 / 50" }
  local v2, r2, d2 = V.evaluate(khan, eq, protSpec(), nil, "Shoulder", protTotals())
  print(("B2. Khan's Mantle: %s — %s"):format(tostring(v2), tostring(r2)))
  check(v2 == "TRADE_OFF", "B2. Khan's Mantle stops at Trade-off (got "
    .. tostring(v2) .. ")")
  check(type(d2) == "table" and type(d2.mirrorFenced) == "table"
      and type(d2.mirrorFenced.rankGate) == "table"
      and d2.mirrorFenced.rankGate.gainWord == "Agility",
    "B2. the detail records the rank gate on Agility")
end

-- ═══════════════════════════════════════════════════════════════
-- B3. THE SPELLPOWER-POOL SPEC'S OLD PAIR (Prot, Dungeon, 60):
--     +10 Intellect (20% of a 50 pool) against −10 Stamina and a
--     −9 SpellPower. It converted before the fix; Intellect is
--     LAST on the dungeon list, so the gate now stops it — the
--     spellpower_pool spec's section C re-pins its other-losses
--     measurement on an Armor gain instead.
--     (2026-12-15, Fix 1) the gate counts DISTINCT stats now: the
--     Prot dungeon list's 15 entries carry Hit (3, 12) and Defense
--     (4, 9) twice, so the ladder is 13 tiers and Intellect is the
--     13th of 13 — it read tier 15 of 15 before the distinct ladder.
-- ═══════════════════════════════════════════════════════════════
do
  local s = { class = "PALADIN", weightsKey = "prot", level = 60,
    context = "dungeon" }
  local v, r, d = V.orderVerdict(
    { Stamina = 90, Intellect = 10 }, { Stamina = 100, SpellPower = 9 },
    s, nil, V.profileFor(s), nil,
    { Stamina = 600, SpellDamage = 100, Intellect = 50 })
  print(("B3. dungeon Intellect pair: %s — %s"):format(tostring(v), tostring(r)))
  check(v == "TRADE_OFF", "B3. the dungeon Intellect pair stops "
    .. "at Trade-off under the gate (got " .. tostring(v) .. ")")
  check(type(d) == "table" and type(d.mirrorFenced) == "table"
      and type(d.mirrorFenced.rankGate) == "table"
      and d.mirrorFenced.rankGate.tier == 13
      and d.mirrorFenced.rankGate.tiers == 13,
    "B3. the gate records Intellect at distinct tier 13 of 13")
end

-- ═══════════════════════════════════════════════════════════════
-- C. THE RINGS — the fix does not touch these reads (neither
--    pair is a mirror-tier conversion). C2 pins the acceptance
--    read; C1 pins the pair judgements the two-ring fold
--    consumes: against Lonetree's Circle the pair is a
--    reverse-tier Upgrade decided by Stamina & Agility at the
--    pools where it read that way live (Agility pool 72 — the
--    read is pool-sensitive within a few points, and at the
--    section-A pools it reads Trade-off; both are pinned so
--    the sensitivity is on the record), and against the
--    Vanadium Loop a Trade-off — the fold stands the Upgrade
--    as the headline and rides the Trade-off as its alt line,
--    exactly the live tooltip.
-- ═══════════════════════════════════════════════════════════════
do
  local ring = { "Iridium Circle of the Bandit", "Binds when equipped",
    "Finger", "+3 Agility", "+7 Stamina", "Equip: +8 Attack Power.",
    "Requires Level 38" }
  local lone = { "Lonetree's Circle", "Soulbound", "Finger",
    "+6 Stamina", "+6 Intellect", "+4 Spirit" }
  local vana = { "Vanadium Loop of the Knight", "Soulbound", "Finger",
    "+5 Strength", "+9 Stamina",
    "Equip: Increases damage and healing done by magical spells and effects by up to 4.",
    "Requires Level 46" }
  local v2, r2 = V.evaluate(ring, vana, protSpec(), nil, "Finger", protTotals())
  print(("C2. ring vs Vanadium: %s — %s"):format(tostring(v2), tostring(r2)))
  check(v2 == "TRADE_OFF", "C2. the Vanadium pair still reads "
    .. "Trade-off (got " .. tostring(v2) .. ")")
  check(type(r2) == "string"
      and r2:find("decided by Stamina", 1, true) ~= nil,
    "C2. still decided by Stamina (got " .. tostring(r2) .. ")")
  local v1, r1 = V.evaluate(ring, lone, protSpec(), nil, "Finger", protTotals(72))
  print(("C1. ring vs Lonetree (Agility pool 72): %s — %s")
    :format(tostring(v1), tostring(r1)))
  check(v1 == "UPGRADE", "C1. at the live pools the Lonetree pair "
    .. "still reads Upgrade — the reverse tier and its B-floor are "
    .. "not the mirror tier and are untouched (got " .. tostring(v1) .. ")")
  check(type(r1) == "string"
      and r1:find("decided by Stamina & Agility", 1, true) ~= nil,
    "C1. decided by Stamina & Agility, as live (got " .. tostring(r1) .. ")")
  local v1b = V.evaluate(ring, lone, protSpec(), nil, "Finger", protTotals(75))
  check(v1b == "TRADE_OFF", "C1. at an Agility pool of 75 the same "
    .. "pair reads Trade-off — the knife-edge is the pair's own, "
    .. "not this fix's (got " .. tostring(v1b) .. ")")
end

-- ═══════════════════════════════════════════════════════════════
-- D. THE GATE ALONE, AT FULL STRENGTH. A bottom-half gain whose
--    share dwarfs everything (Agility +30: 40% of its pool,
--    against a 1% deciding loss and 4.6% combined) converted
--    before the fix. The gate stops it at any size.
-- ═══════════════════════════════════════════════════════════════
do
  local s = protSpec()
  local v, r, d = V.orderVerdict(
    { Stamina = 8, Agility = 30 }, { Stamina = 10, Intellect = 6 },
    s, nil, V.profileFor(s), nil,
    { Stamina = 190, Agility = 75, Intellect = 130 })
  print(("D. huge bottom-half gain: %s — %s"):format(tostring(v), tostring(r)))
  check(v == "TRADE_OFF", "D. a 40%-share bottom-half gain still "
    .. "cannot carry an Upgrade (got " .. tostring(v) .. ")")
  check(type(d) == "table" and type(d.mirrorFenced) == "table"
      and type(d.mirrorFenced.rankGate) == "table",
    "D. the gate is recorded")
end

-- ═══════════════════════════════════════════════════════════════
-- E. THE HEALER PAIRS (the mirror fence spec's fixtures, Holy
--    Paladin, Leveling). Intellect is tier 2 of 6 — top half —
--    so the gate never engages here; the MARGIN is the only new
--    fence, and it is calibrated to these pairs:
--      Windchaser (+9 Int, 1.37-to-1)  — stands, UPGRADE.
--      Proof pair A (+9 Int, 1.26-to-1, L39 pools) — stands.
--      Windchaser at +8 Int (1.22-to-1) — stops, Trade-off.
--      Silkstream (+5 Int, 1.19-to-1) — stops, Trade-off: the
--        margin's named cost (see the header).
-- ═══════════════════════════════════════════════════════════════
do
  -- Use PRIEST.holy (PR #401 preserves Spirit below Healing Power & Intellect;
  -- Maxroll PALADIN.holy leveling omits Spirit) so the 1.22-to-1 margin stays live.
  local function verdictP(cand, eq, level, pool)
    local s = { class = "PRIEST", weightsKey = "holy",
      level = level, context = "leveling" }
    return V.orderVerdict(cand, eq, s, nil, V.profileFor(s), nil, pool)
  end
  local BRACERS = { Stamina = 4, Spirit = 2, SpellPower = 2, Armor = 19 }
  local LPOOL = { Healing = 62, Intellect = 123, Stamina = 117,
    Spirit = 105, SpellDamage = 54 }
  local APOOL = { Healing = 100, Intellect = 134, Stamina = 117, Spirit = 105 }
  local vW = verdictP({ Intellect = 9, Armor = 25, Agility = 2 },
    BRACERS, 38, LPOOL)
  check(vW == "UPGRADE", "E. Windchaser still reads Upgrade for "
    .. "his healer (got " .. tostring(vW) .. ")")
  local vA = verdictP({ Intellect = 9, Armor = 25, Agility = 2 },
    BRACERS, 39, APOOL)
  check(vA == "UPGRADE", "E. the Dec 3 proof pair still reads "
    .. "Upgrade (got " .. tostring(vA) .. ")")
  local v8 = verdictP({ Intellect = 8, Armor = 25, Agility = 2 },
    BRACERS, 38, LPOOL)
  check(v8 == "TRADE_OFF", "E. the same cuffs at +8 Intellect "
    .. "(1.22-to-1) stop at Trade-off under the margin (got "
    .. tostring(v8) .. ")")
  local vS = verdictP({ Intellect = 5, Spirit = 2, Armor = 22 },
    BRACERS, 38, LPOOL)
  check(vS == "TRADE_OFF", "E. Silkstream (1.19-to-1) stops at "
    .. "Trade-off — the margin's named cost (got " .. tostring(vS) .. ")")
end

-- ═══════════════════════════════════════════════════════════════
-- F. THE 2026-12-15 LIVE PAIRS — Prot (Balanced), level 48, the
--    owner's totals (Armor 3537, Agi 72, Sta 198, Str 155, Int 260,
--    Spirit 95; +heal 129, +dmg 95). Dungeon: the Dec 13 gate arms
--    now — Agility is the 8th of 13 DISTINCT tiers — and both pairs
--    read Trade-off. Raid: Agility is the 7th of 14 distinct tiers,
--    half 7, top half — the gate does NOT arm and both STILL READ
--    UPGRADE (current behaviour, pinned deliberately: this PR does
--    not fix Raid). Leveling: unchanged (Trade-off, bottom-half).
-- ═══════════════════════════════════════════════════════════════
do
  local function l48(ctx)
    return { class = "PALADIN", weightsKey = "prot", level = 48,
      context = ctx, role = "spell", clientRole = "TANK",
      profileSource = "talents", talentTree = "Protection",
      order = V.classRoleOrder("PALADIN", "spell") }
  end
  local function totals48()
    return { level = 48, pool = 0, regenCasting = 0, crit = 5, haste = 0,
      hpPerStamina = 15, bonusHealing = 129, bonusDamage = 95,
      stats = { Strength = 155, Agility = 72, Stamina = 198,
        Intellect = 260, Spirit = 95, Armor = 3537 } }
  end
  local KHAN = { "Khan's Mantle", "Soulbound", "Shoulder", "Leather",
    "194 Armor", "+12 Agility", "+5 Spirit" }
  local GEMSHALE = { "Gemshale Pauldrons", "Soulbound", "Shoulder", "Plate",
    "347 Armor", "+5 Strength", "+10 Stamina", "+8 Intellect" }
  local CAPE = { "Darktide Cape", "Soulbound", "Back", "28 Armor",
    "+6 Agility", "+7 Stamina" }
  local CLOAK = { "Wild Leather Cloak of the Physician", "Soulbound", "Back",
    "33 Armor", "+9 Stamina", "+5 Intellect",
    "Equip: Increases healing done by up to 8 and damage done by up to 3 for all magical spells and effects." }

  -- Dungeon: the gate arms (Agility distinct tier 8 of 13).
  local vK, rK, dK = V.evaluate(KHAN, GEMSHALE, l48("dungeon"), nil, "Shoulder", totals48())
  print("F. dungeon Khan: " .. tostring(vK))
  check(vK == "TRADE_OFF", "F. dungeon: Khan's Mantle stops at Trade-off (got "
    .. tostring(vK) .. ")")
  check(type(dK) == "table" and type(dK.mirrorFenced) == "table"
      and type(dK.mirrorFenced.rankGate) == "table"
      and dK.mirrorFenced.rankGate.gainWord == "Agility"
      and dK.mirrorFenced.rankGate.tier == 8
      and dK.mirrorFenced.rankGate.tiers == 13,
    "F. dungeon: the gate records Agility at distinct tier 8 of 13")
  local vC, rC, dC = V.evaluate(CAPE, CLOAK, l48("dungeon"), nil, "Back", totals48())
  print("F. dungeon cape: " .. tostring(vC))
  check(vC == "TRADE_OFF", "F. dungeon: Darktide Cape stops at Trade-off (got "
    .. tostring(vC) .. ")")
  check(type(dC) == "table" and type(dC.mirrorFenced) == "table"
      and type(dC.mirrorFenced.rankGate) == "table"
      and dC.mirrorFenced.rankGate.tier == 8 and dC.mirrorFenced.rankGate.tiers == 13,
    "F. dungeon: the cape's gate is Agility at distinct tier 8 of 13")

  -- Raid: Agility is distinct tier 7 of 14, half 7 — top half — so the gate
  -- does NOT arm and both pairs still read UPGRADE. Pinned as the current
  -- behaviour: Fix 1 does not fix Raid.
  local vKR, rKR, dKR = V.evaluate(KHAN, GEMSHALE, l48("raid"), nil, "Shoulder", totals48())
  print("F. raid Khan: " .. tostring(vKR))
  check(vKR == "UPGRADE",
    "F. raid: Khan's Mantle STILL reads Upgrade (Agility distinct tier 7 of 14, half 7) — got "
    .. tostring(vKR))
  local vCR = V.evaluate(CAPE, CLOAK, l48("raid"), nil, "Back", totals48())
  print("F. raid cape: " .. tostring(vCR))
  check(vCR == "UPGRADE", "F. raid: Darktide Cape STILL reads Upgrade (got "
    .. tostring(vCR) .. ")")
  check(not (type(dKR) == "table" and type(dKR.mirrorFenced) == "table"
      and type(dKR.mirrorFenced.rankGate) == "table"),
    "F. raid: no rankGate recorded — the gate never armed there")

  -- Leveling: unchanged — Trade-off with the bottom-half line.
  local vKL, rKL = V.evaluate(KHAN, GEMSHALE, l48("leveling"), nil, "Shoulder", totals48())
  check(vKL == "TRADE_OFF", "F. leveling: Khan's Mantle is Trade-off (got "
    .. tostring(vKL) .. ")")
  check(type(rKL) == "string"
      and rKL:find("ranks in the bottom half of this list", 1, true) ~= nil,
    "F. leveling: the bottom-half line is the gate's (got " .. tostring(rKL) .. ")")
  local vCL = V.evaluate(CAPE, CLOAK, l48("leveling"), nil, "Back", totals48())
  check(vCL == "TRADE_OFF", "F. leveling: Darktide Cape is Trade-off (got "
    .. tostring(vCL) .. ")")
end

print(("touchstone_mirror_tier_gate_spec: %d checks, %d failed")
  :format(checks, failed))
os.exit(failed == 0 and 0 or 1)
