-- The 2026-11-29 data refresh (fk/touchstone-data-refresh).
--
--   1. Every endgame list is the Wowhead page fetched 2026-11-29, and the
--      generated region matches the data files (the generator's --check).
--   2. Each pack except Feral Bear carries a nested Leveling list: Icy Veins,
--      or Mobalytics for Warlock (Mightie's 2026-11-29 exception to the
--      Wowhead-only rule; it covers these lists and nothing else).
--   3. Verdict.profileFor hands back the Leveling list only when the context
--      is "leveling" and the player is below 60 (an unknown level counts as
--      below). Dungeon, Raid, level 60 and a spec with no context keep the
--      Wowhead list.
--   4. Retribution's "Hit Chance (1%)" markers are not read as 1% caps.
--
-- Run from the repo root:  lua5.1 tests/touchstone_leveling_lists_spec.lua

local here = (arg and arg[0] or "tests/touchstone_leveling_lists_spec.lua"):match("^(.*)[/\\][^/\\]*$") or "."
local root = here:gsub("[/\\]tests$", "")
if root == "tests" then root = "." end
local TOUCH = root .. "/MightiePack/Modules/Touchstone/"

local failed = 0
local function check(cond, msg)
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

local playerLevel = nil
function UnitLevel(unit) if unit == "player" then return playerLevel end end

local V = assert(loadfile(TOUCH .. "ChestAdvisor/Verdict.lua"))()
check(type(V) == "table" and type(V.WEIGHTS) == "table", "Verdict.lua loads with WEIGHTS")
check(type(V.levelingListFor) == "function", "Verdict.levelingListFor is published")

-- ---- 1. endgame lists ------------------------------------------------------
local packs, withLeveling = 0, 0
for class, byKey in pairs(V.WEIGHTS) do
  for key, pack in pairs(byKey) do
    packs = packs + 1
    local id = class .. "." .. key
    check(pack.fetched == "2026-11-29", id .. " endgame list fetched 2026-11-29 (got " .. tostring(pack.fetched) .. ")")
    check(type(pack.url) == "string" and pack.url:find("wowhead.com/forever/guide/classes/", 1, true),
      id .. " endgame list is the Wowhead page")
    check(pack.context == nil, id .. " endgame list carries no context word")
    for i, tier in ipairs(pack.tiers or {}) do
      check(tier.capPercent ~= 1, id .. " tier " .. i .. " (" .. tostring(tier.name) .. ") has no bogus 1% cap")
    end
    if pack.leveling ~= nil then withLeveling = withLeveling + 1 end
  end
end
check(packs == 33, "33 endgame packs (got " .. packs .. ")")

local gen = io.popen("cd '" .. root .. "' && python3 tools/gen_wowhead_priorities.py --check 2>&1; echo rc=$?")
local genOut = gen and gen:read("*a") or ""
if gen then gen:close() end
check(genOut:find("rc=0", 1, true) ~= nil and genOut:find("already up to date", 1, true) ~= nil,
  "the generated WEIGHTS region matches the data files: " .. genOut)

local ret = V.WEIGHTS.PALADIN.ret
local names = {}
for _, t in ipairs(ret.tiers) do names[#names + 1] = t.name end
check(table.concat(names, ",") == "Hit,Expertise,Crit,Haste,Weapon Skill,Weapon DPS,Strength,Spell Damage,"
    .. "Agility,Intellect,Attack Power,Spell Penetration,Stamina",
  "Retribution is the 2026-11-23 Wowhead list (got " .. table.concat(names, ",") .. ")")
check(ret.updated == "2026-11-23", "Retribution page date is 2026-11-23")
check(ret.tiers[1].capPercent == 8 and ret.tiers[1].hitKind == "melee",
  "Retribution Hit uses the page's 8% melee cap, not the (1%) marker")
check(ret.tiers[2].capPercent == 6.5, "Retribution Expertise uses the page's 6.5% soft cap")
check(ret.tiers[3].capPercent == nil and ret.tiers[4].capPercent == nil,
  "Retribution Crit and Haste carry no cap")
for _, key in ipairs({ "beast_mastery", "marksmanship", "survival" }) do
  local h = V.WEIGHTS.HUNTER[key]
  local hit
  for _, t in ipairs(h.tiers) do if t.name == "Hit" then hit = t end end
  check(hit and hit.capPercent == 8, "HUNTER." .. key .. " Hit cap is 8% (got " .. tostring(hit and hit.capPercent) .. ")")
end
local enh = V.WEIGHTS.SHAMAN.enhancement
check(enh.caveat == "Hit past the listed 8% melee minimum is not scored.",
  "the stale Mental Dexterity caveat is gone from Enhancement")

-- ---- 2. the leveling lists -------------------------------------------------
check(withLeveling == 31, "31 packs carry a Leveling list: 33 less the two Feral Bear lists (got " .. withLeveling .. ")")
check(V.WEIGHTS.DRUID.feral_bear.leveling == nil and V.WEIGHTS.DRUID.feral_bear_offensive.leveling == nil,
  "Feral Bear has no Leveling list")
for class, byKey in pairs(V.WEIGHTS) do
  for key, pack in pairs(byKey) do
    local lv = pack.leveling
    if lv ~= nil then
      local id = class .. "." .. key .. ".leveling"
      check(lv.kind == "order" and lv.context == "leveling" and type(lv.tiers) == "table" and #lv.tiers > 0,
        id .. " is an order-only Leveling list")
      check(lv.name == pack.name, id .. " keeps the pack's display name")
      check(lv.w == nil, id .. " invents no numeric weights")
      if class == "WARLOCK" then
        check(lv.listSource == "Mobalytics" and lv.url:find("mobalytics.gg", 1, true),
          id .. " is the Mobalytics list")
      else
        check(lv.listSource == "Icy Veins" and lv.url:find("icy-veins.com/wow-forever/", 1, true),
          id .. " is the Icy Veins list")
      end
      check(lv.source:find("Leveling context below 60 only", 1, true) ~= nil, id .. " source says when it applies")
      for i, tier in ipairs(lv.tiers) do
        check(tier.capPercent == nil and tier.capValue == nil and tier.levelingOnly == nil,
          id .. " tier " .. i .. " carries no cap (the leveling pages publish none)")
      end
    end
  end
end
for _, key in ipairs({ "prot", "prot_defensive", "prot_offensive" }) do
  check(V.WEIGHTS.WARRIOR[key].leveling and V.WEIGHTS.WARRIOR[key].leveling.url == V.WEIGHTS.WARRIOR.prot.leveling.url,
    "WARRIOR." .. key .. " shares the one Protection leveling list")
end
-- Review on d670f2f: Icy Veins defines Protection Paladin's "Block" as the
-- chance to block, so it is Block Chance only; Protection Warrior's page names
-- both, so it keeps the tie.
for _, key in ipairs({ "prot", "prot_defensive", "prot_offensive" }) do
  local lv = V.WEIGHTS.PALADIN[key] and V.WEIGHTS.PALADIN[key].leveling
  local blockTier
  for _, t in ipairs(lv and lv.tiers or {}) do
    if t.name:find("Block", 1, true) then blockTier = t end
  end
  check(blockTier and blockTier.name == "Block Chance" and #blockTier.stats == 1 and blockTier.stats[1] == "BlockChance",
    "PALADIN." .. key .. " leveling Block is Block Chance only")
end
do
  local wt = V.WEIGHTS.WARRIOR.prot.leveling.tiers
  local last = wt[#wt].stats
  local hasValue, hasChance = false, false
  for _, w in ipairs(last) do
    if w == "Block" then hasValue = true end
    if w == "BlockChance" then hasChance = true end
  end
  check(hasValue and hasChance, "WARRIOR.prot leveling keeps Block Value and Block Chance tied")
end
-- Review on d670f2f: the live Restoration Shaman page lists 7 items.
do
  local rs = V.WEIGHTS.SHAMAN.resto or V.WEIGHTS.SHAMAN.restoration
  local rsNames = {}
  for _, t in ipairs(rs and rs.tiers or {}) do rsNames[#rsNames + 1] = t.name end
  check(table.concat(rsNames, ",") == "Healing Power,Crit,Haste,Intellect,Spirit,MP5,Spell Damage",
    "the Restoration Shaman endgame list is the page's 7 items (got " .. table.concat(rsNames, ",") .. ")")
end
local lock = V.WEIGHTS.WARLOCK.affliction.leveling
local lockNames = {}
for _, t in ipairs(lock.tiers) do lockNames[#lockNames + 1] = t.name end
check(table.concat(lockNames, ",") == "Spell Damage,Hit,Intellect,Stamina,Crit,Spirit,Haste",
  "the Mobalytics Warlock list (got " .. table.concat(lockNames, ",") .. ")")

-- ---- 3. which list profileFor hands back -----------------------------------
local function spec(o)
  local s = { class = "DRUID", weightsKey = "resto", clientRole = "HEALER", role = "spell" }
  for k, v in pairs(o or {}) do s[k] = v end
  return s
end
local resto = V.WEIGHTS.DRUID.resto
check(V.profileFor(spec({ context = "leveling", level = 14 })) == resto.leveling, "Leveling below 60: the Leveling list")
check(V.profileFor(spec({ context = "leveling", level = 59 })) == resto.leveling, "Leveling at 59: the Leveling list")
check(V.profileFor(spec({ context = "leveling", level = 60 })) == resto, "Leveling at 60: the Wowhead list")
playerLevel = nil
check(V.profileFor(spec({ context = "leveling" })) == resto.leveling, "Leveling, level unknown: the Leveling list")
playerLevel = 60
check(V.profileFor(spec({ context = "leveling" })) == resto, "Leveling, the client says 60: the Wowhead list")
playerLevel = nil
check(V.profileFor(spec({ context = "dungeon", level = 14 })) == resto, "Dungeon: the Wowhead list")
check(V.profileFor(spec({ context = "raid", level = 14 })) == resto, "Raid: the Wowhead list")
check(V.profileFor(spec({ level = 14 })) == resto, "no context word: the Wowhead list")
check(V.profileFor({ class = "DRUID", weightsKey = "feral_bear", context = "leveling", level = 14 })
    == V.WEIGHTS.DRUID.feral_bear, "Feral Bear at Leveling keeps its Wowhead list")
-- The role-word lookups go through the same choice.
check(V.profileFor({ class = "PALADIN", role = "melee", clientRole = "DAMAGER", context = "leveling", level = 20 })
    == ret.leveling, "a role-word Retribution spec at Leveling gets the Leveling list")

-- A Leveling verdict names the same profile and decides on the Leveling order.
local v, r, d = V.weightedVerdict({ Intellect = 3 }, { Spirit = 3 }, spec({ context = "leveling", level = 14 }))
check(type(d) == "table" and d.decidedBy == "Intellect" and type(r) == "string" and r:find("[Restoration]", 1, true),
  "a Leveling Resto verdict is decided on the Leveling order under the same name (got "
    .. tostring(v) .. ": " .. tostring(r) .. ")")

if failed > 0 then
  io.stderr:write(("touchstone_leveling_lists_spec: %d failure(s)\n"):format(failed))
  os.exit(1)
end
print("touchstone_leveling_lists_spec: ok")
