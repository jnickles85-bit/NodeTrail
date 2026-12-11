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
check(chatHas("SLASH_MINIMAPBUTTON1") or chatHas("another addon"),
  "(a) the line says another addon owns it")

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

if failed > 0 then
  io.stderr:write(("slash_alias_conflict_spec: %d failure(s)\n"):format(failed))
  os.exit(1)
end
print("slash_alias_conflict_spec: ok")
