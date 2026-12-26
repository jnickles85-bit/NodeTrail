# "Why?" Proof Inspector — Stage 1 Design Spec

**Status:** Approved GO by Jeremy (2026-12-26) — Stage 1 only; Stage 2 (Trade-Off Sandbox) deferred until Stage 1 playtests.
**Baseline:** `v0.4.44` (`c94407f`)

## Intent
Turn any Touchstone verdict into a transparent, five-second visual proof so players understand *why* an item is an Upgrade, Sidegrade, Not an upgrade, Trade-off, or Can't judge — without inventing fake weights, changing any combat model math, or slowing down bag scans or tooltip hovers.

## Approved Scope & Rulings (Q1–Q6)
1. **Window form (Q1):** Floating movable popout `T.Panel` (~510×540, Escape-closable via `UISpecialFrames`, saved position in `MightiePackDB.proofPos`), openable anytime, with a built-in drag-and-drop compare slot at the top.
2. **Entry points — Option A (Q2):**
   - `Why?` button on judged rows in `UpgradesTab`, `AuctionUpgrades/Panel`, `LogTab` (labeled as re-inspected against current gear), and non-gap item rows in `HearthTab` Road Ahead.
   - `"Proof Inspector"` launcher button in `UpgradesTab` header and `Options.lua` row.
   - Built-in drag-and-drop compare slot inside the panel.
   - Optional native WoW keybinding (`Bindings.xml` -> `MightiePack` -> "Inspect hovered item (Why? Proof)", unbound by default).
   - `/mp why` slash alias.
   - **No Alt-click hook**; never steals Shift-click (chat link), Ctrl-click (Dressing Room), or Right-click (equip/use/sell).
3. **Staging (Q3):** Stage 1 only. Zero Stage 2 sandbox toggles and zero combat model formula changes (`Seam C` untouched).
4. **Enchant parser (Q4):** Leave `Verdict.lua`'s `parseEnchantPayload` untouched in Stage 1.
5. **Stage 2 note (Q5):** Flat-stat buffs only when Stage 2 comes later; no Blessing of Kings.
6. **Spec scope (Q6):** Main-spec only in Stage 1; no Off-Spec switch.

## Four Honest Display Modes
1. **`MODEL` (Combat-Model Verdicts: Physical, Caster, Healer, Tank, Threat, or legacy Arbitration)**
   - On-demand single-stat ablation waterfall over frozen `(candStats, eqStats, spec, totals)` snapshot via model `prepareScorer`/`evaluateDelta` (with authority `mode` table).
   - Combined `Healing` + `SpellDamage` deltas grouped safely on Healer/Caster so `Healer.lua:507` does not refuse `moves_unpriced`.
   - Phase 2B `detail.setBonus` rendered as its own clearly labeled waterfall bar (subtracted from raw item deltas before per-stat ablation).
   - Explicit **`Synergy / Interaction`** residual bar whenever `|headlineMargin - sum(bars)| >= 0.001` (0.1%), so bars reconcile to the exact headline margin.
   - Physical channel split (`detail.physicalAuthority.marginBreakdown`) shown as a secondary summary strip when present.
   - Tank two-track card showing both **Survival** and **Threat** margins/bands/bars plus `tankPosture` ruling.
   - **Uncertainty Ruler**: plots `0%`, decision gate (`-band` vs `+max(band, 0.005)` for `*Authority`/`Threat`; `±max(band, 0.01)` for legacy `Arbitration`), headline `margin` marker, `bandSource`, and Truth Layer calibration status (`±2%` measured floor vs unmeasured extrapolation leg, with a clickable **"Open Calibration"** button routing to `MightiePackWindow` Settings).
   - **Unmeasured Stats Strip**: lists `ignored` stats cleanly.
   - **Context Strip**: displays `Leveling`, `Dungeon`, and `Raid` from existing `detail.*Authority.byContext` + `flip` highlight.
2. **`WEAPON_MODEL` (Modeled Same-Config Weapon Swaps)**
   - Same waterfall + Uncertainty Ruler + Context Strip, with `WeaponDps`, `WeaponSpeed`, and dagger normalization (`eqIsDagger`/`candIsDagger`) held constant during stat ablations and isolated into **one joint `Weapon Profile (DPS / Speed)` bar** so dagger normalization (`Physical.lua:1214-1219`) never leaks into stat bars.
3. **`ORDER` (Order-Path / Fallback / Cross-Config Weapons)**
   - **Zero fake percentage bars** (Contract Y).
   - Shows fallback reason (`detail.*Fallback.why`), spec priority order (`spec.order`), gained vs lost stats (`detail.sized`), and deciding rules (`decidedByLabel`, `lopsidedNote`, `poolFenced`, `mirrorFenced`, `minorNote`, `enchantNote`, `poolFloor`, `setBonus`, weapon DPS/speed/slot).
4. **`REFUSAL` (`UNKNOWN` / `BLOCKED` / Combat Lockdown)**
   - Never silent. Shows the exact refusal reason/gate (procs, `Use:`, `WeaponSkill`, unpriced active set tier, level bar, or combat lockdown) alongside any flat stats Touchstone did read.

## Binding Constraints & Contracts
- **Contract 1:** Refusals stay refusals.
- **Contract 2:** Zero live-stat arithmetic in combat (`pkg.InCombat()` fail-closed + `pcall` + `issecretvalue`). Opening Proof in combat displays either the last already-captured proof card marked `Read-only in combat` or an explicit combat refusal card (`"Paused in combat — finish fighting to inspect a new item."`).
- **Contract 3:** Context stays 100% manual; zero instance inference.
- **Contract 7:** Verdict-only; zero per-gold ranking or bars.
- **Contract 15:** Plug-and-play defaults (`proofInspector` defaults `true`), clickable UI discovery, settings toggle in `Options.lua`.
- **Contract 16:** Vendored Touchstone edits (`Verdict.lua`, `ChestAdvisor.lua`, `UpgradesTab.lua`, `LogTab.lua`) MUST update their `.patch` files under `tools/touchstone-patches/` so reverse-patch SHA-256 matches `pin.txt` byte-for-byte.
- **Contract 17:** Caught errors route to `pkg.ReportCaughtError`; no latching guards.
- **Theme Purity:** Zero inline RGB/hex/texture literals outside `Theme.lua` (`tests/theme_tokens_spec.lua` green).
- **Lua 5.1 Hygiene:** Zero new top-level locals in `ChestAdvisor.lua` (near 200-local cap); zero `SetPropagateKeyboardInput` calls in combat.
- **Historical Log Honesty:** Opening `Why?` from `LogTab` labels the card `"Re-inspected against current gear & spec"` alongside the logged verdict.
- **Dual-Slot Support:** Rings (`11`/`12`), Trinkets (`13`/`14`), and 1H DW weapons (`16`/`17`) offer a header slot switcher.
