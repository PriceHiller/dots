local formatter = require("opencode.ui.formatter.utils")
local tool_registry = require("opencode.ui.formatter.tool_registry")
local preview = require("plugin.opencode_folds.preview")

local M = {}

---@class OpencodeFoldTool
---@field name string
---@field state string
---@field input? table
---@field command? string
---@field result? OpencodeV2NormalizedToolResult[]
---@field changes? {path: string, diff: string}[]
---@field search? {count: integer, truncated?: boolean}
---@field shell_review_auto_approved? boolean

M.exploration_kind = {
    grep = "search",
    glob = "search",
    read = "read",
    webfetch = "fetch",
}
local exploration_counts = {
    { kind = "search", plural = "searches" },
    { kind = "read", plural = "reads" },
    { kind = "fetch", plural = "fetches" },
}

---@param count integer
---@param singular string
---@param plural string
---@return string
local function count_label(count, singular, plural)
    return ("%d %s"):format(count, count == 1 and singular or plural)
end

---@param part OpencodeFoldTool
---@return string label
---@return string? path
local function patch_label(part)
    local changes = part.changes or {}
    local path = changes[1] and changes[1].path
    local suffix = #changes > 1 and (" (+%d more)"):format(#changes - 1) or ""
    if not path or path == "" then
        local _, _, detail = tool_registry.summary("patch")(part)
        path, suffix = detail:match("^(.-)( %(%+%d+ more%))$")
        if not path then
            path = detail ~= "" and detail or (part.input and part.input.filePath)
            suffix = ""
        end
    end
    if type(path) ~= "string" or path == "" then
        return "Patch"
    end
    path = path:gsub("[\r\n\t]+", " ")
    return "Patch " .. path .. suffix, path
end

-- The renderer reuses completed parts across redraws. Check the source
-- string too, since later updates can replace content on the same table.
---@type table<table, {text: string, added: integer, removed: integer}>
local diffs = setmetatable({}, { __mode = "k" })

---@param owner table
---@param diff string
---@param in_hunk boolean
---@return integer, integer
local function count_diff(owner, diff, in_hunk)
    local cached = diffs[owner]
    if cached and cached.text == diff then
        return cached.added, cached.removed
    end
    local added, removed = 0, 0
    for line in diff:gmatch("[^\n]+") do
        if line:sub(1, 2) == "@@" then
            in_hunk = true
        elseif in_hunk and line:sub(1, 1) == "+" then
            added = added + 1
        elseif in_hunk and line:sub(1, 1) == "-" then
            removed = removed + 1
        end
    end
    diffs[owner] = { text = diff, added = added, removed = removed }
    return added, removed
end

---@param part OpencodeFoldTool
---@return { added: string, removed: string }?
function M.patch_stats(part)
    if part.state ~= "completed" then
        return
    end
    local added, removed = 0, 0
    if part.changes and #part.changes > 0 then
        for _, change in ipairs(part.changes) do
            -- Skip unified diff headers, including --- and +++ file names.
            local plus, minus = count_diff(change, change.diff, false)
            added, removed = added + plus, removed + minus
        end
    else
        local patch = part.input and part.input.patchText
        -- A raw Delete File directive doesn't include the deleted lines.
        if type(patch) == "string" and not patch:find("*** Delete File:", 1, true) then
            added, removed = count_diff(part, patch, true)
        end
    end
    if added + removed > 0 then
        return { added = " +" .. added, removed = " -" .. removed }
    end
end

---@param part OpencodeFoldTool
---@return string label
---@return string? path
function M.call_label(part)
    local name = part.name
    if name == "patch" or name == "apply_patch" then
        return patch_label(part)
    end
    if name == "shell" then
        if part.shell_review_auto_approved then
            name = preview.approved_shell
        end
        local command = part.command
        return type(command) == "string" and command ~= "" and (name .. " " .. command:gsub("[\r\n\t]+", " ")) or name
    end
    local custom = tool_registry.is_override(name) and tool_registry.resolve(name).summary
    if not M.exploration_kind[name] and name ~= "skill" and not custom and name ~= "websearch" then
        return name
    end

    local _, label, detail = tool_registry.summary(name)(part)
    if name == "websearch" then
        label = name
    elseif not custom then
        label = name == "webfetch" and "WebFetch" or label:gsub("^%l", string.upper)
    end
    if detail and detail ~= "" then
        detail = detail:gsub("[\r\n\t]+", " ")
        label = label .. " " .. (name == "skill" and ("%q"):format(detail) or detail)
    end
    local matches = name == "grep" and part.search and part.search.count
    if type(matches) == "number" then
        local count = part.search.truncated and ("%d+ matches"):format(matches)
            or count_label(matches, "match", "matches")
        label = label .. " (" .. count .. ")"
    end
    return label, name == "read" and detail or nil
end

---@param part OpencodeFoldTool
---@return string?
function M.grep_scope(part)
    local input = part.input or {}
    -- Match the built-in summary: `include` is shown only when `path` is absent.
    for _, key in ipairs({ "path", "include" }) do
        local value = input[key]
        if type(value) == "number" or type(value) == "boolean" then
            return tostring(value)
        end
        if type(value) == "string" and value ~= "" then
            return value:gsub("[\r\n\t]+", " ")
        end
    end
end

---@param result string
---@return string?
local function parse_range(result)
    -- Plain-text reads report their inclusive range in the first line, but
    -- no file length. A read starting at 1 is partial only if it was clipped.
    local header = result:match("^([^\r\n]*)") or ""
    local from, to = header:match("^Read file .+, lines (%d+)%-(%d+)$")
    if from and to then
        local clipped = result:match("\n%[Output truncated%. Continue reading with offset: %d+%]%s*$")
        if tonumber(from) > 1 or clipped then
            return (" [%s-%s]"):format(from, to)
        end
        return " [entire file]"
    end
    local body = result:match("<type>file</type>%s*<content>(.*)\n</content>%s*$")
        or result:match("^<file>(.*)\n</file>%s*$")
    if not body then
        return
    end

    -- Use the result, not the requested limit: the server can return fewer lines.
    local first, last, total = body:match("\n%(Showing lines (%d+)%-(%d+) of (%d+)%.[^\r\n]*%)%s*$")
    if not first then
        first = body:match("^%s*(%d+)[:|]")
        last = body:match("\n%(End of file %- total (%d+) lines?%)%s*$")
        if last == "0" then
            return " [entire file]"
        end
        total = last
    end
    local start_line, end_line = tonumber(first), tonumber(last)
    if start_line and end_line and start_line > 0 and end_line >= start_line then
        if start_line ~= 1 or end_line ~= tonumber(total) then
            return (" [%d-%d]"):format(start_line, end_line)
        end
        return " [entire file]"
    end
end

---@type table<OpencodeFoldTool, {text: string, range?: string}>
local reads = setmetatable({}, { __mode = "k" })

---@param part OpencodeFoldTool
---@return string?
function M.read_range(part)
    if part.state ~= "completed" then
        return
    end
    local text = formatter.tool_result_text(part)
    local cached = reads[part]
    if not cached or cached.text ~= text then
        cached = { text = text, range = parse_range(text) }
        reads[part] = cached
    end
    return cached.range
end

---@param totals table<string, integer>
---@param size integer
---@return string label
---@return "explore"|"tools" group_type
function M.batch_label(totals, size)
    local other = size
    local counts = {}
    for _, entry in ipairs(exploration_counts) do
        local count = totals[entry.kind]
        if count then
            other = other - count
            counts[#counts + 1] = count_label(count, entry.kind, entry.plural)
        end
    end
    if other == 0 then
        return "Explored: " .. table.concat(counts, ", "), "explore"
    end

    local reads = totals.read or 0
    local tools = count_label(size - reads, "tool", "tools")
    return reads > 0 and (count_label(reads, "read", "reads") .. ", " .. tools) or tools, "tools"
end

return M
