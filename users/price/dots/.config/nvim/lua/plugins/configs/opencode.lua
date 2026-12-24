return {
    {
        "sudo-tee/opencode.nvim",
        keys = {
            { "<leader>z", desc = "> Opencode" },
            {
                "<leader>zb",
                function()
                    require("plugin.opencode_shells").open()
                end,
                desc = "Opencode: Watch background shell",
            },
            {
                "<leader>ztd",
                function()
                    require("plugin.opencode_todos").open()
                end,
                desc = "Opencode: Show session TODOs",
            },
            {
                "<leader>ztp",
                function()
                    require("plugin.opencode_todo_panel").toggle()
                end,
                desc = "Opencode: Expand or collapse pinned TODOs",
            },
            {
                "<leader>zs",
                function()
                    require("opencode.api").select_session(nil, "global")
                end,
                mode = { "n", "v" },
                desc = "Opencode: Select session across all projects",
            },
            {
                "<leader>zf",
                function()
                    require("opencode.api").mention_file()
                end,
                mode = { "n", "v" },
                desc = "Opencode: Mention file via picker",
            },
        },
        cmd = { "Opencode" },
        config = function()
            local opencode = require("opencode")
            require("plugin.opencode_permissions")
            require("plugin.opencode_session_diff")
            local on_data_rendered = require("plugin.opencode_folds").setup({}) -- Tool names to expand by default

            opencode.setup({
                preferred_picker = "snacks", -- 'telescope', 'fzf', 'mini.pick', 'snacks', 'select', if nil, it will use the best available picker. Note mini.pick does not support multiple selections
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
                        ["<leader>ztt"] = {
                            require("plugin.opencode_folds").toggle,
                            desc = "Toggle OpenCode tool folds",
                        },
                        ["<leader>zs"] = false,
                    },
                    output_window = {
                        ["gO"] = { "timeline", mode = { "n" }, desc = "Session timeline" },
                        ["<leader>zs"] = false,
                        ["<tab>"] = false,
                    },
                    input_window = {
                        ["gO"] = { "timeline", mode = { "n" }, desc = "Session timeline" },
                        ["<leader>zs"] = false,
                        ["~"] = false,
                    },
                },
            })
            require("plugin.opencode_todo_panel").setup()
        end,
        dependencies = {
            "nvim-lua/plenary.nvim",
            "saghen/blink.cmp",
            "folke/snacks.nvim",
            "MeanderingProgrammer/render-markdown.nvim",
        },
    },
}
