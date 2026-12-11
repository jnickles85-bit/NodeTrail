-- slash_alias_conflict_spec.lua — audit T-R17.
--
-- WoW's slash dispatch keeps ONE command per token: every
-- SLASH_<COMMAND><N> = "/token" the client meets is folded into
-- hash_SlashCmdList, and the last addon to claim a token wins it
-- silently. A short alias like "/mp" is exactly the sort another addon
-- also picks, and the player then types their command and gets somebody
-- else's window — with nothing anywhere saying the pack took it.
--
-- Core.lua now checks the token against every other SLASH_* global before
-- keeping its own, and withdraws its claim (with one chat line) when the
-- token is already owned. This spec drives the REAL Core.lua twice: once
-- with a foreign addon holding "/mp", once on a clean client.
--
-- RED on the pre-fix file: the first run leaves SLASH_MIGHTIEPACK3 set
-- to "/mp" and prints nothing.

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."

local failed = 0
local function check(cond, msg)
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

-- ── chat capture ────────────────────────────────────────────────────
local chat = {}
DEFAULT_CHAT_FRAME = {
  AddMessage = function(_, m) chat[#chat + 1] = tostring(m) end,
}

-- ── frame harness (Core.lua registers an ADDON_LOADED frame) ────────
CreateFrame = function()
  local f = { scripts = {}, events = {} }
  f.RegisterEvent = function(self, e) self.events[e] = true end
  f.UnregisterEvent = function(self, e) self.events[e] = nil end
  f.SetScript = function(self, n, fn) self.scripts[n] = fn end
  return f
end
MightiePackDB = nil
NodeTrailDB = nil

local function loadCore()
  local pkg = {}
  SlashCmdList = {}
  StaticPopupDialogs = {}
  local chunk, err = loadfile(root .. "/MightiePack/Core.lua")
  check(chunk ~= nil, "loadfile Core.lua: " .. tostring(err))
  if not chunk then return pkg end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load Core.lua: " .. tostring(e))
  return pkg
end

local function chatHas(needle)
  for _, line in ipairs(chat) do
    if line:find(needle, 1, true) then return true end
  end
  return false
end

-- ════════════════════════════════════════════════════════════════════
-- (a) Another addon already owns "/mp".
-- ════════════════════════════════════════════════════════════════════
SLASH_MINIMAPBUTTON1 = "/mp"
SLASH_MIGHTIEPACK1, SLASH_MIGHTIEPACK2, SLASH_MIGHTIEPACK3 = nil, nil, nil
for i = #chat, 1, -1 do chat[i] = nil end

loadCore()

check(SLASH_MIGHTIEPACK3 == nil,
  "(a) the pack withdraws its claim on a token another addon owns (got "
    .. tostring(SLASH_MIGHTIEPACK3) .. ")")
check(SLASH_MINIMAPBUTTON1 == "/mp",
  "(a) the other addon's claim is left exactly as it was")
check(SLASH_MIGHTIEPACK1 == "/mightiepack",
  "(a) the long aliases nobody else wants are still registered")
check(SLASH_MIGHTIEPACK2 == "/mpack", "(a) /mpack is still registered")
check(chatHas("/mp"), "(a) one chat line names the token the pack did not take")
check(chatHas("another addon"),
  "(a) the line says another addon owns it")
check(not chatHas("SLASH_"),
  "(a) the line never prints the raw SLASH_ global")
check(chatHas("Use /mightiepack or /mpack."),
  "(a) the line recommends the aliases that were actually kept")
check(not chatHas("Use /mp."),
  "(a) the line does not recommend the alias it just withdrew")

-- ════════════════════════════════════════════════════════════════════
-- (b) A clean client: the pack keeps all three of its tokens.
-- ════════════════════════════════════════════════════════════════════
SLASH_MINIMAPBUTTON1 = nil
for i = #chat, 1, -1 do chat[i] = nil end

loadCore()

check(SLASH_MIGHTIEPACK3 == "/mp",
  "(b) on a clean client /mp is kept (got " .. tostring(SLASH_MIGHTIEPACK3) .. ")")
check(SLASH_MIGHTIEPACK1 == "/mightiepack", "(b) /mightiepack is kept")
check(SLASH_MIGHTIEPACK2 == "/mpack", "(b) /mpack is kept")
check(#chat == 0, "(b) a clean client prints nothing about aliases (got " .. #chat .. " line(s))")

-- ════════════════════════════════════════════════════════════════════
-- (c) The comparison is case-insensitive, as the client's is: an addon
--     that published "/MP" owns the same token.
-- ════════════════════════════════════════════════════════════════════
SLASH_OTHERADDON2 = "/MP"
SLASH_MIGHTIEPACK1, SLASH_MIGHTIEPACK2, SLASH_MIGHTIEPACK3 = nil, nil, nil
loadCore()
check(SLASH_MIGHTIEPACK3 == nil,
  "(c) a token is matched case-insensitively (got " .. tostring(SLASH_MIGHTIEPACK3) .. ")")
SLASH_OTHERADDON2 = nil

-- ════════════════════════════════════════════════════════════════════
-- (d) Two of the three tokens are foreign: the advice names only what is
--     left, never a withdrawn alias.
-- ════════════════════════════════════════════════════════════════════
SLASH_OTHERADDON3 = "/mpack"
SLASH_OTHERADDON4 = "/MP"
SLASH_MIGHTIEPACK1, SLASH_MIGHTIEPACK2, SLASH_MIGHTIEPACK3 = nil, nil, nil
for i = #chat, 1, -1 do chat[i] = nil end
local pkgD = loadCore()
check(SLASH_MIGHTIEPACK2 == nil and SLASH_MIGHTIEPACK3 == nil,
  "(d) both taken tokens are withdrawn")
check(SLASH_MIGHTIEPACK1 == "/mightiepack", "(d) the free token is kept")
check(chatHas("Use /mightiepack."),
  "(d) the advice names the only alias still kept")
check(not chatHas("Use /mightiepack or /mpack"), "(d) a withdrawn alias is never recommended")
check(pkgD.SlashCommand == "/mightiepack",
  "(d) help follows the surviving alias (got " .. tostring(pkgD.SlashCommand) .. ")")
SLASH_OTHERADDON3, SLASH_OTHERADDON4 = nil, nil

-- ════════════════════════════════════════════════════════════════════
-- (e) Every token is foreign: no "Use ..." advice that would be wrong —
--     the line says plainly that no alias is left, and promises no route
--     the pack cannot keep (it ships no keybind and no button of its own).
-- ════════════════════════════════════════════════════════════════════
SLASH_OTHERADDON5 = "/mightiepack"
SLASH_OTHERADDON6 = "/mpack"
SLASH_OTHERADDON7 = "/mp"
SLASH_MIGHTIEPACK1, SLASH_MIGHTIEPACK2, SLASH_MIGHTIEPACK3 = nil, nil, nil
for i = #chat, 1, -1 do chat[i] = nil end
local pkgE = loadCore()
check(SLASH_MIGHTIEPACK1 == nil and SLASH_MIGHTIEPACK2 == nil
  and SLASH_MIGHTIEPACK3 == nil, "(e) every foreign token is withdrawn")
check(chatHas("No alias of its own is left"), "(e) the line says no alias is left")
check(not chatHas("minimap button"), "(e) the line does not promise a button this pack does not ship")
check(not chatHas("Use /"), "(e) no alias is recommended when none is kept")
check(pkgE.SlashCommand == "/mpack",
  "(e) help still prints something rather than nil (got " .. tostring(pkgE.SlashCommand) .. ")")
SLASH_OTHERADDON5, SLASH_OTHERADDON6, SLASH_OTHERADDON7 = nil, nil, nil

-- ════════════════════════════════════════════════════════════════════
-- (f) The culprit is named when the global's base matches an installed
--     addon, and "another addon" is kept when it does not.
-- ════════════════════════════════════════════════════════════════════
local addonNames = { "MightiePack", "Healium", "Touchstone" }
GetNumAddOns = function() return #addonNames end
GetAddOnName = function(i) return addonNames[i] end
SLASH_HEALIUM1 = "/mp"
SLASH_MIGHTIEPACK1, SLASH_MIGHTIEPACK2, SLASH_MIGHTIEPACK3 = nil, nil, nil
for i = #chat, 1, -1 do chat[i] = nil end
loadCore()
check(chatHas("the addon Healium"),
  "(f) the line names the addon whose SLASH_ global holds the token")
SLASH_HEALIUM1 = nil
GetNumAddOns, GetAddOnName = nil, nil
SLASH_MINIMAPBUTTON9 = "/mp"
SLASH_MIGHTIEPACK1, SLASH_MIGHTIEPACK2, SLASH_MIGHTIEPACK3 = nil, nil, nil
for i = #chat, 1, -1 do chat[i] = nil end
loadCore()
check(chatHas("another addon") and not chatHas("SLASH_MINIMAPBUTTON9"),
  "(f) an unmatched global falls back to 'another addon', never the raw global")
SLASH_MINIMAPBUTTON9 = nil

-- ════════════════════════════════════════════════════════════════════
-- (g) Two addons publish the same token. The client binds one handler
--     and exposes no way to learn which, so the line must not assert an
--     owner it cannot know — and pairs() order would make that name
--     differ between installs.
-- ════════════════════════════════════════════════════════════════════
local pairNames = { "MightiePack", "Aaa", "Zzz" }
GetNumAddOns = function() return #pairNames end
GetAddOnName = function(i) return pairNames[i] end
SLASH_AAA1 = "/mp"
SLASH_ZZZ1 = "/mp"
SLASH_MIGHTIEPACK1, SLASH_MIGHTIEPACK2, SLASH_MIGHTIEPACK3 = nil, nil, nil
for i = #chat, 1, -1 do chat[i] = nil end
loadCore()
check(chatHas("another addon"),
  "(g) two claimants read as 'another addon' (got '" .. table.concat(chat, " | ") .. "')")
check(not chatHas("the addon Aaa") and not chatHas("the addon Zzz"),
  "(g) neither claimant is asserted as the owner")
SLASH_AAA1, SLASH_ZZZ1 = nil, nil
GetNumAddOns, GetAddOnName = nil, nil

-- ════════════════════════════════════════════════════════════════════
-- (h) Text that already said `/mp` keeps saying `/mp` while `/mp` is
--     ours. pkg.SlashCommand prefers `/mpack` for the usage block, so the
--     prompts get their own field: a clean client's wording must not
--     change, and only a lost `/mp` may change it.
-- ════════════════════════════════════════════════════════════════════
for i = #chat, 1, -1 do chat[i] = nil end
local pkgH = loadCore()
check(pkgH.SlashCommand == "/mpack", "(h) the usage block still prefers /mpack")
check(pkgH.SlashShort == "/mp",
  "(h) the prompts keep /mp on a clean client (got " .. tostring(pkgH.SlashShort) .. ")")
SLASH_OTHERADDON8 = "/mp"
SLASH_MIGHTIEPACK1, SLASH_MIGHTIEPACK2, SLASH_MIGHTIEPACK3 = nil, nil, nil
local pkgI = loadCore()
check(pkgI.SlashShort == "/mpack",
  "(h) a lost /mp moves the prompts to the surviving alias (got " .. tostring(pkgI.SlashShort) .. ")")
SLASH_OTHERADDON8 = nil

if failed > 0 then
  io.stderr:write(("slash_alias_conflict_spec: %d failure(s)\n"):format(failed))
  os.exit(1)
end
print("slash_alias_conflict_spec: ok")
