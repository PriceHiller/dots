# Ignored entries are missing their Git highlight

In Fyler `87f817c`, create a Git repository with `sub/.gitignore` containing
`ignored.txt` and `cache/`. Create `sub/ignored.txt` and `sub/cache/item`,
then expand both directories in Fyler. Git ignores all three entries
(`ignored.txt`, `cache/`, and `cache/item`), but Fyler does not highlight them.

The [Git decoration provider](https://github.com/FylerOrg/fyler.nvim/blob/87f817c/lua/fyler/extensions/git.lua#L157-L162)
runs `git status --porcelain -z`, which omits ignored entries. Root-level
ignore rules are affected too. Adding `--ignored` alone can report an ignored
directory without listing its children.

[`init.lua`](init.lua) asks `git check-ignore --stdin -z` about visible entries
in batches per repository. It applies the configured ignored highlight only to
matches; the upstream Git provider still handles other statuses.
