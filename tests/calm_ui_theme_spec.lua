-- Calm UI Task 1: semantic combat palette tokens in Theme.lua and static OFL font assets.

local function loadChunk(path, ...)
  local chunk, err = loadfile(path)
  assert(chunk, "loadfile(" .. path .. "): " .. tostring(err))
  return chunk(...)
end

local pkg = {}
loadChunk("MightiePack/Theme.lua", "MightiePack", pkg)
local T = assert(pkg.Theme, "Theme loaded")

local fails = 0
local function check(cond, msg)
  if not cond then
    io.stderr:write("FAIL: " .. msg .. "\n")
    fails = fails + 1
  end
end

local function approx(a, b)
  return type(a) == "number" and math.abs(a - b) <= 0.006
end

local expectedTokens = {
  plateNormal        = { 0.620, 0.278, 0.247 }, -- #9E473F
  plateNormalDark    = { 0.490, 0.200, 0.173 }, -- #7D332C
  plateNeutral       = { 0.950, 0.820, 0.050 }, -- #F2D10D
  plateCaster        = { 0.294, 0.427, 0.620 }, -- #4B6D9E
  plateCasterDark    = { 0.216, 0.318, 0.471 }, -- #375178
  plateCasterEdge    = { 0.431, 0.549, 0.722 }, -- #6E8CB8
  plateEliteEdge     = { 0.855, 0.690, 0.365 }, -- #DAB05D (gold)
  plateAggro         = { 0.937, 0.267, 0.267 }, -- #EF4444
  plateAggroPulse    = { 0.988, 0.647, 0.647 }, -- #FCA5A5
  plateKickGlow      = { 0.965, 0.820, 0.480 }, -- #F6D17A
  plateKickPulse     = { 1.000, 0.953, 0.769 }, -- #FFF3C4
  plateCastBar       = { 0.851, 0.467, 0.024 }, -- #D97706
  plateCastBarBright = { 0.984, 0.749, 0.141 }, -- #FBBF24
  dotExpireBorder    = { 0.961, 0.620, 0.043 }, -- #F59E0B
}

for name, rgb in pairs(expectedTokens) do
  local r, g, b, a = T.R(name)
  check(approx(r, rgb[1]) and approx(g, rgb[2]) and approx(b, rgb[3]) and approx(a, 1),
    string.format("token %s resolves to expected RGB (got %.3f, %.3f, %.3f, %.3f)",
      name, tonumber(r) or -1, tonumber(g) or -1, tonumber(b) or -1, tonumber(a) or -1))
end

-- Existing craft surface tokens reused directly (no duplicate walnut* aliases).
local wr, wg, wb, wa = T.Craft("woodDeep", 0.94)
check(approx(wr, 0.106) and approx(wg, 0.078) and approx(wb, 0.055) and approx(wa, 0.94),
  "existing craft token woodDeep resolves cleanly with custom alpha")

-- Static OFL fonts + license texts on disk and declared in TOC ## Assets:
local tocFile = assert(io.open("MightiePack/MightiePack.toc", "r"))
local toc = tocFile:read("*a")
tocFile:close()
local assetsLine = toc:match("## Assets:([^\n]+)") or ""

local requiredAssets = {
  "Fonts/Nunito-Bold.ttf",
  "Fonts/OFL-Nunito.txt",
  "Fonts/ComicNeue-Bold.ttf",
  "Fonts/OFL-ComicNeue.txt",
  "Fonts/Fredoka-SemiBold.ttf",
  "Fonts/OFL-Fredoka.txt",
  "Fonts/Quicksand-Bold.ttf",
  "Fonts/OFL-Quicksand.txt",
}

for _, rel in ipairs(requiredAssets) do
  local f = io.open("MightiePack/" .. rel, "rb")
  check(f ~= nil, "asset exists on disk: MightiePack/" .. rel)
  if f then
    local head = f:read(4) or ""
    local size = f:seek("end") or 0
    f:close()
    check(size > 100, "asset non-empty: " .. rel)
    if rel:match("%.ttf$") then
      -- Valid TrueType magic bytes: 0x00 0x01 0x00 0x00 or 'true'
      local isTTF = (head == "\0\1\0\0" or head == "true")
      check(isTTF, "valid static TrueType header for " .. rel)
    end
  end
  if rel:match("%.ttf$") then
    check(assetsLine:find(rel, 1, true) ~= nil, "TOC ## Assets lists " .. rel)
  end
end

if fails > 0 then
  io.stderr:write(string.format("calm_ui_theme_spec: %d failure(s)\n", fails))
  os.exit(1)
end
print("calm_ui_theme_spec: ok")
