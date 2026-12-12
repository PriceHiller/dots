vim.keymap.set("n", "o", function()
    -- Only rendered entries have a Fyler ID; new, unsaved lines use plain `o`.
    local id = vim.api.nvim_get_current_line():match("^%s*[^%s/]*%s*/(%d+) ")
    local finder = require("fyler.finder").instance_get_or_nil()
    local entry = id and require("fyler.state").store[tonumber(id)]
    if finder and entry and entry.type == "directory" then
        local key = require("fyler.lib.path").to_key(entry.path)
        if finder.state.meta[key] then
            return "o<C-t>"
        end
    end
    return "o"
end, { buffer = true, expr = true, desc = "Open a line below, inside expanded directories" })
