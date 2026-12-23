-- MightiePack Calm UI — Smoked Walnut & Double Gold Chat frame & tab skin.
-- Frames ChatFrame1..N behind the text using Theme.lua craft tokens without
-- altering any chat channel colours or fonts (Fonts.lua owns fonts).

local _, pkg = ...
local C = pkg.CalmUI
local T = pkg.Theme
if type(C) ~= "table" or type(T) ~= "table" then return end

local CH = {}
C.Chat = CH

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

local function skinTab(tab)
  if type(tab) ~= "table" or tab._calmTabBg then return end
  if type(tab.CreateTexture) ~= "function" then return end
  local ok, bg = pcall(tab.CreateTexture, tab, nil, "BACKGROUND")
  if not ok or type(bg) ~= "table" then return end
  local r, g, b, a = T.Craft("wood", 0.9)
  if type(bg.SetColorTexture) == "function" then pcall(bg.SetColorTexture, bg, r, g, b, a) end
  if type(bg.SetPoint) == "function" then
    pcall(bg.SetPoint, bg, "TOPLEFT", tab, "TOPLEFT", 2, -4)
    pcall(bg.SetPoint, bg, "BOTTOMRIGHT", tab, "BOTTOMRIGHT", -2, 0)
  end
  tab._calmTabBg = bg
end

function CH.SkinChatFrame(frame, tab)
  if not C.IsSubEnabled("chat") then
    return false
  end
  if type(frame) ~= "table" then
    return false
  end
  if not frame._calmSkin then
    if type(CreateFrame) ~= "function" then return false end
    local ok, skin = pcall(CreateFrame, "Frame", nil, frame)
    if not ok or type(skin) ~= "table" then return false end
    if type(frame.GetFrameLevel) == "function" and type(skin.SetFrameLevel) == "function" then
      local okL, lvl = pcall(frame.GetFrameLevel, frame)
      if okL and type(lvl) == "number" then
        pcall(skin.SetFrameLevel, skin, math.max(0, lvl - 1))
      end
    end
    if type(skin.SetPoint) == "function" then
      pcall(skin.SetPoint, skin, "TOPLEFT", frame, "TOPLEFT", -6, 6)
      pcall(skin.SetPoint, skin, "BOTTOMRIGHT", frame, "BOTTOMRIGHT", 6, -6)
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
    frame._calmSkin = skin
  end
  if type(tab) == "table" then
    skinTab(tab)
  end
  return true
end

function CH.ApplyAll()
  if not C.IsSubEnabled("chat") then return false end
  local n = tonumber(rawget(_G, "NUM_CHAT_WINDOWS")) or 10
  for i = 1, n do
    local frame = rawget(_G, "ChatFrame" .. i)
    local tab = rawget(_G, "ChatFrame" .. i .. "Tab")
    if type(frame) == "table" then
      CH.SkinChatFrame(frame, tab)
    end
  end
  return true
end

C.RegisterSub("chat", {
  needsReloadOnDisable = true,
  Enable = CH.ApplyAll,
  Apply = CH.ApplyAll,
  Disable = function() end,
})
