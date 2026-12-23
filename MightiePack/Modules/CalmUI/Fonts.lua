-- MightiePack Calm UI — 3-slot curated font manager + optional LibSharedMedia-3.0.
-- Sole owner of all font overrides: when Fonts is OFF (or a slot is "blizzard"),
-- zero SetFont calls or font global mutations occur for that domain.

local _, pkg = ...
local C = pkg.CalmUI
if type(C) ~= "table" then return end

local F = {}
C.Fonts = F

local TF = type(pkg.Theme) == "table" and type(pkg.Theme.calmFonts) == "table" and pkg.Theme.calmFonts or {}

F.BUILTINS = {
  { id = "blizzard",    label = "Blizzard Default", path = nil },
  { id = "nunito",      label = "Nunito",           path = TF.nunito },
  { id = "comic_neue",  label = "Comic Neue",       path = TF.comic_neue },
  { id = "fredoka",     label = "Fredoka",          path = TF.fredoka },
  { id = "quicksand",   label = "Quicksand",        path = TF.quicksand },
  { id = "eb_garamond", label = "EB Garamond",      path = TF.eb_garamond },
}

F.SLOT_ORDER = { "ui", "chat", "plates" }
F.SLOT_LABELS = {
  ui     = "UI & Tooltips",
  chat   = "Chat",
  plates = "Nameplates & Numbers",
}
F.OUTLINES = { "", "OUTLINE", "THICKOUTLINE" }
F.OUTLINE_LABELS = {
  [""]            = "None",
  ["OUTLINE"]     = "Outline",
  ["THICKOUTLINE"] = "Thick",
}

local BUILTIN_BY_ID = {}
local BUILTIN_BY_LABEL = {}
for _, entry in ipairs(F.BUILTINS) do
  BUILTIN_BY_ID[entry.id] = entry
  BUILTIN_BY_LABEL[entry.label:lower()] = entry
end

F._callbacks = {}
F._origSizes = {}

local UI_FONT_OBJECTS = {
  "GameFontNormal",
  "GameFontNormalSmall",
  "GameFontNormalLarge",
  "GameFontHighlight",
  "GameFontHighlightSmall",
  "GameFontDisable",
  "GameFontWhite",
  "GameTooltipText",
  "GameTooltipTextSmall",
  "GameTooltipHeaderText",
  "SystemFont_Small",
  "SystemFont_Med1",
  "SystemFont_Med3",
  "SystemFont_Shadow_Med1",
  "SystemFont_Shadow_Small",
  "QuestFont",
  "QuestTitleFont",
}

local function ensureSlots()
  local cfg = C.GetConfig()
  if type(cfg.fonts) ~= "table" then cfg.fonts = {} end
  local defaults = {
    ui     = { font = "nunito", sizeDelta = 0, outline = "" },
    chat   = { font = "nunito", sizeDelta = 0, outline = "" },
    plates = { font = "nunito", sizeDelta = 0, outline = "OUTLINE" },
  }
  for slot, def in pairs(defaults) do
    if type(cfg.fonts[slot]) ~= "table" then
      cfg.fonts[slot] = { font = def.font, sizeDelta = def.sizeDelta, outline = def.outline }
    else
      if type(cfg.fonts[slot].font) ~= "string" then cfg.fonts[slot].font = def.font end
      if type(cfg.fonts[slot].sizeDelta) ~= "number" then cfg.fonts[slot].sizeDelta = def.sizeDelta end
      if type(cfg.fonts[slot].outline) ~= "string" then cfg.fonts[slot].outline = def.outline end
    end
  end
  return cfg.fonts
end

-- Seed defaults immediately so GetConfig().fonts is always populated once Fonts.lua loads.
local origGetConfig = C.GetConfig
function C.GetConfig()
  local cfg = origGetConfig()
  if type(cfg.fonts) ~= "table" then cfg.fonts = {} end
  local defaults = {
    ui     = { font = "nunito", sizeDelta = 0, outline = "" },
    chat   = { font = "nunito", sizeDelta = 0, outline = "" },
    plates = { font = "nunito", sizeDelta = 0, outline = "OUTLINE" },
  }
  for slot, def in pairs(defaults) do
    if type(cfg.fonts[slot]) ~= "table" then
      cfg.fonts[slot] = { font = def.font, sizeDelta = def.sizeDelta, outline = def.outline }
    else
      if type(cfg.fonts[slot].font) ~= "string" then cfg.fonts[slot].font = def.font end
      if type(cfg.fonts[slot].sizeDelta) ~= "number" then cfg.fonts[slot].sizeDelta = def.sizeDelta end
      if type(cfg.fonts[slot].outline) ~= "string" then cfg.fonts[slot].outline = def.outline end
    end
  end
  return cfg
end

local function getLSM()
  local libStub = rawget(_G, "LibStub")
  if type(libStub) ~= "function" and type(libStub) ~= "table" then return nil end
  local ok, lsm = pcall(libStub, "LibSharedMedia-3.0", true)
  if ok and type(lsm) == "table" and type(lsm.List) == "function" and type(lsm.Fetch) == "function" then
    return lsm
  end
  return nil
end

function F.ListFonts()
  local out = {}
  local seen = {}
  for _, b in ipairs(F.BUILTINS) do
    out[#out + 1] = { id = b.id, label = b.label, path = b.path }
    seen[b.label:lower()] = true
  end
  local lsm = getLSM()
  if lsm then
    local ok, names = pcall(lsm.List, lsm, "font")
    if ok and type(names) == "table" then
      for _, name in ipairs(names) do
        if type(name) == "string" and name ~= "" and not seen[name:lower()] then
          seen[name:lower()] = true
          local okF, path = pcall(lsm.Fetch, lsm, "font", name, true)
          if okF and type(path) == "string" and path ~= "" then
            out[#out + 1] = { id = "lsm:" .. name, label = name, path = path }
          end
        end
      end
    end
  end
  return out
end

function F.ResolveFontPath(fontId)
  if type(fontId) ~= "string" or fontId == "" or fontId == "blizzard" then
    return nil
  end
  local b = BUILTIN_BY_ID[fontId]
  if b then return b.path end
  local lsmName = fontId:match("^lsm:(.+)$")
  if lsmName then
    local lsm = getLSM()
    if lsm then
      local ok, path = pcall(lsm.Fetch, lsm, "font", lsmName, true)
      if ok and type(path) == "string" and path ~= "" then
        return path
      end
    end
  end
  return nil
end

function F.ResolveSlot(slot)
  if not C.IsSubEnabled("fonts") then
    return nil, 0, ""
  end
  local slots = ensureSlots()
  local s = slots[slot]
  if type(s) ~= "table" then
    return nil, 0, ""
  end
  local path = F.ResolveFontPath(s.font)
  if not path then
    return nil, 0, ""
  end
  local delta = tonumber(s.sizeDelta) or 0
  if delta < -4 then delta = -4 end
  if delta > 6 then delta = 6 end
  return path, delta, s.outline or ""
end

function F.ApplyFontString(fs, slot, baseSize)
  if type(fs) ~= "table" or type(fs.SetFont) ~= "function" then
    return false
  end
  local path, delta, outline = F.ResolveSlot(slot)
  if not path then
    return false
  end
  local size = tonumber(baseSize)
  if not size and type(fs.GetFont) == "function" then
    local ok, _, curSize = pcall(fs.GetFont, fs)
    if ok and type(curSize) == "number" and curSize > 0 then
      size = curSize
    end
  end
  size = math.max(7, (size or 12) + delta)
  local ok = pcall(fs.SetFont, fs, path, size, outline)
  return ok == true
end

function F.RegisterRefreshCallback(fn)
  if type(fn) == "function" then
    F._callbacks[#F._callbacks + 1] = fn
  end
end

local function applyFontObject(globalName, slot)
  local obj = rawget(_G, globalName)
  if type(obj) ~= "table" or type(obj.SetFont) ~= "function" then return end
  local path, delta, outline = F.ResolveSlot(slot)
  if not path then return end
  local orig = F._origSizes[globalName]
  if not orig and type(obj.GetFont) == "function" then
    local ok, _, curSize = pcall(obj.GetFont, obj)
    if ok and type(curSize) == "number" and curSize > 0 then
      orig = curSize
      F._origSizes[globalName] = orig
    end
  end
  local size = math.max(7, (orig or 12) + delta)
  pcall(obj.SetFont, obj, path, size, outline)
end

function F.ApplyAll()
  if not C.IsSubEnabled("fonts") then
    return false
  end
  -- 1. UI & Tooltips
  local uiPath = F.ResolveSlot("ui")
  if uiPath then
    for _, name in ipairs(UI_FONT_OBJECTS) do
      applyFontObject(name, "ui")
    end
  end
  -- 2. Chat
  local chatPath = F.ResolveSlot("chat")
  if chatPath then
    local n = tonumber(rawget(_G, "NUM_CHAT_WINDOWS")) or 10
    for i = 1, n do
      applyFontObject("ChatFrame" .. i, "chat")
    end
  end
  -- 3. Nameplates & Numbers
  local platePath = F.ResolveSlot("plates")
  if platePath then
    _G.NAMEPLATE_FONT = platePath
    _G.DAMAGE_TEXT_FONT = platePath
  end
  for _, cb in ipairs(F._callbacks) do
    pcall(cb)
  end
  return true
end

C.RegisterSub("fonts", {
  needsReloadOnDisable = true,
  Enable = F.ApplyAll,
  Apply = F.ApplyAll,
  Disable = function() end,
})
