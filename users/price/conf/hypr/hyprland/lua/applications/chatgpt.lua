-- Hide the full-height Mini so it cannot intercept focus or cover the desktop.
hl.window_rule({
    match = { class = "^chatgpt$", title = "^ChatGPT$", float = true },
    workspace = "special:chatgpt-mini silent",
    no_focus = true,
    no_blur = true,
    border_size = 0,
    no_shadow = true,
    no_anim = true,
    focus_on_activate = false,
    no_initial_focus = true,
    no_follow_mouse = true,
})
