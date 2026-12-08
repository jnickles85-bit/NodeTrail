local addonName, pkg = ...

MightiePack = pkg
pkg.addonName = addonName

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

-- NodeTrail used to be the gathering module. It is its own addon now (card
-- t_75309c97), so the pack's default list holds Touchstone only. The
-- `modules.NodeTrail` key in an existing MightiePackDB is left exactly as it is:
-- the pack no longer has a module to read it, and dropping a saved key is not
-- this card's business.
pkg.moduleDefaults = {
  Touchstone = false,
  Forager = false,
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
for _, ev in ipairs({ "ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN" }) do
  if type(guard.RegisterEvent) == "function" then
    pcall(guard.RegisterEvent, guard, ev)
  end
end
if type(guard.SetScript) == "function" then
  guard:SetScript("OnEvent", function(_, event, who, what)
    local culprit = tostring(who)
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
}

pkg.RetiredSlashAliases = {
  { alias = "/nt", reason = "moved out with NodeTrail (t_75309c97) — the standalone addon owns it" },
  { alias = "/nodetrail", reason = "moved out with NodeTrail (t_75309c97) — the standalone addon owns it" },
  { alias = "/mp skindiag", reason = "a subcommand for the Skinning tab's diagnostics, which left with NodeTrail" },
}

SLASH_MIGHTIEPACK3 = "/mp"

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
    if type(IsAddOnLoaded) == "function" then
      local ok, loaded = pcall(IsAddOnLoaded, "GatherMate2")
      if ok then
        gm2 = loaded and "loaded" or "not loaded"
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
          -- EnableModules marks a refusing module as loaded; without this the
          -- status line would claim a module is running while it is inert.
          line = line .. " (inert - standalone Touchstone installed)"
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
  elseif first == "platediag" then
    -- Diagnostic (v0.3.79c-beta, instrumentation only): the current nav
    -- entry's plate, read live, plus the window build counters and a
    -- walk of every region the entry's button owns, with draw layers.
    -- Every value is pcall-guarded: a failing or missing API prints
    -- n/a and the command itself never errors. It changes nothing.
    local W = type(pkg.Window) == "table" and pkg.Window or {}
    local function diagStr(v)
      if v == nil then return "n/a" end
      return tostring(v)
    end
    local function callStr(obj, name)
      if type(obj) ~= "table" or type(obj[name]) ~= "function" then return "n/a" end
      local ok, v = pcall(obj[name], obj)
      if not ok or v == nil then return "n/a" end
      return tostring(v)
    end
    pkg.Print("platediag: tab=" .. tostring(W.current))
    -- Resolve the current nav entry the same way the nav painting code
    -- does (Window.lua's navActive): a page entry is current when the
    -- window is on its tab and the body is showing its page; a plain
    -- entry is current when the window is on its tab.
    local btn = nil
    if type(W.navButtons) == "table" and type(W.NAV) == "table" then
      for _, e in ipairs(W.NAV) do
        if type(e) == "table" and e.key then
          local active = false
          if e.page then
            if W.current == e.tab then
              local page = nil
              local SF = rawget(_G, "StatForge")
              if type(SF) == "table" and type(SF.ActiveTab) == "function" then
                local okP, p = pcall(SF.ActiveTab)
                if okP and type(p) == "string" then page = p end
              end
              if page ~= nil then
                active = (page == e.page)
              else
                active = (e.page == "upgrades")
              end
            end
          else
            active = (W.current == e.tab)
          end
          if active then
            btn = W.navButtons[e.key]
            break
          end
        end
      end
    end
    local plate = type(btn) == "table" and btn.artHi or nil
    if type(plate) ~= "table" then
      pkg.Print("  no plate")
      pkg.Print("  buildEntries=" .. tostring(W._diagBuildEntries)
        .. " buildRuns=" .. tostring(W._diagBuildRuns))
    else
      pkg.Print("  button=" .. tostring(btn) .. " plate=" .. tostring(plate))
      pkg.Print("  shown=" .. callStr(plate, "IsShown")
        .. " visible=" .. callStr(plate, "IsVisible"))
      pkg.Print("  alpha=" .. callStr(plate, "GetAlpha")
        .. " effectiveAlpha=" .. callStr(plate, "GetEffectiveAlpha"))
      local vc = "n/a,n/a,n/a,n/a"
      if type(plate.GetVertexColor) == "function" then
        local ok, r, g, b, a = pcall(plate.GetVertexColor, plate)
        if ok then
          vc = diagStr(r) .. "," .. diagStr(g) .. "," .. diagStr(b) .. "," .. diagStr(a)
        end
      end
      local sc = "none recorded"
      if type(plate._diagPlateColor) == "table" then
        local c = plate._diagPlateColor
        sc = diagStr(c.r) .. "," .. diagStr(c.g) .. "," .. diagStr(c.b) .. "," .. diagStr(c.a)
      end
      pkg.Print("  vertexColor=" .. vc .. " setColor=" .. sc)
      local parent = nil
      if type(plate.GetParent) == "function" then
        local ok, p = pcall(plate.GetParent, plate)
        if ok then parent = p end
      end
      pkg.Print("  parent=" .. diagStr(parent)
        .. " parentVisible=" .. callStr(parent, "IsVisible")
        .. " parentIsCurrentButton="
        .. (parent == nil and "n/a" or tostring(parent == btn)))
      local dl = "n/a,n/a"
      if type(plate.GetDrawLayer) == "function" then
        local ok, layer, sub = pcall(plate.GetDrawLayer, plate)
        if ok then dl = diagStr(layer) .. "," .. diagStr(sub) end
      end
      pkg.Print("  width=" .. callStr(plate, "GetWidth")
        .. " height=" .. callStr(plate, "GetHeight")
        .. " drawLayer=" .. dl)
      pkg.Print("  buildEntries=" .. tostring(W._diagBuildEntries)
        .. " buildRuns=" .. tostring(W._diagBuildRuns))
    end
    -- Region walk (diagnostic extension, v0.3.79c-beta): every region
    -- the current entry's button owns, then every region of any child
    -- frame it owns, each with its draw layer — so the plate's layer
    -- can be read next to whatever the client's backdrop built on the
    -- same button. The pack builds no backdrop regions itself (the
    -- backdrop is SetBackdrop on the button), so any backdrop texture
    -- in this walk is the client's own region. Read-only; guarded like
    -- everything above.
    if type(btn) == "table" then
      local function diagLayer(obj)
        if type(obj) ~= "table" or type(obj.GetDrawLayer) ~= "function" then
          return "n/a,n/a"
        end
        local ok, layer, sub = pcall(obj.GetDrawLayer, obj)
        if not ok then return "n/a,n/a" end
        return diagStr(layer) .. "," .. diagStr(sub)
      end
      local function diagRegions(frame)
        pkg.Print("  regionsOf=" .. tostring(frame)
          .. " level=" .. callStr(frame, "GetFrameLevel"))
        if type(frame) ~= "table" or type(frame.GetRegions) ~= "function" then
          return
        end
        local ok, regions = pcall(function() return { frame:GetRegions() } end)
        if not ok or type(regions) ~= "table" then return end
        for i, region in ipairs(regions) do
          local line = "  region " .. i
            .. " type=" .. callStr(region, "GetObjectType")
            .. " layer=" .. diagLayer(region)
            .. " shown=" .. callStr(region, "IsShown")
            .. " alpha=" .. callStr(region, "GetAlpha")
          if type(region) == "table"
            and type(region.GetObjectType) == "function" then
            local okT, otype = pcall(region.GetObjectType, region)
            if okT and otype == "Texture" then
              local vc2 = "n/a,n/a,n/a,n/a"
              if type(region.GetVertexColor) == "function" then
                local okV, r, g, b, a = pcall(region.GetVertexColor, region)
                if okV then
                  vc2 = diagStr(r) .. "," .. diagStr(g) .. ","
                    .. diagStr(b) .. "," .. diagStr(a)
                end
              end
              line = line .. " vertex=" .. vc2
              if type(region._diagPlateColor) == "table" then
                local c = region._diagPlateColor
                line = line .. " setColor=" .. diagStr(c.r) .. ","
                  .. diagStr(c.g) .. "," .. diagStr(c.b) .. ","
                  .. diagStr(c.a)
              end
            end
          end
          pkg.Print(line)
        end
      end
      pkg.Print("  buttonLevel=" .. callStr(btn, "GetFrameLevel"))
      diagRegions(btn)
      if type(btn.GetChildren) == "function" then
        local okC, children = pcall(function() return { btn:GetChildren() } end)
        if okC and type(children) == "table" then
          for _, child in ipairs(children) do
            if type(child) == "table" then diagRegions(child) end
          end
        end
      end
    end
  elseif first == "skindiag" or first == "herbs" or first == "skinning" then
    -- Retired by card t_2d2c37b0. These answered for the Herbs and Skinning
    -- tabs' diagnostics; both tabs left with NodeTrail (t_75309c97). The player
    -- gets a sentence naming where they went instead of the generic usage text:
    -- a retired command that shrugs is indistinguishable from a broken one.
    local nt = type(pkg.NodeTrailInstalled) == "function" and pkg.NodeTrailInstalled() == true
    pkg.Print("/mp " .. first .. " moved out of the pack with NodeTrail.")
    if nt then
      pkg.Print("NodeTrail is installed here: /nt " .. first .. " (or /nt help).")
    else
      pkg.Print("Install NodeTrail (separate addon) for the herb and skinning diagnostics.")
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
  else
    -- keep the historical usage line verbatim (existing callers/tests
    -- rely on it).
    pkg.Print("/mpack [options|status]")
    pkg.Print("/mpack texcheck — report which Phase 2 art textures this client carries")
    pkg.Print("/mpack bug — open the bug report form (no upload — copy and paste into Discord)")
    pkg.Print("/mpack idea — open the idea form (no upload — copy and paste into Discord)")
    if type(pkg.NodeTrailInstalled) == "function" and pkg.NodeTrailInstalled() == true then
      -- NodeTrail is its own addon. When it is installed, this pack points at
      -- it instead of pretending to answer for it.
      pkg.Print("NodeTrail is a separate addon now: /nt help")
    end
  end
end
