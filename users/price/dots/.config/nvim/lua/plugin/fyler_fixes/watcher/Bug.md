# Fyler's watcher can refresh the wrong directory

Reproduced with `FylerOrg/fyler.nvim` at `87f817c`, using the upstream
watcher in clean Neovim on Linux.

## Reproduction

1. Open Fyler in a fresh directory containing an empty `a/`. Expand `a/`.
2. From a shell in the finder root, run `touch a/first`. Wait until `first` appears.
3. Run `touch second`. Expected: `second` appears at the root. Actual: it
   stays missing until a recursive refresh from the root.

## Cause

The [watcher callback](https://github.com/FylerOrg/fyler.nvim/blob/87f817c/lua/fyler/extensions/watcher.lua#L114-L132)
stores `a/` as the target in `state.pending_refresh`. The timer uses that
request but never clears it. The root event therefore schedules another
refresh of `a/`. If the first event targets the root instead, its recursive
refresh can mask the bug.

An upstream fix should clear the pending request when consuming it and
merge events from different directories within a single debounce window
(for example, by refreshing from the finder root).

## Local workaround

[`init.lua`](init.lua) batches events into one recursive refresh from the
finder root. It also refreshes on in-place content edits for Git decorations;
upstream filters those events separately from the stale-target bug.
