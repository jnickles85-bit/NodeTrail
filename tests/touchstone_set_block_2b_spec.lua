-- touchstone_set_block_2b_spec.lua — set-bonus tier-delta pricing + disclosure
-- (Phase 2B, Dec 25 2026).
--
-- Phase 2A admitted a pair only when #crossingTiers == 0. Phase 2B fills the
-- crossing branch, on the owner-ruled Option A:
--   * a crossing tier whose body PRICES as a stat word some weight table keys
--     folds into the side it lands on (gained -> candStats, lost -> eqStats —
--     never a subtraction) and is disclosed through d.setBonus, the arithmetic
--     tag and (when it tipped the verdict) a headline clause;
--   * a crossing tier that NAMES a stat the engine cannot price (a resistance,
--     Haste, a status-resist sentence) leaves the pair judged on its own stats
--     and stays in the partial-read note;
--   * a proc / activated / unplaceable crossing tier fails the pair CLOSED,
--     naming that exact tier line.
--
-- Red on the 2A base (e90d165): every crossing pair refused there.
--
-- Run from the repo root:  lua5.1 tests/touchstone_set_block_2b_spec.lua

local here = (arg and arg[0] or "tests/touchstone_set_block_2b_spec.lua"):match("^(.*)[/\\][^/\\]*$") or "."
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

_G.UnitLevel = function() return 28 end
assert(loadfile(TOUCH .. "Constants.lua"))()
assert(loadfile(TOUCH .. "Weights.lua"))()
assert(loadfile(TOUCH .. "ChestAdvisor/StatOrders.lua"))()
local V = assert(loadfile(TOUCH .. "ChestAdvisor/Verdict.lua"))()
_G.Verdict = V
local A = assert(loadfile(TOUCH .. "ChestAdvisor/Arbitration.lua"))()
_G.Arbitration = A

local SP = { class = "PRIEST", weightsKey = "holy", context = "dungeon", level = 28 }

local function copy(t) local o = {} for i = 1, #t do o[i] = t[i] end return o end
local function withHeader(base, header, needle)
  local c = copy(base)
  for i, l in ipairs(c) do
    if type(l) == "string" and l:find(needle or "(0/5)", 1, true) ~= nil then c[i] = header; break end
  end
  return c
end

local SANDALS = {
  "Violet Sorcerer's Sandals", "Cloth", "23 Armor", "+5 Intellect", "+4 Spirit",
  "Violet Sorcerer's Vestments (0/5)",
  "Violet Sorcerer's Collar", "Violet Sorcerer's Mantle",
  "Violet Sorcerer's Robes", "Violet Sorcerer's Leggings",
  "(2) Set: +5 Shadow Resistance", "(3) Set: +10 Intellect",
  "(4) Set: Restores 40 mana over 10 sec.", "(5) Set: Increases healing done by up to 30.",
}
local SANDALS_25 = withHeader(SANDALS, "Violet Sorcerer's Vestments (2/5)")
local SANDALS_15 = withHeader(SANDALS, "Violet Sorcerer's Vestments (1/5)")
local SLIPPERS = { "Glinteye Slippers", "Cloth", "20 Armor", "+3 Intellect", "+2 Spirit" }
local MANTLE_25 = {
  "Violet Sorcerer's Mantle", "Cloth", "20 Armor", "+3 Intellect", "+2 Spirit",
  "Violet Sorcerer's Vestments (2/5)",
  "Violet Sorcerer's Collar", "Violet Sorcerer's Mantle",
  "Violet Sorcerer's Robes", "Violet Sorcerer's Leggings",
  "(2) Set: +5 Shadow Resistance", "(3) Set: +10 Intellect",
  "(4) Set: Restores 40 mana over 10 sec.", "(5) Set: Increases healing done by up to 30.",
}
local SASH = {
  "Rotmender's Sash", "Waist", "27 Armor", "+5 Intellect", "+3 Spirit",
  "Rotmender's Raiment (1/5)",
  "Rotmender's Cowl", "Rotmender's Mantle", "Rotmender's Robes",
  "Rotmender's Sash", "Rotmender's Sandals",
  "(2) Set: +10 Intellect", "(3) Set: Restores 30 mana over 10 sec.",
  "(4) Set: Increases healing done by up to 20.", "(5) Set: +5 Spirit",
}
local SASH_25 = withHeader(SASH, "Rotmender's Raiment (2/5)", "(1/5)")
local SASH_35 = withHeader(SASH, "Rotmender's Raiment (3/5)", "(1/5)")
local ARUGAL = { "Belt of Arugal", "Leather", "22 Armor", "+6 Intellect", "+2 Spirit" }
local PLAIN_WAIST = { "Plain Belt", "Waist", "20 Armor", "+4 Intellect", "+2 Spirit" }

-- Safe wrappers so a build WITHOUT Phase 2B fails the 2B checks instead of
-- aborting on the first nil call (red-on-base evidence).
local function plan(cand, worn)
  if type(V.setBlockPlan) ~= "function" then
    return { allowed = false, crossingTiers = {}, pricedTiers = {}, namedTiers = {}, __missing = true }
  end
  return V.setBlockPlan(cand, worn)
end
local function rec(p)
  if type(V.setBonusRecord) ~= "function" then return nil end
  return V.setBonusRecord(p)
end
local function tag(p)
  if type(V.setBonusTag) ~= "function" then return "" end
  return V.setBonusTag(p) or ""
end

-- A one-crossing fixture: candidate (1/5) crosses tier (2) only.
local function oneCross(tierLine)
  local t = { "Probe Sandals", "Cloth", "23 Armor", "+5 Intellect", "+4 Spirit",
    "Probe Vestments (1/5)", "Probe Piece", tierLine }
  return t
end

-- ═══ A. PRICING — the three Option A buckets ═════════════════════════════
do
  -- priced: a stat word some weight table keys
  local p = plan(oneCross("(2) Set: +10 Intellect"), SLIPPERS)
  check(p.allowed == true and #p.pricedTiers == 1 and #p.namedTiers == 0
    and p.pricedTiers[1].k == 2 and p.pricedTiers[1].direction == "gained"
    and p.pricedTiers[1].stats.Intellect == 10,
    "A1. a stat tier prices (tier (2), +10 Intellect -> priced, gained)")
  check(p.blockingTier == nil, "A2. a priced crossing tier does not block")

  -- named-not-priced: a KNOWN word with no weight key
  p = plan(oneCross("(2) Set: +5 Shadow Resistance"), SLIPPERS)
  check(p.allowed == true and #p.pricedTiers == 0 and #p.namedTiers == 1
    and p.namedTiers[1].k == 2,
    "A3. a resistance tier is named-not-priced: judged on stats, not folded")
  p = plan(oneCross("(2) Set: +5 All Resistances"), SLIPPERS)
  check(p.allowed == true and #p.pricedTiers == 0 and #p.namedTiers == 1,
    "A4. 'all resistances' (six unpriced words, one line) is named-not-priced")
  p = plan(oneCross("(2) Set: +12 Haste Rating"), SLIPPERS)
  check(p.allowed == true and #p.pricedTiers == 0 and #p.namedTiers == 1,
    "A5. Haste has no weight key: named-not-priced")
  p = plan(oneCross("(2) Set: Reduces the hit chance of Silence effects against you by 4%."), SLIPPERS)
  check(p.allowed == true and #p.pricedTiers == 0 and #p.namedTiers == 1,
    "A6. a status-resist sentence (parseLine_'s 'named' kind) is named-not-priced")

  -- effect: fails closed, naming the line
  p = plan(oneCross("(2) Set: Restores 30 mana over 10 sec."), SLIPPERS)
  check(p.allowed == false and p.blockingTier ~= nil and p.blockingTier.k == 2
    and p.blockingTier.line == "(2) Set: Restores 30 mana over 10 sec."
    and tostring(p.reason):find("Restores 30 mana", 1, true) ~= nil,
    "A7. an activated sentence fails closed and names the crossing tier line")
  p = plan(oneCross("(2) Set: Use: Restores 50 mana."), SLIPPERS)
  check(p.allowed == false and p.blockingTier ~= nil,
    "A8. a 'Use:' tier body is NOT re-framed with an Equip: prefix — it blocks")
  p = plan(oneCross("(2) Set: Equip: +10 Intellect"), SLIPPERS)
  check(p.allowed == false and p.blockingTier ~= nil,
    "A9. an 'Equip: +N Word' tier body is the proc shape — it blocks (fail closed)")
  p = plan(oneCross("(2) Set: Unique-Equipped"), SLIPPERS)
  check(p.allowed == false and p.blockingTier ~= nil,
    "A10. structural chrome on a tier line blocks")

  -- the Equip: retry: grammars that anchor on ^equip: still read
  p = plan(oneCross("(2) Set: Increases healing done by up to 42 and damage done by up to 14 for all magical spells and effects."), SLIPPERS)
  check(p.allowed == true and #p.pricedTiers == 1
    and p.pricedTiers[1].stats.Healing == 42
    and p.pricedTiers[1].stats.SpellDamage == 14,
    "A11. the Equip: retry reads the two-stat healing+damage sentence (both halves)")
  p = plan(oneCross("(2) Set: Equip: Increases healing done by spells and effects by up to 20."), SLIPPERS)
  check(p.allowed == true and #p.pricedTiers == 1
    and p.pricedTiers[1].stats.Healing == 20,
    "A12. an 'Equip:'-prefixed tier body that anchors on ^equip: prices")
  p = plan(oneCross("(2) Set: Improves your chance to hit with spells by 1%."), SLIPPERS)
  check(p.allowed == true and #p.pricedTiers == 1
    and p.pricedTiers[1].stats.Hit == 10,
    "A13. a percent sentence lifts through ratingFromPercent (1% hit -> 10 Hit)")
  p = plan(oneCross("(2) Set: +0.4% hit"), SLIPPERS)
  check(p.allowed == true and #p.pricedTiers == 1
    and p.pricedTiers[1].stats.Hit == 4,
    "A14. the decimal rating lift reads unchanged (0.4% hit -> 4 Hit)")
  p = plan(oneCross("(2) Set: Increases attack power by 12."), SLIPPERS)
  check(p.allowed == true and #p.pricedTiers == 1
    and p.pricedTiers[1].stats.AttackPower == 12,
    "A15. the ap sentence prices (stat_sentence strips the optional equip:)")
end

-- ═══ B. THE FOLD — where the delta lands ═════════════════════════════════
do
  check(type(V.pairStatTables) == "function", "B0. Verdict.pairStatTables exists")
  if type(V.pairStatTables) == "function" then
    -- gained tier: candStats carries cand_base + tier; eqStats untouched
    local cand, eq, p = V.pairStatTables(SANDALS_25, SLIPPERS)
    check(type(cand) == "table" and cand.Intellect == 15 and cand.Spirit == 4,
      "B1. a GAINED tier adds into candStats (5 base + 10 tier = 15 Int)")
    check(type(eq) == "table" and eq.Intellect == 3 and eq.Spirit == 2,
      "B2. the equipped side is untouched by a gained tier")
    check(p ~= nil and p.allowed == true and #p.pricedTiers == 1,
      "B3. the plan reports the priced tier")
    -- the block's own lines are still read: the tier is not counted twice
    check(cand.Intellect == 15, "B4. the tier is added ONCE (no double parse)")

    -- lost tier: eqStats carries worn_base + tier; candStats never goes negative
    local cand2, eq2, p2 = V.pairStatTables(ARUGAL, SASH_25)
    check(type(eq2) == "table" and eq2.Intellect == 15 and eq2.Spirit == 3,
      "B5. a LOST tier adds into eqStats (5 base + 10 tier = 15 Int)")
    check(type(cand2) == "table" and cand2.Intellect == 6 and cand2.Spirit == 2,
      "B6. the candidate's own table is never subtracted from")
    local neg = false
    for w, v in pairs(eq2) do if type(v) == "number" and v < 0 then neg = true end end
    for w, v in pairs(cand2) do if type(v) == "number" and v < 0 then neg = true end end
    check(not neg, "B7. every stat stays non-negative (dominance/total/poolFloor assume it)")
    check(p2 ~= nil and #p2.pricedTiers == 1 and p2.pricedTiers[1].direction == "lost",
      "B8. the plan reports a lost priced tier")

    -- named-not-priced crossing: nothing folded
    local cand3, eq3 = V.pairStatTables(SANDALS_15, SLIPPERS)
    check(cand3.Intellect == 5 and cand3.ShadowResistance == nil and eq3.Intellect == 3,
      "B9. a named-not-priced tier folds NOTHING (cand 5 Int, no ShadowResistance carried)")

    -- zero-delta pair: byte-identical to a non-set pair
    local cand4, eq4 = V.pairStatTables(ARUGAL, SASH)
    local bare = { "Rotmender's Sash", "Waist", "27 Armor", "+5 Intellect", "+3 Spirit" }
    local cand5, eq5 = V.pairStatTables(ARUGAL, bare)
    check(cand4.Intellect == cand5.Intellect and eq4.Intellect == eq5.Intellect
      and eq4.Spirit == eq5.Spirit,
      "B10. a zero-delta pair's tables equal the block-less twin's")

    -- the enchanted lost bonus stays OUT of wornEnchantBonus: a worn enchant
    -- cannot be waved off, and a lost tier cannot be forgiven as one either.
    local wornEnc = copy(SASH_25)
    wornEnc[#wornEnc + 1] = "Enchanted: Intellect +4"
    local cand6, eq6 = V.pairStatTables(ARUGAL, wornEnc)
    check(eq6.Intellect == 19, "B11. worn base + enchant + lost tier all add (5+4+10 = 19)")
  end
end

-- ═══ C. THE VERDICT, THE CLAUSE AND d.setBonus ═══════════════════════════
do
  -- a lost tier that TIPS the verdict (no tier: TRADE_OFF; with it: NOT_UPGRADE)
  local v, r, d = V.evaluate(ARUGAL, SASH_25, SP, nil, "Waist")
  check(v == "NOT_UPGRADE", "C1. the lost tier (2) tips the pair to NOT_UPGRADE (got " .. tostring(v) .. ")")
  check(type(r) == "string" and r:find("— breaks (2) Rotmender's Raiment (-10 Int)", 1, true) ~= nil,
    "C2. the headline carries the tipped clause (got " .. tostring(r) .. ")")
  check(type(d) == "table" and type(d.setBonus) == "table"
    and d.setBonus.setName == "Rotmender's Raiment"
    and d.setBonus.direction == "lost" and d.setBonus.tier == 2
    and d.setBonus.fromCount == 2 and d.setBonus.toCount == 1
    and d.setBonus.statText == "-10 Int"
    and type(d.setBonus.stats) == "table" and d.setBonus.stats.Intellect == -10,
    "C3. d.setBonus carries the tier transition and the signed delta")
  check(type(d) == "table" and type(d.setBonus) == "table"
    and d.setBonus.tipped == true and d.setBonus.baseVerdict == "TRADE_OFF",
    "C4. tipped=true and baseVerdict is the verdict WITHOUT the delta (got "
      .. tostring(type(d) == "table" and d.setBonus and d.setBonus.baseVerdict) .. ")")

  -- the same lost tier that does NOT tip: judged either way, no headline clause
  local v2, r2, d2 = V.evaluate(PLAIN_WAIST, SASH_25, SP, nil, "Waist")
  check(v2 == "NOT_UPGRADE" and type(r2) == "string" and r2:find("breaks", 1, true) == nil,
    "C5. a lost tier that does not tip adds no headline clause (got " .. tostring(r2) .. ")")
  check(type(d2) == "table" and type(d2.setBonus) == "table"
    and d2.setBonus.tipped == false and d2.setBonus.baseVerdict == "NOT_UPGRADE",
    "C6. tipped=false, baseVerdict equals the verdict (ablation ran, same answer)")

  -- a gained tier: folded into the candidate, disclosed, not tipped
  local v3, r3, d3 = V.evaluate(SANDALS_25, SLIPPERS, SP, nil, "Feet")
  check(v3 == "UPGRADE", "C7. candidate (2/5) judges UPGRADE (got " .. tostring(v3) .. ")")
  check(type(d3) == "table" and type(d3.setBonus) == "table"
    and d3.setBonus.direction == "gained" and d3.setBonus.tier == 3
    and d3.setBonus.fromCount == 0 and d3.setBonus.toCount == 3
    and d3.setBonus.statText == "+10 Int" and d3.setBonus.tipped == false,
    "C8. d.setBonus: gained tier 3, 0 -> 3, +10 Int, not tipped")
  -- the arithmetic tag the detail line carries
  local p3 = V.setBlockPlan(SANDALS_25, SLIPPERS)
  check(tag(p3) == " (incl. +10 Int from (3) Set)",
    "C9. the compact tag reads ' (incl. +10 Int from (3) Set)' (got '" .. tag(p3) .. "')")
  local pLost = V.setBlockPlan(ARUGAL, SASH_25)
  check(tag(pLost) == " (incl. -10 Int from (2) Set)",
    "C10. the lost tag is signed from the candidate's side (got '" .. tag(pLost) .. "')")

  -- zero-delta pairs: no record, no clause, verdict identical to the twin
  local v4, r4, d4 = V.evaluate(ARUGAL, SASH, SP, nil, "Waist")
  local bare = { "Rotmender's Sash", "Waist", "27 Armor", "+5 Intellect", "+3 Spirit" }
  local v5, r5 = V.evaluate(ARUGAL, bare, SP, nil, "Waist")
  check(v4 == v5 and r4 == r5, "C11. a zero-delta pair's verdict is identical to its block-less twin")
  check(type(d4) ~= "table" or d4.setBonus == nil, "C12. a zero-delta pair attaches no d.setBonus")

  -- named-not-priced only: judged on stats, no set record
  local v6, r6, d6 = V.evaluate(SANDALS_15, SLIPPERS, SP, nil, "Feet")
  local v6b, r6b = V.evaluate({ "Violet Sorcerer's Sandals", "Cloth", "23 Armor", "+5 Intellect", "+4 Spirit" }, SLIPPERS, SP, nil, "Feet")
  check(v6 == v6b and r6 == r6b and v6 ~= "UNKNOWN",
    "C13. a named-not-priced-only crossing judges exactly like the block-less twin")
  check(type(d6) ~= "table" or d6.setBonus == nil,
    "C14. a named-not-priced crossing attaches no d.setBonus")
end

-- ═══ D. DISCLOSURE — priced tiers are never claimed ignored ═══════════════
do
  local function seenOf(ign)
    local s = {}
    for _, l in ipairs(ign or {}) do s[l] = true end
    return s
  end
  local s25 = seenOf(V.ignoredLines(SANDALS_25, SLIPPERS))
  check(s25["(3) Set: +10 Intellect"] == nil,
    "D1. the PRICED crossing tier line is excluded from ignoredLines")
  check(s25["(2) Set: +5 Shadow Resistance"] == true
    and s25["Violet Sorcerer's Vestments (2/5)"] == true
    and s25["(4) Set: Restores 40 mana over 10 sec."] == true,
    "D2. the named crossing tier, the header and the inert tiers stay disclosed")
  local sLost = seenOf(V.ignoredLines(ARUGAL, SASH_25))
  check(sLost["(2) Set: +10 Intellect"] == nil and sLost["Rotmender's Raiment (2/5)"] == true,
    "D3. the lost priced tier is excluded; its header stays disclosed")

  -- the partial-read note names the named-not-priced crossing tier (the note
  -- quotes the first two real lines and counts the rest, so the pin is the
  -- list itself plus the note's own non-empty disclosure)
  local ign15 = V.ignoredLines(SANDALS_15, SLIPPERS)
  local seen15 = {}
  for _, l in ipairs(ign15 or {}) do seen15[l] = true end
  check(seen15["(2) Set: +5 Shadow Resistance"] == true,
    "D4. the named-not-priced crossing tier stays in ignoredLines (the partial-read channel)")
  local note = V.partialNote(ign15, nil)
  check(type(note) == "string" and note:find("partial read:", 1, true) ~= nil
    and note:find("Violet Sorcerer's Vestments (1/5)", 1, true) ~= nil,
    "D4b. the partial-read note discloses the block (got " .. tostring(note) .. ")")

  -- statTable honours the same carve the verdict used
  local st, noteC = V.statTable(SANDALS_15, "candidate", nil,
    V.setBlockCarveOut(SANDALS_15, SLIPPERS))
  check(type(st) == "table" and st.Intellect == 5 and noteC == nil,
    "D5. statTable with the plan's carve reads the item's own stats (5 Int), no note")
end

-- ═══ E. REFUSALS name the exact crossing tier line ═══════════════════════
do
  local v, r = V.evaluate(ARUGAL, SASH_35, SP, nil, "Waist")
  check(v == "UNKNOWN" and type(r) == "string"
    and r:find("cannot classify: (3) Set: Restores 30 mana over 10 sec.", 1, true) ~= nil
    and r:find("on the equipped item", 1, true) ~= nil,
    "E1. a worn effect tier refuses naming the tier line on the equipped item (got " .. tostring(r) .. ")")
  local cand35 = withHeader(SANDALS, "Violet Sorcerer's Vestments (3/5)")
  local v2, r2 = V.evaluate(cand35, SLIPPERS, SP, nil, "Feet")
  check(v2 == "UNKNOWN" and type(r2) == "string"
    and r2:find("cannot classify: (4) Set: Restores 40 mana over 10 sec.", 1, true) ~= nil
    and r2:find("on the hovered item", 1, true) ~= nil,
    "E2. a hovered effect tier refuses naming the tier line on the hovered item (got " .. tostring(r2) .. ")")
  -- the header is NOT what the refusal names any more
  check(not tostring(r2):find("Violet Sorcerer's Vestments (3/5)", 1, true),
    "E3. the refusal names the crossing tier line, not the set header")
end

-- ═══ F. MULTI-TIER: two priced tiers, one record ═════════════════════════
do
  local multi = {
    "Probe Sandals", "Cloth", "23 Armor", "+5 Intellect",
    "Probe Vestments (2/5)", "Probe Piece",
    "(2) Set: +5 Intellect", "(3) Set: +10 Intellect",
    "(4) Set: Restores 40 mana over 10 sec.",
  }
  local p = plan(multi, SLIPPERS)
  check(p.allowed == true and #p.pricedTiers == 2
    and p.pricedTiers[1].k == 2 and p.pricedTiers[2].k == 3,
    "F1. two priced crossing tiers both fold")
  local r = rec(p)
  check(type(r) == "table" and r.tier == 3 and r.statText == "+15 Int"
    and #r.tiers == 2 and r.tiers[1].statText == "+5 Int" and r.tiers[2].statText == "+10 Int",
    "F2. one record: tier = the highest priced tier, text sums both (got "
      .. tostring(r and r.statText) .. ")")
  check(tag(p) == " (incl. +15 Int from (2), (3) Set)",
    "F3. the tag lists both tiers (got '" .. tag(p) .. "')")
  local cand = nil
  if type(V.pairStatTables) == "function" then
    cand = V.pairStatTables(multi, SLIPPERS)
  end
  check(type(cand) == "table" and cand.Intellect == 20,
    "F4. both tiers fold into candStats (5 + 5 + 10 = 20)")
end

-- ═══ G. THE TOOLTIP'S DETAIL ARITHMETIC carries the tag ══════════════════
do
  local C = dofile(root .. "/tests/support/wowclient.lua")
  C.Install({ width = 1920, height = 1080 })
  tinsert = table.insert
  tremove = table.remove
  wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
  MightiePackDB = { modules = {} }
  StatForgeDB = { ui = { scale = 1 }, firstUse = false }
  ChestAdvisorDB = { gearFor = "auto", context = "dungeon", role = {} }
  local pkg = { PackVersion = function() return "0.5.0" end,
    Print = function() end }
  _G.MightiePack = pkg
  InCombatLockdown = function() return false end
  UnitAffectingCombat = function() return false end
  TooltipDataProcessor = { AddTooltipPostCall = function() end }
  Enum = { TooltipDataType = { Item = 0 } }
  CreateColor = function(r, g, b)
    return { GetRGB = function() return r, g, b end }
  end
  UnitClass = function() return "Priest", "PRIEST", 5 end
  UnitLevel = function() return 28 end
  UnitName = function() return "Mightie" end
  UnitStat = function() return 60, 60, 20, 0 end
  UnitArmor = function() return 100, 200 end
  GetSpellBonusHealing = function() return 40 end
  GetSpellBonusDamage = function() return 30 end
  UnitPowerMax = function() return 1500 end
  GetManaRegen = function() return 80, 4.5 end
  GetSpellCritChance = function() return 5 end
  UnitSpellHaste = function() return 0 end
  UnitHPPerStamina = function() return 10 end
  UnitBuff = function() return nil end
  C_SpecializationInfo = {
    GetSpecialization = function() return 1 end,
    GetSpecializationInfo = function() return 1, "Priest", "", 0, "HEALER", "HEALER" end,
  }
  GetInventoryItemLink = function() return nil end
  C_Item = {
    GetItemInfoInstant = function(id) return id, "Item " .. tostring(id), nil, "INVTYPE_FEET", 0, 4, 4 end,
    GetItemInfo = function(link)
      local id = tonumber(tostring(link):match("item:(%d+)") or "")
      if id == 9101 then return "Glinteye Slippers" end
      return nil
    end,
    GetItemStats = function() return {} end,
  }
  C_PlayerInfo = { CanUseItem = function() return true end }
  C_TooltipInfo = { GetHyperlink = function() return nil end }

  for _, name in ipairs({
    "Bootstrap.lua", "Constants.lua", "Weights.lua", "UI.lua",
    "UpgradesTab.lua", "LogTab.lua",
    "ChestAdvisor/Marks.lua", "ChestAdvisor/Verdict.lua",
    "ChestAdvisor/StatOrders.lua",
    "ChestAdvisor/Arbitration.lua", "ChestAdvisor/ChestAdvisor.lua",
    "GearAPI.lua",
  }) do
    local chunk, err = loadfile(TOUCH .. name)
    check(chunk ~= nil, "loadfile " .. name .. ": " .. tostring(err))
    if chunk then
      local ok, e = pcall(chunk, "MightiePack", pkg)
      check(ok, "load " .. name .. ": " .. tostring(e))
    end
  end
  local CA = _G.ChestAdvisor
  local UI = type(CA) == "table" and CA._tooltipUI or nil
  check(type(UI) == "table" and type(UI.weighted) == "function",
    "G1. the vendored ChestAdvisor + tooltip UI loaded")
  if type(UI) == "table" then
    local WORN_LINK = "item:9101:0:0:0:0:0:0:0:28:0:0:0:0"
    -- the weighted detail line (a priced tier crossed: +10 Int folded in)
    local row = {
      id = 9102, lines = SANDALS_25, chestWornLines = SLIPPERS,
      wornLink = WORN_LINK, verdict = "UPGRADE", weighted = 3.2,
      profile = "Holy", class = "PRIEST", role = "spell",
    }
    local w = UI.weighted(row, nil, nil)
    check(type(w) == "table" and type(w.detail) == "string",
      "G2. TOOLTIP_UI.weighted renders a detail line (got " .. tostring(w and w.detail) .. ")")
    check(type(w) == "table" and type(w.detail) == "string"
      and w.detail:find("+12 Int", 1, true) ~= nil
      and w.detail:find("(incl. +10 Int from (3) Set)", 1, true) ~= nil,
      "G3. the detail arithmetic INCLUDES the tier (+12 Int, not +2) and carries the tag (got "
        .. tostring(w and w.detail) .. ")")

    -- a zero-delta pair: no tag, and the delta is the item's own
    local row0 = {
      id = 9103, lines = SANDALS, chestWornLines = SLIPPERS,
      wornLink = WORN_LINK, verdict = "UPGRADE", weighted = 3.2,
      profile = "Holy", class = "PRIEST", role = "spell",
    }
    local w0 = UI.weighted(row0, nil, nil)
    check(type(w0) == "table" and type(w0.detail) == "string"
      and w0.detail:find("incl.", 1, true) == nil,
      "G4. a zero-delta set pair's detail carries NO tag (got " .. tostring(w0 and w0.detail) .. ")")
  end
end

if failed == 0 then
  print(string.format("touchstone_set_block_2b_spec: %d check(s), 0 failed", checks))
  print("touchstone_set_block_2b_spec: ok")
else
  print(string.format("touchstone_set_block_2b_spec: %d of %d check(s) failed", failed, checks))
  os.exit(1)
end
