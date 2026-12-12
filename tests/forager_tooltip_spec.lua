-- forager_tooltip_spec.lua — design §3/§8: the skinning tooltip line.
--
--   * skinners only: anyone else gets silence, as do non-beasts and
--     beasts outside the sourced band table;
--   * the line names the primary leather, the overlapped secondary at
--     band edges, and the hide only inside the hide's own range;
--   * SHIPPED STATE (the fail-honest rule, §3.2/§8 case 4): the
--     requirement formula is published-sourced but NOT verified on the
--     Forever client, so FG.VERIFIED_FORMULA ships false and NO skill
--     verdict is printed. The verdict machinery is exercised here by
--     flipping the flag inside the spec — the too-high line exists and
--     works, it is simply not allowed to speak yet.
--
-- Fails on unmodified main: Modules/Forager does not exist there.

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
local function loadFile(path)
  local chunk, err = loadfile(root .. "/MightiePack/" .. path)
  check(chunk ~= nil, "loadfile " .. path .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. path .. ": " .. tostring(e))
end

loadFile("Modules/Forager/Data.lua")
loadFile("Modules/Forager/Core.lua")
local FG = pkg.Forager
check(type(FG) == "table", "pkg.Forager exists")

local skinner = { Skinning = 200 }

-- ── The shipped state: no verdict may print ────────────────────────────
check(FG.VERIFIED_FORMULA == false,
  "the formula ships UNVERIFIED: the tooltip must not print a skill verdict yet")

-- ── Silence ────────────────────────────────────────────────────────────
check(FG.TooltipLine(20, "Beast", {}) == nil, "a non-skinner sees nothing")
check(FG.TooltipLine(20, "Beast", { Herbalism = 100 }) == nil,
  "another profession entirely still sees nothing")
check(FG.TooltipLine(20, "Humanoid", skinner) == nil, "a humanoid gets no line")
check(FG.TooltipLine(20, "Dragonkin", skinner) == nil, "a dragonkin gets no line in v1")
check(FG.TooltipLine(70, "Beast", skinner) == nil,
  "a beast above the sourced bands gets silence, not a guess")
check(FG.TooltipLine(nil, "Beast", skinner) == nil, "a level-less beast gets silence")

-- ── The leather answer (case 4 shape: leather, secondary, hide) ────────
check(FG.TooltipLine(8, "Beast", skinner) == "Skins: Light Leather",
  "a level 8 beast: Light Leather, and no hide below the hide's range (got "
    .. tostring(FG.TooltipLine(8, "Beast", skinner)) .. ")")
check(FG.TooltipLine(13, "Beast", skinner) == "Skins: Light Leather · sometimes Light Hide",
  "a level 13 beast: Light Leather with its hide (got "
    .. tostring(FG.TooltipLine(13, "Beast", skinner)) .. ")")
-- ── Spiders are not skinnable on this fork (Jeremy, in game Dec 6) ────
-- The floor's bands derive from Classic, where spiders skin; Forever
-- flags the Spider family unskinnable. The family is the fourth
-- argument: a spider is silence at any level, any other beast keeps
-- the line, and an unread family (older callers, a missing API)
-- changes nothing.
check(FG.TooltipLine(20, "Beast", skinner, "Spider") == nil,
  "a spider gets no skinning line on this fork (got "
    .. tostring(FG.TooltipLine(20, "Beast", skinner, "Spider")) .. ")")
check(FG.TooltipLine(13, "Beast", skinner, "Spider") == nil,
  "a spider is silent at every level")
check(FG.TooltipLine(20, "Beast", skinner, "Wolf")
    == "Skins: Medium Leather · sometimes Light Leather · sometimes Medium Hide",
  "a skinnable family keeps the line")
check(FG.TooltipLine(20, "Beast", skinner, nil)
    == "Skins: Medium Leather · sometimes Light Leather · sometimes Medium Hide",
  "an unread family changes nothing")

check(FG.TooltipLine(20, "Beast", skinner)
    == "Skins: Medium Leather · sometimes Light Leather · sometimes Medium Hide",
  "a level 20 beast sits in the overlap: Medium primary, Light secondary (got "
    .. tostring(FG.TooltipLine(20, "Beast", skinner)) .. ")")
check(FG.TooltipLine(30, "Beast", skinner)
    == "Skins: Heavy Leather · sometimes Medium Leather · sometimes Heavy Hide",
  "a level 30 beast: Heavy primary over Medium (got "
    .. tostring(FG.TooltipLine(30, "Beast", skinner)) .. ")")
check(FG.TooltipLine(38, "Beast", skinner)
    == "Skins: Thick Leather · sometimes Heavy Leather",
  "a level 38 beast: Thick primary, and no hide until the Thick Hide range at 40 (got "
    .. tostring(FG.TooltipLine(38, "Beast", skinner)) .. ")")
check(FG.TooltipLine(50, "Beast", skinner)
    == "Skins: Rugged Leather · sometimes Thick Leather · sometimes Rugged Hide",
  "a level 50 beast: Rugged over Thick, with the Rugged Hide (got "
    .. tostring(FG.TooltipLine(50, "Beast", skinner)) .. ")")

-- ── The formula, as sourced (verified or not, the shape is pinned) ─────
check(FG.SkinningRequired(5) == 1, "levels 1-10 ask skill 1")
check(FG.SkinningRequired(10) == 1, "level 10 still asks 1")
check(FG.SkinningRequired(11) == 10, "level 11 asks (11-10)x10 = 10")
check(FG.SkinningRequired(20) == 100, "level 20 asks 100")
check(FG.SkinningRequired(21) == 105, "level 21 asks 21x5 = 105")
check(FG.SkinningRequired(30) == 150, "level 30 asks 150")

-- ── The verdict machinery, exercised behind the flag ───────────────────
FG.VERIFIED_FORMULA = true
check(FG.TooltipLine(30, "Beast", { Skinning = 100 })
    == "Skins: Heavy Leather · too high for your skinning yet",
  "once verified, a beast above the character's skill says so (case 2)")
check(FG.TooltipLine(30, "Beast", { Skinning = 150 })
    == "Skins: Heavy Leather · sometimes Medium Leather · sometimes Heavy Hide",
  "and at the required skill the plain leather answer stands (case 1)")
FG.VERIFIED_FORMULA = false
check(FG.TooltipLine(30, "Beast", { Skinning = 100 })
    == "Skins: Heavy Leather · sometimes Medium Leather · sometimes Heavy Hide",
  "with the flag back off, a low-skill skinner hears no verdict either way")

if failed == 0 then
  print("forager_tooltip_spec: ok")
else
  print(("forager_tooltip_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
