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
