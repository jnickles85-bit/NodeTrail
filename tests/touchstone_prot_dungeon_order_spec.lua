-- Protection Paladin DUNGEON order + cap-aware Defense (Dec 13, 2026):
-- the three Protection packs carry a nested `dungeon` list, and Defense
-- stands twice on it — the structural half of the Dec 2026 Prot
-- priorities review (the leveling half is pinned by
-- touchstone_prot_leveling_order_spec.lua; the weights by
-- touchstone_prot_paladin_reprice_spec.lua).
--
-- HOW THE TWO ENDGAME ORDERS MAP ONTO THE SHIPPED PROFILES. The shipped
-- profiles carry ONE endgame list per variant (Wowhead's lists) plus a
-- nested leveling list; there is no dungeon/raid split in the data.
-- The review's RAID order is Wowhead's Balanced list itself — the
-- `prot` pack's own tiers, unchanged, still read by the Raid context.
-- The DUNGEON order (Wowhead Balanced adapted to level-62 bosses:
-- Defense cap 435, melee Hit cap 6% total, spell Hit to 11% total,
-- Block Chance ahead of Expertise, Parry/Dodge tied, Intellect dead
-- last, below Strength) rides as a nested `dungeon` list on all three
-- Protection packs — one record in data/dungeon_stat_priorities.json,
-- the leveling record's own keying — selected by
-- Verdict.dungeonListFor when the Context setting is Dungeon, at any
-- level. No source publishes a dungeon-only ordered list; the record
-- is marked DIRECTIONAL and names its sources.
--
-- CAP-AWARE DEFENSE, AND THE BOUNDARY RULE (Gemini Neon's ruling,
-- adopted by the owner): Defense occupies two tier positions. The
-- walk clamps each swap by the window between them (the same
-- clampedWindowDelta machinery the Hit caps use, with the raw Defense
-- skill total as the current read), so movement that CROSSES the cap
-- is judged at the pre-cap position, and only movement wholly above
-- the cap is judged at the post-cap position. Equivalently: the
-- pre-cap position governs whenever the current total OR the
-- post-swap total is below the cap; the post-cap position governs
-- only when both stay capped. Section 3 drives all three shapes:
-- under-cap (pre-cap decides), both-capped (post-cap decides — the
-- Agility gain above it is the first differing tier), and the
-- straddle (raid: 444 -> 436 against the 440 cap stays pre-cap).
--
-- Run from the repo root:  lua5.1 tests/touchstone_prot_dungeon_order_spec.lua

local here = (arg and arg[0] or "tests/touchstone_prot_dungeon_order_spec.lua"):match("^(.*)[/\\][^/\\]*$") or "."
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

package.path = TOUCH .. "?.lua;" .. TOUCH .. "?/init.lua;" .. package.path
local function load(name)
  local chunk, err = loadfile(TOUCH .. name)
  check(chunk ~= nil, "loadfile " .. name .. ": " .. tostring(err))
  if not chunk then return nil end
  return chunk("MightiePack", {})
end
load("Constants.lua")
load("Weights.lua")
local V = load("ChestAdvisor/Verdict.lua")
check(type(V) == "table" and type(V.dungeonListFor) == "function",
  "Verdict.lua loads with dungeonListFor")

local function names(p)
  local t = {}
  for _, x in ipairs(p and p.tiers or {}) do t[#t + 1] = x.name end
  return table.concat(t, ",")
end

-- ===========================================================================
-- 1. Resolution and the encoded orders, on all three Protection packs
-- ===========================================================================
local WANT_DG = "Stamina,Spell Damage,Hit,Defense,Armor,Block Chance,Expertise,"
  .. "Agility,Defense,Avoidance,Crit,Hit,Haste,Strength,Intellect"
local WANT_RD = "Stamina,Spell Damage,Hit,Defense,Armor,Expertise,Agility,"
  .. "Block Chance,Defense,Parry,Dodge,Crit,Hit,Expertise,Haste,Strength,Intellect"
-- Neon's PR 2 refresh (adopted by the owner, Dec 13, 2026): Protection gains
-- DISTINCT Defensive and Offensive dungeon blocks instead of one Balanced list
-- standing in for all three variants. The Balanced order stays byte-identical
-- (the Dec 13 baseline); the two new blocks carry their own orders, each
-- leading with what that variant leads with in Raid.
local WANT_DG_DEF = "Stamina,Defense,Armor,Agility,Block Chance,Defense,"
  .. "Spell Damage,Avoidance,Hit,Expertise,Crit,Hit,Haste,Strength,Intellect"
local WANT_DG_OFF = "Spell Damage,Hit,Expertise,Crit,Stamina,Hit,Haste,"
  .. "Defense,Armor,Block Chance,Agility,Defense,Avoidance,Strength,Intellect"
local ORDER_FOR = {
  prot = WANT_DG, prot_defensive = WANT_DG_DEF, prot_offensive = WANT_DG_OFF,
}

-- Caps are located by tier NAME rather than by index, so each variant is
-- checked on its own geometry: the three lists put Hit/Defense/Expertise in
-- different places, and an index pin would silently check the wrong tier the
-- moment one of them is re-ordered.
local function nthTier(p, name, nth)
  local seen = 0
  for _, x in ipairs(p and p.tiers or {}) do
    if x.name == name then
      seen = seen + 1
      if seen == nth then return x end
    end
  end
  return nil
end
local function spellHitTier(p)
  for _, x in ipairs(p and p.tiers or {}) do
    if x.name == "Hit" and x.hitKind == "spell" then return x end
  end
  return nil
end

for _, key in ipairs({ "prot", "prot_defensive", "prot_offensive" }) do
  local pack = V.WEIGHTS.PALADIN[key]
  check(V.profileFor({ class = "PALADIN", weightsKey = key,
      context = "dungeon", level = 60 }) == pack.dungeon,
    "PALADIN." .. key .. " in Dungeon resolves to its dungeon list")
  check(V.profileFor({ class = "PALADIN", weightsKey = key,
      context = "dungeon", level = 41 }) == pack.dungeon,
    "PALADIN." .. key .. " in Dungeon resolves to its dungeon list below 60 too (no level gate)")
  check(V.profileFor({ class = "PALADIN", weightsKey = key,
      context = "raid", level = 60 }) == pack,
    "PALADIN." .. key .. " in Raid keeps the endgame list")
  local dg = pack.dungeon
  check(names(dg) == ORDER_FOR[key],
    "PALADIN." .. key .. " dungeon order is its own (got " .. names(dg) .. ")")
  local hit1, def1, exp, def2, hit2 = nthTier(dg, "Hit", 1), nthTier(dg, "Defense", 1),
    nthTier(dg, "Expertise", 1), nthTier(dg, "Defense", 2), spellHitTier(dg)
  check(hit1 ~= nil and hit1.capPercent == 6 and hit1.hitKind == "melee",
    "PALADIN." .. key .. " dungeon melee Hit caps at 6% total")
  check(def1 ~= nil and def1.capValue == 435 and def1.capUnit == "raw",
    "PALADIN." .. key .. " dungeon Defense caps at 435")
  check(exp ~= nil and exp.capPercent == 6.5 and exp.valueUnit == "percent",
    "PALADIN." .. key .. " dungeon Expertise caps at 6.5%")
  check(def2 ~= nil and def2.afterValue == 435 and def2.capUnit == "raw",
    "PALADIN." .. key .. " dungeon Defense stands again after 435")
  check(hit2 ~= nil and hit2.capPercent == 11 and hit2.afterPercent == 6,
    "PALADIN." .. key .. " dungeon spell Hit runs 6% to 11% total")
  check(type(dg.source) == "string"
      and dg.source:find("DIRECTIONAL", 1, true) ~= nil
      and dg.source:find("435", 1, true) ~= nil,
    "PALADIN." .. key .. " dungeon source names its DIRECTIONAL mark and the 435 cap")
end
check(names(V.WEIGHTS.PALADIN.prot) == WANT_RD,
  "the Raid list is Wowhead's Balanced order, unchanged (got "
    .. names(V.WEIGHTS.PALADIN.prot) .. ")")
-- A pack with no dungeon list keeps the endgame list in Dungeon. Arcane Mage is
-- such a spec; Holy Paladin gained its own Dungeon list with the healer family
-- (Dec 13, 2026), so it no longer serves as the counter-example.
-- RE-PINNED (Jeremy, Dec 13, 2026): the caster family completed the Dungeon
-- blocks, so EVERY shipped pack now carries one. The leg asserts the shape that
-- replaced the counter-example: a caster's Dungeon context reads its own list,
-- not the Wowhead endgame list.
check(V.profileFor({ class = "MAGE", weightsKey = "arcane",
    context = "dungeon", level = 60 }) == V.WEIGHTS.MAGE.arcane.dungeon,
  "Arcane in Dungeon reads its own Dungeon list (the caster family, Dec 13, 2026)")
check(V.profileFor({ class = "PALADIN", weightsKey = "holy",
    context = "dungeon", level = 60 }) == V.WEIGHTS.PALADIN.holy.dungeon,
  "Holy in Dungeon reads its own Dungeon list (the healer family, Dec 13, 2026)")

-- ===========================================================================
-- 2. Representative pairs: the same pair reads differently by context
-- ===========================================================================
local T60 = { stats = { Strength = 150, Agility = 80, Stamina = 250,
  Intellect = 120, Spirit = 90, Armor = 3200, Defense = 140, Crit = 120,
  MP5 = 20, Hit = 60, AttackPower = 450 }, bonusHealing = 150,
  bonusDamage = 120, level = 60 }
local function ev60(cand, worn, context, extra)
  local s = { class = "PALADIN", weightsKey = "prot", level = 60,
    clientRole = "TANK", context = context,
    order = V.classRoleOrder("PALADIN", "spell") }
  if extra then for k, v in pairs(extra) do s[k] = v end end
  local v, _, d = V.evaluate({ canUse = true, line = cand }, { line = worn },
    s, nil, "head", T60)
  return v, d and d.decidedBy
end
-- Intellect stands dead last on the dungeon list (#15), as on the
-- raid list, with Agility ahead of it in both: +12 Intellect against
-- +12 Agility reads the same way in both contexts. (The Dec 13
-- package's first draft stood Dungeon Intellect eighth, ahead of
-- Agility, and this pair read Trade-off by Intellect in Dungeon —
-- the owner's ruling of Dec 13, 2026 moved Intellect down: both lead
-- sources bury it for Protection, Maxroll below Agility and Wowhead
-- last, so the eighth-place slot was the reviewer's own deviation.
-- The first correction stood it just above Strength (#14), but
-- minor-loss relief forgives only a profile's LAST tier
-- (MINOR_LOSS_BOTTOM_TIERS = 1), so the Dec 8 Sash/Chain reads did
-- not restore there; the owner's Option A ruling stood it dead
-- last, in exact parity with the raid tail. The Block Chance /
-- Expertise pair below keeps a live context contrast.)
local INT_C = { "Helm J", "Plate", "300 Armor", "+12 Intellect" }
local AGI_W = { "Helm K", "Plate", "300 Armor", "+12 Agility" }
local v, by = ev60(INT_C, AGI_W, "dungeon")
check(v == "NOT_UPGRADE" and by == "Agility",
  "dungeon: Agility decides over Intellect (got " .. tostring(v) .. " / "
    .. tostring(by) .. ")")
v, by = ev60(INT_C, AGI_W, "raid")
check(v == "NOT_UPGRADE" and by == "Agility",
  "raid: Agility decides over Intellect (got " .. tostring(v) .. " / "
    .. tostring(by) .. ")")
-- Block Chance stands ahead of Expertise on the dungeon list (#6 vs #7)
-- and behind it on the raid list: +2% block against 1.0% expertise.
local BC_C = { "Helm L", "Plate", "300 Armor",
  "Equip: Increases your chance to block by 2%." }
local EX_W = { "Helm M", "Plate", "300 Armor",
  "Equip: Reduces the chance for your attacks to be dodged or parried by 1.0%." }
v, by = ev60(BC_C, EX_W, "dungeon")
check(v == "TRADE_OFF" and by == "Block Chance",
  "dungeon: Block Chance decides over Expertise (got " .. tostring(v)
    .. " / " .. tostring(by) .. ")")
v, by = ev60(BC_C, EX_W, "raid")
check(v == "NOT_UPGRADE" and by == "Expertise (cap status unknown)",
  "raid: Expertise decides over Block Chance (got " .. tostring(v)
    .. " / " .. tostring(by) .. ")")

-- ===========================================================================
-- 3. Cap-aware Defense: under-cap, both-capped, straddle
-- ===========================================================================
-- The current read is injected (spec.playerDefense is the total Defense
-- skill INCLUDING the worn item, the read currentCapValue spends).
-- +20 Defense against +10 Defense and +6 Agility, total 430 (below 435):
-- the Defense gain is judged at the pre-cap position, ahead of Agility.
local UP_C = { "Helm N", "Plate", "300 Armor", "Equip: Increased Defense +20." }
local UP_W = { "Helm O", "Plate", "300 Armor", "Equip: Increased Defense +10.",
  "+6 Agility" }
v, by = ev60(UP_C, UP_W, "dungeon", { playerDefense = 430 })
check(v == "TRADE_OFF" and by == "Defense (below 435 cap)",
  "dungeon under-cap: the pre-cap Defense position decides (got "
    .. tostring(v) .. " / " .. tostring(by) .. ")")
-- A pure Defense gain under the cap is a Pareto Upgrade by that position.
local PURE_C = { "Helm N", "Plate", "300 Armor", "Equip: Increased Defense +20." }
local PURE_W = { "Helm O", "Plate", "300 Armor", "Equip: Increased Defense +10." }
v, by = ev60(PURE_C, PURE_W, "dungeon", { playerDefense = 430 })
check(v == "UPGRADE" and by == "Defense (below 435 cap)",
  "dungeon under-cap, pure gain: Upgrade by pre-cap Defense (got "
    .. tostring(v) .. " / " .. tostring(by) .. ")")
-- Both sides capped: total 450, the swap lands at 445. -5 Defense
-- against +6 Agility: the Defense loss is judged at the post-cap
-- position (behind Agility), so Agility is the first differing tier.
local CAP_C = { "Helm N", "Plate", "300 Armor", "Equip: Increased Defense +10.",
  "+6 Agility" }
local CAP_W = { "Helm O", "Plate", "300 Armor", "Equip: Increased Defense +15." }
v, by = ev60(CAP_C, CAP_W, "dungeon", { playerDefense = 450 })
check(v == "TRADE_OFF" and by == "Agility",
  "dungeon both-capped: Agility decides, Defense judged post-cap (got "
    .. tostring(v) .. " / " .. tostring(by) .. ")")
-- A pure Defense loss with both sides capped is decided by the
-- post-cap tier itself.
v, by = ev60({ "Helm N", "Plate", "300 Armor", "Equip: Increased Defense +10." },
  CAP_W, "dungeon", { playerDefense = 450 })
check(v == "NOT_UPGRADE" and by == "Defense (after 435)",
  "dungeon both-capped, pure loss: Not an upgrade by post-cap Defense (got "
    .. tostring(v) .. " / " .. tostring(by) .. ")")
-- The straddle: total 439, the swap drops to 431 — the part of the loss
-- below 435 is judged at the pre-cap position, ahead of the Agility gain.
local STR_C = { "Helm N", "Plate", "300 Armor", "Equip: Increased Defense +4.",
  "+6 Agility" }
local STR_W = { "Helm O", "Plate", "300 Armor", "Equip: Increased Defense +12." }
v, by = ev60(STR_C, STR_W, "dungeon", { playerDefense = 439 })
check(v == "TRADE_OFF" and by == "Defense (below 435 cap)",
  "dungeon straddle 439 -> 431: the pre-cap position governs (got "
    .. tostring(v) .. " / " .. tostring(by) .. ")")
-- The same three shapes at the raid cap (440) — the straddle is the
-- ruling's own example: equipped 444, candidate drops to 436.
v, by = ev60(UP_C, UP_W, "raid", { playerDefense = 430 })
check(v == "TRADE_OFF" and by == "Defense (below 440 cap)",
  "raid under-cap: the pre-cap Defense position decides (got "
    .. tostring(v) .. " / " .. tostring(by) .. ")")
v, by = ev60(CAP_C, CAP_W, "raid", { playerDefense = 450 })
check(v == "TRADE_OFF" and by == "Agility",
  "raid both-capped: Agility decides, Defense judged post-cap (got "
    .. tostring(v) .. " / " .. tostring(by) .. ")")
v, by = ev60(STR_C, STR_W, "raid", { playerDefense = 444 })
check(v == "TRADE_OFF" and by == "Defense (below 440 cap)",
  "raid straddle 444 -> 436: the pre-cap position governs (got "
    .. tostring(v) .. " / " .. tostring(by) .. ")")
v, by = ev60({ "Helm N", "Plate", "300 Armor", "Equip: Increased Defense +10." },
  CAP_W, "raid", { playerDefense = 450 })
check(v == "NOT_UPGRADE" and by == "Defense (after 440)",
  "raid both-capped, pure loss: Not an upgrade by post-cap Defense (got "
    .. tostring(v) .. " / " .. tostring(by) .. ")")

if failed > 0 then
  io.stderr:write(("touchstone_prot_dungeon_order_spec: %d failure(s)\n"):format(failed))
  os.exit(1)
end
print("touchstone_prot_dungeon_order_spec: ok")
