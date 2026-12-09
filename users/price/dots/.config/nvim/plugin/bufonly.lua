---@param buf integer
---@param keep integer
local function close_buffer(buf, keep)
    local discard = false
    if vim.bo[buf].modified then
        local name = vim.api.nvim_buf_get_name(buf)
        local choice = vim.fn.confirm(
            "Save changes to " .. (name ~= "" and name or "[No Name]") .. "?",
            "&Save\n&Discard\n&Cancel",
            3
        )
        if choice == 1 then
            vim.api.nvim_buf_call(buf, vim.cmd.write)
        elseif choice == 2 then
            discard = true
        else
            return
        end
    end

    -- :bdelete would otherwise close windows displaying this buffer.
    for _, win in ipairs(vim.fn.win_findbuf(buf)) do
        vim.api.nvim_win_call(win, function()
            vim.cmd.buffer({ keep, mods = { hide = true } })
        end)
    end
    if vim.api.nvim_buf_is_valid(buf) and vim.bo[buf].buflisted then
        vim.cmd.bdelete({ buf, bang = discard, mods = { confirm = true } })
    end
end

vim.api.nvim_create_user_command("Bufonly", function()
    local keep = vim.api.nvim_get_current_buf()
    for _, buf in ipairs(vim.api.nvim_list_bufs()) do
        if buf ~= keep and vim.api.nvim_buf_is_valid(buf) and vim.bo[buf].buflisted then
            close_buffer(buf, keep)
        end
    end
end, { desc = "Close all other listed buffers" })

vim.api.nvim_create_user_command("Bonly", "Bufonly", { desc = "Alias for :Bufonly" })

require("alias").alias_cmd("bonly", "Bufonly")
