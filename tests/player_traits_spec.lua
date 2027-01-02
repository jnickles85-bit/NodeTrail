-- player_traits_spec.lua — live Efficient Strikes rank read (C_Traits).
-- Lane: MightiePack/Modules/Models/PlayerTraits.lua, feeding
-- Physical.lua's pure spec.efficientStrikesRank input.
--
-- Pins:
--   1. Generic resolution by SPELL ID (13732), not a hard-coded node id:
--      the fake tree carries decoy nodes and the target at node 105741
--      (the id installed ForeverMyBis/Polestar data reports), found
--      through activeEntry.entryID and through entryIDs[1].
--   2. Rank from ranksPurchased, falling back to currentRank/activeRank;
--      a live rank 0 is returned as 0 (distinct from "not found" = nil).
--   3. Failure is nil, never a guess: no APIs, no config, no matching
--      node, or a raising GetNodeInfo all return nil.
--   4. EnrichSpec enriches a COPY (caller spec unmutated), only for
--      ROGUE specs without an explicit rank/cost input.
--   5. Per-config caching: same configID does not re-scan; a new
--      configID re-reads.
--   6. Integration: an EnrichSpec'd rogue spec prices the canonical
--      probe at the rank-1 margin with provenance source = "rank".
--   7. Physical.lua purity: no C_Traits / GetTalentInfo calls inside it.
--
-- Run from the repo root: lua5.1 tests/player_traits_spec.lua

local here = (arg and arg[0] or "tests/player_traits_spec.lua"):match("^(.*)[/\\][^/\\]*$") or "."
local root = here:gsub("[/\\]tests$", "")
if root == "tests" then root = "." end
local physicalPath = root .. "/MightiePack/Modules/Models/Physical.lua"
local traitsPath = root .. "/MightiePack/Modules/Models/PlayerTraits.lua"

local failed, checks = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

local pkg = { Models = {} }
local watchedSpecs = {}
pkg.WatchEvents = function(spec)
  watchedSpecs[#watchedSpecs + 1] = spec
end
_G.MightiePack = pkg
local P = assert(loadfile(physicalPath))("MightiePack", pkg)
local watchedBeforePT = #watchedSpecs
local PT = assert(loadfile(traitsPath))("MightiePack", pkg)
local ptWatchSpec = watchedSpecs[watchedBeforePT + 1]
check(type(P) == "table" and type(PT) == "table", "setup: Physical + PlayerTraits load")
check(pkg.Models.PlayerTraits == PT, "setup: PlayerTraits registered on pkg.Models")

-- Fake client: config 42, trees 9001/9002. Node 105741 carries spell
-- 13732 (Efficient Strikes); node 111 is a decoy carrying spell 9999.
-- `state` is mutated between cases; PT.InvalidateCache() + a fresh
-- configID is used where the cache would otherwise mask the change.
local state = { configID = 42, targetRank = 1, targetVia = "activeEntry", raiseNodeInfo = false, treeNodesCalls = 0 }
local function installFake()
  state.treeNodesCalls = 0
  _G.C_ClassTalents = {
    GetActiveConfigID = function() return state.configID end,
  }
  _G.C_Traits = {
    GetConfigInfo = function(cfg)
      if cfg ~= state.configID then return nil end
      return { treeIDs = { 9001, 9002 } }
    end,
    GetTreeNodes = function(treeID)
      state.treeNodesCalls = state.treeNodesCalls + 1
      if treeID == 9001 then return { 111, 105741 } end
      if treeID == 9002 then return { 222 } end
      return {}
    end,
    GetNodeInfo = function(cfg, nid)
      if state.raiseNodeInfo then error("boom") end
      if nid == 111 then
        return { activeEntry = { entryID = 501 }, ranksPurchased = 2, entryIDs = { 501 } }
      end
      if nid == 105741 then
        local info = { entryIDs = { 502 } }
        if state.targetVia == "activeEntry" then info.activeEntry = { entryID = 502 } end
        if state.targetRank ~= nil then info.ranksPurchased = state.targetRank end
        if state.targetVia == "currentRank" then info.currentRank = 2 end
        return info
      end
      return { entryIDs = { 503 }, ranksPurchased = 0 }
    end,
    GetEntryInfo = function(cfg, entryID)
      if entryID == 501 then return { definitionID = 601 } end
      if entryID == 502 then return { definitionID = 602 } end
      return { definitionID = 603 }
    end,
    GetDefinitionInfo = function(defID)
      if defID == 601 then return { spellID = 9999 } end
      if defID == 602 then return { spellID = 13732 } end
      return { spellID = 8888 }
    end,
  }
end
local function clearFake()
  _G.C_ClassTalents = nil
  _G.C_Traits = nil
end

do
  installFake(); PT.InvalidateCache()
  local rank, nid = PT.ReadEfficientStrikes()
  check(rank == 1 and nid == 105741,
    "1. finds Efficient Strikes by spell 13732 at node 105741, rank 1 (got " .. tostring(rank) .. "/" .. tostring(nid) .. ")")
  -- Cached: a second read under the same config does not re-scan.
  local callsAfterFirst = state.treeNodesCalls
  local rank2 = PT.ReadEfficientStrikes()
  check(rank2 == 1 and state.treeNodesCalls == callsAfterFirst,
    "5. same configID is cached, no re-scan (calls " .. tostring(callsAfterFirst) .. " -> " .. tostring(state.treeNodesCalls) .. ")")
end

do
  installFake(); state.targetVia = "entryIDs"; state.targetRank = 0; PT.InvalidateCache()
  local rank, nid = PT.ReadEfficientStrikes()
  check(rank == 0 and nid == 105741,
    "1/2. entryIDs path, live rank 0 returned as 0 not nil (got " .. tostring(rank) .. "/" .. tostring(nid) .. ")")
end

do
  installFake(); state.targetVia = "currentRank"; state.targetRank = nil; PT.InvalidateCache()
  local rank = PT.ReadEfficientStrikes()
  check(rank == 2, "2. falls back to currentRank when ranksPurchased is absent (got " .. tostring(rank) .. ")")
end

do
  -- No matching node anywhere: remove the target by pointing its
  -- definition at a different spell.
  installFake(); state.targetVia = "entryIDs"; state.targetRank = 1; PT.InvalidateCache()
  local orig = _G.C_Traits.GetDefinitionInfo
  _G.C_Traits.GetDefinitionInfo = function(defID)
    if defID == 602 then return { spellID = 7777 } end
    return orig(defID)
  end
  local rank, nid = PT.ReadEfficientStrikes()
  check(rank == nil and nid == nil, "3. no node carrying spell 13732 -> nil, nil (got " .. tostring(rank) .. ")")
end

do
  clearFake()
  check(PT.ReadEfficientStrikes() == nil, "3. no C_ClassTalents/C_Traits -> nil")
  installFake(); _G.C_Traits = nil
  check(PT.ReadEfficientStrikes() == nil, "3. C_Traits missing -> nil")
  installFake(); state.configID = nil
  check(PT.ReadEfficientStrikes() == nil, "3. no active config -> nil")
  state.configID = 42; state.raiseNodeInfo = true; PT.InvalidateCache()
  check(PT.ReadEfficientStrikes() == nil, "3. raising GetNodeInfo -> nil (pcall-guarded)")
  state.raiseNodeInfo = false
end

do
  -- Config change invalidates the cache.
  installFake(); state.configID = 42; state.targetRank = 1; PT.InvalidateCache()
  check(PT.ReadEfficientStrikes() == 1, "5. config 42 reads rank 1")
  state.configID = 43
  _G.C_ClassTalents.GetActiveConfigID = function() return 43 end
  _G.C_Traits.GetConfigInfo = function(cfg) return { treeIDs = { 9001 } } end
  state.targetRank = 2
  check(PT.ReadEfficientStrikes() == 2, "5. new configID re-reads (rank 2)")
end

do
  installFake(); state.targetRank = 1; state.targetVia = "activeEntry"; PT.InvalidateCache()
  local orig = { class = "ROGUE", weightsKey = "combat", context = "leveling", level = 60 }
  local enriched = PT.EnrichSpec(orig)
  check(enriched ~= orig and enriched.efficientStrikesRank == 1
      and enriched.efficientStrikesNodeID == 105741
      and enriched.efficientStrikesSource == "live",
    "4. EnrichSpec adds live rank 1 / node 105741 / source live to a copy")
  check(orig.efficientStrikesRank == nil, "4. caller's spec is not mutated")
  local warrior = PT.EnrichSpec({ class = "WARRIOR", weightsKey = "arms" })
  check(warrior.efficientStrikesRank == nil, "4. non-ROGUE spec left unchanged")
  local explicit = PT.EnrichSpec({ class = "ROGUE", efficientStrikesRank = 0 })
  check(explicit.efficientStrikesRank == 0 and explicit.efficientStrikesSource == nil,
    "4. explicit rank input wins, read not consulted")
  local costSpec = PT.EnrichSpec({ class = "ROGUE", ssEnergyCost = 44 })
  check(costSpec.ssEnergyCost == 44 and costSpec.efficientStrikesRank == nil,
    "4. explicit ssEnergyCost input wins")
  clearFake()
  local noApi = PT.EnrichSpec({ class = "ROGUE", weightsKey = "combat" })
  check(noApi.efficientStrikesRank == nil, "4. read failure leaves spec for Physical's fallback")
  check(PT.EnrichSpec(nil) == nil and PT.EnrichSpec("x") == "x", "4. non-table spec passes through")
end

do
  -- Integration: enriched rank 1 prices the canonical probe like rank 1.
  installFake(); state.targetRank = 1; state.targetVia = "activeEntry"; PT.InvalidateCache()
  local rogBase = { mhDps = 35, mhSpeed = 1.8, is2H = false, isDagger = true, hasOH = true, ohDps = 20, ohSpeed = 1.5, activeDW = true }
  local rogCand = { mhDps = 35, mhSpeed = 2.6, is2H = false, isDagger = true, hasOH = true, ohDps = 20, ohSpeed = 1.5, activeDW = true }
  local spec = PT.EnrichSpec({ class = "ROGUE", weightsKey = "combat", context = "leveling", level = 60 })
  local sc = P.prepareScorer(spec,
    { level = 60, physical = { attackPower = 200, weaponDps = 35, weaponSpeed = 1.8, crit = 12, hit = 5, expertise = 6.5, haste = 0, level = 60, ohWeaponDps = 20, ohWeaponSpeed = 1.5 } },
    { unmeasured = true, modeledWeapon = true, crossConfig = true, baseWeaponCfg = rogBase })
  local r = sc and sc.evaluateDelta({ _weaponCfg = rogCand })
  check(type(r) == "table" and math.abs(r.margin - 0.034574) <= 1e-4
      and sc.instantStrike.source == "rank" and sc.instantStrike.efficientStrikesRank == 1
      and sc.instantStrike.regenCandidate == true,
    "6. live rank 1 enriches into Physical at +3.457% with rank provenance")
end

do
  local src = assert(io.open(physicalPath, "rb")):read("*a")
  check(src:find('rawget(_G, "C_Traits")', 1, true) == nil
      and src:find("GetNodeInfo", 1, true) == nil
      and src:find("GetTalentInfo", 1, true) == nil
      and src:find("GetNumTalentTabs", 1, true) == nil,
    "7. Physical.lua stays pure: no C_Traits / classic talent calls inside the model")
end

do
  -- F-06: WatchEvents registers TRAIT_CONFIG_UPDATED and PLAYER_TALENT_UPDATE
  -- and invalidates cached rank even when configID stays the same.
  local w = ptWatchSpec
  local hasTraitCfg, hasTalentUpd = false, false
  if type(w) == "table" and type(w.events) == "table" then
    for _, ev in ipairs(w.events) do
      if ev == "TRAIT_CONFIG_UPDATED" then hasTraitCfg = true end
      if ev == "PLAYER_TALENT_UPDATE" then hasTalentUpd = true end
    end
  end
  check(hasTraitCfg and hasTalentUpd and type(w) == "table" and type(w.onEvent) == "function",
    "8. WatchEvents registers TRAIT_CONFIG_UPDATED and PLAYER_TALENT_UPDATE")
  installFake(); state.configID = 42; state.targetVia = "activeEntry"; state.targetRank = 1
  PT.InvalidateCache()
  check(PT.ReadEfficientStrikes() == 1, "8. initial read caches rank 1 on config 42")
  state.targetRank = 2
  check(PT.ReadEfficientStrikes() == 1, "8. before event, same configID returns cached rank 1")
  w.onEvent(nil, "TRAIT_CONFIG_UPDATED", 42)
  check(PT.ReadEfficientStrikes() == 2, "8. TRAIT_CONFIG_UPDATED invalidates cache on same configID")
  state.targetRank = 0
  check(PT.ReadEfficientStrikes() == 2, "8. before second event, same configID returns cached rank 2")
  w.onEvent(nil, "PLAYER_TALENT_UPDATE")
  check(PT.ReadEfficientStrikes() == 0, "8. PLAYER_TALENT_UPDATE invalidates cache on same configID")
end

do
  -- 9. Multi-class PT.TRAIT_DEFS integrity: 9 classes, verified numeric spellIDs,
  --    zero #... trait keys, valid maxRank in {1,2,3,5}.
  local classCount = 0
  local totalDefs = 0
  local badKey, badRank, badSpell = false, false, false
  for cls, defs in pairs(PT.TRAIT_DEFS) do
    classCount = classCount + 1
    for _, def in ipairs(defs) do
      totalDefs = totalDefs + 1
      if type(def.field) ~= "string" or def.field:find("#", 1, true) ~= nil then
        badKey = true
      end
      if def.maxRank ~= 1 and def.maxRank ~= 2 and def.maxRank ~= 3 and def.maxRank ~= 5 then
        badRank = true
      end
      if type(def.spellIDs) ~= "table" or #def.spellIDs == 0 then
        badSpell = true
      else
        for _, sid in ipairs(def.spellIDs) do
          if type(sid) ~= "number" or sid <= 0 then badSpell = true end
        end
      end
    end
  end
  check(classCount == 9 and totalDefs == 45 and not badKey and not badRank and not badSpell,
    "9. PT.TRAIT_DEFS covers 9 classes / 45 spellID-keyed traits with zero # keys (classes="
      .. tostring(classCount) .. ", defs=" .. tostring(totalDefs) .. ")")
end

do
  -- 9b. The seven probe-wired defs pinned exactly (field -> spellID ->
  --     maxRank), plus an EnrichSpec round trip for PRIEST and HUNTER on a
  --     mocked config: purchased rank read, unpurchased node returns rank 0
  --     (not nil), missing node stays nil, explicit input left untouched.
  local expect = {
    PRIEST = {
      divineAegisRank = { 431622, 3 },
      shadowformRank = { 15473, 1 },
      spiritualGuidanceRank = { 14901, 5 },
    },
    HUNTER = {
      carefulAimRank = { 1223984, 5 },
      mortalShotsRank = { 19485, 5 },
      predatorsEdgeRank = { 1310627, 5 },
      loneWolfRank = { 415370, 1 },
    },
  }
  local pinBad = {}
  for cls, fields in pairs(expect) do
    local byField = {}
    for _, def in ipairs(PT.TRAIT_DEFS[cls] or {}) do byField[def.field] = def end
    for field, want in pairs(fields) do
      local def = byField[field]
      if not def or def.maxRank ~= want[2] or #def.spellIDs ~= 1 or def.spellIDs[1] ~= want[1] then
        pinBad[#pinBad + 1] = cls .. "." .. field
      end
    end
  end
  check(#pinBad == 0,
    "9b. probe-wired defs pinned exactly (bad: " .. table.concat(pinBad, ", ") .. ")")

  _G.C_ClassTalents = { GetActiveConfigID = function() return 77 end }
  _G.C_Traits = {
    GetConfigInfo = function(cfg) return cfg == 77 and { treeIDs = { 1 } } or nil end,
    GetTreeNodes = function() return { 11, 12, 13, 14, 15 } end,
    GetNodeInfo = function(_, nid)
      local ranks = { [11] = 2, [12] = 0, [13] = 4, [14] = 5, [15] = 1 }
      if ranks[nid] == nil then return nil end
      return { activeEntry = { entryID = 100 + nid }, entryIDs = { 100 + nid },
        ranksPurchased = ranks[nid] }
    end,
    GetEntryInfo = function(_, eid) return { definitionID = eid + 100 } end,
    GetDefinitionInfo = function(did)
      local map = {
        [211] = 431622, -- Divine Aegis, purchased rank 2
        [212] = 15473,  -- Shadowform, node present, rank 0
        [213] = 1223984, -- Careful Aim, rank 4
        [214] = 1310627, -- Predator's Edge, rank 5
        [215] = 415370, -- Lone Wolf, rank 1
        -- Spiritual Guidance (14901) and Mortal Shots (19485): no node.
      }
      return { spellID = map[did] }
    end,
  }
  PT.InvalidateCache()
  local priestIn = { class = "PRIEST", divineAegisRank = 3 }
  local priest = PT.EnrichSpec(priestIn)
  check(priest.divineAegisRank == 3 and priest.shadowformRank == 0
      and priest.spiritualGuidanceRank == nil and priestIn.shadowformRank == nil,
    "9b. PRIEST EnrichSpec: explicit 3 kept over scanned 2, unpurchased Shadowform = 0, missing Guidance nil, caller unmutated")
  local hunter = PT.EnrichSpec({ class = "HUNTER" })
  check(hunter.carefulAimRank == 4 and hunter.predatorsEdgeRank == 5
      and hunter.loneWolfRank == 1 and hunter.mortalShotsRank == nil,
    "9b. HUNTER EnrichSpec: scanned ranks filled, missing Mortal Shots nil")
  clearFake()
end

do
  -- 10. Multi-entry node scan, maxRank clamping (1/2/3/5), Defiance multi-rank
  --     spell IDs, single-pass cache (including misses), and PT.ReadTraits.
  local treeNodesCalls = 0
  _G.C_ClassTalents = { GetActiveConfigID = function() return 99 end }
  _G.C_Traits = {
    GetConfigInfo = function(cfg) return cfg == 99 and { treeIDs = { 1 } } or nil end,
    GetTreeNodes = function()
      treeNodesCalls = treeNodesCalls + 1
      return { 1, 2, 3, 4, 5, 6 }
    end,
    GetNodeInfo = function(_, nid)
      if nid == 1 then
        -- Multi-entry: activeEntry is unrelated decoy (999), entryIDs[2] is
        -- Paladin Shieldsworn (1328544, maxRank=1) with raw rank 4 -> clamped to 1.
        return { activeEntry = { entryID = 101 }, entryIDs = { 101, 102 }, ranksPurchased = 4 }
      elseif nid == 2 then
        -- Defiance rank 2 via alternate spell ID 12788 (in {12792,12303,12788,12789}).
        return { activeEntry = { entryID = 103 }, entryIDs = { 103 }, ranksPurchased = 2 }
      elseif nid == 3 then
        -- Defiance lower rank 1 via 12792: highest rank (2) must win.
        return { activeEntry = { entryID = 104 }, entryIDs = { 104 }, ranksPurchased = 1 }
      elseif nid == 4 then
        -- Warrior Furious Precision (1323963, maxRank=3) with rank 5 -> clamped to 3.
        return { activeEntry = { entryID = 105 }, entryIDs = { 105 }, currentRank = 5 }
      elseif nid == 5 then
        -- Warrior DW Spec (23584, maxRank=5) rank 0 (live unpurchased).
        return { activeEntry = { entryID = 106 }, entryIDs = { 106 }, activeRank = 0 }
      elseif nid == 6 then
        -- Mage Precision (29438, maxRank=3) negative raw rank -> clamped to 0.
        return { activeEntry = { entryID = 107 }, entryIDs = { 107 }, ranksPurchased = -2 }
      end
      return nil
    end,
    GetEntryInfo = function(_, eid)
      local map = { [101] = 201, [102] = 202, [103] = 203, [104] = 204, [105] = 205, [106] = 206, [107] = 207 }
      return { definitionID = map[eid] }
    end,
    GetDefinitionInfo = function(did)
      local map = {
        [201] = 999,     -- decoy
        [202] = 1328544, -- Shieldsworn (maxRank 1)
        [203] = 12788,   -- Defiance (alt spellID)
        [204] = 12792,   -- Defiance (lower rank)
        [205] = 1323963, -- Furious Precision (maxRank 3)
        [206] = 23584,   -- DW Spec (maxRank 5)
        [207] = 29438,   -- Mage Precision (maxRank 3)
      }
      return { spellID = map[did] }
    end,
  }
  PT.InvalidateCache()
  local war = PT.ReadTraits("WARRIOR")
  local calls1 = treeNodesCalls
  local pal = PT.ReadTraits("PALADIN")
  local mage = PT.ReadTraits("MAGE")
  local warlock = PT.ReadTraits("WARLOCK")
  check(calls1 == 1 and treeNodesCalls == 1,
    "10. single-pass cache scans GetTreeNodes once across ReadTraits calls (got " .. tostring(treeNodesCalls) .. ")")
  check(type(war) == "table" and war.defianceRank == 2 and war.furiousPrecisionRank == 3
      and war.dwSpecRank == 0 and war.impaleRank == nil,
    "10. WARRIOR ReadTraits: Defiance highest=2, FP clamped=3, DW=0, unmatched omitted")
  check(type(pal) == "table" and pal.shieldswornRank == 1 and pal.cotlRank == nil,
    "10. PALADIN ReadTraits: multi-entry Shieldsworn clamped=1")
  check(type(mage) == "table" and mage.magePrecisionRank == 0,
    "10. MAGE ReadTraits: negative rank clamped=0")
  check(type(warlock) == "table" and next(warlock) == nil,
    "10. WARLOCK ReadTraits: empty table when no matches")
  check(PT.ReadTraits("NOTACLASS") == nil and PT.ReadTraits(nil) == nil,
    "10. ReadTraits returns nil for unregistered class or non-string")
  local warCopy = PT.ReadTraits("WARRIOR")
  warCopy.defianceRank = 99
  check(PT.ReadTraits("WARRIOR").defianceRank == 2,
    "10. ReadTraits returns a shallow copy")

  -- EnrichSpec on WARRIOR preserves explicit field and fills missing ones.
  local wOrig = { class = "WARRIOR", weightsKey = "fury", defianceRank = 0 }
  local wEnr = PT.EnrichSpec(wOrig)
  check(wEnr.defianceRank == 0 and wEnr.furiousPrecisionRank == 3 and wEnr.dwSpecRank == 0
      and wOrig.furiousPrecisionRank == nil,
    "10. EnrichSpec fills missing multi-class traits without mutating caller or overriding explicit inputs")
  -- Miss caching: config 100 with zero matches still caches miss (no re-scan).
  treeNodesCalls = 0
  _G.C_ClassTalents = { GetActiveConfigID = function() return 100 end }
  _G.C_Traits.GetConfigInfo = function() return { treeIDs = { 1 } } end
  _G.C_Traits.GetDefinitionInfo = function() return { spellID = 1 } end
  PT.InvalidateCache()
  local miss1 = PT.ReadTraits("WARRIOR")
  local miss2 = PT.ReadTraits("PALADIN")
  check(type(miss1) == "table" and next(miss1) == nil and type(miss2) == "table"
      and treeNodesCalls == 1,
    "10. empty config scan caches miss across calls (GetTreeNodes calls=" .. tostring(treeNodesCalls) .. ")")
  -- No API -> nil.
  clearFake()
  check(PT.ReadTraits("WARRIOR") == nil, "10. ReadTraits returns nil without C_Traits")
end

do
  -- 11. CasterAuthority, HealerAuthority, and TankAuthority invoke PT.EnrichSpec
  --     and skip it when spec._traitsSnapshot == true.
  local enrichedCalls = 0
  local savedEnrich = PT.EnrichSpec
  PT.EnrichSpec = function(spec)
    enrichedCalls = enrichedCalls + 1
    local copy = {}
    for k, v in pairs(spec) do copy[k] = v end
    return copy
  end

  local CA = assert(loadfile(root .. "/MightiePack/Modules/Models/CasterAuthority.lua"))("MightiePack", pkg)
  local HA = assert(loadfile(root .. "/MightiePack/Modules/Models/HealerAuthority.lua"))("MightiePack", pkg)
  local TA = assert(loadfile(root .. "/MightiePack/Modules/Models/TankAuthority.lua"))("MightiePack", pkg)
  local Caster = assert(loadfile(root .. "/MightiePack/Modules/Models/Caster.lua"))("MightiePack", pkg)
  local Healer = assert(loadfile(root .. "/MightiePack/Modules/Models/Healer.lua"))("MightiePack", pkg)
  local Tank = assert(loadfile(root .. "/MightiePack/Modules/Models/Tank.lua"))("MightiePack", pkg)
  assert(loadfile(root .. "/MightiePack/Modules/Models/Threat.lua"))("MightiePack", pkg)

  local savedVerdict = _G.Verdict
  _G.Verdict = { healingContext = function() return true end, LEGACY_ORDER_DECIDES = false }
  check(type(CA) == "table" and type(HA) == "table" and type(TA) == "table"
      and type(Caster) == "table" and type(Healer) == "table" and type(Tank) == "table",
    "11. authorities and models load")

  local cSpec = { class = "MAGE", weightsKey = "fire", level = 60, context = "leveling" }
  local cTot = { level = 60, caster = { spellPower = 200, crit = 15, hit = 2, haste = 0, level = 60 } }
  enrichedCalls = 0
  CA.decide({ SpellPower = 10 }, {}, cSpec, cTot, "Shoulder")
  check(enrichedCalls == 1, "11. CasterAuthority.decide calls PT.EnrichSpec (got " .. tostring(enrichedCalls) .. ")")
  cSpec._traitsSnapshot = true
  CA.decide({ SpellPower = 10 }, {}, cSpec, cTot, "Shoulder")
  check(enrichedCalls == 1, "11. CasterAuthority.decide skips PT.EnrichSpec when _traitsSnapshot == true")

  local hSpec = { class = "PALADIN", weightsKey = "holy", level = 60, context = "leveling", role = "spell", clientRole = "HEALER" }
  local hTot = { level = 60, pool = 4000, bonusHealing = 300, crit = 20, haste = 0, regenCasting = 0, stats = { Intellect = 200, Spirit = 100 } }
  enrichedCalls = 0
  HA.decide({ Healing = 10 }, {}, hSpec, hTot, "Shoulder")
  check(enrichedCalls == 1, "11. HealerAuthority.decide calls PT.EnrichSpec (got " .. tostring(enrichedCalls) .. ")")
  hSpec._traitsSnapshot = true
  HA.decide({ Healing = 10 }, {}, hSpec, hTot, "Shoulder")
  check(enrichedCalls == 1, "11. HealerAuthority.decide skips PT.EnrichSpec when _traitsSnapshot == true")

  local tSpec = { class = "WARRIOR", weightsKey = "prot", level = 60, context = "dungeon", role = "melee", clientRole = "TANK" }
  local tTot = { level = 60, stats = { Stamina = 300, Armor = 6000, Strength = 200, Agility = 100 },
    tank = { hp = 6000, armor = 6000, dodge = 15, parry = 12, blockChance = 15, blockValue = 80, hpPerStamina = 10, level = 60 } }
  enrichedCalls = 0
  TA.decide({ Stamina = 10 }, {}, tSpec, tTot, "Shoulder")
  check(enrichedCalls == 1, "11. TankAuthority.decide calls PT.EnrichSpec (got " .. tostring(enrichedCalls) .. ")")
  tSpec._traitsSnapshot = true
  TA.decide({ Stamina = 10 }, {}, tSpec, tTot, "Shoulder")
  check(enrichedCalls == 1, "11. TankAuthority.decide skips PT.EnrichSpec when _traitsSnapshot == true")

  PT.EnrichSpec = savedEnrich
  _G.Verdict = savedVerdict
end

do
  -- 12. extractRank nil-vs-zero honesty & _traitMeta states (PR 1 Phase 0).
  installFake(); state.configID = 77; state.targetRank = 0; state.targetVia = "activeEntry"
  local origGetNode = _G.C_Traits.GetNodeInfo
  PT.InvalidateCache()
  local sp0 = PT.EnrichSpec({ class = "ROGUE", weightsKey = "combat", level = 60 })
  check(sp0.efficientStrikesRank == 0
      and type(sp0._traitMeta) == "table"
      and sp0._traitMeta.state == "ok"
      and sp0._traitMeta.scanned.efficientStrikesRank == true
      and sp0._traitMeta.rankZero.efficientStrikesRank == true
      and sp0._traitMeta.missing.efficientStrikesRank ~= true,
    "12. verified rank 0 records scanned=true, rankZero=true, missing=false")

  -- Missing / secret rank fields on a matched node MUST return nil, NEVER 0.
  local fakeSecret = { _secret = true }
  local savedIsSecret = _G.issecretvalue
  _G.issecretvalue = function(v) return v == fakeSecret end
  _G.C_Traits.GetNodeInfo = function(cfg, nid)
    local info = origGetNode(cfg, nid)
    if type(info) == "table" and nid == 105741 then
      return {
        ID = info.ID,
        activeEntry = info.activeEntry,
        entryIDs = info.entryIDs,
        ranksPurchased = fakeSecret,
        currentRank = nil,
        activeRank = nil,
      }
    end
    return info
  end
  PT.InvalidateCache()
  local rNil = PT.ReadEfficientStrikes()
  check(rNil == nil, "12. secret/missing rank fields return nil, not 0 (got " .. tostring(rNil) .. ")")
  local spUn = PT.EnrichSpec({ class = "ROGUE", weightsKey = "combat", level = 60 })
  check(spUn.efficientStrikesRank == nil
      and type(spUn._traitMeta) == "table"
      and spUn._traitMeta.state == "ok"
      and spUn._traitMeta.missing.efficientStrikesRank == true
      and spUn._traitMeta.unreadable.efficientStrikesRank == true
      and spUn._traitMeta.rankZero.efficientStrikesRank ~= true,
    "12. unreadable matched node sets rank=nil, missing=true, unreadable=true")
  _G.issecretvalue = savedIsSecret
  _G.C_Traits.GetNodeInfo = origGetNode

  -- Explicit rank wins without scanning.
  clearFake(); PT.InvalidateCache()
  local spExp = PT.EnrichSpec({ class = "ROGUE", efficientStrikesRank = 0, rogueDwSpecRank = 0, lethalityRank = 0 })
  check(type(spExp._traitMeta) == "table"
      and spExp._traitMeta.state == "explicit"
      and spExp._traitMeta.explicit.efficientStrikesRank == true
      and spExp._traitMeta.missing.efficientStrikesRank ~= true,
    "12. explicit rank 0 sets _traitMeta.state='explicit', no missing flag")

  -- Scan failure states.
  clearFake(); PT.InvalidateCache()
  local spApi = PT.EnrichSpec({ class = "ROGUE", weightsKey = "combat" })
  check(spApi._traitMeta.state == "api_unavailable"
      and spApi._traitMeta.missing.efficientStrikesRank == true
      and PT.ScanState() == "api_unavailable",
    "12. missing C_Traits sets state='api_unavailable' and marks missing")

  installFake(); _G.C_ClassTalents.GetActiveConfigID = function() return nil end
  PT.InvalidateCache()
  local spCfg = PT.EnrichSpec({ class = "ROGUE", weightsKey = "combat" })
  check(spCfg._traitMeta.state == "config_unavailable"
      and spCfg._traitMeta.missing.efficientStrikesRank == true
      and PT.ScanState() == "config_unavailable",
    "12. nil configID sets state='config_unavailable' and marks missing")
end

do
  -- 13. extractRank tolerates numeric string ranks, rejects non-numeric strings,
  --     and DRUID livingSpiritRank (1309631, maxRank=3) honors explicit numeric win.
  local savedCT, savedT = _G.C_ClassTalents, _G.C_Traits
  local liveRanks = { [1] = "2", [2] = "abc" }
  _G.C_ClassTalents = { GetActiveConfigID = function() return 130 end }
  _G.C_Traits = {
    GetConfigInfo = function() return { treeIDs = { 1 } } end,
    GetTreeNodes = function() return { 1, 2 } end,
    GetNodeInfo = function(_, nid)
      return {
        activeEntry = { entryID = 100 + nid },
        entryIDs = { 100 + nid },
        ranksPurchased = liveRanks[nid],
      }
    end,
    GetEntryInfo = function(_, eid) return { definitionID = eid + 100 } end,
    GetDefinitionInfo = function(did)
      if did == 201 then return { spellID = 1309631 } end
      if did == 202 then return { spellID = 17069 } end
      return { spellID = 9999 }
    end,
  }
  PT.InvalidateCache()
  local dr = PT.EnrichSpec({ class = "DRUID", weightsKey = "resto" })
  check(dr.livingSpiritRank == 2 and dr.naturalistRank == nil
      and dr._traitMeta.unreadable.naturalistRank == true,
    "13. string rank '2' parsed for livingSpiritRank; non-numeric 'abc' returns nil/unreadable")
  local drExpIn = { class = "DRUID", weightsKey = "resto", livingSpiritRank = 1 }
  local drExp = PT.EnrichSpec(drExpIn)
  check(drExp.livingSpiritRank == 1 and drExpIn.livingSpiritRank == 1,
    "13. explicit numeric livingSpiritRank=1 wins over live string rank '2'")
  _G.C_ClassTalents, _G.C_Traits = savedCT, savedT
  PT.InvalidateCache()
end

clearFake()
print(string.format("player_traits_spec: %d check(s), %d failed — %s",
  checks, failed, failed == 0 and "ok" or "FAIL"))
os.exit(failed == 0 and 0 or 1)
