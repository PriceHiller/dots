return {
    {
        "saghen/blink.cmp",
        lazy = false,
        build = function()
            require("blink.cmp").build():pwait()
        end,
        dependencies = {
            "saghen/blink.lib",
            { "PriceHiller/blink-nix.nvim" },
            "rafamadriz/friendly-snippets",
            "erooke/blink-cmp-latex",
            "mikavilpas/blink-ripgrep.nvim",
            "moyiz/blink-emoji.nvim",
            {
                "xzbdmw/colorful-menu.nvim",
                config = function()
                    -- You don't need to set these options.
                    require("colorful-menu").setup({
                        fallback_highlight = "@text",
                        -- If provided, the plugin truncates the final displayed text to
                        -- this width (measured in display cells). Any highlights that extend
                        -- beyond the truncation point are ignored. When set to a float
                        -- between 0 and 1, it'll be treated as percentage of the width of
                        -- the window: math.floor(max_width * vim.api.nvim_win_get_width(0))
                        -- Default 60.
                        max_width = 60,
                    })
                end,
            },
        },
        config = function()
            -- HACK: Some blink community sources depend on the old v1 lib that blink shipped
            -- with. Shim in the new `blink.lib` and functions that those community sources need
            -- from the v1 stuff until they're updated.
            package.loaded["blink.cmp.lib.async"] = (function()
                local task = require("blink.lib.task")
                task.empty = task.resolve
                task.on_completion = task.on_resolve
                task.on_failure = task.on_reject
                task.task = task
                return task
            end)()

            ---@class CustomKindMapItem
            ---@field icon string
            ---@field hlgroup string

            ---@type table<string, CustomKindMapItem>
            local custom_kind_map = {
                Dadbod = { icon = "󰆼", hlgroup = "Dadbod" },
                Emoji = { icon = "󰞅", hlgroup = "Emoji" },
                Ripgrep = { icon = "󰱼", hlgroup = "Ripgrep" },
                Latex = { icon = "󰿈", hlgroup = "LatexSymbol" },
                cmdline = { icon = "", hlgroup = "CommandLine" },
                Buffer = { icon = "", hlgroup = "Buffer" },
                Nix = { icon = "", hlgroup = "Nix" },
            }

            ---@type blink.cmp.KeymapConfig
            local blink_keymap = {
                ["<C-space>"] = { "show", "show_documentation", "hide_documentation" },
                ["<C-e>"] = { "hide", "fallback" },
                ["<C-Escape>"] = { "hide", "fallback" },
                ["<CR>"] = { "accept", "fallback" },
                ["<C-Tab>"] = { "snippet_forward", "fallback" },
                ["<C-S-Tab>"] = { "snippet_backward", "fallback" },
                ["<Up>"] = { "select_prev", "fallback" },
                ["<Down>"] = { "select_next", "fallback" },
                ["<Tab>"] = { "select_next", "fallback" },
                ["<S-Tab>"] = { "select_prev", "fallback" },
                ["<C-p>"] = { "select_prev", "fallback" },
                ["<C-n>"] = { "select_next", "fallback" },
                ["<C-u>"] = { "scroll_documentation_up", "fallback" },
                ["<C-d>"] = { "scroll_documentation_down", "fallback" },
                ["<C-k>"] = { "show_signature", "hide_signature", "fallback" },
            }

            vim.api.nvim_create_autocmd("User", {
                pattern = "visual_multi_exit",
                callback = function()
                    local bufnr = vim.api.nvim_get_current_buf()

                    local keymaps = vim.api.nvim_buf_get_keymap(bufnr, "i")
                    for _, map in ipairs(keymaps) do
                        if map.desc == "blink.cmp" then
                            vim.keymap.del("i", map.lhs, { buffer = bufnr })
                        end
                    end
                    require("blink.cmp.keymap.apply").keymap_to_current_buffer(blink_keymap)
                end,
            })

            ---@diagnostic disable-next-line: missing-fields
            require("blink.cmp").setup({
                signature = { enabled = true },
                keymap = vim.tbl_extend("error", { preset = "none" }, blink_keymap),

                cmdline = {
                    sources = { default = { "buffer", "cmdline", "cmd_aliases" } },
                    completion = {
                        list = {
                            selection = { preselect = false, auto_insert = true },
                        },
                        ghost_text = {
                            enabled = true,
                        },
                        menu = {
                            auto_show = true,
                        },
                    },
                },
                ---@diagnostic disable-next-line: missing-fields
                appearance = {
                    use_nvim_cmp_as_default = false,
                    -- Set to 'mono' for 'Nerd Font Mono' or 'normal' for 'Nerd Font'
                    -- Adjusts spacing to ensure icons are aligned
                    nerd_font_variant = "normal",
                },

                fuzzy = {
                    implementation = "prefer_rust",
                    sorts = {
                        "exact",
                        "score",
                        "sort_text",
                        "kind",
                        "label",
                    },
                },

                ---@diagnostic disable-next-line: missing-fields
                sources = {
                    default = {
                        "lazydev",
                        "lsp",
                        "path",
                        "snippets",
                        "nix",
                        "buffer",
                        "ripgrep",
                        "emoji",
                        "latex",
                        "dadbod",
                    },
                    per_filetype = {
                        opencode = {
                            "lsp",
                        },
                    },
                    providers = {
                        cmd_aliases = {
                            name = "Command Aliases",
                            module = "alias.blink",
                        },
                        buffer = {
                            score_offset = -5,
                            opts = {
                                -- Get completion from all open buffers
                                get_bufnrs = function()
                                    return vim.tbl_filter(function(bufnr)
                                        return vim.bo[bufnr].buftype == "" or vim.bo[bufnr].filetype == "gitcommit"
                                    end, vim.api.nvim_list_bufs())
                                end,
                            },
                        },
                        path = {
                            ---@type blink.cmp.PathOpts
                            opts = {
                                show_hidden_files_by_default = true,
                                get_cwd = function(ctx)
                                    local dir = vim.fn.expand(("#%d:p:h"):format(ctx.bufnr))
                                    local ft = vim.bo[ctx.bufnr].filetype

                                    local is_in_tmp_dir = vim.fs.root(dir, { "/tmp" })
                                    local fts_to_use_cwd = {
                                        "zsh",
                                        "org",
                                    }

                                    if vim.list_contains(fts_to_use_cwd, ft) and is_in_tmp_dir ~= nil then
                                        return vim.fn.getcwd()
                                    end
                                    return dir
                                end,
                            },
                            score_offset = 100,
                        },
                        lazydev = {
                            name = "LazyDev",
                            module = "lazydev.integrations.blink",
                            score_offset = 100,
                        },
                        ripgrep = {
                            module = "blink-ripgrep",
                            score_offset = -5,
                            max_items = 5,
                            name = "Ripgrep",
                            --- @module "blink-ripgrep"
                            --- @type blink-ripgrep.Options
                            opts = {
                                prefix_min_len = 3,
                                future_features = {
                                    use_blink_nightly = true,
                                },
                                backend = {
                                    ripgrep = {
                                        additional_rg_options = {
                                            "--one-file-system",
                                            "--hidden",
                                            "--glob=!.git/*",
                                        },
                                        ignore_paths = {
                                            vim.env.HOME,
                                        },
                                    },
                                },
                            },
                        },
                        latex = {
                            name = "Latex",
                            module = "blink-cmp-latex",
                            opts = {
                                insert_command = false,
                            },
                        },
                        nix = {
                            name = "Nix",
                            module = "blink-nix",
                        },
                        emoji = {
                            opts = { insert = true },
                            module = "blink-emoji",
                            name = "Emoji",
                            score_offset = -1,
                        },
                        dadbod = { name = "Dadbod", module = "vim_dadbod_completion.blink" },
                    },
                },

                ---@diagnostic disable-next-line: missing-fields
                completion = {
                    documentation = {
                        auto_show = true,
                        auto_show_delay_ms = 50,
                        window = {
                            max_width = 100,
                            max_height = 80,
                            winblend = vim.g.neovide and 50,
                        },
                    },
                    keyword = {
                        range = "full",
                    },
                    list = {
                        selection = { preselect = true, auto_insert = false },
                    },
                    ghost_text = {
                        enabled = true,
                    },
                    menu = {
                        auto_show = true,
                        winblend = vim.g.neovide and 90,
                        max_height = vim.opt.pumheight:get(),
                        draw = {
                            padding = 0,
                            columns = { { "kind_icon" }, { "label", gap = 1 } },
                            components = {
                                label = {
                                    text = function(ctx)
                                        return require("colorful-menu").blink_components_text(ctx)
                                    end,
                                    highlight = function(ctx)
                                        return require("colorful-menu").blink_components_highlight(ctx)
                                    end,
                                },
                                kind_icon = {
                                    text = function(ctx)
                                        local cust_kind_item = custom_kind_map[ctx.source_name]
                                        if cust_kind_item then
                                            ctx.kind_icon = cust_kind_item.icon
                                        end
                                        return ctx.icon_gap .. ctx.kind_icon .. ctx.icon_gap
                                    end,
                                    highlight = function(ctx)
                                        local cust_kind_item = custom_kind_map[ctx.source_name]
                                        if cust_kind_item then
                                            return "BlinkCmpKindCustom" .. cust_kind_item.hlgroup
                                        end
                                        return ctx.kind_hl
                                    end,
                                },
                            },
                        },
                    },
                },
            })
        end,
    },
}
