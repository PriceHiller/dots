-- From the Neovim config root: nvim --headless -u NONE -i NONE -n -l tests/opencode_session_diff.lua
vim.opt.rtp:prepend(vim.fn.getcwd())
vim.opt.rtp:prepend(vim.fn.stdpath("data") .. "/lazy/opencode.nvim")
vim.o.columns = 150
local api = vim.api
local Promise = require("opencode.promise")
local operations = require("opencode.protocols.v2.operations")
local patch = require("opencode.session_patch")
local ui = require("opencode.ui.session_diff")
local transport = require("opencode.transport")
require("opencode.config").setup({})
require("plugin.opencode_session_diff")

---@param path string
---@param text string
---@param line? integer
---@return OpencodeV2FileDiff
local function edit(path, text, line)
    return {
        file = path,
        status = "modified",
        additions = 1,
        deletions = 1,
        patch = ("--- a\n+++ b\n@@ -%d,1 +%d,1 @@\n-old\n+%s\n"):format(line or 1, line or 1, text),
    }
end

---@param ... OpencodeV2FileDiff
---@return table
local function assistant(...)
    return {
        type = "assistant",
        content = {
            { type = "tool", name = "patch", state = { status = "completed", metadata = { files = { ... } } } },
        },
    }
end

local idle = { type = "idle" }
local failed = assistant(edit("../failed", "failed"))
failed.content[1].state.status = "error"
local invalid = edit("../invalid", "bad counts")
invalid.additions = 1.5
local messages = {
    { type = "user", id = "plan" },
    idle,
    { type = "user", id = "build" },
    assistant(edit("../flake.nix", "first", 40), invalid, edit("./reverted", "in scope")),
    { type = "user", id = "steer" },
    failed,
    assistant(edit("/repo/flake.nix", "second"), edit("../nvim-extra/bindings.lua", "toggle")),
    idle,
    { type = "user", id = "later" },
    assistant(edit("../other", "later")),
    idle,
}

-- Use the installed V2 decoder and promise chain. A two-message page splits
-- the steered turn across several requests, including between edits.
---@type OpencodeV2FileDiff[]
local native = {}
local broken, query
function transport.request(_, request)
    assert(request.method == "GET")
    local data, next_page
    if request.path == "/api/session/s/diff" then
        query = request.query
        if broken == "diff" then
            return Promise.wrap({ status = 400, body = "invalid range" })
        end
        data = native
    elseif request.path == "/api/session/s/message" then
        if broken == "history" then
            return Promise.wrap({ status = 503, body = "offline" })
        end
        local i = tonumber(request.query:match("cursor=(%d+)")) or #messages
        data = { messages[i], messages[i - 1] }
        next_page = i > 2 and tostring(i - 2) or nil
    else
        assert(request.path == "/api/session/s")
        data = { location = { directory = "/repo/nvim" } }
    end
    return Promise.wrap({ status = 200, body = vim.json.encode({ data = data, cursor = { next = next_page } }) })
end

---@param from? string
---@param to? string
---@return OpencodeV2FileDiff[]
local function diff(from, to)
    return operations.diff_session({}, "s", from, to):wait()
end

---@param text string
local function preview(text)
    for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
        local buf = api.nvim_win_get_buf(win)
        if vim.bo[buf].filetype == "diff.opencode_diff_preview" then
            local body = table.concat(api.nvim_buf_get_lines(buf, 0, -1, false), "\n")
            assert(body:find(text, 1, true), body)
            return
        end
    end
    error("Missing unified preview for " .. text)
end

assert(#diff("plan") == 0)
local latest = diff()
assert(#latest == 1 and latest[1].file == "/repo/other")
assert(query:find("from=later", 1, true))
local files = diff("steer")
assert(#files == 2 and files[1].file == "/repo/flake.nix" and files[2].file == "/repo/nvim-extra/bindings.lua")
assert(files[1].patch:find("%+first.*%+second") and files[1].additions == 2 and files[1].deletions == 2)
assert(#patch.line_map(files[1].patch) == 0, "ambiguous comment anchors across multiple revisions")
assert(patch.line_map(files[2].patch)[6].new == 1, "lost line numbers on single recorded patch")
assert(vim.deep_equal(diff("plan", "build"), files))
assert(query:find("from=plan", 1, true) and query:find("to=build", 1, true))
assert(#diff("build", "later") == 3)

local session = { id = "s" }
ui.open(files, session)
preview("+first")
ui.select(1)
preview("+toggle")
ui.close()

-- A complete native diff wins. A recorded hunk beginning at line one
-- still lacks trailing context and must open in unified mode.
native = { edit("../flake.nix", "native") }
local mixed = diff("build")
assert(#mixed == 2 and vim.deep_equal(mixed[1], native[1]))
ui.open(mixed, session, { file = files[2].file })
preview("+toggle")
ui.close()
ui.open(mixed, session)
assert(#api.nvim_tabpage_list_wins(0) == 3, "native side-by-side preview lost")
ui.close()

messages = {
    { type = "user", id = "older" },
    assistant(edit("../old", "older")),
    { type = "user", id = "newer" },
    assistant(edit("../new", "newer")),
}
native = {}
local old = diff("older")
assert(#old == 1 and old[1].file == "/repo/old")
assert(#diff() == 1 and diff()[1].file == "/repo/new")
table.insert(messages, 3, { type = "location-switched", previous = { location = { directory = "/other/editor" } } })
assert(diff("older")[1].file == "/other/old")
assert(#diff("older", "newer") == 0, "combined edits from different locations")

broken = "history"
native = { edit("native", "unaffected") }
local warning
vim.notify = function(message)
    warning = message
end
assert(vim.deep_equal(diff(), native) and warning:find("503"))
broken = "diff"
local ok, err = pcall(diff, "newer")
assert(not ok and tostring(err):find("invalid range"), "masked native diff failure")
print("OpenCode session diff checks passed")
