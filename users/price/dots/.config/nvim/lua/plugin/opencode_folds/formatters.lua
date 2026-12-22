local config = require("opencode.config")
local formatter = require("opencode.ui.formatter.utils")
local icons = require("opencode.ui.icons")
local registry = require("opencode.ui.formatter.tool_registry")
local preview = require("plugin.opencode_folds.preview")

---@param arg string
---@return string
local function quote_bash_arg(arg)
    if arg:match("^[a-zA-Z0-9_./-]+$") then
        return arg
    end
    return "'" .. arg:gsub("'", "'\\''") .. "'"
end

---@param part table
---@return string icon, string label, string command
local function eph_summary(part)
    local input = part.input or {}
    local label = "eph"
    local action = input.action
    local management = action == "list" or action == "reset" or action == "destroy"
    if management then
        label = label .. ":" .. action
    end
    if type(input.id) == "string" and input.id ~= "" then
        label = label .. "[" .. input.id .. "]"
    end
    if management then
        return icons.get("tool"), label, ""
    end
    local argv = input.argv
    if
        vim.islist(argv)
        and #argv > 0
        and vim.iter(argv):all(function(arg)
            return type(arg) == "string"
        end)
    then
        return icons.get("run"), label, table.concat(vim.tbl_map(quote_bash_arg, argv), " ")
    end
    return icons.get("run"), label, ""
end

local M = {}

function M.register()
    local register = require("opencode").register_tool_formatter
    register("todowrite", require("plugin.opencode_todos").formatter, { replace = true })
    local shell = registry.fallback("shell")
    register("shell", {
        format = function(output, part, context, tools, message)
            local header = output:get_line_count()
            shell.format(output, part, context, tools, message)
            if part.shell_review_auto_approved then
                -- Keep the bracketed label out of Markdown's link parser.
                local line = output.lines[header + 1]
                local prefix, detail = line:match("^(%*%*.- )run%*%*(.*)$")
                if not prefix then
                    return
                end
                prefix = prefix .. "shell**"
                output.lines[header + 1] = prefix .. detail
                output:add_extmark(header, {
                    start_col = #prefix,
                    virt_text = preview.approval_chunks(preview.approval_text),
                    virt_text_pos = "inline",
                })
            end
        end,
    }, { replace = true })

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
            local icon, label, command = eph_summary(part)
            -- Keep [session] out of Markdown's shortcut-link parser.
            local prefix = vim.trim(icon) .. " "
            local duration = formatter.get_duration_text(part)
            local line = output:add_line(prefix .. (duration and " " .. duration or ""))
            output:add_extmark(line - 1, {
                start_col = #prefix,
                virt_text = preview.eph_chunks(label),
                virt_text_pos = "inline",
            })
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
        summary = eph_summary,
    })
end

return M
