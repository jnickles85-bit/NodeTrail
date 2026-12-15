-- touchstone_mirror_tier_monotonic_spec.lua — the mirror tier's TOP-HALF
-- FALLBACK (H3, Jeremy, Dec 14, 2026).
--
-- THE DEFECT IT PINS. The mirror fence names ONE gain per pair, chosen by
-- largest pool share. On the Prot list Agility is tier 10 of 13 (bottom
-- half) sitting on a 75 pool; Armor is tier 4 (top half) on a 3,100 pool.
-- +8 Agility is an 11% share while +250 Armor is an 8% share, so AGILITY
-- wins the naming even though Armor carries far more of its pool. PR
-- #317's rank gate then reads only the NAMED gain and refuses the
-- conversion — so bolting a bonus Agility gain onto an item whose Armor
-- gain already qualified DEMOTES it from Upgrade to Trade-off. Making a
-- character strictly better must never make the verdict worse.
--
-- THE FIX. When the named gain ranks in the bottom half of the list, the
-- upgrade tier asks BOTH tier tests — (i) the context multiple and (ii) the
-- combined-loss margin — of the best qualifying TOP-HALF gain as well,
-- anchored on the same deciding loss (word, loss, pool), and lets that gain
-- carry the conversion. Where no top-half gain qualifies, the rank gate
-- stands exactly as PR #317 left it.
--
-- WHAT DOES NOT CHANGE, and is pinned here so it cannot drift:
--   * the fence's own record still names the fence's gain (Agility) — the
--     fix adds a carrier, it does not rewrite what the fence found;
--   * a pair whose ONLY qualifying gain is bottom-half still stops at
--     Trade-off with the gate on Agility;
--   * a top-half gain too weak to clear test (i) cannot smuggle a
--     bottom-half upgrade past the gate.
--
-- MUTATION NOTE. On the pre-fix tree (Verdict.lua before this change)
-- section A fails — the pair reads TRADE_OFF with the gate on Agility —
-- and sections B, C, D and E pass unchanged. Demonstrated by running this
-- file against the pre-fix vendored file; the transcript is in the card's
-- evidence.
--
-- Run from the repo root:  lua5.1 tests/touchstone_mirror_tier_monotonic_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."
local TOUCH = root .. "/MightiePack/Modules/Touchstone/"

local failed, checks = 0, 0
local function isUp(v) return v == "UPGRADE" end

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

_G.UnitLevel = function() return 47 end
local function protSpec()
  return { class = "PALADIN", weightsKey = "prot", level = 47,
    context = "leveling", role = "spell", clientRole = "TANK",
    profileSource = "talents", talentTree = "Protection",
    order = V.classRoleOrder("PALADIN", "spell") }
end

-- Jeremy's live level-47 Prot pools (see the rank-gate spec's header), plus
-- the Armor pool the same character carries.
local POOL = { Stamina = 190, Armor = 3100, Agility = 75, Intellect = 130,
  Strength = 170, Spirit = 95, SpellDamage = 159, Healing = 200 }

-- The worn item every section is measured against: -2 Stamina is the small
-- deciding loss the fence forgives (1% of a 190 pool). The full worn set is
-- carried on BOTH sides: a stat OMITTED from a candidate table reads as a
-- total loss of it, which is how an earlier cut of this file manufactured
-- phantom "you'd give up 100% of your Armor" losses and failed its own legs.
local EQ = { Stamina = 192, Armor = 3100, Agility = 75, Intellect = 130,
  Strength = 170, Spirit = 95 }

-- Deltas only: the candidate is the worn item plus what the pair changes.
local function cand(delta)
  local c = {}
  for k, v in pairs(EQ) do c[k] = v end
  for k, v in pairs(delta) do c[k] = c[k] + v end
  return c
end

local function verdict(delta)
  local s = protSpec()
  return V.orderVerdict(cand(delta), EQ, s, nil, V.profileFor(s), nil, POOL)
end

-- ═══════════════════════════════════════════════════════════════
-- 0. The tier positions this spec's arithmetic depends on, read
--    through the shipped profile rather than assumed: Agility is
--    bottom half, Armor is top half, and the half is 7 of 13. If
--    the Prot list is ever re-ordered, this fails first and loudly
--    instead of silently invalidating every section below.
-- ═══════════════════════════════════════════════════════════════
do
  local s = protSpec()
  local profile = V.profileFor(s)
  local tiers = #profile.tiers
  local function tierOf(word)
    for i, t in ipairs(profile.tiers) do
      for _, w in ipairs(type(t) == "table" and type(t.stats) == "table"
        and t.stats or {}) do
        if w == word then return i end
      end
    end
    return nil
  end
  print(("0. tiers=%d half=%d  Armor=%s  Agility=%s")
    :format(tiers, math.ceil(tiers / 2), tostring(tierOf("Armor")),
      tostring(tierOf("Agility"))))
  check(tiers == 13, "0. the Prot leveling list has 13 tiers (got "
    .. tostring(tiers) .. ")")
  check(math.ceil(tiers / 2) == 7, "0. its half is 7")
  check(tierOf("Armor") ~= nil and tierOf("Armor") <= 7,
    "0. Armor is TOP half (tier " .. tostring(tierOf("Armor")) .. ")")
  check(tierOf("Agility") ~= nil and tierOf("Agility") > 7,
    "0. Agility is BOTTOM half (tier " .. tostring(tierOf("Agility")) .. ")")
end

-- ═══════════════════════════════════════════════════════════════
-- A. THE MONOTONICITY LEG — the defect this card exists for.
--    +250 Armor (top half, 8% share) AND +8 Agility (bottom half,
--    11% share) against -2 Stamina. The fence names Agility on
--    share; the Armor gain clears both tier tests on its own. The
--    pair must read Upgrade, named on ARMOR.
-- ═══════════════════════════════════════════════════════════════
do
  local v, r, d = verdict({ Stamina = -2, Armor = 250, Agility = 8 })
  print(("A. Armor(3350) + Agility(83): %s — %s"):format(tostring(v),
    tostring(r)))
  check(isUp(v), "A. the pair reads Upgrade (got " .. tostring(v) .. ")")
  local mu = type(d) == "table" and d.mirrorUpgraded or nil
  check(type(mu) == "table",
    "A. the upgrade detail is recorded")
  check(type(mu) == "table" and mu.gainWord == "Armor",
    "A. the upgrade is named on ARMOR, the top-half gain (got "
    .. tostring(type(mu) == "table" and mu.gainWord) .. ")")
  check(type(mu) == "table" and mu.word == "Stamina",
    "A. the deciding loss is still Stamina")
  check(type(mu) == "table" and mu.others ~= nil,
    "A. the detail carries the other-losses list")
  local mf = type(d) == "table" and d.mirrorFenced or nil
  check(type(mf) == "table" and mf.rankGate == nil,
    "A. no rank gate is recorded — the pair converted")
  check(type(mf) == "table" and mf.gainWord == "Agility",
    "A. the FENCE still names its own gain (Agility): the fix adds a "
    .. "carrier, it does not rewrite what the fence found (got "
    .. tostring(type(mf) == "table" and mf.gainWord) .. ")")
  check(type(r) == "string" and r:find("Armor you'd gain", 1, true) ~= nil,
    "A. the line names the Armor gain (got " .. tostring(r) .. ")")
  check(type(r) == "string" and r:find("Agility you'd gain", 1, true) == nil,
    "A. the line never names Agility as the gain (got " .. tostring(r) .. ")")
  check(type(r) == "string" and r:find("%s", 1, true) == nil,
    "A. the line carries no unformatted placeholder")
end

-- ═══════════════════════════════════════════════════════════════
-- A2. THE CONTROL FOR A — the same Armor gain WITHOUT the Agility
--     bonus. It converted before this card and must still convert;
--     this is the pair the monotonicity leg is measured against.
-- ═══════════════════════════════════════════════════════════════
do
  local v, r, d = verdict({ Stamina = -2, Armor = 250 })
  print(("A2. Armor(3350) alone: %s — %s"):format(tostring(v), tostring(r)))
  check(isUp(v), "A2. Armor alone still reads Upgrade (got "
    .. tostring(v) .. ")")
  local mu = type(d) == "table" and d.mirrorUpgraded or nil
  check(type(mu) == "table" and mu.gainWord == "Armor",
    "A2. the upgrade is named on Armor")
end

-- ═══════════════════════════════════════════════════════════════
-- B. THE GATE STILL BITES — Agility alone, same large share, no
--    top-half gain in the pair at all. Trade-off, gate on Agility,
--    tier 10 of 13, half 7. This is PR #317's ruling, unchanged.
-- ═══════════════════════════════════════════════════════════════
do
  local v, r, d = verdict({ Stamina = -2, Agility = 8 })
  print(("B. Agility(83) alone: %s — %s"):format(tostring(v), tostring(r)))
  check(v == "TRADE_OFF", "B. the pair stops at Trade-off (got "
    .. tostring(v) .. ")")
  local mf = type(d) == "table" and d.mirrorFenced or nil
  check(type(mf) == "table" and type(mf.rankGate) == "table",
    "B. the detail records the rank gate")
  check(type(mf) == "table" and type(mf.rankGate) == "table"
      and mf.rankGate.gainWord == "Agility"
      and mf.rankGate.tier == 10
      and mf.rankGate.tiers == 13
      and mf.rankGate.half == 7,
    "B. the gate names Agility, tier 10 of 13, half 7")
  check(type(r) == "string"
      and r:find("ranks in the bottom half of this list", 1, true) ~= nil,
    "B. the line names the gate (got " .. tostring(r) .. ")")
  check(type(r) == "string" and r:find("Agility you'd gain", 1, true) ~= nil,
    "B. the line names Agility as the gain")
end

-- ═══════════════════════════════════════════════════════════════
-- C. THE SMUGGLING LEG — the same large Agility gain with a
--    TOP-HALF gain present but too weak to qualify (+10 Armor is
--    0.3% of its pool; it does not clear test (i)). A weak
--    top-half gain must NOT open the door for a bottom-half
--    upgrade: the pair keeps Trade-off and the gate on Agility.
-- ═══════════════════════════════════════════════════════════════
do
  local v, r, d = verdict({ Stamina = -2, Armor = 10, Agility = 8 })
  print(("C. Agility(83) + weak Armor(3110): %s — %s"):format(tostring(v),
    tostring(r)))
  check(v == "TRADE_OFF", "C. the pair stops at Trade-off (got "
    .. tostring(v) .. ")")
  local mf = type(d) == "table" and d.mirrorFenced or nil
  check(type(mf) == "table" and type(mf.rankGate) == "table"
      and mf.rankGate.gainWord == "Agility",
    "C. the gate still fires on Agility")
  check(type(r) == "string" and r:find("Armor you'd gain", 1, true) == nil,
    "C. the line does not claim the Armor gain carried it")
end

-- ═══════════════════════════════════════════════════════════════
-- D. THE ORDERING LEG — the fix must not depend on which gain the
--    fence happens to name first. The same three stats, with the
--    Agility gain made SMALLER than Armor's share, must convert on
--    Armor through the ordinary path (rank gate nil, no fallback
--    needed), reading identically to A. Same verdict, same named
--    stat, whichever way the shares fall.
-- ═══════════════════════════════════════════════════════════════
do
  local v, r, d = verdict({ Stamina = -2, Armor = 310, Agility = 1 })
  print(("D. Armor(3410) + small Agility(76): %s — %s"):format(tostring(v),
    tostring(r)))
  check(isUp(v), "D. the pair reads Upgrade (got " .. tostring(v) .. ")")
  local mu = type(d) == "table" and d.mirrorUpgraded or nil
  check(type(mu) == "table" and mu.gainWord == "Armor",
    "D. named on Armor (got "
    .. tostring(type(mu) == "table" and mu.gainWord) .. ")")
  local mf = type(d) == "table" and d.mirrorFenced or nil
  check(type(mf) == "table" and mf.rankGate == nil,
    "D. no gate recorded")
end

-- ═══════════════════════════════════════════════════════════════
-- E. THE TIER-ARM HARDENING (H3 follow-up). The tier's (ii) test is
--    now asked of the named gain only when that gain cleared (i), the
--    no-share guard sits at the top of the predicate, and the
--    (ii)-failure clause is reachable only when (i) passed. The state
--    those guards close — the named gain failing (i) while a top-half
--    gain passes it — is reachable on a MULTI-DOMINANT pair, where the
--    fence's worst deciding loss is not the one whose gain carries:
--    dw2's set-aside bottom-half gain can fail (i) while dw1's
--    top-half gain clears it. (An earlier cut of this file claimed it
--    was unreachable; that argument assumed a single deciding loss and
--    was wrong. A 175-case single-dominant battery moved nothing
--    observable, which is why the legs below pin the reachable
--    behaviour and not the edge itself.) What the legs pin: no
--    (ii)-failure clause and no gate when every tier test failed, and
--    no crash on a shareless entry (E3).
-- ═══════════════════════════════════════════════════════════════
do
  -- E1. A small gain against a larger loss: (i) fails outright, so
  -- the tier never arms. The line must stay the fence's plain
  -- Trade-off — no combined-share clause, no gate.
  local v, r, d = verdict({ Stamina = -10, Agility = 1 })
  print(("E1. +1 Agility vs -10 Stamina: %s — %s"):format(tostring(v),
    tostring(r)))
  check(v == "TRADE_OFF", "E1. the pair stops at Trade-off (got "
    .. tostring(v) .. ")")
  local mf = type(d) == "table" and d.mirrorFenced or nil
  check(type(mf) == "table" and mf.rankGate == nil,
    "E1. no rank gate is recorded")
  check(type(r) == "string" and r:find("adds up to", 1, true) == nil,
    "E1. no (ii)-failure clause is written (got " .. tostring(r) .. ")")
  check(type(r) == "string"
      and r:find("ranks in the bottom half", 1, true) == nil,
    "E1. no gate clause either (got " .. tostring(r) .. ")")

  -- E2. The same, with a TOP-HALF gain present but equally too
  -- small. A failing top-half gain must change nothing: the pair
  -- keeps the plain line and records no gate.
  local v2, r2, d2 = verdict({ Stamina = -10, Armor = 1, Agility = 1 })
  print(("E2. +1 Armor +1 Agility vs -10 Stamina: %s — %s"):format(
    tostring(v2), tostring(r2)))
  check(v2 == "TRADE_OFF", "E2. the pair stops at Trade-off (got "
    .. tostring(v2) .. ")")
  local mf2 = type(d2) == "table" and d2.mirrorFenced or nil
  check(type(mf2) == "table" and mf2.rankGate == nil,
    "E2. no rank gate is recorded")
  check(type(r2) == "string" and r2:find("adds up to", 1, true) == nil,
    "E2. no (ii)-failure clause is written")
  check(type(r2) == "string"
      and r2:find("ranks in the bottom half", 1, true) == nil,
    "E2. no gate clause either")

  -- E3. A pool with NO Agility read at all: the fence cannot measure
  -- that gain's share, so it never names it, the Armor gain carries
  -- the pair, and nothing divides or multiplies by a nil share.
  local s = protSpec()
  local noAgi = { Stamina = 190, Armor = 3100, Intellect = 130,
    Strength = 170, Spirit = 95 }
  local ok, v3, r3, d3 = pcall(V.orderVerdict,
    cand({ Stamina = -2, Armor = 250, Agility = 8 }), EQ, s, nil,
    V.profileFor(s), nil, noAgi)
  print(("E3. unreadable Agility share: ok=%s v=%s"):format(tostring(ok),
    tostring(v3)))
  check(ok, "E3. a shareless entry does not raise (got " .. tostring(v3) .. ")")
  check(ok and isUp(v3), "E3. the Armor gain still carries it (got "
    .. tostring(v3) .. ")")
  local mu3 = ok and type(d3) == "table" and d3.mirrorUpgraded or nil
  check(type(mu3) == "table" and mu3.gainWord == "Armor",
    "E3. named on Armor, the gain whose share could be read")
end

print(("touchstone_mirror_tier_monotonic_spec: %d checks, %d failed")
  :format(checks, failed))
os.exit(failed == 0 and 0 or 1)
