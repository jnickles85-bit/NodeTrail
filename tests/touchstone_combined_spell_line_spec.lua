-- touchstone_combined_spell_line_spec.lua — the combined spell
-- sentence lands SPLIT (Jeremy's live catch, Dec 12, 2026).
--
-- THE DEFECT. The tooltip prints the same fact two ways: split
-- ("Increases healing done by up to 80 and damage done by up to 27
-- for all magical spells and effects.") and combined ("Increases
-- damage and healing done by magical spells and effects by up to
-- 38."). The parser's split clause lands as Healing with
-- SpellDamage riding in the `also` slot; the combined clause
-- landed whole on the SpellPower word instead. Every consumer
-- subtracts word by word, so a mixed pair never netted. Jeremy's
-- own pair is the proof: Skullcrusher Mace of the Sorcerer
-- (combined +38) against his equipped Diamond-Tip Bludgeon of the
-- Prophet (+80 Healing / +27 SpellDamage), Prot Paladin, Dungeon —
-- the swap GAINS 11 Spell Damage (38 over 27) and loses 42
-- Healing, but the judge read TRADE_OFF on the claim "the 27
-- Spell Damage you'd give up is 17% of the 159 Spell Damage you
-- have": the candidate's 38 sat in a word the equipped item's 27
-- could never meet. The reverse direction invented the mirror
-- loss ("you'd give up 24% of your Spell Power").
--
-- THE FIX (patch lane, one clause). The combined clause returns
-- the split representation its sibling already uses —
-- (N, "Healing", nil, { SpellDamage = N }) — so both shapes land
-- in the same two words and every downstream consumer (tier walk,
-- fences, sized terms, the delta line) nets with no verdict-walk
-- change. The correctly netted live pair reads UPGRADE, decided
-- by Stamina: Healing does not price for PALADIN.prot, the −1
-- Intellect is bottom-tier and forgiven beside the Stamina gain,
-- and Spirit is unranked there.
--
-- THE REST OF THE PACKAGE (Dec 2026, same fix). Landing the
-- clause split moves three more seams, and sections F–G pin them:
-- the weighted layer's SPOW term folds SpellDamage in per side
-- (the mapping the reverse tier already used), so a combined
-- line's damage half is worth its price on the tables that price
-- SPOW with HEAL 0 — Prot's weighted verdicts among them; the
-- four healer tables that bridge HEAL == SPOW 1:1 (PALADIN.spell,
-- PRIEST.healer, DRUID.spell/healer, SHAMAN.healer) carry SPOW 0
-- instead, so the fold cannot spend a combined item's damage half
-- twice on them; and the Caster model's fail-closed gate refuses
-- on EXCESS healing (Healing above the same side's SpellDamage)
-- instead of raw Healing, which the split made move on nearly
-- every caster pair.
--
-- WHAT THIS PINS.
--   A. THE PARSER SHAPE: a combined line's stat table carries
--      Healing N and SpellDamage N and NO SpellPower key.
--   B. THE LIVE PAIR through Verdict.compareWeapon: UPGRADE,
--      decided by Stamina; no "give up" clause about Spell
--      Damage anywhere in the reason; the delta line nets
--      (+11 Spell Damage, −42 Healing).
--   C. THE REVERSE DIRECTION (combined item worn, split item in
--      hand): no invented Spell Power pool loss in the reason.
--   D. A SECOND SpellPower-RANKING PROFILE (MAGE fire): the same
--      mixed shape upgrades on the netted damage gain instead of
--      trading off "+Spell Power vs −Spell Damage".
--   E. COMBINED ON BOTH SIDES: identical weapons differing only
--      in the combined number net to the difference in BOTH words
--      (+12 Healing, +12 Spell Damage; no Spell Power delta).
--   F. THE WEIGHTED FOLD AND THE BRIDGE REMEDY: the four bridged
--      tables resolve with SPOW 0 and their HEAL intact (and
--      PALADIN.tank, not bridged, keeps SPOW 0.8); through the
--      weighted seam, a mixed pair the lump mispriced — combined
--      20 in hand against split 27 worn, with a small Defense
--      gain — resolves on the netted numbers (NOT_UPGRADE, the
--      weighted loss outweighing the Defense gain), where the
--      pre-fix seam read UPGRADE on the lump's phantom gain.
--   G. THE CASTER GATE'S FOUR SHAPES, through the real model:
--      combined-vs-combined and pure-damage-vs-combined keep
--      their model verdicts; split-vs-combined (excess 53 → 0)
--      and pure-healing-vs-combined (excess 55 → 0) still refuse.
--
-- Fails-first: on the pre-fix Verdict.lua, A fails (SpellPower 38,
-- no Healing/SpellDamage), B reads TRADE_OFF with the false 17%
-- clause, C carries the invented 24% Spell Power loss, D reads
-- TRADE_OFF "+Spell Power vs −Spell Damage", and E's delta line
-- shows "+12 Spell Power" instead of the two netted words. On the
-- pre-fix Weights.lua every F storage pin fails (SPOW still equals
-- HEAL on the bridged tables) and the F seam pair reads UPGRADE;
-- on the pre-fix Caster.lua, G's first two shapes refuse.
--
-- Run from the repo root:  lua5.1 tests/touchstone_combined_spell_line_spec.lua

local here = (arg and arg[0] or "tests/touchstone_combined_spell_line_spec.lua"):match("^(.*)[/\\][^/\\]*$") or "."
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

_G.UnitLevel = function() return 46 end
local V = assert(loadfile(TOUCH .. "ChestAdvisor/Verdict.lua"))()
check(type(V) == "table", "Verdict loads")
_G.Verdict = V
_G.Arbitration = assert(loadfile(TOUCH .. "ChestAdvisor/Arbitration.lua"))()

local EQ = { "Diamond-Tip Bludgeon of the Prophet", "Binds when picked up", "One-Hand  Mace",
  "32 - 61 Damage  Speed 2.40", "(19.4 damage per second)", "+7 Intellect", "+5 Spirit",
  "Equip: Increases healing done by up to 80 and damage done by up to 27 for all magical spells and effects.",
  "Requires Level 44" }
local CAND = { "Skullcrusher Mace of the Sorcerer", "Binds when equipped", "One-Hand  Mace",
  "35 - 66 Damage  Speed 2.70", "(18.7 damage per second)", "+4 Stamina", "+6 Intellect",
  "Equip: Increases damage and healing done by magical spells and effects by up to 38.",
  "Requires Level 42" }

local function protSpec()
  return { class = "PALADIN", weightsKey = "prot", level = 46, context = "dungeon",
    role = "spell", clientRole = "TANK", profileSource = "talents",
    talentTree = "Protection", order = V.classRoleOrder("PALADIN", "spell") }
end
local TOTALS = { bonusDamage = 159, bonusHealing = 200, level = 46,
  stats = { Intellect = 120, Spirit = 90, Stamina = 180, Armor = 3000 } }

-- ═══════════════════════════════════════════════════════════════════════
-- A. THE PARSER SHAPE — the combined line lands in the same two
--    words its split sibling uses, and nowhere else.
-- ═══════════════════════════════════════════════════════════════════════
do
  local t = V.statTable(CAND, "candidate")
  check(t.Healing == 38, "A. the combined 38 lands as Healing 38 (got "
    .. tostring(t.Healing) .. ")")
  check(t.SpellDamage == 38, "A. the combined 38 lands as SpellDamage 38 (got "
    .. tostring(t.SpellDamage) .. ")")
  check(t.SpellPower == nil, "A. no SpellPower word is minted (got "
    .. tostring(t.SpellPower) .. ")")
  local eq = V.statTable(EQ, "worn")
  check(eq.Healing == 80 and eq.SpellDamage == 27 and eq.SpellPower == nil,
    "A. the split line still lands as Healing 80 / SpellDamage 27")
end

-- ═══════════════════════════════════════════════════════════════════════
-- B. THE LIVE PAIR — Skullcrusher (combined) in hand against the
--    Diamond-Tip Bludgeon (split) worn, Prot Paladin, Dungeon, his
--    pools. Netted: +11 Spell Damage, −42 Healing, +4 Stamina,
--    −1 Intellect, −5 Spirit, −0.7 WeaponDps. Healing is unpriced
--    on this profile, so the pair is an Upgrade on the Stamina.
-- ═══════════════════════════════════════════════════════════════════════
do
  local v, r, d = V.compareWeapon(CAND, EQ, true, protSpec(), true, nil, nil, TOTALS)
  print(("B. live pair: %s — %s"):format(tostring(v), tostring(r)))
  check(v == "UPGRADE", "B. the netted live pair reads UPGRADE (got "
    .. tostring(v) .. ")")
  check(type(r) == "string" and r:find("decided by Stamina", 1, true) ~= nil,
    "B. the verdict is decided by Stamina (got " .. tostring(r) .. ")")
  check(type(r) == "string" and r:find("give up", 1, true) == nil,
    "B. no 'give up' clause survives — the swap loses no Spell Damage (got "
    .. tostring(r) .. ")")
  check(type(d) == "table" and d.poolFenced == nil,
    "B. the pool fence never fires — there is no Spell Damage loss to fence")
  local deltas = V.deltaText(V.statDeltas(V.statTable(CAND, "candidate"),
    V.statTable(EQ, "worn"), nil, V.profileFor(protSpec())), 10)
  check(deltas:find("+11 Spell Damage", 1, true) ~= nil,
    "B. the delta line nets the damage (+11 Spell Damage) (got "
    .. tostring(deltas) .. ")")
  check(deltas:find("-42 Healing", 1, true) ~= nil,
    "B. the delta line nets the healing (-42 Healing) (got "
    .. tostring(deltas) .. ")")
  check(deltas:find("Spell Power", 1, true) == nil,
    "B. the delta line names no Spell Power (got " .. tostring(deltas) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════
-- C. THE REVERSE DIRECTION — the combined item worn, the split
--    item in hand. Base invented "you'd give up 24% of your Spell
--    Power" (the worn 38 against the 159 pool) for a wearer whose
--    Spell Power word the candidate never touched. The fixed
--    reason speaks only of words that actually move.
-- ═══════════════════════════════════════════════════════════════════════
do
  local v, r = V.compareWeapon(EQ, CAND, true, protSpec(), true, nil, nil, TOTALS)
  print(("C. reverse pair: %s — %s"):format(tostring(v), tostring(r)))
  check(type(r) == "string" and r:find("Spell Power", 1, true) == nil,
    "C. no Spell Power claim in the reverse reason (got " .. tostring(r) .. ")")
  check(type(r) == "string" and r:find("24%", 1, true) == nil,
    "C. the invented 24% pool loss is gone (got " .. tostring(r) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════
-- D. A SECOND SpellPower-RANKING PROFILE — MAGE fire, Dungeon.
--    Identical wands but for the spell lines: worn split
--    (+30 Healing / +40 Spell Damage), candidate combined +50.
--    Netted the candidate gains +10 Spell Damage and +20 Healing;
--    base traded it off as "+Spell Power vs −Spell Damage".
-- ═══════════════════════════════════════════════════════════════════════
do
  local mageSpec = { class = "MAGE", weightsKey = "fire", level = 46, context = "dungeon",
    role = "spell", clientRole = "DAMAGER", profileSource = "talents",
    talentTree = "Fire", order = V.classRoleOrder("MAGE", "spell") }
  local mEq = { "Ember Wand of the Archmage", "Binds when picked up", "Wand",
    "40 - 75 Damage  Speed 1.80", "(31.9 damage per second)", "+8 Intellect",
    "Equip: Increases healing done by up to 30 and damage done by up to 40 for all magical spells and effects.",
    "Requires Level 44" }
  local mCand = { "Pyre Wand", "Binds when equipped", "Wand",
    "40 - 75 Damage  Speed 1.80", "(31.9 damage per second)", "+8 Intellect",
    "Equip: Increases damage and healing done by magical spells and effects by up to 50.",
    "Requires Level 42" }
  local mTotals = { bonusDamage = 200, bonusHealing = 100, level = 46,
    stats = { Intellect = 180, Spirit = 100, Stamina = 120, Armor = 800 } }
  local v, r = V.compareWeapon(mCand, mEq, true, mageSpec, true, nil, nil, mTotals)
  print(("D. mage pair: %s — %s"):format(tostring(v), tostring(r)))
  check(v == "UPGRADE", "D. the netted mage pair reads UPGRADE (got "
    .. tostring(v) .. ")")
  check(type(r) == "string" and r:find("Spell Power", 1, true) == nil,
    "D. the mage reason names no Spell Power (got " .. tostring(r) .. ")")
  local deltas = V.deltaText(V.statDeltas(V.statTable(mCand, "candidate"),
    V.statTable(mEq, "worn"), nil, V.profileFor(mageSpec)), 10)
  check(deltas:find("+10 Spell Damage", 1, true) ~= nil
      and deltas:find("+20 Healing", 1, true) ~= nil,
    "D. the mage delta line nets both words (got " .. tostring(deltas) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════
-- E. COMBINED ON BOTH SIDES — identical maces, combined 50 in
--    hand against combined 38 worn. The difference must net in
--    both words the sentence names, not in a lump word.
-- ═══════════════════════════════════════════════════════════════════════
do
  local bEq = { "Old Mace", "Binds when equipped", "One-Hand  Mace",
    "35 - 66 Damage  Speed 2.70", "(18.7 damage per second)", "+4 Stamina", "+6 Intellect",
    "Equip: Increases damage and healing done by magical spells and effects by up to 38.",
    "Requires Level 42" }
  local bCand = { "New Mace", "Binds when equipped", "One-Hand  Mace",
    "35 - 66 Damage  Speed 2.70", "(18.7 damage per second)", "+4 Stamina", "+6 Intellect",
    "Equip: Increases damage and healing done by magical spells and effects by up to 50.",
    "Requires Level 42" }
  local v, r = V.compareWeapon(bCand, bEq, true, protSpec(), true, nil, nil, TOTALS)
  print(("E. both-combined pair: %s — %s"):format(tostring(v), tostring(r)))
  check(v == "UPGRADE", "E. the both-combined pair reads UPGRADE (got "
    .. tostring(v) .. ")")
  local deltas = V.deltaText(V.statDeltas(V.statTable(bCand, "candidate"),
    V.statTable(bEq, "worn"), nil, V.profileFor(protSpec())), 10)
  check(deltas:find("+12 Spell Damage", 1, true) ~= nil
      and deltas:find("+12 Healing", 1, true) ~= nil,
    "E. the delta line nets +12 in both named words (got " .. tostring(deltas) .. ")")
  check(deltas:find("Spell Power", 1, true) == nil,
    "E. the delta line names no Spell Power (got " .. tostring(deltas) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════
-- F. THE WEIGHTED FOLD AND THE BRIDGE REMEDY — the four bridged
--    tables resolve with SPOW 0 (their HEAL intact), the fold's
--    live tables keep their prices, and a mixed pair resolves
--    through the weighted seam on the netted numbers.
-- ═══════════════════════════════════════════════════════════════════════
do
  local function load(name)
    local chunk = assert(loadfile(TOUCH .. name))
    return chunk("MightiePack", {})
  end
  load("Constants.lua")
  load("Weights.lua")

  local pSpell = V.weightsFor("PALADIN", "spell", "HEALER")
  check(pSpell ~= nil and pSpell.HEAL == 1.2 and pSpell.SPOW == 0,
    "F. PALADIN.spell: HEAL 1.2 stands, SPOW zeroed (got HEAL "
    .. tostring(pSpell and pSpell.HEAL) .. ", SPOW "
    .. tostring(pSpell and pSpell.SPOW) .. ")")
  local sHeal = V.weightsFor("SHAMAN", "resto", "HEALER")
  check(sHeal ~= nil and sHeal.HEAL == 1.0 and sHeal.SPOW == 0,
    "F. SHAMAN.healer: HEAL 1.0 stands, SPOW zeroed (got HEAL "
    .. tostring(sHeal and sHeal.HEAL) .. ", SPOW "
    .. tostring(sHeal and sHeal.SPOW) .. ")")
  local dSpell = V.weightsFor("DRUID", "spell", "HEALER")
  check(dSpell ~= nil and dSpell.HEAL == 1.0 and dSpell.SPOW == 0,
    "F. DRUID.spell: HEAL 1.0 stands, SPOW zeroed (got HEAL "
    .. tostring(dSpell and dSpell.HEAL) .. ", SPOW "
    .. tostring(dSpell and dSpell.SPOW) .. ")")
  local store = rawget(_G, "StatForge")
  local dTables = type(store) == "table" and store.Weights and store.Weights.DRUID
  check(type(dTables) == "table" and dTables.healer == dTables.spell,
    "F. DRUID.healer is the DRUID.spell table itself (the alias), "
    .. "so the one zeroing covers both keys")
  local prHeal = V.weightsFor("PRIEST", "holy", "HEALER")
  check(prHeal ~= nil and prHeal.HEAL == 0.8 and prHeal.SPOW == 0,
    "F. PRIEST.healer: HEAL 0.8 stands, SPOW zeroed (got HEAL "
    .. tostring(prHeal and prHeal.HEAL) .. ", SPOW "
    .. tostring(prHeal and prHeal.SPOW) .. ")")
  local tank = V.weightsFor("PALADIN", "tank", "TANK")
  check(tank ~= nil and tank.SPOW == 0.8 and tank.HEAL == 0,
    "F. PALADIN.tank is not bridged: SPOW 0.8 stands (the fold's live "
    .. "table), HEAL still 0 (got SPOW " .. tostring(tank and tank.SPOW)
    .. ", HEAL " .. tostring(tank and tank.HEAL) .. ")")

  -- Through the weighted seam (the legacy comparator, the reprice
  -- spec's instrument): the worn helm is split (+80 Healing /
  -- +27 Spell Damage, +2 Defense); the candidates are combined.
  -- WIN is the control — combined 38 nets +11 Spell Damage, and
  -- the weighted gain (11 x 0.8, beside +4 Stamina) outweighs the
  -- Defense loss on both trees. LOSE is the discrimination:
  -- combined 20 nets -7 Spell Damage (-5.6 weighted) against
  -- +1 Defense (+1.2), so the fixed seam resolves NOT_UPGRADE;
  -- the pre-fix seam priced the lump 20 as a pure gain and read
  -- UPGRADE.
  -- RE-PINNED (Prot priorities Part 1, Dec 13, 2026): the Defense
  -- deltas in these two fixtures shrank (+5 worn / +8 candidate
  -- became +2 / +3) because PALADIN.tank's Defense price rose
  -- 0.4 -> 1.2 in that package — at the old deltas both pairs fell
  -- inside the seam's 3:1 bar and stopped resolving, which would
  -- have disarmed this section's discrimination. The spell numbers
  -- — the section's actual subject — are untouched, and the shipped
  -- leg below still reads the losing pair on the same netted words.
  local WORN_SPLIT = { "Worn Helm", "Head", "Plate", "362 Armor", "+14 Stamina",
    "Equip: Increased Defense +2.",
    "Equip: Increases healing done by up to 80 and damage done by up to 27 for all magical spells and effects." }
  local CAND_WIN = { "Cand Helm Win", "Head", "Plate", "362 Armor", "+18 Stamina",
    "Equip: Increases damage and healing done by magical spells and effects by up to 38." }
  local CAND_LOSE = { "Cand Helm Lose", "Head", "Plate", "362 Armor", "+14 Stamina",
    "Equip: Increased Defense +3.",
    "Equip: Increases damage and healing done by magical spells and effects by up to 20." }
  V.LEGACY_DOMINANCE_DECIDES = true
  local vW, rW = V.evaluate({ canUse = true, line = CAND_WIN },
    { line = WORN_SPLIT }, protSpec(), nil, "head", TOTALS)
  print(("F. seam win: %s — %s"):format(tostring(vW), tostring(rW)))
  check(vW == "UPGRADE", "F. the netted winning pair upgrades through "
    .. "the weighted seam (got " .. tostring(vW) .. ")")
  check(type(rW) == "string"
      and rW:find("the weighted gain outweighs the Defense loss", 1, true) ~= nil,
    "F. the seam names the weighted resolution (got " .. tostring(rW) .. ")")
  local vL, rL = V.evaluate({ canUse = true, line = CAND_LOSE },
    { line = WORN_SPLIT }, protSpec(), nil, "head", TOTALS)
  print(("F. seam lose: %s — %s"):format(tostring(vL), tostring(rL)))
  check(vL == "NOT_UPGRADE", "F. the netted losing pair is NOT_UPGRADE "
    .. "through the weighted seam — the lump read UPGRADE here (got "
    .. tostring(vL) .. ")")
  check(type(rL) == "string"
      and rL:find("the weighted loss outweighs the Defense gain", 1, true) ~= nil,
    "F. the seam names the weighted loss (got " .. tostring(rL) .. ")")
  V.LEGACY_DOMINANCE_DECIDES = false
  -- The shipped path on the losing pair: a Trade-off whose words
  -- are the netted ones — no Spell Power claim anywhere.
  local vS, rS = V.evaluate({ canUse = true, line = CAND_LOSE },
    { line = WORN_SPLIT }, protSpec(), nil, "head", TOTALS)
  print(("F. shipped lose: %s — %s"):format(tostring(vS), tostring(rS)))
  check(vS == "TRADE_OFF", "F. the shipped path reads the losing pair "
    .. "a Trade-off (got " .. tostring(vS) .. ")")
  check(type(rS) == "string" and rS:find("7 Spell Damage", 1, true) ~= nil,
    "F. the shipped reason nets the damage (7 Spell Damage) (got "
    .. tostring(rS) .. ")")
  check(type(rS) == "string" and rS:find("Spell Power", 1, true) == nil,
    "F. the shipped reason names no Spell Power (got " .. tostring(rS) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════
-- G. THE CASTER GATE'S FOUR SHAPES — through the real Caster
--    model (C.judge). The gate now refuses on excess healing:
--    combined shapes carry none, so they keep their model
--    verdicts; genuinely healing-dedicated shapes still refuse.
-- ═══════════════════════════════════════════════════════════════════════
do
  local pkg = {}
  assert(loadfile(root .. "/MightiePack/Modules/Models/Physical.lua"))("MightiePack", pkg)
  assert(loadfile(root .. "/MightiePack/Modules/Models/Tank.lua"))("MightiePack", pkg)
  local C = assert(loadfile(root .. "/MightiePack/Modules/Models/Caster.lua"))("MightiePack", pkg)
  check(type(C) == "table" and type(C.judge) == "function",
    "G. the Caster model loads")
  local spec = { class = "MAGE", weightsKey = "fire", level = 46, context = "dungeon" }
  local totals = { level = 46, pool = 6500, regenCasting = 40, crit = 15.0,
    bonusHealing = 0, bonusDamage = 200, haste = 0,
    stats = { Strength = 40, Agility = 50, Stamina = 120, Intellect = 180,
      Spirit = 100, Armor = 800 },
    caster = { spellPower = 200, crit = 15.0, hit = 0, haste = 0, level = 46 } }

  local r1 = C.judge({ Healing = 38, SpellDamage = 38 },
    { Healing = 20, SpellDamage = 20 }, spec, totals)
  print(("G. combined vs combined: %s"):format(tostring(type(r1) == "table" and r1.state or r1)))
  check(type(r1) == "table",
    "G. combined vs combined keeps its model verdict (excess 0 vs 0)")
  local r2 = C.judge({ SpellDamage = 50 },
    { Healing = 38, SpellDamage = 38 }, spec, totals)
  print(("G. pure damage vs combined: %s"):format(tostring(type(r2) == "table" and r2.state or r2)))
  check(type(r2) == "table",
    "G. pure damage vs combined keeps its model verdict (excess 0 vs 0)")
  local r3, w3, c3 = C.judge({ Healing = 80, SpellDamage = 27 },
    { Healing = 38, SpellDamage = 38 }, spec, totals)
  print(("G. split vs combined: %s"):format(tostring(w3)))
  check(r3 == nil and c3 == "moves_unpriced"
      and type(w3) == "string" and w3:find("Healing", 1, true) ~= nil,
    "G. split vs combined still refuses: the candidate's excess "
    .. "healing (80 - 27 = 53 against 0) really moves (got "
    .. tostring(w3) .. ")")
  local r4, w4, c4 = C.judge({ Healing = 55 },
    { Healing = 38, SpellDamage = 38 }, spec, totals)
  print(("G. pure healing vs combined: %s"):format(tostring(w4)))
  check(r4 == nil and c4 == "moves_unpriced",
    "G. pure healing vs combined still refuses: excess 55 against 0 "
    .. "(got " .. tostring(w4) .. ")")
end

if failed > 0 then
  io.stderr:write(("touchstone_combined_spell_line_spec: %d of %d failed\n"):format(failed, checks))
  os.exit(1)
end
print(("touchstone_combined_spell_line_spec: %d checks ok"):format(checks))
