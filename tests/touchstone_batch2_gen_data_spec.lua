-- touchstone_batch2_gen_data_spec.lua — focused regression tests for Batch 2 PR 1
-- (generator, JSON data files, Maxroll Dec 2026 leveling re-source, Ruling 5
-- Spell Penetration removal + caveats, D-03/D-08/F-15/HUN-04/R-02/P-06/P-07/P-08/P-12).
--
-- Fictional names only (Alice Smith).
-- Run from the repo root:  lua5.1 tests/touchstone_batch2_gen_data_spec.lua

local here = (arg and arg[0] or "tests/touchstone_batch2_gen_data_spec.lua"):match("^(.*)[/\\][^/\\]*$") or "."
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

local function readFile(rel)
  local f = io.open(root .. "/" .. rel, "rb")
  if not f then return nil end
  local s = f:read("*a")
  f:close()
  return s
end

_G.UnitLevel = function() return 60 end
local V = assert(loadfile(TOUCH .. "ChestAdvisor/Verdict.lua"))()
_G.Verdict = V
check(type(V) == "table" and type(V.WEIGHTS) == "table", "Verdict.lua loads with WEIGHTS")

local function hasWord(p, word)
  for _, t in ipairs(p and p.tiers or {}) do
    for _, w in ipairs(t.stats or {}) do
      if w == word then return true, t end
    end
  end
  return false, nil
end

-- 1. Generator static pins: F-15 unique STAT_MAP keys, LEVELING_WHITE_HIT_CAP = 24,
--    LEVELING_HIT_CAP["ranged"] = 5, LEVELING_EXPERTISE_CAP = 5.0
do
  local gen = readFile("tools/gen_wowhead_priorities.py")
  check(type(gen) == "string", "generator file readable")
  local statMap = gen:match("STAT_MAP%s*=%s*{(.-)\n}")
  check(type(statMap) == "string", "STAT_MAP block found")
  local seen, dups = {}, {}
  for key in (statMap or ""):gmatch('\n%s*"([^"]+)"%s*:') do
    if seen[key] then dups[#dups + 1] = key end
    seen[key] = true
  end
  check(#dups == 0, "F-15: STAT_MAP has no duplicate keys (found: " .. table.concat(dups, ", ") .. ")")
  check(gen:find("LEVELING_WHITE_HIT_CAP = 24", 1, true) ~= nil,
    "Batch 2: LEVELING_WHITE_HIT_CAP is 24")
  check(gen:find('"ranged": 5', 1, true) ~= nil,
    "HUN-04: LEVELING_HIT_CAP has ranged = 5")
  check(gen:find("LEVELING_EXPERTISE_CAP = 5", 1, true) ~= nil,
    "D-03: LEVELING_EXPERTISE_CAP is 5")
  check(gen:find('newline="\\n"', 1, true) ~= nil,
    "generator writes LF line endings")
end

-- 2. HUN-04: Hunter ranged hitKind across raid, dungeon, and leveling
do
  for _, key in ipairs({ "beast_mastery", "marksmanship", "survival" }) do
    local p = V.WEIGHTS.HUNTER[key]
    for _, ctx in ipairs({ "raid", "dungeon", "leveling" }) do
      local list = (ctx == "raid") and p or p[ctx]
      local found, tier = hasWord(list, "Hit")
      if ctx ~= "leveling" then
        check(found and tier.hitKind == "ranged",
          "HUN-04: HUNTER." .. key .. " " .. ctx .. " Hit has hitKind = 'ranged' (got "
            .. tostring(tier and tier.hitKind) .. ")")
      elseif found then
        check(tier.hitKind == "ranged" and tier.capPercent == 5,
          "HUN-04: HUNTER." .. key .. " leveling Hit has 5% ranged cap")
      end
    end
  end
end

-- 3. D-08 / Batch 4 PR 6 + audit B3: Bear fetched 2026-12-31; inert bottom Defense tier preserved
do
  for _, key in ipairs({ "feral_bear", "feral_bear_offensive" }) do
    local p = V.WEIGHTS.DRUID[key]
    check(p.fetched == "2026-12-31",
      "Batch 4 PR 6: DRUID." .. key .. " fetched == 2026-12-31 (got " .. tostring(p.fetched) .. ")")
  end
  local bear = V.WEIGHTS.DRUID.feral_bear
  local tiers = bear.tiers or {}
  check(#tiers == 8, "B3: DRUID.feral_bear raid keeps all 8 tiers (got " .. #tiers .. ")")
  local last = tiers[#tiers]
  check(last and last.stats and last.stats[1] == "Defense" and last.afterValue == 440,
    "B3: DRUID.feral_bear tier 8 is Defense (afterValue 440), keeping Dodge out of the forgiven bottom slot")
  local v = V.orderVerdict({ Defense = 10 }, { Dodge = 10 },
    { class = "DRUID", weightsKey = "feral_bear", context = "raid", level = 60, playerDefense = 450 },
    nil, bear)
  check(v == "TRADE_OFF", "B3: +10 Defense (above 440) vs -10 Dodge is TRADE_OFF (got " .. tostring(v) .. ")")
end

-- 4. D-03: Leveling Expertise 5.0, Defense uncapped; Dungeon Expertise 5.5 (17 records) & Prot Warrior parry 11% (3)
do
  local lvExp, lvDefCapped = 0, 0
  for class, byKey in pairs(V.WEIGHTS) do
    for key, p in pairs(byKey) do
      local lv = p.leveling
      if lv then
        for _, t in ipairs(lv.tiers or {}) do
          if t.stats and t.stats[1] == "Expertise" then
            lvExp = lvExp + 1
            check(t.capPercent == 5,
              "D-03: " .. class .. "." .. key .. ".leveling Expertise is 5% (got " .. tostring(t.capPercent) .. ")")
          end
          if t.stats and t.stats[1] == "Defense" and (t.capValue ~= nil or t.afterValue ~= nil) then
            lvDefCapped = lvDefCapped + 1
          end
        end
      end
    end
  end
  check(lvExp > 0, "D-03: at least one leveling Expertise tier checked")
  check(lvDefCapped == 0, "D-03: zero capped leveling Defense tiers (got " .. lvDefCapped .. ")")

  local dgExp = 0
  for class, byKey in pairs(V.WEIGHTS) do
    for key, p in pairs(byKey) do
      local dg = p.dungeon
      if dg then
        for _, t in ipairs(dg.tiers or {}) do
          if t.stats and t.stats[1] == "Expertise" then
            dgExp = dgExp + 1
            check(t.capPercent == 5.5 or t.afterPercent == 5.5,
              "D-03: " .. class .. "." .. key .. ".dungeon Expertise uses 5.5% (got "
                .. tostring(t.capPercent) .. "/" .. tostring(t.afterPercent) .. ")")
          end
        end
      end
    end
  end
  check(dgExp >= 17, "D-03: >= 17 dungeon Expertise tiers at 5.5% (got " .. dgExp .. ")")

  for _, key in ipairs({ "prot", "prot_defensive", "prot_offensive" }) do
    local found, parry = hasWord(V.WEIGHTS.WARRIOR[key].dungeon, "Parry")
    if found and parry.capPercent ~= nil then
      check(parry.capPercent == 11,
        "D-03: WARRIOR." .. key .. ".dungeon Parry cap is 11% (got " .. tostring(parry.capPercent) .. ")")
    end
  end
end

-- 5. R-02 + Prot Paladin ×3: no phantom 11% spell-hit dungeon tiers
do
  for _, t in ipairs(V.WEIGHTS.ROGUE.assassination.dungeon.tiers or {}) do
    check(not (t.hitKind == "spell" and t.capPercent == 11),
      "R-02: ROGUE.assassination.dungeon has no 11% spell-hit tier")
  end
  for _, key in ipairs({ "prot", "prot_defensive", "prot_offensive" }) do
    for _, t in ipairs(V.WEIGHTS.PALADIN[key].dungeon.tiers or {}) do
      check(not (t.hitKind == "spell" and t.capPercent == 11),
        "Batch 2: PALADIN." .. key .. ".dungeon has no 11% spell-hit tier")
    end
  end
end

-- 6. P-06 + Ruling 5: zero SpellPenetration on all 9 specs in all 3 contexts + 14 caveats
do
  local noPen = {
    { "PALADIN", "ret" }, { "DRUID", "balance" }, { "SHAMAN", "elemental" },
    { "MAGE", "arcane" }, { "MAGE", "fire" }, { "MAGE", "frost" },
    { "WARLOCK", "affliction" }, { "WARLOCK", "demonology" }, { "WARLOCK", "destruction" },
  }
  for _, spec in ipairs(noPen) do
    local p = V.WEIGHTS[spec[1]][spec[2]]
    for _, ctx in ipairs({ "raid", "dungeon", "leveling" }) do
      local list = (ctx == "raid") and p or p[ctx]
      check(not hasWord(list, "SpellPenetration"),
        "Ruling 5: " .. spec[1] .. "." .. spec[2] .. " " .. ctx .. " ranks no SpellPenetration")
    end
  end
  local cav = readFile("data/wowhead_profile_caveats.json")
  check(type(cav) == "string", "wowhead_profile_caveats.json readable")
  local count = 0
  for _ in cav:gmatch('"text"%s*:') do count = count + 1 end
  check(count == 16, "Ruling 5 + B4-66: wowhead_profile_caveats.json carries 16 caveats (got " .. count .. ")")
  for _, k in ipairs({ "PALADIN.ret", "DRUID.balance", "SHAMAN.elemental", "MAGE.arcane", "MAGE.fire", "MAGE.frost",
      "WARLOCK.affliction", "WARLOCK.demonology", "WARLOCK.destruction", "PRIEST.shadow" }) do
    check(cav:find('"' .. k .. '"', 1, true) ~= nil, "Ruling 5: caveat present for " .. k)
    check(V.WEIGHTS[k:match("^([^.]+)")][k:match("%.(.+)$")].caveat:find("not ranked", 1, true) ~= nil,
      "Ruling 5: " .. k .. " caveat carries 'not ranked' wording")
  end
  for _, k in ipairs({ "PALADIN.holy", "PALADIN.prot", "PALADIN.prot_defensive", "PALADIN.prot_offensive" }) do
    check(cav:find('"' .. k .. '"', 1, true) ~= nil, "Ruling 5: Maxroll caveat present for " .. k)
  end
end

-- 7. P-07 / P-08 Shockadin 5.5% dungeon / 5.0% leveling; P-12 prot_offensive orderNote
do
  local _, dgExp = hasWord(V.WEIGHTS.PALADIN.shockadin.dungeon, "Expertise")
  local _, lvExp = hasWord(V.WEIGHTS.PALADIN.shockadin.leveling, "Expertise")
  check(dgExp and dgExp.capPercent == 5.5,
    "P-07: PALADIN.shockadin.dungeon Expertise caps at 5.5%")
  check(lvExp and lvExp.capPercent == 5,
    "P-08: PALADIN.shockadin.leveling Expertise caps at 5.0%")
  local dgJson = readFile("data/dungeon_stat_priorities.json")
  check(type(dgJson) == "string" and dgJson:find('"parry": 11', 1, true) ~= nil or dgJson:find("11%", 1, true) ~= nil,
    "D-03: dungeon JSON updated for 11% parry")
  check(type(dgJson) == "string" and dgJson:find('"class": "Paladin"', 1, true) ~= nil
      and dgJson:find('"profile": "Offensive"', 1, true) ~= nil
      and dgJson:find("Spell Damage > Hit (to 6% melee) > Expertise (to 5.5%)", 1, true) ~= nil,
    "P-12: dungeon JSON Paladin Protection Offensive orderVerbatim matches its list")
end

-- 8. Maxroll Dec 2026 leveling re-source: zero Hit 17% / Icy Veins / Mobalytics; PR #311 & PR #401 preserved
do
  local lvJson = readFile("data/leveling_stat_priorities.json")
  check(type(lvJson) == "string", "leveling_stat_priorities.json readable")
  check(lvJson:find('"orderDoc"', 1, true) == nil, "leveling JSON decoupled from orderDoc")
  check(lvJson:find("Icy Veins", 1, true) == nil, "leveling JSON has zero Icy Veins references")
  check(lvJson:find("Mobalytics", 1, true) == nil, "leveling JSON has zero Mobalytics references")
  check(lvJson:find("Hit 17%", 1, true) == nil, "leveling JSON has zero 'Hit 17%' leaks")
  check(V.WEIGHTS.PALADIN.prot.leveling.listSource == "Owner-preserved (PR #311)",
    "Ruling 4: PR #311 Prot Paladin leveling preserved")
  check(V.WEIGHTS.PRIEST.holy.leveling.listSource == "Owner-preserved (PR #401)",
    "Ruling 4: PR #401 Holy Priest leveling preserved")
  -- B1: Shaman Elemental & Restoration leveling re-sourced from Maxroll Dec 30, 2026
  local ele = V.WEIGHTS.SHAMAN.elemental.leveling.tiers or {}
  check(#ele == 4
      and ele[1].stats[1] == "SpellPower"
      and ele[2].stats[1] == "Hit" and ele[2].capPercent == 4 and ele[2].hitKind == "spell"
      and ele[3].stats[1] == "Crit"
      and table.concat(ele[4].stats, ",") == "Spirit,Intellect",
    "B1: SHAMAN.elemental leveling matches Maxroll Dec 30, 2026 (Spell Power > Hit 4% spell > Crit > Spirit / Intellect)")
  local resto = V.WEIGHTS.SHAMAN.resto.leveling.tiers or {}
  check(#resto == 2
      and resto[1].stats[1] == "Healing"
      and table.concat(resto[2].stats, ",") == "Intellect,Spirit,SpellPower,SpellDamage",
    "B1: SHAMAN.resto leveling matches Maxroll Dec 30, 2026 (Healing Power > Intellect / Spirit / Spell Power)")
  -- B2: Holy Paladin leveling matches Maxroll Dec 8, 2026
  local hpal = V.WEIGHTS.PALADIN.holy.leveling.tiers or {}
  check(#hpal == 4
      and hpal[1].stats[1] == "Healing"
      and hpal[2].stats[1] == "Intellect"
      and hpal[3].stats[1] == "Crit"
      and hpal[4].stats[1] == "Spirit",
    "B2: PALADIN.holy leveling matches Maxroll Dec 8, 2026 (Healing Power > Intellect > Crit > Spirit)")
  -- Warrior orderNote attributes Weapon Damage first to Maxroll's FAQ
  check(lvJson:find("Weapon Damage first comes from the FAQ", 1, true) ~= nil,
    "Warrior orderNote attributes Weapon Damage first to Maxroll's FAQ")
end

print(("touchstone_batch2_gen_data_spec: %d check(s), %d failed"):format(checks, failed))
if failed == 0 then print("touchstone_batch2_gen_data_spec: ok") end
os.exit(failed == 0 and 0 or 1)
