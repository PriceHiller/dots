local M = {}

---@type table<string, string>
local aliases = {}

---Register a command-line abbreviation for an Ex command.
---@param alias string
---@param cmd string
function M.alias_cmd(alias, cmd)
    local pattern = "^%A*" .. vim.pesc(alias) .. "$"
    vim.keymap.set("ca", alias, function()
        if vim.fn.getcmdtype() == ":" and vim.fn.getcmdline():match(pattern) then
            return cmd
        end
        return alias
    end, { expr = true })
    aliases[alias] = cmd
end

---Return a snapshot of registered aliases and their target commands.
---@return table<string, string>
function M.get_cmd_aliases()
    return vim.deepcopy(aliases)
end

return M
