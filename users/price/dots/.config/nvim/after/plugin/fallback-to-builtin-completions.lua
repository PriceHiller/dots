if pcall(require, "blink.cmp") then
    return
end

local group = vim.api.nvim_create_augroup("fallback_completion", { clear = true })
local words = ".^5,w^5,b^5,u^5"

vim.o.complete = words
vim.o.completeopt = "menuone,noselect,fuzzy,popup"
vim.o.pumheight = 8
vim.o.wildmode = "noselect:lastused,full"
vim.o.wildoptions = "pum"

vim.api.nvim_create_autocmd("CmdlineChanged", {
    group = group,
    pattern = [=[[:\/\?]]=],
    callback = function()
        vim.fn.wildtrigger()
    end,
})

local function enabled(buf)
    local bo = vim.bo[buf]
    return bo.buftype == "" and bo.modifiable and vim.b[buf].completion ~= false
end

local function configure(buf, detaching_id)
    local bo = vim.bo[buf]
    bo.autocomplete = enabled(buf)
    local sources = words
    for _, client in ipairs(vim.lsp.get_clients({ bufnr = buf, method = "textDocument/completion" })) do
        if client.id ~= detaching_id then
            vim.lsp.completion.enable(bo.autocomplete, client.id, buf, { autotrigger = true })
            if bo.autocomplete then
                -- Try the omnifunc first. LSP delivers matches asynchronously.
                sources = "o," .. words
            end
        end
    end
    bo.complete = sources
end

vim.api.nvim_create_autocmd({ "BufEnter", "InsertEnter", "LspAttach", "LspDetach" }, {
    group = group,
    callback = function(ev)
        -- LspDetach fires before the client is removed from the buffer.
        configure(ev.buf, ev.event == "LspDetach" and ev.data.client_id or nil)
    end,
})
configure(vim.api.nvim_get_current_buf())

vim.keymap.set("i", "<C-Space>", "<C-n>", { desc = "Completion: Trigger" })
vim.keymap.set("c", "<C-Space>", "<Tab>", { desc = "Completion: Trigger (cmdline)" })

local function navigate(mode, key, step, visible, desc)
    vim.keymap.set(mode, key, function()
        return visible() ~= 0 and step or key
    end, { expr = true, desc = desc })
end

for _, key in ipairs({
    { "<Tab>", "<C-n>", "Completion: Next" },
    { "<S-Tab>", "<C-p>", "Completion: Previous" },
}) do
    navigate("i", key[1], key[2], vim.fn.pumvisible, key[3])
    navigate("c", key[1], key[2], vim.fn.wildmenumode, key[3])
end

vim.keymap.set("i", "<CR>", function()
    if enabled(0) and vim.fn.pumvisible() ~= 0 then
        if vim.fn.complete_info({ "selected" }).selected >= 0 then
            return "<C-y>"
        end
        return "<C-e><CR>"
    end
    return "<CR>"
end, { expr = true, desc = "Completion: Accept selection or newline" })

local function snippet_jump(key, direction, desc)
    vim.keymap.set({ "i", "s" }, key, function()
        if vim.snippet.active({ direction = direction }) then
            return ("<Cmd>lua vim.snippet.jump(%d)<CR>"):format(direction)
        end
        return key
    end, { expr = true, desc = desc })
end

snippet_jump("<C-Tab>", 1, "Snippet: Forward")
snippet_jump("<C-S-Tab>", -1, "Snippet: Backward")
