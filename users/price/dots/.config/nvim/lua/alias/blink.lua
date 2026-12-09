---@type blink.cmp.Source
local source = {}

function source.new()
    return source
end

function source:get_completions(ctx, callback)
    ---@type blink.cmp.CompletionItem[]
    local items = {}
    local before_cursor = ctx.line:sub(1, ctx.pos.col)
    if vim.fn.getcmdtype() == ":" and before_cursor:match("^%s*[%w_]*$") then
        for alias, cmd in pairs(require("alias").get_cmd_aliases()) do
            items[#items + 1] = {
                label = alias .. " → " .. cmd,
                filterText = alias,
                insertText = alias,
                kind = vim.lsp.protocol.CompletionItemKind.Function,
            }
        end
    end
    callback({ items = items, is_incomplete_forward = false, is_incomplete_backward = false })
end

return source
