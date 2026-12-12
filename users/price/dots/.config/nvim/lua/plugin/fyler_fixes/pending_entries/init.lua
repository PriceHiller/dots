---@param line string
---@return integer|nil
local function entry_id(line)
    return tonumber(line:match("^%s*[^%s/]*%s*/(%d+) "))
end

-- Anchor each run of new lines to the next existing entry. Anchoring to
-- the previous directory would put a new sibling before its children.
---@param finder fyler.Finder
local function snapshot(finder)
    local buf = finder.buf_id
    local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    local store = require("fyler.state").store
    local before, pending = {}, {}
    local parents = {}
    for _, line in ipairs(lines) do
        local id = entry_id(line)
        local indent = #line:match("^%s*")
        while #parents > 0 and parents[#parents].indent >= indent do
            table.remove(parents)
        end
        if id then
            if #pending > 0 then
                before[id], pending = pending, {}
            end
            local entry = store[id]
            if entry and entry.type == "directory" then
                table.insert(parents, { indent = indent, path = entry.path })
            end
        else
            -- Keep the parent visible: hiding it would change where :write
            -- creates an indented entry.
            for _, parent in ipairs(parents) do
                finder.state:toggle(parent.path, true)
            end
            table.insert(pending, line)
        end
    end

    local win = finder.win_id
    local row = win and vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_cursor(win)[1]
    return { before = before, tail = pending, cursor = row and entry_id(lines[row]) }
end

---@param finder fyler.Finder
local function restore(finder, visible, saved)
    local buf = finder.buf_id
    local offset = 0
    for i, entry in ipairs(visible) do
        local lines = saved.before[entry.id]
        if lines then
            local row = i - 1 + offset
            vim.api.nvim_buf_set_lines(buf, row, row, false, lines)
            offset = offset + #lines
        end
        if entry.id == saved.cursor and finder.win_id and vim.api.nvim_win_is_valid(finder.win_id) then
            vim.api.nvim_win_set_cursor(finder.win_id, { i + offset, 0 })
        end
    end
    if #saved.tail > 0 then
        vim.api.nvim_buf_set_lines(buf, #visible + offset, -1, false, saved.tail)
    end
end

---@param finder fyler.Finder
local function on_refresh(finder, visible)
    -- Fyler has no pre-refresh hook. Wrap just this finder after its first
    -- render; queued refreshes call refresh again when they actually start.
    local cache = finder.cache
    if not cache.rendered_root then
        local refresh = finder.refresh
        finder.refresh = function(self, args)
            if not rawget(self, "_is_refreshing") then
                cache.pending_entries = nil
                local buf = self.buf_id
                if
                    buf
                    and vim.api.nvim_buf_is_loaded(buf)
                    and vim.bo[buf].modified
                    and self.state.pseudo_root_path == cache.rendered_root
                then
                    cache.pending_entries = snapshot(self)
                end
            end
            return refresh(self, args)
        end
    end
    local root = finder.state.pseudo_root_path
    if cache.pending_entries and cache.rendered_root == root then
        restore(finder, visible, cache.pending_entries)
    end
    cache.rendered_root = root
    cache.pending_entries = nil
end

return { name = "pending_entries", hooks = { finder_refresh_post = on_refresh } }
