-- MightiePack / Models / PlayerTraits — live C_Traits rank reads.
--
-- WHAT IT IS. A thin, pcall-guarded reader over the client's talent tree
-- (C_ClassTalents / C_Traits), kept OUT of the pure models. Models take
-- explicit talent ranks on `spec` (e.g. `spec.efficientStrikesRank`,
-- `spec.furiousPrecisionRank`) and fall back to baked template defaults
-- when no rank arrives. This module is the only place that asks the client
-- for ranks, and it never edits a model — it hands verified ranks back as
-- spec inputs through EnrichSpec.
--
-- WHY C_Traits. Classic GetTalentInfo / GetNumTalentTabs are absent on
-- this client. The traits path is proven live here (config -> treeIDs ->
-- nodes -> node info -> entry -> definition -> spellID, with the rank on
-- the node info).
--
-- RESOLUTION IS BY SPELL ID, NOT NODE ID. Every entry in PT.TRAIT_DEFS is
-- a verified def.spellID-keyed talent. The module scans every node in
-- every tree of the active config in a SINGLE pass per configID, checking
-- activeEntry.entryID first and then any remaining unique entryIDs so
-- multi-entry nodes resolve cleanly.
--
-- PROBE STATUS (in-client C_Traits probe run Dec 31, 2026): every held
-- anchor spellID was captured live. The defs below wire every talent
-- whose model consumes an explicit rank field (including Batch 5 Part A:
-- Mage Arcane Mind 11232, Ice Shards 11207, Ignite 11119; Rogue Dual Wield
-- Specialization 13715, Lethality 14128; Hunter Lightning Reflexes 19168;
-- Shaman Ancestral Knowledge 17485, Mental Dexterity 415140, Mental
-- Quickness 30812, Elemental Fury 16089; Druid Naturalist 17069, Genesis
-- 1223081 [Threat Bear half only], Living Spirit 1309631 [3 ranks, +5%
-- Spirit per rank; owner-measured Jan 1, 2027]).
--
-- Deliberate no-ops (no def, no model branch):
--   - B5-06 (Caster half) Druid Genesis (1223081) on Balance: a uniform
--     periodic factor cancels in the margin (same argument as Shadowform).
--     The Threat Bear periodic half IS wired.
--   - B5-18 Druid Natural Reaction (417051): Tank.lua reads live total
--     dodge via GetDodgeChance(); wiring it anywhere double-counts.
--   - B5-19 Druid Reflection (17106): Healer.lua reads casting regen live
--     via GetManaRegen() and prices Spirit from a measured slope by design.
--
-- Parked (no def, no model change — awaiting design/data):
--   - B5-21 Druid Eclipse (408248): Caster.lua has no per-spell/Wrath
--     share; flat application overstates ~3x. Needs a declared wrathShare.
--   - B5-22 Druid Nature's Reach (16819): hit scope (spells-only vs all
--     attacks) unsettled; the Caster seam is ready once it settles.
--   - B5-23 Rogue Seal Fate (14186): Physical.lua has no combo-point or
--     energy representation, and per-rank values are unsettled.
--   - B5-24 Mage Shatter (11170): no frozen-target state exists in the
--     models; parked per B5-C2 rather than inventing a frozen uptime.
--
-- Hunter Surefooted (19290) stays held on the D-5 sheet check, not on
-- data. B5-07 Priest Shadow Focus (15260): held pending D-5 (owner ruling).
-- The probe also confirmed every talent is a single-entry node
-- whose ranks scale on the one anchor spell — Paladin Reckoning needs
-- no per-rank spell set.
--
-- FAILURE IS NIL, NEVER A GUESS. Any missing API, error, secret value,
-- or node that cannot be matched returns nil, and EnrichSpec leaves that
-- field untouched so the model's baked fallback applies. A live rank 0
-- (node found, unpurchased) is a real read and is returned as 0 —
-- distinct from "not found".
--
-- CACHING. The full single-pass scan result is cached per active configID
-- (including misses as an empty table so repeated calls do not re-scan).
-- PT.InvalidateCache() and TRAIT_CONFIG_UPDATED / PLAYER_TALENT_UPDATE
-- invalidate the cache even when configID stays the same.

local _, pkg = ...

local PT = {}
PT.name = "playerTraits"

if type(pkg) == "table" then
  pkg.Models = pkg.Models or {}
  pkg.Models.PlayerTraits = PT
end

-- Spell ID used when Physical is not loaded yet (kept in sync with
-- Physical.EFFICIENT_STRIKES_SPELL_ID).
local FALLBACK_ES_SPELL_ID = 13732

-- Declarative registry of verified def.spellID-keyed traits ONLY.
PT.TRAIT_DEFS = {
  ROGUE = {
    {
      field = "efficientStrikesRank",
      maxRank = 2,
      spellIDs = { FALLBACK_ES_SPELL_ID },
      nodeField = "efficientStrikesNodeID",
      sourceField = "efficientStrikesSource",
      skipIf = "ssEnergyCost",
    },
    { field = "rogueDwSpecRank",      maxRank = 2, spellIDs = { 13715 } },
    { field = "lethalityRank",        maxRank = 2, spellIDs = { 14128 } },
  },
  WARRIOR = {
    { field = "dwSpecRank",           maxRank = 5, spellIDs = { 23584 } },
    { field = "impaleRank",           maxRank = 2, spellIDs = { 16493 } },
    { field = "furiousPrecisionRank", maxRank = 3, spellIDs = { 1323963 } },
    { field = "bastionRank",          maxRank = 5, spellIDs = { 16538 } },
    { field = "defianceRank",         maxRank = 3, spellIDs = { 12792, 12303, 12788, 12789 } },
  },
  PALADIN = {
    { field = "cotlRank",             maxRank = 5, spellIDs = { 1311084 } },
    { field = "illuminationRank",     maxRank = 5, spellIDs = { 20210 } },
    { field = "shieldswornRank",      maxRank = 1, spellIDs = { 1328544 } },
    { field = "reckoningRank",        maxRank = 5, spellIDs = { 20177 } },
    { field = "ironCreedRank",        maxRank = 5, spellIDs = { 1311034 } },
    { field = "paladinPrecisionRank", maxRank = 3, spellIDs = { 20189 } },
  },
  DRUID = {
    { field = "thickHideRank",        maxRank = 3, spellIDs = { 16929 } },
    { field = "hotwRank",             maxRank = 5, spellIDs = { 17003 } },
    { field = "predatoryStrikesRank", maxRank = 3, spellIDs = { 16972 } },
    { field = "moonkinFormRank",      maxRank = 1, spellIDs = { 24858 } },
    { field = "naturalistRank",       maxRank = 5, spellIDs = { 17069 } },
    { field = "genesisRank",          maxRank = 5, spellIDs = { 1223081 } },
    { field = "livingSpiritRank",     maxRank = 3, spellIDs = { 1309631 } },
  },
  MAGE = {
    { field = "magePrecisionRank",    maxRank = 3, spellIDs = { 29438 } },
    { field = "arcaneMindRank",       maxRank = 5, spellIDs = { 11232 } },
    { field = "iceShardsRank",        maxRank = 5, spellIDs = { 11207 } },
    { field = "igniteRank",           maxRank = 5, spellIDs = { 11119 } },
  },
  WARLOCK = {
    { field = "suppressionRank",      maxRank = 5, spellIDs = { 18174 } },
    { field = "ruinRank",             maxRank = 1, spellIDs = { 17959 } },
    { field = "shadowMasteryRank",    maxRank = 5, spellIDs = { 18271 } },
    { field = "demonicKnowledgeRank", maxRank = 3, spellIDs = { 412732 } },
  },
  SHAMAN = {
    { field = "tidalFocusRank",          maxRank = 5, spellIDs = { 16179 } },
    { field = "maelstromWeaponRank",     maxRank = 5, spellIDs = { 408498 } },
    { field = "waterShieldRank",         maxRank = 1, spellIDs = { 408510 } },
    { field = "elementalDevastationRank", maxRank = 3, spellIDs = { 30160 } },
    { field = "ancestralKnowledgeRank",   maxRank = 5, spellIDs = { 17485 } },
    { field = "mentalDexterityRank",      maxRank = 3, spellIDs = { 415140 } },
    { field = "mentalQuicknessRank",      maxRank = 2, spellIDs = { 30812 } },
    { field = "elementalFuryRank",        maxRank = 1, spellIDs = { 16089 } },
  },
  PRIEST = {
    { field = "divineAegisRank",      maxRank = 3, spellIDs = { 431622 } },
    { field = "shadowformRank",       maxRank = 1, spellIDs = { 15473 } },
    { field = "spiritualGuidanceRank", maxRank = 5, spellIDs = { 14901 } },
  },
  HUNTER = {
    { field = "carefulAimRank",        maxRank = 5, spellIDs = { 1223984 } },
    { field = "mortalShotsRank",       maxRank = 5, spellIDs = { 19485 } },
    { field = "predatorsEdgeRank",     maxRank = 5, spellIDs = { 1310627 } },
    { field = "loneWolfRank",          maxRank = 1, spellIDs = { 415370 } },
    { field = "lightningReflexesRank", maxRank = 5, spellIDs = { 19168 } },
  },
}

local function efficientStrikesSpellID()
  if type(pkg) == "table" and type(pkg.Models) == "table" then
    local P = pkg.Models.Physical
    if type(P) == "table" and type(P.EFFICIENT_STRIKES_SPELL_ID) == "number" then
      return P.EFFICIENT_STRIKES_SPELL_ID
    end
  end
  return FALLBACK_ES_SPELL_ID
end

local function isSecret(v)
  local f = rawget(_G, "issecretvalue")
  if type(f) ~= "function" then return false end
  local ok, r = pcall(f, v)
  return ok and r == true
end

local function numVal(v)
  if type(v) ~= "number" or isSecret(v) then return nil end
  return v
end

local function call(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, res = pcall(fn, ...)
  if ok then return res end
  return nil
end

-- Build a spellID -> { def, ... } lookup table for the single-pass scan.
-- Honors a load-time override of Physical.EFFICIENT_STRIKES_SPELL_ID for
-- Rogue's efficientStrikesRank.
local function buildSpellLookup()
  local map = {}
  local esOverride = efficientStrikesSpellID()
  for _, defs in pairs(PT.TRAIT_DEFS) do
    for _, def in ipairs(defs) do
      local ids = def.spellIDs
      if def.field == "efficientStrikesRank" and esOverride ~= FALLBACK_ES_SPELL_ID then
        ids = { esOverride }
      end
      if type(ids) == "table" then
        for _, sid in ipairs(ids) do
          if type(sid) == "number" then
            local bucket = map[sid]
            if bucket == nil then
              bucket = {}
              map[sid] = bucket
            end
            bucket[#bucket + 1] = def
          end
        end
      end
    end
  end
  return map
end

local _cacheConfigID = nil
local _cacheByField = nil
local _cacheScanState = nil
local _cacheUnreadable = nil

--- Forget the cached scan (e.g. after a talent change the caller can
--- observe). The next read re-scans under the then-active config.
function PT.InvalidateCache()
  _cacheConfigID = nil
  _cacheByField = nil
  _cacheScanState = nil
  _cacheUnreadable = nil
end

--- Return the scan state from the most recent scanConfig call
--- ("ok" | "api_unavailable" | "config_unavailable" | "error" | nil).
function PT.ScanState()
  return _cacheScanState
end

local function rankVal(v)
  if isSecret(v) then return nil end
  if type(v) == "number" then
    if v ~= v or v == math.huge or v == -math.huge then return nil end
    return v
  end
  if type(v) == "string" then
    local n = tonumber(v)
    if type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge then
      return n
    end
  end
  return nil
end

local function extractRank(ninfo, maxRank)
  local r = rankVal(ninfo.ranksPurchased)
    or rankVal(ninfo.currentRank)
    or rankVal(ninfo.activeRank)
  if r == nil then return nil end
  r = math.floor(r)
  if r < 0 then r = 0 elseif r > maxRank then r = maxRank end
  return r
end

local function recordMatch(byField, def, rank, nodeID, isActive)
  local prev = byField[def.field]
  if prev == nil
    or rank > prev.rank
    or (rank == prev.rank and isActive and not prev.isActive) then
    byField[def.field] = { rank = rank, nodeID = nodeID, isActive = isActive }
  end
end

-- Single-pass scan over the active C_Traits config, cached per configID.
-- Returns `byField, scanState, unreadable`:
--   byField    = `{ [field] = { rank, nodeID, isActive } }` or nil
--   scanState  = "ok" | "api_unavailable" | "config_unavailable" | "error"
--   unreadable = `{ [field] = true }` (nodes matched by spellID whose rank
--                fields were all missing or secret — NEVER fabricated as 0)
local function scanConfig()
  local ok, result, state, unreadable = pcall(function()
    local C_ClassTalents = rawget(_G, "C_ClassTalents")
    local C_Traits = rawget(_G, "C_Traits")
    if type(C_ClassTalents) ~= "table" or type(C_ClassTalents.GetActiveConfigID) ~= "function" then
      return nil, "api_unavailable", nil
    end
    if type(C_Traits) ~= "table" or type(C_Traits.GetConfigInfo) ~= "function"
      or type(C_Traits.GetTreeNodes) ~= "function"
      or type(C_Traits.GetNodeInfo) ~= "function"
      or type(C_Traits.GetEntryInfo) ~= "function"
      or type(C_Traits.GetDefinitionInfo) ~= "function" then
      return nil, "api_unavailable", nil
    end
    local configID = numVal(call(C_ClassTalents.GetActiveConfigID))
    if configID == nil then return nil, "config_unavailable", nil end
    if configID == _cacheConfigID and _cacheByField ~= nil then
      return _cacheByField, _cacheScanState or "ok", _cacheUnreadable
    end
    local info = call(C_Traits.GetConfigInfo, configID)
    if type(info) ~= "table" or isSecret(info) or type(info.treeIDs) ~= "table" then
      return nil, "config_unavailable", nil
    end

    local spellMap = buildSpellLookup()
    local byField = {}
    local secretOrUnreadable = {}

    for _, treeID in ipairs(info.treeIDs) do
      local tree = numVal(treeID)
      if tree ~= nil then
        local nodes = call(C_Traits.GetTreeNodes, tree)
        if type(nodes) == "table" and not isSecret(nodes) then
          for _, nid in ipairs(nodes) do
            local nodeID = numVal(nid)
            if nodeID ~= nil then
              local ninfo = call(C_Traits.GetNodeInfo, configID, nodeID)
              if type(ninfo) == "table" and not isSecret(ninfo) then
                -- Check activeEntry.entryID first, then remaining unique entryIDs.
                local seenEntry = {}
                local orderedEntries = {}
                if type(ninfo.activeEntry) == "table" then
                  local activeEID = numVal(ninfo.activeEntry.entryID)
                  if activeEID ~= nil and not seenEntry[activeEID] then
                    seenEntry[activeEID] = true
                    orderedEntries[#orderedEntries + 1] = { id = activeEID, isActive = true }
                  end
                end
                if type(ninfo.entryIDs) == "table" and not isSecret(ninfo.entryIDs) then
                  for _, rawEID in ipairs(ninfo.entryIDs) do
                    local eid = numVal(rawEID)
                    if eid ~= nil and not seenEntry[eid] then
                      seenEntry[eid] = true
                      orderedEntries[#orderedEntries + 1] = { id = eid, isActive = false }
                    end
                  end
                end

                for _, entryRef in ipairs(orderedEntries) do
                  local entry = call(C_Traits.GetEntryInfo, configID, entryRef.id)
                  local definitionID = type(entry) == "table" and not isSecret(entry)
                    and numVal(entry.definitionID) or nil
                  if definitionID ~= nil then
                    local defInfo = call(C_Traits.GetDefinitionInfo, definitionID)
                    local sid = type(defInfo) == "table" and not isSecret(defInfo)
                      and numVal(defInfo.spellID) or nil
                    local defs = sid ~= nil and spellMap[sid] or nil
                    if defs ~= nil then
                      for _, def in ipairs(defs) do
                        local r = extractRank(ninfo, def.maxRank)
                        if r ~= nil then
                          recordMatch(byField, def, r, nodeID, entryRef.isActive)
                        else
                          secretOrUnreadable[def.field] = true
                        end
                      end
                    end
                  end
                end
              end
            end
          end
        end
      end
    end

    -- Cache the full scan result (including empty misses) so repeated calls
    -- under the same configID do not re-scan GetTreeNodes.
    _cacheConfigID = configID
    _cacheByField = byField
    _cacheScanState = "ok"
    _cacheUnreadable = secretOrUnreadable
    return byField, "ok", secretOrUnreadable
  end)
  if not ok then
    _cacheScanState = "error"
    return nil, "error", nil
  end
  if result == nil then
    _cacheScanState = state or "error"
    return nil, _cacheScanState, nil
  end
  return result, state or "ok", unreadable
end

--- Read the Efficient Strikes rank from the active C_Traits config.
--- Returns rank (integer 0..2) and nodeID when the node is found, or
--- nil, nil when the read is unavailable, fails, or finds no node
--- carrying the spell ID. Never raises.
function PT.ReadEfficientStrikes()
  local byField = scanConfig()
  if type(byField) ~= "table" then return nil, nil end
  local rec = byField.efficientStrikesRank
  if type(rec) ~= "table" then return nil, nil end
  return rec.rank, rec.nodeID
end

--- Read all verified spellID-keyed traits for `classToken`.
--- Returns a shallow table `{ [field] = rank }` containing only traits
--- matched in the scan, or nil when the API is unavailable/errors or the
--- class has no registered definitions. Never raises.
function PT.ReadTraits(classToken)
  if type(classToken) ~= "string" then return nil end
  local defs = PT.TRAIT_DEFS[classToken]
  if type(defs) ~= "table" or #defs == 0 then return nil end
  local byField = scanConfig()
  if type(byField) ~= "table" then return nil end
  local out = {}
  for _, def in ipairs(defs) do
    local rec = byField[def.field]
    if type(rec) == "table" then
      out[def.field] = rec.rank
    end
  end
  return out
end

--- Return a shallow copy of `spec` enriched with any missing live trait
--- ranks for `spec.class`. Explicit numeric inputs (and `def.skipIf`, e.g.
--- `ssEnergyCost`) always win. On any failure or unknown class, the copy
--- is returned unchanged so model fallbacks apply. Caller's spec table is
--- never mutated.
function PT.EnrichSpec(spec)
  if type(spec) ~= "table" then return spec end
  local copy = {}
  for k, v in pairs(spec) do copy[k] = v end
  local defs = PT.TRAIT_DEFS[copy.class]
  if type(defs) ~= "table" or #defs == 0 then return copy end

  local explicit = {}
  local needScan = false
  for _, def in ipairs(defs) do
    local skipped = def.skipIf ~= nil and type(copy[def.skipIf]) == "number"
    if skipped or type(copy[def.field]) == "number" then
      explicit[def.field] = true
    else
      needScan = true
    end
  end
  if not needScan then
    copy._traitMeta = {
      state = "explicit",
      scanned = {},
      explicit = explicit,
      missing = {},
      rankZero = {},
      unreadable = {},
    }
    return copy
  end

  local ok, byField, scanState, unreadableMap = pcall(scanConfig)
  if not ok or type(byField) ~= "table" then
    local missing = {}
    for _, def in ipairs(defs) do
      if not explicit[def.field] then
        missing[def.field] = true
      end
    end
    copy._traitMeta = {
      state = (ok and type(scanState) == "string") and scanState or "error",
      scanned = {},
      explicit = explicit,
      missing = missing,
      rankZero = {},
      unreadable = {},
    }
    return copy
  end

  local scanned = {}
  local missing = {}
  local rankZero = {}
  local unreadable = {}
  for _, def in ipairs(defs) do
    local field = def.field
    if not explicit[field] then
      local rec = byField[field]
      if type(rec) == "table" then
        copy[field] = rec.rank
        scanned[field] = true
        if rec.rank == 0 then rankZero[field] = true end
        if def.nodeField ~= nil then copy[def.nodeField] = rec.nodeID end
        if def.sourceField ~= nil then copy[def.sourceField] = "live" end
      else
        missing[field] = true
        if type(unreadableMap) == "table" and unreadableMap[field] == true then
          unreadable[field] = true
        end
      end
    end
  end
  copy._traitMeta = {
    state = scanState or "ok",
    scanned = scanned,
    explicit = explicit,
    missing = missing,
    rankZero = rankZero,
    unreadable = unreadable,
  }
  return copy
end

-- Invalidate cached ranks on talent/trait updates even when configID stays the same.
if type(pkg) == "table" and type(pkg.WatchEvents) == "function" then
  pkg.WatchEvents({
    events = { "TRAIT_CONFIG_UPDATED", "PLAYER_TALENT_UPDATE" },
    onEvent = function()
      PT.InvalidateCache()
    end,
  })
end

return PT
