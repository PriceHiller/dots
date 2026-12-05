return {
    {
        "sudo-tee/opencode.nvim",
        keys = {
            { "<leader>z", desc = "> Opencode" },
            {
                "<leader>zS",
                function()
                    require("opencode.api").select_session(nil, "global")
                end,
                mode = { "n", "v" },
                desc = "Select OpenCode session across all projects",
            },
        },
        cmd = { "Opencode" },
        config = function()
            local opencode = require("opencode")
            local opencode_config = require("opencode.config")
            local formatter = require("opencode.ui.formatter.utils")
            local icons = require("opencode.ui.icons")
            local tool_registry = require("opencode.ui.formatter.tool_registry")

            local tool_folds = require("plugin.opencode_folds")
            -- Use normalized tool names
            ---@type string[]
            local fold_open_by_default = {}

            ---@param buf integer
            ---@param win integer
            local function on_data_rendered(buf, win)
                vim.api.nvim_win_call(win, function()
                    -- A custom callback replaces opencode.nvim's Markdown hook.
                    if vim.fn.exists(":RenderMarkdown") > 0 then
                        vim.cmd("RenderMarkdown buf_enable")
                    elseif vim.fn.exists(":Markview") > 0 then
                        vim.cmd("Markview render " .. buf)
                    end
                    tool_folds.apply(buf, win, fold_open_by_default)
                end)
            end

            -- The built-ins show only headers for reads and skills. Include
            -- their results so they can expand as whole calls.
            for _, tool in ipairs({ "read", "skill" }) do
                local builtin = tool_registry.fallback(tool)
                opencode.register_tool_formatter(tool, {
                    format = function(output, part, context, registry, message)
                        builtin.format(output, part, context, registry, message)
                        formatter.format_tool_result(output, part)
                    end,
                }, { replace = true })
            end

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

            ---@param arg string
            ---@return string
            local function quote_bash_arg(arg)
                if arg:match("^[a-zA-Z0-9_./-]+$") then
                    return arg
                end
                return "'" .. arg:gsub("'", "'\\''") .. "'"
            end

            opencode.register_tool_formatter("eph", {
                format = function(output, part)
                    formatter.format_action(output, icons.get("run"), "eph", "", formatter.get_duration_text(part))
                    local argv = part.input and part.input.argv
                    local tools = opencode_config.ui.output.tools
                    if
                        vim.islist(argv)
                        and #argv > 0
                        and vim.iter(argv):all(function(arg)
                            return type(arg) == "string"
                        end)
                    then
                        local command = table.concat(vim.tbl_map(quote_bash_arg, argv), " ")
                        output:add_empty_line()
                        formatter.format_code(output, vim.split(command, "\n"), "bash")
                    end
                    local result = formatter.tool_result_text(part)
                    if result ~= "" and (tools.show_output or tools.use_folds) then
                        output:add_empty_line()
                        formatter.format_code(output, vim.split(result, "\n"), "")
                    end
                end,
            })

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
                        rendering = {
                            on_data_rendered = on_data_rendered,
                        },
                        actions = {
                            open_in_new_tab = true,
                        },
                        tools = {
                            fold_exclude = {
                                {
                                    server = "sequential-thinking",
                                    tool = "sequentialthinking",
                                },
                            },
                        },
                    },
                },
                keymap = {
                    editor = {
                        ["<leader>zS"] = false,
                    },
                    output_window = {
                        ["<leader>zS"] = false,
                        ["<tab>"] = false,
                    },
                    input_window = {
                        ["<leader>zS"] = false,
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
