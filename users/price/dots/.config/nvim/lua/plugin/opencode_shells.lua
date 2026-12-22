local http = require("opencode.protocols.http")
local Promise = require("opencode.promise")
local state = require("opencode.state")
local util = require("opencode.util")

local M = {}

---@class BackgroundShell
---@field id string
---@field shellID string
---@field command string

---@param err unknown
local function report(err)
    vim.notify("Opencode shell: " .. tostring(err), vim.log.levels.ERROR)
end

---@param server OpencodeV2Connection
---@param directory string
---@param job BackgroundShell
local function watch(server, directory, job)
    local buf = vim.api.nvim_create_buf(false, true)
    vim.bo[buf].bufhidden = "wipe"
    local width = math.floor(vim.o.columns * 0.8)
    local height = math.floor(vim.o.lines * 0.7)
    local win = vim.api.nvim_open_win(buf, true, {
        relative = "editor",
        width = width,
        height = height,
        row = math.floor((vim.o.lines - height) / 2),
        col = math.floor((vim.o.columns - width) / 2),
        style = "minimal",
        border = "rounded",
        title = " " .. job.command:gsub("%s+", " ") .. " ",
    })
    local term = vim.api.nvim_open_term(buf, {})
    vim.keymap.set("n", "q", function()
        vim.api.nvim_win_close(win, true)
    end, { buffer = buf, desc = "Close shell viewer" })

    local can_cancel = true
    vim.keymap.set({ "n", "t" }, "<C-c>", function()
        if not can_cancel then
            return
        end
        can_cancel = false
        local cancel_path = "/api/experimental/job/" .. util.url_encode(job.id) .. "/cancel"
        http.empty_request(server, "Cancel background shell", "POST", cancel_path):catch(function(err)
            can_cancel = true
            report(err)
        end)
    end, { buffer = buf, desc = "Cancel background shell" })

    local path = "/api/shell/" .. util.url_encode(job.shellID)
    local query = { location = { directory = directory }, cursor = 0 }
    local function visible()
        return vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_buf(win) == buf
    end

    Promise.spawn(function()
        while visible() do
            -- Check status first so the last read includes output written just before exit.
            local info = http.json_request(server, "Shell status", "GET", path, { location = query.location }):await()
            if not visible() then
                return
            end
            local running = info.data.status == "running"
            while true do
                local result = http.json_request(server, "Shell output", "GET", path .. "/output", query):await()
                if not visible() then
                    return
                end
                local page = result.data
                -- `truncated` describes captured output, not pagination.
                -- A running process can temporarily withhold a partial UTF-8 sequence.
                if page.cursor <= query.cursor and page.cursor < page.size then
                    if running then
                        break
                    end
                    error("Shell output stopped before the final byte")
                end
                vim.api.nvim_chan_send(term, page.output)
                query.cursor = page.cursor
                if page.cursor >= page.size then
                    break
                end
            end

            if not running then
                can_cancel = false
                local exit = info.data.exit and " " .. info.data.exit or ""
                vim.api.nvim_chan_send(term, "\n[" .. info.data.status .. exit .. "]\n")
                return
            end
            Promise.delay(500):await()
        end
    end):catch(function(err)
        if visible() then
            report(err)
        end
    end)
end

function M.open()
    local server, session = state.opencode_server, state.active_session
    if not session or not server or server.protocol ~= "v2" then
        vim.notify("Open an Opencode V2 session first")
        return
    end
    ---@cast server OpencodeV2Connection
    local directory = util.apply_path_map(session.location and session.location.directory or session.directory)
    local query = { sessionID = session.id, kind = "shell", status = "running" }
    http.json_request(server, "Background shells", "GET", "/api/experimental/job", query)
        :and_then(function(result)
            ---@type BackgroundShell[]
            local jobs = result.data
            if #jobs == 0 then
                vim.notify("No running background shells in this session")
            elseif #jobs == 1 then
                watch(server, directory, jobs[1])
            else
                require("opencode.ui.picker").select(jobs, {
                    prompt = "Opencode background shells",
                    format_item = function(job)
                        return job.command:gsub("%s+", " ")
                    end,
                }, function(job)
                    if job then
                        watch(server, directory, job)
                    end
                end)
            end
        end)
        :catch(report)
end

return M
