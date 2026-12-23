# Calm UI — Missing Buff Alerts Design

**Date:** 2026-12-23
**Branch:** `feat/calm-ui-buff-alerts`
**Target Client:** World of Warcraft: Forever (`Interface: 16001`, Lua 5.1.5)

## Goal
Add an opt-out, zero-taint, out-of-combat **Missing Buff Alerts** sub-module to **Calm UI** (`MightiePack/Modules/CalmUI/BuffAlerts.lua`) that automatically detects which buffs the player's class and level can cast, alerts when personal or party/raid buffs (or weapon poisons/imbues) drop out of combat, and lets the player click the alert pill to recast directly.

## Core Constraints (WoW: Forever `16001`)
1. **Out-of-combat only:** General aura inspection (`C_UnitAuras`) is restricted by Secret Values in combat on `16001`. All scanning, layout, and secure button attribute updates occur strictly when `not pkg.InCombat()`.
2. **Zero combat taint / zero `ADDON_ACTION_BLOCKED`:** The secure click-to-cast bar is parented under a `combatGate` frame registered with Blizzard's `RegisterStateDriver(combatGate, "visibility", "[combat] hide; show")` so the client securely hides the bar the instant combat begins and restores visibility when combat ends without addon Lua touching protected frames in combat.
3. **Opt-out & Calm UI integration:** Registered as Calm UI sub-module `buffAlerts` (`SUB_DEFAULTS.buffAlerts = true` when Calm UI is opted into; unchecked on `/mp` → `INTERFACE → Calm UI` disables and hides it completely with no reload required).

## Quiet Conditions (Out of Combat)
The alert bar hides automatically whenever any of the following hold:
- `pkg.InCombat()` is true
- `IsResting()` is true **and** `not IsInInstance()` (quiet in cities/inns; active in open world and inside dungeons/raids)
- `UnitIsDeadOrGhost("player")` is true
- `UnitOnTaxi("player")` is true
- Feature is disabled (`not C.IsSubEnabled("buffAlerts")`)
- All applicable known buffs are present

## Class Buff Catalog (Auto-Filtered by Spellbook)
Known spells are discovered dynamically by scanning the player's spellbook (`C_SpellBook.GetSpellBookItemInfo` / `GetSpellBookItemName` fallback) and matching canonical buff names — automatically supporting all Classic/Forever spell ranks and pulling authentic spell icons without hardcoded texture paths.

### 1. Group + Self Buffs (click-to-cast on first missing eligible unit)
- **PRIEST:** `Power Word: Fortitude` (satisfied by `Power Word: Fortitude` or `Prayer of Fortitude`), `Divine Spirit` (mana-only; satisfied by `Divine Spirit` or `Prayer of Spirit`)
- **MAGE:** `Arcane Intellect` (mana-only; satisfied by `Arcane Intellect` or `Arcane Brilliance`)
- **DRUID:** `Mark of the Wild` (satisfied by `Mark of the Wild` or `Gift of the Wild`)
- **PALADIN (pick-one family):** Blessings (`Blessing of Kings`, `Blessing of Might`, `Blessing of Wisdom`, `Blessing of Salvation`, `Blessing of Sanctuary`, `Blessing of Light` — satisfied by any Blessing or Greater Blessing on the unit; click-to-cast uses the Paladin's last-cast Blessing, falling back to priority order).

### 2. Self-Only Buffs (click-to-cast on `"player"`)
- **PALADIN:**
  - `Righteous Fury` — **Tank-only** (`C.IsTankRole() == true`)
  - **Aura (pick-one family):** `Devotion Aura`, `Retribution Aura`, `Concentration Aura`, `Sanctity Aura`, `Shadow Resistance Aura`, `Frost Resistance Aura`, `Fire Resistance Aura` (remembers last cast)
- **PRIEST:** `Inner Fire`, `Shadowform`
- **MAGE:** **Armor (pick-one family):** `Ice Armor`, `Frost Armor`, `Mage Armor` (remembers last cast)
- **DRUID:** `Thorns`, `Omen of Clarity`
- **SHAMAN:** `Lightning Shield` (satisfied by `Lightning Shield`, `Water Shield`, or `Earth Shield`)
- **WARLOCK:** `Demon Armor` / `Demon Skin` (prefers highest known)
- **HUNTER:**
  - **Aspect (pick-one family):** `Aspect of the Hawk`, `Aspect of the Monkey`, `Aspect of the Cheetah`, `Aspect of the Pack`, `Aspect of the Wild`, `Aspect of the Beast` (remembers last cast)
  - `Trueshot Aura`

### 3. Weapon Enchants (`GetWeaponEnchantInfo()`)
- **SHAMAN (click-to-cast):** Main Hand imbue (`Windfury Weapon`, `Flametongue Weapon`, `Frostbrand Weapon`, `Rockbiter Weapon`) when a main-hand weapon is equipped (slot 16) and `hasMainHandEnchant` is false. Remembers last-cast imbue.
- **ROGUE (visual reminder):** Main Hand (slot 16) and Off Hand (slot 17, when `OffhandHasWeapon()` is true) poison check when `hasMainHandEnchant` / `hasOffHandEnchant` is false **and** the Rogue carries at least one poison item in bags (matching `"Poison"` in item name/subclass). Click opens bags or acts as a calm visual reminder (no guessing which poison goes on which blade).

## Smart Group Filtering
Group units scanned: `"player"`, `"party1".."party4"` (or `"raid1".."raid40"` when `IsInRaid()`).
A group unit is skipped if:
- `not UnitExists(unit)`
- `not UnitIsConnected(unit)`
- `UnitIsDeadOrGhost(unit)`
- `not UnitIsVisible(unit)` (out of range / different zone)
- For mana-only buffs (`Arcane Intellect`, `Divine Spirit`): `UnitPowerType(unit) ~= 0` or `UnitPowerMax(unit, 0) <= 0`.

## UI & Persistence
- **Style:** Smoked Walnut & Double Gold (`T.R("woodDeep")`, `T.R("gold")`, `T.R("goldDim")`, `T.R("hearthCream")`, `T.R("ledgerMuted")`), soft Nunito font via `CalmUI.Fonts.ApplyFontString(..., "ui", 11)`.
- **Layout:** Horizontal strip of up to 6 secure pill buttons (`36×36` icon + compact label underneath, `Smoked Walnut` backdrop with `goldDim` / `gold` hover border). Hovering a pill shows a `GameTooltip` listing the buff name, click action, and (for group buffs) up to 8 missing player names.
- **Dragging & Persistence:** Shift-drag moves the bar; anchor point `(point, relPoint, x, y)` and `lastCast[familyKey]` persist under `MightiePackDB.calmUI.buffAlerts`. A `Reset Position` button on `Window/CalmUITab.lua` resets to default (`TOP`, `UIParent`, `TOP`, `0`, `-110`).
