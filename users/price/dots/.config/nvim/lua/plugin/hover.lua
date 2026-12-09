local function hover()
    local win = vim.api.nvim_get_current_win()
    local buf = vim.api.nvim_get_current_buf()
    local cursor = vim.api.nvim_win_get_cursor(win)
    local row, col = cursor[1] - 1, cursor[2]
    local lines = {} ---@type string[]
    for _, d in ipairs(vim.diagnostic.get(buf, { lnum = row, enabled = true })) do
        local at_start = row == d.lnum and col == d.col
        local past_start = row > d.lnum or col > d.col
        local before_end = row < d.end_lnum or col < d.end_col
        if at_start or (past_start and before_end) then
            local label = vim.diagnostic.severity[d.severity]
            if d.source then
                label = label .. " · " .. d.source
            end
            lines[#lines + 1] = "**" .. label .. "**"
            vim.list_extend(lines, vim.split(d.message, "\n", { plain = true }))
            lines[#lines + 1] = ""
        end
    end
    if #lines == 0 then
        return vim.lsp.buf.hover()
    end

    local method = "textDocument/hover"
    vim.lsp.buf_request_all(buf, method, function(client)
        return vim.lsp.util.make_position_params(win, client.offset_encoding)
    end, function(results)
        if
            vim.api.nvim_get_current_win() ~= win
            or vim.api.nvim_get_current_buf() ~= buf
            or not vim.deep_equal(vim.api.nvim_win_get_cursor(win), cursor)
        then
            return
        end
        for id, response in pairs(results) do
            local result = response.result
            if result and result.contents then
                local docs = vim.lsp.util.convert_input_to_markdown_lines(result.contents)
                if #docs > 0 then
                    local client = vim.lsp.get_client_by_id(id)
                    lines[#lines + 1] = "### " .. (client and client.name or "Hover")
                    vim.list_extend(lines, docs)
                    lines[#lines + 1] = ""
                end
            end
        end
        vim.lsp.util.open_floating_preview(lines, "markdown", { focus_id = method })
    end)
end

local M = {}

function M.setup()
    vim.api.nvim_create_autocmd("LspAttach", {
        group = vim.api.nvim_create_augroup("diagnostic_hover", { clear = true }),
        callback = function(args)
            local client = vim.lsp.get_client_by_id(args.data.client_id)
            if client and client:supports_method("textDocument/hover", args.buf) then
                vim.keymap.set("n", "K", hover, { buffer = args.buf, desc = "LSP: Diagnostics and Hover" })
            end
        end,
    })
end

return M
