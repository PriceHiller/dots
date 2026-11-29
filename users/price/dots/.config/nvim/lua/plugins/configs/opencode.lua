return {
    {
        "sudo-tee/opencode.nvim",
        keys = {
            { "<leader>z", desc = "> Opencode" },
        },
        cmd = { "Opencode" },
        config = function()
            local opencode = require("opencode")
            local formatter = require("opencode.ui.formatter.utils")
            local builtin_formatters = require("opencode.ui.formatter.tools")
            local icons = require("opencode.ui.icons")

            ---@param original ToolFormatter
            ---@return ToolFormatter
            local function show_results(original)
                local format = original.format
                return {
                    format = function(output, part, ...)
                        format(output, vim.tbl_extend("force", part, { result = {} }), ...)
                        formatter.format_tool_result(output, part)
                    end,
                    summary = original.summary,
                }
            end

            -- The registry only accepts exact names; these are its shared fallbacks.
            builtin_formatters.tool = show_results(builtin_formatters.tool)
            builtin_formatters.mcp = show_results(builtin_formatters.mcp)
            opencode.register_tool_formatter("execute", show_results(builtin_formatters.execute), { replace = true })

            for _, tool in ipairs({ "kagi_search_fetch", "kagi_extract" }) do
                local label = "kagi." .. tool
                ---@type ToolFormatter
                local kagi_formatter = {
                    format = function(output, part)
                        formatter.format_action(output, icons.get("tool"), label, "", formatter.get_duration_text(part))
                        formatter.format_tool_input(output, part.input)
                        formatter.format_tool_result(output, part)
                    end,
                    summary = function(part)
                        local input = part.input or {}
                        return icons.get("tool"), label, input.query or input.url or ""
                    end,
                }
                opencode.register_tool_formatter("kagi_" .. tool, kagi_formatter)
                opencode.register_tool_formatter(label, kagi_formatter)
            end

            opencode.setup({
                preferred_picker = "snacks", -- 'telescope', 'fzf', 'mini.pick', 'snacks', 'select', if nil, it will use the best available picker. Note mini.pick does not support multiple selections
                preferred_completion = "blink", -- 'blink', 'nvim-cmp','vim_complete' if nil, it will use the best available completion
                default_global_keymaps = true, -- If false, disables all default global keymaps
                default_mode = "plan", -- 'build' or 'plan' or any custom configured. @see [OpenCode Agents](https://opencode.ai/docs/modes/)
                keymap_prefix = "<leader>z", -- Default keymap prefix for global keymaps change to your preferred prefix and it will be applied to all keymaps starting with <leader>o
                ui = {
                    input = {
                        max_height = 0.5,
                    },
                    output = {
                        tools = {
                            use_folds = false,
                        },
                    },
                },
                keymap = {
                    input_window = {
                        ["~"] = false,
                    },
                },
            })
        end,
        dependencies = {
            "nvim-lua/plenary.nvim",
            "saghen/blink.cmp",
            "folke/snacks.nvim",
            "MeanderingProgrammer/render-markdown.nvim",
        },
    },
}
