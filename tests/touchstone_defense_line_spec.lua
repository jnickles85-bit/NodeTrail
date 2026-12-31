-- touchstone_defense_line_spec.lua — THE DEFENSE-SKILL SENTENCE
-- SPELLINGS (v0.3.70-beta; Jeremy's tasking, Dec 6, 2026).
--
-- THE OWNER'S LIVE REPORT: a Gothic Plate Helmet of the Defender
-- ("Equip: Increased Defense +5.") read "Can't judge — cannot
-- classify: Equip: Increased Defense +5." against his equipped
-- Darkmist Wizard Hat of the Sorcerer, on a Holy Paladin at 41.
--
-- THE DEFECT: parseLine_ read Defense from the "+N Defense" line, the
-- "Equip: +N Defense" proc shape, and the "Increases your defense
-- rating by N" sentence — but NOT from the two older sentence
-- spellings the client also prints: "Increased Defense +N" and
-- "Increases defense by N". A digit-bearing line that matches nothing
-- suppresses the whole item, on every spec, priced or not.
--
-- THE FIX IS CLASSIFIER-ONLY. Defense was already a word, already
-- priced (capped at 440) on every PALADIN protection list, and
-- already absent from Holy's and Retribution's lists — so no profile
-- data moves: Holy ignores the word it does not price, prot prices
-- it, and the reported pair reads Downgrade for Holy on the 13
-- Intellect it gives up. Measured on the pre-fix bytes (Dec 6): the
-- two spellings returned the suppression note and the pair read
-- UNKNOWN / "cannot classify: Equip: Increased Defense +5." in all
-- four spec/context reads below.
--
-- Run from the repo root:  lua5.1 tests/touchstone_defense_line_spec.lua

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

_G.UnitLevel = function() return 41 end
local V = assert(loadfile(TOUCH .. "ChestAdvisor/Verdict.lua"))()

local function classify(line)
  local stats, note = V.statTable(
    { "Probe Item", "Head  Plate", line }, "candidate", nil)
  return stats, note
end

-- ── 1. The three wordings classify as Defense, value read ──────────
do
  local s, n = classify("Equip: Increased Defense +5.")
  check(n == nil and s.Defense == 5,
    "'Equip: Increased Defense +5.' classifies as Defense 5 (note="
    .. tostring(n) .. ", Defense=" .. tostring(s and s.Defense) .. ")")
  local s2, n2 = classify("Equip: Increased Defense +12.")
  check(n2 == nil and s2.Defense == 12,
    "the value is read, not fixed: +12 reads Defense 12")
  local s3, n3 = classify("Equip: Increases defense by 5.")
  check(n3 == nil and s3.Defense == 5,
    "'Equip: Increases defense by 5.' classifies as Defense 5 (note="
    .. tostring(n3) .. ")")
  local s4, n4 = classify("Equip: Increases defense by 9.")
  check(n4 == nil and s4.Defense == 9,
    "'Increases defense by 9' reads Defense 9")
  -- Already handled before this cut; pinned so they cannot regress.
  local s5, n5 = classify("+5 Defense")
  check(n5 == nil and s5.Defense == 5,
    "'+5 Defense' still classifies as Defense 5")
  local s6, n6 = classify("Equip: Increases your defense rating by 5.")
  check(n6 == nil and s6.Defense == 5,
    "the defense-rating sentence still classifies as Defense 5")
end

-- ── 2. The reported pair ────────────────────────────────────────────
local HELMET = { "Gothic Plate Helmet of the Defender", "Head  Plate",
  "362 Armor", "+14 Stamina", "Equip: Increased Defense +5.",
  "Equip: Increases damage and healing done by magical spells and effects by up to 7.",
  "Durability 55 / 55", "Requires Level 41" }
local HAT = { "Darkmist Wizard Hat of the Sorcerer", "Head  Cloth",
  "57 Armor", "+7 Stamina", "+13 Intellect",
  "Equip: Increases damage and healing done by magical spells and effects by up to 7.",
  "Durability 45 / 45", "Requires Level 41" }
local TOTALS41 = { stats = { Strength = 108, Agility = 45, Stamina = 140,
  Intellect = 89, Spirit = 83, Armor = 955, Defense = 205, Crit = 90,
  MP5 = 20, Hit = 40, AttackPower = 300 }, bonusHealing = 92,
  bonusDamage = 43, level = 41 }

do
  local hs = V.statTable(HELMET, "candidate", nil)
  -- RE-PINNED (combined spell-line fix, Dec 2026): the helmet's combined
  -- sentence lands split -- Healing 7 with SpellDamage 7 -- where it used
  -- to land whole on SpellPower.
  check(hs.Defense == 5 and hs.Stamina == 14 and hs.Armor == 362
    and hs.Healing == 7 and hs.SpellDamage == 7 and hs.SpellPower == nil,
    "the helmet's own stats read whole (Defense 5, Stamina 14, "
    .. "Armor 362, Healing 7, SpellDamage 7)")

  for _, ctx in ipairs({ "leveling", "dungeon" }) do
    local hspec = { class = "PALADIN", weightsKey = "holy", level = 41,
      context = ctx, clientRole = "HEALER" }
    local v, r = V.evaluate({ canUse = true, line = HELMET },
      { line = HAT }, hspec, nil, "head", TOTALS41)
    check(v == "NOT_UPGRADE",
      "Holy/" .. ctx .. " reads Downgrade (NOT_UPGRADE), got "
      .. tostring(v))
    local HOLY_CAVEAT = (ctx == "leveling") and "" or " — Maxroll (Dec 23, 2026) ranks Crit above Intellect and Healing Power; this ladder keeps Healing Power > Crit > Intellect."
    check(r == "decided by Intellect [Holy]" .. HOLY_CAVEAT,
      "Holy/" .. ctx .. " is decided by Intellect (got: "
      .. tostring(r) .. ")")
    check(type(r) == "string" and not r:find("cannot classify", 1, true),
      "Holy/" .. ctx .. " carries no refusal")

    local pspec = { class = "PALADIN", weightsKey = "prot", level = 41,
      context = ctx, clientRole = "TANK" }
    local pv, pr = V.evaluate({ canUse = true, line = HELMET },
      { line = HAT }, pspec, nil, "head", TOTALS41)
    check(pv ~= "UNKNOWN" and type(pr) == "string"
      and not pr:find("cannot classify", 1, true),
      "Prot/" .. ctx .. " does not refuse on the Defense line (got "
      .. tostring(pv) .. " | " .. tostring(pr) .. ")")
  end
end

io.write(("touchstone_defense_line_spec: %d checks, %d failed\n")
  :format(checks, failed))
os.exit(failed == 0 and 0 or 1)
