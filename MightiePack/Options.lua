-- MightiePack — Pack Settings (card t_2d2c37b0, the reshape and design pass).
--
-- This panel is the window's second tab and, in the client, the AddOns >
-- MightiePack canvas. It used to answer for three modules: Touchstone, and
-- NodeTrail's skinning / auto-refresh / farming-circle sub-options, plus the
-- Alchemy recipe scan. NodeTrail is its own addon again (card t_75309c97), and
-- the rows that answered for it were left in place — unreachable, because no
-- module builds them — until this card. They are gone now, with their helpers
-- (ntRecipes, applySkinning, applySkinRoute, skinRouteNote, lastModuleWidget,
-- lastAlchemyWidget, syncRecipesBlock): dead code that still reads a store the
-- pack no longer owns is a trap for the next reader, not "leftover polish".
--
-- What is left is the pack's own surface, in the pack's own voice:
--
--   a one-line subtitle      what this tab is for
--   MODULES card             one row per module (data-driven from pkg.modules),
--                            a status word per row, and Touchstone's "Gear for"
--                            as an indented sub-option of its own row
--   FEEDBACK                 the two popups the pack already had (no upload;
--                            the player copies and pastes)
--   footer                   version, interface, and the one command that
--                            prints a diagnostic paste
--
-- Every colour, font, offset and texture here is a token from
-- MightiePack/Theme.lua (tests/theme_tokens_spec.lua holds that line).

local _, pkg = ...

local T = pkg.Theme
if type(T) ~= "table" then
  error("MightiePack/Options.lua needs MightiePack/Theme.lua loaded first", 0)
end
local C = T

local panel = C.NewFrame("Frame", "MightiePackOptionsPanel", nil) or {}
panel.name = "MightiePack"
pkg.optionsPanel = panel

-- BORN HIDDEN (card t_07f778ca, PART A3). The client makes every CreateFrame
-- frame shown, and this one used to stay that way: a DIALOG frame over the
-- UIParent for the whole session, painting nothing until it was built — which is
-- why it was never seen, and why it was still there, over whatever tab was
-- active, when the strata and input defects were born.
--
-- Three surfaces own it, and each says so explicitly: the Settings canvas
-- (Blizzard shows a canvas category's frame when the category is opened), the
-- window's Pack Settings tab (Window.AttachSettings shows it on every
-- activation), and nothing else. An unowned panel must not paint.
if type(panel.Hide) == "function" then pcall(panel.Hide, panel) end

local boxes = {}
pkg.optionsBoxes = boxes

-- ── Reading the client ────────────────────────────────────────────────────
local function call(obj, name, ...)
  local f = type(obj) == "table" and obj[name]
  if type(f) ~= "function" then return false end
  local ok, r = pcall(f, obj, ...)
  if not ok then return false end
  return true, r
end

local function playerClassToken()
  if type(UnitClass) ~= "function" then return nil end
  local ok, _, tok = pcall(UnitClass, "player")
  if ok and type(tok) == "string" then return tok end
  return nil
end

-- (fk/gearfor-auto-label) What Auto is following, in the advisor's words:
-- "Auto (Holy)" when it read a talent tree (the #65 pick), plain "Auto" when it
-- could not. The client's spec read is not asked: on Forever it names the class.
local function autoGearForLabel()
  if type(ChestAdvisor) == "table" and type(ChestAdvisor.autoGearForText) == "function" then
    local ok, text = pcall(ChestAdvisor.autoGearForText, playerClassToken())
    if ok and type(text) == "string" and text ~= "" then return text end
  end
  return "Auto"
end

-- ── "Gear for": the one sub-option the pack still has ─────────────────────
local function gearForChoices()
  local out = { { key = nil, label = autoGearForLabel() } }
  if type(ChestAdvisor) == "table" and type(ChestAdvisor.specsFor) == "function" then
    local list = ChestAdvisor.specsFor(playerClassToken())
    if type(list) == "table" then
      for _, e in ipairs(list) do
        out[#out + 1] = { key = e.key, label = e.name }
      end
    end
  end
  return out
end

local function currentGearForKey()
  if type(ChestAdvisor) == "table" and type(ChestAdvisor.gearForKey) == "function" then
    local ok, key = pcall(ChestAdvisor.gearForKey)
    if ok then return key end
  end
  return nil
end

local function applyGearFor(key)
  if type(ChestAdvisor) == "table" and type(ChestAdvisor.setGearFor) == "function" then
    pcall(ChestAdvisor.setGearFor, key)
  end
end

local function gearForLabelFor(key)
  for _, c in ipairs(gearForChoices()) do
    if (c.key == nil and key == nil) or (c.key ~= nil and c.key == key) then
      return c.label
    end
  end
  return "Auto"
end

-- The settings page's tooltips go through the kit (audit A-05):
-- T.Tooltip owns the GameTooltip block the rows each restated.
local function tip(self, title, body)
  if type(T) == "table" and type(T.Tooltip) == "function" then
    T.Tooltip(self, title, body)
  end
end
local function hideTip()
  if type(T) == "table" and type(T.HideTooltip) == "function" then
    T.HideTooltip()
  end
end

local function setButtonLabel(btn, text)
  if type(btn) ~= "table" then return end
  if type(btn._label) == "table" then
    call(btn._label, "SetText", text)
  end
  call(btn, "SetText", text)
end

local gearForDD
local function refreshGearForButton()
  if type(gearForDD) == "table" and type(gearForDD.Refresh) == "function" then
    gearForDD:Refresh()
    return
  end
  local btn = boxes.GearFor
  if not btn then return end
  setButtonLabel(btn, gearForLabelFor(currentGearForKey()))
end

local function touchstoneOn()
  if boxes.Touchstone and type(boxes.Touchstone.GetChecked) == "function" then
    return boxes.Touchstone:GetChecked() and true or false
  end
  if type(pkg.IsModuleEnabled) == "function" then
    local ok, on = pcall(pkg.IsModuleEnabled, "Touchstone")
    if ok then return on == true end
  end
  return false
end

-- Whether TownList's own sub-option ("Auto-open in rested zones") is on show:
-- the module is enabled and did not refuse to run. Same reading as the
-- Touchstone row's sub-option, through the pack's own checks.
local function townListOn()
  local def = pkg.modules and pkg.modules.TownList
  if type(def) ~= "table" then return false end
  if type(pkg.IsModuleInert) == "function" then
    local okI, inert = pcall(pkg.IsModuleInert, "TownList")
    if okI and inert then return false end
  end
  if type(pkg.IsModuleEnabled) == "function" then
    local ok, on = pcall(pkg.IsModuleEnabled, "TownList")
    if ok then return on == true end
  end
  return false
end

-- ── The panel's own furniture, built once ─────────────────────────────────
local function label(parent, fontToken, colorToken, text)
  if type(C) ~= "table" or type(C.Text) ~= "function" then return nil end
  return C.Text(parent, fontToken, colorToken, text)
end

local function rule(parent, anchor)
  if type(C) ~= "table" or type(C.Rule) ~= "function" then return nil end
  local r = C.Rule(parent)
  if type(r) == "table" then
    call(r, "SetPoint", "TOPLEFT", anchor, "BOTTOMLEFT", 0, -T.space.sm)
    call(r, "SetPoint", "TOPRIGHT", anchor, "BOTTOMRIGHT", 0, -T.space.sm)
  end
  return r
end

local function makeButton(parent, text, opts)
  opts = opts or {}
  if type(T) == "table" and type(T.Button) == "function" then
    return T.Button(parent, text, opts)
  end
  local btn = (type(T) == "table" and type(T.NewFrame) == "function")
    and T.NewFrame("Button", nil, parent)
    or (type(CreateFrame) == "function" and CreateFrame("Button", nil, parent) or nil)
  if type(btn) ~= "table" then return nil end
  call(btn, "SetText", text or "")
  if type(opts.onClick) == "function" then call(btn, "SetScript", "OnClick", opts.onClick) end
  if type(opts.onEnter) == "function" then call(btn, "SetScript", "OnEnter", opts.onEnter) end
  if type(opts.onLeave) == "function" then call(btn, "SetScript", "OnLeave", opts.onLeave) end
  return btn
end

-- Scrollable body (fixes Hark-A-19 overflow): wraps the stacked settings
-- sections inside T.ScrollList while keeping the footer pinned at the foot of
-- `panel`. Falls back cleanly to `panel` if T.ScrollList is unavailable.
local scrollList = (type(T.ScrollList) == "function")
  and T.ScrollList(panel, { step = T.space.lg }) or nil
local content = (type(scrollList) == "table"
  and ((type(scrollList.child) == "table" and scrollList.child)
    or (type(scrollList.content) == "table" and scrollList.content)))
  or panel
if type(scrollList) == "table" and type(scrollList.frame) == "table" then
  call(scrollList.frame, "SetPoint", "TOPLEFT", panel, "TOPLEFT", 0, 0)
  call(scrollList.frame, "SetPoint", "BOTTOMRIGHT", panel, "BOTTOMRIGHT", 0, T.space.xl)
end
pkg.optionsScrollList = scrollList

-- The panel is hosted by the window's settings tab (SetAllPoints) and by the
-- Settings canvas; both give it its size, so the furniture anchors to the
-- scrollable content host rather than to a fixed width.
local subtitle = label(content, "hint", "textMuted",
  "Touchstone is the pack's product. Turn a module on or off here.")
if type(subtitle) == "table" then
  call(subtitle, "SetPoint", "TOPLEFT", content, "TOPLEFT", 0, 0)
  call(subtitle, "SetPoint", "TOPRIGHT", content, "TOPRIGHT", 0, 0)
  call(subtitle, "SetJustifyH", "LEFT")
end

-- ── MODULES: one card, one row per module ─────────────────────────────────
local function moduleList()
  local out = {}
  for _, name in ipairs(pkg.moduleOrder or {}) do
    if pkg.modules and pkg.modules[name] then out[#out + 1] = name end
  end
  return out
end

local moduleCard, moduleHeading
local stateWords = {}

--- Lay the card out for the rows it has right now. Called from the build, so a
--- module turned on/off (which adds or removes the "Gear for" sub-row) resizes
--- the card instead of leaving a hole.
local moduleCardH = 0
local function layoutModuleCard()
  if type(moduleCard) ~= "table" then
    moduleCardH = 0
    return 0
  end
  local defs = moduleList()
  local subRows = (touchstoneOn() and 1 or 0) + (townListOn() and 1 or 0)
  local pad = T.space.md
  local headingH = T.size.rowPitch
  local height = pad + headingH + (#defs + subRows) * T.size.rowPitch + pad
  moduleCardH = height
  call(moduleCard, "SetHeight", height)
  if type(moduleHeading) == "table" then
    call(moduleHeading, "SetPoint", "TOPLEFT", moduleCard, "TOPLEFT", pad, -pad)
  end
  return height
end

local function buildModuleCard()
  if type(moduleCard) ~= "table" then
    moduleCard = C.Panel(content, { bg = "panelBg", edge = "hairline" })
    if type(moduleCard) ~= "table" then return end
    call(moduleCard, "SetPoint", "TOPLEFT", subtitle, "BOTTOMLEFT", 0, -T.space.md)
    call(moduleCard, "SetPoint", "TOPRIGHT", subtitle, "BOTTOMRIGHT", 0, -T.space.md)
    moduleHeading = label(moduleCard, "small", "textDim", "MODULES")
  end
  call(moduleCard, "Show")
  layoutModuleCard()
end

local function buildModuleRows()
  if type(moduleCard) ~= "table" then return end
  local pad = T.space.md
  local y = pad + T.size.rowPitch
  for _, name in ipairs(moduleList()) do
    local def = pkg.modules and pkg.modules[name]
    local cb = boxes[name]
    if not cb then
      -- The kit's checkbox now (audit A-01): flat box, client check
      -- art, kit label — no UICheckButtonTemplate.
      if type(T.Checkbox) == "function" then
        local labelText = (def and def.title) or name
        if def and def.stub then labelText = labelText .. " (coming soon)" end
        cb = T.Checkbox(moduleCard, {
          label = labelText,
          onClick = function(self)
            local on = self:GetChecked() and true or false
            if on then
              pkg.SetModuleEnabled(name, true)
              pkg.EnableModules()
              -- A module can refuse to run (Touchstone while the standalone
              -- addon folder is installed). Its Enable() has already printed
              -- why; "enabled." here would be a lie.
              if not (def and def.inert) then
                pkg.Print(((def and def.title) or name) .. " enabled.")
              end
              pkg.SyncOptionsRows()
            else
              StaticPopup_Show("MIGHTIEPACK_DISABLE_MODULE", (def and def.title) or name, nil,
                { name = name, checkbox = self })
            end
          end,
          onEnter = function(self)
            tip(self, (def and def.title) or name, def and def.notes)
          end,
          onLeave = function()
            hideTip()
          end,
        })
      end
      if type(cb) == "table" then
        if def and def.stub then call(cb, "Disable") end
        boxes[name] = cb
      end
    end

    -- The state word: the row says what it does RIGHT NOW, in words, not
    -- only by the box being ticked. "off" is dim, "on" is the pack's text
    -- colour — no green/red here, because a module being off is a choice,
    -- not a warning. Created or REPAIRED on every sync (audit round 2,
    -- B26): it used to be created only inside the first-build branch
    -- above, so a word that failed to build (or was lost) never came back
    -- while the checkbox lived.
    if type(stateWords[name]) ~= "table" then
      local word = label(moduleCard, "small", "textDim", "")
      if type(word) == "table" then
        call(word, "SetPoint", "RIGHT", moduleCard, "RIGHT", -pad, 0)
        stateWords[name] = word
      end
    end

    if type(cb) == "table" then
      call(cb, "ClearAllPoints")
      call(cb, "SetPoint", "TOPLEFT", moduleCard, "TOPLEFT", pad, -y)
      -- The row presents the RUNNING state, not only the saved one
      -- (round-2 audit B3): a module whose Enable refused — def.inert,
      -- read through pkg.IsModuleInert — renders unticked with an
      -- inert state word, even while its saved setting is on. The
      -- saved setting itself is untouched: unticking here is paint,
      -- and clearing the refusal restores the tick on the next sync.
      local inert = type(pkg.IsModuleInert) == "function"
        and pkg.IsModuleInert(name) or false
      if def and def.stub then
        call(cb, "SetChecked", false)
      else
        call(cb, "SetChecked", pkg.IsModuleEnabled(name) and not inert)
      end

      local on = type(pkg.IsModuleEnabled) == "function" and pkg.IsModuleEnabled(name) or false
      local word = stateWords[name]
      if type(word) == "table" then
        -- The word rides its own row (round-2 follow-up, live on the
        -- .84 beta): it was anchored once, at creation above, to the
        -- CARD's centre-right, so every module's word stacked on that
        -- one point and the player saw a single "on" floating between
        -- the rows. Re-anchor on every sync, in the same pass that sets
        -- the checkbox's point: right edge on the card, vertical centre
        -- on this row's band (y is still this row's top here) — so
        -- creation, B26 repair and any future row reordering all land
        -- the word on the row it describes.
        call(word, "ClearAllPoints")
        call(word, "SetPoint", "RIGHT", moduleCard, "TOPRIGHT", -pad,
          -(y + T.size.rowPitch / 2))
        if inert then
          call(word, "SetText", (def and def.inertWord) or "inactive")
          local r, g, b, a = T.R("textDim")
          call(word, "SetTextColor", r, g, b, a)
        else
          call(word, "SetText", on and "on" or "off")
          local r, g, b, a = T.R(on and "text" or "textDim")
          call(word, "SetTextColor", r, g, b, a)
        end
      end
      y = y + T.size.rowPitch

      -- Touchstone's own sub-option, indented under its row: which spec the
      -- scoring is for. It exists only while Touchstone is on, because there is
      -- nothing it could mean otherwise.
      if name == "Touchstone" then
        local showGear = on and not inert
        -- The sub-option gets its own ROW frame, height = one row pitch. The
        -- label and the button are then centred in that row, which is why a
        -- 16px label and a 24px button sit on one line instead of drifting:
        -- anchoring a font string to the card and adding "half a row" only
        -- works if you already know the string's height.
        if not boxes.GearForRow then
          local row = T.NewFrame("Frame", nil, moduleCard)
          if type(row) == "table" then
            call(row, "SetHeight", T.size.rowPitch)
            boxes.GearForRow = row
          end
        end
        if not boxes.GearForLabel and type(boxes.GearForRow) == "table" then
          boxes.GearForLabel = label(boxes.GearForRow, "body", "textMuted", "Gear for")
        end
        if not boxes.GearFor then
          local btn = nil
          if type(boxes.GearForRow) == "table" and type(T.Dropdown) == "function" then
            local function gearForTip(self)
              tip(self, "Gear for", "Which spec Touchstone scores and gates gear for, using that spec's Wowhead stat priority. Auto follows your current talents. A chosen spec wins over talents and over /up role. Tanks default to Wowhead's Balanced list (or Defensive for Feral Bear); other variants are in this list.")
            end
            local dd = T.Dropdown(boxes.GearForRow, {
              width = T.size.gearForW,
              getLabel = function()
                return gearForLabelFor(currentGearForKey())
              end,
              getOptions = function()
                local cur = currentGearForKey()
                local out = {}
                for _, c in ipairs(gearForChoices()) do
                  out[#out + 1] = { value = c.key, label = c.label,
                    current = (c.key == nil and cur == nil)
                      or (c.key ~= nil and c.key == cur) }
                end
                return out
              end,
              onSelect = function(entry)
                applyGearFor(entry.value)
                refreshGearForButton()
              end,
              onEnter = gearForTip,
              onLeave = function()
                hideTip()
              end,
            })
            if type(dd) == "table" then
              gearForDD = dd
              btn = dd.button
            end
            -- The row band answers the hover too, not only the face:
            -- the "Gear for" words are a FontString (never a mouse
            -- target), and a settings row whose label is dead to the
            -- mouse reads as a row with no tooltip at all.
            call(boxes.GearForRow, "EnableMouse", true)
            call(boxes.GearForRow, "SetScript", "OnEnter", gearForTip)
            call(boxes.GearForRow, "SetScript", "OnLeave", function()
              hideTip()
            end)
          end
          if type(btn) == "table" then
            call(btn, "SetSize", T.size.gearForW, T.space.lg)
            boxes.GearFor = btn
          end
        end
        local lab, btn, row = boxes.GearForLabel, boxes.GearFor, boxes.GearForRow
        if type(row) == "table" then
          call(row, "ClearAllPoints")
          call(row, "SetPoint", "TOPLEFT", moduleCard, "TOPLEFT",
            pad + T.size.subIndent, -y)
          -- A second point, deliberately: a one-point row has no
          -- width, and a widthless frame owns no mouse — the row's
          -- hover band (its OnEnter tooltip) needs the card's inner
          -- width stated, the shape the feature rows already have.
          call(row, "SetPoint", "TOPRIGHT", moduleCard, "TOPRIGHT",
            -pad, -y)
          if showGear then call(row, "Show") else call(row, "Hide") end
        end
        if type(lab) == "table" then
          call(lab, "ClearAllPoints")
          call(lab, "SetPoint", "LEFT", row or moduleCard, "LEFT", 0, 0)
          if showGear then call(lab, "Show") else call(lab, "Hide") end
        end
        if type(btn) == "table" then
          call(btn, "ClearAllPoints")
          call(btn, "SetPoint", "LEFT", lab or row or moduleCard, "RIGHT", T.space.sm, 0)
          if showGear then
            call(btn, "Show")
            refreshGearForButton()
          else
            call(btn, "Hide")
          end
        end
        if showGear then y = y + T.size.rowPitch end
      end

      -- TownList's own sub-option, indented under its row: the brief's
      -- "Auto-open in rested zones" toggle (default ON; the module stays
      -- silent when nothing is actionable — that silence is the module's own
      -- rule, not this box's). Shown only while TownList is on, the same
      -- shape Touchstone's sub-option takes.
      if name == "TownList" then
        local showAuto = on and not inert
        if not boxes.TownListAutoRow then
          local row = T.NewFrame("Frame", nil, moduleCard)
          if type(row) == "table" then
            call(row, "SetHeight", T.size.rowPitch)
            boxes.TownListAutoRow = row
          end
        end
        if not boxes.TownListAuto and type(boxes.TownListAutoRow) == "table"
          and type(T.Checkbox) == "function" then
          local function autoTip(self)
            tip(self, "Auto-open in rested zones",
              "Open the TownList window by itself when you enter a rested zone (an inn) and there is at least one item to buy. Silent when nothing is actionable.")
          end
          local autoCb = T.Checkbox(boxes.TownListAutoRow, {
            label = "Auto-open in rested zones",
            onClick = function(self)
              local now = self:GetChecked() and true or false
              if type(pkg.TownList) == "table"
                and type(pkg.TownList.SetAutoPopup) == "function" then
                pkg.TownList.SetAutoPopup(now)
              end
            end,
            onEnter = autoTip,
            onLeave = function() hideTip() end,
          })
          if type(autoCb) == "table" then
            boxes.TownListAuto = autoCb
            -- The row band answers the hover too (the Gear-for row's rule):
            -- a FontString is never a mouse target.
            call(boxes.TownListAutoRow, "EnableMouse", true)
            call(boxes.TownListAutoRow, "SetScript", "OnEnter", autoTip)
            call(boxes.TownListAutoRow, "SetScript", "OnLeave", function() hideTip() end)
          end
        end
        local tlRow, tlCb = boxes.TownListAutoRow, boxes.TownListAuto
        if type(tlRow) == "table" then
          call(tlRow, "ClearAllPoints")
          call(tlRow, "SetPoint", "TOPLEFT", moduleCard, "TOPLEFT",
            pad + T.size.subIndent, -y)
          call(tlRow, "SetPoint", "TOPRIGHT", moduleCard, "TOPRIGHT", -pad, -y)
          if showAuto then call(tlRow, "Show") else call(tlRow, "Hide") end
        end
        if type(tlCb) == "table" then
          call(tlCb, "ClearAllPoints")
          call(tlCb, "SetPoint", "LEFT", tlRow or moduleCard, "LEFT", 0, 0)
          local autoOn = true
          if type(pkg.TownList) == "table" and type(pkg.TownList.AutoPopup) == "function" then
            autoOn = pkg.TownList.AutoPopup() and true or false
          end
          call(tlCb, "SetChecked", autoOn)
          if showAuto then call(tlCb, "Show") else call(tlCb, "Hide") end
        end
        if showAuto then y = y + T.size.rowPitch end
      end
    end
  end
  layoutModuleCard()
end

-- ── WHISPERS: the module's saved settings, on the page (W-03) ──────────────
-- Eleven of the module's twelve saved settings used to be reachable only by
-- hand-editing MightiePackWhisperDB. Pack doctrine is settings in Options: the
-- rows below write the ONE settings table the engine reads, through the
-- engine's own setters (pkg.Whispers.SetUserSetting / SetRetentionDays), so a
-- change made here behaves exactly like one made from /mpw and nothing waits
-- for a reload.
--
-- Shown only while the Whispers module is enabled and actually running — the
-- rule Touchstone's and TownList's sub-options already follow (a standalone
-- WhisperMessenger folder makes the module inert, and the engine then reads
-- The storage caps (200 lines a chat, 100 chats) are Bundle B settings
-- now: the choice rows below set them through W.SetCap, clamped and
-- applied without a reload.
local whispersHeading, whispersRule
local whispersRows = {}
local whispersWidgets = {}
local whispersRetentionRow, whispersRetentionTxt, whispersRetentionDD
-- Composer extras: ten quick-reply slots (Settings editor).
local whispersQuickRows, whispersQuickEdits = {}, {}
-- Moderation: the blocked-players list (one row per live block + Unblock) and
-- the keyword-rule editor (an add box + one row per rule + Remove).
local whispersBlockRows, whispersBlockLabels, whispersBlockButtons = {}, {}, {}
local whispersBlockHead
local whispersKeywordHead, whispersKeywordInputRow, whispersKeywordEdit
local whispersKeywordRows, whispersKeywordLabels, whispersKeywordButtons = {}, {}, {}
-- The last visible row of the Whispers section (the FEATURES heading anchors
-- under it — a module on/off re-flows the page instead of leaving a hole).
local whispersTailRow
-- How many ROW PITCHES the moderation block contributes to the page height:
-- the blocked-players head + one row per block slot + the keyword head + the
-- keyword add row (heading alone on one pitch, the box + Add on the next) +
-- one row per keyword rule. Those rows are rebuilt every pass (they follow the
-- live block list and rule list), so they stay out of whispersRows and ride
-- in this count instead — computeContentHeight adds it to #whispersRows.
local whispersModRows = 0

local WHISPERS_FLAG_ROWS = {
  {
    key = "hideFromDefaultChat", box = "WhispersHide",
    label = "Hide whispers from the default chat",
    tipTitle = "Hide whispers from the default chat",
    tipBody = "Whispers go to the Whispers window only, not the default chat frames. The same switch as /mpw hide on|off — either one moves the other. Applies immediately.",
  },
  {
    key = "autoOpenIncoming", box = "WhispersAutoOpenIncoming",
    label = "Open the window on an incoming whisper",
    tipTitle = "Open the window on an incoming whisper",
    tipBody = "The Whispers window opens by itself when a new whisper arrives (never during combat). History from before the change never opens it. Applies immediately.",
  },
  {
    key = "autoOpenOutgoing", box = "WhispersAutoOpenOutgoing",
    label = "Open the window when I whisper someone",
    tipTitle = "Open the window when I whisper someone",
    tipBody = "The Whispers window opens by itself when you send a whisper (never during combat). Applies immediately.",
  },
  {
    key = "playSoundOnWhisper", box = "WhispersPlaySound",
    label = "Play a sound on an incoming whisper",
    tipTitle = "Play a sound on an incoming whisper",
    tipBody = "Plays the ping sound for a new whisper while its conversation is not open. With 'Hide whispers from the default chat' on, this box starts ticked; ticking or unticking it here makes an explicit choice that always wins. Applies immediately.",
  },
  {
    key = "playSoundOnSend", box = "WhispersPlaySoundSend",
    label = "Play a sound when I whisper",
    tipTitle = "Play a sound when I whisper",
    tipBody = "Plays the sent sound when you send a whisper. Applies immediately.",
  },
  {
    key = "flashTaskbarOnWhisper", box = "WhispersFlashTaskbar",
    label = "Flash the taskbar on an incoming whisper",
    tipTitle = "Flash the taskbar on an incoming whisper",
    tipBody = "Flashes the game icon on the Windows taskbar when a new whisper arrives and its conversation is not open. On by default. Applies immediately.",
  },
  -- The comm channel's two behaviour toggles (Comm.lua, Dec 28 2026). Both are
  -- the original's own switches and both mean the same thing off: nothing is
  -- sent on the channel for that feature.
  {
    key = "trueSeenReceipts", box = "WhispersTrueSeen",
    label = "True Seen receipts with other MightiePack users",
    tipTitle = "True Seen receipts",
    tipBody = "When a contact also runs MightiePack, their client confirms the moment they read your whisper and that confirmation is your Seen line; their whispers are acknowledged the same way. Contacts without the pack keep the local Seen you have today. Off: no receipts are sent or shown on the channel.",
  },
  {
    key = "typingIndicators", box = "WhispersTyping",
    label = "Typing indicators with other MightiePack users",
    tipTitle = "Typing indicators",
    tipBody = "Lets contacts who also run MightiePack see \"typing…\" while you type to them, and shows it to you while they type. On by default. Off: nothing is sent on the channel.",
  },
  -- Bundle A-2: the /who lookup gate (the original's own switch). The thread
  -- header's level / race / class second line comes from quiet /who answers,
  -- rate-limited and cached; off means no /who query ever goes out.
  {
    key = "whoLookups", box = "WhispersWhoLookups",
    label = "Look up players with /who",
    tipTitle = "Look up players with /who",
    tipBody = "Fills in a player's level, race and class in the thread header with a quiet /who when you open a chat. /who is rate-limited, so lookups are spaced out (one per 5 s, one per name per 10 minutes) and the answer is cached. On by default; off means no /who lookup ever goes out.",
  },
  -- Bundle B behaviour toggles (parity Card 6).
  {
    key = "escClosesWindow", box = "WhispersEscCloses",
    label = "Esc closes the Whispers window",
    tipTitle = "Esc closes the Whispers window",
    tipBody = "Esc hides the window at once, even while the composer is focused. Off: the first Esc only clears the composer focus and the next Esc closes. On by default. Applies immediately.",
  },
  {
    key = "lockWindowPosition", box = "WhispersLockPosition",
    label = "Lock the window position",
    tipTitle = "Lock the window position",
    tipBody = "The window cannot be dragged to a new place while this is on. Off by default. Applies immediately.",
  },
  {
    key = "hideOnCombat", box = "WhispersHideOnCombat",
    label = "Hide the window when combat starts",
    tipTitle = "Hide the window when combat starts",
    tipBody = "The window closes the moment combat starts (unread whispers stay in the store and still open the rail afterwards). Off by default. Applies immediately.",
  },
  {
    key = "dimWhenMoving", box = "WhispersDimWhenMoving",
    label = "Dim the window while moving it",
    tipTitle = "Dim the window while moving it",
    tipBody = "The window fades a little while you drag it and returns to full brightness when you let go. Off by default. Applies immediately.",
  },
  {
    key = "autoFocusChatInput", box = "WhispersAutoFocus",
    label = "Focus the chat input when the window opens",
    tipTitle = "Focus the chat input when the window opens",
    tipBody = "Opening the window puts the caret in the composer straight away. Off by default — an incoming whisper never focuses it. Applies immediately.",
  },
  {
    key = "deselectAfterSend", box = "WhispersDeselectAfterSend",
    label = "Deselect the chat input after sending",
    tipTitle = "Deselect the chat input after sending",
    tipBody = "After a whisper goes out, the keyboard goes back to the game instead of staying in the composer. Off by default. Applies immediately.",
  },
  {
    key = "showPlayerLevels", box = "WhispersShowLevels",
    label = "Show player levels in the thread header",
    tipTitle = "Show player levels in the thread header",
    tipBody = "The header's second line shows the player's level (from the /who lookup) ahead of race and class. Off hides only the level word. On by default. Applies immediately.",
  },
}

-- Retention: ONE days control writing BOTH age fields the engine keeps
-- (messageMaxAge, conversationMaxAge, stored in seconds). "forever" is the
-- module's own FOREVER_SECONDS — never delete.
local WHISPERS_RETENTION_CHOICES = {
  { value = 7, label = "7 days" },
  { value = 14, label = "14 days" },
  { value = 30, label = "30 days" },
  { value = 60, label = "60 days" },
  { value = 90, label = "90 days" },
  { value = 180, label = "180 days" },
  { value = 365, label = "365 days" },
  { value = "forever", label = "Never delete" },
}

-- Bundle B choice rows: the two storage caps (engine clamps: messages
-- 10..1000, contacts 10..500) and the notification-sound picks. Caps
-- write through W.SetCap, sounds through W.SetNotificationSound.
local WHISPERS_CAP_CHOICES = {
  { value = 50, label = "50" }, { value = 100, label = "100" },
  { value = 200, label = "200" }, { value = 300, label = "300" },
  { value = 500, label = "500" }, { value = 1000, label = "1000" },
}
local WHISPERS_CONTACT_CHOICES = {
  { value = 25, label = "25" }, { value = 50, label = "50" },
  { value = 100, label = "100" }, { value = 200, label = "200" },
  { value = 500, label = "500" },
}
local WHISPERS_SOUND_LABELS = {
  whisper = "Whisper", ping = "Ping", chime = "Chime", bell = "Bell",
  raid_warning = "Raid warning", ready = "Ready check", queue = "Queue",
  alert = "Alert", sigil = "Sigil", map = "Map", ding = "Ding",
  glyph = "Glyph", orb = "Orb", spark = "Spark", echo = "Echo",
  pulse = "Pulse",
}
local WHISPERS_CHOICE_ROWS = {
  {
    kind = "cap", box = "WhispersMaxMessages", label = "Max messages per chat",
    choices = WHISPERS_CAP_CHOICES, field = "maxMessagesPerConversation",
    tipTitle = "Max messages per chat",
    tipBody = "How many lines one chat keeps (newest first). Lowering it trims older lines at once; pinned chats keep up to 2000 lines. Range 10 to 1000. Applies immediately.",
  },
  {
    kind = "cap", box = "WhispersMaxContacts", label = "Max contacts",
    choices = WHISPERS_CONTACT_CHOICES, field = "maxConversations",
    tipTitle = "Max contacts",
    tipBody = "How many chats are kept before the oldest idle one goes. Range 10 to 500. Applies immediately.",
  },
  {
    kind = "sound", box = "WhispersIncomingSound", label = "Incoming whisper sound",
    which = "incoming", field = "incomingSound",
    tipTitle = "Incoming whisper sound",
    tipBody = "The sound for a new whisper (only while the sound toggle above is on). It plays on the Master channel, so it still fires when the game's sound categories are muted. Applies immediately.",
  },
  {
    kind = "sound", box = "WhispersSentSound", label = "Sent whisper sound",
    which = "sent", field = "sentSound",
    tipTitle = "Sent whisper sound",
    tipBody = "The sound for a whisper you send (only while the sent-sound toggle above is on). It plays on the Master channel. Applies immediately.",
  },
}

local function whispersEngine()
  return type(pkg.Whispers) == "table" and pkg.Whispers or nil
end

local function whispersSettings()
  local W = whispersEngine()
  if type(W) ~= "table" or type(W.ActiveSettings) ~= "function" then return nil end
  local ok, settings = pcall(W.ActiveSettings)
  if ok and type(settings) == "table" then return settings end
  return nil
end

-- Whether the section means anything right now: the module is enabled and did
-- not refuse to run.
local function whispersOn()
  local def = pkg.modules and pkg.modules.Whispers
  if type(def) ~= "table" then return false end
  if type(pkg.IsModuleInert) == "function" then
    local okI, inert = pcall(pkg.IsModuleInert, "Whispers")
    if okI and inert then return false end
  end
  if type(pkg.IsModuleEnabled) == "function" then
    local ok, on = pcall(pkg.IsModuleEnabled, "Whispers")
    if ok then return on == true end
  end
  return false
end

local function whispersShown()
  return whispersOn() and whispersEngine() ~= nil
end

-- What each box shows: the same read the engine makes when it uses the
-- setting (Core.SetHideFromDefaultChat, Window.AutoOpen, W.AlertIncoming,
-- W.PlaySentSound) — so the page never claims a sound plays when it will not.
-- playSoundOnWhisper goes through W.EffectivePlaySoundOnWhisper: A8's nil
-- means "on when hide is on", and a saved false is an explicit choice.
local function whispersFlagValue(key, settings)
  if type(settings) ~= "table" then return false end
  if key == "playSoundOnWhisper" then
    local W = whispersEngine()
    if type(W) == "table" and type(W.EffectivePlaySoundOnWhisper) == "function" then
      return W.EffectivePlaySoundOnWhisper(settings) == true
    end
    return settings.playSoundOnWhisper == true
  end
  if key == "flashTaskbarOnWhisper" then
    return settings.flashTaskbarOnWhisper ~= false
  end
  if key == "whoLookups" then
    -- Bundle A-2: a missing saved key means ON (the original's default).
    return settings.whoLookups ~= false
  end
  if key == "escClosesWindow" or key == "showPlayerLevels" then
    -- Bundle B: a missing saved key means ON (the engine defaults).
    return settings[key] ~= false
  end
  return settings[key] == true
end

local function whispersRetentionDays(settings)
  local W = whispersEngine()
  if type(settings) ~= "table" or type(W) ~= "table"
    or type(W.RetentionDays) ~= "function" then
    return nil
  end
  local ok, days = pcall(W.RetentionDays, settings)
  if ok then return days end
  return nil
end

-- The face of the retention control, from the saved seconds: "30 days",
-- "Never" (FOREVER_SECONDS), "2.5 days" for a hand-edited value, or "Custom"
-- when the two age fields disagree (the control writes both equal).
local function whispersRetentionLabel(settings)
  local days = whispersRetentionDays(settings)
  if days == "forever" then return "Never delete" end
  if type(days) == "number" and days > 0 then
    local whole = math.floor(days + 0.5)
    if math.abs(days - whole) < 0.01 then
      return whole == 1 and "1 day" or (whole .. " days")
    end
    return string.format("%.1f days", days)
  end
  return "Custom"
end

local function whispersRetentionTip(self)
  tip(self, "Keep whisper history",
    "How long a whisper is kept: lines older than this go, and a conversation idle longer than this goes whole. One setting writes both of the engine's age fields; pinned conversations are kept. Changes take effect immediately.")
end

-- Moderation, its runtime and its clock, read FRESH at every call (M-01).
-- Options.lua no longer builds its rows at file load, and even when it does
-- build later the engine may publish or swap W.runtime afterwards — so the
-- closures built in buildWhispersSection must resolve these at click time,
-- never capture them at build time.
local function moderationTable()
  local W = whispersEngine()
  return type(W) == "table" and type(W.Moderation) == "table" and W.Moderation or nil
end

local function moderationRuntime()
  local W = whispersEngine()
  return type(W) == "table" and W.runtime or nil
end

-- The block labels read the module's own clock (S5: never a bare os.time()
-- in a shipping file; Moderation.Now prefers the runtime's rt.now and falls
-- back to the client's time()).
local function moderationClock()
  local Mod = moderationTable()
  if type(Mod) == "table" and type(Mod.Now) == "function" then
    return Mod.Now(moderationRuntime())
  end
  return nil
end

local function buildWhispersSection()
  local shown = whispersShown()
  if type(whispersHeading) ~= "table" then
    whispersHeading = label(content, "small", "textDim", "WHISPERS")
    if type(whispersHeading) == "table" then
      call(whispersHeading, "SetJustifyH", "LEFT")
      whispersRule = rule(content, whispersHeading)
    end
  end

  local anchor, anchorY = whispersHeading or subtitle, -T.space.sm
  for index, spec in ipairs(WHISPERS_FLAG_ROWS) do
    local row = whispersRows[index]
    if type(row) ~= "table" then
      row = (type(T.NewFrame) == "function") and T.NewFrame("Frame", nil, content) or nil
      if type(row) == "table" then
        call(row, "SetHeight", T.size.rowPitch)
        whispersRows[index] = row
      end
    end
    if type(row) == "table" then
      call(row, "ClearAllPoints")
      call(row, "SetPoint", "TOPLEFT", anchor, "BOTTOMLEFT", 0, anchorY)
      call(row, "SetPoint", "TOPRIGHT", anchor, "BOTTOMRIGHT", 0, anchorY)
      local cb = whispersWidgets[spec.key]
      if type(cb) ~= "table" and type(T.Checkbox) == "function" then
        local key = spec.key
        cb = T.Checkbox(row, {
          label = spec.label,
          onClick = function(self)
            local on = self:GetChecked() and true or false
            local W = whispersEngine()
            if type(W) == "table" and type(W.SetUserSetting) == "function" then
              pcall(W.SetUserSetting, key, on)
            end
            pkg.SyncOptionsRows()
          end,
          onEnter = function(self) tip(self, spec.tipTitle, spec.tipBody) end,
          onLeave = function() hideTip() end,
        })
        if type(cb) == "table" then
          call(cb, "SetPoint", "LEFT", row, "LEFT", 0, 0)
          whispersWidgets[spec.key] = cb
          boxes[spec.box] = cb
        end
      end
      if type(cb) == "table" then
        call(cb, "SetChecked", whispersFlagValue(spec.key, whispersSettings()))
        if shown then call(cb, "Show") else call(cb, "Hide") end
      end
      if shown then call(row, "Show") else call(row, "Hide") end
      anchor, anchorY = row, 0
    end
  end

  -- Bundle B choice rows (caps + notification sounds): label then a
  -- dropdown, each writing through its engine setter and re-syncing.
  for _, spec in ipairs(WHISPERS_CHOICE_ROWS) do
    local row = whispersWidgets[spec.box .. "Row"]
    if type(row) ~= "table" then
      row = (type(T.NewFrame) == "function") and T.NewFrame("Frame", nil, content) or nil
      if type(row) == "table" then
        call(row, "SetHeight", T.size.rowPitch)
        whispersWidgets[spec.box .. "Row"] = row
        whispersRows[#whispersRows + 1] = row
      end
    end
    if type(row) == "table" then
      call(row, "ClearAllPoints")
      call(row, "SetPoint", "TOPLEFT", anchor, "BOTTOMLEFT", 0, anchorY)
      call(row, "SetPoint", "TOPRIGHT", anchor, "BOTTOMRIGHT", 0, anchorY)
      local txt = whispersWidgets[spec.box .. "Txt"]
      if type(txt) ~= "table" then
        txt = label(row, "body", "textMuted", spec.label)
        if type(txt) == "table" then
          call(txt, "SetPoint", "LEFT", row, "LEFT", 0, 0)
          whispersWidgets[spec.box .. "Txt"] = txt
        end
      end
      local dd = whispersWidgets[spec.box]
      if type(dd) ~= "table" and type(T.Dropdown) == "function" then
        local field, kind, which = spec.field, spec.kind, spec.which
        local function currentValue()
          local settings = whispersSettings()
          if type(settings) ~= "table" then return nil end
          return settings[field]
        end
        local function choiceList()
          if kind == "sound" then
            local W = whispersEngine()
            local out = {}
            if type(W) == "table" and type(W.SOUND_IDS) == "table" then
              local names = {}
              for name in pairs(W.SOUND_IDS) do names[#names + 1] = name end
              table.sort(names)
              for _, name in ipairs(names) do
                out[#out + 1] = { value = name,
                  label = WHISPERS_SOUND_LABELS[name] or name }
              end
            end
            return out
          end
          return spec.choices
        end
        dd = T.Dropdown(row, {
          width = T.size.gearForW,
          getLabel = function()
            local current = currentValue()
            for _, choice in ipairs(choiceList()) do
              if choice.value == current then return choice.label end
            end
            return tostring(current or "—")
          end,
          getOptions = function()
            local current = currentValue()
            local out = {}
            for _, choice in ipairs(choiceList()) do
              out[#out + 1] = { value = choice.value, label = choice.label,
                current = choice.value == current }
            end
            return out
          end,
          onSelect = function(entry)
            local W = whispersEngine()
            if type(W) ~= "table" then return end
            if kind == "cap" and type(W.SetCap) == "function" then
              pcall(W.SetCap, field, entry.value)
            elseif kind == "sound" and type(W.SetNotificationSound) == "function" then
              pcall(W.SetNotificationSound, which, entry.value)
            end
            pkg.SyncOptionsRows()
          end,
          onEnter = function(self) tip(self, spec.tipTitle, spec.tipBody) end,
          onLeave = function() hideTip() end,
        })
        if type(dd) == "table" then
          whispersWidgets[spec.box] = dd
          boxes[spec.box] = dd
        end
      end
      if type(dd) == "table" and type(dd.button) == "table" then
        local btn = dd.button
        call(btn, "ClearAllPoints")
        call(btn, "SetPoint", "LEFT", whispersWidgets[spec.box .. "Txt"] or row, "RIGHT",
          T.space.sm, 0)
        call(btn, "SetSize", T.size.gearForW, T.space.lg)
        if type(dd.Refresh) == "function" then
          dd:Refresh()
        end
        if shown then call(btn, "Show") else call(btn, "Hide") end
      end
      if type(whispersWidgets[spec.box .. "Txt"]) == "table" then
        if shown then call(whispersWidgets[spec.box .. "Txt"], "Show")
        else call(whispersWidgets[spec.box .. "Txt"], "Hide") end
      end
      if shown then call(row, "Show") else call(row, "Hide") end
      anchor, anchorY = row, 0
    end
  end

  -- Retention days — the last row of the section: label, then the dropdown.
  local retIndex = #whispersRows + 1
  if type(whispersRetentionRow) ~= "table" then
    whispersRetentionRow = (type(T.NewFrame) == "function")
      and T.NewFrame("Frame", nil, content) or nil
    if type(whispersRetentionRow) == "table" then
      call(whispersRetentionRow, "SetHeight", T.size.rowPitch)
      whispersRows[retIndex] = whispersRetentionRow
    end
  end
  if type(whispersRetentionRow) == "table" then
    call(whispersRetentionRow, "ClearAllPoints")
    call(whispersRetentionRow, "SetPoint", "TOPLEFT", anchor, "BOTTOMLEFT", 0, anchorY)
    call(whispersRetentionRow, "SetPoint", "TOPRIGHT", anchor, "BOTTOMRIGHT", 0, anchorY)
    if type(whispersRetentionTxt) ~= "table" then
      whispersRetentionTxt = label(whispersRetentionRow, "body", "textMuted",
        "Keep whisper history")
      if type(whispersRetentionTxt) == "table" then
        call(whispersRetentionTxt, "SetPoint", "LEFT", whispersRetentionRow, "LEFT", 0, 0)
      end
    end
    if type(whispersRetentionDD) ~= "table" and type(T.Dropdown) == "function" then
      local dd = T.Dropdown(whispersRetentionRow, {
        width = T.size.gearForW,
        getLabel = function()
          return whispersRetentionLabel(whispersSettings())
        end,
        getOptions = function()
          local days = whispersRetentionDays(whispersSettings())
          local out = {}
          for _, choice in ipairs(WHISPERS_RETENTION_CHOICES) do
            local current
            if choice.value == "forever" then
              current = days == "forever"
            else
              current = type(days) == "number" and math.abs(days - choice.value) < 0.01
            end
            out[#out + 1] = { value = choice.value, label = choice.label, current = current }
          end
          return out
        end,
        onSelect = function(entry)
          local W = whispersEngine()
          if type(W) == "table" and type(W.SetRetentionDays) == "function" then
            pcall(W.SetRetentionDays, entry.value)
          end
          pkg.SyncOptionsRows()
        end,
        onEnter = whispersRetentionTip,
        onLeave = function() hideTip() end,
      })
      if type(dd) == "table" then
        whispersRetentionDD = dd
        boxes.WhispersRetention = dd
      end
      -- The row band answers the hover too (the Gear-for / Off-spec rule):
      -- the "Keep whisper history" words are a FontString, never a mouse
      -- target.
      call(whispersRetentionRow, "EnableMouse", true)
      call(whispersRetentionRow, "SetScript", "OnEnter", whispersRetentionTip)
      call(whispersRetentionRow, "SetScript", "OnLeave", function() hideTip() end)
    end
    if type(whispersRetentionTxt) == "table" then
      if shown then call(whispersRetentionTxt, "Show") else call(whispersRetentionTxt, "Hide") end
    end
    if type(whispersRetentionDD) == "table" and type(whispersRetentionDD.button) == "table" then
      local btn = whispersRetentionDD.button
      call(btn, "ClearAllPoints")
      call(btn, "SetPoint", "LEFT", whispersRetentionTxt or whispersRetentionRow, "RIGHT",
        T.space.sm, 0)
      call(btn, "SetSize", T.size.gearForW, T.space.lg)
      if type(whispersRetentionDD.Refresh) == "function" then
        whispersRetentionDD:Refresh()
      end
      if shown then call(btn, "Show") else call(btn, "Hide") end
    end
    if shown then call(whispersRetentionRow, "Show") else call(whispersRetentionRow, "Hide") end
  end

  -- Composer extras: quick replies — up to ten saved lines by the
  -- composer. One slot per row; Enter or leaving the box commits all
  -- ten edits through W.SetQuickReplies (trimmed, blanks dropped, clamped
  -- to ten, so an empty slot is ignored and the list stays compact), the
  -- ^ / v buttons reorder. Editing never sends anything.
  local W = whispersEngine()
  local function commitQuickReplies()
    local all = {}
    for slot = 1, 10 do
      local edit = whispersQuickEdits[slot]
      local ok, value = false, nil
      if type(edit) == "table" then
        ok, value = call(edit, "GetText")
      end
      all[slot] = (ok and type(value) == "string") and value or ""
    end
    if type(W) == "table" and type(W.SetQuickReplies) == "function" then
      W.SetQuickReplies(all)
    end
  end
  if type(whispersQuickRows) ~= "table" then
    whispersQuickRows, whispersQuickEdits = {}, {}
  end
  local quickSaved = {}
  if type(W) == "table" and type(W.QuickReplies) == "function" then
    quickSaved = W.QuickReplies()
  end
  for slot = 1, 10 do
    if type(whispersQuickRows[slot]) ~= "table" then
      local row = (type(T.NewFrame) == "function") and T.NewFrame("Frame", nil, content) or nil
      if type(row) == "table" then
        whispersQuickRows[slot] = row
        whispersRows[#whispersRows + 1] = row
        local lbl = label(row, "body", "textMuted", "Quick reply " .. slot)
        if type(lbl) == "table" then
          call(lbl, "SetPoint", "LEFT", row, "LEFT", 0, 0)
        end
        local qrBg = nil
        if type(T.EditBox) == "function" and type(T.Panel) == "function" then
          qrBg = T.Panel(row, { bg = "panelDeep", edge = "cardLine" })
          if type(qrBg) == "table" then
            call(qrBg, "SetSize", 300, T.space.lg)
            call(qrBg, "SetPoint", "LEFT", row, "LEFT", 120, 0)
          end
        end
        local edit = (type(T.EditBox) == "function") and T.EditBox(row, { name = "MightiePackWhispersQuick" .. slot }) or nil
        if type(edit) == "table" then
          whispersQuickEdits[slot] = edit
          call(edit, "SetMultiLine", false)
          call(edit, "SetHeight", T.space.lg)
          call(edit, "SetWidth", 300)
          if type(qrBg) == "table" then
            call(edit, "SetAllPoints", qrBg)
          else
            call(edit, "SetPoint", "LEFT", row, "LEFT", 120, 0)
          end
          call(edit, "SetTextInsets", T.size.editInset, T.size.editInset, 0, 0)
          local prevFocusGained = type(edit.GetScript) == "function" and edit:GetScript("OnEditFocusGained") or nil
          local prevFocusLost = type(edit.GetScript) == "function" and edit:GetScript("OnEditFocusLost") or nil
          call(edit, "SetScript", "OnEditFocusGained", function(self, ...)
            if type(qrBg) == "table" and type(T.R) == "function" then
              local er, eg, eb, ea = T.R("whisperRoseEdge")
              call(qrBg, "SetBackdropBorderColor", er, eg, eb, ea)
            end
            if type(prevFocusGained) == "function" then return prevFocusGained(self, ...) end
          end)
          call(edit, "SetScript", "OnEditFocusLost", function(self, ...)
            if type(qrBg) == "table" and type(T.R) == "function" then
              local er, eg, eb = T.R("cardLine")
              call(qrBg, "SetBackdropBorderColor", er, eg, eb, 1)
            end
            if type(prevFocusLost) == "function" then prevFocusLost(self, ...) end
            commitQuickReplies()
          end)
          call(edit, "SetScript", "OnEnterPressed", function() commitQuickReplies() end)
        end
        local up = (type(T.Button) == "function") and T.Button(row, "^", { font = "small", name = "MightiePackWhispersQuickUp" .. slot }) or nil
        if type(up) == "table" then
          call(up, "SetSize", 24, T.space.lg)
          call(up, "SetPoint", "LEFT", row, "LEFT", 428, 0)
          -- Hover tip through HookScript, never tip() here: this block is
          -- built lazily on first Pack Settings open (ensureBuilt), and an
          -- eager tip() is a GameTooltip SetOwner+Show 20x on open — the
          -- #473 loading-screen freeze. T.Button owns the OnEnter/OnLeave
          -- scripts for its hover paint, so the tip rides as a hook instead
          -- of replacing them.
          call(up, "HookScript", "OnEnter", function(self)
            tip(self, "Move up", "Move this quick reply one place earlier in the composer menu.")
          end)
          call(up, "HookScript", "OnLeave", function() hideTip() end)
          call(up, "SetScript", "OnClick", function()
            if type(W) == "table" and type(W.MoveQuickReply) == "function"
              and W.MoveQuickReply(slot, slot - 1) then
              pkg.SyncOptionsRows()
            end
          end)
        end
        local down = (type(T.Button) == "function") and T.Button(row, "v", { font = "small", name = "MightiePackWhispersQuickDown" .. slot }) or nil
        if type(down) == "table" then
          call(down, "SetSize", 24, T.space.lg)
          call(down, "SetPoint", "LEFT", row, "LEFT", 456, 0)
          -- Same HookScript hover tip as the ^ button above.
          call(down, "HookScript", "OnEnter", function(self)
            tip(self, "Move down", "Move this quick reply one place later in the composer menu.")
          end)
          call(down, "HookScript", "OnLeave", function() hideTip() end)
          call(down, "SetScript", "OnClick", function()
            if type(W) == "table" and type(W.MoveQuickReply) == "function"
              and W.MoveQuickReply(slot, slot + 1) then
              pkg.SyncOptionsRows()
            end
          end)
        end
      end
    end
    local row = whispersQuickRows[slot]
    if type(row) == "table" then
      -- STAR anchor on the retention row (not the leftover anchor/anchorY
      -- from the choice rows, which put slot 1 on top of it): slot 1 sits
      -- directly under whispersRetentionRow (offset 0) and each later slot
      -- is one rowPitch lower, so slot N is at -(N - 1) * rowPitch. The
      -- block spans one pitch per slot — the same count computeContentHeight
      -- adds — so the page is not short at the bottom. `anchor` is the
      -- fallback only if the retention row could not be built.
      call(row, "ClearAllPoints")
      call(row, "SetHeight", T.space.lg)
      local base = (type(whispersRetentionRow) == "table") and whispersRetentionRow or anchor
      local y = -((slot - 1) * T.size.rowPitch)
      call(row, "SetPoint", "TOPLEFT", base, "BOTTOMLEFT", 0, y)
      call(row, "SetPoint", "TOPRIGHT", base, "BOTTOMRIGHT", 0, y)
      if shown then call(row, "Show") else call(row, "Hide") end
    end
    local edit = whispersQuickEdits[slot]
    -- A missing EditBox (the T.EditBox-returns-nil case) is a clean no-op:
    -- ask HasFocus only when the edit really is a frame.
    if type(edit) == "table" then
      local _, hasFocus = call(edit, "HasFocus")
      if hasFocus ~= true then
        call(edit, "SetText", quickSaved[slot] or "")
      end
    end
  end

  -- ── Moderation: blocked players + keyword filter rules ────────────────────
  -- Everything reads and writes through the engine (W.Moderation) — the
  -- saved variable is never touched here. The blocked list shows one row per
  -- live block with an Unblock button (a block expires on its own); the
  -- keyword editor adds a rule from the box (Enter or Add) and removes one per
  -- row. Keyword rules are channel-chat only and stand down in fights/PvP.
  --
  -- The quick-reply rows above are STAR-anchored on whispersRetentionRow
  -- (#477) and never advance `anchor`/`anchorY`, which still point at the last
  -- choice row. Start the moderation block clear of them: the quick-reply tail
  -- is one rowPitch per built slot below the retention row (slot N sits at
  -- -(N - 1) * rowPitch, so the tail is -(slots) * rowPitch), and the same
  -- pitch the quick rows use carries the moderation rows on from there.
  local quickSlots = 0
  for slot = 1, 10 do
    if type(whispersQuickRows[slot]) == "table" then quickSlots = slot end
  end
  if type(whispersRetentionRow) == "table" and quickSlots > 0 then
    anchor, anchorY = whispersRetentionRow, -(quickSlots * T.size.rowPitch)
  end
  -- This PASS's reads of the engine — re-resolved on every build/sync, and
  -- never captured by the closures below: Add / Remove / Unblock call
  -- moderationTable() / moderationRuntime() at click time (M-01). The block
  -- labels read the module's own clock (S5: never a bare os.time() in a
  -- shipping file; Moderation.Now prefers the runtime's rt.now and falls back
  -- to the client's time()).
  local Moderation = moderationTable()
  local modNow = moderationClock()
  local function anchorRow(row)
    call(row, "ClearAllPoints")
    call(row, "SetPoint", "TOPLEFT", anchor, "BOTTOMLEFT", 0, anchorY)
    call(row, "SetPoint", "TOPRIGHT", anchor, "BOTTOMRIGHT", 0, anchorY)
    if shown then call(row, "Show") else call(row, "Hide") end
    anchor, anchorY = row, 0
  end
  local function ensureRow(store, index, height, name)
    local row = store[index]
    if type(row) ~= "table" then
      row = (type(T.NewFrame) == "function") and T.NewFrame("Frame", nil, content) or nil
      if type(row) == "table" then
        call(row, "SetHeight", height)
        if name ~= nil and type(row.SetName) == "function" then
          pcall(row.SetName, row, name)
        end
        store[index] = row
      end
    end
    return row
  end
  local function keywordAdd()
    local Mod = moderationTable()
    if type(Mod) ~= "table" or type(Mod.AddKeyword) ~= "function" then
      return
    end
    local okText, value = false, nil
    if type(whispersKeywordEdit) == "table" then
      okText, value = call(whispersKeywordEdit, "GetText")
    end
    if not okText or type(value) ~= "string" or string.match(value, "^%s*$") ~= nil then
      return
    end
    pcall(Mod.AddKeyword, value, moderationRuntime())
    call(whispersKeywordEdit, "SetText", "")
    pkg.SyncOptionsRows()
  end

  -- Blocked players heading.
  if type(whispersBlockHead) ~= "table" then
    whispersBlockHead = (type(T.NewFrame) == "function") and T.NewFrame("Frame", nil, content) or nil
    if type(whispersBlockHead) == "table" then
      call(whispersBlockHead, "SetHeight", T.size.rowPitch)
      local lbl = label(whispersBlockHead, "body", "textMuted",
        "Blocked players — block or unblock from a contact's right-click menu")
      if type(lbl) == "table" then
        call(lbl, "SetPoint", "LEFT", whispersBlockHead, "LEFT", 0, 0)
      end
    end
  end
  if type(whispersBlockHead) == "table" then
    anchorRow(whispersBlockHead)
  end

  local blockList = {}
  if type(Moderation) == "table" and type(Moderation.Blocks) == "function" then
    local okBlocks, list = pcall(Moderation.Blocks)
    if okBlocks and type(list) == "table" then
      blockList = list
    end
  end
  local blockRowCount = math.max(#blockList, 1)
  for index = 1, blockRowCount do
    local row = ensureRow(whispersBlockRows, index, T.size.rowPitch)
    if type(row) == "table" then
      local lbl = whispersBlockLabels[index]
      if type(lbl) ~= "table" then
        lbl = label(row, "body", "textMuted", "No blocked players.")
        if type(lbl) == "table" then
          call(lbl, "SetPoint", "LEFT", row, "LEFT", 0, 0)
          whispersBlockLabels[index] = lbl
        end
      end
      local btn = whispersBlockButtons[index]
      if type(btn) ~= "table" and type(T.Button) == "function" then
        btn = T.Button(row, "Unblock", { font = "small", name = "MightiePackWhispersUnblock" .. index })
        if type(btn) == "table" then
          call(btn, "SetSize", 72, T.space.lg)
          call(btn, "SetPoint", "LEFT", row, "LEFT", 404, 0)
          -- Hover tip through HookScript, never tip() here: buildWhispersSection
          -- is built lazily on first Pack Settings open (ensureBuilt) and an
          -- eager tip() is a GameTooltip Show on open (the #473 loading-screen
          -- freeze, Q6).
          call(btn, "HookScript", "OnEnter", function(self)
            tip(self, "Unblock", "Unblock this player — their thread becomes writable and their whispers arrive again.")
          end)
          call(btn, "HookScript", "OnLeave", function() hideTip() end)
          call(btn, "SetScript", "OnClick", function(self)
            local Mod = moderationTable()
            if type(Mod) ~= "table" or type(Mod.Unblock) ~= "function" then
              return
            end
            if type(self) == "table" and type(self._blockKey) == "string" then
              local rt = moderationRuntime()
              pcall(Mod.Unblock, rt, self._blockKey)
              -- Drop the Blocked banner on an open Whispers window NOW, not
              -- at the next thread switch (M-01).
              if type(rt) == "table" and type(rt.refreshWindow) == "function" then
                pcall(rt.refreshWindow)
              end
              pkg.SyncOptionsRows()
            end
          end)
          whispersBlockButtons[index] = btn
          boxes["WhispersUnblock" .. index] = btn
        end
      end
      if #blockList == 0 and index == 1 then
        if type(lbl) == "table" then
          call(lbl, "SetText", "No blocked players.")
        end
        if type(btn) == "table" then
          call(btn, "Hide")
        end
      else
        local record = blockList[index]
        if type(lbl) == "table" then
          local blockText = ""
          if type(Moderation) == "table" and type(Moderation.BlockLabel) == "function" then
            blockText = Moderation.BlockLabel(record, modNow)
          elseif type(record) == "table" then
            blockText = tostring(record.key or "")
          end
          call(lbl, "SetText", blockText)
        end
        if type(btn) == "table" then
          btn._blockKey = type(record) == "table" and record.key or nil
          if shown then call(btn, "Show") else call(btn, "Hide") end
        end
      end
      anchorRow(row)
    end
  end
  for index = blockRowCount + 1, #whispersBlockRows do
    local row = whispersBlockRows[index]
    if type(row) == "table" then
      call(row, "Hide")
    end
  end

  -- Keyword filter rules heading, then the add box on ITS OWN ROW under it.
  -- The heading text ("Keyword filter (channel chat only — paused in
  -- fights/PvP)") is wider than any fixed x the box could be pinned at, so a
  -- box sharing the row printed the typed word on top of "paused". Two rows:
  -- the heading alone on the first pitch (full column width), the EditBox and
  -- its Add button on the second — the box can never touch the label at any
  -- content width or font size.
  if type(whispersKeywordHead) ~= "table" then
    whispersKeywordHead = (type(T.NewFrame) == "function") and T.NewFrame("Frame", nil, content) or nil
    if type(whispersKeywordHead) == "table" then
      call(whispersKeywordHead, "SetHeight", T.size.rowPitch)
      local lbl = label(whispersKeywordHead, "body", "textMuted",
        "Keyword filter (channel chat only — paused in fights/PvP)")
      if type(lbl) == "table" then
        call(lbl, "SetPoint", "LEFT", whispersKeywordHead, "LEFT", 0, 0)
      end
    end
  end
  if type(whispersKeywordHead) == "table" then
    anchorRow(whispersKeywordHead)
  end
  if type(whispersKeywordInputRow) ~= "table" then
    whispersKeywordInputRow = (type(T.NewFrame) == "function")
      and T.NewFrame("Frame", nil, content) or nil
    if type(whispersKeywordInputRow) == "table" then
      local row = whispersKeywordInputRow
      call(row, "SetHeight", T.size.rowPitch)
      -- The box takes the same 24 px inset the keyword rule labels below it
      -- use, and the Add button hangs off the box's own RIGHT edge (never a
      -- fixed x in the row), so it sits beside the box and cannot overlap it
      -- whatever the content column measures.
      -- Visible text-input treatment (in-client finding on d1b5b40): a bare
      -- T.EditBox has no backdrop of its own, so the field had no border or
      -- plate on screen. Same shape as the Whispers "Search chats" box: a
      -- recessed panelDeep plate with a cardLine hairline BEHIND the box, the
      -- box covering the panel exactly at the old 24 px / 190 px / lg geometry,
      -- and the border turning whisperRose on focus. T.Panel nil falls back
      -- to the bare box so a stripped client can never error here.
      --
      -- The plate is created BEFORE the EditBox (the "Search chats" order):
      -- both are siblings of `row` at the same frame level, and the client
      -- tie-breaks equal levels by creation order (later = on top). Created
      -- after the box, the opaque panelDeep plate drew OVER it and hid the
      -- typed word and caret (Ruth, spot-check t_cb11c163). Plate first keeps
      -- the box the later sibling, so the text sits in front of the plate.
      local kwBg = nil
      if type(T.EditBox) == "function" and type(T.Panel) == "function" then
        kwBg = T.Panel(row, { bg = "panelDeep", edge = "cardLine" })
        if type(kwBg) == "table" then
          call(kwBg, "SetSize", 190, T.space.lg)
          call(kwBg, "SetPoint", "LEFT", row, "LEFT", 24, 0)
        end
      end
      local edit = (type(T.EditBox) == "function")
        and T.EditBox(row, { name = "MightiePackWhispersKeyword" }) or nil
      if type(edit) == "table" then
        whispersKeywordEdit = edit
        call(edit, "SetMultiLine", false)
        call(edit, "SetHeight", T.space.lg)
        call(edit, "SetWidth", 190)
        if type(kwBg) == "table" then
          call(edit, "SetAllPoints", kwBg)
        else
          call(edit, "SetPoint", "LEFT", row, "LEFT", 24, 0)
        end
        call(edit, "SetTextInsets", T.size.editInset, T.size.editInset,
          T.size.editInset, T.size.editInset)
        call(edit, "SetScript", "OnEditFocusGained", function()
          if type(kwBg) == "table" and type(T.R) == "function" then
            local er, eg, eb, ea = T.R("whisperRoseEdge")
            call(kwBg, "SetBackdropBorderColor", er, eg, eb, ea)
          end
        end)
        call(edit, "SetScript", "OnEditFocusLost", function()
          if type(kwBg) == "table" and type(T.R) == "function" then
            local er, eg, eb = T.R("cardLine")
            call(kwBg, "SetBackdropBorderColor", er, eg, eb, 1)
          end
        end)
        call(edit, "SetScript", "OnEnterPressed", function() keywordAdd() end)
        boxes.WhispersKeywordEdit = edit
      end
      local addBtn = (type(T.Button) == "function")
        and T.Button(row, "Add", { font = "small", name = "MightiePackWhispersKeywordAdd" }) or nil
      if type(addBtn) == "table" then
        call(addBtn, "SetSize", 56, T.space.lg)
        if type(edit) == "table" then
          call(addBtn, "SetPoint", "LEFT", edit, "RIGHT", T.space.sm, 0)
        else
          call(addBtn, "SetPoint", "LEFT", row, "LEFT", 24, 0)
        end
        call(addBtn, "HookScript", "OnEnter", function(self)
          tip(self, "Add keyword rule", "Hides a channel chat line containing this text (case-insensitive, plain text — not a pattern). Channel chat only: whispers and guild/party/raid are never filtered, and the rule stands down in boss fights and PvP.")
        end)
        call(addBtn, "HookScript", "OnLeave", function() hideTip() end)
        call(addBtn, "SetScript", "OnClick", function() keywordAdd() end)
        boxes.WhispersKeywordAdd = addBtn
      end
    end
  end
  if type(whispersKeywordInputRow) == "table" then
    anchorRow(whispersKeywordInputRow)
  end

  local keywordList = {}
  if type(Moderation) == "table" and type(Moderation.Keywords) == "function" then
    local okKeywords, list = pcall(Moderation.Keywords, moderationRuntime())
    if okKeywords and type(list) == "table" then
      keywordList = list
    end
  end
  for index = 1, #keywordList do
    local row = ensureRow(whispersKeywordRows, index, T.size.rowPitch)
    if type(row) == "table" then
      local lbl = whispersKeywordLabels[index]
      if type(lbl) ~= "table" then
        lbl = label(row, "body", "textMuted", keywordList[index])
        if type(lbl) == "table" then
          call(lbl, "SetPoint", "LEFT", row, "LEFT", 24, 0)
          whispersKeywordLabels[index] = lbl
        end
      end
      if type(lbl) == "table" then
        call(lbl, "SetText", keywordList[index])
      end
      local btn = whispersKeywordButtons[index]
      if type(btn) ~= "table" and type(T.Button) == "function" then
        btn = T.Button(row, "Remove", { font = "small", name = "MightiePackWhispersKeywordRemove" .. index })
        if type(btn) == "table" then
          call(btn, "SetSize", 72, T.space.lg)
          call(btn, "SetPoint", "LEFT", row, "LEFT", 404, 0)
          call(btn, "HookScript", "OnEnter", function(self)
            tip(self, "Remove keyword rule", "Stop hiding channel chat lines that contain this text.")
          end)
          call(btn, "HookScript", "OnLeave", function() hideTip() end)
          call(btn, "SetScript", "OnClick", function(self)
            local Mod = moderationTable()
            if type(Mod) ~= "table" or type(Mod.RemoveKeyword) ~= "function" then
              return
            end
            if type(self) == "table" and type(self._keyword) == "string" then
              pcall(Mod.RemoveKeyword, self._keyword, moderationRuntime())
              pkg.SyncOptionsRows()
            end
          end)
          whispersKeywordButtons[index] = btn
          boxes["WhispersKeywordRemove" .. index] = btn
        end
      end
      if type(btn) == "table" then
        btn._keyword = keywordList[index]
        if shown then call(btn, "Show") else call(btn, "Hide") end
      end
      anchorRow(row)
    end
  end
  for index = #keywordList + 1, #whispersKeywordRows do
    local row = whispersKeywordRows[index]
    if type(row) == "table" then
      call(row, "Hide")
    end
  end
  -- N2: the pitches the moderation block draws this pass — block head, one row
  -- per block slot (the "No blocked players." row counts as slot 1), keyword
  -- head, the keyword add row (the box + Add sit on their own pitch under the
  -- heading), and one row per keyword rule. computeContentHeight adds this to
  -- #whispersRows, so adding/removing a rule or a block moves the scroll height.
  whispersModRows = blockRowCount + #keywordList
  if type(whispersBlockHead) == "table" then whispersModRows = whispersModRows + 1 end
  if type(whispersKeywordHead) == "table" then whispersModRows = whispersModRows + 1 end
  if type(whispersKeywordInputRow) == "table" then whispersModRows = whispersModRows + 1 end
  whispersTailRow = (type(anchor) == "table") and anchor or whispersHeading

  if type(whispersHeading) == "table" then
    call(whispersHeading, "ClearAllPoints")
    call(whispersHeading, "SetPoint", "TOPLEFT", moduleCard or subtitle, "BOTTOMLEFT",
      0, -T.size.sectionGap)
    call(whispersHeading, "SetPoint", "TOPRIGHT", moduleCard or subtitle, "BOTTOMRIGHT",
      0, -T.size.sectionGap)
    if shown then call(whispersHeading, "Show") else call(whispersHeading, "Hide") end
  end
  if type(whispersRule) == "table" then
    if shown then call(whispersRule, "Show") else call(whispersRule, "Hide") end
  end
end

-- The bottom of the Whispers section while it is on show; nil when hidden.
-- The FEATURES heading (and so the rest of the page) sits under this, so a
-- module turned on/off re-flows the page instead of leaving a hole.
local function whispersTail()
  if not whispersShown() then return nil end
  if type(whispersTailRow) == "table" then return whispersTailRow end
  return whispersHeading
end

-- ── XP BAR: the turn-in overlay's one toggle ──────────────────────────────
-- The overlay (Modules/XpOverlay) is a pack feature, not a registry
-- module — it has no page and nothing to enable at load — so its toggle
-- is a plain settings row of the panel's own, bound to the feature's
-- saved setting (MightiePackDB.xpOverlay, ON by default) and applied
-- live through the feature's own setter: no reload, and the row reads
-- the state back from the same place on every build.
local xpHeading, xpRow, xpBox
local lootRollRow, lootRollBox
local questRewardsRow, questRewardsBox
local auctionUpgradesRow, auctionUpgradesBox
local offSpecRow, offSpecLabel, offSpecBtn
local proofRow, proofBox, proofOpenBtn

local function xpOverlayOn()
  if type(pkg.XpOverlay) == "table" and type(pkg.XpOverlay.Enabled) == "function" then
    local ok, on = pcall(pkg.XpOverlay.Enabled)
    if ok then return on and true or false end
  end
  return true
end

local function lootRollOn()
  if type(pkg.LootRoll) == "table" and type(pkg.LootRoll.Enabled) == "function" then
    local ok, on = pcall(pkg.LootRoll.Enabled)
    if ok then return on and true or false end
  end
  return true
end

local function questRewardsOn()
  if type(pkg.QuestRewards) == "table" and type(pkg.QuestRewards.Enabled) == "function" then
    local ok, on = pcall(pkg.QuestRewards.Enabled)
    if ok then return on and true or false end
  end
  return true
end

local function auctionUpgradesOn()
  if type(pkg.AuctionUpgrades) == "table" and type(pkg.AuctionUpgrades.Enabled) == "function" then
    local ok, on = pcall(pkg.AuctionUpgrades.Enabled)
    if ok then return on and true or false end
  end
  return true
end

local offSpecDD
local function offSpecLabelText()
  if type(pkg.OffSpec) == "table" and type(pkg.OffSpec.Label) == "function" then
    local ok, lbl = pcall(pkg.OffSpec.Label)
    if ok and type(lbl) == "string" and lbl ~= "" then return lbl end
  end
  return "Off"
end
local function refreshOffSpecButton()
  if type(offSpecDD) == "table" and type(offSpecDD.Refresh) == "function" then
    offSpecDD:Refresh()
    return
  end
  if type(offSpecBtn) ~= "table" then return end
  setButtonLabel(offSpecBtn, offSpecLabelText())
end
pkg.RefreshOffSpecUI = refreshOffSpecButton

local function proofInspectorOn()
  local pi = pkg.ProofInspector or rawget(_G, "MightiePackProofInspector")
  if type(pi) == "table" and type(pi.Enabled) == "function" then
    local ok, v = pcall(pi.Enabled)
    if ok then return v ~= false end
  end
  return type(MightiePackDB) ~= "table" or MightiePackDB.proofInspector ~= false
end

local function buildXpSection()
  if type(xpHeading) ~= "table" then
    xpHeading = label(content, "small", "textDim", "FEATURES")
    if type(xpHeading) == "table" then
      call(xpHeading, "SetJustifyH", "LEFT")
    end
    rule(content, xpHeading)
  end
  if type(xpHeading) == "table" then
    -- Re-anchored on every sync: the FEATURES section sits under the
    -- Whispers section while that is on show (Whispers module on), else
    -- directly under the modules card — so turning a module on or off
    -- re-flows the page instead of leaving a hole or an overlap.
    local prev = whispersTail() or moduleCard or subtitle
    call(xpHeading, "ClearAllPoints")
    call(xpHeading, "SetPoint", "TOPLEFT", prev, "BOTTOMLEFT", 0, -T.size.sectionGap)
    call(xpHeading, "SetPoint", "TOPRIGHT", prev, "BOTTOMRIGHT", 0, -T.size.sectionGap)
  end
  if type(xpRow) ~= "table" then
    xpRow = T.NewFrame("Frame", nil, content)
    if type(xpRow) == "table" then
      call(xpRow, "SetHeight", T.size.rowPitch)
      call(xpRow, "SetPoint", "TOPLEFT", xpHeading or subtitle, "BOTTOMLEFT", 0, -T.space.sm)
      call(xpRow, "SetPoint", "TOPRIGHT", xpHeading or subtitle, "BOTTOMRIGHT", 0, -T.space.sm)
    end
  end
  if type(xpRow) == "table" and not xpBox then
    local cb = nil
    if type(T.Checkbox) == "function" then
      cb = T.Checkbox(xpRow, {
        label = "Turn-in XP overlay",
        onClick = function(_, on)
          if type(pkg.XpOverlay) == "table" and type(pkg.XpOverlay.SetEnabled) == "function" then
            pcall(pkg.XpOverlay.SetEnabled, on)
          end
        end,
        onEnter = function(self)
          tip(self, "Turn-in XP overlay", "Draws the XP your completed quests are worth as a gold segment on the XP bar, starting at your current XP — what a turn-in run gets you, at a glance. On by default.")
        end,
        onLeave = function()
          hideTip()
        end,
      })
    end
    if type(cb) == "table" then
      call(cb, "SetPoint", "LEFT", xpRow, "LEFT", 0, 0)
      xpBox = cb
      boxes.XpOverlay = cb
    end
  end
  if type(xpBox) == "table" then
    call(xpBox, "SetChecked", xpOverlayOn())
  end
  if type(lootRollRow) ~= "table" then
    lootRollRow = T.NewFrame("Frame", nil, content)
    if type(lootRollRow) == "table" then
      call(lootRollRow, "SetHeight", T.size.rowPitch)
      call(lootRollRow, "SetPoint", "TOPLEFT", xpRow or xpHeading or subtitle, "BOTTOMLEFT", 0, 0)
      call(lootRollRow, "SetPoint", "TOPRIGHT", xpRow or xpHeading or subtitle, "BOTTOMRIGHT", 0, 0)
    end
  end
  if type(lootRollRow) == "table" and not lootRollBox then
    local cb = nil
    if type(T.Checkbox) == "function" then
      cb = T.Checkbox(lootRollRow, {
        label = "Dungeon loot roll badges",
        onClick = function(_, on)
          if type(pkg.LootRoll) == "table" and type(pkg.LootRoll.SetEnabled) == "function" then
            pcall(pkg.LootRoll.SetEnabled, on)
          end
        end,
        onEnter = function(self)
          tip(self, "Dungeon loot roll badges", "Marks Group Loot Roll popups with Touchstone's green upgrade arrow while the roll timer is up. Applies immediately; on by default.")
        end,
        onLeave = function()
          hideTip()
        end,
      })
    end
    if type(cb) == "table" then
      call(cb, "SetPoint", "LEFT", lootRollRow, "LEFT", 0, 0)
      lootRollBox = cb
      boxes.LootRoll = cb
    end
  end
  if type(lootRollBox) == "table" then
    call(lootRollBox, "SetChecked", lootRollOn())
  end
  if type(questRewardsRow) ~= "table" then
    questRewardsRow = T.NewFrame("Frame", nil, content)
    if type(questRewardsRow) == "table" then
      call(questRewardsRow, "SetHeight", T.size.rowPitch)
      call(questRewardsRow, "SetPoint", "TOPLEFT", lootRollRow or xpRow or xpHeading or subtitle, "BOTTOMLEFT", 0, 0)
      call(questRewardsRow, "SetPoint", "TOPRIGHT", lootRollRow or xpRow or xpHeading or subtitle, "BOTTOMRIGHT", 0, 0)
    end
  end
  if type(questRewardsRow) == "table" and not questRewardsBox then
    local cb = nil
    if type(T.Checkbox) == "function" then
      cb = T.Checkbox(questRewardsRow, {
        label = "Quest reward off-spec badges",
        onClick = function(_, on)
          if type(pkg.QuestRewards) == "table" and type(pkg.QuestRewards.SetEnabled) == "function" then
            pcall(pkg.QuestRewards.SetEnabled, on)
          end
        end,
        onEnter = function(self)
          tip(self, "Quest reward off-spec badges", "Stamps a sky-blue OS+ pill on Quest Turn-in and Quest Log reward icons when a reward is an upgrade for your configured Off-spec. Applies live; on by default.")
        end,
        onLeave = function()
          hideTip()
        end,
      })
    end
    if type(cb) == "table" then
      call(cb, "SetPoint", "LEFT", questRewardsRow, "LEFT", 0, 0)
      questRewardsBox = cb
      boxes.QuestRewards = cb
    end
  end
  if type(questRewardsBox) == "table" then
    call(questRewardsBox, "SetChecked", questRewardsOn())
  end
  if type(auctionUpgradesRow) ~= "table" then
    auctionUpgradesRow = T.NewFrame("Frame", nil, content)
    if type(auctionUpgradesRow) == "table" then
      call(auctionUpgradesRow, "SetHeight", T.size.rowPitch)
      call(auctionUpgradesRow, "SetPoint", "TOPLEFT", questRewardsRow or lootRollRow or xpRow or xpHeading or subtitle, "BOTTOMLEFT", 0, 0)
      call(auctionUpgradesRow, "SetPoint", "TOPRIGHT", questRewardsRow or lootRollRow or xpRow or xpHeading or subtitle, "BOTTOMRIGHT", 0, 0)
    end
  end
  if type(auctionUpgradesRow) == "table" and not auctionUpgradesBox then
    local cb = nil
    if type(T.Checkbox) == "function" then
      cb = T.Checkbox(auctionUpgradesRow, {
        label = "AH upgrade scanner",
        onClick = function(_, on)
          if type(pkg.AuctionUpgrades) == "table" and type(pkg.AuctionUpgrades.SetEnabled) == "function" then
            pcall(pkg.AuctionUpgrades.SetEnabled, on)
          end
        end,
        onEnter = function(self)
          tip(self, "AH upgrade scanner", "Docks an upgrade scanner beside the Auction House that searches usable gear at your level and judges listings through Touchstone. Applies live; on by default.")
        end,
        onLeave = function()
          hideTip()
        end,
      })
    end
    if type(cb) == "table" then
      call(cb, "SetPoint", "LEFT", auctionUpgradesRow, "LEFT", 0, 0)
      auctionUpgradesBox = cb
      boxes.AuctionUpgrades = cb
    end
  end
  if type(auctionUpgradesBox) == "table" then
    call(auctionUpgradesBox, "SetChecked", auctionUpgradesOn())
  end
  if type(offSpecRow) ~= "table" then
    offSpecRow = T.NewFrame("Frame", nil, content)
    if type(offSpecRow) == "table" then
      call(offSpecRow, "SetHeight", T.size.rowPitch)
      call(offSpecRow, "SetPoint", "TOPLEFT", auctionUpgradesRow or questRewardsRow or lootRollRow or xpRow or xpHeading or subtitle, "BOTTOMLEFT", 0, -T.space.xs)
      call(offSpecRow, "SetPoint", "TOPRIGHT", auctionUpgradesRow or questRewardsRow or lootRollRow or xpRow or xpHeading or subtitle, "BOTTOMRIGHT", 0, -T.space.xs)
    end
  end
  if type(offSpecRow) == "table" and not offSpecLabel then
    offSpecLabel = label(offSpecRow, "body", "textMuted", "Off-spec")
    if type(offSpecLabel) == "table" then
      call(offSpecLabel, "SetPoint", "LEFT", offSpecRow, "LEFT", 0, 0)
    end
  end
  if type(offSpecRow) == "table" and not offSpecBtn then
    local btn = nil
    if type(T.Dropdown) == "function" then
      local function offSpecTip(self)
        tip(self, "Off-spec", "Optional second spec for this character (also /mp offspec <spec|off>). When an item is not a Main-spec upgrade, tooltips call out Off-spec upgrades so hybrids do not vendor off-spec gear. Applies live.")
      end
      local dd = T.Dropdown(offSpecRow, {
        width = T.size.gearForW,
        getLabel = function() return offSpecLabelText() end,
        getOptions = function()
          local curKey = nil
          if type(pkg.OffSpec) == "table"
            and type(pkg.OffSpec.GetKey) == "function" then
            local okK, k = pcall(pkg.OffSpec.GetKey)
            if okK then curKey = k end
          end
          local out = { { value = "off", label = "Off",
            current = curKey == nil } }
          if type(pkg.OffSpec) == "table"
            and type(pkg.OffSpec.SpecsForPlayer) == "function" then
            local ok, list = pcall(pkg.OffSpec.SpecsForPlayer)
            if ok and type(list) == "table" then
              for _, e in ipairs(list) do
                if type(e) == "table" and type(e.name) == "string" then
                  out[#out + 1] = { value = e.key, label = e.name,
                    current = curKey ~= nil and e.key == curKey }
                end
              end
            end
          end
          return out
        end,
        onSelect = function(entry)
          if type(pkg.OffSpec) == "table" and type(pkg.OffSpec.Set) == "function" then
            pcall(pkg.OffSpec.Set, entry.value)
          end
          refreshOffSpecButton()
        end,
        onEnter = offSpecTip,
        onLeave = function()
          hideTip()
        end,
      })
      if type(dd) == "table" then
        offSpecDD = dd
        btn = dd.button
      end
      -- The row band answers the hover too, not only the face (the
      -- "Off-spec" words are a FontString, never a mouse target).
      call(offSpecRow, "EnableMouse", true)
      call(offSpecRow, "SetScript", "OnEnter", offSpecTip)
      call(offSpecRow, "SetScript", "OnLeave", function()
        hideTip()
      end)
    end
    if type(btn) == "table" then
      call(btn, "SetSize", T.size.gearForW, T.space.lg)
      call(btn, "SetPoint", "LEFT", offSpecLabel or offSpecRow, "RIGHT", T.space.sm, 0)
      offSpecBtn = btn
      boxes.OffSpec = btn
    end
  end
  refreshOffSpecButton()

  if type(proofRow) ~= "table" then
    proofRow = T.NewFrame("Frame", nil, content)
    if type(proofRow) == "table" then
      call(proofRow, "SetHeight", T.size.rowPitch)
      call(proofRow, "SetPoint", "TOPLEFT", offSpecRow or auctionUpgradesRow or questRewardsRow or lootRollRow or xpRow or xpHeading or subtitle, "BOTTOMLEFT", 0, 0)
      call(proofRow, "SetPoint", "TOPRIGHT", offSpecRow or auctionUpgradesRow or questRewardsRow or lootRollRow or xpRow or xpHeading or subtitle, "BOTTOMRIGHT", 0, 0)
    end
  end
  local function proofTip(self)
    tip(self, "Proof Inspector", "Click Why? on rows, drag an item into the inspector, bind a hover key in Key Bindings -> MightiePack, or type /mp why.")
  end
  if type(proofRow) == "table" and not proofBox then
    local cb = nil
    if type(T.Checkbox) == "function" then
      cb = T.Checkbox(proofRow, {
        label = "Proof Inspector",
        onClick = function(_, on)
          local pi = pkg.ProofInspector or rawget(_G, "MightiePackProofInspector")
          if type(pi) == "table" and type(pi.SetEnabled) == "function" then
            pcall(pi.SetEnabled, on)
          elseif type(MightiePackDB) == "table" then
            MightiePackDB.proofInspector = (on ~= false)
          end
        end,
        onEnter = proofTip,
        onLeave = function()
          hideTip()
        end,
      })
    end
    if type(cb) == "table" then
      call(cb, "SetPoint", "LEFT", proofRow, "LEFT", 0, 0)
      proofBox = cb
      boxes.ProofInspector = cb
    end
  end
  if type(proofRow) == "table" and not proofOpenBtn then
    local openBtn = makeButton(proofRow, "Open", {
      font = "small",
      onClick = function()
        local panelMod = pkg.ProofInspectorPanel or rawget(_G, "MightiePackProofInspectorPanel")
        local pi = pkg.ProofInspector or rawget(_G, "MightiePackProofInspector")
        if type(panelMod) == "table" and type(panelMod.Show) == "function" then
          local last = (type(pi) == "table" and type(pi.LastProof) == "function") and pi.LastProof() or nil
          pcall(panelMod.Show, last)
        end
      end,
      onEnter = proofTip,
      onLeave = function()
        hideTip()
      end,
    })
    if type(openBtn) == "table" then
      call(openBtn, "SetSize", T.space.xl * 2, T.space.lg)
      call(openBtn, "SetPoint", "RIGHT", proofRow, "RIGHT", 0, 0)
      proofOpenBtn = openBtn
      boxes.ProofInspectorOpen = openBtn
    end
  end
  if type(proofBox) == "table" then
    call(proofBox, "SetChecked", proofInspectorOn())
  end
end

-- ── CALIBRATION: plug-and-play Truth Layer + Spirit calibration controls ──
local calHeading, calIntCritFS, calSpiritFS, calBtnRow
local calAgiCritFS, calAgiDodgeFS, calSpPerIntFS, calApPerIntFS, calBtnRow2
local calListenerRegistered = false

local function truthLayer()
  return type(pkg.Models) == "table" and type(pkg.Models.TruthLayer) == "table"
    and pkg.Models.TruthLayer or nil
end

local function spiritCal()
  return type(pkg.Models) == "table" and type(pkg.Models.SpiritCal) == "table"
    and pkg.Models.SpiritCal or nil
end

local function pendingGuidedMetric()
  local TL = truthLayer()
  if TL and type(TL.PendingGuided) == "function" then
    local ok, metric = pcall(TL.PendingGuided)
    if ok and type(metric) == "string" and metric ~= "" then return metric end
  end
  return nil
end

local function isSpiritPending()
  if pendingGuidedMetric() == "spiritSlope" then return true end
  local SC = spiritCal()
  return type(SC) == "table" and SC._pendingManual ~= nil
end

local function statusLineFor(TL, metricId)
  if not TL then return nil end
  if type(TL.StatusText) == "function" then
    local ok, s = pcall(TL.StatusText, metricId)
    if ok and type(s) == "string" and s ~= "" then return s end
  end
  if type(TL.StatusFor) == "function" then
    local ok, s = pcall(TL.StatusFor, metricId)
    if ok and type(s) == "string" and s ~= "" then return s end
    if ok and type(s) == "table" and type(s.text) == "string" and s.text ~= "" then
      return s.text
    end
  end
  return nil
end

local function refreshCalibrationSection()
  local TL = truthLayer()

  local intText = statusLineFor(TL, "intCritSlope") or "Int -> Spell Crit: unavailable"
  if type(calIntCritFS) == "table" then
    call(calIntCritFS, "SetText", intText)
  end

  local spiText = statusLineFor(TL, "spiritSlope")
  if not spiText and type(pkg.SpiritCalProbeLine) == "function" then
    local ok, s = pcall(pkg.SpiritCalProbeLine)
    if ok and type(s) == "string" and s ~= "" then spiText = s end
  end
  if not spiText then
    spiText = "Spirit casting regen: unmeasured"
  end
  if type(calSpiritFS) == "table" then
    call(calSpiritFS, "SetText", spiText)
  end

  local agiCritText = statusLineFor(TL, "agiCritSlope") or "Agility -> Physical Crit: unavailable"
  if type(calAgiCritFS) == "table" then
    call(calAgiCritFS, "SetText", agiCritText)
  end

  local agiDodgeText = statusLineFor(TL, "agiDodgeSlope") or "Agility -> Dodge: unavailable"
  if type(calAgiDodgeFS) == "table" then
    call(calAgiDodgeFS, "SetText", agiDodgeText)
  end

  local spIntText = statusLineFor(TL, "spPerInt") or "Intellect -> Spell Power: unavailable"
  if type(calSpPerIntFS) == "table" then
    call(calSpPerIntFS, "SetText", spIntText)
  end

  local apIntText = statusLineFor(TL, "apPerInt") or "Intellect -> Attack Power: unavailable"
  if type(calApPerIntFS) == "table" then
    call(calApPerIntFS, "SetText", apIntText)
  end

  if type(boxes.CalIntCrit) == "table" then
    local lbl = (pendingGuidedMetric() == "intCritSlope")
      and "Cancel Int->Crit" or "Measure Int->Crit"
    setButtonLabel(boxes.CalIntCrit, lbl)
  end
  if type(boxes.CalSpirit) == "table" then
    local lbl = isSpiritPending() and "Cancel Spirit" or "Measure Spirit"
    setButtonLabel(boxes.CalSpirit, lbl)
  end
  if type(boxes.CalAgiCrit) == "table" then
    local lbl = (pendingGuidedMetric() == "agiCritSlope")
      and "Cancel Agi->Crit" or "Measure Agi->Crit"
    setButtonLabel(boxes.CalAgiCrit, lbl)
  end
  if type(boxes.CalAgiDodge) == "table" then
    local lbl = (pendingGuidedMetric() == "agiDodgeSlope")
      and "Cancel Agi->Dodge" or "Measure Agi->Dodge"
    setButtonLabel(boxes.CalAgiDodge, lbl)
  end
  if type(boxes.CalSpInt) == "table" then
    local lbl = (pendingGuidedMetric() == "spPerInt")
      and "Cancel SP/Int" or "Measure SP/Int"
    setButtonLabel(boxes.CalSpInt, lbl)
  end
  if type(boxes.CalApInt) == "table" then
    local lbl = (pendingGuidedMetric() == "apPerInt")
      and "Cancel AP/Int" or "Measure AP/Int"
    setButtonLabel(boxes.CalApInt, lbl)
  end
end

local function ensureCalListener()
  if calListenerRegistered then return end
  local TL = truthLayer()
  if TL and type(TL.OnChange) == "function" then
    local ok = pcall(TL.OnChange, refreshCalibrationSection)
    if ok then calListenerRegistered = true end
  end
end

local function buildCalibrationSection()
  if type(calHeading) ~= "table" then
    calHeading = label(content, "small", "textDim", "CALIBRATION")
    if type(calHeading) == "table" then
      local prev = proofRow or offSpecRow or auctionUpgradesRow or questRewardsRow or lootRollRow or xpRow or moduleCard or subtitle
      call(calHeading, "SetPoint", "TOPLEFT", prev, "BOTTOMLEFT", 0, -T.size.sectionGap)
      call(calHeading, "SetPoint", "TOPRIGHT", prev, "BOTTOMRIGHT", 0, -T.size.sectionGap)
      call(calHeading, "SetJustifyH", "LEFT")
    end
    rule(content, calHeading)
  end

  if type(calIntCritFS) ~= "table" then
    calIntCritFS = label(content, "small", "textMuted", "Int -> Spell Crit: unmeasured")
    if type(calIntCritFS) == "table" then
      local prev = calHeading or subtitle
      call(calIntCritFS, "SetPoint", "TOPLEFT", prev, "BOTTOMLEFT", 0, -T.space.md)
      call(calIntCritFS, "SetPoint", "TOPRIGHT", prev, "BOTTOMRIGHT", 0, -T.space.md)
      call(calIntCritFS, "SetJustifyH", "LEFT")
    end
  end

  if type(calSpiritFS) ~= "table" then
    calSpiritFS = label(content, "small", "textMuted", "Spirit casting regen: unmeasured")
    if type(calSpiritFS) == "table" then
      local prev = calIntCritFS or calHeading or subtitle
      call(calSpiritFS, "SetPoint", "TOPLEFT", prev, "BOTTOMLEFT", 0, -T.space.xs)
      call(calSpiritFS, "SetPoint", "TOPRIGHT", prev, "BOTTOMRIGHT", 0, -T.space.xs)
      call(calSpiritFS, "SetJustifyH", "LEFT")
    end
  end

  if type(calAgiCritFS) ~= "table" then
    calAgiCritFS = label(content, "small", "textMuted", "Agility -> Physical Crit: unmeasured")
    if type(calAgiCritFS) == "table" then
      local prev = calSpiritFS or calIntCritFS or calHeading or subtitle
      call(calAgiCritFS, "SetPoint", "TOPLEFT", prev, "BOTTOMLEFT", 0, -T.space.xs)
      call(calAgiCritFS, "SetPoint", "TOPRIGHT", prev, "BOTTOMRIGHT", 0, -T.space.xs)
      call(calAgiCritFS, "SetJustifyH", "LEFT")
    end
  end

  if type(calAgiDodgeFS) ~= "table" then
    calAgiDodgeFS = label(content, "small", "textMuted", "Agility -> Dodge: unmeasured")
    if type(calAgiDodgeFS) == "table" then
      local prev = calAgiCritFS or calSpiritFS or calHeading or subtitle
      call(calAgiDodgeFS, "SetPoint", "TOPLEFT", prev, "BOTTOMLEFT", 0, -T.space.xs)
      call(calAgiDodgeFS, "SetPoint", "TOPRIGHT", prev, "BOTTOMRIGHT", 0, -T.space.xs)
      call(calAgiDodgeFS, "SetJustifyH", "LEFT")
    end
  end

  if type(calSpPerIntFS) ~= "table" then
    calSpPerIntFS = label(content, "small", "textMuted", "Intellect -> Spell Power: unmeasured")
    if type(calSpPerIntFS) == "table" then
      local prev = calAgiDodgeFS or calAgiCritFS or calSpiritFS or calHeading or subtitle
      call(calSpPerIntFS, "SetPoint", "TOPLEFT", prev, "BOTTOMLEFT", 0, -T.space.xs)
      call(calSpPerIntFS, "SetPoint", "TOPRIGHT", prev, "BOTTOMRIGHT", 0, -T.space.xs)
      call(calSpPerIntFS, "SetJustifyH", "LEFT")
    end
  end

  if type(calApPerIntFS) ~= "table" then
    calApPerIntFS = label(content, "small", "textMuted", "Intellect -> Attack Power: unmeasured")
    if type(calApPerIntFS) == "table" then
      local prev = calSpPerIntFS or calAgiDodgeFS or calAgiCritFS or calSpiritFS
        or calHeading or subtitle
      call(calApPerIntFS, "SetPoint", "TOPLEFT", prev, "BOTTOMLEFT", 0, -T.space.xs)
      call(calApPerIntFS, "SetPoint", "TOPRIGHT", prev, "BOTTOMRIGHT", 0, -T.space.xs)
      call(calApPerIntFS, "SetJustifyH", "LEFT")
    end
  end

  if type(calBtnRow) ~= "table" then
    calBtnRow = T.NewFrame("Frame", nil, content)
    if type(calBtnRow) == "table" then
      local prev = calApPerIntFS or calSpPerIntFS or calAgiDodgeFS or calAgiCritFS
        or calSpiritFS or calIntCritFS or calHeading or subtitle
      call(calBtnRow, "SetHeight", T.space.lg)
      call(calBtnRow, "SetPoint", "TOPLEFT", prev, "BOTTOMLEFT", 0, -T.space.sm)
      call(calBtnRow, "SetPoint", "TOPRIGHT", prev, "BOTTOMRIGHT", 0, -T.space.sm)
    end
  end

  if type(calBtnRow2) ~= "table" then
    calBtnRow2 = T.NewFrame("Frame", nil, content)
    if type(calBtnRow2) == "table" then
      local prev = calBtnRow or calApPerIntFS or calHeading or subtitle
      call(calBtnRow2, "SetHeight", T.space.lg)
      call(calBtnRow2, "SetPoint", "TOPLEFT", prev, "BOTTOMLEFT", 0, -T.space.xs)
      call(calBtnRow2, "SetPoint", "TOPRIGHT", prev, "BOTTOMRIGHT", 0, -T.space.xs)
    end
  end

  local btnHost = type(calBtnRow) == "table" and calBtnRow or content

  if type(boxes.CalIntCrit) ~= "table" then
    local btn = makeButton(btnHost, "Measure Int->Crit", {
      font = "small",
      onClick = function()
        local TL = truthLayer()
        if pendingGuidedMetric() == "intCritSlope" then
          if TL and type(TL.CancelGuided) == "function" then
            pcall(TL.CancelGuided)
          end
        elseif TL and type(TL.StartGuided) == "function" then
          pcall(TL.StartGuided, "intCritSlope")
        elseif type(pkg.Print) == "function" then
          pkg.Print("calibration unavailable (TruthLayer module did not load)")
        end
        refreshCalibrationSection()
      end,
      onEnter = function(self)
        tip(self, "Measure Int -> Spell Crit",
          "Starts a guided one-swap measurement of your Intellect-to-Spell-Crit slope on this client. Click again to cancel.")
      end,
      onLeave = function() hideTip() end,
    })
    if type(btn) == "table" then
      call(btn, "SetSize", T.space.xl * 4 + T.space.sm, T.space.lg)
      call(btn, "SetPoint", "LEFT", btnHost, "LEFT", 0, 0)
      boxes.CalIntCrit = btn
    end
  end

  if type(boxes.CalSpirit) ~= "table" then
    local btn = makeButton(btnHost, "Measure Spirit", {
      font = "small",
      onClick = function()
        local TL = truthLayer()
        local SC = spiritCal()
        if isSpiritPending() then
          if TL and type(TL.CancelGuided) == "function"
            and pendingGuidedMetric() == "spiritSlope" then
            pcall(TL.CancelGuided)
          end
          if SC and SC._pendingManual ~= nil then
            SC._pendingManual = nil
            if type(pkg.Print) == "function" then
              pkg.Print("Spirit calibration cancelled.")
            end
          end
        elseif TL and type(TL.StartGuided) == "function" then
          pcall(TL.StartGuided, "spiritSlope")
        elseif SC and type(SC.StartManual) == "function" then
          pcall(SC.StartManual)
        elseif type(pkg.Print) == "function" then
          pkg.Print("spirit calibration unavailable (SpiritCal module did not load)")
        end
        refreshCalibrationSection()
      end,
      onEnter = function(self)
        tip(self, "Measure Spirit casting regen",
          "Starts a guided one-swap measurement of your Spirit while-casting mana regen slope (unequip or swap a +Spirit piece with no MP5). Click again to cancel.")
      end,
      onLeave = function() hideTip() end,
    })
    if type(btn) == "table" then
      call(btn, "SetSize", T.space.xl * 3 + T.space.lg, T.space.lg)
      call(btn, "SetPoint", "LEFT", boxes.CalIntCrit or btnHost, "RIGHT", T.space.sm, 0)
      boxes.CalSpirit = btn
    end
  end

  if type(boxes.CalReset) ~= "table" then
    local btn = makeButton(btnHost, "Reset", {
      font = "small",
      onClick = function()
        local TL = truthLayer()
        local SC = spiritCal()
        if TL and type(TL.ClearAll) == "function" then
          pcall(TL.ClearAll)
        elseif SC and type(SC.Clear) == "function" then
          pcall(SC.Clear)
          if type(pkg.Print) == "function" then
            pkg.Print("Spirit calibration cleared — Spirit regen is unmeasured again.")
          end
        elseif type(pkg.Print) == "function" then
          pkg.Print("calibration unavailable (TruthLayer module did not load)")
        end
        refreshCalibrationSection()
      end,
      onEnter = function(self)
        tip(self, "Reset calibration",
          "Clears all saved calibration measurements for this character so they can be re-measured fresh.")
      end,
      onLeave = function() hideTip() end,
    })
    if type(btn) == "table" then
      call(btn, "SetSize", T.space.xl * 2 + T.space.sm, T.space.lg)
      call(btn, "SetPoint", "LEFT", boxes.CalSpirit or boxes.CalIntCrit or btnHost, "RIGHT", T.space.sm, 0)
      boxes.CalReset = btn
    end
  end

  if type(boxes.CalExport) ~= "table" then
    local btn = makeButton(btnHost, "Copy Export", {
      font = "small",
      onClick = function()
        local TL = truthLayer()
        if TL and type(TL.OpenExportPopup) == "function" then
          pcall(TL.OpenExportPopup)
        elseif type(pkg.Print) == "function" then
          pkg.Print("calibration export unavailable (TruthLayer module did not load)")
        end
      end,
      onEnter = function(self)
        tip(self, "Copy calibration export",
          "Opens a copyable summary of your measured calibration data (nothing is uploaded — press Ctrl+C to copy).")
      end,
      onLeave = function() hideTip() end,
    })
    if type(btn) == "table" then
      call(btn, "SetSize", T.space.xl * 3 + T.space.sm, T.space.lg)
      call(btn, "SetPoint", "LEFT", boxes.CalReset or boxes.CalSpirit or btnHost, "RIGHT", T.space.sm, 0)
      boxes.CalExport = btn
    end
  end

  -- Phase 3 metric buttons (second row): every ranked out-of-combat metric has
  -- a clickable Measure control — nothing here is slash-only.
  local function addMeasureButton(host, boxKey, metricId, tipTitle, tipBody, width)
    if type(boxes[boxKey]) == "table" then return boxes[boxKey] end
    local btn = makeButton(host, tipTitle, {
      font = "small",
      onClick = function()
        local TL = truthLayer()
        if pendingGuidedMetric() == metricId then
          if TL and type(TL.CancelGuided) == "function" then
            pcall(TL.CancelGuided)
          end
        elseif TL and type(TL.StartGuided) == "function" then
          pcall(TL.StartGuided, metricId)
        elseif type(pkg.Print) == "function" then
          pkg.Print("calibration unavailable (TruthLayer module did not load)")
        end
        refreshCalibrationSection()
      end,
      onEnter = function(self)
        tip(self, tipTitle, tipBody)
      end,
      onLeave = function() hideTip() end,
    })
    if type(btn) == "table" then
      call(btn, "SetSize", width, T.space.lg)
      boxes[boxKey] = btn
    end
    return boxes[boxKey]
  end

  local host2 = type(calBtnRow2) == "table" and calBtnRow2 or content
  local bAgiCrit = addMeasureButton(host2, "CalAgiCrit", "agiCritSlope",
    "Measure Agi -> Physical Crit",
    "Starts a guided one-swap measurement of your Agility-to-physical-crit slope (% crit per Agi) on this client. Click again to cancel.",
    T.space.xl * 4 + T.space.sm)
  if type(bAgiCrit) == "table" then
    call(bAgiCrit, "SetPoint", "LEFT", host2, "LEFT", 0, 0)
  end
  local bAgiDodge = addMeasureButton(host2, "CalAgiDodge", "agiDodgeSlope",
    "Measure Agi -> Dodge",
    "Starts a guided one-swap measurement of your Agility-to-dodge slope (% dodge per Agi) on this client. Swap a piece with no dodge and no defense. Click again to cancel.",
    T.space.xl * 4 + T.space.sm)
  if type(bAgiDodge) == "table" then
    call(bAgiDodge, "SetPoint", "LEFT", bAgiCrit or host2, "RIGHT", T.space.sm, 0)
  end
  local bSpInt = addMeasureButton(host2, "CalSpInt", "spPerInt",
    "Measure SP/Int",
    "Starts a guided one-swap measurement of your Intellect-to-spell-power conversion (spell power per Int) on this client. Click again to cancel.",
    T.space.xl * 3 + T.space.lg)
  if type(bSpInt) == "table" then
    call(bSpInt, "SetPoint", "LEFT", bAgiDodge or bAgiCrit or host2, "RIGHT", T.space.sm, 0)
  end
  local bApInt = addMeasureButton(host2, "CalApInt", "apPerInt",
    "Measure AP/Int",
    "Starts a guided one-swap measurement of your Intellect-to-attack-power conversion (attack power per Int) on this client. Click again to cancel.",
    T.space.xl * 3 + T.space.lg)
  if type(bApInt) == "table" then
    call(bApInt, "SetPoint", "LEFT", bSpInt or bAgiDodge or bAgiCrit or host2, "RIGHT", T.space.sm, 0)
  end

  ensureCalListener()
  refreshCalibrationSection()
end

-- ── FEEDBACK: the two popups the pack already had ─────────────────────────
local feedbackHeading, bugButton, ideaButton

local function buildFeedback()
  if type(feedbackHeading) ~= "table" then
    feedbackHeading = label(content, "small", "textDim", "FEEDBACK")
    if type(feedbackHeading) == "table" then
      local prev = calBtnRow2 or calBtnRow or proofRow or offSpecRow or lootRollRow or xpRow or moduleCard or subtitle
      call(feedbackHeading, "SetPoint", "TOPLEFT", prev, "BOTTOMLEFT", 0, -T.size.sectionGap)
      call(feedbackHeading, "SetPoint", "TOPRIGHT", prev, "BOTTOMRIGHT", 0, -T.size.sectionGap)
      call(feedbackHeading, "SetJustifyH", "LEFT")
    end
    rule(content, feedbackHeading)
  end

  if type(bugButton) ~= "table" then
    bugButton = makeButton(content, "Report a bug", {
      onClick = function()
        if type(pkg.OpenBugReport) == "function" then
          pkg.OpenBugReport()
        else
          pkg.Print("bug report form unavailable (BugReport module did not load)")
        end
      end,
      onEnter = function(self)
        tip(self, "Open a pre-filled bug report — press Ctrl+C to copy, then paste it in #mightiepack-bugs on Discord", "Nothing is uploaded: copy the report and paste it into the #mightiepack-bugs Discord channel.")
      end,
      onLeave = function()
        hideTip()
      end,
    })
    if type(bugButton) == "table" then
      call(bugButton, "SetSize", T.space.xl * 4, T.space.lg)
      call(bugButton, "SetPoint", "TOPLEFT", feedbackHeading, "BOTTOMLEFT", 0, -T.space.md)
    end
  end

  if type(ideaButton) ~= "table" then
    ideaButton = makeButton(content, "Suggest an idea", {
      onClick = function()
        if type(pkg.OpenIdeaReport) == "function" then
          pkg.OpenIdeaReport()
        else
          pkg.Print("idea form unavailable (BugReport module did not load)")
        end
      end,
      onEnter = function(self)
        tip(self, "Open a pre-filled idea form — press Ctrl+C to copy, then paste it into #mightiepack-ideas", "Nothing is uploaded: copy the idea and paste it into the #mightiepack-ideas Discord channel.")
      end,
      onLeave = function()
        hideTip()
      end,
    })
    if type(ideaButton) == "table" then
      call(ideaButton, "SetSize", T.space.xl * 4 + T.space.md, T.space.lg)
      call(ideaButton, "SetPoint", "LEFT", bugButton or feedbackHeading, "RIGHT", T.space.sm, 0)
    end
  end
end

--- The footer: what build this is, and the one command that prints a paste-able
--- diagnostic. It is the bottom line of a tab the player reads once and trusts;
--- it should say which version said it.
local footer
local function buildFooter()
  if type(footer) == "table" then return end
  local ver = nil
  if type(pkg.PackVersion) == "function" then
    local ok, v = pcall(pkg.PackVersion)
    if ok and type(v) == "string" and v ~= "" then ver = v end
  end
  local interface = nil
  if type(pkg.GetAddOnMeta) == "function" then
    local ok, v = pcall(pkg.GetAddOnMeta, "MightiePack", "Interface")
    if ok and type(v) == "string" and v ~= "" then interface = v end
  end
  -- The version segment is the SAME rule the window header draws, from the same
  -- function (pkg.VersionLabel, Core.lua): one "v" for a version, none for
  -- `dev`. This line used to carry a second copy of the convention — `" v" ..
  -- ver` — so the panel read `MightiePack vdev` beside a header that read
  -- `dev` (card t_60042e97). The space belongs to this line; the labelling
  -- does not.
  local verLabel = nil
  if type(pkg.VersionLabel) == "function" then verLabel = pkg.VersionLabel(ver) end
  local parts = { "MightiePack" .. (verLabel and (" " .. verLabel) or "") }
  if interface then parts[#parts + 1] = "Interface " .. interface end
  parts[#parts + 1] = "/mp status prints a diagnostic you can paste"
  footer = label(panel, "quiet", "textDim", table.concat(parts, " · "))
  if type(footer) == "table" then
    call(footer, "SetPoint", "BOTTOMLEFT", panel, "BOTTOMLEFT", 0, T.space.sm)
    call(footer, "SetPoint", "BOTTOMRIGHT", panel, "BOTTOMRIGHT", 0, T.space.sm)
    call(footer, "SetJustifyH", "LEFT")
  end
end

local function measureTextH(fs, fallback)
  if type(fs) == "table" then
    local ok, h = call(fs, "GetStringHeight")
    if ok and type(h) == "number" and h > 0 then return math.max(h, fallback) end
    local ok2, h2 = call(fs, "GetHeight")
    if ok2 and type(h2) == "number" and h2 > 0 then return math.max(h2, fallback) end
  end
  return fallback
end

local function computeContentHeight()
  local lineH = T.space.md
  local subH = measureTextH(subtitle, lineH)
  local featuresH = T.size.sectionGap + lineH + T.space.sm
    + 6 * T.size.rowPitch + T.space.xs
  local calIntH = measureTextH(calIntCritFS, lineH)
  local calSpiH = measureTextH(calSpiritFS, lineH)
  local calAgiCritH = measureTextH(calAgiCritFS, lineH)
  local calAgiDodgeH = measureTextH(calAgiDodgeFS, lineH)
  local calSpIntH = measureTextH(calSpPerIntFS, lineH)
  local calApIntH = measureTextH(calApPerIntFS, lineH)
  local calH = T.size.sectionGap + lineH + T.space.md
    + calIntH + T.space.xs + calSpiH + T.space.xs + calAgiCritH + T.space.xs
    + calAgiDodgeH + T.space.xs + calSpIntH + T.space.xs + calApIntH
    + T.space.sm + T.space.lg
    + T.space.xs + T.space.lg
  local whispersH = 0
  if whispersShown() then
    -- #whispersRows are the fixed rows (flags, choice rows, retention, quick
    -- replies); the moderation rows are rebuilt each pass from the live block
    -- and keyword lists and are counted in whispersModRows (N2), so the scroll
    -- height reaches the bottom of the keyword block and the FEATURES heading.
    whispersH = T.size.sectionGap + lineH + T.space.sm
      + (#whispersRows + whispersModRows) * T.size.rowPitch + T.space.xs
  end
  local feedbackH = T.size.sectionGap + lineH + T.space.md + T.space.lg
  return subH + T.space.md + moduleCardH + whispersH + featuresH + calH + feedbackH + T.space.lg
end

local function syncScrollLayout()
  if type(scrollList) ~= "table" then return end
  local totalH = computeContentHeight()
  local sf = scrollList.frame
  local viewW, viewH = 0, 0
  if type(sf) == "table" then
    local okW, w = call(sf, "GetWidth")
    if okW and type(w) == "number" and w > 0 then viewW = w end
    local okH, h = call(sf, "GetHeight")
    if okH and type(h) == "number" and h > 0 then viewH = h end
  end
  if viewW <= 0 then
    local okPW, pw = call(panel, "GetWidth")
    if okPW and type(pw) == "number" and pw > 0 then viewW = pw end
  end
  if viewW <= 0 then
    viewW = (T.size.windowW or 960) - (T.size.sidebarW or 200) - (T.size.bodyPad or 20) * 2
  end
  if viewH <= 0 then
    local okPH, ph = call(panel, "GetHeight")
    if okPH and type(ph) == "number" and ph > T.space.xl then viewH = ph - T.space.xl end
  end
  local gutter = (type(T.size) == "table" and type(T.size.scrollCueGutter) == "number")
    and T.size.scrollCueGutter or 12
  local contentW = (viewW > gutter) and (viewW - gutter) or viewW
  if type(scrollList.SetContentHeight) == "function" then
    pcall(scrollList.SetContentHeight, scrollList, totalH)
  end
  if type(scrollList.SetContent) == "function" then
    pcall(scrollList.SetContent, scrollList, contentW, totalH)
  end
  if type(scrollList.SetRange) == "function" then
    local maxScroll = (viewH > 0) and math.max(0, totalH - viewH) or 0
    pcall(scrollList.SetRange, scrollList, maxScroll)
  end
end

if type(scrollList) == "table" and type(scrollList.frame) == "table"
  and type(scrollList.frame.SetScript) == "function" then
  local sf = scrollList.frame
  local prev = nil
  if type(sf.GetScript) == "function" then
    local okG, g = pcall(sf.GetScript, sf, "OnSizeChanged")
    if okG and type(g) == "function" then prev = g end
  end
  pcall(sf.SetScript, sf, "OnSizeChanged", function(...)
    if prev then pcall(prev, ...) end
    syncScrollLayout()
  end)
end

--- The Pack Settings build, lazily (M-01). This file used to call
--- pkg.SyncOptionsRows() at top-level FILE scope, so the whole page (150+
--- frames) was built during the loading screen — before SavedVariables and
--- ADDON_LOADED existed, which is the root of the #473 freeze. The rows are
--- now built on FIRST OPEN, through the one idempotent gate below; every
--- entry point lands on it:
---
---   * the panel's own OnShow (the Settings canvas, AddOns > MightiePack, and
---     Window.AttachSettings's panel:Show()),
---   * Window.AttachSettings -> W.BuildSettings -> pkg.SyncOptionsRows (the
---     Whispers window's Pack Settings tab),
---   * pkg.OpenOptions() (the /mp window route and the canvas fallback),
---   * any pkg.SyncOptionsRows() / pkg.relayoutOptions() caller that arrives
---     first — it builds the rows rather than indexing nil.
---
--- Every one of them is post-ADDON_LOADED by construction: the panel is born
--- hidden (PART A3 at the top of this file) and only Blizzard or the window
--- can show it, after login.
local optionsBuilt = false

--- The row pass: each builder creates a row only when it is missing and
--- otherwise refreshes its state, so running it again is safe — and it is
--- what keeps the page honest (module toggles, moderation lists, settings
--- changes).
local function syncOptionsRows()
  buildModuleCard()
  buildModuleRows()
  buildWhispersSection()
  buildXpSection()
  buildCalibrationSection()
  buildFeedback()
  buildFooter()
  syncScrollLayout()
end

--- Idempotent build-once gate: the first call builds the page and returns
--- true, every later call returns false. pkg.EnsureOptionsBuilt publishes the
--- same function so Window.AttachSettings and specs can name the path.
local function ensureBuilt()
  if optionsBuilt then return false end
  -- Flagged only AFTER a clean build: a builder that throws leaves the page
  -- unbuilt so the next open retries, exactly as the load-time call did.
  syncOptionsRows()
  optionsBuilt = true
  return true
end
pkg.EnsureOptionsBuilt = ensureBuilt

--- The Pack Settings build/sync: the one named path (card t_ea66cd84, AC-N3).
--- Called from this panel's own OnShow, from the window's tab activation, and
--- from every caller that re-reads the page — it goes through ensureBuilt
--- first, so a sync fired before the first open builds the rows, then re-runs
--- the same row pass on every later call.
function pkg.SyncOptionsRows()
  if ensureBuilt() then return end
  syncOptionsRows()
end

--- Re-lay the panel after something outside it changed (a module was turned on
--- or off, a spec override changed). Same path as the build, deliberately: one
--- layout code path is what stops the rows disagreeing with the panel.
function pkg.relayoutOptions()
  pkg.SyncOptionsRows()
end

if type(panel.SetScript) == "function" then
  panel:SetScript("OnShow", function()
    pkg.SyncOptionsRows()
  end)
end

-- No file-scope build here: M-01 removed the top-level pkg.SyncOptionsRows()
-- call. The page is built on first open through ensureBuilt above.

StaticPopupDialogs["MIGHTIEPACK_DISABLE_MODULE"] = {
  text = "Turn off %s?\nThis needs a UI reload. OK reloads now; Cancel keeps it on.",
  button1 = OKAY,
  button2 = CANCEL,
  OnAccept = function(_, data)
    if data and data.name then
      pkg.SetModuleEnabled(data.name, false)
    end
    ReloadUI()
  end,
  OnCancel = function(_, data)
    if data and data.checkbox then
      data.checkbox:SetChecked(pkg.IsModuleEnabled(data.name))
    end
  end,
  OnHide = function(self)
    local data = self.data
    if data and data.checkbox then
      data.checkbox:SetChecked(pkg.IsModuleEnabled(data.name))
    end
  end,
  timeout = 0,
  whileDead = true,
  hideOnEscape = true,
  preferredIndex = 3,
}

pcall(function()
  if Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory then
    local category = Settings.RegisterCanvasLayoutCategory(panel, panel.name)
    Settings.RegisterAddOnCategory(category)
    pkg.settingsCategory = category
  elseif InterfaceOptions_AddCategory then
    InterfaceOptions_AddCategory(panel)
  end
end)

--- /mp, /mpack, /mightiepack and the module toggles all land here.
-- Card t_a5de2f16: this is no longer the Settings canvas — it opens the ONE
-- window on the Pack Settings tab. The Settings category above still exists
-- (a player who goes looking in AddOns finds the same panel), and the window
-- claims the panel back when it opens; the content is one frame either way.
-- The old canvas path remains as the fallback for a client where the window
-- could not be created at all, so /mp is never dead.
function pkg.OpenOptions()
  -- Entry point for the lazy build (M-01): the page is built here on first
  -- open even when the window route (below) is unavailable. The window's own
  -- route lands on the same gate through AttachSettings -> SyncOptionsRows.
  ensureBuilt()
  local W = pkg.Window
  if type(W) == "table" and type(W.Open) == "function" then
    local ok = W.Open("settings")
    if ok then return true end
  end
  if pkg.settingsCategory and Settings and Settings.OpenToCategory then
    Settings.OpenToCategory(pkg.settingsCategory:GetID())
  elseif InterfaceOptionsFrame_OpenToCategory then
    InterfaceOptionsFrame_OpenToCategory(panel)
    InterfaceOptionsFrame_OpenToCategory(panel)
  elseif type(panel.Show) == "function" then
    panel:Show()
  end
  return false
end
