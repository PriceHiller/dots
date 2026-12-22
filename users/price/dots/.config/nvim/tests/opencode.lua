-- From the Neovim config root: nvim --headless -u NONE -i NONE -n -l tests/opencode.lua
vim.opt.rtp:prepend(vim.fn.getcwd())
vim.opt.rtp:prepend(vim.fn.stdpath("data") .. "/lazy/opencode.nvim")
local api = vim.api
local buf, win = api.nvim_get_current_buf(), api.nvim_get_current_win()
local state = require("opencode.state")
local config = require("opencode.config")
config.setup({ ui = { output = { tools = { use_folds = true } } } })
require("plugin.opencode_permissions")
local folds = require("plugin.opencode_folds")
folds.setup({})
local normalize = require("opencode.protocols.v2.normalize")
local preview = require("plugin.opencode_folds.preview")
local formatter = require("opencode.ui.formatter")
local installed = formatter.format_tool
local render = folds.setup({})
assert(installed == formatter.format_tool, "setup stacked formatter wrappers")

---@param value any
---@param expected any
local function eq(value, expected)
    assert(vim.deep_equal(value, expected), vim.inspect(value) .. " != " .. vim.inspect(expected))
end

-- Feed real formatters both snapshot and live metadata.
local shell = {
    type = "tool",
    id = "one",
    name = "shell",
    executed = true,
    time = { created = 201 },
    state = {
        status = "completed",
        input = { command = "uname -s" },
        content = { { type = "text", text = "Linux" } },
        metadata = { shellReviewAutoApproved = true },
    },
}
local plain = vim.deepcopy(shell)
plain.id = "two"
plain.state.metadata = {}
local message = normalize.mapped_message("session", {
    id = "message",
    type = "assistant",
    agent = "build",
    model = { providerID = "provider", id = "model" },
    time = { created = 200 },
    content = { plain, shell },
})

---@param part table
---@return boolean
local function marked(part)
    local output = formatter.format_part(part, message, true)
    assert(table.concat(output.lines):find("Linux"))
    for row, marks in pairs(output.extmarks) do
        for _, mark in ipairs(marks) do
            if mark.virt_text and vim.deep_equal(mark.virt_text, preview.approval_chunks("[auto approved]")) then
                assert(output.lines[row + 1]:find("uname"))
                return true
            end
        end
    end
    return false
end
eq(marked(message.content[1]), false)
eq(marked(message.content[2]), true)
local live = vim.deepcopy(message.content[1])
normalize.apply_tool_metadata(live, "shell", shell.state.metadata)
eq(marked(live), true)
local permission = normalize.mapped_permission({
    id = "req",
    sessionID = "session",
    action = "shell",
    resources = { "git status --short" },
    save = { "git status *" },
})
eq(permission.save, { "git status *" })

-- Exercise real manual folds, supplying just the renderer's part boundaries.
rawset(state, "windows", { output_buf = buf, output_win = win })
local ctx = require("opencode.ui.renderer.ctx").current()
local rows = {}
ctx.formatted_parts = rows
ctx.render_state.get_part = function(_, id)
    return rows[id]
end
vim.wo.foldmethod = "manual"
vim.wo.foldtext = "v:lua.opencode_fold_text()"
vim.wo.foldminlines = 0
vim.o.columns = 120
api.nvim_buf_set_lines(buf, 0, -1, false, vim.fn["repeat"]({ "header", "result", "" }, 6))

---@param index integer
---@param part table
local function row(index, part)
    part.kind = "tool"
    part.state = part.state or "completed"
    rows[index] = {
        part = part,
        message_id = index <= 2 and "pair" or tostring(index),
        line_start = 3 * index - 3,
        line_end = 3 * index - 1,
    }
end
row(1, message.content[2])
row(2, { name = "shell", state = "running", command = "ls" })
row(3, { name = "grep", input = { pattern = "foo" }, search = { count = 100, truncated = true } })
row(4, { name = "kagi_kagi_search_fetch", input = { query = "test query" } })
row(5, { name = "kagi.kagi_extract", input = { url = "https://example.org" } })
local read = {
    name = "read",
    target = { path = "x.lua" },
    result = { { kind = "text", text = "Read file x.lua, lines 2-3\n2: a\n3: b" } },
}
row(6, read)
folds.apply(buf, win)
eq(vim.fn.foldtextresult(1), "shell[auto approved] uname -s")
eq(vim.fn.foldlevel(4), 0)
eq(vim.fn.foldtextresult(7), "Grep foo (100+ matches)")
eq(vim.fn.foldtextresult(10), "kagi.kagi_search_fetch test query")
eq(vim.fn.foldtextresult(13), "kagi.kagi_extract https://example.org")
assert(vim.fn.foldtextresult(16):find("[2-3]", 1, true))
vim.cmd.foldopen({ range = { 1 } })
rows[2].part.state = "completed"
folds.apply(buf, win)
eq(vim.fn.foldclosed(1), -1)
eq(vim.fn.foldclosed(4), 4)
folds.toggle()
eq(vim.fn.foldclosed(4), -1)
folds.toggle()
assert(vim.fn.foldtextresult(1):find("1 auto-approved", 1, true))
eq(vim.fn.foldclosed(7), 7)
vim.cmd.foldopen({ range = { 1 } })
vim.cmd.foldopen({ range = { 4 } })
vim.cmd.foldclose({ range = { 1 } })
read.result[1].text = "Read file x.lua, lines 1-2\n1: `````\n2: "
folds.apply(buf, win)
eq(vim.fn.foldclosedend(1), 6)
vim.cmd.foldopen({ range = { 1 } })
eq(vim.fn.foldclosed(4), -1)
assert(vim.fn.foldtextresult(16):find("[entire file]", 1, true))
local result = formatter.format_part(read, message, true)
assert(table.concat(result.lines, "\n"):find("``````lua\n`````\n\n``````", 1, true))

local group = { label = "shell[auto approved] echo 日本語", tool = "shell", approvals = 1 }
for width = 1, 60 do
    local text = preview.text(group, width)
    assert(vim.fn.strdisplaywidth(text) <= width)
    local chunks = vim.tbl_map(function(chunk)
        return chunk[1]
    end, preview.chunks(group, width))
    eq(table.concat(chunks), text)
end

-- Replacing the diff on an existing part must invalidate cached counts.
local labels = require("plugin.opencode_folds.labels")
local change = { path = "x", diff = "--- x\n+++ x\n@@\n-a\n+b" }
local patch = { name = "patch", state = "completed", changes = { change } }
eq(labels.patch_stats(patch), { added = " +1", removed = " -1" })
change.diff = "@@\n+a\n+b"
eq(labels.patch_stats(patch), { added = " +2", removed = " -0" })

local parser = vim.treesitter.get_string_parser
local attempts = 0
vim.treesitter.get_string_parser = function()
    attempts = attempts + 1
    error("missing parser")
end
preview.chunks({ tool = "shell", label = "shell " .. string.rep("x", 8193) }, 40)
eq(attempts, 0)
local fallback = { tool = "shell", label = "shell uname" }
for _ = 1, 2 do
    local chunks = preview.chunks(fallback, 40)
    eq(chunks[#chunks][1], "uname")
end
assert(attempts <= 1)
vim.treesitter.get_string_parser = parser

local notify, apply = vim.notify_once, folds.apply
local reported
vim.notify_once = function(text)
    reported = text
end
folds.apply = function()
    error("synthetic render failure")
end
render(buf, win)
vim.notify_once, folds.apply = notify, apply
assert(reported:find("synthetic render failure", 1, true))

-- The output endpoint may withhold bytes while running. Once it exits,
-- there can still be multiple pages even with truncated=false.
rawset(state, "opencode_server", { protocol = "v2" })
rawset(state, "active_session", { directory = "/tmp", id = "session" })
local Promise = require("opencode.promise")
local polls, cursors, shown = 0, {}, ""
require("opencode.protocols.http").json_request = function(_, operation, _, _, query)
    local data
    if operation == "Background shells" then
        data = { { command = "example", id = "job", shellID = "sh" } }
    elseif operation == "Shell status" then
        polls = polls + 1
        data = { status = polls == 1 and "running" or "completed", exit = 0 }
    else
        table.insert(cursors, query.cursor)
        assert(#cursors <= 3)
        local cursor = polls == 1 and 0 or query.cursor == 0 and 65536 or 65540
        local output = cursor == 0 and "" or cursor == 65536 and string.rep("x", 65536) or "END!"
        data = { output = output, cursor = cursor, size = 65540, truncated = false }
    end
    return Promise.new():resolve({ data = data })
end
api.nvim_chan_send = function(_, text)
    shown = shown .. text
end
require("plugin.opencode_shells").open()
assert(vim.wait(2000, function()
    return shown:find("completed") ~= nil
end))
eq(cursors, { 0, 0, 65536 })
eq(shown, string.rep("x", 65536) .. "END!\n[completed 0]\n")
print("OpenCode integration checks passed")
