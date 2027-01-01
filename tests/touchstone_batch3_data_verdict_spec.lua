-- Batch 3 PR 6 regression spec (`feat/batch3-data-verdict-patches`).
-- Covers:
--   1. B3-18: Frost Mage has no ArcanePower in raid, dungeon, or leveling.
--   2. Addendum #1: Resto Shaman leveling orderNote keeps the Maxroll quote
--      and clarifies why Healing Power sits alone on tier 1 ahead of Spell Power.
--   3. Spell Piercing removal: Enhancement Shaman has no SpellPenetration in
--      raid, dungeon, or leveling, and carries the combined Hit + Spell Pen caveat.
--   4. Addendum #2: Profile caveats render on raid, dungeon, AND leveling
--      verdicts via Verdict.profileFor / Verdict.profileCaveat.
--   5. C1-3: ChestAdvisor.lua buildSpecSnapshot reads models.Physical.profileFor
--      so Survival switches to melee hitKind when PR 5b lands (standalone-safe).
--
-- Usage: lua tests/touchstone_batch3_data_verdict_spec.lua

local here = (arg and arg[0] or "tests/touchstone_batch3_data_verdict_spec.lua"):match("^(.*)[/\\][^/\\]*$") or "."
local root = here:gsub("[/\\]tests$", "")
if root == "tests" then root = "." end
local TOUCH = root .. "/MightiePack/Modules/Touchstone/"

local function readFile(path)
  local f = assert(io.open(path, "rb"), "cannot open " .. path)
  local s = f:read("*a")
  f:close()
  return s
end

_G.UnitLevel = function() return 60 end

local V = assert(loadfile(TOUCH .. "ChestAdvisor/Verdict.lua"))()
assert(type(V) == "table" and type(V.WEIGHTS) == "table", "Verdict.WEIGHTS did not load")

local checks, failed = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    io.stdout:write("FAIL: " .. msg .. "\n")
  end
end

local function hasStat(profile, word)
  if type(profile) ~= "table" or type(profile.tiers) ~= "table" then return false end
  for _, tier in ipairs(profile.tiers) do
    if type(tier.stats) == "table" then
      for _, s in ipairs(tier.stats) do
        if s == word then return true end
      end
    end
  end
  return false
end

-- ── 1. B3-18: Frost Mage has no ArcanePower in raid, dungeon, or leveling ──
for _, ctx in ipairs({ "raid", "dungeon", "leveling" }) do
  local lv = (ctx == "leveling") and 40 or 60
  local prof = V.profileFor({ class = "MAGE", weightsKey = "frost", context = ctx, level = lv })
  check(type(prof) == "table", "Frost Mage profileFor(" .. ctx .. ") returns a table")
  check(not hasStat(prof, "ArcanePower"),
    "Frost Mage (" .. ctx .. ") has no ArcanePower")
end
local frostRaid = V.WEIGHTS.MAGE.frost
check(frostRaid.tiers[2].name == "Spell Damage & Frost Damage",
  "Frost Mage raid tier 2 name is 'Spell Damage & Frost Damage' (got "
    .. tostring(frostRaid.tiers[2].name) .. ")")
check(frostRaid.dungeon.tiers[2].name == "Spell Damage & Frost Damage",
  "Frost Mage dungeon tier 2 name is 'Spell Damage & Frost Damage' (got "
    .. tostring(frostRaid.dungeon.tiers[2].name) .. ")")

local frostJson = readFile(root .. "/data/wowhead_stat_priorities.json")
check(frostJson:find('"3. Spell Damage (+Frost and Arcane Damage)"', 1, true) ~= nil,
  "N-505-1: wowhead_stat_priorities.json keeps exact Frost Mage verbatim[1] line")

-- ── 2. Addendum #1 & N-505-2: Resto Shaman leveling orderNote ──────────────
local lvJson = readFile(root .. "/data/leveling_stat_priorities.json")
local verdictSrc = readFile(TOUCH .. "ChestAdvisor/Verdict.lua")
local wantQuote = "For early leveling, prioritize getting Weapon upgrades with bonus Healing Done and gear with Intellect, Spirit, and Spell Power / Healing Power."
local wantSplit = "Healing Power sits alone on tier 1 ahead of Spell Power on tier 2"
check(lvJson:find(wantQuote, 1, true) ~= nil,
  "leveling_stat_priorities.json keeps the verbatim Maxroll Resto Shaman quote")
check(lvJson:find(wantSplit, 1, true) ~= nil,
  "leveling_stat_priorities.json explains the Resto Shaman tier 1/tier 2 split")
check(lvJson:find("Maxroll Dec 30, 2026 Shaman leveling guide (Restoration):", 1, true) ~= nil,
  "N-505-2: leveling_stat_priorities.json keeps exact 'Dec 30, 2026' date")
check(verdictSrc:find("-- order note: Maxroll Dec 30, 2026 Shaman leveling guide (Restoration):", 1, true) ~= nil
    and verdictSrc:find(wantSplit, 1, true) ~= nil,
  "Verdict.lua carries the updated Resto Shaman leveling order note with exact Dec 30, 2026 date")

-- ── 3. Spell Piercing: Enhancement Shaman removal + per-context caveats ────
local spellPenEnh = "Spell Penetration is named, not measured: it is not ranked for Enhancement Shaman and no price is invented for it."
local wantEnhCaveatRaid = "Hit past the listed 8% melee minimum is not scored. " .. spellPenEnh
for _, ctx in ipairs({ "raid", "dungeon", "leveling" }) do
  local lv = (ctx == "leveling") and 40 or 60
  local prof = V.profileFor({ class = "SHAMAN", weightsKey = "enhancement", context = ctx, level = lv })
  local wantEnh = (ctx == "raid") and wantEnhCaveatRaid or spellPenEnh
  check(type(prof) == "table", "Enhancement profileFor(" .. ctx .. ") returns a table")
  check(not hasStat(prof, "SpellPenetration"),
    "Enhancement (" .. ctx .. ") has no SpellPenetration")
  check(V.profileCaveat(prof) == wantEnh,
    "B3-505-2: Enhancement (" .. ctx .. ") carries exact per-context caveat (got "
      .. tostring(V.profileCaveat(prof)) .. ")")
  if ctx ~= "raid" then
    check(not (V.profileCaveat(prof) or ""):find("8% melee minimum", 1, true),
      "B3-505-2: Enhancement (" .. ctx .. ") omits '8% melee minimum' clause")
  end
end
check(#V.WEIGHTS.SHAMAN.enhancement.tiers == 12,
  "Enhancement raid has 12 tiers (got " .. tostring(#V.WEIGHTS.SHAMAN.enhancement.tiers) .. ")")
check(#V.WEIGHTS.SHAMAN.enhancement.dungeon.tiers == 12,
  "Enhancement dungeon has 12 tiers (got " .. tostring(#V.WEIGHTS.SHAMAN.enhancement.dungeon.tiers) .. ")")

-- ── 4. Addendum #2 & B3-505-1 + B4-66: per-context caveats (16 entries) ───
local wantHolyCaveat = "Maxroll (Dec 23, 2026) ranks Crit above Intellect and Healing Power; this ladder keeps Healing Power > Crit > Intellect."
check(V.WEIGHTS.PALADIN.holy.caveat == wantHolyCaveat,
  "B3-505-1: PALADIN.holy raid keeps Maxroll endgame caveat")
check(V.WEIGHTS.PALADIN.holy.dungeon.caveat == wantHolyCaveat,
  "B3-505-1: PALADIN.holy dungeon keeps Maxroll endgame caveat")
check(V.WEIGHTS.PALADIN.holy.leveling.caveat == nil,
  "B3-505-1: PALADIN.holy leveling caveat is nil")
check(V.profileCaveat(V.profileFor({ class = "PALADIN", weightsKey = "holy", context = "leveling", level = 40 })) == nil,
  "B3-505-1: PALADIN.holy profileCaveat(leveling) is nil")

local wantSurvCaveat = "Careful Aim (when talented) converts Intellect into Attack Power, lifting Intellect alongside Strength and Attack Power in the live physical model; the static ladder keeps Intellect at its untalented rank."
check(V.WEIGHTS.HUNTER.survival.caveat == wantSurvCaveat,
  "B4-66: HUNTER.survival raid carries Careful Aim caveat")
check(V.WEIGHTS.HUNTER.survival.dungeon.caveat == wantSurvCaveat,
  "B4-66: HUNTER.survival dungeon carries Careful Aim caveat")
check(V.WEIGHTS.HUNTER.survival.leveling.caveat == nil,
  "B4-66: HUNTER.survival leveling caveat is nil")

local caveatCount = 0
local otherCount = 0
for class, byKey in pairs(V.WEIGHTS) do
  for key, pack in pairs(byKey) do
    if pack.caveat ~= nil then
      caveatCount = caveatCount + 1
      local id = class .. "." .. key
      if id ~= "PALADIN.holy" and id ~= "SHAMAN.enhancement" and id ~= "HUNTER.survival" then
        otherCount = otherCount + 1
        for _, ctx in ipairs({ "raid", "dungeon", "leveling" }) do
          local lv = (ctx == "leveling") and 40 or 60
          local prof = V.profileFor({ class = class, weightsKey = key, context = ctx, level = lv })
          check(type(prof) == "table" and V.profileCaveat(prof) == pack.caveat and pack.caveat ~= "",
            id .. " (" .. ctx .. ") exposes identical non-empty caveat across all contexts")
        end
      end
    end
  end
end
check(caveatCount == 16, "all 16 caveat profiles are present (got " .. tostring(caveatCount) .. ")")
check(otherCount == 13, "all 13 other caveat profiles are unchanged (got " .. tostring(otherCount) .. ")")

-- Functional check: orderVerdict appends per-context caveat on raid, dungeon, and leveling
for _, ctx in ipairs({ "raid", "dungeon", "leveling" }) do
  local lv = (ctx == "leveling") and 40 or 60
  local wantEnh = (ctx == "raid") and wantEnhCaveatRaid or spellPenEnh
  local spec = { class = "SHAMAN", weightsKey = "enhancement", context = ctx, level = lv }
  local v, r, d = V.orderVerdict({ Intellect = 10 }, { Intellect = 0 }, spec, nil, V.profileFor(spec))
  check(v == "UPGRADE" and type(r) == "string" and r:find(wantEnh, 1, true) ~= nil
      and type(d) == "table" and d.caveat == wantEnh,
    "Enhancement orderVerdict (" .. ctx .. ") includes per-context caveat in reason and detail")
end

-- ── 5. C1-3: ChestAdvisor.lua buildSpecSnapshot reads Physical.profileFor ──
local caSrc = readFile(TOUCH .. "ChestAdvisor/ChestAdvisor.lua")
local fnStart = caSrc:find("local function buildSpecSnapshot%(models%)")
check(fnStart ~= nil, "ChestAdvisor.lua defines buildSpecSnapshot(models)")
if fnStart then
  local fnSlice = caSrc:sub(fnStart, fnStart + 800)
  check(fnSlice:find('local hitKind = (snap.class == "HUNTER") and "ranged" or "melee"', 1, true) ~= nil,
    "buildSpecSnapshot keeps standalone fallback hitKind")
  check(fnSlice:find("models.Physical", 1, true) ~= nil
      and fnSlice:find("physMod.profileFor", 1, true) ~= nil
      and fnSlice:find("prof.ranged", 1, true) ~= nil,
    "buildSpecSnapshot consults models.Physical.profileFor(snap).ranged for hitKind")

  -- Execute the extracted hitKind block against mock Physical.profileFor.
  local block = fnSlice:match("(local hitKind = .-end\n\t\tend)")
  if block then
    local runner = assert(loadstring(
      "local snap, models = ...\n" .. block .. "\nreturn hitKind"))
    check(runner({ class = "HUNTER", weightsKey = "survival" }, nil) == "ranged",
      "standalone (no Physical.profileFor): HUNTER falls back to ranged")
    check(runner({ class = "HUNTER", weightsKey = "survival" },
      { Physical = { profileFor = function() return { ranged = false } end } }) == "melee",
      "with Physical.profileFor returning ranged=false: Survival switches to melee")
    check(runner({ class = "HUNTER", weightsKey = "marksmanship" },
      { Physical = { profileFor = function() return { ranged = true } end } }) == "ranged",
      "with Physical.profileFor returning ranged=true: Marksmanship stays ranged")

    -- Live integration against d080c36 Models/Physical.lua
    local realPhys = assert(loadfile(root .. "/MightiePack/Modules/Models/Physical.lua"))("MightiePack", {})
    local pSurv = realPhys.profileFor({ class = "HUNTER", weightsKey = "survival" })
    local pBM   = realPhys.profileFor({ class = "HUNTER", weightsKey = "beast_mastery" })
    local pMM   = realPhys.profileFor({ class = "HUNTER", weightsKey = "marksmanship" })
    check(type(pSurv) == "table" and pSurv.ranged == false,
      "C1-3 live: Physical.profileFor(HUNTER.survival).ranged == false")
    check(type(pBM) == "table" and pBM.ranged == true,
      "C1-3 live: Physical.profileFor(HUNTER.beast_mastery).ranged == true")
    check(type(pMM) == "table" and pMM.ranged == true,
      "C1-3 live: Physical.profileFor(HUNTER.marksmanship).ranged == true")
    check(runner({ class = "HUNTER", weightsKey = "survival" }, { Physical = realPhys }) == "melee",
      "C1-3 live: buildSpecSnapshot hitKind for Survival is 'melee'")
    check(runner({ class = "HUNTER", weightsKey = "beast_mastery" }, { Physical = realPhys }) == "ranged",
      "C1-3 live: buildSpecSnapshot hitKind for Beast Mastery is 'ranged'")
    check(runner({ class = "HUNTER", weightsKey = "marksmanship" }, { Physical = realPhys }) == "ranged",
      "C1-3 live: buildSpecSnapshot hitKind for Marksmanship is 'ranged'")
  else
    check(false, "could not extract hitKind block from buildSpecSnapshot for smoke test")
  end
end

io.stdout:write(string.format("touchstone_batch3_data_verdict_spec: %d checks, %d failed\n", checks, failed))
os.exit(failed == 0 and 0 or 1)
