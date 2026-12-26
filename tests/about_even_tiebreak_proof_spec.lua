-- tests/about_even_tiebreak_proof_spec.lua — Task 4 Proof Inspector integration tests.
--
-- Verifies ProofInspector/Core.lua + ProofInspector/Panel.lua against the
-- About-Even Tie-Break specification:
--   1. Zero winner re-derivation: PI.BuildProof passes snapshot.detail.tieBreak
--      straight through (proven with canary winnerItem on single-track modeled,
--      tank modeled, and order snapshots).
--   2. Real authority -> PI.BuildProof -> Panel.Show on symmetric about-even pairs.
--   3. Panel.Show renders "Band Tie-Break" directly beneath Uncertainty Ruler
--      showing decided, tied, and skipped rungs from rungsEvaluated in order.
--   4. Set-tier crossing renders "(post-ablation)" annotation in Band Tie-Break.
--   5. Unmeasured-leg caveat and calibration nudge leg name (+ favorsLoser) both
--      render inside the Band Tie-Break block.
--   6. verdictWordFS uses Theme.lua "ledgerTradeoff" token (zero inline RGB) and
--      never overlaps marginBandFS, contextRoleFS, bannerBox, or scrollFrame;
--      Band Tie-Break lines never overlap the ruler, each other, or Context Strip.
--   7. Order-path tie renders "Band Tie-Break" with Stamina / Incumbent trace
--      and zero '%' strings.
--   8. Non-tieBreak proofs omit "Band Tie-Break" cleanly.
--
-- Run from repo root: lua5.1 tests/about_even_tiebreak_proof_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)[/\\]tests[/\\][^/\\]+$") or "."

local failed, checks = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

local function approx(a, b, eps)
  eps = eps or 1e-4
  return type(a) == "number" and type(b) == "number" and math.abs(a - b) <= eps
end

local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install({ width = 1920, height = 1080 })

tinsert, tremove, tsort = table.insert, table.remove, table.sort
format = string.format
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end

UISpecialFrames = {}
MightiePackDB = {}
StatForgeDB = { ui = { scale = 1 } }
DEFAULT_CHAT_FRAME = { AddMessage = function() end }

local IN_COMBAT = false
InCombatLockdown = function() return IN_COMBAT end
UnitAffectingCombat = function() return IN_COMBAT end
issecretvalue = function() return false end

GameTooltip = {
  SetOwner = function() end,
  SetHyperlink = function() end,
  SetText = function() end,
  AddLine = function() end,
  Show = function() end,
  Hide = function() end,
}

GetCursorInfo = function() return nil end
ClearCursor = function() end

C_Item = {
  GetItemInfo = function(link)
    if type(link) == "string" then
      return "Mock Item", link, 3, 26
    end
    return nil
  end,
  GetItemQualityColor = function(q)
    if q == 3 then return 0.0, 0.44, 0.87 end
    return 1, 1, 1
  end,
}

local pkg = {
  addonName = "MightiePack",
  Models = {},
  InCombat = function() return IN_COMBAT end,
}
_G.MightiePack = pkg

local function loadChunk(rel)
  local path = root .. "/MightiePack/" .. rel
  local chunk, err = loadfile(path)
  assert(chunk, "loadfile(" .. rel .. "): " .. tostring(err))
  return chunk("MightiePack", pkg)
end

loadChunk("Modules/Touchstone/Constants.lua")
loadChunk("Theme.lua")
_G.Verdict = {
  healingContext = function(s) return type(s) == "table" and s.clientRole == "HEALER" end,
}
loadChunk("Modules/Models/TieBreak.lua")
loadChunk("Modules/Models/Healer.lua")
loadChunk("Modules/Models/HealerAuthority.lua")
loadChunk("Modules/ProofInspector/Core.lua")
loadChunk("Modules/ProofInspector/Panel.lua")

local T = pkg.Theme
local TB = pkg.Models.TieBreak
local HA = pkg.Models.HealerAuthority
local PI = pkg.ProofInspector
local Panel = pkg.ProofInspectorPanel

local EMDASH = "\226\128\148"

-- Collect all visible texts from Panel state in render order
local function collectVisibleTexts(state)
  local out = {}
  local f = Panel.GetFrame()
  if type(f) == "table" then
    for _, key in ipairs({ "verdictWordFS", "marginBandFS", "contextRoleFS", "bannerText" }) do
      local fs = f[key]
      if type(fs) == "table" and fs:IsShown() then
        out[#out + 1] = fs:GetText()
      end
    end
  end
  for _, s in ipairs(state.sections or {}) do
    if s.frame and s.frame:IsShown() and s.label then
      out[#out + 1] = s.label:GetText()
    end
  end
  for _, b in ipairs(state.bars or {}) do
    if b.frame and b.frame:IsShown() then
      out[#out + 1] = (b.labelFS and b.labelFS:GetText() or "") .. " | "
        .. (b.deltaFS and b.deltaFS:GetText() or "") .. " | "
        .. (b.pctFS and b.pctFS:GetText() or "")
    end
  end
  for _, t in ipairs(state.texts or {}) do
    if t and t:IsShown() then
      out[#out + 1] = t:GetText()
    end
  end
  if state.ruler and state.ruler.frame and state.ruler.frame:IsShown() then
    if state.ruler.summaryFS then out[#out + 1] = state.ruler.summaryFS:GetText() end
    if state.ruler.calFS then out[#out + 1] = state.ruler.calFS:GetText() end
  end
  for _, tile in ipairs(state.contextTiles or {}) do
    if tile.frame and tile.frame:IsShown() then
      out[#out + 1] = (tile.labelFS and tile.labelFS:GetText() or "") .. " :: "
        .. (tile.verdictFS and tile.verdictFS:GetText() or "")
    end
  end
  return out
end

local function findTextIndex(lines, needle)
  for i, l in ipairs(lines) do
    if type(l) == "string" and l:find(needle, 1, true) then
      return i
    end
  end
  return nil
end

local function visibleTextRegions(state)
  local out = {}
  for _, t in ipairs(state.texts or {}) do
    if t and t:IsShown() then
      out[#out + 1] = t
    end
  end
  return out
end

-- ── 1. Zero Winner Re-Derivation (Canary Tests) ───────────────────────────
do
  -- Single-track modeled snapshot where margin is NEGATIVE (-0.009) yet canary
  -- detail.tieBreak names winner="candidate", winnerItem="CANARY_TIEBREAK_ITEM_999".
  -- If Core.lua tried to re-derive from margin, it would pick worn / real item name!
  local canaryTB = {
    winner = "candidate",
    winnerItem = "CANARY_TIEBREAK_ITEM_999",
    loserItem = "Scaled Leather Belt of the Owl",
    rung = "modeled_lean",
    symmetric = true,
    basis = {
      deltaPct = 0.9,
      bandPct = 1.5,
      floorPct = 0.25,
      measuredOnly = false,
      postAblation = false,
      axisLabel = "healing",
    },
    calibrationNudge = nil,
    rungsEvaluated = {
      { rung = "modeled_lean", status = "decided", winner = "candidate", note = "healing +0.9%" },
    },
  }
  local snap = {
    link = "|Hitem:6392|h[Belt of Arugal]|h",
    name = "Belt of Arugal",
    slot = 6,
    slotWord = "waist",
    wornLink = "|Hitem:6560|h[Scaled Leather Belt of the Owl]|h",
    wornName = "Scaled Leather Belt of the Owl",
    candStats = { Intellect = 6, Spirit = 6 },
    eqStats = { Intellect = 5, Spirit = 5 },
    isWeapon = false,
    spec = { class = "DRUID", weightsKey = "resto", level = 26, context = "dungeon", name = "Restoration", classDisplay = "Druid" },
    totals = { level = 26 },
    verdict = "NOT_UPGRADE",
    reason = "about even (healing -0.9% · band ±1.5%)",
    detail = {
      healerAuthority = {
        state = "neu",
        margin = -0.009,
        band = 0.015,
        bandSource = "Int->Crit level curve",
        confidence = "low",
        context = "dungeon",
      },
      tieBreak = canaryTB,
    },
  }

  local proof = PI.BuildProof(snap)
  check(proof.tieBreak == canaryTB,
    "BuildProof passes detail.tieBreak reference straight through without re-deriving")
  check(proof.tieBreak and proof.tieBreak.winnerItem == "CANARY_TIEBREAK_ITEM_999",
    "proof.tieBreak.winnerItem preserves canary verbatim")
  check(proof.verdictWord == "About even " .. EMDASH .. " lean: CANARY_TIEBREAK_ITEM_999",
    "proof.verdictWord uses canary tieBreak verbatim (got: " .. tostring(proof.verdictWord) .. ")")

  -- Worn-winner canary
  local wornCanary = {
    winner = "worn",
    winnerItem = "CANARY_KEPT_WORN_777",
    loserItem = "Belt of Arugal",
    rung = "incumbent",
    symmetric = false,
    basis = { deltaPct = 0.0, bandPct = 1.5, floorPct = 0.25, measuredOnly = false, postAblation = false, axisLabel = "healing" },
    rungsEvaluated = {
      { rung = "modeled_lean", status = "tied", winner = nil, note = "|delta| < 0.25%" },
      { rung = "incumbent", status = "decided", winner = "worn", note = "incumbent kept" },
    },
  }
  snap.detail.tieBreak = wornCanary
  local proofWorn = PI.BuildProof(snap)
  check(proofWorn.tieBreak == wornCanary, "BuildProof passes worn canary straight through")
  check(proofWorn.verdictWord == "About even " .. EMDASH .. " keep CANARY_KEPT_WORN_777",
    "worn winner verdictWord uses 'keep <winnerItem>' verbatim (got: " .. tostring(proofWorn.verdictWord) .. ")")

  -- Tank modeled authority canary
  local tankCanary = {
    winner = "candidate",
    winnerItem = "CANARY_TANK_SHIELD_42",
    loserItem = "Old Buckler",
    rung = "off_track_lean",
    symmetric = true,
    basis = { deltaPct = 0.1, bandPct = 1.2, secondaryDeltaPct = 0.8, secondaryAxisLabel = "threat", floorPct = 0.25, axisLabel = "survival" },
    rungsEvaluated = {
      { rung = "modeled_lean", status = "tied", winner = nil, note = "|survival| < 0.25%" },
      { rung = "off_track_lean", status = "decided", winner = "candidate", note = "threat +0.8%" },
    },
  }
  local tankSnap = {
    link = "|Hitem:7001|h[Real Shield]|h",
    name = "Real Shield",
    slot = 17, slotWord = "shield",
    wornName = "Old Buckler",
    candStats = { Stamina = 10 }, eqStats = { Stamina = 10 },
    isWeapon = false,
    spec = { class = "WARRIOR", weightsKey = "prot", level = 60, context = "raid", name = "Protection", classDisplay = "Warrior" },
    totals = { level = 60 },
    verdict = "NOT_UPGRADE",
    reason = "about even",
    detail = {
      tankAuthority = {
        posture = "balanced",
        upgrade = false,
        survival = { margin = 0.001, band = 0.012, state = "neu" },
        threat = { margin = 0.008, band = 0.012, state = "neu" },
      },
      tieBreak = tankCanary,
    },
  }
  local tankProof = PI.BuildProof(tankSnap)
  check(tankProof.tieBreak == tankCanary, "Tank BuildProof passes detail.tieBreak verbatim")
  check(tankProof.verdictWord == "About even " .. EMDASH .. " lean: CANARY_TANK_SHIELD_42",
    "Tank proof.verdictWord uses canary verbatim (got: " .. tostring(tankProof.verdictWord) .. ")")

  -- Order-path canary
  local orderCanary = {
    winner = "candidate",
    winnerItem = "CANARY_ORDER_BELT_88",
    loserItem = "Worn Belt",
    rung = "stamina",
    symmetric = true,
    basis = { postAblation = false, axisLabel = "order", statWord = "Stamina", statLabel = "Stamina", deltaStat = 4 },
    rungsEvaluated = {
      { rung = "stamina", status = "decided", winner = "candidate", note = "higher Stamina" },
    },
  }
  local orderSnap = {
    link = "|Hitem:8001|h[Order Belt]|h",
    name = "Order Belt",
    slot = 6, slotWord = "waist",
    wornName = "Worn Belt",
    candStats = { Stamina = 4 }, eqStats = { Stamina = 0 },
    spec = { class = "WARRIOR", role = "melee", level = 15, context = "leveling", order = { "Strength", "Agility", "Stamina" } },
    verdict = "NOT_UPGRADE",
    reason = "about even",
    detail = {
      decidedBy = "tiebreak_stamina",
      tieBreak = orderCanary,
    },
  }
  local orderProof = PI.BuildProof(orderSnap)
  check(orderProof.mode == "ORDER", "order canary proof.mode == ORDER")
  check(orderProof.tieBreak == orderCanary, "Order BuildProof passes detail.tieBreak verbatim")
  check(orderProof.verdictWord == "About even " .. EMDASH .. " lean: CANARY_ORDER_BELT_88",
    "Order proof.verdictWord uses canary verbatim (got: " .. tostring(orderProof.verdictWord) .. ")")
end

-- ── 2. Real HA.decide -> PI.BuildProof symmetry check ─────────────────────
do
  local spec = {
    class = "DRUID", weightsKey = "resto", level = 26,
    context = "dungeon", role = "spell", clientRole = "HEALER",
    profileSource = "talents", talentTree = "Restoration",
    recordedRole = "spell", name = "Restoration", classDisplay = "Druid",
    _traitsSnapshot = true,
  }
  local totals = {
    level = 26,
    pool = 1200,
    bonusHealing = 30,
    crit = 10,
    haste = 0,
    regenCasting = 0,
    stats = { Intellect = 70, Spirit = 60 },
  }
  -- Belt of Arugal (+10 Int, +3 Sta, +2 Spi) vs Scaled Leather Belt of the Owl (+6 Int, +6 Spi)
  local arugal = { Intellect = 10, Spirit = 2, Stamina = 3 }
  local owl    = { Intellect = 6,  Spirit = 6 }

  local tokF, rsnF, detF = HA.decide(arugal, owl, spec, totals, "waist", {
    candName = "Belt of Arugal",
    wornName = "Scaled Leather Belt of the Owl",
  })
  local tokR, rsnR, detR = HA.decide(owl, arugal, spec, totals, "waist", {
    candName = "Scaled Leather Belt of the Owl",
    wornName = "Belt of Arugal",
  })
  check(tokF == "NOT_UPGRADE" and type(detF) == "table" and type(detF.tieBreak) == "table",
    "HA.decide forward produces about-even tieBreak (tok=" .. tostring(tokF) .. ")")
  check(tokR == "NOT_UPGRADE" and type(detR) == "table" and type(detR.tieBreak) == "table",
    "HA.decide reverse produces about-even tieBreak (tok=" .. tostring(tokR) .. ")")

  if type(detF) == "table" and type(detF.tieBreak) == "table"
    and type(detR) == "table" and type(detR.tieBreak) == "table" then
    local proofF = PI.BuildProof({
      link = "|Hitem:6392|h[Belt of Arugal]|h", name = "Belt of Arugal",
      slot = 6, slotWord = "waist",
      wornLink = "|Hitem:6560|h[Scaled Leather Belt of the Owl]|h", wornName = "Scaled Leather Belt of the Owl",
      candStats = arugal, eqStats = owl, isWeapon = false,
      spec = spec, totals = totals, verdict = tokF, reason = rsnF, detail = detF,
    })
    local proofR = PI.BuildProof({
      link = "|Hitem:6560|h[Scaled Leather Belt of the Owl]|h", name = "Scaled Leather Belt of the Owl",
      slot = 6, slotWord = "waist",
      wornLink = "|Hitem:6392|h[Belt of Arugal]|h", wornName = "Belt of Arugal",
      candStats = owl, eqStats = arugal, isWeapon = false,
      spec = spec, totals = totals, verdict = tokR, reason = rsnR, detail = detR,
    })
    check(proofF.tieBreak.winnerItem == proofR.tieBreak.winnerItem,
      "real HA.decide -> BuildProof preserves flip symmetry on winnerItem ("
      .. tostring(proofF.tieBreak.winnerItem) .. " vs " .. tostring(proofR.tieBreak.winnerItem) .. ")")
    check(proofF.verdictWord == TB.formatHeadline(detF.tieBreak, { compact = true }),
      "forward verdictWord matches TB.formatHeadline compact")
    check(proofR.verdictWord == TB.formatHeadline(detR.tieBreak, { compact = true }),
      "reverse verdictWord matches TB.formatHeadline compact")

    -- Render both forward and reverse in Panel.Show to verify symmetric rendering
    Panel.Show(proofF)
    local textsF = collectVisibleTexts(Panel._GetState())
    check(findTextIndex(textsF, "Band Tie-Break") ~= nil, "forward real HA proof renders Band Tie-Break")
    Panel.Show(proofR)
    local textsR = collectVisibleTexts(Panel._GetState())
    check(findTextIndex(textsR, "Band Tie-Break") ~= nil, "reverse real HA proof renders Band Tie-Break")
  end
end

-- ── 3, 4, 5, 6. Panel.Show: Band Tie-Break trace, post-ablation, caveat,
--               calibration nudge, ledgerTradeoff color, & geometry ────────
do
  local richProof = {
    mode = "MODEL",
    verdict = "NOT_UPGRADE",
    verdictWord = "About even " .. EMDASH .. " lean: Scaled Leather Belt of the Owl",
    roleLabel = "Restoration Druid",
    contextKey = "dungeon",
    contextLabel = "Dungeon",
    item = { link = "|Hitem:6560|h[Scaled Leather Belt of the Owl]|h", name = "Scaled Leather Belt of the Owl", icon = 132500, slotWord = "waist" },
    worn = { link = "|Hitem:6392|h[Belt of Arugal]|h", name = "Belt of Arugal", icon = 132501 },
    margin = 0.001,
    band = 0.015,
    gate = { kind = "asymmetric_a2", lossFloor = -0.015, gainFloor = 0.015 },
    bars = {
      { kind = "stat", word = "Intellect", label = "Intellect", delta = -4, deltaText = "-4 Int", margin = -0.006 },
      { kind = "stat", word = "Spirit", label = "Spirit", delta = 3, deltaText = "+3 Spi", margin = 0.007 },
    },
    calibration = {
      status = "uncalibrated",
      text = "Wide band: Int->Crit is estimated — open Calibration in Pack Settings.",
      canOpenSettings = true,
    },
    contextStrip = {
      { key = "leveling", label = "Leveling", margin = 0.001, band = 0.015, verdictWord = "Sidegrade", flipped = false },
      { key = "dungeon",  label = "Dungeon",  margin = 0.001, band = 0.015, verdictWord = "Sidegrade", flipped = false },
      { key = "raid",     label = "Raid",     margin = 0.002, band = 0.015, verdictWord = "Sidegrade", flipped = false },
    },
    historicalNote = "Re-inspected against current gear & spec (logged verdict was: Not an upgrade)",
    tieBreak = {
      winner = "candidate",
      winnerItem = "Scaled Leather Belt of the Owl",
      loserItem = "Belt of Arugal",
      rung = "stamina",
      symmetric = true,
      basis = {
        deltaPct = 0.1,
        bandPct = 1.5,
        floorPct = 0.25,
        measuredOnly = true,
        unmeasuredLegs = { "proc effect" },
        postAblation = true,
        axisLabel = "healing",
        statWord = "Stamina",
        statLabel = "Stamina",
        deltaStat = 4,
      },
      calibrationNudge = {
        legs = { "Int->Crit" },
        metricIds = { "intCritSlope" },
        favorsLoser = true,
        primaryLeg = "Int->Crit",
      },
      rungsEvaluated = {
        { rung = "modeled_lean", status = "tied", winner = nil, note = "|delta| < 0.25% (post-ablation)" },
        { rung = "priority_stat", status = "skipped", winner = nil, note = "effect/proc set bonus crossed (post-ablation)" },
        { rung = "stamina", status = "decided", winner = "candidate", note = "higher Stamina" },
      },
    },
  }

  Panel.Show(richProof)
  local f = Panel.GetFrame()
  local st = Panel._GetState()
  local texts = collectVisibleTexts(st)

  -- Title + post-ablation annotation
  local idxHeader = findTextIndex(texts, "Band Tie-Break")
  check(idxHeader ~= nil, "Panel renders 'Band Tie-Break' heading")
  check(findTextIndex(texts, "post-ablation") ~= nil,
    "Set-tier crossing renders 'post-ablation' annotation in Band Tie-Break")

  -- Decided, tied, skipped rungs rendered in exact order
  local idxR1 = findTextIndex(texts, "[tied]")
  local idxR2 = findTextIndex(texts, "[skipped]")
  local idxR3 = findTextIndex(texts, "[decided]")
  check(idxR1 ~= nil, "Band Tie-Break renders [tied] rung from rungsEvaluated")
  check(idxR2 ~= nil, "Band Tie-Break renders [skipped] rung from rungsEvaluated")
  check(idxR3 ~= nil, "Band Tie-Break renders [decided] rung from rungsEvaluated")
  check(idxR1 and idxR2 and idxR3 and idxR1 < idxR2 and idxR2 < idxR3,
    "Band Tie-Break renders rungsEvaluated in order (tied -> skipped -> decided)")
  check(findTextIndex(texts, "higher Stamina") ~= nil, "Band Tie-Break renders rung note")
  check(findTextIndex(texts, "tie-break: Scaled Leather Belt of the Owl (wins on Stamina)") ~= nil,
    "Band Tie-Break renders TB.formatDetailLine winner summary")

  -- Unmeasured caveat & calibration nudge
  check(findTextIndex(texts, "measured stats only " .. EMDASH .. " Belt of Arugal has unmeasured proc effect") ~= nil,
    "Band Tie-Break renders unmeasured-leg caveat")
  check(findTextIndex(texts, "Int->Crit") ~= nil,
    "Band Tie-Break renders calibration nudge leg name ('Int->Crit')")
  local idxNudge = findTextIndex(texts, "Calibration nudge:")
  check(idxNudge ~= nil and texts[idxNudge]:find("Int->Crit", 1, true) ~= nil
    and texts[idxNudge]:find("favors losing item", 1, true) ~= nil,
    "Calibration nudge line names leg and notes favors losing item (got: " .. tostring(idxNudge and texts[idxNudge]) .. ")")

  -- Color token check: verdictWordFS uses Theme.lua ledgerTradeoff (neutral/amber)
  local tr, tg, tb_col = T.R("ledgerTradeoff")
  local vr, vg, vb = f.verdictWordFS:GetTextColor()
  check(approx(vr, tr) and approx(vg, tg) and approx(vb, tb_col),
    "verdictWordFS uses Theme.lua ledgerTradeoff token (got "
    .. tostring(vr) .. "," .. tostring(vg) .. "," .. tostring(vb)
    .. " expected " .. tostring(tr) .. "," .. tostring(tg) .. "," .. tostring(tb_col) .. ")")

  -- Geometry: no overlap in verdict strip or scroll body
  check(C.Drawn(f.verdictWordFS) == true, "geometry: long tie-break verdictWordFS is Drawn")
  check(C.Drawn(f.marginBandFS) == true, "geometry: marginBandFS is Drawn")
  check(C.Drawn(f.contextRoleFS) == true, "geometry: contextRoleFS is Drawn")
  check(not C.Overlaps(f.verdictWordFS, f.marginBandFS),
    "geometry: long tie-break verdictWordFS does not overlap marginBandFS")
  check(not C.Overlaps(f.verdictWordFS, f.contextRoleFS),
    "geometry: long tie-break verdictWordFS does not overlap contextRoleFS")
  check(not C.Overlaps(f.contextRoleFS, f.bannerBox),
    "geometry: contextRoleFS does not overlap bannerBox")
  check(not C.Overlaps(f.verdictStrip, f.scrollFrame),
    "geometry: verdictStrip does not overlap scrollFrame")

  -- Geometry: Band Tie-Break lines sit beneath rulerBlock.frame and above Context Strip section
  local rb = st.ruler
  local rRuler = C.Rect(rb.frame)
  local ctxSection = st.sections[3]
  local tbLines = {}
  for _, fs in ipairs(visibleTextRegions(st)) do
    local txt = fs:GetText() or ""
    if txt:find("Band Tie-Break", 1, true) or #tbLines > 0 then
      tbLines[#tbLines + 1] = fs
    end
  end
  check(#tbLines >= 6, "Band Tie-Break rendered at least 6 visible text lines (got " .. #tbLines .. ")")
  if #tbLines > 0 then
    local rFirst = C.Rect(tbLines[1])
    check(rFirst.top <= rRuler.bottom + 0.01,
      "Band Tie-Break renders directly beneath Uncertainty Ruler (firstTop="
      .. tostring(rFirst.top) .. " <= rulerBottom=" .. tostring(rRuler.bottom) .. ")")
    for i, fs in ipairs(tbLines) do
      check(not C.Overlaps(rb.frame, fs),
        "Band Tie-Break line " .. i .. " does not overlap rulerBlock.frame")
      if ctxSection then
        check(not C.Overlaps(fs, ctxSection.frame),
          "Band Tie-Break line " .. i .. " does not overlap Context Strip section header")
      end
      if i > 1 then
        check(not C.Overlaps(tbLines[i - 1], fs),
          "Band Tie-Break lines " .. (i - 1) .. " and " .. i .. " do not overlap")
      end
    end
  end
  -- Also verify calibrationNudge with favorsLoser == false omits "(favors losing item)"
  richProof.tieBreak.calibrationNudge = {
    legs = { "Spirit" },
    metricIds = { "spiritSlope" },
    favorsLoser = false,
    primaryLeg = "Spirit",
  }
  Panel.Show(richProof)
  local textsNoFavor = collectVisibleTexts(Panel._GetState())
  local idxNudge2 = findTextIndex(textsNoFavor, "Calibration nudge:")
  check(idxNudge2 ~= nil
    and textsNoFavor[idxNudge2]:find("Spirit", 1, true) ~= nil
    and textsNoFavor[idxNudge2]:find("favors losing item", 1, true) == nil,
    "Calibration nudge with favorsLoser == false names leg and omits 'favors losing item' (got: "
    .. tostring(idxNudge2 and textsNoFavor[idxNudge2]) .. ")")

  -- Hidden-frame GetStringHeight() test: simulate WoW live client where
  -- GetHeight() returns 0 before Show() while GetStringHeight() returns 36
  Panel.Hide()
  local origGetHeight = f.verdictWordFS.GetHeight
  local origGetStringHeight = f.verdictWordFS.GetStringHeight
  f.verdictWordFS.GetHeight = function() return 0 end
  f.verdictWordFS.GetStringHeight = function() return 36 end
  Panel.Show(richProof)
  local _, _, _, _, ctxOffY = f.contextRoleFS:GetPoint(1)
  local rStrip = C.Rect(f.verdictStrip)
  local rCtx = C.Rect(f.contextRoleFS)
  check(ctxOffY == -40,
    "hidden-frame GetStringHeight()==36 with GetHeight()==0 shifts contextRoleFS to -40 (got "
    .. tostring(ctxOffY) .. ")")
  check(rCtx.top <= rStrip.top - 36,
    "contextRoleFS sits cleanly below 36px verdictWordFS with zero overlap (ctxTop="
    .. tostring(rCtx.top) .. ", stripTop-36=" .. tostring(rStrip.top - 36) .. ")")
  check(not C.Overlaps(f.contextRoleFS, f.bannerBox),
    "hidden-frame shift keeps contextRoleFS and bannerBox overlap-free")

  -- Fallback line-wrap estimate when both GetStringHeight() and GetHeight() return 0
  Panel.Hide()
  f.verdictWordFS.GetStringHeight = function() return 0 end
  Panel.Show(richProof)
  local _, _, _, _, ctxOffYFallback = f.contextRoleFS:GetPoint(1)
  check(type(ctxOffYFallback) == "number" and ctxOffYFallback < -24,
    "line-wrap fallback shifts contextRoleFS when both GetHeight and GetStringHeight return 0 (got "
    .. tostring(ctxOffYFallback) .. ")")
  f.verdictWordFS.GetHeight = origGetHeight
  f.verdictWordFS.GetStringHeight = origGetStringHeight
end

-- ── 7. Order-path tie renders Band Tie-Break with Stamina / Incumbent ─────
do
  -- 7a. Order-path tie decided by Stamina
  local decidedBySta, orderStaTB = TB.resolveOrderTie(
    { Intellect = 5, Stamina = 8 },
    { Intellect = 5, Stamina = 4 },
    "Stamina Sash",
    "Worn Sash"
  )
  check(decidedBySta == "tiebreak_stamina" and type(orderStaTB) == "table",
    "TB.resolveOrderTie produced stamina tieBreak")
  local orderStaProof = PI.BuildProof({
    link = "|Hitem:9000|h[Stamina Sash]|h",
    name = "Stamina Sash",
    slot = 6, slotWord = "waist",
    wornLink = "|Hitem:9002|h[Worn Sash]|h",
    wornName = "Worn Sash",
    candStats = { Intellect = 5, Stamina = 8 },
    eqStats = { Intellect = 5, Stamina = 4 },
    spec = { class = "MAGE", role = "spell", level = 14, context = "leveling", order = { "Intellect", "Spirit", "Stamina" } },
    verdict = "NOT_UPGRADE",
    reason = "about even",
    detail = {
      decidedBy = decidedBySta,
      tieBreak = orderStaTB,
    },
  })
  check(orderStaProof.mode == "ORDER" and orderStaProof.tieBreak == orderStaTB,
    "order stamina tie proof preserves tieBreak in ORDER mode")
  check(orderStaProof.verdictWord == "About even " .. EMDASH .. " lean: Stamina Sash",
    "order stamina tie verdictWord == 'About even — lean: Stamina Sash' (got: " .. tostring(orderStaProof.verdictWord) .. ")")
  Panel.Show(orderStaProof)
  local textsSta = collectVisibleTexts(Panel._GetState())
  check(findTextIndex(textsSta, "Band Tie-Break") ~= nil, "ORDER stamina tie renders 'Band Tie-Break'")
  check(findTextIndex(textsSta, "Stamina [decided]") ~= nil, "ORDER stamina tie renders Stamina [decided]")
  check(findTextIndex(textsSta, "higher Stamina") ~= nil, "ORDER stamina tie renders higher Stamina note")
  check(findTextIndex(textsSta, "tie-break: Stamina Sash (wins on Stamina)") ~= nil,
    "ORDER stamina tie renders detail line")
  for _, line in ipairs(textsSta) do
    check(not line:find("%", 1, true),
      "ORDER stamina tie renders zero '%' strings (saw: " .. tostring(line) .. ")")
  end

  -- 7b. Order-path tie decided by Incumbent
  local decidedBy, orderTB = TB.resolveOrderTie(
    { Intellect = 5, Stamina = 4 },
    { Intellect = 5, Stamina = 4 },
    "Candidate Sash",
    "Worn Sash"
  )
  check(decidedBy == "tiebreak_incumbent" and type(orderTB) == "table",
    "TB.resolveOrderTie produced incumbent tieBreak")

  local orderSnap = {
    link = "|Hitem:9001|h[Candidate Sash]|h",
    name = "Candidate Sash",
    slot = 6, slotWord = "waist",
    wornLink = "|Hitem:9002|h[Worn Sash]|h",
    wornName = "Worn Sash",
    candStats = { Intellect = 5, Stamina = 4 },
    eqStats = { Intellect = 5, Stamina = 4 },
    spec = { class = "MAGE", role = "spell", level = 14, context = "leveling", order = { "Intellect", "Spirit", "Stamina" } },
    verdict = "NOT_UPGRADE",
    reason = "about even",
    detail = {
      decidedBy = decidedBy,
      tieBreak = orderTB,
    },
  }
  local orderProof = PI.BuildProof(orderSnap)
  check(orderProof.mode == "ORDER", "order tie proof.mode == ORDER")
  check(orderProof.tieBreak == orderTB, "order tie proof.tieBreak preserved")
  check(orderProof.verdictWord == "About even " .. EMDASH .. " keep Worn Sash",
    "order tie verdictWord == 'About even — keep Worn Sash' (got: " .. tostring(orderProof.verdictWord) .. ")")

  Panel.Show(orderProof)
  local st = Panel._GetState()
  local texts = collectVisibleTexts(st)
  check(findTextIndex(texts, "Band Tie-Break") ~= nil, "ORDER tie renders 'Band Tie-Break'")
  check(findTextIndex(texts, "Stamina [tied]") ~= nil, "ORDER tie renders Stamina [tied] rung")
  check(findTextIndex(texts, "Incumbent [decided]") ~= nil, "ORDER tie renders Incumbent [decided] rung")
  check(findTextIndex(texts, "incumbent kept") ~= nil, "ORDER tie renders incumbent kept note")
  for _, line in ipairs(texts) do
    check(not line:find("%", 1, true),
      "ORDER tie renders zero '%' strings (saw: " .. tostring(line) .. ")")
  end
end

-- ── 8. Non-tieBreak proof omits Band Tie-Break ────────────────────────────
do
  local plainProof = {
    mode = "MODEL",
    verdict = "UPGRADE",
    verdictWord = "Upgrade",
    roleLabel = "Fury Warrior",
    contextKey = "dungeon",
    contextLabel = "Dungeon",
    item = { link = "|Hitem:9999|h[Big Sword]|h", name = "Big Sword", slotWord = "main hand" },
    worn = { name = "Small Sword" },
    margin = 0.032,
    band = 0.005,
    gate = { kind = "asymmetric_a2", lossFloor = -0.005, gainFloor = 0.005 },
    bars = { { kind = "stat", word = "Strength", label = "Strength", deltaText = "+12 Str", margin = 0.032 } },
    calibration = { status = "model", text = "Model sensitivity.", canOpenSettings = false },
    contextStrip = {},
    tieBreak = nil,
  }
  Panel.Show(plainProof)
  local texts = collectVisibleTexts(Panel._GetState())
  check(findTextIndex(texts, "Band Tie-Break") == nil,
    "Non-tieBreak proof does not render Band Tie-Break")
end

if failed == 0 then
  print(("about_even_tiebreak_proof_spec: %d check(s), 0 failed"):format(checks))
  print("about_even_tiebreak_proof_spec: ok")
else
  io.stderr:write(("about_even_tiebreak_proof_spec: %d failure(s) out of %d check(s)\n"):format(failed, checks))
  os.exit(1)
end
