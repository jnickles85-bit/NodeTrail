-- touchstone_shipped_tank_lists_spec.lua — audit group 10 (finding F1),
-- closed on Jeremy's ruling, Dec 13, 2026 (Option 1: the honest fixture).
--
-- WHAT THIS FIXTURE IS — AND WHAT IT IS NOT.
--
-- This spec pins the behaviour of the REAL SHIPPED tank lists, driven
-- through the real order seam (orderVerdict, strict, the call
-- compareWeapon makes) on the real shipped profiles. It exists because
-- the group 10 probe (Dec 13, 2026) went looking for a fixture that
-- would prove the tank weapon-relief CARVE-OUT binds on a shipped
-- list — and proved instead that it binds NOWHERE on today's lists:
--
--   * PALADIN prot / prot_defensive / prot_offensive, leveling — the
--     only Prot lists that rank WeaponDps at all — carry it bundled
--     with Strength in the LAST tier (13). Weapon relief forgives only
--     losses in tiers BELOW the deciding tier; nothing is below the
--     last tier, so relief can never engage on these lists, and the
--     carve-out has nothing to hold. Stamina (tier 1), Defense (3)
--     and Armor (4) all sit above the deciding tier and are answered
--     by the ordinary walk. PR #311's new leveling list is what
--     removed the carve-out's last live geometry: the old #212 list
--     put Defense LAST, below the WeaponDps tier, and the carve-out's
--     held-reason text fired live on the shipped profile then.
--
--   * DRUID feral_bear_offensive ranks NO Stamina, Armor or Defense
--     tier in any context (leveling, dungeon, raid). The walk only
--     collects gains and losses from ranked words, so a carve-word
--     loss never enters the judgement at all: a +50% DPS weapon that
--     gives up 50 Stamina / 500 Armor / 20 Defense reads a plain
--     UPGRADE decided by Weapon DPS, the losses not even named. That
--     is ranking scope, not a relief defect — the sibling feral_bear
--     (Defensive) list, which ranks Stamina, reads the identical
--     shape NOT_UPGRADE decided by Stamina. Whether an offensive bear
--     list SHOULD rank survival stats is a profile-design question;
--     Jeremy ruled Dec 13, 2026 that it belongs to the class deep-dive
--     program, not to group 10.
--
--   * WARRIOR prot / prot_defensive / prot_offensive sit in the
--     carve-out's key set, but no Warrior list ranks WeaponDps in any
--     context, so there is nothing to drive. (Enumeration was
--     exhaustive: every class/key in Verdict.WEIGHTS x leveling /
--     dungeon / raid, through the real profileFor.)
--
-- SO, PLAINLY: THIS FIXTURE IS NOT CARVE-OUT-SENSITIVE. Disabling the
-- carve-out (the WEAPON_RELIEF_CARVE check in Verdict.lua's relief
-- block) changes NONE of the reads pinned below — the probe verified
-- that drive-for-drive on Dec 13, 2026, and the scratch tree from that
-- probe is preserved with the group 10 work. The carve-out's WORKING
-- pins are the constructed fixtures in touchstone_weapon_relief_spec
-- (its fixtures 4a-4c fail 8 checks with the carve-out disabled): the
-- mechanism is alive; no shipped list gives it geometry to bite on.
-- The carve-out stands as a guardrail for future lists.
--
-- WHAT THIS FIXTURE THEREFORE GUARDS: the shipped lists' geometry and
-- reads, exactly as they are today. If a future list change gives the
-- carve-out live geometry on a shipped list — a tank list ranking
-- WeaponDps ABOVE a carve word, or feral_bear_offensive gaining a
-- Stamina / Armor / Defense tier — the geometry pins in section 1 and
-- the reads below will move, this spec will fail, and that failure is
-- the signal to revisit this fixture and EXTEND it so the carve-out
-- is bound on the shipped list, not merely described here.
--
-- The pairs are driven at the shipped weapon seam: orderVerdict with
-- strict = true, the call compareWeapon makes. "+50% DPS" throughout
-- is WeaponDps 20.0 -> 30.0, past relief's 25% strong-arm line, so
-- every shape below is one relief WOULD forgive on a list where it
-- can engage and the lost word is not carved out.
--
-- Run from the repo root:  lua5.1 tests/touchstone_shipped_tank_lists_spec.lua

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
local function eq(a, b, msg)
  check(a == b, ("%s (got %s, want %s)"):format(msg, tostring(a), tostring(b)))
end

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
CreateColor = function(r, g, b)
  return { GetRGB = function() return r, g, b end }
end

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
check(type(CA) == "table" and type(V) == "table", "advisor and verdict loaded")
assert(pcall(CA.Enable), "advisor enables")

-- The weapon seam: strict = true, as compareWeapon calls it, on the
-- profile the shipped data resolves for the spec.
local function judge(cls, key, level, ctx, cand, eqp, pool)
  _G.UnitLevel = function() return level end
  local s = { class = cls, weightsKey = key, level = level, context = ctx }
  return V.orderVerdict(cand, eqp, s, nil, V.profileFor(s), true, pool)
end

local function profileFor(cls, key, level, ctx)
  _G.UnitLevel = function() return level end
  local s = { class = cls, weightsKey = key, level = level, context = ctx }
  return V.profileFor(s)
end

local function tierOf(profile, word)
  if type(profile) ~= "table" or type(profile.tiers) ~= "table" then return nil end
  for i, t in ipairs(profile.tiers) do
    if type(t) == "table" and type(t.stats) == "table" then
      for _, w in ipairs(t.stats) do if w == word then return i end end
    end
  end
  return nil
end

-- One driven pair, pinned: the verdict, the deciding word, and NO
-- weapon relief anywhere in the answer — no relief table on the
-- detail, no held-loss record, and no "outweighs" credit in the
-- reason. Every read in this fixture carries that third pin: relief
-- is not what produces any of them.
local function expect(tag, cls, key, level, ctx, cand, eqp, pool,
                      wantVerdict, wantDecidedBy)
  local v, r, d = judge(cls, key, level, ctx, cand, eqp, pool)
  eq(v, wantVerdict, tag .. ": verdict")
  check(type(d) == "table", tag .. ": detail present")
  if type(d) == "table" then
    eq(d.decidedBy, wantDecidedBy, tag .. ": decidedBy")
    check(d.weaponRelief == nil, tag .. ": no weapon relief credit")
    check(d.weaponReliefHeld == nil, tag .. ": no carve-out hold recorded")
  end
  check(type(r) == "string" and not r:find("outweighs", 1, true),
    tag .. ": reason carries no relief credit")
end

local POOL = { Stamina = 200, Armor = 3000, Defense = 200, SpellPower = 100,
  Strength = 200, Hit = 200, Intellect = 200 }

-- ── 1. The geometry that makes the carve-out unreachable ─────────
-- If any of these move, a shipped list has changed shape and this
-- fixture must be revisited (see the header): relief may have live
-- geometry, or the bear list may have gained a survival tier.
for _, key in ipairs({ "prot", "prot_defensive", "prot_offensive" }) do
  local p = profileFor("PALADIN", key, 40, "leveling")
  check(type(p) == "table" and p.kind == "order",
    key .. " leveling: order profile resolves")
  local dpsTier = tierOf(p, "WeaponDps")
  eq(dpsTier, 13, key .. " leveling: WeaponDps tier")
  eq(dpsTier, #(p.tiers), key .. " leveling: WeaponDps sits in the LAST tier")
  eq(tierOf(p, "Stamina"), 1, key .. " leveling: Stamina tier")
  eq(tierOf(p, "Defense"), 3, key .. " leveling: Defense tier")
  eq(tierOf(p, "Armor"), 4, key .. " leveling: Armor tier")
end
for _, cx in ipairs({
  { ctx = "leveling", level = 40 }, { ctx = "dungeon", level = 60 },
  { ctx = "raid", level = 60 },
}) do
  local p = profileFor("DRUID", "feral_bear_offensive", cx.level, cx.ctx)
  check(type(p) == "table" and p.kind == "order",
    "feral_bear_offensive " .. cx.ctx .. ": order profile resolves")
  check(tierOf(p, "WeaponDps") ~= nil,
    "feral_bear_offensive " .. cx.ctx .. ": WeaponDps ranked")
  if cx.ctx == "leveling" then
    eq(tierOf(p, "Stamina"), 3,
      "feral_bear_offensive leveling: Stamina ranked at tier 3 (Maxroll Dec 2026)")
  else
    eq(tierOf(p, "Stamina"), nil,
      "feral_bear_offensive " .. cx.ctx .. ": Stamina unranked (ranking scope)")
  end
  eq(tierOf(p, "Armor"), nil,
    "feral_bear_offensive " .. cx.ctx .. ": Armor unranked (ranking scope)")
  eq(tierOf(p, "Defense"), nil,
    "feral_bear_offensive " .. cx.ctx .. ": Defense unranked (ranking scope)")
end

-- ── 2. Prot x3, leveling: carve-word losses at +50% DPS ──────────
-- Within the fence the ordinary walk reads Trade-off; past it,
-- Not an upgrade. Either way the lost stat decides and relief never
-- appears — not because the carve-out held it (it was never asked),
-- but because the deciding tier is the last one and the losses stand
-- above it.
for _, key in ipairs({ "prot", "prot_defensive", "prot_offensive" }) do
  expect(key .. " STA within-fence +50%dps", "PALADIN", key, 40, "leveling",
    { WeaponDps = 30.0, Stamina = 40 }, { WeaponDps = 20.0, Stamina = 50 },
    POOL, "TRADE_OFF", "Stamina")
  expect(key .. " STA past-fence +50%dps", "PALADIN", key, 40, "leveling",
    { WeaponDps = 30.0 }, { WeaponDps = 20.0, Stamina = 60 },
    POOL, "NOT_UPGRADE", "Stamina")
  expect(key .. " DEF within-fence +50%dps", "PALADIN", key, 40, "leveling",
    { WeaponDps = 30.0, Defense = 40 }, { WeaponDps = 20.0, Defense = 50 },
    POOL, "TRADE_OFF", "Defense")
  expect(key .. " DEF past-fence +50%dps", "PALADIN", key, 40, "leveling",
    { WeaponDps = 30.0 }, { WeaponDps = 20.0, Defense = 60 },
    POOL, "NOT_UPGRADE", "Defense")
  expect(key .. " ARM within-fence +50%dps", "PALADIN", key, 40, "leveling",
    { WeaponDps = 30.0, Armor = 2900 }, { WeaponDps = 20.0, Armor = 3000 },
    POOL, "TRADE_OFF", "Armor")
  expect(key .. " ARM past-fence +50%dps", "PALADIN", key, 40, "leveling",
    { WeaponDps = 30.0, Armor = 2100 }, { WeaponDps = 20.0, Armor = 3000 },
    POOL, "NOT_UPGRADE", "Armor")
end

-- ── 3. Prot bonus pins ────────────────────────────────────────────
-- A Strength loss tied INSIDE the deciding tier is an intra-tier
-- conflict, never a clean gain: Trade-off, decided by both words,
-- no relief (the bundled-tier guardrail, on the shipped list).
expect("prot STR tied-tier loss +50%dps", "PALADIN", "prot", 40, "leveling",
  { WeaponDps = 30.0, Strength = 40 }, { WeaponDps = 20.0, Strength = 50 },
  POOL, "TRADE_OFF", "Strength & Weapon DPS")
-- An Intellect loss (tier 8, above the deciding tier 13): the walk
-- answers it itself, Trade-off decided by Intellect, no relief.
expect("prot INT loss +50%dps", "PALADIN", "prot", 40, "leveling",
  { WeaponDps = 30.0, Intellect = 40 }, { WeaponDps = 20.0, Intellect = 50 },
  POOL, "TRADE_OFF", "Intellect")

-- ── 4. feral_bear_offensive: carve-word losses never enter ───────
-- The ranking-scope reads. The losses are real numbers on real items;
-- the list ranks none of the three words, so the walk computes the
-- pair as if they did not exist: a plain Upgrade by Weapon DPS.
  -- On the Maxroll Dec 2026 leveling list, feral_bear_offensive ranks Stamina
  -- (bottom tier, tier 3), so -50 Stamina (25% of pool 200) is NOT forgiven
  -- by weapon relief (it reads TRADE_OFF decided by Weapon DPS).
  local vS, rS, dS = judge("DRUID", "feral_bear_offensive", 40, "leveling",
    { WeaponDps = 30.0 }, { WeaponDps = 20.0, Stamina = 50 }, POOL)
  eq(vS, "TRADE_OFF", "bearOff-leveling STA ranked at tier 3 +50%dps: verdict")
  eq(type(dS) == "table" and dS.decidedBy or nil, "Weapon DPS",
    "bearOff-leveling STA ranked at tier 3 +50%dps: decidedBy")
  check(type(dS) == "table" and type(dS.weaponReliefHeld) == "table",
    "bearOff-leveling STA ranked at tier 3 +50%dps: carve-out holds Stamina")
  expect("bearOff-endgame STA unranked +50%dps",
    "DRUID", "feral_bear_offensive", 60, "dungeon",
    { WeaponDps = 30.0 }, { WeaponDps = 20.0, Stamina = 50 },
    POOL, "UPGRADE", "Weapon DPS")
  for _, cx in ipairs({
    { ctx = "dungeon", level = 60, tag = "endgame" },
    { ctx = "leveling", level = 40, tag = "leveling" },
  }) do
    expect("bearOff-" .. cx.tag .. " ARM unranked +50%dps",
      "DRUID", "feral_bear_offensive", cx.level, cx.ctx,
      { WeaponDps = 30.0 }, { WeaponDps = 20.0, Armor = 500 },
      POOL, "UPGRADE", "Weapon DPS")
    expect("bearOff-" .. cx.tag .. " DEF unranked +50%dps",
      "DRUID", "feral_bear_offensive", cx.level, cx.ctx,
      { WeaponDps = 30.0 }, { WeaponDps = 20.0, Defense = 20 },
      POOL, "UPGRADE", "Weapon DPS")
  end

-- ── 5. Bear controls ──────────────────────────────────────────────
-- The same -50 Stamina with NO DPS gain: the pair is not an upgrade,
-- and the reason is the bare "no change" — the loss registered as
-- nothing at all, which is the ranking scope in its purest form.
do
  local v, r, d = judge("DRUID", "feral_bear_offensive", 60, "dungeon",
    { WeaponDps = 20.0 }, { WeaponDps = 20.0, Stamina = 50 }, POOL)
  eq(v, "NOT_UPGRADE", "bearOff STA loss, dps EQUAL: verdict")
  eq(r, "nothing ranked moves either way [Feral (Bear, Offensive)]",
    "bearOff STA loss, dps EQUAL: the loss registers as nothing")
  check(type(d) == "table" and d.decidedBy == nil,
    "bearOff STA loss, dps EQUAL: nothing decides")
end
-- The same loss against a ranked non-weapon gain (Hit): Upgrade by
-- Hit, the Stamina loss still unnamed and undeciding.
expect("bearOff STA loss, Hit gain only", "DRUID", "feral_bear_offensive",
  60, "dungeon",
  { WeaponDps = 20.0, Hit = 60 }, { WeaponDps = 20.0, Hit = 50, Stamina = 50 },
  POOL, "UPGRADE", "Hit (cap status unknown)")
-- The sibling contrast. RULING (Jeremy, 2026-12-13): Neon's order stands as
-- written — Weapon DPS is ranked on Bear Defensive, including the new dungeon
-- list — so the +50% weapon gain is no longer invisible to it. The gain still
-- does not settle the pair: a WeaponDps gain carries no pool read to weigh it
-- against, so the top-stat Stamina loss decides. Trade-off, where this list
-- used to read a flat NOT_UPGRADE.
expect("bearDef STA loss +50%dps (dps ranked, unpriced)", "DRUID", "feral_bear",
  60, "dungeon",
  { WeaponDps = 30.0, Stamina = 40 }, { WeaponDps = 20.0, Stamina = 50 },
  POOL, "TRADE_OFF", "Stamina")

-- THE CARVE-OUT GEOMETRY IS LIVE ON THIS LIST, and is bound here. Weapon DPS
-- stands at tier 9, ranked alongside Stamina / Armor / Defense and above Haste
-- at tier 13, so a weapon gain outweighs a lower-tier loss and CREDITS weapon
-- relief — and the reverse reads NOT_UPGRADE with no relief credited. The
-- expect() helper above asserts "no relief credit", which is exactly what is
-- no longer true for this profile, so these two legs drive judge() directly.
do
  local v, r, d = judge("DRUID", "feral_bear", 60, "dungeon",
    { WeaponDps = 30.0, Haste = 10 }, { WeaponDps = 20.0, Haste = 20 }, POOL)
  eq(v, "UPGRADE", "bearDef carve-out live: +50%dps beats a Haste loss: verdict")
  eq(type(d) == "table" and d.decidedBy or nil, "Weapon DPS",
    "bearDef carve-out live: Weapon DPS decides")
  check(type(d) == "table" and type(d.weaponRelief) == "table",
    "bearDef carve-out live: weapon relief is credited")
  check(type(d) == "table" and d.weaponReliefHeld == nil,
    "bearDef carve-out live: no hold recorded")
  check(type(r) == "string" and r:find("outweighs", 1, true) ~= nil,
    "bearDef carve-out live: the reason carries the relief credit")

  local v2, r2, d2 = judge("DRUID", "feral_bear", 60, "dungeon",
    { WeaponDps = 20.0, Haste = 20 }, { WeaponDps = 30.0, Haste = 10 }, POOL)
  eq(v2, "NOT_UPGRADE", "bearDef carve-out live: a dps LOSS vs a Haste gain: verdict")
  eq(type(d2) == "table" and d2.decidedBy or nil, "Weapon DPS",
    "bearDef carve-out live: Weapon DPS decides the reverse too")
  check(type(d2) == "table" and d2.weaponRelief == nil,
    "bearDef carve-out live: no relief credited on a dps loss")
end

io.stdout:write(("touchstone_shipped_tank_lists_spec: %d checks, %d failed\n")
  :format(checks, failed))
os.exit(failed == 0 and 0 or 1)
