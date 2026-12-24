local api = vim.api
local state = require("opencode.state")
local icons = require("opencode.ui.icons")
local utils = require("opencode.ui.formatter.utils")
local builtin = require("opencode.ui.formatter.tool_registry").fallback("todowrite")

local M = {}

-- Match render-markdown's checkbox markers, including its in-progress clock.
local markers = { pending = "[ ]", in_progress = "[-]", completed = "[x]", cancelled = "Cancelled:" }

---@class OpencodeChecklist
---@field progress string
---@field items {status: string, text: string}[]
---@field active? integer
---@field finished boolean

---V2 keeps the full replacement list in the tool input, both live and in history.
---@param part OpencodeFoldTool
---@return OpencodeChecklist? list, string progress
local function checklist(part)
    if part.state ~= "completed" then
        return nil, part.state == "error" and "update failed" or "updating"
    end
    local todos = part.input and part.input.todos
    if type(todos) ~= "table" or not vim.islist(todos) then
        return nil, "unavailable"
    end
    if #todos == 0 then
        return nil, "cleared"
    end

    ---@type OpencodeChecklist
    local list = { items = {}, progress = "", finished = false }
    local done, cancelled = 0, 0
    for i, item in ipairs(todos) do
        if type(item) ~= "table" or type(item.content) ~= "string" or not markers[item.status] then
            return nil, "unavailable"
        end
        list.items[i] = { status = item.status, text = item.content:gsub("[\r\n\t]+", " ") }
        if item.status == "completed" then
            done = done + 1
        elseif item.status == "cancelled" then
            cancelled = cancelled + 1
        elseif item.status == "in_progress" then
            list.active = list.active or i
        end
    end
    local progress = ("%d/%d done"):format(done, #todos)
    if cancelled > 0 then
        progress = progress .. (", %d cancelled"):format(cancelled)
    end
    list.progress = progress
    list.finished = done + cancelled == #todos
    return list, progress
end

---@param list OpencodeChecklist
---@return string[]
local function markdown(list)
    return vim.tbl_map(function(item)
        return "- " .. markers[item.status] .. " " .. item.text
    end, list.items)
end

---@type ToolFormatter
M.formatter = {
    format = function(output, part)
        if part.todos then
            return builtin.format(output, part)
        end
        local list, progress = checklist(part)
        utils.format_action(output, icons.get("plan"), "TODOs", progress, utils.get_duration_text(part))
        local tools = require("opencode.config").ui.output.tools
        if list and (tools.show_output or tools.use_folds) then
            output:add_lines(markdown(list))
        end
    end,
    summary = function(part)
        if part.todos and builtin.summary then
            return builtin.summary(part)
        end
        local list, progress = checklist(part)
        local active = list and list.active and list.items[list.active].text
        return icons.get("plan"), "TODOs", progress .. (active and ": " .. active or "")
    end,
}

---@param observed OpencodeObservationState
---@return OpencodeChecklist? list, string message
function M.current(observed)
    local sync = observed.sync
    if sync.messages.state == "error" or sync.session.state == "error" then
        return nil, "Could not sync session TODOs."
    end
    if sync.messages.state ~= "current" or sync.session.state ~= "current" then
        return nil, "Loading TODOs…"
    end

    local order, revert = observed.entry_order, observed.session.revert
    -- A zero-based revert index is also the number of entries before it.
    local last = revert and vim.fn.index(order, revert.messageID) or #order
    if last == -1 then
        return nil, "Load older history with gg in OpenCode output to see TODOs before the revert."
    end
    for i = last, 1, -1 do
        local entry = observed.entries_by_id[order[i]]
        if entry and entry.kind == "assistant" then
            for j = #entry.content, 1, -1 do
                local part = entry.content[j]
                if part.kind == "tool" and part.name == "todowrite" and part.state == "completed" then
                    local list, progress = checklist(part)
                    return list, "TODOs " .. progress
                end
            end
        end
    end
    return nil, "No TODOs in loaded history."
end

---@return OpencodeObservation?
function M.active_observation()
    local server = state.opencode_server
    if server and server.protocol == "v2" then
        return state.session.active_observation()
    end
end

function M.open()
    local server = state.opencode_server
    local observation = M.active_observation()
    if not observation then
        vim.notify("Open an Opencode V2 session first")
        return
    end
    local buf = api.nvim_create_buf(false, true)
    vim.bo[buf].bufhidden = "wipe"
    vim.bo[buf].filetype = "markdown"
    local width = math.max(1, math.min(90, math.floor(vim.o.columns * 0.8)))
    local col = math.floor((vim.o.columns - width) / 2)
    local win = api.nvim_open_win(buf, true, {
        relative = "editor",
        width = width,
        height = 1,
        row = math.floor(vim.o.lines / 2),
        col = col,
        style = "minimal",
        border = "rounded",
        title = " OpenCode TODOs ",
    })
    vim.wo[win].wrap = true
    vim.wo[win].linebreak = true

    local function close()
        if api.nvim_win_is_valid(win) and api.nvim_win_get_buf(win) == buf then
            api.nvim_win_close(win, true)
        end
    end
    for _, key in ipairs({ "q", "<Esc>", "<leader>ztd" }) do
        vim.keymap.set("n", key, close, { buffer = buf, desc = "Close OpenCode TODOs" })
    end

    ---@type string[]?
    local previous
    local function refresh()
        if not api.nvim_win_is_valid(win) or api.nvim_win_get_buf(win) ~= buf then
            return
        end
        local session = state.active_session
        if state.opencode_server ~= server or not session or session.id ~= observation:read().session.id then
            close()
            return
        end
        local list, message = M.current(observation:read())
        local lines = list and markdown(list) or { message }
        if vim.deep_equal(lines, previous) then
            return
        end
        previous = lines
        vim.bo[buf].modifiable = true
        api.nvim_buf_set_lines(buf, 0, -1, false, lines)
        vim.bo[buf].modifiable = false
        local height = math.min(api.nvim_win_text_height(win, {}).all, math.floor(vim.o.lines * 0.6))
        api.nvim_win_set_config(win, {
            relative = "editor",
            height = height,
            row = math.floor((vim.o.lines - height) / 2),
            col = col,
        })
    end
    local unwatch = observation:watch({ "messages", "session" }, vim.schedule_wrap(refresh))
    state.store.subscribe({ "active_session", "opencode_server" }, refresh)
    api.nvim_create_autocmd("WinLeave", { buffer = buf, once = true, callback = vim.schedule_wrap(close) })
    api.nvim_create_autocmd("BufWipeout", {
        buffer = buf,
        once = true,
        callback = function()
            state.store.unsubscribe("active_session", refresh)
            state.store.unsubscribe("opencode_server", refresh)
            unwatch()
        end,
    })
    refresh()
end

return M
