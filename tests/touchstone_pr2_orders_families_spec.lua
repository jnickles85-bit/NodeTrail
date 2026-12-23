-- touchstone_pr2_orders_families_spec.lua — the PR 2 families, pinned by BEHAVIOUR.
--
-- The per-family commits re-pinned the specs that already touched each list. This
-- file pins what the families INTRODUCED and nothing else did: the shapes the
-- owner's Dec 13, 2026 ruling put on the shipped board. It drives the engine —
-- profiles and orderVerdict — and never a reason string, so a later text change
-- does not churn it and a later ORDER change does.
--
-- FAILS FIRST: run against the engine as committed at efbef6f (the last commit
-- before the families), 82 of the 115 checks fail — the shapes below did not
-- exist before the ruling. TS_VERDICT_SRC points the spec at another copy.
--
-- Run from the repo root:  lua5.1 tests/touchstone_pr2_orders_families_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."
local VERDICT_SRC = os.getenv("TS_VERDICT_SRC") or (root .. "/MightiePack/Modules/Touchstone/ChestAdvisor/Verdict.lua")

local failed, checks = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

_G.UnitLevel = function() return 60 end
local V = assert(loadfile(VERDICT_SRC))()
_G.Verdict = V
check(type(V) == "table", "Verdict loads")

local function prof(class, key, ctx, level)
  local s = { class = class, weightsKey = key, context = ctx, level = level or 60 }
  return V.profileFor(s), s
end

local function names(p)
  local out = {}
  for _, t in ipairs(p and p.tiers or {}) do
    local ws = {}
    for _, w in ipairs(t.stats or {}) do ws[#ws + 1] = w end
    out[#out + 1] = table.concat(ws, "+")
  end
  return table.concat(out, ",")
end

local function hasWord(p, word)
  for _, t in ipairs(p and p.tiers or {}) do
    for _, w in ipairs(t.stats or {}) do
      if w == word then return true, t end
    end
  end
  return false, nil
end

local function position(p, word)
  local pos = 0
  local seen = {}
  for _, t in ipairs(p and p.tiers or {}) do
    local new = false
    for _, w in ipairs(t.stats or {}) do
      if not seen[w] then seen[w] = true; new = true end
      if w == word then
        return new and pos + 1 or math.max(pos, 1)
      end
    end
    if new then pos = pos + 1 end
  end
  return nil
end

-- ═══════════════════════════════════════════════════════════════════════════
-- A. HEALERS: Raid and Dungeon share one order, and Stamina is dead last
-- ═══════════════════════════════════════════════════════════════════════════
local HEALERS = {
  { "PALADIN", "holy" }, { "PRIEST", "disc" }, { "PRIEST", "holy" },
  { "DRUID", "resto" }, { "SHAMAN", "resto" },
}
for _, h in ipairs(HEALERS) do
  local raid = prof(h[1], h[2], "raid")
  local dung = prof(h[1], h[2], "dungeon")
  local tag = h[1] .. "." .. h[2]
  check(type(dung) == "table" and dung.context == "dungeon",
    "A. " .. tag .. " carries its own Dungeon list")
  check(type(raid) == "table" and type(dung) == "table" and names(raid) == names(dung),
    "A. " .. tag .. " Dungeon order is the Raid order (" .. names(raid) .. " vs "
      .. (type(dung) == "table" and names(dung) or "nil") .. ")")
  local last = raid and raid.tiers and raid.tiers[#raid.tiers]
  check(type(last) == "table" and last.stats and last.stats[1] == "Stamina",
    "A. " .. tag .. " ranks Stamina dead last")
  check(position(raid, "Stamina") == #raid.tiers,
    "A. " .. tag .. " Stamina stands on the last tier")
end
do
  local discRaid = prof("PRIEST", "disc", "raid")
  local discDung = prof("PRIEST", "disc", "dungeon")
  check(not hasWord(discRaid, "SpellDamage") and not hasWord(discDung, "SpellDamage"),
    "A. Discipline ranks no Spell Damage on either list")
  local shaman = prof("SHAMAN", "resto", "raid")
  check((position(shaman, "MP5") or 99) < (position(shaman, "Spirit") or 0),
    "A. Resto Shaman ranks MP5 above Spirit")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- B. PHYSICAL: the 6% dungeon Hit cap, and the tiers the owner order retired
-- ═══════════════════════════════════════════════════════════════════════════
local PHYS = {
  { "WARRIOR", "arms" }, { "WARRIOR", "fury" }, { "ROGUE", "assassination" },
  { "ROGUE", "combat" }, { "ROGUE", "subtlety" }, { "DRUID", "feral_cat" },
  { "HUNTER", "beast_mastery" }, { "HUNTER", "marksmanship" }, { "HUNTER", "survival" },
  { "SHAMAN", "enhancement" }, { "PALADIN", "ret" },
}
for _, p in ipairs(PHYS) do
  local dung = prof(p[1], p[2], "dungeon")
  local tag = p[1] .. "." .. p[2]
  check(type(dung) == "table" and dung.context == "dungeon", "B. " .. tag .. " has a Dungeon list")
  local hit = dung and dung.tiers and dung.tiers[1]
  check(type(hit) == "table" and hit.stats and hit.stats[1] == "Hit"
      and hit.capPercent == 6 and hit.hitKind == "melee",
    "B. " .. tag .. " Dungeon Hit caps at 6% melee")
  check(type(dung) == "table" and dung.tiers[#dung.tiers].stats[1] == "Stamina",
    "B. " .. tag .. " ranks Stamina dead last")
end
do
  local ass = prof("ROGUE", "assassination", "dungeon")
  local second
  for _, t in ipairs(ass.tiers) do
    if t.stats[1] == "Hit" and t.afterPercent then second = t end
  end
  check(type(second) == "table" and second.capPercent == 11 and second.hitKind == "spell",
    "B. Assassination keeps the poison window, 6% to 11% total, in Dungeon")
  for _, key in ipairs({ "combat", "subtlety" }) do
    local p = prof("ROGUE", key, "raid")
    check(not hasWord(p, "WeaponSkill"), "B. Rogue " .. key .. " ranks no Weapon Skill")
    local poison = false
    for _, t in ipairs(p.tiers) do
      if t.stats[1] == "Hit" and t.capPercent == 17 then poison = true end
    end
    check(not poison, "B. Rogue " .. key .. " carries no 17% poison window")
  end
  local fury = prof("WARRIOR", "fury", "raid")
  check(not hasWord(fury, "WeaponSkill"), "B. Fury ranks no Weapon Skill")
  local _, hitTier = hasWord(fury, "Hit")
  check(type(hitTier) == "table" and (hitTier.capPercent == 8 or hitTier.afterPercent == 8),
    "B. Fury's Hit is the 8% cap, not the stale 9%")
  local cat = prof("DRUID", "feral_cat", "raid")
  local _, apTier = hasWord(cat, "FeralAttackPower")
  check(type(apTier) == "table" and hasWord({ tiers = { apTier } }, "AttackPower"),
    "B. Feral Cat bundles Feral AP with Attack Power")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- C. CASTERS: the 6% spell dungeon cap, and the school words each list prices
-- ═══════════════════════════════════════════════════════════════════════════
local CASTERS = {
  { "DRUID", "balance" }, { "MAGE", "arcane" }, { "MAGE", "fire" }, { "MAGE", "frost" },
  { "WARLOCK", "affliction" }, { "WARLOCK", "demonology" }, { "WARLOCK", "destruction" },
  { "PRIEST", "shadow" }, { "SHAMAN", "elemental" },
}
for _, c in ipairs(CASTERS) do
  local dung = prof(c[1], c[2], "dungeon")
  local tag = c[1] .. "." .. c[2]
  check(type(dung) == "table" and dung.context == "dungeon", "C. " .. tag .. " has a Dungeon list")
  local hit
  for _, t in ipairs(dung and dung.tiers or {}) do
    if t.stats[1] == "Hit" then hit = t end
  end
  check(type(hit) == "table" and hit.capPercent == 6 and hit.hitKind == "spell",
    "C. " .. tag .. " Dungeon Hit caps at 6% spell")
end
do
  for _, key in ipairs({ "affliction", "demonology", "destruction" }) do
    local p = prof("WARLOCK", key, "raid")
    local sta, spi = position(p, "Stamina"), position(p, "Spirit")
    check(type(sta) == "number" and type(spi) == "number" and sta < spi,
      "C. Warlock " .. key .. " ranks Stamina above Spirit (" .. tostring(sta) .. " vs "
        .. tostring(spi) .. ")")
    check(spi == #p.tiers, "C. Warlock " .. key .. " leaves Spirit dead last")
  end
  local dest = prof("WARLOCK", "destruction", "raid")
  check((hasWord(dest, "ShadowPower")), "C. Destruction prices Shadow damage")
  local bal = prof("DRUID", "balance", "raid")
  check((hasWord(bal, "ArcanePower")), "C. Balance prices Arcane damage")
  check((hasWord(bal, "NaturePower")), "C. Balance prices Nature damage")
  local shad = prof("PRIEST", "shadow", "raid")
  check(not (hasWord(shad, "SpellPenetration")), "C. Shadow does NOT rank Spell Penetration (named-unmeasured, owner's ruling Dec 22, 2026)")
  check((hasWord(shad, "Haste")), "C. Shadow prices Haste")
  local frost = prof("MAGE", "frost", "raid")
  check((hasWord(frost, "SpellPenetration")), "C. Frost prices Spell Penetration")
  check((hasWord(frost, "Haste")), "C. Frost prices Haste")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- D. LEVELING: the healer lines mirror the endgame orders; the physical appends
--    end on Stamina; Feral Cat's leveling list bundles Feral AP
-- ═══════════════════════════════════════════════════════════════════════════
for _, h in ipairs(HEALERS) do
  local raid = prof(h[1], h[2], "raid")
  local lv = prof(h[1], h[2], "leveling", 40)
  local tag = h[1] .. "." .. h[2]
  check(type(lv) == "table" and lv.context == "leveling", "D. " .. tag .. " has a Leveling list")
  check(type(lv) == "table" and names(lv) == names(raid),
    "D. " .. tag .. " Leveling order mirrors its endgame order (" .. (lv and names(lv) or "nil")
      .. " vs " .. (raid and names(raid) or "nil") .. ")")
end
for _, p in ipairs({
  { "WARRIOR", "fury" }, { "ROGUE", "assassination" }, { "HUNTER", "survival" },
  { "SHAMAN", "enhancement" }, { "PALADIN", "ret" },
}) do
  local lv = prof(p[1], p[2], "leveling", 40)
  local tag = p[1] .. "." .. p[2]
  local last = type(lv) == "table" and lv.tiers[#lv.tiers]
  check(type(last) == "table" and last.stats[1] == "Stamina",
    "D. " .. tag .. " Leveling ends on Stamina")
end
do
  local catLv = prof("DRUID", "feral_cat", "leveling", 40)
  local feralTier
  for _, t in ipairs(catLv.tiers) do
    for _, w in ipairs(t.stats) do
      if w == "FeralAttackPower" then feralTier = t end
    end
  end
  check(type(feralTier) == "table", "D. Feral Cat Leveling bundles Feral AP")
  local ok = false
  for _, w in ipairs(type(feralTier) == "table" and feralTier.stats or {}) do
    if w == "AttackPower" then ok = true end
  end
  check(ok, "D. Feral Cat Leveling's Feral AP rides with Attack Power")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- E. BEHAVIOUR: the orders decide pairs the way the ruling intends
-- ═══════════════════════════════════════════════════════════════════════════
do
  local wl, wlSpec = prof("WARLOCK", "affliction", "raid")
  local v = V.orderVerdict({ Stamina = 6 }, { Spirit = 6 }, wlSpec, nil, wl)
  check(v ~= "NOT_UPGRADE",
    "E. a Stamina gain against a Spirit loss is not a Downgrade on a Warlock (got " .. tostring(v) .. ")")
  local sh, shSpec = prof("SHAMAN", "resto", "raid")
  local mp5 = V.orderVerdict({ MP5 = 3 }, { Spirit = 3 }, shSpec, nil, sh)
  check(mp5 ~= "NOT_UPGRADE",
    "E. an MP5 gain against a Spirit loss is not a Downgrade on Resto Shaman (got " .. tostring(mp5) .. ")")
  local bear, bearSpec = prof("DRUID", "feral_bear", "raid")
  local parry = V.orderVerdict({ Dodge = 3 }, { Parry = 3 }, bearSpec, nil, bear)
  check(parry == "UPGRADE" or parry == "TRADE_OFF",
    "E. a bear prices Dodge and has no Parry tier to lose against (got " .. tostring(parry) .. ")")
end

if failed == 0 then
  print(string.format("touchstone_pr2_orders_families_spec: %d check(s), 0 failed", checks))
  print("touchstone_pr2_orders_families_spec: ok")
else
  print(string.format("touchstone_pr2_orders_families_spec: %d of %d check(s) failed", failed, checks))
  os.exit(1)
end
