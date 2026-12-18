local utils = require("utils.funcs")
local Color = require("utils.colors")
local get_hl = utils.get_hl
local select_hl = utils.select_hl

return {
    {
        "rebelot/kanagawa.nvim",
        priority = 1000,
        lazy = false,
        config = function()
            require("kanagawa").setup({
                transparent = true,
                globalStatus = true,
                theme = "wave",
                overrides = function()
                    return {
                        Added = { link = "diffAdded" },
                        Changed = { link = "diffChanged" },
                        Removed = { link = "diffRemoved" },

                        ["@opencode.fold.text"] = { link = "Folded" },
                        ["@opencode.fold.group"] = { link = "Title" },
                        ["@opencode.fold.group.tools"] = { link = "@opencode.fold.group" },
                        ["@opencode.fold.group.explore"] = { link = "@opencode.fold.group" },
                        ["@opencode.fold.tool"] = { link = "Identifier" },
                        ["@opencode.fold.eph.name"] = { link = "@opencode.fold.tool" },
                        ["@opencode.fold.eph.action"] = { link = "Constant" },
                        ["@opencode.fold.eph.id"] = { link = "Type" },
                        ["@opencode.fold.eph.punctuation"] = { link = "Delimiter" },
                        ["@opencode.fold.path"] = { link = "Directory" },
                        ["@opencode.fold.range"] = { link = "Special" },
                        ["@opencode.fold.matches"] = { link = "Number" },
                        ["@opencode.fold.patch.added"] = { link = "Added" },
                        ["@opencode.fold.patch.deleted"] = { link = "Removed" },
                    }
                end,
                colors = {
                    theme = {
                        all = {
                            ui = {
                                bg_gutter = "NONE",
                            },
                        },
                    },
                },
            })

            vim.cmd.colorscheme("kanagawa")
            local colors = require("kanagawa.colors").setup().palette

            -- HACK: This table was formed as an array to ensure the ordering of the keys. Since some
            -- highlights defined below depend on other highlights being correctly set, order is
            -- very important. Lua does not guarantee hashmaps will be in the order they are
            -- defined, thus the array.
            --
            ---@type { [1]: string, [2]: vim.api.keyset.highlight | fun(): vim.api.keyset.highlight? | table<Highlight.Keys, fun(): (string | integer)?> }[]
            local extra_hls = {
                -- For diagnostics
                { "CustomErrorBg", { bg = "#3d1b22" } },

                -- Nvim notify
                { "NvimNotifyError", { fg = colors.samuraiRed } },
                { "NvimNotifyWarn", { fg = colors.roninYellow } },
                { "NvimNotifyInfo", { fg = colors.springGreen } },
                { "NvimNotifyDebug", { fg = colors.crystalBlue } },
                { "NvimNotifyTrace", { fg = colors.oniViolet } },

                -- Built-ins
                { "StatusLineNC", { bg = nil } },
                { "Pmenu", { fg = colors.fujiWhite, bg = colors.sumiInk2 } },
                { "PmenuSel", get_hl("PmenuSel", { blend = 25 }) },
                { "PmenuExtra", get_hl("PmenuExtra", { bg = colors.sumiInk2, blend = 0 }) },
                { "PmenuExtraSel", get_hl("PmenuExtraSel", { bg = colors.sumiInk2, blend = 0 }) },
                { "WinBarNC", { bg = nil } },
                { "Visual", { bg = colors.sumiInk5 } },
                { "CursorLine", { bg = colors.sumiInk4 } },
                { "CursorLineNr", { fg = colors.roninYellow, bg = colors.sumiInk1 } },
                { "CursorLineFold", { fg = colors.crystalBlue, bg = colors.sumiInk1 } },
                { "CursorLineSign", { bg = colors.sumiInk1 } },
                { "CursorLineSep", { fg = get_hl("NonText")().fg, bg = colors.sumiInk1 } },
                { "LightBulbSign", { fg = colors.crystalBlue } },
                { "WinSeparator", { fg = colors.fujiGray } },
                { "StatusLine", { fg = colors.fujiWhite, bg = colors.sumiInk0 } },
                { "WinBar", { link = "StatusLine" } },
                { "FloatTitle", { fg = colors.sumiInk0, bg = colors.crystalBlue, blend = 0 } },
                { "Title", { fg = colors.crystalBlue, blend = 0 } },

                -- Gitsigns Colors
                { "GitSignsAdd", { fg = colors.autumnGreen } },
                { "GitSignsDelete", { fg = colors.autumnRed } },
                { "GitSignsChange", { fg = colors.autumnYellow } },
                { "GitSignsStagedAdd", { link = "GitSignsAdd" } },
                { "GitSignsStagedDelete", { link = "GitSignsDelete" } },
                { "GitSignsStagedChangedelete", { link = "GitSignsDelete" } },
                { "GitSignsStagedChange", { link = "GitSignsChange" } },
                { "GitSignsUntracked", { link = "GitSignsChange" } },

                -- Neogit
                { "NeogitCommandText", { fg = colors.oniViolet2 } },
                { "NeogitPopupSectionTitle", { fg = colors.crystalBlue } },
                { "NeogitPopupConfigEnabled", { fg = colors.springBlue, italic = true } },
                { "NeogitPopupActionkey", { fg = colors.surimiOrange } },
                { "NeogitPopupConfigKey", { fg = colors.peachRed } },
                { "NeogitHunkHeader", { fg = colors.crystalBlue, bg = colors.sumiInk2 } },
                { "NeogitHunkHeaderHighlight", { fg = colors.roninYellow, bg = colors.sumiInk1 } },
                { "NeogitBranch", { fg = colors.autumnYellow, bold = true } },
                { "NeogitBranchHead", { fg = colors.autumnYellow, bold = true, underline = true } },
                { "NeogitUnmergedInto", { fg = colors.surimiOrange, bold = true } },
                { "NeogitRemote", { fg = colors.carpYellow, bold = true } },
                { "NeogitDiffContext", { bg = colors.sumiInk3 } },
                { "NeogitDiffContextHighlight", { bg = colors.sumiInk4 } },
                { "NeogitCursorLine", { link = "CursorLine" } },
                { "NeogitDiffAdd", { fg = colors.autumnGreen, bg = colors.winterGreen } },
                { "NeogitDiffDelete", { fg = colors.autumnRed, bg = colors.winterRed } },
                { "NeogitDiffDeleteHighlight", { link = "DiffDelete" } },
                {
                    "NeogitDiffHeader",
                    { fg = colors.oniViolet, bg = colors.sumiInk0, bold = true },
                },
                {
                    "NeogitDiffHeaderHighlight",
                    { fg = colors.sakuraPink, bg = colors.sumiInk0, bold = true },
                },
                { "NeogitDiffAddHighlight", { link = "DiffAdd" } },
                { "NeogitStagedChanges", { fg = colors.surimiOrange, bold = true } },
                { "NeogitUnpulledChanges", { fg = colors.peachRed, bold = true } },
                { "NeogitUnmergedChanges", { fg = colors.springGreen, bold = true } },
                { "NeogitUnstagedChanges", { fg = colors.peachRed, bold = true } },
                { "NeogitUntrackedFiles", { fg = colors.peachRed, bold = true } },
                { "NeogitSectionHeader", { fg = colors.crystalBlue, bold = true } },
                { "NeogitCommitViewHeader", { fg = colors.crystalBlue, bold = true, italic = true } },
                { "NeogitFilePath", { fg = colors.autumnYellow, italic = true } },
                { "NeogitNotificationInfo", { fg = colors.springGreen, bold = true } },
                { "NeogitNotificationWarning", { fg = colors.roninYellow, bold = true } },
                { "NeogitNotificationError", { fg = colors.samuraiRed, bold = true } },

                -- Cmp
                { "BlinkCmpMenu", { fg = colors.fujiWhite, bg = "NONE" } },
                { "BlinkCmpLabelMatch", { bg = "NONE", bold = true } },
                { "BlinkCmpKindField", { fg = colors.fujiWhite, bg = colors.sakuraPink, blend = 0 } },
                { "BlinkCmpKindProperty", { fg = colors.fujiWhite, bg = colors.sakuraPink, blend = 0 } },
                { "BlinkCmpKindEvent", { fg = colors.fujiWhite, bg = colors.sakuraPink, blend = 0 } },
                { "BlinkCmpKindText", { fg = colors.fujiWhite, bg = colors.dragonBlue, blend = 0 } },
                { "BlinkCmpKindEnum", { fg = colors.fujiWhite, bg = colors.crystalBlue, blend = 0 } },
                { "BlinkCmpKindKeyword", { fg = colors.fujiWhite, bg = colors.surimiOrange, blend = 0 } },
                { "BlinkCmpKindConstant", { fg = colors.fujiWhite, bg = colors.crystalBlue, blend = 0 } },
                { "BlinkCmpKindConstructor", { fg = colors.fujiWhite, bg = colors.crystalBlue, blend = 0 } },
                { "BlinkCmpKindReference", { fg = colors.fujiWhite, bg = colors.crystalBlue, blend = 0 } },
                { "BlinkCmpKindFunction", { fg = colors.fujiWhite, bg = colors.oniViolet, blend = 0 } },
                { "BlinkCmpKindStruct", { fg = colors.fujiWhite, bg = colors.oniViolet, blend = 0 } },
                { "BlinkCmpKindClass", { fg = colors.fujiWhite, bg = colors.oniViolet, blend = 0 } },
                { "BlinkCmpKindModule", { fg = colors.fujiWhite, bg = colors.oniViolet, blend = 0 } },
                { "BlinkCmpKindOperator", { fg = colors.fujiWhite, bg = colors.oniViolet, blend = 0 } },
                { "BlinkCmpKindVariable", { fg = colors.fujiWhite, bg = colors.peachRed, blend = 0 } },
                { "BlinkCmpKindFile", { fg = colors.fujiWhite, bg = colors.waveBlue1, blend = 0 } },
                { "BlinkCmpKindUnit", { fg = colors.fujiWhite, bg = colors.autumnYellow, blend = 0 } },
                { "BlinkCmpKindSnippet", { fg = colors.sumiInk3, bg = colors.carpYellow, blend = 0 } },
                { "BlinkCmpKindFolder", { fg = colors.fujiWhite, bg = colors.waveBlue2, blend = 0 } },
                { "BlinkCmpKindMethod", { fg = colors.fujiWhite, bg = colors.autumnGreen, blend = 0 } },
                { "BlinkCmpKindValue", { fg = colors.fujiWhite, bg = colors.autumnGreen, blend = 0 } },
                { "BlinkCmpKindEnumMember", { fg = colors.fujiWhite, bg = colors.autumnGreen, blend = 0 } },
                { "BlinkCmpKindInterface", { fg = colors.fujiWhite, bg = colors.waveRed, blend = 0 } },
                { "BlinkCmpKindColor", { fg = colors.fujiWhite, bg = colors.waveAqua2, blend = 0 } },
                { "BlinkCmpKindTypeParameter", { fg = colors.fujiWhite, bg = colors.waveAqua2, blend = 0 } },
                { "BlinkCmpKindCustomEmoji", { fg = colors.fujiWhite, bg = colors.boatYellow2, blend = 0 } },
                { "BlinkCmpKindCustomRipgrep", { fg = colors.fujiWhite, bg = colors.waveAqua2, blend = 0 } },
                { "BlinkCmpKindCustomDadbod", { fg = colors.fujiWhite, bg = colors.oniViolet, blend = 0 } },
                { "BlinkCmpKindCustomLatexSymbol", { fg = colors.fujiWhite, bg = colors.surimiOrange, blend = 0 } },
                { "BlinkCmpKindCustomCommandLine", { fg = colors.fujiWhite, bg = colors.springViolet1, blend = 0 } },
                { "BlinkCmpKindCustomOrgmode", { fg = colors.fujiWhite, bg = colors.waveAqua1, blend = 0 } },
                { "BlinkCmpKindCustomBuffer", { fg = colors.fujiWhite, bg = colors.springBlue, blend = 0 } },
                { "BlinkCmpKindCustomNix", { fg = colors.fujiWhite, bg = colors.surimiOrange, blend = 0 } },

                -- Telescope
                { "TelescopeNormal", { bg = colors.sumiInk2 } },
                { "TelescopeBorder", { bg = colors.sumiInk2, fg = colors.sumiInk1 } },
                { "TelescopeSelection", { bg = colors.sumiInk4, blend = 0 } },
                { "TelescopePromptBorder", { bg = colors.sumiInk0, fg = colors.sumiInk0 } },
                { "TelescopePromptNormal", { bg = colors.sumiInk0, fg = colors.fujiWhite } },
                { "TelescopePromptTitle", { fg = colors.sumiInk0, bg = colors.oniViolet, blend = 0 } },
                { "TelescopePreviewTitle", { fg = colors.sumiInk0, bg = colors.sakuraPink, blend = 0 } },
                { "TelescopePreviewNormal", { bg = colors.sumiInk4 } },
                { "TelescopePreviewBorder", { link = "TelescopePreviewNormal" } },
                { "TelescopeResultsTitle", { fg = "NONE", bg = "NONE", blend = 0 } },

                { "IlluminatedWordText", { bg = colors.waveBlue2 } },
                { "IlluminatedWordRead", { bg = colors.waveBlue2 } },
                { "IlluminatedWordWrite", { bg = colors.waveBlue2 } },
                { "rainbowcol1", { fg = colors.oniViolet } },
                { "rainbowcol2", { fg = colors.crystalBlue } },
                { "rainbowcol3", { fg = colors.lightBlue } },
                { "rainbowcol4", { fg = colors.sakuraPink } },
                { "rainbowcol5", { fg = colors.springGreen } },
                { "rainbowcol6", { fg = colors.springViolet2 } },
                { "rainbowcol7", { fg = colors.carpYellow } },
                { "packerSuccess", { fg = colors.autumnGreen, bg = "NONE" } },
                { "NeoTreeNormal", { bg = colors.sumiInk1 } },
                { "NeoTreeNormalNC", { bg = colors.sumiInk1 } },
                { "NoiceCmdlineIconCmdline", { fg = colors.oniViolet } },
                { "NoiceCmdlinePopupBorderCmdline", { fg = colors.oniViolet } },
                { "NoiceCmdlineIconFilter", { fg = colors.springGreen } },
                { "NoiceCmdlinePopupBorderFilter", { fg = colors.springGreen } },
                { "NoiceCmdLineIconLua", { fg = colors.crystalBlue } },
                { "NoiceCmdlinePopupBorderLua", { fg = colors.crystalBlue } },
                { "NoiceCmdlineIconHelp", { fg = colors.surimiOrange } },
                { "NoiceCmdlinePopupBorderHelp", { fg = colors.surimiOrange } },
                { "NoiceCmdLineIconSearch", { fg = colors.roninYellow } },
                { "NoiceCmdlinePopupBorderSearch", { fg = colors.roninYellow } },
                { "NoiceCmdlineIconIncRename", { fg = colors.peachRed } },
                { "NoiceCmdlinePopupdBorderIncRename", { fg = colors.peachRed } },
                { "NoiceMini", { bg = colors.sumiInk4 } },
                { "NoiceLspProgressClient", { fg = colors.oniViolet, bold = true } },
                { "Folded", { bg = colors.winterBlue } },
                { "TSRainbowRed", { fg = colors.peachRed } },
                { "TSRainbowYellow", { fg = colors.carpYellow } },
                { "TSRainbowBlue", { fg = colors.crystalBlue } },
                { "TSRainbowGreen", { fg = colors.springGreen } },
                { "TSRainbowViolet", { fg = colors.oniViolet } },
                { "TSRainbowCyan", { fg = colors.lightBlue } },
                { "TreesitterContext", { bg = colors.sumiInk0 } },
                { "LspInlayHint", { fg = colors.springViolet2, bg = colors.winterBlue } },
                { "@text", { fg = colors.fujiWhite } },
                { "RainbowDelimiterRed", { fg = colors.peachRed } },
                { "RainbowDelimiterYellow", { fg = colors.autumnYellow } },
                { "RainbowDelimiterBlue", { fg = colors.crystalBlue } },
                { "RainbowDelimiterOrange", { fg = colors.surimiOrange } },
                { "RainbowDelimiterGreen", { fg = colors.waveAqua2 } },
                { "RainbowDelimiterViolet", { fg = colors.oniViolet } },
                { "RainbowDelimiterCyan", { fg = colors.lightBlue } },
                { "NotifyERRORBorder", { link = "NvimNotifyError" } },
                { "NotifyERRORIcon", { link = "NvimNotifyError" } },
                { "NotifyERRORTitle", { link = "NvimNotifyError" } },
                { "NotifyWARNBorder", { link = "NvimNotifyWarn" } },
                { "NotifyWARNIcon", { link = "NvimNotifyWarn" } },
                { "NotifyWARNTitle", { link = "NvimNotifyWarn" } },
                { "NotifyINFOBorder", { link = "NvimNotifyInfo" } },
                { "NotifyINFOIcon", { link = "NvimNotifyInfo" } },
                { "NotifyINFOTitle", { link = "NvimNotifyInfo" } },
                { "NotifyDEBUGBorder", { link = "NvimNotifyDebug" } },
                { "NotifyDEBUGIcon", { link = "NvimNotifyDebug" } },
                { "NotifyDEBUGTitle", { link = "NvimNotifyDebug" } },
                { "NotifyTRACEBorder", { link = "NvimNotifyTrace" } },
                { "NotifyTRACEIcon", { link = "NvimNotifyTrace" } },
                { "NotifyTRACETitle", { link = "NvimNotifyTrace" } },
                { "NotificationInfo", { link = "NvimNotifyInfo" } },
                { "NotificationWarning", { link = "NvimNotifyWarn" } },
                { "NotificationError", { link = "NvimNotifyError" } },

                {
                    "@comment.warning.gitcommit",
                    {
                        undercurl = true,
                        sp = function()
                            return get_hl("@comment.warning")().bg
                        end,
                        nocombine = true,
                    },
                },

                -- Snacks Picker hls
                ---- Input
                { "SnacksPickerInputTitle", { fg = colors.sumiInk0, bg = colors.oniViolet, blend = 0 } },
                { "SnacksPickerInput", { fg = colors.fujiWhite, bg = colors.sumiInk0 } },
                { "SnacksPickerInputBorder", { link = "SnacksPickerInput" } },
                ---- Preview
                { "SnacksPickerPreviewTitle", { fg = colors.sumiInk0, bg = colors.sakuraPink, blend = 0 } },
                { "SnacksPickerPreview", { bg = colors.sumiInk3 } },
                { "SnacksPickerPreviewBorder", { link = "SnacksPickerPreview" } },
                ---- List
                { "SnacksPickerListTitle", { fg = colors.sumiInk0, bg = colors.sakuraPink, blend = 0 } },
                { "SnacksPickerList", { bg = colors.sumiInk3 } },
                { "SnacksPickerListBorder", { link = "SnacksPickerList" } },
                --- Misc
                { "SnacksPickerDir", { fg = colors.fujiGray } },
                --- Git stuff
                {
                    "DiffChange",
                    {
                        bg = Color.from(colors.springViolet1):darken(0.75):toHex(),
                    },
                },
                {
                    "DiffText",
                    {
                        bg = Color.from(colors.springViolet1):darken(0.5):toHex(),
                    },
                },
                { "DiffTextAdd", get_hl("DiffTextAdd", { bg = colors.autumnGreen }) },
                { "DiffTextDelete", { bg = colors.autumnRed } },
                { "SnacksPickerGitStatusModified", { link = "DiffChanged" } },
                { "SnacksPickerGitStatusUntracked", { fg = colors.springViolet1 } },
                { "SnacksPickerGitStatusDeleted", { link = "DiffDeleted" } },
                --- Matched search item
                { "SnacksPickerMatch", get_hl("Special", { bg = get_hl("Search")().bg }) },

                -- LSP hls
                { "@lsp.typemod.variable.global", { fg = colors.lightBlue } },

                -- Markup specific
                { "Bold", { fg = colors.autumnYellow, bold = true, nocombine = false } },
                { "Italic", { fg = colors.sakuraPink, italic = true, nocombine = false } },
                { "@markup.strong", { link = "Bold" } },
                { "@markup.italic", { link = "Italic" } },
                { "@markup.raw", { fg = colors.oniViolet2, bg = colors.sumiInk1 } },
                { "@markup.raw.block", select_hl("@markup.raw", { "fg" }) },
                { "@markup.raw.delimiter", { link = "@punctuation.delimiter" } },
                {
                    "CodeBlock",
                    function()
                        return { bg = get_hl("@markup.raw")().bg }
                    end,
                },
                { "Headline", { bg = colors.sumiInk0 } },
                { "@markup.list", { fg = colors.crystalBlue } },
                { "@markup.list.number", { fg = colors.surimiOrange } },
                { "@markup.list.checked", { fg = colors.springGreen } },
                { "@markup.list.indeterminate", { fg = colors.carpYellow } },
                { "@markup.verbatim", { fg = colors.springGreen, bg = colors.sumiInk0 } },
                { "@org.tag.body", { fg = colors.waveAqua2, italic = true } },
                { "@org.tag.delimiter", { link = "@punctuation.delimiter" } },
                { "@org.verbatim", { link = "@markup.verbatim" } },
                {
                    "@org.verbatim.delimiter",
                    {
                        fg = function()
                            return get_hl("@markup.raw.delimiter")().fg
                        end,
                        bg = function()
                            return get_hl("@org.verbatim")().bg
                        end,
                    },
                },
                { "@org.code", { link = "@markup.raw" } },
                {
                    "@org.code.delimiter",
                    {
                        fg = function()
                            return get_hl("@markup.raw.delimiter")().fg
                        end,
                        bg = function()
                            return get_hl("@org.code")().bg
                        end,
                    },
                },
                { "@org.italic.delimiter", get_hl("@markup.raw.delimiter", { italic = true }) },
                { "@org.bold.delimiter", get_hl("@markup.raw.delimiter", { bold = true }) },
                { "@org.strikethrough.delimiter", get_hl("@markup.raw.delimiter", { strikethrough = true }) },
                { "@org.timestamp.active", { fg = colors.springViolet1, underline = true } },
                {
                    "@org.timestamp.active.delimiter",
                    get_hl("@org.timestamp.active", { underline = false, nocombine = true }),
                },
                { "@org.timestamp.inactive", { fg = colors.springViolet2 } },
                {
                    "@org.timestamp.inactive.delimiter",
                    get_hl("@org.timestamp.inactive"),
                },
                { "@org.keyword.done", { fg = colors.springGreen, bold = true, italic = true, underdouble = true } },
                {
                    "@org.keyword.face.cancelled",
                    { fg = colors.sakuraPink, bold = true, italic = true, underdouble = true },
                },
                {
                    "@org.keyword.face.wait",
                    { fg = colors.carpYellow, bold = true, italic = true, underdouble = true },
                },
                { "@org.keyword.todo", { fg = colors.samuraiRed, bold = true, italic = true, underdouble = true } },
                {
                    "@org.priority.highest",
                    { fg = colors.samuraiRed, bg = "#fabebe", nocombine = true, underdouble = true, bold = true },
                },
                {
                    "@org.priority.default",
                    { fg = "#fa7f02", bg = "#fcd99a", nocombine = true, underline = true, bold = true },
                },
                {
                    "@org.priority.lowest",
                    { fg = colors.fujiWhite, bg = colors.fujiGray, nocombine = true, underline = true, bold = true },
                },
                {
                    "@org.agenda.scheduled_past",
                    {
                        fg = colors.springViolet2,
                        italic = true,
                    },
                },
                {
                    "@org.agenda.deadline",
                    {
                        fg = colors.waveRed,
                    },
                },
                { "@org.agenda.day", { fg = colors.crystalBlue, underdotted = true } },
                { "@org.agenda.today", { fg = colors.roninYellow, bold = true, underline = true } },
                { "@org.cookie", { bold = false } },
                { "@org.cookie.delimiter", { fg = colors.peachRed } },
                { "@org.cookie.num", { fg = colors.surimiOrange } },
                { "@org.cookie.sign", { fg = colors.waveRed } },

                -- Titles/Headlines
                { "@markup.heading.1", { fg = colors.crystalBlue, bold = true } },
                { "@markup.heading.1.bg", { bg = colors.sumiInk2 } },
                { "@markup.heading.2", { fg = colors.carpYellow, bold = true } },
                { "@markup.heading.2.bg", { bg = colors.sumiInk2 } },
                { "@markup.heading.3", { fg = colors.peachRed, bold = true } },
                { "@markup.heading.3.bg", { bg = colors.sumiInk2 } },
                { "@markup.heading.4", { fg = colors.surimiOrange, bold = true } },
                { "@markup.heading.4.bg", { bg = colors.sumiInk2 } },
                { "@markup.heading.5", { fg = colors.oniViolet2, bold = true } },
                { "@markup.heading.5.bg", { bg = colors.sumiInk2 } },
                { "@markup.heading.6", { fg = colors.sakuraPink, bold = true } },
                { "@markup.heading.6.bg", { bg = colors.sumiInk2 } },
                { "@markup.heading.7", { fg = colors.lightBlue, bold = true } },
                { "@markup.heading.8", { fg = colors.springGreen, bold = true } },
                { "@org.headline.level1", { link = "@markup.heading.1" } },
                { "@org.headline.level2", { link = "@markup.heading.2" } },
                { "@org.headline.level3", { link = "@markup.heading.3" } },
                { "@org.headline.level4", { link = "@markup.heading.4" } },
                { "@org.headline.level5", { link = "@markup.heading.5" } },
                { "@org.headline.level6", { link = "@markup.heading.6" } },
                { "@org.headline.level7", { link = "@markup.heading.7" } },
                { "@org.headline.level8", { link = "@markup.heading.8" } },
                { "@markup.heading.1.marker", { link = "@markup.heading.1" } },
                { "@markup.heading.2.marker", { link = "@markup.heading.2" } },
                { "@markup.heading.3.marker", { link = "@markup.heading.3" } },
                { "@markup.heading.4.marker", { link = "@markup.heading.4" } },
                { "@markup.heading.5.marker", { link = "@markup.heading.5" } },
                { "@markup.heading.6.marker", { link = "@markup.heading.6" } },
                { "@markup.heading.7.marker", { link = "@markup.heading.7" } },
                { "@markup.heading.8.marker", { link = "@markup.heading.8" } },
                { "@markup.quote", { fg = colors.oldWhite } },

                -- For Visual Whitespace plugin
                { "VisualNonText", get_hl("Visual", { fg = colors.fujiGray }) },
                -- Better hl for latex fragments in org files
                { "texMathZoneX", { fg = colors.surimiOrange } },
                -- Use underlines for urls
                { "@string.special.url", get_hl("@string.special.url", { underline = true, undercurl = false }) },

                -- Make @character stand out, useful for `printf` injections
                { "@character", get_hl("@character", { fg = colors.waveAqua1 }) },

                -- Yank/Paste hls for plugins etc.
                { "Yank", { bg = colors.surimiOrange } },
                { "Paste", { bg = colors.springViolet1 } },

                -- Quickfix stuff
                { "QuickFixHeaderSoft", { link = "NonText" } },
                { "QuickFixFilenameInvalid", { link = "NonText" } },

                -- Flutter tools
                { "FlutterWidgetGuides", { fg = colors.sakuraPink } },

                -- Make variable definitions (where they are defined/created) standout
                { "LspReferenceWrite", get_hl("LspReferenceText", { bold = true, underdotted = true }) },

                -- Make `NonText` blend with background
                { "NonText", get_hl("NonText", { nocombine = false }) },

                -- Make Multi Cursors visible
                { "MCursor", { fg = colors.sumiInk0, bg = colors.crystalBlue, nocombine = false } },
            }

            if vim.g.neovide then
                table.insert(extra_hls, 1, { "Normal", { fg = colors.fujiWhite, bg = "#16161C" } })
            end

            vim.iter(extra_hls):enumerate():fold({}, function(t, index, tbl)
                local hl_name = tbl[1]
                local hl_opts = tbl[2]
                local wrapper = function()
                    if t[hl_name] then
                        vim.notify(
                            string.format("Duplicate highlight '%s' defined at index '%d'!", hl_name, index),
                            vim.log.levels.ERROR
                        )
                    end

                    if type(hl_opts) == "function" then
                        hl_opts = hl_opts()
                    end
                    hl_opts = vim.iter(hl_opts):fold({}, function(hl_t, k, v)
                        if type(v) == "function" then
                            v = v()
                        end
                        hl_t[k] = v
                        return hl_t
                    end)
                    if hl_opts.force == nil then
                        vim.tbl_deep_extend("force", hl_opts, { force = true })
                    end
                    vim.api.nvim_set_hl(0, hl_name, hl_opts)
                    t[hl_name] = true
                    return t
                end
                local success, result = pcall(wrapper)
                if not success then
                    vim.notify(
                        string.format(
                            "Failed to set highlight for '%s', err: '%s' ... Table:\n%s",
                            hl_name,
                            result,
                            vim.inspect(hl_opts)
                        ),
                        vim.log.levels.ERROR
                    )
                end
                return result
            end)
        end,
    },
}
