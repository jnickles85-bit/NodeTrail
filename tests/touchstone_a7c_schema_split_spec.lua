-- touchstone_a7c_schema_split_spec.lua — A7(c) weight-key schema split
-- (card t_448207fc; design 2026-12-16-a7c-schema-split-design.md, Lena, card
-- t_221f6df5; spec 2026-12-15-verdict-core-spec-APPROVED.md §11 A7(c) / §12).
--
-- The split: BARM (BonusArmor) and BLC (BlockChance) join WEIGHT_KEYS (28 keys),
-- BARM right after ARMOR and BLC right after BLOCK; the two WEIGHT_KEY_FOR_WORD
-- overrides that folded the words onto ARMOR/BLOCK retire; every table mirrors
-- BARM := ARMOR and BLC := BLOCK; Verdict.WEIGHT_SCHEMA_ONLY holds both words
-- out of every decision channel. This spec proves the split changes no number
-- and no shipped verdict.
--
-- Pins:
--   AC1  WEIGHT_KEYS / GearAPI.GetStatKeys are the exact 28-key list, order kept.
--   AC2  WEIGHT_WORD maps BARM->"BonusArmor", BLC->"BlockChance"; the only
--        WEIGHT_KEY_FOR_WORD override left is SpellDamage->"SPOW".
--   AC3  Every class+spec table (20 keys over 18 table objects, measured from
--        the shipped file — the note's "21" counts one alias twice) carries 28
--        numeric keys, mirrors BARM==ARMOR and BLC==BLOCK, and none of the 26
--        pre-split keys differs from the committed 17298ce snapshot
--        (tests/fixtures/touchstone_weights_at_17298ce.lua).
--   AC4  weightsFor accepts the shipped pack; deleting BARM, then BLC, from any
--        one table makes weightsFor return nil for that class/spec (no
--        default-to-zero, no partial acceptance).
--   AC5  WEIGHT_SCHEMA_ONLY = { BonusArmor = true, BlockChance = true };
--        proofTerms for PALADIN.tank / WARRIOR.tank equal the base lists and
--        name neither word; tankWeaponOrder("PALADIN", nil, "TANK") equals the
--        pinned list; rankedCore on pairs moving BonusArmor / BlockChance
--        returns the base outputs (no OFF term).
--   AC6  Reverse-tier B-floor reads the new keys at the old numbers: shipped
--        PALADIN.tank BARM/BLC are 0.35 / 0.5; substituted tables show the
--        gain weight comes from BARM and BLC, not ARMOR and BLOCK.
--   AC7  Base-captured probes (captured at 17298ce, recorded below) match at
--        head: three pairs on PALADIN.tank (BonusArmor swap, BlockChance swap,
--        Block-only tiebreak).
--   AC8  Fail-closed invariant: every word the Tank model classifies "priced"
--        resolves through WEIGHT_KEY_FOR_WORD to a key in WEIGHT_KEYS; every
--        key in WEIGHT_WORD is in WEIGHT_KEYS. The parser vocabulary is walked
--        the way am1_tank_survival_spec.lua:87-118 reads it.
--
-- Run from the repo root:  lua5.1 tests/touchstone_a7c_schema_split_spec.lua

local here = (arg and arg[0] or "tests/touchstone_a7c_schema_split_spec.lua"):match("^(.*)[/\\][^/\\]*$") or "."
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
assert(loadfile(TOUCH .. "Constants.lua"))()
assert(loadfile(TOUCH .. "Weights.lua"))()
local V = assert(loadfile(TOUCH .. "ChestAdvisor/Verdict.lua"))()
_G.Verdict = V
local GearAPI = assert(loadfile(TOUCH .. "GearAPI.lua"))("MightiePack", {})
local pkg = { Models = {} }
local T = assert(loadfile(root .. "/MightiePack/Modules/Models/Tank.lua"))("MightiePack", pkg)
check(type(V) == "table" and type(V.weightsFor) == "function", "setup: Verdict loads")
check(type(GearAPI) == "table" and type(GearAPI.GetStatKeys) == "function", "setup: GearAPI loads")
check(type(T) == "table" and type(T.wordClass) == "function", "setup: Tank loads")

local W = rawget(_G, "StatForge").Weights
local function join(list) return table.concat(list or {}, ",") end

-- ── the Verdict.lua source, read the way am1_tank_survival_spec.lua reads it ──
local function readVerdictSource()
  local f = assert(io.open(TOUCH .. "ChestAdvisor/Verdict.lua", "r"))
  local src = f:read("*a")
  f:close()
  return src
end
local SRC = readVerdictSource()

-- parser vocabulary: KNOWN plus the WEIGHT_WORD words (as am1 spec:87-118 does)
local function readKnownWords()
  local block = SRC:match("local KNOWN = {(.-)\n}")
  assert(type(block) == "string", "Verdict.KNOWN table not found")
  local out = {}
  for w in block:gmatch('%["([%w]+)"%]%s*=%s*true') do out[w] = true end
  return out
end

-- WEIGHT_WORD, read from the file-local table (comments stripped), and the
-- explicit WEIGHT_KEY_FOR_WORD overrides. Together they are the reverse map the
-- file builds — the spec cannot reach the locals, so it rebuilds them from the
-- source the way the file does.
local function readWeightWord()
  local start = SRC:find("local WEIGHT_WORD = {", 1, true)
  assert(type(start) == "number", "WEIGHT_WORD block not found")
  local stop = SRC:find("\n}", start, true)
  assert(type(stop) == "number", "WEIGHT_WORD block not closed")
  local out = {}
  for line in SRC:sub(start, stop):gmatch("[^\n]+") do
    local trimmed = line:match("^%s*(.-)%s*$")
    if not trimmed:match("^%-%-") then
      for key, word in line:gmatch('([A-Z][A-Z0-9_]*)%s*=%s*"([%w]+)"') do
        out[key] = word
      end
    end
  end
  return out
end
local WORD_OF_KEY = readWeightWord()
local OVERRIDE = {}
for word, key in SRC:gmatch('WEIGHT_KEY_FOR_WORD%.([%a]+)%s*=%s*"([A-Z]+)"') do
  OVERRIDE[word] = key
end
local KEY_OF_WORD = {}
for key, word in pairs(WORD_OF_KEY) do KEY_OF_WORD[word] = key end
for word, key in pairs(OVERRIDE) do KEY_OF_WORD[word] = key end

local KEYSET = {}
for _, k in ipairs(V.WEIGHT_KEYS) do KEYSET[k] = true end

-- ═══════════════════════════════════════════════════════════════════════════
-- 1. AC1 — the 28 keys, in order, through Verdict and GearAPI
-- ═══════════════════════════════════════════════════════════════════════════
local EXPECT_KEYS = {
  "STR", "AGI", "STA", "INT", "SPI", "ARMOR", "BARM", "BLOCK", "BLC",
  "HIT", "CRIT", "AP", "RAP", "MP5", "HP5", "DEF", "DODGE", "PARRY",
  "WDN", "FAP", "HEAL", "SPHOLY", "SPFIRE", "SPFROST", "SPSHADOW",
  "SPNATURE", "SPARCANE", "SPOW",
}
check(#V.WEIGHT_KEYS == 28, "AC1: WEIGHT_KEYS has 28 entries (got " .. #V.WEIGHT_KEYS .. ")")
for i, k in ipairs(EXPECT_KEYS) do
  check(V.WEIGHT_KEYS[i] == k, ("AC1: WEIGHT_KEYS[%d] is %s (got %s)"):format(i, k, tostring(V.WEIGHT_KEYS[i])))
end
local got = GearAPI.GetStatKeys()
check(type(got) == "table" and #got == 28, "AC1: GetStatKeys returns 28 tokens")
for i, k in ipairs(EXPECT_KEYS) do
  check(got and got[i] == k, "AC1: GetStatKeys[" .. i .. "] is " .. k)
end
-- no pre-existing key changed its relative order: the 26 old keys are a
-- subsequence of the new list in the same order
local OLD_KEYS = {
  "STR", "AGI", "STA", "INT", "SPI", "ARMOR", "BLOCK", "HIT", "CRIT", "AP",
  "RAP", "MP5", "HP5", "DEF", "DODGE", "PARRY", "WDN", "FAP", "HEAL",
  "SPHOLY", "SPFIRE", "SPFROST", "SPSHADOW", "SPNATURE", "SPARCANE", "SPOW",
}
local seenOld = 0
for _, k in ipairs(V.WEIGHT_KEYS) do
  if OLD_KEYS[seenOld + 1] == k then seenOld = seenOld + 1 end
end
check(seenOld == 26, "AC1: the 26 pre-existing keys keep their relative order")
check(V.WEIGHT_KEYS[7] == "BARM" and V.WEIGHT_KEYS[6] == "ARMOR",
  "AC1: BARM sits immediately after ARMOR")
check(V.WEIGHT_KEYS[9] == "BLC" and V.WEIGHT_KEYS[8] == "BLOCK",
  "AC1: BLC sits immediately after BLOCK")

-- ═══════════════════════════════════════════════════════════════════════════
-- 2. AC2 — WEIGHT_WORD and the retired overrides
-- ═══════════════════════════════════════════════════════════════════════════
check(WORD_OF_KEY.BARM == "BonusArmor", 'AC2: WEIGHT_WORD BARM = "BonusArmor"')
check(WORD_OF_KEY.BLC == "BlockChance", 'AC2: WEIGHT_WORD BLC = "BlockChance"')
local wcount = 0
for _ in pairs(WORD_OF_KEY) do wcount = wcount + 1 end
check(wcount == 28, "AC2: WEIGHT_WORD has 28 entries (got " .. wcount .. ")")
check(OVERRIDE.SpellDamage == "SPOW", 'AC2: SpellDamage -> "SPOW" override kept')
check(OVERRIDE.BonusArmor == nil, "AC2: the BonusArmor -> ARMOR override is gone")
check(OVERRIDE.BlockChance == nil, "AC2: the BlockChance -> BLOCK override is gone")
local ocount = 0
for _ in pairs(OVERRIDE) do ocount = ocount + 1 end
check(ocount == 1, "AC2: SpellDamage is the one remaining override (got " .. ocount .. ")")
check(KEY_OF_WORD.BonusArmor == "BARM" and KEY_OF_WORD.BlockChance == "BLC",
  "AC2: the derived reverse map resolves BonusArmor->BARM and BlockChance->BLC")
local commentStart = SRC:find("-- The reverse of WEIGHT_WORD", 1, true)
check(commentStart ~= nil and SRC:sub(commentStart, commentStart + 1600):find("SpellDamage", 1, true) ~= nil,
  "AC2: the comment above the map names the word left folded")
check(SRC:sub(commentStart, commentStart + 1600):find("left folded", 1, true) ~= nil,
  "AC2: the comment says which word stays folded")

-- ═══════════════════════════════════════════════════════════════════════════
-- 3. AC3 — all tables carry both keys, mirror, and nothing else moved
-- ═══════════════════════════════════════════════════════════════════════════
local SNAP = assert(loadfile(root .. "/tests/fixtures/touchstone_weights_at_17298ce.lua"))()
local snapKeys, snapTables, liveTables = 0, {}, {}
local DIRECTIONAL_BLC = { ["PALADIN.tank"] = true, ["WARRIOR.tank"] = true }
-- Deliberate post-snapshot moves, each with its own ruling -- AC3 asserts
-- the MOVED value for these keys and the snapshot value for everything
-- else, so a deliberate reprice does not falsify the snapshot and an
-- accidental one still fails by name:
--   SHAMAN.melee INT 0.12 -> 0.40 (Dec 22, 2026, the owner's word): the
--   0.12 was derived from a borrowed 0.30 rate; the live Mental Dexterity
--   tooltip publishes 100% of Intellect to Attack Power (1.00 x AP 0.4).
--   Batch 2 approved directional updates (R-09, HUN-06, M-10, D-07, W-07,
--   P-14, SHM-12 both halves, PRI-05 Shadow half; PRIEST.healer held).
--   Batch 4 PR 6 (B4-67 / D-10): DRUID.melee FAP 0.4 -> 0, DRUID.tank FAP
--   0.2 -> 0 (both keys stay present for the 28-key schema lock).
local MOVED_SINCE_SNAPSHOT = {
  ["SHAMAN.melee"] = { INT = 0.40 },
  ["ROGUE.melee"] = { STR = 0.4, HIT = 1.0 },
  ["HUNTER.melee"] = { AP = 0.45, MP5 = 0.2 },
  ["WARRIOR.tank"] = { HP5 = 0, CRIT = 0.3 },
  ["PALADIN.melee"] = { INT = 0.18, SPHOLY = 0.3 },
  ["PALADIN.spell"] = { CRIT = 1.0, INT = 0.9, MP5 = 0.7, SPI = 0.5 },
  ["MAGE.spell"] = { SPARCANE = 1.0 },
  ["PRIEST.damager"] = { SPSHADOW = 1.2, HIT = 1.0, CRIT = 0.9, SPI = 0.4, MP5 = 0.4 },
  ["DRUID.melee"] = { FAP = 0 },
  ["DRUID.tank"] = { HIT = 0.5, AP = 0.2, FAP = 0, CRIT = 0.3 },
  ["DRUID.damager"] = { SPARCANE = 0.8, SPNATURE = 0.5 },
  ["SHAMAN.spell"] = { HIT = 1.0, CRIT = 0.9, SPFIRE = 0.4, SPI = 0.3, MP5 = 0.3 },
  ["SHAMAN.healer"] = { CRIT = 0.9, SPI = 0.5, MP5 = 0.4 },
}
for cls, bySpec in pairs(SNAP) do
  for spec, old in pairs(bySpec) do
    snapKeys = snapKeys + 1
    local live = W[cls] and W[cls][spec]
    check(type(live) == "table", "AC3: live table exists for " .. cls .. "." .. spec)
    if type(live) == "table" then
      if not snapTables[live] then
        snapTables[live] = true
        liveTables[#liveTables + 1] = live
      end
      for k, v in pairs(old) do
        local moved = MOVED_SINCE_SNAPSHOT[cls .. "." .. spec]
        local want = (moved and moved[k]) or v
        check(live[k] == want, ("AC3: %s.%s %s stayed %s (got %s)"):format(cls, spec, k, tostring(want), tostring(live[k])))
      end
      check(type(live.BARM) == "number" and live.BARM == live.ARMOR,
        ("AC3: %s.%s BARM == ARMOR"):format(cls, spec))
      check(type(live.BLC) == "number" and live.BLC == live.BLOCK,
        ("AC3: %s.%s BLC == BLOCK"):format(cls, spec))
      local nums = 0
      for _, v in pairs(live) do if type(v) == "number" then nums = nums + 1 end end
      check(nums == 28, ("AC3: %s.%s carries 28 numeric keys (got %d)"):format(cls, spec, nums))
      local d = live.directional
      check(type(d) == "table" and d.BARM == true,
        ("AC3/AC9: %s.%s declares BARM directional"):format(cls, spec))
      local wantBLC = DIRECTIONAL_BLC[cls .. "." .. spec] == true
      check((type(d) == "table" and d.BLC == true) == wantBLC,
        ("AC9: %s.%s BLC directional is %s"):format(cls, spec, tostring(wantBLC)))
      check(type(live.source) == "string" and live.source:find("A7(c)", 1, true) ~= nil,
        ("AC9: %s.%s source carries the A7(c) clause"):format(cls, spec))
    end
  end
end
check(snapKeys == 20, "AC3: the snapshot covers all 20 class+spec keys (got " .. snapKeys .. ")")
check(#liveTables == 19, "AC3: 19 unique table objects (got " .. #liveTables .. ")")
local liveKeyCount = 0
for cls, bySpec in pairs(W) do
  for spec in pairs(bySpec) do liveKeyCount = liveKeyCount + 1 end
end
check(liveKeyCount == 27, "AC3: the live pack has 27 class+spec keys (got " .. liveKeyCount .. ")")

-- ═══════════════════════════════════════════════════════════════════════════
-- 4. AC4 — fail-closed validation: every shipped table accepted; BARM or BLC
--    missing from any one table refuses that class/spec (nil, no partial)
-- ═══════════════════════════════════════════════════════════════════════════
-- The (role, clientRole) argument each shipped class+spec table resolves under,
-- measured from the shipped pack: the resolver returns the table object itself,
-- AND (unlike a fall-through hit on a valid sibling) a copy of that table with
-- BARM removed is refused — so the deletion leg below really targets this key.
local COMBOS = {
  { nil, "TANK" }, { "tank", "TANK" },
  { "melee", "MELEE" }, { "spell", "SPELL" }, { "healer", "HEALER" },
  { "damager", "DAMAGER" }, { "melee", "DAMAGER" }, { "spell", "DAMAGER" },
  { "spell", "HEALER" }, { "melee", "TANK" },
}
local function comboFor(cls, spec)
  local live = W[cls][spec]
  for _, c in ipairs(COMBOS) do
    if V.weightsFor(cls, c[1], c[2]) == live then
      local cp = {}
      for k, v in pairs(live) do cp[k] = v end
      cp.BARM = nil
      W[cls][spec] = cp
      local refused = V.weightsFor(cls, c[1], c[2]) == nil
      W[cls][spec] = live
      if refused then return c end
    end
  end
  return nil
end
local deleted = 0
for cls, bySpec in pairs(SNAP) do
  for spec in pairs(bySpec) do
    local live = W[cls][spec]
    local c = comboFor(cls, spec)
    check(c ~= nil, ("AC4: %s.%s resolves natively under some (role, clientRole)"):format(cls, spec))
    if c ~= nil then
      for _, key in ipairs({ "BARM", "BLC" }) do
        local cp = {}
        for k, v in pairs(live) do cp[k] = v end
        cp[key] = nil
        local saved = live
        W[cls][spec] = cp
        local refused = V.weightsFor(cls, c[1], c[2])
        W[cls][spec] = saved
        check(refused == nil,
          ("AC4: %s.%s without %s is refused whole (weightsFor -> %s)")
            :format(cls, spec, key, tostring(refused)))
        deleted = deleted + 1
      end
    end
  end
end
check(deleted == 40, "AC4: 20 tables x 2 keys = 40 deletion probes ran (got " .. deleted .. ")")


-- ═══════════════════════════════════════════════════════════════════════════
-- 5. AC5 — the new words decide nothing yet
-- ═══════════════════════════════════════════════════════════════════════════
local S = V.WEIGHT_SCHEMA_ONLY
check(type(S) == "table", "AC5: Verdict.WEIGHT_SCHEMA_ONLY exists")
local scount, sother = 0, false
if type(S) == "table" then
  for k, v in pairs(S) do
    scount = scount + 1
    if not ((k == "BonusArmor" or k == "BlockChance") and v == true) then sother = true end
  end
end
check(scount == 2 and not sother, "AC5: WEIGHT_SCHEMA_ONLY is exactly { BonusArmor, BlockChance } = true")
check(V.PROOF_EXEMPT.BonusArmor == nil and V.PROOF_EXEMPT.BlockChance == nil,
  "AC5: the held words are NOT in PROOF_EXEMPT (separate claim)")

local function has(list, word)
  for _, x in ipairs(list) do if x == word then return true end end
  return false
end
-- Base lists captured at 17298ce (see the capture run in the PR body).
local palTerms = V.proofTerms(V.classRoleOrder("PALADIN", "spell"), V.weightsFor("PALADIN", nil, "TANK"))
check(join(palTerms) == "Intellect,Stamina,Strength,Agility,Hit,Defense,Dodge,Parry,HolyPower,SpellPower,SpellDamage",
  "AC5: PALADIN.tank proofTerms equals the base list (got " .. join(palTerms) .. ")")
check(not has(palTerms, "BonusArmor") and not has(palTerms, "BlockChance"),
  "AC5: PALADIN.tank proofTerms names neither held word")
local warTerms = V.proofTerms(V.classRoleOrder("WARRIOR", "melee"), V.weightsFor("WARRIOR", nil, "TANK"))
check(join(warTerms) == "Strength,Stamina,Agility,Hit,Crit,AttackPower,Defense,Dodge,Parry",
  "AC5: WARRIOR.tank proofTerms equals the base list (got " .. join(warTerms) .. ")")
check(not has(warTerms, "BonusArmor") and not has(warTerms, "BlockChance"),
  "AC5: WARRIOR.tank proofTerms names neither held word")

local two = V.tankWeaponOrder("PALADIN", nil, "TANK")
check(join(two) == "Strength,Agility,Stamina,Intellect,Hit,Defense,Dodge,Parry,HolyPower,SpellPower",
  "AC5: tankWeaponOrder PALADIN equals the pinned list (got " .. join(two) .. ")")
check(not has(two, "BonusArmor") and not has(two, "BlockChance"),
  "AC5: tankWeaponOrder names neither held word")

-- rankedCore on fixtures moving BonusArmor or BlockChance — base outputs
-- captured at 17298ce (same call, same order, same weights).
local tankP = V.weightsFor("PALADIN", nil, "TANK")
local palOrder = V.classRoleOrder("PALADIN", "spell")
local function rc(c, e)
  local v, r, st = V.rankedCore(c, e, palOrder, tankP)
  return tostring(v) .. "|" .. tostring(st) .. "|" .. tostring(r)
end
check(rc({ Stamina = 107, BonusArmor = 50 }, { Stamina = 100, BonusArmor = 40 })
    == "UPGRADE|upgrade|upgrade: better on Stamina",
  "AC5: rankedCore moving BonusArmor beside Stamina is the base output")
check(rc({ Stamina = 107, BlockChance = 40 }, { Stamina = 100, BlockChance = 30 })
    == "UPGRADE|upgrade|upgrade: better on Stamina",
  "AC5: rankedCore moving BlockChance beside Stamina is the base output")
check(rc({ BonusArmor = 50 }, { BonusArmor = 40 })
    == "NOT_UPGRADE|equal|equal to what's equipped — not a strict improvement",
  "AC5: rankedCore moving only BonusArmor is not an OFF term (base: equal)")
check(rc({ BlockChance = 50 }, { BlockChance = 40 })
    == "NOT_UPGRADE|equal|equal to what's equipped — not a strict improvement",
  "AC5: rankedCore moving only BlockChance is not an OFF term (base: equal)")
check(rc({ BlockChance = 50 }, { Stamina = 5 })
    == "NOT_UPGRADE|downgrade|worse on Stamina than what's equipped",
  "AC5: rankedCore BlockChance vs Stamina is the base downgrade")

-- ═══════════════════════════════════════════════════════════════════════════
-- 6. AC6 — reverse-tier B-floor reads BARM / BLC at the old numbers
-- ═══════════════════════════════════════════════════════════════════════════
check(tankP.BARM == 0.35 and tankP.ARMOR == 0.35,
  "AC6: shipped PALADIN.tank BARM == ARMOR == 0.35")
check(tankP.BLC == 0.5 and tankP.BLOCK == 0.5,
  "AC6: shipped PALADIN.tank BLC == BLOCK == 0.5")

local JSPEC = { class = "PALADIN", weightsKey = "prot", role = "spell",
  clientRole = "TANK", level = 41, context = "dungeon" }
local JPROF = V.profileFor(JSPEC)
local JPOOL = { Strength = 108, Agility = 45, Stamina = 140, Intellect = 89,
  Spirit = 83, Armor = 955, Defense = 205, Crit = 90, MP5 = 20, Hit = 40,
  AttackPower = 300, Healing = 92, SpellDamage = 43 }

local function withTank(over, fn)
  local saved = W.PALADIN.tank
  local cp = {}
  for k, val in pairs(saved) do cp[k] = val end
  for k, val in pairs(over) do cp[k] = val end
  W.PALADIN.tank = cp
  fn()
  W.PALADIN.tank = saved
end
local function ov(cand, eq, prof, pool)
  return V.orderVerdict(cand, eq, JSPEC, nil, prof or JPROF, nil, pool or JPOOL)
end

-- BlockChance gain (+10 of a 20-point pool = 50%) against a −9 Intellect loss
-- (10.11% of 89): floor = min(INT 0.2, 0.5) = 0.2. Stamina +7 alone is 5%.
local POOLBC = {}
for k, v in pairs(JPOOL) do POOLBC[k] = v end
POOLBC.BlockChance = 20
local CBC = { Stamina = 107, BlockChance = 40, Intellect = 41 }
local EBC = { Stamina = 100, BlockChance = 30, Intellect = 50 }
do
  local v, r, d = ov(CBC, EBC, JPROF, POOLBC)
  check(v == "UPGRADE" and d.decidedBy == "Stamina & Block Chance",
    "AC6: shipped BLC 0.5 lets the BlockChance gain count (got "
      .. tostring(v) .. " / " .. tostring(type(d) == "table" and d.decidedBy) .. ")")
  check(type(d) == "table" and type(d.reverseTierLifted) == "table"
    and has(d.reverseTierLifted.gains, "BlockChance")
    and d.reverseTierLifted.floor == 0.2,
    "AC6: shipped lift counted BlockChance at floor 0.2")
end
withTank({ BLC = 0.01 }, function()
  local v, _, d = ov(CBC, EBC, JPROF, POOLBC)
  check(v == "TRADE_OFF" and type(d) == "table" and d.reverseTiered ~= nil,
    "AC6: BLC=0.01 (BLOCK still 0.5) drops the BlockChance gain -> Trade-off (got " .. tostring(v) .. ")")
end)
withTank({ BLC = 9, BLOCK = 0.01 }, function()
  local v, _, d = ov(CBC, EBC, JPROF, POOLBC)
  check(v == "UPGRADE" and type(d) == "table" and d.decidedBy == "Stamina & Block Chance",
    "AC6: BLC=9 (BLOCK=0.01) lets the BlockChance gain count -> its weight is BLC (got "
      .. tostring(v) .. ")")
end)

-- BonusArmor gain (+10 of a 100-point armour pool = 10%) against the same
-- −9 Intellect loss, on a profile copy whose Armor tier names both words the
-- way the bear-dungeon tier does ({ "Armor", "BonusArmor" }), since no shipped
-- PALADIN tier names BonusArmor.
local P2 = {}
for k, v in pairs(JPROF) do P2[k] = v end
local tiers2 = {}
for i, tier in ipairs(JPROF.tiers) do
  local cp = {}
  for k, v in pairs(tier) do cp[k] = v end
  if tier.name == "Armor" then cp.stats = { "Armor", "BonusArmor" } end
  tiers2[i] = cp
end
P2.tiers = tiers2
local POOLB = {}
for k, v in pairs(JPOOL) do POOLB[k] = v end
POOLB.Armor = 100
local CBA = { Stamina = 107, BonusArmor = 110, Intellect = 41 }
local EBA = { Stamina = 100, BonusArmor = 100, Intellect = 50 }
do
  local v, _, d = ov(CBA, EBA, P2, POOLB)
  check(v == "UPGRADE" and type(d) == "table" and d.decidedBy == "Stamina & Bonus Armor",
    "AC6: shipped BARM 0.35 lets the BonusArmor gain count (got "
      .. tostring(v) .. " / " .. tostring(type(d) == "table" and d.decidedBy) .. ")")
  check(type(d) == "table" and type(d.reverseTierLifted) == "table"
    and has(d.reverseTierLifted.gains, "BonusArmor"),
    "AC6: shipped lift counted BonusArmor")
end
withTank({ BARM = 0.01 }, function()
  local v, _, d = ov(CBA, EBA, P2, POOLB)
  check(v == "TRADE_OFF" and type(d) == "table" and d.reverseTiered ~= nil,
    "AC6: BARM=0.01 (ARMOR still 0.35) drops the BonusArmor gain -> Trade-off (got " .. tostring(v) .. ")")
end)
withTank({ BARM = 9, ARMOR = 0.01 }, function()
  local v, _, d = ov(CBA, EBA, P2, POOLB)
  check(v == "UPGRADE" and type(d) == "table" and d.decidedBy == "Stamina & Bonus Armor",
    "AC6: BARM=9 (ARMOR=0.01) lets the BonusArmor gain count -> its weight is BARM (got "
      .. tostring(v) .. ")")
end)

-- ═══════════════════════════════════════════════════════════════════════════
-- 7. AC7 — base-captured probes: the shipped verdict does not move
-- ═══════════════════════════════════════════════════════════════════════════
-- Captured at 17298ce (base worktree, identical harness):
--   barm swap  v="UPGRADE" r="decided by Stamina [Protection (Balanced)]" decidedBy="Stamina"
--   blc swap   v="UPGRADE" r="decided by Block Chance [Protection (Balanced)]" decidedBy="Block Chance"
--   block only v="UPGRADE" r="upgrade: more Block (20 vs 10) on an otherwise equal item" decidedBy="Block (20 vs 10)"
local PROT_CAVEAT = " — Maxroll (Dec 23, 2026) collapses Protection into a single priority list; this pack keeps three posture ladders (Defensive, Balanced, Offensive)."
do
  local v, r, d = ov({ Stamina = 107, BonusArmor = 50 }, { Stamina = 100, BonusArmor = 40 })
  check(v == "UPGRADE" and r == "decided by Stamina [Protection]" .. PROT_CAVEAT
    and type(d) == "table" and d.decidedBy == "Stamina",
    "AC7: BonusArmor swap matches base (got " .. tostring(v) .. " / " .. tostring(r) .. ")")
end
do
  local v, r, d = ov({ BlockChance = 50 }, { BlockChance = 40 })
  check(v == "UPGRADE" and r == "decided by Block Chance [Protection]" .. PROT_CAVEAT
    and type(d) == "table" and d.decidedBy == "Block Chance",
    "AC7: BlockChance swap matches base (got " .. tostring(v) .. " / " .. tostring(r) .. ")")
end
do
  local v, r, d = ov({ Block = 20 }, { Block = 10 })
  check(v == "UPGRADE" and r == "upgrade: more Block (20 vs 10) on an otherwise equal item"
    and type(d) == "table" and d.decidedBy == "Block (20 vs 10)",
    "AC7: Block-only tiebreak matches base (got " .. tostring(v) .. " / " .. tostring(r) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- 8. AC8 — fail-closed invariant over the parser vocabulary
-- ═══════════════════════════════════════════════════════════════════════════
-- Every key in WEIGHT_WORD is in WEIGHT_KEYS.
for key in pairs(WORD_OF_KEY) do
  check(KEYSET[key] == true, "AC8: WEIGHT_WORD key " .. tostring(key) .. " is in WEIGHT_KEYS")
end
-- The parser vocabulary: KNOWN plus the WEIGHT_WORD words (as am1 spec does).
local vocabSet = readKnownWords()
for _, word in pairs(WORD_OF_KEY) do vocabSet[word] = true end
local vocab = {}
for w in pairs(vocabSet) do vocab[#vocab + 1] = w end
table.sort(vocab)
check(#vocab == 54, "AC8: the parser vocabulary is 54 words (got " .. #vocab .. ")")

local AM1 = { am1 = true }
local function specFor(cls, key, lv)
  return { class = cls, weightsKey = key, level = lv or 49, context = "dungeon" }
end
local profiles = {
  -- Batch A (T-01): Healing -> ZERO_SHIELD; Jan 2, 2027: HP5 -> PRICED_SHIELD / PRICED_BEAR.
  { cls = "PALADIN", keys = { "prot", "prot_defensive", "prot_offensive" }, modes = { "shipped", "am1" }, pricedBase = 11, pricedAm1 = 14 },
  { cls = "WARRIOR", keys = { "prot", "prot_defensive", "prot_offensive" }, modes = { "shipped" }, pricedBase = 11 },
  { cls = "DRUID", keys = { "feral_bear", "feral_bear_offensive" }, modes = { "shipped" }, pricedBase = 7 },
}
local pricedChecked = 0
for _, prof in ipairs(profiles) do
  for _, key in ipairs(prof.keys) do
    local spec = specFor(prof.cls, key, 49)
    for _, mname in ipairs(prof.modes) do
      local mode = (mname == "am1") and AM1 or nil
      local n = 0
      for _, w in ipairs(vocab) do
        if T.wordClass(w, spec, 49, mode) == "priced" then
          n = n + 1
          pricedChecked = pricedChecked + 1
          local k = KEY_OF_WORD[w]
          check(k ~= nil, ("AC8: priced word %s (%s.%s%s) resolves to a key")
            :format(w, prof.cls, key, mode == AM1 and " am1" or ""))
          check(k ~= nil and KEYSET[k] == true,
            ("AC8: priced word %s resolves to a key in WEIGHT_KEYS (%s)")
              :format(w, tostring(k)))
        end
      end
      local want = (mode == AM1) and prof.pricedAm1 or prof.pricedBase
      check(n == want, ("AC8: %s.%s%s prices %d words (got %d)")
        :format(prof.cls, key, mode == AM1 and " am1" or "", want, n))
    end
  end
end
check(pricedChecked > 0, "AC8: the invariant walk priced at least one word")

print(string.format("touchstone_a7c_schema_split_spec: %d check(s), %d failed", checks, failed))
if failed > 0 then os.exit(1) end
print("touchstone_a7c_schema_split_spec: ok")
