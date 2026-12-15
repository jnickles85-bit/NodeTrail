-- MightiePack / Modules / OnTheGrind — item price adapters.
--
-- Ported mechanics from Loot Appraiser Reloaded (Core/PriceSources.lua and
-- Integration/TSM.lua; author Berick, CC BY 4.0) — see the mechanics doc in
-- Agent's Vault, Tech/LootAppraiser Reloaded — Reverse Engineering.md.
--
-- Four rules from the source teardown, kept on purpose:
--   * every price is integer copper; anything non-numeric, secret, negative
--     or nil answers 0;
--   * availability is DISCOVERED at call time, never cached at load —
--     TradeSkillMaster sorts after MightiePack in the AddOns folder, so at
--     MightiePack's ADDON_LOADED its TSM_API global does not exist yet even
--     though the addon is installed;
--   * vendor value is always available and is the pipeline's fallback;
--   * a TSM key is asked through TSM_API.GetCustomPriceValue(key, "i:<id>")
--     exactly as the v4 path in LAR does.

local _, pkg = ...

local PS = {}
pkg.OnTheGrindPriceSources = PS

PS.SOURCES = {
  { key = "Auctionator",         label = "Auctionator",            kind = "auctionator" },
  { key = "TSM_DBRecent",        label = "TSM: DBRecent",          kind = "tsm", tsmKey = "DBRecent" },
  { key = "TSM_DBMarket",        label = "TSM: DBMarket",          kind = "tsm", tsmKey = "DBMarket" },
  { key = "TSM_DBMinBuyout",     label = "TSM: DBMinBuyout",       kind = "tsm", tsmKey = "DBMinBuyout" },
  { key = "TSM_DBRegionSaleAvg", label = "TSM: DBRegionSaleAvg",   kind = "tsm", tsmKey = "DBRegionSaleAvg" },
  { key = "VendorValue",         label = "Blizzard: Vendor price", kind = "vendor" },
}

PS.BY_KEY = {}
for _, def in ipairs(PS.SOURCES) do PS.BY_KEY[def.key] = def end

local function num(v)
  if type(v) == "string" then v = tonumber(v) end
  if type(v) ~= "number" then return 0 end
  if v ~= v or v == math.huge or v == -math.huge or v < 0 then return 0 end
  return math.floor(v)
end

local function safeIsSecret(v)
  if v == nil then return false end
  local fn = rawget(_G, "issecretvalue")
  if type(fn) ~= "function" then return false end
  local ok, res = pcall(fn, v)
  return ok and res == true
end

local function itemInfoGetter()
  local ci = rawget(_G, "C_Item")
  if type(ci) == "table" and type(ci.GetItemInfo) == "function" then
    return ci.GetItemInfo
  end
  local g = rawget(_G, "GetItemInfo")
  if type(g) == "function" then return g end
  return nil
end

--- Blizzard vendor sell price for an item, in copper (the 11th GetItemInfo
--- return on this client). 0 when the item data has not loaded.
function PS.VendorValue(itemID)
  local getter = itemInfoGetter()
  if not getter or type(itemID) ~= "number" then return 0 end
  -- GetItemInfo returns 11 values; the 11th is the vendor sell price. Capture
  -- the pcall results so the unused middle returns do not trip luacheck.
  local res = { pcall(getter, itemID) }
  if not res[1] then return 0 end
  local name, link, quality, sell = res[2], res[3], res[4], res[12]
  if safeIsSecret(name) or safeIsSecret(link) or safeIsSecret(quality)
    or safeIsSecret(sell) then
    return 0
  end
  return num(sell)
end

local function auctionatorAPI()
  local a = rawget(_G, "Auctionator")
  if type(a) ~= "table" then return nil end
  local api = a.API
  local v1 = type(api) == "table" and api.v1 or nil
  if type(v1) == "table" and type(v1.GetAuctionPriceByItemID) == "function" then
    return v1.GetAuctionPriceByItemID
  end
  return nil
end

local function tsmAPI()
  local t = rawget(_G, "TSM_API")
  if type(t) == "table" and type(t.GetCustomPriceValue) == "function" then
    return t
  end
  return nil
end

local function tsmV3()
  local t = rawget(_G, "TSMAPI")
  if type(t) == "table" and type(t.GetItemValue) == "function" then
    return t
  end
  return nil
end

--- Is this source usable on THIS login right now?
function PS.IsAvailable(def)
  if type(def) ~= "table" then return false end
  if def.kind == "vendor" then return true end
  if def.kind == "auctionator" then return auctionatorAPI() ~= nil end
  if def.kind == "tsm" then return tsmAPI() ~= nil or tsmV3() ~= nil end
  return false
end

--- The sources available right now, in display order.
function PS.Available()
  local out = {}
  for _, def in ipairs(PS.SOURCES) do
    if PS.IsAvailable(def) then out[#out + 1] = def end
  end
  return out
end

--- Display label for a source key (falls back to the key itself).
function PS.Label(key)
  local def = PS.BY_KEY[key]
  if def then return def.label end
  return tostring(key or "Unknown")
end

--- Unit price for one item in copper, from the named source. 0 when the
--- source is unavailable or has no price for the item (the caller applies
--- the vendor fallback).
function PS.GetValue(itemID, key)
  local def = PS.BY_KEY[key]
  if not def or type(itemID) ~= "number" then return 0 end

  if def.kind == "vendor" then
    return PS.VendorValue(itemID)
  end

  if def.kind == "auctionator" then
    local fn = auctionatorAPI()
    if not fn then return 0 end
    local ok, v = pcall(fn, "MightiePack_OnTheGrind", itemID)
    if not ok or safeIsSecret(v) then return 0 end
    return num(v)
  end

  if def.kind == "tsm" then
    local t = tsmAPI()
    if t then
      local ok, v = pcall(t.GetCustomPriceValue, def.tsmKey, "i:" .. tostring(itemID))
      if not ok or safeIsSecret(v) then return 0 end
      return num(v)
    end
    local t3 = tsmV3()
    if t3 then
      local ok, v = pcall(t3.GetItemValue, t3, itemID, def.tsmKey)
      if not ok or safeIsSecret(v) then return 0 end
      return num(v)
    end
    return 0
  end

  return 0
end
