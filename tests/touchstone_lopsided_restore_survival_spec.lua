-- touchstone_lopsided_restore_survival_spec.lua — Wonder audit A-8 + A-9 (LOW)
--
-- A-8: THE LOPSIDED RESTORE MUST NOT EAT THE SEAM'S DISCLOSURE. In
-- compareWeapon's order branch, a lopsided Downgrade is deferred to the
-- healer seam as its Trade-off. The seam annotates the trade-off reason —
-- keepWithCause appends "Healer model: <cause>" (the blind-enchant case,
-- the decline case), the no-role branch appends the role hint — and when
-- the model produces no verdict the restore block puts the original
-- Downgrade back and discards those annotations. The declined case
-- partially survives (its detail rides via lopD.arbitration); the BLIND
-- case sets no arbitration detail, so the player saw a bare Downgrade
-- with no indication the model was deliberately not asked — unlike the
-- identical non-lopsided pair, which keeps the cause text. The seam's
-- suffix now rides onto the restored reason whenever no arbitration
-- detail already carries the disclosure.
--
-- A-9: A SURVIVAL CLAIM NEEDS ITS ANCHOR. Verdict.arbitrate assigned
-- v.survivalVerdict BEFORE checking the reason for the tie-sentence
-- anchor, while its own comment says that with no anchor "NO survival
-- claim is made at all". The reason obeyed; the detail field did not —
-- and ChestAdvisor's survival line reads the field independently, so the
-- claim printed anyway. Latent today (the model's tie sentence still
-- carries the anchor); it fires the first time that sentence is reworded.
-- The field is now assigned only inside the anchor-found branch.
--
-- Run from the repo root:  lua5.1 tests/touchstone_lopsided_restore_survival_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."

local failed, checks = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

local TOUCH = root .. "/MightiePack/Modules/Touchstone/"

_G.UnitLevel = function() return 34 end
local V = assert(loadfile(TOUCH .. "ChestAdvisor/Verdict.lua"))()
_G.Verdict = V
_G.Arbitration = assert(loadfile(TOUCH .. "ChestAdvisor/Arbitration.lua"))()
check(type(V) == "table" and type(_G.Arbitration) == "table", "Verdict and Arbitration load")

local TOTALS = {
  pool = 2060, regenCasting = 5.5885, crit = 6.38, bonusHealing = 36, level = 34,
  regenMeasured = true,
  spell = { id = 19939, name = "Holy Light", rank = 5, cost = 190, castTimeMs = 2500 },
  stats = { Intellect = 101, Spirit = 80 },
}
local function holy(extra)
  local s = { class = "PALADIN", weightsKey = "holy", level = 34,
    context = "raid", role = "spell", clientRole = "HEALER" }
  for k, v in pairs(extra or {}) do s[k] = v end
  return s
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- A-8 — the lopsided weapon pair: +6 Intellect against −30 Spirit on Holy's
-- list (Healing equal) is a lopsided Downgrade (60 lost vs 30 gained in
-- tier-weight points) whose Trade-off the seam sees. The worn sword carries
-- a healing enchant, so the seam is BLIND: it is not asked, and says why.
-- ═══════════════════════════════════════════════════════════════════════════════
local HEAL20 = "Equip: Increases healing done by up to 20 for all magical spells and effects"
local CAND_LOP = { "Candidate Blade of Insight", "Two-Hand  Sword",
  "37 - 57 Damage  Speed 3.60", "(13.1 damage per second)", "+6 Intellect", HEAL20 }
local WORN_LOP_BLIND = { "Worn Blade of the Parish", "Two-Hand  Sword",
  "69 - 105 Damage  Speed 3.40", "(25.6 damage per second)", "+30 Spirit", HEAL20,
  "Enchanted: Healing Power +30" }
local BLIND_TEXT = "Healer model: not asked — the equipped weapon's enchant,"
  .. " Healing Power +30, may change healing, and enchants are never priced"

local bv, br = V.compareWeapon(CAND_LOP, WORN_LOP_BLIND, true, holy(), true, nil, nil, TOTALS)
print(("A-8 blind lopsided:  verdict=%s"):format(tostring(bv)))
check(bv == "NOT_UPGRADE",
  "A-8 PRECONDITION: the lopsided Downgrade stands (got " .. tostring(bv) .. ")")
check(type(br) == "string" and br:find(BLIND_TEXT, 1, true) ~= nil,
  "A-8: the restored Downgrade keeps the seam's blind-cause text (got "
    .. tostring(br) .. ")")

-- A lopsided pair WITHOUT the enchant, under a Leveling no-role spec: the
-- seam appends the role hint to the trade-off, and the restore must keep
-- it too. (Sized for the LEVELING list, whose tier weights differ from
-- the raid list's: +3 Intellect against −45 Spirit is lopsided there.)
-- Use Stamina (ranked on Maxroll Holy leveling: Healing Power > Intellect >
-- Stamina; Spirit is omitted there) so the lopsided Downgrade still fires.
local CAND_LOP_L = { "Candidate Blade of Insight", "Two-Hand  Sword",
  "37 - 57 Damage  Speed 3.60", "(13.1 damage per second)", "+3 Intellect", HEAL20 }
local WORN_LOP_L = { "Worn Blade of the Parish", "Two-Hand  Sword",
  "69 - 105 Damage  Speed 3.40", "(25.6 damage per second)", "+45 Stamina", HEAL20 }
local hv, hr = V.compareWeapon(CAND_LOP_L, WORN_LOP_L, true,
  holy({ context = "leveling" }), true, nil, nil, TOTALS)
check(hv == "NOT_UPGRADE",
  "A-8 PRECONDITION: the lopsided Downgrade stands in Leveling too (got "
    .. tostring(hv) .. ")")
check(type(hr) == "string" and hr:find(V.HEALER_ROLE_HINT, 1, true) ~= nil,
  "A-8: the restored Downgrade keeps the role hint (got " .. tostring(hr) .. ")")

-- Control: the NON-lopsided blind pair already kept its cause text before
-- the fix and still does (the behaviour A-8 extends to the restore).
local CAND_FLAT = { "Candidate Blade of Insight", "Two-Hand  Sword",
  "37 - 57 Damage  Speed 3.60", "(13.1 damage per second)", "+22 Intellect", HEAL20 }
local WORN_FLAT = { "Worn Blade of the Parish", "Two-Hand  Sword",
  "69 - 105 Damage  Speed 3.40", "(25.6 damage per second)", "+10 Intellect",
  "+13 Spirit", HEAL20, "Enchanted: Healing Power +30" }
local cv, cr = V.compareWeapon(CAND_FLAT, WORN_FLAT, true, holy(), true, nil, nil, TOTALS)
check(cv == "TRADE_OFF",
  "control: the flat pair reads Trade-off (got " .. tostring(cv) .. ")")
check(type(cr) == "string" and cr:find(BLIND_TEXT, 1, true) ~= nil,
  "control: the flat blind pair keeps its cause text (got " .. tostring(cr) .. ")")

-- ═══════════════════════════════════════════════════════════════════════════════
-- A-9 — a SIDEGRADE whose reason lacks the tie-sentence anchor records NO
-- survival verdict; with the anchor, the claim is made as before.
-- ═══════════════════════════════════════════════════════════════════════════════
local realJudge = _G.Arbitration.judge
local function arbitrateWith(reasonText)
  _G.Arbitration.judge = function()
    return { state = "SIDEGRADE", reason = reasonText,
      survival = { dHP = 120, dMitigation = 0.02 } }
  end
  local tok, reason, d = V.arbitrate({ Healing = 8, Intellect = 12 },
    { Healing = 8, Intellect = 9, Spirit = 5 }, holy(), TOTALS)
  _G.Arbitration.judge = realJudge
  return tok, reason, d
end

local _, nReason, nd = arbitrateWith(
  "Raid healing: a reworded tie sentence the anchor does not know.")
print(("A-9 no-anchor:       survivalVerdict=%s"):format(
  tostring(type(nd) == "table" and nd.survivalVerdict or nil)))
check(type(nd) == "table" and nd.state == "SIDEGRADE",
  "A-9 PRECONDITION: the crafted verdict is a Sidegrade")
check(type(nd) == "table" and nd.survivalVerdict == nil,
  "A-9: with no anchor in the reason, NO survival verdict is recorded "
    .. "(got " .. tostring(type(nd) == "table" and nd.survivalVerdict or nd) .. ")")
check(type(nReason) == "string"
    and nReason:find("survival decides", 1, true) == nil,
  "A-9: the reason makes no survival claim either (got " .. tostring(nReason) .. ")")

local _, aReason, ad = arbitrateWith(
  "Raid healing: under the band either way — pick the one you like.")
check(type(ad) == "table" and ad.survivalVerdict == "candidate",
  "A-9 control: with the anchor present the survival verdict IS recorded "
    .. "(got " .. tostring(type(ad) == "table" and ad.survivalVerdict or ad) .. ")")
check(type(aReason) == "string"
    and aReason:find("survival decides for the hovered item", 1, true) ~= nil,
  "A-9 control: the anchored reason carries the survival sentence")

print("")
if failed > 0 then
  print(("%d of %d check(s) failed"):format(failed, checks))
  os.exit(1)
end
print(("%d check(s) passed: the lopsided restore keeps the seam's disclosure "
  .. "(blind cause and role hint), and a survival claim is recorded only "
  .. "when its anchor is in the reason"):format(checks))
