-- Avola Starhaven: a minimal Hyprland setup. This is your own copy; edit it freely.
-- How to write it: https://wiki.hypr.land

hl.monitor({
    output   = "",
    mode     = "preferred",
    position = "auto",
    scale    = "auto",
})

hl.config({
    input = {
        kb_layout = "de",
    },
    -- No pop-ups about news, donations or tools that are not installed yet.
    ecosystem = {
        no_update_news = true,
        no_donation_nag = true,
    },
    misc = {
        disable_hyprland_guiutils_check = true,
    },
})

-- Super+Return opens the terminal, Super+W closes the window.
hl.bind("SUPER + RETURN", hl.dsp.exec_cmd("kitty"))
hl.bind("SUPER + W", hl.dsp.window.close())

-- The Avola shell: top bar, app search and settings.
local shell = "/usr/share/avola/shell"
hl.on("hyprland.start", function()
    hl.exec_cmd("quickshell -p " .. shell)
end)
hl.bind("SUPER + SPACE", hl.dsp.exec_cmd("quickshell ipc -p " .. shell .. " call launcher toggle"))

-- Workspaces, as in Omarchy.
for i = 1, 4 do
    hl.bind("SUPER + " .. i, hl.dsp.focus({ workspace = i }))
    hl.bind("SUPER + SHIFT + " .. i, hl.dsp.window.move({ workspace = i }))
end

-- The terminal that drops down over the right half.
hl.window_rule({
    name = "avola-dropdown",
    match = { class = "^avola-dropdown$" },
    float = true,
    size = "monitor_w*0.5 monitor_h*0.6",
    move = "monitor_w*0.5-8 56",
    workspace = "special:avola-term",
})
