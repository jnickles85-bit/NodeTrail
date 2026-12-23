# Calm UI — Missing Buff Alerts Implementation Plan

**Design Spec:** `docs/superpowers/specs/2026-12-23-calm-ui-buff-alerts-design.md`

## Tasks
1. **Core Coordinator (`MightiePack/Modules/CalmUI/Core.lua`)**
   - Add `"buffAlerts"` to `C.SUB_ORDER`, `C.SUB_LABELS` (`"Missing Buff Alerts (out of combat)"`), and `C.SUB_DEFAULTS` (`true`).
2. **BuffAlerts Sub-Module (`MightiePack/Modules/CalmUI/BuffAlerts.lua`)**
   - Implement pure, unit-testable scanning & decision helpers:
     - `BA.IsQuietNow()` (combat via `pkg.InCombat()`, rested outside instance, dead/ghost, taxi)
     - `BA.ScanSpellbook()` (reads known buffs & icons via `C_SpellBook` / `GetSpellBookItemName` / `GetSpellInfo` fallback)
     - `BA.UnitHasAnyAura(unit, nameSet)` (out-of-combat safe `C_UnitAuras.GetBuffDataByIndex` / `UnitBuff` fallback, secret-value guarded)
     - `BA.ComputeMissing()` (evaluates self, group, tank-only, mana-only, pick-one last-cast memory, Shaman imbue, Rogue MH/OH poisons with bag check)
     - `BA.RecordCast(spellName)` (tracks `UNIT_SPELLCAST_SUCCEEDED` for `"player"` to update `cfg.buffAlerts.lastCast[family]`)
   - Implement secure out-of-combat UI:
     - `combatGate` wrapper with `RegisterStateDriver(combatGate, "visibility", "[combat] hide; show")`
     - Inner draggable bar + fixed pool of 6 `SecureActionButtonTemplate` pill buttons styled purely from `pkg.Theme` tokens (zero inline RGB or `Interface\\` literals)
     - Tooltip showing missing party member names and click hint
     - `BA.Enable()`, `BA.Disable()` (`needsReloadOnDisable = false`), `BA.Refresh()`, `BA.ResetPosition()`
3. **Calm UI Tab (`MightiePack/Window/CalmUITab.lua`)**
   - Add a compact `Reset Buff Bar` button beside/below the `Missing Buff Alerts` toggle so users can always recenter the bar cleanly.
4. **TOC, Theme Guard, & README Sync**
   - Add `Modules/CalmUI/BuffAlerts.lua` to `MightiePack/MightiePack.toc` (after `Nameplates.lua`).
   - Add `"Modules/CalmUI/BuffAlerts.lua"` to `WINDOW_FILES` in `tests/theme_tokens_spec.lua`.
   - Add `Modules/CalmUI/BuffAlerts.lua` alphabetically to `tests/fixtures/theme_guard_files.txt`.
   - Add `MightiePack/Modules/CalmUI/BuffAlerts.lua` alphabetically to `README.md` `## Layout`.
5. **Unit Tests (TDD)**
   - Create `tests/calm_ui_buffalerts_spec.lua` covering:
     - Quiet rules (combat, rested outside instance, rested inside instance, dead/ghost, taxi)
     - Spellbook discovery & rank-agnostic matching
     - Group buff scanning (Fortitude, Arcane Intellect skipping Warriors/Rogues, range/offline/dead filtering, count + first missing target unit)
     - Paladin tank-only Righteous Fury (via `CalmUI.IsTankRole()`), Blessings & Auras last-cast memory (`UNIT_SPELLCAST_SUCCEEDED`)
     - Shaman MH weapon imbue (`GetWeaponEnchantInfo`) & Rogue MH/OH poison check (requires weapon + poison in bags; skips OH if no offhand weapon)
     - Secure button attributes (`type="spell"`, `spell`, `unit`) & `RegisterStateDriver` combat gate registration
     - `Disable()` / `ResetPosition()` clean behavior
   - Update `tests/calm_ui_core_spec.lua` and `tests/calm_ui_window_spec.lua` for the 7th sub-toggle.
6. **Verification & Local Deployment**
   - Run `luac5.1 -p` on all modified/new Lua files and run all Calm UI + guard specs on Lua 5.1.5.
   - Deploy cleanly to `C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\MightiePack` for Jeremy's live in-game test (keeping commits local until he tries it and approves or asks for tweaks).
