# Expanding a directory discards unwritten entries

Reproduced with `FylerOrg/fyler.nvim` at `87f817c` in clean Neovim on Linux.

## Reproduction

1. Open Fyler in a directory containing a closed `directory/` with a file
   named `child` inside it.
2. Add `new-file` on a line below `directory/` at the same indentation.
   Leave insert mode without writing the buffer.
3. Expand `directory/`. Expected: `new-file` remains below `child` as a
   sibling of `directory/`, ready for `:write`. Actual: `new-file` disappears
   and the buffer is marked unmodified.

The same thing happens above `directory/` and with an empty directory.

## Cause

[Selecting a directory](https://github.com/FylerOrg/fyler.nvim/blob/87f817c/lua/fyler/finder.lua#L1068-L1079)
toggles its expansion and requests a recursive refresh. When the buffer has
changed, [the renderer](https://github.com/FylerOrg/fyler.nvim/blob/87f817c/lua/fyler/finder.lua#L577-L612)
rebuilds it from the filesystem tree and clears `modified`. New lines exist
only in the buffer, so the redraw loses them even with the watcher disabled.

## Local workaround

[`init.lua`](init.lua) wraps each finder's `refresh` after its first render.
For a modified buffer at the same root, it saves lines without Fyler IDs
and restores them before the next existing entry or at the end of the tree.
Using IDs rather than row numbers leaves room for newly visible children.
Restoring the lines marks the buffer modified again. Directories containing
pending entries stay open so `:write` can infer the parent from indentation.

This covers additions, not pending renames, moves, or deletions. It assumes
the next existing entry stays visible across the refresh.
