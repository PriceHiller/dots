local api = vim.api
local state = require("opencode.state")
local output = require("opencode.ui.output_window")
local icons = require("opencode.ui.icons")
local todos = require("plugin.opencode_todos")
local ns = api.nvim_create_namespace("opencode_todo_panel")
local M = {}

-- Draw the Markdown checkbox glyphs directly so conceal and the cursor line
-- can't change the measured height of the checklist.
local styles = {
    pending = { "󰄱", "RenderMarkdownUnchecked" },
    in_progress = { "󰥔", "RenderMarkdownTodo", "Special" },
    completed = { "󰱒", "RenderMarkdownChecked", "Comment" },
    cancelled = { "Cancelled:", "Comment", "Comment" },
}

---@class OpencodeTodoPanel
---@field win integer
---@field buf integer
---@field output integer
---@field list? OpencodeChecklist
---@field compact? boolean

---@type OpencodeTodoPanel?
local panel
---@type table<string, boolean>
local compact = {}
---@type OpencodeObservation?
local observation
---@type (fun())?
local unwatch

---@param parent integer
---@return OpencodeTodoPanel?
local function open(parent)
    local buf = api.nvim_create_buf(false, true)
    vim.bo[buf].bufhidden = "wipe"
    vim.bo[buf].filetype = "opencode_todos"
    vim.bo[buf].undolevels = -1
    local ok, win = pcall(api.nvim_open_win, buf, false, {
        win = parent,
        split = "below",
        height = 1,
        style = "minimal",
    })
    if not ok then
        api.nvim_buf_delete(buf, { force = true })
        return nil
    end
    local wo = vim.wo[win]
    wo.winfixbuf = true
    wo.winfixwidth = true
    wo.scrolloff = 0
    wo.linebreak = true
    wo.breakindent = true
    wo.breakindentopt = "shift:3"
    -- One fold spans the entire list, including single-task plans.
    wo.foldenable = true
    wo.foldminlines = 0
    wo.foldexpr = "1"
    wo.foldmethod = "expr"
    wo.foldtext = "b:opencode_todo_summary"
    wo.foldcolumn = "0"
    api.nvim_win_call(win, function()
        vim.opt_local.fillchars:append("fold: ")
    end)

    -- Fold commands also need to resize the split and save the preference.
    for _, key in ipairs({ "<Tab>", "za", "zA" }) do
        vim.keymap.set("n", key, M.toggle, { buffer = buf, desc = "Toggle pinned TODOs" })
    end
    for _, key in ipairs({ "zo", "zO", "zr", "zR", "zv" }) do
        vim.keymap.set("n", key, function()
            M.toggle(false)
        end, { buffer = buf, desc = "Expand pinned TODOs" })
    end
    for _, key in ipairs({ "zc", "zC", "zm", "zM" }) do
        vim.keymap.set("n", key, function()
            M.toggle(true)
        end, { buffer = buf, desc = "Collapse pinned TODOs" })
    end
    return { win = win, buf = buf, output = parent }
end

---@param view OpencodeTodoPanel
---@return boolean
local function mounted(view)
    return api.nvim_win_is_valid(view.win) and api.nvim_win_get_buf(view.win) == view.buf
end

local function close()
    local old = panel
    panel = nil
    if not old or not mounted(old) then
        return
    end
    -- If the last editor was closed before OpenCode, leave a usable window.
    local tab = api.nvim_win_get_tabpage(old.win)
    if vim.fn.winlayout(api.nvim_tabpage_get_number(tab))[1] == "leaf" then
        api.nvim_open_win(api.nvim_create_buf(true, false), false, { win = old.win, split = "above" })
    end
    api.nvim_win_close(old.win, true)
end

---@param view OpencodeTodoPanel
---@param list OpencodeChecklist
---@param title string
local function draw(view, list, title)
    local buf = view.buf
    local summary = { { title, "Title" }, { list.progress, "Comment" } }
    if list.active then
        summary[#summary + 1] = { ": " .. list.items[list.active].text, "Special" }
    end
    vim.b[buf].opencode_todo_summary = summary
    ---@type string[]
    local lines = {}
    for i, item in ipairs(list.items) do
        lines[i] = " " .. styles[item.status][1] .. "  " .. item.text
    end
    vim.bo[buf].modifiable = true
    api.nvim_buf_clear_namespace(buf, ns, 0, -1)
    api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    vim.bo[buf].modifiable = false
    for i, item in ipairs(list.items) do
        local glyph, color, text = unpack(styles[item.status])
        local row, col = i - 1, 1 + #glyph
        api.nvim_buf_set_extmark(buf, ns, row, 1, { end_col = col, hl_group = color })
        if text then
            api.nvim_buf_set_extmark(buf, ns, row, col, { end_col = #lines[i], hl_group = text })
        end
    end
    view.list = list
end

---Neovim normally takes space from the unfixed input. Borrow it from
---output instead, and preserve OpenCode's follow/scrollback behaviour.
---@param parent integer
---@param input integer?
---@param adjust fun()
local function resize_output(parent, input, adjust)
    local before = api.nvim_win_get_height(parent)
    local follow = output.is_at_bottom(parent)
    local fixed = vim.wo[parent].winfixheight
    local input_fixed = input ~= nil and vim.wo[input].winfixheight
    vim.wo[parent].winfixheight = false
    if input then
        vim.wo[input].winfixheight = true
    end
    local ok, err = pcall(adjust)
    vim.wo[parent].winfixheight = fixed
    if input then
        vim.wo[input].winfixheight = input_fixed
    end
    if not ok then
        error(err)
    end
    if api.nvim_win_get_height(parent) ~= before then
        -- The footer is a float anchored to the previous output height.
        if input then
            require("opencode.ui.footer").update_window(state.windows)
        end
        if follow then
            require("opencode.ui.renderer").scroll_to_bottom(true)
        end
    end
end

---Center the active task, keeping the last page full near the end.
---@param win integer
---@param list OpencodeChecklist
---@param height integer
local function focus_task(win, list, height)
    local last = #list.items
    local target = list.active or (list.finished and last or 1)
    local remaining = api.nvim_win_text_height(win, { start_row = target - 1 }).all
    local bottom = target == last or remaining <= math.floor(height / 2)
    api.nvim_win_call(win, function()
        api.nvim_win_set_cursor(win, { bottom and last or target, 0 })
        vim.cmd.normal({ bottom and "zb" or "zz", bang = true })
        if bottom and target ~= last then
            api.nvim_win_set_cursor(win, { target, 0 })
        end
    end)
end

local resized = false

---@param parent integer?
---@param input integer?
local function refresh(parent, input)
    if panel and (panel.output ~= parent or not mounted(panel)) then
        close()
    end
    if not parent or not state.ui.is_window_in_current_tab(parent) then
        return
    end
    local available = api.nvim_win_get_height(parent)
    if panel then
        available = available + api.nvim_win_get_height(panel.win) + 1
    end
    local limit = math.min(6, math.floor(available / 5))
    local list = observation and todos.current(observation:read())
    local session = state.active_session
    if not list or not session or limit == 0 then
        if panel then
            resize_output(parent, input, close)
        end
        return
    end

    -- An explicit expansion of a finished plan lasts until work resumes.
    local id = session.id
    if not list.finished and compact[id] == false then
        compact[id] = nil
    end
    local collapsed = limit == 1 or compact[id] == true or (compact[id] == nil and list.finished)
    local changed = not panel or not vim.deep_equal(list, panel.list)
    local redraw = changed or not panel or panel.compact ~= collapsed
    if not redraw and not resized then
        return
    end
    resized = false
    resize_output(parent, input, function()
        panel = panel or open(parent)
        if not panel then
            return
        end
        local win = panel.win
        -- Showing a hidden prompt inserts it immediately below the output.
        if input then
            local row = api.nvim_win_get_position(input)[1]
            if row > api.nvim_win_get_position(parent)[1] and row < api.nvim_win_get_position(win)[1] then
                api.nvim_win_set_config(win, { win = parent, split = "below" })
            end
        end
        local title = " " .. icons.get("plan") .. " TODOs "
        if changed then
            draw(panel, list, title)
        end
        if redraw then
            vim.wo[win].winbar = collapsed and "" or "%#Title#" .. title .. "%#Comment#" .. list.progress
            vim.wo[win].wrap = not collapsed
            vim.wo[win].foldlevel = collapsed and 0 or 1
            panel.compact = collapsed
        end
        local height = collapsed and 1 or math.min(limit, 1 + api.nvim_win_text_height(win, {}).all)
        if api.nvim_win_get_height(win) ~= height then
            -- Shrinking the panel directly can give the freed rows to the
            -- prompt, especially after clearing a long prompt.
            vim.wo[win].winfixheight = false
            api.nvim_win_set_config(parent, { height = available - height - 1 })
        end
        vim.wo[win].winfixheight = true
        if redraw then
            if collapsed then
                api.nvim_win_set_cursor(win, { 1, 0 })
            else
                focus_task(win, list, height)
            end
        end
    end)
end

local pending = false
local function schedule()
    if pending then
        return
    end
    pending = true
    vim.schedule(function()
        pending = false
        local windows = state.windows
        local parent = windows and output.mounted(windows) and windows.output_win or nil
        if parent and api.nvim_win_get_config(parent).relative ~= "" then
            parent = nil
        end
        local active = parent and todos.active_observation()
        if active ~= observation then
            if unwatch then
                unwatch()
            end
            observation = active
            unwatch = active and active:watch({ "messages", "session" }, schedule)
        end
        local input = windows and windows.input_win
        refresh(parent, input and api.nvim_win_is_valid(input) and input or nil)
    end)
end

---@param collapsed? boolean
function M.toggle(collapsed)
    if not panel or not state.active_session then
        vim.notify("No pinned OpenCode TODOs")
        return
    end
    if collapsed == nil then
        collapsed = not panel.compact
    end
    compact[state.active_session.id] = collapsed
    schedule()
end

function M.setup()
    state.store.subscribe({ "windows", "active_session", "opencode_server" }, schedule)
    api.nvim_create_autocmd({ "WinResized", "VimResized", "TabEnter", "WinNew", "WinClosed" }, {
        group = api.nvim_create_augroup("OpencodeTodoPanel", { clear = true }),
        callback = function()
            if state.windows or panel then
                resized = true
                schedule()
            end
        end,
    })
    schedule()
end

return M
