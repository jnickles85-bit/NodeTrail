-- touchstone_tank_upgrade_veto_spec.lua — FIX 2 (audit 2026-12-15):
-- THE TANK MODEL MAY VETO AN ORDER-WALK UPGRADE (veto only, all words
-- priced, decisive).
--
-- Verdict.modelVetoUpgrade asks only models that set model.VETO_UPGRADE
-- (Tank sets it). A model that declines (moves_unpriced) gives no vote; a
-- decisive NOT_UPGRADE demotes the order-walk UPGRADE to TRADE_OFF. It can
-- never promote. The veto block runs after the TRADE_OFF arbitration block,
-- only on an order-walk UPGRADE, and never in a healing context.
--
-- ── WHAT CHANGED WHEN #343 LANDED (2026-12-15, the evening of Fix 2's merge)
-- Fix 1 (#343) made the rank gate count DISTINCT stats, so on the Prot DUNGEON
-- list Agility is 8 of 13 (bottom half) and the gate stops the Khan's Mantle
-- pair at the ladder's TRADE_OFF before any conversion. The trade-off
-- arbitration then answers it with the Tank model's NOT_UPGRADE (it priced
-- every word), so the veto block — which only ever sees an order-walk
-- UPGRADE — is not reached in dungeon. On the Prot RAID list Agility is 7 of
-- 14 (top half), the gate stays silent, the mirror conversion lifts the pair
-- to UPGRADE, and the veto is what demotes it. The veto legs therefore run in
-- RAID; the dungeon legs pin what the merged engine actually answers there.
--
-- Every leg drives the real Verdict.evaluate with the Tank model loaded.
--
-- ── S2 (card t_794d4051): THE LEGACY SEAMS NOW COVER NON-PROT TANKS ONLY
-- The Tank authority (Models/TankAuthority.lua, Verdict.tankAuthority) owns a
-- PALADIN / "prot" armour pair end to end: the authority's answer replaces the
-- ladder, and inside evaluate's armour path `Verdict.arbitrateModel`,
-- `Verdict.modelVetoUpgrade` and the upgrade veto are SUPPRESSED for that
-- scope (design D5) — a fallback pair is never re-judged by the 4-arg Tank
-- judge. So the legacy-VETO pins in this spec moved to a WARRIOR prot fixture
-- (Tank has the WARRIOR.prot profile; the authority does not apply to it), and
-- the Prot fixtures now exercise the authority: a priced pair returns its two
-- words (UPGRADE / NOT_UPGRADE) with the posture gate's clause, and a pair
-- moving a Threat-refused word (Haste / Expertise Rating / Spell Penetration)
-- falls back to TODAY's ladder unchanged plus the A3 sentence
-- ` — judged by priority — <word> not measured for tanks`. A `crit` field sits
-- on the fixture totals because the shipped `_totals()` always carries one;
-- without it the threat axis refuses `incomplete_totals` and every Prot pair
-- takes the fallback.
--
-- ── S5 (card t_01d1eaec): UNMEASURED WORDS ARE IGNORED AND NAMED
-- The Tank authority now ignores the 16 unmeasured non-weapon words
-- (Intellect, Spirit, MP5 ...) and names them at the end of the gate clause,
-- so the real Mantle / Darktide Cape fixtures of §3 are NOT_UPGRADE authority
-- answers — they no longer fall back. Tail honesty (fix card t_34331b91): the
-- ignored list is filtered through Threat.wordClass, so a Threat-priced word
-- (Intellect, Hit, Crit) is dropped — Mantle's tail is " (Spirit not measured
-- for tanks)" and the Intellect-only Cape carries NO tail. The WARRIOR prot
-- veto legs are unchanged.
-- Run from the repo root: lua5.1 tests/touchstone_tank_upgrade_veto_spec.lua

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
local function fmt(v, r) return tostring(v) .. " | " .. tostring(r):sub(1, 120) end

-- ── The shipped stack ─────────────────────────────────────────────
local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install({ width = 1920, height = 1080 })
tinsert = table.insert
tremove = table.remove
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
MightiePackDB = { modules = {} }
StatForgeDB = { ui = { scale = 1 }, firstUse = false }
ChestAdvisorDB = { gearFor = "auto", context = "dungeon", role = {},
  tooltip = { detail = "full" } }
local pkg = { PackVersion = function() return "0.5.0" end, Models = {} }
_G.MightiePack = pkg
InCombatLockdown = function() return false end
UnitAffectingCombat = function() return false end
TooltipDataProcessor = { AddTooltipPostCall = function() end }
Enum = { TooltipDataType = { Item = 0 } }
CreateColor = function(r, g, b)
  return { GetRGB = function() return r, g, b end }
end
function GetInventoryItemID() return nil end
function UnitClass(unit) if unit == "player" then return "Paladin", "PALADIN", 2 end end
function UnitLevel(unit) if unit == "player" then return 48 end end
function UnitName(unit) if unit == "player" then return "Mightie Stank" end end
C_Item = {
  GetItemInfoInstant = function(id) return id, "Item " .. tostring(id), nil, "INVTYPE_SHOULDER", 0, 14, 4 end,
  GetItemInfo = function() return nil end,
  GetItemStats = function() return {} end,
}
C_PlayerInfo = { CanUseItem = function() return true end }
C_TooltipInfo = { GetHyperlink = function() return nil end }
local function loadFile(name)
  local chunk, err = loadfile(TOUCH .. name)
  check(chunk ~= nil, "loadfile " .. name .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. name .. ": " .. tostring(e))
end
for _, name in ipairs({
  "Bootstrap.lua", "Constants.lua", "Weights.lua", "UI.lua",
  "UpgradesTab.lua", "LogTab.lua",
  "ChestAdvisor/Marks.lua", "ChestAdvisor/Verdict.lua",
  "ChestAdvisor/StatOrders.lua",
  "ChestAdvisor/Arbitration.lua", "ChestAdvisor/ChestAdvisor.lua",
  "GearAPI.lua",
}) do loadFile(name) end
local CA = _G.ChestAdvisor
local V = _G.Verdict
check(type(CA) == "table" and type(V) == "table" and type(V.evaluate) == "function",
  "the stack loads")
if type(CA) == "table" and type(CA.Enable) == "function" then CA.Enable() end
local UI = CA and CA._tooltipUI

-- The Tank model, with its VETO_UPGRADE opt-in.
local tankChunk, tankErr = loadfile(root .. "/MightiePack/Modules/Models/Tank.lua")
check(tankChunk ~= nil, "loadfile Tank.lua: " .. tostring(tankErr))
if tankChunk then
  local ok, e = pcall(tankChunk, "MightiePack", pkg)
  check(ok, "load Tank.lua: " .. tostring(e))
end
local T = pkg.Models and pkg.Models.Tank
check(type(T) == "table", "the Tank model is registered on pkg.Models")
check(type(T) == "table" and T.VETO_UPGRADE == true, "Tank opts in: VETO_UPGRADE = true")
-- The shipped stack's other two tank modules (S2): the threat model and the
-- Tank authority that publishes itself on Verdict.tankAuthority.
local function loadModel(name)
  local chunk, err = loadfile(root .. "/MightiePack/Modules/Models/" .. name)
  check(chunk ~= nil, "loadfile " .. name .. ": " .. tostring(err))
  if not chunk then return nil end
  local ok, mod = pcall(chunk, "MightiePack", pkg)
  check(ok and type(mod) == "table", "load " .. name .. ": " .. tostring(mod))
  return mod
end
local TH = loadModel("Threat.lua")
local TA = loadModel("TankAuthority.lua")
check(type(TH) == "table" and pkg.Models.Threat == TH, "the Threat model is on pkg.Models")
check(type(TA) == "table" and pkg.Models.TankAuthority == TA and V.tankAuthority == TA,
  "the Tank authority is on pkg.Models and Verdict.tankAuthority")
check(type(V.models) == "table" and #V.models >= 1, "Verdict.models holds the Tank model")

-- ── The owner's L48 Prot context (dungeon) ────────────────────────
local function prot48(ctx)
  return { class = "PALADIN", weightsKey = "prot", level = 48,
    context = ctx or "dungeon", role = "spell", clientRole = "TANK",
    profileSource = "talents", talentTree = "Protection",
    order = V.classRoleOrder("PALADIN", "spell") }
end
-- The WARRIOR prot fixture the legacy-veto pins now run on (S2): Tank has the
-- WARRIOR.prot profile. Card t_48df0c04: the Tank authority owns WARRIOR prot
-- now too, so the legacy veto / arbitrate pins run with the authority switched
-- off (the documented control-run knob) through `legacy()`. The authority's
-- own WARRIOR answers are pinned in touchstone_s3_tank_authority_rest_spec.lua
-- (sections J and K).
local function war48(ctx)
  return { class = "WARRIOR", weightsKey = "prot", level = 48,
    context = ctx or "dungeon", role = "melee", clientRole = "TANK",
    profileSource = "talents",
    order = V.classRoleOrder("WARRIOR", "melee") }
end
local function legacy(fn)
  local saved = V.tankAuthority
  V.tankAuthority = nil
  local ok, err = pcall(fn)
  V.tankAuthority = saved
  if not ok then error(err, 0) end
end
local function totals48()
  return { level = 48, hpPerStamina = 15, bonusHealing = 129, bonusDamage = 95,
    crit = 5, haste = 0,
    stats = { Strength = 155, Agility = 72, Stamina = 198, Intellect = 260,
      Spirit = 95, Armor = 3537 },
    tank = { hpMax = 3024, armor = 3537, defense = 233, dodge = 4.2, parry = 4.7,
      blockChance = 4.7, blockValue = 39, hpPerStamina = 15, level = 48 } }
end

-- A — pure-tank Khan's Mantle: every moved word is tank-priced.
local A_CAND = { "Khan's Mantle", "Soulbound", "Shoulder", "Leather",
  "194 Armor", "+12 Agility" }
local A_EQ = { "Gemshale Pauldrons", "Soulbound", "Shoulder", "Plate",
  "347 Armor", "+5 Strength", "+10 Stamina" }
-- B — the real Mantle moves Spirit, which Tank does not price.
local B_CAND = { "Khan's Mantle", "Soulbound", "Shoulder", "Leather",
  "194 Armor", "+12 Agility", "+5 Spirit" }
local B_EQ = { "Gemshale Pauldrons", "Soulbound", "Shoulder", "Plate",
  "347 Armor", "+5 Strength", "+10 Stamina", "+8 Intellect" }
-- C — the real Darktide Cape moves Intellect and healing.
local C_CAND = { "Darktide Cape", "Soulbound", "Back", "28 Armor",
  "+6 Agility", "+7 Stamina" }
local C_EQ = { "Wild Leather Cloak of the Physician", "Soulbound", "Back",
  "33 Armor", "+9 Stamina", "+5 Intellect",
  "Equip: Increases healing done by up to 8 and damage done by up to 3 for all magical spells and effects." }
-- D — a pure tank-stat upgrade the model agrees with.
local D_CAND = { "Tank Test Shoulders", "Soulbound", "Shoulder", "Plate",
  "547 Armor", "+10 Stamina" }

-- ── 1. WARRIOR PROT, RAID — the order-walk UPGRADE is VETOED to TRADE_OFF ────
-- (S2: the Prot fixture moved to a WARRIOR prot one — the legacy veto seam is
-- suppressed inside evaluate for the Tank authority's scope.)
do
  local v, r, d
  legacy(function() v, r, d = V.evaluate(A_CAND, A_EQ, war48("raid"), nil, "Shoulder", totals48()) end)
  check(v == "TRADE_OFF", "W(raid). pure-tank Mantle is TRADE_OFF (authority off: the legacy veto seam; got " .. fmt(v, r) .. ")")
  check(type(d) == "table" and d.upgradeVetoed == true, "W(raid). detail.upgradeVetoed = true")
  check(type(d) == "table" and type(d.veto) == "table"
    and d.veto.state == "NOT_UPGRADE",
    "W(raid). detail.veto.state == NOT_UPGRADE (got "
    .. tostring(type(d) == "table" and type(d.veto) == "table"
      and d.veto.state) .. ")")
  check(type(d) == "table" and d.arbitration == nil,
    "W(raid). detail.arbitration stays nil — a table with a string state there would "
    .. "flip the renderer into the ARBITRATED branch and word the row as a "
    .. "model-decided Not an upgrade")
  check(type(d) == "table" and d.tankAuthority == nil and d.tankFallback == nil,
    "W(raid). no Tank authority record on a WARRIOR pair")

  -- Wording: the Trade-off line leads with the model's own reason (S4 drops
  -- the retired "Trade-off — " prefix from the model veto).
  check(type(r) == "string" and r:find("^the tank model prices this swap as a survivability loss") ~= nil,
    "W(raid). reason leads with the model's verdict (got " .. tostring(r) .. ")")
  check(type(r) == "string" and r:find("health", 1, true) ~= nil
    and r:find("%-6%.0%d%%") ~= nil,
    "W(raid). reason carries driving and margin (got " .. tostring(r) .. ")")
  check(type(d) == "table" and d.tradeOffText == r,
    "W(raid). detail.tradeOffText is the same Trade-off line")
  -- The arbitration detail must not read as a DECLINE to the tooltip clause.
  check(type(UI) == "table" and type(UI.declineClause) == "function"
    and UI.declineClause({ arbitration = d.veto }) == "",
    "W(raid). declineClause does not fire on the veto's arbitration detail")

  -- The composed tooltip headline and the rendered line carry it.
  local row = {
    verdict = v, reason = r,
    profile = d.profile, decidedBy = d.decidedBy,
    decidedByLabel = d.decidedByLabel, orderOutcome = d.orderOutcome,
    tradeOffText = d.tradeOffText, caveat = d.caveat,
    wornLink = "|Hitem:0|h[Gemshale Pauldrons]|h",
    lines = A_CAND, chestWornLines = A_EQ,
  }
  local w = type(UI) == "table" and type(UI.weighted) == "function"
    and UI.weighted(row) or nil
  check(type(w) == "table" and type(w.word) == "string"
    and w.word == "Not an upgrade",
    "W(raid). TOOLTIP_UI.weighted words the verdict from the two-word map (got "
    .. tostring(w and w.word) .. ")")
  check(type(w) == "table" and type(w.head) == "string"
    and w.head:find("tank model prices this swap", 1, true) ~= nil,
    "W(raid). TOOLTIP_UI.weighted carries the model's reason in its head (got "
    .. tostring(w and w.head) .. ")")
  local lines = type(CA) == "table" and type(CA.tooltipLines) == "function"
    and CA.tooltipLines(row) or nil
  check(type(lines) == "table" and type(lines[1]) == "table"
    and type(lines[1].text) == "string"
    and lines[1].text:find("tank model prices this swap", 1, true) ~= nil,
    "W(raid). the rendered tooltip line carries the model's reason (got "
    .. tostring(lines and lines[1] and lines[1].text) .. ")")
end

-- ── 2. WARRIOR PROT, DUNGEON — the trade-off arbitration answers ──────
-- For a non-authority tank the two legacy model seams still answer exactly
-- as at base: the order walk returns TRADE_OFF and `arbitrateModel` asks the
-- Tank model (4 args), which priced every word and answers UPGRADE for the
-- big-armour pair. Prot's own priced pairs are the authority's now (leg 4).
do
  local v, r, d
  legacy(function() v, r, d = V.evaluate(D_CAND, A_EQ, war48(), nil, "Shoulder", totals48()) end)
  check(v == "UPGRADE", "W(dungeon D). merged answer is UPGRADE via arbitration (authority off: the legacy arbitrate seam; got " .. fmt(v, r) .. ")")
  check(type(d) == "table" and type(d.arbitration) == "table"
    and d.arbitration.state == "UPGRADE",
    "W(dungeon D). detail.arbitration.state == UPGRADE (got "
    .. tostring(type(d) == "table" and type(d.arbitration) == "table"
      and d.arbitration.state) .. ")")
  check(type(d) == "table" and d.upgradeVetoed ~= true and d.veto == nil,
    "W(dungeon D). the veto did not run")
  check(type(r) == "string" and r:find("Dungeon tank survivability", 1, true) ~= nil,
    "W(dungeon D). reason carries the model's verdict (got " .. tostring(r) .. ")")
  check(type(d) == "table" and d.tankAuthority == nil and d.tankFallback == nil,
    "W(dungeon D). no Tank authority record on a WARRIOR pair")
end

-- ── 3. PROT: the authority answers; unmeasured words are named (S5) ────
-- B moves Spirit (and Intellect on the worn side), C moves Intellect. Since
-- S5 (card t_01d1eaec) those are UNMEASURED words: the Tank authority ignores
-- them and answers on the priced words, so both pairs are NOT_UPGRADE
-- authority answers. Before S5 they fell back to the ladder's TRADE_OFF
-- (dungeon) / UPGRADE (raid) plus the A3 sentence. Tail honesty (fix card
-- t_34331b91): Intellect is threat-priced (dropped), Spirit is Threat-zero
-- (kept), so B's tail is " (Spirit not measured for tanks)" and C has none.
do
  local TAIL_B = " (Spirit not measured for tanks)"
  -- Phase 1B re-pin: Hammer removed + Holy Strike normalized x2.4 rank curve + holy = true.
  local vB, rB, dB = V.evaluate(B_CAND, B_EQ, prot48(), nil, "Shoulder", totals48())
  check(vB == "NOT_UPGRADE", "B(dungeon). real Mantle is the authority's NOT_UPGRADE (got " .. fmt(vB, rB) .. ")")
  check(rB == "net loss (survival -6.0% · threat -0.1%)" .. TAIL_B,
    "B(dungeon). the net-loss clause carries the tail (got " .. tostring(rB) .. ")")
  check(type(dB) == "table" and type(dB.tankAuthority) == "table"
      and table.concat(dB.tankAuthority.ignored or {}, ",") == "Spirit"
      and dB.tankAuthority.ignoredNote == "Spirit not measured for tanks"
      and dB.tankFallback == nil,
    "B(dungeon). d.tankAuthority ignored {Spirit} + ignoredNote; no tankFallback")
  local vC, rC, dC = V.evaluate(C_CAND, C_EQ, prot48(), nil, "Back", totals48())
  check(vC == "NOT_UPGRADE", "C(dungeon). real Darktide Cape is the authority's NOT_UPGRADE (got " .. fmt(vC, rC) .. ")")
  check(rC == "net loss (survival -0.7% · threat -0.2%)",
    "C(dungeon). the net-loss clause carries no tail (Intellect is threat-priced) (got " .. tostring(rC) .. ")")
  check(type(dC) == "table" and type(dC.tankAuthority) == "table"
      and type(dC.tankAuthority.ignored) == "table" and #dC.tankAuthority.ignored == 0
      and dC.tankAuthority.ignoredNote == nil
      and dC.tankFallback == nil,
    "C(dungeon). d.tankAuthority ignored {}, ignoredNote nil; no tankFallback")
  local vBr, rBr = V.evaluate(B_CAND, B_EQ, prot48("raid"), nil, "Shoulder", totals48())
  check(vBr == "NOT_UPGRADE" and rBr == "net loss (survival -6.0% · threat -0.1%)" .. TAIL_B,
    "B(raid). the authority answers NOT_UPGRADE with the tail (got " .. fmt(vBr, rBr) .. ")")
  local vCr, rCr = V.evaluate(C_CAND, C_EQ, prot48("raid"), nil, "Back", totals48())
  check(vCr == "NOT_UPGRADE" and rCr == "net loss (survival -0.7% · threat -0.2%)",
    "C(raid). the authority answers NOT_UPGRADE with no tail (got " .. fmt(vCr, rCr) .. ")")
end

-- ── 4. PROT: the authority prices D (survival gain, threat loss) ──────
do
  local vD, rD, dD = V.evaluate(D_CAND, A_EQ, prot48(), nil, "Shoulder", totals48())
  check(vD == "NOT_UPGRADE", "D. Prot D — better on survival, costs threat — is NOT_UPGRADE (got " .. fmt(vD, rD) .. ")")
  -- t_0acffaae re-pin: the paladin target-avoidance channel turned the D-pair
  -- threat loss from -0.4% into -0.3% (the melee denominator is smaller).
  check(rD == "better on survival (+2.4%), costs threat (-0.3%)",
    "D. clause is the gate's sentence minus its lead-in (got " .. tostring(rD) .. ")")
  check(type(dD) == "table" and type(dD.tankAuthority) == "table"
      and dD.tankAuthority.upgrade == false and dD.tankAuthority.verdict == "Not an upgrade",
    "D. detail carries the authority table (upgrade false, verdict Not an upgrade)")
  check(type(dD) == "table" and dD.upgradeVetoed ~= true and dD.arbitration == nil,
    "D. no legacy veto / arbitration on an authority pair")
  -- modelVetoUpgrade itself (the raw helper): an UPGRADE answer returns nothing
  -- (never promotes). Run on the WARRIOR prot fixture, where the seam is live.
  local candStats = { Armor = 547, Stamina = 10 }
  local eqStats = { Armor = 347, Strength = 5, Stamina = 10 }
  local mv = V.modelVetoUpgrade(candStats, eqStats, war48(), totals48())
  check(mv == nil, "D. modelVetoUpgrade returns nil when the model says UPGRADE (got "
    .. tostring(mv) .. ")")
end

-- ── 5. +2 Armor: inside the band — the authority says about even ──────
do
  -- +2 Armor on the same piece with zero losses: strict survival dominance
  -- promotes to UPGRADE; a non-dominating +2 Armor (trading -1 Spirit) stays
  -- about even under the authority.
  local E_CAND = { "Tank Test Shoulders", "Soulbound", "Shoulder", "Plate",
    "349 Armor", "+5 Strength", "+10 Stamina" }
  local vE, rE, dE = V.evaluate(E_CAND, A_EQ, prot48(), nil, "Shoulder", totals48())
  check(vE == "UPGRADE", "E. pure +2 Armor strictly dominates -> UPGRADE under the authority (got " .. fmt(vE, rE) .. ")")
  check(rE == "survival +0.0% · threat +0.0% (about even)",
    "E. clause is the survival upgrade row (got " .. tostring(rE) .. ")")
  check(type(dE) == "table" and type(dE.tankAuthority) == "table"
      and dE.tankAuthority.survival.state == "pos" and dE.tankAuthority.threat.state == "neu",
    "E. survival pos / threat neu in the detail")
  check(type(dE) == "table" and dE.upgradeVetoed ~= true,
    "E. detail.upgradeVetoed is not set on a dominance upgrade")
  local A_EQ_SPI = { "Tank Test Shoulders", "Soulbound", "Shoulder", "Plate",
    "347 Armor", "+5 Strength", "+10 Stamina", "+1 Spirit" }
  local vEs, rEs, dEs = V.evaluate(E_CAND, A_EQ_SPI, prot48(), nil, "Shoulder", totals48())
  check(vEs == "NOT_UPGRADE" and rEs == "about even (survival +0.0% · threat +0.0%) (Spirit not measured for tanks)"
      and type(dEs) == "table" and type(dEs.tankAuthority) == "table"
      and dEs.tankAuthority.survival.state == "neu" and dEs.tankAuthority.threat.state == "neu",
    "E. non-dominating +2 Armor (loses 1 Spirit) stays about even (got " .. fmt(vEs, rEs) .. ")")
  -- WARRIOR prot, same pair: the legacy path — an order-walk UPGRADE, and the
  -- Tank model's sidegrade is not asked to veto it.
  local vWE, rWE, dWE = V.evaluate(E_CAND, A_EQ, war48(), nil, "Shoulder", totals48())
  check(vWE == "UPGRADE", "W(E). the order-walk UPGRADE stays UPGRADE (got " .. fmt(vWE, rWE) .. ")")
  check(type(dWE) == "table" and dWE.upgradeVetoed ~= true,
    "W(E). detail.upgradeVetoed is not set on a sidegrade")
  -- and the model's own state for that pair is not NOT_UPGRADE
  local ok, res = pcall(T.judge, { Armor = 349, Strength = 5, Stamina = 10 },
    { Armor = 347, Strength = 5, Stamina = 10 }, prot48(), totals48())
  check(ok and type(res) == "table" and res.state ~= "NOT_UPGRADE",
    "E. Tank.judge is not NOT_UPGRADE for the +2 Armor pair (got "
    .. tostring(ok and type(res) == "table" and res.state) .. ")")
end

-- ── 6. Healing context: no veto (a fake veto model is never called) ─
do
  local called = false
  local fake = {
    ENABLED = true, VETO_UPGRADE = true,
    applies = function() return true end,
    judge = function() called = true
      return { state = "NOT_UPGRADE", reason = "fake veto", margin = -0.5, band = 0.01 } end,
  }
  table.insert(V.models, fake)
  local HOLY = { class = "PALADIN", weightsKey = "holy", level = 48,
    context = "dungeon", role = "spell", clientRole = "HEALER",
    profileSource = "talents", talentTree = "Holy" }
  local hCand = { "Test Healer Shoulders", "Soulbound", "Shoulder", "Cloth",
    "60 Armor", "+12 Intellect" }
  local hEq = { "Gemshale Pauldrons", "Soulbound", "Shoulder", "Plate",
    "347 Armor", "+5 Strength", "+10 Stamina" }
  local vh, rh = V.evaluate(hCand, hEq, HOLY, nil, "Shoulder", totals48())
  table.remove(V.models)
  check(type(vh) == "string", "H. the healing-context leg returns a verdict (got " .. tostring(vh) .. ")")
  check(called == false, "H. a healing context never calls modelVetoUpgrade's model")
end

-- ── 7. A model without VETO_UPGRADE is never asked (raid pair) ────
do
  local called = false
  local fake = {
    ENABLED = true,
    applies = function() return true end,
    judge = function() called = true
      return { state = "NOT_UPGRADE", reason = "fake veto", margin = -0.5, band = 0.01 } end,
  }
  local saved = T.ENABLED
  T.ENABLED = false
  table.insert(V.models, fake)
  local v, r
  legacy(function() v, r = V.evaluate(A_CAND, A_EQ, war48("raid"), nil, "Shoulder", totals48()) end)
  table.remove(V.models)
  T.ENABLED = saved
  check(v == "UPGRADE", "F. with no VETO_UPGRADE model, the raid pair stays UPGRADE (got " .. fmt(v, r) .. ")")
  check(called == false, "F. a model without VETO_UPGRADE is never called")
end

-- ── 8. Never promotes: modelVetoUpgrade only demotes ──────────────
do
  -- A model that answers UPGRADE returns nothing from the veto helper.
  local savedModels = V.models
  V.models = { { ENABLED = true, VETO_UPGRADE = true,
    applies = function() return true end,
    judge = function() return { state = "UPGRADE", reason = "model says upgrade" } end } }
  local got = V.modelVetoUpgrade({ Armor = 10 }, { Armor = 0 }, war48(), totals48())
  V.models = savedModels
  check(got == nil, "G. modelVetoUpgrade never returns a promotion (got " .. tostring(got) .. ")")
end

print(("touchstone_tank_upgrade_veto_spec: %d checks, %d failed"):format(checks, failed))
os.exit(failed == 0 and 0 or 1)
