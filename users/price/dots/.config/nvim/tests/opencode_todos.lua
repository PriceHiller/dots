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
v2.ingest_snapshot(observation, {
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
})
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
send("clear", "input.started")
send("clear", "called", {})
send("clear", "success")
shown("cleared")
vim.cmd("normal q")
assert(not api.nvim_buf_is_valid(floating))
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
