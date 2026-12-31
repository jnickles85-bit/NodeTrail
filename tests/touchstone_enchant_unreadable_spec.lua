-- AN UNREADABLE ENCHANT PAYLOAD MUST NOT REFUSE THE PAIR (reported by
-- Mightie, Dec 1, 2026, with a screenshot; traced and reproduced
-- byte-for-byte against the shipped code the same night).
--
-- His hunter's equipped gloves:
--   Superior Gloves of the Falcon  55 Armor, +5 Agility, +5 Intellect,
--     Enchanted: Attack Power +4 and Armor +16   (an armor kit)
-- hovered against:
--   Braidfur Gloves  66 Armor, +5 Stamina, +7 Intellect, +4 Spirit
--
-- The shipped answer was a refusal:
--   UNKNOWN — "cannot classify: Enchanted: Attack Power +4 and Armor +16
--              (on the equipped item)"
--
-- THE DEFECT. The armour/general path's parseSide Enchanted branch makes
-- the WORN side's payload pass parseEnchantPayload — a narrow grammar of
-- 1–2 word-first "SingleWord +N" pairs, built from an n=1 fixture. This
-- payload fails it on the two-word stat name alone ("Attack" parses, then
-- the grammar demands a number and finds "Power"). The failure wrote
-- parseSide's suppression variable, so the pair exited through gate 8
-- exactly like a genuinely unreadable stat line. Also refused by the same
-- grammar: "Healing Power +30" (any multi-word stat), "+16 Armor"
-- (number-first kit wording), "Crusader" (no number at all). The weapon
-- path never had the defect: it recognises the "Enchanted:" prefix only,
-- and the candidate side of this path never blocked either (the line is
-- dropped) — only the worn side could silence the advisor.
--
-- THE RULING (the owner's, Nov 15, 2026): an enchant is NEVER a blocker
-- and is never priced; it is disclosed, naming its side — and a kit goes
-- back on the new gloves the same way an enchant does (Mightie, Dec 1,
-- 2026). The game's own replace preview agrees: it counts base stats
-- only (+11 Armor, −5 Agility, +2 Intellect, +4 Spirit, +5 Stamina).
--
-- THE FIX (one branch): in parseSide's Enchanted branch, the worn-side
-- failure arm no longer assigns the suppression variable. The line is
-- set aside into the parse's disclosure list — the weapon path's
-- treatment — and the pair is judged on base stats with NO fold for
-- that line (no partial parse: the no-fold honesty the old fail-closed
-- arm existed for is preserved). Recognised payloads still fold into
-- the worn stats exactly as before (touchstone_enchant_only_loss_spec
-- pins that behaviour and is untouched), and a genuinely unreadable
-- NON-enchant line still refuses through gates 5/8.
--
-- Case 1 is the falsifier: on the tree without the fix it reads UNKNOWN
-- with the screenshot's exact reason.
--
-- Run from the repo root:  lua5.1 tests/touchstone_enchant_unreadable_spec.lua

local here = (arg and arg[0] or "tests/touchstone_enchant_unreadable_spec.lua"):match("^(.*)[/\\][^/\\]*$") or "."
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

_G.UnitLevel = function() return 24 end
local V = assert(loadfile(TOUCH .. "ChestAdvisor/Verdict.lua"))()
check(type(V) == "table", "Verdict.lua loads")

-- Use dungeon context: Maxroll Dec 2026 MM leveling ties Agility & Spirit,
-- which would turn this fixture into TRADE_OFF instead of testing Agility.
local MM = {
  class = "HUNTER", role = "ranged", clientRole = "DAMAGER",
  weightsKey = "marksmanship", profileSource = "talents",
  talentTree = "Marksmanship", level = 60, context = "dungeon",
  order = V.classRoleOrder("HUNTER", "ranged"),
}
local prof = V.profileFor(MM)
check(type(prof) == "table" and prof.name == "Marksmanship" and prof.kind == "order",
  "the Marksmanship profile resolves (got " .. tostring(prof and prof.name) .. ")")

local function judge(cand, worn)
  return V.evaluate({ canUse = true, line = cand }, { line = worn }, MM, nil)
end

local function statsText(lines, side)
  local s = V.statTable(lines, side)
  local parts = {}
  for k, val in pairs(s) do parts[#parts + 1] = k .. "=" .. tostring(val) end
  table.sort(parts)
  return table.concat(parts, ", ")
end

local KIT = "Enchanted: Attack Power +4 and Armor +16"
local FALCON = { "Superior Gloves of the Falcon", "Hands  Leather", "55 Armor",
  "+5 Agility", "+5 Intellect", KIT, "Durability 30 / 30", "Requires Level 22" }
local BRAIDFUR = { "Braidfur Gloves", "Hands  Leather", "66 Armor",
  "+5 Stamina", "+7 Intellect", "+4 Spirit",
  "Durability 30 / 30", "Requires Level 22" }

-- ---- 1. The screenshot pair judges on base stats ---------------------------
local v, r, d = judge(BRAIDFUR, FALCON)
check(v ~= "UNKNOWN", "1: the pair is judged, not refused (got " .. tostring(v) .. ": " .. tostring(r) .. ")")
check(v == "NOT_UPGRADE" and r == "decided by Agility [Marksmanship (talents)]",
  "1: base stats decide it, by Agility (got " .. tostring(v) .. ": " .. tostring(r) .. ")")
check(type(d) == "table" and d.decidedBy == "Agility", "1: decidedBy is Agility")

-- The two sides the verdict was decided on: base stats only. The kit
-- contributes NOTHING — worn Armor is 55, not 71, and there is no
-- AttackPower term on either side (no fold, no partial parse).
check(statsText(BRAIDFUR, "candidate") == "Armor=66, Intellect=7, Spirit=4, Stamina=5",
  "1: candidate stats are its base stats (got " .. statsText(BRAIDFUR, "candidate") .. ")")
check(statsText(FALCON, "worn") == "Agility=5, Armor=55, Intellect=5",
  "1: worn stats are base stats, kit unfolded (got " .. statsText(FALCON, "worn") .. ")")

-- And the differences between those tables are the game's own preview.
local cs = V.statTable(BRAIDFUR, "candidate")
local ws = V.statTable(FALCON, "worn")
local words = { "Armor", "Agility", "Intellect", "Spirit", "Stamina" }
local delta = {}
for _, w in ipairs(words) do delta[w] = (cs[w] or 0) - (ws[w] or 0) end
check(delta.Armor == 11 and delta.Agility == -5 and delta.Intellect == 2
  and delta.Spirit == 4 and delta.Stamina == 5,
  "1: judged deltas match the game's preview (+11 Armor, -5 Agi, +2 Int, +4 Spi, +5 Sta)")

-- The kit is DISCLOSED on the equipped side: the worn parse hands the
-- line back in its set-aside list, the combined disclosure names it,
-- and the rendered note quotes it verbatim.
local _, _, wornIgnored = V.statTable(FALCON, "worn")
check(type(wornIgnored) == "table" and #wornIgnored == 1 and wornIgnored[1] == KIT,
  "1: the worn parse sets the kit line aside for disclosure")
local combined = V.ignoredLines(BRAIDFUR, FALCON)
check(#combined == 1 and combined[1] == KIT,
  "1: the pair's disclosure names the kit line (got " .. table.concat(combined, " | ") .. ")")
check(V.partialNote(combined) == 'partial read: "' .. KIT .. '" ignored',
  "1: the rendered disclosure quotes the kit (got " .. V.partialNote(combined) .. ")")

-- ---- 2. The neighbour wordings judge too -----------------------------------
local function wornWith(line)
  return { "Worn Gloves", "Hands  Leather", "55 Armor",
    "+5 Agility", "+5 Intellect", line }
end
for _, line in ipairs({
  "Enchanted: +16 Armor",          -- number-first armor-kit wording
  "Enchanted: Healing Power +30",  -- a multi-word stat name
  "Enchanted: Crusader",           -- no number at all
}) do
  local nv, nr = judge(BRAIDFUR, wornWith(line))
  check(nv == "NOT_UPGRADE",
    "2: " .. line .. " judges (got " .. tostring(nv) .. ": " .. tostring(nr) .. ")")
  local _, _, ig = V.statTable(wornWith(line), "worn")
  check(type(ig) == "table" and #ig == 1 and ig[1] == line,
    "2: " .. line .. " is set aside for disclosure, not folded, not suppressing")
  check(statsText(wornWith(line), "worn") == "Agility=5, Armor=55, Intellect=5",
    "2: " .. line .. " contributes nothing to the worn stats")
end

-- ---- 3. Fail-closed is intact for genuinely unreadable lines ---------------
-- The fixture line is the NEAR-MISS spelling "+15 Frost Resist": the
-- full "+15 Frost Resistance" became placeable with audit S2-03's
-- allowlisted resistance clause (Dec 12, 2026), and this section's
-- point is that a spelling the allowlist does not carry still
-- refuses, fail-closed, on either side.
local FROST_C = { "Cand Gloves", "Hands  Leather", "66 Armor",
  "+5 Stamina", "+15 Frost Resist" }
local FROST_W = { "Worn Gloves", "Hands  Leather", "55 Armor",
  "+5 Agility", "+15 Frost Resist" }
local fv, fr = judge(FROST_C, FALCON)
check(fv == "UNKNOWN" and fr == "cannot classify: +15 Frost Resist (on the hovered item)",
  "3: an unreadable line on the candidate still refuses (got " .. tostring(fv) .. ": " .. tostring(fr) .. ")")
fv, fr = judge(BRAIDFUR, FROST_W)
check(fv == "UNKNOWN" and fr == "cannot classify: +15 Frost Resist (on the equipped item)",
  "3: an unreadable line on the worn item still refuses (got " .. tostring(fv) .. ": " .. tostring(fr) .. ")")

-- ---- 4. Recognised payloads still fold (the fold arm is untouched) ---------
local RECOG = { "Worn Gloves", "Hands  Leather", "55 Armor",
  "+5 Agility", "Enchanted: Stamina +1 and Armor +8" }
local rv, rr = judge(BRAIDFUR, RECOG)
check(rv == "NOT_UPGRADE", "4: a recognised payload still judges (got " .. tostring(rv) .. ": " .. tostring(rr) .. ")")
check(statsText(RECOG, "worn") == "Agility=5, Armor=63, Stamina=1",
  "4: a recognised payload still folds into the worn stats (got " .. statsText(RECOG, "worn") .. ")")
local _, _, recogIgnored = V.statTable(RECOG, "worn")
check(type(recogIgnored) == "table" and #recogIgnored == 0,
  "4: a recognised payload is not set aside as unreadable")

-- ---- 5. The candidate side's own kit never blocked, and still doesn't ------
local KIT_CAND = { "Braidfur Gloves", "Hands  Leather", "66 Armor",
  "+5 Stamina", "+7 Intellect", "+4 Spirit", KIT }
local PLAIN_WORN = { "Worn Gloves", "Hands  Leather", "55 Armor",
  "+5 Agility", "+5 Intellect" }
local cv, cr = judge(KIT_CAND, PLAIN_WORN)
check(cv == "NOT_UPGRADE",
  "5: a kit on the hovered item is dropped as before (got " .. tostring(cv) .. ": " .. tostring(cr) .. ")")
check(statsText(KIT_CAND, "candidate") == "Armor=66, Intellect=7, Spirit=4, Stamina=5",
  "5: the candidate's own kit is not counted either")

-- ---- 6. Weapon sides keep the weapon path's own disclosure -----------------
-- The weapon comparator strips Enchanted: lines before its parse and
-- discloses them itself ("an unpriced enchant on the equipped weapon"),
-- so a caller re-parsing a weapon's raw lines must see the pre-fix
-- behaviour byte-for-byte: the enchant line goes to neither the fold
-- nor the set-aside list (the parse's note is the damage-range line,
-- the first unplaceable line of a raw weapon read, on both trees) —
-- otherwise the tooltip would disclose the same enchant twice, the
-- second time as "ignored".
local WOLF = { "Wolfsbane", "Two-Hand  Sword", "69 - 105 Damage  Speed 3.40",
  "(25.6 damage per second)", "+9 Stamina", "Enchanted: Weapon Damage +5" }
local wstats, wnote, wignored = V.statTable(WOLF, "worn")
check(wnote == "69 - 105 Damage  Speed 3.40",
  "6: a weapon side's parse note is byte-identical to the pre-fix tree (got " .. tostring(wnote) .. ")")
check(type(wignored) == "table" and #wignored == 0,
  "6: a weapon side's enchant is not set aside a second time")
check(wstats.WeaponDps == 25.6 and wstats.Stamina == 9,
  "6: the weapon's own stats parse as before")

print(failed == 0 and ("touchstone_enchant_unreadable_spec: ok (" .. checks .. " checks)")
  or ("touchstone_enchant_unreadable_spec: " .. failed .. " of " .. checks .. " failed"))
os.exit(failed == 0 and 0 or 1)
