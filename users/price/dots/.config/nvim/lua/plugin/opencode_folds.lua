local config = require("opencode.config")
local formatter = require("opencode.ui.formatter.utils")
local output_window = require("opencode.ui.output_window")
local state = require("opencode.state")
local message_formatter = require("opencode.ui.formatter")
local tool_registry = require("opencode.ui.formatter.tool_registry")

local M = {}
local exploration_kind = {
    grep = "search",
    glob = "search",
    read = "read",
    webfetch = "fetch",
}
local exploration_counts = {
    { kind = "search", plural = "searches" },
    { kind = "read", plural = "reads" },
    { kind = "fetch", plural = "fetches" },
}

---@param count integer
---@param singular string
---@param plural string
---@return string
local function count_label(count, singular, plural)
    return ("%d %s"):format(count, count == 1 and singular or plural)
end

---@param part table
---@return string
local function call_label(part)
    local name = part.name
    if not exploration_kind[name] and name ~= "skill" then
        return name
    end

    local _, label, detail = tool_registry.summary(name)(part)
    label = name == "webfetch" and "WebFetch" or label:gsub("^%l", string.upper)
    if detail and detail ~= "" then
        detail = detail:gsub("[\r\n]+", " ")
        label = label .. " " .. (name == "skill" and ("%q"):format(detail) or detail)
    end
    local matches = name == "grep" and part.search and part.search.count
    if type(matches) == "number" then
        label = label .. " (" .. count_label(matches, "match", "matches") .. ")"
    end
    return label
end

---@class OpencodeToolFold
---@field id string
---@field from integer
---@field to integer
---@field label string
---@field default_open boolean

---@type table<integer, {win: integer, groups: OpencodeToolFold[], labels: table<string, string>}>
local layouts = {}

-- Keep the rendered tool content, but discard its internal folds before the
-- renderer sees them. Non-tool folds (such as reasoning) are unaffected.
local format_tool = message_formatter.format_tool
---@param output Output
---@param part table
---@param context? FormatterContext
---@param message? table
function message_formatter.format_tool(output, part, context, message)
    local previous = #output.fold_ranges
    format_tool(output, part, context, message)
    for i = #output.fold_ranges, previous + 1, -1 do
        output.fold_ranges[i] = nil
    end
end

---@param buf integer
---@param open_tools table<string, boolean>
---@return OpencodeToolFold[]
local function collect_groups(buf, open_tools)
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
        if not formatter.should_fold_tool(first.name) then
            i = i + 1
        else
            local j = i
            local complete = first.complete
            local batch_open = first.default_open
            local reads = first.name == "read" and 1 or 0
            while parts[j + 1] do
                local next_part = parts[j + 1]
                if
                    next_part.from ~= parts[j].to + 1
                    or next_part.message ~= first.message
                    or not formatter.should_fold_tool(next_part.name)
                then
                    break
                end
                j = j + 1
                complete = complete and next_part.complete
                batch_open = batch_open or next_part.default_open
                reads = reads + (next_part.name == "read" and 1 or 0)
            end

            if complete then
                if j > i then
                    local counts = {}
                    local other = j - i + 1 - reads
                    if reads > 0 then
                        counts[#counts + 1] = count_label(reads, "read", "reads")
                    end
                    if other > 0 then
                        counts[#counts + 1] = count_label(other, "tool", "tools")
                    end
                    groups[#groups + 1] = {
                        id = "batch:" .. first.id,
                        from = first.from,
                        to = parts[j].to,
                        label = table.concat(counts, ", "),
                        default_open = batch_open,
                    }
                end
                local k = i
                while k <= j do
                    local start = k
                    local tool = parts[k]
                    local explored = exploration_kind[tool.name]
                    local run_open = tool.default_open
                    -- Skills have their own named rows, even when consecutive.
                    while k < j and tool.name ~= "skill" do
                        local name = parts[k + 1].name
                        if name ~= tool.name and not (explored and exploration_kind[name]) then
                            break
                        end
                        k = k + 1
                        run_open = run_open or parts[k].default_open
                    end
                    if k > start then
                        local to = parts[k].to
                        -- A formatted tool ends in a blank separator. Leave it in
                        -- the parent if the subgroup would have identical bounds.
                        if start == i and k == j and vim.fn.getline(to) == "" then
                            to = to - 1
                        end
                        local label = ("%d × %s"):format(k - start + 1, tool.name)
                        if explored then
                            local totals = {}
                            for call = start, k do
                                local kind = exploration_kind[parts[call].name]
                                totals[kind] = (totals[kind] or 0) + 1
                            end
                            local counts = {}
                            for _, entry in ipairs(exploration_counts) do
                                local count = totals[entry.kind]
                                if count then
                                    counts[#counts + 1] = count_label(count, entry.kind, entry.plural)
                                end
                            end
                            label = "Explored: " .. table.concat(counts, ", ")
                        end
                        groups[#groups + 1] = {
                            id = "run:" .. tool.id,
                            from = tool.from,
                            to = to,
                            label = label,
                            default_open = run_open,
                        }
                    end
                    for call = start, k do
                        local part = parts[call]
                        local to = part.to
                        -- Don't create a fold just to hide a trailing separator.
                        if vim.fn.getline(to) == "" then
                            to = to - 1
                        end
                        if to > part.from then
                            groups[#groups + 1] = {
                                id = "call:" .. part.id,
                                from = part.from,
                                to = to,
                                label = call_label(part.part),
                                default_open = part.default_open,
                            }
                        end
                    end
                    k = k + 1
                end
            end
            i = j + 1
        end
    end
    return groups
end

---@param from integer
---@param to integer
---@return string
local function bounds_key(from, to)
    return ("%d:%d"):format(from, to)
end

---@param groups OpencodeToolFold[]
---@param native {from: integer, to: integer}[]
---@return boolean
local function folds_match(groups, native)
    local changes = {}
    for _, ranges in ipairs({ groups, native }) do
        for _, range in ipairs(ranges) do
            changes[range.from] = (changes[range.from] or 0) + 1
            changes[range.to + 1] = (changes[range.to + 1] or 0) - 1
        end
    end
    local boundaries = vim.tbl_keys(changes)
    table.sort(boundaries)
    local depth = 0
    for _, line in ipairs(boundaries) do
        if vim.fn.foldlevel(line - 1) ~= depth then
            return false
        end
        depth = depth + changes[line]
    end
    return true
end

---@param buf integer
---@param win integer
---@param open_by_default? string[]
function M.apply(buf, win, open_by_default)
    if vim.wo.foldmethod ~= "manual" then
        return
    end

    local previous = layouts[buf]
    ---@type table<string, boolean>
    local open_tools = {}
    for _, name in ipairs(open_by_default or {}) do
        open_tools[name] = true
    end
    local groups = config.ui.output.tools.use_folds and collect_groups(buf, open_tools) or {}
    if #groups == 0 and not previous then
        return
    end

    local native = state.ui.get_output_folds().ranges
    local previous_present = previous and previous.win == win and folds_match(previous.groups, native)
    if previous_present and vim.deep_equal(groups, previous.groups) then
        return
    end

    local view = vim.fn.winsaveview()
    ---@type table<string, boolean>
    local was_open = {}
    if previous_present then
        -- Visit parents first so a closed batch doesn't hide the state of its children.
        for _, group in ipairs(previous.groups) do
            if vim.fn.foldclosed(group.from) == group.from and vim.fn.foldclosedend(group.from) == group.to then
                was_open[group.id] = false
                vim.cmd.foldopen({ range = { group.from } })
            else
                was_open[group.id] = true
            end
        end
    end
    -- Restore other native folds, then add tool folds inside-out.
    output_window.set_folds(native, true)
    local labels = {}
    for i = #groups, 1, -1 do
        local group = groups[i]
        vim.cmd.fold({ range = { group.from, group.to } })
        -- Restore children before adding their parent, which may stay closed.
        local open = was_open[group.id]
        if open == nil then
            open = group.default_open
        end
        if open and vim.fn.foldclosedend(group.from) == group.to then
            vim.cmd.foldopen({ range = { group.from } })
        end
        labels[bounds_key(group.from, group.to)] = "+ " .. group.label
    end
    vim.wo.foldcolumn = #groups > 0 and "auto:3" or "1"
    layouts[buf] = #groups > 0 and { win = win, groups = groups, labels = labels } or nil
    vim.fn.winrestview(view)
end

_G.opencode_fold_text = function()
    local layout = layouts[vim.api.nvim_get_current_buf()]
    local label = layout and layout.labels[bounds_key(vim.v.foldstart, vim.v.foldend)]
    return label or output_window.fold_text()
end

-- The plugin overlays foldtext to mask Markdown virtual text on closed rows.
-- Keep that behavior, but let foldtext provide the group labels as well.
local visible = {}
vim.api.nvim_set_decoration_provider(output_window.fold_namespace, {
    on_win = function(_, win, buf, top, bottom)
        local windows = state.windows
        if not windows or windows.output_win ~= win or windows.output_buf ~= buf then
            return false
        end
        visible = vim.api.nvim_win_call(win, function()
            local summaries = {}
            local line = top + 1
            local last = math.min(bottom + 1, vim.api.nvim_buf_line_count(buf))
            while line <= last do
                local from = vim.fn.foldclosed(line)
                if from == -1 then
                    line = line + 1
                else
                    summaries[from - 1] = vim.fn.foldtextresult(from)
                    line = vim.fn.foldclosedend(line) + 1
                end
            end
            return summaries
        end)
        return true
    end,
    on_line = function(_, _, buf, row)
        if visible[row] then
            vim.api.nvim_buf_set_extmark(buf, output_window.fold_namespace, row, 0, {
                ephemeral = true,
                virt_text = { { visible[row], "Folded" } },
                virt_text_win_col = 0,
                priority = 65535,
            })
        end
    end,
})

vim.api.nvim_create_autocmd("BufWipeout", {
    callback = function(ev)
        layouts[ev.buf] = nil
    end,
})

return M
