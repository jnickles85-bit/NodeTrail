-- MightiePack / LootRoll — Group Loot Roll Upgrade & Trade-off overlay.
--
-- Answers the dungeon roll-timer question where it is asked: when
-- GroupLootFrame1..4 pops up for a drop, judge the rolled item through
-- Touchstone's exact link-generic judge (ChestAdvisor._judgeQuestReward)
-- and stamp a clean UPGRADE (green arrow) or TRADE_OFF (amber mark) badge
-- on the roll frame's icon.
--
-- Guardrails (Forever / Midnight client):
--   1. ZERO DUPLICATED VERDICT MATH: delegates strictly to ChestAdvisor's
--      own judge, worn-link read, and spec builder.
--   2. ZERO COMMS / ZERO TOOLTIP TAINT: read-only local evaluation; never
--      writes addon chat, never touches GameTooltip, never calls SetScript
--      on Blizzard frames (HookScript only on GroupLootFrame OnShow/OnHide).
--   3. POOLED-FRAME SAFE: clears marks first on every refresh and clears
--      on OnHide / CANCEL_LOOT_ROLL / LOOT_ROLLS_COMPLETE so reused roll
--      frames never carry stale marks.
--   4. COMBAT & SECRET-VALUE SAFE: every client read is pcall'd and
--      screened via issecretvalue; if a draw call is refused during
--      combat lockdown, defers cleanly to PLAYER_REGEN_ENABLED.
--   5. LIVE SETTING: MightiePackDB.lootRoll.enabled (ON by default),
--      applied immediately from Pack Settings with no UI reload.

local addonName, pkg = ...

local LR = {}
pkg.LootRoll = LR

local MARK_SIZE = 18
local OS_PILL_W = 26
local OS_PILL_H = 13
local DEFAULT_MAX_FRAMES = 4
local HARD_MAX_FRAMES = 8

-- The verdict and off-spec colours are theme roles, not local constants
-- (audit A-08): the resolvers below read them from Theme.lua's palettes
-- and tokens. The literal copies that used to sit here — including a
-- pill-back fallback that no longer matched its own token — are gone.

LR._runtime = false
LR._refreshDeferred = false
LR._hookedFrames = {}
LR._state = {
  shown = 0,
  walked = 0,
  upgrades = 0,
  tradeoffs = 0,
  offspec = 0,
  refreshed = 0,
}

-- ── Safety helpers ────────────────────────────────────────────────────────
local function safeIsSecret(v)
  if v == nil then return false end
  local fn = rawget(_G, "issecretvalue")
  if type(fn) ~= "function" then return false end
  local ok, res = pcall(fn, v)
  return ok and res == true
end

-- Combat read (S4-01): delegates to the pack's one fail-closed helper,
-- pkg.InCombat (Core.lua). The local body below answers only when Core.lua
-- never loaded (a bare spec harness); it keeps the same fail-closed
-- polarity -- a throwing read counts as combat.
local function inCombat()
  if type(pkg.InCombat) == "function" then return pkg.InCombat() end
  local fn = rawget(_G, "InCombatLockdown")
  if type(fn) ~= "function" then return false end
  local ok, res = pcall(fn)
  if not ok or res then return true end
  return false
end

-- H6: evict the off-spec memo before a re-judge. Its key (the judgement
-- epoch) does not move when combat ends or when item data arrives, so a
-- verdict judged on a partially-withheld read would be replayed forever.
local function clearOffSpecCache()
  local off = pkg.OffSpec
  if type(off) == "table" and type(off.ClearCache) == "function" then
    pcall(off.ClearCache)
  end
end

local function frameIsShown(frame)
  if type(frame) ~= "table" or type(frame.IsShown) ~= "function" then return false end
  local ok, shown = pcall(frame.IsShown, frame)
  return ok and shown == true
end

local function maxRollFrames()
  local n = rawget(_G, "NUM_GROUP_LOOT_FRAMES")
  if type(n) == "number" and not safeIsSecret(n) and n >= 1 then
    local floored = math.floor(n)
    if floored > HARD_MAX_FRAMES then return HARD_MAX_FRAMES end
    return floored
  end
  return DEFAULT_MAX_FRAMES
end

--- True when at least one GroupLootFrame1..N is currently shown.
--- The item-data events are global: an auction, a tooltip or a world drop
--- loading fires them with no roll on screen, and the debounced re-judge (and
--- its OffSpec cache eviction) must not run for those.
local function hasShownRollFrame()
  local n = maxRollFrames()
  for i = 1, n do
    local frame = rawget(_G, "GroupLootFrame" .. i)
    if type(frame) == "table" and type(frame.IsShown) == "function" then
      local ok, shown = pcall(frame.IsShown, frame)
      if ok and shown then return true end
    end
  end
  return false
end

local function assetPath(name)
  local sf = rawget(_G, "StatForge")
  if type(sf) == "table" and type(sf.AssetPath) == "function" then
    local ok, path = pcall(sf.AssetPath, name)
    if ok and type(path) == "string" and path ~= "" then return path end
  end
  return "Interface\\AddOns\\" .. tostring(addonName or "MightiePack")
    .. "\\Modules\\Touchstone\\ChestAdvisor\\" .. tostring(name)
end

local function verdictColor(kind)
  local T = pkg.Theme
  if type(T) == "table" and type(T.R) == "function" then
    -- The ledger pair, by name. (This read warn until the A-08 review:
    -- no such token exists — the name is warning — and T.R answers a
    -- dead name with white and no error, so trade-off marks tinted
    -- white instead of amber and the degraded path below never ran.)
    local token = (kind == "tradeoff") and "ledgerTradeoff" or "ledgerUpgrade"
    local ok, r, g, b, a = pcall(T.R, token)
    if ok and type(r) == "number" and type(g) == "number" and type(b) == "number" then
      return r, g, b, type(a) == "number" and a or 1
    end
  end
  -- Degraded path: the ledger palette is the source the tokens resolve
  -- to, so read it directly rather than keeping a copy of its values.
  local pal = type(T) == "table" and T.ledgerPalette or nil
  local fb = type(pal) == "table" and pal[(kind == "tradeoff") and "tradeoff" or "upgrade"] or nil
  if type(fb) == "table" then return fb[1], fb[2], fb[3], 1 end
  return 1, 1, 1, 1
end

local function offSpecTextColor(isUpgrade)
  local T = pkg.Theme
  if type(T) == "table" and type(T.R) == "function" then
    local ok, r, g, b, a = pcall(T.R, isUpgrade and "offSpecUp" or "offSpecTrade")
    if ok and type(r) == "number" and type(g) == "number" and type(b) == "number" then
      return r, g, b, type(a) == "number" and a or 1
    end
  end
  local pal = type(T) == "table" and T.craftPalette or nil
  local c = type(pal) == "table" and pal[isUpgrade and "skyBlue" or "slateBlue"] or nil
  if type(c) == "table" then return c[1], c[2], c[3], 1 end
  return 1, 1, 1, 1
end

local function offSpecBackColor()
  local T = pkg.Theme
  if type(T) == "table" and type(T.R) == "function" then
    local ok, r, g, b, a = pcall(T.R, "offSpecPillBg")
    if ok and type(r) == "number" and type(g) == "number" and type(b) == "number" then
      return r, g, b, type(a) == "number" and a or 0.92
    end
  end
  -- Degraded path: panelDeep from the craft palette directly — the same
  -- value the offSpecPillBg token states, at the token's stated alpha.
  local pal = type(T) == "table" and T.craftPalette or nil
  local pd = type(pal) == "table" and pal.panelDeep or nil
  if type(pd) == "table" then return pd[1], pd[2], pd[3], 0.92 end
  return 0, 0, 0, 0.92
end

local function itemIDOf(link)
  if type(link) ~= "string" or safeIsSecret(link) then return nil end
  local id = link:match("item:(%d+)")
  return id and tonumber(id) or nil
end

local function equipLocation(id)
  if type(id) ~= "number" or safeIsSecret(id) then return nil end
  local ci = rawget(_G, "C_Item")
  if type(ci) == "table" and type(ci.GetItemInfoInstant) == "function" then
    local ok, _, _, _, loc = pcall(ci.GetItemInfoInstant, id)
    if ok and type(loc) == "string" and not safeIsSecret(loc) and loc ~= "" then
      return loc
    end
  end
  local fn = rawget(_G, "GetItemInfoInstant")
  if type(fn) == "function" then
    local ok, _, _, _, loc = pcall(fn, id)
    if ok and type(loc) == "string" and not safeIsSecret(loc) and loc ~= "" then
      return loc
    end
  end
  return nil
end

-- ── Settings ──────────────────────────────────────────────────────────────
local function featureSettings()
  if type(pkg.GetSettings) ~= "function" then return nil end
  local ok, s = pcall(pkg.GetSettings)
  if not ok or type(s) ~= "table" then return nil end
  if s.lootRoll ~= nil and type(s.lootRoll) ~= "table" then
    -- A non-table sub-key gets the root store's discipline (audit
    -- F6 / Hark S3-08): keep the value under _corrupt, say so once,
    -- and only then reset — the old shape replaced it silently.
    -- Kept values do not nest: corrupting the same key twice
    -- overwrites the first kept value (Ara's group-8 review note).
    local bad = s.lootRoll
    s.lootRoll = {}
    if type(s._corrupt) == "table" then
      s._corrupt.lootRoll = bad
    elseif s._corrupt == nil then
      s._corrupt = { lootRoll = bad }
    else
      s._corrupt = { kept = s._corrupt, lootRoll = bad }
    end
    if type(pkg.Print) == "function" then
      pkg.Print("MightiePackDB.lootRoll was not a table; the old value was kept under "
        .. "MightiePackDB._corrupt.lootRoll and the setting was reset.")
    end
  end
  if type(s.lootRoll) ~= "table" then s.lootRoll = {} end
  if s.lootRoll.enabled == nil then s.lootRoll.enabled = true end
  return s.lootRoll
end

--- Toggle state: ON unless saved off in MightiePackDB.lootRoll.enabled.
function LR.Enabled()
  local s = featureSettings()
  if type(s) == "table" then return s.enabled and true or false end
  return true
end

--- Live toggle (no reload): turning off clears all active roll marks;
--- turning on re-hooks and refreshes any visible roll frames.
function LR.SetEnabled(on)
  on = on and true or false
  local s = featureSettings()
  if type(s) == "table" then s.enabled = on end
  if on then
    LR.InstallHooks()
    LR.Refresh()
  else
    LR._refreshDeferred = false
    LR.Clear()
  end
end

-- ── Mark rendering ────────────────────────────────────────────────────────
local function markTarget(frame)
  if type(frame) ~= "table" then return nil end
  if type(frame.IconFrame) == "table" and type(frame.IconFrame.CreateTexture) == "function" then
    return frame.IconFrame
  end
  if type(frame.CreateTexture) == "function" then return frame end
  return nil
end

local function hideWidget(w)
  if type(w) ~= "table" then return end
  if type(w.SetShown) == "function" then
    pcall(w.SetShown, w, false)
  elseif type(w.Hide) == "function" then
    pcall(w.Hide, w)
  end
end

local function clearFrameMark(frame)
  if type(frame) ~= "table" then return end
  local target = markTarget(frame)
  if type(target) == "table" then
    hideWidget(target.MightiePackLootRollMark)
    hideWidget(target.MightiePackLootRollOffSpec)
    hideWidget(target.MightiePackLootRollOffSpecText)
    local ca = rawget(_G, "ChestAdvisor")
    if type(ca) == "table" and type(ca._paintGlyph) == "function" then
      pcall(ca._paintGlyph, target, nil)
    end
  end
  frame.__mightiePackLootRollVerdict = nil
  frame.__mightiePackLootRollLink = nil
  frame.__mightiePackLootRollOffSpec = nil
  frame.__mightiePackLootRollOffSpecName = nil
end

--- Hide and clear every GroupLootFrame mark.
function LR.Clear()
  local n = maxRollFrames()
  for i = 1, n do
    local frame = rawget(_G, "GroupLootFrame" .. i)
    if type(frame) == "table" then
      clearFrameMark(frame)
    end
  end
  LR._state.shown = 0
  LR._state.walked = 0
  LR._state.upgrades = 0
  LR._state.tradeoffs = 0
  LR._state.offspec = 0
end

local function showFrameMark(frame, verdict, link)
  local target = markTarget(frame)
  if type(target) ~= "table" then return false end
  local mark = target.MightiePackLootRollMark
  if type(mark) ~= "table" then
    local okTex, tex = pcall(target.CreateTexture, target, nil, "OVERLAY", nil, 7)
    if not okTex or type(tex) ~= "table" then
      if inCombat() then LR._refreshDeferred = true end
      return false
    end
    if type(tex.SetTexture) == "function" then
      pcall(tex.SetTexture, tex, assetPath("marker.tga"))
    end
    if type(tex.SetSize) == "function" then
      pcall(tex.SetSize, tex, MARK_SIZE, MARK_SIZE)
    end
    if type(tex.SetPoint) == "function" then
      pcall(tex.SetPoint, tex, "TOPRIGHT", target, "TOPRIGHT", 1, 1)
    end
    target.MightiePackLootRollMark = tex
    mark = tex
  end

  local kind = (verdict == "TRADE_OFF") and "tradeoff" or "upgrade"
  if type(mark.SetVertexColor) == "function" then
    local r, g, b, a = verdictColor(kind)
    pcall(mark.SetVertexColor, mark, r, g, b, a)
  end
  local okShow = false
  if type(mark.SetShown) == "function" then
    okShow = pcall(mark.SetShown, mark, true)
  elseif type(mark.Show) == "function" then
    okShow = pcall(mark.Show, mark)
  end
  if not okShow then
    if inCombat() then LR._refreshDeferred = true end
    return false
  end

  local ca = rawget(_G, "ChestAdvisor")
  if type(ca) == "table" and type(ca._paintGlyph) == "function" then
    pcall(ca._paintGlyph, target, kind, mark)
  end

  frame.__mightiePackLootRollVerdict = verdict
  frame.__mightiePackLootRollLink = link
  return true
end

-- Distinct Off-spec badge anchored BOTTOMRIGHT (opposite corner from Main's
-- TOPRIGHT arrow): a dark pill carrying crisp sky-blue "OS+" (upgrade) or
-- slate-blue "OS?" (trade-off), with NO TOPRIGHT arrow so an off-spec drop
-- can never be mistaken for a Main-spec Need roll at a glance.
local function showOffSpecBadge(frame, res, link)
  local target = markTarget(frame)
  if type(target) ~= "table" then return false end
  local bg = target.MightiePackLootRollOffSpec
  if type(bg) ~= "table" then
    local okBg, tex = pcall(target.CreateTexture, target, nil, "OVERLAY", nil, 6)
    if not okBg or type(tex) ~= "table" then
      if inCombat() then LR._refreshDeferred = true end
      return false
    end
    if type(tex.SetSize) == "function" then
      pcall(tex.SetSize, tex, OS_PILL_W, OS_PILL_H)
    end
    if type(tex.SetPoint) == "function" then
      pcall(tex.SetPoint, tex, "BOTTOMRIGHT", target, "BOTTOMRIGHT", 0, 0)
    end
    local br, bgc, bb, ba = offSpecBackColor()
    if type(tex.SetColorTexture) == "function" then
      pcall(tex.SetColorTexture, tex, br, bgc, bb, ba)
    end
    target.MightiePackLootRollOffSpec = tex
    bg = tex
  end

  local fs = target.MightiePackLootRollOffSpecText
  if type(fs) ~= "table" and type(target.CreateFontString) == "function" then
    local okFs, label = pcall(target.CreateFontString, target, nil, "OVERLAY", "GameFontNormalSmall")
    if okFs and type(label) == "table" then
      if type(label.SetPoint) == "function" then
        pcall(label.SetPoint, label, "CENTER", bg, "CENTER", 0, 0)
      end
      if type(label.SetJustifyH) == "function" then
        pcall(label.SetJustifyH, label, "CENTER")
      end
      target.MightiePackLootRollOffSpecText = label
      fs = label
    end
  end

  local isUpgrade = (res.verdict == "UPGRADE")
  local tag = isUpgrade and "OS+" or "OS?"
  local cr, cg, cb, ca = offSpecTextColor(isUpgrade)

  local okShow = false
  if type(bg.SetShown) == "function" then
    okShow = pcall(bg.SetShown, bg, true)
  elseif type(bg.Show) == "function" then
    okShow = pcall(bg.Show, bg)
  end
  if not okShow then
    if inCombat() then LR._refreshDeferred = true end
    return false
  end

  if type(fs) == "table" then
    if type(fs.SetText) == "function" then pcall(fs.SetText, fs, tag) end
    if type(fs.SetTextColor) == "function" then
      pcall(fs.SetTextColor, fs, cr, cg, cb, ca)
    end
    if type(fs.SetShown) == "function" then
      pcall(fs.SetShown, fs, true)
    elseif type(fs.Show) == "function" then
      pcall(fs.Show, fs)
    end
  end

  frame.__mightiePackLootRollOffSpec = res.verdict
  frame.__mightiePackLootRollOffSpecName = res.specName
  if frame.__mightiePackLootRollLink == nil then
    frame.__mightiePackLootRollLink = link
  end
  return true
end

-- ── Touchstone integration ────────────────────────────────────────────────
local function touchstoneReady()
  if type(pkg.IsModuleEnabled) == "function" and not pkg.IsModuleEnabled("Touchstone") then
    return false
  end
  if type(pkg.IsModuleInert) == "function" and pkg.IsModuleInert("Touchstone") then
    return false
  end
  local ca = rawget(_G, "ChestAdvisor")
  if type(ca) ~= "table" then return false end
  if type(ca._judgeQuestReward) ~= "function" then return false end
  if type(ca.buildSpec) ~= "function" then return false end
  if type(ca._readWornLinks) ~= "function" then return false end
  return true
end

--- Walk all visible GroupLootFrame1..N, judge each rolled item through
--- Touchstone's single link-generic judge, and stamp UPGRADE / TRADE_OFF.
function LR.Refresh()
  LR.Clear()
  if not LR.Enabled() then return false end
  if not touchstoneReady() then return false end

  local getLink = rawget(_G, "GetLootRollItemLink")
  if type(getLink) ~= "function" then return false end

  local ca = rawget(_G, "ChestAdvisor")
  local okSpec, spec = pcall(ca.buildSpec)
  if not okSpec or type(spec) ~= "table" then return false end

  local okWorn, wornLinks = pcall(ca._readWornLinks)
  if not okWorn or type(wornLinks) ~= "table" then wornLinks = {} end

  local offHandSpec, mainHandLoc, wornOffLoc = nil, nil, nil
  local V = rawget(_G, "Verdict")
  if type(V) == "table" and type(V.offHandGate) == "function" then
    if type(ca.readOffHandSpec) == "function" then
      local okOff, off = pcall(ca.readOffHandSpec)
      if okOff then offHandSpec = off end
    end
    local ml = wornLinks[16]
    if type(ml) == "string" then mainHandLoc = equipLocation(itemIDOf(ml)) end
    local ol = wornLinks[17]
    if type(ol) == "string" then wornOffLoc = equipLocation(itemIDOf(ol)) end
  end

  local n = maxRollFrames()
  local shown, walked, upgrades, tradeoffs, offspec = 0, 0, 0, 0, 0
  local osMod = pkg.OffSpec
  local canOffSpec = type(osMod) == "table" and type(osMod.EvaluateLink) == "function"
  for i = 1, n do
    local frame = rawget(_G, "GroupLootFrame" .. i)
    if frameIsShown(frame) then
      local rollID = frame.rollID
      if type(rollID) == "number" and not safeIsSecret(rollID) and rollID > 0 then
        local okLink, link = pcall(getLink, rollID)
        if okLink and type(link) == "string" and not safeIsSecret(link) and link ~= "" then
          walked = walked + 1
          local id = itemIDOf(link)
          local loc = type(id) == "number" and equipLocation(id) or nil
          if loc ~= nil then
            local okJ, verdict = pcall(ca._judgeQuestReward,
              link, loc, id, spec, wornLinks, offHandSpec, mainHandLoc, wornOffLoc)
            if not okJ and type(pkg.ReportCaughtError) == "function" then
              pkg.ReportCaughtError("the loot roll judge", verdict)
            end
            local marked = false
            if okJ and (verdict == "UPGRADE" or verdict == "TRADE_OFF") then
              if showFrameMark(frame, verdict, link) then
                marked = true
                if verdict == "UPGRADE" then
                  upgrades = upgrades + 1
                else
                  tradeoffs = tradeoffs + 1
                end
              end
            end
            if canOffSpec and (not okJ or verdict ~= "UPGRADE") then
              local okOS, osRes = pcall(osMod.EvaluateLink, link)
              if okOS and type(osRes) == "table"
                and (osRes.verdict == "UPGRADE" or osRes.verdict == "TRADE_OFF") then
                if showOffSpecBadge(frame, osRes, link) then
                  marked = true
                  offspec = offspec + 1
                end
              end
            end
            if marked then shown = shown + 1 end
          end
        end
      end
    end
  end

  LR._state.shown = shown
  LR._state.walked = walked
  LR._state.upgrades = upgrades
  LR._state.tradeoffs = tradeoffs
  LR._state.offspec = offspec
  LR._state.refreshed = LR._state.refreshed + 1
  return true
end

local refreshGen = 0
local function scheduleRefresh(delay, clearOff)
  refreshGen = refreshGen + 1
  local myGen = refreshGen
  local ct = rawget(_G, "C_Timer")
  if type(ct) == "table" and type(ct.After) == "function" then
    pcall(ct.After, delay or 0.05, function()
      if myGen ~= refreshGen then return end
      if clearOff then clearOffSpecCache() end
      LR.Refresh()
    end)
  else
    if clearOff then clearOffSpecCache() end
    LR.Refresh()
  end
end

--- Hook GroupLootFrame1..N with HookScript (never SetScript). Safe to
--- re-call lazily whenever a roll event fires.
function LR.InstallHooks()
  local n = maxRollFrames()
  for i = 1, n do
    local frame = rawget(_G, "GroupLootFrame" .. i)
    if type(frame) == "table" and not LR._hookedFrames[frame]
      and type(frame.HookScript) == "function" then
      LR._hookedFrames[frame] = true
      pcall(frame.HookScript, frame, "OnShow", function()
        if LR.Enabled() then scheduleRefresh(0.05) end
      end)
      pcall(frame.HookScript, frame, "OnHide", function(self)
        clearFrameMark(self)
      end)
    end
  end
end

--- Read-only snapshot for diagnostics and specs.
function LR.State()
  return {
    enabled = LR.Enabled(),
    runtime = LR._runtime,
    deferred = LR._refreshDeferred,
    shown = LR._state.shown,
    walked = LR._state.walked,
    upgrades = LR._state.upgrades,
    tradeoffs = LR._state.tradeoffs,
    offspec = LR._state.offspec,
    refreshed = LR._state.refreshed,
  }
end

--- One-line diagnostic for `/mp status`.
function LR.ProbeLine()
  if not LR.Enabled() then
    return "loot roll badges: off"
  end
  if not touchstoneReady() then
    return "loot roll badges: waiting (Touchstone off)"
  end
  -- The runtime is the part that can actually fail to start (audit
  -- C20 / R-12): EnableRuntime answers false when the client gives
  -- it no frame, and then no badge can ever paint — the line must
  -- not claim "on" for a feature whose events were never armed.
  if not LR._runtime then
    return "loot roll badges: waiting (runtime not armed)"
  end
  return string.format("loot roll badges: on (shown %d, upgrades %d, tradeoffs %d, offspec %d)",
    LR._state.shown, LR._state.upgrades, LR._state.tradeoffs, LR._state.offspec)
end
pkg.LootRollProbeLine = function() return LR.ProbeLine() end

-- ── Runtime & lifecycle ───────────────────────────────────────────────────
local function onEvent(_, ev)
  if ev == "LOOT_ROLLS_COMPLETE" then
    LR._refreshDeferred = false
    LR.Clear()
    return
  end
  if ev == "PLAYER_REGEN_ENABLED" then
    -- Re-judge unconditionally, not only when a draw was deferred: a
    -- badge stamped during the combat/secrecy window may have been
    -- judged on lines the structured read withheld (a secret field is
    -- dropped whole, so a priced loss on the worn side may not have
    -- existed in that judgement at all). Combat ending closes the
    -- window, so revisit the badges whether or not a draw ever failed.
    -- When the feature is off and nothing is deferred, stay silent,
    -- exactly as before.
    if LR._refreshDeferred or LR.Enabled() then
      LR._refreshDeferred = false
      LR.InstallHooks()
      -- Combat ending closes the secrecy window: evict the off-spec memo so
      -- the refresh re-judges instead of replaying a withheld-read verdict.
      clearOffSpecCache()
      LR.Refresh()
    end
    return
  end
  if ev == "GET_ITEM_INFO_RECEIVED" or ev == "ITEM_DATA_LOAD_RESULT" then
    if not LR.Enabled() then return end
    -- Only while a roll is actually on screen: item data arriving for an
    -- auction, a tooltip or a world drop is not a roll's business.
    if not hasShownRollFrame() then return end
    -- Item data arriving can complete a read that was partial when the
    -- roll opened -- the same pair of events ChestAdvisor's own rescan
    -- listens for (its B11 fix). Re-judge on the same debounce shape:
    -- scheduleRefresh's generation counter collapses a per-item burst
    -- into one pass, at the rescan's own 0.10s delay.
    scheduleRefresh(0.10, true)
    return
  end
  if not LR.Enabled() then return end
  LR.InstallHooks()
  scheduleRefresh(0.05)
end

function LR.EnableRuntime()
  if LR._runtime then return true end
  local cf = rawget(_G, "CreateFrame")
  if type(cf) ~= "function" then return false end
  local okE, events = pcall(cf, "Frame")
  if not okE or type(events) ~= "table" then return false end
  LR.events = events
  if type(events.SetScript) == "function" then
    pcall(events.SetScript, events, "OnEvent", onEvent)
  end
  if type(events.RegisterEvent) == "function" then
    for _, ev in ipairs({
      "START_LOOT_ROLL", "CANCEL_LOOT_ROLL", "LOOT_ROLLS_COMPLETE",
      "PLAYER_EQUIPMENT_CHANGED", "PLAYER_REGEN_ENABLED",
      "GET_ITEM_INFO_RECEIVED", "ITEM_DATA_LOAD_RESULT",
    }) do
      pcall(events.RegisterEvent, events, ev)
    end
  end
  LR._runtime = true
  LR.InstallHooks()
  return true
end

-- Self-arm on MightiePack ADDON_LOADED (zero work before addon load).
do
  local cf = rawget(_G, "CreateFrame")
  if type(cf) == "function" then
    local okB, boot = pcall(cf, "Frame")
    if okB and type(boot) == "table" then
      if type(boot.RegisterEvent) == "function" then
        pcall(boot.RegisterEvent, boot, "ADDON_LOADED")
      end
      if type(boot.SetScript) == "function" then
        pcall(boot.SetScript, boot, "OnEvent", function(_, event, arg1)
          if event == "ADDON_LOADED" and arg1 == addonName then
            pcall(LR.EnableRuntime)
            if type(boot.UnregisterEvent) == "function" then
              pcall(boot.UnregisterEvent, boot, "ADDON_LOADED")
            end
          end
        end)
      end
    end
  end
end
