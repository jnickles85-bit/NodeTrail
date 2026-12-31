-- The 2026-11-29 data refresh (fk/touchstone-data-refresh).
--
--   1. Every endgame list is the Wowhead page fetched 2026-11-29, and the
--      generated region matches the data files (the generator's --check).
--   2. Every pack carries a nested Leveling list. Since FIN-11 its order is
--      the spec's line in Mightie's WoW Forever stat priority doc, with Hit,
--      Expertise and Defense capped at the doc's numbers (Mightie,
--      2026-11-30); the Icy Veins page, or Mobalytics for Warlock, stays its
--      original source. Feral Bear's Defensive list is the doc's Survival
--      line and its Offensive list the Threat line.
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
    if class == "PALADIN" and key == "shockadin" then
      -- (card t_42499400) The Shockadin kit is hand-written outside the
      -- generated region and anchors on the Retribution pages; its record date
      -- is the dossier read (2026-12-22), not the 2026-11-29 Wowhead fetch.
      check(pack.fetched == "2026-12-22", id .. " endgame list records the dossier read 2026-12-22 (got " .. tostring(pack.fetched) .. ")")
    else
      check(pack.fetched == "2026-11-29", id .. " endgame list fetched 2026-11-29 (got " .. tostring(pack.fetched) .. ")")
    end
    check(type(pack.url) == "string" and pack.url:find("wowhead.com/forever/guide/classes/", 1, true),
      id .. " endgame list is the Wowhead page")
    check(pack.context == nil, id .. " endgame list carries no context word")
    for i, tier in ipairs(pack.tiers or {}) do
      check(tier.capPercent ~= 1, id .. " tier " .. i .. " (" .. tostring(tier.name) .. ") has no bogus 1% cap")
    end
    if pack.leveling ~= nil then withLeveling = withLeveling + 1 end
  end
end
check(packs == 34, "34 endgame packs: 33 Wowhead packs + the hand-written Shockadin kit (got " .. packs .. ")")

-- IMP-04: the generator check runs through os.execute (real exit codes on
-- cmd.exe and sh) with output redirected to a log file; Python is probed
-- as `python` first, then `python3`.
local IS_WIN = package.config:sub(1, 1) == "\\"
local function normRc(rc)
  if type(rc) == "number" then
    if rc > 255 then rc = math.floor(rc / 256) end
    return rc
  end
  return rc == true and 0 or 1
end
local function pythonExe()
  for _, cand in ipairs({ "python", "python3" }) do
    if normRc(os.execute(cand .. " --version >" .. (IS_WIN and "NUL" or "/dev/null") .. " 2>&1")) == 0 then
      return cand
    end
  end
  return "python"
end
local genCmd = (IS_WIN and "cd /d \"" .. root .. "\"" or "cd \"" .. root .. "\"")
  .. " && " .. pythonExe() .. " tools/gen_wowhead_priorities.py --check"
local genLog = (IS_WIN and (os.getenv("TEMP") or ".") or "/tmp")
  .. "/mp-gen-check-" .. tostring(os.time()) .. "-" .. tostring(math.floor(os.clock() * 100000)) .. ".log"
local genRc = normRc(os.execute(genCmd .. " >" .. '"' .. genLog .. '" 2>&1'))
local genF = io.open(genLog, "rb")
local genOut = genF and genF:read("*a") or ""
if genF then genF:close() end
os.remove(genLog)
check(genRc == 0 and genOut:find("already up to date", 1, true) ~= nil,
  "the generated WEIGHTS region matches the data files: " .. genOut)

local ret = V.WEIGHTS.PALADIN.ret
local names = {}
for _, t in ipairs(ret.tiers) do names[#names + 1] = t.name end
check(table.concat(names, ",") == "Hit,Expertise,Weapon DPS,Crit,Haste,Weapon Skill,Strength,Spell Damage,"
    .. "Agility,Intellect,Attack Power,Spell Penetration,Stamina",
  -- OWNER-ADOPTED (Jeremy, Dec 13, 2026): Weapon DPS lifted from tier 6 to tier 3,
  -- after the caps and ahead of crit/stats.
  "Retribution is the 2026-11-23 Wowhead list with the owner-adopted Weapon DPS placement (got "
    .. table.concat(names, ",") .. ")")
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
check(withLeveling == 34, "all 34 packs carry a Leveling list (got " .. withLeveling .. ")")
local SPELL_KEYS = { holy = true, balance = true, resto = true, elemental = true, disc = true, shadow = true,
  arcane = true, fire = true, frost = true, affliction = true, demonology = true, destruction = true }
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
          id .. " keeps Mobalytics as its original source")
      elseif class == "DRUID" and (key == "feral_bear" or key == "feral_bear_offensive") then
        check(lv.url == "docs/forever-l60-stat-priorities-2026-11-29.txt",
          id .. " has no original page; it names the doc")
      elseif class == "PALADIN" and key == "shockadin" then
        -- (card t_42499400; HOLD fix t_078078f5) The hand-written Shockadin
        -- leveling list: its order is the doc's OWN Shockadin line
        -- (docs/forever-l60-stat-priorities-2026-11-29.txt, Retribution notes
        -- — 'Shockadin build: Weapon DPS > Hit 8% > Spell Power > Crit >
        -- Expertise 6.5%.'), and its page record is W21 (Retribution leveling
        -- tips), the page that prints the Shockadin gear direction.
        check(lv.listSource == "Mightie stat priority doc"
            and lv.url == "https://www.wowhead.com/forever/guide/classes/paladin/retribution/dps-leveling-tips",
          id .. " names the priorities doc as its list source and W21 as its page")
      else
        check(lv.listSource == "Icy Veins" and lv.url:find("icy-veins.com/wow-forever/", 1, true),
          id .. " keeps Icy Veins as its original source")
      end
      check(lv.source:find("Leveling context below 60 only", 1, true) ~= nil, id .. " source says when it applies")
      if class == "PALADIN" and key == "shockadin" then
        check(lv.source:find("Shockadin build: Weapon DPS > Hit 8% > Spell Power > Crit > Expertise 6.5%", 1, true) ~= nil,
          id .. " source quotes the doc's own Shockadin line")
        check(lv.source:find("Mightie's WoW Forever level 60", 1, true) ~= nil,
          id .. " source cites the doc line its order comes from")
      else
        check(lv.source:find("Order from Mightie's WoW Forever level 60", 1, true) ~= nil,
          id .. " source cites the doc line its order comes from")
      end
      -- Caps (Mightie, 2026-11-30): Hit, Expertise and Defense only, at the
      -- doc's numbers. A second Hit or Expertise tier is the line's second
      -- window, starting at the first cap.
      local firstCap = {}
      local isSpell = SPELL_KEYS[key] == true and not (class == "PALADIN" and key ~= "holy")
      for i, tier in ipairs(lv.tiers) do
        local w = tier.stats[1]
        local capped = tier.capPercent ~= nil or tier.capValue ~= nil or tier.afterPercent ~= nil or tier.afterValue ~= nil
        local tag = id .. " tier " .. i .. " (" .. tostring(tier.name) .. ")"
        check(tier.levelingOnly == nil, tag .. " is not tagged leveling-only")
        if w == "Hit" or w == "Expertise" or w == "Defense" then
          check(capped and #tier.stats == 1, tag .. " is capped and alone on its tier")
          if firstCap[w] == nil then
            check(tier.afterPercent == nil and tier.afterValue == nil, tag .. " first window starts at zero")
            if w == "Hit" then
              local want = isSpell and 4 or 5
              check(tier.capPercent == want and tier.hitKind == (isSpell and "spell" or "melee"),
                tag .. " is the doc's same-level " .. want .. "% hit cap (got " .. tostring(tier.capPercent) .. ")")
            elseif w == "Expertise" then
              check(tier.capPercent == 6.5 and tier.valueUnit == "percent", tag .. " is the doc's 6.5% Expertise cap")
            else
              check(tier.capValue == 440 and tier.capUnit == "raw", tag .. " is the doc's 440 Defense cap")
            end
            firstCap[w] = tier.capPercent or tier.capValue
          else
            check(tier.afterPercent == firstCap[w] and type(tier.capPercent) == "number" and tier.capPercent > firstCap[w],
              tag .. " second window starts at the first cap")
          end
        else
          check(not capped, tag .. " carries no cap")
        end
      end
    end
  end
end
for _, key in ipairs({ "prot", "prot_defensive", "prot_offensive" }) do
  check(V.WEIGHTS.WARRIOR[key].leveling and V.WEIGHTS.WARRIOR[key].leveling.url == V.WEIGHTS.WARRIOR.prot.leveling.url,
    "WARRIOR." .. key .. " shares the one Protection leveling list")
end
-- Feral Bear (Mightie, 2026-11-30): Defensive is the doc's Survival line,
-- Offensive the Threat line.
do
  local function names(p)
    local t = {}
    for _, x in ipairs(p.tiers) do t[#t + 1] = x.name end
    return table.concat(t, ",")
  end
  local def = V.WEIGHTS.DRUID.feral_bear.leveling
  local off = V.WEIGHTS.DRUID.feral_bear_offensive.leveling
  check(def and names(def) == "Armor & Stamina,Defense,Agility,Dodge",
    "Feral Bear Defensive leveling is the Survival line (got " .. tostring(def and names(def)) .. ")")
  check(off and names(off) == "Weapon DPS,Hit,Expertise,Expertise,Strength,Agility & Critical Strike Chance",
    "Feral Bear Offensive leveling is the Threat line (got " .. tostring(off and names(off)) .. ")")
  check(off and off.tiers[3].capPercent == 6.5 and off.tiers[4].afterPercent == 6.5 and off.tiers[4].capPercent == 14,
    "Threat's 'Expertise 6.5% (then to 14%)' is two windows")
end
-- Protection Paladin leveling is the doc's amendment line (Dec 6, 2026,
-- superseded Dec 13, 2026; see touchstone_prot_leveling_order_spec.lua):
-- Block Chance stands alone, and Armor IS on the line now, alone on its
-- own tier (fourth). (The Dec 6 line did not name Armor at all; before
-- the amendments, the compiled line tied Armor with Block chance.)
for _, key in ipairs({ "prot", "prot_defensive", "prot_offensive" }) do
  local lv = V.WEIGHTS.PALADIN[key] and V.WEIGHTS.PALADIN[key].leveling
  local blockTier, armorTier
  for _, t in ipairs(lv and lv.tiers or {}) do
    if t.name:find("Block", 1, true) then blockTier = t end
    for _, w in ipairs(t.stats or {}) do
      if w == "Armor" then armorTier = t end
    end
  end
  check(blockTier and blockTier.name == "Block Chance" and #blockTier.stats == 1
      and blockTier.stats[1] == "BlockChance",
    "PALADIN." .. key .. " leveling Block is Block Chance, alone on its tier")
  check(armorTier ~= nil and armorTier.name == "Armor"
      and #armorTier.stats == 1 and armorTier.stats[1] == "Armor",
    "PALADIN." .. key .. " leveling ranks Armor alone on its tier (the Dec 13 amendment names it)")
end
-- The doc's Protection Warrior line ends Parry / Dodge / Block Value.
do
  local wt = V.WEIGHTS.WARRIOR.prot.leveling.tiers
  local last = wt[#wt].stats
  check(#last == 3 and last[1] == "Parry" and last[2] == "Dodge" and last[3] == "Block",
    "WARRIOR.prot leveling ends with Parry, Dodge and Block Value tied")
end
-- Review on d670f2f: the live Restoration Shaman page lists 7 items.
do
  local rs = V.WEIGHTS.SHAMAN.resto or V.WEIGHTS.SHAMAN.restoration
  local rsNames = {}
  for _, t in ipairs(rs and rs.tiers or {}) do rsNames[#rsNames + 1] = t.name end
  -- The page's 7th item was a leveling-only Spell Damage tail; the PR 2 defect fix
  -- (ruling 2026-12-13) dropped it and ranks Stamina instead. The same-day
  -- owner-adopted healer order (Jeremy, Dec 13, 2026) then set the ladder:
  -- MP5 above Crit, Spirit above Intellect, Stamina dead last.
  check(table.concat(rsNames, ",") == "Healing Power,MP5,Crit,Haste,Intellect,Spirit,Stamina",
    "the Restoration Shaman endgame list is the owner healer order with Stamina in place of "
      .. "the removed leveling-only tail (got " .. table.concat(rsNames, ",") .. ")")
end
local lock = V.WEIGHTS.WARLOCK.affliction.leveling
local lockNames = {}
for _, t in ipairs(lock.tiers) do lockNames[#lockNames + 1] = t.name end
check(table.concat(lockNames, ",") == "Hit,Spell Damage & Shadow Damage,Crit & Haste,Intellect,Spirit",
  "the doc's Affliction line (got " .. table.concat(lockNames, ",") .. ")")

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
-- Healer specs carry their own Dungeon list from Dec 13, 2026 (the Raid order
-- shared: healer lists carry no cap, so nothing moves with the context). Every
-- other spec keeps the Wowhead list in Dungeon.
check(V.profileFor(spec({ context = "dungeon", level = 14 })) == resto.dungeon,
  "Dungeon: the healer's own Dungeon list")
check(V.profileFor(spec({ context = "raid", level = 14 })) == resto, "Raid: the Wowhead list")
check(V.profileFor(spec({ level = 14 })) == resto, "no context word: the Wowhead list")
check(V.profileFor({ class = "DRUID", weightsKey = "feral_bear", context = "leveling", level = 14 })
    == V.WEIGHTS.DRUID.feral_bear.leveling, "Feral Bear at Leveling gets its Survival leveling list")
check(V.profileFor({ class = "DRUID", weightsKey = "feral_bear_offensive", context = "leveling", level = 14 })
    == V.WEIGHTS.DRUID.feral_bear_offensive.leveling, "Feral Bear Offensive at Leveling gets its Threat leveling list")
check(V.profileFor({ class = "DRUID", weightsKey = "feral_bear", context = "leveling", level = 60 })
    == V.WEIGHTS.DRUID.feral_bear, "Feral Bear at 60 keeps its Wowhead list")
-- The role-word lookups go through the same choice.
check(V.profileFor({ class = "PALADIN", role = "melee", clientRole = "DAMAGER", context = "leveling", level = 20 })
    == ret.leveling, "a role-word Retribution spec at Leveling gets the Leveling list")

-- A Leveling verdict names the same profile and decides on the Leveling order.
-- RE-PINNED (Jeremy, Dec 13, 2026): the leveling line now mirrors the endgame
-- order, which ranks Spirit above Intellect — so the same pair is decided by
-- Spirit, on the Leveling list, under the same name.
local v, r, d = V.weightedVerdict({ Intellect = 3 }, { Spirit = 3 }, spec({ context = "leveling", level = 14 }))
check(type(d) == "table" and d.decidedBy == "Spirit" and type(r) == "string" and r:find("[Restoration]", 1, true),
  "a Leveling Resto verdict is decided on the Leveling order under the same name (got "
    .. tostring(v) .. ": " .. tostring(r) .. ")")

if failed > 0 then
  io.stderr:write(("touchstone_leveling_lists_spec: %d failure(s)\n"):format(failed))
  os.exit(1)
end
print("touchstone_leveling_lists_spec: ok")
