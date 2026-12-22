local formatter = require("opencode.ui.formatter.utils")
local labels = require("plugin.opencode_folds.labels")

local M = {}

---@class OpencodeToolFold
---@field id string
---@field from integer
---@field to integer
---@field label string
---@field default_open boolean
---@field tool? string
---@field approvals? integer
---@field group_type? "explore"|"tools"
---@field path? string
---@field pattern? string
---@field read_range? string
---@field patch_stats? { added: string, removed: string }

---@param buf integer
---@param open_tools table<string, boolean>
---@return OpencodeToolFold[]
function M.collect(buf, open_tools)
    local ctx = require("opencode.ui.renderer.ctx").current()
    local parts = {}
    local line_count = vim.api.nvim_buf_line_count(buf)
    for id in pairs(ctx.formatted_parts) do
        local p = ctx.render_state:get_part(id)
        if p and p.part.kind == "tool" and p.part.name and p.line_start and p.line_end then
            local from, to = p.line_start + 1, p.line_end + 1
            if from <= to and to <= line_count then
                parts[#parts + 1] = {
                    id = id,
                    from = from,
                    to = to,
                    message = p.message_id,
                    name = p.part.name,
                    part = p.part,
                    default_open = open_tools[p.part.name] == true,
                    complete = p.part.state == "completed" or p.part.state == "error",
                }
            end
        end
    end
    table.sort(parts, function(a, b)
        return a.from < b.from
    end)

    local groups = {}
    local i = 1
    while i <= #parts do
        local first = parts[i]
        if not first.complete or not formatter.should_fold_tool(first.name) then
            i = i + 1
        else
            local j = i
            local batch_open = first.default_open
            -- Don't remove a completed batch while the next call is streaming.
            -- Keep progress visible even when adjacent tools are batched.
            while first.name ~= "todowrite" and parts[j + 1] do
                local next_part = parts[j + 1]
                if
                    next_part.name == "todowrite"
                    or not next_part.complete
                    or next_part.from ~= parts[j].to + 1
                    or next_part.message ~= first.message
                    or not formatter.should_fold_tool(next_part.name)
                then
                    break
                end
                j = j + 1
                batch_open = batch_open or next_part.default_open
            end

            if j > i then
                ---@type table<string, integer>
                local totals = {}
                local approvals = 0
                for k = i, j do
                    if parts[k].part.shell_review_auto_approved then
                        approvals = approvals + 1
                    end
                    local kind = labels.exploration_kind[parts[k].name]
                    if kind then
                        totals[kind] = (totals[kind] or 0) + 1
                    end
                end
                local label, group_type = labels.batch_label(totals, j - i + 1)
                groups[#groups + 1] = {
                    id = "batch:" .. first.id,
                    from = first.from,
                    to = parts[j].to,
                    label = label,
                    group_type = group_type,
                    approvals = approvals > 0 and approvals or nil,
                    default_open = batch_open,
                }
            end
            for k = i, j do
                local part = parts[k]
                local to = part.to
                -- Don't create a fold just to hide a trailing separator.
                if vim.fn.getline(to) == "" then
                    to = to - 1
                end
                if to > part.from then
                    local tool = part.part
                    local label, path = labels.call_label(tool)
                    local pattern = part.name == "grep" and tool.input and tool.input.pattern
                    local patch = part.name == "patch" or part.name == "apply_patch"
                    groups[#groups + 1] = {
                        id = "call:" .. part.id,
                        from = part.from,
                        to = to,
                        label = label,
                        default_open = part.default_open,
                        tool = part.name,
                        approvals = tool.shell_review_auto_approved and 1 or nil,
                        path = part.name == "grep" and labels.grep_scope(tool) or path,
                        pattern = type(pattern) == "string" and pattern:gsub("[\r\n\t]+", " ") or nil,
                        read_range = part.name == "read" and labels.read_range(tool) or nil,
                        patch_stats = patch and labels.patch_stats(tool) or nil,
                    }
                end
            end
            i = j + 1
        end
    end
    return groups
end

return M
