local M = {}

function M.setup()
    local extensions = require("fyler.extensions")
    extensions.register(require("plugin.fyler_fixes.watcher"))
    extensions.register(require("plugin.fyler_fixes.git_ignored"))
    extensions.register(require("plugin.fyler_fixes.pending_entries"))
end

return M
