-- touchstone_diag_palette_spec.lua — the Diagnostics bridge patch (the ninth).
--
-- Diagnostics.lua's frame colours were literals that never took the palette:
-- a blue-black fill, the retired teal border, a slate hint line. The patch
-- swaps exactly those three for SF.Colors reads. This spec pins the swap:
--   D1 the built panel's fill is SF.Colors.bg at the same alpha;
--   D2 its border is SF.Colors.border — the teal is gone;
--   D3 the shipped source carries none of the three literals and reads
--      SF.Colors for all three slots.
-- On the pristine file D1/D2 fail (the literals differ from the palette) and
-- D3 fails (the literals are present): the spec has teeth both ways.
local root = (arg and arg[0] or ""):match("^(.*)/tests/[^/]*$") or "."
local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install()

local failed = 0
local function check(cond, msg)
  if cond then
    print("ok   - " .. msg)
  else
    failed = failed + 1
    print("FAIL - " .. msg)
  end
end

tinsert = table.insert -- the client global; the panel registers its frame name

local TOUCH = root .. "/MightiePack/Modules/Touchstone/"
assert(loadfile(TOUCH .. "Constants.lua"))()
local SF = StatForge
check(type(SF.Colors) == "table", "the palette is loaded")

-- The panel builder asks UI.lua for its buttons; a frame back is all the
-- colour legs need.
SF.UI_CreateButton = function(parent, text, w, h)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(w or 0, h or 0)
  b.SetPrimary = function() end -- UI.lua's buttons carry it; the panel sets one primary
  return b
end

-- The stub's EditBox lacks the text-entry methods the panel build calls;
-- they change nothing about colour, so they are no-ops here.
local rawCreateFrame = CreateFrame
CreateFrame = function(kind, name, parent, template)
  local f = rawCreateFrame(kind, name, parent, template)
  if kind == "EditBox" then
    f.SetMultiLine = function() end
    f.SetAutoFocus = function() end
    f.SetMaxLetters = function() end
    f.SetTextInsets = function() end
    f.SetFontObject = function() end
  end
  if kind == "ScrollFrame" and f.SetScrollChild == nil then
    f.SetScrollChild = function() end
  end
  return f
end

assert(loadfile(TOUCH .. "Diagnostics.lua"))()
check(type(SF.ShowDiagnosticsPanel) == "function", "Diagnostics is loaded")

local f = SF.ShowDiagnosticsPanel()
check(type(f) == "table", "the panel builds")
if type(f) == "table" then
  local bg = SF.Colors.bg
  local bc = f.backdropColor or {}
  check(math.abs((bc[1] or -1) - bg[1]) < 0.001
    and math.abs((bc[2] or -1) - bg[2]) < 0.001
    and math.abs((bc[3] or -1) - bg[3]) < 0.001
    and math.abs((bc[4] or -1) - 0.97) < 0.001,
    "D1: the fill is the palette's bg at 0.97")
  local bd = SF.Colors.border
  local br = f.backdropBorderColor or {}
  check(math.abs((br[1] or -1) - bd[1]) < 0.001
    and math.abs((br[2] or -1) - bd[2]) < 0.001
    and math.abs((br[3] or -1) - bd[3]) < 0.001
    and math.abs((br[4] or -1) - 0.85) < 0.001,
    "D2: the border is the palette's border at 0.85 (no teal)")
end

local src = assert(io.open(TOUCH .. "Diagnostics.lua", "r")):read("*a")
check(src:find("0.043, 0.047, 0.063", 1, true) == nil
  and src:find("0.271, 0.635, 0.620", 1, true) == nil
  and src:find("0.482, 0.506, 0.588", 1, true) == nil,
  "D3: none of the three colour literals remain")
check(src:find("DC.bg[1]", 1, true) ~= nil
  and src:find("DC.border[1]", 1, true) ~= nil
  and src:find("DC.textMuted[1]", 1, true) ~= nil,
  "D3: fill, border and hint all read SF.Colors")

if failed > 0 then
  print(("touchstone_diag_palette_spec: %d FAILURE(S)"):format(failed))
  os.exit(1)
end
print("touchstone_diag_palette_spec: all checks passed")
