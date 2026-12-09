local config = require("opencode.config")
local formatter = require("opencode.ui.formatter.utils")
local util = require("opencode.util")

---@param output Output
---@param part table
---@return boolean
local function format_source(output, part)
    local items = part.result or {}
    if #items ~= 1 or items[1].kind ~= "text" or part.state ~= "completed" then
        return false
    end
    local lines = vim.split(items[1].text, "\r?\n")
    local path, first, last = lines[1]:match("^Read file (.+), lines (%d+)%-(%d+)$")
    if not path then
        return false
    end

    -- Feed only source bytes to the injected parser. Number prefixes (and the
    -- tool's truncation notice) are not valid source in most languages.
    local start_line = tonumber(first)
    local count = tonumber(last) - start_line + 1
    if count < 1 or count >= #lines then
        return false
    end
    local source = {}
    for i = 1, count do
        local number, content = lines[i + 1]:match("^(%d+): ?(.*)$")
        if tonumber(number) ~= start_line + i - 1 then
            return false
        end
        source[i] = content
    end

    output:add_empty_line()
    output:add_line("**Result**")
    formatter.format_code(output, { lines[1] }, "")
    formatter.format_code(output, source, util.get_markdown_language(path))
    local fence_row = output:get_line_count() - #source - 2
    local number_format = "%" .. #last .. "d: "
    for i = 1, #source do
        output:add_extmark(fence_row + i, {
            virt_text = { { number_format:format(start_line + i - 1), "LineNr" } },
            virt_text_pos = "inline",
        })
    end
    if #lines > count + 1 then
        formatter.format_code(output, vim.list_slice(lines, count + 2), "")
    end
    return true
end

---@param output Output
---@param part table
return function(output, part)
    local tools = config.ui.output.tools
    if not (tools.show_output or tools.use_folds) or format_source(output, part) then
        return
    end
    -- Directory listings, errors and other result formats stay literal.
    local result = vim.tbl_map(function(item)
        if item.kind ~= "text" or item.text == "" then
            return item
        end
        local fence = formatter.markdown_fence_for(vim.split(item.text, "\n"))
        return { kind = "text", text = fence .. "\n" .. item.text .. "\n" .. fence }
    end, part.result or {})
    formatter.format_tool_result(output, vim.tbl_extend("force", part, { result = result }))
end
