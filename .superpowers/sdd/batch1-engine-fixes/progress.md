# SDD ledger — plan: Touchstone full audit fixes, PR 1 (core engine + counterfactual model)

Baseline @ 3cf3b02: 227 specs / 0 fail, luacheck 0/0, verify-shipped COPY 5 / PATCH 11.

Task 1: complete — pack-owned models (Caster/Healer/Physical/Tank/StatFocus).
  tests: tests/touchstone_batch1_engine_fixes_spec.lua (24 checks) + full suite 228/228 → 0 failed
  RED first: 16 of 24 checks failed before the edits, each mapping to one PR1 item.
  Ruling: tests/stat_focus_spec.lua C6 pinned the pre-fix single 440 cap for a DUNGEON spec
    (spec has context="dungeon"); updated to expect "below 435 def". Authorized by the spec's
    "update any existing unit test only where it explicitly pinned a bug we are fixing".
  Ruling: tests/caster_arbitration_spec.lua C1/C2 pinned the obsolete 16% raid cap; moved to 17%.
  Ruling: tests/touchstone_window_refresh_spec.lua fixture re-tuned (+6→+4 Intellect). The
    Illumination 0.70 buff made the old fixture read Upgrade, so no disagreement was recorded and
    leg E (log-tab refresh) had nothing to assert. Proven by reverting critRefund to 0.60 (0 fails)
    and restoring. Fixture keeps all three lines; only the Intellect loss widened.
