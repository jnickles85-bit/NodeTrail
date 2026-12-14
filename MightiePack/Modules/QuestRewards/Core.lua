-- MightiePack / QuestRewards — Quest Reward Off-Spec Badges.
--
-- Complements Touchstone's Main-spec quest reward marks (green upgrade arrow at
-- TOPRIGHT, amber trade-off chip and gold vendor coin at BOTTOMRIGHT) by
-- stamping a compact sky-blue "OS+" (off-spec upgrade) or slate-blue "OS?"
-- (off-spec trade-off) pill at TOPLEFT of each reward button when an off-spec
-- is configured and the reward is not already a Main-spec upgrade.
--
-- Guardrails (Forever / Midnight client):
--   1. ZERO DUPLICATED VERDICT MATH: delegates strictly to pkg.OffSpec.EvaluateLink,
--      which reuses ChestAdvisor._judgeQuestReward and refuses to double-badge
--      items that are already Main-spec upgrades.
--   2. FAIL-CLOSED CONTEXT LINK READ: mirrors ChestAdvisor's QuestInfoFrame.questLog
--      switch (GetQuestLogItemLink vs GetQuestItemLink) with NO cross-context
--      fallback so stale links can never badge the wrong reward.
--   3. ZERO COLLISION & POOLED-FRAME SAFE: anchors at TOPLEFT (Touchstone owns
--      TOPRIGHT and BOTTOMRIGHT), clears every tracked pill at the top of each
--      refresh and on OnHide / QUEST_FINISHED / toggle-off.
--   4. FOREVER CLIENT SAFE: HookScript and hooksecurefunc only (never SetScript
--      on Blizzard frames), issecretvalue + pcall on every client return, zero
--      addon comms, defers frame creation/show cleanly across InCombatLockdown,
--      and does zero runtime work before ADDON_LOADED.
--   5. LIVE SETTING: MightiePackDB.questRewards.enabled (ON by default),
--      applied immediately from Pack Settings with no UI reload.

local addonName, pkg = ...

local QR = {}
pkg.QuestRewards = QR

local OS_PILL_W = 26
local OS_PILL_H = 13

-- The off-spec colours are theme roles, not local constants (audit
-- A-08): the resolvers below read them from Theme.lua's palettes and
-- tokens. The literal copies that used to sit here — including a
-- pill-back fallback that no longer matched its own token — are gone.

QR._runtime = false
QR._refreshDeferred = false
QR._hookedFrames = {}
QR._hookedShowRewards = false
QR._hookedDisplay = false
QR._refreshGen = 0
QR._markedButtons = {}
QR._state = {
  shown = 0,
  walked = 0,
  upgrades = 0,
  tradeoffs = 0,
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

local function frameIsShown(frame)
  if type(frame) ~= "table" or type(frame.IsShown) ~= "function" then return false end
  local ok, shown = pcall(frame.IsShown, frame)
  return ok and shown == true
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

local function hideWidget(w)
  if type(w) ~= "table" then return end
  if type(w.SetShown) == "function" then
    pcall(w.SetShown, w, false)
  elseif type(w.Hide) == "function" then
    pcall(w.Hide, w)
  end
end

-- ── Settings ──────────────────────────────────────────────────────────────
local function featureSettings()
  if type(pkg.GetSettings) ~= "function" then return nil end
  local ok, s = pcall(pkg.GetSettings)
  if not ok or type(s) ~= "table" then return nil end
  if s.questRewards ~= nil and type(s.questRewards) ~= "table" then
    -- A non-table sub-key gets the root store's discipline (audit
    -- F6 / Hark S3-08): keep the value under _corrupt, say so once,
    -- and only then reset — the old shape replaced it silently.
    -- Kept values do not nest: corrupting the same key twice
    -- overwrites the first kept value (Ara's group-8 review note).
    local bad = s.questRewards
    s.questRewards = {}
    if type(s._corrupt) == "table" then
      s._corrupt.questRewards = bad
    elseif s._corrupt == nil then
      s._corrupt = { questRewards = bad }
    else
      s._corrupt = { kept = s._corrupt, questRewards = bad }
    end
    if type(pkg.Print) == "function" then
      pkg.Print("MightiePackDB.questRewards was not a table; the old value was kept under "
        .. "MightiePackDB._corrupt.questRewards and the setting was reset.")
    end
  end
  if type(s.questRewards) ~= "table" then s.questRewards = {} end
  if s.questRewards.enabled == nil then s.questRewards.enabled = true end
  return s.questRewards
end

--- Toggle state: ON unless saved off in MightiePackDB.questRewards.enabled.
function QR.Enabled()
  local s = featureSettings()
  if type(s) == "table" then return s.enabled and true or false end
  return true
end

--- Live toggle (no reload): turning off clears all active quest off-spec pills;
--- turning on re-hooks and refreshes any visible quest reward frame.
function QR.SetEnabled(on)
  on = on and true or false
  local s = featureSettings()
  if type(s) == "table" then s.enabled = on end
  if on then
    QR.InstallHooks()
    QR.Refresh()
  else
    QR._refreshDeferred = false
    QR.Clear()
  end
end

-- ── Frame discovery & context-aware link read ─────────────────────────────
local function activeRewardsFrame()
  local qif = rawget(_G, "QuestInfoFrame")
  if type(qif) == "table" and type(qif.rewardsFrame) == "table" then
    return qif.rewardsFrame
  end
  local a = rawget(_G, "QuestInfoRewardsFrame")
  if type(a) == "table" and frameIsShown(a) then return a end
  local m = rawget(_G, "MapQuestInfoRewardsFrame")
  if type(m) == "table" and frameIsShown(m) then return m end
  if type(a) == "table" then return a end
  if type(m) == "table" then return m end
  return nil
end

local function questRewardUIShown()
  if frameIsShown(activeRewardsFrame()) then return true end
  if frameIsShown(rawget(_G, "QuestInfoRewardsFrame")) then return true end
  if frameIsShown(rawget(_G, "MapQuestInfoRewardsFrame")) then return true end
  if frameIsShown(rawget(_G, "QuestFrameRewardPanel")) then return true end
  return false
end

--- Read the reward button's item link using the active quest context ONLY.
--- Fails closed on nil, empty, secret, or non-item reward rows.
function QR._readRewardLink(button, index)
  if type(button) ~= "table" then return nil end
  local qtype = button.type
  if qtype ~= "choice" and qtype ~= "reward" then return nil end
  if button.objectType ~= nil and button.objectType ~= "item" then return nil end

  local idx = index
  if type(button.GetID) == "function" then
    local ok, v = pcall(button.GetID, button)
    if ok and type(v) == "number" and not safeIsSecret(v) and v > 0 then
      idx = v
    end
  end
  if type(idx) ~= "number" or idx <= 0 then return nil end

  local qif = rawget(_G, "QuestInfoFrame")
  local inQuestLog = type(qif) == "table" and qif.questLog and true or false
  local readFn
  if inQuestLog then
    readFn = rawget(_G, "GetQuestLogItemLink")
  else
    readFn = rawget(_G, "GetQuestItemLink")
  end
  if type(readFn) ~= "function" then return nil end

  local ok, link = pcall(readFn, qtype, idx)
  if not ok or type(link) ~= "string" or safeIsSecret(link) or link == "" then
    return nil
  end
  return link
end

-- ── Pill rendering ────────────────────────────────────────────────────────
local function clearButtonPill(button)
  if type(button) ~= "table" then return end
  hideWidget(button.MightiePackQuestOffSpecPill)
  hideWidget(button.MightiePackQuestOffSpecBack)
  hideWidget(button.MightiePackQuestOffSpecText)
  button.__mightiePackQuestOffSpec = nil
  button.__mightiePackQuestOffSpecName = nil
  button.__mightiePackQuestOffSpecLink = nil
end

local function clearButtonsInFrame(frame)
  if type(frame) ~= "table" or type(frame.RewardButtons) ~= "table" then return end
  for _, btn in pairs(frame.RewardButtons) do
    if type(btn) == "table" then
      clearButtonPill(btn)
    end
  end
end

--- Hide and clear every quest reward off-spec pill across all known frames.
function QR.Clear()
  for btn in pairs(QR._markedButtons) do
    clearButtonPill(btn)
    QR._markedButtons[btn] = nil
  end
  local qif = rawget(_G, "QuestInfoFrame")
  if type(qif) == "table" and type(qif.rewardsFrame) == "table" then
    clearButtonsInFrame(qif.rewardsFrame)
  end
  clearButtonsInFrame(rawget(_G, "QuestInfoRewardsFrame"))
  clearButtonsInFrame(rawget(_G, "MapQuestInfoRewardsFrame"))

  QR._state.shown = 0
  QR._state.walked = 0
  QR._state.upgrades = 0
  QR._state.tradeoffs = 0
end

local function ensureButtonPill(button)
  local pill = button.MightiePackQuestOffSpecPill
  local back = button.MightiePackQuestOffSpecBack
  local fs = button.MightiePackQuestOffSpecText
  if type(back) == "table" and type(fs) == "table" then
    return pill, back, fs
  end

  local host = button
  local cf = rawget(_G, "CreateFrame")
  if type(pill) ~= "table" and type(cf) == "function" then
    local okF, f = pcall(cf, "Frame", nil, button)
    if okF and type(f) == "table" then
      if type(f.SetSize) == "function" then pcall(f.SetSize, f, OS_PILL_W, OS_PILL_H) end
      if type(f.SetPoint) == "function" then
        pcall(f.SetPoint, f, "TOPLEFT", button, "TOPLEFT", 1, -1)
      end
      if type(f.EnableMouse) == "function" then pcall(f.EnableMouse, f, false) end
      if type(button.GetFrameLevel) == "function" and type(f.SetFrameLevel) == "function" then
        local okL, lvl = pcall(button.GetFrameLevel, button)
        if okL and type(lvl) == "number" then
          pcall(f.SetFrameLevel, f, lvl + 3)
        end
      end
      button.MightiePackQuestOffSpecPill = f
      pill = f
      host = f
    end
  end

  if type(back) ~= "table" and type(host.CreateTexture) == "function" then
    local okBg, bg = pcall(host.CreateTexture, host, nil, "OVERLAY", nil, 6)
    if not okBg or type(bg) ~= "table" then
      if inCombat() then QR._refreshDeferred = true end
      return nil, nil, nil
    end
    if type(bg.SetColorTexture) == "function" then
      local r, g, b, a = offSpecBackColor()
      pcall(bg.SetColorTexture, bg, r, g, b, a)
    end
    if type(bg.SetSize) == "function" then
      pcall(bg.SetSize, bg, OS_PILL_W, OS_PILL_H)
    end
    if type(bg.SetPoint) == "function" then
      if host == pill then
        pcall(bg.SetPoint, bg, "CENTER", host, "CENTER", 0, 0)
      else
        pcall(bg.SetPoint, bg, "TOPLEFT", host, "TOPLEFT", 1, -1)
      end
    end
    button.MightiePackQuestOffSpecBack = bg
    back = bg
  end

  if type(fs) ~= "table" and type(host.CreateFontString) == "function" then
    local okFs, label = pcall(host.CreateFontString, host, nil, "OVERLAY", "GameFontNormalSmall")
    if not okFs or type(label) ~= "table" then
      if inCombat() then QR._refreshDeferred = true end
      return pill, back, nil
    end
    if type(label.SetPoint) == "function" and type(back) == "table" then
      pcall(label.SetPoint, label, "CENTER", back, "CENTER", 0, 0)
    elseif type(label.SetPoint) == "function" then
      pcall(label.SetPoint, label, "TOPLEFT", host, "TOPLEFT", 2, -2)
    end
    button.MightiePackQuestOffSpecText = label
    fs = label
  end

  return pill, back, fs
end

local function showButtonPill(button, offRes, link)
  if type(button) ~= "table" or type(offRes) ~= "table" then return false end
  local pill, back, fs = ensureButtonPill(button)
  if type(back) ~= "table" or type(fs) ~= "table" then return false end

  local isUpgrade = (offRes.verdict == "UPGRADE")
  local tag = isUpgrade and "OS+" or "OS?"
  local cr, cg, cb, ca = offSpecTextColor(isUpgrade)

  if type(fs.SetText) == "function" then pcall(fs.SetText, fs, tag) end
  if type(fs.SetTextColor) == "function" then
    pcall(fs.SetTextColor, fs, cr, cg, cb, ca)
  end

  local function showOne(w)
    if type(w) ~= "table" then return true end
    if type(w.SetShown) == "function" then return pcall(w.SetShown, w, true) end
    if type(w.Show) == "function" then return pcall(w.Show, w) end
    return true
  end

  local okP = showOne(pill)
  local okB = showOne(back)
  local okF = showOne(fs)
  if not (okP and okB and okF) then
    if inCombat() then QR._refreshDeferred = true end
    return false
  end

  QR._markedButtons[button] = true
  button.__mightiePackQuestOffSpec = offRes.verdict
  button.__mightiePackQuestOffSpecName = offRes.specName
  button.__mightiePackQuestOffSpecLink = link
  return true
end

-- ── Refresh pass ──────────────────────────────────────────────────────────
local function touchstoneAndOffSpecReady()
  if type(pkg.IsModuleEnabled) == "function" and not pkg.IsModuleEnabled("Touchstone") then
    return false
  end
  if type(pkg.IsModuleInert) == "function" and pkg.IsModuleInert("Touchstone") then
    return false
  end
  local OS = pkg.OffSpec
  if type(OS) ~= "table" or type(OS.EvaluateLink) ~= "function" then return false end
  if type(OS.Get) == "function" then
    local ok, entry = pcall(OS.Get)
    if not ok or type(entry) ~= "table" then return false end
  end
  return true
end

--- Walk visible quest reward buttons and stamp OS+/OS? pills where applicable.
--- Always clears prior pills first so reused reward buttons never leak stale marks.
function QR.Refresh()
  -- M10 (Dec 14 2026): the combat check runs BEFORE the wipe. A refresh that
  -- fires mid-fight used to clear the visible pills and then defer, so an open
  -- quest frame lost its marks until the frame was reopened. Disabled or
  -- closed frames still clear immediately — there is nothing to preserve.
  if not QR.Enabled() then QR.Clear(); return false end
  if not questRewardUIShown() then QR.Clear(); return false end
  if inCombat() then
    QR._refreshDeferred = true
    return false
  end

  QR.Clear()
  if not touchstoneAndOffSpecReady() then return false end

  local rewardsFrame = activeRewardsFrame()
  if type(rewardsFrame) ~= "table" or type(rewardsFrame.RewardButtons) ~= "table" then
    return false
  end

  local buttons = rewardsFrame.RewardButtons
  local order = {}
  for i in pairs(buttons) do
    if type(i) == "number" then order[#order + 1] = i end
  end
  table.sort(order)

  local OS = pkg.OffSpec
  local walked, shown, upgrades, tradeoffs = 0, 0, 0, 0

  for _, i in ipairs(order) do
    local button = buttons[i]
    if type(button) == "table" and (type(button.IsShown) ~= "function" or frameIsShown(button)) then
      walked = walked + 1
      local link = QR._readRewardLink(button, i)
      if type(link) == "string" then
        local okEval, offRes = pcall(OS.EvaluateLink, link)
        if okEval and type(offRes) == "table"
          and (offRes.verdict == "UPGRADE" or offRes.verdict == "TRADE_OFF") then
          if showButtonPill(button, offRes, link) then
            shown = shown + 1
            if offRes.verdict == "UPGRADE" then
              upgrades = upgrades + 1
            else
              tradeoffs = tradeoffs + 1
            end
          end
        end
      end
    end
  end

  QR._state.walked = walked
  QR._state.shown = shown
  QR._state.upgrades = upgrades
  QR._state.tradeoffs = tradeoffs
  QR._state.refreshed = QR._state.refreshed + 1
  return true
end

local function scheduleRefresh(delay)
  QR._refreshGen = QR._refreshGen + 1
  local myGen = QR._refreshGen
  local ct = rawget(_G, "C_Timer")
  if type(ct) == "table" and type(ct.After) == "function" then
    pcall(ct.After, delay or 0.05, function()
      if myGen ~= QR._refreshGen then return end
      QR.Refresh()
    end)
  else
    QR.Refresh()
  end
end

-- ── Frame & global hooks ──────────────────────────────────────────────────
local function hookQuestFrame(frame)
  if type(frame) ~= "table" or QR._hookedFrames[frame] then return false end
  if type(frame.HookScript) ~= "function" then return false end
  local okShow = pcall(frame.HookScript, frame, "OnShow", function()
    scheduleRefresh(0.05)
  end)
  local okHide = pcall(frame.HookScript, frame, "OnHide", function()
    QR.Clear()
  end)
  if okShow or okHide then
    QR._hookedFrames[frame] = true
    return true
  end
  return false
end

function QR.InstallHooks()
  QR._installArrowGlowSuppression()
  local hooked = false
  if hookQuestFrame(activeRewardsFrame()) then hooked = true end
  if hookQuestFrame(rawget(_G, "QuestInfoRewardsFrame")) then hooked = true end
  if hookQuestFrame(rawget(_G, "MapQuestInfoRewardsFrame")) then hooked = true end
  if hookQuestFrame(rawget(_G, "QuestFrameRewardPanel")) then hooked = true end

  local hsf = rawget(_G, "hooksecurefunc")
  if type(hsf) == "function" then
    if not QR._hookedShowRewards and type(rawget(_G, "QuestInfo_ShowRewards")) == "function" then
      local ok = pcall(hsf, "QuestInfo_ShowRewards", function()
        QR.InstallHooks()
        scheduleRefresh(0.05)
      end)
      if ok then
        QR._hookedShowRewards = true
        hooked = true
      end
    end
    if not QR._hookedDisplay and type(rawget(_G, "QuestInfo_Display")) == "function" then
      local ok = pcall(hsf, "QuestInfo_Display", function()
        QR.InstallHooks()
        scheduleRefresh(0.05)
      end)
      if ok then
        QR._hookedDisplay = true
        hooked = true
      end
    end
  end
  return hooked
end

--- Read-only state snapshot for tests and diagnostics.
function QR.State()
  return {
    enabled = QR.Enabled(),
    runtime = QR._runtime,
    deferred = QR._refreshDeferred,
    walked = QR._state.walked,
    shown = QR._state.shown,
    upgrades = QR._state.upgrades,
    tradeoffs = QR._state.tradeoffs,
    refreshed = QR._state.refreshed,
  }
end

--- One-line diagnostic for `/mp status`.
function QR.ProbeLine()
  if not QR.Enabled() then
    return "quest rewards: off"
  end
  return ("quest rewards: on (shown %d, upgrades %d, tradeoffs %d)"):format(
    QR._state.shown, QR._state.upgrades, QR._state.tradeoffs)
end
pkg.QuestRewardsProbeLine = function() return QR.ProbeLine() end

-- Hide Touchstone's boxy 25x25 solid-color square glow behind the bobbing
-- green upgrade arrow without editing pristine vendored Marks.lua. Leaves the
-- bright arrow (__arrow) and its dark contrast backing (__dark) untouched.
local function hideArrowGlow(arrow)
  if type(arrow) ~= "table" then return end
  local glow = arrow.__glow
  if type(glow) ~= "table" then return end
  if type(glow.SetShown) == "function" then
    pcall(glow.SetShown, glow, false)
  elseif type(glow.Hide) == "function" then
    pcall(glow.Hide, glow)
  end
end

function QR._installArrowGlowSuppression()
  local marks = rawget(_G, "TouchstoneMarks")
  if type(marks) ~= "table" or type(marks.Attach) ~= "function" then return false end
  if marks.__mightiePackGlowSuppressed then return true end
  local origAttach = marks.Attach
  marks.Attach = function(button, ...)
    local arrow = origAttach(button, ...)
    hideArrowGlow(arrow)
    return arrow
  end
  marks.__mightiePackGlowSuppressed = true
  return true
end

-- ── Runtime event wiring ──────────────────────────────────────────────────
local eventFrame

function QR.EnableRuntime()
  if QR._runtime then return true end
  QR._runtime = true
  QR._installArrowGlowSuppression()
  QR.InstallHooks()

  local cf = rawget(_G, "CreateFrame")
  if type(cf) == "function" then
    local okF, f = pcall(cf, "Frame")
    if okF and type(f) == "table" then
      eventFrame = f
      if type(f.RegisterEvent) == "function" then
        for _, ev in ipairs({
          "QUEST_DETAIL",
          "QUEST_COMPLETE",
          "QUEST_ITEM_UPDATE",
          "QUEST_FINISHED",
          "PLAYER_EQUIPMENT_CHANGED",
          "PLAYER_REGEN_ENABLED",
          -- M10: a reward whose item data was not yet cached reads UNKNOWN
          -- on QUEST_DETAIL/QUEST_COMPLETE. ChestAdvisor and LootRoll both
          -- listen for the arrival; without it the off-spec pills never
          -- appear until the quest UI is closed and reopened.
          "GET_ITEM_INFO_RECEIVED",
          "ITEM_DATA_LOAD_RESULT",
        }) do
          pcall(f.RegisterEvent, f, ev)
        end
      end
      if type(f.SetScript) == "function" then
        pcall(f.SetScript, f, "OnEvent", function(_, event)
          if event == "QUEST_FINISHED" then
            QR._refreshDeferred = false
            QR.Clear()
            return
          end
          if event == "PLAYER_REGEN_ENABLED" then
            if QR._refreshDeferred then
              QR._refreshDeferred = false
              QR.Refresh()
            end
            return
          end
          if event == "GET_ITEM_INFO_RECEIVED" or event == "ITEM_DATA_LOAD_RESULT" then
            -- Only when a quest reward is actually on screen: item data
            -- arriving for an auction or a world drop does zero work here.
            if QR.Enabled() and questRewardUIShown() then
              -- The memo may hold the pre-data UNKNOWN; drop it so the
              -- refreshed evaluation is not served from the stale answer
              -- (interoperates with OffSpec.ClearCache from PR #324).
              if type(pkg.OffSpec) == "table"
                and type(pkg.OffSpec.ClearCache) == "function" then
                pcall(pkg.OffSpec.ClearCache)
              end
              scheduleRefresh(0.10)
            end
            return
          end
          if QR.Enabled() then
            QR.InstallHooks()
            scheduleRefresh(0.05)
          end
        end)
      end
    end
  end

  return true
end

QR._eventFrame = function() return eventFrame end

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
            pcall(QR.EnableRuntime)
            if type(boot.UnregisterEvent) == "function" then
              pcall(boot.UnregisterEvent, boot, "ADDON_LOADED")
            end
          end
        end)
      end
    end
  end
end
