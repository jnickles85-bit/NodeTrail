-- slash_token_client_claim_spec.lua — card t_633f0e49.
--
-- /wm is the CLIENT'S own World Marker secure command:
-- SLASH_WORLD_MARKER1 = "/wm" → SecureCmdList.WORLD_MARKER, and the edit box
-- returns from the secure-registry check (ChatFrameEditBox) before it ever
-- reaches hash_SlashCmdList — so a typed "/wm" never called the addon's
-- SlashCmdList.WM, and the token cannot be reclaimed. The pack therefore drops
-- /wm and opens Whispers with /mpw.
--
-- The slash-token guard (slashTokenOwner / pkg.ClaimSlashToken in root
-- Core.lua) now treats a token the client itself answers for as claimed, on top
-- of the foreign SLASH_* scan:
--
--   IsSecureCmd(token)              a secure command (pcall-guarded — the
--                                   function may be missing or throw)
--   hash_ChatTypeInfoList[TOKEN]    a chat type (/say, /yell …), rawget-guarded
--
-- One entry in hash_ChatTypeInfoList can be our own: the client's slash-import
-- loop copies our SLASH_* token in after the first chat parse, valued with the
-- command key itself (SLASH_MPW1 = "/mpw" → ["/MPW"] = "MPW"). The guard skips
-- such an entry ONLY when that value names one of the pack's own SLASH_<KEY><N>
-- command keys, so a later claim does not read /mpw as colliding with itself —
-- a canonical chat type modelled as ["/SAY"] = "SAY" is still a collision.
-- Pins (d3), (d3b) and (d5) cover the three sides: a foreign value refuses, our
-- own imported value succeeds, and a chat type whose value equals its own token
-- is refused.
--
-- A collision withdraws the claim and prints ONE chat line in the existing
-- "already registered by …, so MightiePack will not take it over." wording.
-- Whispers' /mpw is published through pkg.ClaimSlashToken, so it is inside the
-- guard instead of writing the globals directly.
--
-- Every /mpw / ClaimSlashToken pin below FAILS on 7968b77: the base still
-- registers SLASH_WM1 = "/wm", has no pkg.ClaimSlashToken, and never consults
-- the client's tables.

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

local function clearChat()
  for i = #chat, 1, -1 do chat[i] = nil end
end

local function resetClaims()
  SLASH_MIGHTIEPACK1, SLASH_MIGHTIEPACK2, SLASH_MIGHTIEPACK3 = nil, nil, nil
  SLASH_MPW1, SLASH_WM1, SLASH_SAY1 = nil, nil, nil
end

-- ════════════════════════════════════════════════════════════════════
-- (a) The client answers for "/mp" as a secure command: the load-time
--     guard withdraws the pack's claim with ONE chat line.
-- ════════════════════════════════════════════════════════════════════
resetClaims()
IsSecureCmd = function(tok) return tostring(tok):lower() == "/mp" end
hash_ChatTypeInfoList = nil
clearChat()
loadCore()
check(SLASH_MIGHTIEPACK3 == nil,
  "(a) a secure command owns /mp, so the pack withdraws it (got " .. tostring(SLASH_MIGHTIEPACK3) .. ")")
check(SLASH_MIGHTIEPACK1 == "/mightiepack" and SLASH_MIGHTIEPACK2 == "/mpack",
  "(a) the free aliases are kept")
check(#chat == 1, "(a) exactly one chat line for the withdrawal (got " .. #chat .. ")")
check(chatHas("/mp is already registered by the game (a secure command)"),
  "(a) the line names the token and the secure-command owner, got: " .. table.concat(chat, " | "))
check(chatHas("so MightiePack will not take it over."),
  "(a) the existing withdrawal wording is used")
check(chatHas("Use /mightiepack or /mpack."),
  "(a) the advice names only the aliases that survived")
IsSecureCmd = nil

-- ════════════════════════════════════════════════════════════════════
-- (b) The client answers for "/MP" as a chat type (FOREIGN value: "MP" is
--     what the client writes for our own /mp, which is ignored).
-- ════════════════════════════════════════════════════════════════════
resetClaims()
IsSecureCmd = nil
hash_ChatTypeInfoList = { ["/MP"] = "BATTLEGROUND" }
clearChat()
loadCore()
check(SLASH_MIGHTIEPACK3 == nil,
  "(b) a chat type owns /MP, so the pack withdraws /mp (got " .. tostring(SLASH_MIGHTIEPACK3) .. ")")
check(#chat == 1, "(b) exactly one chat line for the chat-type collision (got " .. #chat .. ")")
check(chatHas("/mp is already registered by the game (a chat type)"),
  "(b) the line names the chat-type owner, got: " .. table.concat(chat, " | "))
hash_ChatTypeInfoList = nil

-- ════════════════════════════════════════════════════════════════════
-- (c) Clean harness: the pack keeps its aliases and prints nothing; the
--     harness claims neither a secure command nor a chat type for /mpw.
-- ════════════════════════════════════════════════════════════════════
resetClaims()
IsSecureCmd, hash_ChatTypeInfoList = nil, nil
clearChat()
local pkgC = loadCore()
check(SLASH_MIGHTIEPACK3 == "/mp", "(c) a clean client keeps /mp")
check(#chat == 0, "(c) a clean client prints nothing about aliases (got " .. #chat .. " line(s))")
local harnessSecure = (type(IsSecureCmd) == "function") and IsSecureCmd("/mpw") or false
check(harnessSecure == false, "(c) IsSecureCmd('/mpw') is false/nil in the harness")
local harnessTypes = type(hash_ChatTypeInfoList) == "table" and hash_ChatTypeInfoList["/MPW"] or nil
check(harnessTypes == nil, "(c) hash_ChatTypeInfoList['/MPW'] is nil in the harness")
check(type(pkgC.ClaimSlashToken) == "function", "(c) the pack exports pkg.ClaimSlashToken")

-- ════════════════════════════════════════════════════════════════════
-- (d) pkg.ClaimSlashToken: a free /mpw claims silently; a client claim
--     withdraws it with exactly one line.
-- ════════════════════════════════════════════════════════════════════
local dCalls = {}
local function dHandler(msg) dCalls[#dCalls + 1] = msg end

resetClaims()
SlashCmdList = {}
clearChat()
check(pkgC.ClaimSlashToken("MPW", "/mpw", dHandler, "Use the speech-bubble button.") == true,
  "(d) a free /mpw is claimed")
check(SLASH_MPW1 == "/mpw", "(d) SLASH_MPW1 is /mpw (got " .. tostring(SLASH_MPW1) .. ")")
check(type(SlashCmdList.MPW) == "function", "(d) SlashCmdList.MPW is the handler function")
check(#chat == 0, "(d) a free claim is silent (got " .. #chat .. " line(s))")
SlashCmdList.MPW("hide on")
check(#dCalls == 1 and dCalls[1] == "hide on", "(d) the registered handler forwards its message")

-- (d2) the client calls /mpw a secure command
resetClaims()
SlashCmdList = {}
clearChat()
IsSecureCmd = function(tok) return tostring(tok):lower() == "/mpw" end
local d2 = pkgC.ClaimSlashToken("MPW", "/mpw", dHandler, "Use the speech-bubble button.")
check(d2 == false, "(d2) a secure-command claim refuses the token")
check(SLASH_MPW1 == nil and SlashCmdList.MPW == nil,
  "(d2) the claim is withdrawn (global and handler both nil)")
check(#chat == 1, "(d2) exactly one chat line (got " .. #chat .. ")")
check(chatHas("/mpw is already registered by the game (a secure command)"),
  "(d2) the line names the client's secure registry, got: " .. table.concat(chat, " | "))
check(chatHas("so MightiePack will not take it over."),
  "(d2) the existing withdrawal wording is used")
check(chatHas("Use the speech-bubble button."), "(d2) the caller's advice is printed")
IsSecureCmd = nil

-- (d3) the client calls /MPW a chat type (FOREIGN value — a real collision)
resetClaims()
SlashCmdList = {}
clearChat()
hash_ChatTypeInfoList = { ["/MPW"] = "BATTLEGROUND" }
local d3 = pkgC.ClaimSlashToken("MPW", "/mpw", dHandler)
check(d3 == false, "(d3) a chat-type claim refuses the token")
check(SLASH_MPW1 == nil and SlashCmdList.MPW == nil,
  "(d3) the claim is withdrawn (global and handler both nil)")
check(#chat == 1, "(d3) exactly one chat line (got " .. #chat .. ")")
check(chatHas("/mpw is already registered by the game (a chat type)"),
  "(d3) the line names the chat-type registry, got: " .. table.concat(chat, " | "))
hash_ChatTypeInfoList = nil

-- (d3b) SELF-IMPORT: the client's slash-import loop wrote our own token into
-- the table as ["/MPW"] = "MPW", with the pack's own SLASH_MPW1 present
-- (SLASH_MPW1 = "/mpw" → command key "MPW"). That names our own command,
-- not a chat type: the claim must SUCCEED silently. FAILS at 1e37b59 once the
-- value is held to the pack's own SLASH_<KEY><N> keys.
resetClaims()
SLASH_MPW1 = "/mpw"
SlashCmdList = {}
clearChat()
hash_ChatTypeInfoList = { ["/MPW"] = "MPW" }
local d3b = pkgC.ClaimSlashToken("MPW", "/mpw", dHandler)
check(d3b == true, "(d3b) our own import-looped entry does not block the claim")
check(SLASH_MPW1 == "/mpw", "(d3b) SLASH_MPW1 is /mpw (got " .. tostring(SLASH_MPW1) .. ")")
check(type(SlashCmdList.MPW) == "function", "(d3b) SlashCmdList.MPW holds the handler")
check(#chat == 0, "(d3b) the self-import claim is silent (got " .. #chat .. " line(s))")
hash_ChatTypeInfoList = nil

-- (d4) IsSecureCmd that throws is guarded: the claim still stands, no line.
resetClaims()
SlashCmdList = {}
clearChat()
IsSecureCmd = function() error("secure check refused") end
local d4 = pkgC.ClaimSlashToken("MPW", "/mpw", dHandler)
check(d4 == true and SLASH_MPW1 == "/mpw", "(d4) a throwing IsSecureCmd does not block the claim")
check(#chat == 0, "(d4) no warning when the client check cannot answer (got " .. #chat .. ")")
IsSecureCmd = nil

-- (d5) A REAL chat type modelled as ["/SAY"] = "SAY": the value equals the
-- token's own key, which the old "token minus its slash" rule read as our own
-- import and let a /say claim through silently. It is a chat type — one line,
-- globals nil. FAILS on 1e37b59 (the old rule skips the entry, the claim
-- succeeds and SLASH_SAY1 is written).
resetClaims()
SlashCmdList = {}
clearChat()
IsSecureCmd = nil
hash_ChatTypeInfoList = { ["/SAY"] = "SAY" }
local d5 = pkgC.ClaimSlashToken("SAY", "/say", dHandler)
check(d5 == false, "(d5) a chat type modelled ['/SAY']='SAY' refuses the claim")
check(SLASH_SAY1 == nil and SlashCmdList.SAY == nil,
  "(d5) the /say claim is withdrawn (global and handler both nil)")
check(#chat == 1, "(d5) exactly one chat line (got " .. #chat .. ")")
check(chatHas("/say is already registered by the game (a chat type)"),
  "(d5) the line names the chat-type registry, got: " .. table.concat(chat, " | "))
check(chatHas("so MightiePack will not take it over."),
  "(d5) the existing withdrawal wording is used")
hash_ChatTypeInfoList = nil

-- (d6) N31-A1: colliding with a foreign addon's SLASH_* global refuses the
--      claim AND leaves the foreign global and SlashCmdList handler intact.
resetClaims()
SlashCmdList = {}
local foreignHandler = function() end
SLASH_FOREIGN1 = "/foo"
SlashCmdList.FOREIGN = foreignHandler
clearChat()
local d6 = pkgC.ClaimSlashToken("FOREIGN", "/foo", dHandler)
check(d6 == false, "(d6) a foreign SLASH_FOREIGN1 refuses the token")
check(SLASH_FOREIGN1 == "/foo",
  "(d6) foreign SLASH_FOREIGN1 is preserved (got " .. tostring(SLASH_FOREIGN1) .. ")")
check(SlashCmdList.FOREIGN == foreignHandler,
  "(d6) foreign SlashCmdList.FOREIGN handler is preserved")
SLASH_FOREIGN1 = nil
SlashCmdList.FOREIGN = nil

-- ════════════════════════════════════════════════════════════════════
-- (e) The whole pack at login (wowclient harness): the client's tables
--     own /wm (World Marker) and /say (chat type) but NOT /mpw, so the
--     module's Enable registers /mpw silently. Then a client that claims
--     /mpw makes the module's own registration withdraw it, one line.
-- ════════════════════════════════════════════════════════════════════
do
  local C = dofile(root .. "/tests/support/wowclient.lua")
  C.Install({ width = 1920, height = 1080 })
  tinsert, tremove, tsort = table.insert, table.remove, table.sort
  format = string.format
  wipe = function(t) for k in pairs(t) do t[k] = nil end return t end

  local function readFile(path)
    local f = io.open(path, "r")
    if not f then return nil end
    local text = f:read("*a")
    f:close()
    return text
  end
  local tocText = readFile(root .. "/MightiePack/MightiePack.toc") or ""
  local shipped = {}
  for line in tocText:gmatch("[^\r\n]+") do
    local t = line:gsub("^%s+", ""):gsub("%s+$", "")
    if t ~= "" and not t:match("^##") then shipped[#shipped + 1] = t end
  end

  resetClaims()
  local pkg = {}
  local function loadFile(path)
    if not path:match("%.lua$") then return end
    local chunk, err = loadfile(root .. "/MightiePack/" .. path)
    check(chunk ~= nil, "loadfile " .. path .. ": " .. tostring(err))
    if not chunk then return end
    local ok, e = pcall(chunk, "MightiePack", pkg)
    check(ok, "load " .. path .. ": " .. tostring(e))
  end

  MightiePackDB = { modules = { Touchstone = true, OnTheGrind = true }, seen = { firstRun = true }, bugCount = 0 }
  StatForgeDB = { ui = { scale = 1 }, firstUse = false }
  IsAddOnLoaded = function() return false end
  C_AddOns = nil
  GetNumAddOns = function() return 1 end
  GetAddOnName = function(i) return i == 1 and "MightiePack" or nil end
  -- The client's own answers (Tessa, t_40fce138): /wm is the World Marker
  -- secure command and /say a chat type — /say must be proved by the hash
  -- table alone (IsSecureCmd no longer masks it); /mpw is neither.
  IsSecureCmd = function(tok)
    return tostring(tok):lower() == "/wm"
  end
  hash_ChatTypeInfoList = { ["/WM"] = "WORLD_MARKER", ["/SAY"] = "SAY" }

  for _, rel in ipairs(shipped) do loadFile(rel) end
  C.ClearChat()
  check(pcall(pkg.EnableModules), "e: the enabled modules start")

  check(IsSecureCmd("/mpw") == false, "e: IsSecureCmd('/mpw') is false in the harness")
  check(hash_ChatTypeInfoList["/MPW"] == nil, "e: hash_ChatTypeInfoList['/MPW'] is nil in the harness")
  check(SLASH_MPW1 == "/mpw", "e: /mpw is registered at Enable (got " .. tostring(SLASH_MPW1) .. ")")
  check(type(SlashCmdList.MPW) == "function", "e: SlashCmdList.MPW holds the handler")
  check(SLASH_WM1 == nil and SlashCmdList.WM == nil, "e: /wm is NOT registered by the pack")
  check(not C.ChatHas("/mpw is already registered"), "e: nothing warns about /mpw at login")
  check(not C.ChatHas("already registered by the game"), "e: no client-claim warning for the real /mpw")

  -- The registered handler is the Whispers slash door: bare /mpw toggles, and
  -- an unknown subcommand prints the /mpw help (never /wm).
  local W = pkg.Whispers
  check(type(W) == "table" and W.runtime ~= nil, "e: the Whispers runtime is live")
  if type(W) == "table" and W.runtime ~= nil then
    local before = (type(W.runtime.isWindowVisible) == "function") and W.runtime.isWindowVisible() or false
    SlashCmdList.MPW("")
    local after = (type(W.runtime.isWindowVisible) == "function") and W.runtime.isWindowVisible() or false
    check(after ~= before, "e: bare /mpw through the registered handler toggles the Whispers window")
    C.ClearChat()
    SlashCmdList.MPW("nonsense")
    check(C.ChatHas("/mpw — toggle the Whispers window"),
      "e: the registered /mpw handler reaches W.Slash (help line), got: " .. table.concat(C.chat, " | "))
    check(C.ChatHas("/mpw hide <on|off> — hide whispers from the default chat frames"),
      "e: the help names /mpw hide")
    check(not C.ChatHas("/wm — toggle"), "e: the help no longer advertises /wm")
  end

  -- The hash table alone owns /say: a /say claim is refused as a chat type
  -- (one line, globals nil). With IsSecureCmd not answering for /say, this
  -- proves the hash blind spot on its own. FAILS on 1e37b59 (the old rule read
  -- ["/SAY"] = "SAY" as our own import, so the claim succeeded).
  C.ClearChat()
  local sayClaimed = pkg.ClaimSlashToken("SAY", "/say", function() end)
  check(sayClaimed == false, "e: /say is refused as a chat type through the hash table alone")
  check(SLASH_SAY1 == nil and SlashCmdList.SAY == nil,
    "e: the /say claim is withdrawn (global and handler both nil)")
  check(#C.chat == 1, "e: exactly one chat line for the /say collision (got " .. #C.chat .. ")")
  check(C.ChatHas("/say is already registered by the game (a chat type)"),
    "e: the /say line names the chat-type owner, got: " .. table.concat(C.chat, " | "))
  C.ClearChat()

  -- A client that claims /mpw: the module's own registration withdraws it and
  -- prints exactly one line.
  IsSecureCmd = function(tok) return tostring(tok):lower() == "/mpw" end
  C.ClearChat()
  local again = pkg.Whispers.RegisterSlash()
  check(again == false, "e: RegisterSlash refuses a /mpw the client claims")
  check(SLASH_MPW1 == nil and SlashCmdList.MPW == nil,
    "e: the /mpw claim is withdrawn (global and handler both nil)")
  check(#C.chat == 1, "e: exactly one chat line for the /mpw collision at Enable (got " .. #C.chat .. ")")
  check(C.ChatHas("/mpw is already registered by the game (a secure command)"),
    "e: the line names the secure-command owner, got: " .. table.concat(C.chat, " | "))
end

if failed > 0 then
  io.stderr:write(("slash_token_client_claim_spec: %d failure(s)\n"):format(failed))
  os.exit(1)
end
print("slash_token_client_claim_spec: ok")
