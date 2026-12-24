local operations = require("opencode.protocols.v2.operations")
local Promise = require("opencode.promise")
local patch = require("opencode.session_patch")
local ui = require("opencode.ui.session_diff")
local util = require("opencode.util")

local label = "Recorded tool patch"
local series = "Recorded tool patches (cumulative counts; line comments unavailable)"
local tools = { patch = true, apply_patch = true, edit = true, write = true }

---@param value unknown
---@return boolean
local function count(value)
    return type(value) == "number" and value >= 0 and value < 2 ^ 31 and value % 1 == 0
end

---@param change table
---@return boolean
local function usable(change)
    return type(change) == "table"
        and type(change.file) == "string"
        and change.file ~= ""
        and type(change.patch) == "string"
        and change.patch ~= ""
        and count(change.additions)
        and count(change.deletions)
        and (change.status == "added" or change.status == "modified" or change.status == "deleted")
end

---@param message table
---@return OpencodeV2FileDiff[]
local function recorded_files(message)
    ---@type OpencodeV2FileDiff[]
    local files = {}
    for _, part in ipairs(type(message.content) == "table" and message.content or {}) do
        local state = type(part) == "table" and part.type == "tool" and tools[part.name] and part.state
        if type(state) == "table" and state.status == "completed" then
            local changes = type(state.metadata) == "table" and state.metadata.files
            for _, change in ipairs(type(changes) == "table" and changes or {}) do
                if usable(change) then
                    files[#files + 1] = change
                end
            end
        end
    end
    return files
end

-- The observation drops idle markers. Read newest-first pages until the start
-- of the requested turn, retaining only boundaries and recorded file changes.
---@param connection OpencodeV2Connection
---@param id string
---@param from string?
---@param to string?
---@return OpencodeV2FileDiff[], string?, string?
local function history(connection, id, from, to)
    ---@type OpencodeV2FileDiff[]
    local files = {}
    ---@type table<string, boolean>
    local seen = {}
    ---@type string?, OpencodeLocation?
    local cursor, location
    -- File offsets double as endpoint markers (zero is a valid offset).
    ---@type integer?, integer?
    local first, last
    local next_user = 0
    local has_idle, done = false, false
    repeat
        local page = operations.list_messages(connection, id, cursor, 100):await()
        for _, message in ipairs(page.data) do
            if message.type == "idle" then
                has_idle = true
                if first then
                    done = true
                    break
                elseif not last then
                    -- Discard turns newer than the requested end.
                    files = {}
                end
            elseif message.type == "user" then
                from = from or message.id
                if message.id == (to or from) then
                    last = next_user
                end
                if message.id == from then
                    first = #files
                end
                next_user = #files
            elseif message.type == "location-switched" then
                -- The native API rejects ranges across locations. Never resolve
                -- older patches against the current location on older servers.
                if last and not first then
                    return {}
                elseif not last then
                    location = message.previous and message.previous.location
                    if not location then
                        return {}
                    end
                end
            elseif message.type == "assistant" then
                local changes = recorded_files(message)
                for i = #changes, 1, -1 do
                    files[#files + 1] = changes[i]
                end
            end
        end
        cursor = page.cursor.next
        if cursor and seen[cursor] then
            error("Repeated OpenCode message cursor")
        end
        if cursor then
            seen[cursor] = true
        end
    until done or not cursor

    if not first or not last then
        return {}, nil, from
    end
    -- Older sessions have no idle markers and use user messages as boundaries.
    if not has_idle then
        files = vim.list_slice(files, last + 1, first)
    end
    if #files == 0 then
        return {}, nil, from
    end
    location = location or operations.get_session(connection, id):await().location
    return vim.iter(files):rev():totable(), location.directory, from
end

---@param directory string
---@param path string
---@return string
local function absolute(directory, path)
    local full = vim.startswith(path, "/") and path or vim.fs.joinpath(directory, path)
    return vim.fs.normalize(full, { expand_env = false })
end

-- Snapshots only cover the session directory. Never resurrect an in-scope
-- edit that a later change cancelled out, or replace a native full-file diff.
---@param native OpencodeV2FileDiff[]
---@param changes OpencodeV2FileDiff[]
---@param directory string
---@param map OpencodeV2PathMap?
---@return OpencodeV2FileDiff[]
local function supplement(native, changes, directory, map)
    local files = vim.list_slice(native)
    local local_dir = map and map(directory) or directory
    ---@type table<string, boolean>
    local covered = {}
    for _, file in ipairs(native) do
        covered[absolute(local_dir, file.file)] = true
    end
    ---@type table<string, OpencodeV2FileDiff>
    local recorded = {}
    ---@type table<string, string[]>
    local patches = {}
    for _, change in ipairs(changes) do
        local path = absolute(directory, change.file)
        local file = map and map(path) or path
        -- The preview uses the resolved path directly as a winbar format.
        if not vim.fs.relpath(directory, path) and not covered[file] and not file:find("[%%\r\n%z]") then
            local entry = recorded[file]
            if not entry then
                entry = { file = file, status = change.status, additions = 0, deletions = 0, patch = "" }
                recorded[file] = entry
                patches[file] = {}
                files[#files + 1] = entry
            elseif change.status == "deleted" then
                entry.status = "deleted"
            elseif entry.status ~= "added" then
                entry.status = "modified"
            end
            entry.additions = entry.additions + change.additions
            entry.deletions = entry.deletions + change.deletions
            table.insert(patches[file], change.patch)
        end
    end
    for file, entry in pairs(recorded) do
        local edits = patches[file]
        local title = #edits == 1 and label or series
        entry.patch = title .. "\n" .. table.concat(edits, "\nNext recorded edit\n")
    end
    return files
end

local diff_session = operations.diff_session
---@param connection OpencodeV2Connection
---@param id string
---@param from? string
---@param to? string
---@param map? OpencodeV2PathMap
---@return Promise<OpencodeV2FileDiff[]>
function operations.diff_session(connection, id, from, to, map)
    return Promise.spawn(function()
        -- Resolve an implicit latest turn once, even if a new prompt arrives
        -- between fetching messages and requesting the snapshot diff.
        local ok, changes, directory, anchor = pcall(history, connection, id, from, to)
        local native = diff_session(connection, id, from or anchor, to, map):await()
        if ok and directory then
            ok, changes = pcall(supplement, native, changes, directory, map)
            if ok then
                return changes
            end
        end
        if not ok then
            vim.notify("Could not load recorded OpenCode patches: " .. tostring(changes), vim.log.levels.WARN)
        end
        return native
    end)
end

-- Each recorded revision has its own line numbers. A shared anchor would
-- attach one review comment to several unrelated rows.
local line_map = patch.line_map
---@param text string
---@return OpencodeSessionPatchLine[]
function patch.line_map(text)
    if vim.startswith(text, series) then
        return {}
    end
    return line_map(text)
end

-- Tool patches omit unchanged lines, even when the first hunk starts at
-- line one. Only native diffs are suitable for full-file reconstruction.
local sides = patch.sides
---@param text string
---@return string[]?, string[]?
function patch.sides(text)
    if vim.startswith(text, label) then
        return nil, nil
    end
    return sides(text)
end

-- open() starts in unified mode but only populates the initial preview via
-- show_sides(). Refresh the selected row instead for a recorded patch.
local open = ui.open
---@param files OpencodeV2FileDiff[]
---@param session {id: string, title?: string}
---@param options? OpencodeSessionDiffOptions
function ui.open(files, session, options)
    local target = options and options.file
    local selected = files[1]
    if target then
        local path = vim.fn.fnamemodify(util.apply_reverse_path_map(target), ":p")
        for _, file in ipairs(files) do
            if vim.fn.fnamemodify(file.file, ":p") == path then
                selected = file
                break
            end
        end
    end
    if not selected or not vim.startswith(selected.patch, label) then
        return open(files, session, options)
    end
    local show_sides = ui.show_sides
    ui.show_sides = function()
        ui.select(0)
    end
    local ok, err = pcall(open, files, session, options)
    ui.show_sides = show_sides
    if not ok then
        error(err, 0)
    end
end
