local normalize = require("opencode.protocols.v2.normalize")
local permissions = require("opencode.ui.permission_window")
local Dialog = require("opencode.ui.dialog")

---@param part OpencodeFoldTool
---@param metadata? table
local function preserve_approval(part, metadata)
    if part.name == "shell" and metadata and metadata.shellReviewAutoApproved == true then
        part.shell_review_auto_approved = true
    end
end

-- Streaming updates use the exported mapper. Snapshots call its private
-- implementation, so restore the same field on the mapped assistant parts.
local apply_tool_metadata = normalize.apply_tool_metadata
function normalize.apply_tool_metadata(part, name, metadata)
    apply_tool_metadata(part, name, metadata)
    preserve_approval(part, metadata)
end

local mapped_message = normalize.mapped_message
function normalize.mapped_message(session_id, info)
    local message = mapped_message(session_id, info)
    if info.type == "assistant" then
        local approved = {}
        for _, raw in ipairs(info.content) do
            if raw.type == "tool" and raw.name == "shell" and raw.state.metadata then
                approved[raw.id] = raw.state.metadata
            end
        end
        for _, part in ipairs(message.content) do
            if part.name == "shell" then
                preserve_approval(part, approved[part.call_id])
            end
        end
    end
    return message
end

-- The V2 mapper drops `save`. The requested resources can be much narrower.
local mapped_permission = normalize.mapped_permission
---@param request table
function normalize.mapped_permission(request)
    local permission = mapped_permission(request)
    permission.save = request.save
    return permission
end

local format_options = Dialog.format_options
---@param output Output
---@param options {label: string}[]
function Dialog:format_options(output, options)
    format_options(self, output, options)

    local selected = options[self:get_selection()]
    if self ~= permissions._dialog or not selected or selected.label ~= "Allow always" then
        return
    end

    local request = permissions.get_current_permission()
    if not request then
        return
    end
    local patterns = request.save or request.always
    if not patterns or #patterns == 0 then
        return
    end

    -- Keep wildcards and other Markdown punctuation literal.
    local text = table.concat(patterns, "\n")
    local fence = "```"
    while text:find(fence, 1, true) do
        fence = fence .. "`"
    end
    output:add_line("")
    output:add_line("Always allow for this project:")
    local action = request.action or request.permission
    local language = (action == "shell" or action == "bash") and "bash" or ""
    local first = output:add_line(fence .. language)
    output:add_lines(vim.split(text, "\n"))
    local last = output:add_line(fence)

    -- Expanding the prompt can leave the cursor on a now-unconcealed fence.
    vim.schedule(function()
        if self ~= permissions._dialog or request ~= permissions.get_current_permission() then
            return
        end
        local windows = require("opencode.state").windows
        local win = windows and windows.output_win
        local part = require("opencode.ui.renderer.ctx").current().render_state:get_part("permission-display-part")
        if not win or not vim.api.nvim_win_is_valid(win) or not part then
            return
        end
        local line = vim.api.nvim_win_get_cursor(win)[1] - part.line_start
        if line >= first and line <= last then
            require("opencode.ui.renderer").scroll_to_bottom(true)
        end
    end)
end
