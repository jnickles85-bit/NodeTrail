-- MightiePack / Models / PlayerTraits — live C_Traits rank reads.
--
-- WHAT IT IS. A thin, pcall-guarded reader over the client's talent tree
-- (C_ClassTalents / C_Traits), kept OUT of the pure models: Physical.lua
-- prices Sinister Strike's cast cadence from `spec.efficientStrikesRank`
-- (or `spec.ssEnergyCost`) and defaults to a baked fallback when neither
-- arrives. This module is the only place that asks the client for the
-- rank, and it never edits the model — it hands the rank back as spec
-- input through EnrichSpec.
--
-- WHY C_Traits. Classic GetTalentInfo / GetNumTalentTabs are absent on
-- this client. The traits path is proven live here (the exporter read
-- node=rank pairs off the owner's paladin, Dec 17), and installed
-- addons (Polestar, WowSimsExporter) read it the same way this module
-- does: config -> treeIDs -> nodes -> node info -> entry -> definition
-- -> spellID, with the rank on the node info.
--
-- RESOLUTION IS BY SPELL ID, NOT NODE ID. Efficient Strikes is spell
-- 13732. The module scans every node in every tree of the active config
-- and matches the definition's spellID, so a tree renumbering does not
-- silently price the wrong talent. (Installed ForeverMyBis / Polestar
-- talent data places Efficient Strikes at node 105741 in the Combat
-- tree — reported for reference only; nothing here hard-codes it.)
--
-- FAILURE IS NIL, NEVER A GUESS. Any missing API, error, secret value,
-- or node that cannot be matched returns nil, and EnrichSpec leaves the
-- spec untouched so Physical's baked fallback (rank 2) applies and
-- reports source = "fallback". A live rank 0 (node found, unpurchased)
-- is a real read and is returned as 0 — distinct from "not found".
--
-- CACHING. The result is cached per active configID: a config change
-- (spec/build switch) is the invalidation signal, and bag walks that
-- call EnrichSpec per pair do not re-scan the whole tree per pair.

local _, pkg = ...

local PT = {}
PT.name = "playerTraits"

if type(pkg) == "table" then
  pkg.Models = pkg.Models or {}
  pkg.Models.PlayerTraits = PT
end

-- Spell ID used when Physical is not loaded yet (the same constant,
-- kept in sync with Physical.EFFICIENT_STRIKES_SPELL_ID).
local FALLBACK_SPELL_ID = 13732

local function spellID()
  if type(pkg) == "table" and type(pkg.Models) == "table" then
    local P = pkg.Models.Physical
    if type(P) == "table" and type(P.EFFICIENT_STRIKES_SPELL_ID) == "number" then
      return P.EFFICIENT_STRIKES_SPELL_ID
    end
  end
  return FALLBACK_SPELL_ID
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

local _cacheConfigID, _cacheRank, _cacheNodeID = nil, nil, nil

--- Forget the cached rank (e.g. after a talent change the caller can
--- observe). The next read re-scans under the then-active config.
function PT.InvalidateCache()
  _cacheConfigID, _cacheRank, _cacheNodeID = nil, nil, nil
end

--- Read the Efficient Strikes rank from the active C_Traits config.
--- Returns rank (integer 0..2) and nodeID when the node is found, or
--- nil, nil when the read is unavailable, fails, or finds no node
--- carrying the spell ID. Never raises.
function PT.ReadEfficientStrikes()
  local ok, rank, nodeID = pcall(function()
    local C_ClassTalents = rawget(_G, "C_ClassTalents")
    local C_Traits = rawget(_G, "C_Traits")
    if type(C_ClassTalents) ~= "table" or type(C_ClassTalents.GetActiveConfigID) ~= "function" then
      return nil, nil
    end
    if type(C_Traits) ~= "table" or type(C_Traits.GetConfigInfo) ~= "function"
      or type(C_Traits.GetTreeNodes) ~= "function"
      or type(C_Traits.GetNodeInfo) ~= "function"
      or type(C_Traits.GetEntryInfo) ~= "function"
      or type(C_Traits.GetDefinitionInfo) ~= "function" then
      return nil, nil
    end
    local configID = numVal(call(C_ClassTalents.GetActiveConfigID))
    if configID == nil then return nil, nil end
    if configID == _cacheConfigID then
      return _cacheRank, _cacheNodeID
    end
    local info = call(C_Traits.GetConfigInfo, configID)
    if type(info) ~= "table" or isSecret(info) or type(info.treeIDs) ~= "table" then
      return nil, nil
    end
    local target = spellID()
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
                local entryID = nil
                if type(ninfo.activeEntry) == "table" then
                  entryID = numVal(ninfo.activeEntry.entryID)
                end
                if entryID == nil and type(ninfo.entryIDs) == "table" then
                  entryID = numVal(ninfo.entryIDs[1])
                end
                if entryID ~= nil then
                  local entry = call(C_Traits.GetEntryInfo, configID, entryID)
                  local definitionID = type(entry) == "table" and not isSecret(entry)
                    and numVal(entry.definitionID) or nil
                  if definitionID ~= nil then
                    local def = call(C_Traits.GetDefinitionInfo, definitionID)
                    if type(def) == "table" and not isSecret(def) and numVal(def.spellID) == target then
                      local r = numVal(ninfo.ranksPurchased)
                        or numVal(ninfo.currentRank)
                        or numVal(ninfo.activeRank)
                        or 0
                      r = math.floor(r)
                      if r < 0 then r = 0 elseif r > 2 then r = 2 end
                      _cacheConfigID, _cacheRank, _cacheNodeID = configID, r, nodeID
                      return r, nodeID
                    end
                  end
                end
              end
            end
          end
        end
      end
    end
    -- Config read, but no node carried the spell ID: cache the miss so a
    -- bag walk does not re-scan per pair; a config change re-reads.
    _cacheConfigID, _cacheRank, _cacheNodeID = configID, nil, nil
    return nil, nil
  end)
  if not ok then return nil, nil end
  return rank, nodeID
end

--- Return a shallow copy of `spec` enriched with the live Efficient
--- Strikes rank, for ROGUE specs that do not already carry an explicit
--- rank/cost input. On any failure (non-rogue, input already present,
--- read unavailable) the copy is returned unchanged and Physical's
--- baked fallback applies. The caller's spec table is never mutated.
function PT.EnrichSpec(spec)
  if type(spec) ~= "table" then return spec end
  local copy = {}
  for k, v in pairs(spec) do copy[k] = v end
  if copy.class ~= "ROGUE" then return copy end
  if type(copy.efficientStrikesRank) == "number" or type(copy.ssEnergyCost) == "number" then
    return copy
  end
  local ok, rank, nodeID = pcall(PT.ReadEfficientStrikes)
  if ok and type(rank) == "number" then
    copy.efficientStrikesRank = rank
    copy.efficientStrikesNodeID = nodeID
    copy.efficientStrikesSource = "live"
  end
  return copy
end

-- Invalidate cached rank on talent/trait updates even when configID stays the same.
if type(pkg) == "table" and type(pkg.WatchEvents) == "function" then
  pkg.WatchEvents({
    events = { "TRAIT_CONFIG_UPDATED", "PLAYER_TALENT_UPDATE" },
    onEvent = function()
      PT.InvalidateCache()
    end,
  })
end

return PT
