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
  check(type(r) == "table" and math.abs(r.margin - 0.04624823) <= 1e-4
      and sc.instantStrike.source == "rank" and sc.instantStrike.efficientStrikesRank == 1
      and sc.instantStrike.regenCandidate == true,
    "6. live rank 1 enriches into Physical at +4.625% with rank provenance")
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

clearFake()
print(string.format("player_traits_spec: %d check(s), %d failed — %s",
  checks, failed, failed == 0 and "ok" or "FAIL"))
os.exit(failed == 0 and 0 or 1)
