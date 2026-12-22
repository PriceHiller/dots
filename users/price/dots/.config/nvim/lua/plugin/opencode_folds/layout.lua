local config = require("opencode.config")
local output_window = require("opencode.ui.output_window")
local state = require("opencode.state")
local collect_groups = require("plugin.opencode_folds.groups").collect
local preview = require("plugin.opencode_folds.preview")

local M = {}

---@class OpencodeToolFoldLayout
---@field win integer
---@field groups OpencodeToolFold[]
---@field by_bounds table<string, OpencodeToolFold>
---@field last integer
---@field open table<string, boolean>

---@type table<integer, OpencodeToolFoldLayout>
local layouts = {}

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

function M.fold_text()
    local layout = layouts[vim.api.nvim_get_current_buf()]
    local group = layout and layout.by_bounds[bounds_key(vim.v.foldstart, vim.v.foldend)]
    return group and preview.text(group, preview.width(vim.api.nvim_get_current_win())) or output_window.fold_text()
end

-- The plugin overlays foldtext to mask Markdown virtual text on closed rows.
-- Keep that behavior, but let foldtext provide the group labels as well.
---@type table<integer, OpencodeFoldChunks>
local visible = {}
local provider = {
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
}

function M.install()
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

    _G.opencode_fold_text = M.fold_text
    vim.api.nvim_set_decoration_provider(output_window.fold_namespace, provider)
    vim.api.nvim_create_autocmd("BufWipeout", {
        callback = function(ev)
            layouts[ev.buf] = nil
        end,
    })
end

return M
