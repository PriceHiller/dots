local config = require("opencode.config")
local formatter = require("opencode.ui.formatter.utils")
local icons = require("opencode.ui.icons")
local registry = require("opencode.ui.formatter.tool_registry")

---@param arg string
---@return string
local function quote_bash_arg(arg)
    if arg:match("^[a-zA-Z0-9_./-]+$") then
        return arg
    end
    return "'" .. arg:gsub("'", "'\\''") .. "'"
end

---@param part table
---@return string
local function eph_command(part)
    local argv = part.input and part.input.argv
    if
        vim.islist(argv)
        and #argv > 0
        and vim.iter(argv):all(function(arg)
            return type(arg) == "string"
        end)
    then
        return table.concat(vim.tbl_map(quote_bash_arg, argv), " ")
    end
    return ""
end

local M = {}

function M.register()
    local register = require("opencode").register_tool_formatter
    -- Keep the built-in headers and summaries, but give each call an expandable body.
    for tool, result in pairs({
        read = require("plugin.opencode_folds.read_result"),
        skill = formatter.format_tool_result,
    }) do
        local builtin = registry.fallback(tool)
        register(tool, {
            format = function(output, part, context, tools, message)
                builtin.format(output, part, context, tools, message)
                result(output, part)
            end,
        }, { replace = true })
    end

    for _, tool in ipairs({ "kagi_search_fetch", "kagi_extract" }) do
        local label = "kagi." .. tool
        ---@type ToolFormatter
        local kagi = {
            format = function(output, part)
                formatter.format_action(output, icons.get("tool"), label, "", formatter.get_duration_text(part))
                formatter.format_tool_input(output, part.input)
                formatter.format_tool_result(output, part)
            end,
            summary = function(part)
                local input = part.input or {}
                return icons.get("tool"), label, input.query or input.url or ""
            end,
        }
        register("kagi_" .. tool, kagi)
        register(label, kagi)
    end

    register("eph", {
        format = function(output, part)
            formatter.format_action(output, icons.get("run"), "eph", "", formatter.get_duration_text(part))
            local command = eph_command(part)
            if command ~= "" then
                output:add_empty_line()
                formatter.format_code(output, vim.split(command, "\n"), "bash")
            end
            local result = formatter.tool_result_text(part)
            local tools = config.ui.output.tools
            if result ~= "" and (tools.show_output or tools.use_folds) then
                output:add_empty_line()
                formatter.format_code(output, vim.split(result, "\n"), "")
            end
        end,
        summary = function(part)
            return icons.get("run"), "eph", eph_command(part)
        end,
    })
end

return M
