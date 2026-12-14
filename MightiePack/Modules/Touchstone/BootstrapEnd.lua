-- Clears the pin's host opt-out once the vendored block has finished loading.
--
-- Why this file has to exist: `MightiePack` sorts before `Touchstone` in the
-- AddOns folder (M < T), so the client loads this pack first. When the standalone
-- Touchstone addon is installed, Bootstrap.lua sets the pin's own opt-out --
-- `TouchstoneSkip = true` -- and all sixteen vendored files in this folder return
-- on their first statement, so a second copy of the addon never runs.
--
-- The flag is UPSTREAM's, not ours. Every file the standalone Touchstone ships
-- opens with that same `if TouchstoneSkip then return end`, and the client reaches
-- those files a moment after ours. Left set, the flag is still true when they run:
-- they return early too, and the player is left with two Touchstone installs that
-- are both dead. So it is cleared here -- immediately after
-- Modules/Touchstone/Core.lua, the last vendored file in the toc, and before
-- anything else in the pack loads.
--
-- What this must NOT touch: `MightiePackTouchstoneSkip` and
-- `pkg.TouchstoneDetection` are the pack's own record of the same answer, and
-- Modules.lua reads them to keep the vendored copy inert and to say why. They keep
-- exactly the values Bootstrap.lua gave them. Only the pin's flag is cleared, and
-- the clear is unconditional: `false` and `nil` mean the same thing to the guard,
-- so the standalone-absent case has nothing to un-brick and nothing to break.

TouchstoneSkip = nil

return nil
