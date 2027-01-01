-- Avola Starhaven: a minimal Hyprland setup. This is your own copy; edit it freely.
-- How to write it: https://wiki.hypr.land

hl.monitor({
    output   = "",
    mode     = "preferred",
    position = "auto",
    scale    = "auto",
})

-- The keyboard chosen in the installer. Avola settings, System, Keyboard goes before it.
local keyboard = { Layout = "de", Variant = "", Options = "" }
local file = io.open("/etc/X11/xorg.conf.d/00-keyboard.conf")
if file then
    for what, value in file:read("a"):gmatch('"Xkb(%a+)"%s+"([^"]*)"') do keyboard[what] = value end
    file:close()
end
-- Two layouts, for example Russian beside English, need keys to change between them.
if keyboard.Layout:find(",") and keyboard.Options == "" then keyboard.Options = "grp:alt_shift_toggle" end

hl.config({
    input = {
        kb_layout = keyboard.Layout,
        kb_variant = keyboard.Variant,
        kb_options = keyboard.Options,
    },
    -- No pop-ups about news, donations or tools that are not installed yet.
    ecosystem = {
        no_update_news = true,
        no_donation_nag = true,
    },
    misc = {
        disable_hyprland_guiutils_check = true,
        -- Until our own picture is there: plain dark, not Hyprland's.
        disable_hyprland_logo = true,
        disable_splash_rendering = true,
        background_color = "rgb(050506)",
    },
})

-- Qt programs take their colours from the Avola settings through qt6ct.
hl.env("QT_QPA_PLATFORMTHEME", "qt6ct")

-- Programs start in a unit of their own, named after their menu entry: PLUG needs that.
local function app(name, command)
    return hl.dsp.exec_cmd("bash /usr/share/avola/shell/run-app.sh " .. name .. " " .. command)
end

-- Super+Return opens the terminal, Super+W closes the window.
hl.bind("SUPER + RETURN", hl.dsp.exec_cmd("bash /usr/share/avola/shell/default-terminal.sh"))

-- Windows, as in Omarchy.
hl.bind("SUPER + W", hl.dsp.window.close())
hl.bind("SUPER + F", hl.dsp.window.fullscreen({ mode = "fullscreen" }))
hl.bind("SUPER + T", hl.dsp.exec_cmd("quickshell ipc -p /usr/share/avola/shell call window float"))
hl.bind("SUPER + J", hl.dsp.layout("togglesplit"))
for key, side in pairs({ left = "l", right = "r", up = "u", down = "d" }) do
    hl.bind("SUPER + " .. key, hl.dsp.focus({ direction = side }))
    hl.bind("SUPER + SHIFT + " .. key, hl.dsp.window.swap({ direction = side }))
end
hl.bind("SUPER + TAB", function() hl.dispatch(hl.dsp.focus({ workspace = avola_workspace and "m+1" or "e+1" })) end)
hl.bind("ALT + TAB", hl.dsp.window.cycle_next())
hl.bind("SUPER + S", hl.dsp.workspace.toggle_special("scratch"))
hl.bind("SUPER + ALT + S", hl.dsp.window.move({ workspace = "special:scratch" }))
-- Super+Q: the window goes to the dock. A click there brings it back.
hl.bind("SUPER + Q", hl.dsp.window.move({ workspace = "special:minimized", follow = false }))
-- Super and the mouse move and resize floating windows.
hl.bind("SUPER + mouse:272", hl.dsp.window.drag(), { mouse = true })
hl.bind("SUPER + mouse:273", hl.dsp.window.resize(), { mouse = true })
-- Super+E opens the files.
hl.bind("SUPER + E", app("org.gnome.Nautilus", "nautilus --new-window"))

-- Super+A: speak, press again, and the text is typed where the cursor is.
hl.bind("SUPER + A", hl.dsp.exec_cmd("avola-dictate"))

-- Screenshots: Print takes an area, Shift+Print the whole screen.
hl.bind("Print", hl.dsp.exec_cmd("avola-screenshot"))
hl.bind("SHIFT + Print", hl.dsp.exec_cmd("avola-screenshot all"))

-- The Avola shell: top bar, dock, app search, lock and settings.
local shell = "/usr/share/avola/shell"
hl.on("hyprland.start", function()
    -- Services started on demand, such as the portal, need to know the session.
    hl.exec_cmd("dbus-update-activation-environment --systemd WAYLAND_DISPLAY DISPLAY XDG_CURRENT_DESKTOP QT_QPA_PLATFORMTHEME")
    -- The password store was unlocked by the login. Without this it closes again after two minutes,
    -- and the first program that wants it asks for a new password.
    hl.exec_cmd("gnome-keyring-daemon --start --components=secrets")
    hl.exec_cmd("avola-autostart")
    -- Dictation and file search. Dictation waits for the first Super+A if it has no speech model yet.
    hl.exec_cmd("sleep 2; systemctl --user start voxtype.service; systemctl --user start localsearch-3.service")
    hl.exec_cmd("bash " .. shell .. "/start.sh")
end)
hl.bind("SUPER + SPACE", hl.dsp.exec_cmd("quickshell ipc -p " .. shell .. " call launcher toggle"))

hl.bind("SUPER + CTRL + L", hl.dsp.exec_cmd("quickshell ipc -p " .. shell .. " call lock lock"))

-- Pop-ups of the shell.
local function panel(name)
    return hl.dsp.exec_cmd("quickshell ipc -p " .. shell .. " call panel toggle " .. name)
end
-- The Avola menu: everything in one searchable list. A click on the logo opens it too.
hl.bind("SUPER + ALT + SPACE", panel("menu"))
hl.bind("SUPER + K", panel("keys"))
hl.bind("SUPER + ESCAPE", panel("power"))
hl.bind("SUPER + CTRL + V", panel("clipboard"))

-- What is copied is remembered for Super+Ctrl+V.
hl.on("hyprland.start", function()
    hl.exec_cmd("wl-paste --watch cliphist store")
    -- Copied links go to JDownloader, if it is running.
    hl.exec_cmd("wl-paste --type text --watch /usr/libexec/avola-clip-to-jdownloader")
end)

-- The laptop's sound and brightness keys.
local held = { locked = true, repeating = true }
hl.bind("XF86AudioRaiseVolume", hl.dsp.exec_cmd("wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 5%+ && quickshell ipc -p /usr/share/avola/shell call settings sound audio-volume-change"), held)
hl.bind("XF86AudioLowerVolume", hl.dsp.exec_cmd("wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%- && quickshell ipc -p /usr/share/avola/shell call settings sound audio-volume-change"), held)
hl.bind("XF86AudioMute", hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"), { locked = true })
hl.bind("XF86AudioMicMute", hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"), { locked = true })
hl.bind("XF86MonBrightnessUp", hl.dsp.exec_cmd("brightnessctl set 5%+"), held)
hl.bind("XF86MonBrightnessDown", hl.dsp.exec_cmd("brightnessctl set 5%-"), held)
hl.bind("XF86KbdBrightnessUp", hl.dsp.exec_cmd("quickshell ipc -p /usr/share/avola/shell call keylight step 1"), held)
hl.bind("XF86KbdBrightnessDown", hl.dsp.exec_cmd("quickshell ipc -p /usr/share/avola/shell call keylight step -- -1"), held)

-- Workspaces, as in Omarchy. If each screen has its own ones, the shell says which number is meant.
for i = 1, 10 do         -- 0 is the tenth
    local function here() return avola_workspace and avola_workspace(i) or i end
    hl.bind("SUPER + " .. i % 10, function() hl.dispatch(hl.dsp.focus({ workspace = here() })) end)
    hl.bind("SUPER + SHIFT + " .. i % 10, function() hl.dispatch(hl.dsp.window.move({ workspace = here() })) end)
end

-- Blur behind see-through bars and pop-ups (switched in Avola settings, Look).
hl.layer_rule({
    name = "avola-blur",
    match = { namespace = "^avola-(topbar|dock|popup|notifications)$" },
    blur = true,
    ignore_alpha = 0.45,
})

-- The terminal that drops down over the right half.
hl.window_rule({
    name = "avola-dropdown",
    match = { class = "^avola-dropdown$" },
    float = true,
    size = "monitor_w*0.5 monitor_h*0.6",
    move = "monitor_w*0.5-8 56",
    workspace = "special:avola-term",
})

-- The Avola settings as a window: floating at first, Super+T tiles it.
hl.window_rule({
    name = "avola-settings",
    match = { title = "^Avola settings$" },
    float = true,
    size = "740 640",
    center = true,
})
