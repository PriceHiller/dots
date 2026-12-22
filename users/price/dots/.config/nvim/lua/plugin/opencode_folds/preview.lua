local M = {}

---@alias OpencodeFoldChunks [string, string|string[]][]
local base = "@opencode.fold.text"
local batch = "@opencode.fold.group"
local tool = "@opencode.fold.tool"
M.approval_hl = "@opencode.shell.approval"
local approval_delimiter = "@opencode.shell.approval.delimiter"
M.approval_text = "[auto approved]"
M.approved_shell = "shell" .. M.approval_text
local eph_name = "@opencode.fold.eph.name"
local eph_action = "@opencode.fold.eph.action"
local eph_id = "@opencode.fold.eph.id"
local eph_punctuation = "@opencode.fold.eph.punctuation"
local path = "@opencode.fold.path"
local read_range = "@opencode.fold.range"
local matches = "@opencode.fold.matches"
local patch_added = "@opencode.fold.patch.added"
local patch_deleted = "@opencode.fold.patch.deleted"

local function default_highlights()
    for name, link in pairs({
        [base] = "Folded",
        [batch] = "Title",
        [batch .. ".tools"] = batch,
        [batch .. ".explore"] = batch,
        [tool] = "Identifier",
        [M.approval_hl] = "DiagnosticOk",
        [approval_delimiter] = "Delimiter",
        [eph_name] = tool,
        [eph_action] = "Keyword",
        [eph_id] = "String",
        [eph_punctuation] = "Delimiter",
        [path] = "Directory",
        [read_range] = "Special",
        [matches] = "Number",
        [patch_added] = "Added",
        [patch_deleted] = "Removed",
    }) do
        vim.api.nvim_set_hl(0, name, { link = link, default = true })
    end
end
default_highlights()
vim.api.nvim_create_autocmd("ColorScheme", { callback = default_highlights })

---@param win integer
---@return integer
function M.width(win)
    local info = vim.fn.getwininfo(win)[1]
    return vim.api.nvim_win_get_width(win) - (info and info.textoff or 0)
end

-- Reserve space for the suffix before truncating the label.
---@param group OpencodeToolFold
---@param width integer
---@return string label, string ellipsis, string suffix
local function fit(group, width)
    local label = group.label
    local stats = group.patch_stats
    local suffix = stats and (stats.added .. stats.removed) or group.read_range or ""
    if group.approvals and not group.tool then
        suffix = ("  ✓ %d auto-approved"):format(group.approvals)
        if width <= vim.fn.strdisplaywidth(suffix) + 6 then
            suffix = (" ✓%d"):format(group.approvals)
        end
    end
    local suffix_width = vim.fn.strdisplaywidth(suffix)
    if width > suffix_width + (stats and #"Patch " or #"Read ") then
        width = width - suffix_width
    else
        suffix = ""
    end
    if vim.fn.strdisplaywidth(label) <= width then
        return label, "", suffix
    end
    local budget = width - vim.fn.strdisplaywidth("…")
    if budget < 0 then
        return "", "", suffix
    end
    local low, high = 0, vim.fn.strchars(label, true)
    while low < high do
        local mid = math.floor((low + high + 1) / 2)
        if vim.fn.strdisplaywidth(vim.fn.strcharpart(label, 0, mid, true)) <= budget then
            low = mid
        else
            high = mid - 1
        end
    end
    return vim.fn.strcharpart(label, 0, low, true), "…", suffix
end

---@param group OpencodeToolFold
---@param width integer
---@return string
function M.text(group, width)
    local label, ellipsis, suffix = fit(group, width)
    return label .. ellipsis .. suffix
end

---@param chunks OpencodeFoldChunks
---@param text string
---@param hl? string
local function append(chunks, text, hl)
    if text ~= "" then
        chunks[#chunks + 1] = { text, hl and { base, hl } or base }
    end
end

---@param visible string
---@return [string, string][]
function M.approval_chunks(visible)
    ---@type [string, string][]
    local chunks = {}
    if visible ~= "" then
        chunks[1] = { "[", approval_delimiter }
    end
    if #visible > 1 then
        chunks[2] = { visible:sub(2, #M.approval_text - 1), M.approval_hl }
    end
    if visible == M.approval_text then
        chunks[3] = { "]", approval_delimiter }
    end
    return chunks
end

---Split the visible prefix, including labels clipped inside an action or ID.
---@param visible string
---@return [string, string][]
function M.eph_chunks(visible)
    ---@type [string, string][]
    local chunks = {}
    ---@param text string
    ---@param hl string
    local function add(text, hl)
        if text ~= "" then
            chunks[#chunks + 1] = { text, hl }
        end
    end
    local bracket = visible:find("[", 1, true)
    local head = bracket and visible:sub(1, bracket - 1) or visible
    local colon = head:find(":", 1, true)
    if colon then
        add(head:sub(1, colon - 1), eph_name)
        add(":", eph_punctuation)
        add(head:sub(colon + 1), eph_action)
    else
        add(head, eph_name)
    end
    if bracket then
        local closed = visible:sub(-1) == "]"
        add("[", eph_punctuation)
        add(visible:sub(bracket + 1, closed and -2 or -1), eph_id)
        if closed then
            add("]", eph_punctuation)
        end
    end
    return chunks
end

---@type table<string, vim.treesitter.Query>
local queries = {}
for _, lang in ipairs({ "bash", "regex" }) do
    local ok, query = pcall(vim.treesitter.query.get, lang, "highlights")
    if ok then
        queries[lang] = query
    end
end

-- Keep rendering caches out of the layout: M.apply compares folds by value.
---@class OpencodeFoldCapture
---@field first integer
---@field last integer
---@field hl string
---@field priority integer

---@type table<OpencodeToolFold, OpencodeFoldCapture[]>
local captures = setmetatable({}, { __mode = "k" })

---@param query vim.treesitter.Query
---@param lang string
---@param source string
---@return OpencodeFoldCapture[]
local function parse_captures(query, lang, source)
    local ranges = {}
    local tree = vim.treesitter.get_string_parser(source, lang):parse()[1]
    if not tree or (lang == "regex" and tree:root():has_error()) then
        return ranges
    end
    for id, node, metadata in query:iter_captures(tree:root(), source) do
        local range = vim.treesitter.get_range(node, source, metadata[id])
        ranges[#ranges + 1] = {
            first = range[3] + 1,
            last = range[6],
            hl = "@" .. query.captures[id] .. "." .. lang,
            priority = tonumber((metadata[id] or {}).priority or metadata.priority) or 100,
        }
    end
    return ranges
end

---@param chunks OpencodeFoldChunks
---@param group OpencodeToolFold
---@param lang "bash"|"regex"
---@param source string
---@param visible string
local function append_syntax(chunks, group, lang, source, visible)
    local query = queries[lang]
    -- Bound synchronous work in Neovim's decoration callback.
    if not query or visible == "" or #source > 8192 then
        append(chunks, visible)
        return
    end
    if not captures[group] then
        local ok, ranges = pcall(parse_captures, query, lang, source)
        captures[group] = ok and ranges or {}
    end
    local highlights = {}
    for _, capture in ipairs(captures[group]) do
        for i = capture.first, math.min(capture.last, #visible) do
            if not highlights[i] or capture.priority >= highlights[i].priority then
                highlights[i] = capture
            end
        end
    end
    local first = 1
    while first <= #visible do
        local capture = highlights[first]
        local after = first + 1
        while after <= #visible and highlights[after] == capture do
            after = after + 1
        end
        append(chunks, visible:sub(first, after - 1), capture and capture.hl)
        first = after
    end
end

---@param group OpencodeToolFold
---@param width integer
---@return OpencodeFoldChunks
function M.chunks(group, width)
    local label, ellipsis, suffix = fit(group, width)
    local chunks = {}
    if group.tool then
        local name = group.label:match("^%S+") or ""
        if group.tool == "eph" then
            for _, chunk in ipairs(M.eph_chunks(label:sub(1, #name))) do
                append(chunks, chunk[1], chunk[2])
            end
        elseif group.tool == "shell" and group.approvals then
            name = M.approved_shell
            append(chunks, label:sub(1, #"shell"), tool)
            for _, chunk in ipairs(M.approval_chunks(label:sub(#"shell" + 1, #name))) do
                append(chunks, chunk[1], chunk[2])
            end
        else
            append(chunks, label:sub(1, #name), tool)
        end
        local detail = label:sub(#name + 1)
        append(chunks, detail:sub(1, 1)) -- separator after the tool name
        detail = detail:sub(2)
        if group.path then
            append(chunks, detail:sub(1, #group.path), path)
            detail = detail:sub(#group.path + 1)
        end
        if group.tool == "eph" or group.tool == "shell" then
            append_syntax(chunks, group, "bash", group.label:sub(#name + 2), detail)
        elseif group.pattern and group.pattern ~= "" then
            if group.path then
                append(chunks, detail:sub(1, 1))
                detail = detail:sub(2)
            end
            append_syntax(chunks, group, "regex", group.pattern, detail:sub(1, #group.pattern))
            append(chunks, detail:sub(#group.pattern + 1), matches)
        else
            append(chunks, detail)
        end
    else
        append(chunks, label, group.group_type and (batch .. "." .. group.group_type) or batch)
    end
    append(chunks, ellipsis)
    if group.patch_stats and suffix ~= "" then
        append(chunks, group.patch_stats.added, patch_added)
        append(chunks, group.patch_stats.removed, patch_deleted)
    else
        append(chunks, suffix, group.approvals and M.approval_hl or read_range)
    end
    return chunks
end

return M
