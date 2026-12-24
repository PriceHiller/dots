-- From the Neovim config root: nvim --headless -u NONE -i NONE -n -l tests/opencode_todos.lua
vim.opt.rtp:prepend(vim.fn.getcwd())
vim.opt.rtp:prepend(vim.fn.stdpath("data") .. "/lazy/opencode.nvim")
local api = vim.api
local state = require("opencode.state")
local formatter = require("opencode.ui.formatter")
local v2 = require("opencode.protocols.v2.observation")
local events = require("opencode.protocols.v2.observation.events")
local folds = require("plugin.opencode_folds")
folds.setup({})

local items = {
    { status = "completed", content = "Inspect" },
    { status = "in_progress", content = "Write\n日本語" },
    { status = "pending", content = "Test" },
    { status = "cancelled", content = "Deploy" },
}
-- Keep snapshots local and use opencode.nvim's real subscriptions and event routing.
local server = { protocol = "v2", observations = {}, _observation_stream = { handle = {} } }
function server:is_ready()
    return true
end
---@param ref { id: string }
function server:observe(ref)
    return self.observations[ref.id]
end
local session = { id = "session" }
local observation = v2.new(server, session)
server.observations.session = observation
observation._runtime.local_resource = function()
    return true
end
state.store.set_raw("opencode_server", server)
state.store.set_raw("active_session", session)
local release = observation:watch({ "messages", "session" }, function() end)
local snapshot = {
    {
        type = "assistant",
        id = "message",
        agent = "build",
        model = { providerID = "provider", id = "model" },
        time = { created = 200 },
        content = {
            {
                type = "tool",
                id = "first",
                name = "todowrite",
                time = { created = 201 },
                state = { status = "completed", input = { todos = items }, content = {} },
            },
        },
    },
}
v2.ingest_snapshot(observation, vim.deepcopy(snapshot))
local observed = observation:read()
local message = assert(observed.entries_by_id.message)
local part = message.content[1]
local lines = formatter.format_part(part, message, true).lines
local text = table.concat(lines, "\n")
for _, expected in ipairs({ "1/4 done", "[x] Inspect", "[-] Write 日本語", "[ ] Test", "Cancelled: Deploy" }) do
    assert(text:find(expected, 1, true), text)
end

-- A TODO between other tools stays visible even with all folds closed.
local buf, win = api.nvim_get_current_buf(), api.nvim_get_current_win()
rawset(state, "windows", { output_buf = buf, output_win = win })
local ctx = require("opencode.ui.renderer.ctx").current()
local shell = { kind = "tool", name = "shell", state = "completed", command = "ls" }
ctx.formatted_parts = {}
local output = {}
for i, tool in ipairs({ shell, part, shell }) do
    local start = #output
    vim.list_extend(output, tool == part and lines or { "shell", "result", "" })
    ctx.formatted_parts[i] = { message_id = "message", part = tool, line_start = start, line_end = #output - 1 }
end
ctx.render_state.get_part = function(_, id)
    return ctx.formatted_parts[id]
end
api.nvim_buf_set_lines(buf, 0, -1, false, output)
vim.wo.foldmethod = "manual"
vim.wo.foldtext = "v:lua.opencode_fold_text()"
vim.wo.foldminlines = 0
folds.apply(buf, win)
assert(vim.fn.foldclosed(4) == 4)
assert(vim.fn.foldtextresult(4) == "TODOs 1/4 done, 1 cancelled: Write 日本語", vim.fn.foldtextresult(4))

local todos = require("plugin.opencode_todos")
todos.open()
local floating = api.nvim_get_current_buf()
assert(floating ~= buf and not vim.bo[floating].modifiable)

-- Wait until all callbacks scheduled by the event have run, even when the
-- expected result is that the previous list stays on screen.
local function flush()
    local done = false
    vim.schedule(function()
        done = true
    end)
    assert(vim.wait(500, function()
        return done
    end))
end

---@param expected string
local function shown(expected)
    flush()
    local actual = table.concat(api.nvim_buf_get_lines(floating, 0, -1, false), "\n")
    assert(actual:find(expected, 1, true), actual)
end
shown("[-] Write 日本語")

---@param id string
---@param event string
---@param tasks? table[]
local function send(id, event, tasks)
    events.route(server, {
        type = "session.tool." .. event,
        created = 300,
        data = {
            sessionID = "session",
            assistantMessageID = "message",
            id = id,
            name = "todowrite",
            input = { todos = tasks },
            content = {},
        },
    })
end
send("failed", "input.started")
send("failed", "called", {})
send("failed", "failed")
send("next", "input.started")
send("next", "called", { { status = "pending", content = "Publish" } })
shown("[-] Write 日本語")
send("next", "success")
shown("[ ] Publish")
assert(not table.concat(api.nvim_buf_get_lines(floating, 0, -1, false)):find("Inspect"))
events.route(server, {
    type = "session.revert.staged",
    created = 301,
    data = { sessionID = "session", revert = { messageID = "message" } },
})
shown("No TODOs")
events.route(server, {
    type = "session.revert.staged",
    created = 302,
    data = { sessionID = "session", revert = { messageID = "older-page" } },
})
shown("Load older history")
events.route(server, { type = "session.revert.cleared", created = 302, data = { sessionID = "session" } })
shown("[ ] Publish")
vim.cmd("normal q")

-- Replace the fold fixture with the plugin's real sidebar and prompt.
rawset(state, "windows", nil)
vim.o.lines = 48
vim.o.columns = 160
vim.o.laststatus = 3
for _, plugin in ipairs({ "nvim-ufo", "promise-async" }) do
    vim.opt.rtp:prepend(vim.fn.stdpath("data") .. "/lazy/" .. plugin)
end
local ui = require("opencode.ui.ui")
local input = require("opencode.ui.input_window")
local panel = require("plugin.opencode_todo_panel")
panel.setup()
local windows = ui.create_windows()
state.ui.set_windows(windows)
local prompt = assert(windows.input_win)
local prompt_height = api.nvim_win_get_height(prompt)

---@return integer?
local function pinned()
    -- Store notifications and window changes each schedule a redraw.
    flush()
    flush()
    vim.cmd("redraw")
    local found
    for _, w in ipairs(api.nvim_list_wins()) do
        if vim.bo[api.nvim_win_get_buf(w)].filetype == "opencode_todos" then
            assert(not found, "duplicate TODO panels")
            found = w
        end
    end
    return found
end

---@param w integer
---@return string
local function contents(w)
    return table.concat(api.nvim_buf_get_lines(api.nvim_win_get_buf(w), 0, -1, false), "\n")
end

---@param w integer
---@return string
local function summary(w)
    return api.nvim_win_call(w, function()
        assert(vim.fn.foldclosedend(1) == api.nvim_buf_line_count(0), "expected one closed checklist fold")
        return vim.fn.foldtextresult(1)
    end)
end

---@param w integer
---@return string
local function rendered_fold(w)
    local pos = api.nvim_win_get_position(w)
    local cells = {}
    for col = pos[2] + 1, pos[2] + api.nvim_win_get_width(w) do
        cells[#cells + 1] = vim.fn.screenstring(pos[1] + 1, col)
    end
    return table.concat(cells)
end

---@param id string
---@param tasks table[]
local function update(id, tasks)
    send(id, "input.started")
    send(id, "called", tasks)
    send(id, "success")
end

local pin = assert(pinned())
assert(contents(pin):find("Publish"))
assert(not vim.bo[api.nvim_win_get_buf(pin)].modifiable)
assert(api.nvim_win_get_config(pin).focusable)
assert(api.nvim_get_current_win() == prompt)
assert(api.nvim_win_get_height(prompt) == prompt_height, "pin shrank the prompt")
assert(api.nvim_win_get_position(windows.output_win)[1] < api.nvim_win_get_position(pin)[1])
assert(api.nvim_win_get_position(pin)[1] < api.nvim_win_get_position(prompt)[1])
assert(api.nvim_win_get_position(windows.footer_win)[1] < api.nvim_win_get_position(pin)[1])

update("live", items)
assert(pinned() == pin and contents(pin):find("Write 日本語"))
assert(not contents(pin):find("Publish"))
assert(api.nvim_win_get_height(pin) == 5, "expected a heading and four tasks")
panel.toggle()
assert(pinned() == pin and api.nvim_win_get_height(pin) == 1)
-- UFO may lazy-load after the TODO panel is already visible.
require("ufo").setup(require("plugins.configs.nvim-ufo")[1].opts())
assert(pinned() == pin)
local folded = summary(pin)
assert(folded:find("1/4 done, 1 cancelled: Write 日本語", 1, true), "unexpected TODO fold text: " .. folded)
local row = rendered_fold(pin)
assert(row:find("TODOs 1/4 done, 1 cancelled: Write", 1, true), "unexpected rendered TODO fold: " .. row)
-- foldtextresult strips highlights, so compare the rendered title and count.
local pos = api.nvim_win_get_position(pin)
local title_width = vim.fn.strdisplaywidth(assert(folded:match("^(.-)1/4")))
assert(
    vim.fn.screenattr(pos[1] + 1, pos[2] + title_width - 1) ~= vim.fn.screenattr(pos[1] + 1, pos[2] + title_width + 1),
    "folded TODO title and progress lost their distinct highlights"
)
assert(api.nvim_win_get_height(prompt) == prompt_height, "collapsing enlarged the prompt")

---@type {status: string, content: string}[]
local long = {}
for i = 1, 10 do
    long[i] = { status = "completed", content = "Finished " .. i }
end
long[11] = { status = "in_progress", content = "Verify " .. ("the changes "):rep(6) }
for i = 12, 16 do
    long[i] = { status = "pending", content = "Next " .. i }
end
api.nvim_set_current_win(win)
update("long", long)
assert(pinned() == pin and api.nvim_win_get_height(pin) == 1 and summary(pin):find("Verify"))
assert(rendered_fold(pin):find("TODOs 10/16 done: Verify", 1, true), "collapsed TODO summary did not update")
assert(api.nvim_get_current_win() == win, "update stole editor focus")
panel.toggle()
assert(pinned() == pin and api.nvim_win_get_height(pin) == 6)
assert(api.nvim_get_current_win() == win and api.nvim_win_get_cursor(pin)[1] == 11)
local info = vim.fn.getwininfo(pin)[1]
assert(info.topline <= 11 and info.botline >= 11, "active task scrolled out of view")

-- Enter the panel from the prompt and fold from any task in the list.
api.nvim_set_current_win(prompt)
vim.cmd("wincmd k")
assert(api.nvim_get_current_win() == pin)
---@param keys string
local function fold(keys)
    api.nvim_feedkeys(vim.keycode(keys), "mx", false)
    assert(pinned() == pin and api.nvim_get_current_win() == pin, "fold changed window focus")
end
api.nvim_win_set_cursor(pin, { 3, 0 })
fold("<Tab>")
assert(api.nvim_win_get_height(pin) == 1 and summary(pin):find("Verify"))
fold("za")
assert(vim.fn.foldclosed(1) == -1 and api.nvim_win_get_cursor(pin)[1] == 11)
assert(api.nvim_win_get_height(pin) == 6)
fold("zc")
assert(api.nvim_win_get_height(pin) == 1 and summary(pin):find("10/16 done"))
fold("zo")
assert(api.nvim_win_get_cursor(pin)[1] == 11)
local finished = vim.deepcopy(long)
for i = 11, 16 do
    finished[i] = { status = "completed", content = "Verified " .. i }
end
update("completed-long", finished)
assert(pinned() == pin and summary(pin):find("16/16 done"))
fold("<Tab>")
assert(vim.fn.foldclosed(1) == -1 and api.nvim_win_get_cursor(pin)[1] == 16)
assert(vim.fn.line("w$") == 16, "last completed task is off screen")
fold("zM")
assert(api.nvim_win_get_height(pin) == 1 and summary(pin):find("16/16 done"))
fold("zR")
assert(api.nvim_win_get_height(pin) == 6 and api.nvim_win_get_cursor(pin)[1] == 16)
api.nvim_set_current_win(win)

input._hide()
assert(pinned() == pin and api.nvim_win_get_height(pin) == 6)
input._show()
assert(pinned() == pin and api.nvim_win_get_position(pin)[1] < api.nvim_win_get_position(windows.input_win)[1])
assert(api.nvim_win_get_height(windows.input_win) == prompt_height)
assert(api.nvim_get_current_win() == windows.input_win)

-- Reflow the same list after a width change. A large prompt can also force
-- a temporary collapse; clearing it should restore both original heights.
update("wrapped", { { status = "in_progress", content = ("testing "):rep(10) } })
assert(pinned() == pin and api.nvim_win_get_height(pin) == 3)
local width = api.nvim_win_get_width(windows.output_win)
api.nvim_win_set_config(windows.output_win, { width = 31 })
api.nvim_exec_autocmds("WinResized", {})
assert(pinned() == pin and api.nvim_win_get_height(pin) == 5)
api.nvim_win_set_config(windows.input_win, { height = 36 })
api.nvim_exec_autocmds("WinResized", {})
assert(pinned() == pin and api.nvim_win_get_height(pin) == 1)
api.nvim_win_set_config(windows.input_win, { height = prompt_height })
api.nvim_win_set_config(windows.output_win, { width = width })
api.nvim_exec_autocmds("WinResized", {})
assert(pinned() == pin and api.nvim_win_get_height(pin) == 3)
assert(api.nvim_win_get_height(windows.input_win) == prompt_height)

update("finished", { { status = "completed", content = "All done" } })
assert(pinned() == pin and api.nvim_win_get_height(pin) == 1 and summary(pin):find("1/1 done"))
panel.toggle()
assert(pinned() == pin and contents(pin):find("All done"))
update("new-plan", items)
assert(pinned() == pin and api.nvim_win_get_height(pin) == 5)
update("finished-again", { { status = "completed", content = "Done again" } })
assert(pinned() == pin and api.nvim_win_get_height(pin) == 1, "manual expansion leaked into the next plan")
update("resume", items)
assert(pinned() == pin and api.nvim_win_get_height(pin) == 5)
panel.toggle()
assert(pinned() == pin and api.nvim_win_get_height(pin) == 1)
local other = { id = "other" }
local second = v2.new(server, other)
server.observations.other = second
second._runtime.local_resource = observation._runtime.local_resource
local release_other = second:watch({ "messages", "session" }, function() end)
v2.ingest_snapshot(second, snapshot)
state.store.set("active_session", other)
assert(api.nvim_win_get_height(assert(pinned())) == 5, "compact preference leaked to another session")
update("inactive", { { status = "in_progress", content = "Changed while away" } })
assert(contents(assert(pinned())):find("Write 日本語"), "inactive session replaced the pinned list")
state.store.set("active_session", nil)
assert(not pinned(), "previous session's TODOs stayed pinned")
release_other()
assert(not server.observations.other, "inactive session retained a subscription")
state.store.set("active_session", session)
pin = assert(pinned())
assert(api.nvim_win_get_height(pin) == 1 and summary(pin):find("Changed while away"))
ui.hide_visible_windows(windows, true)
assert(not pinned(), "panel remained after hiding OpenCode")
assert(ui.restore_hidden_windows())
pin = assert(pinned())
assert(contents(pin):find("Changed while away"))
todos.open()
floating = api.nvim_get_current_buf()
send("clear", "input.started")
send("clear", "called", {})
send("clear", "success")
shown("cleared")
assert(not pinned(), "clearing the list left a stale panel")
vim.cmd("normal q")
assert(not api.nvim_buf_is_valid(floating))
ui.teardown_visible_windows(state.windows)
flush()
todos.open()
floating = api.nvim_get_current_buf()
shown("cleared")
state.store.set("active_session", { id = "another" })
flush()
assert(not api.nvim_buf_is_valid(floating), "previous session's TODOs stayed visible")
state.store.set_raw("active_session", session)
todos.open()
floating = api.nvim_get_current_buf()
observation:_fail_watched("event_stream", "disconnected")
shown("Could not sync")
state.store.set("opencode_server", nil)
flush()
assert(not api.nvim_buf_is_valid(floating), "disconnected server's TODOs stayed visible")
release()
assert(not server.observations.session, "closed float retained a subscription")
print("OpenCode TODO checks passed")
