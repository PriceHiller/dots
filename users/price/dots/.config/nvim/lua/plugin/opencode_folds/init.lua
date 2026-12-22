local config = require("opencode.config")
local formatter = require("opencode.ui.formatter.utils")
local output_window = require("opencode.ui.output_window")
local state = require("opencode.state")
local message_formatter = require("opencode.ui.formatter")
local tool_registry = require("opencode.ui.formatter.tool_registry")
local preview = require("plugin.opencode_folds.preview")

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
---@return string label
---@return string? path
local function patch_label(part)
    local changes = part.changes or {}
    local path = changes[1] and changes[1].path
    local suffix = #changes > 1 and (" (+%d more)"):format(#changes - 1) or ""
    if not path or path == "" then
        local _, _, detail = tool_registry.summary("patch")(part)
        path, suffix = detail:match("^(.-)( %(%+%d+ more%))$")
        if not path then
            path = detail ~= "" and detail or (part.input and part.input.filePath)
            suffix = ""
        end
    end
    if type(path) ~= "string" or path == "" then
        return "Patch"
    end
    path = path:gsub("[\r\n\t]+", " ")
    return "Patch " .. path .. suffix, path
end

---@param part table
---@return { added: string, removed: string }?
local function patch_stats(part)
    if part.state ~= "completed" then
        return
    end
    local added, removed = 0, 0
    local function count(diff, in_hunk)
        for line in diff:gmatch("[^\n]+") do
            if line:sub(1, 2) == "@@" then
                in_hunk = true
            elseif in_hunk and line:sub(1, 1) == "+" then
                added = added + 1
            elseif in_hunk and line:sub(1, 1) == "-" then
                removed = removed + 1
            end
        end
    end

    if part.changes and #part.changes > 0 then
        for _, change in ipairs(part.changes) do
            -- Skip unified diff headers, including --- and +++ file names.
            count(change.diff, false)
        end
    else
        local patch = part.input and part.input.patchText
        -- A raw Delete File directive doesn't include the deleted lines.
        if type(patch) == "string" and not patch:find("*** Delete File:", 1, true) then
            count(patch, true)
        end
    end
    if added + removed > 0 then
        return { added = " +" .. added, removed = " -" .. removed }
    end
end

---@param part table
---@return string label
---@return string? path
local function call_label(part)
    local name = part.name
    if name == "patch" or name == "apply_patch" then
        return patch_label(part)
    end
    if name == "shell" then
        if part.shell_review_auto_approved then
            name = preview.approved_shell
        end
        local command = part.command
        return type(command) == "string" and command ~= "" and (name .. " " .. command:gsub("[\r\n\t]+", " ")) or name
    end
    local custom = tool_registry.is_override(name) and tool_registry.resolve(name).summary
    if not exploration_kind[name] and name ~= "skill" and not custom and name ~= "websearch" then
        return name
    end

    local _, label, detail = tool_registry.summary(name)(part)
    if name == "websearch" then
        label = name
    elseif not custom then
        label = name == "webfetch" and "WebFetch" or label:gsub("^%l", string.upper)
    end
    if detail and detail ~= "" then
        detail = detail:gsub("[\r\n\t]+", " ")
        label = label .. " " .. (name == "skill" and ("%q"):format(detail) or detail)
    end
    local matches = name == "grep" and part.search and part.search.count
    if type(matches) == "number" then
        local count = part.search.truncated and ("%d+ matches"):format(matches)
            or count_label(matches, "match", "matches")
        label = label .. " (" .. count .. ")"
    end
    return label, name == "read" and detail or nil
end

---@param part table
---@return string?
local function grep_scope(part)
    local input = part.input or {}
    -- Match the built-in summary: `include` is shown only when `path` is absent.
    for _, key in ipairs({ "path", "include" }) do
        local value = input[key]
        if type(value) == "number" or type(value) == "boolean" then
            return tostring(value)
        end
        if type(value) == "string" and value ~= "" then
            return value:gsub("[\r\n\t]+", " ")
        end
    end
end

---@param part table
---@return string?
local function read_range(part)
    if part.state ~= "completed" then
        return
    end
    local result = formatter.tool_result_text(part)
    -- Plain-text reads report their inclusive range in the first line, but
    -- no file length. A read starting at 1 is partial only if it was clipped.
    local header = result:match("^([^\r\n]*)") or ""
    local from, to = header:match("^Read file .+, lines (%d+)%-(%d+)$")
    if from and to then
        local clipped = result:match("\n%[Output truncated%. Continue reading with offset: %d+%]%s*$")
        if tonumber(from) > 1 or clipped then
            return (" [%s-%s]"):format(from, to)
        end
        return " [entire file]"
    end
    local body = result:match("<type>file</type>%s*<content>(.*)\n</content>%s*$")
        or result:match("^<file>(.*)\n</file>%s*$")
    if not body then
        return
    end

    -- Use the result, not the requested limit: the server can return fewer lines.
    local first, last, total = body:match("\n%(Showing lines (%d+)%-(%d+) of (%d+)%.[^\r\n]*%)%s*$")
    if not first then
        first = body:match("^%s*(%d+)[:|]")
        last = body:match("\n%(End of file %- total (%d+) lines?%)%s*$")
        if last == "0" then
            return " [entire file]"
        end
        total = last
    end
    local start_line, end_line = tonumber(first), tonumber(last)
    if start_line and end_line and start_line > 0 and end_line >= start_line then
        if start_line ~= 1 or end_line ~= tonumber(total) then
            return (" [%d-%d]"):format(start_line, end_line)
        end
        return " [entire file]"
    end
end

---@param totals table<string, integer>
---@param size integer
---@return string label
---@return "explore"|"tools" group_type
local function batch_label(totals, size)
    local other = size
    local counts = {}
    for _, entry in ipairs(exploration_counts) do
        local count = totals[entry.kind]
        if count then
            other = other - count
            counts[#counts + 1] = count_label(count, entry.kind, entry.plural)
        end
    end
    if other == 0 then
        return "Explored: " .. table.concat(counts, ", "), "explore"
    end

    local reads = totals.read or 0
    local tools = count_label(size - reads, "tool", "tools")
    return reads > 0 and (count_label(reads, "read", "reads") .. ", " .. tools) or tools, "tools"
end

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

---@class OpencodeToolFoldLayout
---@field win integer
---@field groups OpencodeToolFold[]
---@field by_bounds table<string, OpencodeToolFold>
---@field last integer
---@field open table<string, boolean>

---@type table<integer, OpencodeToolFoldLayout>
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
        if not first.complete or not formatter.should_fold_tool(first.name) then
            i = i + 1
        else
            local j = i
            local batch_open = first.default_open
            -- Don't remove a completed batch while the next call is streaming.
            while parts[j + 1] do
                local next_part = parts[j + 1]
                if
                    not next_part.complete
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
                    local kind = exploration_kind[parts[k].name]
                    if kind then
                        totals[kind] = (totals[kind] or 0) + 1
                    end
                end
                local label, group_type = batch_label(totals, j - i + 1)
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
                    local label, path = call_label(part.part)
                    local pattern = part.name == "grep" and part.part.input and part.part.input.pattern
                    groups[#groups + 1] = {
                        id = "call:" .. part.id,
                        from = part.from,
                        to = to,
                        label = label,
                        default_open = part.default_open,
                        tool = part.name,
                        approvals = part.part.shell_review_auto_approved and 1 or nil,
                        path = part.name == "grep" and grep_scope(part.part) or path,
                        pattern = type(pattern) == "string" and pattern:gsub("[\r\n\t]+", " ") or nil,
                        read_range = part.name == "read" and read_range(part.part) or nil,
                        patch_stats = (part.name == "patch" or part.name == "apply_patch") and patch_stats(part.part)
                            or nil,
                    }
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
---@return boolean
local function folds_match(groups)
    local changes = {}
    for _, range in ipairs(groups) do
        changes[range.from] = (changes[range.from] or 0) + 1
        changes[range.to + 1] = (changes[range.to + 1] or 0) - 1
    end
    local boundaries = vim.tbl_keys(changes)
    table.sort(boundaries)
    local depth = 0
    for i, line in ipairs(boundaries) do
        depth = depth + changes[line]
        -- Only check tool rows. Native folds elsewhere can change independently.
        if depth > 0 and (vim.fn.foldlevel(line) ~= depth or vim.fn.foldlevel(boundaries[i + 1] - 1) ~= depth) then
            return false
        end
    end
    return true
end

function M.toggle()
    local windows = state.windows
    local layout = windows and layouts[windows.output_buf]
    if not layout or layout.win ~= windows.output_win or not output_window.mounted(windows) then
        return
    end
    vim.api.nvim_win_call(layout.win, function()
        if not folds_match(layout.groups) then
            return
        end
        local expand = vim.iter(layout.groups):any(function(group)
            return vim.fn.foldclosed(group.from) ~= -1
        end)
        local view = vim.fn.winsaveview()
        local last = 0
        for _, group in ipairs(layout.groups) do
            if group.from > last then
                local opts = { range = { group.from, group.to }, bang = true }
                if expand then
                    vim.cmd.foldopen(opts)
                else
                    vim.cmd.foldclose(opts)
                end
                last = group.to
            end
            layout.open[group.id] = expand
        end
        vim.fn.winrestview(view)
    end)
end

---@param layout OpencodeToolFoldLayout
---@param clearing boolean
local function remember_open(layout, clearing)
    local hidden_until = 0
    for _, group in ipairs(layout.groups) do
        if group.from > hidden_until then
            local closed = vim.fn.foldclosed(group.from) == group.from and vim.fn.foldclosedend(group.from) == group.to
            layout.open[group.id] = not closed
            if closed then
                if clearing then
                    -- The tree is about to be cleared, so we can reveal children.
                    vim.cmd.foldopen({ range = { group.from } })
                else
                    hidden_until = group.to
                end
            end
        end
    end
end

---@param win? integer
---@param start_line? integer Zero-based first changed line
local function remember_before_render_change(win, start_line)
    local windows = state.windows
    local buf = windows and windows.output_buf
    local layout = buf and layouts[buf]
    if not win or not layout or layout.win ~= win or (start_line and start_line >= layout.last) then
        return
    end
    if not vim.api.nvim_win_is_valid(win) or vim.api.nvim_win_get_buf(win) ~= buf then
        return
    end
    vim.api.nvim_win_call(win, function()
        if vim.wo.foldmethod == "manual" and vim.wo.foldenable and folds_match(layout.groups) then
            remember_open(layout, start_line == nil)
        end
    end)
end

-- The post-render callback can be too late: rewrites may move/delete manual
-- folds, and rebuilding native (e.g. reasoning) folds clears the whole tree.
local set_lines = output_window.set_lines
function output_window.set_lines(lines, start_line, end_line)
    local windows = state.windows
    remember_before_render_change(windows and windows.output_win, start_line or 0)
    return set_lines(lines, start_line, end_line)
end

local clear_manual_folds = output_window.clear_manual_folds
function output_window.clear_manual_folds(win)
    remember_before_render_change(win)
    return clear_manual_folds(win)
end

---@param buf integer
---@param win integer
---@param open_by_default? string[]
function M.apply(buf, win, open_by_default)
    if vim.wo.foldmethod ~= "manual" then
        return
    end

    local previous = layouts[buf]
    if previous and previous.win ~= win then
        previous = nil
    end
    ---@type table<string, boolean>
    local open_tools = {}
    for _, name in ipairs(open_by_default or {}) do
        open_tools[name] = true
    end
    local groups = config.ui.output.tools.use_folds and collect_groups(buf, open_tools) or {}
    if #groups == 0 and not previous then
        return
    end

    local previous_present = previous and folds_match(previous.groups)
    if previous_present and vim.deep_equal(groups, previous.groups) then
        return
    end

    local view = vim.fn.winsaveview()
    if previous_present and vim.wo.foldenable then
        remember_open(previous, true)
    end
    local was_open = previous and previous.open or {}
    -- Don't re-snapshot the old layout when set_folds clears it below.
    layouts[buf] = nil
    -- Restore other native folds, then add tool folds inside-out.
    output_window.set_folds(state.ui.get_output_folds().ranges, true)
    local by_bounds = {}
    local open_by_id = {}
    local last = 0
    local open_from
    for i = #groups, 1, -1 do
        local group = groups[i]
        vim.cmd.fold({ range = { group.from, group.to } })
        -- Restore children before adding their parent, which may stay closed.
        local open = was_open[group.id]
        if open == nil then
            -- A new batch shouldn't hide a call that was already open.
            open = group.default_open or (open_from ~= nil and open_from <= group.to)
        end
        if open then
            if vim.fn.foldclosedend(group.from) == group.to then
                vim.cmd.foldopen({ range = { group.from } })
            end
            open_from = group.from
        end
        last = math.max(last, group.to)
        by_bounds[bounds_key(group.from, group.to)] = group
        open_by_id[group.id] = open
    end
    vim.wo.foldcolumn = #groups > 0 and "auto:2" or "1"
    layouts[buf] = #groups > 0 and { win = win, groups = groups, by_bounds = by_bounds, last = last, open = open_by_id }
        or nil
    vim.fn.winrestview(view)
end

_G.opencode_fold_text = function()
    local layout = layouts[vim.api.nvim_get_current_buf()]
    local group = layout and layout.by_bounds[bounds_key(vim.v.foldstart, vim.v.foldend)]
    return group and preview.text(group, preview.width(vim.api.nvim_get_current_win())) or output_window.fold_text()
end

-- The plugin overlays foldtext to mask Markdown virtual text on closed rows.
-- Keep that behavior, but let foldtext provide the group labels as well.
---@type table<integer, OpencodeFoldChunks>
local visible = {}
vim.api.nvim_set_decoration_provider(output_window.fold_namespace, {
    on_win = function(_, win, buf, top, bottom)
        local windows = state.windows
        if not windows or windows.output_win ~= win or windows.output_buf ~= buf then
            return false
        end
        visible = vim.api.nvim_win_call(win, function()
            local summaries = {}
            local layout = layouts[buf]
            local width = preview.width(win)
            local fill = vim.opt_local.fillchars:get().fold or "·"
            local line = top + 1
            local last = math.min(bottom + 1, vim.api.nvim_buf_line_count(buf))
            while line <= last do
                local from = vim.fn.foldclosed(line)
                if from == -1 then
                    line = line + 1
                else
                    local to = vim.fn.foldclosedend(line)
                    local group = layout and layout.by_bounds[bounds_key(from, to)]
                    local chunks = group and preview.chunks(group, width)
                        or { { vim.fn.foldtextresult(from), "Folded" } }
                    if group then
                        -- Mask the entire closed row. A shorter parent label alone
                        -- leaves the first tool's Markdown decorations visible after zc.
                        local text = table.concat(vim.tbl_map(function(chunk)
                            return chunk[1]
                        end, chunks))
                        local remaining = width - vim.fn.strdisplaywidth(text)
                        if remaining > 0 then
                            chunks[#chunks + 1] = { fill:rep(remaining), "Folded" }
                        end
                    end
                    summaries[from - 1] = chunks
                    line = to + 1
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
                virt_text = visible[row],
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

---Install tool formatters and return opencode.nvim's post-render callback.
---@param open_by_default? string[] Normalized tool names
---@return fun(buf: integer, win: integer)
function M.setup(open_by_default)
    require("plugin.opencode_folds.formatters").register()
    return function(buf, win)
        vim.api.nvim_win_call(win, function()
            -- Providing this callback replaces opencode.nvim's Markdown hook.
            if vim.fn.exists(":RenderMarkdown") > 0 then
                vim.cmd("RenderMarkdown buf_enable")
            elseif vim.fn.exists(":Markview") > 0 then
                vim.cmd("Markview render " .. buf)
            end
            M.apply(buf, win, open_by_default)
        end)
    end
end

return M
