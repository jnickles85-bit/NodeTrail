-- MightiePack Calm UI — Smoked Walnut & Double Gold Tooltip skin.
-- Skins standard Blizzard tooltips in-place using Theme.lua craft tokens
-- without modifying tooltip text lines or fonts (Fonts.lua owns fonts).

local _, pkg = ...
local C = pkg.CalmUI
local T = pkg.Theme
if type(C) ~= "table" or type(T) ~= "table" then return end

local TT = {}
C.Tooltips = TT

local TARGET_TOOLTIPS = {
  "GameTooltip",
  "ItemRefTooltip",
  "ShoppingTooltip1",
  "ShoppingTooltip2",
}

local function makeBorderSet(host, inset, r, g, b, a)
  local set = {}
  local function edge()
    if type(host.CreateTexture) ~= "function" then return nil end
    local ok, tex = pcall(host.CreateTexture, host, nil, "BORDER")
    if not ok or type(tex) ~= "table" then return nil end
    if type(tex.SetColorTexture) == "function" then
      pcall(tex.SetColorTexture, tex, r, g, b, a)
    end
    return tex
  end
  local top, bot, left, right = edge(), edge(), edge(), edge()
  if top and type(top.SetPoint) == "function" then
    pcall(top.SetPoint, top, "TOPLEFT", host, "TOPLEFT", inset, -inset)
    pcall(top.SetPoint, top, "TOPRIGHT", host, "TOPRIGHT", -inset, -inset)
    if type(top.SetHeight) == "function" then pcall(top.SetHeight, top, 1) end
  end
  if bot and type(bot.SetPoint) == "function" then
    pcall(bot.SetPoint, bot, "BOTTOMLEFT", host, "BOTTOMLEFT", inset, inset)
    pcall(bot.SetPoint, bot, "BOTTOMRIGHT", host, "BOTTOMRIGHT", -inset, inset)
    if type(bot.SetHeight) == "function" then pcall(bot.SetHeight, bot, 1) end
  end
  if left and type(left.SetPoint) == "function" then
    pcall(left.SetPoint, left, "TOPLEFT", host, "TOPLEFT", inset, -inset)
    pcall(left.SetPoint, left, "BOTTOMLEFT", host, "BOTTOMLEFT", inset, inset)
    if type(left.SetWidth) == "function" then pcall(left.SetWidth, left, 1) end
  end
  if right and type(right.SetPoint) == "function" then
    pcall(right.SetPoint, right, "TOPRIGHT", host, "TOPRIGHT", -inset, -inset)
    pcall(right.SetPoint, right, "BOTTOMRIGHT", host, "BOTTOMRIGHT", -inset, inset)
    if type(right.SetWidth) == "function" then pcall(right.SetWidth, right, 1) end
  end
  set.top, set.bot, set.left, set.right = top, bot, left, right
  return set
end

local function muteNineSlice(tt)
  local ns = tt.NineSlice
  if type(ns) == "table" and type(ns.SetAlpha) == "function" then
    pcall(ns.SetAlpha, ns, 0)
  end
end

local function skinStatusBar()
  local sb = rawget(_G, "GameTooltipStatusBar")
  if type(sb) ~= "table" or sb._calmBarSkin then return end
  if type(CreateFrame) ~= "function" then return end
  local ok, bgFrame = pcall(CreateFrame, "Frame", nil, sb)
  if not ok or type(bgFrame) ~= "table" then return end
  if type(sb.GetFrameLevel) == "function" and type(bgFrame.SetFrameLevel) == "function" then
    local okL, lvl = pcall(sb.GetFrameLevel, sb)
    if okL and type(lvl) == "number" then
      pcall(bgFrame.SetFrameLevel, bgFrame, math.max(0, lvl - 1))
    end
  end
  if type(bgFrame.SetPoint) == "function" then
    pcall(bgFrame.SetPoint, bgFrame, "TOPLEFT", sb, "TOPLEFT", -1, 1)
    pcall(bgFrame.SetPoint, bgFrame, "BOTTOMRIGHT", sb, "BOTTOMRIGHT", 1, -1)
  end
  if type(bgFrame.CreateTexture) == "function" then
    local okT, bg = pcall(bgFrame.CreateTexture, bgFrame, nil, "BACKGROUND")
    if okT and type(bg) == "table" and type(bg.SetColorTexture) == "function" then
      local r, g, b, a = T.Craft("barCavity", 1)
      pcall(bg.SetColorTexture, bg, r, g, b, a)
      if type(bg.SetAllPoints) == "function" then pcall(bg.SetAllPoints, bg, bgFrame) end
    end
  end
  local gr, gg, gb, ga = T.Craft("goldDim", 1)
  makeBorderSet(bgFrame, 0, gr, gg, gb, ga)
  sb._calmBarSkin = bgFrame
end

function TT.SkinTooltip(tt)
  if not C.IsSubEnabled("tooltips") then
    return false
  end
  if type(tt) ~= "table" then
    return false
  end
  muteNineSlice(tt)
  if not tt._calmSkin then
    if type(CreateFrame) ~= "function" then return false end
    local ok, skin = pcall(CreateFrame, "Frame", nil, tt)
    if not ok or type(skin) ~= "table" then return false end
    if type(tt.GetFrameLevel) == "function" and type(skin.SetFrameLevel) == "function" then
      local okL, lvl = pcall(tt.GetFrameLevel, tt)
      if okL and type(lvl) == "number" then
        pcall(skin.SetFrameLevel, skin, math.max(0, lvl - 1))
      end
    end
    if type(skin.SetAllPoints) == "function" then
      pcall(skin.SetAllPoints, skin, tt)
    end
    if type(skin.CreateTexture) == "function" then
      local okB, bg = pcall(skin.CreateTexture, skin, nil, "BACKGROUND")
      if okB and type(bg) == "table" then
        local r, g, b, a = T.Craft("woodDeep", 0.94)
        if type(bg.SetColorTexture) == "function" then pcall(bg.SetColorTexture, bg, r, g, b, a) end
        if type(bg.SetAllPoints) == "function" then pcall(bg.SetAllPoints, bg, skin) end
        skin._bg = bg
      end
    end
    local or1, og1, ob1, oa1 = T.Craft("gold", 1)
    skin._outer = makeBorderSet(skin, 0, or1, og1, ob1, oa1)
    local ir1, ig1, ib1, ia1 = T.Craft("goldDim", 1)
    skin._inner = makeBorderSet(skin, 3, ir1, ig1, ib1, ia1)
    tt._calmSkin = skin
    if type(tt.HookScript) == "function" then
      pcall(tt.HookScript, tt, "OnShow", function(self)
        if C.IsSubEnabled("tooltips") then
          muteNineSlice(self)
        end
      end)
    end
  end
  return true
end

function TT.ApplyAll()
  if not C.IsSubEnabled("tooltips") then return false end
  for _, name in ipairs(TARGET_TOOLTIPS) do
    local tt = rawget(_G, name)
    if type(tt) == "table" then
      TT.SkinTooltip(tt)
    end
  end
  skinStatusBar()
  return true
end

C.RegisterSub("tooltips", {
  needsReloadOnDisable = true,
  Enable = TT.ApplyAll,
  Apply = TT.ApplyAll,
  Disable = function() end,
})
