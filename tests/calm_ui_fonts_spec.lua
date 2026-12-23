-- Calm UI Task 3: 3-slot curated font manager + optional LibSharedMedia-3.0 + sole-owner decoupling.

local function loadChunk(path, ...)
  local chunk, err = loadfile(path)
  assert(chunk, "loadfile(" .. path .. "): " .. tostring(err))
  return chunk(...)
end

_G.MightiePackDB = nil
_G.SlashCmdList = {}
_G.DEFAULT_CHAT_FRAME = { AddMessage = function() end }

local setFontLog = {}
local function makeFontObj(name, origPath, origSize, origFlags)
  local o = { _name = name, _path = origPath, _size = origSize, _flags = origFlags }
  function o:GetFont() return self._path, self._size, self._flags end
  function o:SetFont(p, s, f)
    self._path, self._size, self._flags = p, s, f
    setFontLog[#setFontLog + 1] = { name = name, path = p, size = s, flags = f }
  end
  return o
end

_G.GameFontNormal = makeFontObj("GameFontNormal", "Fonts\\FRIZQT__.TTF", 12, "")
_G.GameTooltipText = makeFontObj("GameTooltipText", "Fonts\\FRIZQT__.TTF", 12, "")
_G.GameTooltipHeaderText = makeFontObj("GameTooltipHeaderText", "Fonts\\FRIZQT__.TTF", 14, "")
_G.ChatFrame1 = makeFontObj("ChatFrame1", "Fonts\\ARIALN.TTF", 13, "")
_G.NUM_CHAT_WINDOWS = 1
_G.NAMEPLATE_FONT = "Fonts\\FRIZQT__.TTF"
_G.DAMAGE_TEXT_FONT = "Fonts\\FRIZQT__.TTF"

local pkg = {}
loadChunk("MightiePack/ErrorHandler.lua", "MightiePack", pkg)
loadChunk("MightiePack/Core.lua", "MightiePack", pkg)
loadChunk("MightiePack/Modules.lua", "MightiePack", pkg)
loadChunk("MightiePack/Theme.lua", "MightiePack", pkg)
loadChunk("MightiePack/Modules/CalmUI/Core.lua", "MightiePack", pkg)
loadChunk("MightiePack/Modules/CalmUI/Fonts.lua", "MightiePack", pkg)

local fails = 0
local function check(cond, msg)
  if not cond then
    io.stderr:write("FAIL: " .. msg .. "\n")
    fails = fails + 1
  end
end

local C = pkg.CalmUI
local F = assert(C.Fonts, "CalmUI.Fonts exported")

-- Defaults: all 3 slots use nunito; plates defaults to OUTLINE.
local cfg = C.GetConfig()
check(cfg.fonts.ui.font == "nunito", "ui slot defaults to nunito")
check(cfg.fonts.chat.font == "nunito", "chat slot defaults to nunito")
check(cfg.fonts.plates.font == "nunito" and cfg.fonts.plates.outline == "OUTLINE",
  "plates slot defaults to nunito + OUTLINE")

-- Review Focus #2: while master is OFF (or fonts sub is OFF), ZERO SetFont calls or global mutations.
setFontLog = {}
F.ApplyAll()
local sampleFS = makeFontObj("SampleFS", "Fonts\\FRIZQT__.TTF", 13, "")
local appliedOff = F.ApplyFontString(sampleFS, "chat", 13)
check(#setFontLog == 0, "Fonts OFF makes zero SetFont calls")
check(appliedOff == false, "ApplyFontString returns false when Fonts OFF")
check(_G.NAMEPLATE_FONT == "Fonts\\FRIZQT__.TTF", "NAMEPLATE_FONT untouched when Fonts OFF")

-- Enable master + Fonts, set plates slot to 'blizzard' -> ui & chat apply Nunito, plates untouched!
pkg.SetModuleEnabled("CalmUI", true)
cfg.fonts.plates.font = "blizzard"
setFontLog = {}
F.ApplyAll()
check(_G.GameFontNormal._path:find("Nunito-Bold.ttf", 1, true) ~= nil, "ui slot applied Nunito-Bold.ttf")
check(_G.ChatFrame1._path:find("Nunito-Bold.ttf", 1, true) ~= nil, "chat slot applied Nunito-Bold.ttf")
check(_G.NAMEPLATE_FONT == "Fonts\\FRIZQT__.TTF", "plates slot='blizzard' leaves NAMEPLATE_FONT untouched")
check(F.ApplyFontString(sampleFS, "plates", 13) == false, "ApplyFontString returns false for blizzard slot")

-- Switch plates back to nunito -> applies to NAMEPLATE_FONT and ApplyFontString.
cfg.fonts.plates.font = "nunito"
cfg.fonts.plates.sizeDelta = 2
F.ApplyAll()
check(_G.NAMEPLATE_FONT:find("Nunito-Bold.ttf", 1, true) ~= nil, "plates slot updates NAMEPLATE_FONT")
check(F.ApplyFontString(sampleFS, "plates", 12) == true and sampleFS._size == 14 and sampleFS._flags == "OUTLINE",
  "ApplyFontString applies path + sizeDelta + outline")

-- ListFonts without LibStub returns 6 builtins; with LibSharedMedia appends custom fonts deduped.
_G.LibStub = nil
local list1 = F.ListFonts()
check(#list1 == 6, "ListFonts without LSM returns 6 builtins (got " .. #list1 .. ")")

_G.LibStub = function(name, silent)
  if name == "LibSharedMedia-3.0" then
    return {
      List = function() return { "MyCustomFont", "Nunito" } end,
      Fetch = function(_, mediaType, key)
        if mediaType == "font" and key == "MyCustomFont" then return "Interface\\AddOns\\Shared\\Custom.ttf" end
        return nil
      end,
    }
  end
  return nil
end
local list2 = F.ListFonts()
check(#list2 == 7, "ListFonts with LSM adds MyCustomFont and dedupes Nunito (got " .. #list2 .. ")")
cfg.fonts.chat.font = "lsm:MyCustomFont"
local p = F.ResolveSlot("chat")
check(p == "Interface\\AddOns\\Shared\\Custom.ttf", "ResolveSlot resolves LSM font path")

if fails > 0 then
  io.stderr:write(string.format("calm_ui_fonts_spec: %d failure(s)\n", fails))
  os.exit(1)
end
print("calm_ui_fonts_spec: ok")
