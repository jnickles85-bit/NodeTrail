-- theme_craft_alpha_spec.lua — round-2 audit B17: craft-token alphas.
--
-- The defect: T.R's craft branch handed T.Craft the CALLER's alpha and
-- nothing else, so a craft token's own stated alpha — the field every
-- surface states — was a dead letter. tabHover stated 0.55 and painted
-- at 1; tabActive stated 0.92, panelBg 0.85, windowBg 0.97, xpSegment
-- 0.9, all opaque. Two call sites grew private workarounds that
-- re-applied the stated alpha by hand (T.ArtFlat for the tabHi plate,
-- XpOverlay's paintTex for the segment); everywhere else the tokens
-- simply lied.
--
-- What this pins:
--   * T.R resolves a craft token's stated alpha when the caller passes
--     none, exactly as the base branch always did; an explicit caller
--     alpha still wins.
--   * A craft token stating no alpha still resolves to 1.
--   * The two workaround surfaces paint IDENTICAL values with the
--     workarounds gone: the tabHi plate is craft gold at 0.88 end to
--     end through T.ArtFlat, and the XP segment tokens resolve to the
--     values paintTex used to assemble by hand (its painted output is
--     pinned end to end by xp_turnin_overlay_spec's P12).
--
-- Fails on unmodified main: every stated-alpha check below reads 1.

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."

local failed = 0
local function check(cond, msg)
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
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
check(type(T) == "table" and type(T.R) == "function", "the theme loads and exposes T.R")

if type(T) == "table" and type(T.R) == "function" then
  local function alphaOf(name, alpha)
    local _, _, _, a = T.R(name, alpha)
    return a
  end
  local function rgbOf(name)
    local r, g, b = T.R(name)
    return r, g, b
  end

  -- The stated alphas resolve (B17's core checks).
  check(alphaOf("tabHover") == 0.55,
    "T.R('tabHover') gives the stated alpha 0.55 (got " .. tostring(alphaOf("tabHover")) .. ")")
  check(alphaOf("tabHover", 0.3) == 0.3,
    "an explicit caller alpha still wins: T.R('tabHover', 0.3) gives 0.3 (got "
    .. tostring(alphaOf("tabHover", 0.3)) .. ")")
  check(alphaOf("tabActive") == 0.92,
    "T.R('tabActive') gives the stated alpha 0.92 (got " .. tostring(alphaOf("tabActive")) .. ")")
  check(alphaOf("panelBg") == 0.85,
    "T.R('panelBg') gives the stated alpha 0.85 (got " .. tostring(alphaOf("panelBg")) .. ")")
  check(alphaOf("windowBg") == 0.97,
    "T.R('windowBg') gives the stated alpha 0.97 (got " .. tostring(alphaOf("windowBg")) .. ")")
  check(alphaOf("tabGlow") == 0.88,
    "T.R('tabGlow') gives the stated alpha 0.88 (got " .. tostring(alphaOf("tabGlow")) .. ")")
  check(alphaOf("xpSegment") == 0.9,
    "T.R('xpSegment') gives the stated alpha 0.9 (got " .. tostring(alphaOf("xpSegment")) .. ")")
  check(alphaOf("xpSegmentMark") == 1,
    "T.R('xpSegmentMark') gives the stated alpha 1 (got " .. tostring(alphaOf("xpSegmentMark")) .. ")")

  -- The colours are the palette's, unchanged by the alpha fix.
  local lr, lg, lb = T.Craft("leather")
  local hr, hg, hb = rgbOf("tabHover")
  check(hr == lr and hg == lg and hb == lb, "tabHover still resolves to the craft leather")
  local gr, gg, gb = T.Craft("gold")
  local sr, sg, sb = rgbOf("xpSegment")
  check(sr == gr and sg == gg and sb == gb, "xpSegment still resolves to the craft gold")

  -- A craft token stating no alpha still resolves opaque.
  check(alphaOf("craftBand") == 1,
    "a craft token with no stated alpha resolves to 1 (got " .. tostring(alphaOf("craftBand")) .. ")")

  -- The plate, end to end through T.ArtFlat with the workaround gone:
  -- same gold, same 0.88 it painted when ArtFlat re-applied it by hand.
  if type(T.ArtFlat) == "function" then
    local flat = { shown = false }
    function flat:SetColorTexture(r, g, b, a) self.colour = { r, g, b, a } return true end
    function flat:Show() self.shown = true end
    function flat:Hide() self.shown = false end
    check(T.ArtFlat(flat, "tabHi") == true, "ArtFlat paints the tabHi plate")
    if type(flat.colour) == "table" then
      check(flat.colour[1] == gr and flat.colour[2] == gg and flat.colour[3] == gb
        and flat.colour[4] == 0.88,
        "the plate paints craft gold at 0.88, exactly as the workaround painted it (got alpha "
        .. tostring(flat.colour[4]) .. ")")
    else
      check(false, "the plate recorded its colour")
    end
  else
    check(false, "the theme exposes T.ArtFlat")
  end
end

if failed == 0 then
  print("theme_craft_alpha_spec: ok")
else
  print(("theme_craft_alpha_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
