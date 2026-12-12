-- Watch expanded directories like Fyler, but coalesce changes across directories
-- into one refresh from the current root. Include content edits for Git status.
---@class LocalFylerWatch
---@field handles table<string, uv.uv_fs_event_t>
---@field timer uv.uv_timer_t

---@type table<integer, LocalFylerWatch>
local watches = {}

---@param finder fyler.Finder
local function sync(finder)
    local cfg = require("fyler.config").DATA.extensions.watcher
    if not (cfg and cfg.enabled) then
        return
    end
    local buf = finder.buf_id
    local watch = watches[buf]
    if not watch then
        watch = { handles = {}, timer = assert(vim.uv.new_timer()) }
        watches[buf] = watch
    end

    local state = require("fyler.state")
    local wanted = {}
    for key, expanded in pairs(finder.state.meta) do
        local entry = state.store[state.store_path_id[key]]
        if expanded and entry and entry.type == "directory" then
            wanted[entry.path] = true
        end
    end
    for root in pairs(cfg.known_git_roots or {}) do
        wanted[vim.fs.joinpath(root, ".git")] = true
    end

    for path, handle in pairs(watch.handles) do
        if not wanted[path] then
            handle:close()
            watch.handles[path] = nil
        end
    end
    local refresh = vim.schedule_wrap(function()
        if watches[buf] == watch and vim.api.nvim_buf_is_valid(buf) and not vim.bo[buf].modified then
            finder:refresh({ force = true, recursive = true })
        end
    end)
    for path in pairs(wanted) do
        if not watch.handles[path] then
            local git = vim.fs.basename(path) == ".git"
            local handle = assert(vim.uv.new_fs_event())
            local ok = handle:start(path, {}, function(err, name)
                if err or (git and name ~= "index") then
                    return
                end
                watch.timer:start(cfg.debounce_ms or 200, 0, refresh)
            end)
            if ok then
                watch.handles[path] = handle
            else
                handle:close()
            end
        end
    end
end

---@param finder fyler.Finder
local function close(finder)
    local watch = watches[finder.buf_id]
    if watch then
        watches[finder.buf_id] = nil
        watch.timer:close()
        for _, handle in pairs(watch.handles) do
            handle:close()
        end
    end
end

return { name = "watcher", hooks = { finder_refresh_post = sync, finder_close_post = close } }
