local message_formatter = require("opencode.ui.formatter")
local layout = require("plugin.opencode_folds.layout")
local M = { toggle = layout.toggle, apply = layout.apply }

local function install()
    -- Keep the rendered tool content, but discard its internal folds before the
    -- renderer sees them. Non-tool folds (such as reasoning) are unaffected.
    local format_tool = message_formatter.format_tool
    ---@param output Output
    ---@param part table
    ---@param context? FormatterContext
    ---@param message? table
    function message_formatter.format_tool(output, part, context, message)
        local previous = #output.fold_ranges
        local first = output:get_line_count() + 1
        format_tool(output, part, context, message)
        local last = output:get_line_count()
        -- Upstream only adds the left border to calls with three or more rows.
        if last >= first and last - first < 2 then
            message_formatter.add_vertical_border(output, first, last, "OpencodeToolBorder", -1)
        end
        for i = #output.fold_ranges, previous + 1, -1 do
            output.fold_ranges[i] = nil
        end
    end

    layout.install()
    require("plugin.opencode_folds.formatters").register()
end

local installed = false
---Install tool formatters and return opencode.nvim's post-render callback.
---@param open_by_default? string[] Normalized tool names
---@return fun(buf: integer, win: integer)
function M.setup(open_by_default)
    if not installed then
        install()
        installed = true
    end
    return function(buf, win)
        -- Upstream silently catches callback errors. Report them once here.
        local ok, err = pcall(vim.api.nvim_win_call, win, function()
            -- Providing this callback replaces opencode.nvim's Markdown hook.
            if vim.fn.exists(":RenderMarkdown") > 0 then
                vim.cmd("RenderMarkdown buf_enable")
            elseif vim.fn.exists(":Markview") > 0 then
                vim.cmd("Markview render " .. buf)
            end
            M.apply(buf, win, open_by_default)
        end)
        if not ok then
            vim.notify_once("OpenCode rendering failed: " .. tostring(err), vim.log.levels.ERROR)
        end
    end
end

return M
