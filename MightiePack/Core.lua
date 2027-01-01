local addonName, pkg = ...

MightiePack = pkg
pkg.addonName = addonName

if rawget(_G, "BINDING_HEADER_MIGHTIEPACK") == nil then
  BINDING_HEADER_MIGHTIEPACK = "MightiePack"
end
if rawget(_G, "BINDING_NAME_MIGHTIEPACK_PROOF_INSPECT") == nil then
  BINDING_NAME_MIGHTIEPACK_PROOF_INSPECT = "Inspect hovered item (Why? Proof)"
end
-- Bundle B (parity Card 6): the Whispers window's CTRL-O toggle, listed
-- under the MightiePack header in the game's Key Bindings. The global
-- handler MIGHTIEPACK_WHISPERS_TOGGLE is installed by Window.Bind.
if rawget(_G, "BINDING_NAME_MIGHTIEPACK_WHISPERS_TOGGLE") == nil then
  BINDING_NAME_MIGHTIEPACK_WHISPERS_TOGGLE = "Toggle Whispers window"
end

function pkg.Print(msg)
  local frame = rawget(_G, "DEFAULT_CHAT_FRAME")
  if type(frame) ~= "table" or type(frame.AddMessage) ~= "function" then
    return false
  end
  local prefix = "MightiePack: "
  local T = pkg.Theme
  if type(T) == "table" and type(T.chatPrefix) == "string" then
    prefix = T.chatPrefix
  end
  frame:AddMessage(prefix .. tostring(msg or ""))
  return true
end

-- The pack's one wall clock (IMP-01). Client-safe: `time()` when callable,
-- `os.time()` only as the headless-spec fallback behind the check — the WoW
-- client has no `os` table at all. Modules use this through pkg.ClockNow
-- and keep a local fallback only for standalone harness loads.
function pkg.ClockNow()
  local clock = rawget(_G, "time")
  if type(clock) == "function" then
    local ok, value = pcall(clock)
    if ok and type(value) == "number" then return value end
  end
  local osTbl = rawget(_G, "os")
  if type(osTbl) == "table" and type(osTbl.time) == "function" then
    local ok, value = pcall(osTbl.time)
    if ok and type(value) == "number" then return value end
  end
  return 0
end

-- Guarded frame creation for this file's two loader frames (audit round 2,
-- B23): the theme's kit when it is there, a pcall'd CreateFrame otherwise —
-- this file loads BEFORE Theme.lua, so the kit is resolved at call time and
-- a client that refuses a template still gets a usable frame.
local function newLoaderFrame()
  local T = pkg.Theme
  if type(T) == "table" and type(T.NewFrame) == "function" then
    local f = T.NewFrame("Frame", nil, nil)
    if type(f) == "table" then return f end
  end
  if type(CreateFrame) ~= "function" then return nil end
  local ok, f = pcall(CreateFrame, "Frame")
  if ok and type(f) == "table" then return f end
  return nil
end

-- TOC metadata, provider chain (t_5507a0ba).
--
-- On the Forever 16001 client the global GetAddOnMetadata does not exist,
-- so /mpack status printed "version unknown / interface unknown" for a
-- perfectly good TOC. The modern surface is C_AddOns.GetAddOnMetadata;
-- the legacy global is the fallback. Both are pcall'd and both must
-- return a non-empty string — with one exception: the Interface field,
-- which this client's providers hand back as a NUMBER, is stringified
-- below. The provider is resolved at CALL time —
-- a client (or a test stub) that adds or removes either one after load
-- must be honoured, never cached.
function pkg.GetAddOnMeta(addon, field)
  if type(C_AddOns) == "table" and type(C_AddOns.GetAddOnMetadata) == "function" then
    local ok, val = pcall(C_AddOns.GetAddOnMetadata, addon, field)
    -- The Interface field comes back as a NUMBER from this provider on
    -- the 16001 client (16001, not "16001" — probed live Dec 7, when
    -- /mp status printed "interface unknown" over a TOC declaring
    -- 16001). Stringify that one field's number; every other field
    -- keeps the string-only guard below — a numeric Version is not
    -- metadata (status_meta_spec case (g)).
    if ok and type(val) == "number" and field == "Interface" then
      val = tostring(val)
    end
    if ok and type(val) == "string" and val ~= "" then
      -- @project-version@ is substituted by the packager; a source checkout has
      -- not been through it, and printing the raw token in /mp help reads as a bug.
      if val:find("^@.*@$") then return "dev" end
      return val
    end
  end
  if type(GetAddOnMetadata) == "function" then
    local ok, val = pcall(GetAddOnMetadata, addon, field)
    -- The same numeric-Interface shape on the legacy path, stringified
    -- the same way, so the two providers can never disagree about it.
    if ok and type(val) == "number" and field == "Interface" then
      val = tostring(val)
    end
    if ok and type(val) == "string" and val ~= "" then
      -- The legacy path hands back the raw token too (audit round 2, B11):
      -- the same @...@ -> dev mapping the modern branch makes, so the two
      -- provider paths can never disagree about a source checkout.
      if val:find("^@.*@$") then return "dev" end
      return val
    end
  end
  return nil
end

-- Pack version from the TOC, via GetAddOnMeta. Nil-safe: a missing provider
-- or an empty string returns nil rather than a stale hardcoded string.
--
-- This is the ONE place the tag's "v" is taken off (card t_c02c1643). The
-- packager substitutes the TOC's `## Version:` line from the git TAG, so a
-- tagged build arrives as "v0.3.12-beta" — the tag's own leading v included —
-- while a hand-edited TOC has none. Removing it here means every caller can add
-- its own convention (the window header prefixes "v", the Options footer
-- prefixes " v") without asking whether a v is already there. Two consumers
-- each guessed instead, and the footer read "MightiePack vv0.3.12-beta"; the
-- next consumer someone wrote would have doubled it too.
--
-- A source-checkout token (@project-version@) is not a version: it answers
-- "dev" here, the same word GetAddOnMeta's modern path already returns, so the
-- two provider paths agree and no caller can print "@project-version@" back.
function pkg.PackVersion()
  if type(pkg.GetAddOnMeta) ~= "function" then
    return nil
  end
  local ok, val = pcall(pkg.GetAddOnMeta, pkg.addonName or "MightiePack", "Version")
  if not ok or type(val) ~= "string" then
    return nil
  end
  val = val:gsub("^%s+", ""):gsub("%s+$", "")
  if val == "" then return nil end
  -- The packager's unsubstituted token: a dev build, not a version string.
  if val:find("^@.*@$") then return "dev" end
  val = val:gsub("^[vV]", "")
  if val == "" then return nil end
  return val
end

-- The display label for a version — the ONE rule for a leading "v", called by
-- every surface that prints one (the window header, the Options footer).
--
-- A version gets exactly one "v" in front of it; `dev` gets none, because dev
-- is a state, not a version. The tag's own v is already off by the time a
-- string arrives here: pkg.PackVersion() above strips it once, for every
-- caller (card t_c02c1643). The strip below is the guard for a caller that
-- hands this function an un-normalised string, not a second fix — do not add
-- another.
--
-- This rule used to live in Window.lua as a local, so the header and the footer
-- each owned half of one convention and disagreed on the dev case: the header
-- read `dev`, the footer `MightiePack vdev` (card t_60042e97). One function,
-- one convention, both callers — a surface that needs a version label calls
-- this; it does not re-derive the rule.
function pkg.VersionLabel(ver)
  if type(ver) ~= "string" then return nil end
  local s = ver:gsub("^%s+", ""):gsub("%s+$", "")
  if s == "" then return nil end
  -- Neither shape of a source checkout is a version to put a v in front of:
  -- the legacy metadata path hands back the raw token, the modern one "dev"
  -- (and PackVersion answers both as "dev" now).
  if s == "dev" or s:find("@project-version@", 1, true) then return "dev" end
  s = s:gsub("^[vV]", "")
  if s == "" then return nil end
  return "v" .. s
end

--- Arm a self-loading event watcher (audit Bruce-P4). Six modules
--- carried the same skeleton — a boot frame listening for this addon's
--- ADDON_LOADED, then an event frame registering the module's events,
--- then the boot frame letting go. It lives here once; a module states
--- only what varies:
---   spec.events     plain events for the event frame
---   spec.unitEvents unit events (registered for "player")
---   spec.onBoot     called with the boot frame as it is created
---   spec.onLoaded   called on ADDON_LOADED, before the event frame
---   spec.onArmed    called with the event frame before registration
---   spec.onEvent    the event frame's OnEvent body
--- Every client call is guarded; a client that refuses a frame simply
--- never arms the watcher, exactly as each copy behaved on its own.
function pkg.WatchEvents(spec)
  if type(spec) ~= "table" or type(spec.onEvent) ~= "function" then return end
  local cf = rawget(_G, "CreateFrame")
  if type(cf) ~= "function" then return end
  local okB, boot = pcall(cf, "Frame")
  if not (okB and type(boot) == "table") then return end
  if type(spec.onBoot) == "function" then spec.onBoot(boot) end
  if type(boot.RegisterEvent) == "function" then
    pcall(boot.RegisterEvent, boot, "ADDON_LOADED")
  end
  if type(boot.SetScript) ~= "function" then return end
  pcall(boot.SetScript, boot, "OnEvent", function(_, event, arg1)
    if event ~= "ADDON_LOADED" or arg1 ~= (pkg.addonName or "MightiePack") then return end
    if type(spec.onLoaded) == "function" then spec.onLoaded() end
    local okE, evf = pcall(cf, "Frame")
    if okE and type(evf) == "table" and type(evf.RegisterEvent) == "function" then
      if type(spec.onArmed) == "function" then spec.onArmed(evf) end
      for _, ev in ipairs(spec.events or {}) do
        pcall(evf.RegisterEvent, evf, ev)
      end
      if type(evf.RegisterUnitEvent) == "function" then
        for _, ue in ipairs(spec.unitEvents or {}) do
          pcall(evf.RegisterUnitEvent, evf, ue, "player")
        end
      end
      if type(evf.SetScript) == "function" then
        pcall(evf.SetScript, evf, "OnEvent", function(...)
          spec.onEvent(...)
        end)
      end
    end
    if type(boot.UnregisterEvent) == "function" then
      pcall(boot.UnregisterEvent, boot, "ADDON_LOADED")
    end
  end)
end

--- The pack's one combat read (audit S4-01 / Tinker C04 / DeepSeek F9).
--- Thirteen pack-owned copies of this read shared the shape
--- `return ok and res == true`, so a read that THREW answered "not in
--- combat" — the exact failure the vendored layer's VB-1 rule exists to
--- prevent (ChestAdvisor's scan() and totalsCombatNow()): a read that
--- throws is treated as combat, because the cost of a wrong "not combat"
--- is the guarded work running mid-fight against secret values. Both
--- reads are made, lockdown first, then UnitAffectingCombat ("player") —
--- Forever may return secret combat-stat numbers while lockdown is
--- missing or false. A function that does not exist is SKIPPED, not
--- treated as evidence either way (the vendored shape): on the real
--- client both always exist, and answering "combat" forever on a client
--- missing the globals would brick every guarded path instead of
--- guarding it. Always returns a boolean.
function pkg.InCombat()
  local fn = rawget(_G, "InCombatLockdown")
  if type(fn) == "function" then
    local ok, v = pcall(fn)
    if not ok or v then return true end
  end
  local uac = rawget(_G, "UnitAffectingCombat")
  if type(uac) == "function" then
    local ok, v = pcall(uac, "player")
    if not ok or v then return true end
  end
  return false
end

-- NodeTrail used to be the gathering module. It is its own addon now (card
-- t_75309c97), so the pack's default list holds Touchstone only. The
-- `modules.NodeTrail` key in an existing MightiePackDB is left exactly as it is:
-- the pack no longer has a module to read it, and dropping a saved key is not
-- this card's business.
-- Plug-and-play (owner ruling, Dec 19, 2026): every module starts ON for a
-- fresh install. A default only fills a key the user has never saved, so an
-- existing install keeps whatever it has -- nobody who turned a module off
-- gets it forced back on.
pkg.moduleDefaults = {
  Touchstone = true,
  Forager = true,
  OnTheGrind = true,
  NodeSparkles = true,
  CalmUI = false,
  Whispers = true,
  TownList = true,
}

function pkg.GetSettings()
  if MightiePackDB ~= nil and type(MightiePackDB) ~= "table" then
    -- A non-table SavedVariables value is corruption, not a fresh start
    -- (audit round 2, B15): keep the value under _corrupt, say so once in
    -- chat, and only then reset the store.
    local bad = MightiePackDB
    MightiePackDB = { _corrupt = bad }
    pkg.Print("MightiePackDB was not a table; the old value was kept under "
      .. "MightiePackDB._corrupt and the settings were reset.")
  end
  if type(MightiePackDB) ~= "table" then
    MightiePackDB = {}
  end
  if MightiePackDB.modules ~= nil and type(MightiePackDB.modules) ~= "table" then
    -- A non-table SUB-key gets the root's discipline (audit F6 /
    -- Hark S3-08): keep the value under _corrupt, say so once, and
    -- only then reset — the old shape replaced it silently and the
    -- module toggles vanished without a trace. Kept values do not
    -- nest: corrupting the same key twice overwrites the first
    -- kept value (true at every _corrupt site; Ara's group-8 note).
    local bad = MightiePackDB.modules
    MightiePackDB.modules = {}
    if type(MightiePackDB._corrupt) == "table" then
      MightiePackDB._corrupt.modules = bad
    elseif MightiePackDB._corrupt == nil then
      MightiePackDB._corrupt = { modules = bad }
    else
      MightiePackDB._corrupt = { kept = MightiePackDB._corrupt, modules = bad }
    end
    pkg.Print("MightiePackDB.modules was not a table; the old value was kept under "
      .. "MightiePackDB._corrupt.modules and the module toggles were reset.")
  end
  if type(MightiePackDB.modules) ~= "table" then
    MightiePackDB.modules = {}
  end
  for name, def in pairs(pkg.moduleDefaults or {}) do
    if MightiePackDB.modules[name] == nil then
      MightiePackDB.modules[name] = def
    end
  end
  return MightiePackDB
end

local f = newLoaderFrame() or {}
if type(f.RegisterEvent) == "function" then f:RegisterEvent("ADDON_LOADED") end
if type(f.SetScript) == "function" then f:SetScript("OnEvent", function(_, event, arg1)
  if event == "ADDON_LOADED" and arg1 == addonName then
    pkg.GetSettings()
    if type(pkg.EnableModules) == "function" then
      pkg.EnableModules()
    end
    if type(f.UnregisterEvent) == "function" then f:UnregisterEvent("ADDON_LOADED") end
  end
end) end

-- Protected-action reporter.
--
-- When the client refuses an addon call, it fires ADDON_ACTION_BLOCKED (or
-- _FORBIDDEN) with (addonName, functionName) and raises the modal
--   "<addon> has been blocked from an action only available to the Blizzard UI"
-- The modal never says WHICH function, and the taint log only flushes on a
-- clean exit — so without this the only way to identify the call is to guess.
-- The event arguments are public, so printing them answers it in one line.
--
-- Wording (2026-12-06): the blamed addon LEADS the body. The old body led
-- with the event name and buried the addon at the end, so a line reporting
-- Healium's block read at a skim as MightiePack being blocked — the only
-- name a skim catches is the pack's own print prefix. When the blamed
-- addon is this pack the line owns it just as plainly; the reporter does
-- not point elsewhere when the block is ours.
local guard = newLoaderFrame() or {}
-- One chat line per distinct (culprit, what, event) triple, per session
-- (audit O6): the client can fire the same block on every frame while the
-- player holds a key, and a reporter that repeats it is the flood it
-- reports. Keyed on the three printable values, so a different function
-- in the same addon — the useful information — still prints.
local reportedBlocks = {}
for _, ev in ipairs({ "ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN" }) do
  if type(guard.RegisterEvent) == "function" then
    pcall(guard.RegisterEvent, guard, ev)
  end
end
if type(guard.SetScript) == "function" then
  guard:SetScript("OnEvent", function(_, event, who, what)
    local culprit = tostring(who)
    local key = culprit .. "\31" .. tostring(what) .. "\31" .. tostring(event)
    if reportedBlocks[key] then return end
    reportedBlocks[key] = true
    if culprit == tostring(addonName) then
      pkg.Print(("%s was blocked by the client — a protected call was refused "
        .. "(function %s). That block is ours. [%s]")
        :format(culprit, tostring(what), tostring(event)))
    else
      pkg.Print(("%s was blocked by the client — a protected call was refused "
        .. "(function %s). MightiePack is only reporting this; "
        .. "the blocked addon is %s. [%s]")
        :format(culprit, tostring(what), culprit, tostring(event)))
    end
  end)
end

SLASH_MIGHTIEPACK1 = "/mightiepack"
SLASH_MIGHTIEPACK2 = "/mpack"
-- Card t_2d2c37b0 (the reshape): the alias table is now an explicit inventory.
-- Every slash this pack registers is listed here with the surface it opens, and
-- every retirement is listed with what replaced it. A dangling alias is worse
-- than a missing one: the player types the command they have used for months,
-- gets the generic usage text, and concludes the addon is broken.
--
-- Retired by this card (deliberately, listed here so it stays listed):
--
--   /nt, /nodetrail     LEFT the pack with NodeTrail (card t_75309c97). The
--                       standalone addon owns them; the pack registers neither.
--   /mp skindiag        a SUBCOMMAND, not an alias: it answered for the
--                       Skinning tab's diagnostics, which left with NodeTrail.
--                       It is not silently dropped — it answers with where the
--                       diagnostics went (see the handler below), because a
--                       player who typed it deserves a sentence, not usage text.
--
-- Still live, all of them landing on one of the window's two tabs:
--
--   /mp, /mpack, /mightiepack   -> Pack Settings
--   /up, /upgrade, /chestadvice, /ts,
--   /touchstone, /sf, /statforge -> Touchstone
--
-- The Touchstone aliases are registered by the vendored body and rerouted to
-- this window by Window/TouchstoneTab.lua's seam; this file does not re-register
-- them, it only names them, so the inventory and the code cannot disagree
-- silently (tests/slash_retirement_spec.lua checks both ends).
--
-- One more live subcommand, diagnostic rather than a surface:
--
--   /mp texcheck        Phase 2 groundwork: per art slot, whether this
--                       client carries the Blizzard texture ID the finish
--                       wants (Theme.lua's T.art) — the owner's one-screen
--                       verification before the art ships.
pkg.SlashAliases = {
  { aliases = { "/mightiepack", "/mpack", "/mp" }, tab = "settings", owner = "mightiepack" },
  { aliases = { "/up", "/upgrade", "/chestadvice", "/ts" }, tab = "touchstone", owner = "chestadvisor" },
  { aliases = { "/touchstone", "/sf", "/statforge" }, tab = "touchstone", owner = "touchstone" },
  -- On the Grind's own floating window (not a tab of the pack window);
  -- registered by the module's Enable, listed here so the inventory stays
  -- exhaustive (tests/slash_retirement_spec.lua).
  { aliases = { "/otg" }, window = "onTheGrind", owner = "onthegrind" },
  -- Whispers' own window; /mpw toggles it and `/mpw hide|reply|perf|comm|clear`
  -- are its subcommands. Registered by the module's Enable like /otg.
  -- (/wm is NOT ours: it is the client's World Marker secure command —
  -- SLASH_WORLD_MARKER1 → SecureCmdList.WORLD_MARKER, answered in the edit box
  -- before hash_SlashCmdList, so a typed "/wm" never reached the addon.)
  { aliases = { "/mpw" }, window = "whispers", owner = "whispers" },
  -- TownList's own floating window, opened with /shop (and /mp shop through
  -- the pack's dispatcher). Registered by the module's Enable like /otg.
  { aliases = { "/shop" }, window = "townlist", owner = "townlist" },
}

pkg.RetiredSlashAliases = {
  { alias = "/nt", reason = "moved out with NodeTrail (t_75309c97) — the standalone addon owns it" },
  { alias = "/nodetrail", reason = "moved out with NodeTrail (t_75309c97) — the standalone addon owns it" },
  { alias = "/mp skindiag", reason = "a subcommand for the Skinning tab's diagnostics, which left with NodeTrail" },
}

SLASH_MIGHTIEPACK3 = "/mp"

--- Slash-token ownership (audit T-R17).
---
--- WoW folds every SLASH_<COMMAND><N> global into one token table, and the
--- last addon to publish a token wins it silently. "/mp" is exactly the
--- sort of short alias another addon also picks, and a player who types it
--- then gets that other window with nothing anywhere saying who took it.
---
--- A token the client itself already answers for is just as lost.
---
--- Two of the client's own registries decide before the addon SLASH_* folding
--- ever runs, so an alias on one of them is as dead as an alias on a foreign
--- global:
---
---   IsSecureCmd(token)             the edit box returns from the secure
---                                 registry before hash_SlashCmdList. "/wm" is
---                                 the client's World Marker command
---                                 (SLASH_WORLD_MARKER1 → SecureCmdList.
---                                 WORLD_MARKER), so an addon SLASH_WM1 on it
---                                 never runs and cannot be reclaimed.
---   hash_ChatTypeInfoList[TOKEN]   chat types ("/say", "/yell", …) imported
---                                 from the same client slash table; also not
---                                 ours to take. One entry in it can be our
---                                 own: the client's slash-import loop copies
---                                 our SLASH_* token in after the first chat
---                                 parse, keyed by the token and valued with
---                                 the command key itself (SLASH_MPW1 = "/mpw"
---                                 → ["/MPW"] = "MPW"). Only a value matching
---                                 one of the pack's own SLASH_<KEY><N> command
---                                 keys means "our command", not a chat type —
---                                 ignore that entry so a later claim never
---                                 reads /mpw as colliding with itself. Any
---                                 other value is a real chat type, including
---                                 a canonical one modelled as
---                                 ["/SAY"] = "SAY".
---
--- Both lookups are guarded: IsSecureCmd may not exist (and may throw), and the
--- harness has neither table — then the check simply abstains. Returns the
--- owner label ("a secure command" / "a chat type") or nil.
local function packSlashCommandKeys(ourGlobals)
  local keys = {}
  local g = rawget(_G, "_G")
  if type(g) ~= "table" then g = _G end
  if type(g) ~= "table" then return keys end
  -- The aliases this pack publishes: pkg.SlashAliases names every one, and the
  -- modules that write their SLASH_<KEY><N> globals directly (Touchstone,
  -- On the Grind, TownList) are not in ourGlobals, so the published token is
  -- what marks their globals as ours.
  local aliases = {}
  local list = type(pkg) == "table" and pkg.SlashAliases or nil
  if type(list) == "table" then
    for _, entry in ipairs(list) do
      local names = type(entry) == "table" and entry.aliases or nil
      if type(names) == "table" then
        for _, alias in ipairs(names) do
          if type(alias) == "string" then aliases[alias:lower()] = true end
        end
      end
    end
  end
  for name, value in pairs(g) do
    if type(name) == "string" and type(value) == "string" then
      local base = name:match("^SLASH_([%w_]+)%d+$")
      if base ~= nil
        and ((type(ourGlobals) == "table" and ourGlobals[name]) or aliases[value:lower()]) then
        keys[base] = true
      end
    end
  end
  return keys
end

local function clientSlashOwner(token, ourGlobals)
  local want = tostring(token or ""):lower()
  if want == "" then return nil end
  local secure = rawget(_G, "IsSecureCmd")
  if type(secure) == "function" then
    local ok, claimed = pcall(secure, want)
    if ok and claimed then return "a secure command" end
  end
  local types = rawget(_G, "hash_ChatTypeInfoList")
  if type(types) == "table" then
    local key = want:upper()
    local upper = rawget(_G, "strupper")
    if type(upper) == "function" then
      local ok, up = pcall(upper, want)
      if ok and type(up) == "string" and up ~= "" then key = up end
    end
    local imported = types[key]
    if imported ~= nil then
      -- Self-import (see the header comment): the client's slash-import loop
      -- writes our own token into this table with the command key as its
      -- value (["/MPW"] = "MPW"). Only a value that names one of the pack's
      -- own SLASH_<KEY><N> command keys is ours; a value that cannot be
      -- read/normalised, or names anything else (["/SAY"] = "SAY"), is a real
      -- chat type.
      local okUp, owner = pcall(string.upper, imported)
      local keys = packSlashCommandKeys(ourGlobals)
      if not okUp or type(owner) ~= "string" or not keys[owner] then
        return "a chat type"
      end
    end
  end
  return nil
end

--- Before keeping a claim, look for a foreign SLASH_* global publishing the
--- same token (the client lowercases, so the comparison does) — or for the
--- client's own tables answering for it — and withdraw ours if one answers,
--- with one chat line naming the owner, not a silent no-op. The long aliases
--- go through the same test: a rule that only guards the short one would be a
--- bug waiting for the next alias. Returns the owner (global name, or the
--- client owner label), the claimant count, and true when the client owns it.
local function slashTokenOwner(token, ourGlobals)
  local want = tostring(token or ""):lower()
  local g = rawget(_G, "_G")
  if type(g) ~= "table" then g = _G end
  if type(g) ~= "table" then return nil end
  local found, claimants = nil, 0
  for name, value in pairs(g) do
    if type(name) == "string" and name:sub(1, 6) == "SLASH_"
      and not ourGlobals[name]
      and type(value) == "string" and value:lower() == want then
      found = found or name
      claimants = claimants + 1
    end
  end
  if found then return found, claimants end
  local clientOwner = clientSlashOwner(want, ourGlobals)
  if clientOwner then return clientOwner, 0, true end
  return nil, 0
end

local slashClaims = {
  { global = "SLASH_MIGHTIEPACK1", token = "/mightiepack" },
  { global = "SLASH_MIGHTIEPACK2", token = "/mpack" },
  { global = "SLASH_MIGHTIEPACK3", token = "/mp" },
}

-- One list, not two. A claim added to slashClaims but forgotten here would be
-- read as a foreign global and the pack would withdraw its own alias.
local ourSlashGlobals = {}
for _, claim in ipairs(slashClaims) do
  ourSlashGlobals[claim.global] = true
end

--- The addon behind a foreign SLASH_* global, when its name can be matched.
---
--- The client names these SLASH_<COMMAND><N>, so an addon called Healium
--- publishes SLASH_HEALIUM1. Compared with everything but letters and digits
--- removed, against addons the client says are installed — and only then is a
--- name printed: a guessed name is worse than "another addon", because the one
--- thing this line is for is telling the player whose command they just typed.
--- MightiePack itself is excluded: a compatibility global like
--- SLASH_MIGHTIEPACK9 would otherwise be attributed to this addon.
local ownAddonName = tostring(addonName or ""):gsub("[^%w]", ""):lower()
local function addonForSlashGlobal(global)
  local base = tostring(global or ""):match("^SLASH_([%w_]+)%d+$")
  if not base then return nil end
  base = base:gsub("[^%w]", ""):lower()
  if base == "" or base == ownAddonName then return nil end
  local api = rawget(_G, "C_AddOns")
  local numFn = (type(api) == "table" and type(api.GetNumAddOns) == "function"
    and api.GetNumAddOns) or rawget(_G, "GetNumAddOns")
  local nameFn = (type(api) == "table" and type(api.GetAddOnName) == "function"
    and api.GetAddOnName) or rawget(_G, "GetAddOnName")
  if type(numFn) ~= "function" or type(nameFn) ~= "function" then return nil end
  local okN, count = pcall(numFn)
  if not okN or type(count) ~= "number" or count < 1 or count > 5000 then return nil end
  for i = 1, math.floor(count) do
    local okI, name = pcall(nameFn, i)
    if okI and type(name) == "string" and name ~= "" then
      local norm = name:gsub("[^%w]", ""):lower()
      if norm == base and norm ~= ownAddonName then return name end
    end
  end
  return nil
end

-- Withdraw first, then speak: the line has to recommend a token this pack
-- still owns, so which ones survive has to be known before it is written.
-- Recommending "/mp" while withdrawing "/mp" was the first shape of this
-- guard, and it told the player to type the command it had just given up.
local keptSlashTokens = {}
for _, claim in ipairs(slashClaims) do
  local owner, claimants, clientOwned = slashTokenOwner(claim.token, ourSlashGlobals)
  if owner then
    claim.owner = owner
    claim.claimants = claimants
    claim.clientOwned = clientOwned
    _G[claim.global] = nil
  else
    keptSlashTokens[#keptSlashTokens + 1] = claim.token
  end
end
for _, claim in ipairs(slashClaims) do
  if claim.owner then
    -- Two globals can publish the same token, and the client exposes no way to
    -- learn which handler it bound. Naming one of them would assert an owner
    -- the pack cannot know, and pairs() order can make that name differ
    -- between installs — so more than one claimant reads as "another addon".
    -- A client-owned token has no addon to name: it names the client's own
    -- registry instead (a secure command / a chat type).
    local culprit
    if claim.clientOwned then
      culprit = "the game (" .. claim.owner .. ")"
    else
      local addon = ((claim.claimants or 1) == 1)
        and addonForSlashGlobal(claim.owner) or nil
      culprit = addon and ("the addon " .. addon) or nil
    end
    -- No promise of a route this pack cannot keep: it ships no keybind and no
    -- minimap button of its own (the only button belongs to Touchstone, which
    -- ships off and can be inert or hidden), so when every alias is gone the
    -- honest line is that every alias is gone.
    local advice = (#keptSlashTokens > 0)
      and ("Use " .. table.concat(keptSlashTokens, " or ") .. ".")
      or "No alias of its own is left."
    pkg.Print(("%s is already registered by %s, so MightiePack will not take it "
      .. "over. %s"):format(claim.token,
      culprit or "another addon", advice))
  end
end

--- Publish a module-owned slash alias through the same ownership guard the
--- pack's own aliases go through (audit T-R17). One function writes the
--- SLASH_<KEY>1 global and the SlashCmdList handler, and withdraws both — with
--- one chat line — when the token is already taken: by another addon's
--- SLASH_* global, by a secure command (IsSecureCmd) or by a client chat type
--- (hash_ChatTypeInfoList). A withdrawn alias says so instead of failing
--- silently: a player who types it and gets the game's handler (or none) has
--- to be told why. Returns true when the alias is ours.
function pkg.ClaimSlashToken(key, token, handler, advice)
  key = tostring(key or "")
  if key == "" or type(token) ~= "string" or type(handler) ~= "function" then
    return false
  end
  local global = "SLASH_" .. key .. "1"
  local owner, claimants, clientOwned = slashTokenOwner(token, ourSlashGlobals)
  if owner then
    if ourSlashGlobals[global] then
      local list = rawget(_G, "SlashCmdList")
      if type(list) == "table" then list[key] = nil end
      _G[global] = nil
    end
    local culprit
    if clientOwned then
      culprit = "the game (" .. owner .. ")"
    else
      local addon = ((claimants or 1) == 1) and addonForSlashGlobal(owner) or nil
      culprit = addon and ("the addon " .. addon) or nil
    end
    pkg.Print(("%s is already registered by %s, so MightiePack will not take it "
      .. "over. %s"):format(token, culprit or "another addon",
      type(advice) == "string" and advice or "No alias of its own is left."))
    return false
  end
  _G[global] = token
  -- Ours now: the load-time scan above already ran, but a second claim (or a
  -- re-register) must never read our own global as a foreign claimant.
  ourSlashGlobals[global] = true
  local list = rawget(_G, "SlashCmdList")
  if type(list) ~= "table" then
    list = {}
    _G.SlashCmdList = list
  end
  list[key] = function(msg)
    handler(msg)
  end
  return true
end

--- The command the usage text points at. `/mpack` while it is still ours,
--- otherwise the first alias that survived — a playbook that lists a command
--- the player cannot type is not help. Nil-safe at every use: the usage block
--- falls back to `/mpack` when this file was not the one that computed it.
pkg.SlashCommand = nil
for _, claim in ipairs(slashClaims) do
  if not claim.owner then
    if claim.token == "/mpack" then
      pkg.SlashCommand = "/mpack"
      break
    end
    pkg.SlashCommand = pkg.SlashCommand or claim.token
  end
end

--- The shortest alias still owned, for text that already said `/mp`. Kept
--- separate from pkg.SlashCommand so those prompts read exactly as they did
--- before on a clean client instead of quietly switching to `/mpack` — the
--- player is told the command they already type, and only a lost `/mp`
--- changes the wording.
pkg.SlashCommand = pkg.SlashCommand or "/mpack"
pkg.SlashShort = nil
for _, claim in ipairs(slashClaims) do
  if not claim.owner and claim.token == "/mp" then
    pkg.SlashShort = "/mp"
    break
  end
end
pkg.SlashShort = pkg.SlashShort or pkg.SlashCommand
-- In the total-loss case (every alias foreign) both fields end up naming
-- `/mpack`, which the pack no longer owns. Nothing can be done about it — no
-- alias was kept to name — and it is unreachable in practice, because with no
-- alias left no SLASH_* global dispatches to this handler.

--- Is the standalone NodeTrail addon installed on this client?
---
--- NodeTrail moved out of the pack (card t_75309c97). The pack does not load,
--- read or write anything of NodeTrail's any more, but it does keep declaring
--- `NodeTrailDB` for one migration window: that declaration is what lets a
--- player's herb and skinning history be read by the game and carried into
--- NodeTrail.lua on the first login with both addons installed. When NodeTrail
--- is present, the pack's help points at it instead of answering for it.
---
--- Folder existence, not load state: `MightiePack` sorts before `NodeTrail`, so
--- at our load time IsAddOnLoaded is false even when the player has it. This is
--- the same provider chain Modules/Touchstone/Bootstrap.lua uses, and `false`
--- (not nil) only when a detector actually answered.
function pkg.NodeTrailInstalled()
  local api = rawget(_G, "C_AddOns")
  if type(api) == "table" and type(api.DoesAddOnExist) == "function" then
    local ok, exists = pcall(api.DoesAddOnExist, "NodeTrail")
    if ok then return exists and true or false end
  end
  local info = rawget(_G, "GetAddOnInfo")
  if type(info) == "function" then
    local ok, name = pcall(info, "NodeTrail")
    if ok then return name ~= nil end
  end
  local loaded = rawget(_G, "IsAddOnLoaded")
  if type(loaded) == "function" then
    local ok, on = pcall(loaded, "NodeTrail")
    if ok then return on and true or false end
  end
  -- No detector answered (audit round 2, B12): that is "could not tell",
  -- not "not installed" — nil, and the status line prints unknown.
  return nil
end

--- Live-model diagnostic probe for `/mp status` (Phase 3 verification).
--- Reads Physical, Tank, and Caster `ReadTotals()` out of combat (each reader
--- screens secret values and serves its cached snapshot in combat) and formats
--- one paste-friendly line showing exactly what Forever's APIs returned.
function pkg.ModelsProbeLine()
  local M = pkg.Models
  if type(M) ~= "table" then return nil end
  local V = rawget(_G, "Verdict")
  local regCount = (type(V) == "table" and type(V.models) == "table") and #V.models or 0

  local spec = nil
  local uc = rawget(_G, "UnitClass")
  if type(uc) == "function" then
    local okC, _, tok = pcall(uc, "player")
    if okC and type(tok) == "string" and tok ~= "" then
      spec = { class = tok }
      local ca = rawget(_G, "ChestAdvisor")
      if type(ca) == "table" and type(ca.gearForKey) == "function" then
        local okK, key = pcall(ca.gearForKey)
        if okK and type(key) == "string" and key ~= "" then
          spec.weightsKey = key
        end
      end
    end
  end

  local function fmtNum(v, decimals)
    if type(v) ~= "number" or v ~= v then return "?" end
    if decimals and decimals > 0 then
      return string.format("%." .. tostring(decimals) .. "f", v)
    end
    return string.format("%.0f", v)
  end

  local parts = {}
  if type(M.Physical) == "table" and type(M.Physical.ReadTotals) == "function" then
    if M.Physical.ENABLED == false then
      parts[#parts + 1] = "phys[off]"
    else
      local ok, s = pcall(M.Physical.ReadTotals, spec)
      if ok and type(s) == "table" then
        parts[#parts + 1] = ("phys[AP %s, dps %s, crit %s%%, hit %s%%]"):format(
          fmtNum(s.attackPower, 0), fmtNum(s.weaponDps, 1),
          fmtNum(s.crit, 1), fmtNum(s.hit, 1))
      else
        parts[#parts + 1] = "phys[unavailable]"
      end
    end
  end
  if type(M.Tank) == "table" and type(M.Tank.ReadTotals) == "function" then
    if M.Tank.ENABLED == false then
      parts[#parts + 1] = "tank[off]"
    else
      local ok, s = pcall(M.Tank.ReadTotals, spec)
      if ok and type(s) == "table" then
        parts[#parts + 1] = ("tank[HP %s, arm %s, def %s, d/p/b %s/%s/%s%% bv %s]"):format(
          fmtNum(s.hpMax, 0), fmtNum(s.armor, 0), fmtNum(s.defense, 0),
          fmtNum(s.dodge, 1), fmtNum(s.parry, 1), fmtNum(s.blockChance, 1),
          fmtNum(s.blockValue, 0))
      else
        local why = type(M.Tank._lastReason) == "string" and M.Tank._lastReason ~= ""
          and (": " .. M.Tank._lastReason) or ""
        parts[#parts + 1] = "tank[unavailable" .. why .. "]"
      end
    end
  end
  if type(M.Caster) == "table" and type(M.Caster.ReadTotals) == "function" then
    if M.Caster.ENABLED == false then
      parts[#parts + 1] = "caster[off]"
    else
      local ok, s = pcall(M.Caster.ReadTotals, spec)
      if ok and type(s) == "table" then
        parts[#parts + 1] = ("caster[SP %s, crit %s%%, hit %s%%, haste %s%%]"):format(
          fmtNum(s.spellPower, 0), fmtNum(s.crit, 1),
          fmtNum(s.hit, 1), fmtNum(s.haste, 1))
      else
        parts[#parts + 1] = "caster[unavailable]"
      end
    end
  end
  if type(M.Healer) == "table" and type(M.Healer.ReadTotals) == "function" then
    if M.Healer.ENABLED == false then
      parts[#parts + 1] = "heal[off]"
    else
      local ok, s = pcall(M.Healer.ReadTotals, spec)
      if ok and type(s) == "table" then
        parts[#parts + 1] = ("heal[mana %s, +heal %s, crit %s%%, haste %s%%]"):format(
          fmtNum(s.manaPool, 0), fmtNum(s.bonusHealing, 0),
          fmtNum(s.crit, 1), fmtNum(s.haste, 1))
      else
        local why = type(M.Healer._lastReason) == "string" and M.Healer._lastReason ~= ""
          and (": " .. M.Healer._lastReason) or ""
        parts[#parts + 1] = "heal[unavailable" .. why .. "]"
      end
    end
  end
  if #parts == 0 then return nil end
  return ("models (%d registered): %s"):format(regCount, table.concat(parts, " | "))
end

SlashCmdList.MIGHTIEPACK = function(msg)
  local raw = (msg or ""):match("^%s*(.-)%s*$") or ""
  -- `rest` is the SECOND capture: `local x = s:match(...)` takes only
  -- the first capture back, which would be the command word itself.
  local first, rest = raw:match("^(%S+)%s*(.*)$")
  first = (first or ""):lower()
  rest = (rest or ""):match("^%s*(.-)%s*$") or ""
  if first == "" or first == "options" or first == "config" then
    if type(pkg.OpenOptions) == "function" then
      pkg.OpenOptions()
    end
  elseif first == "status" then
    -- t_e9996745: identity header so `/mpack status` output is a
    -- self-describing bug report: addon version + Interface (both from the
    -- TOC via GetAddOnMetadata("MightiePack", ...)), client build number
    -- (select(4, GetBuildInfo())) plus the full GetBuildInfo() version
    -- string, current locale, and whether GatherMate2 is loaded.
    -- Every API is guarded against a missing function AND a nil/empty
    -- return: this file must print "unknown" and never error in an
    -- environment where the stub does not define the globals at all
    -- (umbrella_spec defines none of them).
    -- t_5507a0ba: the provider chain (C_AddOns.GetAddOnMetadata, then the
    -- legacy global, then "unknown") lives in pkg.GetAddOnMeta because the
    -- Forever client has no global GetAddOnMetadata at all.
    -- The Interface read has one fallback the version read does not: on
    -- the Forever client C_AddOns.GetAddOnMetadata answers "Version" but
    -- returns nil for "Interface" even though the TOC declares 16001
    -- (probed live Dec 7 on the .84c beta — the .84b numeric widening in
    -- GetAddOnMeta never fires there, because there is no value to
    -- widen). When the metadata does not answer, the interface falls
    -- back to GetBuildInfo's 4th return in the STANDARD shape below,
    -- where that return is the tocversion — the same source BugReport's
    -- clientBits prints "interface 16001" from. The TOC stays the first
    -- source wherever it answers; the fallback only fills that proven
    -- gap. The split shape never falls back: its 4th return is the
    -- build, and printing it as the interface would be a wrong number
    -- wearing the right label.
    local function tocMeta(what)
      if type(pkg.GetAddOnMeta) ~= "function" then
        return nil
      end
      local ok, val = pcall(pkg.GetAddOnMeta, addonName, what)
      if ok and type(val) == "string" and val ~= "" then
        return val
      end
      return nil
    end
    -- The version line goes through PackVersion (audit round 2, B11): the
    -- one token strip, so a source checkout reads "dev" and a tagged build
    -- carries no doubled v, exactly as the header and footer print it.
    local packVer = nil
    if type(pkg.PackVersion) == "function" then
      local okV, v = pcall(pkg.PackVersion)
      if okV and type(v) == "string" and v ~= "" then packVer = v end
    end
    pkg.Print("version " .. (packVer or "unknown"))

    local iface = tocMeta("Interface")

    local build, clientVersion = "unknown", "unknown"
    if type(GetBuildInfo) == "function" then
      -- Both shapes this pack has met (audit round 2, B10 — the same split
      -- BugReport.lua's clientBits makes): the standard (version, build,
      -- date, tocversion), where the first return IS the version string,
      -- and the Forever split (major, minor, patch, build, ...).
      local ok, a, b, c, d = pcall(GetBuildInfo)
      if ok then
        if type(a) == "string" and a:find("%d+%.%d+") then
          clientVersion = a
          if b ~= nil and tostring(b) ~= "" then build = tostring(b) end
          -- The interface fallback (see the header comment): in THIS
          -- shape the 4th return is the tocversion. Only when the TOC
          -- metadata did not answer — it stays the designed source.
          if iface == nil and d ~= nil and tostring(d) ~= "" then
            iface = tostring(d)
          end
        elseif type(a) == "string" and type(b) == "string" and type(c) == "string"
          and a ~= "" and not a:find("%s") then
          if d ~= nil and tostring(d) ~= "" then build = tostring(d) end
          clientVersion = a .. "." .. b .. "." .. c .. "." .. build
        end
      end
    end

    local loc = "unknown"
    if type(GetLocale) == "function" then
      local ok, l = pcall(GetLocale)
      if ok and type(l) == "string" and l ~= "" then
        loc = l
      end
    end

    local gm2 = "unknown"
    -- GatherMate2 detection (audit T-B1 / O3): on the Forever client the
    -- global IsAddOnLoaded is nil even when the addon is loaded — the same
    -- provider gap NodeTrailInstalled documents above. Check the modern
    -- table first, then the legacy global, and say unknown only when
    -- neither answered. A provider that answers false IS an answer.
    local gm2Answered = false
    local addonApi = rawget(_G, "C_AddOns")
    if type(addonApi) == "table" and type(addonApi.IsAddOnLoaded) == "function" then
      local ok, loaded = pcall(addonApi.IsAddOnLoaded, "GatherMate2")
      if ok and loaded ~= nil then
        gm2 = loaded and "loaded" or "not loaded"
        gm2Answered = true
      end
    end
    if not gm2Answered then
      local loadedFn = rawget(_G, "IsAddOnLoaded")
      if type(loadedFn) == "function" then
        local ok, loaded = pcall(loadedFn, "GatherMate2")
        if ok and loaded ~= nil then
          gm2 = loaded and "loaded" or "not loaded"
        end
      end
    end

    pkg.Print(("interface %s, build %s, client %s, locale %s, GatherMate2: %s")
      :format(iface or "unknown", build, clientVersion, loc, gm2))

    -- NodeTrail was the only gathering module; it is its own addon now (card
    -- t_75309c97). The pack's own module list is Touchstone alone.
    for _, name in ipairs(pkg.moduleOrder or {}) do
      local def = pkg.modules and pkg.modules[name]
      if def then
        local okE, enabled = pcall(pkg.IsModuleEnabled, name)
        local state = (okE and enabled) and "on" or "off"
        local line = (def.title or name) .. ": " .. state
        if def.stub then
          line = line .. " (coming soon)"
        end
        if def.inert then
          -- M-03: the module refused to run — say so in its OWN word
          -- (def.inertWord, the same word Pack Settings shows), never the
          -- bare saved state.
          line = line .. " (" .. tostring(def.inertWord or "inactive") .. ")"
        elseif type(def.loadError) == "string" and def.loadError ~= "" then
          -- Enable threw: show the error text — a crash is not a quiet "off".
          line = line .. " (failed: " .. def.loadError .. ")"
        elseif def.refused then
          -- Enable returned false without raising (and set no inertWord).
          line = line .. " (not loaded)"
        elseif def.loaded then
          line = line .. " (loaded)"
        end
        pkg.Print(line)
      end
    end
    -- The window's own build state (Window.lua's W._error): the window
    -- is built lazily, behind a guard, so a client that refused it
    -- leaves the pack running with no house and no trace anywhere but
    -- here. Guarded like everything else in this branch: a build where
    -- Window.lua never loaded has no state to report.
    if type(pkg.Window) == "table" then
      local werr = pkg.Window._error
      if type(werr) == "string" and werr ~= "" then
        pkg.Print("window error: " .. werr)
      else
        pkg.Print("window error: none")
      end
      -- The window's other two standing error stores (round-2 audit
      -- B6): the last tab renderer's throw and the last Pack Settings
      -- build's throw. Both were written and never read — a throwing
      -- renderer or settings build showed a blank tab with the
      -- evidence in a field nobody looked at. Same shape as the
      -- window error above: the standing state, or "none".
      local rerr = pkg.Window._renderError
      if type(rerr) == "string" and rerr ~= "" then
        pkg.Print("render error: " .. rerr)
      else
        pkg.Print("render error: none")
      end
      local serr = pkg.Window._settingsBuildError
      if type(serr) == "string" and serr ~= "" then
        pkg.Print("settings error: " .. serr)
      else
        pkg.Print("settings error: none")
      end
    end
    -- The turn-in XP overlay's probe line (Modules/XpOverlay): which XP
    -- bar frame discovery found on this client, or that none was found
    -- — the fail-quiet feature's one diagnostic, reported here because
    -- /mp status is the pack's probe surface. Guarded like everything
    -- else in this branch: the feature's file may not have loaded.
    if type(pkg.XpOverlayProbeLine) == "function" then
      local ok, line = pcall(pkg.XpOverlayProbeLine)
      if ok and type(line) == "string" and line ~= "" then
        pkg.Print(line)
      elseif not ok and type(pkg.ReportCaughtError) == "function" then
        pkg.ReportCaughtError("the /mp status probe (XP overlay)", line)
      end
    end
    if type(pkg.LootRollProbeLine) == "function" then
      local ok, line = pcall(pkg.LootRollProbeLine)
      if ok and type(line) == "string" and line ~= "" then
        pkg.Print(line)
      elseif not ok and type(pkg.ReportCaughtError) == "function" then
        pkg.ReportCaughtError("the /mp status probe (loot roll)", line)
      end
    end
    if type(pkg.QuestRewardsProbeLine) == "function" then
      local ok, line = pcall(pkg.QuestRewardsProbeLine)
      if ok and type(line) == "string" and line ~= "" then
        pkg.Print(line)
      elseif not ok and type(pkg.ReportCaughtError) == "function" then
        pkg.ReportCaughtError("the /mp status probe (quest rewards)", line)
      end
    end
    if type(pkg.OffSpecProbeLine) == "function" then
      local ok, line = pcall(pkg.OffSpecProbeLine)
      if ok and type(line) == "string" and line ~= "" then
        pkg.Print(line)
      elseif not ok and type(pkg.ReportCaughtError) == "function" then
        pkg.ReportCaughtError("the /mp status probe (off-spec)", line)
      end
    end
    if type(pkg.ModelsProbeLine) == "function" then
      local ok, line = pcall(pkg.ModelsProbeLine)
      if ok and type(line) == "string" and line ~= "" then
        pkg.Print(line)
      elseif not ok and type(pkg.ReportCaughtError) == "function" then
        pkg.ReportCaughtError("the /mp status probe (models)", line)
      end
    end
    if type(pkg.SpiritCalProbeLine) == "function" then
      local ok, line = pcall(pkg.SpiritCalProbeLine)
      if ok and type(line) == "string" and line ~= "" then
        pkg.Print(line)
      elseif not ok and type(pkg.ReportCaughtError) == "function" then
        pkg.ReportCaughtError("the /mp status probe (Spirit calibration)", line)
      end
    end
    if type(pkg.TruthLayerProbeLine) == "function" then
      local ok, line = pcall(pkg.TruthLayerProbeLine)
      if ok and type(line) == "string" and line ~= "" then
        pkg.Print(line)
      elseif not ok and type(pkg.ReportCaughtError) == "function" then
        pkg.ReportCaughtError("the /mp status probe (Truth Layer)", line)
      end
    end
    -- The source layer's counters (Modules/Sources): how much of what the pack
    -- can see it can actually explain, and how often this client was willing to
    -- name a loot source at all. That second number is what the next phase is
    -- built on, so it prints here rather than living in a file nobody opens.
    if type(pkg.SourcesProbeLine) == "function" then
      local ok, line = pcall(pkg.SourcesProbeLine)
      if ok and type(line) == "string" and line ~= "" then
        pkg.Print(line)
      elseif not ok and type(pkg.ReportCaughtError) == "function" then
        pkg.ReportCaughtError("the /mp status probe (sources)", line)
      end
    end
    if type(pkg.GearRadarProbeLine) == "function" then
      local ok, line = pcall(pkg.GearRadarProbeLine)
      if ok and type(line) == "string" and line ~= "" then
        pkg.Print(line)
      elseif not ok and type(pkg.ReportCaughtError) == "function" then
        pkg.ReportCaughtError("the /mp status probe (Gear Radar)", line)
      end
    end
    if type(pkg.HearthProbeLine) == "function" then
      local ok, line = pcall(pkg.HearthProbeLine)
      if ok and type(line) == "string" and line ~= "" then
        pkg.Print(line)
      elseif not ok and type(pkg.ReportCaughtError) == "function" then
        pkg.ReportCaughtError("the /mp status probe (Hearth)", line)
      end
    end
    if type(pkg.AuctionUpgradesProbeLine) == "function" then
      local ok, line = pcall(pkg.AuctionUpgradesProbeLine)
      if ok and type(line) == "string" and line ~= "" then
        pkg.Print(line)
      elseif not ok and type(pkg.ReportCaughtError) == "function" then
        pkg.ReportCaughtError("the /mp status probe (AH upgrades)", line)
      end
    end
    if type(pkg.PlannerProbeLine) == "function" then
      local ok, line = pcall(pkg.PlannerProbeLine)
      if ok and type(line) == "string" and line ~= "" then
        pkg.Print(line)
      elseif not ok and type(pkg.ReportCaughtError) == "function" then
        pkg.ReportCaughtError("the /mp status probe (Planner)", line)
      end
    end
    if type(pkg.TownListProbeLine) == "function" then
      local ok, line = pcall(pkg.TownListProbeLine)
      if ok and type(line) == "string" and line ~= "" then
        pkg.Print(line)
      elseif not ok and type(pkg.ReportCaughtError) == "function" then
        pkg.ReportCaughtError("the /mp status probe (TownList)", line)
      end
    end
    -- The answer is read into a local, NOT through an and/or idiom
    -- (H-1): `cond and f() or nil` turns a false return into nil, so a
    -- detector that answered "not installed" printed as "installed
    -- state unknown" and the false branch below never ran. false,
    -- true and nil (could-not-tell) are three different answers.
    local ntInstalled = nil
    if type(pkg.NodeTrailInstalled) == "function" then
      ntInstalled = pkg.NodeTrailInstalled()
    end
    if ntInstalled == true then
      pkg.Print("NodeTrail: a separate addon, installed (/nt help for its commands)")
    elseif ntInstalled == false then
      pkg.Print("NodeTrail: a separate addon, not installed")
    else
      pkg.Print("NodeTrail: a separate addon, installed state unknown")
    end
  elseif first == "skindiag" or first == "herbs" or first == "skinning" then
    -- Retired by card t_2d2c37b0. These answered for the Herbs and Skinning
    -- tabs' diagnostics; both tabs left with NodeTrail (t_75309c97). The player
    -- gets a sentence naming where they went instead of the generic usage text:
    -- a retired command that shrugs is indistinguishable from a broken one.
    local nt = type(pkg.NodeTrailInstalled) == "function" and pkg.NodeTrailInstalled() == true
    pkg.Print((pkg.SlashShort or "/mp") .. " " .. first .. " moved out of the pack with NodeTrail.")
    if nt then
      pkg.Print("NodeTrail is installed here: /nt " .. first .. " (or /nt help).")
    else
      pkg.Print("Install NodeTrail (separate addon) for the herb and skinning diagnostics.")
    end
  elseif first == "home" or first == "hearth" then
    local W = pkg.Window
    if type(W) == "table" and type(W.Open) == "function" and type(W.SelectNav) == "function" then
      W.Open("touchstone")
      W.SelectNav("home")
    else
      pkg.Print("hearth home unavailable (Window module did not load)")
    end
  elseif first == "radar" or first == "gear" then
    local W = pkg.Window
    if type(W) == "table" and type(W.Open) == "function" and type(W.SelectNav) == "function" then
      W.Open("touchstone")
      W.SelectNav("radar")
    else
      pkg.Print("gear radar unavailable (Window module did not load)")
    end
  elseif first == "bug" then
    -- Same popup as the options-panel "Report a bug" button.
    if type(pkg.OpenBugReport) == "function" then
      pkg.OpenBugReport()
    else
      pkg.Print("bug report form unavailable (BugReport module did not load)")
    end
  elseif first == "texcheck" then
    -- Phase 2 groundwork (Dec 5, 2026): the finish's Blizzard art is
    -- referenced by file ID, and this client's file table is a fork's,
    -- not retail's — so the owner verifies every ID on HIS client in
    -- one screen before the art ships. One line per slot: the chosen
    -- ID, whether it loaded, the backup ID and its state, and what the
    -- window is therefore wearing. Read-only: it probes textures and
    -- prints; it changes nothing.
    local theme = pkg.Theme
    if type(theme) == "table" and type(theme.ArtReport) == "function" then
      pkg.Print("texcheck - Phase 2 art, probed on this client:")
      for _, line in ipairs(theme.ArtReport()) do
        pkg.Print("  " .. line)
      end
    else
      pkg.Print("texcheck unavailable (Theme module did not load)")
    end
  elseif first == "idea" then
    -- Same popup as the options-panel "Suggest an idea" button.
    -- Only the first token of the rest selects Area (e.g. `/mp idea
    -- nodetrail please` fills NodeTrail); extra words are ignored.
    if type(pkg.OpenIdeaReport) == "function" then
      pkg.OpenIdeaReport(rest)
    else
      pkg.Print("idea form unavailable (BugReport module did not load)")
    end
  elseif first == "offspec" then
    if type(pkg.OffSpec) == "table" and type(pkg.OffSpec.HandleSlash) == "function" then
      pkg.OffSpec.HandleSlash(rest)
    else
      pkg.Print("off-spec unavailable (OffSpec module did not load)")
    end
  elseif first == "cal" or first == "calibrate" then
    local tl = type(pkg.Models) == "table" and pkg.Models.TruthLayer or nil
    local sc = type(pkg.Models) == "table" and pkg.Models.SpiritCal or nil
    if type(tl) == "table" and type(tl.HandleSlash) == "function" then
      tl.HandleSlash(rest)
    elseif type(sc) == "table" and type(sc.HandleSlash) == "function" then
      sc.HandleSlash(rest)
    else
      pkg.Print("spirit calibration unavailable (SpiritCal module did not load)")
    end
  elseif first == "source" then
    -- The source layer's console surface (Modules/Sources). It is the only
    -- thing that may say where an item comes from, so the dispatch is here
    -- rather than on a second slash: one entry point, one vocabulary.
    if type(pkg.Sources) == "table" and type(pkg.Sources.HandleSlash) == "function" then
      pkg.Sources.HandleSlash(rest)
    else
      pkg.Print("sources unavailable (Sources module did not load)")
    end
  elseif first == "ah" then
    if type(pkg.AuctionUpgrades) == "table" and type(pkg.AuctionUpgrades.HandleSlash) == "function" then
      pkg.AuctionUpgrades.HandleSlash(rest)
    else
      pkg.Print("AH upgrades unavailable (AuctionUpgrades module did not load)")
    end
  elseif first == "plan" or first == "planner" then
    if type(pkg.Planner) == "table" and type(pkg.Planner.HandleSlash) == "function" then
      pkg.Planner.HandleSlash(rest)
    else
      pkg.Print("upgrade planner unavailable (Planner module did not load)")
    end
  elseif first == "shop" then
    -- TownList's console surface: the same handler /shop registers, so
    -- `/mp shop` and `/shop` can never disagree. Bare `/mp shop` toggles the
    -- list; `/mp shop add 5 Linen Cloth`, `auto on|off`, `all`, `clear`,
    -- `probe` route through the module's own handler.
    if type(pkg.TownList) == "table" and type(pkg.TownList.HandleSlash) == "function" then
      pkg.TownList.HandleSlash(rest)
    else
      pkg.Print("TownList unavailable (TownList module did not load)")
    end
  elseif first == "why" then
    local pi = pkg.ProofInspector or rawget(_G, "MightiePackProofInspector")
    if type(pi) ~= "table" then
      pkg.Print("proof inspector unavailable (ProofInspector module did not load)")
    elseif rest ~= "" and (rest:find("^|c") or rest:find("^|H") or rest:find("item:%d+")) then
      if type(pi.InspectLink) == "function" then
        pi.InspectLink(rest, { source = "slash" })
      end
    else
      if type(pi.InspectHovered) == "function" then
        pi.InspectHovered()
      end
    end
  elseif first == "ui" then
    local W = pkg.Window
    if type(W) == "table" and type(W.Open) == "function" then
      W.Open("calm_ui")
    else
      pkg.Print("Calm UI unavailable (Window module did not load)")
    end
  elseif first == "uiprobe" then
    local C = pkg.CalmUI
    if type(C) == "table" and type(C.Probe) == "table" and type(C.Probe.Run) == "function" then
      C.Probe.Run()
    else
      pkg.Print("Calm UI probe unavailable (Probe module did not load)")
    end
  else
    -- The historical line, from whichever alias the pack still owns:
    -- "/mpack ..." on a clean client, byte for byte what it always was.
    local cmd = pkg.SlashCommand or "/mpack"
    pkg.Print(cmd .. " [options|status]")
    pkg.Print(cmd .. " home — open the pack on the Home page (hearth works too)")
    pkg.Print(cmd .. " radar — open the pack on the Gear Radar page (gear works too)")
    pkg.Print(cmd .. " cal [status|clear|cancel] — measure your Spirit casting-regen slope")
    pkg.Print(cmd .. " source <link|id> — where this client says an item comes from (or `audit`)")
    pkg.Print(cmd .. " offspec [spec|off] — pick a secondary spec for off-spec upgrade hints")
    pkg.Print(cmd .. " ah — toggle or scan the Auction House upgrades panel")
    pkg.Print(cmd .. " plan [open|probe|status] — open Upgrade Planner or probe quest-log attribution")
    pkg.Print(cmd .. " shop — open the TownList shopping list (or /shop)")
    pkg.Print(cmd .. " why [itemlink] — open Why? Proof Inspector for hovered item or link")
    pkg.Print(cmd .. " texcheck — report which Phase 2 art textures this client carries")
    pkg.Print(cmd .. " bug — open the bug report form (no upload — copy and paste into Discord)")
    pkg.Print(cmd .. " idea — open the idea form (no upload — copy and paste into Discord)")
    if type(pkg.NodeTrailInstalled) == "function" and pkg.NodeTrailInstalled() == true then
      -- NodeTrail is its own addon. When it is installed, this pack points at
      -- it instead of pretending to answer for it.
      pkg.Print("NodeTrail is a separate addon now: /nt help")
    end
  end
end
