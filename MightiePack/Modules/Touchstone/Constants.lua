-- Host opt-out: a host that vendors these files sets TouchstoneSkip = true before
-- loading them, and every shipped file returns at this line. Unset -- the normal
-- case -- nothing changes. See README.md, "Embedding Touchstone in a host addon".
if TouchstoneSkip then return end
--- StatForge constants: version, colors, slot labels.
--- Loaded first; other files attach to the StatForge global table.
-- Naming: StatForge is this repo; the addon it ships is Touchstone
-- (Touchstone.toc). The Lua namespace keeps the repo's name on purpose
-- (StatForge is the table, SF its alias), and nothing is being renamed.

StatForge = StatForge or {}
local SF = StatForge

SF.ADDON_NAME = "Touchstone"
SF.VERSION = "0.8.3"

-- The "## Interface:" line in Touchstone.toc, verbatim: a comma-delimited SET of
-- client interface numbers this one build targets (Classic Era, the Forever beta,
-- and the modern family). Diagnostics compares the running client's number against
-- this SET. Treating it as a single value was audit B7 (card t_4412b04b): a client
-- running a DIFFERENT declared flavour (the `_forever_` client reports 16001)
-- was compared against "11509" and the report printed a FALSE `tocMatch=false` on
-- every `/sf diag`.
--
-- The string stays human-readable because two report sites print it (Diagnostics
-- `ADDON`/`CLIENT` lines, Probe header). The parsed list below is what the matcher
-- actually iterates, so the string and the set cannot drift apart silently.
-- tests/toc-interface-current-state.js pins the exact set; keep them in sync.
SF.TOC_INTERFACE = "11509, 16001, 120105"

--- Parse a comma/space-delimited Interface directive into an array of numeric
--- strings. Tolerant of the exact spacing used in the TOC; drops non-numeric
--- tokens so a stray word can never become a phantom "declared target".
function SF.ParseInterfaceTargets(value)
  local targets = {}
  if type(value) ~= "string" then return targets end
  for token in value:gmatch("[^,%s]+") do
    if token:match("^%d+$") then
      targets[#targets + 1] = token
    end
  end
  return targets
end

-- The declared set as an array, parsed once at load.
SF.TOC_INTERFACE_TARGETS = SF.ParseInterfaceTargets(SF.TOC_INTERFACE)

-- Equipped slots compared by the snapshot and reported by diagnostics.
SF.EQUIPMENT_SLOTS = 19

-- Brand palette. Concept A (owner-approved 2026-11-30, the MasterCraft-
-- pattern redesign): gold accent on warm near-black, replacing the cyan
-- brand. Verdict colours (success / warning / danger) do NOT move — gold
-- is chrome, never a verdict.
SF.Colors = {
  accent      = { 0.855, 0.690, 0.365 }, -- #DAB05D
  accentDim   = { 0.480, 0.385, 0.200 }, -- #7A6233
  bg          = { 0.055, 0.052, 0.047 }, -- #0E0D0C
  surface     = { 0.086, 0.082, 0.075 }, -- #161513
  surfaceHover= { 0.125, 0.118, 0.106 }, -- #201E1B
  border      = { 0.200, 0.180, 0.145 }, -- #332E25
  text        = { 0.918, 0.898, 0.855 }, -- #EAE5DA
  textMuted   = { 0.640, 0.610, 0.555 }, -- #A39B8E
  textDim     = { 0.420, 0.395, 0.355 }, -- #6B655A
  success     = { 0.133, 0.773, 0.369 }, -- #22C55E
  warning     = { 0.961, 0.620, 0.043 }, -- #F59E0B
  danger      = { 0.937, 0.267, 0.267 }, -- #EF4444
  white       = { 1, 1, 1 },
  black       = { 0, 0, 0 },
}

-- ONE LEDGER (audit C2): the two verdict colours, defined once. `success` above is
-- the upgrade colour and `warning` the trade-off colour on EVERY surface: the item
-- tooltip line, the bag arrow's glow, the trade-off chip, the window ledger's mark
-- and the log. Every call site asks through these two accessors instead of
-- carrying its own literal. The advisor files (ChestAdvisor.lua, Marks.lua) read
-- them at load or build time and keep a fallback copy only for a harness that
-- loads them without this file; tests/t_c_pr3_ledger_gearapi_arrow.js fails if a
-- fallback drifts from these values. The accent gold is chrome only, never a
-- verdict colour.
SF.VERDICT_KINDS = { upgrade = "success", tradeoff = "warning" }

--- The verdict colour for `kind` ("upgrade" | "tradeoff") as a fresh { r, g, b }
--- copy, or nil for any other kind.
function SF.VerdictColour(kind)
  local key = SF.VERDICT_KINDS[kind]
  local c = key and SF.Colors[key]
  if type(c) ~= "table" then return nil end
  return { c[1], c[2], c[3] }
end

--- The same colour as an inline escape ("|cffrrggbb", no closing |r), rounded the
--- way SF.Accent rounds, so a tooltip string and a texture tint agree.
function SF.VerdictCode(kind)
  local c = SF.VerdictColour(kind)
  if not c then return nil end
  return string.format("|cff%02x%02x%02x", math.floor(c[1] * 255 + 0.5),
    math.floor(c[2] * 255 + 0.5), math.floor(c[3] * 255 + 0.5))
end

SF.PLAYER_BAGS = { 0, 1, 2, 3, 4 }
-- container -1 = fixed bank slots; bags 5-11 = bank bags
SF.BANK_BAGS = { -1, 5, 6, 7, 8, 9, 10, 11 }

SF.SLOT_NAMES = {
  [1]  = "Head",
  [2]  = "Neck",
  [3]  = "Shoulder",
  [4]  = "Shirt",
  [5]  = "Chest",
  [6]  = "Waist",
  [7]  = "Legs",
  [8]  = "Feet",
  [9]  = "Wrist",
  [10] = "Hands",
  [11] = "Finger 1",
  [12] = "Finger 2",
  [13] = "Trinket 1",
  [14] = "Trinket 2",
  [15] = "Back",
  [16] = "Main Hand",
  [17] = "Off Hand",
  [18] = "Ranged",
  [19] = "Tabard",
}

-- Gear tab display order (skip shirt/tabard for setup view later)
SF.GEAR_SLOT_ORDER = { 1, 2, 3, 15, 5, 9, 10, 6, 7, 8, 11, 12, 13, 14, 16, 17, 18 }

function SF.ColorText(hex, text)
  return "|cff" .. hex .. text .. "|r"
end

--- The base every texture this addon loads by path resolves through.
---
--- WHY THIS IS A VALUE AND NOT A LITERAL. A host that vendors these files keeps
--- them in its OWN folder (MightiePack/Modules/Touchstone/ChestAdvisor/), so a
--- hard-coded "Interface\\AddOns\\Touchstone\\" path names a folder that does not
--- exist: the bag arrow, the slot marker and the toast arrow render as nothing
--- and an upgrade shows no art at all. One published base, one call the host
--- makes from its own file, and every path in the addon follows.
---
--- Unclaimed (the normal standalone case) this is exactly the string the four
--- call sites hard-coded before, spelled once here instead of four times.
SF.ASSET_ROOT = "Interface\\AddOns\\Touchstone\\ChestAdvisor\\"

--- The full path of one asset under the base in play. `name` is relative to it
--- ("marker.tga"). Resolved at USE time, not at load: a host may set the root
--- before or after these files load.
function SF.AssetPath(name)
  return tostring(SF.ASSET_ROOT or "") .. tostring(name or "")
end

--- Point every asset path at `root` (absolute, e.g. "Interface\\AddOns\\X\\Mods\\ChestAdvisor\\").
--- Returns the root now in play. A non-string or empty value is refused and the
--- current root is kept, so a half-configured host cannot blank the addon's art.
function SF.SetAssetRoot(root)
  if type(root) == "string" and root ~= "" then
    SF.ASSET_ROOT = root
  end
  return SF.ASSET_ROOT
end

--- Overrides for the palette this addon PAINTS with, supplied by a host.
---
--- Only the tokens a host actually repaints live here, and nil means "not
--- claimed": the brand palette in SF.Colors is the default and stays the default
--- until a host replaces it. `accent` is the colour of a heading, the selected
--- tab's label / border and a primary button's plate; `underline` is the rule
--- under the selected tab (height in px, default 2). Both are read at paint
--- time, so a host that sets them late is repainted by SF.RepaintAccent.
SF.Theme = {
  accent = nil,
  underline = nil,
  underlineHeight = nil,
}

local function colourTriple(v)
  if type(v) ~= "table" then return nil end
  local r, g, b = tonumber(v[1]), tonumber(v[2]), tonumber(v[3])
  if not (r and g and b) then return nil end
  if r < 0 or r > 1 or g < 0 or g > 1 or b < 0 or b > 1 then return nil end
  return { r, g, b }
end

--- The accent in play: the host's, or the brand's. Always three numbers.
function SF.ThemeAccent()
  local t = SF.Theme and SF.Theme.accent
  if type(t) == "table" then return t end
  return SF.Colors.accent
end

--- The tab underline in play: colour plus height. `nil` means the host has not
--- claimed one, and nothing is drawn (the standalone window has no rule today).
function SF.ThemeUnderline()
  local t = SF.Theme or {}
  local c = t.underline
  if type(c) ~= "table" then return nil end
  local h = tonumber(t.underlineHeight) or 2
  if h < 1 then h = 1 end
  return c, h
end

--- Claim the palette tokens above. Omitted / invalid keys keep their current
--- value; `accent = false` (or any non-table) clears the claim back to the brand
--- palette. Returns the tokens now in play. Painting does not happen here — the
--- caller asks for a repaint (SF.RepaintAccent) after setting the whole palette,
--- so a host paints once instead of once per token.
function SF.SetTheme(tokens)
  if type(tokens) ~= "table" then return SF.Theme end
  if tokens.accent ~= nil then
    SF.Theme.accent = colourTriple(tokens.accent)
  end
  if tokens.underline ~= nil then
    SF.Theme.underline = colourTriple(tokens.underline)
  end
  if tokens.underlineHeight ~= nil then
    local h = tonumber(tokens.underlineHeight)
    SF.Theme.underlineHeight = (h and h >= 1) and h or nil
  end
  return SF.Theme
end

--- `text` wrapped in the accent in play as a colour code. Was a fixed
--- "|cffdab05d", which painted the brand gold inside a string (the Settings
--- About block) where no SetTextColor call can reach it — the one place a host's
--- palette could not follow. Unclaimed, the code is byte-identical to the
--- literal: SF.Colors.accent is 0.855/0.690/0.365 = da/b0/5d.
function SF.Accent(text)
  local ac = SF.ThemeAccent()
  return string.format("|cff%02x%02x%02x%s|r",
    math.floor(ac[1] * 255 + 0.5), math.floor(ac[2] * 255 + 0.5),
    math.floor(ac[3] * 255 + 0.5), tostring(text))
end

function SF.Print(msg)
  print(SF.Accent("Touchstone:") .. " " .. tostring(msg))
end

function SF.PrintError(msg)
  print("|cffff4444Touchstone:|r " .. tostring(msg))
end

--- Key for SavedVariables tables. Historically this keyed the bank cache and the
--- export stamps; those are retired (card t_adf556d6), but the helper stays as a
--- generic, safe character key and is the one place that reads UnitName/GetRealmName
--- with a fallback.
--- UnitName/GetRealmName are probed API on an unknown client, so it must degrade
--- to "?" rather than throw.
--- Present-but-throwing counts as unreadable, not just absent: a client whose
--- realm API raises must not take down a caller.
function SF.CharKey()
  local function probe(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, value = pcall(fn, ...)
    if not ok then return nil end
    local isSec = rawget(_G, "issecretvalue")
    if type(isSec) == "function" then
      local okS, sec = pcall(isSec, value)
      if okS and sec == true then return nil end
    end
    if type(value) ~= "string" then return nil end
    return value
  end
  local name = probe(UnitName, "player")
  local realm = probe(GetRealmName)
  return (name or "?") .. "-" .. (realm or "?")
end

--- Relative time string from a unix timestamp (or ISO export time via parse).
function SF.FormatAge(unixTs)
  if not unixTs or unixTs == 0 then return "never" end
  local now = time()
  local sec = now - unixTs
  if sec < 0 then sec = 0 end
  if sec < 60 then return "just now" end
  if sec < 3600 then
    local m = math.floor(sec / 60)
    return m .. (m == 1 and " minute ago" or " minutes ago")
  end
  if sec < 86400 then
    local h = math.floor(sec / 3600)
    return h .. (h == 1 and " hour ago" or " hours ago")
  end
  local d = math.floor(sec / 86400)
  return d .. (d == 1 and " day ago" or " days ago")
end

--- Parse ISO-8601 UTC "YYYY-MM-DDTHH:MM:SSZ" to unix (best-effort; Lua 5.1).
function SF.ParseIsoUtc(iso)
  if not iso or type(iso) ~= "string" then return nil end
  local y, mo, d, h, mi, s = iso:match("^(%d+)%-(%d+)%-(%d+)T(%d+):(%d+):(%d+)")
  if not y then return nil end
  -- time() is local; approximate with a rough UTC offset using date("!*t") vs date("*t")
  local t = {
    year = tonumber(y), month = tonumber(mo), day = tonumber(d),
    hour = tonumber(h), min = tonumber(mi), sec = tonumber(s),
  }
  local localGuess = time(t)
  if not localGuess then return nil end
  -- Adjust local → UTC: difference between local and UTC wall clocks at "now"
  local now = time()
  local utcNow = time(date("!*t", now))
  local localNow = time(date("*t", now))
  local offset = localNow - utcNow -- seconds to add to UTC to get local
  return localGuess + offset
end
