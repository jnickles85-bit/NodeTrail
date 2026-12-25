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
  call(btn, "SetText", text)
  if type(btn._label) == "table" and type(btn.SetFontString) ~= "function" then
    call(btn._label, "SetText", text)
  end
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

-- The panel is hosted by the window's settings tab (SetAllPoints) and by the
-- Settings canvas; both give it its size, so the furniture anchors to the panel
-- rather than to a fixed width.
local subtitle = label(panel, "hint", "textMuted",
  "Touchstone is the pack's product. Turn a module on or off here.")
if type(subtitle) == "table" then
  call(subtitle, "SetPoint", "TOPLEFT", panel, "TOPLEFT", 0, 0)
  call(subtitle, "SetPoint", "RIGHT", panel, "RIGHT", 0, 0)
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
local function layoutModuleCard()
  if type(moduleCard) ~= "table" then return end
  local defs = moduleList()
  local subRows = touchstoneOn() and 1 or 0
  local pad = T.space.md
  local headingH = T.size.rowPitch
  local height = pad + headingH + (#defs + subRows) * T.size.rowPitch + pad
  call(moduleCard, "SetHeight", height)
  if type(moduleHeading) == "table" then
    call(moduleHeading, "SetPoint", "TOPLEFT", moduleCard, "TOPLEFT", pad, -pad)
  end
end

local function buildModuleCard()
  if type(moduleCard) ~= "table" then
    moduleCard = C.Panel(panel, { bg = "panelBg", edge = "hairline" })
    if type(moduleCard) ~= "table" then return end
    call(moduleCard, "SetPoint", "TOPLEFT", subtitle, "BOTTOMLEFT", 0, -T.space.md)
    call(moduleCard, "SetPoint", "TOPRIGHT", panel, "TOPRIGHT", 0, 0)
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
    end
  end
  layoutModuleCard()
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

local function buildXpSection()
  if type(xpHeading) ~= "table" then
    xpHeading = label(panel, "small", "textDim", "FEATURES")
    if type(xpHeading) == "table" then
      call(xpHeading, "SetPoint", "TOPLEFT", moduleCard or subtitle, "BOTTOMLEFT", 0, -T.size.sectionGap)
    end
    rule(panel, xpHeading)
  end
  if type(xpRow) ~= "table" then
    xpRow = T.NewFrame("Frame", nil, panel)
    if type(xpRow) == "table" then
      call(xpRow, "SetHeight", T.size.rowPitch)
      call(xpRow, "SetPoint", "TOPLEFT", xpHeading or subtitle, "BOTTOMLEFT", 0, -T.space.sm)
      call(xpRow, "SetPoint", "RIGHT", panel, "RIGHT", 0, 0)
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
    lootRollRow = T.NewFrame("Frame", nil, panel)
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
    questRewardsRow = T.NewFrame("Frame", nil, panel)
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
    auctionUpgradesRow = T.NewFrame("Frame", nil, panel)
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
    offSpecRow = T.NewFrame("Frame", nil, panel)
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
end

-- ── FEEDBACK: the two popups the pack already had ─────────────────────────
local feedbackHeading, bugButton, ideaButton

local function buildFeedback()
  if type(feedbackHeading) ~= "table" then
    feedbackHeading = label(panel, "small", "textDim", "FEEDBACK")
    if type(feedbackHeading) == "table" then
      call(feedbackHeading, "SetPoint", "TOPLEFT", offSpecRow or lootRollRow or xpRow or moduleCard or subtitle, "BOTTOMLEFT", 0, -T.size.sectionGap)
    end
    rule(panel, feedbackHeading)
  end

  if type(bugButton) ~= "table" then
    bugButton = makeButton(panel, "Report a bug", {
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
    ideaButton = makeButton(panel, "Suggest an idea", {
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
    call(footer, "SetPoint", "RIGHT", panel, "RIGHT", 0, 0)
    call(footer, "SetJustifyH", "LEFT")
  end
end

--- The Pack Settings build: the one named path (card t_ea66cd84, AC-N3).
--- Called from this panel's own OnShow AND from the window's tab activation.
--- The activation call is the one that matters: a frame is BORN SHOWN, so the
--- birth OnShow is spent before the tab can ever be opened, and `Show()` on an
--- already-shown frame fires nothing. OnShow alone could never build these rows.
function pkg.SyncOptionsRows()
  buildModuleCard()
  buildModuleRows()
  buildXpSection()
  buildFeedback()
  buildFooter()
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

pkg.SyncOptionsRows()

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
