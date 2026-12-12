---@type fyler.DecorationProvider
local function provide(ctx, emit)
    local git = require("fyler.config").DATA.extensions.git
    local style = git and git.enabled and git.icons["!!"]
    if not style then
        return
    end

    ---@type table<string, string|false>
    local roots = {}
    ---@type table<string, table<string, integer>>
    local repos = {}
    for _, entry in ipairs(ctx.entries) do
        local dir = vim.fs.dirname(entry.path)
        if roots[dir] == nil then
            roots[dir] = vim.fs.root(dir, ".git") or false
        end
        local root = roots[dir]
        if root then
            repos[root] = repos[root] or {}
            repos[root][entry.path] = entry.id
        end
    end

    ---@type table<integer, fyler.DecorationCell>
    local cells = {}
    for root, entries in pairs(repos) do
        -- Absolute, NUL-delimited paths also handle leading colons and newlines.
        vim.system(
            { "git", "-C", root, "check-ignore", "--stdin", "-z" },
            { stdin = table.concat(vim.tbl_keys(entries), "\0") .. "\0" },
            vim.schedule_wrap(function(result)
                if result.code == 0 then
                    for path in result.stdout:gmatch("[^%z]+") do
                        local id = entries[path]
                        if id then
                            cells[id] = { entry_hl = style.hl }
                        end
                    end
                    emit(cells)
                end
            end)
        )
    end
end

return { name = "git_ignored", decorations = { provide = provide } }
