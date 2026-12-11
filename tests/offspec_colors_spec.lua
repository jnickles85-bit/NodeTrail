-- offspec_colors_spec.lua — audit item A-08 (Hark, Dec 11, 2026).
--
-- The off-spec verdict colours (the sky blue of an off-spec upgrade, the
-- slate blue of an off-spec trade-off) lived as literal tables in THREE
-- modules — OffSpec, LootRoll, QuestRewards — outside the theme token
-- system, next to verdict and pill-back fallbacks that were also copies
-- (one of them not even matching its token). One edit to one copy would
-- silently diverge the tooltip line from the loot and quest pills.
--
-- This spec pins the fix: the colours are stated ONCE, in Theme.lua's
-- palettes, reached through T.pack tokens, and the literal triples do not
-- exist in the three module files any more.

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."

local failed = 0
local function check(cond, msg)
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

local function readFile(path)
  local f = io.open(path, "r")
  if not f then return nil end
  local text = f:read("*a")
  f:close()
  return text
end

local pkg = {}
local function loadPack(path)
  local chunk, err = loadfile(root .. "/MightiePack/" .. path)
  check(chunk ~= nil, "loadfile " .. path .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. path .. ": " .. tostring(e))
end

loadPack("Modules/Touchstone/Constants.lua")
loadPack("Theme.lua")
local T = pkg.Theme
check(type(T) == "table", "MightiePack/Theme.lua publishes pkg.Theme")

if type(T) == "table" then
  -- The source values, stated once in the craft palette.
  local sky = type(T.craftPalette) == "table" and T.craftPalette.skyBlue or nil
  check(type(sky) == "table" and sky[1] == 0.45 and sky[2] == 0.78 and sky[3] == 1.00,
    "craftPalette.skyBlue states the off-spec upgrade colour (0.45, 0.78, 1.00)")
  local slate = type(T.craftPalette) == "table" and T.craftPalette.slateBlue or nil
  check(type(slate) == "table" and slate[1] == 0.65 and slate[2] == 0.76 and slate[3] == 0.88,
    "craftPalette.slateBlue states the off-spec trade-off colour (0.65, 0.76, 0.88)")

  -- The tokens resolve to those values through T.R.
  check(type(T.pack) == "table" and type(T.pack.offSpecUp) == "table"
    and T.pack.offSpecUp.craft == "skyBlue",
    "T.pack.offSpecUp resolves through craft skyBlue")
  check(type(T.pack) == "table" and type(T.pack.offSpecTrade) == "table"
    and T.pack.offSpecTrade.craft == "slateBlue",
    "T.pack.offSpecTrade resolves through craft slateBlue")
  if type(T.R) == "function" then
    local r, g, b = T.R("offSpecUp")
    check(r == 0.45 and g == 0.78 and b == 1.00,
      "T.R('offSpecUp') returns the upgrade colour")
    local r2, g2, b2 = T.R("offSpecTrade")
    check(r2 == 0.65 and g2 == 0.76 and b2 == 0.88,
      "T.R('offSpecTrade') returns the trade-off colour")
  else
    check(false, "the theme exposes T.R(name, alpha)")
  end
end

-- The literal copies are gone from the three modules, and each module
-- reaches the colours through the tokens instead.
local MODULES = {
  "Modules/OffSpec/Core.lua",
  "Modules/LootRoll/Core.lua",
  "Modules/QuestRewards/Core.lua",
}
local TRIPLES = {
  "0.45, 0.78", "0.450, 0.780",     -- off-spec upgrade, both spellings
  "0.65, 0.76", "0.650, 0.760",     -- off-spec trade-off, both spellings
  "0.060, 0.070, 0.090",            -- the pill-back fallback copy
  "0.133, 0.773", "0.961, 0.620",   -- the verdict fallback copies
}
for _, path in ipairs(MODULES) do
  local text = readFile(root .. "/MightiePack/" .. path)
  check(type(text) == "string", "read " .. path)
  if type(text) == "string" then
    for _, triple in ipairs(TRIPLES) do
      check(text:find(triple, 1, true) == nil,
        path .. " carries no literal colour copy (" .. triple .. ")")
    end
    check(text:find("offSpecUp", 1, true) ~= nil,
      path .. " reaches the upgrade colour through the offSpecUp token")
    check(text:find("offSpecTrade", 1, true) ~= nil,
      path .. " reaches the trade-off colour through the offSpecTrade token")
    check(text:find("skyBlue", 1, true) ~= nil,
      path .. " keeps a palette-direct degraded read (skyBlue)")
  end
end

-- The loot-roll verdict mark reads the ledger pair by name. The token it
-- used before ("warn") does not exist — it is "warning" — and T.R answers
-- a dead name with white and no error, so trade-off marks tinted white
-- and the degraded path never ran (A-08 review, Hark).
local lootText = readFile(root .. "/MightiePack/Modules/LootRoll/Core.lua") or ""
check(lootText:find('"ledgerTradeoff"', 1, true) ~= nil,
  "LootRoll's verdict colour reads the ledgerTradeoff token")
check(lootText:find('"warn"', 1, true) == nil,
  "LootRoll names no \"warn\" token (it does not exist)")

if failed > 0 then
  io.stderr:write(("offspec_colors_spec: %d failure(s)\n"):format(failed))
  os.exit(1)
end
print("offspec_colors_spec: OK")
